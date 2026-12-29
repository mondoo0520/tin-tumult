--!nonstrict
-- Weapons (OWNER: WEAPONS): fires every weapon of every targetable member, 20 Hz, server only.
-- Children: Lib (stats, hits, targeting), Patterns (12 firing patterns), Fields (zones, mines, boomerangs, delayed hits).
-- run.weapons holds things already in the world; member.wstate[weaponId] holds each weapon's cooldown and private state.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Defs = require(ReplicatedStorage:WaitForChild("Shared").Defs.Weapons)
local Lib = require(script.Lib)
local Fields = require(script.Fields)
local Patterns = require(script.Patterns)

local Weapons = {}

function Weapons.init(ctx)
	Lib.ctx = ctx
end

-- Created on first use: LevelUp may hand out the starting weapon before our onRunStart.
local function world(run)
	local W = run.weapons
	if not W then
		W = { queue = {}, zones = {}, mines = {}, rangs = {}, active = {}, nextId = 0, stamp = 0 }
		run.weapons = W
	end
	return W
end

local function stateOf(run, member, id)
	local all = member.wstate
	if not all then
		all = {}
		member.wstate = all
	end
	local st = all[id]
	if not st then
		-- short random first delay so equal weapons do not all fire on the same tick
		st = { cd = 0.2 + run.rng:NextNumber() * 0.3 }
		all[id] = st
	end
	return st
end

local function turnOff(run, member, id, st)
	local def = Defs.byId[id]
	local pat = def and Patterns[def.pattern]
	if pat and pat.off then pat.off(run, member, st, id) end
end

local function suspend(run, member)
	world(run).active[member] = nil
	for id, st in member.wstate or {} do turnOff(run, member, id, st) end
end

function Weapons.onRunStart(run)
	world(run)
end

-- Called after every card pick: re-announce orbit/aura visuals and clean up weapons that are gone.
function Weapons.onLoadoutChanged(run, member)
	if run.ended then return end
	world(run)
	for id, st in member.wstate or {} do
		local owned = false
		for _, w in member.weapons do
			if w.id == id then owned = true break end
		end
		if owned then
			st.dirty = true
		else
			turnOff(run, member, id, st)
			member.wstate[id] = nil
		end
	end
end

function Weapons.step(run, dt)
	if not run.enemies then return end
	local active = world(run).active -- members whose weapons ran last tick
	for _, m in run.memberList do
		if Lib.targetable(m) then
			active[m] = true
			Lib.load(m)
			for _, w in m.weapons do
				local def = Defs.byId[w.id]
				if def then
					local L = def.levels[math.clamp(w.level or 1, 1, #def.levels)]
					Patterns[def.pattern].step(run, m, stateOf(run, m, w.id), L, dt, w.id)
				end
			end
		elseif active[m] then
			suspend(run, m)
		end
	end
	Fields.step(run, dt)
end

function Weapons.onMemberLeave(run, member)
	if run.weapons and run.enemies then
		suspend(run, member)
		Fields.dropMember(run, member)
	end
	member.wstate = nil
end

-- Persistent visuals off. Robots are not removed here: EnemySim has already dropped its slots by now.
function Weapons.onRunEnd(run)
	local W = run.weapons
	run.weapons = nil
	for _, m in run.memberList do
		local states = m.wstate
		m.wstate = nil
		for id, st in states or {} do
			local def = Defs.byId[id]
			if def and (def.pattern == "orbit" or def.pattern == "aura") then turnOff(run, m, id, st) end
		end
	end
	if W then
		for _, f in W.mines do Lib.fx(run, "MineEnd", { id = f.id }) end
		for _, f in W.zones do Lib.fx(run, "ZoneEnd", { id = f.id }) end
	end
end

return Weapons
