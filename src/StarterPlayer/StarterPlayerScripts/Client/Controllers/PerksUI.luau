--!nonstrict
-- PerksUI (owner: PERKS): the "요령 수첩" panel. Slots, the perk book, the capsule box and pick tickets.
-- Shows only what the server said (PerkSync, ProfileSync) and sends ids; the server decides everything.
local Players = game:GetService("Players")

local HUD = script.Parent:WaitForChild("HUD")
local Kit = require(HUD:WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local XCENTER, XRIGHT, YTOP = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right, Enum.TextYAlignment.Top

local PerksUI = {}

local PANEL_W, PANEL_H = 1090, 530
local LEFT_W, RIGHT_X, RIGHT_W = 676, 708, 362
local GAP, COLS, CELL_H = 8, 5, 112
local RARITY_COLOR = { common = Kit.RARITY[1].color, rare = C.teal, epic = C.violet }
local OPENING = 0.65 -- seconds the capsule rattles before it opens

----------------------------------------------------------------- pure helpers
function PerksUI.emptyData()
	return {
		sync = {
			owned = {}, equipped = { "", "", "", "" }, slots = { {}, {}, {}, { side = true } },
			capsules = 0, picks = 0, cost = 0, draws = 0, level = 1,
		},
		scrap = 0, charId = nil,
		selected = nil, -- perk id shown in the detail card
		slot = nil,     -- slot the player chose to fill
		picking = false,
	}
end

-- Slot where this perk works right now, or nil.
local function wornIn(sync, id): number?
	for i, slot in sync.slots do
		if slot.open and sync.equipped[i] == id then return i end
	end
	return nil
end

local function fits(sync, def, i: number): boolean
	local slot = sync.slots[i]
	return slot ~= nil and slot.open == true and (not slot.side or def.side == true)
end

-- The chosen slot, else a free one. Side jobs try the side slot first so combat slots stay free.
local function targetSlot(data, def): number?
	local sync = data.sync
	if data.slot and fits(sync, def, data.slot) then return data.slot end
	local n = #sync.slots
	for k = 1, n do
		local i = def.side and n + 1 - k or k
		if fits(sync, def, i) and sync.equipped[i] == "" then return i end
	end
	return nil
end

-- What the detail button says and does: { text, on, act = "equip"|"unequip"|"pick"|nil, slot? }
function PerksUI.actionFor(data, def, defs)
	local sync = data.sync
	if data.picking then
		if sync.picks > 0 and defs.raw.canPick(def, sync.owned) then
			return { text = sync.owned[def.id] and "선택권으로 랭크 올리기" or "선택권으로 배우기", on = true, act = "pick" }
		end
		return { text = "선택권으로는 못 고른다", on = false }
	end
	if not sync.owned[def.id] then return { text = "아직 못 배웠다", on = false } end
	local worn = wornIn(sync, def.id)
	if worn then return { text = ("%d번 칸에서 빼기"):format(worn), on = true, act = "unequip", slot = worn } end
	local i = targetSlot(data, def)
	if not i then return { text = "바꿀 칸을 먼저 고르세요", on = false } end
	return { text = (sync.equipped[i] == "" and "%d번 칸에 끼우기" or "%d번 칸과 바꾸기"):format(i), on = true, act = "equip", slot = i }
end

local function howText(def): string
	if def.level then return ("계정 Lv.%d이 되면 저절로 배운다"):format(def.level) end
	return "요령 캡슐에서 나온다"
end

local function percent(v: number): string
	return ((("%.2f"):format(v)):gsub("0+$", ""):gsub("%.$", "")) .. "%"
end

----------------------------------------------------------------- build
local function buildSlot(parent, i: number, onClick)
	local w = math.floor((LEFT_W - GAP * 3) / 4)
	local b = new("TextButton", {
		Name = "Slot" .. i, Text = "", AutoButtonColor = false, BackgroundColor3 = C.plate,
		Position = UDim2.fromOffset(20 + (i - 1) * (w + GAP), 76), Size = UDim2.fromOffset(w, 104), Parent = parent,
	}, { Kit.corner(6) })
	local rim = Kit.stroke(C.ink, 2.5)
	rim.Parent = b
	Kit.bevel(b)
	Kit.focusable(b)
	local head = Kit.text({ size = 15, TextColor3 = C.dim, Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -20, 0, 20), Parent = b })
	local holder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 28), Size = UDim2.fromOffset(40, 40), Parent = b })
	local name = Kit.text({ size = 17, heavy = true, TextWrapped = true, Position = UDim2.fromOffset(56, 26), Size = UDim2.new(1, -62, 0, 44), Parent = b })
	local note = Kit.text({ size = 14, TextColor3 = C.teal, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(10, 76), Size = UDim2.new(1, -20, 0, 20), Parent = b })
	new("UITextSizeConstraint", { MinTextSize = 9, MaxTextSize = 14, Parent = note })
	b.Activated:Connect(function() onClick(i) end)
	local slot, shownIcon = { button = b }, nil
	function slot.set(data, defs)
		local sync = data.sync
		local state = sync.slots[i] or {}
		local def = defs.byId[sync.equipped[i]]
		local rank = def and sync.owned[def.id]
		local iconId = not state.open and "lock" or def and def.icon or ""
		if iconId ~= shownIcon then
			shownIcon = iconId
			Kit.clear(holder)
			if iconId ~= "" then Kit.icon(iconId, 40, holder) end
		end
		Kit.setText(head, state.side and ("%d번 칸 · 부업 전용"):format(i) or ("%d번 칸"):format(i))
		if not state.open then
			Kit.setText(name, state.needPass and "요령 가방" or state.needLevel and ("Lv.%d에 열림"):format(state.needLevel) or "잠김")
			Kit.setText(note, state.needPass and "매점에서 보기" or def and def.name or "")
		elseif def then
			Kit.setText(name, def.name)
			local idle = def.char and def.char ~= data.charId
			local text = idle and "지금 고물상은 효과 없음" or defs.raw.effectText(def, rank or 1)
			note.TextScaled = Kit.translate(text) ~= text -- a translation shrinks to fit; the source text keeps its size
			Kit.setText(note, text)
		else
			Kit.setText(name, "빈 칸")
			Kit.setText(note, "요령을 골라 끼우세요")
		end
		local live = state.open and def
		name.TextColor3 = live and C.text or C.dim
		note.TextColor3 = live and C.teal or C.dim
		b.BackgroundColor3 = state.open and C.plate or C.steel
		local chosen = data.slot == i
		rim.Color = chosen and C.orange or live and RARITY_COLOR[def.rarity] or C.ink
		rim.Thickness = chosen and 4 or 2.5
	end
	return slot
end

local function buildCell(parent, def, x: number, y: number, w: number, onClick)
	local b = new("TextButton", {
		Name = "Perk_" .. def.id, Text = "", AutoButtonColor = false, BackgroundColor3 = C.plate,
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, CELL_H), Parent = parent,
	}, { Kit.corner(6) })
	local rim = Kit.stroke(C.ink, 2)
	rim.Parent = b
	Kit.focusable(b)
	new("Frame", { BackgroundColor3 = RARITY_COLOR[def.rarity], Position = UDim2.fromOffset(6, 5), Size = UDim2.new(1, -12, 0, 4), Parent = b }, { Kit.corner(2) })
	local pic = Kit.icon(def.icon, 42, b)
	pic.AnchorPoint, pic.Position = Vector2.new(0.5, 0), UDim2.new(0.5, 0, 0, 14)
	local name = Kit.text({ Text = def.name, size = 15, heavy = true, TextXAlignment = XCENTER, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(3, 60), Size = UDim2.new(1, -6, 0, 22), ZIndex = 4, Parent = b })
	-- learned: rank dots. not learned: a dark cover and how to get it
	local dots = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 90), Size = UDim2.fromOffset(66, 9), Parent = b })
	local setDots = Kit.pips(dots, { Size = UDim2.fromScale(1, 1) })
	local cover = new("Frame", { Name = "Cover", BackgroundColor3 = C.ink, BackgroundTransparency = 0.4, Size = UDim2.fromScale(1, 1), ZIndex = 3, Parent = b }, { Kit.corner(6) })
	local how = Kit.text({ Text = def.level and ("Lv.%d"):format(def.level) or "캡슐", size = 14, TextColor3 = C.gold, TextXAlignment = XCENTER, Position = UDim2.fromOffset(3, 84), Size = UDim2.new(1, -6, 0, 20), ZIndex = 4, Parent = b })
	local tag = Kit.sticker({ size = 13, color = C.orange, Rotation = 0, Position = UDim2.fromOffset(5, 13), ZIndex = 5, Parent = b })
	b.Activated:Connect(function() onClick(def) end)
	local cell = { button = b, def = def }
	function cell.set(data, defs)
		local sync = data.sync
		local rank = sync.owned[def.id]
		local can = data.picking and defs.raw.canPick(def, sync.owned)
		cover.Visible = if data.picking then not can else not rank
		how.Visible, dots.Visible = not rank, rank ~= nil
		if rank then setDots(rank, defs.raw.MAX_RANK, RARITY_COLOR[def.rarity]) end
		name.TextColor3 = (rank or can) and C.text or C.dim
		local worn = wornIn(sync, def.id)
		tag.Visible = worn ~= nil
		if worn then Kit.setText(tag, worn .. "번") end
		local chosen = data.selected == def.id
		rim.Color = chosen and C.orange or can and C.green or C.ink
		rim.Thickness = chosen and 4 or 2
	end
	return cell
end

local function buildDetail(parent, onAct)
	local f = Kit.plate({ Name = "Detail", BackgroundColor3 = C.plate, Position = UDim2.fromOffset(RIGHT_X, 76), Size = UDim2.fromOffset(RIGHT_W, 224), Parent = parent })
	local holder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 10), Size = UDim2.fromOffset(52, 52), Parent = f })
	local name = Kit.text({ size = 21, heavy = true, Position = UDim2.fromOffset(74, 8), Size = UDim2.new(1, -84, 0, 28), Parent = f })
	local kind = Kit.text({ size = 15, Position = UDim2.fromOffset(74, 37), Size = UDim2.new(1, -84, 0, 22), Parent = f })
	local effect = Kit.text({ size = 17, TextColor3 = C.teal, TextWrapped = true, TextYAlignment = YTOP, Position = UDim2.fromOffset(12, 68), Size = UDim2.new(1, -24, 0, 40), Parent = f })
	local nextRank = Kit.text({ size = 15, TextColor3 = C.dim, TextWrapped = true, TextYAlignment = YTOP, Position = UDim2.fromOffset(12, 109), Size = UDim2.new(1, -24, 0, 36), Parent = f })
	local desc = Kit.text({ size = 15, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(12, 146), Size = UDim2.new(1, -24, 0, 22), Parent = f })
	local current
	local button = Kit.button({
		text = "", size = 18, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.new(1, -24, 0, 42), Parent = f,
		onClick = function() if current and current.act then onAct(current) end end,
	})
	local detail = { button = button }
	local shownIcon
	function detail.set(data, defs, charNames)
		local def = defs.byId[data.selected]
		if not def then return end
		local rank = data.sync.owned[def.id]
		if def.icon ~= shownIcon then
			shownIcon = def.icon
			Kit.clear(holder)
			Kit.icon(def.icon, 52, holder)
		end
		Kit.setText(name, def.name)
		local parts = { defs.raw.RARITY_NAME[def.rarity], rank and ("랭크 %d/%d"):format(rank, defs.raw.MAX_RANK) or "미습득" }
		if def.side then table.insert(parts, "부업") end
		if def.char then table.insert(parts, (charNames[def.char] or def.char) .. " 전용") end
		Kit.setText(kind, table.concat(parts, " · "))
		kind.TextColor3 = RARITY_COLOR[def.rarity]
		Kit.setText(effect, defs.raw.effectText(def, rank or 1))
		if rank and rank < defs.raw.MAX_RANK then
			Kit.setText(nextRank, ("다음 랭크: %s"):format(defs.raw.effectText(def, rank + 1)))
		else
			Kit.setText(nextRank, rank and "끝까지 통달했다" or howText(def))
		end
		Kit.setText(desc, def.desc)
		current = PerksUI.actionFor(data, def, defs)
		Kit.setText(button, current.text)
		Kit.setEnabled(button, current.on, current.act == "unequip" and C.plate or current.act == "equip" and C.teal or C.orange)
		if current.act == "unequip" then button.TextColor3 = C.text end
		button.Selectable = true -- a gamepad must not lose its place when the button turns off
	end
	return detail
end

local function buildCapsule(parent, defs, onDraw, onPickMode)
	local f = Kit.plate({ Name = "Capsule", Position = UDim2.fromOffset(RIGHT_X, 310), Size = UDim2.fromOffset(RIGHT_W, 202), accent = C.gold, Parent = parent })
	Kit.text({ Text = "요령 캡슐", size = 19, heavy = true, Position = UDim2.fromOffset(12, 11), Size = UDim2.fromOffset(120, 26), Parent = f })
	local free = Kit.text({ size = 16, heavy = true, TextColor3 = C.green, TextXAlignment = XRIGHT, Position = UDim2.fromOffset(140, 11), Size = UDim2.new(1, -152, 0, 26), Parent = f })
	-- players under the paid-random-item restriction see the next perk instead of odds
	local fixed = new("Frame", { Name = "Fixed", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 40), Size = UDim2.new(1, 0, 0, 78), Visible = false, Parent = f })
	Kit.text({ Text = "이 지역에서는 무작위 대신 정해진 순서로 배운다", size = 15, TextColor3 = C.dim, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 0, 22), Parent = fixed })
	local nextUp = Kit.text({ size = 18, heavy = true, TextWrapped = true, Position = UDim2.fromOffset(12, 26), Size = UDim2.new(1, -24, 0, 46), Parent = fixed })
	local chances = new("Frame", { Name = "Odds", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = f })
	local rows = {}
	for i, rarity in defs.raw.RARITIES do
		local y = 38 + (i - 1) * 20
		Kit.text({ Text = defs.raw.RARITY_NAME[rarity], size = 16, heavy = true, TextColor3 = RARITY_COLOR[rarity], Position = UDim2.fromOffset(12, y), Size = UDim2.fromOffset(60, 20), Parent = chances })
		rows[rarity] = {
			all = Kit.text({ size = 16, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.fromOffset(74, y), Size = UDim2.fromOffset(70, 20), Parent = chances }),
			each = Kit.text({ size = 15, TextColor3 = C.dim, TextXAlignment = XRIGHT, Position = UDim2.fromOffset(150, y), Size = UDim2.new(1, -162, 0, 20), Parent = chances }),
		}
	end
	local pity = Kit.text({ size = 15, TextColor3 = C.gold, Position = UDim2.fromOffset(12, 100), Size = UDim2.new(1, -24, 0, 20), Parent = chances })
	Kit.text({ Text = ("같은 요령은 랭크 +1, 통달한 요령은 고철 %d 환급"):format(defs.raw.CAPSULE.dupRefund), size = 14, TextColor3 = C.dim, Position = UDim2.fromOffset(12, 120), Size = UDim2.new(1, -24, 0, 20), Parent = f })
	local draw = Kit.button({ text = "", size = 18, icon = "gift", Position = UDim2.new(0, 12, 1, -52), Size = UDim2.new(1, -24, 0, 42), Parent = f, onClick = onDraw })
	local pick = Kit.button({ text = "", size = 16, color = C.teal, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 1, -52), Size = UDim2.fromOffset(136, 42), Visible = false, Parent = f, onClick = onPickMode })
	local box = { draw = draw, pick = pick }
	function box.set(data)
		local sync, cap = data.sync, defs.raw.CAPSULE
		local n = sync.draws + 1
		local pool = defs.raw.poolFor(sync.owned)
		local odds = defs.raw.oddsAt(n, pool)
		chances.Visible, fixed.Visible = not sync.fixedOrder, sync.fixedOrder == true
		local upcoming = sync.fixedOrder and defs.raw.nextFixed(sync.owned)
		if upcoming then
			local rank = sync.owned[upcoming.id] or 0
			local gain = rank == 0 and "새로 배움" or rank < defs.raw.MAX_RANK and ("랭크 %d"):format(rank + 1) or ("고철 %d 환급"):format(cap.dupRefund)
			Kit.setText(nextUp, ("다음: %s (%s) · %s"):format(upcoming.name, defs.raw.RARITY_NAME[upcoming.rarity], gain))
			nextUp.TextColor3 = RARITY_COLOR[upcoming.rarity]
		end
		for rarity, row in rows do
			local count = #pool[rarity]
			Kit.setText(row.all, percent(odds[rarity]))
			Kit.setText(row.each, ("%d종, 하나당 %s"):format(count, percent(odds[rarity] / math.max(1, count))))
		end
		local left = (cap.pity - n % cap.pity) % cap.pity
		Kit.setText(pity, left == 0 and "이번 캡슐은 쓸만함 이상 보장" or ("%d번째는 쓸만함 이상 보장 (%d번 뒤)"):format(cap.pity, left))
		Kit.setText(free, sync.capsules > 0 and ("무료 캡슐 %d개"):format(sync.capsules) or "")
		local poor = sync.capsules < 1 and data.scrap < sync.cost
		Kit.setText(draw, sync.capsules > 0 and "무료로 열기" or ("%s %d"):format(poor and "고철 부족" or "열기 · 고철", sync.cost))
		Kit.setEnabled(draw, not poor, C.orange)
		draw.Selectable = true
		pick.Visible = sync.picks > 0
		draw.Size = UDim2.new(1, sync.picks > 0 and -168 or -24, 0, 42)
		Kit.setText(pick, data.picking and "고르기 취소" or ("선택권 %d장"):format(sync.picks))
	end
	return box
end

-- Capsule opening. play(def, result, done) can be cut short by a click at any moment; hide() stops it.
local function buildReveal(parent, defs)
	local cover = new("TextButton", {
		Name = "Reveal", Text = "", AutoButtonColor = false, Selectable = false, BackgroundColor3 = C.ink, BackgroundTransparency = 0.25,
		Size = UDim2.fromScale(1, 1), ZIndex = 30, Visible = false, Parent = parent,
	}, { Kit.corner(5) })
	local capsule = Kit.icon("gift", 130, cover, { tint = C.gold })
	capsule.AnchorPoint, capsule.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.47)
	local card = Kit.plate({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(400, 330), rivets = true, Parent = cover })
	local rim = card:FindFirstChildOfClass("UIStroke")
	local function line(y, h, size, heavy, color)
		return Kit.text({ size = size, heavy = heavy, TextColor3 = color, TextXAlignment = XCENTER, TextWrapped = true, Position = UDim2.fromOffset(20, y), Size = UDim2.new(1, -40, 0, h), Parent = card })
	end
	local rarity = line(16, 24, 18, true)
	local holder = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 46), Size = UDim2.fromOffset(88, 88), Parent = card })
	local name = line(140, 34, 26, true)
	local effect = line(176, 44, 17, false, C.teal)
	local outcome = line(222, 26, 18, true, C.gold)
	local ok
	local reveal = { frame = cover }
	local turn, stage, result = 0, nil, nil

	local function show()
		stage = "card"
		capsule.Visible, card.Visible = false, true
		Kit.pop(card, 0.7)
		Kit.flash(card, RARITY_COLOR[result.def.rarity], 0.5)
		Kit.focus(ok)
		if Kit.bus then Kit.bus.fire("Sfx", result.def.rarity == "common" and "card_pick" or result.def.rarity == "rare" and "chest" or "levelup") end
	end
	local function step()
		if stage == "capsule" then show() elseif stage == "card" then reveal.hide() end
	end
	ok = Kit.button({ text = "확인", size = 20, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -18), Size = UDim2.fromOffset(160, 46), Parent = card, onClick = step })
	cover.Activated:Connect(step)

	function reveal.hide()
		if not stage then return end
		turn += 1
		stage = nil
		cover.Visible = false
		if result.done then result.done() end
	end
	function reveal.play(def, r, done)
		turn += 1
		local mine = turn
		result = { def = def, done = done }
		Kit.clear(holder)
		Kit.icon(def.icon, 88, holder)
		Kit.setText(rarity, defs.raw.RARITY_NAME[def.rarity] .. (def.side and " · 부업" or ""))
		rarity.TextColor3, rim.Color = RARITY_COLOR[def.rarity], RARITY_COLOR[def.rarity]
		Kit.setText(name, def.name)
		Kit.setText(effect, defs.raw.effectText(def, r.rank))
		Kit.setText(outcome, r.refund > 0 and ("이미 통달한 요령! 고철 %d 환급"):format(r.refund) or r.dup and ("랭크 %d 달성!"):format(r.rank) or "새로 배웠다!")
		cover.Visible = true
		if r.kind ~= "draw" or Kit.calm() then show() return end
		stage = "capsule"
		capsule.Visible, card.Visible = true, false
		Kit.pop(capsule, 0.6)
		Kit.shake(capsule, 14, OPENING)
		task.delay(OPENING, function()
			if turn == mine and stage == "capsule" then show() end
		end)
	end
	return reveal
end

-- actions = { close(), slot(i), select(def), act(action), draw(), pickMode() }. `root` is a Kit canvas.
function PerksUI.build(root, defs, charDefs, actions)
	local view = { slots = {}, cells = {} }
	local charNames = {}
	for _, d in charDefs.list do charNames[d.id] = d.name end
	Kit.dimmer(root, 0.4)
	local p = Kit.plate({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PANEL_W, PANEL_H), accent = C.orange, rivets = true, Parent = root })
	view.panel = p
	local star = Kit.icon("star", 40, p)
	star.Position = UDim2.fromOffset(26, 20)
	Kit.text({ Text = "요령 수첩", size = 32, heavy = true, Position = UDim2.fromOffset(76, 18), Size = UDim2.fromOffset(190, 44), Parent = p })
	local count = Kit.text({ size = 17, TextColor3 = C.dim, Position = UDim2.fromOffset(268, 22), Size = UDim2.fromOffset(420, 40), Parent = p })
	local scrap = Kit.text({ size = 20, heavy = true, TextColor3 = C.gold, TextXAlignment = XRIGHT, Position = UDim2.fromOffset(700, 18), Size = UDim2.fromOffset(254, 46), Parent = p })
	view.close = Kit.button({ text = "닫기", size = 21, color = C.plate, textColor = C.text, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 18), Size = UDim2.fromOffset(96, 46), Parent = p, onClick = actions.close })

	for i in defs.raw.SLOTS do view.slots[i] = buildSlot(p, i, actions.slot) end

	local book = new("ScrollingFrame", {
		Name = "Book", BackgroundColor3 = C.ink, BackgroundTransparency = 0.3, Position = UDim2.fromOffset(20, 190), Size = UDim2.fromOffset(LEFT_W, PANEL_H - 208),
		CanvasSize = UDim2.new(), ScrollBarThickness = 10, ScrollBarImageColor3 = C.edge, ScrollingDirection = Enum.ScrollingDirection.Y, Selectable = false, Parent = p,
	}, { Kit.corner(6) })
	local w = math.floor((LEFT_W - 10 - 24 - GAP * (COLS - 1)) / COLS)
	local y = 8
	local function section(title, test)
		Kit.text({ Text = title, size = 17, heavy = true, TextColor3 = C.orange, Position = UDim2.fromOffset(14, y), Size = UDim2.fromOffset(500, 24), Parent = book })
		y += 28
		local n = 0
		for _, def in defs.list do
			if test(def) then
				table.insert(view.cells, buildCell(book, def, 12 + n % COLS * (w + GAP), y + n // COLS * (CELL_H + GAP), w, actions.select))
				n += 1
			end
		end
		y += math.ceil(n / COLS) * (CELL_H + GAP) + 4
	end
	section("현장 요령", function(d) return d.bonus and not d.char end)
	section("고물상 전용: 그 사람으로 출동할 때만", function(d) return d.char ~= nil end)
	section("부업 요령: 출동이 끝난 뒤 보상", function(d) return d.side == true end)
	book.CanvasSize = UDim2.fromOffset(0, y)

	view.detail = buildDetail(p, actions.act)
	view.capsule = buildCapsule(p, defs, actions.draw, actions.pickMode)
	view.reveal = buildReveal(p, defs)

	function view.set(data)
		local sync, have = data.sync, 0
		for _ in sync.owned do have += 1 end
		Kit.setText(count, data.picking and "초록 테두리 요령 중 하나를 고르세요" or ("배운 요령 %d/%d"):format(have, #defs.list))
		count.TextColor3 = data.picking and C.green or C.dim
		Kit.setText(scrap, "고철 " .. Kit.num(data.scrap))
		for _, s in view.slots do s.set(data, defs) end
		for _, c in view.cells do c.set(data, defs) end
		view.detail.set(data, defs, charNames)
		view.capsule.set(data)
	end
	return view
end

----------------------------------------------------------------- controller
local ctx, player, gui, root, view, defs, charDefs
local data = PerksUI.emptyData()
local isOpen, gotSync, hadPass = false, false, nil
local sentAt, busyUntil = 0, 0 -- one request in flight; the answer unlocks early

local function sfx(name) ctx.Bus.fire("Sfx", name) end

local function inRun(): boolean
	return (player:GetAttribute("RunId") or 0) ~= 0
end

local function render()
	if isOpen then view.set(data) end
end

local function close()
	if not isOpen then return end
	isOpen = false
	view.reveal.hide()
	data.slot, data.picking = nil, false
	gui.Enabled = false
	Kit.setMenu("perks", false)
end

local function send(name: string, ...)
	local now = os.clock()
	if now < busyUntil then return end
	sentAt, busyUntil = now, now + 1.5
	ctx.Net.send(name, ...)
end

local actions = { close = close }

function actions.slot(i: number)
	local slot = data.sync.slots[i]
	if not slot or not slot.open then
		if slot and slot.needPass then
			ctx.Bus.fire("OpenPanel", "Shop")
		else
			sfx("deny")
		end
		return
	end
	sfx("ui_click")
	data.slot = if data.slot == i then nil else i
	local id = data.sync.equipped[i]
	if data.slot and defs.byId[id] then data.selected = id end
	render()
end

function actions.select(def)
	sfx("ui_click")
	data.selected = def.id
	render()
end

function actions.act(action)
	if action.act == "pick" then
		send("PerkPick", data.selected)
	else
		send("PerkEquip", action.slot, action.act == "equip" and data.selected or "")
	end
end

function actions.draw()
	send("PerkDraw")
end

function actions.pickMode()
	data.picking = not data.picking
	data.slot = nil
	render()
end

local function open()
	if isOpen or inRun() then return end
	if not view then view = PerksUI.build(root, defs, charDefs, actions) end -- built on first use: it is a lot of parts
	isOpen = true
	view.set(data)
	gui.Enabled = true
	Kit.setMenu("perks", true) -- before PanelOpened: the menu state must not blink while the other panel closes
	ctx.Bus.fire("PanelOpened", "Perks")
	Kit.pop(view.panel, 0.9)
	Kit.focus(view.slots[1].button)
	sfx("ui_open")
	if not gotSync then ctx.Net.send("RequestPerks") end
end

local function onSync(s)
	if type(s) ~= "table" or type(s.owned) ~= "table" or type(s.equipped) ~= "table" or type(s.slots) ~= "table" then return end
	local before = data.sync.equipped
	data.sync = s
	if gotSync and isOpen then
		for i, id in s.equipped do
			if id ~= before[i] then
				data.slot = nil
				sfx("equip")
				break
			end
		end
	end
	gotSync = true
	if s.picks < 1 then data.picking = false end
	-- unlock early, but never so early that a double click sends twice
	busyUntil = math.min(busyUntil, sentAt + 0.4)
	render()
end

local function onResult(r)
	local def = type(r) == "table" and defs.byId[r.id]
	if not def or not isOpen or r.kind == "level" then return end -- the server sends a Notice for level perks
	data.selected = def.id
	data.picking = false
	render()
	if r.kind == "draw" then sfx("buy") end
	view.reveal.play(def, r, function()
		if isOpen then Kit.focus(view.capsule.draw) end
	end)
end

function PerksUI.init(c)
	ctx = c
	Kit.bus = Kit.bus or ctx.Bus
	player = Players.LocalPlayer
	defs, charDefs = Kit.defs(ctx.Shared, "Perks"), Kit.defs(ctx.Shared, "Characters")
	data.selected, data.sync.cost = defs.list[1].id, defs.raw.CAPSULE.cost
	gui, root = Kit.screen("TT_Perks", 25, true)
	gui.Enabled = false

	ctx.Net.on("PerkSync", onSync)
	ctx.Net.on("PerkResult", onResult)
	ctx.Net.on("ProfileSync", function(p)
		if type(p) ~= "table" then return end
		data.scrap, data.charId = tonumber(p.scrap) or 0, p.charId
		render()
	end)
	ctx.Net.on("MetaSync", function(m)
		-- the pass is confirmed by the shop some time after joining or buying: ask which slots are open now
		local has = type(m) == "table" and type(m.passes) == "table" and m.passes.pass_knack == true
		if has ~= hadPass and (has or hadPass ~= nil) then ctx.Net.send("RequestPerks") end
		hadPass = has
	end)
	ctx.Bus.on("OpenPanel", function(name) if name == "Perks" then open() end end)
	ctx.Bus.on("PanelOpened", function(name) if name ~= "Perks" then close() end end)
	ctx.Bus.on("Action:Menu", function(pressed) if pressed then close() end end)
	player:GetAttributeChangedSignal("RunId"):Connect(function() if inRun() then close() end end)
end

function PerksUI.start()
	-- the profile may still be loading on the server, or its first PerkSync may have come before we listened
	for i = 1, 6 do
		if gotSync then break end
		ctx.Net.send("RequestPerks")
		task.wait(2 * i)
	end
end

return PerksUI
