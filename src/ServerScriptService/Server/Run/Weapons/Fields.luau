--!nonstrict
-- Things that live on the ground or in the air after a weapon fired (OWNER: WEAPONS):
-- delayed impacts, oil zones, mines, boomerangs. They keep working while their owner is downed; only leaving removes them.
local Lib = require(script.Parent.Lib)
local S = Lib.S
local Fields = {}

local ZONE_TICK = 0.5
local MINE_ARM = 0.4
local MINE_TOUCH = 2.5
local NAIL_WIDTH = 1.2 -- half width of the path behind the first target
local NAIL_REACH = 5 -- a nail whose target died hits another enemy this close to the impact point

local function swapRemove(list, i)
	local n = #list
	list[i] = list[n]
	list[n] = nil
end

local resolve = {}

function resolve.nail(run, q)
	local e = run.enemies
	local slot = q.slot
	local ok = Lib.isAlive(run, slot)
	if ok then -- slot ids are recycled: make sure this is still the enemy near the aim point
		local dx, dz = e.x[slot] - q.x, e.z[slot] - q.z
		ok = dx * dx + dz * dz <= 400
	end
	if not ok then slot = Lib.ctx.EnemySim.nearest(run, q.x, q.z, NAIL_REACH) end
	if not slot then return end
	local x, z = e.x[slot], e.z[slot] -- read before the hit: a kill frees the slot
	local dx, dz = q.dx, q.dz
	local n, buf = 0, Lib.B
	if q.pierce > 0 then
		n = Lib.ctx.EnemySim.queryLine(run, x, z, x + dx * q.through, z + dz * q.through, NAIL_WIDTH, buf)
	end
	-- order the ones behind by distance, as far as the nail can go (the first target may be among them)
	local want = math.min(q.pierce + 1, n)
	for i = 1, want do
		local bi, bd = i, math.huge
		for j = i, n do
			local s = buf[j]
			local d = (e.x[s] - x) * dx + (e.z[s] - z) * dz
			if d < bd then bi, bd = j, d end
		end
		buf[i], buf[bi] = buf[bi], buf[i]
	end
	Lib.hit(run, q.member, slot, q.damage, dx, dz, 1)
	local left = q.pierce
	for i = 1, want do
		if left <= 0 then break end
		if buf[i] ~= slot then
			left -= 1
			Lib.hit(run, q.member, buf[i], q.damage, dx, dz, 1)
		end
	end
end

function resolve.bomb(run, q)
	Lib.explode(run, q.member, q.x, q.z, q.r, q.damage, q.kb, q.s)
	local n = q.frag
	if n > 0 then
		local a0 = run.rng:NextNumber() * math.pi * 2
		for k = 1, n do
			local a = a0 + k * 2 * math.pi / n
			Lib.queue(run, { kind = "frag", at = run.time + 0.25, member = q.member, s = q.s,
				x = q.x + math.sin(a) * q.r, z = q.z + math.cos(a) * q.r, r = q.r * 0.5, damage = q.damage * 0.35, kb = 0 })
		end
	end
end

function resolve.frag(run, q)
	Lib.explode(run, q.member, q.x, q.z, q.r, q.damage, q.kb, q.s)
end

function resolve.zone(run, q)
	local id = Lib.nextId(run)
	local zones = run.weapons.zones
	zones[#zones + 1] = { id = id, member = q.member, x = q.x, z = q.z, r = q.r, damage = q.damage, slow = q.slow,
		ends = run.time + q.dur, next = run.time }
	Lib.fx(run, "Zone", { s = q.s, id = id, x = Lib.r1(q.x), z = Lib.r1(q.z), r = Lib.r1(q.r), dur = Lib.r2(q.dur) })
end

local function stepQueue(run)
	local q = run.weapons.queue
	for i = #q, 1, -1 do
		local rec = q[i]
		if rec.at <= run.time then
			swapRemove(q, i)
			Lib.load(rec.member)
			resolve[rec.kind](run, rec)
		end
	end
end

local function stepZones(run)
	local Sim, zones, buf = Lib.ctx.EnemySim, run.weapons.zones, Lib.A
	for i = #zones, 1, -1 do
		local f = zones[i]
		if f.next >= f.ends - 0.01 then
			if run.time >= f.ends then swapRemove(zones, i) end -- the client times the visual out by dur
		elseif run.time >= f.next then
			f.next += ZONE_TICK
			Lib.load(f.member)
			local n = Sim.queryCircle(run, f.x, f.z, f.r, buf)
			for k = 1, n do
				local s = buf[k]
				Sim.slow(run, s, f.slow, ZONE_TICK + 0.15)
				Lib.hit(run, f.member, s, f.damage * ZONE_TICK)
			end
		end
	end
end

local function stepMines(run)
	local Sim, mines = Lib.ctx.EnemySim, run.weapons.mines
	local odd = run.tick % 2
	for i = #mines, 1, -1 do
		local f = mines[i]
		if f.id % 2 == odd and run.time >= f.armed and Sim.nearest(run, f.x, f.z, MINE_TOUCH) then
			table.remove(mines, i) -- keeps the list oldest-first
			Lib.load(f.member)
			Lib.fx(run, "MineEnd", { id = f.id, r = Lib.r1(f.r) })
			local buf = Lib.C
			local n = Sim.queryCircle(run, f.x, f.z, f.r, buf)
			local ex, ez = run.enemies.x, run.enemies.z
			for k = 1, n do
				local s = buf[k]
				local dx, dz = ex[s] - f.x, ez[s] - f.z
				local d = math.sqrt(dx * dx + dz * dz)
				if d < 0.01 then dx, dz, d = 0, 1, 1 end
				Lib.hit(run, f.member, s, f.damage, dx / d, dz / d, f.kb)
			end
		end
	end
end

-- Places a mine; above `cap` the owner's oldest one is taken away.
function Fields.addMine(run, member, x, z, r, damage, kb, cap, style)
	local mines = run.weapons.mines
	local own, oldest = 0, nil
	for i, f in mines do
		if f.member == member then
			own += 1
			oldest = oldest or i
		end
	end
	if own >= cap and oldest then
		Lib.fx(run, "MineEnd", { id = mines[oldest].id })
		table.remove(mines, oldest)
	end
	local id = Lib.nextId(run)
	mines[#mines + 1] = { id = id, member = member, x = x, z = z, r = r, damage = damage, kb = kb, armed = run.time + MINE_ARM }
	Lib.fx(run, "Mine", { s = style, id = id, x = Lib.r1(x), z = Lib.r1(z) })
end

-- Boomerang: straight out for half of dur, then back to wherever the owner is now.
function Fields.addRang(run, member, dirX, dirZ, range, dur, width, damage, back, style)
	local x, z = member.x, member.z
	local x2, z2 = x + dirX * range, z + dirZ * range
	local rangs = run.weapons.rangs
	rangs[#rangs + 1] = { member = member, x = x, z = z, x0 = x, z0 = z, x2 = x2, z2 = z2, t = 0, dur = dur,
		width = width, damage = damage, back = back, seen = {}, stamp = Lib.stamp(run), returning = false }
	Lib.fx(run, "Rang", { s = style, p = member.idx, x = Lib.r1(x), z = Lib.r1(z), x2 = Lib.r1(x2), z2 = Lib.r1(z2), dur = Lib.r2(dur) })
end

local function rangHits(run, f, nx, nz)
	local Sim, buf = Lib.ctx.EnemySim, Lib.A
	local dx, dz = nx - f.x, nz - f.z
	local d = math.sqrt(dx * dx + dz * dz)
	if d > 0.01 then
		dx, dz = dx / d, dz / d
		local n = Sim.queryLine(run, f.x, f.z, nx, nz, f.width, buf)
		local seen, stamp = f.seen, f.stamp
		local dmg = f.returning and f.damage * f.back or f.damage
		for k = 1, n do
			local s = buf[k]
			if seen[s] ~= stamp then
				seen[s] = stamp
				Lib.hit(run, f.member, s, dmg, dx, dz, 1)
			end
		end
	end
	f.x, f.z = nx, nz
end

local function stepRangs(run, dt)
	local rangs = run.weapons.rangs
	for i = #rangs, 1, -1 do
		local f = rangs[i]
		Lib.load(f.member)
		f.t += dt
		local half = f.dur / 2
		if not f.returning then
			local a = math.min(f.t / half, 1)
			rangHits(run, f, f.x0 + (f.x2 - f.x0) * a, f.z0 + (f.z2 - f.z0) * a)
			if a >= 1 then
				f.returning = true
				f.stamp = Lib.stamp(run) -- every enemy can be hit once more on the way back
			end
		else
			local a = math.min((f.t - half) / half, 1)
			rangHits(run, f, f.x2 + (f.member.x - f.x2) * a, f.z2 + (f.member.z - f.z2) * a)
			if a >= 1 then swapRemove(rangs, i) end
		end
	end
end

function Fields.step(run, dt)
	stepQueue(run)
	stepZones(run)
	stepMines(run)
	stepRangs(run, dt)
end

-- The owner left the run: drop everything of theirs.
function Fields.dropMember(run, member)
	local W = run.weapons
	for _, name in { "queue", "zones", "mines", "rangs" } do
		local list = W[name]
		for i = #list, 1, -1 do
			local f = list[i]
			if f.member == member then
				if name == "zones" then Lib.fx(run, "ZoneEnd", { id = f.id }) end
				if name == "mines" then Lib.fx(run, "MineEnd", { id = f.id }) end
				table.remove(list, i)
			end
		end
	end
end

return Fields
