--!nonstrict
-- Smooth estimate of the server's run.time. The folder attribute `Time` arrives every 0.25 s, floored to
-- 0.1 s; between updates the clock runs locally. Small errors are blended, large ones snap.
local RunClock = {}
RunClock.__index = RunClock

function RunClock.new()
	return setmetatable({ t = 0, last = nil, err = 0 }, RunClock)
end

function RunClock.sync(self, attr)
	if type(attr) ~= "number" or attr == self.last then return end
	self.last = attr
	local e = attr + 0.05 - self.t
	if math.abs(e) > 0.6 then
		self.t, self.err = attr, 0
	else
		self.err = e * 0.25
	end
end

function RunClock.advance(self, dt: number)
	local fix = self.err * math.min(1, dt * 6)
	self.err -= fix
	self.t += math.max(0, dt + fix) -- never runs backwards
end

return RunClock
