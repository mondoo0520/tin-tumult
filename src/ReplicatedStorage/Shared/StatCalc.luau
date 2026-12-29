--!nonstrict
-- Pure stat math (owner: PLAYER). Same stat: add. Different stats: multiply at the point of use.
local Config = require(script.Parent.Config)
local Characters = require(script.Parent.Defs.Characters)
local Modules = require(script.Parent.Defs.Modules)
local Parts = require(script.Parent.Defs.Parts)

local StatCalc = {}

StatCalc.CAPS = {
	COOLDOWN_MIN = 0.4,
	PROJ = 4,
	XP_MUL = 2,
	MOVE_MUL = Config.MOVE.ABS_CAP / Config.MOVE.RUN_SPEED,
	EXTRA_JUMPS = 3,
	LUCK = 400,
}

local function addAll(sum, bonus, times)
	if not bonus then return end
	for k, v in bonus do sum[k] = (sum[k] or 0) + v * times end
end

-- modules: { {id, level} }, parts: { [id] = count }
-- metaBonus: { [StatBlock key] = additive value in that key's own unit (cooldownMul: negative = faster) }
-- moveSpeedMul leaves out the character's own moveSpeed: Movement multiplies that in (contract section 8).
function StatCalc.compute(charId: string, level: number, modules, parts, metaBonus)
	local char = Characters.byId[charId] or Characters.list[1]
	local passive = char.passive or {}
	local P, CAPS = Config.PLAYER, StatCalc.CAPS
	level = level or 1

	local s = {}
	for _, m in modules or {} do
		local def = Modules.byId[m.id]
		local lv = def and def.levels[math.clamp(m.level, 1, #def.levels)]
		if lv then addAll(s, lv.bonus, 1) end
	end
	for id, count in parts or {} do
		local def = Parts.byId[id]
		if def then addAll(s, def.bonus, count) end
	end

	local meta = metaBonus or {}
	local function total(sumKey, statKey)
		local extra = meta[statKey]
		return (s[sumKey] or 0) + (type(extra) == "number" and extra or 0)
	end

	local crit = P.BASE_CRIT + total("critChance", "critChance")
	if passive.critPer then crit += passive.critPer * math.floor(level / passive.critEvery) end
	local overflow = math.max(0, crit - 1) -- crit chance above 100% becomes crit damage, 1:1

	local summonBonus = 0
	if passive.summonEvery then summonBonus = math.min(passive.summonMax, math.floor(level / passive.summonEvery)) end

	return {
		damageMul = math.max(0.1, 1 + total("damage", "damageMul")),
		-- cooldown sums are reductions; the meta value is a delta on the multiplier itself
		cooldownMul = math.max(CAPS.COOLDOWN_MIN, 1 - (s.cooldown or 0) + total("", "cooldownMul")),
		areaMul = math.max(0.1, 1 + total("area", "areaMul")),
		durationMul = math.max(0.1, 1 + total("duration", "durationMul")),
		projBonus = math.clamp(math.floor(total("projectiles", "projBonus")), 0, CAPS.PROJ),
		critChance = math.clamp(crit, 0, 1),
		critMul = P.BASE_CRIT_MUL + total("critDamage", "critMul") + overflow,
		luck = math.clamp(total("luck", "luck"), 0, CAPS.LUCK),
		pickupRange = P.BASE_PICKUP_RANGE * (1 + (s.pickup or 0)) + total("", "pickupRange"),
		armor = math.max(0, (char.armor or 0) + total("armor", "armor")),
		maxHp = math.max(1, math.floor((char.hp or P.BASE_HP) + total("maxHp", "maxHp") + 0.5)),
		regen = math.max(0, total("regen", "regen")),
		moveSpeedMul = math.clamp(1 + total("moveSpeed", "moveSpeedMul"), 0.1, CAPS.MOVE_MUL),
		jumpMul = math.max(0.1, 1 + total("jump", "jumpMul")),
		extraJumps = math.clamp(math.floor(total("extraJumps", "extraJumps")), 0, CAPS.EXTRA_JUMPS),
		xpMul = math.clamp(1 + total("xp", "xpMul"), 0, CAPS.XP_MUL),
		boltMul = math.max(0, 1 + total("bolts", "boltMul")),
		reviveSpeedMul = math.max(0.1, 1 + (char.reviveSpeed or 0) + total("revive", "reviveSpeedMul")),
		summonDurMul = math.max(0.1, 1 + (passive.summonDur or 0) + total("summonDur", "summonDurMul")),
		knockbackMul = math.max(0, 1 + total("knockback", "knockbackMul")),
		summonBonus = summonBonus, -- extra field: more summons (nasami), for summon weapons only
	}
end

return StatCalc
