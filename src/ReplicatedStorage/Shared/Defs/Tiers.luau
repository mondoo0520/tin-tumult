--!nonstrict
-- Difficulty tiers (contract section 16). The player picks one in the lobby; a party runs on its leader's.
-- add   = extra difficulty at 0:00, late = at the end of the regular run and after; a straight line in between.
--         Enemy hp, damage and spawn counts are multiplied by 1 + that number. It leans on the opening because
--         that is what is too easy for a good player; the regular curve is steep enough by itself later on.
-- early = optional extra for the opening only: `dmg` is added to the contact damage multiplier as a share and `crowd`
--         to spawn counts, in full until second `hold`, then a straight line down to nothing at second `fade`.
-- pay   = multiplier on scrap and account XP at payout, under Progression's common cap
-- needs = id of the tier that must be cleared once first (0 = open from the start)
local rgb = Color3.fromRGB

local Tiers = {}

Tiers.list = {
	{ id = 1, name = "보통", add = 0, late = 0, pay = 1, needs = 0, color = rgb(138, 210, 88),
		early = { dmg = 0.45, crowd = 0.3, hold = 180, fade = 240 },
		desc = "처음 온 고물상도 해 볼 만한 평소 작업량" },
	{ id = 2, name = "매운맛", add = 0.7, late = 0.04, pay = 1.25, needs = 0, color = rgb(255, 142, 32),
		desc = "깡통들이 단단하고 사납다. 피하는 데 자신 있다면" },
	{ id = 3, name = "지옥", add = 0.8, late = 0.3, pay = 1.6, needs = 2, color = rgb(235, 66, 50),
		desc = "요령과 작업대를 다 갖춰도 퇴근이 어렵다" },
}

Tiers.byId = {}
for _, def in Tiers.list do
	Tiers.byId[def.id] = def
end

-- Never nil: anything unknown is the first tier.
function Tiers.get(id)
	return Tiers.byId[id] or Tiers.list[1]
end

-- Extra difficulty of a tier `frac` (0..1) of the way through the regular run.
function Tiers.addAt(def, frac: number): number
	return def.add + (def.late - def.add) * math.clamp(frac, 0, 1)
end

-- Share of the `early` extra still in force at run second `t` (0..1).
function Tiers.earlyShare(def, t: number): number
	local e = def.early
	if not e then return 0 end
	return math.clamp((e.fade - t) / (e.fade - e.hold), 0, 1)
end

function Tiers.unlocked(id, cleared: number): boolean
	local def = Tiers.byId[id]
	return def ~= nil and cleared >= def.needs
end

return Tiers
