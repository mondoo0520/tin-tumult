--!nonstrict
-- Shared shapes, for reference and optional annotation (owner: lead). The full contract is docs/CONTRACT.md.

-- Derived stats of one player in a run. PLAYER's StatCalc fills every field.
export type StatBlock = {
	damageMul: number,     -- 1 + sum of damage bonuses
	cooldownMul: number,   -- multiply base cooldown; never below 0.4
	areaMul: number,       -- multiply radius / range of area effects
	durationMul: number,   -- multiply effect durations
	projBonus: number,     -- extra projectiles / count, integer, capped at 4
	critChance: number,    -- 0..1
	critMul: number,       -- e.g. 1.5
	luck: number,          -- 0..: shifts card rarity and drop rolls
	pickupRange: number,   -- studs
	armor: number,         -- damage taken = raw * 100 / (100 + armor)
	maxHp: number,
	regen: number,         -- hp per second
	moveSpeedMul: number,  -- replicated to the client as Player attribute MoveSpeedMul
	jumpMul: number,       -- attribute JumpMul
	extraJumps: number,    -- attribute ExtraJumps
	xpMul: number,
	boltMul: number,
	reviveSpeedMul: number,
	summonDurMul: number,
	knockbackMul: number,
	summonBonus: number?, -- extra summoned robots (0..2), from character passives
}

export type WeaponSlot = { id: string, level: number, state: any }
export type ModuleSlot = { id: string, level: number }

-- One player inside a run. Created by RunHost; owners add fields only under their own keys.
export type Member = {
	player: Player, userId: number, idx: number, charId: string,
	x: number, y: number, z: number,          -- arena-local position, refreshed by RunHost every tick
	yaw: number,                              -- facing; forward = (sin(yaw), cos(yaw)) in (x, z)
	vx: number, vy: number, vz: number, speed: number, airborne: boolean,
	alive: boolean, downed: boolean, left: boolean,
	hp: number, maxHp: number, shield: number, iframeUntil: number,
	level: number, xp: number, xpNeed: number, bolts: number, kills: number, damage: number,
	revives: number, downs: number, rerolls: number,
	weapons: { WeaponSlot }, modules: { ModuleSlot }, parts: { [string]: number },
	stats: StatBlock, metaBonus: { [string]: number },
}

export type Run = {
	id: number, epoch: number, slot: number, arena: Model?, origin: Vector3, mode: "Solo" | "Coop",
	players: { Player }, members: { [Player]: Member }, memberList: { Member },
	time: number, tick: number, state: "Starting" | "Active" | "Ended", paused: boolean, ended: boolean,
	kills: number, cleared: boolean, bossesKilled: number, flagged: boolean,
	enemyHpMul: number, enemyDmgMul: number, enemySpeedMul: number, spawnMul: number,
	rng: Random, folder: Configuration,
	[string]: any, -- per-module state: run.enemies, run.rep, run.director, run.ai, run.pickups, run.inter, run.hf ...
}

return {}
