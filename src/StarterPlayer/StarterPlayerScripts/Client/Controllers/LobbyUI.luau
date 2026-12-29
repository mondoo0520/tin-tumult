--!nonstrict
-- Lobby screens (owner: UI / POLISH): profile strip, character select, workbench, difficulty, toasts, controls hint.
-- Panel protocol (contract 14.7): Bus "OpenPanel"(name) asks, "PanelOpened"(name) announces, everyone else closes.
local Players = game:GetService("Players")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local XCENTER, XRIGHT = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right

local LobbyUI = {}
local ctx
local charDefs, weaponDefs, benchDefs, tierDefs = { list = {}, byId = {} }, { byId = {} }, { list = {}, byId = {} }, { list = {}, byId = {} }

local HINT = {
	keys = { { "WASD", "이동" }, { "Space", "점프" }, { "Ctrl", "슬라이드" }, { "Shift", "대시" }, { "E", "상호작용" }, { "Alt", "마우스 꺼내기" } },
	pad = { { "LS", "이동" }, { "A", "점프" }, { "B", "슬라이드" }, { "RT", "대시" }, { "X", "상호작용" } },
	touch = { { "!", "노란 패드 위에 올라서면 출발한다" } },
}

----------------------------------------------------------------- build: strip
-- actions: { character, workbench, perks, shop, daily, tier, settings }
-- root = the strip's canvas in the top bar row (Kit.topbar), below = the normal lobby canvas (controls hint)
function LobbyUI.buildStrip(root, below, actions)
	local view = {}
	local WIDE, PHONE = UDim2.fromOffset(684, 46), UDim2.fromOffset(346, 48)
	local p = Kit.plate({
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = WIDE, flat = true, Parent = root,
	})
	view.frame = p
	-- who you are and what you own; a phone has no room for it, its strip is buttons only
	local info = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0, 302, 1, 0), Parent = p })
	local face = Kit.well({ BackgroundTransparency = 0, Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(34, 34), Parent = info })
	local char = Kit.text({ size = 15, heavy = true, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(46, 4), Size = UDim2.fromOffset(150, 20), Parent = info })
	local xp = Kit.bar({ color = C.orange, size = 11, Position = UDim2.fromOffset(46, 27), Size = UDim2.fromOffset(150, 12), Parent = info })
	local level = Kit.text({ size = 16, heavy = true, TextColor3 = C.orange, Position = UDim2.fromOffset(206, 3), Size = UDim2.fromOffset(92, 20), Parent = info })
	local scrapBox = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(206, 23), Size = UDim2.fromOffset(92, 20), Parent = info }, { Kit.list(true, 4, nil, Enum.VerticalAlignment.Center) })
	local scrapPic = Kit.icon("scrap", 18, scrapBox)
	scrapPic.LayoutOrder = 1
	local scrap = Kit.text({ size = 16, heavy = true, TextColor3 = C.gold, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 20), LayoutOrder = 2, Parent = scrapBox })
	-- scrap bought with Robux: only the shop takes it, so it is a tag and never part of the main number
	local shopScrap = Kit.sticker({ size = 12, color = C.teal, Rotation = -2, Position = UDim2.new(0, 206, 1, -2), Visible = false, Parent = info })

	local buttons = {}
	local function b(text, icon, index, fn)
		local btn = Kit.button({ color = C.plate, Parent = p, onClick = fn })
		local pic = Kit.icon(icon, 21, btn)
		pic.AnchorPoint = Vector2.new(0.5, 0)
		local label = Kit.text({ Text = text, size = 12, heavy = true, TextXAlignment = XCENTER, Position = UDim2.new(0, 1, 1, -17), Size = UDim2.new(1, -2, 0, 13), Parent = btn })
		-- longer translated labels shrink instead of spilling out of the small button
		label.TextScaled = true
		new("UITextSizeConstraint", { MinTextSize = 8, MaxTextSize = 12, Parent = label })
		buttons[index] = { button = btn, pic = pic, label = label }
		return btn, label
	end
	-- phone: seven icon-only 44 x 44 buttons
	local function arrange(phone)
		info.Visible = not phone
		p.Size = phone and PHONE or WIDE
		for i, e in buttons do
			e.button.Size = phone and UDim2.fromOffset(44, 44) or UDim2.fromOffset(50, 36)
			e.button.Position = phone and UDim2.fromOffset(7 + (i - 1) * 48, 2) or UDim2.fromOffset(304 + (i - 1) * 54, 5)
			e.label.Visible = not phone
			e.pic.AnchorPoint = Vector2.new(0.5, phone and 0.5 or 0)
			e.pic.Position = phone and UDim2.new(0.5, 0, 0.5, -2) or UDim2.new(0.5, 0, 0, 0)
		end
	end
	b("고물상", "duchil", 1, actions.character)
	b("작업대", "whirl_wrench", 2, actions.workbench)
	view.perks = b("요령", "star", 3, actions.perks)
	view.shop = b("매점", "cart", 4, actions.shop)
	view.daily = b("출근", "stamp", 5, actions.daily)
	local _, tierLabel = b("난이도", "skull", 6, actions.tier) -- contract section 16
	view.settings = b("설정", "loud_funnel", 7, actions.settings) -- sound, camera, display: contract section 15

	local dot = new("TextLabel", {
		Name = "Alert", Text = "!", FontFace = Kit.FONT_HEAVY, TextSize = 13, TextColor3 = C.text, BackgroundColor3 = C.red,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -4, 0, 5), Size = UDim2.fromOffset(18, 18), ZIndex = 6, Visible = false, Parent = view.daily,
	}, { Kit.corner(9), new("UIStroke", { Color = C.ink, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
	function view.setAlert(on)
		if on and not dot.Visible then Kit.pop(dot, 0.1) end
		dot.Visible = on
	end
	function view.nudge() -- small reminder while the stamp is waiting
		if dot.Visible then
			Kit.pop(dot, 1.5)
			Kit.shake(view.daily, 4, 0.4)
		end
	end

	local note = Kit.sticker({ Text = "이 세션은 저장되지 않음", size = 12, Rotation = 0, Position = UDim2.new(0, 46, 1, -2), Visible = false, Parent = info })

	local hint = new("Frame", {
		BackgroundColor3 = C.ink, BackgroundTransparency = 0.35, AutomaticSize = Enum.AutomaticSize.X,
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -6), Size = UDim2.fromOffset(0, 28), Parent = below,
	}, { Kit.corner(6), Kit.pad(10, 0), Kit.list(true, 6, nil, Enum.VerticalAlignment.Center) })
	function view.setMode(mode)
		arrange(mode == "touch" and below.AbsoluteSize.Y < 480)
		Kit.clear(hint)
		for i, h in HINT[mode] or HINT.keys do
			Kit.keycap(h[1], hint, { LayoutOrder = i * 2, Size = UDim2.fromOffset(20, 19), TextSize = 12 })
			Kit.text({ Text = h[2] .. "  ", size = 13, LayoutOrder = i * 2 + 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 20), Parent = hint })
		end
	end
	below:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() arrange(Kit.input() == "touch" and below.AbsoluteSize.Y < 480) end)

	local shownChar, levelWas, scrapWas
	function view.set(profile)
		local d = charDefs.byId[profile.charId]
		if shownChar ~= profile.charId then
			if shownChar then Kit.pop(face, 1.3) end
			shownChar = profile.charId
			Kit.clear(face)
			local pic = Kit.icon(tostring(profile.charId or "duchil"), 30, face)
			pic.AnchorPoint, pic.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		end
		Kit.setText(char, d and d.name or "고물상 없음")
		local lv = tonumber(profile.level) or 1
		Kit.setText(level, "Lv." .. Kit.num(lv))
		if levelWas and lv > levelWas then Kit.pop(level, 1.5) end
		levelWas = lv
		local have = tonumber(profile.scrap) or 0
		Kit.count(scrap, have, { dur = 0.6 })
		if scrapWas and have > scrapWas then Kit.pop(scrapPic, 1.5) end
		scrapWas = have
		local extra = tonumber(profile.shopScrap) or 0
		shopScrap.Visible = extra > 0
		Kit.setText(shopScrap, "+매점 전용 " .. Kit.num(extra))
		local need = math.max(tonumber(profile.xpNeed) or 1, 1)
		xp.set((tonumber(profile.xp) or 0) / need, ("%s / %s"):format(Kit.num(profile.xp), Kit.num(need)))
		note.Visible = profile.canSave == false
		local tier = tierDefs.byId[profile.tier]
		tierLabel.TextColor3 = tier and tier.id > 1 and tier.color or C.text -- the harder tiers show through
	end
	return view
end

----------------------------------------------------------------- build: panels
local function shell(root, w, h, title, icon, accent, onClose)
	Kit.dimmer(root, 0.4)
	local p = Kit.plate({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(w, h), accent = accent, rivets = true, Parent = root })
	Kit.icon(icon, 46, p).Position = UDim2.fromOffset(26, 18)
	Kit.text({ Text = title, size = 34, heavy = true, Position = UDim2.fromOffset(82, 18), Size = UDim2.new(0.5, 0, 0, 46), Parent = p })
	local close = Kit.button({ text = "닫기", size = 21, color = C.plate, textColor = C.text, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -30, 0, 18), Size = UDim2.fromOffset(96, 46), Parent = p, onClick = onClose })
	return p, close
end

-- stat gauge: caption, five notches, value
local function gauge(parent, y, caption, frac, value, color)
	Kit.text({ Text = caption, size = 17, TextColor3 = C.dim, Position = UDim2.fromOffset(14, y), Size = UDim2.fromOffset(70, 24), Parent = parent })
	local track = new("Frame", { BackgroundColor3 = C.ink, Position = UDim2.fromOffset(86, y + 8), Size = UDim2.new(1, -156, 0, 9), Parent = parent }, { Kit.corner(2) })
	new("Frame", { BackgroundColor3 = color, Size = UDim2.fromScale(math.clamp(frac, 0.04, 1), 1), Parent = track }, { Kit.corner(2) })
	Kit.text({ Text = value, size = 18, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.new(1, -68, 0, y), Size = UDim2.fromOffset(56, 24), Parent = parent })
end

function LobbyUI.buildCharacters(root, onClose, onSelect)
	local view = {}
	local p, close = shell(root, 1090, 526, "고물상 명부", "duchil", C.orange, onClose)
	view.panel, view.close = p, close
	local row = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(20, 80), Size = UDim2.new(1, -40, 1, -102), Parent = p }, { Kit.list(true, 14, Enum.HorizontalAlignment.Center) })
	local cards = {}
	for i, d in charDefs.list do
		local color = d.color or C.orange
		local f = Kit.plate({ BackgroundColor3 = C.plate, Size = UDim2.new(0, 250, 1, 0), LayoutOrder = i, Parent = row })
		local stage = Kit.well({ Position = UDim2.fromOffset(10, 10), Size = UDim2.new(1, -20, 0, 128), ClipsDescendants = true, Parent = f })
		new("Frame", { BackgroundColor3 = color, Size = UDim2.fromScale(1, 1), Parent = stage }, {
			Kit.corner(5), new("UIGradient", { Type = Enum.GradientType.Elliptical, Transparency = NumberSequence.new(0.35, 1) }),
		})
		local pic = Kit.icon(d.id, 116, stage)
		pic.AnchorPoint, pic.Position = Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -4)
		-- locked: a dark sheet, a padlock and the level it takes
		local lock = new("Frame", { BackgroundColor3 = C.ink, BackgroundTransparency = 0.3, Size = UDim2.fromScale(1, 1), ZIndex = 4, Visible = false, Parent = stage }, { Kit.corner(5) })
		local pad = Kit.icon("lock", 58, lock)
		pad.AnchorPoint, pad.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		local using = Kit.stamp({ Text = "출근 중", size = 19, color = C.green, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 14), Visible = false, Parent = f })

		Kit.text({ Text = d.name, size = 22, heavy = true, TextXAlignment = XCENTER, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(8, 142), Size = UDim2.new(1, -16, 0, 30), Parent = f })
		Kit.text({ Text = d.desc or "", size = 16, TextColor3 = C.dim, TextWrapped = true, TextXAlignment = XCENTER, TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.fromOffset(12, 172), Size = UDim2.new(1, -24, 0, 58), Parent = f })
		local w = weaponDefs.byId[d.startWeapon]
		if w then Kit.icon(d.startWeapon, 32, f).Position = UDim2.fromOffset(14, 234) end
		Kit.text({ Text = w and w.name or "-", size = 18, heavy = true, TextColor3 = C.orange, Position = UDim2.fromOffset(54, 236), Size = UDim2.new(1, -66, 0, 28), Parent = f })
		gauge(f, 270, "체력", (d.hp or 100) / 160, tostring(d.hp or 100), C.green)
		gauge(f, 295, "속도", ((d.moveSpeed or 1) - 0.7) / 0.6, ("%d%%"):format(math.round((d.moveSpeed or 1) * 100)), C.teal)
		gauge(f, 320, "방어", (d.armor or 0) / 10, tostring(d.armor or 0), C.gold)
		local b = Kit.button({ size = 20, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -14), Size = UDim2.new(1, -24, 0, 50), Parent = f, onClick = function() onSelect(d.id) end })
		cards[d.id] = { frame = f, button = b, lock = lock, using = using, def = d, rim = f:FindFirstChildOfClass("UIStroke") }
	end
	local currentWas
	function view.set(profile)
		local unlocked = type(profile.unlockedChars) == "table" and profile.unlockedChars or {}
		for id, c in cards do
			local need = c.def.unlockLevel or 1
			local open = unlocked[id] == true or (profile.level or 1) >= need
			local current = profile.charId == id
			Kit.setEnabled(c.button, open and not current, C.orange)
			c.button.Text = current and "사용 중" or open and "선택" or ("계정 Lv.%d 필요"):format(need)
			if current then c.button.TextColor3 = C.green end
			c.rim.Color = current and C.green or C.ink
			c.lock.Visible = not open
			if current and currentWas and currentWas ~= id then
				Kit.stampIn(c.using, 0)
				Kit.pop(c.frame, 1.05)
			else
				c.using.Visible = current
			end
		end
		currentWas = profile.charId
	end
	return view
end

-- Difficulty: one card per tier. The chosen one stays selectable, so gamepad focus never falls off it.
function LobbyUI.buildTiers(root, onClose, onSelect)
	local view = {}
	local p, close = shell(root, 900, 470, "난이도", "skull", C.red, onClose)
	view.panel, view.close = p, close
	local row = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(20, 80), Size = UDim2.new(1, -40, 1, -146), Parent = p }, { Kit.list(true, 14, Enum.HorizontalAlignment.Center) })
	Kit.text({ Text = "협동에서는 파티장(발판에 먼저 올라선 사람)의 난이도로 출발한다", size = 18, TextColor3 = C.dim, TextXAlignment = XCENTER, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 30, 1, -18), Size = UDim2.new(1, -60, 0, 30), Parent = p })
	local cards = {}
	for i, d in tierDefs.list do
		local f = Kit.plate({ BackgroundColor3 = C.plate, accent = d.color, Size = UDim2.new(0, 268, 1, 0), LayoutOrder = i, Parent = row })
		Kit.text({ Text = d.name, size = 30, heavy = true, TextColor3 = d.color, TextXAlignment = XCENTER, Position = UDim2.fromOffset(8, 16), Size = UDim2.new(1, -16, 0, 40), Parent = f })
		Kit.text({ Text = d.desc, size = 17, TextColor3 = C.dim, TextWrapped = true, TextXAlignment = XCENTER, TextYAlignment = Enum.TextYAlignment.Top, Position = UDim2.fromOffset(14, 62), Size = UDim2.new(1, -28, 0, 48), Parent = f })
		for n, line in { { "초반 적 강도", 1 + d.add, C.red }, { "막판 적 강도", 1 + d.late, C.red }, { "고철 · 경험치", d.pay, C.gold } } do
			local y = 112 + (n - 1) * 36
			Kit.text({ Text = line[1], size = 18, TextColor3 = C.dim, Position = UDim2.fromOffset(18, y), Size = UDim2.new(0.6, -18, 0, 32), Parent = f })
			Kit.text({ Text = ("%d%%"):format(math.round(line[2] * 100)), size = 26, heavy = true, TextColor3 = line[3], TextXAlignment = XRIGHT, Position = UDim2.new(0.5, 0, 0, y), Size = UDim2.new(0.5, -18, 0, 32), Parent = f })
		end
		local lock = Kit.icon("lock", 34, f)
		lock.AnchorPoint, lock.Position = Vector2.new(1, 0), UDim2.new(1, -14, 0, 18)
		local b = Kit.button({ size = 20, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -14), Size = UDim2.new(1, -24, 0, 50), Parent = f, onClick = function() onSelect(d.id) end })
		cards[d.id] = { frame = f, button = b, lock = lock, def = d, rim = f:FindFirstChildOfClass("UIStroke") }
	end
	local currentWas
	function view.set(profile)
		local current, cleared = tonumber(profile.tier) or 1, tonumber(profile.tierCleared) or 0
		for id, c in cards do
			local on, open = id == current, cleared >= c.def.needs
			local need = tierDefs.byId[c.def.needs]
			Kit.setEnabled(c.button, open or on, on and C.green or C.orange)
			c.button.Text = on and "선택됨" or open and "선택" or ("%s 1회 클리어 필요"):format(need and need.name or "")
			c.rim.Color = on and C.green or C.ink
			c.lock.Visible = not open
			if on then
				view.focus = c.button
				if view.live and currentWas ~= id then Kit.pop(c.frame, 1.05) end
			end
		end
		currentWas = current
	end
	return view
end

-- tolerant readers for Defs.Workbench
local function maxRank(d) return tonumber(d.maxRank) or (type(d.costs) == "table" and #d.costs) or 5 end
local function costAt(d, rank)
	if type(d.costs) == "table" then return tonumber(d.costs[rank + 1]) end
	return tonumber(d.cost)
end
local function effect(d, rank)
	if type(d.valueText) == "function" then
		local ok, s = pcall(d.valueText, rank)
		if ok and type(s) == "string" then return s end
	end
	return ("%d단계"):format(rank)
end
local BENCH_ICON = {
	damageMul = "sharp_file", maxHp = "heart", armor = "shield", regen = "patch_kit", moveSpeedMul = "coil_insoles",
	pickupRange = "horseshoe_magnet", xpMul = "xp", luck = "lucky_nut",
}

function LobbyUI.buildWorkbench(root, onClose, onBuy)
	local view = {}
	local p, close = shell(root, 960, 532, "작업대", "whirl_wrench", C.teal, onClose)
	view.panel, view.close = p, close
	local purse = Kit.well({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -140, 0, 19), Size = UDim2.fromOffset(170, 44), Parent = p })
	Kit.icon("scrap", 34, purse).Position = UDim2.fromOffset(8, 5)
	local scrap = Kit.text({ size = 26, heavy = true, TextColor3 = C.gold, TextXAlignment = XRIGHT, Position = UDim2.fromOffset(46, 0), Size = UDim2.new(1, -58, 1, 0), Parent = purse })
	local scroll = Kit.well({
		class = "ScrollingFrame", Position = UDim2.fromOffset(20, 80), Size = UDim2.new(1, -40, 1, -104),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 10, ScrollBarImageColor3 = C.edge, Parent = p,
	})
	Kit.list(false, 9).Parent = scroll
	Kit.pad(12, 12).Parent = scroll
	local rows = {}
	for i, d in benchDefs.list do
		local color = typeof(d.color) == "Color3" and d.color or C.teal
		local f = Kit.plate({ BackgroundColor3 = C.plate, Size = UDim2.new(1, -10, 0, 88), LayoutOrder = i, Parent = scroll })
		local tile = new("Frame", { BackgroundColor3 = color:Lerp(C.ink, 0.35), Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(64, 64), Parent = f }, { Kit.corner(6), new("UIStroke", { Color = C.ink, Thickness = 2 }) })
		local pic = Kit.icon(BENCH_ICON[d.stat] or "scrap", 50, tile)
		pic.AnchorPoint, pic.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		Kit.text({ Text = d.name or d.id, size = 22, heavy = true, Position = UDim2.fromOffset(90, 8), Size = UDim2.new(1, -560, 0, 30), Parent = f })
		Kit.text({ Text = d.desc or "", size = 17, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(90, 37), Size = UDim2.new(1, -540, 0, 24), Parent = f })
		local pips = Kit.pips(f, { Position = UDim2.fromOffset(90, 67), Size = UDim2.fromOffset(240, 11) })
		local value = Kit.text({ size = 18, heavy = true, TextWrapped = true, TextXAlignment = XCENTER, Position = UDim2.new(1, -440, 0, 8), Size = UDim2.new(0, 236, 1, -16), Parent = f })
		local b = Kit.button({ size = 22, color = C.teal, icon = "scrap", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -16, 0.5, 0), Size = UDim2.fromOffset(166, 56), Parent = f, onClick = function() onBuy(d.id) end })
		rows[d.id] = { def = d, frame = f, tile = tile, pips = pips, value = value, button = b, color = color }
	end
	function view.set(profile)
		-- shopScrap is not counted here: the workbench only takes scrap that was earned
		local have = tonumber(profile.scrap) or 0
		Kit.count(scrap, have, { dur = 0.5 })
		local ranks = type(profile.workbench) == "table" and profile.workbench or {}
		for id, r in rows do
			local rank, max = tonumber(ranks[id]) or 0, maxRank(r.def)
			r.pips(rank, max, r.color)
			if view.live and r.rank and rank > r.rank then
				Kit.flash(r.frame, r.color, 0.5, 0.1)
				Kit.pop(r.tile, 1.4)
				if Kit.bus then Kit.bus.fire("Sfx", "buy") end
			end
			r.rank = rank
			local cost = rank < max and costAt(r.def, rank) or nil
			if rank >= max or not cost then
				r.value.Text = effect(r.def, rank)
				r.value.TextColor3 = C.gold
				Kit.setEnabled(r.button, false)
				r.button.Text = "최대"
			else
				r.value.Text = rank > 0 and effect(r.def, rank) .. "\n▶ " .. effect(r.def, rank + 1) or "▶ " .. effect(r.def, 1)
				r.value.TextColor3 = C.text
				Kit.setEnabled(r.button, have >= cost, C.teal)
				r.button.Text = Kit.num(cost)
			end
		end
	end
	return view
end

----------------------------------------------------------------- build: toasts
function LobbyUI.buildToasts(root)
	local stack = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -104), Size = UDim2.fromOffset(620, 120), Parent = root,
	}, { Kit.list(false, 5, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Bottom) })
	local order, live = 0, {}
	return function(text, kind)
		-- the same line again: just refresh it
		for _, t in live do
			if t.text == text then t.untilAt = os.clock() + 3; Kit.pop(t.frame, 0.92); return end
		end
		order += 1
		local warn = kind == "warn"
		local color = warn and C.orange or C.teal
		local f = Kit.plate({ Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = order, stroke = color, flat = true, Parent = stack })
		local badge = new("TextLabel", {
			Text = warn and "!" or "i", FontFace = Kit.FONT_HEAVY, TextSize = 16, TextColor3 = C.ink, BackgroundColor3 = color,
			Position = UDim2.fromOffset(6, 6), Size = UDim2.fromOffset(20, 20), Parent = f,
		}, { Kit.corner(4) })
		local label = Kit.text({ Text = text, size = 15, heavy = true, Position = UDim2.fromOffset(33, 0), Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, Parent = f })
		new("UIPadding", { PaddingRight = UDim.new(0, 12), Parent = label })
		Kit.pop(f, 0.5)
		if warn then Kit.shake(badge, 14, 0.4) end
		local t = { text = text, frame = f, untilAt = os.clock() + 3 }
		table.insert(live, t)
		if #live > 3 then
			live[1].frame:Destroy()
			table.remove(live, 1)
		end
		task.spawn(function()
			while os.clock() < t.untilAt do task.wait(0.2) end
			local i = table.find(live, t)
			if i then
				table.remove(live, i)
				local s = f:FindFirstChildOfClass("UIScale")
				if s then Kit.tween(s, 0.12, { Scale = 0 }, nil, Enum.EasingDirection.In) end
				task.wait(0.12)
				f:Destroy()
			end
		end)
	end
end

----------------------------------------------------------------- controller
local player
local stripGui, hintGui, strip
local panels = {} -- [name] = { gui, view }
local openName
local toast
local profile = { level = 1, xp = 0, xpNeed = 100, scrap = 0, unlockedChars = {}, workbench = {} }
local gotProfile = false
local busyUntil = 0

local function closePanel()
	if not openName then return end
	panels[openName].gui.Enabled = false
	panels[openName].view.live = false
	openName = nil
	Kit.setMenu("lobby", false)
end

local function openPanel(name)
	local p = panels[name]
	if not p or (player:GetAttribute("RunId") or 0) ~= 0 then return end
	if openName and openName ~= name then
		panels[openName].gui.Enabled = false
		panels[openName].view.live = false
	end
	openName = name
	p.view.set(profile)
	p.view.live = true
	p.gui.Enabled = true
	Kit.pop(p.view.panel, 0.88)
	Kit.setMenu("lobby", true)
	ctx.Bus.fire("PanelOpened", name)
	Kit.focus(p.view.focus or p.view.close)
	ctx.Bus.fire("Sfx", "ui_open")
	if not gotProfile then ctx.Net.send("RequestProfile") end
end

local function render()
	strip.set(profile)
	if openName then panels[openName].view.set(profile) end
end

-- one request at a time; the ProfileSync answer clears it
local function request(remote, id)
	if os.clock() < busyUntil then return end
	busyUntil = os.clock() + 0.8
	ctx.Net.send(remote, id)
end

function LobbyUI.loadDefs(shared)
	charDefs, weaponDefs, benchDefs = Kit.defs(shared, "Characters"), Kit.defs(shared, "Weapons"), Kit.defs(shared, "Workbench")
	tierDefs = Kit.defs(shared, "Tiers")
end

function LobbyUI.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	player = Players.LocalPlayer
	LobbyUI.loadDefs(ctx.Shared)
	pcall(function() player:WaitForChild("PlayerGui").ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor end)

	local root, below
	local muted = false
	local function ask(name) return function() ctx.Bus.fire("OpenPanel", name) end end
	stripGui, root = Kit.topbar("TT_Lobby", 10, 360)
	hintGui, below = Kit.screen("TT_LobbyHint", 8)
	strip = LobbyUI.buildStrip(root, below, {
		character = ask("Character"), workbench = ask("Workbench"), shop = ask("Shop"), daily = ask("Daily"),
		perks = ask("Perks"), tier = ask("Tier"), settings = ask("Settings"),
	})
	Kit.onInput(strip.setMode)
	ctx.Bus.on("AudioMute", function(on) muted = on end)

	local g1, r1 = Kit.screen("TT_Characters", 25, true)
	g1.Enabled = false
	panels.Character = { gui = g1, view = LobbyUI.buildCharacters(r1, closePanel, function(id) request("SelectCharacter", id) end) }
	local g2, r2 = Kit.screen("TT_Workbench", 25, true)
	g2.Enabled = false
	panels.Workbench = { gui = g2, view = LobbyUI.buildWorkbench(r2, closePanel, function(id) request("BuyUpgrade", id) end) }

	local g3, r3 = Kit.screen("TT_Tiers", 25, true)
	g3.Enabled = false
	panels.Tier = { gui = g3, view = LobbyUI.buildTiers(r3, closePanel, function(id)
		if id ~= profile.tier then request("TierSet", id) end
	end) }

	local _, toastRoot = Kit.screen("TT_Toasts", 60)
	toast = LobbyUI.buildToasts(toastRoot)

	ctx.Net.on("ProfileSync", function(p)
		if type(p) ~= "table" then return end
		profile, gotProfile, busyUntil = p, true, 0
		render()
	end)
	ctx.Net.on("MetaSync", function(meta)
		local daily = type(meta) == "table" and meta.daily
		strip.setAlert(type(daily) == "table" and daily.canClaim == true)
	end)
	ctx.Net.on("OpenMenu", function(name) openPanel(name) end)
	ctx.Bus.on("OpenPanel", function(name) openPanel(name) end)
	ctx.Bus.on("PanelOpened", function(name)
		if openName and name ~= openName then closePanel() end
	end)
	ctx.Net.on("Notice", function(text, kind)
		if type(text) == "string" and text ~= "" then toast(text, kind) end
	end)
	ctx.Bus.on("Action:Menu", function(pressed) if pressed then closePanel() end end)

	local function mode()
		local inRun = (player:GetAttribute("RunId") or 0) ~= 0
		if not inRun and not stripGui.Enabled then Kit.slide(strip.frame, 0, -110, 0.4) end
		stripGui.Enabled, hintGui.Enabled = not inRun, not inRun
		if inRun then closePanel() end
	end
	player:GetAttributeChangedSignal("RunId"):Connect(mode)
	mode()
	-- attributes arrive before ProfileSync, so the strip is never empty
	local function fromAttributes()
		if gotProfile then return end
		profile.charId = player:GetAttribute("CharId") or profile.charId or (charDefs.list[1] and charDefs.list[1].id)
		profile.level = player:GetAttribute("AccountLevel") or profile.level
		render()
	end
	player:GetAttributeChangedSignal("CharId"):Connect(fromAttributes)
	player:GetAttributeChangedSignal("AccountLevel"):Connect(fromAttributes)
	fromAttributes()
end

function LobbyUI.start()
	-- the profile may still be loading on the server: ask a few times
	task.spawn(function()
		for i = 1, 6 do
			if gotProfile then break end
			ctx.Net.send("RequestProfile")
			task.wait(1.5 * i)
		end
	end)
	while true do
		task.wait(6)
		if stripGui.Enabled and not Kit.anyMenu() then strip.nudge() end
	end
end

return LobbyUI
