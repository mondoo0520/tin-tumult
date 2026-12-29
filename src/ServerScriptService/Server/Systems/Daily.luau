--!nonstrict
-- Daily check-in "출근 도장" (owner: ATTEND). One stamp per UTC day; the server decides everything.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Defs = require(Shared.Defs.Daily)
local ShopDefs = require(Shared.Defs.Shop)

local Daily = {}

local DAY = 86400
local ctx
local debugShift = 0

-- UTC day number as this server sees it (AfkLounge uses it too, so a test shift moves both).
function Daily.today(): number
	return os.time() // DAY + debugShift
end

function Daily._debugShift(days: number)
	debugShift += math.floor(tonumber(days) or 0)
end

-- pure rules --------------------------------------------------------------------------------------

-- The cell the next claim stamps, and the streak that claim continues (0 = broken).
local function nextClaim(daily, dayNo: number): (number, number)
	local missed = dayNo > daily.last + 1
	local cell = (missed and Defs.RESET_ON_MISS) and 1 or daily.day % Defs.CYCLE + 1
	return cell, missed and 0 or daily.streak
end

local function rewardFor(cell: number, level: number, mul: number)
	local r = Defs.rewardFor(cell, level)
	r.scrap = math.floor((r.scrap or 0) * mul + 1e-6)
	r.xp = math.floor((r.xp or 0) * mul + 1e-6)
	return r
end

-- shop access: the shop may be missing or a stub ----------------------------------------------------

local function dailyMul(player): number
	local shop = ctx.Shop
	if shop and type(shop.perksOf) == "function" then
		local ok, perks = pcall(shop.perksOf, player)
		local m = ok and type(perks) == "table" and perks.dailyMul
		if type(m) == "number" and m >= 1 then return m end
	end
	return 1
end

local function sync(player)
	local shop = ctx.Shop
	if shop and type(shop.sync) == "function" then pcall(shop.sync, player) end
end

-- grants: { tickets = ... } or { items = ... }
local function shopGrant(player, grants): boolean
	local shop = ctx.Shop
	if not shop or type(shop.grant) ~= "function" then
		warn("[Daily] no shop: ticket or item reward skipped")
		return false
	end
	local ok, res = pcall(shop.grant, player, grants)
	if not ok or res == false then
		warn("[Daily] shop reward failed: " .. tostring(res))
		return false
	end
	return true
end

local function comma(n: number): string
	local s = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (s:gsub("^,", ""))
end

-- API ---------------------------------------------------------------------------------------------

-- The `daily` block of MetaSync, plus `total` (all stamps so far) for the milestone line. Never yields.
function Daily.snapshot(player, profile)
	local d = profile.daily
	local dayNo = Daily.today()
	local canClaim = dayNo > d.last
	local cell, streak = nextClaim(d, dayNo)
	local mul = dailyMul(player)
	local rewards = table.create(Defs.CYCLE)
	for i = 1, Defs.CYCLE do rewards[i] = rewardFor(i, profile.level, mul) end
	return {
		canClaim = canClaim, day = cell, streak = streak, cycle = Defs.CYCLE,
		nextIn = canClaim and 0 or DAY - os.time() % DAY,
		rewards = rewards, total = d.total,
	}
end

-- Nothing in here yields, and daily.last is written first, so one day can never pay twice.
local function onClaim(player)
	local profile = ctx.PlayerData.get(player)
	if not profile then
		ctx.Net.fire("Notice", player, "장부를 아직 찾는 중이에요. 잠시 뒤 다시 찍어 주세요", "warn")
		return
	end
	local d = profile.daily
	local dayNo = Daily.today()
	if dayNo <= d.last then
		ctx.Net.fire("Notice", player, "오늘 도장은 벌써 찍었어요. 내일 또 출근해요!", "warn")
		sync(player) -- the client's view is stale
		return
	end
	local cell, streak = nextClaim(d, dayNo)
	local reward = rewardFor(cell, profile.level, dailyMul(player))
	d.last = dayNo
	d.day = cell
	d.streak = streak + 1
	d.total += 1

	local result = ctx.Progression.grant(player, { scrap = reward.scrap, xp = reward.xp }, 1)
	local parts = {}
	if reward.scrap > 0 then table.insert(parts, "고철 +" .. comma(reward.scrap)) end
	if reward.xp > 0 then table.insert(parts, "경험치 +" .. comma(reward.xp)) end
	if reward.tickets and next(reward.tickets) and shopGrant(player, { tickets = reward.tickets }) then
		for id, n in reward.tickets do
			local item = ShopDefs.byId[id]
			table.insert(parts, ("%s %d장"):format(item and item.name or "쿠폰", n))
		end
	end
	ctx.Net.fire("Notice", player, "출근 도장 쾅! " .. table.concat(parts, ", "), "info")
	for _, m in Defs.MILESTONES or {} do
		if m.total == d.total and shopGrant(player, { items = m.items }) then
			ctx.Net.fire("Notice", player, m.text, "info")
		end
	end
	if result and result.levelAfter > result.levelBefore then
		ctx.Net.fire("Notice", player, ("계정 레벨 %d 달성!"):format(result.levelAfter), "info")
	end
	sync(player)
end
Daily._onClaim = onClaim

function Daily.init(c)
	ctx = c
	ctx.Net.onServer("DailyClaim", onClaim, { rate = 0.5, burst = 1 })
end

return Daily
