--!nonstrict
-- Playable salvagers. Skeleton by lead. OWNER: PLAYER (passives live in StatCalc / LevelUp).
-- unlockLevel is the account level that unlocks the character. moveSpeed is a multiplier on Config.MOVE.RUN_SPEED.
local list = {
	{ id = "duchil",   name = "못박이 두칠",        desc = "처음 하는 사람용. 5레벨마다 치명타 확률 +2%",       startWeapon = "snap_nailer",  hp = 100, moveSpeed = 1.00, armor = 0, unlockLevel = 1,  color = Color3.fromRGB(230, 170, 70) },
	{ id = "madam_gu", name = "불꽃손 마담 구",     desc = "파고드는 사람용. 가까운 적이 많을수록 피해 증가",   startWeapon = "hot_torch",    hp = 130, moveSpeed = 0.95, armor = 5, unlockLevel = 3,  color = Color3.fromRGB(230, 90, 60) },
	{ id = "bonggu",   name = "미끌이 봉구",        desc = "이동을 즐기는 사람용. 빠르게 움직일수록 피해 증가", startWeapon = "whirl_wrench", hp = 85,  moveSpeed = 1.10, armor = 0, unlockLevel = 6,  color = Color3.fromRGB(70, 170, 230), slideBonus = 0.15 },
	{ id = "nasami",   name = "꼬마 발명가 나사미", desc = "협동용. 소환물이 오래 가고 동료를 빨리 일으킨다",   startWeapon = "rattlebuddy",  hp = 90,  moveSpeed = 1.00, armor = 0, unlockLevel = 10, color = Color3.fromRGB(120, 210, 140), reviveSpeed = 0.30 },
}

-- passive: numbers read by StatCalc (static) and Run.PlayerState (dynamic, member.dynDamageMul)
local PASSIVES = {
	duchil = { critPer = 0.02, critEvery = 5 },                                     -- StatCalc
	madam_gu = { crowdRadius = 16, crowdPer = 5, crowdStep = 0.04, crowdMax = 0.24 }, -- PlayerState
	bonggu = { speedMax = 0.30, speedFull = 65 },                                    -- PlayerState: full bonus at this speed
	nasami = { summonDur = 0.25, summonEvery = 10, summonMax = 2 },                  -- StatCalc
}

local byId = {}
for _, d in list do
	d.passive = PASSIVES[d.id]
	byId[d.id] = d
end

return { list = list, byId = byId }
