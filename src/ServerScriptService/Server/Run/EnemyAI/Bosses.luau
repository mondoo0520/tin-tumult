--!nonstrict
-- Boss patterns (owner: director). A boss walks at its target, then commits to one pattern at a time.
-- Everything that hurts is an EnemyAI strike, so it is telegraphed for its whole duration (never under 0.8 s).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Enemies = require(Shared.Defs.Enemies)

local Bosses = {}
local ctx, H
local STATE = Enemies.STATE
local CLUNKER = Enemies.byId.clunker.typeId

local RETARGET = 5
local ENRAGE = 0.4      -- hp share below which patterns get longer and come faster
local REACH = 90        -- start patterns only when the target is this close
local WEAK_MUL = 1.5
local ARMOR = { taken = 0.2, base = 0.02, perCan = 0.005, maxCans = 12, r = 40, dur = 20, every = 30, breakStun = 4 }

function Bosses.init(c, helpers)
	ctx, H = c, helpers
end

function Bosses.new(run, slot, def)
	return {
		slot = slot, def = def, atk = def.attack or def.contact,
		target = nil, retargetAt = 0, dmg = { 0, 0, 0, 0 }, -- recent damage by member idx
		acting = false, busyUntil = 0, readyAt = run.time + 2.5, moveAt = 0, turn = 0,
		timers = {}, weakUntil = 0, scale = 1,
		armor = 0, armorUntil = 0, broken = false, swallowAt = run.time + 6,
	}
end

local function setState(run, b, s) ctx.EnemySim.setState(run, b.slot, s) end
local function text(run, x, z, txt)
	ctx.Replication.fx(run, "Text", { x = math.round(x), z = math.round(z), txt = txt, col = Color3.fromRGB(255, 220, 90) })
end

local function after(run, b, delay, fn)
	table.insert(b.timers, { at = run.time + delay, fn = fn })
end

-- stand still for `dur` seconds
local function commit(run, b, dur, state)
	b.acting = true
	b.busyUntil = run.time + dur
	ctx.EnemySim.setIntent(run, b.slot, "hold")
	ctx.EnemySim.setSpeedMul(run, b.slot, 1)
	setState(run, b, state or STATE.Windup)
end

local function weaken(run, b, dur, x, z, txt)
	b.weakUntil = run.time + dur
	text(run, x, z, txt)
end

-- target position nudged along its movement, kept within `reach` of the boss
local function aim(b, E, lead, reach)
	local m, x, z = b.target, E.x[b.slot], E.z[b.slot]
	local dx, dz = m.x + m.vx * lead - x, m.z + m.vz * lead - z
	local d = math.sqrt(dx * dx + dz * dz)
	local k = d > reach and reach / d or 1
	return H.clampPos(x + dx * k), H.clampPos(z + dz * k)
end

local function dirTo(b, E)
	local m = b.target
	local dx, dz = m.x - E.x[b.slot], m.z - E.z[b.slot]
	local d = math.sqrt(dx * dx + dz * dz)
	if d < 0.1 then return 0, 1 end
	return dx / d, dz / d
end

---------------------------------------------------------------- lady_clamp

-- claw drops on the target's shadow; stuck and vulnerable after the last one
local function clawDrop(run, b, E, angry)
	local n = angry and 3 or 1
	local fall = 1.25
	local last = (n - 1) * 0.9 + fall
	commit(run, b, last + 2.2)
	for i = 0, n - 1 do
		after(run, b, i * 0.9, function()
			local x, z = aim(b, E, 0.4, 64)
			H.strike(run, "clamp_drop", "circle", x, z, fall, b.atk, false, b.slot, 13.5)
		end)
	end
	after(run, b, last, function()
		setState(run, b, STATE.Special2)
		weaken(run, b, 2.2, E.x[b.slot], E.z[b.slot], "집게가 박혔다!")
	end)
end

local function clawSweep(run, b, E)
	local dx, dz = dirTo(b, E)
	commit(run, b, 1.8)
	H.strike(run, "clamp_sweep", "cone", E.x[b.slot], E.z[b.slot], 1.25, b.atk, false, b.slot, math.atan2(dx, dz), 2.1, 35)
	after(run, b, 1.25, function() setState(run, b, STATE.Attack) end)
end

local function clawCharge(run, b, E)
	local x, z = E.x[b.slot], E.z[b.slot]
	local dx, dz = dirTo(b, E)
	local x2, z2 = H.clampPos(x + dx * 70), H.clampPos(z + dz * 70)
	commit(run, b, 2.4)
	H.strike(run, "clamp_charge", "line", x, z, 1.0, b.atk, false, b.slot, x2, z2, 17)
	after(run, b, 1.0, function()
		ctx.EnemySim.setIntent(run, b.slot, "dash", dx, dz)
		ctx.EnemySim.setSpeedMul(run, b.slot, 65 / b.def.speed)
		setState(run, b, STATE.Attack)
	end)
	after(run, b, 1.8, function()
		ctx.EnemySim.setIntent(run, b.slot, "hold")
		ctx.EnemySim.setSpeedMul(run, b.slot, 1)
	end)
end

---------------------------------------------------------------- laundry_cyclone

-- water waves rolling outward: jump over them or outrun them
local function waves(run, b, E, angry)
	local x, z = E.x[b.slot], E.z[b.slot]
	local n = angry and 4 or 3
	commit(run, b, 1.0 + (n - 1) * 0.55 + 0.4, STATE.Special1)
	for i = 0, n - 1 do
		H.strike(run, "wash_wave", "ring", x, z, 1.0 + i * 0.55, b.atk, true, b.slot, i * 19, (i + 1) * 19)
	end
end

local function jets(run, b, E, angry)
	local n, volleys = 6, angry and 3 or 2
	local a0 = run.rng:NextNumber() * math.pi * 2
	commit(run, b, volleys * 1.1 + 0.4, STATE.Special2)
	for v = 0, volleys - 1 do
		after(run, b, v * 1.1, function()
			local x, z = E.x[b.slot], E.z[b.slot]
			for i = 1, n do
				local a = a0 + (i + v * 0.5) * math.pi * 2 / n
				H.strike(run, "wash_jet", "line", x, z, 1.1, b.atk, false, b.slot, x + math.sin(a) * 66, z + math.cos(a) * 66, 7.5)
			end
		end)
	end
end

-- shared by the last two bosses: one orb at the target, the rest scattered around it
local function orbs(run, b, E, angry)
	commit(run, b, 1.8)
	local x, z = E.x[b.slot], E.z[b.slot]
	local tx, tz = aim(b, E, 0.5, 100)
	for i = 1, angry and 8 or 5 do
		local a, r = run.rng:NextNumber() * math.pi * 2, i == 1 and 0 or run.rng:NextNumber(12, 28)
		H.lob(run, 23, "boss_orb", x, z, tx + math.sin(a) * r, tz + math.cos(a) * r, 1.4 + i * 0.05, 8, b.atk * 0.8, b.slot)
	end
end

---------------------------------------------------------------- napjak

-- two walls squeeze a corridor around the target, then the corridor itself is crushed
local function press(run, b, E)
	local dx, dz = dirTo(b, E)
	local cx, cz = b.target.x, b.target.z
	commit(run, b, 3.5, STATE.Special1)
	local function wall(off, w, dur)
		local ox, oz = cx + dz * off, cz - dx * off
		H.strike(run, "press_wall", "line", ox - dx * 50, oz - dz * 50, dur, b.atk, false, b.slot, ox + dx * 50, oz + dz * 50, w)
	end
	wall(30, 25, 1.2)
	wall(-30, 25, 1.2)
	after(run, b, 0.8, function()
		wall(15, 15, 1.3)
		wall(-15, 15, 1.3)
	end)
	after(run, b, 1.9, function() wall(0, 15, 1.2) end)
end

local function stomp(run, b, E)
	local x, z = E.x[b.slot], E.z[b.slot]
	commit(run, b, 2.0)
	H.strike(run, "press_stomp", "circle", x, z, 1.25, b.atk, false, b.slot, 27)
	H.strike(run, "press_wave", "ring", x, z, 1.85, b.atk * 0.8, true, b.slot, 27, 50)
end

local swallowOut = {}
local function swallow(run, b, E)
	b.swallowAt = run.time + ARMOR.every
	commit(run, b, 1.9, STATE.Special2)
	text(run, E.x[b.slot], E.z[b.slot], "덜컹이 흡입 중...")
	after(run, b, 1.6, function()
		local n, eaten = ctx.EnemySim.queryCircle(run, E.x[b.slot], E.z[b.slot], ARMOR.r, swallowOut), 0
		for i = 1, n do
			local s = swallowOut[i]
			if eaten < ARMOR.maxCans and E.alive[s] and E.typeId[s] == CLUNKER then
				eaten += 1
				ctx.EnemySim.remove(run, s, 1)
			end
		end
		b.armor = E.maxHp[b.slot] * (ARMOR.base + ARMOR.perCan * eaten)
		b.armorUntil = run.time + ARMOR.dur
		setState(run, b, STATE.Shielded)
		text(run, E.x[b.slot], E.z[b.slot], "깡통 갑옷!")
	end)
end

----------------------------------------------------------------

-- each picker gets (run, b, E, dist, angry); b.turn alternates patterns so none repeats forever
local pick = {
	lady_clamp = function(run, b, E, d, angry)
		local k = b.turn % 3
		if k == 0 then clawDrop(run, b, E, angry)
		elseif d < 33 then clawSweep(run, b, E)
		elseif k == 1 then clawCharge(run, b, E)
		else clawDrop(run, b, E, angry) end
	end,
	laundry_cyclone = function(run, b, E, d, angry)
		local k = b.turn % 3
		if d > 60 or k == 2 then orbs(run, b, E, angry)
		elseif k == 0 then waves(run, b, E, angry)
		else jets(run, b, E, angry) end
	end,
	napjak = function(run, b, E, d, angry)
		if run.time >= b.swallowAt and b.armor <= 0 then
			swallow(run, b, E)
		elseif b.turn % 2 == 0 then
			press(run, b, E)
		elseif d < 43 then
			stomp(run, b, E)
		else
			orbs(run, b, E, angry)
		end
	end,
}

-- every few seconds: the nearest member, or whoever hurt it most lately
local function retarget(run, b, x, z)
	b.retargetAt = run.time + RETARGET
	local m = H.nearest(run, x, z)
	if run.rng:NextNumber() < 0.5 then
		local top = 0
		for _, o in run.memberList do
			if H.targetable(o) and (b.dmg[o.idx] or 0) > top then
				m, top = o, b.dmg[o.idx]
			end
		end
	end
	for i = 1, #b.dmg do b.dmg[i] *= 0.5 end
	b.target = m
end

function Bosses.step(run, b, E)
	local time, slot = run.time, b.slot
	local x, z = E.x[slot], E.z[slot]

	if time >= b.retargetAt or not b.target or not H.targetable(b.target) then
		retarget(run, b, x, z)
		if not b.target then
			ctx.EnemySim.setIntent(run, slot, "hold")
			return
		end
	end

	if b.broken then
		b.broken = false
		table.clear(b.timers)
		commit(run, b, ARMOR.breakStun, STATE.Stunned)
		weaken(run, b, ARMOR.breakStun, x, z, "갑옷 파괴!")
	elseif b.armor > 0 and time >= b.armorUntil then
		b.armor = 0
		if not b.acting then setState(run, b, STATE.Walk) end
	end

	local i = 1
	while i <= #b.timers do
		local t = b.timers[i]
		if time >= t.at then
			table.remove(b.timers, i)
			t.fn()
		else
			i += 1
		end
	end

	local angry = E.hp[slot] < E.maxHp[slot] * ENRAGE
	if b.acting then
		if time < b.busyUntil then return end
		b.acting = false
		b.readyAt = time + (angry and 1.2 or 2.2)
		b.moveAt = 0
		setState(run, b, b.armor > 0 and STATE.Shielded or STATE.Walk)
	end

	local dx, dz = b.target.x - x, b.target.z - z
	local d = math.sqrt(dx * dx + dz * dz)
	if time >= b.readyAt and d < REACH then
		pick[b.def.id](run, b, E, d, angry)
		b.turn += 1
	elseif time >= b.moveAt then
		b.moveAt = time + 0.25
		ctx.EnemySim.setIntent(run, slot, "goto", b.target.x, b.target.z)
		ctx.EnemySim.setSpeedMul(run, slot, d > 78 and 2.5 or 1) -- do not get lost behind a fast player
	end
end

function Bosses.modifyDamage(run, b, amount, member)
	amount *= b.scale
	if run.time < b.weakUntil then amount *= WEAK_MUL end
	if b.armor > 0 then
		b.armor -= amount
		if b.armor <= 0 then
			b.armor = 0
			b.broken = true
		end
		amount *= ARMOR.taken
	end
	if member and member.idx then b.dmg[member.idx] = (b.dmg[member.idx] or 0) + amount end
	return amount
end

return Bosses
