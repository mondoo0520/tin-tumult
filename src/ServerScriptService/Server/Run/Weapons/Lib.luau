--!nonstrict
-- Shared helpers of the weapon engine (OWNER: WEAPONS): stats, hits, target picking, FX rounding.
-- Scratch tables are module-level and reused. Nothing here yields.
local Lib = {}

Lib.ctx = nil
-- stats of the member currently being processed; refreshed by Lib.load
local S = { dmg = 1, cd = 1, area = 1, dur = 1, summon = 1, bots = 0, proj = 0, crit = 0.05, critMul = 1.5, kb = 1 }
Lib.S = S
-- query buffers: A for a pattern's own query, B for picking, C for explosions
Lib.A, Lib.B, Lib.C = {}, {}, {}

local function num(v, d)
	return (type(v) == "number" and v == v) and v or d
end

function Lib.load(member)
	local s = member.stats or S
	if s == S then s = member end -- no stats table: every field below falls back to neutral
	S.dmg = num(s.damageMul, 1) * num(member.dynDamageMul, 1)
	S.cd = math.clamp(num(s.cooldownMul, 1), 0.1, 10)
	S.area = num(s.areaMul, 1)
	S.dur = num(s.durationMul, 1)
	S.summon = num(s.summonDurMul, 1)
	S.proj = math.clamp(math.floor(num(s.projBonus, 0)), 0, 4)
	S.bots = math.clamp(math.floor(num(s.summonBonus, 0)), 0, 2)
	S.crit = num(s.critChance, 0.05)
	S.critMul = num(s.critMul, 1.5)
	S.kb = num(s.knockbackMul, 1)
end

function Lib.targetable(m)
	return m.alive and not m.downed and not m.left
end

function Lib.r1(v) return math.round(v * 10) / 10 end
function Lib.r2(v) return math.round(v * 100) / 100 end

function Lib.fx(run, name, payload)
	local rep = Lib.ctx and Lib.ctx.Replication
	if rep and rep.fx then rep.fx(run, name, payload) end
end

function Lib.isAlive(run, slot)
	local a = run.enemies.alive[slot]
	return a and a ~= 0
end

-- One hit with the loaded stats: rolls the crit, credits the member. (kx, kz) is a unit direction.
local opts = { crit = false, kbX = 0, kbZ = 0, kbDist = 0 }
function Lib.hit(run, member, slot, base, kx, kz, kd)
	if not Lib.isAlive(run, slot) then return false end -- may have died from an earlier hit of the same query
	local crit = run.rng:NextNumber() < S.crit
	opts.crit = crit
	opts.kbX, opts.kbZ, opts.kbDist = kx or 0, kz or 0, (kd or 0) * S.kb
	return Lib.ctx.EnemySim.damage(run, slot, base * S.dmg * (crit and S.critMul or 1), member, opts)
end

-- Fills `out` with up to k distinct enemies nearest to (x, z), nearest first. Returns how many.
function Lib.pickNearest(run, x, z, r, k, out)
	local Sim = Lib.ctx.EnemySim
	local first = Sim.nearest(run, x, z, r)
	if not first then return 0 end
	out[1] = first
	if k <= 1 then return 1 end
	local buf = Lib.B
	local n = Sim.queryCircle(run, x, z, r, buf)
	local ex, ez = run.enemies.x, run.enemies.z
	local got = 0
	for i = 1, math.min(k, n) do
		local bi, bd = i, math.huge
		for j = i, n do
			local s = buf[j]
			local dx, dz = ex[s] - x, ez[s] - z
			local d = dx * dx + dz * dz
			if d < bd then bi, bd = j, d end
		end
		buf[i], buf[bi] = buf[bi], buf[i]
		out[i] = buf[i]
		got = i
	end
	return math.max(got, 1)
end

-- Nearest living boss within r, or nil. Weapons give it a share of their shots so a crowd cannot shield it forever.
function Lib.boss(run, x, z, r)
	local d = run.director
	if not d or #d.bosses == 0 then return nil end
	local e, best, bd = run.enemies, nil, math.huge
	for _, b in d.bosses do
		local s = b.slot
		if Lib.isAlive(run, s) and e.typeId[s] == b.def.typeId then
			local dx, dz = e.x[s] - x, e.z[s] - z
			local q = dx * dx + dz * dz
			local reach = r + (e.radius[s] or 0)
			if q < bd and q <= reach * reach then best, bd = s, q end
		end
	end
	return best
end

-- Position of a random enemy near (x, z); used by the 2nd, 3rd... thrown object.
function Lib.randomSpot(run, x, z, r)
	local n = Lib.ctx.EnemySim.queryCircle(run, x, z, r, Lib.B)
	if n == 0 then return nil end
	local s = Lib.B[run.rng:NextInteger(1, n)]
	return run.enemies.x[s], run.enemies.z[s]
end

-- Boom FX plus radial damage and knockback.
function Lib.explode(run, member, x, z, r, base, kb, style)
	Lib.fx(run, "Boom", { s = style, x = Lib.r1(x), z = Lib.r1(z), r = Lib.r1(r) })
	local buf = Lib.C
	local n = Lib.ctx.EnemySim.queryCircle(run, x, z, r, buf)
	local ex, ez = run.enemies.x, run.enemies.z
	for i = 1, n do
		local s = buf[i]
		local dx, dz = ex[s] - x, ez[s] - z
		local d = math.sqrt(dx * dx + dz * dz)
		if d < 0.01 then dx, dz, d = 0, 1, 1 end
		Lib.hit(run, member, s, base, dx / d, dz / d, kb)
	end
end

-- Delayed work: kind "nail" | "bomb" | "zone" | "frag" is resolved by Fields.step at time `at`.
function Lib.queue(run, rec)
	local q = run.weapons.queue
	q[#q + 1] = rec
end

function Lib.nextId(run)
	local W = run.weapons
	W.nextId += 1
	return W.nextId
end

function Lib.stamp(run)
	local W = run.weapons
	W.stamp += 1
	return W.stamp
end

return Lib
