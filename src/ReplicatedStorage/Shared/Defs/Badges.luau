--!nonstrict
-- Badges (owner: SOCIAL, contract 15.4). id = badge id from the Creator Dashboard; 0 = not created yet.
-- While an id is 0 nothing is awarded and nothing is remembered, so players who already qualify by their
-- profile (runs, clears, level, streak) still get the badge after the id is filled in.
-- name and desc are the texts to use when the badge is created on the website.
local Badges = {}

Badges.list = {
	{ key = "first_run", id = 4009565012807785, name = "첫 출근", desc = "처음으로 고물장에 출동했다" },
	{ key = "first_clear", id = 347043936452587, name = "정규 작업 완료", desc = "처음으로 12분 정규 작업을 끝까지 버텼다" },
	{ key = "kills_1000", id = 2458989048894268, name = "고철 천 개", desc = "한 판에서 혼자 깡통 1,000대를 부쉈다" },
	{ key = "level_10", id = 3972971755316146, name = "손에 익은 일", desc = "계정 레벨 10에 올랐다" },
	{ key = "level_25", id = 2197851487572224, name = "고물장 터줏대감", desc = "계정 레벨 25에 올랐다" },
	{ key = "streak_7", id = 4236498168386326, name = "일주일 개근", desc = "7일 연속으로 출근 도장을 찍었다" },
	{ key = "coop_clear", id = 814037647563362, name = "손발이 척척", desc = "협동으로 정규 작업을 끝까지 버텼다" },
	{ key = "friend_run", id = 4192496382535503, name = "의리로 뭉친 사이", desc = "친구와 함께 1분 넘게 작업했다" },
}

Badges.byKey = {}
for _, def in Badges.list do
	Badges.byKey[def.key] = def
end

return Badges
