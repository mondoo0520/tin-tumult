--!nonstrict
-- Pools and ground helpers for FxRender. Three primitives (contract section 20):
--   rec  = textured Beam(s): "line" (faces the camera), "arc" (ring or sector lying in a ground frame), "flat" (strip lying in a frame)
--   area = flat disc, ring or sector (one CylinderHandleAdornment), only as the ground under a glowing edge
--   puff = one-shot burst from a pooled ParticleEmitter; hold = the same emitter borrowed for the life of an effect
--   part = small rounded solid, only for real objects (can, hubcap, wrench, pot, hostile ball)
-- All beams and emitters hang on one invisible anchored part at the world origin, so attachment space = world space.
local Kit = {}

local V, CF, Angles = Vector3.new, CFrame.new, CFrame.Angles
local sin, cos, pi, tan, floor = math.sin, math.cos, math.pi, math.tan, math.floor
local PARK = CF(0, 5000, 0)
local PART_CAP = { 40, 70, 110 }
local BEAM_CAP = { 130, 240, 400 }
local BEAM_RESERVE = 250 -- extra room only danger marks and owner-bound effects may use
local PUFFS = { 160, 340, 620 } -- friendly particles per second
local SHARE = { 0.45, 0.75, 1 } -- share of the asked particle count

local T = "rbxasset://textures/"
local TEX = {
	line = "rbxassetid://11437109125", -- soft white strip with a few glints (Creator Store decal 11437109182, public)
	plasma = "rbxassetid://119094363918228", -- two thin currents winding round each other (Creator Store decal 86406621856457, public)
	dot = T .. "particles/explosion01_implosion_main.dds", -- soft white spot, visible radius about 0.2 of the picture
	ring = T .. "particles/explosion01_shockwave_main.dds", -- soft ring, outer radius about 0.27 of the picture
	smoke = T .. "particles/smoke_main.dds",
	star = T .. "particles/sparkles_main.dds",
	solid = "",
}
Kit.TEX = TEX
Kit.DOT = 2.4 -- picture size per visible diameter of "dot"

Kit.tier = 3
Kit.folder = nil
Kit.partsUsed, Kit.beamsUsed = 0, 0
local frame -- current frame table while stepping
local now, budget = 0, 0
local stage

function Kit.setFrame(f)
	frame = f
	now += f.dt
	budget = math.min(budget + PUFFS[Kit.tier] * f.dt, PUFFS[Kit.tier] * 0.4)
end

function Kit.stage()
	if stage and stage.Parent then return stage end
	stage = Instance.new("Part")
	stage.Name = "FxStage"
	stage.Anchored, stage.Transparency, stage.Size = true, 1, V(1, 1, 1)
	stage.CanCollide, stage.CanTouch, stage.CanQuery, stage.CastShadow = false, false, false, false
	stage.CFrame = CFrame.identity
	stage.Parent = Kit.folder
	return stage
end
local function attachment()
	local a = Instance.new("Attachment")
	a.Parent = Kit.stage()
	return a
end

-- solids ------------------------------------------------------------------------------------------------
local SHAPES = { Ball = {}, Cylinder = {}, Dart = {} }
local shapeOf = {} -- [part] = pool it goes back to
local function newPart(shape)
	local p: any = Instance.new("Part")
	if shape == "Dart" then -- stretched ball, long axis = Z
		local m = Instance.new("SpecialMesh")
		m.MeshType = Enum.MeshType.Sphere
		m.Parent = p
	else
		p.Shape = Enum.PartType[shape]
	end
	shapeOf[p] = SHAPES[shape]
	p.Anchored, p.Massless = true, true
	p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = false, false, false, false
	p.CFrame = PARK
	p.Parent = Kit.folder
	return p
end
-- Borrow a part into effect e. Returns nil when the budget is used up.
function Kit.part(e, shape: string, size: Vector3, color: Color3, mat: Enum.Material?, transp: number?, important: boolean?)
	if Kit.partsUsed >= PART_CAP[Kit.tier] + (if important then 40 else 0) then return nil end
	Kit.partsUsed += 1
	local p = table.remove(SHAPES[shape]) or newPart(shape)
	p.Size, p.Color, p.Material, p.Transparency = size, color, mat or Enum.Material.Metal, transp or 0
	table.insert(e.parts, p)
	return p
end
-- queue a part move for this frame's BulkMoveTo
function Kit.move(p, cf: CFrame)
	if not p then return end
	local n = frame.n + 1
	frame.n = n
	frame.parts[n], frame.cfs[n] = p, cf
end
function Kit.park(p) Kit.move(p, PARK) end

-- beams -------------------------------------------------------------------------------------------------
-- cached sequences: transparency in steps of 1/40, colours by value
local flatSeq, tailSeq, endSeq = {}, {}, {}
local NK = NumberSequenceKeypoint.new
for i = 0, 40 do
	local t = i / 40
	flatSeq[i] = NumberSequence.new(t)
	tailSeq[i] = NumberSequence.new({ NK(0, 1), NK(0.5, 1 - (1 - t) * 0.35), NK(1, t) })
	endSeq[i] = NumberSequence.new({ NK(0, 1), NK(0.25, t), NK(0.75, t), NK(1, 1) })
end
local SEQ = { flat = flatSeq, tail = tailSeq, ends = endSeq }
local colorSeq = {}
function Kit.seq(c: Color3)
	local s = colorSeq[c]
	if not s then s = ColorSequence.new(c); colorSeq[c] = s end
	return s
end

local free = {} -- [kind .. tex] = { rec }
local BEAMS_OF = { line = 1, flat = 1, arc = 4 } -- an arc uses one beam per quarter turn
local BRIGHT = { line = 2.2, plasma = 3 } -- soft pictures need lifting on bright ground
local function newBeam(kind, tex, a0, a1)
	local b = Instance.new("Beam")
	b.Enabled = false
	b.Texture, b.TextureMode, b.TextureLength, b.TextureSpeed = TEX[tex], Enum.TextureMode.Stretch, 1, 0
	b.FaceCamera = kind == "line"
	b.Segments = if kind == "arc" then 8 elseif kind == "line" then 3 else 1
	b.LightInfluence = 0
	b.Brightness = BRIGHT[tex] or 1
	b.CurveSize0, b.CurveSize1 = 0, 0
	b.Attachment0, b.Attachment1 = a0, a1
	b.Parent = Kit.stage()
	return b
end
-- glow: 0 = paints over (dark or saturated colours), 1 = adds light. z = studs drawn towards the camera
function Kit.rec(e, kind: string, tex: string, color: Color3, glow: number, z: number?, important: boolean?)
	local n = BEAMS_OF[kind]
	if Kit.beamsUsed + n > BEAM_CAP[Kit.tier] + (if important then BEAM_RESERVE else 0) then return nil end
	Kit.beamsUsed += n
	local key = kind .. tex
	local pool = free[key]
	if not pool then pool = {}; free[key] = pool end
	local r = table.remove(pool)
	if not r then
		local a = { attachment(), attachment() }
		r = { kind = kind, n = n, pool = pool, a = a, bs = { newBeam(kind, tex, a[1], a[2]) } }
		for i = 2, n do
			a[i + 1] = attachment()
			r.bs[i] = newBeam(kind, tex, a[i], a[i + 1])
		end
	end
	for _, b in r.bs do b.LightEmission, b.ZOffset = glow, z or 0 end
	r.t, r.shape, r.color, r.w0, r.w1, r.on = -1, nil, nil, nil, nil, 0
	Kit.tint(r, color)
	Kit.fade(r, 0)
	table.insert(e.recs, r)
	return r
end
-- flat ground area. Same handle as rec for tint, fade and hide.
local AREA_CAP = { 60, 90, 120 }
local areas, areasUsed = {}, 0
function Kit.area(e, color: Color3, t: number)
	if areasUsed >= AREA_CAP[Kit.tier] then return nil end
	areasUsed += 1
	local r = table.remove(areas)
	if not r then
		local d = Instance.new("CylinderHandleAdornment")
		d.Adornee, d.AlwaysOnTop, d.Height = Kit.stage(), false, 0.08
		d.Visible = false
		d.Parent = Kit.stage()
		r = { d = d }
	end
	r.d.Color3, r.d.Transparency, r.color = color, t, color
	table.insert(e.recs, r)
	return r
end
function Kit.tint(r, color: Color3)
	if not r or r.color == color then return end
	r.color = color
	if r.d then r.d.Color3 = color return end
	local s = Kit.seq(color)
	for _, b in r.bs do b.Color = s end
end
-- shape: "flat" (default), "tail" (start clear, end strong), "ends" (both ends clear)
function Kit.fade(r, t: number, shape: string?)
	if not r then return end
	if r.d then r.d.Transparency = t return end
	local i = math.clamp(floor(t * 40 + 0.5), 0, 40)
	if i == r.t and shape == r.shape then return end
	r.t, r.shape = i, shape
	local s = SEQ[shape or "flat"][i]
	for q, b in r.bs do
		b.Transparency = if shape == "tail" and r.on > 1 then flatSeq[floor(40 - (40 - i) * math.min(1, q / math.max(r.on, 1)) + 0.5)] else s
	end
end
local function width(r, w0, w1, n)
	if r.w0 == w0 and r.w1 == w1 and r.wn == n then return end
	r.w0, r.w1, r.wn = w0, w1, n
	for i = 1, n do -- a taper runs over the whole strip
		local b = r.bs[i]
		b.Width0, b.Width1 = w0 + (w1 - w0) * (i - 1) / n, w0 + (w1 - w0) * i / n
	end
end
local function show(r, count) -- how many of its beams are on
	if r.on == count then return end
	for i, b in r.bs do b.Enabled = i <= count end
	r.on = count
end
function Kit.hide(r)
	if not r then return end
	if r.d then r.d.Visible = false return end
	show(r, 0)
end
-- camera-facing strip from p0 to p1
function Kit.setLine(r, p0: Vector3, p1: Vector3, w0: number, w1: number?)
	if not r then return end
	r.a[1].Position, r.a[2].Position = p0, p1
	width(r, w0, w1 or w0, 1)
	show(r, 1)
end
-- soft spot stretched between the two sides of `at` (uses the "dot" picture)
function Kit.setSpot(r, at: Vector3, dir: Vector3, len: number, wide: number)
	if not r then return end
	local h = dir * (len * Kit.DOT / 2)
	Kit.setLine(r, at - h, at + h, wide * Kit.DOT)
end
-- strip lying in frame cf (Y = normal), centred on it, running along Z
-- (a beam's width runs along the attachment's Y, its direction along X)
local AHEAD = Angles(0, -pi / 2, 0) * Angles(pi / 2, 0, 0)
function Kit.setFlat(r, cf: CFrame, len: number, wide: number)
	if not r then return end
	r.a[1].CFrame, r.a[2].CFrame = cf * CF(0, 0, -len / 2) * AHEAD, cf * CF(0, 0, len / 2) * AHEAD
	width(r, wide, wide, 1)
	show(r, 1)
end
-- ring or sector lying in frame cf (Y = normal, angle 0 = +Z, growing towards +X). radius = middle of the strip.
local LAID = Angles(pi / 2, 0, 0)
function Kit.setArc(r, cf: CFrame, radius: number, wide: number, from: number?, to: number?, wide1: number?)
	if not r then return end
	local a = from or 0
	local span = (to or 2 * pi) - a
	local n = math.clamp(math.ceil(span / (pi / 2) - 0.01), 1, r.n)
	local step = span / n
	if r.cf ~= cf or r.rad ~= radius or r.from ~= a or r.step ~= step then -- a ring that rests costs nothing
		r.cf, r.rad, r.from, r.step = cf, radius, a, step
		local at = CF(0, 0, radius) * LAID
		for i = 0, n do r.a[i + 1].CFrame = cf * Angles(0, a + step * i, 0) * at end
		local k = 4 / 3 * tan(step / 4) * radius
		if r.k ~= k then
			r.k = k
			for i = 1, r.n do r.bs[i].CurveSize0, r.bs[i].CurveSize1 = k, k end
		end
	end
	wide = floor(wide * 10 + 0.5) / 10
	width(r, wide, wide1 or wide, n)
	show(r, n)
end
-- area between two radii, or a sector of it
local LAY = Angles(pi / 2, 0, 0)
function Kit.setArea(r, cf: CFrame, outer: number, inner: number?, from: number?, to: number?)
	if not r then return end
	local d = r.d
	local span = if from then to - from else 2 * pi
	d.CFrame = cf * Angles(0, if from then (from + to) / 2 + span / 2 - pi / 2 else 0, 0) * LAY
	d.Radius = math.max(outer, 0.05)
	d.InnerRadius = math.clamp(inner or 0, 0, math.max(outer - 0.02, 0))
	d.Angle = math.clamp(math.deg(span), 1, 360)
	d.Visible = true
end

-- particles ---------------------------------------------------------------------------------------------
local function ns(...)
	local k, list = {}, { ... }
	for i = 1, #list, 2 do k[#k + 1] = NK(list[i], list[i + 1]) end
	return k
end
-- pool = emitters of the kind (all built once). size, clear = keypoints, size is multiplied by the asked size.
local KINDS = {
	spark = { pool = 12, tex = "dot", life = { 0.2, 0.42 }, size = ns(0, 1, 0.5, 0.75, 1, 0.1), clear = ns(0, 0, 0.6, 0, 1, 1), spread = 180, drag = 3.5, g = -40, along = true, squash = 0.6, glow = 1 },
	shard = { pool = 5, tex = "dot", life = { 0.3, 0.55 }, size = ns(0, 1, 1, 0.3), clear = ns(0, 0, 0.7, 0, 1, 1), spread = 180, drag = 3, g = -30, along = true, squash = 1.1, glow = 0 },
	glow = { pool = 10, tex = "dot", life = { 0.16, 0.2 }, size = ns(0, 0.55, 0.35, 1, 1, 0.7), clear = ns(0, 0, 0.4, 0.15, 1, 1), glow = 1 },
	star = { pool = 5, tex = "star", life = { 0.16, 0.22 }, size = ns(0, 0.5, 0.3, 1, 1, 0.4), clear = ns(0, 0, 0.5, 0.2, 1, 1), glow = 1, turn = 60 },
	shock = { pool = 9, tex = "ring", life = { 0.36, 0.36 }, size = ns(0, 0.15, 0.25, 0.62, 0.55, 0.88, 1, 1), clear = ns(0, 0, 0.45, 0.25, 1, 1), flat = true, glow = 0.8 },
	puff = { pool = 9, tex = "smoke", life = { 0.4, 0.75 }, size = ns(0, 0.45, 0.4, 0.85, 1, 1), clear = ns(0, 0.45, 0.4, 0.65, 1, 1), spread = 180, drag = 4, g = 3, turn = 90, glow = 0.25 },
	soot = { pool = 6, tex = "smoke", life = { 0.3, 0.5 }, size = ns(0, 0.5, 0.4, 0.9, 1, 1), clear = ns(0, 0.05, 0.4, 0.3, 1, 1), spread = 180, drag = 4, g = 2, turn = 120, glow = 0 },
	flame = { pool = 5, tex = "smoke", life = { 0.22, 0.3 }, size = ns(0, 0.22, 0.5, 0.65, 1, 1), clear = ns(0, 0.55, 0.5, 0.62, 1, 1), turn = 200, drag = 1, glow = 1 },
	mote = { pool = 8, tex = "dot", life = { 0.5, 0.9 }, size = ns(0, 0.3, 0.2, 1, 1, 0.2), clear = ns(0, 0.1, 0.6, 0.2, 1, 1), spread = 14, drag = 1, g = 6, along = true, squash = 0.5, glow = 1 },
}
Kit.KINDS = KINDS
local emitters = {} -- [kind] = { rec }
local sizeSeq = {}
-- veil steps: 0 = as designed .. 3 = nearly gone
local function seqOf(points, mul, veil)
	local k = {}
	for i, p in points do k[i] = NK(p.Time, if veil then 1 - (1 - p.Value) * (1 - veil * 0.25) else p.Value * mul) end
	return NumberSequence.new(k)
end
for _, d in KINDS do
	d.clears = {}
	for i = 0, 3 do d.clears[i] = seqOf(d.clear, 1, i) end
end
local function newEmitter(kind)
	local d = KINDS[kind]
	local p = Instance.new("ParticleEmitter")
	p.Enabled, p.Rate = false, 0
	p.Texture = TEX[d.tex]
	p.Lifetime = NumberRange.new(d.life[1], d.life[2])
	p.LightEmission, p.LightInfluence = d.glow, 0
	p.SpreadAngle = Vector2.new(d.spread or 0, d.spread or 0)
	p.Drag = d.drag or 0
	p.Acceleration = V(0, d.g or 0, 0)
	p.Rotation = if d.turn then NumberRange.new(0, 360) else NumberRange.new(0)
	p.RotSpeed = if d.turn then NumberRange.new(-d.turn, d.turn) else NumberRange.new(0)
	p.Orientation = if d.along then Enum.ParticleOrientation.VelocityParallel
		elseif d.flat then Enum.ParticleOrientation.VelocityPerpendicular else Enum.ParticleOrientation.FacingCamera
	if d.squash then p.Squash = NumberSequence.new(d.squash) end
	p.LockedToPart = false
	local a = attachment()
	p.Parent = a
	return { p = p, a = a, kind = kind, used = -1, t = 0 }
end
local function ready(kind)
	local list = emitters[kind]
	if not list then
		list = {}
		emitters[kind] = list
		for i = 1, KINDS[kind].pool do list[i] = newEmitter(kind) end
	end
	return list
end
local function dress(m, color, size, speed, veil)
	if m.color ~= color then m.color = color; m.p.Color = if typeof(color) == "ColorSequence" then color else Kit.seq(color) end
	if m.size ~= size then
		m.size = size
		local key = m.kind .. size
		local s = sizeSeq[key]
		if not s then s = seqOf(KINDS[m.kind].size, size); sizeSeq[key] = s end
		m.p.Size = s
	end
	if m.speed ~= speed then m.speed = speed; m.p.Speed = NumberRange.new(speed * 0.45, speed) end
	if m.veil ~= veil then m.veil = veil; m.p.Transparency = KINDS[m.kind].clears[veil] end
end
local function pick(kind, color, size, speed, veil)
	local best
	for _, m in ready(kind) do
		if not m.held then
			if m.color == color and m.size == size and m.speed == speed and m.veil == veil and now - m.used > 0.03 then return m end
			if not best or m.used < best.used then best = m end
		end
	end
	return best
end
local function share(n, important)
	if important then return n end
	n = math.max(1, floor(n * SHARE[Kit.tier] + 0.5))
	if budget < n then return 0 end
	budget -= n
	return n
end
local function snap(size) return if size < 3 then floor(size * 5 + 0.5) / 5 else floor(size + 0.5) end
-- the point `studs` nearer to the camera; on screen it stays in place
Kit.eye = nil :: Vector3?
function Kit.towards(at: Vector3, studs: number): Vector3
	if not Kit.eye then return at end
	local d = Kit.eye - at
	local far = d.Magnitude
	return if far > studs * 2 then at + d * (studs / far) else at
end
-- burst of n particles at cf (position or frame; the frame's Y is the main direction). veil 0..1 = how much it must step back
function Kit.puff(kind: string, at: any, color: any, size: number, n: number, speed: number?, veil: number?, important: boolean?)
	n = share(n, important)
	if n <= 0 then return end
	size = math.max(0.2, snap(size))
	local v = math.clamp(floor((veil or 0) * 3 + 0.5), 0, 3)
	local sp = if KINDS[kind].flat then 0.05 else floor((speed or 0) + 0.5)
	local m = pick(kind, color, size, sp, v)
	if not m then return end
	dress(m, color, size, sp, v)
	m.used = now
	-- soft pictures step towards the eye, so the ground does not cut them
	m.a.CFrame = if typeof(at) == "Vector3" then CF(Kit.towards(at, math.min(size * 0.4, 9))) else at
	m.p:Emit(n)
end
-- an emitter for one effect; fire it every frame with Kit.fire. Returns nil when all are taken.
function Kit.hold(e, kind: string, color: any, size: number, speed: number, spread: Vector2?)
	local best
	for _, m in ready(kind) do
		if not m.held and (not best or m.used < best.used) then best = m end
	end
	if not best then return nil end
	best.held = true
	best.acc = 0
	dress(best, color, snap(size), floor(speed + 0.5), 0)
	if spread then best.p.SpreadAngle = spread; best.spread = true end
	table.insert(e.held, best)
	return best
end
function Kit.fire(m, cf: CFrame, rate: number, dt: number, important: boolean?)
	if not m then return end
	m.a.CFrame = cf
	m.used = now
	m.acc += rate * (if important then 1 else SHARE[Kit.tier]) * dt
	local n = floor(m.acc)
	if n > 0 then
		m.acc -= n
		m.p:Emit(math.min(n, 12))
	end
end

function Kit.freeAll(e)
	for _, p in e.parts do
		p.CFrame = PARK
		table.insert(shapeOf[p], p)
	end
	Kit.partsUsed -= #e.parts
	for _, r in e.recs do
		Kit.hide(r)
		if r.d then
					table.insert(areas, r)
			areasUsed -= 1
		else
			table.insert(r.pool, r)
			Kit.beamsUsed -= r.n
		end
	end
	for _, m in e.held do
		m.held = nil
		if m.spread then
			local s = KINDS[m.kind].spread or 0
			m.p.SpreadAngle, m.spread = Vector2.new(s, s), nil
		end
	end
	table.clear(e.parts)
	table.clear(e.recs)
	table.clear(e.held)
end

-- Frame lying on the ground at arena-local (x, z): up = slope normal, +Z = yaw direction. Arena-local.
function Kit.ground(sampleY, x: number, z: number, r: number, yaw: number?): CFrame
	local h = math.max(1.5, r * 0.7)
	local y0 = sampleY(x, z)
	local xa, xb, za, zb = sampleY(x - h, z), sampleY(x + h, z), sampleY(x, z - h), sampleY(x, z + h)
	local up = V((xa - xb) / (2 * h), 1, (za - zb) / (2 * h)).Unit
	local y = math.max(y0, (xa + xb) / 2, (za + zb) / 2)
	local a = yaw or 0
	local f = V(sin(a), 0, cos(a))
	local zv = (f - up * f:Dot(up)).Unit
	return CFrame.fromMatrix(V(x, y, z), up:Cross(zv), up, zv)
end

function Kit.prewarm()
	for kind in KINDS do
		ready(kind)
		task.wait()
	end
	local e = { parts = {}, recs = {}, held = {} }
	for shape, count in { Dart = 12, Ball = 6, Cylinder = 8 } do
		for _ = 1, count do Kit.part(e, shape, V(1, 1, 1), Color3.new()) end
	end
	task.wait()
	for i = 1, 24 do
		Kit.rec(e, "line", "line", Color3.new(), 0)
		Kit.rec(e, "line", "dot", Color3.new(), 0)
		if i <= 14 then Kit.rec(e, "arc", "line", Color3.new(), 0) end
		if i <= 10 then Kit.area(e, Color3.new(), 0) end
		if i % 6 == 0 then task.wait() end
	end
	Kit.freeAll(e)
	pcall(function()
		local list = {}
		for _, id in TEX do if id ~= "" then table.insert(list, id) end end
		game:GetService("ContentProvider"):PreloadAsync(list)
	end)
end

return Kit
