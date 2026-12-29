--!nonstrict
-- Scrap parts: small stackable run-only bonuses from crates and chests (owner: PLAYER).
-- rarity 1..4 = 낡음, 쓸만함, 명품, 전설고물. bonus: StatCalc sum keys, added once per stack.
-- dyn: read by PlayerState. onKill: read by Pickups (diminishing chance 1 - 1 / (1 + k * stacks)).
local list = {
	{ id = "bent_ladle",     name = "휘어진 국자",       desc = "피해 +4%",              rarity = 1, bonus = { damage = 0.04 } },
	{ id = "tin_button",     name = "양철 단추",         desc = "최대 체력 +8",          rarity = 1, bonus = { maxHp = 8 } },
	{ id = "loose_bearing",  name = "헐거운 구슬",       desc = "이동 속도 +3%",         rarity = 1, bonus = { moveSpeed = 0.03 } },
	{ id = "cracked_lens",   name = "금 간 돋보기",      desc = "치명타 확률 +3%",       rarity = 1, bonus = { critChance = 0.03 } },
	{ id = "tangled_string", name = "엉킨 자석줄",       desc = "줍기 범위 +12%",        rarity = 1, bonus = { pickup = 0.12 } },
	{ id = "plump_battery",  name = "통통한 건전지",     desc = "재사용 대기 -3%",       rarity = 2, bonus = { cooldown = 0.03 } },
	{ id = "wide_gasket",    name = "늘어난 고무패킹",   desc = "범위 +6%",              rarity = 2, bonus = { area = 0.06 } },
	{ id = "kite_tail",      name = "연 꼬리",           desc = "공중에서 피해 +8%",     rarity = 2, dyn = { airDamage = 0.08 } },
	{ id = "coin_slot",      name = "동전 투입구",       desc = "볼트 획득 +15%",        rarity = 3, bonus = { bolts = 0.15 } },
	{ id = "warm_kettle",    name = "식지 않는 주전자",  desc = "초당 재생 +0.5",        rarity = 3, bonus = { regen = 0.5 } },
	{ id = "popping_lid",    name = "뻥튀기 뚜껑",       desc = "처치 시 가끔 작은 폭발", rarity = 3, onKill = { k = 0.05, damage = 16, radius = 8 } },
	{ id = "spare_arm",      name = "여분의 로봇 팔",    desc = "투사체 +1",             rarity = 4, bonus = { projectiles = 1 } },
}

local byId, byRarity = {}, { {}, {}, {}, {} }
for _, d in list do
	byId[d.id] = d
	table.insert(byRarity[d.rarity], d)
end

return { list = list, byId = byId, byRarity = byRarity }
