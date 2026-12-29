--!nonstrict
-- Permanent workbench upgrades bought with scrap (owner: DATA). Pure data; both sides read it.
-- Row fields:
--   id, name, desc, color, maxRank
--   stat, perRank      StatBlock key and the additive amount each rank grants
--   costs[n]           scrap to go from rank n-1 to rank n (n = 1..maxRank)
--   costAt(rank)       scrap to buy the NEXT rank when you own `rank` (0..maxRank); nil when maxed
--   valueText(rank)    total effect at `rank`, ready to show, e.g. "피해 +6%"
local COSTS = { 40, 80, 140, 220, 320 } -- 800 scrap per row; about 5 clears

local function percent(label)
	return function(v) return ("%s +%d%%"):format(label, math.round(v * 100)) end
end
local function flat(label, fmt)
	return function(v) return label .. " +" .. (fmt or "%d"):format(v) end
end

local list = {
	{ id = "heavy_handle", name = "묵직한 망치자루", desc = "모든 무기의 피해가 늘어난다",
		stat = "damageMul", perRank = 0.02, text = percent("피해"), color = Color3.fromRGB(226, 92, 62) },
	{ id = "thick_overalls", name = "두꺼운 작업복", desc = "최대 체력이 늘어난다",
		stat = "maxHp", perRank = 4, text = flat("최대 체력"), color = Color3.fromRGB(94, 178, 92) },
	{ id = "iron_apron", name = "철판 앞치마", desc = "받는 피해가 줄어든다",
		stat = "armor", perRank = 1, text = flat("방어"), color = Color3.fromRGB(132, 148, 166) },
	{ id = "warm_lunchbox", name = "보온 도시락", desc = "체력이 조금씩 저절로 찬다",
		stat = "regen", perRank = 0.1, text = flat("초당 회복", "%.1f"), color = Color3.fromRGB(240, 164, 74) },
	{ id = "new_boots", name = "새 작업화", desc = "더 빨리 달린다",
		stat = "moveSpeedMul", perRank = 0.01, text = percent("이동 속도"), color = Color3.fromRGB(74, 160, 222) },
	{ id = "long_tongs", name = "긴 집게", desc = "더 먼 곳의 물건을 끌어온다",
		stat = "pickupRange", perRank = 1, text = flat("줍기 범위"), color = Color3.fromRGB(196, 110, 214) },
	{ id = "worn_notebook", name = "손때 묻은 장부", desc = "런 안에서 얻는 경험치가 늘어난다",
		stat = "xpMul", perRank = 0.02, text = percent("경험치"), color = Color3.fromRGB(242, 206, 76) },
	{ id = "rusty_charm", name = "녹슨 행운 부적", desc = "좋은 카드와 물건이 더 잘 나온다",
		stat = "luck", perRank = 4, text = flat("행운"), color = Color3.fromRGB(72, 190, 170) },
}

local byId = {}
for _, d in list do
	d.costs = COSTS
	d.maxRank = #COSTS
	d.costAt = function(rank: number): number?
		return d.costs[rank + 1]
	end
	d.valueText = function(rank: number): string
		return d.text(d.perRank * rank)
	end
	byId[d.id] = d
end

return { list = list, byId = byId }
