--!native
--!nonstrict
-- Per-slot ring buffer of the last 4 snapshot positions, drawn about 175 ms in the past.
local TICK = 1 / 20
local DELAY = 3.5      -- ticks behind the newest snapshot clock
local MAX_EXTRA = 4    -- ticks of extrapolation when packets go missing
local JUMP2 = 40 * 40  -- further apart than this is a teleport: do not slide across the map

local Interp = {}
Interp.__index = Interp

function Interp.new()
	return setmetatable({
		offset = nil, alive = {}, last = {}, h = {}, t = {}, x = {}, z = {}, yaw = {}, state = {},
	}, Interp)
end

local function push(self, slot, tick, x, z)
	local h = self.h[slot] % 4 + 1
	local o = (slot - 1) * 4 + h
	self.t[o], self.x[o], self.z[o] = tick, x, z
	self.h[slot], self.last[slot] = h, tick
end

function Interp.spawn(self, slot: number, tick: number, x: number, z: number)
	local base = (slot - 1) * 4
	for k = 1, 4 do self.t[base + k], self.x[base + k], self.z[base + k] = -1, x, z end
	self.h[slot], self.alive[slot] = 0, true
	self.yaw[slot], self.state[slot] = 0, 0
	push(self, slot, tick, x, z)
end

function Interp.kill(self, slot: number)
	self.alive[slot] = nil
end

-- The earliest packet seen sets the clock; later ones pull it by 1% so jitter does not move it.
function Interp.clock(self, tick: number, now: number)
	local s, off = now - tick * TICK, self.offset
	if off == nil or s < off or s - off > 0.6 then
		self.offset = s
	else
		self.offset = off + (s - off) * 0.01
	end
end

function Interp.sample(self, slot: number, tick: number, x: number, z: number, yaw: number, state: number): boolean
	if not self.alive[slot] or tick <= self.last[slot] then return false end
	push(self, slot, tick, x, z)
	self.yaw[slot], self.state[slot] = yaw, state
	return true
end

function Interp.renderTick(self, now: number): number
	return (now - (self.offset or now)) / TICK - DELAY
end

function Interp.at(self, slot: number, rt: number): (number, number)
	local base, h = (slot - 1) * 4, self.h[slot]
	local T, X, Z = self.t, self.x, self.z
	local b = base + h
	for back = 1, 3 do
		local a = base + (h - back - 1) % 4 + 1
		if T[a] < 0 or T[a] >= T[b] then break end
		if rt >= T[a] then
			local span = T[b] - T[a]
			local dx, dz = X[b] - X[a], Z[b] - Z[a]
			if dx * dx + dz * dz > JUMP2 then
				if rt >= T[b] then return X[b], Z[b] end
				return X[a], Z[a]
			end
			local f = math.min((rt - T[a]) / span, 1 + MAX_EXTRA / span)
			return X[a] + dx * f, Z[a] + dz * f
		end
		b = a
	end
	return X[b], Z[b]
end

return Interp
