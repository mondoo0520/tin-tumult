--!nonstrict
-- SpeedFx: the player's own sense of speed (contract section 18). Thin streaks at the screen edges, wind that
-- rises with speed, dust and sparks at the feet. Field of view and camera lean live in CameraCtl.
-- Game settings: "speedFx" switches everything off, "flash" = "less" leaves a faint version.
-- The streaks are Beams a few studs in front of the camera, along the outer rim of the view only, so they
-- never cover the character. Nothing is created per frame: attachments move, transparency has fixed steps.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local SpeedFx = {}

local LINES = 24
local DEPTH = 4            -- studs in front of the camera where a streak starts
local LENGTH = 0.16        -- share of its depth
local STEPS = 10           -- transparency steps
local FROM = 0.22          -- share of the way from run speed to the slide cap where the streaks start
local INNER, OUTER = 0.80, 1.25 -- a streak travels this part of the way from the centre to the screen edge
local CALM = 0.35
local BURST_TIME = 0.35
local DUST, SPARK = Color3.fromRGB(196, 160, 120), Color3.fromRGB(255, 190, 90)

local ctx, holder          -- holder: an invisible part that sits on the camera
local shown = false
local levels = {}          -- [0..STEPS] = NumberSequence, 0 = invisible
local on, calm = true, false
local lines = {}           -- { beam, near, far, nx, ny, phase, rate, seen }
local level, burst = 0, 0  -- smoothed speed share 0..1; seconds left of a dash burst
local feet                 -- { root, dust, sparks, trail, state }

local function build()
	holder = Instance.new("Part")
	holder.Name = "SpeedFx"
	holder.Size, holder.Transparency = Vector3.new(0.05, 0.05, 0.05), 1
	holder.Anchored, holder.CanCollide, holder.CanTouch, holder.CanQuery, holder.CastShadow = true, false, false, false, false
	for k = 0, STEPS do
		local t = 1 - k / STEPS * 0.8
		levels[k] = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.6, t), NumberSequenceKeypoint.new(1, 1) })
	end
	local rng = Random.new(7)
	for i = 1, LINES do
		local angle = (i - 0.5 + rng:NextNumber(-0.35, 0.35)) / LINES * math.pi * 2
		-- a point on the border of the view (1 = edge); a streak keeps its offset and comes closer, so it runs outwards
		local c, s = math.cos(angle), math.sin(angle)
		local m = math.max(math.abs(c), math.abs(s))
		local far, near, beam = Instance.new("Attachment"), Instance.new("Attachment"), Instance.new("Beam")
		far.Parent, near.Parent = holder, holder
		beam.Attachment0, beam.Attachment1 = far, near
		beam.FaceCamera, beam.Segments, beam.LightInfluence, beam.LightEmission = true, 2, 0, 0.35
		beam.Width0, beam.Width1 = 0.006, if i % 3 == 0 then 0.026 else 0.018
		beam.Color = ColorSequence.new(Color3.new(1, 1, 1))
		beam.Transparency, beam.Enabled = levels[0], false
		beam.Parent = holder
		lines[i] = { beam = beam, near = near, far = far, nx = c / m, ny = s / m, phase = rng:NextNumber(), rate = rng:NextNumber(1.6, 2.8), seen = 0 }
	end
	holder.Parent = workspace.CurrentCamera
end

local function emitter(parent, texture, color, size, life, rate, light)
	local e = Instance.new("ParticleEmitter")
	e.Texture, e.Color, e.Size = texture, ColorSequence.new(color), size
	e.Lifetime, e.Rate, e.LightEmission = life, rate, light
	e.Transparency = NumberSequence.new(0.45, 1)
	e.Speed, e.SpreadAngle, e.Rotation = NumberRange.new(3, 9), Vector2.new(35, 35), NumberRange.new(0, 360)
	e.EmissionDirection = Enum.NormalId.Top
	e.Enabled = false
	e.Parent = parent
	return e
end

local function dropFeet()
	if not feet then return end
	for _, x in feet.made do x:Destroy() end
	feet = nil
end

local function setupFeet(root)
	dropFeet()
	local hum = root.Parent and root.Parent:FindFirstChildOfClass("Humanoid")
	local down = -((hum and hum.HipHeight or 2) + root.Size.Y / 2 - 0.3)
	local made = {}
	local function at(name, x)
		local a = Instance.new("Attachment")
		a.Name, a.Position = name, Vector3.new(x, down, 0.6)
		a.Parent = root
		table.insert(made, a)
		return a
	end
	local mid, left, right = at("SpeedFeet", 0), at("SpeedFeetL", -0.7), at("SpeedFeetR", 0.7)
	local dust = emitter(mid, "rbxasset://textures/particles/smoke_main.dds", DUST, NumberSequence.new(0.5, 1.4), NumberRange.new(0.2, 0.35), 16, 0)
	-- low, thin and spread to the sides: the camera looks from behind, so a tall cloud would hide the character
	dust.Transparency, dust.Speed, dust.SpreadAngle = NumberSequence.new(0.7, 1), NumberRange.new(2, 5), Vector2.new(80, 80)
	local sparks = emitter(mid, "rbxasset://textures/particles/sparkles_main.dds", SPARK, NumberSequence.new(0.35, 0), NumberRange.new(0.2, 0.4), 40, 0.8)
	sparks.Speed, sparks.Acceleration = NumberRange.new(8, 16), Vector3.new(0, -60, 0)
	local trail = Instance.new("Trail")
	trail.Attachment0, trail.Attachment1 = left, right
	trail.FaceCamera, trail.Lifetime, trail.LightEmission = true, 0.22, 0.6
	trail.Color = ColorSequence.new(SPARK, DUST)
	trail.Transparency = NumberSequence.new(0.55, 1)
	trail.WidthScale = NumberSequence.new(0.5, 0)
	trail.Enabled = false
	trail.Parent = root
	table.insert(made, trail)
	feet = { root = root, dust = dust, sparks = sparks, trail = trail, made = made, state = 0 }
end

-- 0 off, 1 dust, 2 dust + trail, 3 dust + trail + sparks (sliding)
local function setFeet(state: number)
	if not feet or feet.state == state then return end
	feet.state = state
	feet.dust.Enabled = state == 1 or state == 3
	feet.trail.Enabled = state >= 2 and not calm
	feet.sparks.Enabled = state == 3 and not calm
end

local function drawLines(strength: number, dt: number, share: number)
	local show = strength > 0.02
	if shown ~= show then
		shown = show
		for _, l in lines do l.beam.Enabled = show end
	end
	if not show then return end
	local camera = workspace.CurrentCamera
	if holder.Parent ~= camera then holder.Parent = camera end
	holder.CFrame = camera.CFrame
	local view = camera.ViewportSize
	local ry = math.tan(math.rad(camera.FieldOfView) / 2) * DEPTH * INNER
	local rx = ry * view.X / math.max(view.Y, 1)
	for _, l in lines do
		local p = (l.phase + dt * l.rate * (0.7 + share)) % 1
		l.phase = p
		local z = DEPTH * INNER / (INNER + (OUTER - INNER) * p)
		l.near.Position = Vector3.new(l.nx * rx, l.ny * ry, -z)
		l.far.Position = Vector3.new(l.nx * rx, l.ny * ry, -z * (1 + LENGTH))
		local k = math.floor(math.min(strength, 1) * math.sin(p * math.pi) * STEPS + 0.5)
		if k ~= l.seen then
			l.seen = k
			l.beam.Transparency = levels[k]
		end
	end
end

local function step(dt: number)
	local Movement, MOVE = ctx.Movement, ctx.Config.MOVE
	local gain = if not on or GuiService.ReducedMotionEnabled then 0 elseif calm then CALM else 1
	local root = Movement.getRoot()
	if feet and feet.root ~= root then dropFeet() end
	local speed = if root then Movement.getSpeed() else 0
	local share = math.clamp((speed - MOVE.RUN_SPEED) / (MOVE.SLIDE_CAP - MOVE.RUN_SPEED), 0, 1)
	level += (share - level) * (1 - math.exp(-6 * dt))
	burst = math.max(0, burst - dt)

	local kick = burst / BURST_TIME
	drawLines(math.max((level - FROM) / (1 - FROM), kick * 0.9) * gain, dt, level)
	ctx.Audio.setWind(if on then math.max(level, kick * 0.6, math.clamp(speed / MOVE.RUN_SPEED, 0, 1) * 0.12) else 0)

	if gain <= 0 or not root then
		setFeet(0)
		return
	end
	if not feet then setupFeet(root) end
	local grounded = Movement.isGrounded()
	if Movement.isSliding() and speed > MOVE.RUN_SPEED * 0.6 then setFeet(3)
	elseif level > 0.3 and not grounded then setFeet(2)
	elseif grounded and speed > MOVE.RUN_SPEED * 0.9 then setFeet(1)
	else setFeet(0) end
end

function SpeedFx.init(c)
	ctx = c
	c.Bus.on("SettingChanged", function(id, value)
		if id == "speedFx" then on = value == true
		elseif id == "flash" then
			calm = value == "less"
			setFeet(0)
		end
	end)
	c.Bus.on("MoveBurst", function(kind)
		burst = BURST_TIME
		if not feet or not on then return end
		feet.dust:Emit(if calm then 2 else 5)
		if not calm and kind ~= "dash" then feet.sparks:Emit(16) end
	end)
end

function SpeedFx.start()
	if not (ctx.Movement and ctx.Movement.getRoot and ctx.Audio and ctx.Audio.setWind) then
		warn("[SpeedFx] Movement or Audio is missing")
		return
	end
	build()
	-- after the camera of this frame, or the streaks would swim
	RunService:BindToRenderStep("TT_SpeedFx", Enum.RenderPriority.Last.Value, step)
end

return SpeedFx
