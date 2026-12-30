--!nonstrict
-- PickupRender (owner: RENDER): pooled pickups. The server decides who takes what; this only draws it.
local PickupRender = {}

local ctx, info, folder
local PARK = CFrame.new(0, 5000, 0)
local V, C, M = Vector3.new, Color3.fromRGB, Enum.Material
local Angles, sin = CFrame.Angles, math.sin
local FLY = 0.3
local FAR_FLY = 0.55            -- shards pulled in from afar (magnet) take longer and stagger by distance
local TAIL_CAP = { 0, 14, 28 }  -- streaks drawn behind flying shards, by quality tier
local MAGNET_N, MAGNET_WINDOW = 14, 0.12 -- this many shards at once for me = magnet sound
local ANIM_DIST2 = 78 * 78
local ANIM_CAP = { 25, 50, 80 }
local SHOW2 = { 170 * 170, 250 * 250, 340 * 340 }
local PREWARM = { 130, 30, 6, 3, 4 }

local UP = Angles(0, 0, math.rad(90))
-- Look (rules in FxRender.Styles): matte, upright, turning on the spot. No neon, no magenta, no trail while lying around.
-- kind -> pieces { shape, size, offset, color, material }; y is the hover height
local KINDS = {
	{ y = 1.3, pieces = { { "Block", V(1, 1, 1), Angles(math.rad(45), 0, math.rad(35)), C(60, 225, 205), M.SmoothPlastic } } },
	{ y = 1.1, pieces = {
		{ "Cylinder", V(.5, 1.5, 1.5), CFrame.identity, C(235, 170, 50), M.Metal },
		{ "Cylinder", V(.56, .7, .7), CFrame.identity, C(70, 60, 50), M.Metal },
	} },
	{ y = 1.8, pieces = {
		{ "Block", V(2, .8, .8), CFrame.identity, C(70, 215, 95), M.SmoothPlastic },
		{ "Block", V(.8, 2, .8), CFrame.identity, C(70, 215, 95), M.SmoothPlastic },
	} },
	{ y = 2, pieces = {
		{ "Block", V(2.4, .8, .8), CFrame.new(0, -.7, 0), C(60, 120, 230), M.SmoothPlastic },
		{ "Block", V(.8, 1.8, .8), CFrame.new(-.8, .5, 0), C(60, 120, 230), M.SmoothPlastic },
		{ "Block", V(.8, 1.8, .8), CFrame.new(.8, .5, 0), C(60, 120, 230), M.SmoothPlastic },
		{ "Block", V(2.45, .5, .85), CFrame.new(0, 1.4, 0), C(240, 240, 245), M.SmoothPlastic },
	} },
	{ y = 1.5, pieces = {
		{ "Block", V(3, 2.2, 2.4), CFrame.identity, C(150, 95, 55), M.WoodPlanks },
		{ "Block", V(.5, 2.3, 2.5), CFrame.identity, C(235, 190, 70), M.Metal },
		{ "Cylinder", V(3.05, .6, .6), CFrame.new(0, 1.1, 0) * CFrame.identity, C(70, 70, 78), M.Metal },
	} },
}
-- xp value tiers: colour and size
local TIERS = {
	{ C(60, 225, 205), 0.9 }, { C(120, 230, 80), 1.1 }, { C(255, 200, 60), 1.35 }, { C(70, 120, 255), 1.6 }, { C(235, 235, 255), 1.9 },
}

local free = { {}, {}, {}, {}, {} }
local items = {}   -- [id] = item
local flying = {}
local frameNo = 0
local tails, tailsShown = {}, 0
local pullAt, pullN = 0, 0

local function build(kind)
	local def = KINDS[kind]
	local it = { kind = kind, parts = {}, offs = {}, n = #def.pieces }
	for i, s in def.pieces do
		local p = Instance.new("Part")
		p.Shape = Enum.PartType[s[1]]
		p.Anchored, p.Massless = true, true
		p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = false, false, false, false
		p.Size, p.Color, p.Material = s[2], s[4], s[5]
		p.CFrame = PARK
		p.Parent = folder
		it.parts[i], it.offs[i] = p, s[3]
	end
	return it
end

local function newTail()
	local p = Instance.new("Part")
	p.Anchored, p.Massless = true, true
	p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = false, false, false, false
	p.Size, p.Color, p.Material, p.Transparency = V(.3, .3, 2.6), C(40, 200, 170), M.SmoothPlastic, 0.45
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	p.CFrame = PARK
	p.Parent = folder
	return p
end

local function release(it)
	for i = 1, it.n do it.parts[i].CFrame = PARK end
	it.placed = false
	table.insert(free[it.kind], it)
end

local function style(it, tier)
	if it.kind ~= 1 then return end
	local t = TIERS[math.clamp(math.floor(tier or 1), 1, #TIERS)]
	if it.style == t then return end
	it.style = t
	local p = it.parts[1]
	p.Color = t[1]
	p.Size = V(t[2], t[2], t[2])
end

function PickupRender.add(id, kind, x, z, tier)
	if not info or not KINDS[kind] then return end
	local it = items[id]
	if it and it.kind ~= kind then
		release(it)
		it = nil
	end
	if not it then
		it = table.remove(free[kind]) or build(kind)
		items[id] = it
		it.born = os.clock()
		it.spin = id % 63 / 10
	end
	it.x, it.z = x, z
	it.y = info.sampleY(x, z) + KINDS[kind].y
	it.placed = false
	style(it, tier)
end

function PickupRender.take(id, idx)
	local it = items[id]
	if not it then return end
	items[id] = nil
	if idx == 0 or not it.x or not ctx.RunClient.rootOf(idx) then
		release(it)
		return
	end
	local now = os.clock()
	it.to, it.t0, it.fly = idx, now, FLY
	local root = ctx.RunClient.rootOf(idx)
	local d = (V(info.origin.X + it.x, root.Position.Y, info.origin.Z + it.z) - root.Position).Magnitude
	if d > 30 then it.fly = FAR_FLY + math.min(d, 200) * 0.0015 end
	if idx == info.playerIdx and it.kind == 1 then
		if now - pullAt > MAGNET_WINDOW then pullAt, pullN = now, 0 end
		pullN += 1
		if pullN == MAGNET_N then ctx.RunClient.sfx("magnet", root.Position) end
	end
	table.insert(flying, it)
end

function PickupRender.begin(i, f) info, folder = i, f end

function PickupRender.clear()
	for _, it in items do release(it) end
	for _, it in flying do release(it) end
	table.clear(items)
	table.clear(flying)
	for _, p in tails do p.CFrame = PARK end
	tailsShown = 0
end

function PickupRender.stop()
	PickupRender.clear()
	info = nil
end

function PickupRender.step(frame)
	frameNo += 1
	local parts, cfs, n = frame.parts, frame.cfs, frame.n
	local now, cx, cz = frame.now, frame.camX, frame.camZ
	local show2, budget = SHOW2[frame.tier], ANIM_CAP[frame.tier]
	local o = info.origin

	for id, it in items do
		local dx, dz = it.x - cx, it.z - cz
		local d2 = dx * dx + dz * dz
		local age = now - it.born
		if d2 > show2 then
			if it.shown then
				for i = 1, it.n do n += 1; parts[n], cfs[n] = it.parts[i], PARK end
				it.shown = false
			end
			it.placed = false
		else
			local live = age < 0.35 or (d2 < ANIM_DIST2 and budget > 0)
			if live or not it.placed then
				if live then budget -= 1 end
				local pop = if age < 0.35 then sin(age / 0.35 * math.pi) * 2.2 else 0
				local y = it.y + pop + (if live then sin(now * 3 + it.spin) * 0.25 else 0)
				local root = CFrame.new(o.X + it.x, o.Y + y, o.Z + it.z) * Angles(0, if it.kind == 5 then it.spin else now * 2 + it.spin, 0)
				for i = 1, it.n do n += 1; parts[n], cfs[n] = it.parts[i], root * it.offs[i] end
				it.placed, it.shown = true, true
			end
		end
	end

	local me = info.playerIdx
	local tail, tailCap = 0, TAIL_CAP[frame.tier]
	for k = #flying, 1, -1 do
		local it = flying[k]
		local f = (now - it.t0) / it.fly
		local root = if f < 1 then ctx.RunClient.rootOf(it.to) else nil
		if not root then
			flying[k] = flying[#flying]
			flying[#flying] = nil
			release(it)
			if it.to == me and f >= 1 then
				local r = ctx.RunClient.rootOf(me)
				ctx.RunClient.sfx(if it.kind == 5 then "chest" else "pickup", r and r.Position)
			end
		else
			local e = f * f
			local from = V(o.X + it.x, o.Y + it.y + sin(f * math.pi) * 2.5, o.Z + it.z)
			local at = from:Lerp(root.Position, e)
			local cf = CFrame.new(at) * Angles(0, now * 10, 0)
			if it.kind == 1 and tail < tailCap and f > 0.15 then
				local to = root.Position - at
				if to.X * to.X + to.Y * to.Y + to.Z * to.Z > 9 then
					tail += 1
					local p = tails[tail]
					if not p then p = newTail() tails[tail] = p end
					n += 1
					parts[n], cfs[n] = p, CFrame.lookAt(at, root.Position) * CFrame.new(0, 0, 1.8)
				end
			end
			for i = 1, it.n do n += 1; parts[n], cfs[n] = it.parts[i], cf * it.offs[i] end
		end
	end
	for i = tail + 1, tailsShown do n += 1; parts[n], cfs[n] = tails[i], PARK end
	tailsShown = tail
	frame.n = n
end

function PickupRender.prewarm(f)
	folder = folder or f
	for i = 1, TAIL_CAP[3] do tails[i] = tails[i] or newTail() end
	local made = 0
	for kind, count in PREWARM do
		for _ = 1, count do
			table.insert(free[kind], build(kind))
			made += 1
			if made % 10 == 0 then task.wait() end
		end
	end
end

function PickupRender.init(c) ctx = c end

return PickupRender
