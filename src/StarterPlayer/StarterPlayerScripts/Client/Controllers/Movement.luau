--!nonstrict
-- Movement driver (owner: MOVE). Keeps the Humanoid (standing, animation) and writes the horizontal
-- velocity every physics frame from Shared.MoveMath. The Humanoid is given our own velocity as its goal,
-- so the two do not pull against each other.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MoveMath = require(Shared:WaitForChild("MoveMath"))
local Config = require(Shared:WaitForChild("Config"))
local CharDefs = require(Shared:WaitForChild("Defs"):WaitForChild("Characters"))

local player = Players.LocalPlayer
local FLAT = Vector3.new(1, 0, 1)
local DOWN = -Vector3.yAxis
local UP = Vector3.yAxis
local STATE = Enum.HumanoidStateType

local FAR_MOVE = 40            -- studs in one frame, on top of what the speed explains: a teleport
local HOLD_TIME = 3            -- after a teleport, wait this long at most for the ground to stream in
local STAND_SLACK = 0.6        -- hip height tolerance that still counts as grounded
local SNAP_DOWN = 1.3          -- when moving over falling ground
local RAMP_JUMP = 0.8          -- share of a ramp's climb speed added to a jump taken on it
local PAD_TAG = "TT_SpeedPad"  -- arena floor pads: attributes Speed (along the part's look) and Up (0 = ground strip)
local PAD_COOLDOWN = 0.6
local LAUNCH_VY = 9            -- leave the ground when a ramp throws us up by this much

local Movement = {}
local ctx, Bus, Input
local rec = nil                -- the live character
local jumpQueued, dashQueued = false, false
local stats = { speedMul = 1, jumpMul = 1, extraJumps = 0, slideBonus = 0 }
-- reused every step
local stepIn = {
	wish = Vector3.zero, jumpPressed = false, jumpHeld = false, slideHeld = false, dashPressed = false,
	grounded = false, normal = UP, look = Vector3.zAxis,
}

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
rayParams.IgnoreWater = true

-- pads that are streamed in: [part] = { speed, up }
local pads = {}
local function addPad(p)
	if not p:IsA("BasePart") then return end
	pads[p] = { speed = p:GetAttribute("Speed") or 60, up = p:GetAttribute("Up") or 0 }
end

-- the pad under the feet, if any
local function padAt(pos: Vector3)
	for p, info in pads do
		local d = pos - p.Position
		if d.X * d.X + d.Z * d.Z < 400 and math.abs(d.Y) < 7 then
			local l, s = p.CFrame:PointToObjectSpace(pos), p.Size
			if math.abs(l.X) <= s.X / 2 + 0.5 and math.abs(l.Z) <= s.Z / 2 + 0.5 then return p, info end
		end
	end
	return nil, nil
end

local function numAttr(name, default)
	local v = player:GetAttribute(name)
	return if type(v) == "number" and v == v then v else default
end

local function readStats()
	local def = CharDefs.byId[player:GetAttribute("CharId")] or CharDefs.list[1]
	stats.speedMul = math.clamp(numAttr("MoveSpeedMul", 1), 0.1, 5) * (def.moveSpeed or 1)
	stats.jumpMul = math.clamp(numAttr("JumpMul", 1), 0.1, 5)
	stats.extraJumps = numAttr("ExtraJumps", 0)
	stats.slideBonus = def.slideBonus or 0
end

local function inRun(): boolean
	return numAttr("RunId", 0) ~= 0
end

local function flatUnit(v: Vector3): Vector3?
	local f = v * FLAT
	return if f.Magnitude > 1e-3 then f.Unit else nil
end

-- camera-relative input as a flat world vector
local function readWish(): (Vector3, Vector3)
	local cam = workspace.CurrentCamera
	local cf = cam and cam.CFrame or CFrame.identity
	local look = flatUnit(cf.LookVector) or flatUnit(cf.UpVector) or -Vector3.zAxis
	local right = flatUnit(cf.RightVector) or Vector3.xAxis
	local m = Input.getMove()
	return look * m.Y + right * m.X, look
end

local function resetMotion(r)
	r.state = MoveMath.newState()
	r.h = Vector3.zero
	r.riseLeft = 0
	r.wasGrounded = false
	jumpQueued, dashQueued = false, false
end

local function setDowned(r, on: boolean)
	if r.downed == on then return end
	r.downed = on
	r.hum.PlatformStand = on
	if on then
		r.downLook = flatUnit(r.root.CFrame.LookVector) or Vector3.zAxis
	else
		r.hum:ChangeState(STATE.GettingUp)
	end
	resetMotion(r)
end

-- ground under the feet: gap (0 = standing height), normal; nil in the air
local function probe(r, reach: number): (number?, Vector3?)
	local root = r.root
	local stand = r.hum.HipHeight + root.Size.Y / 2
	if r.hum.RigType == Enum.HumanoidRigType.R6 then stand = root.Size.Y / 2 + 2 end
	local hit = workspace:Raycast(root.Position, DOWN * (stand + reach), rayParams)
	if hit then return hit.Distance - stand, hit.Normal end
	-- the centre can be past a ledge while the feet are still on it
	local radius = 0.8
	hit = workspace:Spherecast(root.Position, radius, DOWN * (stand + STAND_SLACK - radius), rayParams)
	if hit then return hit.Distance + radius - stand, UP end
	return nil, nil
end

local function faceCamera(r, look: Vector3)
	if r.downed then
		r.align.CFrame = CFrame.lookAlong(Vector3.zero, r.downLook) * CFrame.Angles(math.rad(-82), 0, 0)
		r.align.Enabled = true
		r.hum.AutoRotate = false
	elseif inRun() then
		r.align.CFrame = CFrame.lookAlong(Vector3.zero, look)
		r.align.Enabled = true
		r.hum.AutoRotate = false
	elseif r.align.Enabled then
		r.align.Enabled = false
		r.hum.AutoRotate = true
	end
end

local function step(dt: number)
	local r = rec
	if not r or not r.root:IsDescendantOf(workspace) or r.hum.Health <= 0 or r.root.Anchored then
		jumpQueued, dashQueued = false, false
		return
	end
	local root, hum = r.root, r.hum
	local pos, v = root.Position, root.AssemblyLinearVelocity
	-- cast as our own collision group, so other players do not count as ground
	if rayParams.CollisionGroup ~= root.CollisionGroup then rayParams.CollisionGroup = root.CollisionGroup end
	local now = os.clock()

	-- moved far in one frame: the server teleported us
	if (pos - r.lastPos).Magnitude > FAR_MOVE + (v.Magnitude + Config.MOVE.ABS_CAP) * dt then
		resetMotion(r)
		r.holdUntil = now + HOLD_TIME
	end
	r.lastPos = pos

	if now < r.holdUntil then
		if workspace:Raycast(pos, DOWN * 300, rayParams) then
			r.holdUntil = 0
		else
			root.AssemblyLinearVelocity = Vector3.zero
			return
		end
		v = Vector3.zero
	end

	readStats()
	local wish, look = readWish()
	setDowned(r, player:GetAttribute("Downed") == true)
	faceCamera(r, look)

	if r.downed then
		jumpQueued, dashQueued = false, false
		hum:Move(Vector3.zero)
		local k = math.exp(-6 * dt)
		root.AssemblyLinearVelocity = Vector3.new(v.X * k, v.Y, v.Z * k)
		return
	end

	-- ground contact
	local st = r.state
	local gap, normal
	if st.lock <= 0 then
		gap, normal = probe(r, if r.wasGrounded then SNAP_DOWN else STAND_SLACK)
	end
	local slopeY = 0
	if gap and normal.Y >= MoveMath.MIN_GROUND_NORMAL then
		slopeY = -(normal.X * r.h.X + normal.Z * r.h.Z) / normal.Y
		if gap > 0.02 and v.Y > LAUNCH_VY and v.Y > slopeY + LAUNCH_VY then
			gap = nil -- a ramp's lip: fly
			if r.wasGrounded then hum:ChangeState(STATE.Freefall) end
		elseif not r.wasGrounded and v.Y > slopeY + 4 and gap > 0.1 then
			gap = nil -- still rising past a ledge
		end
	else
		gap = nil
	end

	-- keep our own speed unless something really stopped us (walls); hides the Humanoid's small drag
	local measured = v * FLAT
	local h = r.h
	if (measured - h).Magnitude > math.max(1.5, h.Magnitude * 0.12) then h = measured end

	local i = stepIn
	i.wish = wish
	i.look = if inRun() then look else (flatUnit(root.CFrame.LookVector) or look)
	i.grounded = gap ~= nil
	i.normal = normal or UP
	i.jumpHeld = Input.isDown("Jump")
	i.slideHeld = Input.isDown("Slide")
	local jumpVy, dashed = nil, false
	local n = math.clamp(math.ceil(dt * 60 - 0.05), 1, 6)
	for k = 1, n do
		i.jumpPressed = jumpQueued and k == 1
		i.dashPressed = dashQueued and k == 1
		local vy
		h, vy = MoveMath.step(st, i, stats, h, workspace.Gravity, dt / n)
		jumpVy = vy or jumpVy
		dashed = dashed or st.dashed
	end
	jumpQueued, dashQueued = false, false

	-- vertical
	local y = v.Y
	if jumpVy then
		y = jumpVy
		if gap and st.jumped == "ground" then -- a ramp throws the jump higher
			y += math.clamp(-(normal.X * h.X + normal.Z * h.Z) / normal.Y * RAMP_JUMP, 0, 40)
		end
		r.rise, r.riseLeft = y, MoveMath.JUMP_LOCK
		gap = nil
		hum:ChangeState(STATE.Freefall)
		Bus.fire("Sfx", "jump")
	elseif r.riseLeft > 0 then
		-- the Humanoid may still try to stand for a few frames; hold the ballistic curve
		r.rise -= workspace.Gravity * dt
		r.riseLeft -= dt
		y = math.max(y, r.rise)
	elseif gap then
		slopeY = -(normal.X * h.X + normal.Z * h.Z) / normal.Y
		if gap > 0.05 then
			y = slopeY - math.min(gap * 12, 25) -- follow falling ground
		else
			y = math.max(y, slopeY)             -- let the Humanoid lift us over steps
		end
	end
	if dashed then
		if not gap then y = math.max(y, 0) end
		Bus.fire("Sfx", "dash")
		Bus.fire("MoveBurst", "dash")
	end

	-- launch pads and boost strips: never slower than you came in
	if gap and now >= r.padAt then
		local p, info = padAt(pos)
		if p then
			r.padAt = now + PAD_COOLDOWN
			local dir = flatUnit(p.CFrame.LookVector) or look
			if info.up > 0 then
				h = dir * math.min(math.max(h.Magnitude, info.speed), Config.MOVE.ABS_CAP)
				y = info.up
				r.rise, r.riseLeft = y, MoveMath.JUMP_LOCK
				st.lock, st.coyote, gap = MoveMath.JUMP_LOCK, 0, nil
				hum:ChangeState(STATE.Freefall)
			else
				-- a strip pushes along the lane, whichever way you run it
				local along = if h:Dot(dir) < 0 then -dir else dir
				h = along * math.min(math.max(h.Magnitude, info.speed), Config.MOVE.ABS_CAP)
			end
			Bus.fire("Sfx", "dash")
			Bus.fire("MoveBurst", if info.up > 0 then "pad" else "strip")
		end
	end

	r.h = h
	r.wasGrounded = gap ~= nil
	r.sliding = st.sliding
	local speed = h.Magnitude
	hum.WalkSpeed = speed
	hum:Move(if speed > 0.1 then h / speed else Vector3.zero)
	root.AssemblyLinearVelocity = Vector3.new(h.X, y, h.Z)
end

local function dropCharacter()
	if rec then
		rec.align:Destroy()
		rec.attachment:Destroy()
		rec = nil
	end
end

local function setupCharacter(char: Model)
	dropCharacter()
	local hum = char:WaitForChild("Humanoid", 15)
	local root = char:WaitForChild("HumanoidRootPart", 15)
	if not hum or not root or player.Character ~= char then return end

	for _, s in { STATE.Jumping, STATE.FallingDown, STATE.Ragdoll, STATE.Climbing } do
		hum:SetStateEnabled(s, false)
	end
	hum.AutoJumpEnabled = false
	hum.BreakJointsOnDeath = false

	local attachment = Instance.new("Attachment")
	attachment.Name = "MoveFacing"
	attachment.Parent = root
	local align = Instance.new("AlignOrientation")
	align.Name = "MoveFacingAlign"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.MaxTorque = math.huge
	align.MaxAngularVelocity = math.huge
	align.Responsiveness = 60
	align.Enabled = false
	align.Parent = root

	rayParams.FilterDescendantsInstances = { char }
	local r = {
		char = char, hum = hum, root = root, align = align, attachment = attachment,
		lastPos = root.Position, holdUntil = os.clock() + HOLD_TIME, downed = false,
		downLook = Vector3.zAxis, rise = 0, riseLeft = 0, h = Vector3.zero, sliding = false, padAt = 0,
	}
	resetMotion(r)
	rec = r
end

-- Esc > Reset stays available in the lobby (unstuck) but not in a run
local function syncResetButton()
	local allowed = not inRun()
	for _ = 1, 10 do
		if allowed ~= not inRun() then return end
		if pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", allowed) then return end
		task.wait(0.5)
	end
end

function Movement.getSpeed(): number
	return if rec then rec.h.Magnitude else 0
end
-- our own flat velocity (what the camera and the speed effects follow)
function Movement.getVelocity(): Vector3
	return if rec then rec.h else Vector3.zero
end
function Movement.isGrounded(): boolean
	return rec ~= nil and rec.wasGrounded == true
end
-- the live root part, nil without a character
function Movement.getRoot(): BasePart?
	return if rec then rec.root else nil
end
function Movement.isSliding(): boolean
	return rec ~= nil and rec.sliding == true
end
-- seconds left, total
function Movement.getDashCooldown(): (number, number)
	return if rec then rec.state.dashReady else 0, Config.MOVE.DASH_COOLDOWN
end

function Movement.init(c)
	ctx = c
	Bus = c.Bus
	Bus.on("Action:Jump", function(pressed) if pressed then jumpQueued = true end end)
	Bus.on("Action:Dash", function(pressed) if pressed then dashQueued = true end end)
end

function Movement.start()
	Input = ctx.Input
	if not Input then warn("[Movement] Input controller is missing") return end
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
	player:GetAttributeChangedSignal("RunId"):Connect(syncResetButton)
	task.spawn(syncResetButton)

	for _, p in CollectionService:GetTagged(PAD_TAG) do addPad(p) end
	CollectionService:GetInstanceAddedSignal(PAD_TAG):Connect(addPad)
	CollectionService:GetInstanceRemovedSignal(PAD_TAG):Connect(function(p) pads[p] = nil end)

	player.CharacterAdded:Connect(setupCharacter)
	player.CharacterRemoving:Connect(dropCharacter)
	if player.Character then task.spawn(setupCharacter, player.Character) end
	RunService.PreSimulation:Connect(step)
end

return Movement
