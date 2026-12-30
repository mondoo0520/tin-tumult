--!nonstrict
-- Shared tunables (owner: lead). Client-readable; the server is still the authority.
local Config = {}

-- simulation
Config.TICK_HZ = 20
Config.DT = 1 / 20
Config.SNAP_EVERY = 2            -- position snapshot every N sim ticks (10 Hz)

-- arenas: local coords x,z in [0, ARENA_SIZE); world = origin + (x, y, z)
-- Scale pass (contract section 21): the arena is the first version blown up twice (terrain and props),
-- so the salvager is small in a big world. Movement is 1.3 times faster and enemy bodies 1.4 times bigger.
Config.ARENA_SIZE = 1536
Config.ARENA_MARGIN = 12         -- enemies and spawns stay inside [MARGIN, SIZE - MARGIN]
Config.HF_CELL = 8               -- heightfield cell (studs)
Config.HF_N = 193                -- samples per side (1536 / 8 + 1)
Config.ENEMY_SCALE = 1.4         -- body size of every enemy and boss (Defs.Enemies applies it once)
Config.SHOT_SCALE = 1.2          -- size of enemy shots (puppets other than the player's buddy)
Config.SLOT_COUNT = 6
Config.SLOT_RING_RADIUS = 4096
Config.MAX_PARTY = 4

-- caps
Config.ENEMY_CAP = { 150, 200, 250, 300 }   -- alive enemies per run, by party size
Config.SERVER_ENEMY_CAP = 1200
Config.ENEMY_SLOTS = 512                    -- slot ids per run (enemies + puppets)
Config.PUPPET_CAP = 96
Config.PICKUP_CAP = 300

-- world position of an arena's (0, 0) corner. Slot i = 1..SLOT_COUNT, on a ring around the lobby.
function Config.slotOrigin(i: number): Vector3
	local a = (i - 1) * math.pi * 2 / Config.SLOT_COUNT
	local half = Config.ARENA_SIZE / 2
	local cx = math.round(math.cos(a) * Config.SLOT_RING_RADIUS / 4) * 4
	local cz = math.round(math.sin(a) * Config.SLOT_RING_RADIUS / 4) * 4
	return Vector3.new(cx - half, 0, cz - half)
end

function Config.slotCenter(i: number): Vector3
	local half = Config.ARENA_SIZE / 2
	return Config.slotOrigin(i) + Vector3.new(half, 0, half)
end

Config.RUN = {
	START_DELAY = 3,             -- seconds between teleport and the first sim step
	LENGTH = 720,                -- regular run: 12:00
	BOSS_TIMES = { 240, 480, 720 },
	HARD_CAP = 1680,             -- 28:00, run always ends here
	OVERTIME_GROWTH = 1.35,      -- enemy hp/damage multiplier per overtime minute
	MIN_RANKED_TIME = 30,        -- shorter runs are not submitted to boards
	RESULT_HOLD = 20,            -- seconds on the result screen before the lobby
}

Config.PLAYER = {
	BASE_HP = 100,
	IFRAME = 1.0,                -- one touch per second at most: a crowd drains, it does not delete
	REVIVE_TIME = 3,
	REVIVE_RADIUS = 10,
	REVIVE_HP_FRAC = 0.4,
	BASE_PICKUP_RANGE = 20,
	BASE_CRIT = 0.05,
	BASE_CRIT_MUL = 1.5,
	LEVELUP_SHIELD_TIME = 2,     -- co-op: brief invulnerability when a card offer opens
	AUTOPICK_COOP = 12,          -- seconds before a card is picked for the player
	AUTOPICK_SOLO = 30,
	REROLLS = 2,
	CONTACT_PAD = 0.5,           -- extra reach for enemy contact damage
}

Config.SLOTS = { WEAPONS = 4, MODULES = 4, WEAPON_MAX = 8, MODULE_MAX = 5, CARDS = 3 }

Config.COOP = { SPAWN_PER_EXTRA = 0.40, HP_PER_EXTRA = 0.12, BOSS_HP_PER_EXTRA = 0.80 }

Config.MOVE = {
	RUN_SPEED = 34,
	BHOP_CAP = 72,
	SLIDE_CAP = 94,
	ABS_CAP = 128,
	JUMP_HEIGHT = 12,
	COYOTE = 0.12,
	JUMP_BUFFER = 0.15,
	BHOP_GAIN = 0.06,
	BHOP_GAIN_HELD = 0.03,
	FLAT_SLIDE_DECAY = 0.30,
	SLIDE_KICK = 1.55,           -- starting a slide from a run lifts the speed to this many run speeds
	SLIDE_KICK_COOLDOWN = 1.5,
	SLIDE_JUMP_GAIN = 0.05,      -- jumping out of a slide, up to SLIDE_CAP
	DASH_SPEED = 104,
	DASH_TIME = 0.18,
	DASH_COOLDOWN = 2.0,
}

-- Everything hostile keeps step with the players: walking speed of all enemies (Director multiplies it in).
Config.ENEMY_PACE = 1.6

Config.LOBBY = { COUNTDOWN = 5, SOLO_COUNTDOWN = 3 }

Config.BOARDS = {
	MODES = { "Solo", "Coop" },
	METRICS = { "Time", "Kills", "Score" },
	RANGES = { "All", "Week" },
	TOP = 20,
}

return Config
