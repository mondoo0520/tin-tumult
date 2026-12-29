--!nonstrict
-- RunClient (owner: RENDER): client side of a run. Receives the run remotes, owns `info`, drives the
-- render controllers once per frame, and tears everything down when the player is back in the lobby.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Quality = require(script:WaitForChild("Quality"))
local RunClock = require(script:WaitForChild("RunClock"))

local RunClient = {}

local ctx, Codec, Heightfield
local localPlayer = Players.LocalPlayer
local visualsFolder

local info = nil       -- public run info, nil in the lobby
local epoch = -1
local clock = nil      -- RunClock for the current run
local seenRunId = false -- the RunId attribute has matched this run at least once
local startedAt, endedAt = 0, nil
local roster = {}
local runFolder = nil
local renderConn = nil

-- render controllers, all owned by RENDER: begin(info, folder), stop(), step(frame)
local RENDERERS = { "EnemyRender", "PickupRender", "FxRender", "DamageNumbers" }

local errCount = {}
local function guard(name, fn, ...)
	local m = ctx[name]
	local f = m and m[fn]
	if type(f) ~= "function" then return end
	local ok, err = pcall(f, ...)
	if not ok then
		local key = name .. "." .. fn
		local n = (errCount[key] or 0) + 1
		errCount[key] = n
		if n <= 3 or n % 600 == 0 then
			warn(("[RunClient] %s failed (x%d): %s"):format(key, n, tostring(err)))
		end
	end
end

function RunClient.current()
	return info
end

function RunClient.quality(): number
	return Quality.tier
end

-- rate-limited sound cue
local SFX_GAP = { hit = 0.07, kill = 0.08, explosion = 0.09, pickup = 0.06, crit = 0.12, elite_die = 0.2, magnet = 0.5 }
local sfxLast = {}
function RunClient.sfx(name: string, worldPos: Vector3?)
	local now = os.clock()
	if now - (sfxLast[name] or 0) < (SFX_GAP[name] or 0.05) then return end
	sfxLast[name] = now
	ctx.Bus.fire("Sfx", name, worldPos)
end

-- HumanoidRootPart of a run member, or nil (left, not streamed in, no character yet)
function RunClient.rootOf(idx: number): BasePart?
	local p = info and info.players[idx]
	local char = p and p.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	return root
end

local function resolvePlayers()
	if not info then return end
	for _, r in roster do
		if type(r) == "table" and r.idx and not info.players[r.idx] then
			for _, p in Players:GetPlayers() do
				if p.UserId == r.userId then info.players[r.idx] = p; break end
			end
		end
	end
end

-- frame table shared by the renderers; everything that moves goes through one BulkMoveTo
local frame = { parts = {}, cfs = {}, n = 0, dt = 0, simDt = 0, now = 0, runTime = 0, tier = 3, camX = 0, camY = 0, camZ = 0, info = nil }

local function step(dt: number)
	if not info then return end
	debug.profilebegin("RunRender")
	dt = math.min(dt, 0.1)
	local now = os.clock()
	Quality.step(dt)

	if not runFolder or not runFolder.Parent then
		local runs = ReplicatedStorage:FindFirstChild("Runs")
		runFolder = runs and runs:FindFirstChild("Run_" .. tostring(info.runId))
	end
	local ticking = false
	if runFolder and not endedAt then
		local phase = runFolder:GetAttribute("Phase")
		ticking = phase ~= "Starting" and phase ~= "Ended" and not runFolder:GetAttribute("Paused")
		clock:sync(runFolder:GetAttribute("Time"))
	end
	local simDt = if ticking then dt else 0
	clock:advance(simDt)

	table.clear(frame.parts)
	table.clear(frame.cfs)
	frame.n = 0
	frame.dt, frame.simDt, frame.now, frame.runTime = dt, simDt, now, clock.t
	frame.tier = Quality.tier
	frame.info = info
	local cam = workspace.CurrentCamera
	local cp = (if cam then cam.CFrame.Position else Vector3.zero) - info.origin
	frame.camX, frame.camY, frame.camZ = cp.X, cp.Y, cp.Z
	for _, name in RENDERERS do guard(name, "step", frame) end
	if frame.n > 0 and #frame.parts == #frame.cfs then
		workspace:BulkMoveTo(frame.parts, frame.cfs, Enum.BulkMoveMode.FireCFrameChanged)
	end
	debug.profileend()
end

local function teardown()
	if not info then return end
	info = nil
	epoch = -1
	runFolder = nil
	endedAt = nil
	if renderConn then renderConn:Disconnect(); renderConn = nil end
	for _, name in RENDERERS do guard(name, "stop") end
	ctx.Bus.fire("RunStopped")
end

local function onRunInit(p)
	if type(p) ~= "table" or typeof(p.origin) ~= "Vector3" then return end
	teardown()
	local hf
	if type(p.hf) == "buffer" and type(Heightfield.fromBuffer) == "function" then
		local ok, res = pcall(Heightfield.fromBuffer, p.hf, p.hfN or ctx.Config.HF_N, p.hfCell or ctx.Config.HF_CELL)
		if ok then hf = res else warn("[RunClient] heightfield: " .. tostring(res)) end
	end
	local origin = p.origin
	local function sampleY(x: number, z: number): number
		return if hf then hf:sample(x, z) else 0
	end
	epoch = p.epoch
	roster = if type(p.players) == "table" then p.players else {}
	clock = RunClock.new()
	local myClock = clock
	info = {
		runId = p.runId, origin = origin, mode = p.mode, slot = p.slot, size = p.size,
		playerIdx = p.playerIdx, players = {}, roster = roster, startDelay = p.startDelay,
		sampleY = sampleY, -- arena-local height
		toWorld = function(x: number, z: number, yOff: number?): Vector3
			return Vector3.new(origin.X + x, origin.Y + sampleY(x, z) + (yOff or 0), origin.Z + z)
		end,
		time = function(): number return myClock.t end,
		isPaused = function(): boolean
			return runFolder ~= nil and runFolder:GetAttribute("Paused") == true
		end,
	}
	resolvePlayers()
	startedAt, endedAt = os.clock(), nil
	seenRunId = localPlayer:GetAttribute("RunId") == p.runId
	for _, name in RENDERERS do guard(name, "begin", info, visualsFolder) end
	renderConn = RunService.PreRender:Connect(step)
	ctx.Bus.fire("RunStarted", info)
end

-- Decoded records are buffered first: the epoch is only known once the decode call returns.
local rec, recN = {}, 0
local function put(op, a, b, c, d, e)
	rec[recN + 1], rec[recN + 2], rec[recN + 3] = op, a, b
	rec[recN + 4], rec[recN + 5], rec[recN + 6] = c, d, e
	recN += 6
end
local function putEnemy(slot, x, z, yaw, state) put(0, slot, x, z, yaw, state) end
local EV = {
	spawn = function(slot, typeId, x, z, elite) put(1, slot, typeId, x, z, elite == true) end,
	die = function(slot, cause) put(2, slot, cause, 0, 0, 0) end,
	pickupAdd = function(id, kind, x, z, tier) put(3, id, kind, x, z, tier) end,
	pickupTake = function(id, idx) put(4, id, idx, 0, 0, 0) end,
}

local function onSnap(buf)
	if not info or endedAt or type(buf) ~= "buffer" then return end
	recN = 0
	local ok, tick, ep = pcall(Codec.decodeSnap, buf, putEnemy, epoch)
	if not ok or ep ~= epoch then return end
	local er = ctx.EnemyRender
	er.snapTick(tick, os.clock())
	for i = 1, recN, 6 do
		er.sample(rec[i + 1], tick, rec[i + 2], rec[i + 3], rec[i + 4], rec[i + 5])
	end
end

local function onEv(buf)
	if not info or endedAt or type(buf) ~= "buffer" then return end
	recN = 0
	local ok, tick, ep = pcall(Codec.decodeEv, buf, EV, epoch)
	if not ok then warn("[RunClient] decodeEv: " .. tostring(tick)); return end
	if ep ~= epoch then return end
	local er, pr = ctx.EnemyRender, ctx.PickupRender
	for i = 1, recN, 6 do
		local op, a, b, c, d, e = rec[i], rec[i + 1], rec[i + 2], rec[i + 3], rec[i + 4], rec[i + 5]
		if op == 1 then er.spawn(a, b, tick, c, d, e)
		elseif op == 2 then er.die(a, b)
		elseif op == 3 then pr.add(a, b, c, d, e)
		elseif op == 4 then pr.take(a, b) end
	end
end

local hitSounded = false
local function onHitRecord(slot, damage, crit)
	put(5, slot, damage, crit, 0, 0)
end
local function onHit(buf)
	if not info or endedAt or type(buf) ~= "buffer" then return end
	recN = 0
	local ok, _, ep = pcall(Codec.decodeHit, buf, onHitRecord, epoch)
	if not ok or (ep ~= nil and ep ~= epoch) then return end
	hitSounded = false
	for i = 1, recN, 6 do
		local slot, dmg, crit = rec[i + 1], rec[i + 2], rec[i + 3]
		local pos = ctx.EnemyRender.hit(slot, crit) -- world position above the body, nil if the slot is not drawn
		if pos then
			ctx.DamageNumbers.hit(slot, pos, dmg, crit)
			if crit then RunClient.sfx("crit", pos) end
			if not hitSounded then
				hitSounded = true
				RunClient.sfx("hit", pos)
			end
		end
	end
end

local function onFx(list)
	if not info or type(list) ~= "table" then return end
	resolvePlayers()
	for _, item in list do
		local name, payload = item[1], item[2]
		if type(name) == "string" then
			if not endedAt then guard("FxRender", "play", name, payload) end
			ctx.Bus.fire("Fx:" .. name, payload)
		end
	end
end

function RunClient.init(c)
	ctx = c
	Codec = require(ctx.Shared:WaitForChild("Codec"))
	Heightfield = require(ctx.Shared:WaitForChild("Heightfield"))
	visualsFolder = Instance.new("Folder")
	visualsFolder.Name = "RunVisuals"
	visualsFolder.Parent = workspace

	local Net = ctx.Net
	Net.on("RunInit", onRunInit)
	Net.on("RunSnap", onSnap)
	Net.on("RunEv", onEv)
	Net.on("RunHit", onHit)
	Net.on("RunFx", onFx)
	Net.on("RunEnd", function()
		if not info then return end
		endedAt = os.clock()
		-- the server may never send the matching "off" messages, so everything goes now
		for _, name in RENDERERS do guard(name, "clear") end
	end)

	-- RunInit and the attribute can arrive in either order, so a 0 only counts once the id has matched.
	localPlayer:GetAttributeChangedSignal("RunId"):Connect(function()
		if not info then return end
		local id = localPlayer:GetAttribute("RunId")
		if id == info.runId then
			seenRunId = true
		elseif seenRunId then
			teardown()
		end
	end)
end

function RunClient.start()
	-- models are built ahead of time, a few per frame, while the player is still in the lobby
	for _, name in RENDERERS do
		task.spawn(guard, name, "prewarm", visualsFolder)
	end
	while true do
		task.wait(1)
		if info then
			resolvePlayers()
			local id = localPlayer:GetAttribute("RunId") or 0
			local now = os.clock()
			if (id ~= info.runId and now - startedAt > 10) or (endedAt and now - endedAt > ctx.Config.RUN.RESULT_HOLD + 10) then
				teardown()
			end
		end
	end
end

return RunClient
