--!nonstrict
-- Pickups (owner: PLAYER): XP shards, bolts, heals, magnets and crates as plain data. No instances, no client requests.
-- run.pickups = { items = { {id, kind, x, z, value, tier} } (dense), used = {[id]=true}, fly, head, pops, ... }
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local PartDefs = require(Shared.Defs.Parts)

local Pickups = {}

local KIND = { xp = 1, bolt = 2, heal = 3, magnet = 4, crate = 5 }
local XP, BOLT, HEAL, MAGNET, CRATE = 1, 2, 3, 4, 5
local SCAN_TICKS = 2          -- collection check at 10 Hz
local TRAVEL = 0.25           -- seconds between "taken" (client flies it in) and the reward
local MAX_ID = 60000          -- ids travel as u16
local HEAL_CHANCE = 0.014
local MERGE_FROM, MERGE_R2 = 90, 36 -- above this many items, a new shard joins one within 6 studs
local MAGNET_CHANCE = 0.001
local HEAL_VALUE = 20
local BOSS_HEAL_FRAC = 0.3
local MAX_POPS, POPS_PER_TICK = 24, 4

local ctx
local hits = {}

local function newState()
	return { items = {}, used = {}, nextId = 0, tick = 0, fly = {}, head = 1, pops = {} }
end

local function clampPos(v)
	return math.clamp(v, 1, Config.ARENA_SIZE - 1)
end

local function tierOf(kind, value)
	if kind == CRATE then return math.clamp(math.floor(value), 1, 4) end
	if kind == HEAL or kind == MAGNET then return 1 end
	if value < 2 then return 1 elseif value < 5 then return 2 elseif value < 20 then return 3 end
	return 4
end

local function add(run, kind, x, z, value)
	local st = run.pickups
	local id = st.nextId
	repeat id = id % MAX_ID + 1 until not st.used[id]
	st.nextId = id
	st.used[id] = true
	local it = { id = id, kind = kind, x = x, z = z, value = value, tier = tierOf(kind, value) }
	table.insert(st.items, it)
	if ctx.Replication and ctx.Replication.pickupAdd then
		ctx.Replication.pickupAdd(run, id, kind, x, z, it.tier)
	end
	return it
end

-- swap-remove by array index
local function removeAt(run, i, playerIdx)
	local st = run.pickups
	local items = st.items
	local it = items[i]
	items[i] = items[#items]
	items[#items] = nil
	st.used[it.id] = nil
	if ctx.Replication and ctx.Replication.pickupTake then
		ctx.Replication.pickupTake(run, it.id, playerIdx)
	end
	return it
end

local function nearestSame(items, kind, x, z, skip)
	local best, bestD = nil, math.huge
	for i, it in items do
		if it.kind == kind and i ~= skip then
			local d = (it.x - x) ^ 2 + (it.z - z) ^ 2
			if d < bestD then best, bestD = i, d end
		end
	end
	return best, bestD
end

-- adds value to an existing pickup; replaced on the clients when its tier changes
local function mergeInto(run, i, value)
	local it = run.pickups.items[i]
	local total = it.value + value
	if tierOf(it.kind, total) == it.tier then
		it.value = total
	else
		removeAt(run, i, 0)
		add(run, it.kind, it.x, it.z, total)
	end
end

-- frees one place by folding the oldest-looking xp (or bolt) into its nearest neighbour
local function makeRoom(run)
	local items = run.pickups.items
	for _, kind in { XP, BOLT } do
		for i, it in items do
			if it.kind == kind then
				if nearestSame(items, kind, it.x, it.z, i) then
					removeAt(run, i, 0)
					mergeInto(run, nearestSame(items, kind, it.x, it.z), it.value)
					return true
				end
				break
			end
		end
	end
	return false
end

function Pickups.drop(run, kindName: string, x: number, z: number, value: number?)
	local st, kind = run.pickups, KIND[kindName]
	if not st or not kind or run.ended then return end
	value = value or (kind == HEAL and HEAL_VALUE or 1)
	if not (value > 0) then return end
	-- everyone gets the same XP, so it is worth less when a party makes more enemies spawn
	if kind == XP then value /= 1 + Config.COOP.SPAWN_PER_EXTRA * (#run.memberList - 1) end
	x, z = clampPos(x), clampPos(z)
	if kind == XP and #st.items >= MERGE_FROM then
		local i, d2 = nearestSame(st.items, XP, x, z)
		if i and d2 <= MERGE_R2 then
			mergeInto(run, i, value)
			return
		end
	end
	if #st.items >= Config.PICKUP_CAP then
		if kind == XP or kind == BOLT then
			local i = nearestSame(st.items, kind, x, z)
			if i then
				mergeInto(run, i, value)
				return
			end
		end
		if not makeRoom(run) and kind ~= CRATE then return end
	end
	add(run, kind, x, z, value)
end

local function dropAround(run, kind, x, z, value, r)
	local a = run.rng:NextNumber() * math.pi * 2
	Pickups.drop(run, kind, x + math.cos(a) * r, z + math.sin(a) * r, value)
end

function Pickups.onEnemyKilled(run, slot, def, x, z, member)
	local st = run.pickups
	if not st or not def or def.puppet or run.ended then return end
	local e = run.enemies
	local rng = run.rng
	local luckMul = 1 + ((member and member.stats.luck) or 0) / 100
	local xp = def.xp or 0

	if def.boss then
		for _ = 1, 6 do dropAround(run, "xp", x, z, xp / 6, 4 + rng:NextNumber() * 6) end
		dropAround(run, "crate", x, z, 3, 3)
		if ctx.PlayerState and ctx.PlayerState.reviveAll then ctx.PlayerState.reviveAll(run) end
		for _, m in run.memberList do
			if not m.left then
				ctx.LevelUp.addBolts(run, m, def.bolts or 0)
				if ctx.PlayerState then ctx.PlayerState.heal(run, m, m.maxHp * BOSS_HEAL_FRAC) end
			end
		end
		return
	end

	local elite = def.elite or (e and e.elite and e.elite[slot])
	if elite then
		Pickups.drop(run, "xp", x, z, math.max(xp, 10))
		dropAround(run, "bolt", x, z, math.max(def.bolts or 0, 15), 3)
		dropAround(run, "crate", x, z, 1, 3)
	else
		-- Director pays the extra XP of compacted (over-cap) enemies itself
		if xp > 0 then Pickups.drop(run, "xp", x, z, xp) end
		local b = def.bolts or 0
		local n = math.floor(b) + (rng:NextNumber() < b % 1 and 1 or 0)
		if n > 0 then dropAround(run, "bolt", x, z, n, 1.5) end
		local roll = rng:NextNumber()
		if roll < HEAL_CHANCE * luckMul then
			dropAround(run, "heal", x, z, HEAL_VALUE, 2)
		elseif roll < (HEAL_CHANCE + MAGNET_CHANCE) * luckMul then
			dropAround(run, "magnet", x, z, 1, 2)
		end
	end

	-- on-kill parts are queued: this hook may run inside EnemySim.damage
	if member and #st.pops < MAX_POPS then
		for id, count in member.parts do
			local ok = PartDefs.byId[id] and PartDefs.byId[id].onKill
			if ok and rng:NextNumber() < 1 - 1 / (1 + ok.k * count) then
				table.insert(st.pops, { x = x, z = z, member = member, def = ok })
			end
		end
	end
end

local function take(run, i, member)
	local it = removeAt(run, i, member.idx)
	table.insert(run.pickups.fly, { due = run.time + TRAVEL, kind = it.kind, value = it.value, member = member })
end

function Pickups.vacuumAll(run)
	local st = run.pickups
	if not st or run.ended then return end
	for i = #st.items, 1, -1 do
		local it = st.items[i]
		if it.kind == XP then
			local m = ctx.PlayerState.nearestMember(run, it.x, it.z)
			if not m then return end
			take(run, i, m)
		end
	end
end

local function reward(run, f)
	local m = f.member
	if m.left then -- the taker is gone: hand personal rewards to somebody still here
		m = nil
		for _, o in run.memberList do if not o.left then m = o; break end end
		if not m then return end
	end
	if f.kind == XP then
		ctx.LevelUp.addXp(run, f.value)
	elseif f.kind == BOLT then
		for _, o in run.memberList do
			if not o.left then ctx.LevelUp.addBolts(run, o, f.value) end
		end
	elseif f.kind == HEAL then
		ctx.PlayerState.heal(run, m, f.value)
	elseif f.kind == MAGNET then
		Pickups.vacuumAll(run)
	elseif f.kind == CRATE then
		ctx.LevelUp.offer(run, m, "chest", { minRarity = math.clamp(math.floor(f.value), 1, 3) })
	end
end

local function runPops(run, st)
	local sim = ctx.EnemySim
	for _ = 1, math.min(POPS_PER_TICK, #st.pops) do
		local pop = table.remove(st.pops, 1)
		if sim and sim.queryCircle and not pop.member.left then
			local dmg = pop.def.damage * (pop.member.stats.damageMul or 1) * (pop.member.dynDamageMul or 1)
			local n = sim.queryCircle(run, pop.x, pop.z, pop.def.radius, hits) or 0
			for k = 1, n do sim.damage(run, hits[k], dmg, pop.member) end
			if ctx.Replication and ctx.Replication.fx then
				ctx.Replication.fx(run, "Boom", {
					s = "popping_lid", x = math.floor(pop.x * 10) / 10, z = math.floor(pop.z * 10) / 10, r = pop.def.radius,
				})
			end
		end
	end
end

function Pickups.step(run, dt)
	local st = run.pickups
	if not st then return end

	-- rewards that finished travelling (constant delay, so the queue is in order)
	local fly = st.fly
	while fly[st.head] and fly[st.head].due <= run.time + 1e-6 do
		local f = fly[st.head]
		fly[st.head] = nil
		st.head += 1
		reward(run, f)
		if run.ended then return end
	end
	if st.head > 1 and fly[st.head] == nil then
		table.clear(fly)
		st.head = 1
	end

	if #st.pops > 0 then runPops(run, st) end

	st.tick += 1
	if st.tick % SCAN_TICKS ~= 0 then return end
	local targets = ctx.PlayerState.targets(run)
	if #targets == 0 then return end
	local items = st.items
	for i = #items, 1, -1 do
		local it = items[i]
		local best, bestD = nil, math.huge
		for _, m in targets do
			local r = m.stats.pickupRange or Config.PLAYER.BASE_PICKUP_RANGE
			local dx, dz = it.x - m.x, it.z - m.z
			local d = dx * dx + dz * dz
			if d <= r * r and d < bestD and (it.kind ~= HEAL or m.hp < m.maxHp) then best, bestD = m, d end
		end
		if best then take(run, i, best) end
	end
end

function Pickups.init(c)
	ctx = c
end

function Pickups.onRunStart(run)
	run.pickups = newState()
end

function Pickups.onRunEnd(run)
	run.pickups = nil
end

return Pickups
