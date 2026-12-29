--!nonstrict
-- Character spawning, teleports and collision setup (owner: MOVE).
-- teleport / sendToLobby / spawnInLobby never yield the caller.
local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")

local GROUP = "Characters"
local STREAM_TIMEOUT = 6       -- the run's start waits for the move (RunHost), so a slow client gets the ground first
local STREAM_DIST = 300        -- closer than this the area is already streamed in
local LOBBY_RADIUS = 1500      -- a lobby player further out than this gets brought back
local LOBBY_FALL = 60          -- studs below the spawn
local RESPAWN_DELAY = 2
local FALLBACK = CFrame.new(0, 12, 0)

local Characters = {}
local ctx
local loading = {}             -- [Player] = true while LoadCharacterAsync runs
local connected = {}           -- [Player] = true once Presence is Connected
local respawning = {}
local moving = {}              -- [Player] = { target = CFrame } teleport in flight

local function lobbyCFrame(): CFrame
	local lobby = workspace:FindFirstChild("Lobby")
	local points = lobby and lobby:FindFirstChild("SpawnPoints")
	if points then
		local list = {}
		for _, p in points:GetChildren() do
			if p:IsA("BasePart") then table.insert(list, p) end
		end
		if #list > 0 then
			local p = list[math.random(#list)]
			local l = p.CFrame.LookVector * Vector3.new(1, 0, 1)
			local pos = p.Position + Vector3.new(0, p.Size.Y / 2 + 4, 0)
			return if l.Magnitude > 0.1 then CFrame.lookAlong(pos, l.Unit) else CFrame.new(pos)
		end
	end
	return FALLBACK
end

local function runCFrame(run): CFrame
	local markers = run.arena and run.arena:FindFirstChild("Markers")
	local m = markers and markers:FindFirstChild("PlayerSpawn")
	if m and m:IsA("BasePart") then return CFrame.new(m.Position + Vector3.new(0, 5, 0)) end
	local half = ctx.Config.ARENA_SIZE / 2
	local y = 60
	if run.hf and type(run.hf.sample) == "function" then
		local ok, h = pcall(run.hf.sample, run.hf, half, half)
		if ok and type(h) == "number" then y = h + 6 end
	end
	return CFrame.new(run.origin + Vector3.new(half, y, half))
end

local function runOf(player)
	local host = ctx.RunHost
	return host and type(host.getRunOf) == "function" and host.getRunOf(player) or nil
end

local function rootOf(player)
	local char = player.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function place(player, cf: CFrame)
	local char, root = player.Character, rootOf(player)
	if not root then return end
	if ctx.MoveAudit and ctx.MoveAudit.reset then ctx.MoveAudit.reset(player) end
	char:PivotTo(cf)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
end

function Characters.teleport(player: Player, cf: CFrame)
	-- RunHost repeats the call while a player is out of bounds; do not restart a move in flight
	local current = moving[player]
	if current and (current.target.Position - cf.Position).Magnitude < 60 then return end
	if player.Parent ~= Players then return end
	local job = { target = cf }
	moving[player] = job
	task.spawn(function()
		local root = rootOf(player)
		if not root or (root.Position - cf.Position).Magnitude > STREAM_DIST then
			pcall(function() player:RequestStreamAroundAsync(cf.Position, STREAM_TIMEOUT) end)
		end
		local deadline = os.clock() + 10
		while moving[player] == job and not rootOf(player) and os.clock() < deadline do task.wait(0.1) end
		if moving[player] ~= job then return end -- a newer teleport took over
		place(player, cf)
		-- the client owns the character: make sure a late physics packet did not undo the move
		task.wait(0.5)
		if moving[player] ~= job then return end
		root = rootOf(player)
		if root and (root.Position - cf.Position).Magnitude > 150 then place(player, cf) end
		moving[player] = nil
	end)
end

-- true while a teleport waits for streaming or has just landed
function Characters.isMoving(player: Player): boolean
	return moving[player] ~= nil
end

function Characters.sendToLobby(player: Player)
	local root = rootOf(player)
	local hum = root and player.Character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		Characters.spawnInLobby(player)
	else
		Characters.teleport(player, lobbyCFrame())
	end
end

local function load(player, cfFn)
	if loading[player] or not connected[player] or player.Parent ~= Players then return end
	loading[player] = true
	task.spawn(function()
		moving[player] = nil
		local ok, err = pcall(function() player:LoadCharacterAsync() end)
		loading[player] = nil
		if player.Parent ~= Players then return end
		if not ok then
			warn(("[Characters] could not load %s: %s"):format(player.Name, tostring(err)))
			return -- the watch loop tries again
		end
		-- a run may have started (or ended) while the avatar loaded; cfFn looks again
		if not moving[player] then Characters.teleport(player, cfFn()) end
	end)
end

local function currentSpot(player)
	return function()
		local run = runOf(player)
		return if run and not run.ended then runCFrame(run) else lobbyCFrame()
	end
end

function Characters.spawnInLobby(player: Player)
	load(player, currentSpot(player))
end

-- Humanoid death is not a game event here; just bring the player back where they belong.
local function respawnSoon(player, char)
	if respawning[player] then return end
	respawning[player] = true
	task.delay(RESPAWN_DELAY, function()
		respawning[player] = nil
		if player.Parent == Players and player.Character == char then load(player, currentSpot(player)) end
	end)
end

local function setupCharacter(player, char)
	local function group(d)
		if d:IsA("BasePart") then d.CollisionGroup = GROUP end
	end
	for _, d in char:GetDescendants() do group(d) end
	char.DescendantAdded:Connect(group) -- dies with the character

	local hum = char:WaitForChild("Humanoid", 15)
	if not hum then return end
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.BreakJointsOnDeath = false
	hum.RequiresNeck = false
	hum.Died:Connect(function() respawnSoon(player, char) end)
end

local function onPlayer(player: Player)
	-- our own client scripts move the character; these can only be set from the server
	player.DevComputerMovementMode = Enum.DevComputerMovementMode.Scriptable
	player.DevTouchMovementMode = Enum.DevTouchMovementMode.Scriptable
	player.DevEnableMouseLock = false

	player.CharacterAdded:Connect(function(char) setupCharacter(player, char) end)
	if player.Character then task.spawn(setupCharacter, player, player.Character) end

	local conn
	local function check()
		if connected[player] or player.Presence ~= Enum.PlayerPresence.Connected then return end
		connected[player] = true
		if conn then conn:Disconnect() end
		Characters.spawnInLobby(player)
	end
	conn = player:GetPropertyChangedSignal("Presence"):Connect(check)
	check()
end

local function watch(player)
	if not connected[player] or loading[player] or moving[player] or respawning[player] then return end
	local root = rootOf(player)
	if not root then
		load(player, currentSpot(player)) -- fell into the void, or the last load failed
		return
	end
	if runOf(player) then return end -- RunHost keeps run members inside the arena
	local pos = root.Position
	local home = lobbyCFrame().Position
	if pos.Y < home.Y - LOBBY_FALL or ((pos - home) * Vector3.new(1, 0, 1)).Magnitude > LOBBY_RADIUS then
		Characters.sendToLobby(player)
	end
end

function Characters.init(c)
	ctx = c
	if not PhysicsService:IsCollisionGroupRegistered(GROUP) then
		PhysicsService:RegisterCollisionGroup(GROUP)
	end
	PhysicsService:CollisionGroupSetCollidable(GROUP, GROUP, false)
	Players.CharacterAutoLoads = false
end

function Characters.start()
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player)
		loading[player], connected[player], respawning[player], moving[player] = nil, nil, nil, nil
	end)
	for _, p in Players:GetPlayers() do task.spawn(onPlayer, p) end
	while true do
		task.wait(1)
		for _, p in Players:GetPlayers() do
			local ok, err = pcall(watch, p)
			if not ok then warn("[Characters] " .. tostring(err)) end
		end
	end
end

return Characters
