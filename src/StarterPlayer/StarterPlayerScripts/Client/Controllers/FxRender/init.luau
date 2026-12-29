--!nonstrict
-- FxRender (owner: RENDER): draws every FX primitive of the contract (section 7). How each kind is built: section 20.
-- An effect is { up, t, dur, parts, recs, held, ... }; up(e, age, f) runs every frame, f = age / dur; fin(e) runs once at the end.
-- Colours and shapes follow the visual language at the top of Styles: hostile = magenta with a black heart,
-- friendly = white heart, coloured halo, light trail. Beams and particles only; parts are for real objects.
-- Effects run on a clock that stops while the run is paused, so danger marks stay in step with the server.
local Kit = require(script:WaitForChild("Kit"))
local Styles = require(script:WaitForChild("Styles"))
local Pylon = require(script:WaitForChild("Pylon"))

local FxRender = {}

local V, CF, sin, cos, pi, tau = Vector3.new, CFrame.new, math.sin, math.cos, math.pi, math.pi * 2
local Angles = CFrame.Angles
local METAL, SMOOTH = Enum.Material.Metal, Enum.Material.SmoothPlastic
local HOT, HOT_PALE, DARK, WHITE = Styles.HOT, Styles.HOT_PALE, Styles.DARK, Styles.WHITE
local STEEL = Color3.fromRGB(205, 212, 224)
local UPRIGHT = Angles(0, 0, pi / 2)
local UP = V(0, 1, 0)
local EFFECT_CAP = { 60, 110, 170 }
local DUST = Color3.fromRGB(205, 180, 145)
local ASH = Color3.fromRGB(150, 145, 140)
local SPARK = Color3.fromRGB(255, 205, 90)
local POPS_PER_WINDOW, POP_WINDOW = 3, 0.1 -- regular death bursts allowed per 0.1 s
local HAND = 2.5 -- height of shots over the ground

local ctx, info
local clock = 0
local active = {}
local keyed = {}   -- [key] = persistent effect
local frame
local calm = false -- game setting "flash" = "less": no white flashes, fainter blasts, steady lamps

local function remove(e)
	e.dead = true
	if e.key and keyed[e.key] == e then keyed[e.key] = nil end
end
local function drop(key)
	local e = keyed[key]
	if e then remove(e) end
end

local function add(up, dur: number, important: boolean?, key: string?)
	if not important and #active >= EFFECT_CAP[Kit.tier] then return nil end
	if #active >= 400 then return nil end
	local e = { up = up, t = clock, dur = math.max(dur, 0.03), parts = {}, recs = {}, held = {}, key = key }
	if key then
		drop(key)
		keyed[key] = e
	end
	table.insert(active, e)
	return e
end

-- arena-local point to world
local function W(x, y, z) local o = info.origin return V(o.X + x, o.Y + y, o.Z + z) end
local function groundCF(x, z, r, yaw) return Kit.ground(info.sampleY, x, z, r, yaw) + info.origin end
local function rise(cf, h) return cf * CF(0, h, 0) end
local function heading(yaw, pitch) return V(sin(yaw) * cos(pitch), -sin(pitch), cos(yaw) * cos(pitch)) end

local function localRoot(): Vector3?
	local r = ctx.RunClient.rootOf(info.playerIdx)
	return r and r.Position
end

local function shakeAt(pos: Vector3, amount: number, reach: number)
	local at = localRoot()
	if not at then return end
	local k = 1 - (at - pos).Magnitude / reach
	if k > 0 and amount * k > 0.04 then ctx.Bus.fire("CameraShake", math.min(1, amount * k)) end
end

-- Friendly effects must not hide the local character: the closer one is to the line from the camera to the character
-- (or to the character), the clearer it gets. Hostile marks never use this. Limits: contract section 19.
local VEIL, VEIL_MAX = 10, 0.7 -- studs, share of the remaining opacity taken away
local eye, me -- camera and local character, set once per step
local function inWay(pos: Vector3): number
	if not me then return 0 end
	local ab = me - eye
	local t = math.clamp((pos - eye):Dot(ab) / math.max(ab:Dot(ab), 1), 0, 1)
	return math.clamp(1 - (pos - eye - ab * t).Magnitude / VEIL, 0, 1)
end
local function veil(k: number, transparency: number): number -- k = inWay(pos)
	return transparency + (1 - transparency) * VEIL_MAX * k
end

-- shared pieces ----------------------------------------------------------------------------------------

-- a soft ring running outward over the ground
local function upRing(e, _, f)
	local out = 1 - (1 - f) * (1 - f)
	Kit.setArc(e.recs[1], e.cf, e.r0 + (e.r - e.r0) * out, e.w * (1 - 0.6 * f))
	Kit.fade(e.recs[1], e.clear + (1 - e.clear) * f * f)
end
local function ring(cf: CFrame, r0: number, r: number, dur: number, color: Color3, w: number, clear: number?, hostile: boolean?)
	local e = add(upRing, dur)
	if not e then return end
	e.clear, e.cf, e.r0, e.r, e.w = clear or 0, rise(cf, 0.5), r0, r, w
	Kit.rec(e, "arc", "line", color, if hostile then 0.2 else 0.8, if hostile then 0.8 else 0)
end

-- something of ours landed
local function impact(pos: Vector3, st, size: number)
	local k = inWay(pos)
	Kit.puff("glow", pos, if calm then st.a else WHITE, size * 1.6, 1, 0, math.max(k, if calm then 0.6 else 0))
	Kit.puff("spark", pos, st.a, 0.45 + size * 0.12, 4, 22, k)
end

-- primitives -------------------------------------------------------------------------------------------
local Draw = {}

-- bolt: white heart in a coloured halo with a tapering trail. can: tumbling tin, fuse glow, trail.
-- hostile: black ball in a magenta flare with a cross spike.
local function upShot(e, age, f)
	local x, z = e.x + (e.x2 - e.x) * f, e.z + (e.z2 - e.z) * f
	local y = e.y + (e.y2 - e.y) * f
	local pitch = e.pitch
	if e.arc then
		y += sin(f * pi) * e.arc
		pitch = -math.atan2(e.y2 - e.y + e.arc * pi * cos(f * pi), e.d)
	else
		y = math.max(y, info.sampleY(x, z) + 1)
	end
	local at, dir = W(x, y, z), heading(e.yaw, pitch)
	e.at = at
	local k = if e.ours then inWay(at) else 0
	local back = math.min(e.trail, 0.5 + e.d * f)
	Kit.setLine(e.tail, at - dir * back, at, 0, e.tw)
	Kit.fade(e.tail, veil(k, e.tailClear), "tail")
	if e.solid then
		Kit.move(e.solid, CF(at) * Angles(0, e.yaw, 0) * Angles(pitch + (if e.spin then age * e.spin else 0), 0, 0))
	end
	if e.halo then
		Kit.setSpot(e.halo, at, dir, e.hl, e.hw)
		Kit.fade(e.halo, veil(k, e.haloClear))
	end
	if e.core then
		Kit.setSpot(e.core, at, dir, e.cl, e.cw)
		Kit.fade(e.core, veil(k, 0))
	end
	if e.cross then Kit.setSpot(e.cross, at, V(cos(e.yaw), 0, -sin(e.yaw)), 4.4 + sin(age * 30) * 0.8, 0.8) end
end
local function finShot(e)
	if e.at then impact(e.at, e.st, e.hit) end
end
function Draw.Shot(p)
	local st = Styles.get(p.s, p.p ~= nil)
	local look = Styles.shot(st)
	local dx, dz = p.x2 - p.x, p.z2 - p.z
	local d = math.sqrt(dx * dx + dz * dz)
	local e = add(upShot, d / math.max(p.spd or 60, 5), not st.friendly)
	if not e then return end
	e.x, e.z, e.x2, e.z2, e.yaw, e.d = p.x, p.z, p.x2, p.z2, math.atan2(dx, dz), math.max(d, 1)
	e.y, e.y2 = info.sampleY(p.x, p.z) + HAND, info.sampleY(p.x2, p.z2) + (if look.arc then 0.8 else 2)
	local root = p.p and ctx.RunClient.rootOf(p.p)
	if root then e.y = root.Position.Y - info.origin.Y end
	e.arc, e.spin = look.arc and math.max(5, d * look.arc), look.spin
	e.pitch = -math.atan2(e.y2 - e.y, e.d)
	e.st, e.ours = st, st.friendly == true
	local w, len = look[1], look[2]
	if not e.ours then
		e.trail, e.tw, e.tailClear = 7, 2, 0.1
		e.tail = Kit.rec(e, "line", "line", HOT, 0.2, 0, true)
		e.solid = Kit.part(e, "Ball", V(1.3, 1.3, 1.3), DARK, SMOOTH, 0, true)
		e.halo, e.hl, e.hw, e.haloClear = Kit.rec(e, "line", "dot", HOT, 0.3, -0.6, true), 4.2, 2.8, 0
		e.cross = Kit.rec(e, "line", "dot", HOT_PALE, 0.3, -0.5, true)
	elseif look.can then
		e.trail, e.tw, e.tailClear = 7, w * 1.1, 0.35
		e.tail = Kit.rec(e, "line", "line", st.a, 0.8)
		e.solid = Kit.part(e, "Cylinder", V(len, w, w), st.b, METAL)
		if Kit.tier > 1 then
			e.halo, e.hl, e.hw, e.haloClear = Kit.rec(e, "line", "dot", st.a, 1, 0), w * 2, w * 2, 0.35
		end
	else
		e.trail, e.tw, e.tailClear = len * (look.trail or 2.6), w * 1.7, 0.3
		e.tail = Kit.rec(e, "line", "line", st.a, 0.8)
		if look.rod then e.solid = Kit.part(e, "Dart", V(w * 0.45, w * 0.45, len), STEEL, METAL) end
		e.core, e.cl, e.cw = Kit.rec(e, "line", "dot", WHITE, 1, 0.1), len, w * 0.75
		if Kit.tier > 1 then e.halo, e.hl, e.hw, e.haloClear = Kit.rec(e, "line", "dot", st.a, 1), len * 1.5, w * 2.6, 0.25 end
		e.fin, e.hit = finShot, math.clamp(w * 2.2, 1, 2)
		if Kit.tier > 1 and root then -- muzzle
			local at = W(p.x, e.y, p.z) + heading(e.yaw, 0) * 2.6
			Kit.puff("glow", at, st.a, 1.6, 1, 0, 0.4)
		end
	end
end

-- things circling the owner: k-th angle = w * runTime + 2*pi*k/n, position (sin, cos) * r
-- spanner: steel handle, two jaws, and a swipe of light that widens towards the tool
local ARC = 1.15
local ALONG = Angles(0, pi / 2, 0) -- cylinder axis to Z
local JAW_L, JAW_R = CF(.55, 0, 1.9) * Angles(0, -.2, 0), CF(-.55, 0, 1.9) * Angles(0, .2, 0)
local function upOrbit(e)
	local root = ctx.RunClient.rootOf(e.p)
	if not root then
		for _, p in e.parts do Kit.park(p) end
		for _, r in e.recs do Kit.hide(r) end
		return
	end
	local c, t = root.Position, info.time()
	local base, back = CF(c), e.w < 0
	for k = 1, e.n do
		local a = e.w * t + tau * k / e.n
		local at = V(c.X + sin(a) * e.r, c.Y, c.Z + cos(a) * e.r)
		local cf = CF(at) * Angles(0, a + t * 9, 0)
		local i = (k - 1) * 3
		Kit.move(e.parts[i + 1], cf * ALONG)
		Kit.move(e.parts[i + 2], cf * JAW_L)
		Kit.move(e.parts[i + 3], cf * JAW_R)
		local swipe, edge = e.swipes[k], e.edges[k]
		-- turned over for the other direction, so the strong end always meets the tool
		local turned = base * Angles(0, a, if back then pi else 0)
		if swipe then
			Kit.setArc(swipe, turned, e.r, 0.15, -ARC, 0, 1.9)
			Kit.fade(swipe, veil(inWay(at), 0.35), "tail")
		end
		if edge then
			Kit.setArc(edge, turned, e.r + 0.55, 0.05, -ARC * 0.6, 0, 0.5)
			Kit.fade(edge, veil(inWay(at), 0.2), "tail")
		end
	end
end
function Draw.Orbit(p)
	local key = "orbit" .. p.p .. tostring(p.s)
	if not p.on then drop(key) return end
	local e = add(upOrbit, math.huge, true, key)
	if not e then return end
	local st = Styles.get(p.s, true)
	e.p, e.n, e.r, e.w = p.p, math.clamp(p.n, 1, 12), p.r, p.w
	e.swipes, e.edges = {}, {}
	for k = 1, e.n do
		Kit.part(e, "Cylinder", V(3, .5, .5), STEEL, METAL, 0, true)
		Kit.part(e, "Dart", V(.6, .5, 1.7), WHITE, METAL, 0, true)
		Kit.part(e, "Dart", V(.6, .5, 1.7), WHITE, METAL, 0, true)
		e.swipes[k] = Kit.rec(e, "arc", "line", st.a, 0.8, 0, true)
		if Kit.tier > 1 and e.n <= 8 then e.edges[k] = Kit.rec(e, "arc", "line", WHITE, 1, 0, true) end
	end
	if #e.parts < e.n * 3 then e.n = #e.parts // 3 end
end

-- flame: a jet of fire puffs (white-hot near the owner), two bright licks at the nozzle and a soft front that runs out
local flames = {}
local function flameSeq(st)
	local s = flames[st]
	if not s then
		local K = ColorSequenceKeypoint.new
		s = ColorSequence.new({ K(0, WHITE), K(0.2, st.b), K(0.55, st.a), K(1, st.a:Lerp(Color3.new(0.35, 0.15, 0), 0.6)) })
		flames[st] = s
	end
	return s
end
local function upCone(e, age, f)
	local root = ctx.RunClient.rootOf(e.p)
	local c = if root then root.Position else e.at
	e.at = c
	local fwd = V(sin(e.yaw), 0, cos(e.yaw))
	local side = V(cos(e.yaw), 0, -sin(e.yaw))
	local from = c + fwd * 2.6 - V(0, 0.4, 0)
	Kit.fire(e.jet, CFrame.fromMatrix(from, side, fwd, side:Cross(fwd)), if f < 0.75 then 150 else 0, frame.dt)
	local reach = e.len * math.min(1, 0.45 + f)
	local cf = CF(c.X, c.Y - 1.8, c.Z) * Angles(0, e.yaw, 0)
	Kit.setArc(e.front, cf, math.max(reach - 0.8, 1), 2.4, -e.ang / 2, e.ang / 2)
	Kit.fade(e.front, 0.62 + 0.38 * f)
	for i, r in e.licks do
		local a = e.yaw + (if i == 1 then 0.1 else -0.12) * e.ang
		local d = V(sin(a), 0, cos(a))
		local len = e.len * (0.45 + 0.25 * sin(age * 40 + i * 2)) * (1 - f * 0.5)
		Kit.setLine(r, from, from + d * len, 1.1, 0.2)
		Kit.fade(r, veil(inWay(from + d * len * 0.5), 0.55 + 0.45 * f), "ends")
	end
end
function Draw.Cone(p)
	local root = ctx.RunClient.rootOf(p.p)
	if not root then return end
	local e = add(upCone, math.clamp(p.dur or 0.3, 0.12, 0.28))
	if not e then return end
	local st = Styles.get(p.s, true)
	e.p, e.yaw, e.len, e.ang, e.at = p.p, p.yaw, p.len, p.ang, root.Position
	e.jet = Kit.hold(e, "flame", flameSeq(st), math.clamp(p.len * 0.3, 3, 7), p.len / 0.24, Vector2.new(5, math.deg(p.ang) / 2 * 0.85))
	e.front = Kit.rec(e, "arc", "line", st.a, 0.9)
	e.licks = {}
	for i = 1, if Kit.tier > 1 then 2 else 1 do e.licks[i] = Kit.rec(e, "line", "line", if i == 1 then WHITE else st.b, 1) end
end

-- electricity: every link is a soft halo with a white crooked core that jumps to a new path while it lasts
local function crook(link)
	local a, b = link.a, link.b
	local n = #link.core
	local prev = a
	local reach = math.min(2.2, (b - a).Magnitude * 0.16)
	for i, r in link.core do
		local to = if i == n then b else a:Lerp(b, i / n) + V(math.random() - 0.5, (math.random() - 0.5) * 0.8, math.random() - 0.5) * 2 * reach
		Kit.setLine(r, prev, to, 0.55)
		prev = to
	end
end
local function upChain(e, age, f)
	local again = not calm and age - e.last > 0.055
	if again then e.last = age end
	for _, link in e.links do
		if again then crook(link) end
		local low = if calm then 0.45 else 0
		for _, r in link.core do Kit.fade(r, veil(link.k, low + (1 - low) * f * f)) end
		if link.halo then Kit.fade(link.halo, veil(link.k, 0.35 + 0.65 * f)) end
	end
end
function Draw.Chain(p)
	local pts = p.pts
	if type(pts) ~= "table" or #pts < 4 then return end
	local e = add(upChain, 0.22)
	if not e then return end
	local st = Styles.get(p.s, true)
	e.links, e.last = {}, 0
	local many = #pts > 14
	local prev
	for i = 1, math.min(#pts - 1, 27), 2 do
		local at = W(pts[i], info.sampleY(pts[i], pts[i + 1]) + HAND, pts[i + 1])
		if prev and (at - prev).Magnitude > 0.05 then
			local link = { a = prev, b = at, core = {}, k = inWay((prev + at) / 2) }
			if Kit.tier > 1 then
				link.halo = Kit.rec(e, "line", "plasma", st.a, 1)
				Kit.setLine(link.halo, prev, at, 4.5)
			end
			for _ = 1, if many or Kit.tier == 1 then 2 else 4 do table.insert(link.core, (Kit.rec(e, "line", "line", WHITE, 1, 0.1))) end
			crook(link)
			table.insert(e.links, link)
			local k = inWay(at)
			Kit.puff("glow", at, st.a, 3, 1, 0, k)
			if i <= 13 then Kit.puff("spark", at, WHITE, 0.4, 3, 20, k) end
		end
		prev = at
	end
end

-- lasting ground area: a slowly turning puddle with a soft edge and rising bubbles
local function upZone(e, age)
	local left = e.dur - age
	local grow = math.min(1, age / 0.25)
	local fade = if left < 0.4 then 1 - math.max(left, 0) / 0.4 else 0
	local r = e.r * (1 - (1 - grow) ^ 2)
	if e.black then
		Kit.setArea(e.black, e.cf, r)
		Kit.fade(e.black, 0.45 + 0.55 * fade)
	end
	for i, q in e.pools do
		Kit.setFlat(q, rise(e.cf, i * 0.08) * Angles(0, (if i == 1 then 0.16 else -0.24) * age + i, 0), r * 2.5, r * 2.5)
		Kit.fade(q, e.clear + (1 - e.clear) * fade)
	end
	Kit.setArc(e.rim, rise(e.cf, 0.15), math.max(r - 0.4, 0.1), 1.5 + 0.3 * sin(age * 4))
	Kit.fade(e.rim, e.rimClear + (1 - e.rimClear) * fade)
	if age > e.next and left > 0.8 then
		e.next = age + 0.28 / Kit.tier + 0.1
		local a, q = math.random() * tau, e.r * math.sqrt(math.random()) * 0.85
		local at = (e.cf * CF(sin(a) * q, 0.3, cos(a) * q)).Position
		Kit.puff("mote", at, e.bubble, 0.8, 1, 4, if e.ours then inWay(at) else 0)
	end
end
function Draw.Zone(p)
	local st = Styles.get(p.s)
	local e = add(upZone, p.dur or 3, true, "zone" .. tostring(p.id))
	if not e then return end
	e.ours, e.next = st.friendly == true, 0
	e.r, e.cf = p.r, rise(groundCF(p.x, p.z, p.r), 0.3)
	e.bubble = if e.ours then st.b else HOT_PALE
	e.pools = {}
	if e.ours then
		e.clear, e.rimClear = 0.45, 0.35 -- the puff picture itself is half clear
	else
		e.clear, e.rimClear = 0.1, 0
		e.black = Kit.area(e, DARK, 0)
	end
	for i = 1, if Kit.tier > 1 then 2 else 1 do e.pools[i] = Kit.rec(e, "flat", "smoke", st.a, if e.ours then 0.35 else 0.1, if e.ours then 0 else 0.5, true) end
	e.rim = Kit.rec(e, "arc", "line", if e.ours then st.a:Lerp(WHITE, 0.6) else HOT, if e.ours then 0.6 else 0.2, if e.ours then 0 else 0.8, true)
end
function Draw.ZoneEnd(p) drop("zone" .. tostring(p.id)) end

-- a boiler's burst only hurts players when its ground warning ran out; one shot down early is harmless to them
local fuses, fuseN = {}, 0
for i = 1, 12 do fuses[i] = { x = 0, z = 0, at = -1 } end
local function lightFuse(p, dur)
	fuseN = fuseN % #fuses + 1
	local u = fuses[fuseN]
	u.x, u.z, u.at = p.x, p.z, clock + dur
end
local function ranOut(p): boolean
	for _, u in fuses do
		if math.abs(clock - u.at) < 0.25 and math.abs(u.x - p.x) + math.abs(u.z - p.z) < 3 then return true end
	end
	return false
end

-- blast. ours: white heart, coloured shock ring to the edge, sparks and pale smoke.
-- theirs: magenta ring and flare, black smoke in the middle, dark splinters.
function Draw.Boom(p)
	local st = Styles.get(p.s)
	if p.s == "bubble_boiler" and not ranOut(p) then st = Styles.STEAM end
	local r = p.r or 6
	local g = groundCF(p.x, p.z, r)
	local pos = g.Position
	local heart = pos + V(0, 1.2 + r * 0.2, 0)
	if st.friendly then
		local k = inWay(pos)
		Kit.puff("shock", rise(g, 0.6), st.a, r * 3.8, 1, 0, k)
		Kit.puff("glow", heart, st.a, r * 2.6, 1, 0, math.max(k, if calm then 0.7 else 0.25))
		if not calm then Kit.puff("glow", heart, WHITE, r * 1.3, 1, 0, math.max(k, 0.2)) end
		Kit.puff("spark", heart, st.a, 0.6 + r * 0.03, 8, 16 + r * 2.4, k)
		if Kit.tier > 1 then Kit.puff("puff", heart, st.a:Lerp(WHITE, 0.55), r * 0.75, 4, r * 2.2, k) end
	else
		ring(g, r * 0.35, r, 0.4, HOT, 3, 0, true)
		Kit.puff("glow", heart, HOT, r * 3, 1, 0, if calm then 0.6 else 0, true)
		Kit.puff("soot", heart, DARK, r * 0.95, 5, r * 1.6, 0, true)
		Kit.puff("spark", heart, HOT, 0.8 + r * 0.03, 9, 16 + r * 2.4, 0, true)
		Kit.puff("shard", heart, DARK, 0.8 + r * 0.04, 6, 14 + r * 2, 0, true)
	end
	ctx.RunClient.sfx("explosion", pos)
	if not st.friendly and r >= 12 then -- a boss came down: dust rolls out past the edge
		ring(g, r * 0.8, r * 1.4, 0.55, DUST, 4, 0.3)
		Kit.puff("puff", heart, DUST, 6, 14, r * 4)
	end
	if r >= 9 then shakeAt(pos, (if st.friendly then 0.018 else 0.045) * r, 45 + r * 2) end
end

-- hubcap: spinning disc with a thin ring of light and a curved tail behind it
local function upRang(e, age, f)
	local x, z
	if f < 0.5 then
		local k = f * 2
		x, z = e.x + (e.x2 - e.x) * k, e.z + (e.z2 - e.z) * k
	else
		local root = ctx.RunClient.rootOf(e.p)
		if root then e.home = root.Position - info.origin end
		local k = f * 2 - 1
		x, z = e.x2 + (e.home.X - e.x2) * k, e.z2 + (e.home.Z - e.z2) * k
	end
	local at = W(x, info.sampleY(x, z) + HAND, z)
	local cf = CF(at) * Angles(0.12, age * 22, 0)
	local k = inWay(at)
	Kit.move(e.parts[1], cf * UPRIGHT)
	Kit.move(e.parts[2], cf)
	if e.px and (e.px ~= x or e.pz ~= z) then
		if f >= 0.5 and not e.turned then e.turned, e.run = true, 0 end
		e.dir = math.atan2(x - e.px, z - e.pz)
		e.run += math.sqrt((x - e.px) ^ 2 + (z - e.pz) ^ 2)
	end
	e.px, e.pz = x, z
	local d = V(sin(e.dir), 0, cos(e.dir))
	Kit.setLine(e.tail, at - d * math.min(9, e.run), at, 0, 2.4)
	Kit.fade(e.tail, veil(k, 0.3), "tail")
	Kit.setArc(e.halo, cf, 1.75, 0.9)
	Kit.fade(e.halo, veil(k, 0.1))
end
function Draw.Rang(p)
	local e = add(upRang, p.dur or 1)
	if not e then return end
	local st = Styles.get(p.s, true)
	e.p, e.x, e.z, e.x2, e.z2, e.home, e.run = p.p, p.x, p.z, p.x2, p.z2, V(p.x, 0, p.z), 0
	e.dir = math.atan2(p.x2 - p.x, p.z2 - p.z)
	Kit.part(e, "Cylinder", V(.4, 3, 3), st.b, METAL)
	Kit.part(e, "Dart", V(1.3, .7, 1.3), STEEL, METAL)
	e.tail = Kit.rec(e, "line", "line", st.a, 0.8)
	e.halo = Kit.rec(e, "arc", "line", st.a:Lerp(WHITE, 0.3), 1)
end

-- cutter beam: a thin white core in a soft tube. Two pieces: the first 10 studs stay almost clear, so the body shows
-- through, and the rest turns clear while it crosses the view between the camera and the character.
local BEAM_FROM, BEAM_SPLIT = 2.5, 10
local BEAM_CORE, BEAM_GLOW = 0.8, 2.2 -- widest core and tube, in studs (the hit width is the server's)
local function beamPiece(glow, core, a: Vector3, b: Vector3, wide: number, hidden: number, shape: string?)
	Kit.setLine(glow, a, b, wide)
	Kit.fade(glow, 0.3 + 0.7 * hidden, shape)
	Kit.setLine(core, a, b, wide * BEAM_CORE / BEAM_GLOW)
	Kit.fade(core, hidden, shape)
end
local function upBeam(e, age, f)
	local root = ctx.RunClient.rootOf(e.p)
	if not root then
		for _, r in e.recs do Kit.hide(r) end
		return
	end
	local c, o = root.Position, info.origin
	local yaw = e.yaw + e.sweep * f
	local ex, ez = c.X + sin(yaw) * e.len, c.Z + cos(yaw) * e.len
	local tip = V(ex, o.Y + info.sampleY(ex - o.X, ez - o.Z) + HAND, ez)
	local len = (tip - c).Magnitude
	local thin = math.clamp(math.min(1, age / 0.1, (e.dur - age) / 0.15), 0.02, 1)
	local dir = (tip - c) / math.max(len, 0.1)
	local wide = math.min(e.w, BEAM_GLOW) * thin * (1 + 0.1 * sin(age * 45))
	local split = c + dir * math.min(BEAM_SPLIT, len)
	beamPiece(e.glow1, e.core1, c + dir * BEAM_FROM, split, wide * 0.8, 0.6, "tail")
	local cross = math.max(inWay(c + dir * math.min(14, len)), inWay(c + dir * math.min(22, len)))
	beamPiece(e.glow2, e.core2, split, tip, wide, cross * VEIL_MAX)
	local s = (if calm then 3 else 3 + 0.7 * sin(age * 38)) * thin
	Kit.setSpot(e.ball, tip, UP, s, s)
	Kit.setFlat(e.burn, groundCF(ex - o.X, ez - o.Z, 3) * CF(0, 0.3, 0), 9 * thin, 9 * thin)
	if age > e.next then
		e.next = age + 0.07
		Kit.puff("spark", tip, e.st.a, 0.6, 3, 24, inWay(tip))
	end
end
function Draw.Beam(p)
	local e = add(upBeam, p.dur or 1, true)
	if not e then return end
	local st = Styles.get(p.s, true)
	e.p, e.yaw, e.sweep, e.len, e.w, e.st, e.next = p.p, p.yaw, p.sweep or 0, p.len, p.w or 1.5, st, 0
	e.glow1, e.core1 = Kit.rec(e, "line", "line", st.a, 0.9, 0, true), Kit.rec(e, "line", "line", WHITE, 1, 0.1, true)
	e.glow2, e.core2 = Kit.rec(e, "line", "line", st.a, 0.9, 0, true), Kit.rec(e, "line", "line", WHITE, 1, 0.1, true)
	e.ball = Kit.rec(e, "line", "dot", st.a:Lerp(WHITE, 0.6), 1)
	e.burn = Kit.tier > 1 and Kit.rec(e, "flat", "dot", st.a, 1) or nil
	Kit.fade(e.burn, 0.35)
end

-- pot with a lid, a glowing lamp and a white floor ring (ours: safe to step on)
local function upMine(e, age)
	local pop = if age < 0.2 then (1 - age / 0.2) * 3 else 0
	local wob = sin(age * 7) * 0.05
	if age < 0.3 or age % 1 < 0.35 then
		local cf = e.base * CF(0, 0.7 + pop, 0) * Angles(wob, 0, wob)
		Kit.move(e.parts[1], cf * UPRIGHT)
		Kit.move(e.parts[2], cf * CF(0, .7, 0) * UPRIGHT)
		Kit.move(e.parts[3], cf * CF(0, 1, 0))
	end
	local beat = if calm then 0.6 else 0.5 + 0.5 * sin(age * 6)
	Kit.fade(e.lamp, 0.7 - 0.6 * beat)
end
function Draw.Mine(p)
	local st = Styles.get(p.s)
	local e = add(upMine, math.huge, true, "mine" .. tostring(p.id))
	if not e then return end
	e.x, e.z, e.s, e.base = p.x, p.z, p.s, groundCF(p.x, p.z, 1.5)
	Kit.part(e, "Cylinder", V(1.2, 2.2, 2.2), st.b, SMOOTH, 0, true)
	Kit.part(e, "Cylinder", V(.3, 1.8, 1.8), Color3.fromRGB(120, 125, 135), METAL, 0, true)
	Kit.part(e, "Dart", V(.7, .6, .7), st.a, SMOOTH, 0, true)
	e.lamp = Kit.rec(e, "line", "dot", st.a, 1, 0.8)
	Kit.setSpot(e.lamp, (e.base * CF(0, 1.9, 0)).Position, UP, 2.2, 2.2)
	if Kit.tier > 1 then
		local r = Kit.rec(e, "arc", "line", WHITE, 0.6)
		Kit.setArc(r, rise(e.base, 0.25), 2.1, 0.8)
		Kit.fade(r, 0.3)
	end
end
function Draw.MineEnd(p)
	local e = keyed["mine" .. tostring(p.id)]
	if not e then return end
	remove(e)
	if p.r then Draw.Boom({ s = e.s, x = e.x, z = e.z, r = p.r }) end
end

-- hum: a faint floor glow, a soft edge, a wave running out and small arcs jumping along the edge
local function upAura(e, age)
	local root = ctx.RunClient.rootOf(e.p)
	if not root then
		for _, r in e.recs do Kit.hide(r) end
		return
	end
	local c, o = root.Position, info.origin
	local cf = groundCF(c.X - o.X, c.Z - o.Z, e.r) * CF(0, 0.3, 0)
	Kit.setFlat(e.floor, cf, e.r * 4.4, e.r * 4.4)
	Kit.setArc(e.rim, cf, e.r - 0.3, 1.2 + 0.4 * sin(age * 8))
	if e.wave then
		local k = age * 1.3 % 1
		Kit.setArc(e.wave, cf, math.max(e.r * k, 0.2), 1.6)
		Kit.fade(e.wave, 0.55 + 0.45 * k)
	end
	if e.arcs then
		if age > e.next then
			e.next = age + (if calm then 0.4 else 0.12)
			e.a = math.random() * tau
			e.wide = 0.35 + math.random() * 0.4
		end
		local prev = e.a
		for i, r in e.arcs do -- crooked: every piece leaves the edge a little
			local to = prev + e.wide / #e.arcs
			local h0, h1 = if i == 1 then 0 else 1.4, if i == #e.arcs then 0 else 1.4
			Kit.setLine(r, (cf * CF(sin(prev) * e.r, h0, cos(prev) * e.r)).Position, (cf * CF(sin(to) * e.r, h1, cos(to) * e.r)).Position, 0.5)
			prev = to
		end
	end
end
function Draw.Aura(p)
	local key = "aura" .. p.p .. tostring(p.s)
	if not p.on then drop(key) return end
	local e = add(upAura, math.huge, true, key)
	if not e then return end
	local st = Styles.get(p.s, true)
	e.p, e.r, e.next, e.a, e.wide = p.p, p.r, 0, 0, 0.5
	e.floor = Kit.rec(e, "flat", "dot", st.a, 0.8, 0, true)
	Kit.fade(e.floor, 0.88)
	e.rim = Kit.rec(e, "arc", "line", st.a:Lerp(st.b, 0.35), 0.7, 0, true)
	Kit.fade(e.rim, 0.5)
	if Kit.tier > 1 then
		e.wave = Kit.rec(e, "arc", "line", st.a, 0.8, 0, true)
		e.arcs = {}
		for i = 1, 3 do
			e.arcs[i] = Kit.rec(e, "line", "line", WHITE, 1, 0, true)
			Kit.fade(e.arcs[i], 0.25)
		end
	end
end

-- danger marks: black area, glowing magenta edge, and a magenta fill with a bright front that reaches the edge when
-- the hit lands. circle is followed by a server Boom; ring, line and cone flash on their own.
local FLASH = 0.18
local function flashOf(e, age)
	return if age >= e.hit then math.min(1, (age - e.hit) / FLASH) else nil
end
-- each mark gets its own lane (height, rim shade, pulse phase), so overlapping circles stay countable
local LANES = 6
local markN = 0
local RIM, LIP = 3, 0.4 -- soft edge and the solid lip inside it, studs
local function upMark(e, age)
	local k = math.min(1, age / e.hit)
	local flash = e.ownFlash and flashOf(e, age)
	local at = e.inner + (e.r - e.inner) * k
	if not e.placed then
		e.placed = true
		Kit.setArea(e.base, e.cf, e.r, e.inner, e.from, e.to)
		Kit.setArea(e.lips[1], e.cf3, e.r, e.r - LIP, e.from, e.to)
		if e.lips[2] then Kit.setArea(e.lips[2], e.cf3, e.inner + LIP, e.inner, e.from, e.to) end
		for i, r in e.sides do
			local a = if i == 1 then e.from else e.to
			Kit.setFlat(r, e.cf3 * Angles(0, a, 0) * CF(0, 0, e.r / 2), e.r, RIM)
		end
	end
	if flash then
		local t = if calm then 0.4 + 0.6 * flash else flash
		if not calm then Kit.tint(e.fill, HOT_PALE) end
		Kit.fade(e.base, 0.4 + 0.6 * flash)
		Kit.fade(e.fill, t)
		Kit.hide(e.front)
		for _, r in e.rims do Kit.fade(r, flash) end
		for _, r in e.lips do Kit.fade(r, flash) end
		for _, r in e.sides do Kit.fade(r, flash) end
		return
	end
	Kit.setArea(e.fill, e.cf2, math.max(at, e.inner + 0.05), e.inner, e.from, e.to)
	Kit.fade(e.fill, 0.7 - 0.25 * k)
	Kit.setArea(e.front, e.cf3, math.max(at, e.inner + 0.1), math.max(at - 0.5, e.inner), e.from, e.to)
	local w = if calm then RIM else RIM + 0.45 * sin(age * 11 + e.phase)
	Kit.setArc(e.rims[1], e.cf3, e.r - 0.15, w, e.from, e.to)
	if e.rims[2] then Kit.setArc(e.rims[2], e.cf3, e.inner + 0.15, w, e.from, e.to) end
end

-- lane warnings: black lane with glowing magenta rails, a fill that runs down it behind a bright arrow head,
-- pale chevrons pointing along
local MARCH = 0.7 -- seconds a chevron takes from one end of the lane to the other
-- frame at distance s down the lane, `up` studs over it
local function laneCF(e, s, up)
	local i = math.clamp(s // e.seg + 1, 1, e.n)
	return e.cfs[i] * CF(0, up, s - (i - 0.5) * e.seg)
end
local function moveChevron(e, first, cf)
	Kit.setFlat(e.chevs[first], cf * e.armL, e.arm, e.thick)
	Kit.setFlat(e.chevs[first + 1], cf * e.armR, e.arm, e.thick)
end
local function upLine(e, age)
	local k = math.min(1, age / e.hit)
	local flash = flashOf(e, age)
	local clear = 0.6 - 0.3 * k
	if flash then clear = if calm then 0.3 + 0.7 * flash else flash end
	local front = k * e.n
	for i = 1, e.n do
		local fill = e.fills[i]
		local part = math.clamp(front - (i - 1), 0, 1) -- fills from the start towards the far end
		if fill then
			if part > 0 and i > e.full then
				local len = math.max(e.seg * part, 0.05)
				Kit.setFlat(fill, e.cfs[i] * CF(0, 0.3, (len - e.seg) / 2), len, e.w)
				if part == 1 then e.full = i end
			end
			if flash and not calm then Kit.tint(fill, HOT_PALE) end
			Kit.fade(fill, clear)
		end
		if not e.placed then
			Kit.setFlat(e.bases[i], e.cfs[i] * CF(0, 0.15, 0), e.seg, e.w)
			for q = 0, 1 do -- soft rail and the solid lip inside it
				local side = e.cfs[i] * CF((q * 2 - 1) * (e.w / 2 - 0.2), 0.4, 0)
				Kit.setFlat(e.rails[i * 4 - q], side, e.seg, RIM)
				Kit.setFlat(e.rails[i * 4 - 2 - q], side, e.seg, LIP)
			end
		end
	end
	if not e.placed then
		e.placed = true
		if e.chevs[5] then moveChevron(e, 5, laneCF(e, e.len + e.w * 0.4, 0.6)) end
	end
	if flash then
		for _, r in e.bases do Kit.fade(r, 0.45 + 0.55 * flash) end
		for _, r in e.caps do Kit.fade(r, 0.45 + 0.55 * flash) end
		for _, r in e.rails do Kit.fade(r, flash) end
		for _, r in e.ends do Kit.fade(r, flash) end
		for _, r in e.chevs do Kit.fade(r, flash) end
	else
		moveChevron(e, 1, laneCF(e, math.min(k * e.len + e.w * 0.35, e.len + e.w * 0.35), 0.55))
		if e.chevs[3] then moveChevron(e, 3, laneCF(e, age / MARCH % 1 * e.len, 0.6)) end
	end
end
-- fewest straight pieces that follow the ground: a piece may hide under it by 0.1 and float over it by 0.8 at most
local function lanePieces(x, z, ux, uz, len)
	local most = math.clamp(math.ceil(len / 14), 1, 10)
	local sampleY = info.sampleY
	for n = math.ceil(len / 28), most - 1 do
		local seg, fits = len / n, true
		for i = 0, n - 1 do
			local a = i * seg
			local ya, yb = sampleY(x + ux * a, z + uz * a), sampleY(x + ux * (a + seg), z + uz * (a + seg))
			local lift = math.max(0, sampleY(x + ux * (a + seg / 2), z + uz * (a + seg / 2)) - (ya + yb) / 2)
			for q = 1, 7 do
				local s = a + seg * q / 8
				local gap = ya + (yb - ya) * q / 8 + lift - sampleY(x + ux * s, z + uz * s)
				if gap < -0.1 or gap > 0.8 then fits = false break end
			end
			if not fits then break end
		end
		if fits then return n end
	end
	return most
end
function Draw.Telegraph(p)
	local dur = p.dur or 1
	if p.s == "bubble_boiler" then lightFuse(p, dur) end
	if p.shape == "line" then
		local x2, z2 = p.x2, p.z2
		if not x2 then -- not in the contract, but harmless
			local len = p.r or 20
			x2, z2 = p.x + sin(p.yaw or 0) * len, p.z + cos(p.yaw or 0) * len
		end
		local dx, dz = x2 - p.x, z2 - p.z
		local len = math.max(math.sqrt(dx * dx + dz * dz), 0.5)
		local e = add(upLine, dur + FLASH, true)
		if not e then return end
		e.hit, e.w, e.n = dur, p.w or 4, lanePieces(p.x, p.z, dx / len, dz / len, len)
		e.seg, e.len, e.full = len / e.n, len, 0
		e.bases, e.fills, e.cfs, e.caps, e.chevs = {}, {}, {}, {}, {}
		e.rails, e.ends = {}, {} -- rails has holes when the beam cap is reached, so nothing else may be appended to it
		local ux, uz = dx / len, dz / len
		for i = 1, e.n do -- each piece follows the slope between its two ends
			local a, b = (i - 1) * e.seg, i * e.seg
			local ax, az, bx, bz = p.x + ux * a, p.z + uz * a, p.x + ux * b, p.z + uz * b
			local ya, yb, ym = info.sampleY(ax, az), info.sampleY(bx, bz), info.sampleY((ax + bx) / 2, (az + bz) / 2)
			local lift = math.max(0, ym - (ya + yb) / 2)
			local A, B = W(ax, ya + lift, az), W(bx, yb + lift, bz)
			e.cfs[i] = CFrame.lookAt((A + B) / 2, A) -- +Z points along the line
			e.bases[i] = Kit.rec(e, "flat", "solid", DARK, 0, 0.4, true)
			Kit.fade(e.bases[i], 0.45)
			e.fills[i] = Kit.rec(e, "flat", "solid", HOT, 0.1, 0.6, true)
			for q = 0, 1 do
				e.rails[i * 4 - q] = Kit.rec(e, "flat", "line", HOT, 0.2, 1, true)
				e.rails[i * 4 - 2 - q] = Kit.rec(e, "flat", "solid", HOT, 0.2, 1.1, true)
			end
		end
		local yaw, half = math.atan2(ux, uz), e.w / 2
		-- chevrons: 1-2 the bright arrow head on the fill, 3-4 one running down the lane, 5-6 one resting in the end cap
		local ax, az = half * 0.8, half * 0.6
		e.arm, e.thick = math.sqrt(ax * ax + az * az) + 0.6, math.clamp(half * 0.7, 1.2, 3)
		e.armL = CF(ax / 2, 0, -az / 2) * Angles(0, math.atan2(ax, -az), 0)
		e.armR = CF(-ax / 2, 0, -az / 2) * Angles(0, math.atan2(-ax, -az), 0)
		for i = 1, ({ 2, 4, 6 })[Kit.tier] do e.chevs[i] = Kit.rec(e, "flat", "line", HOT_PALE, 0.3, 1.2, true) end
		for i = 0, 1 do -- round ends: the hit test is a capsule, so the mark is one too
			local g = groundCF(if i == 0 then p.x else x2, if i == 0 then p.z else z2, half, yaw + (1 - i) * pi) * CF(0, 0.3, 0)
			local cap, rim = Kit.area(e, DARK, 0), Kit.rec(e, "arc", "line", HOT, 0.2, 1, true)
			Kit.setArea(cap, g, half, 0, -pi / 2, pi / 2)
			Kit.fade(cap, 0.45)
			table.insert(e.caps, cap)
			Kit.setArc(rim, rise(g, 0.1), half - 0.1, RIM, -pi / 2, pi / 2)
			table.insert(e.ends, rim)
			local lip = Kit.area(e, HOT, 0)
			Kit.setArea(lip, rise(g, 0.12), half, half - LIP, -pi / 2, pi / 2)
			table.insert(e.ends, lip)
		end
		return
	end

	local ringShape, cone = p.shape == "ring", p.shape == "cone"
	local e = add(upMark, dur + (if ringShape or cone then FLASH else 0), true)
	if not e then return end
	local r, inner = p.r or 6, 0
	if ringShape then
		local r2 = p.r2 or r + 3
		r, inner = math.max(r, r2), math.min(r, r2)
	end
	e.hit, e.r, e.inner, e.ownFlash = dur, r, inner, ringShape or cone
	local ang = if cone then p.ang or 1 else tau
	e.from, e.to = -ang / 2, ang / 2
	local g = groundCF(p.x, p.z, r, p.yaw)
	markN += 1
	local lane = markN % LANES
	local shade = Styles.RIMS[markN % #Styles.RIMS + 1]
	e.phase = markN * 2.4
	e.cf, e.cf2, e.cf3 = rise(g, 0.3 + lane * 0.02), rise(g, 0.45 + lane * 0.03), rise(g, 0.7 + lane * 0.05)
	e.base = Kit.area(e, DARK, 0)
	Kit.fade(e.base, 0.4)
	e.fill = Kit.area(e, HOT, 0)
	e.front = Kit.area(e, HOT_PALE, 0.15)
	e.rims = { Kit.rec(e, "arc", "line", shade, 0.25, 1, true) }
	if ringShape then e.rims[2] = Kit.rec(e, "arc", "line", shade, 0.25, 1, true) end
	e.lips = { Kit.area(e, shade, 0), ringShape and Kit.area(e, shade, 0) or nil }
	e.sides = {}
	if cone then
		for i = 1, 2 do e.sides[i] = Kit.rec(e, "flat", "line", shade, 0.25, 1, true) end
	end
end

function Draw.Text(p)
	if type(p.txt) ~= "string" then return end
	local col = p.col
	ctx.DamageNumbers.text(info.toWorld(p.x, p.z, 7), p.txt, if typeof(col) == "Color3" then col else nil)
end

-- player status: rising lights around the character, a soft ring, or a force-field bubble
local function upBubble(e, _, f)
	local root = ctx.RunClient.rootOf(e.p)
	if root then e.at = root.Position end
	local p = e.parts[1]
	if p then
		Kit.move(p, CF(e.at))
		p.Transparency = 0.2 + 0.8 * f
	end
end
local function upRise(e, age)
	local root = ctx.RunClient.rootOf(e.p)
	if root then e.at = root.Position end
	if age > e.next then
		e.next = age + 0.045
		e.a += 2.4
		Kit.puff("mote", e.at + V(sin(e.a) * 2.6, -2.2, cos(e.a) * 2.6), e.color, 0.9, 1, 13)
	end
end
function Draw.PlayerFx(p)
	local kind, mine = p.kind, p.p == info.playerIdx
	if kind == "hurt" and mine then ctx.Bus.fire("LocalDamaged", p.amount or 1) end
	local root = ctx.RunClient.rootOf(p.p)
	if not root then return end
	local c, pos = Styles.PLAYER[kind], root.Position
	if not c then return end
	if kind == "down" or kind == "revive" or (kind == "hurt" and mine) then
		ctx.RunClient.sfx(kind, if mine then nil else pos)
	end
	if kind == "hurt" then
		Kit.puff("spark", pos, c, 0.6, 6, 24, 0, true)
	elseif kind == "down" then
		Kit.puff("puff", pos, c, 4, 7, 14, 0, true)
		Kit.puff("spark", pos, STEEL, 0.6, 6, 22, 0, true)
	elseif kind == "shield" then
		local e = add(upBubble, 0.5)
		if e then
			e.p, e.at = p.p, pos
			Kit.part(e, "Ball", V(7.5, 7.5, 7.5), c, Enum.Material.ForceField, 0.2)
		end
	else
		local o = info.origin
		if kind ~= "heal" then ring(groundCF(pos.X - o.X, pos.Z - o.Z, 6), 1, 9, 0.5, c, 2.4, 0.2) end
		local e = add(upRise, if kind == "heal" then 0.3 else 0.55)
		if e then e.p, e.at, e.next, e.a, e.color = p.p, pos, 0, 0, c end
	end
end

-- a robot was hit at world point `pos` (above the body); called through the Sfx bus, which is already rate limited
local HIT = { a = SPARK }
function FxRender.hit(pos: Vector3, crit: boolean?)
	if not info then return end
	pos -= V(0, 1, 0)
	local k = inWay(pos)
	if crit then
		Kit.puff("star", pos, if calm then SPARK else WHITE, 4, 1, 0, math.max(k, if calm then 0.6 else 0))
		Kit.puff("spark", pos, SPARK, 0.6, 5, 28, k)
	else
		Kit.puff("glow", pos, HIT.a, 1.8, 1, 0, math.max(k, 0.3))
		Kit.puff("spark", pos, HIT.a, 0.4, 3, 20, k)
	end
end

-- a robot died at world point `pos`. size: 1 regular, 2 elite, 3 boss
local popAt, popN = 0, 0
function FxRender.pop(pos: Vector3, height: number, color: Color3, size: number)
	if not info then return end
	if size == 1 then
		if Kit.tier == 1 then return end
		if clock - popAt >= POP_WINDOW then popAt, popN = clock, 0 end
		if popN >= POPS_PER_WINDOW then return end
		popN += 1
		local k = inWay(pos)
		Kit.puff("puff", pos, color:Lerp(ASH, 0.5), math.clamp(height * 0.7, 2, 5), 2, 7, math.max(k, 0.2))
		Kit.puff("spark", pos, SPARK, 0.5, 4, 24, k)
		return
	end
	local o = info.origin
	local big = size == 3
	local r = if big then 26 else 12
	local g = groundCF(pos.X - o.X, pos.Z - o.Z, r)
	ring(g, 2, r, if big then 0.8 else 0.5, SPARK, if big then 6 else 3.5, 0.1)
	if big then ring(g, 1, r * 0.7, 1, WHITE, 4, 0.3) end
	Kit.puff("glow", pos, SPARK, if big then 34 else 14, 1, 0, if calm then 0.7 else 0.15, true)
	Kit.puff("puff", pos, color:Lerp(ASH, 0.4), if big then 12 else 6, if big then 12 else 6, if big then 34 else 18, 0.1, true)
	Kit.puff("spark", pos, SPARK, if big then 1.4 else 0.9, if big then 22 else 11, if big then 62 else 38, 0, true)
end

-- controller -------------------------------------------------------------------------------------------

function FxRender.play(name: string, payload)
	if not info or type(payload) ~= "table" then return end
	local f = Draw[name]
	if f then f(payload) end
end

function FxRender.begin(i, folder)
	info = i
	Kit.folder = folder
	Pylon.begin(i, ctx)
end

function FxRender.clear()
	for _, e in active do Kit.freeAll(e) end
	table.clear(active)
	table.clear(keyed)
	Pylon.clear()
end

function FxRender.stop()
	FxRender.clear()
	Pylon.stop()
	info = nil
end

function FxRender.step(f)
	frame = f
	Kit.tier = f.tier
	Kit.setFrame(frame)
	clock += if info.isPaused() then 0 else f.dt
	local camera = workspace.CurrentCamera
	me, eye = localRoot(), camera and camera.CFrame.Position
	if not eye then me = nil end
	Kit.eye = eye
	for i = #active, 1, -1 do
		local e = active[i]
		local age = clock - e.t
		if e.dead or age >= e.dur then
			if e.fin and not e.dead then pcall(e.fin, e) end
			remove(e)
			Kit.freeAll(e)
			active[i] = active[#active]
			active[#active] = nil
		else
			local ok, err = pcall(e.up, e, age, age / e.dur)
			if not ok then
				e.dead = true
				warn("[FxRender] " .. tostring(err))
			end
		end
	end
	Pylon.step(f, calm)
end

-- counts for the performance check: effects, live beams, borrowed parts
function FxRender.load() return #active, Kit.beamsUsed, Kit.partsUsed end

function FxRender.prewarm(folder)
	Kit.folder = Kit.folder or folder
	Kit.prewarm()
end

function FxRender.init(c)
	ctx = c
	ctx.Bus.on("SettingChanged", function(id, value)
		if id == "flash" then calm = value == "less" end
	end)
	ctx.Bus.on("Sfx", function(name, pos)
		if typeof(pos) ~= "Vector3" then return end
		if name == "hit" then FxRender.hit(pos) elseif name == "crit" then FxRender.hit(pos, true) end
	end)
end

return FxRender
