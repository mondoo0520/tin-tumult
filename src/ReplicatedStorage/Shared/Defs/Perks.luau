--!nonstrict
-- Perks ("요령") as data plus the pure rules both sides use (owner: PERKS, contract 15.2).
-- Row: { id, name, desc, icon, rarity, order, bonus | side + account, char?, level? }
--   bonus    rank 1 values on StatCalc meta keys (cooldownMul: negative = faster)
--   account  rank 1 multipliers on what a finished run pays to the account; no combat effect
--   char     only works while that salvager is selected
--   level    learned at that account level; capsules hold it only after that, to raise its rank
-- Budget: any three rank-3 combat perks give at most +30% attack (damage / cooldown x crit x area), +30% toughness
-- (max hp x armor) and +30% for the two multiplied. Check every combination again after changing a number: cooldown
-- is worth more in a late run, where modules have already shortened it.
local Perks = {}

Perks.MAX_RANK = 3
Perks.RANK_MUL = { 1, 1.5, 2 }
Perks.SLOTS = { { level = 1 }, { level = 5 }, { level = 15 }, { pass = "pass_knack", side = true } }
Perks.CAPSULE = { cost = 250, odds = { common = 72, rare = 23, epic = 5 }, pity = 10, dupRefund = 100 }
Perks.RARITIES = { "common", "rare", "epic" }
Perks.RARITY_NAME = { common = "흔함", rare = "쓸만함", epic = "비법" }

local list = {}
local function add(rarity, id, name, icon, desc, fields)
	fields.id, fields.name, fields.icon, fields.desc, fields.rarity = id, name, icon, desc, rarity
	fields.order = #list + 1
	table.insert(list, fields)
end

-- combat, common (12) ---------------------------------------------------------------------------
add("common", "k_grip", "망치 고쳐 쥐기", "boost_valve", "자루 끝을 잡아야 제대로 들어간다", { bonus = { damageMul = 0.04 }, level = 2 })
add("common", "k_meal", "든든한 아침밥", "heart", "밥심으로 버티는 직업이다", { bonus = { maxHp = 6 }, level = 3 })
add("common", "k_shortcut", "지름길 꿰기", "greased_rollers", "고물상 골목은 눈 감고도 뛴다", { bonus = { moveSpeedMul = 0.02 }, level = 5 })
add("common", "k_ointment", "침 바르면 낫는다", "patch_kit", "의사는 말리지만 효과는 있다", { bonus = { regen = 0.2 }, level = 7 })
add("common", "k_sweep", "싹싹 긁어모으기", "horseshoe_magnet", "바닥에 떨어진 건 다 내 거", { bonus = { pickupRange = 2.5 }, level = 8 })
add("common", "k_notes", "어깨너머 공부", "teardown_manual", "출동 중에 더 빨리 배운다", { bonus = { xpMul = 0.04 }, level = 10 })
add("common", "k_snap", "손목 스냅", "hasty_spring", "힘 빼고 툭툭, 대신 빠르게", { bonus = { cooldownMul = -0.02 } })
add("common", "k_reach", "팔 쭉 뻗기", "loud_funnel", "한 뼘 차이가 크다", { bonus = { areaMul = 0.025 } })
add("common", "k_eye", "급소 보는 눈", "sharp_file", "나사 하나만 노리면 와르르", { bonus = { critChance = 0.02 } })
add("common", "k_layers", "옷 껴입기", "shield", "작업복 위에 작업복", { bonus = { armor = 2 } })
add("common", "k_linger", "끝까지 본전 뽑기", "clock", "꺼질 때까지 쓰는 게 예의다", { bonus = { durationMul = 0.04 } })
add("common", "k_change", "잔돈 챙기기", "bolt", "볼트도 모이면 한 주먹", { bonus = { boltMul = 0.06 } })

-- combat, useful (8) ----------------------------------------------------------------------------
add("rare", "r_waist", "허리로 치기", "rebar_skewer", "팔이 아니라 허리다, 허리", { bonus = { damageMul = 0.025, knockbackMul = 0.15 }, level = 14 })
add("rare", "r_tough", "맷집 자랑", "potlid_armor", "맞는 것도 기술이다", { bonus = { armor = 2, regen = 0.15 }, level = 17 })
add("rare", "r_hunch", "촉이 온다", "lucky_nut", "저 상자다, 저 상자가 맞다", { bonus = { luck = 9 }, level = 20 })
add("rare", "r_remote", "조수 부리기", "rattlebuddy", "시키는 것도 요령이다", { bonus = { summonDurMul = 0.15 }, level = 24 })
add("rare", "r_rhythm", "장단 맞추기", "hum_transformer", "쿵 할 때 짝 하면 다 밀려난다", { bonus = { areaMul = 0.02, knockbackMul = 0.10 } })
add("rare", "r_finish", "마무리 한 방", "snap_nailer", "끝은 확실하게", { bonus = { critChance = 0.02, critMul = 0.05 } })
add("rare", "r_legs", "날다람쥐 발", "coil_insoles", "고철 더미 위에서 자란 다리", { bonus = { moveSpeedMul = 0.02, jumpMul = 0.05 } })
add("rare", "r_crew", "어깨 빌려주기", "check", "혼자 퇴근하는 법은 없다", { bonus = { reviveSpeedMul = 0.15, regen = 0.2 } })

-- combat, secret (4): two strengths and a price ---------------------------------------------------
add("epic", "e_belly", "고철 뱃가죽", "skull", "든든한데 몸이 좀 무겁다", { bonus = { armor = 2.5, regen = 0.3, moveSpeedMul = -0.02 }, level = 28 })
add("epic", "e_overload", "과부하 운전", "zap_cable", "계기판 빨간불은 장식이다", { bonus = { damageMul = 0.055, critChance = 0.01, maxHp = -8 } })
add("epic", "e_twojobs", "두 탕 뛰기", "twin_splitter", "두 배로 바쁘니 밥 먹을 틈이 없다", { bonus = { cooldownMul = -0.03, moveSpeedMul = 0.03, maxHp = -6 } })
add("epic", "e_rooftop", "옥상 사람", "trail", "땅에 발 붙이고는 못 산다", { bonus = { extraJumps = 1, jumpMul = 0.05, maxHp = -5 } })

-- side jobs (4): no combat effect, fit any slot ----------------------------------------------------
add("common", "s_diary", "작업 일지 쓰기", "xp", "하루를 적어 두면 몸이 기억한다", { side = true, account = { xp = 1.06 }, level = 12 })
add("common", "s_sorting", "분리수거 부업", "scrap", "퇴근길에 캔 몇 개 더", { side = true, account = { scrap = 1.06 } })
add("rare", "s_market", "고물 시세 보기", "cart", "오를 때 팔면 된다", { side = true, account = { scrap = 1.12 } })
add("rare", "s_school", "야간 학교", "title", "낮에는 고철, 밤에는 칠판", { side = true, account = { xp = 1.12 } })

-- one per salvager (4) ----------------------------------------------------------------------------
add("rare", "c_duchil", "못 두 개 물기", "duchil", "입에 물고 있으면 손이 빈다", { char = "duchil", bonus = { damageMul = 0.02, critChance = 0.02 }, level = 4 })
add("rare", "c_madam_gu", "불 앞에 바짝", "madam_gu", "뜨거워야 일이 된다", { char = "madam_gu", bonus = { areaMul = 0.03, armor = 2 }, level = 6 })
add("rare", "c_bonggu", "물 찬 작업화", "bonggu", "미끄러지는 김에 더 멀리", { char = "bonggu", bonus = { moveSpeedMul = 0.03, jumpMul = 0.05 }, level = 9 })
add("rare", "c_nasami", "태엽 더 감기", "nasami", "한 바퀴만 더, 딱 한 바퀴만", { char = "nasami", bonus = { summonDurMul = 0.12, reviveSpeedMul = 0.10 }, level = 13 })

Perks.list = list
Perks.byId = {}
for _, d in list do Perks.byId[d.id] = d end

local function rankMul(rank): number
	return Perks.RANK_MUL[math.clamp(math.floor(tonumber(rank) or 1), 1, Perks.MAX_RANK)]
end

-- Total run bonus at a rank. Empty for side jobs. Extra jumps only come whole.
function Perks.bonusOf(def, rank: number): { [string]: number }
	local k, out = rankMul(rank), {}
	for key, v in def.bonus or {} do
		out[key] = key == "extraJumps" and math.floor(v * k) or v * k
	end
	return out
end

-- Account multipliers at a rank: 1 + (rank 1 value - 1) * RANK_MUL. Empty for combat perks.
function Perks.accountOf(def, rank: number): { [string]: number }
	local k, out = rankMul(rank), {}
	for key, v in def.account or {} do out[key] = 1 + (v - 1) * k end
	return out
end

-- owned = { [id] = rank } everywhere below.
-- Level-track perks are not handed out early, but once learned a capsule can raise them like any other.
function Perks.inCapsule(def, owned): boolean
	return not def.level or owned[def.id] ~= nil
end

-- What a capsule can hold for this player, by rarity. Every entry of one rarity is equally likely.
function Perks.poolFor(owned): { [string]: { any } }
	local pool = {}
	for _, rarity in Perks.RARITIES do pool[rarity] = {} end
	for _, d in list do
		if Perks.inCapsule(d, owned) then table.insert(pool[d.rarity], d) end
	end
	return pool
end

-- Players who may not use paid random items get this perk instead of a roll: the first one still missing,
-- then the lowest rank, both in list order.
function Perks.nextFixed(owned)
	local best
	for _, d in list do
		if Perks.inCapsule(d, owned) and (not best or (owned[d.id] or 0) < (owned[best.id] or 0)) then best = d end
	end
	return best
end

-- Odds in % for draw number n (1-based): every `pity`-th draw leaves out the lowest rarity. With a pool, the
-- share of a rarity that has nothing in it goes to the nearest one that does (the higher one on a tie).
function Perks.oddsAt(n: number, pool): { [string]: number }
	local odds = table.clone(Perks.CAPSULE.odds)
	if n % Perks.CAPSULE.pity == 0 then
		local rest = 100 - odds.common
		odds.common = 0
		odds.rare, odds.epic = odds.rare / rest * 100, odds.epic / rest * 100
	end
	if pool then
		local names = Perks.RARITIES
		for i, rarity in names do
			if #pool[rarity] == 0 then
				for step = 1, #names - 1 do
					local up, down = names[i + step], names[i - step]
					local to = up and #pool[up] > 0 and up or down and #pool[down] > 0 and down
					if to then
						odds[to] += odds[rarity]
						break
					end
				end
				odds[rarity] = 0
			end
		end
	end
	return odds
end

-- May a pick ticket be spent on this perk? owned = { [id] = rank }.
-- Missing ones first; once nothing is missing, one more rank on any that is not at the top.
function Perks.canPick(def, owned): boolean
	if not def or def.rarity == "epic" or def.char then return false end
	if not owned[def.id] then return true end
	if owned[def.id] >= Perks.MAX_RANK then return false end
	for _, d in list do
		if d.rarity ~= "epic" and not d.char and not owned[d.id] then return false end
	end
	return true
end

-- text --------------------------------------------------------------------------------------------
local STAT_TEXT = {
	{ "damageMul", "피해", 100, "%" }, { "cooldownMul", "재사용 대기", 100, "%" }, { "areaMul", "범위", 100, "%" },
	{ "durationMul", "지속 시간", 100, "%" }, { "critChance", "치명타 확률", 100, "%" }, { "critMul", "치명타 피해", 100, "%" },
	{ "maxHp", "최대 체력", 1, "" }, { "armor", "방어", 1, "" }, { "regen", "초당 회복", 1, "" },
	{ "moveSpeedMul", "이동 속도", 100, "%" }, { "jumpMul", "점프 높이", 100, "%" }, { "extraJumps", "공중 점프", 1, "" },
	{ "pickupRange", "줍기 범위", 1, "" }, { "luck", "행운", 1, "" }, { "xpMul", "출동 중 경험치", 100, "%" },
	{ "boltMul", "볼트", 100, "%" }, { "knockbackMul", "밀치기", 100, "%" }, { "summonDurMul", "소환 지속", 100, "%" },
	{ "reviveSpeedMul", "일으키는 속도", 100, "%" },
}
local ACCOUNT_TEXT = { { "scrap", "출동 고철" }, { "xp", "계정 경험치" } }

local function trim(v: number): string
	return ((("%.2f"):format(v)):gsub("0+$", ""):gsub("%.$", ""))
end

-- e.g. "피해 +7%, 최대 체력 -8"
function Perks.effectText(def, rank: number): string
	local parts, bonus, account = {}, Perks.bonusOf(def, rank), Perks.accountOf(def, rank)
	for _, s in STAT_TEXT do
		local v = bonus[s[1]]
		if v then table.insert(parts, ("%s %s%s%s"):format(s[2], v > 0 and "+" or "", trim(v * s[3]), s[4])) end
	end
	for _, s in ACCOUNT_TEXT do
		if account[s[1]] then table.insert(parts, ("%s ×%s"):format(s[2], trim(account[s[1]]))) end
	end
	return table.concat(parts, ", ")
end

return Perks
