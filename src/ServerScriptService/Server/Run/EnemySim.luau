--!native
--!optimize 2
--!nonstrict
-- Enemy simulation (owner: ENEMY). Enemies are plain numbers in flat arrays, run.enemies; no Instances.
-- Arrays are indexed by slot (1..Config.ENEMY_SLOTS). e.list[1..e.n] is the dense list of live enemies,
-- e.puppetList[1..e.puppetN] the server-moved visuals. The 2D grid is kept up to date on every spawn,
-- move and removal, so queries are exact at any point of the tick.
--
-- Ranges in queries count the body: an enemy is inside r when (centre distance - its radius) <= r.
-- A dead slot keeps its data and is not reused for about a second, so kill hooks and late packets are safe.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Heightfield = require(Shared.Heightfield)
local EnemyDefs = require(Shared.Defs.Enemies)

local clamp, sqrt, atan2, min, max = math.clamp, math.sqrt, math.atan2, math.min, math.max
local huge = math.huge

local EnemySim = {}

local SLOTS = Config.ENEMY_SLOTS
local LO, HI = Config.ARENA_MARGIN, Config.ARENA_SIZE - Config.ARENA_MARGIN
local QUARANTINE = Config.TICK_HZ       -- ticks before a dead slot is reused
local CELL, DIM = 12, Config.ARENA_SIZE // 12
local GRID_RADIUS = 6                   -- bigger bodies (bosses) live in e.big instead of the grid
local SEPARATION = 3                    -- push speed per stud of overlap
local NEIGHBOURS = 16                   -- bodies checked per cell, bounds the cost of a packed crowd
local BLOCKED = 2                       -- how fast a body in front takes away the urge to push on
local KB_STEP = 0.4                     -- share of the remaining knockback applied per tick
local KB_MAX = 24                       -- studs of pending knockback
local BOSS_MIN_SLOW = 0.8
local ROOT_HEIGHT = 3                   -- HumanoidRootPart centre above the feet
local TOP_TOLERANCE = 0.5               -- feet this far above an enemy's top still get hit (slopes)

local STATE = EnemyDefs.STATE
local WALK, STUNNED, HIDDEN = STATE.Walk, STATE.Stunned, STATE.Hidden
local CHASE, HOLD, DASH, GOTO, FLEE = 1, 2, 3, 4, 5
local MODES = { chase = CHASE, hold = HOLD, dash = DASH, ["goto"] = GOTO, flee = FLEE }
local KILL_HOOKS = { "Pickups", "Director", "Weapons", "EnemyAI" }

local ctx
local bakedHf          -- shared by all runs once start() is done
local flatHf = Heightfield.flat(Config.HF_N, Config.HF_CELL)
local serverAlive = 0  -- live enemies over all runs, for Config.SERVER_ENEMY_CAP

-- scratch, never kept across calls
local cand: { number } = table.create(SLOTS, 0)
local tx: { number }, tz: { number } = table.create(4, 0), table.create(4, 0)

local hookErrors = 0
local function hookFailed(name, err)
	hookErrors += 1
	if hookErrors <= 5 or hookErrors % 200 == 0 then
		warn(("[EnemySim] %s failed (x%d): %s"):format(name, hookErrors, tostring(err)))
	end
end

local function finite(v): boolean
	return type(v) == "number" and v == v and v < huge and v > -huge
end

---------------------------------------------------------------- state

local function newState()
	local function nums() return table.create(SLOTS, 0) end
	local function bools() return table.create(SLOTS, false) end
	local e = {
		-- public, read-only for other modules
		alive = bools(), typeId = nums(), x = nums(), z = nums(), yaw = nums(), hp = nums(), maxHp = nums(),
		radius = nums(), state = nums(), elite = bools(), puppet = bools(),
		def = {} :: { [number]: any },
		-- private
		vx = nums(), vz = nums(), speed = nums(), contact = nums(),
		speedMul = nums(), slowMul = nums(), slowUntil = nums(), stunUntil = nums(), stunShown = bools(),
		kbx = nums(), kbz = nums(),
		intent = nums(), ia = nums(), ib = nums(), fresh = bools(), noDrop = bools(),
		list = nums(), at = nums(), n = 0,              -- dense lists; at[slot] = position in its list
		puppetList = table.create(Config.PUPPET_CAP, 0), puppetN = 0,
		head = table.create(DIM * DIM, 0), nxt = nums(), prv = nums(), cell = nums(), -- cell 0 = not in grid
		big = {} :: { number },
		free = nums(), freeAt = nums(), freeFirst = 1, freeN = SLOTS, -- FIFO ring of free slots
		closed = false,
	}
	for i = 1, SLOTS do e.free[i] = i end
	return e
end

local function takeSlot(e, tick: number, force: boolean): number?
	if e.freeN == 0 then return nil end
	local f = e.freeFirst
	if e.freeAt[f] > tick and not force then return nil end
	e.freeFirst = f % SLOTS + 1
	e.freeN -= 1
	return e.free[f]
end

local function giveSlot(e, slot: number, tick: number)
	local k = (e.freeFirst + e.freeN - 1) % SLOTS + 1
	e.free[k] = slot
	e.freeAt[k] = tick + QUARANTINE
	e.freeN += 1
end

local function cellOf(x: number, z: number): number
	return clamp(x // CELL, 0, DIM - 1) + clamp(z // CELL, 0, DIM - 1) * DIM + 1
end

local function link(e, i: number, c: number)
	local h = e.head[c]
	e.nxt[i], e.prv[i], e.cell[i] = h, 0, c
	if h ~= 0 then e.prv[h] = i end
	e.head[c] = i
end

local function unlink(e, i: number)
	local c = e.cell[i]
	if c == 0 then return end
	local p, q = e.prv[i], e.nxt[i]
	if p ~= 0 then e.nxt[p] = q else e.head[c] = q end
	if q ~= 0 then e.prv[q] = p end
	e.cell[i] = 0
end

-- Fills cand with every enemy whose body may touch the box; callers do the exact test.
local function gather(e, x0: number, z0: number, x1: number, z1: number): number
	local cx0, cx1 = clamp((x0 - GRID_RADIUS) // CELL, 0, DIM - 1), clamp((x1 + GRID_RADIUS) // CELL, 0, DIM - 1)
	local cz0, cz1 = clamp((z0 - GRID_RADIUS) // CELL, 0, DIM - 1), clamp((z1 + GRID_RADIUS) // CELL, 0, DIM - 1)
	local total: number = e.n
	if (cx1 - cx0 + 1) * (cz1 - cz0 + 1) >= total then
		table.move(e.list, 1, total, 1, cand)
		return total
	end
	local head: { number }, nxt: { number } = e.head, e.nxt
	local n = 0
	for cz = cz0, cz1 do
		for cx = cx0, cx1 do
			local i = head[cx + cz * DIM + 1]
			while i ~= 0 do
				n += 1
				cand[n] = i
				i = nxt[i]
			end
		end
	end
	for _, i in e.big do
		n += 1
		cand[n] = i
	end
	return n
end

---------------------------------------------------------------- lifecycle

function EnemySim.init(c)
	ctx = c
end

function EnemySim.start()
	local hf, hits = Heightfield.bakeFromTerrain(Config.slotOrigin(1))
	bakedHf = if hits > 0 then hf else flatHf
end

function EnemySim.onRunStart(run)
	run.enemies = newState()
	run.hf = bakedHf or flatHf
end

-- The arrays stay in place but empty, so a module that is still mid-step reads "nobody there".
function EnemySim.onRunEnd(run)
	local e = run.enemies
	if not e or e.closed then return end
	serverAlive -= e.n
	e.closed = true
	e.n, e.puppetN = 0, 0
	table.clear(e.alive)
	table.clear(e.big)
	table.clear(e.cell)
	table.clear(e.def)
	for c = 1, DIM * DIM do e.head[c] = 0 end
end

local function put(run, e, slot: number, def, x: number, z: number)
	e.alive[slot] = true
	e.typeId[slot] = def.typeId
	e.def[slot] = def
	e.x[slot], e.z[slot], e.yaw[slot] = x, z, 0
	e.radius[slot] = def.radius
	e.state[slot] = WALK
	e.vx[slot], e.vz[slot], e.kbx[slot], e.kbz[slot] = 0, 0, 0, 0
	e.speed[slot], e.contact[slot] = def.speed or 0, def.contact or 0
	e.speedMul[slot], e.slowMul[slot], e.slowUntil[slot], e.stunUntil[slot] = 1, 1, 0, 0
	e.stunShown[slot] = false
	e.intent[slot], e.ia[slot], e.ib[slot] = CHASE, 0, 0
	e.fresh[slot] = true
end

-- opts: hpMul?, hp?, elite?, noDrop? (no Pickups hook on death), force? (ignore the caps, for bosses)
function EnemySim.spawn(run, typeId, x, z, opts): number?
	local e = run.enemies
	local def = EnemyDefs.byType[typeId]
	if not e or e.closed or not def or not finite(x) or not finite(z) then return nil end
	if def.puppet then return EnemySim.spawnPuppet(run, typeId, x, z) end
	local force = opts ~= nil and opts.force == true
	if not force then
		local cap = Config.ENEMY_CAP[clamp(#run.memberList, 1, #Config.ENEMY_CAP)]
		if e.n >= cap or serverAlive >= Config.SERVER_ENEMY_CAP then return nil end
	end
	local slot = takeSlot(e, run.tick, force)
	if not slot then return nil end

	x, z = clamp(x, LO, HI), clamp(z, LO, HI)
	put(run, e, slot, def, x, z)
	local hp = (opts and opts.hp) or def.hp * run.enemyHpMul * ((opts and opts.hpMul) or 1)
	e.hp[slot], e.maxHp[slot] = hp, hp
	e.elite[slot] = def.elite == true or (opts ~= nil and opts.elite == true)
	e.noDrop[slot] = opts ~= nil and opts.noDrop == true
	e.puppet[slot] = false
	e.n += 1
	e.list[e.n], e.at[slot] = slot, e.n
	serverAlive += 1
	if def.radius > GRID_RADIUS then
		e.cell[slot] = 0
		table.insert(e.big, slot)
	else
		link(e, slot, cellOf(x, z))
	end
	ctx.Replication.enemySpawn(run, slot, typeId, x, z)
	return slot
end

function EnemySim.spawnPuppet(run, typeId, x, z, yaw): number?
	local e = run.enemies
	local def = EnemyDefs.byType[typeId]
	if not e or e.closed or not def or not finite(x) or not finite(z) then return nil end
	if e.puppetN >= Config.PUPPET_CAP then return nil end
	local slot = takeSlot(e, run.tick, false)
	if not slot then return nil end
	put(run, e, slot, def, x, z)
	e.yaw[slot] = yaw or 0
	e.hp[slot], e.maxHp[slot] = 1, 1
	e.elite[slot], e.noDrop[slot], e.puppet[slot] = false, true, true
	e.cell[slot] = 0
	e.puppetN += 1
	e.puppetList[e.puppetN], e.at[slot] = slot, e.puppetN
	ctx.Replication.enemySpawn(run, slot, typeId, x, z)
	return slot
end

-- Without yaw the puppet faces the way it moved.
function EnemySim.movePuppet(run, slot, x, z, yaw)
	local e = run.enemies
	if not e or not e.alive[slot] or not e.puppet[slot] or not finite(x) or not finite(z) then return end
	if yaw then
		e.yaw[slot] = yaw
	else
		local dx, dz = x - e.x[slot], z - e.z[slot]
		if dx * dx + dz * dz > 1e-4 then e.yaw[slot] = atan2(dx, dz) end
	end
	e.x[slot], e.z[slot] = x, z
end

-- takes the slot out of every live structure; the per-slot data stays readable
local function detach(run, e, slot: number)
	e.alive[slot] = false
	local k = e.at[slot]
	if e.puppet[slot] then
		local last = e.puppetList[e.puppetN]
		e.puppetList[k], e.at[last] = last, k
		e.puppetN -= 1
	else
		local last = e.list[e.n]
		e.list[k], e.at[last] = last, k
		e.n -= 1
		serverAlive -= 1
		if e.cell[slot] ~= 0 then
			unlink(e, slot)
		else
			local b = table.find(e.big, slot)
			if b then table.remove(e.big, b) end
		end
	end
	giveSlot(e, slot, run.tick)
end

-- cause: 1 vanished (default), 2 blew itself up
function EnemySim.remove(run, slot, cause)
	local e = run.enemies
	if not e or not e.alive[slot] then return end
	detach(run, e, slot)
	ctx.Replication.enemyDie(run, slot, cause or 1)
end

function EnemySim.count(run): number
	local e = run.enemies
	return if e then e.n else 0
end

---------------------------------------------------------------- damage and status

function EnemySim.damage(run, slot, amount, member, opts): boolean
	local e = run.enemies
	if not e or not e.alive[slot] or e.puppet[slot] or not finite(amount) then return false end

	local ai = ctx.EnemyAI
	local modify = ai and ai.modifyDamage
	if modify then
		local ok, v = pcall(modify, run, slot, amount, member, opts)
		if not ok then
			hookFailed("EnemyAI.modifyDamage", v)
		elseif finite(v) then
			amount = v
		end
		if not e.alive[slot] then return false end -- the hook may have removed it
	end
	if amount <= 0 then return false end

	local hp = e.hp[slot]
	if member then member.damage += min(amount, hp) end
	if not (opts and opts.silent) then
		ctx.Replication.hit(run, slot, amount, opts ~= nil and opts.crit == true)
	end

	if amount < hp then
		e.hp[slot] = hp - amount
		if opts and opts.kbDist then
			EnemySim.knockback(run, slot, opts.kbX or 0, opts.kbZ or 0, opts.kbDist)
		end
		return false
	end

	e.hp[slot] = 0
	run.kills += 1
	if member then member.kills += 1 end
	local def, x, z = e.def[slot], e.x[slot], e.z[slot]
	detach(run, e, slot) -- first, so hooks that deal damage cannot kill it twice
	ctx.Replication.enemyDie(run, slot, 0)
	for _, name in KILL_HOOKS do
		local m = ctx[name]
		local hook = m and m.onEnemyKilled
		if hook and not (name == "Pickups" and e.noDrop[slot]) then
			local ok, err = pcall(hook, run, slot, def, x, z, member)
			if not ok then hookFailed(name .. ".onEnemyKilled", err) end
		end
	end
	return true
end

-- dist studs in total, eased out over a few ticks
function EnemySim.knockback(run, slot, dirX, dirZ, dist)
	local e = run.enemies
	if not e or not e.alive[slot] or e.puppet[slot] then return end
	local push = dist * (1 - (e.def[slot].kbResist or 0))
	local len = sqrt(dirX * dirX + dirZ * dirZ)
	if not (push > 0) or not (len > 1e-6) then return end
	local kx, kz = e.kbx[slot] + dirX / len * push, e.kbz[slot] + dirZ / len * push
	local k = sqrt(kx * kx + kz * kz)
	if k > KB_MAX then
		kx *= KB_MAX / k
		kz *= KB_MAX / k
	end
	e.kbx[slot], e.kbz[slot] = kx, kz
end

-- The strongest running slow wins; a weaker one is ignored until that ends.
-- Bosses are never slowed below BOSS_MIN_SLOW and cannot be stunned; elites shake both off twice as fast.
function EnemySim.slow(run, slot, factor, dur)
	local e = run.enemies
	if not e or not e.alive[slot] or e.puppet[slot] then return end
	if e.def[slot].boss then
		factor = max(factor, BOSS_MIN_SLOW)
	elseif e.elite[slot] then
		dur *= 0.5
	end
	local now = run.time
	if e.slowUntil[slot] <= now or factor < e.slowMul[slot] then
		e.slowMul[slot], e.slowUntil[slot] = max(factor, 0), now + dur
	elseif factor == e.slowMul[slot] then
		e.slowUntil[slot] = max(e.slowUntil[slot], now + dur)
	end
end

function EnemySim.stun(run, slot, dur)
	local e = run.enemies
	if not e or not e.alive[slot] or e.puppet[slot] or not (dur > 0) then return end
	if e.def[slot].boss then return end
	if e.elite[slot] then dur *= 0.5 end
	e.stunUntil[slot] = max(e.stunUntil[slot], run.time + dur)
	if e.state[slot] == WALK then
		e.state[slot] = STUNNED
		e.stunShown[slot] = true
	end
end

-- "hold" faces the nearest player while state is Walk and keeps its yaw in any other state (so a wind-up
-- stays aimed). "hold" with a = yaw fixes the facing. "dash" moves at def.speed * setSpeedMul.
function EnemySim.setIntent(run, slot, mode, a, b)
	local e = run.enemies
	if not e or not e.alive[slot] or e.puppet[slot] then return end
	local m = MODES[mode] or CHASE
	if m == DASH then
		local dx, dz = a or 0, b or 0
		local len = sqrt(dx * dx + dz * dz)
		if len > 1e-6 then
			a, b = dx / len, dz / len
		else
			a, b = math.sin(e.yaw[slot]), math.cos(e.yaw[slot])
		end
	elseif m == GOTO then
		a, b = clamp(a or e.x[slot], LO, HI), clamp(b or e.z[slot], LO, HI)
	elseif m == HOLD then
		if a then e.yaw[slot] = a end
		a, b = if a then 1 else 0, 0
	end
	if e.intent[slot] ~= m then e.fresh[slot] = true end
	e.intent[slot], e.ia[slot], e.ib[slot] = m, a or 0, b or 0
end

function EnemySim.setState(run, slot, state)
	local e = run.enemies
	if not e or not e.alive[slot] then return end
	e.state[slot] = state
	e.stunShown[slot] = false
end

function EnemySim.setSpeedMul(run, slot, mul)
	local e = run.enemies
	if not e or not e.alive[slot] then return end
	e.speedMul[slot] = mul
end

---------------------------------------------------------------- queries (puppets are never returned)

function EnemySim.queryCircle(run, x, z, r, out): number
	local e = run.enemies
	if not e then return 0 end
	local px: { number }, pz: { number }, rad: { number } = e.x, e.z, e.radius
	local n = 0
	for k = 1, gather(e, x - r, z - r, x + r, z + r) do
		local i = cand[k]
		local dx, dz, reach = px[i] - x, pz[i] - z, r + rad[i]
		if dx * dx + dz * dz <= reach * reach then
			n += 1
			out[n] = i
		end
	end
	out[n + 1] = nil
	return n
end

function EnemySim.queryCone(run, x, z, dirX, dirZ, len, halfAngle, out): number
	local e = run.enemies
	if not e then return 0 end
	local px: { number }, pz: { number }, rad: { number } = e.x, e.z, e.radius
	local n = 0
	for k = 1, gather(e, x - len, z - len, x + len, z + len) do
		local i = cand[k]
		local dx, dz, r = px[i] - x, pz[i] - z, rad[i]
		local d2, reach = dx * dx + dz * dz, len + r
		if d2 <= reach * reach then
			local hit = d2 <= r * r
			if not hit then
				local off = atan2(math.abs(dx * dirZ - dz * dirX), dx * dirX + dz * dirZ)
				hit = off <= halfAngle + math.asin(min(1, r / sqrt(d2)))
			end
			if hit then
				n += 1
				out[n] = i
			end
		end
	end
	out[n + 1] = nil
	return n
end

function EnemySim.queryLine(run, x1, z1, x2, z2, halfWidth, out): number
	local e = run.enemies
	if not e then return 0 end
	local px: { number }, pz: { number }, rad: { number } = e.x, e.z, e.radius
	local lx, lz = x2 - x1, z2 - z1
	local inv = 1 / max(lx * lx + lz * lz, 1e-9)
	local n = 0
	local total = gather(e, min(x1, x2) - halfWidth, min(z1, z2) - halfWidth, max(x1, x2) + halfWidth, max(z1, z2) + halfWidth)
	for k = 1, total do
		local i = cand[k]
		local ax, az = px[i] - x1, pz[i] - z1
		local t = clamp((ax * lx + az * lz) * inv, 0, 1)
		local dx, dz, reach = ax - lx * t, az - lz * t, halfWidth + rad[i]
		if dx * dx + dz * dz <= reach * reach then
			n += 1
			out[n] = i
		end
	end
	out[n + 1] = nil
	return n
end

-- Closest body edge wins; the returned dist is between centres.
function EnemySim.nearest(run, x, z, maxR): (number?, number)
	local e = run.enemies
	if not e then return nil, huge end
	local px: { number }, pz: { number }, rad: { number }, list: { number } = e.x, e.z, e.radius, e.list
	local best, bestGap, bestDist = nil, maxR or huge, huge
	for k = 1, e.n do
		local i = list[k]
		local dx, dz = px[i] - x, pz[i] - z
		local d = sqrt(dx * dx + dz * dz)
		if d - rad[i] <= bestGap then
			best, bestGap, bestDist = i, d - rad[i], d
		end
	end
	return best, bestDist
end

function EnemySim.toughest(run, x, z, maxR): number?
	local e = run.enemies
	if not e then return nil end
	local px: { number }, pz: { number }, rad: { number }, hp: { number } = e.x, e.z, e.radius, e.hp
	local list: { number } = e.list
	local best, bestHp = nil, -1
	for k = 1, e.n do
		local i = list[k]
		if hp[i] > bestHp then
			local dx, dz, reach = px[i] - x, pz[i] - z, maxR + rad[i]
			if dx * dx + dz * dz <= reach * reach then best, bestHp = i, hp[i] end
		end
	end
	return best
end

local picks: { number } = table.create(SLOTS, 0)

-- Approximate: tries up to about 24 enemies in range as the centre. Returns x, z, 0 when nobody is in range.
function EnemySim.densest(run, x, z, maxR, r): (number, number, number)
	local e = run.enemies
	if not e then return x, z, 0 end
	local px: { number }, pz: { number }, rad: { number }, list: { number } = e.x, e.z, e.radius, e.list
	local inRange = 0
	for k = 1, e.n do
		local i = list[k]
		local dx, dz = px[i] - x, pz[i] - z
		if dx * dx + dz * dz <= maxR * maxR then
			inRange += 1
			picks[inRange] = i
		end
	end
	local bx, bz, bestCount = x, z, 0
	for p = 1, inRange, max(1, inRange // 24) do
		local cx, cz = px[picks[p]], pz[picks[p]]
		local count = 0
		for k = 1, gather(e, cx - r, cz - r, cx + r, cz + r) do
			local i = cand[k]
			local dx, dz, reach = px[i] - cx, pz[i] - cz, r + rad[i]
			if dx * dx + dz * dz <= reach * reach then count += 1 end
		end
		if count > bestCount then bx, bz, bestCount = cx, cz, count end
	end
	return bx, bz, bestCount
end

---------------------------------------------------------------- tick

local fallbackTargets = {}
local function targetsOf(run)
	local ps = ctx.PlayerState
	if ps and ps.targets then
		local list = ps.targets(run)
		if list then return list end
	end
	table.clear(fallbackTargets)
	for _, m in run.memberList do
		if m.alive and not m.downed and not m.left then table.insert(fallbackTargets, m) end
	end
	return fallbackTargets
end

local function moveAll(run, e, dt: number, targetCount: number)
	local px: { number }, pz: { number }, yaw: { number }, rad: { number } = e.x, e.z, e.yaw, e.radius
	local vx: { number }, vz: { number }, kbx: { number }, kbz: { number } = e.vx, e.vz, e.kbx, e.kbz
	local state: { number }, intent: { number }, cell: { number } = e.state, e.intent, e.cell
	local head: { number }, nxt: { number }, list: { number } = e.head, e.nxt, e.list
	local fresh, stunUntil: { number } = e.fresh, e.stunUntil
	local now: number, speedAll: number, half: number = run.time, run.enemySpeedMul, run.tick % 2

	for k = 1, e.n do
		local i = list[k]
		local x, z = px[i], pz[i]
		if stunUntil[i] <= now then
			if e.stunShown[i] then
				e.stunShown[i] = false
				state[i] = WALK
			end
			local sp = e.speed[i] * speedAll * e.speedMul[i]
			if e.slowUntil[i] > now then sp *= e.slowMul[i] end
			local mode = intent[i]

			if mode == DASH then
				local dx, dz = e.ia[i], e.ib[i]
				vx[i], vz[i] = dx * sp, dz * sp
				yaw[i] = atan2(dx, dz)
			elseif mode == GOTO then
				local dx, dz = e.ia[i] - x, e.ib[i] - z
				local d = sqrt(dx * dx + dz * dz)
				if d > 0.05 then
					local s = min(sp, d / dt) / d
					vx[i], vz[i] = dx * s, dz * s
					yaw[i] = atan2(dx, dz)
				else
					vx[i], vz[i] = 0, 0
				end
			elseif i % 2 == half or fresh[i] then -- chase, flee, hold: 10 Hz each
				fresh[i] = false
				local best, bx, bz = huge, 0, 0
				for p = 1, targetCount do
					local dx, dz = tx[p] - x, tz[p] - z
					local d2 = dx * dx + dz * dz
					if d2 < best then best, bx, bz = d2, dx, dz end
				end
				if mode == HOLD then
					vx[i], vz[i] = 0, 0
					if best < huge and e.ia[i] == 0 and state[i] == WALK then yaw[i] = atan2(bx, bz) end
				else
					-- separation: own cell and the three cells nearest to this corner
					local sx, sz, r = 0, 0, rad[i]
					if cell[i] ~= 0 then
						local cx0, cz0 = clamp(x // CELL, 0, DIM - 1), clamp(z // CELL, 0, DIM - 1)
						local ox = if x % CELL < CELL / 2 then -1 else 1
						local oz = if z % CELL < CELL / 2 then -1 else 1
						for q = 0, 3 do
							local cx, cz = cx0 + (q % 2) * ox, cz0 + (q // 2) * oz
							if cx >= 0 and cx < DIM and cz >= 0 and cz < DIM then
								local j, left = head[cx + cz * DIM + 1], NEIGHBOURS
								while j ~= 0 and left > 0 do
									if j ~= i then
										local dx, dz, gap = x - px[j], z - pz[j], (r + rad[j]) * 0.9
										local d2 = dx * dx + dz * dz
										if d2 < gap * gap then
											if d2 < 0.01 then -- stacked: leave in a per-slot direction
												dx, dz, d2 = math.sin(i * 2.4) * 0.1, math.cos(i * 2.4) * 0.1, 0.01
											end
											local d = sqrt(d2)
											local w = (gap - d) / d * min(2, rad[j] / r) -- big bodies shove small ones
											sx += dx * w
											sz += dz * w
										end
										left -= 1
									end
									j = nxt[j]
								end
							end
						end
					end
					local wx, wz = sx * SEPARATION, sz * SEPARATION
					if best < huge then
						local d = sqrt(best)
						if d > 1e-3 then
							local s = sp / d
							if mode == FLEE then
								wx -= bx * s
								wz -= bz * s
								yaw[i] = atan2(-bx, -bz)
							else
								-- queue up behind the crowd instead of piling into it
								local back = -(sx * bx + sz * bz) / d
								if back > 0 then s *= max(0, 1 - back * BLOCKED) end
								if d > r + 0.5 then -- stop just inside contact range
									wx += bx * s
									wz += bz * s
								end
								yaw[i] = atan2(bx, bz)
							end
						end
					end
					local v2, vmax = wx * wx + wz * wz, sp * 1.33
					if v2 > vmax * vmax then
						local s = vmax / sqrt(v2)
						wx *= s
						wz *= s
					end
					vx[i], vz[i] = wx, wz
				end
			end
			x += vx[i] * dt
			z += vz[i] * dt
		end

		local kx, kz = kbx[i], kbz[i]
		if kx ~= 0 or kz ~= 0 then
			if kx * kx + kz * kz < 0.04 then
				x += kx
				z += kz
				kbx[i], kbz[i] = 0, 0
			else
				x += kx * KB_STEP
				z += kz * KB_STEP
				kbx[i], kbz[i] = kx * (1 - KB_STEP), kz * (1 - KB_STEP)
			end
		end

		x, z = clamp(x, LO, HI), clamp(z, LO, HI)
		px[i], pz[i] = x, z
		local c = cell[i]
		if c ~= 0 then
			local c2 = cellOf(x, z)
			if c2 ~= c then
				unlink(e, i)
				link(e, i, c2)
			end
		end
	end
end

local function contactDamage(run, e, targets)
	local ps = ctx.PlayerState
	if not ps or not ps.damage then return end
	local pad = Config.PLAYER.CONTACT_PAD
	for t = #targets, 1, -1 do -- backwards: the list may shrink when someone goes down
		local m = targets[t]
		if m and m.iframeUntil <= run.time then
			-- one hit starts the i-frames, so only the hardest hitter in reach counts
			local x, z = m.x, m.z
			local feet = m.y - ROOT_HEIGHT - TOP_TOLERANCE
			local worst, worstSlot = 0, 0
			for k = 1, gather(e, x - pad, z - pad, x + pad, z + pad) do
				local i = cand[k]
				if e.contact[i] > worst and e.state[i] ~= HIDDEN then
					local dx, dz, reach = e.x[i] - x, e.z[i] - z, e.radius[i] + pad
					if dx * dx + dz * dz <= reach * reach then
						-- hopping over an enemy is safe; a taller one behind it can still hit
						local size = e.def[i].size
						if feet <= run.hf:sample(e.x[i], e.z[i]) + (if size then size.Y else 4) then
							worst, worstSlot = e.contact[i], i
						end
					end
				end
			end
			if worst > 0 then
				ps.damage(run, m, worst * run.enemyDmgMul, { slot = worstSlot })
				if run.ended then return end
			end
		end
	end
end

function EnemySim.step(run, dt)
	local e = run.enemies
	if not e or e.closed or e.n == 0 then return end
	local targets = targetsOf(run)
	for k, m in targets do tx[k], tz[k] = m.x, m.z end
	debug.profilebegin("EnemySim")
	moveAll(run, e, dt, #targets)
	debug.profileend()
	contactDamage(run, e, targets)
end

return EnemySim
