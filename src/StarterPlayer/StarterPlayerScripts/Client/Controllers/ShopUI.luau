--!nonstrict
-- ShopUI (owner: SHOP): the "매점" panel. Tabs: Robux goods, scrap goods, and what the player owns.
-- Shows only what the server said (MetaSync, ProfileSync) and sends ids; the server decides everything.
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")

local HUD = script.Parent:WaitForChild("HUD")
local Kit = require(HUD:WaitForChild("UiKit"))
local Icons = require(HUD:WaitForChild("Icons"))
local C, new = Kit.C, Kit.new
local TOP = Enum.TextYAlignment.Top

local ShopUI = {}

local PANEL_W, PANEL_H = 1090, 530
local INNER_W = PANEL_W - 40 - 34 -- scroll area minus padding and scroll bar
local GAP, CARD_H = 10, 212
local TABS = { { id = "robux", text = "로벅스" }, { id = "scrap", text = "고철" }, { id = "bag", text = "보관함" } }
local PERK_NAME = {
	{ "xpMul", "계정 경험치" }, { "scrapMul", "고철" }, { "afkMul", "쉼터 수당" }, { "afkCapMul", "쉼터 한도" }, { "dailyMul", "출근 도장" },
}
local TICKET_CAP = 99 -- same number as the server; only decides what the button says

----------------------------------------------------------------- pure helpers
local function mul(v): string
	return "×" .. ("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", "")
end

-- data = { profile = {...}, meta = {...} }; both may still be the empty defaults below.
function ShopUI.emptyData()
	return {
		profile = { level = 1, scrap = 0, shopScrap = 0 },
		meta = { owned = {}, equipped = {}, tickets = {}, active = {}, passes = {}, perks = {} },
		prices = {}, -- [itemId] = live Robux price
	}
end

local function wallet(data): number
	return (tonumber(data.profile.scrap) or 0) + (tonumber(data.profile.shopScrap) or 0)
end

-- What the item would really do to this account: the server cuts every multiplier at MUL_CAP.
function ShopUI.gainText(item, data, defs): string
	local meta, cap = data.meta, defs.raw.MUL_CAP or 1
	local source, ticketId = item, item.kind == "ticket" and item.id or nil
	if item.kind == "product" and item.grants and item.grants.tickets then
		ticketId = next(item.grants.tickets)
		source = ticketId and defs.byId[ticketId]
	end
	local perks = source and source.perks
	if not perks or meta.passes[item.id] then return "" end
	if ticketId and (tonumber(meta.active[ticketId]) or 0) > 0 then return "지금 사용 중: 배율은 그대로, 판 수만 늘어난다" end
	local parts = {}
	for _, p in PERK_NAME do
		local v = perks[p[1]]
		if type(v) == "number" and v ~= 1 then
			local now = tonumber(meta.perks[p[1]]) or 1
			local after = math.clamp(now * v, 1, cap)
			if after > now + 0.001 then
				table.insert(parts, ("%s %s → %s"):format(p[2], mul(now), mul(after)))
			else
				table.insert(parts, ("%s 이미 상한 %s"):format(p[2], mul(now)))
			end
		end
	end
	return table.concat(parts, "   ")
end

-- One place that decides what a card's button says and does.
-- Returns { text, on, look = "buy"|"soft"|"dim", act = "buy"|"equip"|"unequip"|"use"|"open"|nil, status = string?, poor = true? }
function ShopUI.stateOf(item, data, inBag: boolean?)
	local meta = data.meta
	if item.kind == "cosmetic" and meta.owned[item.id] then
		if meta.equipped[item.slot] == item.id then
			return { text = "해제", on = true, look = "soft", act = "unequip", status = "장착 중" }
		end
		return { text = "장착", on = true, look = "equip", act = "equip", status = "보유 중" }
	end
	local have = tonumber(meta.tickets[item.id]) or 0
	if inBag and item.use then -- spent in another panel, not here
		return { text = "요령 수첩 열기", on = true, look = "equip", act = "open", status = ("%d장"):format(have) }
	end
	if inBag then
		return { text = "사용", on = have > 0, look = "equip", act = "use", status = ("%d장"):format(have) }
	end
	if item.kind == "pass" and meta.passes[item.id] then return { text = "보유 중", on = false, status = "보유 중" } end
	if item.once and meta.owned[item.id] then return { text = "받음", on = false, status = "받음" } end
	if item.minLevel and (tonumber(data.profile.level) or 1) < item.minLevel then
		return { text = ("Lv.%d 필요"):format(item.minLevel), on = false }
	end
	-- data.pickable is nil until the first PerkSync; the server refuses the sale either way
	if item.sellIf == "pick" and data.pickable == false then return { text = "배울 요령 없음", on = false } end
	if item.currency == "robux" then
		if (item.assetId or 0) == 0 then return { text = "준비 중", on = true, look = "dim", act = "buy" } end
		return { text = "구매", on = true, look = "buy", act = "buy" }
	end
	if item.kind == "ticket" and have >= TICKET_CAP then return { text = "가득 참", on = false } end
	if wallet(data) < (tonumber(item.price) or 0) then return { text = "고철 부족", on = false, poor = true } end
	return { text = "구매", on = true, look = "buy", act = "buy" }
end

----------------------------------------------------------------- build
local function icon(id, size, parent, props, tint)
	local ok, f = pcall(Icons.make, id, size, parent, { tint = tint })
	if not ok or typeof(f) ~= "Instance" then return nil end
	for k, v in props do f[k] = v end
	return f
end

local function buildCard(parent, item, x, y, w, inBag, onAct)
	local f = Kit.plate({ Name = "Card_" .. item.id, BackgroundColor3 = C.plate, Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, CARD_H), Parent = parent })
	icon(item.icon or item.kind, 56, f, { Position = UDim2.fromOffset(12, 12) }, item.tint)
	Kit.text({ Text = item.name, size = 19, heavy = true, TextWrapped = true, Position = UDim2.fromOffset(78, 10), Size = UDim2.new(1, -88, 0, 60), Parent = f })
	Kit.text({ Text = item.desc or "", size = 17, TextColor3 = C.dim, TextWrapped = true, TextYAlignment = TOP, Position = UDim2.fromOffset(12, 74), Size = UDim2.new(1, -24, 0, 44), Parent = f })
	local gain = Kit.text({ size = 15, TextColor3 = C.teal, TextWrapped = true, TextYAlignment = TOP, Position = UDim2.fromOffset(12, 119), Size = UDim2.new(1, -24, 0, 38), Parent = f })

	local price = new("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0, 12, 1, -52), Size = UDim2.new(1, -140, 0, 42), Parent = f })
	icon(item.currency == "robux" and "robux" or "scrap", 26, price, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5) })
	local amount = Kit.text({ size = 20, heavy = true, TextColor3 = item.currency == "robux" and C.text or C.gold, Position = UDim2.fromOffset(32, 0), Size = UDim2.new(1, -32, 1, 0), Parent = price })
	local status = Kit.text({ size = 18, heavy = true, TextColor3 = C.green, Position = UDim2.new(0, 12, 1, -52), Size = UDim2.new(1, -140, 0, 42), Parent = f })

	local current
	local button = Kit.button({
		text = "구매", size = 18, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -10, 1, -9), Size = UDim2.fromOffset(inBag and item.use and 150 or 112, 44), Parent = f,
		onClick = function()
			if current and current.on and current.act then onAct(current.act, item) end
		end,
	})
	local card = { frame = f, button = button, item = item }
	function card.set(data, defs)
		current = ShopUI.stateOf(item, data, inBag)
		card.poor = current.poor == true
		local look = current.look
		Kit.setEnabled(button, current.on, look == "equip" and C.teal or (look == "dim" or look == "soft") and C.plate or C.orange)
		if look == "dim" then button.TextColor3 = C.dim elseif look == "soft" then button.TextColor3 = C.text end
		button.Selectable = true -- a gamepad must not lose its place when a button turns off
		Kit.setText(button, current.text)
		local showPrice = current.status == nil
		price.Visible, status.Visible = showPrice, not showPrice
		if showPrice then
			Kit.setText(amount, Kit.num(data.prices[item.id] or item.price))
		else
			Kit.setText(status, current.status)
			status.TextColor3 = current.act == "unequip" and C.green or C.dim
		end
		local have = tonumber(data.meta.tickets[item.id]) or 0
		local line = ShopUI.gainText(item, data, defs)
		if item.kind == "ticket" and not inBag and have > 0 then
			line ..= (line ~= "" and "\n" or "") .. ("보관함에 %d장"):format(have)
		end
		Kit.setText(gain, line)
	end
	return card
end

local function columns(n: number)
	return math.floor((INNER_W - GAP * (n - 1)) / n)
end

-- Everything about what the player has, as text; the bag is rebuilt only when this changes.
local function bagKey(meta): string
	local parts = {}
	for id, on in meta.owned do if on then table.insert(parts, "o" .. id) end end
	for id, n in meta.tickets do if n > 0 then table.insert(parts, "t" .. id) end end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- actions = { close(), tab(id), act(action, item) }. `root` is a Kit canvas.
function ShopUI.build(root, defs, actions)
	local view = { tabs = {}, tab = nil }
	Kit.dimmer(root, 0.4)
	local p = Kit.plate({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PANEL_W, PANEL_H), accent = C.orange, rivets = true, Parent = root })
	view.panel = p
	Kit.text({ Text = "매점", size = 32, heavy = true, Position = UDim2.fromOffset(28, 18), Size = UDim2.fromOffset(90, 44), Parent = p })
	view.close = Kit.button({ text = "닫기", size = 21, color = C.plate, textColor = C.text, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 18), Size = UDim2.fromOffset(96, 46), Parent = p, onClick = actions.close })
	local scrap = Kit.text({ size = 20, heavy = true, TextColor3 = C.gold, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.fromOffset(548, 18), Size = UDim2.fromOffset(406, 46), Parent = p })

	local cards, scrolls = {}, {}
	for i, t in TABS do
		local b = Kit.button({ text = t.text, size = 20, Position = UDim2.fromOffset(130 + (i - 1) * 136, 18), Size = UDim2.fromOffset(128, 46), Parent = p, onClick = function() actions.tab(t.id) end })
		local s = new("ScrollingFrame", {
			Name = "Tab_" .. t.id, BackgroundColor3 = C.ink, BackgroundTransparency = 0.3, Position = UDim2.fromOffset(20, 78), Size = UDim2.new(1, -40, 1, -98),
			CanvasSize = UDim2.new(), ScrollBarThickness = 10, ScrollBarImageColor3 = C.edge, ScrollingDirection = Enum.ScrollingDirection.Y,
			Selectable = false, Visible = false, Parent = p,
		}, { Kit.corner(6) })
		view.tabs[t.id], scrolls[t.id], cards[t.id] = b, s, {}
	end
	view.scrolls = scrolls

	local function grid(tabId, items, y, cols, inBag)
		local w = columns(cols)
		for i, item in items do
			local c, r = (i - 1) % cols, (i - 1) // cols
			table.insert(cards[tabId], buildCard(scrolls[tabId], item, 12 + c * (w + GAP), y + r * (CARD_H + GAP), w, inBag, actions.act))
		end
		return y + math.ceil(#items / cols) * (CARD_H + GAP)
	end

	local robux, forScrap = {}, {}
	for _, item in defs.list do
		if not item.hidden then
			table.insert(item.currency == "robux" and robux or forScrap, item)
		end
	end
	scrolls.robux.CanvasSize = UDim2.fromOffset(0, grid("robux", robux, 12, 3) + 2)
	scrolls.scrap.CanvasSize = UDim2.fromOffset(0, grid("scrap", forScrap, 12, 4) + 2)

	-- one quiet line above the scrap goods while something there is out of reach
	local hint = Kit.focusable(new("TextButton", {
		Name = "PackHint", Text = "고철이 모자라면 로벅스 탭에 고철 봉지도 있다 ▶", FontFace = Kit.FONT, TextSize = 17, TextColor3 = C.dim, BackgroundTransparency = 1,
		AutoButtonColor = false, TextXAlignment = Enum.TextXAlignment.Left, Position = UDim2.fromOffset(30, 74), Size = UDim2.fromOffset(420, 28), Visible = false, Parent = p,
	}))
	hint.Activated:Connect(function()
		actions.tab("robux")
		for _, c in cards.robux do
			if c.item.kind == "product" and not c.item.once and c.item.grants and c.item.grants.shopScrap then
				local s = scrolls.robux
				s.CanvasPosition += Vector2.new(0, c.frame.AbsolutePosition.Y - s.AbsolutePosition.Y - 12)
				Kit.focus(c.button)
				return
			end
		end
	end)
	local function placeHint()
		local poor = false
		for _, c in cards.scrap do poor = poor or c.poor == true end
		hint.Visible = poor and view.tab == "scrap"
		local top = poor and 104 or 78
		scrolls.scrap.Position = UDim2.fromOffset(20, top)
		scrolls.scrap.Size = UDim2.new(1, -40, 1, -top - 20)
	end

	-- bag: two info lines, then tickets, then one section per slot
	local bag = scrolls.bag
	local info = Kit.plate({ Name = "Info", BackgroundColor3 = C.plate, Position = UDim2.fromOffset(12, 12), Size = UDim2.fromOffset(INNER_W, 66), Parent = bag })
	local perkLine = Kit.text({ size = 18, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(16, 6), Size = UDim2.new(1, -32, 0, 26), Parent = info })
	local boostLine = Kit.text({ size = 18, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(16, 33), Size = UDim2.new(1, -32, 0, 26), Parent = info })
	local key
	local heads = {}
	local function rebuildBag(meta)
		local selected
		for _, c in cards.bag do
			if GuiService.SelectedObject == c.button then selected = c.item.id end
			c.frame:Destroy()
		end
		for _, h in heads do h:Destroy() end
		table.clear(cards.bag)
		table.clear(heads)
		local y = 88
		local function section(title, items)
			if #items == 0 then return end
			table.insert(heads, Kit.text({ Text = title, size = 20, heavy = true, TextColor3 = C.orange, Position = UDim2.fromOffset(16, y), Size = UDim2.fromOffset(400, 28), Parent = bag }))
			y = grid("bag", items, y + 32, 4, true) + 4
		end
		local tickets, slots = {}, {}
		for _, item in defs.list do
			if item.kind == "ticket" and (tonumber(meta.tickets[item.id]) or 0) > 0 then
				table.insert(tickets, item)
			elseif item.kind == "cosmetic" and meta.owned[item.id] then
				slots[item.slot] = slots[item.slot] or {}
				table.insert(slots[item.slot], item)
			end
		end
		section("쿠폰", tickets)
		for _, slot in defs.raw.SLOTS or {} do section((defs.raw.SLOT_NAME or {})[slot] or slot, slots[slot] or {}) end
		if #heads == 0 then
			table.insert(heads, Kit.text({ Text = "보관함이 텅 비었다. 고철 모아서 하나 들여놔라.", size = 20, TextColor3 = C.dim, TextXAlignment = Enum.TextXAlignment.Center, Position = UDim2.fromOffset(12, 180), Size = UDim2.fromOffset(INNER_W, 40), Parent = bag }))
		end
		bag.CanvasSize = UDim2.fromOffset(0, y + 4)
		if selected then
			local target = view.tabs.bag
			for _, c in cards.bag do if c.item.id == selected then target = c.button end end
			Kit.focus(target)
		end
	end

	local function setInfo(meta)
		local parts = {}
		for _, q in PERK_NAME do
			local v = tonumber(meta.perks[q[1]]) or 1
			if v > 1 then table.insert(parts, q[2] .. " " .. mul(v)) end
		end
		if meta.perks.vip then table.insert(parts, "단골 대우") end
		Kit.setText(perkLine, "지금 받는 혜택:  " .. (#parts > 0 and table.concat(parts, "   ") or "없음. 맨몸으로 일하는 중"))
		table.clear(parts)
		for _, item in defs.list do
			local left = tonumber(meta.active[item.id]) or 0
			if left > 0 then table.insert(parts, ("%s %d판 남음"):format(item.name, left)) end
		end
		Kit.setText(boostLine, "찍어 둔 쿠폰:  " .. (#parts > 0 and table.concat(parts, "   ") or "없음"))
	end

	function view.set(data)
		local extra = tonumber(data.profile.shopScrap) or 0
		Kit.setText(scrap, "고철 " .. Kit.num(data.profile.scrap) .. (extra > 0 and (" (+매점 전용 %s)"):format(Kit.num(extra)) or ""))
		local k = bagKey(data.meta)
		if k ~= key then
			key = k
			rebuildBag(data.meta)
		end
		setInfo(data.meta)
		for _, list in cards do
			for _, c in list do c.set(data, defs) end
		end
		placeHint()
	end

	function view.setTab(id: string)
		view.tab = id
		for name, s in scrolls do
			local on = name == id
			s.Visible = on
			view.tabs[name].BackgroundColor3 = on and C.orange or C.plate
			view.tabs[name].TextColor3 = on and C.ink or C.text
		end
		placeHint()
	end
	view.cards = cards
	view.setTab("robux")
	return view
end

----------------------------------------------------------------- controller
local ctx, player, gui, view, defs
local data = ShopUI.emptyData()
local isOpen, gotMeta = false, false
local lockedUntil, sentAt = 0, 0
local pending -- { act, item, before }: only used to play a sound when the server's answer shows it worked
local priceState = {} -- [itemId] = "busy" | "done"

local function sfx(name) ctx.Bus.fire("Sfx", name) end

local function render()
	if isOpen then view.set(data) end
end

local function close()
	if not isOpen then return end
	isOpen = false
	gui.Enabled = false
	Kit.setMenu("shop", false)
end

-- Live prices: Roblox may show each player a different one. Failed requests are tried again next time.
local function fetchPrices()
	for _, item in defs.list do
		if item.currency == "robux" and (item.assetId or 0) ~= 0 and not priceState[item.id] then
			priceState[item.id] = "busy"
			task.spawn(function()
				local kind = item.kind == "pass" and Enum.InfoType.GamePass or Enum.InfoType.Product
				local ok, info = pcall(MarketplaceService.GetProductInfoAsync, MarketplaceService, item.assetId, kind)
				if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
					priceState[item.id] = "done"
					data.prices[item.id] = info.PriceInRobux
					render()
				else
					priceState[item.id] = nil
				end
			end)
		end
	end
end

local function open()
	if isOpen or (player:GetAttribute("RunId") or 0) ~= 0 then return end
	isOpen = true
	view.set(data)
	gui.Enabled = true
	Kit.setMenu("shop", true) -- before PanelOpened: the menu state must not blink while the other panel closes
	ctx.Bus.fire("PanelOpened", "Shop")
	Kit.pop(view.panel, 0.9)
	Kit.focus(view.tabs[view.tab])
	sfx("ui_open")
	if not gotMeta then ctx.Net.send("RequestMeta") end
	fetchPrices()
end

local function act(action, item)
	if action == "open" then
		ctx.Bus.fire("OpenPanel", item.use) -- that panel's PanelOpened closes this one
		return
	end
	local now = os.clock()
	if now < lockedUntil then return end
	sentAt, lockedUntil = now, now + 1.5
	pending = { act = action, item = item, before = tonumber(data.meta.tickets[item.id]) or 0 }
	if action == "buy" then
		if item.currency == "robux" and (item.assetId or 0) == 0 then sfx("deny") end
		ctx.Net.send("ShopBuy", item.id)
	elseif action == "equip" then
		ctx.Net.send("ShopEquip", item.slot, item.id)
	elseif action == "unequip" then
		ctx.Net.send("ShopEquip", item.slot, "")
	elseif action == "use" then
		ctx.Net.send("ShopUse", item.id)
	end
end

local function answered()
	if not pending then return end
	local item, meta = pending.item, data.meta
	local have = tonumber(meta.tickets[item.id]) or 0
	local done
	if pending.act == "buy" then
		if item.currency == "scrap" and (meta.owned[item.id] or have > pending.before) then done = "buy" end
	elseif pending.act == "equip" then
		if meta.equipped[item.slot] == item.id then done = "equip" end
	elseif pending.act == "unequip" then
		if meta.equipped[item.slot] ~= item.id then done = "equip" end
	elseif have < pending.before then
		done = "equip"
	end
	if done then
		pending = nil
		sfx(done)
	elseif os.clock() > lockedUntil then
		pending = nil
	end
	-- unlock early, but never so early that a double click sends twice
	lockedUntil = math.min(lockedUntil, sentAt + 0.4)
end

local function tableOr(v) return type(v) == "table" and v or {} end

function ShopUI.init(c)
	ctx = c
	Kit.bus = Kit.bus or ctx.Bus
	player = Players.LocalPlayer
	defs = Kit.defs(ctx.Shared, "Shop")
	local root
	gui, root = Kit.screen("TT_Shop", 25, true)
	gui.Enabled = false
	view = ShopUI.build(root, defs, { close = close, act = act, tab = function(id) view.setTab(id) end })

	ctx.Net.on("MetaSync", function(m)
		if type(m) ~= "table" then return end
		local meta = data.meta
		for _, k in { "owned", "equipped", "tickets", "active", "passes", "perks" } do meta[k] = tableOr(m[k]) end
		gotMeta = true
		answered()
		render()
	end)
	ctx.Net.on("ProfileSync", function(p)
		if type(p) ~= "table" then return end
		data.profile = p
		render()
	end)
	-- a pick ticket is only worth buying while a perk is left to learn or raise
	local perkDefs = Kit.defs(ctx.Shared, "Perks")
	ctx.Net.on("PerkSync", function(s)
		if type(s) ~= "table" or type(s.owned) ~= "table" or type(perkDefs.raw.canPick) ~= "function" then return end
		local any = false
		for _, def in perkDefs.list do
			if perkDefs.raw.canPick(def, s.owned) then any = true; break end
		end
		if data.pickable ~= any then
			data.pickable = any
			render()
		end
	end)
	ctx.Net.on("OpenMenu", function(name) if name == "Shop" then open() end end)
	ctx.Bus.on("OpenPanel", function(name) if name == "Shop" then open() end end)
	ctx.Bus.on("PanelOpened", function(name) if name ~= "Shop" then close() end end)
	ctx.Bus.on("Action:Menu", function(pressed) if pressed then close() end end)
	player:GetAttributeChangedSignal("RunId"):Connect(function()
		if (player:GetAttribute("RunId") or 0) ~= 0 then close() end
	end)
end

function ShopUI.start()
	-- the profile may still be loading on the server, or its first MetaSync may have come before we listened
	for i = 1, 6 do
		if gotMeta then break end
		ctx.Net.send("RequestMeta")
		task.wait(1.5 * i)
	end
end

return ShopUI
