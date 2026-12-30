--!nonstrict
-- EnemyAI (owner: director): special behaviour on top of EnemySim's chase. State is in run.ai.
-- Only slots that need it are tracked. Every area attack is a "strike": a Telegraph now, damage when it expires.
-- PlayerState.damage can end the run mid-loop (wipe), so loops re-check run.ended after it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Enemies = require(Shared.Defs.Enemies)
local Bosses = require(script:WaitForChild("Bosses"))

local EnemyAI = {}

local ctx
local byType, STATE = Enemies.byType, Enemies.STATE
local LO, HI = Config.ARENA_MARGIN, Config.ARENA_SIZE - Config.ARENA_MARGIN
local SCAN = math.ceil(Config.ENEMY_SLOTS / 20)
local BODY = 1 -- player radius for area hits

-- Fairness rule: running at 26 studs/s after 0.5 s of reaction gets out of every one of these.
-- distances: 1.4 x the speed pass (Config.ENEMY_SCALE); the spit flies 1.3 x faster, like everything that moves
local DASH = { near = 24, far = 60, windup = 0.6, time = 0.8, mul = 2.3 }
local SPIT = { tooNear = 39, tooFar = 67, range = 80, windup = 0.5, speed = 40, r = 7.8, maxShots = 24, spacing = 0.12, dmg = 15 }
local BOIL = { trigger = 12.5, swell = 1.1, r = 17.5, enemyDmg = 25, perTick = 6, dmg = 18 }
local LID = { frontDot = 0.3, taken = 0.3 }
local CAPT = { auraR = 38, auraMul = 1.3, trigger = 26.5, r = 29.5, windup = 1.25, dmg = 18 }

local H = {} -- helpers shared with Bosses

local function targetable(m)
	return m.alive and not m.downed and not m.left
end
H.targetable = targetable

local function nearest(run, x, z)
	local best, bd = nil, math.huge
	for _, m in run.memberList do
		if targetable(m) then
			local dx, dz = m.x - x, m.z - z
			local d = dx * dx + dz * dz
			if d < bd then best, bd = m, d end
		end
	end
	return best, math.sqrt(bd)
end
H.nearest = nearest

local function r1(v) return math.round(v * 10) / 10 end
local function clampPos(v) return math.clamp(v, LO, HI) end
H.clampPos = clampPos

-- off the ground far enough to clear a ground wave
local function jumped(run, m)
	if not m.airborne then return false end
	local hf = run.hf
	local ground = hf and hf.sample and hf:sample(m.x, m.z) or 0
	return m.y - ground > 5 -- the root part rests about 3 above ground
end

---------------------------------------------------------------- strikes

-- shape args: circle(r) ring(r, r2) line(x2, z2, fullWidth) cone(yaw, fullAngle, r)
-- `jump`: airborne players are not hit. `owner`: slot that must still be alive when it lands.
local function strike(run, style, shape, x, z, dur, dmg, jump, owner, a, b, c)
	local ai = run.ai
	local s = table.remove(ai.pool) or {}
	s.style, s.shape, s.x, s.z, s.at, s.dmg, s.jump = style, shape, x, z, run.time + dur, dmg, jump
	s.owner, s.ownerType = owner, owner and run.enemies.typeId[owner] or nil
	s.a, s.b, s.c = a, b, c
	table.insert(ai.strikes, s)

	local p = { s = style, shape = shape, x = r1(x), z = r1(z), dur = dur }
	if shape == "circle" then p.r = a
	elseif shape == "ring" then p.r, p.r2 = a, b
	elseif shape == "line" then p.x2, p.z2, p.w = r1(a), r1(b), c
	elseif shape == "cone" then p.yaw, p.ang, p.r = a, b, c end
	ctx.Replication.fx(run, "Telegraph", p)
end
H.strike = strike

local function inside(s, m)
	local dx, dz = m.x - s.x, m.z - s.z
	local shape = s.shape
	if shape == "circle" then
		local r = s.a + BODY
		return dx * dx + dz * dz <= r * r
	elseif shape == "ring" then
		local d = math.sqrt(dx * dx + dz * dz)
		return d >= s.a - BODY and d <= s.b + BODY
	elseif shape == "line" then
		local lx, lz = s.a - s.x, s.b - s.z
		local len2 = lx * lx + lz * lz
		local t = len2 > 0 and math.clamp((dx * lx + dz * lz) / len2, 0, 1) or 0
		local ox, oz = dx - lx * t, dz - lz * t
		local w = s.c / 2 + BODY
		return ox * ox + oz * oz <= w * w
	elseif shape == "cone" then
		local d = math.sqrt(dx * dx + dz * dz)
		if d > s.c + BODY then return false end
		if d < 2 then return true end
		return (dx * math.sin(s.a) + dz * math.cos(s.a)) / d >= math.cos(s.b / 2)
	end
	return false
end

local info = {} -- reused for PlayerState.damage
local function hurt(run, m, dmg, style, slot)
	info.slot, info.kind = slot, style
	ctx.PlayerState.damage(run, m, dmg * (run.enemyStrikeMul or run.enemyDmgMul), info)
end

local function resolveStrikes(run, ai, E)
	local list = ai.strikes
	for i = #list, 1, -1 do
		local s = list[i]
		if run.time >= s.at then
			list[i] = list[#list]
			list[#list] = nil
			local live = not s.owner or (E.alive[s.owner] and E.typeId[s.owner] == s.ownerType)
			if live then
				if s.shape == "circle" then
					ctx.Replication.fx(run, "Boom", { s = s.style, x = r1(s.x), z = r1(s.z), r = s.a })
				end
				for _, m in run.memberList do
					if targetable(m) and inside(s, m) and not (s.jump and jumped(run, m)) then
						hurt(run, m, s.dmg, s.style, s.owner)
						if run.ended then return end
					end
				end
			end
			table.insert(ai.pool, s)
		end
	end
end

---------------------------------------------------------------- lobbed projectiles (puppet + circle strike)

local function lob(run, puppetType, style, x0, z0, x1, z1, flight, r, dmg, owner)
	x1, z1 = clampPos(x1), clampPos(z1)
	strike(run, style, "circle", x1, z1, flight, dmg, false, owner, r)
	local slot = ctx.EnemySim.spawnPuppet(run, puppetType, x0, z0, math.atan2(x1 - x0, z1 - z0))
	if not slot then return end -- puppet cap: the telegraph alone still tells the story
	local S = run.ai.shots
	local n = S.n + 1
	S.n = n
	S.slot[n], S.x0[n], S.z0[n], S.x1[n], S.z1[n], S.t0[n], S.t1[n] = slot, x0, z0, x1, z1, run.time, run.time + flight
end
H.lob = lob

local function moveShots(run, ai)
	local S = ai.shots
	for i = S.n, 1, -1 do
		local k = (run.time - S.t0[i]) / (S.t1[i] - S.t0[i])
		if k >= 1 then
			ctx.EnemySim.remove(run, S.slot[i], 1)
			local n = S.n
			S.slot[i], S.x0[i], S.z0[i], S.x1[i], S.z1[i], S.t0[i], S.t1[i] =
				S.slot[n], S.x0[n], S.z0[n], S.x1[n], S.z1[n], S.t0[n], S.t1[n]
			S.n = n - 1
		else
			ctx.EnemySim.movePuppet(run, S.slot[i], S.x0[i] + (S.x1[i] - S.x0[i]) * k, S.z0[i] + (S.z1[i] - S.z0[i]) * k)
		end
	end
end

---------------------------------------------------------------- boiler bursts

local out = {}
local function pushBurst(ai, x, z, hitsPlayers, member)
	local B = ai.bursts
	local n = B.n + 1
	B.n = n
	B.x[n], B.z[n], B.players[n], B.member[n] = x, z, hitsPlayers, member or false
end

-- Chain reactions queue up and play over the next ticks instead of recursing through damage hooks.
local function runBursts(run, ai, E)
	local B = ai.bursts
	for _ = 1, BOIL.perTick do
		local n = B.n
		if n == 0 then return end
		local x, z, players, member = B.x[n], B.z[n], B.players[n], B.member[n] or nil
		B.n = n - 1
		ctx.Replication.fx(run, "Boom", { s = "bubble_boiler", x = r1(x), z = r1(z), r = BOIL.r })
		local c = ctx.EnemySim.queryCircle(run, x, z, BOIL.r, out)
		for i = 1, c do
			if E.alive[out[i]] then
				ctx.EnemySim.damage(run, out[i], BOIL.enemyDmg * run.enemyHpMul, member)
				if run.ended then return end
			end
		end
		if players then
			for _, m in run.memberList do
				local dx, dz = m.x - x, m.z - z
				local r = BOIL.r + BODY
				if targetable(m) and dx * dx + dz * dz <= r * r then
					hurt(run, m, BOIL.dmg, "bubble_boiler", nil)
					if run.ended then return end
				end
			end
		end
	end
end

---------------------------------------------------------------- tracking

local function untrack(ai, slot)
	local i = ai.idx[slot]
	if not i then return end
	local last = ai.list[ai.n]
	ai.list[i] = last
	ai.idx[last] = i
	ai.list[ai.n] = nil
	ai.n -= 1
	ai.idx[slot] = nil
	ai.kind[slot] = nil
end

local function applySpeed(run, ai, slot)
	ctx.EnemySim.setSpeedMul(run, slot, (ai.selfMul[slot] or 1) * (ai.buffed[slot] and CAPT.auraMul or 1))
end

local function setMul(run, ai, slot, mul)
	if (ai.selfMul[slot] or 1) ~= mul then
		ai.selfMul[slot] = mul
		applySpeed(run, ai, slot)
	end
end

local function setMode(run, ai, slot, mode)
	if ai.mode[slot] ~= mode then
		ai.mode[slot] = mode
		ctx.EnemySim.setIntent(run, slot, mode)
	end
end

local SPECIAL = { fast = true, ranged = true, exploder = true, shield = true, elite = true }

-- Director calls this after every spawn; a rolling scan catches enemies anyone else created.
function EnemyAI.register(run, slot, typeId)
	local ai = run.ai
	if not ai then return end
	untrack(ai, slot)
	ai.bossBySlot[slot] = nil
	ai.selfMul[slot] = nil
	ai.buffed[slot] = nil
	ai.mode[slot] = nil
	local def = byType[typeId]
	if not def then return end
	if def.boss then
		ai.bossBySlot[slot] = Bosses.new(run, slot, def)
	elseif SPECIAL[def.role] then
		ai.n += 1
		ai.list[ai.n] = slot
		ai.idx[slot] = ai.n
		ai.kind[slot] = typeId
		ai.phase[slot] = 0
		ai.t[slot] = run.time + run.rng:NextNumber(0.5, 2)
		if def.role == "shield" then ctx.EnemySim.setState(run, slot, STATE.Shielded) end
	end
end

local function scan(run, ai, E)
	for _ = 1, SCAN do
		local slot = ai.scan % Config.ENEMY_SLOTS + 1
		ai.scan = slot
		if E.alive[slot] and not (E.puppet and E.puppet[slot]) then
			local typeId = E.typeId[slot]
			local def = byType[typeId]
			if def and ((def.boss and not ai.bossBySlot[slot]) or (SPECIAL[def.role] and ai.kind[slot] ~= typeId)) then
				EnemyAI.register(run, slot, typeId)
			end
		end
	end
end

---------------------------------------------------------------- per-type behaviour: phase 0 = free, >0 = committed until ai.t

local think = {}

function think.fast(run, ai, E, slot, phase, time)
	if phase == 0 then
		if time < ai.t[slot] then return end
		local m, d = nearest(run, E.x[slot], E.z[slot])
		if m and d > DASH.near and d < DASH.far then
			ai.phase[slot], ai.t[slot] = 1, time + DASH.windup
			ctx.EnemySim.setIntent(run, slot, "hold")
			ctx.EnemySim.setState(run, slot, STATE.Windup)
		end
	elseif phase == 1 then
		local x, z = E.x[slot], E.z[slot]
		local m, d = nearest(run, x, z)
		if not m or d < 0.1 then
			ai.phase[slot], ai.t[slot] = 2, time
			return
		end
		ctx.EnemySim.setIntent(run, slot, "dash", (m.x - x) / d, (m.z - z) / d)
		ctx.EnemySim.setState(run, slot, STATE.Attack)
		setMul(run, ai, slot, DASH.mul)
		ai.phase[slot], ai.t[slot] = 2, time + DASH.time
	else
		ctx.EnemySim.setIntent(run, slot, "chase")
		ctx.EnemySim.setState(run, slot, STATE.Walk)
		setMul(run, ai, slot, 1)
		ai.phase[slot], ai.t[slot] = 0, time + run.rng:NextNumber(2.5, 4)
	end
end

function think.ranged(run, ai, E, slot, phase, time)
	local x, z = E.x[slot], E.z[slot]
	local m, d = nearest(run, x, z)
	if phase == 0 then
		if not m then return end
		local slack = ai.mode[slot] == "hold" and 4 or 0
		if d > SPIT.tooFar + slack then setMode(run, ai, slot, "chase")
		elseif d < SPIT.tooNear - slack then setMode(run, ai, slot, "flee")
		else setMode(run, ai, slot, "hold") end
		if time >= ai.t[slot] and d < SPIT.range and time >= ai.nextShot and ai.shots.n < SPIT.maxShots then
			ai.nextShot = time + SPIT.spacing
			ai.phase[slot], ai.t[slot] = 1, time + SPIT.windup
			setMode(run, ai, slot, "hold")
			ctx.EnemySim.setState(run, slot, STATE.Windup)
		end
	else
		if m and d < SPIT.range + 10 then
			local tx, tz = m.x + m.vx * 0.35, m.z + m.vz * 0.35
			local dx, dz = tx - x, tz - z
			local flight = math.clamp(math.sqrt(dx * dx + dz * dz) / SPIT.speed, 0.9, 2.2)
			lob(run, 21, "spit_glob", x, z, tx, tz, flight, SPIT.r, SPIT.dmg, nil)
		end
		ctx.EnemySim.setState(run, slot, STATE.Walk)
		ai.phase[slot], ai.t[slot] = 0, time + run.rng:NextNumber(3, 4.2)
	end
end

function think.exploder(run, ai, E, slot, phase, time)
	local x, z = E.x[slot], E.z[slot]
	if phase == 0 then
		local _, d = nearest(run, x, z)
		if d < BOIL.trigger then
			ai.phase[slot], ai.t[slot] = 1, time + BOIL.swell
			ctx.EnemySim.setIntent(run, slot, "hold")
			ctx.EnemySim.setState(run, slot, STATE.Special1)
			-- drawn here, resolved by the burst below so that killing it in time cancels the hit on players
			ctx.Replication.fx(run, "Telegraph", { s = "bubble_boiler", shape = "circle", x = r1(x), z = r1(z), r = BOIL.r, dur = BOIL.swell })
		end
	else
		untrack(ai, slot)
		ctx.EnemySim.remove(run, slot, 2)
		pushBurst(ai, x, z, true, nil)
	end
end

function think.shield(run, _ai, E, slot)
	if E.state[slot] == STATE.Walk then ctx.EnemySim.setState(run, slot, STATE.Shielded) end
end

local auraOut = {}
function think.elite(run, ai, E, slot, phase, time)
	local x, z = E.x[slot], E.z[slot]
	if phase == 0 then
		local n = ctx.EnemySim.queryCircle(run, x, z, CAPT.auraR, auraOut)
		for i = 1, n do
			local s = auraOut[i]
			local def = byType[E.typeId[s]]
			if def and not def.boss and not def.elite then
				ai.buffUntil[s] = time + 0.8
				if not ai.buffed[s] then
					ai.buffed[s] = true
					table.insert(ai.buffList, s)
					applySpeed(run, ai, s)
				end
			end
		end
		local m, d = nearest(run, x, z)
		if not m then return end
		setMul(run, ai, slot, d > 90 and 2 or 1)
		if d < CAPT.trigger and time >= ai.t[slot] then
			ai.phase[slot], ai.t[slot] = 1, time + CAPT.windup
			ctx.EnemySim.setIntent(run, slot, "hold")
			ctx.EnemySim.setState(run, slot, STATE.Windup)
			strike(run, "flash_captain", "circle", x, z, CAPT.windup, CAPT.dmg, true, slot, CAPT.r)
		end
	elseif phase == 1 then
		ctx.EnemySim.setState(run, slot, STATE.Attack)
		ai.phase[slot], ai.t[slot] = 2, time + 0.5
	else
		ctx.EnemySim.setIntent(run, slot, "chase")
		ctx.EnemySim.setState(run, slot, STATE.Walk)
		ai.phase[slot], ai.t[slot] = 0, time + run.rng:NextNumber(4, 6)
	end
end

local function expireBuffs(run, ai, E)
	local list = ai.buffList
	for i = #list, 1, -1 do
		local s = list[i]
		local on = ai.buffed[s] -- cleared when the slot was reused
		if not on or not E.alive[s] or run.time >= ai.buffUntil[s] then
			list[i] = list[#list]
			list[#list] = nil
			ai.buffed[s] = nil
			if on and E.alive[s] then applySpeed(run, ai, s) end
		end
	end
end

---------------------------------------------------------------- hooks

function EnemyAI.init(c)
	ctx = c
	Bosses.init(c, H)
end

function EnemyAI.onRunStart(run)
	run.ai = {
		tick = 0, scan = 0, nextShot = 0,
		list = {}, n = 0, idx = {}, kind = {}, phase = {}, t = {}, mode = {}, selfMul = {},
		buffed = {}, buffUntil = {}, buffList = {},
		strikes = {}, pool = {},
		shots = { n = 0, slot = {}, x0 = {}, z0 = {}, x1 = {}, z1 = {}, t0 = {}, t1 = {} },
		bursts = { n = 0, x = {}, z = {}, players = {}, member = {} },
		bossBySlot = {},
	}
end

function EnemyAI.step(run, dt)
	local ai, E = run.ai, run.enemies
	if not (ai and E and E.alive) then return end
	ai.tick += 1
	local tick, time = ai.tick, run.time
	scan(run, ai, E)

	for i = ai.n, 1, -1 do
		local slot = ai.list[i]
		local kind = ai.kind[slot]
		if not E.alive[slot] or E.typeId[slot] ~= kind then
			untrack(ai, slot)
		else
			local phase = ai.phase[slot]
			local role = byType[kind].role
			if phase == 0 then
				-- free: decide five times a second, spread over ticks
				if (slot + tick) % 4 == 0 and E.state[slot] ~= STATE.Stunned then think[role](run, ai, E, slot, 0, time) end
			elseif phase == 1 and E.state[slot] == STATE.Stunned and (role == "fast" or role == "ranged") then
				ai.t[slot] += dt -- a stun delays wind-ups; telegraphed blasts go off on time
			elseif time >= ai.t[slot] then
				think[role](run, ai, E, slot, phase, time)
			end
		end
	end

	if tick % 5 == 0 and #ai.buffList > 0 then expireBuffs(run, ai, E) end

	for slot, b in ai.bossBySlot do
		if E.alive[slot] and E.typeId[slot] == b.def.typeId then
			Bosses.step(run, b, E)
		else
			ai.bossBySlot[slot] = nil
		end
	end

	moveShots(run, ai)
	runBursts(run, ai, E)
	if not run.ended then resolveStrikes(run, ai, E) end
end

function EnemyAI.onEnemyKilled(run, slot, def, x, z, member)
	local ai = run.ai
	if not ai then return end
	if def.role == "exploder" then pushBurst(ai, x, z, false, member) end
	untrack(ai, slot)
	ai.bossBySlot[slot] = nil
end

function EnemyAI.onRunEnd(run)
	run.ai = nil
end

-- Contract 13.1: lid shield from the front, boss armour, weak points.
function EnemyAI.modifyDamage(run, slot, amount, member, _opts)
	local ai, E = run.ai, run.enemies
	if not ai then return amount end
	local b = ai.bossBySlot[slot]
	if b then return Bosses.modifyDamage(run, b, amount, member) end
	if E.typeId[slot] == 7 and member and E.state[slot] ~= STATE.Stunned then
		local dx, dz = member.x - E.x[slot], member.z - E.z[slot]
		local d = math.sqrt(dx * dx + dz * dz)
		local yaw = E.yaw[slot]
		if d > 0.1 and (dx * math.sin(yaw) + dz * math.cos(yaw)) / d > LID.frontDot and not jumped(run, member) then
			return amount * LID.taken
		end
	end
	return amount
end

-- Director: a member left, so a boss sized for more players takes more damage.
function EnemyAI.setBossDamageScale(run, slot, scale)
	local b = run.ai and run.ai.bossBySlot[slot]
	if b then b.scale = scale end
end

return EnemyAI
