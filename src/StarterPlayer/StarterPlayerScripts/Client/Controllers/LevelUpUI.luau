--!nonstrict
-- Level-up / chest / stake card picker (owner: UI / POLISH). The server owns the offer; this only shows it and answers.
local Players = game:GetService("Players")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local CENTER = Enum.HorizontalAlignment.Center
local XCENTER = Enum.TextXAlignment.Center

local LevelUpUI = {}
local ctx

local KIND = {
	weapon = "무기", module = "모듈", part = "부품", stat = "능력치", heal = "회복", bolts = "볼트",
}
local TITLE = { level = "레벨 업! 하나 골라라", chest = "궤짝 개봉! 하나 챙겨라", stake = "충전탑 가동 완료! 하나 골라라" }
local MAX = { weapon = 8, module = 5 }
-- cards without a pictogram of their own
local ICON = { part = "scrap", stat = "xp", heal = "heart", bolts = "bolt" }
local PAD_KEY = { "◀", "▲", "▶" }

local function iconFor(card)
	local id = tostring(card.id or "")
	if Kit.hasIcon(id) then return id end
	return ICON[card.kind] or "scrap"
end

local CARD_W, CARD_H = 292, 374

-- Pure: one card in a holder that the row layout owns, so the card itself can move freely.
local function buildCard(parent, i, card, onPick)
	local tier = math.clamp(tonumber(card.rarity) or 1, 1, 4)
	local rarity = Kit.RARITY[tier]
	local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromOffset(CARD_W, CARD_H), LayoutOrder = i, Parent = parent })
	local b = new("TextButton", {
		Text = "", AutoButtonColor = false, BackgroundColor3 = C.steel, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1), Parent = holder,
	}, { Kit.corner(8), Kit.stroke(rarity.color, tier >= 3 and 5 or 4) })
	Kit.bevel(b)
	Kit.shadow(b, 9, 0.4)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(196, 182, 174)), Parent = b })
	Kit.focusable(b)

	local head = new("Frame", { BackgroundColor3 = rarity.color, Size = UDim2.new(1, -8, 0, 40), Position = UDim2.fromOffset(4, 4), Parent = b }, { Kit.corner(5) })
	new("UIShadow", { Inset = true, Color = Color3.new(), Transparency = 0.7, BlurRadius = UDim.new(0, 0), Offset = UDim2.fromOffset(0, -4), Parent = head })
	local cap, setCap = Kit.keycap(tostring(i), head, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, -2) })
	local kind = Kit.text({ Text = KIND[card.kind] or "보급", size = 21, heavy = true, TextColor3 = C.ink, Position = UDim2.fromOffset(46, -1), Size = UDim2.new(0.5, 0, 1, 0), Parent = head })
	Kit.text({ Text = rarity.name, size = 18, heavy = true, TextColor3 = C.ink, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(0.5, -12, 0, -1), Size = UDim2.new(0.5, 0, 1, 0), Parent = head })

	-- glow in the rarity colour behind the pictogram
	new("Frame", { BackgroundColor3 = rarity.color, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0, 104), Size = UDim2.fromOffset(200, 116), Parent = b }, {
		new("UIGradient", { Type = Enum.GradientType.Elliptical, Transparency = NumberSequence.new(tier >= 3 and 0.25 or 0.55, 1) }),
	})
	local pic = Kit.icon(iconFor(card), 104, b)
	pic.AnchorPoint, pic.Position = Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0, 104)

	local name = Kit.text({
		Text = tostring(card.name or "?"), size = 29, heavy = true, TextScaled = true, TextXAlignment = XCENTER,
		Position = UDim2.fromOffset(14, 160), Size = UDim2.new(1, -28, 0, 36), Parent = b,
	})
	new("UITextSizeConstraint", { MaxTextSize = 30, MinTextSize = 16, Parent = name })
	local level, max = tonumber(card.level), MAX[card.kind]
	if max and level then
		local line = card.isNew and "새로 장착" or level >= max and ("Lv.%d  최대!"):format(level) or ("Lv.%d ▶ Lv.%d"):format(level - 1, level)
		Kit.text({ Text = line, size = 20, heavy = true, TextColor3 = card.isNew and C.green or level >= max and C.gold or C.orange, TextXAlignment = XCENTER, Position = UDim2.fromOffset(14, 197), Size = UDim2.new(1, -28, 0, 26), Parent = b })
		Kit.pips(b, { Position = UDim2.fromOffset(40, 228), Size = UDim2.new(1, -80, 0, 11) })(level, max, rarity.color)
	elseif card.kind == "part" and level and level > 1 then
		Kit.text({ Text = ("%d개째"):format(level), size = 20, heavy = true, TextColor3 = C.orange, TextXAlignment = XCENTER, Position = UDim2.fromOffset(14, 201), Size = UDim2.new(1, -28, 0, 26), Parent = b })
	else
		new("Frame", { BackgroundColor3 = C.edge, Position = UDim2.fromOffset(60, 214), Size = UDim2.new(1, -120, 0, 2), Parent = b })
	end
	local desc = Kit.text({
		Text = tostring(card.desc or ""), size = 22, TextWrapped = true, TextScaled = true, TextXAlignment = XCENTER,
		Position = UDim2.fromOffset(18, 248), Size = UDim2.new(1, -36, 0, 92), Parent = b,
	})
	new("UITextSizeConstraint", { MaxTextSize = 22, MinTextSize = 14, Parent = desc })
	local hint = Kit.text({ size = 16, TextColor3 = C.dim, TextXAlignment = XCENTER, Position = UDim2.new(0, 0, 1, -30), Size = UDim2.new(1, 0, 0, 22), Parent = b })
	if card.isNew then
		Kit.sticker({ Text = "NEW", size = 24, color = C.green, Rotation = 9, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 8, 0, 52), Parent = b })
	end
	-- one sweep of light over the better cards
	local shine
	if tier >= 3 then
		shine = new("UIGradient", { Rotation = 25, Offset = Vector2.new(-1, 0), Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.42, 1), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(0.58, 1), NumberSequenceKeypoint.new(1, 1),
		}) })
		new("Frame", { BackgroundColor3 = rarity.color:Lerp(Color3.new(1, 1, 1), 0.6), Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = b }, { Kit.corner(8), shine })
	end

	local scale = new("UIScale", { Parent = b })
	local self = { button = b, holder = holder, scale = scale, name = name, busy = false }
	local function hover(on)
		if self.busy then return end
		Kit.tween(scale, 0.12, { Scale = on and 1.05 or 1 })
		Kit.tween(b, 0.12, { Position = UDim2.new(0.5, 0, 0.5, on and -8 or 0) })
		if on then
			Kit.shake(pic, 7, 0.3)
			if Kit.bus then Kit.bus.fire("Sfx", "tick") end
		end
	end
	b.MouseEnter:Connect(function() if Kit.input() ~= "touch" then hover(true) end end)
	b.MouseLeave:Connect(function() hover(false) end)
	b.SelectionGained:Connect(function() hover(true) end)
	b.SelectionLost:Connect(function() hover(false) end)
	b.Activated:Connect(function() onPick(i) end)

	function self.setHint(mode)
		cap.Visible = mode ~= "touch"
		kind.Position = UDim2.fromOffset(mode == "touch" and 14 or 46, -1)
		setCap(mode == "pad" and PAD_KEY[i] or tostring(i))
		hint.Text = mode == "keys" and "" or mode == "pad" and "A로 선택" or "눌러서 선택"
	end
	-- the whole hand is on the table after 0.32 s
	function self.deal()
		if not Kit.calm() then
			local wait = (i - 1) * 0.05
			scale.Scale = 0.55
			b.Position, b.Rotation = UDim2.new(0.5, (2 - i) * 120, 0.5, 260), (i - 2) * -14
			Kit.tween(scale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back, nil, wait)
			Kit.tween(b, 0.22, { Position = UDim2.fromScale(0.5, 0.5), Rotation = 0 }, Enum.EasingStyle.Quint, nil, wait)
		end
		if shine then Kit.tween(shine, 0.7, { Offset = Vector2.new(1, 0) }, Enum.EasingStyle.Linear, nil, 0.3) end
	end
	function self.picked(mine)
		self.busy = true
		if mine then
			holder.ZIndex = 5
			Kit.flash(b, Color3.new(1, 1, 1), 0.3, 0.1)
			Kit.tween(scale, 0.18, { Scale = 1.16 }, Enum.EasingStyle.Back)
			Kit.tween(b, 0.18, { Position = UDim2.new(0.5, 0, 0.5, -14), Rotation = 0 })
		else
			Kit.tween(b, 0.24, { Position = UDim2.new(0.5, 0, 0.5, 620), Rotation = i % 2 == 0 and 16 or -18 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		end
	end
	return self
end

-- Pure: the whole screen. actions: { pick(i | "reroll" | "skip") }
function LevelUpUI.build(root, actions)
	local view = { cards = {} }
	local dim = Kit.dimmer(root, 0.42)
	local col = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(980, 540), Parent = root,
	})
	local title = Kit.text({ size = 40, heavy = true, outline = true, TextColor3 = C.gold, TextXAlignment = XCENTER, Size = UDim2.new(1, 0, 0, 46), Parent = col })
	local queued = Kit.sticker({ size = 17, color = C.gold, Rotation = 3, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -20, 0, 14), Visible = false, Parent = col })
	local time = Kit.bar({ color = C.teal, size = 14, Position = UDim2.new(0.5, -240, 0, 52), Size = UDim2.fromOffset(480, 16), Parent = col })
	local row = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 84), Size = UDim2.new(1, 0, 0, CARD_H), Parent = col }, { Kit.list(true, 26, CENTER, Enum.VerticalAlignment.Center) })
	local foot = new("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 0, 1, -62), Size = UDim2.new(1, 0, 0, 58), Parent = col }, { Kit.list(true, 20, CENTER, Enum.VerticalAlignment.Center) })
	local reroll = Kit.button({ size = 21, color = C.teal, key = "R", Size = UDim2.fromOffset(300, 52), LayoutOrder = 1, Parent = foot, onClick = function() actions.pick("reroll") end })
	local skip = Kit.button({ size = 21, color = C.plate, textColor = C.text, key = "X", Size = UDim2.fromOffset(300, 52), LayoutOrder = 2, Parent = foot, onClick = function() actions.pick("skip") end })

	local rerolls = 0
	function view.setMode(mode)
		view.mode = mode
		for _, c in view.cards do c.setHint(mode) end
		reroll.Text = ("다시 뽑기  %d회"):format(rerolls) .. (mode == "pad" and "  [Y]" or "")
		skip.Text = "건너뛰고 볼트 받기" .. (mode == "pad" and "  [B]" or "")
	end
	function view.show(offer, live)
		Kit.clear(row)
		view.cards = {}
		title.Text = TITLE[offer.kind] or TITLE.level
		local q = tonumber(offer.queued) or 0
		queued.Visible = q > 0
		queued.Text = ("뒤에 %d번 더!"):format(q)
		rerolls = tonumber(offer.rerolls) or 0
		Kit.setEnabled(reroll, rerolls > 0, C.teal)
		-- solo is paused, so the world goes dark; in co-op the fight goes on behind the cards
		dim.BackgroundTransparency = live and 0.62 or 0.32
		for i, card in offer.cards or {} do
			if i <= 3 then view.cards[i] = buildCard(row, i, card, actions.pick) end
		end
		view.setMode(view.mode or "keys")
		Kit.pop(title, 1.5)
		for _, c in view.cards do c.deal() end
	end
	local lastSec
	function view.setTime(left, total)
		time.set(total > 0 and left / total or 0, ("%d초"):format(math.ceil(left)), true)
		time.fill.BackgroundColor3 = left < 4 and C.red or C.teal
		local sec = math.ceil(left)
		if sec ~= lastSec then
			lastSec = sec
			if left < 4 and left > 0 then Kit.pop(time.frame, 1.12) end
		end
	end
	-- the chosen card punches forward and the others drop off the table while the server answers
	function view.markPicked(i)
		for k, c in view.cards do c.picked(k == i) end
	end
	return view
end

----------------------------------------------------------------- controller
local gui, view
local offer, deadline, answered, answeredAt
local closeToken = 0

local function isCoop()
	local runs = game:GetService("ReplicatedStorage"):FindFirstChild("Runs")
	local folder = runs and runs:FindFirstChild("Run_" .. tostring(Players.LocalPlayer:GetAttribute("RunId")))
	return folder ~= nil and folder:GetAttribute("Mode") == "Coop"
end

local function close(instant)
	offer = nil
	closeToken += 1
	local mine = closeToken
	local function hide()
		if mine ~= closeToken then return end -- the next queued offer already arrived
		gui.Enabled = false
		Kit.setMenu("levelup", false)
	end
	if instant then hide() else task.delay(0.17, hide) end
end

local function pick(choice)
	if not offer or answered then return end
	if choice == "reroll" then
		if (tonumber(offer.rerolls) or 0) <= 0 then
			ctx.Bus.fire("Sfx", "deny")
			return
		end
	elseif type(choice) == "number" then
		if not view.cards[choice] then return end
		view.markPicked(choice)
		ctx.Bus.fire("Sfx", "card_pick")
		ctx.Bus.fire("Sfx", "equip")
	end
	answered, answeredAt = true, os.clock()
	ctx.Net.send("LevelUpPick", offer.offerId, choice)
end

local function onOffer(p)
	if type(p) ~= "table" then return end
	if p.closed then
		if offer and offer.offerId == p.offerId then close(false) end
		return
	end
	if type(p.cards) ~= "table" or #p.cards == 0 then return end
	closeToken += 1
	offer, answered = p, false
	deadline = os.clock() + (tonumber(p.timeout) or 12)
	view.show(p, isCoop())
	view.setTime(tonumber(p.timeout) or 12, tonumber(p.timeout) or 12)
	gui.Enabled = true
	Kit.setMenu("levelup", true)
	ctx.Bus.fire("Sfx", p.kind == "chest" and "chest" or "levelup")
	if view.cards[1] then Kit.focus(view.cards[1].button) end
end

function LevelUpUI.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	MAX.weapon, MAX.module = ctx.Config.SLOTS.WEAPON_MAX, ctx.Config.SLOTS.MODULE_MAX
	local root
	gui, root = Kit.screen("TT_LevelUp", 30, true, 0.85) -- smaller than the lobby panels: the fight goes on behind it in co-op
	gui.Enabled = false
	view = LevelUpUI.build(root, { pick = pick })
	Kit.onInput(view.setMode)

	ctx.Net.on("LevelUpOffer", onOffer)
	ctx.Net.on("RunEnd", function() close(true) end)
	for i = 1, 3 do
		ctx.Bus.on("Action:Card" .. i, function(pressed) if pressed then pick(i) end end)
	end
	ctx.Bus.on("Action:Reroll", function(pressed) if pressed then pick("reroll") end end)
	ctx.Bus.on("Action:Skip", function(pressed) if pressed then pick("skip") end end)
	local player = Players.LocalPlayer
	player:GetAttributeChangedSignal("RunId"):Connect(function()
		if player:GetAttribute("RunId") == 0 then close(true) end
	end)
end

function LevelUpUI.start()
	while true do
		if offer then
			local left = math.max(0, deadline - os.clock())
			view.setTime(left, tonumber(offer.timeout) or 12)
			-- the answer got lost or was refused: let the player try again
			if answered and os.clock() - answeredAt > 2.5 then
				answered = false
				view.show(offer, isCoop())
			end
			-- never trap the player behind a dead offer
			if os.clock() > deadline + 6 then close(true) end
			task.wait(0.05)
		else
			task.wait(0.15)
		end
	end
end

return LevelUpUI
