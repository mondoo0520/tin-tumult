--!nonstrict
-- Run schedule as data (owner: director). Times are run seconds; curves take minutes. No engine calls here.
local Config = require(script.Parent.Parent.Config)

local Timeline = {}

-- The field is filled towards a population, not at a fixed rate. Solo numbers; bigger parties scale with their cap.
-- ALIVE = { second, bodies the field should hold }, straight lines in between.
Timeline.ALIVE = { { 0, 30 }, { 30, 46 }, { 60, 62 }, { 120, 68 }, { 180, 76 }, { 240, 98 }, { 300, 120 }, { 480, 134 }, { 720, 140 } }
-- Steady trickle between waves, per minute (stops while the field is full).
Timeline.SPAWN = { base = 40, perMin = 0, max = 40, opening = 22 }

function Timeline.aliveTarget(t: number): number
	local a = Timeline.ALIVE
	for i = 2, #a do
		if t < a[i][1] then
			local p, q = a[i - 1], a[i]
			return p[2] + (q[2] - p[2]) * math.max(0, t - p[1]) / (q[1] - p[1])
		end
	end
	return a[#a][2]
end

function Timeline.spawnPerMinute(t: number): number
	local s = Timeline.SPAWN
	return math.min(s.max, s.base + s.perMin * math.max(0, t) / 60)
end

-- Waves: every `every` seconds one formation refills what is missing, `max` bodies at most (max grows with time),
-- pushed out over `over` seconds. While the field holds under `rushBelow` of its target the next wave comes after
-- only `rushEvery` seconds, so a strong build is not left alone.
-- Formations: ring (all around), lane (one side), pincer (two opposite sides).
Timeline.WAVE = { every = 6, first = 3, over = 1.6, min = 5, max = 31, maxPerMin = 0, maxTop = 50, spread = 0.38,
	kinds = { "ring", "lane", "pincer" },
	rushBelow = 0.7, rushEvery = 3, rushFrom = 80 }
Timeline.BREATHER = 9              -- seconds without waves or trickle after a boss dies
Timeline.BOSS_ESCORT = 14          -- bodies that arrive around a boss

-- Cubic on purpose: weapon levels, modules and crowd size multiply each other, so player power is not linear.
-- The overtime multiplier takes over once regular growth stops at the end of the regular run.
function Timeline.hpMul(t: number): number
	local m = math.clamp(t, 0, Config.RUN.LENGTH) / 60
	return 1 + 0.4 * m + 0.05 * m * m + 0.0075 * m * m * m
end

-- Contact damage: gentle at first, steep late. A touch in minute one is a warning, in minute ten it hurts.
function Timeline.dmgMul(t: number): number
	local m = math.clamp(t, 0, Config.RUN.LENGTH) / 60
	return math.min(8.5, 1.2 + 0.04 * m + 0.0062 * m * m * m) -- the cap keeps a wheel dash at 30% of the base health bar
end

-- Telegraphed attacks and shots already cost a fair share of the health bar, so they grow much less.
function Timeline.strikeMul(t: number): number
	return 1 + 0.05 * math.clamp(t, 0, Config.RUN.LENGTH) / 60
end

-- Walkers stay slower than a running player (34 studs/s) all run long; only wheels get past that, late in the run.
-- Config.ENEMY_PACE is multiplied in by the Director.
function Timeline.speedMul(t: number): number
	local m = math.clamp(t, 0, Config.RUN.LENGTH) / 60
	return 1 + 0.0015 * m * m
end

-- Share of spawned bodies by type id, from `from` until the next band.
Timeline.BANDS = {
	{ from = 0, mix = { { "clunker", 82 }, { "zoomwheel", 18 } } },
	{ from = 30, mix = { { "clunker", 81 }, { "zoomwheel", 19 } } },
	{ from = 75, mix = { { "clunker", 80 }, { "zoomwheel", 17 }, { "chonk_fridge", 3 } } },
	{ from = 120, mix = { { "clunker", 77 }, { "zoomwheel", 19 }, { "chonk_fridge", 4 } } },
	{ from = 165, mix = { { "clunker", 71 }, { "zoomwheel", 19 }, { "chonk_fridge", 5 }, { "screw_swarm", 5 } } },
	{ from = 200, mix = { { "clunker", 65 }, { "zoomwheel", 19 }, { "chonk_fridge", 7 }, { "spitshot", 4 }, { "screw_swarm", 5 } } },
	{ from = 240, mix = { { "clunker", 57 }, { "zoomwheel", 18 }, { "chonk_fridge", 7 }, { "spitshot", 8 }, { "screw_swarm", 10 } } },
	{ from = 300, mix = { { "clunker", 52 }, { "zoomwheel", 18 }, { "chonk_fridge", 8 }, { "spitshot", 9 }, { "screw_swarm", 10 }, { "bubble_boiler", 3 } } },
	{ from = 390, mix = { { "clunker", 47 }, { "zoomwheel", 18 }, { "chonk_fridge", 9 }, { "spitshot", 10 }, { "screw_swarm", 10 }, { "bubble_boiler", 4 }, { "lidkeeper", 2 } } },
	{ from = 480, mix = { { "clunker", 41 }, { "zoomwheel", 18 }, { "chonk_fridge", 10 }, { "spitshot", 10 }, { "screw_swarm", 10 }, { "bubble_boiler", 6 }, { "lidkeeper", 5 } } },
	{ from = 600, mix = { { "clunker", 35 }, { "zoomwheel", 18 }, { "chonk_fridge", 12 }, { "spitshot", 10 }, { "screw_swarm", 10 }, { "bubble_boiler", 7 }, { "lidkeeper", 8 } } },
}

-- Types that arrive as one clump. The clump is paid for out of the same spawn budget.
Timeline.CLUMP = { screw_swarm = { min = 15, max = 20, radius = 13 } }

Timeline.ELITE_ID = "flash_captain"
Timeline.ELITES = { 150, 225, 300, 420, 540, 630 }
Timeline.ELITE_ESCORT = 8          -- escorts for spawnEliteEvent

-- Concentrated swarms: `count` extra bodies over `dur` seconds, closing in from all sides.
Timeline.SWARMS = {
	{ at = 180, count = 60, dur = 20, mix = { { "clunker", 60 }, { "screw_swarm", 40 } }, txt = "고철 떼가 몰려온다!" },
	{ at = 360, count = 60, dur = 20, mix = { { "clunker", 45 }, { "zoomwheel", 30 }, { "screw_swarm", 25 } }, txt = "사방에서 바퀴 소리! 떼가 온다!" },
	{ at = 570, count = 60, dur = 20, mix = { { "clunker", 65 }, { "zoomwheel", 10 }, { "chonk_fridge", 15 }, { "bubble_boiler", 10 } }, txt = "고물상 총출동! 버텨라!" },
}

-- Same order as Config.RUN.BOSS_TIMES. The last one is the final boss.
Timeline.BOSSES = {
	{ id = "lady_clamp",      at = Config.RUN.BOSS_TIMES[1], txt = "집게마님 납시오!" },
	{ id = "laundry_cyclone", at = Config.RUN.BOSS_TIMES[2], txt = "빨래태풍 상륙!" },
	{ id = "napjak",          at = Config.RUN.BOSS_TIMES[3], txt = "폐차왕 납작, 출근 완료!" },
}
Timeline.BOSS_WARN = 10            -- banner this many seconds ahead
Timeline.BOSS_EARLY_MAX = 60       -- callBossEarly window

Timeline.OVERTIME = {
	afterFinalSpawn = 180,         -- overtime starts this long after the final boss appears, even if it lives
	eliteEvery = 60,
	swarmEvery = 90,
	swarm = { count = 60, dur = 20, mix = { { "clunker", 30 }, { "zoomwheel", 25 }, { "chonk_fridge", 20 }, { "bubble_boiler", 15 }, { "lidkeeper", 10 } }, txt = "잔업 물량 추가요!" },
	bossEvery = 180,               -- returning bosses, in BOSSES order, with the overtime hp multiplier
}

-- At the enemy cap, owed spawns merge into later ones: one body worth up to `max` (hp and xp).
Timeline.COMPACT = { max = 5, debtMax = 80 }
Timeline.CAP_RESERVE = 10          -- cap room regular spawning leaves for bosses, elites and escorts

-- Distances are sized for Config.MOVE.RUN_SPEED = 34, slides up to 94 and Config.ENEMY_SCALE = 1.4
-- (1.4 x the speed pass; the height limit is twice as big because the terrain is).
Timeline.RING = { near = 80, far = 129, frontNear = 109, frontChance = 0.2, maxHeightDiff = 50,
	safe = 70, circleNear = 90, circleFar = 112, fallback = 92, fastFrom = 40 }
Timeline.RELOCATE_DIST = 175        -- regular enemies further than this from everyone are moved back into play

return Timeline
