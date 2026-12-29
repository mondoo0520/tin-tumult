--!nonstrict
-- Passive module definitions. Skeleton by lead: ids, names, what they raise.
-- OWNER: PLAYER. Add the per-level numbers StatCalc needs. Keep `list`, `byId`, and every id/name.
local list = {
	{ id = "boost_valve",     name = "과급 밸브",     desc = "피해 +10%",                       stat = "damage" },
	{ id = "hasty_spring",    name = "급한 태엽",     desc = "재사용 대기 -6%",                 stat = "cooldown" },
	{ id = "loud_funnel",     name = "확성 깔때기",   desc = "범위 +10%",                       stat = "area" },
	{ id = "twin_splitter",   name = "겹벌 분배기",   desc = "1, 3, 5레벨에 투사체 +1",         stat = "projectiles" },
	{ id = "sharp_file",      name = "뾰족 줄칼",     desc = "치명타 확률 +6%, 치명타 피해 +8%", stat = "crit" },
	{ id = "lucky_nut",       name = "네잎 너트",     desc = "행운 +20",                        stat = "luck" },
	{ id = "horseshoe_magnet", name = "말굽 자석",    desc = "줍기 범위 +30%",                  stat = "pickup" },
	{ id = "potlid_armor",    name = "냄비뚜껑 갑옷", desc = "방어 +8",                         stat = "armor" },
	{ id = "patch_kit",       name = "땜질 도구함",   desc = "체력 +15, 초당 재생 +0.3",        stat = "health" },
	{ id = "greased_rollers", name = "기름칠 롤러",   desc = "이동 속도 +7%",                   stat = "speed" },
	{ id = "coil_insoles",    name = "용수철 깔창",   desc = "점프 높이 +10%, 3레벨에 공중 점프 +1", stat = "jump" },
	{ id = "teardown_manual", name = "분해 설명서",   desc = "경험치 +6%",                      stat = "xp" },
}

-- levels[n] = { bonus = TOTAL bonus at level n (keys are StatCalc sum keys), text = what this level adds }
local function linear(per, text)
	local levels = {}
	for n = 1, 5 do
		local bonus = {}
		for k, v in per do bonus[k] = v * n end
		levels[n] = { bonus = bonus, text = text }
	end
	return levels
end

local LEVELS = {
	boost_valve = linear({ damage = 0.10 }, "피해 +10%"),
	hasty_spring = linear({ cooldown = 0.06 }, "재사용 대기 -6%"),
	loud_funnel = linear({ area = 0.10 }, "범위 +10%"),
	twin_splitter = {
		{ bonus = { projectiles = 1 }, text = "투사체 +1" },
		{ bonus = { projectiles = 1, damage = 0.04 }, text = "피해 +4%" },
		{ bonus = { projectiles = 2, damage = 0.04 }, text = "투사체 +1" },
		{ bonus = { projectiles = 2, damage = 0.08 }, text = "피해 +4%" },
		{ bonus = { projectiles = 3, damage = 0.08 }, text = "투사체 +1" },
	},
	sharp_file = linear({ critChance = 0.06, critDamage = 0.08 }, "치명타 확률 +6%, 치명타 피해 +8%"),
	lucky_nut = linear({ luck = 20 }, "행운 +20"),
	horseshoe_magnet = linear({ pickup = 0.30 }, "줍기 범위 +30%"),
	potlid_armor = linear({ armor = 8 }, "방어 +8"),
	patch_kit = linear({ maxHp = 15, regen = 0.3 }, "최대 체력 +15, 초당 재생 +0.3"),
	greased_rollers = linear({ moveSpeed = 0.07 }, "이동 속도 +7%"),
	coil_insoles = linear({ jump = 0.10 }, "점프 높이 +10%"),
	teardown_manual = linear({ xp = 0.06 }, "경험치 +6%"),
}
for n = 3, 5 do LEVELS.coil_insoles[n].bonus.extraJumps = 1 end
LEVELS.coil_insoles[3].text = "점프 높이 +10%, 공중 점프 +1"

local byId = {}
for _, d in list do
	d.levels = LEVELS[d.id]
	byId[d.id] = d
end

return { list = list, byId = byId }
