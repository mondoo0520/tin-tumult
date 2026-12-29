--!nonstrict
-- Daily check-in panel "출근 도장" (owner: ATTEND). Shows MetaSync.daily and asks for the stamp; the server decides.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local HUD = script.Parent:WaitForChild("HUD")
local Kit = require(HUD:WaitForChild("UiKit"))
local Icons = require(HUD:WaitForChild("Icons"))
local C, new = Kit.C, Kit.new
local XCENTER, XRIGHT = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right

local DailyUI = {}

local PANEL_W, PANEL_H = 1070, 505
local AREA_H = 286        -- height of the stamp card
local GAP = 10
local PER_ROW = 7
local STAMP_ROT = -14

local shopDefs = { byId = {} }
local milestones = {}

function DailyUI.loadDefs(shared)
	shopDefs = Kit.defs(shared, "Shop")
	milestones = Kit.defs(shared, "Daily").raw.MILESTONES or {}
end

local function hms(sec: number): string
	sec = math.max(0, math.ceil(sec))
	return ("%02d:%02d:%02d"):format(sec // 3600, sec // 60 % 60, sec % 60)
end

-- "도장 12번 더 찍으면 '칭호: 개근상'" for the nearest gift not reached yet, or nil
local function milestoneText(total): string?
	if type(total) ~= "number" then return nil end
	local best
	for _, m in milestones do
		if m.total > total and (not best or m.total < best.total) then best = m end
	end
	if not best then return nil end
	local item = best.items and shopDefs.byId[best.items[1]]
	return ("도장 %d번 더 찍으면 %s"):format(best.total - total, item and ("「%s」"):format(item.name) or "특별 선물")
end

----------------------------------------------------------------- build
-- A rubber stamp mark: red ring with a word, slightly crooked.
local function stampMark(parent, px: number, y: number)
	local f = new("Frame", {
		Name = "Stamp", BackgroundColor3 = C.ink, BackgroundTransparency = 0.45, AnchorPoint = Vector2.new(0.5, 0.5), Rotation = STAMP_ROT,
		Position = UDim2.fromScale(0.5, y), Size = UDim2.fromOffset(px, px), ZIndex = 6, Parent = parent,
	}, { Kit.corner(px), Kit.stroke(C.red, 5), new("UIScale", {}) })
	new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -16, 1, -16), Parent = f,
	}, { Kit.corner(px), Kit.stroke(C.red, 2) })
	Kit.text({ Text = "출근", size = math.floor(px * 0.32), heavy = true, TextColor3 = C.red, TextXAlignment = XCENTER, Size = UDim2.fromScale(1, 1), ZIndex = 7, Parent = f })
	return f
end

local function rewardLine(parent, icon: string, text: string, color, y: number, tint, size: number?)
	local row = new("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 32), Parent = parent,
	}, { Kit.list(true, 6, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center) })
	local pic = Icons.make(icon, 28, row, tint and { tint = tint } or nil)
	pic.LayoutOrder = 1
	Kit.text({ Text = text, size = size or 20, heavy = true, TextColor3 = color, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 28), LayoutOrder = 2, Parent = row })
end

local function buildCell(parent, i: number, reward, x: number, y: number, w: number, h: number)
	local big = reward.big == true
	local tall = h > 200
	local f = Kit.plate({
		Name = "Day" .. i, BackgroundColor3 = C.plate, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h),
		stroke = big and C.gold or C.edge, accent = big and C.gold or nil, Parent = parent,
	})
	Kit.text({ Text = i .. "일", size = big and 26 or 22, heavy = true, TextColor3 = big and C.gold or C.text, TextXAlignment = XCENTER, Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 30), Parent = f })
	local body = new("Frame", { Name = "Body", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 46), Size = UDim2.new(1, 0, 1, -50), Parent = f })
	local at = 0
	-- more than one kind of ticket: one line each (name and count together) so the cell does not overflow
	local ticketIds = {}
	for id in reward.tickets or {} do table.insert(ticketIds, id) end
	table.sort(ticketIds)
	local compact = #ticketIds > 1
	if big and tall then
		local px = compact and 46 or 64
		local gift = Icons.make("gift", px, body, { tint = C.gold })
		gift.AnchorPoint, gift.Position = Vector2.new(0.5, 0), UDim2.fromScale(0.5, 0)
		at = px + 8
	elseif tall then
		at = 26
	end
	if reward.scrap > 0 then rewardLine(body, "scrap", "+" .. Kit.num(reward.scrap), C.gold, at); at += 36 end
	if reward.xp > 0 then rewardLine(body, "xp", "+" .. Kit.num(reward.xp), C.teal, at); at += 36 end
	for _, id in ticketIds do
		local n = reward.tickets[id]
		local item = shopDefs.byId[id]
		local name = item and item.name or "쿠폰"
		if compact then
			rewardLine(body, item and item.icon or "ticket", name .. " " .. n .. "장", C.text, at, item and item.tint, 16)
			at += 34
		else
			rewardLine(body, item and item.icon or "ticket", n .. "장", C.text, at, item and item.tint)
			if tall then
				Kit.text({ Text = name, size = 16, TextColor3 = C.dim, TextXAlignment = XCENTER, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(4, at + 32), Size = UDim2.new(1, -8, 0, 20), Parent = body })
			end
			at += 56
		end
	end
	local shade = new("Frame", { Name = "Shade", BackgroundColor3 = C.ink, BackgroundTransparency = 0.45, Size = UDim2.fromScale(1, 1), ZIndex = 5, Visible = false, Parent = f }, { Kit.corner(6) })
	local tag = new("TextLabel", {
		Text = "오늘", FontFace = Kit.FONT_HEAVY, TextSize = 16, TextColor3 = C.ink, BackgroundColor3 = C.orange, ZIndex = 8, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromOffset(58, 24), Parent = f,
	}, { Kit.corner(5) })
	local mark = stampMark(f, math.min(w, h) - 34, tall and not big and 0.8 or 0.56) -- below the amounts when there is room
	mark.Visible = false
	return { frame = f, shade = shade, mark = mark, tag = tag, big = big, stroke = f:FindFirstChildOfClass("UIStroke") }
end

-- actions: { close, claim }. Works on any GuiObject root, so it can be looked at without a running client.
function DailyUI.build(root, actions)
	local view = { cells = {} }
	Kit.dimmer(root, 0.4)
	local p = Kit.plate({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PANEL_W, PANEL_H),
		accent = C.orange, rivets = true, Parent = root,
	})
	view.panel = p
	local ic = Icons.make("stamp", 44, p)
	ic.Position = UDim2.fromOffset(26, 19)
	Kit.text({ Text = "출근 도장", size = 32, heavy = true, Position = UDim2.fromOffset(80, 18), Size = UDim2.fromOffset(220, 46), Parent = p })
	local streak = Kit.text({ size = 23, heavy = true, TextColor3 = C.orange, TextXAlignment = XRIGHT, Position = UDim2.new(1, -640, 0, 14), Size = UDim2.fromOffset(496, 30), Parent = p })
	local goal = Kit.text({ size = 16, TextColor3 = C.dim, TextXAlignment = XRIGHT, Position = UDim2.new(1, -640, 0, 43), Size = UDim2.fromOffset(496, 24), Parent = p })
	view.close = Kit.button({
		text = "닫기", size = 21, color = C.plate, textColor = C.text, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -24, 0, 18), Size = UDim2.fromOffset(96, 46), Parent = p, onClick = actions.close,
	})

	-- the card scrolls only when the cycle needs more than one row
	local card = new("ScrollingFrame", {
		Name = "Card", BackgroundTransparency = 1, Position = UDim2.fromOffset(20, 76), Size = UDim2.new(1, -40, 0, AREA_H + 24), Selectable = false,
		CanvasSize = UDim2.new(), ScrollBarThickness = 8, ScrollBarImageColor3 = C.edge, ScrollingDirection = Enum.ScrollingDirection.Y, Parent = p,
	})
	local empty = Kit.text({ Text = "출근 장부를 펼치는 중...", size = 22, TextColor3 = C.dim, TextXAlignment = XCENTER, Position = UDim2.fromOffset(20, 76), Size = UDim2.new(1, -40, 0, AREA_H), Parent = p })

	local level = Kit.text({ size = 19, heavy = true, Position = UDim2.new(0, 28, 1, -88), Size = UDim2.new(1, -430, 0, 28), Parent = p })
	local note = Kit.text({ size = 17, TextColor3 = C.dim, Position = UDim2.new(0, 28, 1, -58), Size = UDim2.new(1, -430, 0, 26), Parent = p })
	local vipItem = shopDefs.byId.pass_vip
	local vipMul = vipItem and vipItem.perks and tonumber(vipItem.perks.dailyMul) or 1
	local vipHint = Kit.text({ Text = ("단골증이면 도장 보상 ×%g"):format(vipMul), size = 15, TextColor3 = C.dim, Visible = false, Position = UDim2.new(0, 28, 1, -35), Size = UDim2.new(1, -430, 0, 20), Parent = p })
	view.claim = Kit.button({
		text = "도장 찍기", size = 28, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -22), Size = UDim2.fromOffset(360, 68),
		Parent = p, onClick = actions.claim,
	})

	local signature
	local function rebuild(d)
		local parts = {}
		for _, r in d.rewards do
			table.insert(parts, ("%d:%d:%s"):format(r.scrap, r.xp, tostring(r.big)))
			for id, n in r.tickets or {} do table.insert(parts, id .. n) end
		end
		local sig = table.concat(parts, "|")
		if sig == signature then return end
		signature = sig
		Kit.clear(card)
		table.clear(view.cells)
		local n = #d.rewards
		local rows = math.ceil(n / PER_ROW)
		local cols = math.min(n, PER_ROW)
		local width = PANEL_W - 40 - 12
		local bigs = 0
		if rows == 1 then
			for _, r in d.rewards do if r.big then bigs += 1 end end
		end
		-- in a single row the big cell is 1.45 cells wide
		local unit = math.min(200, (width - GAP * (cols - 1)) / (cols + bigs * 0.45))
		local h = rows == 1 and AREA_H or 176
		local x, y = 2, 14
		for i, r in d.rewards do
			if i > 1 and (i - 1) % PER_ROW == 0 then x = 2; y += h + GAP end
			local w = (rows == 1 and r.big) and unit * 1.45 or unit
			view.cells[i] = buildCell(card, i, r, x, y, w, h)
			x += w + GAP
		end
		card.ClipsDescendants = rows > 1 -- a single row lets the falling stamp stick out
		card.CanvasSize = rows > 1 and UDim2.fromOffset(0, y + h + 6) or UDim2.new()
	end

	-- d = MetaSync.daily, dailyMul = perk multiplier already inside the amounts, vip = nil when not known
	function view.set(d, accountLevel: number, dailyMul: number, vip: boolean?)
		vipHint.Visible = vip == false and vipMul > 1
		empty.Visible = false
		rebuild(d)
		-- after the last cell was stamped today the next cell is 1 again, but the card is still full
		local stamped = d.day - 1
		if not d.canClaim and d.day == 1 then stamped = #d.rewards end
		for i, cell in view.cells do
			local done, isNext = i <= stamped, i == d.day and stamped < #d.rewards
			cell.mark.Visible, cell.shade.Visible = done, done
			cell.tag.Visible = isNext
			cell.tag.Text = d.canClaim and "오늘" or "다음"
			cell.tag.BackgroundColor3 = d.canClaim and C.orange or C.dim
			cell.stroke.Color = isNext and d.canClaim and C.orange or cell.big and C.gold or C.edge
			cell.stroke.Thickness = isNext and d.canClaim and 4 or 2
		end
		Kit.setText(streak, d.streak > 0 and ("연속 출근 %d일"):format(d.streak) or d.total == 0 and "첫 출근을 환영합니다!" or "오늘부터 다시 1일째!")
		Kit.setText(goal, milestoneText(d.total) or "")
		Kit.setText(level, ("지금 계정 Lv.%s 기준 보상"):format(Kit.num(accountLevel)))
		Kit.setText(note, dailyMul > 1 and ("레벨이 오르면 보상도 커진다  ·  출근 보상 x%g 적용 중"):format(dailyMul) or "계정 레벨이 오를수록 도장 보상도 커진다")
		Kit.setEnabled(view.claim, d.canClaim, C.orange)
		if d.canClaim then
			view.claim.Text, view.claim.TextSize = "도장 찍기", 28
		end
	end
	function view.countdown(left: number)
		Kit.setText(view.claim, "다음 출근까지 " .. hms(left))
		view.claim.TextSize = 22
	end
	Kit.setEnabled(view.claim, false)
	return view
end

-- The stamp slams down on a cell; onHit runs on contact.
function DailyUI.playStamp(view, index: number, onHit)
	local cell = view.cells[index]
	if not cell then return end
	if Kit.calm and Kit.calm() then -- reduced motion: the mark is already there
		if onHit then onHit() end
		return
	end
	local mark = cell.mark
	local scale = mark:FindFirstChildOfClass("UIScale")
	mark.Visible, mark.Rotation, scale.Scale = true, STAMP_ROT + 34, 3
	cell.frame.ZIndex = 3 -- above the neighbours while the stamp is oversized
	local info = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	TweenService:Create(mark, info, { Rotation = STAMP_ROT }):Play()
	local down = TweenService:Create(scale, info, { Scale = 0.92 })
	down.Completed:Once(function()
		if not mark.Parent then return end
		cell.frame.ZIndex = 1
		TweenService:Create(scale, Kit.POP, { Scale = 1 }):Play()
		Kit.pop(cell.frame, 0.9)
		-- ink and filings fly off
		for i = 1, 12 do
			local a = i / 12 * math.pi * 2 + math.random() * 0.4
			local r = 70 + math.random() * 60
			local bit = new("Frame", {
				BackgroundColor3 = i % 3 == 0 and C.gold or C.red, AnchorPoint = Vector2.new(0.5, 0.5), Position = mark.Position, Rotation = math.random(0, 90),
				Size = UDim2.fromOffset(9, 9), ZIndex = 9, Parent = cell.frame,
			}, { Kit.corner(2) })
			local fly = TweenService:Create(bit, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = mark.Position + UDim2.fromOffset(math.cos(a) * r, math.sin(a) * r), BackgroundTransparency = 1, Size = UDim2.fromOffset(3, 3),
			})
			fly.Completed:Once(function() bit:Destroy() end)
			fly:Play()
		end
		-- the whole desk jumps
		view.panel.Position = UDim2.new(0.5, 0, 0.5, 9)
		TweenService:Create(view.panel, Kit.POP, { Position = UDim2.fromScale(0.5, 0.5) }):Play()
		if onHit then onHit() end
	end)
	down:Play()
end

----------------------------------------------------------------- controller
local ctx, player, gui, view
local isOpen = false
local daily, dailyMul, vip -- last MetaSync
local readyAt              -- os.clock() when the next stamp opens; nil while it can be claimed
local askAt = 0            -- earliest next RequestMeta after the countdown ran out
local claimUntil = 0       -- a claim is in flight until then
local autoDone = false

local function inRun(): boolean
	return (player:GetAttribute("RunId") or 0) ~= 0
end

local function render()
	if not daily then return end
	view.set(daily, player:GetAttribute("AccountLevel") or 1, dailyMul, vip)
	if readyAt then view.countdown(readyAt - os.clock()) end
end

local function close()
	if not isOpen then return end
	isOpen = false
	gui.Enabled = false
	Kit.setMenu("daily", false)
end

local function open()
	if isOpen or inRun() then return end
	isOpen, autoDone = true, true
	render()
	gui.Enabled = true
	Kit.pop(view.panel, 0.9)
	Kit.setMenu("daily", true)
	ctx.Bus.fire("PanelOpened", "Daily")
	ctx.Bus.fire("Sfx", "ui_open")
	Kit.focus(daily and daily.canClaim and view.claim or view.close)
	ctx.Net.send("RequestMeta")
end

local function claim()
	if not daily or not daily.canClaim or os.clock() < claimUntil then return end
	claimUntil = os.clock() + 3
	ctx.Net.send("DailyClaim")
end

local function onMeta(meta)
	local d = type(meta) == "table" and meta.daily
	if type(d) ~= "table" or type(d.rewards) ~= "table" or type(d.day) ~= "number" then return end
	local before = daily
	daily = d
	dailyMul = type(meta.perks) == "table" and tonumber(meta.perks.dailyMul) or 1
	vip = if type(meta.perks) == "table" then meta.perks.vip == true else nil
	readyAt = if d.canClaim then nil else os.clock() + (tonumber(d.nextIn) or 0) + 1
	render()
	if before and before.canClaim and not d.canClaim then
		claimUntil = 0
		if isOpen then
			DailyUI.playStamp(view, before.day, function()
				ctx.Bus.fire("Sfx", "stamp")
				task.delay(0.25, ctx.Bus.fire, "Sfx", "coin")
			end)
			Kit.focus(view.close)
		end
	end
end

-- Opens by itself once per session, when the lobby has been calm for two seconds.
local function autoOpen()
	local calm = 0
	while not autoDone do
		task.wait(0.25)
		if daily then
			if not daily.canClaim or inRun() then autoDone = true; return end
			calm = (player.Character and not Kit.anyMenu()) and calm + 0.25 or 0
			if calm >= 2 and not autoDone then open(); return end
		end
	end
end

function DailyUI.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	player = Players.LocalPlayer
	DailyUI.loadDefs(ctx.Shared)
	local root
	gui, root = Kit.screen("TT_Daily", 25, true)
	gui.Enabled = false
	view = DailyUI.build(root, { close = close, claim = claim })

	ctx.Net.on("MetaSync", onMeta)
	ctx.Net.on("OpenMenu", function(name) if name == "Daily" then open() end end)
	ctx.Bus.on("OpenPanel", function(name) if name == "Daily" then open() end end)
	ctx.Bus.on("PanelOpened", function(name) if name ~= "Daily" then close() end end)
	ctx.Bus.on("Action:Menu", function(pressed) if pressed then close() end end)
	player:GetAttributeChangedSignal("RunId"):Connect(function() if inRun() then close() end end)
	player:GetAttributeChangedSignal("AccountLevel"):Connect(function() if isOpen then render() end end)
end

function DailyUI.start()
	task.spawn(autoOpen)
	-- the profile may still be loading on the server: ask a few times
	task.spawn(function()
		for i = 1, 6 do
			if daily then break end
			ctx.Net.send("RequestMeta")
			task.wait(1.5 * i)
		end
	end)
	while true do
		task.wait(0.25)
		if readyAt then
			local left = readyAt - os.clock()
			if isOpen then view.countdown(left) end
			if left <= 0 and os.clock() >= askAt then
				askAt = os.clock() + 5
				ctx.Net.send("RequestMeta")
			end
		end
	end
end

return DailyUI
