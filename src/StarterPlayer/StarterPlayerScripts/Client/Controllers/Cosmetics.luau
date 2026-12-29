--!nonstrict
-- Cosmetics (owner: SHOP): trails and auras for every player, made on this client only.
-- Driven by events (attribute, character, root part streaming in); nothing runs per frame.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local Cosmetics = {}

local TAG = "TT_Cosmetic"
local TELEPORT_MUTE = 1.5 -- seconds without a trail around a lobby <-> arena jump, so it draws no streak

local byId = {}
local states = {} -- [Player] = { conns, charConns, made = { Instance }, key, root, queued }

local function track(list, inst)
	table.insert(list, inst)
	return inst
end

local function attachment(root, pos: Vector3, list)
	local a = Instance.new("Attachment")
	a.Name = TAG
	a.Position = pos
	a.Parent = root
	return track(list, a)
end

local function colors(style)
	local a = typeof(style.color) == "Color3" and style.color or Color3.new(1, 1, 1)
	local b = typeof(style.color2) == "Color3" and style.color2 or a
	return ColorSequence.new(a, b)
end

local function feetY(root): number
	local hum = root.Parent and root.Parent:FindFirstChildOfClass("Humanoid")
	local hip = hum and hum.HipHeight or 2
	if hum and hum.RigType == Enum.HumanoidRigType.R6 then hip += 2 end -- R6 measures from the legs' top
	return -(root.Size.Y / 2 + hip)
end

local function makeTrail(root, style, list)
	local w = math.clamp(tonumber(style.width) or 1, 0.2, 4)
	local y = -0.6
	local t = Instance.new("Trail")
	t.Name = TAG
	t.Attachment0 = attachment(root, Vector3.new(0, y + w / 2, 0.4), list)
	t.Attachment1 = attachment(root, Vector3.new(0, y - w / 2, 0.4), list)
	t.FaceCamera = true
	t.Color = colors(style)
	t.Transparency = NumberSequence.new(0.25, 1)
	t.WidthScale = NumberSequence.new(1, 0.15)
	t.Lifetime = math.clamp(tonumber(style.life) or 0.4, 0.1, 2)
	t.MinLength = 0.2
	t.MaxLength = 60
	t.LightEmission = style.glow and 0.9 or 0
	t.LightInfluence = style.glow and 0 or 1
	t.Parent = root
	return track(list, t)
end

-- Two half-circle beams between two attachments: a thin ring with no mesh and no per-frame work.
local function makeRing(root, style, list)
	local r = 2.1
	local y = feetY(root) + 0.2
	local a0 = attachment(root, Vector3.zero, list)
	local a1 = attachment(root, Vector3.zero, list)
	-- a beam bends along its attachments' X axes, so both point sideways
	a0.CFrame = CFrame.fromMatrix(Vector3.new(-r, y, 0), Vector3.zAxis, Vector3.yAxis)
	a1.CFrame = CFrame.fromMatrix(Vector3.new(r, y, 0), -Vector3.zAxis, Vector3.yAxis)
	for _, side in { 1, -1 } do
		local b = Instance.new("Beam")
		b.Name = TAG
		b.Attachment0, b.Attachment1 = a0, a1
		b.CurveSize0, b.CurveSize1 = side * r * 4 / 3, side * r * 4 / 3
		b.Segments = 20
		b.Width0, b.Width1 = 0.22, 0.22
		b.FaceCamera = true
		b.Color = colors(style)
		b.Transparency = NumberSequence.new(0.25)
		b.LightEmission, b.LightInfluence = 0.8, 0
		b.Parent = root
		track(list, b)
	end
end

local function makeParticles(root, style, list)
	local smoke = style.kind == "smoke"
	local at = attachment(root, Vector3.new(0, feetY(root) + 0.3, 0), list)
	local p = Instance.new("ParticleEmitter")
	p.Name = TAG
	p.Texture = smoke and "rbxasset://textures/particles/smoke_main.dds" or "rbxasset://textures/particles/sparkles_main.dds"
	p.Color = colors(style)
	p.EmissionDirection = Enum.NormalId.Top
	p.SpreadAngle = Vector2.new(65, 65)
	if smoke then
		p.Rate, p.Lifetime, p.Speed = 5, NumberRange.new(0.9, 1.4), NumberRange.new(1, 2)
		p.Size = NumberSequence.new(0.5, 1.8)
		p.Transparency = NumberSequence.new(0.65, 1)
		p.Rotation, p.RotSpeed = NumberRange.new(0, 360), NumberRange.new(-30, 30)
	else
		p.Rate, p.Lifetime, p.Speed = 9, NumberRange.new(0.35, 0.7), NumberRange.new(3, 6)
		p.Size = NumberSequence.new(0.28, 0)
		p.Transparency = NumberSequence.new(0, 0.6)
		p.Acceleration = Vector3.new(0, -9, 0)
		p.LightEmission, p.LightInfluence = 1, 0
	end
	p.Parent = at
	track(list, p)
end

-- Pure apart from creating instances under `root`. Returns the list of things made.
function Cosmetics.build(root: BasePart, trailItem, auraItem)
	local list = {}
	if trailItem and type(trailItem.style) == "table" then makeTrail(root, trailItem.style, list) end
	if auraItem and type(auraItem.style) == "table" then
		if auraItem.style.kind == "ring" then
			makeRing(root, auraItem.style, list)
		else
			makeParticles(root, auraItem.style, list)
		end
	end
	return list
end

function Cosmetics.parse(json): (string?, string?)
	if type(json) ~= "string" or json == "" then return nil, nil end
	local ok, t = pcall(HttpService.JSONDecode, HttpService, json)
	if not ok or type(t) ~= "table" then return nil, nil end
	local function pick(slot)
		local item = type(t[slot]) == "string" and byId[t[slot]]
		return item and item.kind == "cosmetic" and item.slot == slot and item.id or nil
	end
	return pick("trail"), pick("aura")
end

local function clear(st)
	for _, inst in st.made do pcall(inst.Destroy, inst) end
	table.clear(st.made)
	st.key, st.root = nil, nil
end

local function setTrail(st, on: boolean)
	for _, inst in st.made do
		if inst:IsA("Trail") then
			if on then inst:Clear() end
			inst.Enabled = on
		end
	end
end

local function apply(player)
	local st = states[player]
	if not st then return end
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local trail, aura = Cosmetics.parse(player:GetAttribute("Cosmetics"))
	if not root or not root:IsA("BasePart") or not (trail or aura) then
		clear(st)
		return
	end
	local key = (trail or "") .. "|" .. (aura or "")
	if st.root == root and st.key == key and st.made[1] and st.made[1].Parent then return end
	clear(st)
	st.made = Cosmetics.build(root, trail and byId[trail], aura and byId[aura])
	st.key, st.root = key, root
	if os.clock() < st.mutedUntil then setTrail(st, false) end
end

local function queue(player)
	local st = states[player]
	if not st or st.queued then return end
	st.queued = true
	task.defer(function()
		st.queued = false
		local ok, err = pcall(apply, player)
		if not ok then warn("[Cosmetics] " .. tostring(err)) end
	end)
end

local function watchCharacter(player)
	local st = states[player]
	if not st then return end
	for _, c in st.charConns do c:Disconnect() end
	table.clear(st.charConns)
	local char = player.Character
	if char then
		-- the root part (and the Humanoid, whose height we need) can stream in after the model
		local function onChild(child)
			if child.Name == "HumanoidRootPart" or child:IsA("Humanoid") then queue(player) end
		end
		table.insert(st.charConns, char.ChildAdded:Connect(function(child)
			if child:IsA("Humanoid") then st.key = nil end
			onChild(child)
		end))
		table.insert(st.charConns, char.ChildRemoved:Connect(onChild))
	end
	queue(player)
end

local function add(player)
	if states[player] then return end
	local st = { conns = {}, charConns = {}, made = {}, queued = false, mutedUntil = 0 }
	states[player] = st
	local function on(signal, fn) table.insert(st.conns, signal:Connect(fn)) end
	on(player:GetAttributeChangedSignal("Cosmetics"), function() queue(player) end)
	on(player.CharacterAdded, function() watchCharacter(player) end)
	on(player.CharacterRemoving, function() clear(st) end)
	on(player:GetPropertyChangedSignal("Character"), function() watchCharacter(player) end)
	on(player:GetAttributeChangedSignal("RunId"), function()
		st.mutedUntil = os.clock() + TELEPORT_MUTE
		setTrail(st, false)
		task.delay(TELEPORT_MUTE + 0.05, function()
			if states[player] == st and os.clock() >= st.mutedUntil then setTrail(st, true) end
		end)
	end)
	watchCharacter(player)
end

local function remove(player)
	local st = states[player]
	if not st then return end
	states[player] = nil
	for _, c in st.conns do c:Disconnect() end
	for _, c in st.charConns do c:Disconnect() end
	clear(st)
end
Cosmetics._add, Cosmetics._remove = add, remove

function Cosmetics.loadDefs(shared)
	local ok, d = pcall(function() return require(shared.Defs.Shop) end)
	byId = ok and type(d) == "table" and d.byId or {}
end

function Cosmetics.init(ctx)
	Cosmetics.loadDefs(ctx.Shared)
	Players.PlayerAdded:Connect(add)
	Players.PlayerRemoving:Connect(remove)
	for _, player in Players:GetPlayers() do add(player) end
end

return Cosmetics
