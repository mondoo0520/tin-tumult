--!strict
-- LobbyFx: small moving touches in the lobby (gears, clock hand, stamp, fire flicker, beacons).
-- Purely visual and local. Instances opt in with the tag "LobbyFx" and the attribute "Fx":
--   Spin  (Speed rad/s, Axis Vector3)   turns around its pivot
--   Stamp (Lift studs, Period s)        lifts slowly, drops fast
--   Flicker / Blink                     on a Light or a neon part
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local TAG = "LobbyFx"
local RANGE = 320 -- studs from the camera; arenas are 4,096 away
local STEP = 1 / 30

type Entry = { inst: Instance, fx: string, base: CFrame?, speed: number, axis: Vector3, lift: number, period: number, bright: number, seed: number }
local entries: { [Instance]: Entry } = {}

local function num(inst: Instance, name: string, default: number): number
	local v = inst:GetAttribute(name)
	return if type(v) == "number" then v else default
end

local function add(inst: Instance)
	if entries[inst] then return end
	local fx = inst:GetAttribute("Fx")
	if type(fx) ~= "string" then return end
	local axis = inst:GetAttribute("Axis")
	entries[inst] = {
		inst = inst, fx = fx,
		base = if inst:IsA("PVInstance") then inst:GetPivot() else nil,
		speed = num(inst, "Speed", 1), axis = if typeof(axis) == "Vector3" then axis else Vector3.yAxis,
		lift = num(inst, "Lift", 3), period = num(inst, "Period", 4),
		bright = if inst:IsA("Light") then inst.Brightness else 1, seed = math.random() * 100,
	}
end

local function update(e: Entry, t: number)
	local inst, base = e.inst, e.base
	if e.fx == "Spin" and base then
		local rot = CFrame.fromAxisAngle(e.axis, (t * e.speed) % (2 * math.pi));
		(inst :: PVInstance):PivotTo(CFrame.new(base.Position) * rot * base.Rotation)
	elseif e.fx == "Stamp" and base then
		local p = (t % e.period) / e.period
		-- rest on the pad, rise, hang, slam
		local h = if p < 0.3 then 0 elseif p < 0.7 then math.sin((p - 0.3) / 0.4 * math.pi / 2) elseif p < 0.92 then 1 else 1 - ((p - 0.92) / 0.08) ^ 2;
		(inst :: PVInstance):PivotTo(base + Vector3.new(0, h * e.lift, 0))
	elseif e.fx == "Flicker" and inst:IsA("Light") then
		inst.Brightness = e.bright * (0.82 + 0.3 * math.noise(t * 5, e.seed))
	elseif e.fx == "Blink" and inst:IsA("BasePart") then
		inst.Transparency = if (t + e.seed) % 2 < 1 then 0 else 0.75
	end
end

CollectionService:GetInstanceAddedSignal(TAG):Connect(add)
CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(inst) entries[inst] = nil end)
for _, inst in CollectionService:GetTagged(TAG) do add(inst) end

local acc = 0
local player = Players.LocalPlayer
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < STEP then return end
	acc = 0
	local runId = player:GetAttribute("RunId")
	if type(runId) == "number" and runId ~= 0 then return end
	local camera = workspace.CurrentCamera
	if not camera then return end
	local eye, t = camera.CFrame.Position, workspace:GetServerTimeNow() % 100000
	for inst, e in entries do
		local base = e.base
		if not base or (base.Position - eye).Magnitude < RANGE then update(e, t) end
	end
end)
