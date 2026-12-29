--!nonstrict
-- The twelve firing patterns (OWNER: WEAPONS).
-- Patterns[pattern].step(run, m, st, L, dt, id): Lib.S already holds the member's stats, L is levels[level], st is this
-- weapon's private state. .off(run, m, st, id) hides persistent visuals (owner downed, left, or weapon removed).
local Lib = require(script.Parent.Lib)
local Fields = require(script.Parent.Fields)
local S = Lib.S
local r1, r2 = Lib.r1, Lib.r2
local P = {}

local TAU = math.pi * 2
local IDLE = 0.15 -- retry delay when there was nothing to shoot at
local targets = {}

-- Cooldown gate: true when the weapon may fire now. The caller then calls arm() or idle().
local function ready(st, dt)
	st.cd -= dt
	return st.cd <= 0
end
local function arm(st, base)
	st.cd = math.max(st.cd, -0.05) + base * S.cd
end

-- Extra enemies a nail goes through after the first, by weapon level (card texts in Defs.Weapons say the same).
local NAIL_PIERCE = { 1, 1, 1, 1, 2, 2, 2, 4 }
local NAIL_THROUGH = 20 -- studs a nail flies on behind its first target

-- nearest-target projectile -------------------------------------------------------------------------------------------
P.nearest = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		local shots = L.count + S.proj
		local n = Lib.pickNearest(run, m.x, m.z, L.range * S.area, shots, targets)
		if n == 0 then st.cd = IDLE return end
		arm(st, L.cooldown)
		-- one shot of a volley goes to a boss in range; a single nail alternates
		st.alt = not st.alt
		local boss = (shots > 1 or st.alt) and Lib.boss(run, m.x, m.z, L.range * S.area) or nil
		local ex, ez = run.enemies.x, run.enemies.z
		local through = NAIL_THROUGH * S.area
		for k = 1, shots do
			local slot = k == shots and boss or targets[(k - 1) % n + 1]
			local x, z = ex[slot], ez[slot]
			local dx, dz = x - m.x, z - m.z
			local d = math.max(math.sqrt(dx * dx + dz * dz), 0.1)
			Lib.queue(run, { kind = "nail", at = run.time + d / L.speed, member = m, slot = slot, x = x, z = z,
				dx = dx / d, dz = dz / d, damage = L.damage, pierce = NAIL_PIERCE[L.level] or 1, through = through })
			Lib.fx(run, "Shot", { s = id, p = m.idx, x = r1(m.x), z = r1(m.z),
				x2 = r1(x + dx / d * through * 0.6), z2 = r1(z + dz / d * through * 0.6), spd = L.speed })
		end
	end,
}

-- orbit ---------------------------------------------------------------------------------------------------------------
P.orbit = {
	step = function(run, m, st, L, dt, id)
		local n, r, w = L.count + S.proj, L.radius * S.area, L.spin
		if not st.on or st.dirty or st.n ~= n or math.abs(st.r - r) > 0.05 or st.w ~= w then
			st.on, st.dirty, st.n, st.r, st.w = true, false, n, r, w
			Lib.fx(run, "Orbit", { s = id, p = m.idx, n = n, r = r1(r), w = w, on = true })
		end
		st.nextHit = st.nextHit or {}
		local nextHit, now = st.nextHit, run.time
		local e, buf = run.enemies, Lib.A
		local ex, ez, er = e.x, e.z, e.radius
		local found = Lib.ctx.EnemySim.queryCircle(run, m.x, m.z, r + L.reach, buf)
		local base = w * now
		for i = 1, found do
			local s = buf[i]
			if (nextHit[s] or 0) <= now then
				local dx, dz = ex[s] - m.x, ez[s] - m.z
				local d2 = dx * dx + dz * dz
				local reach = L.reach + (er[s] or 1)
				local d = math.sqrt(d2)
				if math.abs(d - r) <= reach then
					for k = 1, n do
						local a = base + TAU * k / n
						local ox, oz = dx - math.sin(a) * r, dz - math.cos(a) * r
						if ox * ox + oz * oz <= reach * reach then
							nextHit[s] = now + L.cooldown * S.cd
							d = math.max(d, 0.1)
							Lib.hit(run, m, s, L.damage, dx / d, dz / d, L.kb)
							break
						end
					end
				end
			end
		end
	end,
	off = function(run, m, st, id)
		if st.on then
			st.on = false
			Lib.fx(run, "Orbit", { s = id, p = m.idx, n = st.n, r = r1(st.r), w = st.w, on = false })
		end
	end,
}

-- cone ----------------------------------------------------------------------------------------------------------------
P.cone = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		arm(st, L.cooldown)
		local len, ang = L.range * S.area, math.rad(L.angle)
		local fx, fz = math.sin(m.yaw), math.cos(m.yaw)
		local buf = Lib.A
		local n = Lib.ctx.EnemySim.queryCone(run, m.x, m.z, fx, fz, len, ang / 2, buf)
		for i = 1, n do Lib.hit(run, m, buf[i], L.damage, fx, fz, L.kb) end
		Lib.fx(run, "Cone", { s = id, p = m.idx, yaw = r2(m.yaw), len = r1(len), ang = r2(ang), dur = r2(L.cooldown * S.cd) })
	end,
}

-- chain ---------------------------------------------------------------------------------------------------------------
P.chain = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		local starts = Lib.pickNearest(run, m.x, m.z, L.reach * S.area, L.bolts, targets)
		if starts == 0 then st.cd = IDLE return end
		arm(st, L.cooldown)
		st.seen = st.seen or {}
		local seen, stamp = st.seen, Lib.stamp(run)
		local ex, ez, buf = run.enemies.x, run.enemies.z, Lib.A
		local hop, hits = L.range * S.area, L.count + S.proj
		local first1, first2 = targets[1], starts > 1 and targets[2] or nil
		st.alt = not st.alt
		local boss = st.alt and Lib.boss(run, m.x, m.z, L.reach * S.area)
		if boss and boss ~= first2 then first1 = boss end
		if first2 then seen[first2] = stamp end -- reserved for the second bolt
		for b = 1, L.bolts do
			-- a second bolt without its own target may run over the same enemies again
			if b > 1 and not first2 then stamp = Lib.stamp(run) end
			local cur = (b == 1 or not first2) and first1 or first2
			if b > 1 and not Lib.isAlive(run, cur) then break end
			local px, pz = m.x, m.z
			local pts = { r1(px), r1(pz) }
			for h = 1, hits do
				seen[cur] = stamp
				local x, z = ex[cur], ez[cur]
				local dx, dz = x - px, z - pz
				local d = math.max(math.sqrt(dx * dx + dz * dz), 0.1)
				pts[#pts + 1] = r1(x)
				pts[#pts + 1] = r1(z)
				Lib.hit(run, m, cur, L.damage, dx / d, dz / d, 0.5)
				px, pz = x, z
				if h == hits then break end
				local n = Lib.ctx.EnemySim.queryCircle(run, x, z, hop, buf)
				local best, bd = nil, math.huge
				for i = 1, n do
					local s = buf[i]
					if seen[s] ~= stamp then
						local ax, az = ex[s] - x, ez[s] - z
						local q = ax * ax + az * az
						if q < bd then best, bd = s, q end
					end
				end
				if not best then break end
				cur = best
			end
			Lib.fx(run, "Chain", { s = id, pts = pts })
		end
	end,
}

-- thrown at a place: ground zone and bomb -----------------------------------------------------------------------------
-- The first can goes to the densest cluster, the rest to random enemies. Returns false when nobody is in reach.
local function throwCans(run, m, st, L, id, flight, make)
	local reach, r = L.reach * S.area, L.radius * S.area
	local dx, dz, count = Lib.ctx.EnemySim.densest(run, m.x, m.z, reach, r)
	if not dx or (count or 0) <= 0 then return false end
	local cans = L.count + S.proj
	st.alt = not st.alt
	local boss = (cans > 1 or st.alt) and Lib.boss(run, m.x, m.z, reach) or nil
	for k = 1, cans do
		local x, z = dx, dz
		if boss and k == cans then
			x, z = run.enemies.x[boss], run.enemies.z[boss]
		elseif k > 1 then
			local a, b = Lib.randomSpot(run, m.x, m.z, reach)
			if a then x, z = a, b end
		end
		local ox, oz = x - m.x, z - m.z
		local d = math.max(math.sqrt(ox * ox + oz * oz), 1)
		local at = flight + (k - 1) * 0.08
		Lib.fx(run, "Shot", { s = id, p = m.idx, x = r1(m.x), z = r1(m.z), x2 = r1(x), z2 = r1(z), spd = r1(d / at) })
		local rec = make(L, r)
		rec.at, rec.member, rec.s, rec.x, rec.z, rec.r = run.time + at, m, id, x, z, r
		Lib.queue(run, rec)
	end
	return true
end

local function makeZone(L) return { kind = "zone", damage = L.damage, dur = L.duration * S.dur, slow = L.slow } end
local function makeBomb(L) return { kind = "bomb", damage = L.damage, frag = L.frag, kb = L.kb } end

P.zone = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		if throwCans(run, m, st, L, id, 0.5, makeZone) then arm(st, L.cooldown) else st.cd = IDLE end
	end,
}
P.bomb = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		if throwCans(run, m, st, L, id, 0.6, makeBomb) then arm(st, L.cooldown) else st.cd = IDLE end
	end,
}

-- boomerang -----------------------------------------------------------------------------------------------------------
P.rang = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		local range = L.range * S.area
		local slot = Lib.ctx.EnemySim.nearest(run, m.x, m.z, range)
		if not slot then st.cd = IDLE return end
		arm(st, L.cooldown)
		st.alt = not st.alt
		slot = st.alt and Lib.boss(run, m.x, m.z, range) or slot
		local a0 = math.atan2(run.enemies.x[slot] - m.x, run.enemies.z[slot] - m.z)
		local n = L.count + S.proj
		local fan = math.min(0.5, TAU / n)
		for k = 1, n do
			local a = a0 + fan * (k // 2) * (k % 2 == 0 and 1 or -1) -- center first, then alternating sides
			Fields.addRang(run, m, math.sin(a), math.cos(a), range, 2 * range / L.speed, L.width, L.damage, L.back, id)
		end
	end,
}

-- sweeping beam -------------------------------------------------------------------------------------------------------
local BEAM_TICK = 0.2 -- each enemy takes damage at most this often
P.beam = {
	step = function(run, m, st, L, dt, id)
		st.cd -= dt
		local Sim = Lib.ctx.EnemySim
		if not st.left then
			if st.cd > 0 then return end
			if not Sim.nearest(run, m.x, m.z, L.range * S.area) then st.cd = IDLE return end
			arm(st, L.cooldown)
			st.dur = L.duration * S.dur
			st.left = st.dur
			st.sweep = math.rad(L.sweep)
			st.yaw0 = m.yaw - st.sweep / 2
			st.len, st.n = L.range * S.area, L.count + S.proj // 2
			st.nextHit = st.nextHit or {}
			for k = 1, st.n do
				Lib.fx(run, "Beam", { s = id, p = m.idx, yaw = r2(st.yaw0 + TAU * (k - 1) / st.n), sweep = r2(st.sweep),
					len = r1(st.len), w = L.width, dur = r2(st.dur) })
			end
		end
		local yaw = st.yaw0 + st.sweep * (1 - st.left / st.dur)
		local buf, nextHit, now = Lib.A, st.nextHit, run.time
		for k = 1, st.n do
			local a = yaw + TAU * (k - 1) / st.n
			local dx, dz = math.sin(a), math.cos(a)
			local n = Sim.queryLine(run, m.x, m.z, m.x + dx * st.len, m.z + dz * st.len, L.width / 2, buf)
			for i = 1, n do
				local s = buf[i]
				if (nextHit[s] or 0) <= now then
					nextHit[s] = now + BEAM_TICK - 0.001
					Lib.hit(run, m, s, L.damage * BEAM_TICK)
				end
			end
		end
		st.left -= dt
		if st.left <= 0.001 then st.left = nil end
	end,
	off = function(run, m, st) st.left = nil end,
}

-- mine ----------------------------------------------------------------------------------------------------------------
P.mine = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		arm(st, L.cooldown)
		local fx, fz = math.sin(m.yaw), math.cos(m.yaw)
		local n, cap = L.drop + S.proj // 2, L.count + S.proj
		for k = 1, n do
			local side = (k - (n + 1) / 2) * 7
			Fields.addMine(run, m, m.x - fx * 2 + fz * side, m.z - fz * 2 - fx * side, L.radius * S.area, L.damage, L.kb, cap, id)
		end
	end,
}

-- summon --------------------------------------------------------------------------------------------------------------
local BUDDY_TYPE = 20
local LEASH, SIGHT, THINK = 50, 34, 0.35
local BUMP = 5 -- a ram hits everything this close to the robot (area bonus applies)

local function dropBot(run, bot, wait)
	if bot.slot then
		Lib.ctx.EnemySim.remove(run, bot.slot, 1)
		bot.slot = nil
	end
	bot.wait, bot.target = wait, nil
end

-- nearest enemy to the robot that no sibling is chasing (shared targets only when nothing else is around)
local function pickTarget(run, m, bots, bot)
	local ex, ez, buf = run.enemies.x, run.enemies.z, Lib.A
	local n = Lib.ctx.EnemySim.queryCircle(run, bot.x, bot.z, SIGHT, buf)
	local best, bd = nil, math.huge
	for i = 1, n do
		local s = buf[i]
		local ox, oz = ex[s] - m.x, ez[s] - m.z
		if ox * ox + oz * oz <= LEASH * LEASH then
			local dx, dz = ex[s] - bot.x, ez[s] - bot.z
			local d = dx * dx + dz * dz
			for _, other in bots do
				if other ~= bot and other.target == s then d += SIGHT * SIGHT break end
			end
			if d < bd then best, bd = s, d end
		end
	end
	return best
end

P.summon = {
	step = function(run, m, st, L, dt, id)
		local Sim, e = Lib.ctx.EnemySim, run.enemies
		st.bots = st.bots or {}
		local bots, want = st.bots, L.count + S.proj + S.bots
		for i = #bots, want + 1, -1 do
			dropBot(run, bots[i], 0)
			bots[i] = nil
		end
		for i = 1, want do
			local bot = bots[i]
			if not bot then
				bot = { wait = 0.2 * i, hitCd = 0, think = 0, back = 0, x = 0, z = 0, yaw = 0, ends = 0 }
				bots[i] = bot
			end
			if bot.slot and run.time >= bot.ends then dropBot(run, bot, L.rest * S.cd) end
			if not bot.slot then
				bot.wait -= dt
				if bot.wait <= 0 then
					local a = TAU * i / want
					bot.x, bot.z = m.x + math.sin(a) * 4, m.z + math.cos(a) * 4
					bot.slot = Sim.spawnPuppet(run, BUDDY_TYPE, bot.x, bot.z, a)
					bot.ends = run.time + L.duration * S.dur * S.summon
					bot.hitCd, bot.think, bot.back = 0, 0, 0
					if not bot.slot then bot.wait = 1 end -- puppet cap reached: try again later
				end
			end
			if bot.slot then
				bot.hitCd -= dt
				bot.think -= dt
				local tgt = bot.target
				if tgt and not Lib.isAlive(run, tgt) then tgt = nil bot.think = 0 end
				if bot.think <= 0 then
					bot.think = THINK
					bot.target = nil
					tgt = i == 1 and Lib.boss(run, bot.x, bot.z, SIGHT) or pickTarget(run, m, bots, bot)
				end
				bot.target = tgt
				local gx, gz, stop
				if tgt then
					gx, gz, stop = e.x[tgt], e.z[tgt], (e.radius[tgt] or 1) + 1
				else -- idle: trot around the owner
					local a = TAU * i / want + run.time * 0.8
					gx, gz, stop = m.x + math.sin(a) * 6, m.z + math.cos(a) * 6, 0.5
				end
				local dx, dz = gx - bot.x, gz - bot.z
				local d = math.max(math.sqrt(dx * dx + dz * dz), 0.01)
				dx, dz = dx / d, dz / d
				local move = math.min(L.speed * dt, math.max(d - stop, 0))
				if tgt and d <= stop + 0.6 and bot.hitCd <= 0 then
					bot.hitCd = L.cooldown * S.cd
					bot.back = 0.2 -- bounce off, then ram again
					local buf = Lib.A
					local n = Sim.queryCircle(run, bot.x, bot.z, BUMP * S.area, buf)
					for k = 1, n do
						local s = buf[k]
						local ox, oz = e.x[s] - bot.x, e.z[s] - bot.z
						local od = math.max(math.sqrt(ox * ox + oz * oz), 0.01)
						Lib.hit(run, m, s, L.damage, ox / od, oz / od, L.kb)
					end
				end
				if bot.back > 0 then
					bot.back -= dt
					move = -L.speed * 0.5 * dt
				end
				bot.x = math.clamp(bot.x + dx * move, 2, 510)
				bot.z = math.clamp(bot.z + dz * move, 2, 510)
				bot.yaw = math.atan2(dx, dz)
				Sim.movePuppet(run, bot.slot, bot.x, bot.z, bot.yaw)
			end
		end
	end,
	off = function(run, m, st)
		for _, bot in st.bots or {} do dropBot(run, bot, 0.5) end
	end,
}

-- aura ----------------------------------------------------------------------------------------------------------------
P.aura = {
	step = function(run, m, st, L, dt, id)
		local r = L.radius * S.area
		if not st.on or st.dirty or math.abs(st.r - r) > 0.05 then
			st.on, st.dirty, st.r = true, false, r
			Lib.fx(run, "Aura", { s = id, p = m.idx, r = r1(r), on = true })
		end
		if not ready(st, dt) then return end
		arm(st, L.cooldown)
		local Sim, buf = Lib.ctx.EnemySim, Lib.A
		local n = Sim.queryCircle(run, m.x, m.z, r, buf)
		for i = 1, n do
			Sim.slow(run, buf[i], L.slow, 0.65)
			Lib.hit(run, m, buf[i], L.damage)
		end
	end,
	off = function(run, m, st, id)
		if st.on then
			st.on = false
			Lib.fx(run, "Aura", { s = id, p = m.idx, r = r1(st.r), on = false })
		end
	end,
}

-- piercing line toward the toughest enemy -----------------------------------------------------------------------------
P.pierce = {
	step = function(run, m, st, L, dt, id)
		if not ready(st, dt) then return end
		local Sim, e, buf = Lib.ctx.EnemySim, run.enemies, Lib.A
		local len = L.range * S.area
		local slot = Sim.toughest(run, m.x, m.z, len)
		if not slot then st.cd = IDLE return end
		arm(st, L.cooldown)
		local a0 = math.atan2(e.x[slot] - m.x, e.z[slot] - m.z)
		local shots, pierce = L.shots + S.proj // 2, L.count + S.proj
		for k = 1, shots do
			local a = a0 + 0.14 * (k // 2) * (k % 2 == 0 and 1 or -1)
			local dx, dz = math.sin(a), math.cos(a)
			local n = Sim.queryLine(run, m.x, m.z, m.x + dx * len, m.z + dz * len, L.width / 2, buf)
			local hits, reach = math.min(pierce, n), len
			for i = 1, hits do -- partial selection sort: closest along the line first
				local bi, bd = i, math.huge
				for j = i, n do
					local s = buf[j]
					local d = (e.x[s] - m.x) * dx + (e.z[s] - m.z) * dz
					if d < bd then bi, bd = j, d end
				end
				buf[i], buf[bi] = buf[bi], buf[i]
				if i == pierce then reach = math.clamp(bd, 4, len) end
			end
			for i = 1, hits do Lib.hit(run, m, buf[i], L.damage, dx, dz, L.kb) end
			Lib.fx(run, "Shot", { s = id, p = m.idx, x = r1(m.x), z = r1(m.z),
				x2 = r1(m.x + dx * reach), z2 = r1(m.z + dz * reach), spd = 220 })
		end
	end,
}

return P
