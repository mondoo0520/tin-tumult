--!nonstrict
-- The game's own settings as data (owner: SETTINGS, contract 15.3). Server and client share clean().
-- kind: "slider" { min, max, step, unit = "x"|"%"|"deg" } / "toggle" / "choice" { choices = { { value =, text = } } }
-- touch = false: the setting does nothing on a touch screen, so the panel hides it there.
local Settings = {}

Settings.GROUPS = { "조작", "소리", "화면", "편의" }

Settings.list = {
	{ id = "mouseSens", group = "조작", kind = "slider", name = "마우스 감도", desc = "로블록스 감도 위에 곱해진다", default = 1, min = 0.2, max = 3, step = 0.05, unit = "x", touch = false },
	{ id = "padSens", group = "조작", kind = "slider", name = "패드 감도", desc = "오른쪽 스틱으로 둘러보는 속도", default = 1, min = 0.2, max = 3, step = 0.05, unit = "x", touch = false },
	{ id = "invertY", group = "조작", kind = "toggle", name = "위아래 뒤집기", desc = "시점의 위아래 방향을 반대로", default = false, touch = false },

	{ id = "volMaster", group = "소리", kind = "slider", name = "전체 소리", desc = "음악과 효과음을 한꺼번에", default = 1, min = 0, max = 1, step = 0.05, unit = "%" },
	{ id = "volMusic", group = "소리", kind = "slider", name = "음악", desc = "로비와 작업장 배경 음악", default = 1, min = 0, max = 1, step = 0.05, unit = "%" },
	{ id = "volSfx", group = "소리", kind = "slider", name = "효과음", desc = "타격, 줍기, 버튼 소리", default = 1, min = 0, max = 1, step = 0.05, unit = "%" },

	{ id = "fov", group = "화면", kind = "slider", name = "시야각", desc = "클수록 넓게 보인다", default = 70, min = 60, max = 100, step = 1, unit = "deg" },
	{ id = "camDist", group = "화면", kind = "slider", name = "카메라 거리", desc = "캐릭터와 카메라 사이", default = 1, min = 0.7, max = 1.5, step = 0.05, unit = "x", touch = false },
	{ id = "uiScale", group = "화면", kind = "choice", name = "UI 크기", desc = "창은 화면을 넘지 않을 만큼만 커진다", default = 1, choices = {
		{ value = 0.8, text = "80%" }, { value = 0.9, text = "90%" }, { value = 1, text = "100%" }, { value = 1.1, text = "110%" }, { value = 1.2, text = "120%" }, { value = 1.3, text = "130%" },
	} },
	{ id = "quality", group = "화면", kind = "choice", name = "그래픽 품질", desc = "적과 효과를 얼마나 자세히 그릴지", default = "auto", choices = {
		{ value = "auto", text = "자동" }, { value = "low", text = "낮음" }, { value = "mid", text = "보통" }, { value = "high", text = "높음" },
	} },
	{ id = "speedFx", group = "화면", kind = "toggle", name = "속도 연출", desc = "빨리 달리면 시야가 넓어지고 바람이 인다", default = true },
	{ id = "dmgNumbers", group = "화면", kind = "toggle", name = "피해 숫자", desc = "때릴 때 튀어나오는 숫자", default = true },

	{ id = "shake", group = "편의", kind = "slider", name = "화면 흔들림", desc = "0%면 흔들리지 않는다", default = 1, min = 0, max = 1, step = 0.1, unit = "%" },
	{ id = "flash", group = "편의", kind = "choice", name = "번쩍임", desc = "폭발과 전기 효과를 눈이 편하게", default = "full", choices = {
		{ value = "full", text = "그대로" }, { value = "less", text = "줄이기" },
	} },
}

Settings.byId = {}
for i, def in Settings.list do
	def.order = i
	Settings.byId[def.id] = def
end

-- The value as it may be stored (sliders snap to their step), or nil when it is not acceptable.
function Settings.clean(id, value)
	local def = type(id) == "string" and Settings.byId[id]
	if not def then return nil end
	if def.kind == "toggle" then
		return if type(value) == "boolean" then value else nil
	elseif def.kind == "choice" then
		for _, c in def.choices do
			if c.value == value then return c.value end
		end
		return nil
	end
	if type(value) ~= "number" or value ~= value or value < def.min or value > def.max then return nil end
	local snapped = def.min + math.round((value - def.min) / def.step) * def.step
	return math.min(def.max, math.round(snapped * 1000) / 1000)
end

function Settings.defaults()
	local t = {}
	for _, def in Settings.list do t[def.id] = def.default end
	return t
end

return Settings
