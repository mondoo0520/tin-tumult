--!native
--!optimize 2
--!nonstrict
-- Arena ground heights on a square grid (owner: ENEMY). Heights are arena-local (world Y minus origin.Y).
-- Storage: n * n little-endian i16, value = height * 8, index = iz * n + ix (from 0).
local floor, clamp = math.floor, math.clamp

local Config = require(script.Parent:WaitForChild("Config"))
local N, CELL = Config.HF_N, Config.HF_CELL
local SAMPLES_PER_FRAME = 1024

local Heightfield = {}
Heightfield.__index = Heightfield

-- Keeps a reference to buf (no copy).
function Heightfield.fromBuffer(buf: buffer, n: number?, cell: number?)
	local count = n or N
	assert(buffer.len(buf) >= count * count * 2, "Heightfield: buffer too small")
	return setmetatable({ buf = buf, n = count, cell = cell or CELL }, Heightfield)
end

-- The live buffer, not a copy: treat it as read-only.
function Heightfield.toBuffer(hf): buffer
	return hf.buf
end

function Heightfield.flat(n: number?, cell: number?, y: number?)
	local count = n or N
	local b = buffer.create(count * count * 2)
	local v = clamp(math.round((y or 0) * 8), -32768, 32767)
	if v ~= 0 then
		for i = 0, count * count - 1 do buffer.writei16(b, i * 2, v) end
	end
	return Heightfield.fromBuffer(b, count, cell)
end

-- Bilinear height at arena-local (x, z). Outside the grid the edge value is used.
function Heightfield.sample(self, x: number, z: number): number
	local b: buffer, n: number, cell: number = self.buf, self.n, self.cell
	local gx, gz = clamp(x / cell, 0, n - 1), clamp(z / cell, 0, n - 1)
	local ix, iz = math.min(floor(gx), n - 2), math.min(floor(gz), n - 2)
	local fx, fz = gx - ix, gz - iz
	local o = (iz * n + ix) * 2
	local p = o + n * 2
	local h00, h01 = buffer.readi16(b, o), buffer.readi16(b, p)
	local near = h00 + (buffer.readi16(b, o + 2) - h00) * fx
	local far = h01 + (buffer.readi16(b, p + 2) - h01) * fx
	return (near + (far - near) * fz) / 8
end

-- Server only, yields. Raycasts down on Terrain only. Returns hf, number of samples that hit ground.
-- Samples that miss take the previous sample's height (0 before the first hit).
function Heightfield.bakeFromTerrain(origin: Vector3)
	local b = buffer.create(N * N * 2)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { workspace.Terrain }
	params.IgnoreWater = true
	local down = Vector3.new(0, -1000, 0)
	local size = (N - 1) * CELL
	local last, hits = 0, 0
	for k = 0, N * N - 1 do
		-- stay just inside the border: terrain may end exactly on it
		local x = clamp((k % N) * CELL, 0.5, size - 0.5)
		local z = clamp((k // N) * CELL, 0.5, size - 0.5)
		local hit = workspace:Raycast(origin + Vector3.new(x, 500, z), down, params)
		if hit then
			hits += 1
			last = clamp(math.round((hit.Position.Y - origin.Y) * 8), -32768, 32767)
		end
		buffer.writei16(b, k * 2, last)
		if (k + 1) % SAMPLES_PER_FRAME == 0 then task.wait() end
	end
	return Heightfield.fromBuffer(b, N, CELL), hits
end

return Heightfield
