--!nonstrict
-- Third-person camera (owner: MOVE). PC and gamepad: our own camera with a locked mouse.
-- Touch: Roblox's default camera, only shaken through Humanoid.CameraOffset.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local userSettings = UserSettings():GetService("UserGameSettings")

local MOUSE_X, MOUSE_Y = 0.0055, 0.0042  -- rad per pixel (GetMouseDelta already has the player's sensitivity)
local STICK_X, STICK_Y = 3.4, 2.2        -- rad/s
local PITCH_MIN, PITCH_MAX = -1.25, 0.75
local DIST_LOBBY, DIST_RUN = 15, 22      -- the run camera sits further back since the scale pass (bigger enemies)
local PIVOT_UP = 2.5
local SHAKE_DECAY = 1.8
local SMALL_SHAKE = 0.4                  -- shakes under this share a budget, so a storm of booms stays calm
local BUDGET, BUDGET_REFILL = 0.6, 0.35  -- total small shake available, per second back
local SHAKE_ANGLE, SHAKE_OFFSET = math.rad(3), 0.7

-- sense of speed (setting "speedFx"): the view widens and leans with our own velocity
local FOV_SPEED, FOV_BURST, FOV_MAX = 14, 5, 118 -- degrees at the slide cap / right after a dash / hard limit
local LEAN = math.rad(4)                 -- roll at full sideways speed
local PULL = 0.10                        -- share of extra camera distance at the slide cap
local CALM = 0.35                        -- what is left of it with "flash" = "less"

local CameraCtl = {}
local ctx
local look, lookContext
local yaw, pitch, dist = 0, -0.3, DIST_LOBBY
local trauma, owned = 0, false
local spent = 0
local shakenHum
local lastChar
-- game settings (Bus SettingChanged); these are the defaults
local opt = { mouseSens = 1, padSens = 1, invertY = false, fov = 70, camDist = 1, shake = 1, speedFx = true, flash = "full" }
local rush, burst, lean = 0, 0, 0 -- smoothed: speed share 0..1, dash kick 0..1, roll in radians

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true
params.IgnoreWater = true

local function buildLook()
	lookContext = Instance.new("InputContext")
	lookContext.Name = "TT_Camera"
	lookContext.Priority = 2000
	lookContext.Sink = true
	lookContext.Enabled = false
	look = Instance.new("InputAction")
	look.Name = "TT_Look"
	look.Type = Enum.InputActionType.Direction2D
	local stick = Instance.new("InputBinding")
	stick.Name = "Thumbstick2"
	stick.KeyCode = Enum.KeyCode.Thumbstick2
	stick.ResponseCurve = 2
	stick.Parent = look
	look.Parent = lookContext
	lookContext.Parent = ReplicatedStorage
end

local function release()
	if not owned then return end
	owned = false
	lookContext.Enabled = false
	local camera = workspace.CurrentCamera
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if hum then camera.CameraSubject = hum end
	camera.CameraType = Enum.CameraType.Custom
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
end

-- distance to the first solid, visible thing; invisible walls (arena bounds) do not push the camera
local function clearDistance(from: Vector3, dir: Vector3, want: number): number
	for _ = 1, 4 do
		local hit = workspace:Spherecast(from, 0.4, dir * want, params)
		if not hit then return want end
		if hit.Instance:IsA("BasePart") and not hit.Instance:IsA("Terrain") and hit.Instance.Transparency > 0.9 then
			params:AddToFilter(hit.Instance)
		else
			return math.max(hit.Distance, 1)
		end
	end
	return want
end

-- runs every frame; returns the field of view to use
local function feelSpeed(dt: number): number
	local gain = if not opt.speedFx or GuiService.ReducedMotionEnabled then 0 elseif opt.flash == "less" then CALM else 1
	local Movement, MOVE = ctx.Movement, ctx.Config.MOVE
	local k, side = 0, 0
	if gain > 0 and Movement then
		local v = Movement.getVelocity()
		k = math.clamp((v.Magnitude - MOVE.RUN_SPEED * 0.9) / (MOVE.SLIDE_CAP - MOVE.RUN_SPEED), 0, 1) ^ 0.75 -- a plain slide already shows
		side = (v.X * math.cos(yaw) - v.Z * math.sin(yaw)) / MOVE.SLIDE_CAP * (if Movement.isSliding() then 1.6 else 1)
	end
	rush += (k - rush) * (1 - math.exp(-(if k > rush then 5 else 3) * dt))
	burst *= math.exp(-5 * dt)
	lean += (-math.clamp(side, -1, 1) * LEAN * gain - lean) * (1 - math.exp(-8 * dt))
	return math.min(opt.fov + (rush * FOV_SPEED + burst * FOV_BURST) * gain, FOV_MAX)
end

local function update(dt: number)
	local camera = workspace.CurrentCamera
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local Input = ctx.Input

	trauma = math.max(0, trauma - SHAKE_DECAY * dt)
	spent = math.max(0, spent - BUDGET_REFILL * dt)
	local amount = if GuiService.ReducedMotionEnabled then 0 else trauma * trauma * opt.shake
	local t = os.clock() * 18
	local nx, ny = math.noise(t, 1.3) * 2, math.noise(t, 7.7) * 2

	local fov = feelSpeed(dt)
	if camera and math.abs(camera.FieldOfView - fov) > 0.02 then camera.FieldOfView = fov end
	if not camera or not root or UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		release()
		local hum = root and char:FindFirstChildOfClass("Humanoid")
		if hum and amount > 0 then
			hum.CameraOffset = Vector3.new(nx, ny, 0) * SHAKE_OFFSET * amount
			shakenHum = hum
		elseif shakenHum then
			shakenHum.CameraOffset = Vector3.zero
			shakenHum = nil
		end
		return
	end

	if char ~= lastChar then
		lastChar = char
		params.FilterDescendantsInstances = { char }
	end
	if params.CollisionGroup ~= root.CollisionGroup then params.CollisionGroup = root.CollisionGroup end
	if not owned then
		owned = true
		local l = camera.CFrame.LookVector
		yaw = math.atan2(-l.X, -l.Z)
	end

	local free = Input ~= nil and (Input.isMenuOpen() or Input.isTyping())
	local cursor = free or (Input ~= nil and Input.isDown("FreeMouse"))
	lookContext.Enabled = not free
	camera.CameraType = Enum.CameraType.Scriptable
	UserInputService.MouseBehavior = if cursor then Enum.MouseBehavior.Default else Enum.MouseBehavior.LockCenter
	UserInputService.MouseIconEnabled = cursor

	local invert = userSettings:GetCameraYInvertValue() * (if opt.invertY then -1 else 1)
	if not cursor then
		local d = UserInputService:GetMouseDelta()
		yaw -= d.X * MOUSE_X * opt.mouseSens
		pitch -= d.Y * MOUSE_Y * opt.mouseSens * invert
	end
	if not free then
		local s = look:GetState()
		if s.Magnitude > 0.1 then
			yaw -= s.X * STICK_X * opt.padSens * dt
			pitch += s.Y * STICK_Y * opt.padSens * dt * invert
		end
	end
	yaw = yaw % (2 * math.pi)
	pitch = math.clamp(pitch, PITCH_MIN, PITCH_MAX)

	local pivot = root.Position + Vector3.new(0, PIVOT_UP, 0)
	local rot = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
	local runId = player:GetAttribute("RunId")
	local want = if type(runId) == "number" and runId ~= 0 then DIST_RUN else DIST_LOBBY
	want *= opt.camDist * (1 + PULL * rush)
	local clear = clearDistance(pivot, -rot.LookVector, want)
	-- pull in at once, ease back out
	if clear < dist then dist = clear else dist += (clear - dist) * (1 - math.exp(-6 * dt)) end

	local cf = CFrame.new(pivot) * rot * CFrame.new(0, 0, dist)
	if math.abs(lean) > 1e-3 then cf *= CFrame.Angles(0, 0, lean) end
	if amount > 0 then
		cf *= CFrame.Angles(ny * SHAKE_ANGLE * amount, nx * SHAKE_ANGLE * amount, 0)
	end
	camera.CFrame = cf
	camera.Focus = CFrame.new(pivot)
end

function CameraCtl.init(c)
	ctx = c
	buildLook()
	c.Bus.on("SettingChanged", function(id, value)
		if opt[id] ~= nil then opt[id] = value end
	end)
	c.Bus.on("MoveBurst", function() burst = 1 end)
	c.Bus.on("CameraShake", function(amount)
		if type(amount) ~= "number" or not (amount > trauma) then return end
		if amount < SMALL_SHAKE then
			if spent + amount > BUDGET then return end
			spent += amount
		end
		trauma = math.min(amount, 1)
	end)
end

function CameraCtl.start()
	RunService:BindToRenderStep("TT_Camera", Enum.RenderPriority.Camera.Value + 1, update)
end

return CameraCtl
