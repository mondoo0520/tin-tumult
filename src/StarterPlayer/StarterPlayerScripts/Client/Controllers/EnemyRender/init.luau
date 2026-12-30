--!nonstrict
--!optimize 2
-- EnemyRender (owner: RENDER): pooled anchored visuals for enemies and puppets, driven by RunClient.
local Models = require(script:WaitForChild("Models"))
local Interp = require(script:WaitForChild("Interp"))

local EnemyRender = {}

local ctx, Defs, STATE
local PARK = CFrame.new(0, 5000, 0)
local PREWARM = { [1] = 80, [2] = 36, [3] = 24, [4] = 18, [5] = 40, [6] = 18, [7] = 20, [8] = 2, [20] = 6, [21] = 12, [22] = 6, [23] = 16, [24] = 6 }
local NEAR = { 58, 98, 156 }   -- full detail inside this distance, by quality tier
local MID = { 117, 182, 260 }
local FAR = 220                -- beyond this, refresh every third frame
local DYING_CAP = { 8, 16, 30 }
local FLASH_CAP = 24
local RECOIL, RECOIL_BACK = 0.16, 0.8   -- seconds, studs: a hit body tips over and jumps back
local POP = 0.07               -- a dying robot swells white for this long before it bursts
local BOSS_KEEP = 0.65         -- share of boss/elite pieces kept on tier 1
local VIEW_FADE = 0.9         -- big bodies standing between the camera and the player turn see-through
local WARN_FADE = 0.45         -- ... but their magenta pieces stay this visible while an attack is coming

local Players = game:GetService("Players")

local folder, info
local models = {}   -- [typeId] = compiled model
local free = {}     -- [typeId] = { visual }
local vis = {}      -- [slot] = visual
local dying = {}
local interp = Interp.new()
local frameNo, flashing = 0, 0

local sin, cos, abs, exp, pi, tau = math.sin, math.cos, math.abs, math.exp, math.pi, math.pi * 2
local fromO, Angles = CFrame.fromOrientation, CFrame.Angles

-- typeId + ELITE is the bigger, glowing variant of a regular type
local ELITE = 1000
local function modelOf(typeId)
	local m = models[typeId]
	if not m then
		local def = Defs.byType[typeId % ELITE] or Defs.list[1]
		m = Models.compile(def, typeId >= ELITE)
		models[typeId] = m
		free[typeId] = {}
	end
	return m
end

local function build(typeId)
	local m = modelOf(typeId)
	local v = { m = m, typeId = typeId, parts = table.create(m.n), shown = m.n, tintKey = 0 }
	for i = 1, m.n do
		local p = Models.newPart(m.spec[i], m.color[i])
		p.CFrame = PARK
		p.Parent = folder
		v.parts[i] = p
	end
	return v
end

-- state colours: body blend and eye. Magenta (FxRender.Styles hostile family) = an attack is coming or running.
local WHITE = Color3.new(1, 1, 1)
local HOT, HOT_EYE = Color3.fromRGB(255, 25, 105), Color3.fromRGB(255, 70, 140)
local TINT = {
	[1] = { HOT, 0.8, HOT_EYE },                                                 -- Windup
	[2] = { HOT, 0.5, HOT_EYE },                                                 -- Attack
	[3] = { Color3.fromRGB(110, 120, 150), 0.6, Color3.fromRGB(70, 75, 95) },    -- Stunned
	[4] = { HOT, 0.7, HOT_EYE },                                                 -- Special1: always an attack
	[5] = { Color3.fromRGB(255, 220, 90), 0.45, Color3.fromRGB(255, 235, 160) }, -- Special2: open for damage
	[6] = { Color3.fromRGB(140, 155, 180), 0.45, Color3.fromRGB(110, 120, 140) },-- Shielded
	[-1] = { WHITE, 0.7, WHITE },                                                -- hit flash
}
local HOSTILE_KEY = { [1] = true, [2] = true, [4] = true } -- hit flashes never cover these

-- warning spike over the head of a robot that is winding up: magenta spike, black ball on top.
-- Separate parts, so the see-through fade of a body never touches them.
local WARN_CAP = { 8, 16, 28 }
local warnings, warnShown = {}, 0 -- { spike, ball, scale }
local STAND = Angles(pi / 2, 0, 0)
-- bosses winding up this frame, for the screen-edge marker (BossEdge). Reused, read-only for others.
local bossWarn = { n = 0, pos = {} } -- pos[i] = world point of the spike
local function warnPair(i)
	local w = warnings[i]
	if not w then
		w = {
			Models.newPart({ shape = "Dart", size = Vector3.one, mat = Enum.Material.Neon }, HOT),
			Models.newPart({ shape = "Ball", size = Vector3.one, mat = Enum.Material.SmoothPlastic }, Color3.fromRGB(38, 0, 20)),
			0,
		}
		w[1].CFrame, w[2].CFrame = PARK, PARK
		w[1].Parent, w[2].Parent = folder, folder
		warnings[i] = w
	end
	return w
end

local function setTint(v, key)
	if v.tintKey == key then return end
	v.tintKey = key
	local m, t = v.m, TINT[key]
	for i = 1, m.n do
		if m.tint[i] then
			v.parts[i].Color = if t then m.color[i]:Lerp(t[1], t[2]) else m.color[i]
		elseif m.eye[i] then
			v.parts[i].Color = if t then t[3] else m.color[i]
		end
	end
end

-- mode: 0 solid, 1 see-through, 2 see-through with an attack coming (tinted pieces and eyes stay readable)
local function setFade(v, mode)
	if (v.fade or 0) == mode then return end
	v.fade = mode
	local m = v.m
	for i = 1, m.n do
		v.parts[i].LocalTransparencyModifier = if mode == 0 then 0
			elseif mode == 1 then VIEW_FADE
			elseif m.eye[i] then 0
			elseif m.tint[i] then WARN_FADE
			else VIEW_FADE
	end
end

local function release(v)
	if v.flashUntil then v.flashUntil = nil; flashing -= 1 end
	setFade(v, 0)
	setTint(v, 0)
	for i = 1, v.shown do v.parts[i].CFrame = PARK end
	v.shown = 0
	table.insert(free[v.typeId], v)
end

local function acquire(typeId)
	modelOf(typeId)
	local v = table.remove(free[typeId]) or build(typeId)
	v.shown, v.born, v.x, v.z, v.y, v.rot, v.phase, v.pose, v.speed = 0, os.clock(), nil, nil, 0, nil, 0, 0, 0
	v.hitAt, v.hidden = -1, false
	return v
end

-- piece animation; returns the CFrame relative to the body
local function piece(m, i, kind, phase, t, pose, stride)
	local off, inner, arg = m.off[i], m.inner[i], m.arg[i]
	if kind == "leg" then
		return off * CFrame.new(0, 0, sin(phase) * arg * m.strideAmp * stride) * inner
	elseif kind == "roll" then
		return off * Angles(phase, 0, 0) * inner
	elseif kind == "spinY" then
		return off * Angles(0, t * arg % tau, 0) * inner
	elseif kind == "spinX" then
		return off * Angles(t * arg % tau, 0, 0) * inner
	elseif kind == "spinZ" then
		return off * Angles(0, 0, t * arg % tau) * inner
	elseif kind == "orbit" then
		return Angles(0, t * arg % tau, 0) * off * CFrame.new(0, sin(t * 2.3 + i) * 0.5, 0) * inner
	elseif kind == "pump" then
		return off * CFrame.new(0, (0.35 + 0.35 * sin(t * 2.2) + pose) * arg * m.height, 0) * inner
	elseif kind == "jaw" then
		return off * Angles(0, arg * (0.25 + 0.15 * sin(t * 3) + 0.75 * pose), 0) * inner
	elseif kind == "arm" then
		return off * Angles(-arg * (pose * 1.3 + 0.12 * sin(phase)), 0, 0) * inner
	elseif kind == "blink" then
		return off * CFrame.new(0, sin(t * 5) * 0.02 * m.height, 0) * inner
	end
	return off * inner
end

-- body transform by gait
local function body(v, m, x, y, z, yaw, now, slot)
	local gait, ph = m.gait, v.phase
	local pitch, roll, up = 0, 0, 0
	local stride = math.min(1, v.speed / 5)
	if gait == "waddle" then
		roll = sin(ph) * 0.16 * stride
		up = abs(cos(ph)) * 0.35 * stride
	elseif gait == "roll" then
		roll = sin(now * 4 + slot) * 0.1
	elseif gait == "hop" then
		up = abs(sin(ph)) * 0.9 * stride
	elseif gait == "heavy" or gait == "boss" then
		roll = sin(ph) * 0.07 * stride
		up = abs(cos(ph)) * 0.02 * m.height * stride
	elseif gait == "float" then
		up = 1 + sin(now * 1.7) * 0.8
		roll = sin(now * 1.1) * 0.05
	end
	if v.tintKey == 1 then
		x += sin(now * 60 + slot) * 0.012 * m.height
		pitch -= 0.12
	elseif v.tintKey == 3 then
		roll += sin(now * 9) * 0.18
		pitch += 0.15
	end
	local h = now - v.hitAt
	if h < RECOIL and not m.big then
		local k = 1 - h / RECOIL
		pitch -= k * 0.42
		x -= sin(yaw) * RECOIL_BACK * k
		z -= cos(yaw) * RECOIL_BACK * k
	end
	if not m.puppet then
		local age = now - v.born
		if age < 0.25 then up -= (1 - age / 0.25) * m.height end -- climbs out of the ground
	end
	return CFrame.new(x, y + up, z) * fromO(pitch, yaw, roll), stride
end

local function startDying(slot, v, cause)
	local cap = DYING_CAP[ctx.RunClient.quality()]
	if cause ~= 0 or v.hidden or not v.x or v.m.puppet or (#dying >= cap and not v.m.big) then
		release(v)
		return
	end
	if v.flashUntil then v.flashUntil = nil; flashing -= 1 end
	setFade(v, 0)
	setTint(v, -1)
	v.t0, v.seed = os.clock(), slot
	v.dieDur = if v.m.def.boss then 1.5 elseif v.m.big then 0.9 else 0.45
	v.root = CFrame.new(v.x, v.y, v.z) * fromO(0, v.rot or 0, 0)
	table.insert(dying, v)
end

-- API used by RunClient ------------------------------------------------------------------------------

function EnemyRender.spawn(slot, typeId, tick, x, z, elite)
	if vis[slot] then release(vis[slot]); vis[slot] = nil end
	interp:spawn(slot, tick, x, z)
	local def = Defs.byType[typeId]
	local boost = elite and def and not def.elite and not def.boss and not def.puppet
	vis[slot] = acquire(if boost then typeId + ELITE else typeId)
	if def and def.boss then
		ctx.Bus.fire("Sfx", "boss_spawn")
		ctx.Bus.fire("CameraShake", 0.5)
	end
end

function EnemyRender.die(slot, cause)
	local v = vis[slot]
	interp:kill(slot)
	if not v then return end
	vis[slot] = nil
	if cause == 0 and v.x and info and not v.m.puppet then
		local pos = info.origin + Vector3.new(v.x, v.y, v.z)
		if v.m.def.boss then
			ctx.Bus.fire("Sfx", "boss_die")
			ctx.Bus.fire("CameraShake", 0.9)
		elseif v.m.def.elite then
			ctx.RunClient.sfx("elite_die", pos)
			ctx.RunClient.sfx("kill", pos)
			ctx.Bus.fire("CameraShake", 0.35)
		else
			ctx.RunClient.sfx("kill", pos)
		end
		if not v.hidden then ctx.FxRender.pop(pos, v.m.height, v.m.color[1], if v.m.def.boss then 3 elseif v.m.def.elite then 2 else 1) end
	end
	startDying(slot, v, cause)
end

function EnemyRender.snapTick(tick, now) interp:clock(tick, now) end
function EnemyRender.sample(slot, tick, x, z, yaw, state) interp:sample(slot, tick, x, z, yaw, state) end

-- a hit landed: recoil + short flash. Returns the world point for the damage number.
function EnemyRender.hit(slot, _crit): Vector3?
	local v = vis[slot]
	if not v or not v.x or v.hidden or not info then return nil end
	local now = os.clock()
	if now - v.hitAt > 0.12 then v.hitAt = now end
	if not v.flashUntil and flashing < FLASH_CAP and not HOSTILE_KEY[v.tintKey] then
		flashing += 1
		v.flashUntil = now + 0.07
		setTint(v, -1)
	end
	return info.origin + Vector3.new(v.x, v.y + v.m.height * 0.6, v.z)
end

-- arena-local x, z of a drawn enemy (nil when unknown)
function EnemyRender.positionOf(slot)
	local v = vis[slot]
	if v then return v.x, v.z end
	return nil
end

-- { n, pos = { world point } }: bosses winding up right now
function EnemyRender.bossWarnings() return bossWarn end

function EnemyRender.begin(i, f)
	info, folder = i, f
	interp = Interp.new()
end

function EnemyRender.clear()
	for _, v in vis do release(v) end
	for _, v in dying do release(v) end
	table.clear(vis)
	table.clear(dying)
	for _, w in warnings do w[1].CFrame, w[2].CFrame = PARK, PARK end
	warnShown, bossWarn.n = 0, 0
	interp = Interp.new()
	flashing = 0
end

function EnemyRender.stop()
	EnemyRender.clear()
	info = nil
end

function EnemyRender.step(frame)
	frameNo += 1
	local parts, cfs, n = frame.parts, frame.cfs, frame.n
	local now, dt, tier = frame.now, frame.dt, frame.tier
	local rt = interp:renderTick(now)
	local o = info.origin
	local ox, oy, oz = o.X, o.Y, o.Z
	local cx, cz = frame.camX, frame.camZ
	local near2, mid2, far2 = NEAR[tier] ^ 2, MID[tier] ^ 2, FAR * FAR
	local turn, blend = 1 - exp(-12 * dt), 1 - exp(-10 * dt)
	local sampleY = info.sampleY
	local states, yaws = interp.state, interp.yaw

	-- camera -> player segment (world x, z) for the see-through test on big bodies
	local camera = workspace.CurrentCamera
	local char = Players.LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local viewOk = camera ~= nil and hrp ~= nil
	local vax, vaz, vbx, vbz, vlen2 = 0, 0, 0, 0, 0
	if viewOk then
		local a, b = camera.CFrame.Position, hrp.Position
		vax, vaz = a.X, a.Z
		vbx, vbz = b.X - a.X, b.Z - a.Z
		vlen2 = vbx * vbx + vbz * vbz
	end

	local warn, warnCap = 0, WARN_CAP[tier]
	bossWarn.n = 0
	for slot, v in vis do
		local m = v.m
		local x, z = interp:at(slot, rt)
		local dx, dz = x - cx, z - cz
		local d2 = dx * dx + dz * dz
		local state = states[slot]
		if state == 5 and m.def.id == "laundry_cyclone" then state = 4 end -- its Special2 is an attack
		if v.flashUntil then
			if now >= v.flashUntil then
				v.flashUntil = nil
				flashing -= 1
				setTint(v, state)
			end
		else
			setTint(v, state)
		end
		if d2 < far2 or m.big or v.shown == 0 or (slot + frameNo) % 3 == 0 then
			local want
			if state == 7 then want = 0
			elseif m.big then want = if tier == 1 then math.ceil(m.n * BOSS_KEEP) else m.n
			elseif d2 < near2 then want = m.n
			elseif d2 < mid2 then want = m.mid
			else want = 1 end
			v.hidden = want == 0

			if v.x then
				local mx, mz = x - v.x, z - v.z
				local sp = math.min(60, math.sqrt(mx * mx + mz * mz) / math.max(dt, 1e-3))
				v.speed += (sp - v.speed) * blend
			end
			local stepLen = if m.gait == "roll" then 2 / m.height else 5 / m.height
			v.phase = (v.phase + v.speed * stepLen * dt) % tau
			local target = yaws[slot]
			local rot = v.rot or target
			rot += ((target - rot + pi) % tau - pi) * turn
			v.rot = rot
			local wantPose = if state == 1 then 1 elseif state == 2 then -0.45 else 0
			v.pose += (wantPose - v.pose) * (if state == 2 then turn * 2 else blend)

			local y = sampleY(x, z) + m.centerY
			v.x, v.y, v.z = x, y, z
			do -- anything standing between the camera and the player goes see-through
				local blocks = false
				if viewOk and vlen2 > 1 and not m.puppet then
					local px, pz = ox + x - vax, oz + z - vaz
					local t = (px * vbx + pz * vbz) / vlen2
					if t < 0.9 then -- in front of the player (far side) never blocks the view
						if t < 0 then t = 0 end
						local qx, qz = px - vbx * t, pz - vbz * t
						local r = math.max(m.def.radius or 2, m.height * 0.3) * (if m.big then 1.3 else 1.15)
						blocks = qx * qx + qz * qz < r * r
					end
				end
				setFade(v, if not blocks then 0 elseif HOSTILE_KEY[state] then 2 else 1)
			end
			if want > 0 then
				local root, stride = body(v, m, ox + x, oy + y, oz + z, rot, now, slot)
				local ps, off, anim = v.parts, m.off, m.anim
				for i = 1, want do
					n += 1
					parts[n] = ps[i]
					local kind = anim[i]
					cfs[n] = root * (if kind then piece(m, i, kind, v.phase, now, v.pose, stride) else off[i])
				end
			end
			local boss = m.def.boss == true -- a boss always gets its spike, whatever the cap or distance
			if want > 0 and (boss or (warn < warnCap and d2 < mid2)) and (state == 1 or state == 4 or (state == 2 and m.def.role == "fast")) then
				warn += 1
				local w = warnPair(warn)
				local s = if boss then 3 elseif m.big then 2 else 1.3
				if w[3] ~= s then
					w[3] = s
					w[1].Size, w[2].Size = Vector3.new(s, s, 3 * s), Vector3.one * (s * 0.9)
				end
				local top = CFrame.new(ox + x, oy + y + m.height * 0.5 + 1.9 * s + abs(sin(now * 9)) * 0.5 * s + (if m.big and not boss then 1.2 else 0), oz + z)
				if boss then
					bossWarn.n += 1
					bossWarn.pos[bossWarn.n] = top.Position
				end
				parts[n + 1], cfs[n + 1] = w[1], top * STAND
				parts[n + 2], cfs[n + 2] = w[2], top + Vector3.new(0, 1.5 * s, 0)
				n += 2
			end
			for i = want + 1, v.shown do
				n += 1
				parts[n] = v.parts[i]
				cfs[n] = PARK
			end
			v.shown = want
		end
	end

	for i = warn + 1, warnShown do
		parts[n + 1], cfs[n + 1] = warnings[i][1], PARK
		parts[n + 2], cfs[n + 2] = warnings[i][2], PARK
		n += 2
	end
	warnShown = warn

	-- scrap bursts: the pieces of a dead robot fly apart
	for k = #dying, 1, -1 do
		local v = dying[k]
		local t = now - v.t0
		if t >= v.dieDur then
			dying[k] = dying[#dying]
			dying[#dying] = nil
			release(v)
		else
			local m = v.m
			local swell = 1
			if t < POP then
				swell = 1 + 0.35 * sin(t / POP * pi * 0.5)
				t = 0
			else
				if v.tintKey ~= 0 then setTint(v, 0) end
				t -= POP
			end
			local sp = if m.big then 16 else 11
			local g = if m.big then 34 else 60
			for i = 1, v.shown do
				local a = i * 2.4 + v.seed
				local up = (sp + i % 3 * 3) * t - g * 0.5 * t * t
				n += 1
				parts[n] = v.parts[i]
				local base = v.root * (if m.anim[i] then m.off[i] * m.inner[i] else m.off[i])
				if swell > 1 then base += (base.Position - v.root.Position) * (swell - 1) end
				cfs[n] = CFrame.new(ox + sin(a) * sp * t, oy + up, oz + cos(a) * sp * t) * base * Angles(t * 9, t * 6 * (i % 2 * 2 - 1), 0)
			end
		end
	end
	frame.n = n
end

function EnemyRender.prewarm(f)
	folder = folder or f
	for i = 1, WARN_CAP[2] do warnPair(i) end
	local made = 0
	for typeId, count in PREWARM do
		if Defs.byType[typeId] then
			modelOf(typeId)
			for _ = 1, count do
				local v = build(typeId)
				v.shown = 0
				table.insert(free[typeId], v)
				made += 1
				if made % 6 == 0 then task.wait() end
			end
		end
	end
end

function EnemyRender.init(c)
	ctx = c
	Defs = require(ctx.Shared:WaitForChild("Defs"):WaitForChild("Enemies"))
	STATE = Defs.STATE
	assert(STATE.Hidden == 7 and STATE.Windup == 1 and STATE.Attack == 2, "enemy STATE values changed")
end

return EnemyRender
