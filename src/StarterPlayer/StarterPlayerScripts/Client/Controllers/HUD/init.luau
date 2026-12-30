--!nonstrict
-- In-run HUD (owner: UI / POLISH). Reads only replicated attributes (contract section 6) plus Bus events.
-- Child modules: UiKit (look), Icons (pictograms), Prompts (interact prompts), Roster (lobby player list).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Kit = require(script:WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local CENTER, RIGHT = Enum.HorizontalAlignment.Center, Enum.HorizontalAlignment.Right
local MID = Enum.VerticalAlignment.Center
local XCENTER, XRIGHT = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right

local HUD = {}
local ctx
local weaponDefs, moduleDefs, partDefs, tierDefs = { byId = {} }, { byId = {} }, { byId = {} }, { byId = {} }
local maxW, maxM = 8, 5
local bossTimes = { 240, 480, 720 }

-- kill streak: grows while the next kill lands inside the window
local STREAK_WINDOW = 2
local STREAK_SHOW = 10
local STREAK_WORDS = { [25] = "몸 풀렸다", [50] = "손맛 최고", [100] = "난장판!", [200] = "고철 폭풍!", [300] = "폐차장 개업!", [500] = "전설의 고물상!" }
local function streakStep(n) -- highest threshold reached
	if n >= 500 then return n // 500 * 500 end
	for _, s in { 300, 200, 100, 50, 25 } do
		if n >= s then return s end
	end
	return 0
end

----------------------------------------------------------------- build: main HUD
local function chip(parent, order, icon)
	local p = Kit.plate({ Size = UDim2.fromOffset(88, 32), LayoutOrder = order, flat = true, BackgroundTransparency = 0.15, Parent = parent })
	local pic = Kit.icon(icon, 22, p)
	pic.AnchorPoint, pic.Position = Vector2.new(0, 0.5), UDim2.new(0, 5, 0.5, 0)
	local label = Kit.text({ Text = "0", size = 17, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -35, 1, 0), Parent = p })
	local value, popAt = 0, 0
	return {
		frame = p, label = label,
		set = function(n)
			if n == value then return end
			Kit.count(label, n, { dur = 0.25 })
			local now = os.clock()
			if n > value and now - popAt > 0.18 then
				popAt = now
				Kit.pop(pic, 1.25)
			end
			value = n
		end,
	}
end

local SLOT = 44
local function slot(parent, order, accent)
	local p = Kit.plate({ Size = UDim2.fromOffset(SLOT, SLOT), LayoutOrder = order, flat = true, Parent = parent })
	local rim = p:FindFirstChildOfClass("UIStroke")
	rim.Thickness = 2
	-- too small for eight separate pips: one thin level bar and the number
	local row = new("Frame", { BackgroundColor3 = C.ink, Position = UDim2.new(0, 5, 1, -8), Size = UDim2.new(1, -10, 0, 4), Visible = false, Parent = p }, { Kit.corner(2) })
	local levelFill = new("Frame", { BackgroundColor3 = accent, Size = UDim2.fromScale(0, 1), Parent = row }, { Kit.corner(2) })
	local levelText = Kit.text({ size = 13, heavy = true, outline = true, TextXAlignment = XRIGHT, ZIndex = 3, Position = UDim2.new(1, -24, 1, -23), Size = UDim2.fromOffset(20, 14), Visible = false, Parent = p })
	local view = { level = 0, frame = p }
	local pic
	function view.set(id, level, max)
		if view.id ~= id then
			view.id = id
			if pic then pic:Destroy() pic = nil end
			if id then
				pic = Kit.icon(id, 29, p)
				pic.AnchorPoint, pic.Position = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 4)
			end
		end
		row.Visible, levelText.Visible = id ~= nil, id ~= nil
		p.BackgroundTransparency = id and 0.15 or 0.7
		if id then
			levelFill.Size = UDim2.fromScale(math.clamp(level / max, 0, 1), 1)
			levelFill.BackgroundColor3 = level >= max and C.gold or accent
			Kit.setText(levelText, tostring(level))
			rim.Color = level >= max and C.gold or C.ink
			if level > view.level then
				Kit.pop(p, view.level == 0 and 0.4 or 1.3)
				Kit.flash(p, accent, 0.45)
			end
			view.level = level
		else
			rim.Color = C.ink
			view.level = 0
		end
	end
	view.set(nil)
	return view
end

local function teamRow(parent, order)
	local p = Kit.plate({ Size = UDim2.fromOffset(150, 26), LayoutOrder = order, flat = true, BackgroundTransparency = 0.15, Visible = false, Parent = parent })
	local rim = p:FindFirstChildOfClass("UIStroke")
	local pic = new("ImageLabel", { BackgroundColor3 = C.plate, Size = UDim2.fromOffset(20, 20), Position = UDim2.fromOffset(3, 3), Parent = p }, { Kit.corner(3), new("UIStroke", { Color = C.ink, Thickness = 1 }) })
	local name = Kit.text({ size = 12, AutoLocalize = false, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(27, 0), Size = UDim2.new(0, 56, 1, 0), Parent = p })
	local bar = Kit.bar({ color = C.green, size = 10, ghost = true, Position = UDim2.new(1, -65, 0.5, -6), Size = UDim2.fromOffset(60, 12), Parent = p })
	local view = { frame = p, down = false }
	function view.set(userId, text, hp, maxHp, downed, revive)
		p.Visible = userId ~= nil
		if not userId then return end
		if view.userId ~= userId then
			view.userId = userId
			pic.Image = Kit.headshot(userId)
		end
		Kit.setText(name, text)
		if downed ~= view.down then
			view.down = downed
			name.TextColor3 = downed and C.red or C.text
			rim.Color = downed and C.red or C.ink
			bar.fill.BackgroundColor3 = downed and C.teal or C.green
			if downed then Kit.shake(p, 4, 0.4) end
		end
		if downed then bar.set(revive, "쓰러짐") else bar.set(hp / math.max(maxHp, 1), tostring(math.ceil(hp))) end
	end
	return view
end

-- Red light creeping in from the screen edge; `set(alpha)` 0 = invisible.
local function vignette(parent)
	local f = new("Frame", {
		Name = "Vignette", BackgroundColor3 = C.red, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 200, 1, 240), ZIndex = 0, Visible = false, Parent = parent,
	}, { new("UIGradient", {
		Type = Enum.GradientType.Elliptical,
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.62, 1), NumberSequenceKeypoint.new(1, 0.1) }),
	}) })
	local v = {}
	function v.set(alpha)
		f.BackgroundTransparency = 1 - math.clamp(alpha, 0, 1)
		f.Visible = alpha > 0.01
	end
	return v
end

local BANNER = {
	boss = { color = C.red, icon = "skull", danger = true }, elite = { color = C.gold, icon = "crown" },
	swarm = { color = C.orange, icon = "skull", danger = true }, warn = { color = C.orange, icon = "bolt", danger = true },
	info = { color = C.teal, icon = "clock" },
}

-- Pure: builds the HUD under `root` (a Kit.canvas) and `bar` (the top bar row, Kit.topbar) and returns its setters.
-- Sizes: contract section 19. Nothing here may stay on in the middle 60% x 60% of the screen.
function HUD.build(root, bar, onMenu, onExtract)
	local view = {}
	view.vignette = vignette(root)

	-- top centre: timer in the top bar row; tag and boss right under it
	local top = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.fromOffset(440, 64), Parent = root,
	}, { Kit.list(false, 5, CENTER) })
	local timer = Kit.plate({ AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(112, 34), flat = true, BackgroundTransparency = 0.15, Parent = bar })
	Kit.screenMiddle(bar, timer, 60, 300)
	view.time = Kit.text({ Text = "00:00", size = 24, heavy = true, TextXAlignment = XCENTER, Size = UDim2.fromScale(1, 1), Parent = timer })
	-- difficulty tier, only above the first one: hangs off the right edge of the timer
	local tier = Kit.sticker({ size = 13, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(1, 7, 0.5, 0), Rotation = 3, Visible = false, Parent = timer })
	function view.setTier(def)
		tier.Visible = def ~= nil and def.id > 1
		if tier.Visible then
			Kit.setText(tier, def.name)
			tier.BackgroundColor3 = def.color
		end
	end
	local tag = Kit.sticker({ size = 14, LayoutOrder = 4, Rotation = -2, Visible = false, Parent = top })
	function view.setTag(text, color)
		if text and not tag.Visible then Kit.pop(tag, 0.5) end
		tag.Visible = text ~= nil
		if text then
			Kit.setText(tag, text)
			tag.BackgroundColor3 = color
		end
	end
	local lastTick
	-- seconds left until a boss (1..10) or nil
	function view.setAlarm(sec)
		if sec == lastTick then return false end
		lastTick = sec
		view.time.TextColor3 = sec and C.red or C.text
		if sec then Kit.pop(timer, 1.14) end
		return sec ~= nil
	end

	local bossHolder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(420, 32), LayoutOrder = 3, Visible = false, Parent = top })
	local boss = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = bossHolder })
	local skull = Kit.icon("skull", 24, boss)
	skull.AnchorPoint, skull.Position, skull.ZIndex = Vector2.new(0.5, 0.5), UDim2.new(0, 0, 1, -9), 4
	local bossName = Kit.text({ size = 14, heavy = true, outline = true, TextColor3 = C.orange, TextXAlignment = XCENTER, Size = UDim2.new(1, 0, 0, 15), Parent = boss })
	local bossBar = Kit.bar({ color = C.red, size = 12, ghost = true, Position = UDim2.fromOffset(0, 17), Size = UDim2.new(1, 0, 0, 14), Parent = boss })
	local bossHp, bossHitAt, stingAt = 0, 0, 0
	function view.setBoss(name, hp, maxHp)
		local on = name ~= nil and name ~= "" and (maxHp or 0) > 0 and (hp or 0) > 0
		local now = os.clock()
		if on and not bossHolder.Visible then
			bossBar.value = -1
			bossHp, stingAt = hp, now
			bossHolder.Visible = true
			Kit.slide(boss, 0, -150, 0.45)
			Kit.pop(skull, 2.2)
			Kit.flash(bossBar.frame, C.paper, 0.8, 0)
			task.delay(0.4, Kit.shake, boss, 1.6, 0.35)
		elseif not on then
			bossHolder.Visible = false
		end
		if not on then return end
		Kit.setText(bossName, name)
		bossBar.set(hp / maxHp, ("%s / %s"):format(Kit.num(hp), Kit.num(maxHp)))
		if hp < bossHp and now - bossHitAt > 0.35 and now - stingAt > 0.9 then
			bossHitAt = now
			Kit.shake(skull, 14, 0.2)
			if bossHp - hp > maxHp * 0.02 then Kit.shake(boss, 0.7, 0.2) end
		end
		bossHp = hp
	end

	-- top bar row, right end: kills, bolts, menu
	local chips = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(236, 44), Parent = bar,
	}, { Kit.list(true, 6, RIGHT, MID) })
	view.kills = chip(chips, 1, "skull")
	view.bolts = chip(chips, 2, "bolt")
	local menuButton = Kit.button({ color = C.plate, Size = UDim2.fromOffset(44, 32), LayoutOrder = 3, Parent = chips, onClick = onMenu })
	for i = -1, 1 do -- three bars: no text, so nothing to translate or shrink
		new("Frame", { BackgroundColor3 = C.text, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.5, i * 6 - 1), Size = UDim2.fromOffset(18, 3), Parent = menuButton }, { Kit.corner(1) })
	end

	-- left edge: team, co-op only
	local team = new("Frame", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0.34, 0), Size = UDim2.fromOffset(150, 90), Parent = root,
	}, { Kit.list(false, 4) })
	view.team = {}
	for i = 1, 3 do view.team[i] = teamRow(team, i) end

	-- right corner under the top bar row: extract, streak
	local right = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 4), Size = UDim2.fromOffset(160, 120), Parent = root,
	}, { Kit.list(false, 6, RIGHT) })
	view.extract = Kit.button({ text = "퇴근하기", size = 18, color = C.teal, TextWrapped = true, Size = UDim2.fromOffset(160, 44), LayoutOrder = 1, Visible = false, Parent = right, onClick = onExtract })
	-- keyboard and mouse: the cursor is locked while playing, so the way to this button is the menu key
	local extractKey = Kit.keycap("M", view.extract, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0, -8, 0.5, 0), Visible = Kit.input() == "keys" })
	Kit.onInput(function(mode) if extractKey.Parent then extractKey.Visible = mode == "keys" end end)
	local streak = new("Frame", { Name = "Streak", BackgroundTransparency = 1, Size = UDim2.fromOffset(150, 62), LayoutOrder = 50, Visible = false, Parent = right })
	local sNum = Kit.text({ size = 24, outline = true, FontFace = Kit.FONT_SHOUT, Rotation = -4, TextXAlignment = XRIGHT, Size = UDim2.new(1, -48, 0, 30), Parent = streak })
	Kit.text({ Text = "연속!", size = 15, heavy = true, outline = true, Rotation = -4, TextXAlignment = XRIGHT, Position = UDim2.new(1, -46, 0, 5), Size = UDim2.fromOffset(44, 22), Parent = streak })
	local sTrack = new("Frame", { BackgroundColor3 = C.ink, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -3, 0, 31), Size = UDim2.fromOffset(110, 3), Parent = streak }, { Kit.corner(2) })
	local sFill = new("Frame", { BackgroundColor3 = C.orange, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromScale(1, 1), Parent = sTrack }, { Kit.corner(2) })
	local sWord = Kit.sticker({ size = 13, color = C.gold, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -3, 0, 38), Visible = false, Parent = streak })
	local sStep, sWas = 0, 0
	-- n = streak length, left = 0..1 of the window. Returns true when a new threshold was crossed.
	function view.setStreak(n, left)
		if n < STREAK_SHOW then
			if streak.Visible then streak.Visible, sWord.Visible = false, false end
			sStep, sWas = 0, 0
			return false
		end
		streak.Visible = true
		sFill.Size = UDim2.fromScale(left, 1)
		if n == sWas then return false end
		sWas = n
		Kit.setText(sNum, "x" .. n)
		local step = streakStep(n)
		if step == sStep then
			Kit.pop(sNum, 1.12)
			return false
		end
		sStep = step
		local color = step >= 200 and C.red or step >= 100 and C.orange or step >= 25 and C.gold or C.text
		sNum.TextColor3, sFill.BackgroundColor3 = color, color
		sNum.TextSize = step >= 200 and 30 or step >= 100 and 28 or step >= 50 and 26 or 24
		if step == 0 then return false end
		sWord.Visible = true
		Kit.setText(sWord, STREAK_WORDS[step] or STREAK_WORDS[500])
		Kit.pop(sWord, 0.3)
		Kit.pop(sNum, 1.6)
		Kit.shake(streak, 5, 0.35)
		return true
	end

	-- bottom centre: level, hp, shield, xp, slots
	local bottom = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.fromOffset(380, 74), Parent = root,
	})
	local bottomScale = new("UIScale", { Parent = bottom })
	local badge = Kit.plate({ Position = UDim2.fromOffset(-45, -1), Size = UDim2.fromOffset(40, 26), BackgroundColor3 = C.rust, flat = true, Parent = bottom })
	view.level = Kit.text({ Text = "1", size = 18, heavy = true, TextXAlignment = XCENTER, Size = UDim2.fromScale(1, 1), Parent = badge })
	view.badge = badge
	view.hp = Kit.bar({ color = C.green, size = 14, ghost = true, Size = UDim2.new(1, 0, 0, 16), Parent = bottom })
	local shield = new("Frame", { BackgroundColor3 = Color3.fromRGB(206, 232, 255), AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(0, 0.28), ZIndex = 2, Parent = view.hp.frame }, { Kit.corner(2) })
	local heart = Kit.icon("heart", 18, view.hp.frame)
	heart.AnchorPoint, heart.Position, heart.ZIndex = Vector2.new(0, 0.5), UDim2.new(0, 2, 0.5, 0), 4
	view.heart = heart
	view.xp = Kit.bar({ color = C.teal, size = 8, Position = UDim2.fromOffset(0, 19), Size = UDim2.new(1, 0, 0, 6), Parent = bottom })
	local hpWas, hpText
	function view.setHp(hp, maxHp, sh)
		maxHp = math.max(maxHp, 1)
		local key = hp * 1e6 + maxHp * 10 + sh / 1e3
		if key == hpWas then return end
		hpWas = key
		local f = hp / maxHp
		hpText = ("%d / %d"):format(math.ceil(hp), math.ceil(maxHp))
		if sh > 0 then hpText ..= ("  +%d"):format(math.ceil(sh)) end
		view.hp.set(f, hpText)
		view.hp.fill.BackgroundColor3 = f < 0.3 and C.red or f < 0.6 and C.gold or C.green
		shield.Visible = sh > 0
		shield.Size = UDim2.fromScale(math.clamp(sh / maxHp, 0, 1), 0.28)
	end
	local levelWas = 0
	function view.setXp(level, xp, need)
		if level > levelWas and levelWas > 0 then
			Kit.pop(badge, 1.45)
			Kit.flash(badge, C.gold, 0.6, 0)
			Kit.flash(view.xp.frame, C.paper, 0.6, 0)
			view.xp.set(0, nil, true) -- the rest of the bar fills from empty again
		end
		levelWas = level
		Kit.setText(view.level, tostring(level))
		view.xp.set(xp / need) -- too thin for numbers
	end
	local slots = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 0, SLOT), Parent = bottom }, { Kit.list(true, 4, CENTER) })
	view.weapons, view.modules = {}, {}
	for i = 1, 4 do view.weapons[i] = slot(slots, i, C.orange) end
	for i = 1, 4 do view.modules[i] = slot(slots, 10 + i, C.teal) end

	local downed, banner
	-- touch: Input draws its stick bottom left and its buttons bottom right. On a phone the block between them shrinks
	-- (nothing in it is tapped); the menu button grows to a finger's size.
	function view.setTouch(on)
		local phone = on and root.AbsoluteSize.Y < 480
		bottomScale.Scale = phone and 0.78 or 1
		bottom.Position = UDim2.new(0.5, 0, 1, phone and -4 or -8)
		team.Position = phone and UDim2.fromOffset(8, 4) or UDim2.new(0, 8, 0.34, 0) -- above the stick
		menuButton.Size = UDim2.fromOffset(44, on and 44 or 32)
		bossHolder.Size = UDim2.fromOffset(phone and 300 or 420, 32)
		downed.Position = UDim2.new(0.5, 0, 1, phone and -112 or -140)
	end

	-- banner: every kind moves differently
	banner = Kit.plate({
		Name = "Banner", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 82), Size = UDim2.fromOffset(400, 42), Visible = false, ZIndex = 5, Parent = root,
	})
	local bannerScale = new("UIScale", { Parent = banner })
	local bannerRim = banner:FindFirstChildOfClass("UIStroke")
	local stripeA = Kit.hazard({ Position = UDim2.fromOffset(3, 3), Size = UDim2.new(1, -6, 0, 4), Parent = banner })
	local stripeB = Kit.hazard({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 3, 1, -3), Size = UDim2.new(1, -6, 0, 4), Parent = banner })
	local bannerText = Kit.text({
		size = 20, heavy = true, TextXAlignment = XCENTER, TextScaled = true, Position = UDim2.fromOffset(42, 8),
		Size = UDim2.new(1, -84, 1, -16), Parent = banner,
	})
	new("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 12, Parent = bannerText })
	local pics = {}
	local token = 0
	function view.announce(text, kind, dur)
		token += 1
		local mine = token
		local look = BANNER[kind] or BANNER.info
		bannerText.Text = text
		bannerText.TextColor3 = look.color
		bannerRim.Color = look.color
		stripeA.Visible, stripeB.Visible = look.danger == true, look.danger == true
		if not pics[look.icon] then
			local pair = {}
			for i = 0, 1 do
				local p = Kit.icon(look.icon, 26, banner)
				p.AnchorPoint, p.Position = Vector2.new(0.5, 0.5), UDim2.new(i, i == 0 and 22 or -22, 0.5, 0)
				pair[i + 1] = p
			end
			pics[look.icon] = pair
		end
		for id, pair in pics do
			for _, p in pair do p.Visible = id == look.icon end
		end
		banner.Visible = true
		banner.Rotation = 0
		bannerScale.Scale = 1
		if kind == "boss" then
			Kit.slide(banner, 0, 0, 0.01)
			if not Kit.calm() then
				bannerScale.Scale = 1.8
				Kit.tween(bannerScale, 0.2, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end
			task.delay(0.2, function()
				if mine ~= token then return end
				Kit.flash(banner, C.red, 0.5, 0)
				Kit.shake(banner, 2.5, 0.45)
			end)
		elseif kind == "elite" then
			Kit.slide(banner, -700, 0, 0.35)
			Kit.flash(banner, C.gold, 0.6)
		elseif kind == "swarm" then
			Kit.slide(banner, 700, 0, 0.3)
			task.delay(0.3, function() if mine == token then Kit.shake(banner, 2, 0.8) end end)
		elseif kind == "warn" then
			Kit.slide(banner, 0, 0, 0.01)
			Kit.pop(banner, 0.7)
			for i = 0, 2 do
				task.delay(i * 0.28, function() if mine == token then Kit.flash(banner, C.orange, 0.25, 0.4) end end)
			end
		else
			Kit.slide(banner, 0, -60, 0.25)
		end
		task.delay(dur or 2.8, function()
			if mine ~= token then return end
			Kit.tween(bannerScale, 0.14, { Scale = 0.5 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
			task.wait(0.14)
			if mine == token then banner.Visible = false end
		end)
	end
	function view.clearBanner()
		token += 1
		banner.Visible = false
	end

	-- downed overlay
	downed = Kit.plate({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 1, -140), Size = UDim2.fromOffset(340, 76), stroke = C.red,
		Visible = false, ZIndex = 4, Parent = root,
	})
	local dTitle = Kit.text({ Text = "쓰러졌다!", size = 21, heavy = true, TextColor3 = C.red, TextXAlignment = XCENTER, Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, 24), Parent = downed })
	local dText = Kit.text({ size = 14, TextColor3 = C.dim, TextXAlignment = XCENTER, TextScaled = true, Position = UDim2.fromOffset(10, 31), Size = UDim2.new(1, -20, 0, 18), Parent = downed })
	new("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 9, Parent = dText })
	local dBar = Kit.bar({ color = C.teal, size = 10, Position = UDim2.fromOffset(14, 55), Size = UDim2.new(1, -28, 0, 12), Parent = downed })
	function view.setDowned(on, progress)
		if on and not downed.Visible then
			Kit.pop(downed, 1.5)
			Kit.shake(downed, 3, 0.4)
		end
		downed.Visible = on
		if not on then return end
		local helped = progress > 0
		Kit.setText(dTitle, helped and "일어나는 중" or "쓰러졌다!")
		dTitle.TextColor3 = helped and C.teal or C.red
		Kit.setText(dText, helped and "동료가 일으켜 세우고 있다. 조금만 버텨!" or "동료가 곁에 잠깐 있어 주면 다시 일어난다")
		dBar.set(progress, "")
	end

	function view.setLoadout(l)
		l = type(l) == "table" and l or {}
		for i = 1, 4 do
			local w, m = l.w and l.w[i], l.m and l.m[i]
			if w then view.weapons[i].set(tostring(w[1]), tonumber(w[2]) or 1, maxW) else view.weapons[i].set(nil) end
			if m then view.modules[i].set(tostring(m[1]), tonumber(m[2]) or 1, maxM) else view.modules[i].set(nil) end
		end
	end
	-- forget the previous run
	function view.reset()
		levelWas, hpWas = 0, nil
		view.hp.value, view.xp.value = -1, -1
		view.setStreak(0, 0)
		view.setAlarm(nil)
		view.setBoss(nil)
		view.clearBanner()
	end
	return view
end

----------------------------------------------------------------- build: menu panel
local function levelText(def, level)
	local l = def and type(def.levels) == "table" and def.levels[level]
	return type(l) == "table" and l.text or def and def.desc or ""
end

-- actions: { close, extract, leave, sound, settings }
function HUD.buildMenu(root, actions)
	local menu = {}
	Kit.dimmer(root, 0.4)
	local panel = Kit.plate({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(880, 500), accent = C.orange, rivets = true, Parent = root,
	})
	menu.panel = panel
	Kit.text({ Text = "작업 일지", size = 34, heavy = true, Position = UDim2.fromOffset(28, 18), Size = UDim2.fromOffset(300, 42), Parent = panel })
	menu.note = Kit.sticker({ Text = "메뉴를 열어도 런은 멈추지 않는다", size = 16, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -30, 0, 26), Rotation = 2, Parent = panel })

	local scroll = Kit.well({
		class = "ScrollingFrame", Position = UDim2.fromOffset(24, 72), Size = UDim2.new(1, -300, 1, -96),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 8, ScrollBarImageColor3 = C.edge, Parent = panel,
	})
	Kit.list(false, 7).Parent = scroll
	Kit.pad(10, 10).Parent = scroll
	function menu.setLoadout(l)
		l = type(l) == "table" and l or {}
		Kit.clear(scroll)
		local order = 0
		local function row(icon, name, level, text, color)
			order += 1
			local f = Kit.plate({ BackgroundColor3 = C.plate, flat = true, Size = UDim2.new(1, -10, 0, 62), LayoutOrder = order, Parent = scroll })
			local left = 14
			if icon then
				Kit.icon(icon, 46, f).Position = UDim2.fromOffset(9, 8)
				left = 66
			end
			Kit.text({ Text = name, size = 20, heavy = true, TextColor3 = color, Position = UDim2.fromOffset(left, 5), Size = UDim2.new(1, -left - 90, 0, 26), Parent = f })
			Kit.text({ Text = level, size = 20, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.new(1, -92, 0, 5), Size = UDim2.fromOffset(80, 26), Parent = f })
			Kit.text({ Text = text, size = 17, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(left, 31), Size = UDim2.new(1, -left - 12, 0, 24), Parent = f })
		end
		for _, w in l.w or {} do
			local d = weaponDefs.byId[w[1]]
			row(tostring(w[1]), d and d.name or tostring(w[1]), "Lv." .. tostring(w[2]), levelText(d, w[2]), C.orange)
		end
		for _, m in l.m or {} do
			local d = moduleDefs.byId[m[1]]
			row(tostring(m[1]), d and d.name or tostring(m[1]), "Lv." .. tostring(m[2]), levelText(d, m[2]), C.teal)
		end
		for id, n in type(l.p) == "table" and l.p or {} do
			local d = partDefs.byId[id]
			row("scrap", d and d.name or tostring(id), "×" .. tostring(n), d and d.desc or "", C.gold)
		end
		if order == 0 then row(nil, "아직 챙긴 게 없다", "", "레벨이 오르면 무기와 모듈을 고를 수 있다", C.dim) end
	end

	local side = new("Frame", { BackgroundTransparency = 1, Position = UDim2.new(1, -256, 0, 76), Size = UDim2.new(0, 232, 1, -100), Parent = panel }, { Kit.list(false, 14) })
	local full = UDim2.new(1, 0, 0, 58)
	menu.resume = Kit.button({ text = "계속하기", key = "M", Size = full, LayoutOrder = 1, Parent = side, onClick = actions.close })
	menu.extract = Kit.button({ text = "퇴근하기", color = C.teal, Size = full, LayoutOrder = 2, Visible = false, Parent = side, onClick = actions.extract })
	-- sound and settings share one line, so the give-up question still fits below
	local pair = new("Frame", { BackgroundTransparency = 1, Size = full, LayoutOrder = 3, Parent = side }, { Kit.list(true, 10) })
	local half = UDim2.new(0.5, -5, 1, 0)
	menu.sound = Kit.button({ text = "소리 끄기", size = 20, color = C.plate, textColor = C.text, Size = half, LayoutOrder = 1, Parent = pair, onClick = actions.sound })
	menu.settings = Kit.button({ text = "설정", size = 20, color = C.plate, textColor = C.text, Size = half, LayoutOrder = 2, Parent = pair, onClick = actions.settings })
	local ask
	local leave = Kit.button({ text = "런 포기", color = C.rust, textColor = C.text, Size = full, LayoutOrder = 4, Parent = side, onClick = function() menu.confirm(true) end })
	ask = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 178), LayoutOrder = 5, Visible = false, Parent = side }, { Kit.list(false, 10) })
	Kit.text({ Text = "진짜 포기할까? 이번 런은 여기서 끝난다.", size = 18, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 0, 48), Parent = ask })
	Kit.button({ text = "포기한다", color = C.red, textColor = C.text, Size = UDim2.new(1, 0, 0, 54), LayoutOrder = 2, Parent = ask, onClick = actions.leave })
	local back = Kit.button({ text = "더 해 본다", Size = UDim2.new(1, 0, 0, 54), LayoutOrder = 3, Parent = ask, onClick = function() menu.confirm(false) end })
	function menu.confirm(on)
		ask.Visible = on
		leave.Visible = not on
		if on then Kit.focus(back) end
	end
	return menu
end

----------------------------------------------------------------- controller
local gui, barGui, menuGui, view, menu
local player
local lastLoadout, loadout
local extractSentAt = 0
local extractButtons
local flashAlpha, lowHp = 0, false
local calmFlash = false -- setting "flash" = "less": the red hit flash stays faint
local streakN, streakAt, killsWas = 0, 0, nil

local function attr(inst, name, default)
	local v = inst and inst:GetAttribute(name)
	if type(v) ~= type(default) then return default end
	return v
end

local function setMenuOpen(on)
	if not menuGui or menuGui.Enabled == on then return end
	menuGui.Enabled = on
	menu.confirm(false)
	if on then
		menu.setLoadout(loadout)
		Kit.pop(menu.panel, 0.9)
		ctx.Bus.fire("Sfx", "ui_open")
		Kit.setMenu("hud", true)
		Kit.focus(if menu.extract.Visible then menu.extract else menu.resume)
	else
		Kit.setMenu("hud", false)
	end
end

local function requestExtract()
	if os.clock() - extractSentAt < 1 then return end
	extractSentAt = os.clock()
	ctx.Net.send("RunRequest", "Extract")
end

-- Vignette, low-HP heartbeat and the streak timer. Returns true while it needs a fast loop.
local downNow = false
local function animate(dt)
	if flashAlpha > 0 then flashAlpha = math.max(0, flashAlpha - dt * 1.9) end
	local now = os.clock()
	local base = 0
	if downNow then base = 0.55
	elseif lowHp then base = 0.3 + 0.2 * math.sin(now * 7) end
	view.vignette.set(math.max(flashAlpha, base))
	if streakN > 0 then
		local left = 1 - (now - streakAt) / STREAK_WINDOW
		if left <= 0 then streakN = 0 end
		if view.setStreak(streakN, math.max(left, 0)) then ctx.Bus.fire("Sfx", "streak") end
	end
	return flashAlpha > 0 or lowHp or streakN >= STREAK_SHOW
end

local beatAt = 0
local function refresh(runId)
	local runs = ReplicatedStorage:FindFirstChild("Runs")
	local folder = runs and runs:FindFirstChild("Run_" .. runId)
	local phase = attr(folder, "Phase", "Normal")
	local coop = attr(folder, "Mode", "Solo") == "Coop"
	local cleared = attr(folder, "Cleared", false) and phase ~= "Ended"

	local t = attr(folder, "Time", 0)
	Kit.setText(view.time, Kit.time(t))
	view.setTier(tierDefs.byId[attr(folder, "Tier", 1)])
	local alarm
	if phase == "Normal" then
		for _, at in bossTimes do
			local left = at - t
			if left > 0 and left <= 10 then alarm = math.ceil(left) end
		end
	end
	if view.setAlarm(alarm) then ctx.Bus.fire("Sfx", "tick") end
	if attr(folder, "Paused", false) then view.setTag("일시정지", C.gold)
	elseif phase == "Starting" then view.setTag("준비!", C.teal)
	elseif alarm then view.setTag(("대장 등장 %d초 전"):format(alarm), C.red)
	elseif phase == "Overtime" then view.setTag("연장전", C.red)
	else view.setTag(nil) end
	view.setBoss(attr(folder, "BossName", ""), attr(folder, "BossHP", 0), attr(folder, "BossMaxHP", 0))

	local waiting = coop and os.clock() - extractSentAt < 6
	local label = waiting and "투표함. 동료 기다리는 중" or coop and "퇴근하기 (투표)" or "퇴근하기"
	if cleared and not view.extract.Visible then Kit.pop(view.extract, 0.4) end
	for _, b in extractButtons do
		b.Visible = cleared
		Kit.setText(b, label)
		local small = b == view.extract
		b.TextSize = waiting and (small and 13 or 18) or (small and 18 or 24)
	end

	local kills = attr(player, "Kills", 0)
	view.kills.set(kills)
	if killsWas and kills > killsWas then
		streakN += kills - killsWas
		streakAt = os.clock()
	end
	killsWas = kills
	view.bolts.set(attr(player, "Bolts", 0))
	view.setXp(attr(player, "RunLevel", 1), attr(player, "XP", 0), math.max(attr(player, "XPNeed", 1), 1))
	local hp, maxHp = attr(player, "HP", 100), attr(player, "MaxHP", 100)
	view.setHp(hp, maxHp, attr(player, "Shield", 0))

	local downed = attr(player, "Downed", false) and phase ~= "Ended"
	view.setDowned(downed, attr(player, "ReviveProgress", 0))
	downNow = downed
	lowHp = not downed and hp / math.max(maxHp, 1) < 0.3 and phase ~= "Ended"
	if lowHp and os.clock() - beatAt > 0.9 then
		beatAt = os.clock()
		Kit.pop(view.heart, 1.5)
	end

	local raw = attr(player, "Loadout", "")
	if raw ~= lastLoadout then
		lastLoadout = raw
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
		loadout = ok and type(decoded) == "table" and decoded or {}
		view.setLoadout(loadout)
		if menuGui.Enabled then menu.setLoadout(loadout) end
	end

	local n = 0
	if coop then
		for _, p in Players:GetPlayers() do
			if p ~= player and n < 3 and p:GetAttribute("RunId") == runId then
				n += 1
				view.team[n].set(p.UserId, p.DisplayName, attr(p, "HP", 100), attr(p, "MaxHP", 100), attr(p, "Downed", false), attr(p, "ReviveProgress", 0))
			end
		end
	end
	for i = n + 1, 3 do view.team[i].set(nil) end
end

function HUD.loadDefs(shared)
	weaponDefs, moduleDefs, partDefs = Kit.defs(shared, "Weapons"), Kit.defs(shared, "Modules"), Kit.defs(shared, "Parts")
	tierDefs = Kit.defs(shared, "Tiers")
end

function HUD.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	player = Players.LocalPlayer
	maxW, maxM = ctx.Config.SLOTS.WEAPON_MAX, ctx.Config.SLOTS.MODULE_MAX
	bossTimes = ctx.Config.RUN.BOSS_TIMES or bossTimes
	HUD.loadDefs(ctx.Shared)
	Kit.hideCore()

	local root, barRoot, menuRoot
	gui, root = Kit.screen("TT_HUD", 10)
	barGui, barRoot = Kit.topbar("TT_HUDBar", 10, 440)
	gui.Enabled, barGui.Enabled = false, false
	view = HUD.build(root, barRoot, function() setMenuOpen(true) end, requestExtract)
	local function touchMode() view.setTouch(Kit.input() == "touch") end
	Kit.onInput(touchMode)
	root:GetPropertyChangedSignal("AbsoluteSize"):Connect(touchMode)
	menuGui, menuRoot = Kit.screen("TT_Menu", 35, true)
	menuGui.Enabled = false
	local muted = false
	menu = HUD.buildMenu(menuRoot, {
		close = function() setMenuOpen(false) end,
		extract = function() requestExtract(); setMenuOpen(false) end,
		leave = function() ctx.Net.send("RunRequest", "Leave"); setMenuOpen(false) end,
		sound = function() ctx.Bus.fire("AudioMute", not muted) end,
		settings = function()
			ctx.Bus.fire("OpenPanel", "Settings") -- first, so the menu state does not blink in between
			setMenuOpen(false)
		end,
	})
	extractButtons = { view.extract, menu.extract }
	ctx.Bus.on("AudioMute", function(on)
		muted = on
		Kit.setText(menu.sound, on and "소리 켜기" or "소리 끄기")
	end)

	ctx.Bus.on("Fx:Announce", function(p)
		if gui.Enabled and type(p) == "table" and p.txt then view.announce(tostring(p.txt), p.kind, tonumber(p.dur)) end
	end)
	ctx.Bus.on("LocalDamaged", function(amount)
		if not gui.Enabled then return end
		local hit = math.clamp(0.45 + (tonumber(amount) or 10) / 50, 0.45, 1)
		if calmFlash then hit = math.min(hit * 0.4, 0.3) end
		flashAlpha = math.max(flashAlpha, hit)
		view.vignette.set(flashAlpha)
		Kit.shake(view.hp.frame, 1.2, 0.2)
	end)
	ctx.Bus.on("SettingChanged", function(id, value)
		if id == "flash" then calmFlash = value == "less" end
	end)
	ctx.Bus.on("Action:Menu", function(pressed)
		if not pressed or not gui.Enabled then return end
		if not menuGui.Enabled and Kit.anyMenu() then return end -- cards or results are up
		setMenuOpen(not menuGui.Enabled)
	end)

	-- the pieces that replace stock Roblox UI; a failure there must not take the HUD down
	for _, name in { "Prompts", "Roster" } do
		local ok, err = pcall(function()
			local m = require(script:WaitForChild(name))
			m.init(ctx)
			if m.start then task.spawn(m.start) end
		end)
		if not ok then warn(("[HUD] %s: %s"):format(name, tostring(err))) end
	end
end

function HUD.start()
	local current, refreshedAt, last = 0, 0, os.clock()
	while true do
		local runId = attr(player, "RunId", 0)
		if runId ~= current then
			current = runId
			lastLoadout, extractSentAt, refreshedAt = nil, 0, 0
			flashAlpha, lowHp, downNow, streakN, killsWas = 0, false, false, 0, nil
			view.reset()
			view.setLoadout(nil)
			setMenuOpen(false)
			gui.Enabled, barGui.Enabled = runId ~= 0, runId ~= 0
		end
		local now = os.clock()
		local dt = math.min(now - last, 0.2)
		last = now
		if runId ~= 0 then
			if now - refreshedAt >= 0.095 then
				refreshedAt = now
				local ok, err = pcall(refresh, runId)
				if not ok then warn("[HUD] " .. tostring(err)); task.wait(2) end
			end
			task.wait(animate(dt) and 0.03 or 0.1)
		else
			task.wait(0.2)
		end
	end
end

return HUD
