--!nonstrict
-- PlayerState (owner: PLAYER): hp, armor, shield, i-frames, regen, down / revive / wipe, attribute sync.
-- State: run.ps = { list, dirty, wipe, syncAcc }, member.ps = { shieldUntil, revive, regenAcc, crowdAcc, crowd, speed }
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Curves = require(Shared.Curves)
local CharDefs = require(Shared.Defs.Characters)
local PartDefs = require(Shared.Defs.Parts)

local PlayerState = {}

local P = Config.PLAYER
local SYNC_EVERY = 0.2
local CROWD_EVERY = 0.2
local REVIVE_MAX_TIME = 6      -- each earlier down adds 1 s, up to this
local REVIVE_EXTRA = 0.5       -- extra speed per additional reviver
local REVIVE_DECAY = 0.5       -- progress lost per second (fraction of the bar) when nobody is near
local REVIVE_INVULN = 2
local REVIVE_DY = 14

local ctx
local hits = {} -- reused query buffer

local function rs(run)
	local s = run.ps
	if not s then
		s = { list = {}, dirty = true, wipe = false, syncAcc = 0 }
		run.ps = s
	end
	return s
end

local function ms(member)
	local s = member.ps
	if not s then
		s = { shieldUntil = 0, revive = 0, crowdAcc = 0, crowd = 0, speed = 0 }
		member.ps = s
	end
	return s
end

local function playerFx(run, member, kind)
	if ctx.Replication and ctx.Replication.fx then
		ctx.Replication.fx(run, "PlayerFx", { p = member.idx, kind = kind })
	end
end

function PlayerState.isTargetable(member): boolean
	return member.alive and not member.downed and not member.left
end
local isTargetable = PlayerState.isTargetable

-- A returned array is never changed afterwards: a new one is built when somebody goes down, gets up or leaves.
function PlayerState.targets(run)
	local s = rs(run)
	if s.dirty then
		s.dirty = false
		local list = {}
		for _, m in run.memberList do
			if isTargetable(m) then table.insert(list, m) end
		end
		s.list = list
	end
	return s.list
end

function PlayerState.nearestMember(run, x: number, z: number)
	local best, bestD = nil, math.huge
	for _, m in PlayerState.targets(run) do
		local dx, dz = m.x - x, m.z - z
		local d = dx * dx + dz * dz
		if d < bestD then best, bestD = m, d end
	end
	return best, math.sqrt(bestD)
end

-- stats.maxHp changed: a raise also heals by the same amount
function PlayerState.refreshMax(run, member)
	local new = member.stats.maxHp
	if not new or new == member.maxHp then return end
	local delta = new - member.maxHp
	member.maxHp = new
	if not member.downed then member.hp = math.clamp(member.hp + math.max(0, delta), 1, new) end
end

local function goDown(run, member)
	local s = ms(member)
	member.hp = 0
	member.shield = 0
	member.downed = true
	member.downs += 1
	s.revive = 0
	rs(run).dirty = true
	playerFx(run, member, "down")
	if member.player then member.player:SetAttribute("Downed", true) end
	-- the wipe is settled in step(): damage() may run in the middle of EnemySim's loop
end

local function getUp(run, member)
	local s = ms(member)
	member.downed = false
	member.hp = math.max(1, member.maxHp * P.REVIVE_HP_FRAC)
	s.revive = 0
	rs(run).dirty = true
	PlayerState.setInvuln(run, member, REVIVE_INVULN)
	playerFx(run, member, "revive")
	if member.player then
		member.player:SetAttribute("Downed", false)
		member.player:SetAttribute("ReviveProgress", 0)
	end
end

function PlayerState.damage(run, member, amount: number, info): number
	if run.ended or not isTargetable(member) then return 0 end
	if type(amount) ~= "number" or not (amount > 0) then return 0 end
	if run.time < member.iframeUntil then return 0 end
	local taken = amount * 100 / (100 + math.max(0, member.stats.armor or 0))
	member.iframeUntil = run.time + P.IFRAME
	local left = taken
	if member.shield > 0 then
		local absorbed = math.min(member.shield, left)
		member.shield -= absorbed
		left -= absorbed
	end
	if left <= 0 then
		playerFx(run, member, "shield")
		return taken
	end
	local lost = math.min(left, member.hp)
	member.hp -= left
	if member.hp <= 1e-6 then
		goDown(run, member)
	else
		playerFx(run, member, "hurt")
	end
	return taken - left + lost
end

function PlayerState.heal(run, member, amount: number)
	if not isTargetable(member) or not (amount > 0) then return end
	local before = member.hp
	member.hp = math.min(member.maxHp, before + amount)
	if member.hp - before >= 1 then playerFx(run, member, "heal") end
end

function PlayerState.addShield(run, member, amount: number, dur: number)
	if not isTargetable(member) or not (amount > 0) then return end
	local s = ms(member)
	member.shield = math.min(member.maxHp, member.shield + amount)
	s.shieldUntil = math.max(s.shieldUntil, run.time + (dur or 5))
	playerFx(run, member, "shield")
end

function PlayerState.setInvuln(run, member, dur: number)
	member.iframeUntil = math.max(member.iframeUntil, run.time + dur)
end

-- everybody who is down gets up (boss killed)
function PlayerState.reviveAll(run)
	for _, m in run.memberList do
		if m.downed and not m.left then getUp(run, m) end
	end
end

---------------------------------------------------------------- attributes

function PlayerState.syncAttributes(run, member)
	local p = member.player
	if not p or member.left then return end
	p:SetAttribute("HP", math.ceil(member.hp))
	p:SetAttribute("MaxHP", member.maxHp)
	p:SetAttribute("Shield", math.ceil(member.shield))
	p:SetAttribute("Downed", member.downed)
	p:SetAttribute("ReviveProgress", math.floor(ms(member).revive * 100) / 100)
	p:SetAttribute("RunLevel", member.level)
	p:SetAttribute("XP", math.floor(member.xp * 10) / 10)
	p:SetAttribute("XPNeed", member.xpNeed)
	p:SetAttribute("Bolts", math.floor(member.bolts))
	p:SetAttribute("Kills", member.kills)
	p:SetAttribute("Rerolls", member.rerolls)
end

local LOBBY = {
	HP = P.BASE_HP, MaxHP = P.BASE_HP, Shield = 0, Downed = false, ReviveProgress = 0,
	RunLevel = 1, XP = 0, XPNeed = Curves.runXpNeed(1), Bolts = 0, Kills = 0, Rerolls = 0,
	Loadout = '{"w":[],"m":[],"p":[]}', MoveSpeedMul = 1, JumpMul = 1, ExtraJumps = 0,
}
local function setLobbyValues(player)
	for k, v in LOBBY do player:SetAttribute(k, v) end
end

---------------------------------------------------------------- per tick

local function updateDynamic(run, m, dt)
	local s = ms(m)
	local bonus = 0
	local char = CharDefs.byId[m.charId]
	local passive = char and char.passive
	if passive and passive.crowdRadius then
		s.crowdAcc -= dt
		if s.crowdAcc <= 0 then
			s.crowdAcc = CROWD_EVERY
			local n = 0
			if ctx.EnemySim and ctx.EnemySim.queryCircle then
				n = ctx.EnemySim.queryCircle(run, m.x, m.z, passive.crowdRadius, hits) or 0
			end
			s.crowd = math.min(passive.crowdMax, math.floor(n / passive.crowdPer) * passive.crowdStep)
		end
		bonus += s.crowd
	end
	if passive and passive.speedMax then
		-- smoothed, so one physics spike does not count as speed
		s.speed += (m.speed - s.speed) * math.min(1, dt * 6)
		local base = Config.MOVE.RUN_SPEED
		bonus += passive.speedMax * math.clamp((s.speed - base) / (passive.speedFull - base), 0, 1)
	end
	if m.airborne then
		for id, count in m.parts do
			local dyn = PartDefs.byId[id] and PartDefs.byId[id].dyn
			if dyn and dyn.airDamage then bonus += dyn.airDamage * count end
		end
	end
	m.dynDamageMul = 1 + bonus
end

local function updateRevive(run, m, dt)
	local s = ms(m)
	local count, best, nearest, nearestD = 0, 0, nil, math.huge
	local r2 = P.REVIVE_RADIUS * P.REVIVE_RADIUS
	for _, o in run.memberList do
		if o ~= m and isTargetable(o) then
			local dx, dz = o.x - m.x, o.z - m.z
			local d = dx * dx + dz * dz
			if d <= r2 and math.abs(o.y - m.y) <= REVIVE_DY then
				count += 1
				best = math.max(best, o.stats.reviveSpeedMul or 1)
				if d < nearestD then nearest, nearestD = o, d end
			end
		end
	end
	if count == 0 then
		s.revive = math.max(0, s.revive - REVIVE_DECAY * dt)
		return
	end
	local need = math.min(REVIVE_MAX_TIME, P.REVIVE_TIME + math.max(0, m.downs - 1))
	s.revive += dt * (best + REVIVE_EXTRA * (count - 1)) / need
	if s.revive >= 1 - 1e-6 then
		nearest.revives += 1
		getUp(run, m)
	end
end

function PlayerState.step(run, dt)
	local s = rs(run)
	local standing, present = 0, 0
	for _, m in run.memberList do
		if not m.left then
			present += 1
			PlayerState.refreshMax(run, m)
			if m.downed then
				updateRevive(run, m, dt)
			else
				if m.hp < m.maxHp and (m.stats.regen or 0) > 0 then
					m.hp = math.min(m.maxHp, m.hp + m.stats.regen * dt)
				end
				if m.shield > 0 and run.time >= ms(m).shieldUntil then m.shield = 0 end
			end
			updateDynamic(run, m, dt)
			if not m.downed then standing += 1 end
		end
	end

	local wiped = present > 0 and standing == 0
	s.syncAcc += dt
	if s.syncAcc >= SYNC_EVERY - 1e-6 or wiped then
		s.syncAcc = 0
		for _, m in run.memberList do PlayerState.syncAttributes(run, m) end
	end
	if wiped then ctx.RunHost.endRun(run, "Wipe") end
end

---------------------------------------------------------------- hooks

function PlayerState.init(c)
	ctx = c
	Players.PlayerAdded:Connect(setLobbyValues)
	for _, p in Players:GetPlayers() do setLobbyValues(p) end
end

function PlayerState.onRunStart(run)
	rs(run)
	for _, m in run.memberList do
		ms(m)
		m.maxHp = m.stats.maxHp or P.BASE_HP
		m.hp = m.maxHp
		m.dynDamageMul = 1
		PlayerState.syncAttributes(run, m)
	end
end

function PlayerState.onMemberLeave(run, member)
	rs(run).dirty = true
	if member.player then setLobbyValues(member.player) end
end

function PlayerState.onRunEnd(run)
	for _, m in run.memberList do
		if not m.left and m.player then setLobbyValues(m.player) end
	end
	-- run.ps stays: late calls (targets, isTargetable) during the other onRunEnd hooks remain safe
end

return PlayerState
