--!nonstrict
-- Pylon (owner: RENDER): how a charge pylon looks on every client. The server owns the state and only writes attributes on the
-- tagged model (tag "TT_Pylon"): Progress 0..1, Used, Radius (studs). Everything here is read from those and eased between updates.
-- Cyan with a white heart. The ground ring never fills from the middle: only hostile marks do that. Contract section 20.
local CollectionService = game:GetService("CollectionService")
local Kit = require(script.Parent:WaitForChild("Kit"))

local Pylon = {}

local V, CF, Angles = Vector3.new, CFrame.new, CFrame.Angles
local sin, cos, tau = math.sin, math.cos, math.pi * 2
local C = Color3.fromRGB
local CYAN, PALE, DIM, WHITE, DARK = C(70, 215, 255), C(190, 245, 255), C(40, 130, 215), C(255, 255, 255), C(20, 70, 110)
local NEAR, FAR = 190, 215 -- full detail inside NEAR, only the light column beyond FAR
local BASE, TOP = 0.8, 10 -- column of light on the post, studs over the ground
local SEGMENTS = 10
local LINKS = 4
local RIM_N, BAND_N = 16, 20 -- pieces of the edge and of the progress band; each lies on the ground under it

local info, ctx
local items = {} -- [model] = state
local scanAt, clock = 0, 0

local function bundle() return { parts = {}, recs = {}, held = {} } end

local function meter(s)
	local gui = Instance.new("BillboardGui")
	gui.Name = "PylonMeter"
	gui.Size = UDim2.fromOffset(150, 80) -- centred on the server's label, the bar sits right under the words
	gui.StudsOffsetWorldSpace = V(0, 14, 0)
	gui.MaxDistance, gui.LightInfluence, gui.AlwaysOnTop = 220, 0, true
	gui.Adornee = s.root
	gui.Enabled = false
	local back = Instance.new("Frame")
	back.Size, back.BackgroundColor3, back.BackgroundTransparency, back.BorderSizePixel = UDim2.new(1, 0, 0, 16), C(8, 26, 38), 0.25, 0
	back.Position = UDim2.new(0, 0, 1, -16)
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0, 4)
	round.Parent = back
	back.Parent = gui
	s.cells = {}
	for i = 1, SEGMENTS do
		local f = Instance.new("Frame")
		f.Size = UDim2.new(1 / SEGMENTS, -4, 1, -6)
		f.Position = UDim2.new((i - 1) / SEGMENTS, 2, 0, 3)
		f.BackgroundColor3, f.BorderSizePixel, f.BackgroundTransparency = CYAN, 0, 0.8
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 2)
		c.Parent = f
		f.Parent = back
		s.cells[i] = f
	end
	gui.Parent = s.root
	s.gui = gui
end

local function setMeter(s, on: boolean)
	if s.gui.Enabled ~= on then s.gui.Enabled = on end
	if not on then return end
	local lit = s.shown * SEGMENTS
	for i, f in s.cells do
		local t = 0.82 - 0.82 * math.clamp(lit - i + 1, 0, 1)
		t = math.floor(t * 20 + 0.5) / 20
		if f.BackgroundTransparency ~= t then f.BackgroundTransparency = t end
	end
end

local function free(s)
	Kit.freeAll(s.e)
	Kit.freeAll(s.far)
	Kit.freeAll(s.linkE)
	Kit.freeAll(s.bandE)
	table.clear(s.links)
	s.near, s.beacon, s.band = false, nil, nil
end
local function forget(model)
	local s = items[model]
	if not s then return end
	free(s)
	s.gui:Destroy()
	items[model] = nil
end

local function scan()
	for model in items do
		if not model.Parent then forget(model) end
	end
	local o, size = info.origin, info.size or ctx.Config.ARENA_SIZE
	for _, model in CollectionService:GetTagged("TT_Pylon") do
		if not items[model] and model:IsDescendantOf(workspace) and model.PrimaryPart then
			local p = model:GetPivot().Position
			local x, z = p.X - o.X, p.Z - o.Z
			if x > -20 and z > -20 and x < size + 20 and z < size + 20 then
				local r = model:GetAttribute("Radius") or 10
				local s = {
					model = model, root = model.PrimaryPart, at = p, r = r, phase = (x + z) % 7,
					ground = Kit.ground(info.sampleY, x, z, r) + o,
					shown = model:GetAttribute("Progress") or 0, done = model:GetAttribute("Used") == true,
					e = bundle(), far = bundle(), linkE = bundle(), bandE = bundle(), links = {}, motes = 0, jag = 0,
				}
				s.lift = 0 -- how far the ground inside the edge stands over the middle
				for i = 0, 7 do
					local qx, qz = x + sin(i * tau / 8) * r, z + cos(i * tau / 8) * r
					s.lift = math.max(s.lift, s.ground:PointToObjectSpace(V(qx, info.sampleY(qx, qz), qz) + o).Y)
				end
				meter(s)
				items[model] = s
			end
		end
	end
end

-- a circle of n flat pieces that follows the ground, so slopes and ditches do not bury it
local function drape(s, n, radius, lift)
	local list, o, y = {}, info.origin, info.sampleY
	local cx, cz, step = s.at.X - o.X, s.at.Z - o.Z, tau / n
	for i = 1, n do
		local a = (i - 0.5) * step
		local function p(rad, turn) -- on the ground
			local x, z = cx + sin(a + turn) * rad, cz + cos(a + turn) * rad
			return V(x, y(x, z), z)
		end
		local along = p(radius, step / 2) - p(radius, -step / 2)
		local z = along.Unit
		local up = z:Cross(p(radius + 1.2, 0) - p(radius - 1.2, 0)).Unit
		if up.Y < 0 then up = -up end
		list[i] = CFrame.fromMatrix(p(radius, 0) + o + up * lift, up:Cross(z), up, z)
		list.len = math.max(list.len or 0, along.Magnitude)
	end
	return list
end

-- finished: burst, two ground waves, a flare on the head
local function celebrate(s, calm)
	local head = s.at + V(0, TOP, 0)
	Kit.puff("shock", s.ground * CF(0, 0.7 + s.lift, 0), CYAN, s.r * 7, 1, 0, 0, true)
	Kit.puff("shock", s.ground * CF(0, 1 + s.lift, 0), WHITE, s.r * 4.5, 1, 0, if calm then 0.5 else 0, true)
	Kit.puff("glow", head, if calm then CYAN else WHITE, 26, 1, 0, if calm then 0.6 else 0, true)
	Kit.puff("star", head, if calm then CYAN else WHITE, 30, 1, 0, if calm then 0.6 else 0, true)
	Kit.puff("spark", head, PALE, 1.1, 26, 55, 0, true)
	Kit.puff("spark", s.at + V(0, 1.5, 0), CYAN, 1, 14, 45, 0, true)
	s.burst = clock
end

local function closeBand(s)
	if not s.band then return end
	Kit.freeAll(s.bandE)
	s.band = nil
end
-- progress: pieces inside the edge light up one after another
local function openBand(s)
	s.band = {}
	local cfs = drape(s, BAND_N, s.r - 2.2, 0.55)
	for i = 1, BAND_N do
		s.band[i] = Kit.rec(s.bandE, "flat", "solid", DARK, 0.25, 0.3, true)
		Kit.setFlat(s.band[i], cfs[i], cfs.len * 0.88, 1.7)
	end
end

local function openNear(s)
	local e = s.e
	s.near = true
	s.floor = Kit.rec(e, "flat", "dot", CYAN, 0.7, 0, true)
	s.rim = {}
	local cfs = drape(s, RIM_N, s.r, 0.5)
	for i = 1, RIM_N do
		s.rim[i] = Kit.rec(e, "flat", "line", CYAN, 0.7, 0.2, true)
		Kit.setFlat(s.rim[i], cfs[i], cfs.len * 1.05, 2.4)
	end
	s.pull = Kit.rec(e, "arc", "line", PALE, 0.8, 0.3, true)
	s.wave = Kit.rec(e, "arc", "line", CYAN, 0.8, 0.3, true)
	s.tube = Kit.rec(e, "line", "line", CYAN, 1, 0, true)
	s.core = Kit.rec(e, "line", "line", WHITE, 1, 0.1, true)
	s.head = Kit.rec(e, "line", "dot", PALE, 1, 0.2, true)
	Kit.setFlat(s.floor, s.ground * CF(0, 0.35, 0), s.r * 4.6, s.r * 4.6)
end

-- crooked current from the head of the pylon to a player who is charging it
local function link(s, i, to: Vector3, jump: boolean, calm)
	local l = s.links[i]
	if not l then
		l = { core = {}, mid = {} }
		l.halo = Kit.rec(s.linkE, "line", "line", CYAN, 1, 0, true)
		for q = 1, 3 do l.core[q] = Kit.rec(s.linkE, "line", "line", WHITE, 1, 0.1, true) end
		Kit.fade(l.halo, 0.45)
		s.links[i] = l
		jump = true
	end
	local from = s.at + V(0, TOP, 0)
	Kit.setLine(l.halo, from, to, 1.8, 0.7)
	if jump then
		local k = if calm then 0 else 2.2
		for q = 1, 2 do l.mid[q] = V(math.random() - 0.5, math.random() - 0.3, math.random() - 0.5) * k end
	end
	local prev = from
	for q = 1, 3 do
		local at = if q == 3 then to else from:Lerp(to, q / 3) + l.mid[q]
		Kit.setLine(l.core[q], prev, at, 0.7, if q == 3 then 0.3 else 0.7)
		Kit.fade(l.core[q], if calm then 0.3 else 0.1)
		prev = at
	end
end

local function charging(s)
	local n = 0
	for idx, player in info.players do
		local root = ctx.RunClient.rootOf(idx)
		if root and not player:GetAttribute("Downed") then
			local p = root.Position
			if (p.X - s.at.X) ^ 2 + (p.Z - s.at.Z) ^ 2 <= s.r * s.r then
				n += 1
				s[n] = p
			end
		end
	end
	return n
end

local function draw(s, dt, cam, calm, paused)
	local target = s.model:GetAttribute("Progress") or 0
	if not s.done and s.model:GetAttribute("Used") then
		s.done, s.shown = true, 1
		Kit.freeAll(s.linkE)
		table.clear(s.links)
		celebrate(s, calm)
	end
	local dist = (cam - s.at).Magnitude
	-- light column: finds the pylon from anywhere in the arena; gone once it is used up
	if not s.done and not s.beacon then s.beacon = Kit.rec(s.far, "line", "line", CYAN, 0.9, 0, true) end
	if s.done and s.beacon then Kit.freeAll(s.far); s.beacon = nil end

	if s.near and dist > FAR then
		Kit.freeAll(s.e)
		Kit.freeAll(s.linkE)
		closeBand(s)
		table.clear(s.links)
		s.near = false
	elseif not s.near and dist < NEAR then
		openNear(s)
	end

	local n = if s.done or paused then 0 else charging(s)
	s.live = (s.live or 0) + ((if n > 0 then 1 else 0) - (s.live or 0)) * math.min(1, dt * 9)
	local live = s.live
	if s.beacon then
		local base = s.at + V(0, TOP + 0.5, 0)
		local wide = 2.6 + dist * 0.012 + 1.6 * live
		Kit.setLine(s.beacon, base + V(0, 60 + 30 * live, 0), base, wide * 0.3, wide)
		Kit.fade(s.beacon, 0.5 - 0.35 * live, "tail")
	end
	if not s.done then s.shown += (target - s.shown) * math.min(1, dt * 7) end
	setMeter(s, not s.done and s.shown > 0.01 and s.near)
	if not s.near then return end

	local g, r, p = s.ground, s.r, s.shown
	-- the light on the post is drawn just in front of it
	local foot, crown = Kit.towards(s.at + V(0, BASE, 0), 2.4), Kit.towards(s.at + V(0, TOP, 0), 2.4)
	if s.done then
		local since = clock - (s.burst or -10)
		local calmDown = math.clamp(since / 1.2, 0, 1)
		Kit.setLine(s.tube, foot, crown, 5 - 1.4 * calmDown)
		Kit.setLine(s.core, foot, crown, 2 - 0.6 * calmDown)
		Kit.tint(s.core, PALE)
		Kit.fade(s.tube, 0.3)
		Kit.fade(s.core, 0.3)
		Kit.setSpot(s.head, crown, V(0, 1, 0), 5, 5)
		closeBand(s)
		Kit.fade(s.floor, 0.6 + 0.35 * calmDown)
		Kit.hide(s.pull)
		if since < 0.7 then
			local f = since / 0.7
			Kit.setArc(s.wave, g * CF(0, 0.6 + s.lift, 0), r * (1 + 1.6 * (1 - (1 - f) ^ 2)), 5 * (1 - 0.6 * f))
			Kit.fade(s.wave, f * f)
		else
			Kit.hide(s.wave)
		end
		for _, q in s.rim do
			if calmDown >= 1 then Kit.hide(q) else Kit.fade(q, 0.5 + 0.5 * calmDown) end
		end
		return
	end

	-- where to stand
	local beat = if calm then 0.5 else 0.5 + 0.5 * sin(clock * (if n > 0 then 9 else 2.2) + s.phase)
	for _, q in s.rim do Kit.fade(q, 0.3 * (1 - live) + 0.15 * beat) end
	Kit.fade(s.floor, 0.9 - 0.25 * live)
	-- how far: a bright band sweeping round the inside of the ring, and the post filling with light
	local drain = p > 0.01 and n == 0
	if p > 0.01 then
		if not s.band then openBand(s) end
		for i, q in s.band do
			local lit = p * BAND_N > i - 0.5
			Kit.tint(q, if not lit then DARK elseif drain then DIM else PALE)
			Kit.fade(q, if not lit then 0.55 elseif drain then 0.1 + 0.35 * beat else 0)
		end
		local level = foot:Lerp(crown, p)
		Kit.setLine(s.tube, foot, level, 4.6 + 0.6 * beat * live)
		Kit.setLine(s.core, foot, level, 1.8)
		Kit.tint(s.tube, if drain then DIM else CYAN)
		Kit.tint(s.core, if drain then CYAN else WHITE)
		Kit.fade(s.tube, 0.1)
		Kit.fade(s.core, if drain then 0.4 else 0)
		local flare = 2.4 + 2 * live + 0.6 * beat
		Kit.setSpot(s.head, level, V(0, 1, 0), flare, flare)
	else
		closeBand(s)
		Kit.hide(s.tube)
		Kit.hide(s.core)
		Kit.setSpot(s.head, crown, V(0, 1, 0), 3 + 0.6 * beat, 3 + 0.6 * beat)
	end
	Kit.fade(s.head, 0.35 - 0.3 * live)
	-- being charged: rings drawn in towards the post, sparks rising, current to every player inside
	if n > 0 then
		local k = clock * 1.5 % 1
		Kit.setArc(s.pull, g * CF(0, 0.6 + s.lift * 0.6, 0), (r - 3.5) * (1 - k) + 1.6, 1.6)
		Kit.fade(s.pull, 0.25 + 0.6 * (1 - math.min(k, 1 - k) * 2))
		s.motes += dt * (12 + 16 * p)
		while s.motes >= 1 do
			s.motes -= 1
			local a, q = math.random() * tau, r * math.sqrt(math.random())
			Kit.puff("mote", (g * CF(sin(a) * q, 0.4, cos(a) * q)).Position, PALE, 1, 1, 10 + 12 * p, 0, true)
		end
		s.jag += dt
		local jump = not calm and s.jag > 0.06
		if jump then s.jag = 0 end
		if #s.links > n then
			Kit.freeAll(s.linkE)
			table.clear(s.links)
		end
		for i = 1, math.min(n, LINKS) do link(s, i, s[i] - V(0, 0.4, 0), jump, calm) end
	else
		Kit.hide(s.pull)
		if #s.links > 0 then
			Kit.freeAll(s.linkE)
			table.clear(s.links)
		end
	end
	Kit.hide(s.wave)
end

function Pylon.begin(i, c)
	info, ctx = i, c
	scanAt = 0
end

function Pylon.clear()
	for model in items do forget(model) end
end

function Pylon.stop()
	Pylon.clear()
	info = nil
end

function Pylon.step(frame, calm: boolean)
	if not info then return end
	local paused = info.isPaused()
	clock += if paused then 0 else frame.dt
	scanAt -= frame.dt
	if scanAt <= 0 then
		scanAt = 0.5
		scan()
	end
	local cam = V(frame.camX, frame.camY, frame.camZ) + info.origin
	for model, s in items do
		if model.Parent then draw(s, frame.dt, cam, calm, paused) end
	end
end

return Pylon
