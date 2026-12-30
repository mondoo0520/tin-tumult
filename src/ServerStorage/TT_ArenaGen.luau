-- Arena shape as a function (edit-time tool, not used by the game). u, v = studs from the arena centre.
-- G.height / G.material / G.onRoad describe the first version (768 studs). The arena in the place is that
-- shape blown up G.K times in every direction (scale pass, contract section 21): G.write, G.bounds and the
-- props all work in the big size, G.heightK(u, v) is the real ground height.
local G = {}
local M = Enum.Material
G.K = 2
G.SIZE, G.HALF, G.BASE = 768, 384, 12
G.RING, G.RING_W = 232, 22      -- circuit road: radius, half width
G.PLATEAU, G.PLATEAU_TOP = 252, 36
G.KICK_R = 140

local function s(x) x = math.clamp(x, 0, 1) return x * x * (3 - 2 * x) end
G.s = s
local function lerp(a, b, k) return a + (b - a) * k end
local hyp = function(a, b) return math.sqrt(a * a + b * b) end

-- hills (+) and bowls (-) in the band between the circuit and the rim, beside the lanes
G.LUMPS = {
	{ 118, -300, 15, 46 }, { -118, -306, -7, 42 }, { -118, 300, 15, 46 }, { 118, 306, -7, 42 },
	{ 300, 118, 15, 46 }, { 306, -118, -7, 42 }, { -300, -118, 15, 46 }, { -306, 118, -7, 42 },
}

function G.height(u, v)
	local r, d = hyp(u, v), math.max(math.abs(u), math.abs(v))
	local B = G.BASE
	local h = B + math.noise(u / 64, v / 64, 3.1) * 3.2 * s((r - 60) / 50)
	for _, l in G.LUMPS do h += l[3] * s(1 - hyp(u - l[1], v - l[2]) / l[4]) end

	-- four plateaus with long slides down to the circuit
	local pu, pv = math.abs(u) - G.PLATEAU, math.abs(v) - G.PLATEAU
	local pd = hyp(pu, pv)
	local p = s((112 - pd) / 72)
	h = lerp(h, B + G.PLATEAU_TOP, p)

	-- circuit road, banked on the outside
	local ring = 1 - s((math.abs(r - G.RING) - G.RING_W) / 16)
	if ring > 0 then
		local bank = math.clamp((r - G.RING - 2) / 22, 0, 1.3)
		h = lerp(h, B + 9 * bank * bank, ring)
	end

	-- north-south: half-pipe, cutting the circuit so the road has two jumps
	local au, av = math.abs(u), math.abs(v)
	if au < 48 and av > 60 then
		local ends = s((av - 64) / 26) * s((342 - av) / 26)
		local q = if au <= 24 then -8 + 14 * (au / 24) ^ 2 else 6 * (1 - s((au - 24) / 22))
		if q > 0 then q *= 1 - ring end
		local road = (1 - s((au - 26) / 22)) * ends
		h = lerp(h, lerp(B, h, ring), road) + q * ends
	end
	-- east-west: rollers
	if av < 42 and au > 60 then
		local ends = s((au - 62) / 14) * s((338 - au) / 20)
		local road = (1 - s((av - 24) / 18)) * ends * (1 - ring)
		local roll = 0
		if au > 80 and au < 180 then roll = 4 * (1 - math.cos((au - 80) / 50 * math.pi * 2))
		elseif au > 278 and au < 328 then roll = 4 * (1 - math.cos((au - 278) / 50 * math.pi * 2)) end
		h = lerp(h, B + roll, road)
	end

	-- kickers of the inner loop (counter-clockwise), lip = sheer drop
	for k = 0, 3 do
		local a = math.pi / 4 + k * math.pi / 2
		local cu, cv = math.cos(a) * G.KICK_R, math.sin(a) * G.KICK_R
		local tu, tv = -math.sin(a), math.cos(a)
		local along = (u - cu) * tu + (v - cv) * tv
		local side = math.abs((u - cu) * tv - (v - cv) * tu)
		if along > -34 and along <= 0 and side < 20 then
			h += 9 * ((along + 34) / 34) ^ 1.4 * (1 - s((side - 13) / 6))
		end
		-- plateau lips: aim at the middle of the arena
		local iu, iv = -math.cos(a), -math.sin(a)
		local pcu, pcv = math.cos(a) * G.PLATEAU * math.sqrt(2) , math.sin(a) * G.PLATEAU * math.sqrt(2)
		local al = (u - pcu) * iu + (v - pcv) * iv
		local sd = math.abs((u - pcu) * iv - (v - pcv) * iu)
		if al > 6 and al <= 36 and sd < 18 then
			h += 7 * ((al - 6) / 30) ^ 1.4 * (1 - s((sd - 11) / 6))
		end
	end

	-- rim: a quarter pipe all around, then the junk hills outside
	local e = math.clamp((d - 340) / 44, 0, 1)
	if e > 0 then h = math.max(h, math.min(h, B) + 24 * e * e) end
	if d > G.HALF then h += 7 * s((d - G.HALF) / 24) + math.noise(u / 26, v / 26, 9.7) * 9 * s((d - G.HALF) / 30) end
	return h
end

function G.onRoad(u, v, pad)
	pad = pad or 0
	local r, au, av = hyp(u, v), math.abs(u), math.abs(v)
	if r < 62 + pad then return true end
	if math.abs(r - G.RING) < G.RING_W + 5 + pad then return true end
	if au < 28 + pad and av < 345 then return true end
	if av < 26 + pad and au < 345 then return true end
	if math.abs(r - G.KICK_R) < 20 + pad then return true end
	local a = math.abs(au - av) / math.sqrt(2)
	if a < 14 + pad and au > 100 and au < 300 then return true end -- plateau descents
	return false
end

function G.material(u, v, slope)
	local r, au, av, d = hyp(u, v), math.abs(u), math.abs(v), math.max(math.abs(u), math.abs(v))
	-- Rock is displaced by world position, so the six arenas would differ: only outside the walls
	if d > 390 then return M.Rock end
	if d > 350 then return M.Ground end
	if r < 58 then return M.Concrete end
	if math.abs(r - G.RING) < G.RING_W + 4 and not (au < 24) then return M.Asphalt end
	if au < 27 and av < 338 then return M.Concrete end
	if av < 24 and au < 334 then return M.Asphalt end
	if slope > 1.1 then return M.Sandstone end
	if math.abs(r - G.KICK_R) < 13 then return M.Limestone end
	local pd = hyp(au - G.PLATEAU, av - G.PLATEAU)
	if pd < 42 then return M.Limestone end
	if pd < 112 then return if math.noise(u / 20, v / 20, 5) > 0.15 then M.Ground else M.Sandstone end
	local n = math.noise(u / 34, v / 34, 1.7)
	return if n > 0.22 then M.Mud elseif n < -0.25 then M.Sandstone else M.Ground
end

function G.heightK(u, v)
	return G.K * G.height(u / G.K, v / G.K)
end

-- writes one arena (centre = world position of the middle at y 0), yields between chunks
function G.write(centre)
	local T, R = workspace.Terrain, 4
	local K = G.K
	local E = 432 * K      -- half extent incl. the outer hills
	local Y0, NY = -8, 34  -- voxel rows: solid from -8 up, the lowest ground is about 8, the highest about 120
	local C = 48           -- voxels per chunk side
	local n = E * 2 / R
	local air = M.Air
	for cx = 0, n - 1, C do
		for cz = 0, n - 1, C do
			local nx, nz = math.min(C, n - cx), math.min(C, n - cz)
			local mats, occ = table.create(nx), table.create(nx)
			for x = 1, nx do
				mats[x], occ[x] = table.create(NY), table.create(NY)
				for y = 1, NY do mats[x][y], occ[x][y] = table.create(nz, air), table.create(nz, 0) end
				for z = 1, nz do
					local u, v = (cx + x - 0.5) * R - E, (cz + z - 0.5) * R - E
					local h = G.heightK(u, v)
					local gx, gz = (G.heightK(u + 2, v) - h) / 2, (G.heightK(u, v + 2) - h) / 2
					local m = G.material(u / K, v / K, hyp(gx, gz))
					for y = 1, NY do
						local o = (h - (Y0 + (y - 1) * R)) / R
						if o <= 0 then break end
						mats[x][y][z], occ[x][y][z] = m, math.min(o, 1)
					end
				end
			end
			local lo = centre + Vector3.new(cx * R - E, Y0, cz * R - E)
			T:WriteVoxels(Region3.new(lo, lo + Vector3.new(nx * R, NY * R, nz * R)), R, mats, occ)
			task.wait()
		end
	end
end

-- props and markers are placed by hand in Slot_1; G.copy spreads them to the other arenas

-- invisible walls exactly on the border
function G.bounds(arena, centre)
	local H, S = G.HALF * G.K, G.SIZE * G.K
	local at = { Wall1 = { -H, 0 }, Wall2 = { H, 0 }, Wall3 = { 0, -H }, Wall4 = { 0, H } }
	for name, uv in at do
		local w = arena.Bounds[name]
		w.Size = if uv[1] ~= 0 then Vector3.new(4, 600, S + 16) else Vector3.new(S + 16, 600, 4)
		w.CFrame = CFrame.new(centre + Vector3.new(uv[1], 260, uv[2]))
	end
	arena:SetAttribute("Origin", centre - Vector3.new(H, 0, H))
end

-- every other arena is a copy of the first one
function G.copy(from, to, shift)
	local count = {}
	local src = {}
	for _, p in from.Markers:GetChildren() do src[p.Name] = src[p.Name] or {} table.insert(src[p.Name], p) end
	for _, p in to.Markers:GetChildren() do
		count[p.Name] = (count[p.Name] or 0) + 1
		p.CFrame = src[p.Name][count[p.Name]].CFrame + shift
	end
	to.Props:Destroy()
	local f = Instance.new("Folder")
	f.Name = "Props"
	f.Parent = to
	for i, x in from.Props:GetChildren() do
		local c = x:Clone()
		c:PivotTo(c:GetPivot() + shift)
		c.Parent = f
		if i % 60 == 0 then task.wait() end
	end
end

return G
