--!nonstrict
-- Shop catalog as data (owner: lead). Prices and contents follow docs/research/05_monetization.md
-- (section 7: Robux prices are set from a survey of live base prices in 43 Roblox games).
-- Robux never buys in-run power: passes and products only speed up account progress, raise lounge and
-- check-in rewards, or are cosmetic. Scrap bought with Robux goes to profile.shopScrap, which only this
-- shop accepts (never the workbench). No paid random items: every row gives exactly what it says.
-- kind + currency pairs: pass+robux, product+robux, cosmetic+scrap, ticket+scrap.
-- assetId is the game pass / developer product id on Roblox; 0 until the place is published and the
-- product exists. `price` for Robux rows is the base price and only a fallback for display: the screen
-- shows the live price from MarketplaceService once assetId is set (managed/regional pricing).
-- hidden = true: not sold in any tab, only granted (set pieces, pass rewards). from = id of the giver.
local Shop = {}

Shop.SLOTS = { "trail", "aura", "title", "nameColor" }
Shop.SLOT_NAME = { trail = "꼬리", aura = "오라", title = "칭호", nameColor = "이름 색" }
Shop.MUL_CAP = 3            -- total multiplier per perk after all sources are multiplied
Shop.PREMIUM = {}           -- no perks for Roblox Plus / Premium members in v1 (paying must not widen the gap)

local rgb = Color3.fromRGB
local list = {}
local order = 0
local function add(item)
	order += 10
	item.order = order
	table.insert(list, item)
end

-- game passes (robux) ---------------------------------------------------------------------------
add({ id = "pass_scrap2", kind = "pass", currency = "robux", price = 299, assetId = 2134744636, icon = "scrap",
	name = "두 배 고철 자루", desc = "출동에서 버는 고철이 계속 두 배", perks = { scrapMul = 2 } })
add({ id = "pass_xp2", kind = "pass", currency = "robux", price = 249, assetId = 2134834770, icon = "xp",
	name = "숙련공 수첩", desc = "출동에서 얻는 계정 경험치가 계속 두 배", perks = { xpMul = 2 } })
add({ id = "pass_vip", kind = "pass", currency = "robux", price = 399, assetId = 2134886519, icon = "vip",
	name = "매점 단골증", desc = "고철 1.25배, 쉼터 수당과 한도 1.25배, 출근 도장 1.2배, 금빛 단골 표시와 칭호",
	perks = { scrapMul = 1.25, afkMul = 1.25, afkCapMul = 1.25, dailyMul = 1.2, vip = true }, grants = { items = { "t_regular" } } })
add({ id = "pass_stove", kind = "pass", currency = "robux", price = 149, assetId = 2134311870, icon = "stove",
	name = "난로 앞 지정석", desc = "난로 쉼터 하루 한도가 두 배 (쌓이는 속도는 그대로)", perks = { afkCapMul = 2 } })
add({ id = "pass_neon", kind = "pass", currency = "robux", price = 199, assetId = 2134271893, icon = "star", tint = rgb(255, 90, 210),
	name = "네온 간판 세트", desc = "꾸미기 4종: 네온 꼬리, 네온 고리, 네온 이름 색, 칭호",
	grants = { items = { "tr_neon", "au_neon", "nc_neon", "t_neon" } } })
add({ id = "pass_furnace", kind = "pass", currency = "robux", price = 349, assetId = 2134393433, icon = "crown", tint = rgb(255, 140, 60),
	name = "용광로 세트", desc = "꾸미기 4종: 쇳물 꼬리, 불티 오라, 쇳물 이름 색, 칭호",
	grants = { items = { "tr_furnace", "au_furnace", "nc_furnace", "t_furnace" } } })

add({ id = "pass_knack", kind = "pass", currency = "robux", price = 249, assetId = 2134449406, icon = "star",
	name = "요령 가방", desc = "요령 칸 2번·3번을 레벨과 상관없이 바로 열고, 부업 요령 전용 4번 칸이 생긴다" })

-- developer products (robux) ---------------------------------------------------------------------
-- once = true: one purchase per account (profile.owned[id] marks it). A developer product, not a pass,
-- because it gives saved goods (Roblox advises against putting currency in a pass).
add({ id = "prod_starter", kind = "product", currency = "robux", price = 49, assetId = 3754786215, icon = "gift", once = true,
	name = "신입 보급 상자", desc = "계정당 한 번: 매점 전용 고철 600, 야근 식권 3장, 안전조끼 꼬리",
	grants = { shopScrap = 600, tickets = { tk_lunch = 3 }, items = { "tr_newbie" } } })
add({ id = "prod_scrap_s", kind = "product", currency = "robux", price = 49, assetId = 3754786410, icon = "scrap",
	name = "고철 한 봉지", desc = "매점 전용 고철 500 (작업대에는 쓸 수 없음)", grants = { shopScrap = 500 } })
add({ id = "prod_scrap_m", kind = "product", currency = "robux", price = 149, assetId = 3754786413, icon = "cart",
	name = "고철 한 수레", desc = "매점 전용 고철 1,650 (작업대에는 쓸 수 없음)", grants = { shopScrap = 1650 } })
add({ id = "prod_scrap_l", kind = "product", currency = "robux", price = 399, assetId = 3754786417, icon = "cart", tint = rgb(255, 205, 80),
	name = "고철 한 트럭", desc = "매점 전용 고철 4,800 (작업대에는 쓸 수 없음)", grants = { shopScrap = 4800 } })
add({ id = "prod_rush", kind = "product", currency = "robux", price = 79, assetId = 3754786428, icon = "ticket", tint = rgb(255, 120, 60),
	name = "특근 식권", desc = "다섯 판 동안 고철과 계정 경험치 두 배 (보관함에서 사용)", grants = { tickets = { tk_rush = 1 } } })

-- sellIf = "pick": only sold while the player still has a perk the ticket can teach or raise
add({ id = "prod_pick", kind = "product", currency = "robux", price = 99, assetId = 3754786436, icon = "check", sellIf = "pick",
	name = "요령 선택권", desc = "아직 없는 요령 하나를 직접 골라 배운다 (비법 등급 제외, 요령 수첩에서 사용)", grants = { tickets = { tk_pick = 1 } } })

-- tickets (scrap) -------------------------------------------------------------------------------
-- use = "Perks": not a run boost. The shop never activates it; the perk book (contract 15.2) spends it.
add({ id = "tk_pick", kind = "ticket", currency = "scrap", price = 0, hidden = true, from = "prod_pick", use = "Perks", icon = "check",
	name = "요령 선택권", desc = "요령 수첩에서 원하는 요령 하나와 바꾼다" })
add({ id = "tk_capsule", kind = "ticket", currency = "scrap", price = 0, hidden = true, from = "daily", use = "Perks", icon = "gift",
	name = "요령 캡슐", desc = "요령 수첩에서 열면 요령 하나를 배운다" })
-- Scrap-bought tickets boost account XP only, so a ticket can never pay for itself in scrap.
add({ id = "tk_lunch", kind = "ticket", currency = "scrap", price = 40, runs = 1, icon = "ticket", tint = rgb(120, 200, 140),
	name = "야근 식권", desc = "한 판 동안 계정 경험치 1.5배", perks = { xpMul = 1.5 } })
add({ id = "tk_manual", kind = "ticket", currency = "scrap", price = 60, runs = 1, icon = "ticket", tint = rgb(110, 170, 255),
	name = "기술 교본", desc = "한 판 동안 계정 경험치 2배", perks = { xpMul = 2 } })
add({ id = "tk_rush", kind = "ticket", currency = "scrap", price = 0, runs = 5, hidden = true, from = "prod_rush", icon = "ticket", tint = rgb(255, 120, 60),
	name = "특근 식권", desc = "다섯 판 동안 고철과 계정 경험치 2배", perks = { scrapMul = 2, xpMul = 2 } })

-- cosmetics (scrap) -----------------------------------------------------------------------------
add({ id = "tr_rust", kind = "cosmetic", currency = "scrap", price = 150, slot = "trail", icon = "trail", tint = rgb(150, 72, 40),
	name = "녹가루 꼬리", desc = "지나간 자리에 녹이 폴폴",
	style = { color = rgb(150, 72, 40), color2 = rgb(96, 48, 30), width = 1.0, life = 0.3 } })
add({ id = "tr_weld", kind = "cosmetic", currency = "scrap", price = 450, slot = "trail", icon = "trail", tint = rgb(255, 180, 60),
	name = "용접 불꽃 꼬리", desc = "발꿈치에서 불티가 튄다",
	style = { color = rgb(255, 220, 90), color2 = rgb(255, 120, 30), width = 1.3, life = 0.45, glow = true } })
add({ id = "tr_oil", kind = "cosmetic", currency = "scrap", price = 1000, slot = "trail", icon = "trail", tint = rgb(150, 110, 255),
	name = "기름 무지개 꼬리", desc = "웅덩이 기름처럼 일렁인다",
	style = { color = rgb(170, 90, 255), color2 = rgb(60, 220, 200), width = 1.5, life = 0.6, glow = true } })
add({ id = "au_magnet", kind = "cosmetic", currency = "scrap", price = 700, slot = "aura", icon = "aura", tint = rgb(120, 140, 165),
	name = "자석 먼지 고리", desc = "쇳가루가 발밑을 빙빙 돈다", style = { color = rgb(120, 140, 165), kind = "ring" } })
add({ id = "au_smoke", kind = "cosmetic", currency = "scrap", price = 1200, slot = "aura", icon = "aura", tint = rgb(110, 112, 120),
	name = "과열 연기", desc = "너무 열심히 일한 흔적", style = { color = rgb(70, 72, 78), kind = "smoke" } })
add({ id = "t_screw", kind = "cosmetic", currency = "scrap", price = 100, slot = "title", icon = "title", tint = rgb(170, 170, 170),
	name = "칭호: 나사 빠진 신입", desc = "어딘가 하나 헐겁다", style = { text = "나사 빠진 신입", color = rgb(170, 170, 170) } })
add({ id = "t_sort", kind = "cosmetic", currency = "scrap", price = 300, slot = "title", icon = "title", tint = rgb(110, 200, 110),
	name = "칭호: 분리수거 장인", desc = "캔은 캔끼리", style = { text = "분리수거 장인", color = rgb(110, 200, 110) } })
add({ id = "t_night", kind = "cosmetic", currency = "scrap", price = 600, slot = "title", minLevel = 10, icon = "title", tint = rgb(120, 190, 255),
	name = "칭호: 야간반장", desc = "밤에도 눈이 반짝", style = { text = "야간반장", color = rgb(120, 190, 255) } })
add({ id = "t_king", kind = "cosmetic", currency = "scrap", price = 2500, slot = "title", minLevel = 25, icon = "title", tint = rgb(255, 205, 80),
	name = "칭호: 고철왕", desc = "이 동네 고철은 다 내 거", style = { text = "고철왕", color = rgb(255, 205, 80) } })
add({ id = "nc_rust", kind = "cosmetic", currency = "scrap", price = 150, slot = "nameColor", icon = "namecolor", tint = rgb(176, 92, 56),
	name = "녹빛 이름", desc = "오래된 간판 색", style = { color = rgb(176, 92, 56) } })
add({ id = "nc_copper", kind = "cosmetic", currency = "scrap", price = 350, slot = "nameColor", icon = "namecolor", tint = rgb(70, 190, 170),
	name = "구리녹 이름", desc = "푸르스름한 멋", style = { color = rgb(70, 190, 170) } })
add({ id = "nc_brass", kind = "cosmetic", currency = "scrap", price = 900, slot = "nameColor", icon = "namecolor", tint = rgb(230, 190, 80),
	name = "놋쇠 이름", desc = "잘 닦은 놋쇠처럼 번쩍", style = { color = rgb(230, 190, 80), color2 = rgb(150, 100, 50) } })

-- granted only (not sold in a tab) --------------------------------------------------------------
add({ id = "t_regular", kind = "cosmetic", currency = "scrap", price = 0, slot = "title", hidden = true, from = "pass_vip", icon = "title", tint = rgb(255, 205, 80),
	name = "칭호: 단골손님", desc = "매점 단골증 주인만 받는다", style = { text = "단골손님", color = rgb(255, 205, 80) } })
add({ id = "tr_newbie", kind = "cosmetic", currency = "scrap", price = 0, slot = "trail", hidden = true, from = "prod_starter", icon = "trail", tint = rgb(200, 255, 60),
	name = "안전조끼 꼬리", desc = "신입 보급 상자에 들어 있다",
	style = { color = rgb(200, 255, 60), color2 = rgb(255, 255, 180), width = 1.0, life = 0.35 } })
add({ id = "tr_neon", kind = "cosmetic", currency = "scrap", price = 0, slot = "trail", hidden = true, from = "pass_neon", icon = "trail", tint = rgb(255, 90, 210),
	name = "네온 꼬리", desc = "네온 간판 세트", style = { color = rgb(255, 60, 200), color2 = rgb(60, 230, 255), width = 1.6, life = 0.6, glow = true } })
add({ id = "au_neon", kind = "cosmetic", currency = "scrap", price = 0, slot = "aura", hidden = true, from = "pass_neon", icon = "aura", tint = rgb(255, 90, 210),
	name = "네온 고리", desc = "네온 간판 세트", style = { color = rgb(255, 60, 200), color2 = rgb(60, 230, 255), kind = "ring" } })
add({ id = "nc_neon", kind = "cosmetic", currency = "scrap", price = 0, slot = "nameColor", hidden = true, from = "pass_neon", icon = "namecolor", tint = rgb(255, 90, 210),
	name = "네온 이름", desc = "네온 간판 세트", style = { color = rgb(255, 90, 210), color2 = rgb(80, 230, 255) } })
add({ id = "t_neon", kind = "cosmetic", currency = "scrap", price = 0, slot = "title", hidden = true, from = "pass_neon", icon = "title", tint = rgb(255, 90, 210),
	name = "칭호: 깜빡이는 간판", desc = "네온 간판 세트", style = { text = "깜빡이는 간판", color = rgb(255, 90, 210) } })
add({ id = "tr_furnace", kind = "cosmetic", currency = "scrap", price = 0, slot = "trail", hidden = true, from = "pass_furnace", icon = "trail", tint = rgb(255, 140, 60),
	name = "쇳물 꼬리", desc = "용광로 세트", style = { color = rgb(255, 190, 80), color2 = rgb(220, 50, 20), width = 1.7, life = 0.55, glow = true } })
add({ id = "au_furnace", kind = "cosmetic", currency = "scrap", price = 0, slot = "aura", hidden = true, from = "pass_furnace", icon = "aura", tint = rgb(255, 140, 60),
	name = "불티 오라", desc = "용광로 세트", style = { color = rgb(255, 150, 50), color2 = rgb(255, 220, 120), kind = "sparks" } })
add({ id = "nc_furnace", kind = "cosmetic", currency = "scrap", price = 0, slot = "nameColor", hidden = true, from = "pass_furnace", icon = "namecolor", tint = rgb(255, 140, 60),
	name = "쇳물 이름", desc = "용광로 세트", style = { color = rgb(255, 210, 110), color2 = rgb(235, 70, 30) } })
add({ id = "t_furnace", kind = "cosmetic", currency = "scrap", price = 0, slot = "title", hidden = true, from = "pass_furnace", icon = "title", tint = rgb(255, 140, 60),
	name = "칭호: 쇳물 장인", desc = "용광로 세트", style = { text = "쇳물 장인", color = rgb(255, 140, 60) } })
add({ id = "t_perfect", kind = "cosmetic", currency = "scrap", price = 0, slot = "title", hidden = true, from = "daily", icon = "title", tint = rgb(130, 220, 200),
	name = "칭호: 개근상", desc = "출근 도장 28번을 찍으면 받는다", style = { text = "개근상", color = rgb(130, 220, 200) } })

Shop.list = list
Shop.byId = {}
for _, item in list do
	Shop.byId[item.id] = item
end

return Shop
