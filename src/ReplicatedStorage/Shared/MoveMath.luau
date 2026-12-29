--!nonstrict
-- Pure movement maths (owner: MOVE). No instances, no clocks: everything comes in as arguments.
-- step() advances the horizontal velocity by dt and reports a jump. The client driver applies it.
-- Rates are linear or exponential in dt, so 30, 60 and 144 FPS give the same speeds.
local Config = require(script.Parent:WaitForChild("Config"))
local C = Config.MOVE

local M = {}

M.GROUND_ACCEL = 220       -- studs/s^2 towards the wanted velocity
M.GROUND_STOP = 190        -- no input
M.OVERSPEED_DECEL = 55     -- running faster than run speed after the landing grace
M.AIR_ACCEL = 95           -- below run speed
M.AIR_BRAKE = 75           -- holding against the flight direction
M.AIR_TURN = 3.1           -- rad/s of steering at speed
M.AIR_TURN_GAIN = 2.0      -- studs/s gained per radian turned in the air (up to BHOP_CAP)
M.AIR_OVERCAP_DECEL = 3    -- slow bleed above BHOP_CAP, so slope speed carries onto the flat
M.SLIDE_TURN = 2.2         -- rad/s
M.SLIDE_TURN_LOSS = 0.25   -- fraction of speed lost per radian turned while sliding
M.SLIDE_GRAVITY = 0.45     -- share of the slope's pull that becomes speed
M.SLIDE_MIN = 8            -- slower than this on the flat, a slide becomes a crouch walk
M.CROUCH_MUL = 0.5
M.DASH_EXIT_MUL = 1.25     -- minimum speed kept after a dash, in run speeds
M.AIR_JUMP_HEIGHT_MUL = 0.85
M.LAND_SLIDE_GRACE = 0.2  -- a slide that starts on landing does not slow down for this long
M.JUMP_LOCK = 0.1          -- no ground contact right after a jump
M.CHAIN_MIN = 0.7          -- share of run speed needed for a chained jump to gain
M.MIN_GROUND_NORMAL = 0.35

local SLIDE_K = -math.log(1 - C.FLAT_SLIDE_DECAY)
local ZERO = Vector3.zero

function M.newState()
	return {
		groundTime = 0, coyote = 0, buffer = 0, lock = 0,
		airJumps = 0, chain = 0,
		dashLeft = 0, dashReady = 0, dashDir = ZERO, dashSpeed = 0, dashExit = 0, dashTail = false,
		sliding = false, kickReady = 0,
		-- outputs of the last step
		jumped = nil,   -- "ground" | "air" | nil
		dashed = false,
	}
end

-- stats: { speedMul, jumpMul, extraJumps, slideBonus }
function M.caps(stats)
	local m = math.max(stats.speedMul or 1, 0.1)
	local abs = C.ABS_CAP
	return math.min(C.RUN_SPEED * m, abs), math.min(C.BHOP_CAP * m, abs), math.min(C.SLIDE_CAP * m, abs)
end

function M.jumpVelocity(g: number, jumpMul: number): number
	return math.sqrt(2 * g * C.JUMP_HEIGHT * math.max(jumpMul, 0.1))
end

local function approach(v: Vector3, target: Vector3, amount: number): Vector3
	local d = target - v
	local len = d.Magnitude
	if len <= amount then return target end
	return v + d * (amount / len)
end

-- signed angle from a to b around Y (both flat units); positive = rotate() direction
local function angleTo(a: Vector3, b: Vector3): number
	return math.atan2(a.X * b.Z - a.Z * b.X, a.X * b.X + a.Z * b.Z)
end

local function rotate(v: Vector3, a: number): Vector3
	local c, s = math.cos(a), math.sin(a)
	return Vector3.new(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
end

--[[
	s      state from newState()
	i      { wish (flat, 0..1), jumpPressed, jumpHeld, slideHeld, dashPressed, grounded, normal, look (flat unit) }
	h      current flat velocity
	g      gravity (positive)
	returns new flat velocity, jump velocity or nil
]]
function M.step(s, i, stats, h: Vector3, g: number, dt: number): (Vector3, number?)
	local run, bhopCap, slideCap = M.caps(stats)
	s.jumped, s.dashed = nil, false
	s.lock = math.max(0, s.lock - dt)
	s.dashReady = math.max(0, s.dashReady - dt)
	s.kickReady = math.max(0, s.kickReady - dt)
	s.buffer = if i.jumpPressed then C.JUMP_BUFFER else math.max(0, s.buffer - dt)

	if s.dashTail then
		s.dashTail = false
		if h.Magnitude > s.dashExit then h = h.Unit * s.dashExit end
	end

	local normal = i.normal
	local grounded = i.grounded and s.lock <= 0 and normal.Y >= M.MIN_GROUND_NORMAL
	if grounded then
		s.groundTime += dt
		s.coyote = C.COYOTE
		s.airJumps = stats.extraJumps or 0
	else
		s.groundTime = 0
		s.coyote = math.max(0, s.coyote - dt)
	end

	local wishMag = math.min(i.wish.Magnitude, 1)
	local dir = if wishMag > 0.05 then i.wish.Unit else nil
	local wasSliding = s.sliding
	s.sliding = false

	if i.dashPressed and s.dashReady <= 0 then
		s.dashDir = dir or i.look
		s.dashSpeed = math.min(math.max(C.DASH_SPEED, h.Magnitude), C.ABS_CAP)
		s.dashExit = math.clamp(h.Magnitude, run * M.DASH_EXIT_MUL, slideCap)
		s.dashLeft, s.dashReady, s.dashed = C.DASH_TIME, C.DASH_COOLDOWN, true
	end

	if s.dashLeft > 0 then
		-- the last step is blended so the dash covers the same distance at any frame rate
		local share = math.min(s.dashLeft / dt, 1)
		s.dashLeft -= dt
		h = s.dashDir * (s.dashSpeed * share + s.dashExit * (1 - share))
		if s.dashLeft <= 1e-6 then s.dashLeft, s.dashTail = 0, true end
	elseif grounded then
		local speed = h.Magnitude
		local down = Vector3.new(normal.X, 0, normal.Z)
		local steep = down.Magnitude
		if i.slideHeld and (speed > M.SLIDE_MIN or steep > 0.12) then
			s.sliding = true
			-- a slide started from a run gets a push; one that starts on landing keeps the flight speed instead
			if not wasSliding and s.groundTime > C.COYOTE and s.kickReady <= 0 and speed > run * 0.8 then
				s.kickReady = C.SLIDE_KICK_COOLDOWN
				local want = math.min(run * C.SLIDE_KICK, slideCap)
				if speed < want then
					h *= want / speed
					speed = want
				end
			end
			if dir and speed > 1 then
				local a = angleTo(h.Unit, dir)
				local t = math.min(math.abs(a), M.SLIDE_TURN * dt)
				h = rotate(h, math.sign(a) * t) * math.exp(-M.SLIDE_TURN_LOSS * t)
			end
			local heading = if speed > 1 then h.Unit else (if steep > 0 then down.Unit else i.look)
			local downhill = math.clamp(heading:Dot(down) / 0.1, 0, 1)
			if s.groundTime > M.LAND_SLIDE_GRACE then h *= math.exp(-SLIDE_K * (1 - downhill) * dt) end
			local before = h.Magnitude
			h += down * (g * normal.Y * M.SLIDE_GRAVITY * (1 + (stats.slideBonus or 0)) * dt)
			local after = h.Magnitude
			if after > slideCap and after > before then
				h = h.Unit * math.max(slideCap, before - M.OVERSPEED_DECEL * dt)
			end
		elseif s.groundTime > C.COYOTE or speed <= run then
			local top = if i.slideHeld then run * M.CROUCH_MUL else run
			local target = if dir then dir * (top * wishMag) else ZERO
			local rate = if speed > run * 1.02 then M.OVERSPEED_DECEL elseif dir then M.GROUND_ACCEL else M.GROUND_STOP
			h = approach(h, target, rate * dt)
		end
		-- else: landing grace, speed is kept so a chained jump loses nothing
	else
		local speed = h.Magnitude
		if dir then
			if speed <= run then
				h = approach(h, dir * math.max(run * wishMag, math.min(speed, run)), M.AIR_ACCEL * dt)
			else
				local a = angleTo(h.Unit, dir)
				if math.abs(a) > 2.2 then
					h = h.Unit * math.max(speed - M.AIR_BRAKE * dt, 0)
				else
					local t = math.min(math.abs(a), M.AIR_TURN * dt)
					h = rotate(h, math.sign(a) * t)
					if speed < bhopCap then
						h = h.Unit * math.min(speed + M.AIR_TURN_GAIN * t, bhopCap)
					end
				end
			end
		end
		speed = h.Magnitude
		if speed > bhopCap then
			h = h.Unit * math.max(bhopCap, speed - M.AIR_OVERCAP_DECEL * dt)
		end
	end

	-- jumps
	local vy: number? = nil
	if s.lock <= 0 and s.coyote > 0 and (s.buffer > 0 or (i.jumpHeld and grounded)) then
		local speed = h.Magnitude
		if grounded and s.groundTime <= C.COYOTE and speed > run * M.CHAIN_MIN then
			s.chain += 1
			if speed < bhopCap and s.chain > 1 then
				local gain = if s.buffer > 0 then C.BHOP_GAIN else C.BHOP_GAIN_HELD
				h = h.Unit * math.min(speed * (1 + gain), bhopCap)
			end
		else
			s.chain = 1
		end
		if s.sliding and speed > run and speed < slideCap then
			h = h.Unit * math.min(math.max(h.Magnitude, speed * (1 + C.SLIDE_JUMP_GAIN)), slideCap)
		end
		vy = M.jumpVelocity(g, stats.jumpMul or 1)
		s.buffer, s.coyote, s.lock, s.jumped = 0, 0, M.JUMP_LOCK, "ground"
	elseif i.jumpPressed and not grounded and s.coyote <= 0 and s.airJumps > 0 then
		s.airJumps -= 1
		vy = M.jumpVelocity(g, (stats.jumpMul or 1) * M.AIR_JUMP_HEIGHT_MUL)
		s.buffer, s.lock, s.jumped = 0, M.JUMP_LOCK, "air"
	end

	if h.Magnitude > C.ABS_CAP then h = h.Unit * C.ABS_CAP end
	return h, vy
end

return M
