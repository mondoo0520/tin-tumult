--!nonstrict
-- Studio-only test hooks (owner: lead). Does nothing outside Studio.
-- Creates ServerStorage.TT_Debug (BindableFunction): Invoke(op, a, b) -> string
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local DebugHooks = {}
local ctx

local function firstRun()
	local best
	for _, run in ctx.RunHost.getRuns() do
		if not run.ended and (not best or run.id > best.id) then best = run end
	end
	return best
end

local function firstMember(run)
	for _, m in run.memberList do
		if not m.left then return m end
	end
	return nil
end

local function describe(run)
	local parts = {
		("run %d tier=%d %s %s t=%.1f tick=%d paused=%s kills=%d cleared=%s bosses=%d enemies=%s hpMul=%.2f dmgMul=%.2f"):format(
			run.id, run.tier, run.mode, run.state, run.time, run.tick, tostring(run.paused), run.kills, tostring(run.cleared),
			run.bossesKilled, tostring(ctx.EnemySim and ctx.EnemySim.count(run)), run.enemyHpMul, run.enemyDmgMul),
	}
	for _, m in run.memberList do
		local w = {}
		for _, s in m.weapons do table.insert(w, s.id .. ":" .. s.level) end
		local mo = {}
		for _, s in m.modules do table.insert(mo, s.id .. ":" .. s.level) end
		table.insert(parts, ("  #%d %s hp=%.0f/%.0f lvl=%d xp=%.0f/%.0f bolts=%d kills=%d dmg=%.0f downed=%s left=%s pos=(%.0f,%.0f,%.0f) w=[%s] m=[%s]"):format(
			m.idx, m.player.Name, m.hp, m.maxHp, m.level, m.xp, m.xpNeed, m.bolts, m.kills, m.damage,
			tostring(m.downed), tostring(m.left), m.x, m.y, m.z, table.concat(w, ","), table.concat(mo, ",")))
	end
	return table.concat(parts, "\n")
end

local ops = {}

function ops.info()
	local out = {}
	for _, run in ctx.RunHost.getRuns() do table.insert(out, describe(run)) end
	if #out == 0 then return "no runs" end
	return table.concat(out, "\n")
end

function ops.start(mode)
	local list = {}
	for _, p in Players:GetPlayers() do
		if not ctx.RunHost.isInRun(p) then table.insert(list, p) end
	end
	if mode == "each" then
		local n = 0
		for _, p in list do
			if ctx.RunHost.startRun({ p }, "Solo") then n += 1 end
		end
		return "started " .. n .. " solo runs"
	end
	local run, err = ctx.RunHost.startRun(list, mode)
	return run and ("started run " .. run.id .. " " .. run.mode) or ("failed: " .. tostring(err))
end

function ops.time(t)
	local run = firstRun()
	if not run then return "no run" end
	run.time = tonumber(t) or run.time
	return "time=" .. run.time
end

function ops.boss()
	local run = firstRun()
	if not run then return "no run" end
	return "callBossEarly -> " .. tostring(ctx.Director.callBossEarly(run))
end

function ops.elite()
	local run = firstRun()
	local m = run and firstMember(run)
	if not m then return "no run" end
	return "spawnEliteEvent -> " .. tostring(ctx.Director.spawnEliteEvent(run, m.x + 25, m.z))
end

function ops.xp(n)
	local run = firstRun()
	if not run then return "no run" end
	ctx.LevelUp.addXp(run, tonumber(n) or 10)
	return "ok"
end

function ops.god(sec)
	local run = firstRun()
	if not run then return "no run" end
	for _, m in run.memberList do ctx.PlayerState.setInvuln(run, m, tonumber(sec) or 600) end
	return "ok"
end

function ops.hurt(n, idx)
	local run = firstRun()
	if not run then return "no run" end
	local m = run.memberList[tonumber(idx) or 1]
	if not m then return "no member" end
	m.iframeUntil = 0
	local dealt = ctx.PlayerState.damage(run, m, tonumber(n) or 10, { kind = "debug" })
	return ("dealt %s hp=%.0f downed=%s"):format(tostring(dealt), m.hp, tostring(m.downed))
end

function ops.weapon(id, idx)
	local run = firstRun()
	local m = run and run.memberList[tonumber(idx) or 1]
	if not m then return "no run" end
	return "grantWeapon -> " .. tostring(ctx.LevelUp.grantWeapon(run, m, id))
end

function ops.module(id, idx)
	local run = firstRun()
	local m = run and run.memberList[tonumber(idx) or 1]
	if not m then return "no run" end
	return "grantModule -> " .. tostring(ctx.LevelUp.grantModule(run, m, id))
end

function ops.offer(kind)
	local run = firstRun()
	local m = run and firstMember(run)
	if not m then return "no run" end
	ctx.LevelUp.offer(run, m, kind or "chest")
	return "ok"
end

function ops.autopick(sec)
	local v = tonumber(sec) or 0.4
	ctx.Config.PLAYER.AUTOPICK_SOLO = v
	ctx.Config.PLAYER.AUTOPICK_COOP = v
	return "autopick timeout=" .. v
end

function ops.speed(x)
	ctx.RunHost.timeScale = math.clamp(tonumber(x) or 1, 1, 32)
	return "timeScale=" .. ctx.RunHost.timeScale
end

-- one line per sample: run time, alive enemies, kills, level, hp, weapons
local trace = {}
function ops.trace(every)
	table.clear(trace)
	local run = firstRun()
	if not run then return "no run" end
	local step = tonumber(every) or 30
	task.spawn(function()
		local nextAt = 0
		local taken, lastHp = 0, nil -- damage taken so far (hp drops seen at 0.1 s steps)
		while not run.ended do
			local who = firstMember(run)
			if who then
				if lastHp and who.hp < lastHp then taken += lastHp - who.hp end
				lastHp = who.hp
			end
			if run.time >= nextAt then
				nextAt += step
				local m = firstMember(run)
				if m then
					local w = {}
					for _, s in m.weapons do table.insert(w, s.id:sub(1, 6) .. s.level) end
					for _, s in m.modules do table.insert(w, s.id:sub(1, 5) .. s.level) end
					table.insert(trace, ("%4d s  alive=%3d  kills=%4d  lvl=%2d  hp=%3.0f/%3.0f  taken=%4.0f  dmg=%6.0f  bosses=%d  %s"):format(
						run.time, ctx.EnemySim.count(run), run.kills, m.level, m.hp, m.maxHp, taken, m.damage, run.bossesKilled, table.concat(w, " ")))
				end
			end
			task.wait(0.1)
		end
		table.insert(trace, ("ended at %.0f s reason=%s taken=%.0f"):format(run.time, tostring(run.endReason), taken))
	end)
	return "tracing every " .. step .. " s"
end

function ops.traceDump()
	return #trace > 0 and table.concat(trace, "\n") or "empty"
end

-- collect everything on the ground every `sec` run seconds: stands in for a player who keeps moving
function ops.vacuum(sec)
	local run = firstRun()
	if not run then return "no run" end
	local every = math.max(1, tonumber(sec) or 5)
	task.spawn(function()
		local nextAt = run.time
		while not run.ended do
			if run.time >= nextAt then
				nextAt = run.time + every
				pcall(ctx.Pickups.vacuumAll, run)
			end
			task.wait(0.1)
		end
	end)
	return "vacuum every " .. every .. " s"
end

-- walk the first member around the arena centre at running speed (per run second, so it
-- stays right at any time scale): stands in for a player who keeps moving. The run gets flagged.
function ops.wander(radius)
	local run = firstRun()
	local m = run and firstMember(run)
	if not m then return "no run" end
	local R = math.clamp(tonumber(radius) or 40, 5, 200)
	local half = ctx.Config.ARENA_SIZE / 2
	task.spawn(function()
		local a, last = 0, run.time
		while not run.ended and not m.left do
			local dt = run.time - last
			last = run.time
			if dt > 0 then
				a += ctx.Config.MOVE.RUN_SPEED * dt / R
				local x, z = half + math.cos(a) * R, half + math.sin(a) * R
				local y = 3
				if run.hf and type(run.hf.sample) == "function" then
					local ok, h = pcall(run.hf.sample, run.hf, x, z)
					if ok and type(h) == "number" then y = h + 3 end
				end
				local char = m.player.Character
				if char then char:PivotTo(CFrame.new(run.origin + Vector3.new(x, y, z))) end
			end
			task.wait()
		end
	end)
	return "wandering r=" .. R
end

-- a stand-in for a real player: every `react` seconds it looks at the enemies in sight and takes
-- the heading with the most room on the way, leaning towards pickups and the middle of the arena.
-- It steps inside the sim tick (RunHost calls member.bot), so it plays the same at any time scale.
-- skill "avg": thinks every 0.35 s, sees 22 studs, 8 headings, sloppy; now and then keeps a slide
-- going, and dashes late when boxed in. "good": 0.12 s, 40 studs, 16 headings, careful, chains slides
-- better. Speeds come from Config.MOVE. It does not dodge shots or ground warnings, and does not jump
-- over anything. The run gets flagged.
local BOTS = {
	avg =  { react = 0.35, sight = 29, dirs = 8,  look = 21, sloppy = 3,   flow = 0.15, dash = 0.35 },
	good = { react = 0.12, sight = 52, dirs = 16, look = 34, sloppy = 0.5, flow = 0.40, dash = 0.90 },
}
-- laps on the circuit road without looking at anything: shows whether plain running is already safe
local LAPS = { run = 1, hop = 1.7 } -- share of the run speed
local FLOW_AFTER, FLOW_ACCEL = 0.8, 32 -- a straight stretch this long becomes a slide, gaining this per second

-- what the bot went through, read by bench: damage taken, lowest health share, first time under half
local function watch(run, m)
	local s = { taken = 0, low = 1, halfAt = nil, last = m.hp }
	m.botStats = s
	return function()
		if m.hp < s.last then s.taken += s.last - m.hp end
		s.last = m.hp
		local share = m.hp / m.maxHp
		if share < s.low then s.low = share end
		if share < 0.5 and not s.halfAt then s.halfAt = run.time end
		if run.time <= 240 then s.taken4, s.low4 = s.taken, s.low end -- the first four minutes on their own
	end
end

local function newLapBot(run, m, skill)
	local half, R = ctx.Config.ARENA_SIZE / 2, ctx.Config.ARENA_SIZE * 0.302 -- the circuit road
	local note, a = watch(run, m), 0
	return function(dt)
		note()
		local v = if m.downed then 0 else ctx.Config.MOVE.RUN_SPEED * LAPS[skill] * ((m.stats and m.stats.moveSpeedMul) or 1)
		a += v * dt / R
		local c, s = math.cos(a), math.sin(a)
		m.x, m.z, m.airborne = half + c * R, half + s * R, false
		m.y = run.hf:sample(m.x, m.z) + 3
		m.vx, m.vz, m.speed = -s * v, c * v, v
		m.yaw = math.atan2(-s, c)
	end
end

local function newBot(run, m, skill)
	if LAPS[skill] then return newLapBot(run, m, skill) end
	local note = watch(run, m)
	local B = BOTS[skill]
	local MV = ctx.Config.MOVE
	local half = ctx.Config.ARENA_SIZE / 2
	local lim, leash = half - 20, ctx.Config.ARENA_SIZE * 0.215
	local buf = {}
	local rng = Random.new(run.id * 7919)
	local x, z = m.x, m.z
	local dirX, dirZ, nextThink = 1, 0, 0
	local speed, straight, dashLeft, dashReady = 0, 0, 0, 0
	return function(dt)
		note()
		if m.downed then
			m.vx, m.vz, m.speed = 0, 0, 0
			return
		end
		local base = MV.RUN_SPEED * ((m.stats and m.stats.moveSpeedMul) or 1)
		if run.time >= nextThink then
			nextThink = run.time + B.react
			local e = run.enemies
			local n = e and ctx.EnemySim.queryCircle(run, x, z, B.sight, buf) or 0
			-- nearest pickup within 45 studs
			local pux, puz, hasPick = 0, 0, false
			local st = run.pickups
			if st then
				local bd = 45 * 45
				for _, it in st.items do
					local dx, dz = it.x - x, it.z - z
					local d2 = dx * dx + dz * dz
					if d2 < bd and d2 > 1 then
						bd = d2
						local d = math.sqrt(d2)
						pux, puz, hasPick = dx / d, dz / d, true
					end
				end
			end
			local cx, cz = half - x, half - z
			local cd = math.max(math.sqrt(cx * cx + cz * cz), 0.1)
			local centre = (cd / leash) ^ 2 * 2
			local turn = rng:NextNumber() * math.pi * 2
			local bestScore, bx, bz, bestClear = -math.huge, dirX, dirZ, 12
			for d = 0, B.dirs - 1 do
				local a = turn + d / B.dirs * math.pi * 2
				local ux, uz = math.cos(a), math.sin(a)
				local clear = 12 -- more room than this is all the same
				for k = 1, n do
					local i = buf[k]
					local rx, rz = e.x[i] - x, e.z[i] - z
					local t = math.clamp(rx * ux + rz * uz, 0, B.look)
					local qx, qz = rx - ux * t, rz - uz * t
					local gap = math.sqrt(qx * qx + qz * qz) - e.radius[i] - 1.5
					if gap < clear then clear = gap end
				end
				local score = clear
					+ 1.5 * (ux * dirX + uz * dirZ)
					+ centre * (ux * cx + uz * cz) / cd
					+ (rng:NextNumber() - 0.5) * B.sloppy
				if hasPick then score += 2 * (ux * pux + uz * puz) end
				if score > bestScore then bestScore, bx, bz, bestClear = score, ux, uz, clear end
			end
			if bx * dirX + bz * dirZ < 0.6 then straight = 0 end -- a hard turn kills the momentum
			dirX, dirZ = bx, bz
			if bestClear < 1 and run.time >= dashReady and rng:NextNumber() < B.dash then
				dashLeft, dashReady = MV.DASH_TIME, run.time + MV.DASH_COOLDOWN
			end
		end
		straight += dt
		if straight > FLOW_AFTER then
			speed = math.min(speed + FLOW_ACCEL * dt, base + (MV.SLIDE_CAP - MV.RUN_SPEED) * B.flow)
		else
			speed = base
		end
		local v = speed
		if dashLeft > 0 then
			v = math.max(speed, MV.DASH_SPEED)
			dashLeft -= dt
		end
		local x0, z0 = x, z
		x = math.clamp(x + dirX * v * dt, half - lim, half + lim)
		z = math.clamp(z + dirZ * v * dt, half - lim, half + lim)
		m.x, m.z, m.y, m.airborne = x, z, run.hf:sample(x, z) + 3, false
		m.vx, m.vz, m.speed = (x - x0) / dt, (z - z0) / dt, v
		m.yaw = math.atan2(dirX, dirZ)
	end
end

function ops.kite(skill)
	local run = firstRun()
	local m = run and firstMember(run)
	if not m then return "no run" end
	if skill == "off" then
		m.bot = nil
		return "kite off"
	end
	skill = if BOTS[skill] or LAPS[skill] then skill else "avg"
	run.flagged = true
	m.bot = newBot(run, m, skill)
	task.spawn(function() -- the body only follows, for the camera
		while not run.ended and not m.left and m.bot do
			local char = m.player.Character
			if char then
				local pos = run.origin + Vector3.new(m.x, m.y, m.z)
				char:PivotTo(CFrame.lookAt(pos, pos + Vector3.new(math.sin(m.yaw), 0, math.cos(m.yaw))))
			end
			task.wait()
		end
	end)
	return "kiting as " .. skill
end

-- balance bench: plays runs back to back in the background. Invoke("bench", "1,2,3", "avg,5,16[,900]"):
-- tiers, then skill, runs per tier, time scale and the run second at which a survivor is stopped.
-- benchDump prints one line per finished run. bench("off") stops after the current run.
local benchOut, benchOn = {}, false
function ops.bench(tiers, spec)
	if tiers == "off" then
		benchOn = false
		return "stopping"
	end
	if benchOn then return "busy" end
	local p = string.split(tostring(spec or "avg,5,16"), ",")
	local skill, count, scale, stopAt = p[1], tonumber(p[2]) or 5, tonumber(p[3]) or 16, tonumber(p[4]) or 900
	benchOn = true
	table.clear(benchOut)
	ops.autopick(0.4)
	ctx.Config.RUN.RESULT_HOLD = 0.5
	task.spawn(function()
		for _, t in string.split(tostring(tiers), ",") do
			for _ = 1, count do
				if not benchOn then break end
				ops.tier(t)
				ops.speed(scale)
				while not string.find(ops.start("Solo"), "started", 1, true) do task.wait(0.25) end
				local run = firstRun()
				ops.kite(skill)
				while not run.ended do
					if run.time >= stopAt then ctx.RunHost.endRun(run, "Abandon") end
					task.wait()
				end
				local m = run.memberList[1]
				local s = m.botStats
				table.insert(benchOut, ("%s t%s %.0f s %s kills=%d lvl=%d bosses=%d low=%d%% half@%s dmg/min=%.0f | to 4:00 dmg=%.0f low=%d%%%s"):format(
					skill, t, run.time, tostring(run.endReason), run.kills, m.level, run.bossesKilled, s.low * 100,
					s.halfAt and ("%d"):format(s.halfAt) or "-", s.taken / math.max(run.time / 60, 0.1),
					s.taken4 or 0, (s.low4 or 1) * 100, run.cleared and " cleared" or ""))
			end
		end
		ops.speed(1)
		benchOn = false
		table.insert(benchOut, "done")
	end)
	return "bench started"
end

-- tries other opening values for tier 1 until the server stops: early(dmg, crowd). The real ones are in Defs.Tiers.
function ops.early(dmg, crowd)
	local e = require(ctx.Shared.Defs.Tiers).byId[1].early
	e.dmg, e.crowd = tonumber(dmg) or e.dmg, tonumber(crowd) or e.crowd
	return ("early dmg=%.2f crowd=%.2f hold=%d fade=%d"):format(e.dmg, e.crowd, e.hold, e.fade)
end

function ops.benchDump()
	return table.concat(benchOut, "\n")
end

-- keeps the first member alive without hiding the damage: tops the HP up whenever it falls under
-- 40%, so `trace` can show how much damage each stretch of a run deals to a given bot.
local refills = 0
function ops.refill()
	local run = firstRun()
	local m = run and firstMember(run)
	if not m then return "no run" end
	refills = 0
	task.spawn(function()
		while not run.ended and not m.left do
			if not m.downed and m.hp < m.maxHp * 0.4 then
				refills += 1
				ctx.PlayerState.heal(run, m, m.maxHp)
			end
			task.wait()
		end
	end)
	return "refilling under 40%"
end

function ops.refills()
	return "refills=" .. refills
end

-- server frame cost while a run is active: mean and worst Heartbeat dt over `sec` real seconds
function ops.frames(sec)
	local n, sum, worst = 0, 0, 0
	local conn = RunService.Heartbeat:Connect(function(dt)
		n += 1
		sum += dt
		if dt > worst then worst = dt end
	end)
	task.wait(math.clamp(tonumber(sec) or 5, 1, 30))
	conn:Disconnect()
	return ("server frames=%d mean=%.2f ms worst=%.2f ms"):format(n, sum / math.max(n, 1) * 1000, worst * 1000)
end

-- shop / daily / lounge (contract section 14) ------------------------------------------------
local function firstPlayer()
	return Players:GetPlayers()[1]
end

function ops.pass(id, on)
	local p = firstPlayer()
	if not p or not ctx.Shop or not ctx.Shop._debugSetPass then return "no shop" end
	ctx.Shop._debugSetPass(p, tostring(id), on ~= false and on ~= "off")
	return "pass " .. tostring(id) .. " = " .. tostring(ctx.Shop.hasPass(p, tostring(id)))
end

function ops.day(n)
	if not ctx.Daily or not ctx.Daily._debugShift then return "no daily" end
	ctx.Daily._debugShift(tonumber(n) or 1)
	local p = firstPlayer()
	if p and ctx.Shop and ctx.Shop.sync then ctx.Shop.sync(p) end
	return "shifted " .. tostring(tonumber(n) or 1) .. " day(s)"
end

function ops.afk(n)
	local p = firstPlayer()
	if not p or not ctx.AfkLounge or not ctx.AfkLounge._debugTick then return "no lounge" end
	ctx.AfkLounge._debugTick(p, tonumber(n) or 1)
	return "lounge ticks: " .. tostring(tonumber(n) or 1)
end

function ops.meta()
	local p = firstPlayer()
	local d = p and ctx.PlayerData.get(p)
	if not d then return "no profile" end
	local function flat(t)
		local o = {}
		for k, v in t do table.insert(o, tostring(k) .. "=" .. tostring(v)) end
		table.sort(o)
		return "{" .. table.concat(o, ",") .. "}"
	end
	local perks = ctx.Shop and ctx.Shop.perksOf and ctx.Shop.perksOf(p) or {}
	return ("level=%d xp=%d scrap=%d owned=%s equipped=%s tickets=%s active=%s daily=%s afk=%s perks=%s attr Cosmetics=%s Vip=%s Afk=%s"):format(
		d.level, d.xp, d.scrap, flat(d.owned), flat(d.equipped), flat(d.tickets), flat(d.active), flat(d.daily), flat(d.afk), flat(perks),
		tostring(p:GetAttribute("Cosmetics")), tostring(p:GetAttribute("Vip")), tostring(p:GetAttribute("Afk")))
end

function ops.difficulty(pct)
	local run = firstRun()
	if not run then return "no run" end
	ctx.Director.addDifficulty(run, tonumber(pct) or 0.25)
	return "ok"
end

ops["end"] = function(reason)
	local run = firstRun()
	if not run then return "no run" end
	ctx.RunHost.endRun(run, reason or "Wipe")
	return "ended " .. tostring(reason or "Wipe")
end

function ops.boards()
	local lb = ctx.Leaderboards
	if not (lb and lb.getBoards) then return "no getBoards" end
	local boards = lb.getBoards()
	local out = {}
	for key, b in boards do
		local n = type(b) == "table" and (b.entries and #b.entries or #b) or 0
		table.insert(out, tostring(key) .. "=" .. n)
	end
	table.sort(out)
	return table.concat(out, " ")
end

function ops.profile()
	local out = {}
	for _, p in Players:GetPlayers() do
		local pr = ctx.PlayerData.get(p)
		if pr then
			table.insert(out, ("%s level=%s xp=%s scrap=%s char=%s tier=%s tierCleared=%s"):format(p.Name, tostring(pr.level), tostring(pr.xp), tostring(pr.scrap), tostring(pr.charId),
				tostring(pr.tier), tostring(pr.tierCleared)))
		else
			table.insert(out, p.Name .. " no profile")
		end
	end
	return table.concat(out, "\n")
end

-- selects a difficulty tier for the first player, locked or not; the next run uses it
function ops.tier(n)
	local p = firstPlayer()
	local pr = p and ctx.PlayerData.get(p)
	if not pr then return "no profile" end
	local def = require(ctx.Shared.Defs.Tiers).byId[tonumber(n)]
	if not def then return "no such tier" end
	pr.tier = def.id
	ctx.Progression.touch(p)
	return ("tier=%d %s"):format(def.id, def.name)
end

function ops.scrap(n)
	for _, p in Players:GetPlayers() do
		local pr = ctx.PlayerData.get(p)
		if pr then
			-- through Progression so the client gets a ProfileSync
			ctx.Progression.grant(p, { scrap = math.floor(tonumber(n) or 1000) })
		end
	end
	return "ok"
end

-- perks, settings, social (contract section 15) --------------------------------------------------
function ops.perk(id, rank)
	local p = Players:GetPlayers()[1]
	local perks = ctx.Perks
	if not (p and perks and perks._debugGive) then return "no perks system" end
	return tostring(perks._debugGive(p, id, tonumber(rank) or 1))
end

function ops.capsule(n)
	local p = Players:GetPlayers()[1]
	local pr = p and ctx.PlayerData.get(p)
	if not pr then return "no profile" end
	pr.tickets.tk_capsule = (pr.tickets.tk_capsule or 0) + math.max(1, math.floor(tonumber(n) or 1))
	ctx.Progression.touch(p)
	if ctx.Shop and ctx.Shop.sync then ctx.Shop.sync(p) end
	return "capsules=" .. pr.tickets.tk_capsule
end

function ops.acclevel(n)
	local p = Players:GetPlayers()[1]
	local pr = p and ctx.PlayerData.get(p)
	if not pr then return "no profile" end
	pr.level, pr.xp = math.clamp(math.floor(tonumber(n) or 1), 1, 200), 0
	ctx.Progression.touch(p)
	return "level=" .. pr.level
end

function ops.perks()
	local p = Players:GetPlayers()[1]
	local pr = p and ctx.PlayerData.get(p)
	if not pr then return "no profile" end
	local owned = {}
	for id, rank in pr.perks.owned do table.insert(owned, id .. "=" .. tostring(rank)) end
	table.sort(owned)
	local bonus = {}
	for k, v in ctx.Progression.getRunBonuses(p) do table.insert(bonus, ("%s=%.3f"):format(k, v)) end
	table.sort(bonus)
	return ("owned={%s} equipped={%s} draws=%s runBonuses={%s}"):format(table.concat(owned, ","), table.concat(pr.perks.equipped, ","), tostring(pr.perks.draws), table.concat(bonus, ","))
end

-- paid-random-item policy state for the first player: "on" = restricted (fixed order), "off" = random draws
function ops.restricted(on)
	local p = Players:GetPlayers()[1]
	if not p or not ctx.Perks or not ctx.Perks._debugRestricted then return "no perks" end
	local flag = on ~= false and on ~= "off"
	ctx.Perks._debugRestricted(p, flag)
	return "restricted=" .. tostring(flag)
end

function ops.settings()
	local p = Players:GetPlayers()[1]
	local pr = p and ctx.PlayerData.get(p)
	if not pr then return "no profile" end
	local parts = {}
	for k, v in pr.settings or {} do table.insert(parts, tostring(k) .. "=" .. tostring(v)) end
	table.sort(parts)
	return "settings={" .. table.concat(parts, ",") .. "}"
end

function ops.social()
	local s = ctx.Social
	if not (s and s._debug) then return "no social system" end
	return tostring(s._debug())
end

function DebugHooks.init(c)
	ctx = c
end

function DebugHooks.start()
	if not RunService:IsStudio() then return end
	local bf = Instance.new("BindableFunction")
	bf.Name = "TT_Debug"
	bf.OnInvoke = function(op, a, b)
		local f = ops[op]
		if not f then return "unknown op " .. tostring(op) end
		local ok, res = xpcall(f, function(e) return debug.traceback(tostring(e), 2) end, a, b)
		return ok and tostring(res) or ("ERROR: " .. tostring(res))
	end
	bf.Parent = ServerStorage
end

return DebugHooks
