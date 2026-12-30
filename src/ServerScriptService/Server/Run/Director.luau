--!nonstrict
-- Director (owner: director): what spawns, when, where and how tough. Behaviour lives in EnemyAI.
-- All state is in run.director. EnemySim is the only thing that creates or removes enemies.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Curves = require(Shared.Curves)
local Enemies = require(Shared.Defs.Enemies)
local Timeline = require(Shared.Defs.Timeline)
local Tiers = require(Shared.Defs.Tiers)

local Director = {}

local ctx
local byId, byType = Enemies.byId, Enemies.byType
local TAU = math.pi * 2
local GOLDEN = 2.399963
local LO, HI = Config.ARENA_MARGIN + 2, Config.ARENA_SIZE - Config.ARENA_MARGIN - 2
local RING = Timeline.RING
local FINAL = #Timeline.BOSSES
local SCAN = math.ceil(Config.ENEMY_SLOTS / 20) -- slots checked per tick for stragglers (full pass each second)

-- Bands prepared once: single spawns and clumps are drawn from separate budgets, so shares stay exact.
local bands = {}
local function prepareMix(mix)
	local out = { defs = {}, cum = {}, total = 0, clump = nil, clumpShare = 0 }
	local all = 0
	for _, e in mix do all += e[2] end
	for _, e in mix do
		if Timeline.CLUMP[e[1]] then
			out.clump = byId[e[1]]
			out.clumpShare = e[2] / all
		else
			out.total += e[2]
			table.insert(out.defs, byId[e[1]])
			table.insert(out.cum, out.total)
		end
	end
	return out
end
for i, b in Timeline.BANDS do
	bands[i] = prepareMix(b.mix)
	bands[i].from = b.from
end

local function pickMix(rng, mix)
	local roll = rng:NextNumber() * mix.total
	for i, c in mix.cum do
		if roll < c then return mix.defs[i] end
	end
	return mix.defs[#mix.defs]
end

-- Swarm events pick single bodies, clump types included.
local function pickRaw(rng, mix)
	local total = 0
	for _, e in mix do total += e[2] end
	local roll = rng:NextNumber() * total
	for _, e in mix do
		roll -= e[2]
		if roll < 0 then return byId[e[1]] end
	end
	return byId[mix[1][1]]
end

local function bandAt(t)
	local cur = bands[1]
	for _, b in bands do
		if t >= b.from then cur = b else break end
	end
	return cur
end

local function targetable(m)
	return m.alive and not m.downed and not m.left
end

local function partySize(run)
	local n = 0
	for _, m in run.memberList do
		if not m.left then n += 1 end
	end
	return math.clamp(n, 1, Config.MAX_PARTY)
end

local function bossScale(n) return 1 + Config.COOP.BOSS_HP_PER_EXTRA * (n - 1) end

local function announce(run, txt, kind, dur)
	ctx.Replication.fx(run, "Announce", { txt = txt, kind = kind, dur = dur or 3 })
end

local function minDist2(run, x, z)
	local best = math.huge
	for _, m in run.memberList do
		if targetable(m) then
			local dx, dz = m.x - x, m.z - z
			local d2 = dx * dx + dz * dz
			if d2 < best then best = d2 end
		end
	end
	return best
end

-- Members standing together count as one group, so a tight party does not get every share at one spot.
local function pickMember(run)
	local total, chosen = 0, nil
	for _, m in run.memberList do
		if targetable(m) then
			local near = 0
			for _, o in run.memberList do
				if targetable(o) then
					local dx, dz = o.x - m.x, o.z - m.z
					if dx * dx + dz * dz < 1764 then near += 1 end -- within 42 studs
				end
			end
			local w = 1 / math.max(1, near)
			total += w
			if run.rng:NextNumber() * total < w then chosen = m end
		end
	end
	return chosen
end

local function okSpot(run, m, x, z)
	if x < LO or x > HI or z < LO or z > HI then return false end
	if minDist2(run, x, z) < RING.safe * RING.safe then return false end
	local hf = run.hf
	if hf and hf.sample and math.abs(hf:sample(x, z) - hf:sample(m.x, m.z)) > RING.maxHeightDiff then return false end
	return true
end

-- A point on the ring around m. `angle` fixes the direction (swarm encirclement); nil = off-screen bias.
local function ringPos(run, m, angle)
	local rng = run.rng
	local moving = m.speed > 8
	local facing = moving and math.atan2(m.vx, m.vz) or m.yaw
	for try = 1, 8 do
		local a, dist = angle, nil
		if angle then
			a += (try - 1) * 0.7
			dist = rng:NextNumber(RING.circleNear, RING.circleFar)
		elseif rng:NextNumber() < RING.frontChance then
			a = facing + rng:NextNumber(-1.1, 1.1)
			dist = rng:NextNumber(RING.frontNear, RING.far)
		else
			-- a fast mover would outrun anything placed behind, so flank instead
			local off = m.speed > RING.fastFrom and rng:NextNumber(1.0, 2.0) or rng:NextNumber(1.2, math.pi)
			a = facing + (rng:NextNumber() < 0.5 and off or -off)
			dist = rng:NextNumber(RING.near, RING.far)
		end
		local x, z = m.x + math.sin(a) * dist, m.z + math.cos(a) * dist
		if okSpot(run, m, x, z) then return x, z end
	end
	-- cornered player: go towards the middle of the arena, which is always inside
	local half = Config.ARENA_SIZE / 2
	local a = math.atan2(half - m.x, half - m.z) + rng:NextNumber(-0.7, 0.7)
	return math.clamp(m.x + math.sin(a) * RING.fallback, LO, HI), math.clamp(m.z + math.cos(a) * RING.fallback, LO, HI)
end

local opts = {} -- reused; EnemySim only reads it during the call
local function spawnAt(run, d, def, x, z, hpMul, hp)
	opts.hpMul = hpMul or 1
	opts.hp = hp
	opts.elite = def.elite or nil
	opts.force = def.boss or def.elite or nil -- never refused by the cap (regular spawns leave room for them)
	local slot = ctx.EnemySim.spawn(run, def.typeId, math.clamp(x, LO, HI), math.clamp(z, LO, HI), opts)
	if not slot then return nil end
	d.compact[slot] = (hpMul and hpMul > 1) and hpMul or nil
	if ctx.EnemyAI and ctx.EnemyAI.register then ctx.EnemyAI.register(run, slot, def.typeId) end
	return slot
end

local function addDebt(d, n)
	d.debt = math.min(Timeline.COMPACT.debtMax, d.debt + n)
end

-- How many owed bodies the next spawn absorbs.
local function takeDebt(d)
	local k = math.min(Timeline.COMPACT.max - 1, math.floor(d.debt))
	d.debt -= k
	return 1 + k
end

-- 1 + the tier's share at this moment + what the run itself added (addDifficulty).
local function hardness(run, d): number
	return 1 + d.difficulty + Tiers.addAt(d.tier, run.time / Config.RUN.LENGTH)
end

local function multipliers(run, d)
	local t = run.time
	local hard = hardness(run, d)
	local early, share = d.tier.early, Tiers.earlyShare(d.tier, t)
	local ot = d.overtimeAt and Curves.overtimeMul(t - d.overtimeAt, Config.RUN.OVERTIME_GROWTH) or 1
	d.otMul = ot
	run.enemyHpMul = Timeline.hpMul(t) * (1 + Config.COOP.HP_PER_EXTRA * (d.party - 1)) * hard * ot
	run.enemyDmgMul = Timeline.dmgMul(t) * hard * ot * (early and 1 + early.dmg * share or 1)
	run.enemyStrikeMul = Timeline.strikeMul(t) * hard * ot -- shots, blasts and boss attacks (EnemyAI)
	run.enemySpeedMul = Timeline.speedMul(t) * Config.ENEMY_PACE
	run.spawnMul = hard * (early and 1 + early.crowd * share or 1)
end

-- One clump of the band's swarm type around (x, z).
local function spawnClump(run, d, def, x, z, n)
	local radius = Timeline.CLUMP[def.id].radius
	local made = 0
	for i = 1, n do
		local a, r = i * GOLDEN, radius * math.sqrt(i / n)
		if not spawnAt(run, d, def, x + math.sin(a) * r, z + math.cos(a) * r) then break end
		made += 1
	end
	return made
end

-- How many bodies the field should hold right now, all members together.
local function fieldTarget(run, d)
	local cap = Config.ENEMY_CAP[d.party]
	local want = d.overtimeAt and cap or Timeline.aliveTarget(run.time) * run.spawnMul * cap / Config.ENEMY_CAP[1]
	return math.min(want, cap - Timeline.CAP_RESERVE)
end

-- Every few seconds: measure what is missing and send it in as one readable formation.
local function planWave(run, d, missing)
	local w = Timeline.WAVE
	d.nextWave = run.time + w.every
	if missing < w.min then return end
	local party = Config.ENEMY_CAP[d.party] / Config.ENEMY_CAP[1]
	local top = math.min(w.maxTop, w.max + w.maxPerMin * run.time / 60) * party
	local n = math.floor(math.min(missing, top))
	local kinds = w.kinds
	d.waveKind = (d.waveKind + run.rng:NextInteger(0, #kinds - 2)) % #kinds + 1 -- never the same one twice
	d.wave = { kind = kinds[d.waveKind], left = n, rate = n / w.over, acc = 0, angle = run.rng:NextNumber() * TAU, i = 0 }
end

local function waveSpawns(run, d, dt, room)
	local w = d.wave
	if not w then return room end
	local band, spread = bandAt(run.time), Timeline.WAVE.spread
	w.acc += w.rate * dt
	while w.acc >= 1 and w.left > 0 do
		w.acc -= 1
		local m = room > 0 and pickMember(run)
		if not m then w.left = 0 break end
		w.i += 1
		local a
		if w.kind == "ring" then
			w.angle += GOLDEN
			a = w.angle
		else
			a = w.angle + run.rng:NextNumber(-spread, spread)
			if w.kind == "pincer" and w.i % 2 == 0 then a += math.pi end
		end
		local x, z = ringPos(run, m, a)
		local made
		if band.clump and run.rng:NextNumber() < band.clumpShare / 8 then
			local c = Timeline.CLUMP[band.clump.id]
			made = spawnClump(run, d, band.clump, x, z, math.min(run.rng:NextInteger(c.min, c.max), room))
		else
			made = spawnAt(run, d, pickMix(run.rng, band), x, z, takeDebt(d)) and 1 or 0
		end
		if made == 0 then w.left = 0 break end
		room -= made
		w.left -= made
	end
	if w.left <= 0 then d.wave = nil end
	return room
end

local function regularSpawns(run, d, dt, room)
	if run.time < d.restUntil then return room end
	if not d.wave then
		local w, now = Timeline.WAVE, run.time
		local want, have = fieldTarget(run, d), ctx.EnemySim.count(run)
		-- nextWave - every = when the last wave was sent
		local rush = now >= w.rushFrom and have < want * w.rushBelow and now >= d.nextWave - w.every + w.rushEvery
		if rush or now >= d.nextWave then planWave(run, d, want - have) end
	end
	room = waveSpawns(run, d, dt, room)
	if ctx.EnemySim.count(run) >= fieldTarget(run, d) then return room end -- full: no trickle

	local band = bandAt(run.time)
	local perMin = Timeline.spawnPerMinute(run.time) * (1 + Config.COOP.SPAWN_PER_EXTRA * (d.party - 1)) * run.spawnMul
	local add = perMin * dt / 60
	d.acc += add * (1 - band.clumpShare)
	d.clumpAcc += add * band.clumpShare

	while d.acc >= 1 do
		d.acc -= 1
		if room <= 0 then
			addDebt(d, 1)
		else
			local m = pickMember(run)
			if not m then return room end
			local x, z = ringPos(run, m)
			local mul = takeDebt(d)
			if spawnAt(run, d, pickMix(run.rng, band), x, z, mul) then
				room -= 1
			else
				addDebt(d, mul)
				room = 0
			end
		end
	end

	if band.clump and d.clumpAcc >= d.clumpNeed then
		local c = Timeline.CLUMP[band.clump.id]
		local n = d.clumpNeed
		d.clumpAcc -= n
		d.clumpNeed = run.rng:NextInteger(c.min, c.max)
		local m = pickMember(run)
		if m then
			local x, z = ringPos(run, m)
			local made = spawnClump(run, d, band.clump, x, z, math.min(n, room))
			room -= made
			addDebt(d, n - made)
		end
	end
	return room
end

local function startSwarm(run, d, cfg)
	table.insert(d.swarms, {
		cfg = cfg, left = math.round(cfg.count * (1 + Config.COOP.SPAWN_PER_EXTRA * (d.party - 1))),
		acc = 0, angle = run.rng:NextNumber() * TAU,
		rate = cfg.count * (1 + Config.COOP.SPAWN_PER_EXTRA * (d.party - 1)) / cfg.dur,
	})
	announce(run, cfg.txt, "swarm", 3)
end

local function swarmSpawns(run, d, dt, room)
	for i = #d.swarms, 1, -1 do
		local s = d.swarms[i]
		s.acc += s.rate * dt
		while s.acc >= 1 and s.left > 0 do
			s.acc -= 1
			s.left -= 1
			s.angle += GOLDEN
			local m = room > 0 and pickMember(run)
			local ok = false
			if m then
				local x, z = ringPos(run, m, s.angle)
				ok = spawnAt(run, d, pickRaw(run.rng, s.cfg.mix), x, z) ~= nil
			end
			if ok then room -= 1 else addDebt(d, 1) end
		end
		if s.left <= 0 then table.remove(d.swarms, i) end
	end
end

local function spawnElite(run, d, x, z)
	local def = byId[Timeline.ELITE_ID]
	if not x then
		local m = pickMember(run)
		if not m then return nil end
		x, z = ringPos(run, m)
	end
	return spawnAt(run, d, def, x, z)
end

-- index into Timeline.BOSSES. `rematch` = returning boss in overtime. Returns false to retry next tick.
local function spawnBoss(run, d, index, early, rematch, hp)
	local cfg = Timeline.BOSSES[index]
	local def = byId[cfg.id]
	local m = pickMember(run)
	if not m then return false end
	local x, z = ringPos(run, m)
	local maxHp = math.floor(def.hp * bossScale(d.party) * hardness(run, d) * (rematch and d.otMul or 1))
	local slot = spawnAt(run, d, def, x, z, 1, hp or maxHp)
	if not slot then return false end
	table.insert(d.bosses, {
		slot = slot, def = def, index = index, maxHp = maxHp, lastHp = hp or maxHp,
		party = d.party, early = early, rematch = rematch,
	})
	if index == FINAL and not rematch and not d.finalAt then d.finalAt = run.time end
	if not hp then -- a fresh arrival brings company
		local band = bandAt(run.time)
		local n = math.floor(Timeline.BOSS_ESCORT * Config.ENEMY_CAP[d.party] / Config.ENEMY_CAP[1])
		n = math.min(n, Config.ENEMY_CAP[d.party] - ctx.EnemySim.count(run))
		for i = 1, n do
			local a, r = i * TAU / n, def.radius + 7 + (i % 2) * 5
			spawnAt(run, d, pickMix(run.rng, band), x + math.sin(a) * r, z + math.cos(a) * r)
		end
	end
	d.attrDirty = true
	return true
end

local function updateBosses(run, d)
	local E = run.enemies
	if not (E and E.alive) then return end
	for i = #d.bosses, 1, -1 do
		local b = d.bosses[i]
		if E.alive[b.slot] and E.typeId[b.slot] == b.def.typeId then
			b.lastHp = E.hp[b.slot]
		else
			-- vanished without a kill: put it back, or the run could never be cleared
			table.remove(d.bosses, i)
			spawnBoss(run, d, b.index, b.early, b.rematch, math.max(1, b.lastHp))
		end
	end
end

local function writeAttributes(run, d)
	if run.ended then return end
	local b = d.bosses[#d.bosses] -- newest boss owns the bar
	local phase = b and "Boss" or (d.overtimeAt and "Overtime") or "Normal"
	local f = run.folder
	if d.phase ~= phase then
		d.phase = phase
		f:SetAttribute("Phase", phase)
	end
	if d.shownBoss ~= b then
		d.shownBoss = b
		f:SetAttribute("BossName", b and b.def.name or "")
		f:SetAttribute("BossMaxHP", b and b.maxHp or 0)
	end
	f:SetAttribute("BossHP", b and math.max(0, math.ceil(b.lastHp)) or 0)
end

local function startOvertime(run, d)
	if d.overtimeAt then return end
	d.overtimeAt = run.time
	local o = Timeline.OVERTIME
	d.otElite = run.time + o.eliteEvery
	d.otSwarm = run.time + o.swarmEvery
	d.otBoss = run.time + o.bossEvery
	d.otBossIndex = 1
	announce(run, "잔업 시작! 고물들이 점점 세진다!", "warn", 4)
end

local function schedule(run, d)
	local t = run.time
	local at = Timeline.ELITES[d.nextElite]
	if at and t >= at and spawnElite(run, d) then
		d.nextElite += 1
		announce(run, "번쩍대장 출현! 잡으면 상자다!", "elite", 3)
	end

	local sw = Timeline.SWARMS[d.nextSwarm]
	if sw and t >= sw.at then
		d.nextSwarm += 1
		startSwarm(run, d, sw)
	end

	local boss = Timeline.BOSSES[d.nextBoss]
	if boss then
		if t >= boss.at - Timeline.BOSS_WARN and d.warned < d.nextBoss then
			d.warned = d.nextBoss
			announce(run, ("%d초 뒤 %s 등장!"):format(Timeline.BOSS_WARN, byId[boss.id].name), "warn", 3)
		end
		if t >= boss.at and spawnBoss(run, d, d.nextBoss) then
			d.nextBoss += 1
			announce(run, boss.txt, "boss", 4)
		end
	end

	if not d.overtimeAt then
		if d.finalAt and t >= d.finalAt + Timeline.OVERTIME.afterFinalSpawn then startOvertime(run, d) end
		return
	end
	local o = Timeline.OVERTIME
	if t >= d.otElite and spawnElite(run, d) then
		d.otElite += o.eliteEvery
		announce(run, "번쩍대장 출현! 잡으면 상자다!", "elite", 3)
	end
	if t >= d.otSwarm then
		d.otSwarm += o.swarmEvery
		startSwarm(run, d, o.swarm)
	end
	if t >= d.otBoss and #d.bosses == 0 and spawnBoss(run, d, d.otBossIndex, false, true) then
		announce(run, ("%s 재출근!"):format(byId[Timeline.BOSSES[d.otBossIndex].id].name), "boss", 4)
		d.otBoss = t + o.bossEvery
		d.otBossIndex = d.otBossIndex % FINAL + 1
	end
end

-- Regular enemies left far behind would sit in the cap forever; bring them back around a player.
local function relocateStragglers(run, d)
	local E = run.enemies
	if not (E and E.alive) then return end
	local limit = Timeline.RELOCATE_DIST * Timeline.RELOCATE_DIST
	local moved = 0
	for _ = 1, SCAN do
		local slot = d.scan % Config.ENEMY_SLOTS + 1
		d.scan = slot
		if E.alive[slot] and not (E.puppet and E.puppet[slot]) then
			local def = byType[E.typeId[slot]]
			if def and not def.boss and not def.elite and minDist2(run, E.x[slot], E.z[slot]) > limit then
				local m = pickMember(run)
				if not m then return end
				local hp, mul = E.hp[slot], d.compact[slot]
				local x, z = ringPos(run, m)
				ctx.EnemySim.remove(run, slot, 1)
				d.compact[slot] = nil
				spawnAt(run, d, def, x, z, mul, hp)
				moved += 1
				if moved >= 4 then return end
			end
		end
	end
end

function Director.init(c)
	ctx = c
end

function Director.onRunStart(run)
	local d = {
		acc = Timeline.SPAWN.opening, clumpAcc = 0, clumpNeed = 17, debt = 0,
		difficulty = 0, tier = Tiers.get(run.tier), otMul = 1, party = partySize(run),
		nextElite = 1, nextSwarm = 1, nextBoss = 1, warned = 0,
		nextWave = run.time + Timeline.WAVE.first, wave = nil, waveKind = 1, restUntil = 0,
		bosses = {}, swarms = {}, compact = {}, -- compact[slot] = hp multiplier of a merged spawn
		scan = 0, tick = 0, attrDirty = true,
	}
	run.director = d
	multipliers(run, d)
end

function Director.step(run, dt)
	local d = run.director
	if not d then return end
	d.tick += 1
	if d.tick % 5 == 1 then multipliers(run, d) end
	updateBosses(run, d)
	schedule(run, d)
	local cap = Config.ENEMY_CAP[d.party] - Timeline.CAP_RESERVE
	local room = cap - ctx.EnemySim.count(run)
	room = regularSpawns(run, d, dt, room)
	if #d.swarms > 0 then swarmSpawns(run, d, dt, room) end
	relocateStragglers(run, d)
	if d.attrDirty or d.tick % 5 == 0 then
		d.attrDirty = false
		writeAttributes(run, d)
	end
end

function Director.onEnemyKilled(run, slot, def, x, z, _member)
	local d = run.director
	if not d then return end
	local mul = d.compact[slot]
	if mul then
		d.compact[slot] = nil
		-- Pickups pays the first body's xp; pay the ones merged into it here
		if ctx.Pickups and ctx.Pickups.drop then ctx.Pickups.drop(run, "xp", x, z, (def.xp or 1) * (mul - 1)) end
	end
	if not def.boss then return end
	for i, b in d.bosses do
		if b.slot == slot then
			table.remove(d.bosses, i)
			run.bossesKilled += 1
			d.wave = nil
			d.restUntil = run.time + Timeline.BREATHER -- a moment to collect and breathe
			d.nextWave = d.restUntil + Timeline.WAVE.every - Timeline.WAVE.rushEvery -- counted like a wave just sent
			if b.early and ctx.Pickups and ctx.Pickups.drop then ctx.Pickups.drop(run, "crate", x, z, 1) end
			if b.index == FINAL and not b.rematch then
				run.cleared = true
				run.folder:SetAttribute("Cleared", true)
				announce(run, ("%s 고철 처리 완료! 퇴근하거나, 잔업하거나!"):format(def.name), "info", 5)
				startOvertime(run, d)
			else
				announce(run, ("%s 처치!"):format(def.name), "info", 3)
			end
			writeAttributes(run, d)
			break
		end
	end
end

function Director.onMemberLeave(run, _member)
	local d = run.director
	if not d then return end
	d.party = partySize(run)
	-- boss hp was sized for a bigger party: same hp ratio, but it takes proportionally more damage
	if ctx.EnemyAI and ctx.EnemyAI.setBossDamageScale then
		for _, b in d.bosses do
			ctx.EnemyAI.setBossDamageScale(run, b.slot, bossScale(b.party) / bossScale(d.party))
		end
	end
end

function Director.onRunEnd(run)
	run.director = nil
end

-- Rings the shipping bell: the next boss comes now if it is due within a minute. Nothing else moves.
function Director.callBossEarly(run)
	local d = run.director
	if not d or run.ended then return false end
	local boss = Timeline.BOSSES[d.nextBoss]
	if not boss or boss.at - run.time > Timeline.BOSS_EARLY_MAX then return false end
	if not spawnBoss(run, d, d.nextBoss, true) then return false end
	d.warned = d.nextBoss
	d.nextBoss += 1
	announce(run, boss.txt, "boss", 4)
	return true
end

-- Brawl siren: an elite with escorts around (x, z). Returns the elite's slot.
function Director.spawnEliteEvent(run, x, z)
	local d = run.director
	if not d or run.ended then return nil end
	local a0 = run.rng:NextNumber() * TAU
	local slot = spawnElite(run, d, x + math.sin(a0) * 14, z + math.cos(a0) * 14)
	local band = bandAt(run.time)
	local n = Timeline.ELITE_ESCORT + 2 * (d.party - 1)
	for i = 1, n do
		local a = a0 + i * TAU / n
		if not spawnAt(run, d, pickMix(run.rng, band), x + math.sin(a) * 18, z + math.cos(a) * 18) then addDebt(d, 1) end
	end
	announce(run, "시비 걸렸다! 번쩍대장과 졸개들이 온다!", "elite", 3)
	return slot
end

function Director.addDifficulty(run, pct)
	local d = run.director
	if not d or type(pct) ~= "number" then return end
	d.difficulty = math.max(0, d.difficulty + pct)
	multipliers(run, d)
end

return Director
