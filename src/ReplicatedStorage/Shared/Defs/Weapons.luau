--!nonstrict
-- Weapon definitions (OWNER: WEAPONS). All weapons fire on their own.
-- Top-level numbers mirror level 1. levels[n] (n = 1..8) holds the FULL numbers of that level plus `text` (card line).
-- Each row of a build{} table lists only what changes; the builder carries everything else forward.
--
-- Field meaning by pattern (seconds, studs, degrees):
--   nearest: damage cooldown range count speed          orbit: damage cooldown(per-enemy) radius count spin(rad/s) reach kb
--   cone: damage cooldown range angle kb                chain: damage cooldown range(hop) reach(first target) count(hits) bolts
--   zone: damage(per second) cooldown radius duration count reach slow
--   rang: damage cooldown range count width speed back(return damage multiplier)
--   beam: damage(per second) cooldown range duration sweep width(full) count
--   mine: damage cooldown radius count(max placed) drop(per cast) kb
--   summon: damage cooldown(per robot hit) count duration rest(respawn delay) speed kb
--   aura: damage cooldown radius slow                   bomb: damage cooldown radius count reach frag(fragments) kb
--   pierce: damage cooldown range count(pierce) width(full) shots kb
local function build(rows)
	local out, prev = {}, {}
	for n, row in rows do
		local t = table.clone(prev)
		for k, v in row do t[k] = v end
		t.level = n
		out[n] = t
		prev = t
	end
	return out
end

local list = {
	{ id = "snap_nailer", name = "딱총못", pattern = "nearest", desc = "가장 가까운 적에게 못을 쏜다",
		damage = 12, cooldown = 0.7, range = 60, count = 1,
		levels = build({
			{ damage = 12, cooldown = 0.7, range = 60, count = 1, speed = 150, text = "가장 가까운 적에게 못을 쏘고, 뒤에 있는 1기까지 꿰뚫는다" },
			{ damage = 14, text = "못 피해 12 → 14" },
			{ cooldown = 0.6, text = "더 빨리 쏜다 (0.7초 → 0.6초)" },
			{ count = 2, text = "못을 한 번에 2발 쏜다" },
			{ damage = 16, text = "못 피해 14 → 16, 뒤에 있는 2기까지 꿰뚫는다" },
			{ cooldown = 0.5, text = "더 빨리 쏜다 (0.6초 → 0.5초)" },
			{ count = 3, text = "못을 한 번에 3발 쏜다" },
			{ damage = 19, range = 70, text = "못 피해 16 → 19, 사거리 60 → 70, 뒤에 있는 4기까지 꿰뚫는다" },
		}) },
	{ id = "whirl_wrench", name = "빙글렌치", pattern = "orbit", desc = "렌치가 몸 주위를 돌며 때리고 밀친다",
		damage = 9, cooldown = 0.5, radius = 9, count = 2,
		levels = build({
			{ damage = 9, cooldown = 0.5, radius = 9, count = 2, spin = 3.2, reach = 2.2, kb = 3, text = "렌치 2개가 몸 주위를 돌며 때리고 밀친다" },
			{ damage = 11, text = "렌치 피해 9 → 11" },
			{ radius = 10, kb = 4, text = "회전 반경 9 → 10, 더 세게 밀친다" },
			{ count = 3, text = "렌치가 3개로 늘어난다" },
			{ damage = 13, text = "렌치 피해 11 → 13" },
			{ spin = 3.8, text = "렌치가 더 빨리 돈다" },
			{ count = 4, radius = 12, text = "렌치가 4개로 늘고 회전 반경 10 → 12" },
			{ damage = 15, cooldown = 0.42, text = "렌치 피해 13 → 15, 같은 적을 더 자주 때린다" },
		}) },
	{ id = "hot_torch", name = "후끈토치", pattern = "cone", desc = "바라보는 쪽으로 짧은 불길을 뿜는다",
		damage = 6, cooldown = 0.35, range = 16, angle = 60,
		levels = build({
			{ damage = 6, cooldown = 0.35, range = 16, angle = 60, kb = 0, text = "바라보는 쪽으로 짧은 불길을 뿜는다" },
			{ damage = 7, text = "불길 피해 6 → 7" },
			{ range = 18, text = "불길 길이 16 → 18" },
			{ angle = 80, text = "불길이 넓게 퍼진다 (60도 → 80도)" },
			{ damage = 8, text = "불길 피해 7 → 8" },
			{ cooldown = 0.32, text = "더 자주 태운다 (0.35초 → 0.32초)" },
			{ range = 22, angle = 95, text = "큰 불길: 길이 18 → 22, 각도 80도 → 95도" },
			{ damage = 10, text = "불길 피해 8 → 10" },
		}) },
	{ id = "zap_cable", name = "찌릿선", pattern = "chain", desc = "전류가 가까운 적들 사이를 옮겨 다닌다",
		damage = 16, cooldown = 1.4, range = 14, count = 4,
		levels = build({
			{ damage = 16, cooldown = 1.4, range = 14, reach = 32, count = 4, bolts = 1, text = "전류가 가까운 적 4기를 옮겨 다닌다" },
			{ damage = 18, text = "전류 피해 16 → 18" },
			{ range = 16, text = "옮겨 가는 거리 14 → 16" },
			{ count = 6, text = "전류가 적 6기까지 이어진다" },
			{ damage = 20, text = "전류 피해 18 → 20" },
			{ cooldown = 1.2, text = "더 자주 흐른다 (1.4초 → 1.2초)" },
			{ bolts = 2, text = "전류가 두 갈래로 뻗는다" },
			{ damage = 24, range = 18, text = "전류 피해 20 → 24, 옮겨 가는 거리 16 → 18" },
		}) },
	{ id = "sludge_can", name = "폐유통", pattern = "zone", desc = "던진 자리에 느려지는 기름 웅덩이를 만든다",
		damage = 10, cooldown = 4.0, radius = 8, duration = 3,
		levels = build({
			{ damage = 10, cooldown = 4.0, radius = 8, duration = 3, count = 1, reach = 38, slow = 0.65, text = "적이 느려지는 기름 웅덩이를 던진다" },
			{ damage = 11, text = "초당 피해 10 → 11" },
			{ duration = 3.5, text = "지속 시간 3초 → 3.5초" },
			{ radius = 10, text = "웅덩이가 커진다 (반경 8 → 10)" },
			{ damage = 12, text = "초당 피해 11 → 12" },
			{ slow = 0.5, text = "적을 더 느리게 한다 (속도 65% → 50%)" },
			{ count = 2, text = "기름통을 2개 던진다" },
			{ damage = 13, duration = 4, text = "초당 피해 12 → 13, 지속 시간 3.5초 → 4초" },
		}) },
	{ id = "homing_hubcap", name = "돌아온 바퀴덮개", pattern = "rang", desc = "날아갔다 돌아오며 두 번 때린다",
		damage = 13, cooldown = 1.8, range = 32, count = 1,
		levels = build({
			{ damage = 13, cooldown = 1.8, range = 32, count = 1, width = 2, speed = 48, back = 1, text = "날아갔다 돌아오며 두 번 때린다" },
			{ damage = 14, text = "바퀴덮개 피해 13 → 14" },
			{ range = 36, text = "날아가는 거리 32 → 36" },
			{ count = 2, text = "바퀴덮개를 2개 던진다" },
			{ back = 1.3, text = "돌아올 때 피해 +30%" },
			{ cooldown = 1.65, text = "더 자주 던진다 (1.8초 → 1.65초)" },
			{ count = 3, text = "바퀴덮개를 3개 던진다" },
			{ damage = 16, text = "바퀴덮개 피해 14 → 16" },
		}) },
	{ id = "redline_cutter", name = "빨간줄 절단기", pattern = "beam", desc = "광선을 켜고 천천히 훑는다",
		damage = 26, cooldown = 5.0, range = 40, duration = 2,
		levels = build({
			{ damage = 26, cooldown = 5.0, range = 40, duration = 2, sweep = 110, width = 2, count = 1, text = "광선을 켜고 앞쪽을 천천히 훑는다" },
			{ damage = 30, text = "초당 피해 26 → 30" },
			{ duration = 2.4, text = "지속 시간 2초 → 2.4초" },
			{ width = 4, text = "광선이 두 배로 굵어진다" },
			{ damage = 34, text = "초당 피해 30 → 34" },
			{ cooldown = 4.5, text = "더 자주 켜진다 (5초 → 4.5초)" },
			{ count = 2, text = "뒤쪽으로도 광선이 나간다" },
			{ damage = 38, range = 46, text = "초당 피해 34 → 38, 길이 40 → 46" },
		}) },
	{ id = "cooker_mine", name = "밟지마 밥솥", pattern = "mine", desc = "지나온 길에 떨어지고 적이 닿으면 터진다",
		damage = 30, cooldown = 2.5, radius = 9, count = 5,
		levels = build({
			{ damage = 30, cooldown = 2.5, radius = 9, count = 5, drop = 1, kb = 4, text = "지나온 길에 밥솥을 떨구고, 적이 닿으면 터진다" },
			{ damage = 34, text = "폭발 피해 30 → 34" },
			{ count = 7, text = "동시에 놓는 수 5 → 7" },
			{ radius = 11, text = "폭발이 커진다 (반경 9 → 11)" },
			{ damage = 38, text = "폭발 피해 34 → 38" },
			{ cooldown = 2.2, text = "더 자주 떨군다 (2.5초 → 2.2초)" },
			{ drop = 2, count = 10, text = "한 번에 2개씩 떨군다 (최대 10개)" },
			{ damage = 42, text = "폭발 피해 38 → 42" },
		}) },
	{ id = "rattlebuddy", name = "털털이", pattern = "summon", desc = "작은 청소 로봇이 적을 쫓아가 들이받는다",
		damage = 10, cooldown = 0.7, count = 2, duration = 12,
		levels = build({
			{ damage = 10, cooldown = 0.7, count = 2, duration = 12, rest = 2, speed = 28, kb = 2, text = "작은 청소 로봇 2기가 쫓아가 들이받는다. 주변 적까지 휘말린다" },
			{ damage = 12, text = "들이받는 피해 10 → 12" },
			{ duration = 16, text = "로봇 수명 12초 → 16초" },
			{ count = 3, text = "로봇이 3기로 늘어난다" },
			{ cooldown = 0.6, text = "더 자주 들이받는다 (0.7초 → 0.6초)" },
			{ damage = 14, text = "들이받는 피해 12 → 14" },
			{ count = 4, text = "로봇이 4기로 늘어난다" },
			{ damage = 17, cooldown = 0.5, text = "들이받는 피해 14 → 17, 더 자주 들이받는다 (0.6초 → 0.5초)" },
		}) },
	{ id = "hum_transformer", name = "웅웅 변압기", pattern = "aura", desc = "주변 적에게 짧은 간격으로 피해를 준다",
		damage = 5, cooldown = 0.5, radius = 10,
		levels = build({
			{ damage = 5, cooldown = 0.5, radius = 10, slow = 0.9, text = "주변 적에게 짧은 간격으로 피해를 준다" },
			{ damage = 6, text = "피해 5 → 6" },
			{ slow = 0.8, text = "주변 적을 더 느리게 한다 (속도 90% → 80%)" },
			{ radius = 12.5, text = "전기장이 커진다 (반경 10 → 12.5)" },
			{ damage = 7, text = "피해 6 → 7" },
			{ cooldown = 0.45, text = "더 자주 때린다 (0.5초 → 0.45초)" },
			{ radius = 15, slow = 0.7, text = "전기장이 더 커지고 적이 더 느려진다 (반경 15)" },
			{ damage = 8, text = "피해 7 → 8" },
		}) },
	{ id = "clatter_bomb", name = "와르르 깡통폭탄", pattern = "bomb", desc = "무리가 가장 많은 곳에 터지는 깡통을 던진다",
		damage = 28, cooldown = 3.2, radius = 10, count = 1,
		levels = build({
			{ damage = 28, cooldown = 3.2, radius = 10, count = 1, reach = 45, frag = 0, kb = 4, text = "무리가 가장 많은 곳에 터지는 깡통을 던진다" },
			{ damage = 31, text = "폭발 피해 28 → 31" },
			{ radius = 11, text = "폭발 반경 10 → 11" },
			{ count = 2, text = "깡통을 2개 던진다" },
			{ damage = 34, text = "폭발 피해 31 → 34" },
			{ cooldown = 3.0, text = "더 자주 던진다 (3.2초 → 3초)" },
			{ frag = 4, text = "터질 때 파편 4개가 흩어져 한 번 더 터진다" },
			{ damage = 38, text = "폭발 피해 34 → 38" },
		}) },
	{ id = "rebar_skewer", name = "철근 꼬치", pattern = "pierce", desc = "가장 튼튼한 적 쪽으로 철근을 꿰뚫어 쏜다",
		damage = 34, cooldown = 2.4, range = 70, count = 5,
		levels = build({
			{ damage = 34, cooldown = 2.4, range = 70, count = 5, width = 2, shots = 1, kb = 2, text = "가장 튼튼한 적 쪽으로 철근을 쏴 5기를 꿰뚫는다" },
			{ damage = 37, text = "철근 피해 34 → 37" },
			{ count = 7, text = "꿰뚫는 수 5 → 7" },
			{ width = 4, text = "철근이 두 배로 굵어진다" },
			{ damage = 40, text = "철근 피해 37 → 40" },
			{ cooldown = 2.1, text = "더 자주 쏜다 (2.4초 → 2.1초)" },
			{ shots = 2, text = "철근을 2개 쏜다" },
			{ damage = 44, text = "철근 피해 40 → 44" },
		}) },
}

local byId = {}
for _, d in list do byId[d.id] = d end

return { list = list, byId = byId }
