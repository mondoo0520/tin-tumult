--!nonstrict
-- RunHost (owner: lead): arena slots, run lifecycle, the fixed 20 Hz step loop, results.
-- Everything a run needs lives on the `run` table; each Run module keeps its state under its own key.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Curves = require(Shared.Curves)
local Net = require(Shared.Net)
local Signal = require(Shared.Util.Signal)
local CharDefs = require(Shared.Defs.Characters)

local RunHost = {}
RunHost.timeScale = 1
RunHost.RunStarted = Signal.new() -- (run)
RunHost.RunEnded = Signal.new()   -- (run, reason)

local DT = Config.DT
-- order of step(run, dt) inside one sim tick; Replication.step runs after these, every tick
local STEP_ORDER = { "Director", "EnemyAI", "EnemySim", "Weapons", "Pickups", "PlayerState", "Interactables", "LevelUp" }
-- order of onRunStart / onRunEnd / onMemberLeave
local HOOK_ORDER = { "Replication", "EnemySim", "LevelUp", "PlayerState", "Weapons", "Pickups", "Interactables", "EnemyAI", "Director" }

local ctx
local runs = {}      -- [id] = run
local runOf = {}     -- [Player] = run
local slotBusy = {}  -- [slot] = run
local nextId, nextEpoch = 0, 0
local runsFolder

local errCount = {}
local function call(name, fn, ...)
	local m = ctx and ctx[name]
	local f = m and m[fn]
	if type(f) ~= "function" then return nil end
	local ok, a, b = xpcall(f, function(e) return debug.traceback(tostring(e), 2) end, ...)
	if not ok then
		local key = name .. "." .. fn
		local n = (errCount[key] or 0) + 1
		errCount[key] = n
		if n <= 3 or n % 200 == 0 then
			warn(("[RunHost] %s failed (x%d): %s"):format(key, n, tostring(a)))
		end
		return nil
	end
	return a, b
end

local function arenaFor(slot)
	local arenas = workspace:FindFirstChild("Arenas")
	local model = arenas and arenas:FindFirstChild("Slot_" .. slot)
	local origin = model and model:GetAttribute("Origin")
	if typeof(origin) ~= "Vector3" then origin = Config.slotOrigin(slot) end
	return model, origin
end

local function spawnCFrames(run)
	local list = {}
	local markers = run.arena and run.arena:FindFirstChild("Markers")
	if markers then
		for _, m in markers:GetChildren() do
			if m.Name == "PlayerSpawn" and m:IsA("BasePart") then
				table.insert(list, CFrame.new(m.Position + Vector3.new(0, 5, 0)))
			end
		end
	end
	if #list == 0 then
		local half = Config.ARENA_SIZE / 2
		local y = 60
		if run.hf and type(run.hf.sample) == "function" then
			local ok, h = pcall(run.hf.sample, run.hf, half, half)
			if ok and type(h) == "number" then y = h + 6 end
		end
		for i = 1, Config.MAX_PARTY do
			local a = i * math.pi / 2
			table.insert(list, CFrame.new(run.origin + Vector3.new(half + math.cos(a) * 6, y, half + math.sin(a) * 6)))
		end
	end
	return list
end

local function lobbyCFrame()
	local lobby = workspace:FindFirstChild("Lobby")
	local points = lobby and lobby:FindFirstChild("SpawnPoints")
	if points then
		local kids = points:GetChildren()
		if #kids > 0 then
			local p = kids[math.random(1, #kids)]
			if p:IsA("BasePart") then return CFrame.new(p.Position + Vector3.new(0, 5, 0)) end
		end
	end
	return CFrame.new(0, 12, 0)
end

-- Moves a character. Characters (MOVE) owns the real implementation; this is the fallback.
function RunHost.teleport(player: Player, cf: CFrame)
	if ctx.Characters and type(ctx.Characters.teleport) == "function" then
		call("Characters", "teleport", player, cf)
		return
	end
	pcall(function() player:RequestStreamAroundAsync(cf.Position, 5) end)
	local char = player.Character
	if char then
		char:PivotTo(cf)
		local hrp = char:FindFirstChild("HumanoidRootPart")
		if hrp then hrp.AssemblyLinearVelocity = Vector3.zero end
	end
end

function RunHost.returnToLobby(player: Player)
	if runOf[player] then runOf[player] = nil end
	if not player.Parent then return end
	player:SetAttribute("RunId", 0)
	player:SetAttribute("PlayerIdx", 0)
	if ctx.Characters and type(ctx.Characters.sendToLobby) == "function" then
		call("Characters", "sendToLobby", player)
	else
		RunHost.teleport(player, lobbyCFrame())
	end
end

function RunHost.getRunOf(player: Player) return runOf[player] end
function RunHost.getRun(id: number) return runs[id] end
function RunHost.getRuns() return runs end
function RunHost.isInRun(player: Player): boolean return runOf[player] ~= nil end
function RunHost.freeSlots(): number
	local n = 0
	for i = 1, Config.SLOT_COUNT do if not slotBusy[i] then n += 1 end end
	return n
end

-- Marks the run as not eligible for boards (MoveAudit calls this).
function RunHost.flag(player: Player, reason: string)
	local run = runOf[player]
	if run and not run.flagged then
		run.flagged = true
		run.flagReason = reason
		warn(("[RunHost] run %d flagged: %s"):format(run.id, tostring(reason)))
	end
end

-- Solo only: stops the sim while `key` holds it (LevelUp uses this while cards are open).
function RunHost.setPaused(run, key: string, on: boolean)
	run.pauseKeys[key] = on or nil
	run.paused = next(run.pauseKeys) ~= nil
	run.folder:SetAttribute("Paused", run.paused)
end

local function activeMembers(run)
	local list = {}
	for _, m in run.memberList do
		if not m.left then table.insert(list, m) end
	end
	return list
end
RunHost.activeMembers = activeMembers

local function teamScore(run)
	local sum, n = 0, 0
	for _, m in run.memberList do sum += m.level; n += 1 end
	local avg = n > 0 and sum / n or 1
	return Curves.score(run.time, run.kills, math.floor(avg), run.cleared)
end

local function finalize(run, m, reason)
	if m.finalized then return end
	m.finalized = true
	local mates = {}
	for _, o in run.memberList do
		if o ~= m then table.insert(mates, o.userId) end
	end
	local result = {
		mates = mates, -- user ids of the other members (friend bonus, contract 15.4)
		runId = run.id, mode = run.mode, reason = reason, cleared = run.cleared,
		time = run.time, teamKills = run.kills, kills = m.kills, level = m.level, bolts = m.bolts,
		damage = m.damage, revives = m.revives, downs = m.downs, bossesKilled = run.bossesKilled,
		tier = run.tier, score = teamScore(run), flagged = run.flagged, partySize = #run.memberList, charId = m.charId,
	}
	m.result = result
	local progress = call("Progression", "applyRunResult", m.player, result)
	if m.player.Parent then
		Net.fire("RunEnd", m.player, { result = result, progress = progress })
	end
end

-- Once per run, right after the final boss fell: everyone still in it has cleared this tier.
local function noteCleared(run)
	if not run.cleared or run.clearNoted then return end
	run.clearNoted = true
	for _, m in activeMembers(run) do call("Progression", "onTierCleared", m.player, run.tier) end
end

function RunHost.startRun(players: { Player }, mode: string?)
	local list = {}
	for _, p in players do
		if typeof(p) == "Instance" and p:IsA("Player") and p.Parent == Players and not runOf[p]
			and not table.find(list, p) and #list < Config.MAX_PARTY then
			table.insert(list, p)
		end
	end
	if #list == 0 then return nil, "NoPlayers" end
	local slot
	for i = 1, Config.SLOT_COUNT do
		if not slotBusy[i] then slot = i; break end
	end
	if not slot then return nil, "ServerFull" end

	nextId += 1
	nextEpoch = (nextEpoch + 1) % 256
	local arena, origin = arenaFor(slot)
	local half = Config.ARENA_SIZE / 2
	local folder = Instance.new("Configuration")
	folder.Name = "Run_" .. nextId

	local run = {
		id = nextId, epoch = nextEpoch, slot = slot, arena = arena, origin = origin,
		mode = #list > 1 and "Coop" or "Solo", -- party size decides: one player is always a solo record
		players = list, members = {}, memberList = {},
		tier = call("Progression", "tierOf", list[1]) or 1, -- the party leader's choice
		time = 0, tick = 0, acc = 0, state = "Starting", startDelay = Config.RUN.START_DELAY,
		paused = false, pauseKeys = {}, ended = false,
		kills = 0, cleared = false, bossesKilled = 0, flagged = false, extractVotes = {},
		enemyHpMul = 1, enemyDmgMul = 1, enemySpeedMul = 1, spawnMul = 1,
		rng = Random.new(), folder = folder,
	}
	slotBusy[slot] = run
	runs[run.id] = run

	for idx, p in list do
		local profile = call("PlayerData", "get", p)
		local charId = (type(profile) == "table" and profile.charId) or p:GetAttribute("CharId")
		if type(charId) ~= "string" or not CharDefs.byId[charId] then charId = CharDefs.list[1].id end
		local bonus = call("Progression", "getRunBonuses", p)
		local m = {
			player = p, userId = p.UserId, idx = idx, charId = charId,
			x = half, y = 0, z = half, yaw = 0, vx = 0, vy = 0, vz = 0, speed = 0, airborne = false,
			alive = true, downed = false, left = false,
			hp = Config.PLAYER.BASE_HP, maxHp = Config.PLAYER.BASE_HP, shield = 0, iframeUntil = 0,
			level = 1, xp = 0, xpNeed = Curves.runXpNeed(1), bolts = 0, kills = 0, damage = 0,
			revives = 0, downs = 0, rerolls = Config.PLAYER.REROLLS,
			weapons = {}, modules = {}, parts = {}, stats = {}, metaBonus = type(bonus) == "table" and bonus or {},
		}
		run.members[p] = m
		run.memberList[idx] = m
		runOf[p] = run
	end

	folder:SetAttribute("Mode", run.mode)
	folder:SetAttribute("PartySize", #list)
	folder:SetAttribute("Tier", run.tier)
	folder:SetAttribute("Slot", slot)
	folder:SetAttribute("Time", 0)
	folder:SetAttribute("Kills", 0)
	folder:SetAttribute("EnemyCount", 0)
	folder:SetAttribute("Phase", "Starting")
	folder:SetAttribute("BossName", "")
	folder:SetAttribute("BossHP", 0)
	folder:SetAttribute("BossMaxHP", 0)
	folder:SetAttribute("Paused", false)
	folder:SetAttribute("Cleared", false)
	folder.Parent = runsFolder

	for _, name in HOOK_ORDER do call(name, "onRunStart", run) end

	local roster = {}
	for idx, m in run.memberList do
		roster[idx] = { userId = m.userId, idx = idx, charId = m.charId, name = m.player.DisplayName }
	end
	local spawns = spawnCFrames(run)
	for idx, m in run.memberList do
		local p = m.player
		p:SetAttribute("RunId", run.id)
		p:SetAttribute("PlayerIdx", idx)
		local cf = spawns[((idx - 1) % #spawns) + 1]
		task.spawn(RunHost.teleport, p, cf)
		local payload = {
			runId = run.id, epoch = run.epoch, origin = origin, size = Config.ARENA_SIZE, mode = run.mode,
			slot = slot, playerIdx = idx, players = roster, startDelay = run.startDelay,
		}
		call("Replication", "extendInit", run, m, payload)
		Net.fire("RunInit", p, payload)
	end

	RunHost.RunStarted:Fire(run)
	return run
end

-- A player stops being part of the run (disconnect or "Leave"). Their progress is paid out now.
function RunHost.removeMember(run, player: Player, reason: string?)
	local m = run.members[player]
	if not m or m.left then return end
	if not run.ended then finalize(run, m, reason or "Left") end
	m.left = true
	m.alive = false
	for _, name in HOOK_ORDER do call(name, "onMemberLeave", run, m) end
	if runOf[player] == run then runOf[player] = nil end
	if not run.ended and #activeMembers(run) == 0 then
		RunHost.endRun(run, "Abandon")
	end
end

function RunHost.endRun(run, reason: string)
	if run.ended then return end
	noteCleared(run)
	run.ended = true
	run.state = "Ended"
	run.endReason = reason
	run.folder:SetAttribute("Phase", "Ended")
	run.folder:SetAttribute("Cleared", run.cleared)
	run.folder:SetAttribute("Time", math.floor(run.time * 10) / 10)

	local active = activeMembers(run)
	for _, m in active do finalize(run, m, reason) end

	if not run.flagged and run.time >= Config.RUN.MIN_RANKED_TIME and #active > 0 then
		local ids = {}
		for _, m in active do table.insert(ids, m.userId) end
		call("Leaderboards", "submit", run.mode, ids, {
			time = run.time, kills = run.kills, score = teamScore(run), cleared = run.cleared,
		})
	end

	-- everyone else cleans up first (they may queue last "off" FX), then one final flush, then Replication
	for _, name in HOOK_ORDER do
		if name ~= "Replication" then call(name, "onRunEnd", run) end
	end
	call("Replication", "step", run, DT)
	call("Replication", "onRunEnd", run)
	RunHost.RunEnded:Fire(run, reason)

	task.delay(Config.RUN.RESULT_HOLD, function()
		for _, m in run.memberList do
			if not m.left and runOf[m.player] == run then
				RunHost.returnToLobby(m.player)
			end
		end
		runs[run.id] = nil
		if slotBusy[run.slot] == run then slotBusy[run.slot] = nil end
		run.folder:Destroy()
	end)
end

local function sampleMembers(run)
	local o = run.origin
	for _, m in run.memberList do
		if not m.left then
			local char = m.player.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			if hrp then
				local pos = hrp.Position
				m.x, m.y, m.z = pos.X - o.X, pos.Y - o.Y, pos.Z - o.Z
				local look = hrp.CFrame.LookVector
				m.yaw = math.atan2(look.X, look.Z)
				local v = hrp.AssemblyLinearVelocity
				m.vx, m.vy, m.vz = v.X, v.Y, v.Z
				m.speed = math.sqrt(v.X * v.X + v.Z * v.Z)
				local hum = char:FindFirstChildOfClass("Humanoid")
				m.airborne = hum ~= nil and hum.FloorMaterial == Enum.Material.Air
			end
			if m.bot and run.state == "Active" and not run.paused then m.bot(DT) end -- Studio test bot (DebugHooks)
		end
	end
end

local function keepInside(run)
	local size = Config.ARENA_SIZE
	local spawns
	for _, m in run.memberList do
		if not m.left and m.player.Character then
			if m.y < -120 or m.x < -24 or m.z < -24 or m.x > size + 24 or m.z > size + 24 then
				spawns = spawns or spawnCFrames(run)
				task.spawn(RunHost.teleport, m.player, spawns[((m.idx - 1) % #spawns) + 1])
				-- past the walls again and again is not an accident (each return also blinds MoveAudit for a moment)
				local now = os.clock()
				if m.y >= -120 and now - (m.outAt or 0) > 5 then
					m.outAt = now
					m.outs = (m.outs or 0) + 1
					if m.outs >= 3 then RunHost.flag(m.player, "bounds") end
				end
			end
		end
	end
end

-- someone is still waiting for the arena to stream in
local function anyMoving(run): boolean
	local ch = ctx.Characters
	if not (ch and ch.isMoving) then return false end
	for _, m in run.memberList do
		if not m.left and ch.isMoving(m.player) then return true end
	end
	return false
end

local START_HOLD_MAX = 6 -- seconds the start may wait past its delay for a slow client

local function stepRun(run)
	run.tick += 1
	sampleMembers(run)
	if run.state == "Starting" then
		run.startDelay -= DT
		if run.startDelay <= 0 and (run.startDelay < -START_HOLD_MAX or not anyMoving(run)) then
			run.state = "Active"
			run.folder:SetAttribute("Phase", "Normal")
		end
	elseif run.state == "Active" then
		if run.paused then
			call("LevelUp", "step", run, DT)
		else
			run.time += DT
			for _, name in STEP_ORDER do
				call(name, "step", run, DT)
				if run.ended then return end
			end
			noteCleared(run)
			if run.time >= Config.RUN.HARD_CAP then
				RunHost.endRun(run, "TimeUp")
				return
			end
		end
	end
	call("Replication", "step", run, DT)
	if run.tick % 5 == 0 then
		local f = run.folder
		f:SetAttribute("Time", math.floor(run.time * 10) / 10)
		f:SetAttribute("Kills", run.kills)
		local n = call("EnemySim", "count", run)
		if type(n) == "number" then f:SetAttribute("EnemyCount", n) end
	end
	if run.tick % 10 == 0 then keepInside(run) end
end

function RunHost.init(c)
	ctx = c
	runsFolder = ReplicatedStorage:FindFirstChild("Runs")
	if not runsFolder then
		runsFolder = Instance.new("Folder")
		runsFolder.Name = "Runs"
		runsFolder.Parent = ReplicatedStorage
	end

	-- client requests: "Leave" (any time), "Return" (after the result screen), "Extract" (after the final boss)
	Net.onServer("RunRequest", function(player, action)
		local run = runOf[player]
		if not run or type(action) ~= "string" then return end
		if action == "Leave" then
			if not run.ended then
				RunHost.removeMember(run, player, "Left")
				RunHost.returnToLobby(player)
			end
		elseif action == "Return" then
			if run.ended then RunHost.returnToLobby(player) end
		elseif action == "Extract" then
			if run.cleared and not run.ended and run.members[player] and not run.members[player].left then
				run.extractVotes[player] = true
				local votes, total = 0, 0
				for _, m in run.memberList do
					if not m.left then
						total += 1
						if run.extractVotes[m.player] then votes += 1 end
					end
				end
				if votes * 2 > total or total == 1 then RunHost.endRun(run, "Extract") end
			end
		end
	end, { rate = 2, burst = 4 })

	Players.PlayerRemoving:Connect(function(player)
		local run = runOf[player]
		if run then RunHost.removeMember(run, player, "Disconnect") end
		runOf[player] = nil
	end)
end

function RunHost.start()
	RunService.Heartbeat:Connect(function(dt)
		for _, run in runs do
			if not run.ended then
				local scale = RunHost.timeScale -- 1 in real play; Studio test hooks may raise it
				run.acc = math.min(run.acc + dt * scale, DT * 4 * scale)
				local n = 0
				while run.acc >= DT and n < 3 * scale and not run.ended do
					run.acc -= DT
					n += 1
					stepRun(run)
				end
			end
		end
	end)
end

return RunHost
