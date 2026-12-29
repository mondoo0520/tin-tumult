--!nonstrict
-- Perks (owner: PERKS, contract 15.2): what players know, wear, draw and pick. Clients send ids and slot
-- numbers only; every rule, roll and price is decided here from Defs.Perks and the profile.
-- Capsules cost earned scrap (Progression.spend) or a free capsule ticket, never shop scrap: nothing
-- bought with Robux may end up in a random draw. Robux multipliers do speed earned scrap up, so capsules still
-- follow the paid-random-item policy: restricted players learn perks in a fixed order instead.
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")

local Perks = {}

local CAPSULE_TICKET, PICK_TICKET = "tk_capsule", "tk_pick"
local SAVE_DELAY = 2
local POLICY_TRIES, POLICY_WAIT = 3, 3 -- lookups per player, seconds between them

local ctx
local defs
local rng = Random.new()
local policy = PolicyService -- tests replace it
local restricted = {} -- [Player] = what Roblox answered; nil = no answer yet
local forced = {}     -- [Player] = test override

local function whole(v): number -- finite, non-negative, whole
	return if type(v) == "number" and v >= 1 and v < math.huge then math.floor(v) else 0
end

local function notice(player, text: string, kind: string)
	if player.Parent then ctx.Net.fire("Notice", player, text, kind) end
end

-- pure rules on a profile ---------------------------------------------------------------------------

local function rankOf(profile, id): number -- 0 = not learned
	return math.min(whole(profile.perks.owned[id]), defs.MAX_RANK)
end

-- { [id] = clean rank } of perks that still exist
local function ownedOf(profile)
	local out = {}
	for _, def in defs.list do
		local rank = rankOf(profile, def.id)
		if rank > 0 then out[def.id] = rank end
	end
	return out
end

local function hasPass(player, id): boolean
	local shop = ctx.Shop
	if not shop or type(shop.hasPass) ~= "function" then return false end
	local ok, has = pcall(shop.hasPass, player, id)
	return ok and has == true
end

local PASS_ID -- the pass that opens every slot early; read from the slot table

local function slotOpen(player, profile, slot: number): boolean
	local def = defs.SLOTS[slot]
	if def.level and (tonumber(profile.level) or 1) >= def.level then return true end
	return hasPass(player, def.pass or PASS_ID)
end

-- calls fn(def, rank) for every perk that is learned and sits in an open slot, once per perk
local function eachWorn(player, profile, fn)
	local seen = {}
	for slot, slotDef in defs.SLOTS do
		local id = profile.perks.equipped[slot]
		local def = type(id) == "string" and defs.byId[id]
		if def and not seen[id] and (def.side or not slotDef.side) then
			local rank = rankOf(profile, id)
			if rank > 0 and slotOpen(player, profile, slot) then
				seen[id] = true
				fn(def, rank)
			end
		end
	end
end

-- Perks on the level track. Returns the names of new ones.
local function grantTrack(profile): { any }
	local new = {}
	for _, def in defs.list do
		if def.level and profile.level >= def.level and rankOf(profile, def.id) == 0 then
			profile.perks.owned[def.id] = 1
			table.insert(new, def)
		end
	end
	return new
end

-- No answer from Roblox counts as restricted.
local function isRestricted(player): boolean
	if forced[player] ~= nil then return forced[player] end
	return restricted[player] ~= false
end

-- n = number of this draw. roll and pick are in [0, 1).
local function rollPerk(owned, n: number, roll: number, pick: number)
	local pools = defs.poolFor(owned)
	local odds = defs.oddsAt(n, pools)
	local at, chosen = roll * 100, nil
	for _, rarity in defs.RARITIES do
		if odds[rarity] > 0 then
			chosen = rarity -- the last one with a chance also takes any rounding remainder
			if at < odds[rarity] then break end
			at -= odds[rarity]
		end
	end
	local pool = pools[chosen]
	return pool[math.min(#pool, math.floor(pick * #pool) + 1)]
end
Perks._rollPerk = rollPerk

-- Learns a perk or raises its rank. Returns rank, dup, refund (scrap still to be paid by the caller).
local function learn(profile, def): (number, boolean, number)
	local rank = rankOf(profile, def.id)
	if rank >= defs.MAX_RANK then return rank, true, defs.CAPSULE.dupRefund end
	profile.perks.owned[def.id] = rank + 1
	return rank + 1, rank > 0, 0
end

-- API -----------------------------------------------------------------------------------------------

-- Never yields. Additive values for StatCalc from the combat perks that work right now.
function Perks.runBonuses(player, profile): { [string]: number }
	local out = {}
	eachWorn(player, profile, function(def, rank)
		if def.char and def.char ~= profile.charId then return end
		for key, v in defs.bonusOf(def, rank) do out[key] = (out[key] or 0) + v end
	end)
	return out
end

-- Never yields. What a finished run pays is multiplied by this; each value is at least 1.
function Perks.accountMuls(player, profile, _result): { xp: number, scrap: number }
	local out = { xp = 1, scrap = 1 }
	eachWorn(player, profile, function(def, rank)
		for key, v in defs.accountOf(def, rank) do
			if out[key] then out[key] *= math.max(1, v) end
		end
	end)
	return out
end

-- Hands out level-track perks, then tells the client. Progression calls this after every profile change,
-- so nothing in here may call Progression.
function Perks.sync(player)
	local profile = ctx.PlayerData.get(player)
	if not profile or not player.Parent then return end
	local new = grantTrack(profile)
	if #new > 0 then ctx.PlayerData.saveSoon(player, SAVE_DELAY) end

	local slots, equipped = {}, {}
	for i, def in defs.SLOTS do
		local open = slotOpen(player, profile, i)
		slots[i] = {
			open = open, side = def.side == true,
			needLevel = if not open then def.level else nil, needPass = if not open then def.pass else nil,
		}
		local id = profile.perks.equipped[i]
		equipped[i] = if type(id) == "string" and defs.byId[id] and rankOf(profile, id) > 0 then id else ""
	end
	ctx.Net.fire("PerkSync", player, {
		owned = ownedOf(profile), equipped = equipped, slots = slots,
		capsules = whole(profile.tickets[CAPSULE_TICKET]), picks = whole(profile.tickets[PICK_TICKET]),
		cost = defs.CAPSULE.cost, draws = whole(profile.perks.draws), level = profile.level,
		fixedOrder = if isRestricted(player) then true else nil,
	})
	for _, def in new do
		ctx.Net.fire("PerkResult", player, { kind = "level", id = def.id, rank = 1, dup = false, refund = 0 })
	end
	if #new == 1 then
		notice(player, ("새 요령을 배웠다: %s. 요령 수첩에서 끼워라!"):format(new[1].name), "info")
	elseif #new > 1 then
		notice(player, ("새 요령 %d개를 배웠다. 요령 수첩에서 끼워라!"):format(#new), "info")
	end
end

-- Never yields. Would a pick ticket be good for anything right now? The shop asks before selling one.
function Perks.hasPickTarget(player): boolean
	local profile = ctx.PlayerData.get(player)
	if not profile then return false end
	local owned = ownedOf(profile)
	for _, def in defs.list do
		if defs.canPick(def, owned) then return true end
	end
	return false
end

-- Yields. Leaves the player restricted when Roblox never answers.
local function checkPolicy(player)
	for i = 1, POLICY_TRIES do
		if not player.Parent then return end
		local ok, info = pcall(function() return policy:GetPolicyInfoForPlayerAsync(player) end)
		if not player.Parent then return end
		local answer = ok and type(info) == "table" and info.ArePaidRandomItemsRestricted
		if ok and type(answer) == "boolean" and type(info) == "table" then
			restricted[player] = answer
			Perks.sync(player)
			return
		end
		if i < POLICY_TRIES then task.wait(POLICY_WAIT) end
	end
	warn(("[Perks] no policy answer for %s: capsules stay in fixed order"):format(tostring(player)))
end

-- requests ------------------------------------------------------------------------------------------

local function defOf(id)
	return if type(id) == "string" and #id <= 64 then defs.byId[id] else nil
end

local function changed(player)
	ctx.PlayerData.saveSoon(player, SAVE_DELAY)
	Perks.sync(player)
end

-- The bag in the shop shows ticket counts too.
local function takeTicket(player, profile, ticket: string): boolean
	local have = whole(profile.tickets[ticket])
	if have < 1 then return false end
	profile.tickets[ticket] = if have > 1 then have - 1 else nil
	if ctx.Shop and type(ctx.Shop.sync) == "function" then pcall(ctx.Shop.sync, player) end
	return true
end

-- Returns a reason when the change is refused, nil when it was made (or changed nothing).
local function equip(player, profile, slot: number, id: string): string?
	local equipped = profile.perks.equipped
	-- a run reads combat perks at its start and side jobs at its end: no swapping in between
	local host = ctx.RunHost
	if host and type(host.isInRun) == "function" and host.isInRun(player) then return "요령은 로비에서 바꿀 수 있어요" end
	if id == "" then
		equipped[slot] = ""
		return nil
	end
	local def = defs.byId[id]
	if rankOf(profile, id) == 0 then return "아직 배우지 않은 요령이에요" end
	if not slotOpen(player, profile, slot) then return "아직 열리지 않은 칸이에요" end
	if defs.SLOTS[slot].side and not def.side then return "이 칸에는 부업 요령만 들어가요" end
	for i in defs.SLOTS do
		if i ~= slot and equipped[i] == id then
			if slotOpen(player, profile, i) then return "이미 다른 칸에 끼운 요령이에요" end
			equipped[i] = "" -- it sat in a slot that has closed: move it instead of locking it away
		end
	end
	equipped[slot] = id
	return nil
end

local function onEquip(player, slot, id)
	if type(slot) ~= "number" or not defs.SLOTS[slot] or (id ~= "" and not defOf(id)) then return end
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	local refused = equip(player, profile, slot, id)
	if refused then
		notice(player, refused, "warn")
		Perks.sync(player) -- the client's view may be stale
	else
		changed(player)
	end
end
Perks._onEquip = onEquip

local function onDraw(player)
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	if not takeTicket(player, profile, CAPSULE_TICKET) and not ctx.Progression.spend(player, defs.CAPSULE.cost) then
		notice(player, ("고철이 모자라요. 캡슐 하나에 고철 %d"):format(defs.CAPSULE.cost), "warn")
		Perks.sync(player)
		return
	end
	-- nothing below yields: the price, the draw count and the perk always change together
	local n = whole(profile.perks.draws) + 1
	profile.perks.draws = n
	local owned = ownedOf(profile)
	local def = if isRestricted(player) then defs.nextFixed(owned) else rollPerk(owned, n, rng:NextNumber(), rng:NextNumber())
	local rank, dup, refund = learn(profile, def)
	if refund > 0 then ctx.Progression.grant(player, { scrap = refund }) end
	ctx.Net.fire("PerkResult", player, { kind = "draw", id = def.id, rank = rank, dup = dup, refund = refund })
	changed(player)
	local social = ctx.Social
	if def.rarity == "epic" and social and type(social.announce) == "function" then
		task.spawn(pcall, social.announce, ("%s님이 비법 요령 「%s」 획득!"):format(player.DisplayName, def.name))
	end
end
Perks._onDraw = onDraw

local function onPick(player, id)
	local def = defOf(id)
	local profile = def and ctx.PlayerData.get(player)
	if not profile then return end
	if not defs.canPick(def, ownedOf(profile)) then
		notice(player, "선택권으로 고를 수 없는 요령이에요", "warn")
		Perks.sync(player)
		return
	end
	if not takeTicket(player, profile, PICK_TICKET) then
		notice(player, "요령 선택권이 없어요", "warn")
		Perks.sync(player)
		return
	end
	local rank, dup = learn(profile, def)
	ctx.Net.fire("PerkResult", player, { kind = "pick", id = def.id, rank = rank, dup = dup, refund = 0 })
	changed(player)
end
Perks._onPick = onPick

-- Studio tests only (DebugHooks).
function Perks._debugGive(player, id, rank): string
	local def = defOf(id)
	local profile = ctx.PlayerData.get(player)
	if not def then return "unknown perk " .. tostring(id) end
	if not profile then return "no profile" end
	profile.perks.owned[def.id] = math.clamp(whole(rank), 1, defs.MAX_RANK)
	changed(player)
	return ("%s=%d"):format(def.id, profile.perks.owned[def.id])
end

-- on = true / false forces the state, nil goes back to what Roblox answered.
function Perks._debugRestricted(player, on: boolean?): string
	forced[player] = on
	Perks.sync(player)
	return "restricted=" .. tostring(isRestricted(player))
end

function Perks._setPolicy(fake)
	policy = fake or PolicyService
end

function Perks.init(c)
	ctx = c
	defs = require(ctx.Shared.Defs.Perks)
	for _, slot in defs.SLOTS do PASS_ID = slot.pass or PASS_ID end
	-- deferred: Progression settles unlocks and unpaid runs on the same signal first
	ctx.PlayerData.Loaded:Connect(function(player)
		task.defer(Perks.sync, player)
		task.spawn(checkPolicy, player)
	end)
	ctx.Net.onServer("PerkEquip", onEquip, { rate = 4, burst = 8 })
	ctx.Net.onServer("PerkDraw", onDraw, { rate = 2, burst = 3 })
	ctx.Net.onServer("PerkPick", onPick, { rate = 2, burst = 3 })
	ctx.Net.onServer("RequestPerks", function(player) Perks.sync(player) end, { rate = 0.5, burst = 4 })
end

function Perks.start()
	Players.PlayerRemoving:Connect(function(player)
		restricted[player], forced[player] = nil, nil
	end)
end

return Perks
