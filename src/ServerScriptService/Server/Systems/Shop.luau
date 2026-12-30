--!nonstrict
-- Shop (owner: SHOP): what players own, buy, equip and use, plus every Robux path (passes, products).
-- Clients send ids only; prices, amounts and ownership come from Defs.Shop, the profile and Roblox.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")

local Shop = {}

local TICKET_CAP = 99         -- buying stops here; grants may go over, paid goods are never thrown away
local ACTIVE_CAP = 20         -- runs left on one kind of ticket
local MIN_BOOST_RUN = 60      -- seconds; shorter runs do not use up a ticket
local RECEIPTS_KEPT = 50
local RECEIPT_WAIT = 10       -- seconds to wait for a profile
local PASS_TRIES = 5
local PASS_REFRESH = 180      -- seconds; the engine caches ownership, and free trials end silently
local STATE_LINGER = 15       -- seconds a leaver's passes stay known, so the last run is still paid with them

local MULS = { "xpMul", "scrapMul", "afkMul", "afkCapMul", "dailyMul" }

local ctx
local defs = { list = {}, byId = {}, SLOTS = {}, MUL_CAP = 1 }
local market = MarketplaceService -- tests replace it
local states = {} -- [Player] = { passes = {}, bought = {}, debug = {}, dirty = bool }

local function stateOf(player)
	local st = states[player]
	if not st then
		-- passes: has access now (bought or free trial). bought: really paid for, safe for permanent grants.
		st = { passes = {}, bought = {}, debug = {}, dirty = false }
		states[player] = st
	end
	return st
end

local function notice(player, text: string, kind: string)
	if player.Parent then ctx.Net.fire("Notice", player, text, kind) end
end

local function comma(n: number): string
	local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (s:gsub("^,", ""))
end

-- perks -------------------------------------------------------------------------------------------

function Shop.hasPass(player, passId: string): boolean
	local st = states[player]
	if not st then return false end
	if st.debug[passId] ~= nil then return st.debug[passId] end
	return st.passes[passId] == true
end

local function mergePerks(out, perks)
	if type(perks) ~= "table" then return end
	for _, key in MULS do
		local v = perks[key]
		if type(v) == "number" and v > 0 and v < math.huge then out[key] *= v end
	end
	if perks.vip then out.vip = true end
end

local function perksFor(player, profile)
	local out = { xpMul = 1, scrapMul = 1, afkMul = 1, afkCapMul = 1, dailyMul = 1, vip = false }
	if not profile then return out end
	for _, item in defs.list do
		if item.kind == "pass" and Shop.hasPass(player, item.id) then mergePerks(out, item.perks) end
	end
	for id, runs in profile.active do
		local item = defs.byId[id]
		if item and item.kind == "ticket" and not item.use and type(runs) == "number" and runs > 0 then mergePerks(out, item.perks) end
	end
	for _, key in MULS do out[key] = math.clamp(out[key], 1, math.max(1, defs.MUL_CAP or 1)) end
	return out
end

-- Never yields. All 1 / false until the profile is loaded.
function Shop.perksOf(player)
	return perksFor(player, ctx and ctx.PlayerData.get(player))
end

-- sync --------------------------------------------------------------------------------------------

local function ownsCosmetic(profile, id, slot): boolean
	local item = type(id) == "string" and defs.byId[id]
	return item and item.kind == "cosmetic" and item.slot == slot and profile.owned[id] == true or false
end

local function cosmeticsJson(profile): string
	local parts = {} -- built by hand so the key order, and so the attribute, only changes when the look does
	for _, slot in defs.SLOTS do
		local id = profile.equipped[slot]
		if ownsCosmetic(profile, id, slot) then
			table.insert(parts, HttpService:JSONEncode(slot) .. ":" .. HttpService:JSONEncode(id))
		end
	end
	return "{" .. table.concat(parts, ",") .. "}"
end
Shop._cosmeticsJson = cosmeticsJson

local function snapshotOf(moduleName: string, player, profile)
	local m = ctx[moduleName]
	if not m or type(m.snapshot) ~= "function" then return nil end
	local ok, v = pcall(m.snapshot, player, profile)
	if ok and type(v) == "table" then return v end
	if not ok then warn(("[Shop] %s.snapshot failed: %s"):format(moduleName, tostring(v))) end
	return nil
end

local function flush(player)
	local st = states[player]
	if st then st.dirty = false end
	local profile = ctx.PlayerData.get(player)
	if not profile or not player.Parent then return end
	local perks = perksFor(player, profile)
	player:SetAttribute("Cosmetics", cosmeticsJson(profile))
	player:SetAttribute("Vip", perks.vip)
	local passes = {}
	for _, item in defs.list do
		if item.kind == "pass" and Shop.hasPass(player, item.id) then passes[item.id] = true end
	end
	ctx.Net.fire("MetaSync", player, {
		owned = profile.owned, equipped = profile.equipped, tickets = profile.tickets, active = profile.active,
		passes = passes, perks = perks,
		daily = snapshotOf("Daily", player, profile),
		afk = snapshotOf("AfkLounge", player, profile),
	})
end
Shop._flush = flush

-- Any number of calls in one frame become one MetaSync.
function Shop.sync(player)
	if not player.Parent then return end
	local st = stateOf(player)
	if st.dirty then return end
	st.dirty = true
	task.defer(flush, player)
end

-- grants ------------------------------------------------------------------------------------------

local function count(v): number
	return if type(v) == "number" and v >= 1 and v < math.huge then math.floor(v) else 0
end

-- Never yields. false when the profile is not loaded; nothing is given then.
function Shop.grant(player, grants): boolean
	local profile = ctx.PlayerData.get(player)
	if not profile or type(grants) ~= "table" then return false end
	for id, n in grants.tickets or {} do
		local item = defs.byId[id]
		if item and item.kind == "ticket" then
			profile.tickets[id] = (profile.tickets[id] or 0) + count(n)
		else
			warn("[Shop] grant: unknown ticket " .. tostring(id))
		end
	end
	for _, id in grants.items or {} do
		local item = defs.byId[id]
		if item and item.kind == "cosmetic" then
			profile.owned[id] = true
		else
			warn("[Shop] grant: unknown item " .. tostring(id))
		end
	end
	-- scrap paid for with Robux stays in its own wallet: only this shop takes it, never the workbench
	profile.shopScrap = (tonumber(profile.shopScrap) or 0) + count(grants.shopScrap)
	local scrap, xp = count(grants.scrap), count(grants.xp)
	if scrap > 0 or xp > 0 then
		ctx.Progression.grant(player, { scrap = scrap, xp = xp }) -- also does what touch does
	else
		ctx.Progression.touch(player)
	end
	Shop.sync(player)
	return true
end

-- What a pass gives once per account. Only for passes that were paid for: a free trial has access too,
-- but must not leave anything permanent behind.
local function grantPassBundles(player)
	local profile = ctx.PlayerData.get(player)
	local st = states[player]
	if not profile or not st then return end
	for _, item in defs.list do
		if item.kind == "pass" and item.grants and not profile.owned[item.id] then
			local paid = st.bought[item.id]
			if st.debug[item.id] ~= nil then paid = st.debug[item.id] end
			if paid then
				profile.owned[item.id] = true
				Shop.grant(player, item.grants)
			end
		end
	end
end

-- passes ------------------------------------------------------------------------------------------

-- Yields. A failed request keeps what we knew before. Returns whether Roblox answered.
local function checkPass(player, item): boolean
	local st = stateOf(player)
	local ok, has = pcall(function() return market:UserOwnsGamePassAsync(player.UserId, item.assetId) end)
	if not ok then return false end
	if has and item.grants and not st.bought[item.id] then
		local okOwn, own = pcall(function() return market:GetPassOwnershipAsync(player, item.assetId) end)
		if okOwn and type(own) == "table" and own.Owned then st.bought[item.id] = true end
		if not okOwn then ok = false end -- access is known, the bundle is not: try again
	end
	if not player.Parent then return true end
	local changed = (st.passes[item.id] == true) ~= (has == true)
	st.passes[item.id] = has == true or nil
	grantPassBundles(player)
	if changed then Shop.sync(player) end
	return ok
end
Shop._checkPass = checkPass

local function checkPassRetry(player, item)
	for i = 1, PASS_TRIES do
		if not player.Parent or checkPass(player, item) then return end
		if i < PASS_TRIES then task.wait(2 ^ (i - 1) * (0.75 + math.random() * 0.5)) end
	end
	warn(("[Shop] could not check pass %s for %s"):format(item.id, tostring(player)))
end

local function checkAllPasses(player)
	for _, item in defs.list do
		if item.kind == "pass" and (item.assetId or 0) ~= 0 then task.spawn(checkPassRetry, player, item) end
	end
end

local function onPassPromptClosed(player, assetId, purchased)
	if not purchased then return end
	for _, item in defs.list do
		if item.kind == "pass" and item.assetId == assetId then
			local st = stateOf(player)
			st.checking = st.checking or {}
			if st.checking[item.id] then return end -- one check loop per pass; the event can fire many times
			st.checking[item.id] = true
			task.spawn(function()
				-- never trust the event alone; ownership can lag a moment behind the prompt
				for i = 1, PASS_TRIES do
					checkPass(player, item)
					if not player.Parent then return end
					if stateOf(player).passes[item.id] and (not item.grants or stateOf(player).bought[item.id]) then break end
					task.wait(i)
				end
				st.checking[item.id] = nil
				if Shop.hasPass(player, item.id) then
					notice(player, ("%s 챙겨 뒀다. 바로 적용된다!"):format(item.name), "info")
				end
			end)
			return
		end
	end
end
Shop._onPassPromptClosed = onPassPromptClosed

function Shop._debugSetPass(player, passId: string, owned: boolean?)
	local item = defs.byId[passId]
	if not item or item.kind ~= "pass" then return end
	stateOf(player).debug[passId] = owned
	grantPassBundles(player)
	Shop.sync(player)
end

-- developer products ------------------------------------------------------------------------------

local function recordReceipt(profile, id: string)
	profile.receipts[id] = os.time()
	local ids = {}
	for k in profile.receipts do table.insert(ids, k) end
	if #ids <= RECEIPTS_KEPT then return end
	table.sort(ids, function(a, b)
		if a == id or b == id then return a == id and b ~= id end -- the new one always stays
		return profile.receipts[a] > profile.receipts[b]
	end)
	for i = RECEIPTS_KEPT + 1, #ids do profile.receipts[ids[i]] = nil end
end

function Shop._findPlayer(userId)
	return Players:GetPlayerByUserId(userId)
end

-- Granted means: given in memory AND written to the data store together with the receipt id. A retry
-- finds the receipt and only repeats the save. If this server dies before a save, both are lost
-- together and Roblox sends the receipt again.
local function processReceipt(receipt)
	local NOT_YET = Enum.ProductPurchaseDecision.NotProcessedYet
	local item
	for _, row in defs.list do
		if row.kind == "product" and (row.assetId or 0) ~= 0 and row.assetId == receipt.ProductId then item = row; break end
	end
	if not item then
		warn("[Shop] receipt for an unknown product " .. tostring(receipt.ProductId))
		return NOT_YET
	end
	local player = Shop._findPlayer(receipt.PlayerId)
	local profile = player and ctx.PlayerData.waitFor(player, RECEIPT_WAIT)
	if not profile or not player.Parent then return NOT_YET end
	-- a session that cannot save keeps nothing: leave the receipt for the next session that can
	if not ctx.PlayerData.writable(player) then return NOT_YET end

	local id = tostring(receipt.PurchaseId)
	if not profile.receipts[id] then
		recordReceipt(profile, id) -- same frame as the grant, so no snapshot can hold one without the other
		local grants = item.grants or {}
		local repeated = item.once and profile.owned[item.id] == true
		-- two prompts raced: the bundle is one per account, so the second payment becomes plain shop scrap
		if repeated then grants = { shopScrap = grants.shopScrap or 0 } end
		if not Shop.grant(player, grants) then
			profile.receipts[id] = nil
			return NOT_YET
		end
		if item.once then profile.owned[item.id] = true end
		notice(player, ("%s 받았다. 고맙다!"):format(item.name), "info")
	end
	if ctx.PlayerData.saveNow(player) == true then return Enum.ProductPurchaseDecision.PurchaseGranted end
	return NOT_YET
end
Shop._processReceipt = processReceipt

-- requests ----------------------------------------------------------------------------------------

local function itemFor(id)
	if type(id) ~= "string" or #id > 64 then return nil end
	return defs.byId[id]
end

local function buyRobux(player, item)
	if (item.assetId or 0) == 0 then
		notice(player, "아직 판매 준비 중인 상품이에요", "warn")
		return
	end
	-- do not open the till when this session cannot keep what it buys
	if not ctx.PlayerData.writable(player) then
		notice(player, "이번 접속은 기록이 저장되지 않아서 로벅스 구매를 막아 뒀어요. 다시 접속한 뒤에 사 주세요", "warn")
		return
	end
	local ok, err
	if item.kind == "pass" then
		ok, err = pcall(function() market:PromptGamePassPurchase(player, item.assetId) end)
	elseif item.kind == "product" then
		ok, err = pcall(function() market:PromptProductPurchase(player, item.assetId) end)
	else
		return
	end
	if not ok then
		warn(("[Shop] prompt %s: %s"):format(item.id, tostring(err)))
		notice(player, "계산대가 잠깐 멈췄어요. 조금 뒤에 다시 눌러 주세요", "warn")
	end
end

local function buyScrap(player, profile, item)
	local ticket = item.kind == "ticket"
	if not ticket and item.kind ~= "cosmetic" then return end
	if not ticket and profile.owned[item.id] then
		notice(player, "이미 보관함에 있는 물건이에요", "warn")
		return
	end
	if ticket and (profile.tickets[item.id] or 0) >= TICKET_CAP then
		notice(player, ("쿠폰은 한 종류에 %d장까지만 살 수 있어요"):format(TICKET_CAP), "warn")
		return
	end
	if not ctx.Progression.spendShop(player, item.price) then
		local short = math.max(0, (tonumber(item.price) or 0) - (profile.scrap or 0) - (profile.shopScrap or 0))
		notice(player, ("고철이 %s개 모자라요"):format(comma(short)), "warn")
		return
	end
	if ticket then
		profile.tickets[item.id] = (profile.tickets[item.id] or 0) + 1
		notice(player, ("%s 한 장 챙겼다. 보관함에서 써라!"):format(item.name), "info")
	else
		profile.owned[item.id] = true
		notice(player, ("%s 샀다. 보관함에 넣어 뒀다!"):format(item.name), "info")
	end
end

local function onBuy(player, itemId)
	local item = itemFor(itemId)
	if not item then return end
	local profile = ctx.PlayerData.get(player)
	if not profile then
		notice(player, "아직 장부를 펴는 중이에요. 잠깐만요", "warn")
		return
	end
	if item.hidden then
		notice(player, "매점에서 파는 물건이 아니에요", "warn")
	elseif item.kind == "pass" and Shop.hasPass(player, item.id) then
		notice(player, "이미 가지고 있어요", "warn")
	elseif item.once and profile.owned[item.id] then
		notice(player, "이미 받은 상자예요", "warn")
	elseif item.minLevel and (profile.level or 1) < item.minLevel then
		notice(player, ("계정 레벨 %d부터 살 수 있어요"):format(item.minLevel), "warn")
	elseif item.sellIf == "pick" and ctx.Perks and type(ctx.Perks.hasPickTarget) == "function" and not ctx.Perks.hasPickTarget(player) then
		notice(player, "더 배울 요령이 없어요", "warn")
	elseif item.currency == "robux" then
		buyRobux(player, item)
	elseif item.currency == "scrap" then
		buyScrap(player, profile, item)
	end
	Shop.sync(player) -- on failure too: the client's view may be stale
end
Shop._onBuy = onBuy

local function onEquip(player, slot, itemId)
	if type(slot) ~= "string" or type(itemId) ~= "string" or not table.find(defs.SLOTS, slot) then return end
	if itemId ~= "" and not itemFor(itemId) then return end
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	if itemId ~= "" and not ownsCosmetic(profile, itemId, slot) then
		notice(player, "보관함에 없는 물건이에요", "warn")
	elseif profile.equipped[slot] ~= itemId then
		profile.equipped[slot] = itemId
		ctx.Progression.touch(player)
	end
	Shop.sync(player)
end
Shop._onEquip = onEquip

local function onUse(player, ticketId)
	local item = itemFor(ticketId)
	if not item or item.kind ~= "ticket" then return end
	if item.use then -- spent by another system (the perk book), never a run boost
		notice(player, "요령 수첩에서 쓰는 표예요", "warn")
		return
	end
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	local have, left = profile.tickets[ticketId] or 0, profile.active[ticketId] or 0
	local runs = math.clamp(count(item.runs), 1, ACTIVE_CAP)
	if have < 1 then
		notice(player, "남은 쿠폰이 없어요", "warn")
	elseif left + runs > ACTIVE_CAP then -- refuse instead of burning part of a ticket
		notice(player, ("한 번에 %d런까지만 걸어 둘 수 있어요"):format(ACTIVE_CAP), "warn")
	else
		profile.tickets[ticketId] = if have > 1 then have - 1 else nil
		profile.active[ticketId] = left + runs
		ctx.Progression.touch(player)
		notice(player, ("%s 찍었다. 앞으로 %d런 동안 적용!"):format(item.name, left + runs), "info")
	end
	Shop.sync(player)
end
Shop._onUse = onUse

-- Called by Progression while it pays out a run. Never yields, never throws.
function Shop.consumeRunBoosts(player, profile, result)
	local perks = perksFor(player, profile)
	local seconds = type(result) == "table" and tonumber(result.time) or 0
	if seconds >= MIN_BOOST_RUN and next(profile.active) ~= nil then
		for id, runs in table.clone(profile.active) do
			profile.active[id] = if type(runs) == "number" and runs > 1 then runs - 1 else nil
		end
		task.defer(Shop.sync, player)
	end
	return { xp = perks.xpMul, scrap = perks.scrapMul }
end

-- lifecycle ---------------------------------------------------------------------------------------

function Shop._setMarket(fake)
	market = fake or MarketplaceService
end

function Shop.init(c)
	ctx = c
	defs = require(ctx.Shared.Defs.Shop)
	ctx.PlayerData.Loaded:Connect(function(player)
		if not player.Parent then return end
		stateOf(player)
		grantPassBundles(player)
		Shop.sync(player)
	end)
	ctx.Net.onServer("ShopBuy", onBuy, { rate = 3, burst = 5 })
	ctx.Net.onServer("ShopEquip", onEquip, { rate = 4, burst = 8 })
	ctx.Net.onServer("ShopUse", onUse, { rate = 3, burst = 5 })
	ctx.Net.onServer("RequestMeta", function(player) Shop.sync(player) end, { rate = 0.5, burst = 4 })
end

function Shop.start()
	MarketplaceService.ProcessReceipt = processReceipt -- the only place in the game that sets it
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPassPromptClosed)
	Players.PlayerRemoving:Connect(function(player)
		-- the run a leaver was in may still be paid out after this event
		task.delay(STATE_LINGER, function() states[player] = nil end)
	end)
	Players.PlayerAdded:Connect(checkAllPasses)
	for _, player in Players:GetPlayers() do checkAllPasses(player) end
	while true do
		task.wait(PASS_REFRESH)
		for _, player in Players:GetPlayers() do
			for _, item in defs.list do
				if item.kind == "pass" and (item.assetId or 0) ~= 0 then task.spawn(checkPass, player, item) end
			end
		end
	end
end

return Shop
