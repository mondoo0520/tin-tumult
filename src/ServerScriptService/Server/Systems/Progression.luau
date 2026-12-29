--!nonstrict
-- Progression (owner: DATA): account level, scrap, unlocks, workbench, bests, and everything the client
-- is told about its profile. All amounts are computed here from server-side run results.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Curves = require(Shared.Curves)
local CharDefs = require(Shared.Defs.Characters)
local Workbench = require(Shared.Defs.Workbench)
local Tiers = require(Shared.Defs.Tiers)

local Progression = {}

local ctx
local pending = {} -- [Player] = { result }: runs finished before the profile was loaded

local function num(v): number -- finite and non-negative
	if type(v) ~= "number" or v ~= v or v < 0 or v == math.huge then return 0 end
	return v
end

-- pure rules on a profile table (no player, no yielding) ----------------------------------------

local function grantUnlocks(profile): { string }
	local new = {}
	for _, def in CharDefs.list do
		if profile.level >= (def.unlockLevel or 1) and not profile.unlockedChars[def.id] then
			profile.unlockedChars[def.id] = true
			table.insert(new, def.id)
		end
	end
	return new
end

-- After a load: content may have changed since the profile was written.
local function reconcile(profile)
	grantUnlocks(profile)
	if not CharDefs.byId[profile.charId] or not profile.unlockedChars[profile.charId] then
		profile.charId = CharDefs.list[1].id
	end
	if not Tiers.unlocked(profile.tier, profile.tierCleared) then profile.tier = 1 end
end

local function noteClear(profile, tier): boolean
	local id = Tiers.get(tier).id
	if id <= profile.tierCleared then return false end
	profile.tierCleared = id
	return true
end

local function addXp(profile, amount: number)
	profile.xp += amount
	local need = Curves.accountXpNeed(profile.level)
	while profile.xp >= need do
		profile.xp -= need
		profile.level += 1
		need = Curves.accountXpNeed(profile.level)
	end
	return need
end

-- mul: { xp, scrap } from the shop (passes, active tickets); nil = no boost
local function applyToProfile(profile, r, mul)
	local time, kills = num(r.time), num(r.kills)
	local clean = {
		time = time, kills = kills, cleared = r.cleared == true,
		bossesKilled = num(r.bossesKilled), bolts = num(r.bolts),
	}
	local xpMul = math.clamp(num(mul and mul.xp or 1), 1, 8)
	local scrapMul = math.clamp(num(mul and mul.scrap or 1), 1, 8)
	local xpGained = math.floor(Curves.accountXpFor(clean) * xpMul)
	local scrapGained = math.floor(Curves.scrapFor(clean) * scrapMul)
	local levelBefore = profile.level

	local need = addXp(profile, xpGained)
	profile.scrap += scrapGained

	local totals = profile.totals
	totals.runs += 1
	totals.kills += kills
	if clean.cleared then
		totals.clears += 1
		noteClear(profile, r.tier) -- normally noted when the boss fell; this covers a profile that loaded late
	end

	-- bests follow the boards: whole team's kills, whole seconds, no flagged or very short runs
	local newBests = {}
	local bests = profile.bests[r.mode]
	if bests and not r.flagged and time >= Config.RUN.MIN_RANKED_TIME then
		local values = { Time = time, Kills = num(r.teamKills or r.kills), Score = num(r.score) }
		for _, metric in Config.BOARDS.METRICS do
			local value = math.floor(values[metric])
			if value > bests[metric] then
				bests[metric] = value
				table.insert(newBests, metric)
			end
		end
	end

	return {
		xpGained = xpGained, levelBefore = levelBefore, levelAfter = profile.level,
		xp = profile.xp, xpNeed = need,
		scrapGained = scrapGained, scrap = profile.scrap,
		newUnlocks = grantUnlocks(profile), newBests = newBests,
		xpMul = xpMul, scrapMul = scrapMul,
	}
end
Progression._applyToProfile = applyToProfile

local function rankOf(profile, def): number
	return math.clamp(math.floor(num(profile.workbench[def.id])), 0, def.maxRank)
end

local function buy(profile, id): (boolean, string)
	local def = type(id) == "string" and Workbench.byId[id]
	if not def then return false, "unknown" end
	local rank = rankOf(profile, def)
	local cost = def.costAt(rank)
	if not cost then return false, "max" end
	if profile.scrap < cost then return false, "poor" end
	profile.scrap -= cost
	profile.workbench[id] = rank + 1
	return true, "ok"
end
Progression._buy = buy

local function bonusesOf(profile): { [string]: number }
	local out = {}
	for _, def in Workbench.list do
		local rank = rankOf(profile, def)
		if rank > 0 then out[def.stat] = (out[def.stat] or 0) + def.perRank * rank end
	end
	return out
end
Progression._bonusesOf = bonusesOf

-- player-facing state ---------------------------------------------------------------------------

local function inRun(player): boolean
	local host = ctx.RunHost
	return host ~= nil and type(host.isInRun) == "function" and host.isInRun(player)
end

local function setStat(folder, name: string, value: number)
	local v = folder:FindFirstChild(name)
	if not v then
		v = Instance.new("IntValue")
		v.Name = name
		v.Parent = folder
	end
	v.Value = value
end

-- Attributes and the built-in player list. Works before the profile is loaded (shows defaults).
local function refresh(player)
	local profile = ctx.PlayerData.get(player)
	player:SetAttribute("AccountLevel", profile and profile.level or 1)
	-- Movement reads CharId, so it must not change while a run is using the old character.
	if player:GetAttribute("CharId") == nil or not inRun(player) then
		player:SetAttribute("CharId", profile and profile.charId or CharDefs.list[1].id)
	end
	local folder = player:FindFirstChild("leaderstats") -- this exact name is required by Roblox
	local isNew = folder == nil
	if isNew then
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
	end
	setStat(folder, "레벨", profile and profile.level or 1)
	setStat(folder, "최고 점수", profile and profile.bests.Solo.Score or 0)
	if isNew then folder.Parent = player end
end

local function sync(player)
	local p = ctx.PlayerData.get(player)
	if not p or not player.Parent then return end
	ctx.Net.fire("ProfileSync", player, {
		level = p.level, xp = p.xp, xpNeed = Curves.accountXpNeed(p.level), scrap = p.scrap,
		shopScrap = p.shopScrap or 0,
		charId = p.charId, unlockedChars = p.unlockedChars, workbench = p.workbench,
		tier = p.tier, tierCleared = p.tierCleared,
		bests = p.bests, totals = p.totals, canSave = ctx.PlayerData.canSave(player),
	})
end

local function changed(player, saveDelay: number)
	if player.Parent then
		refresh(player)
		sync(player)
		-- level-track perks and open slots follow the account level
		local perks = ctx.Perks
		if perks and type(perks.sync) == "function" then pcall(perks.sync, player) end
	end
	ctx.PlayerData.saveSoon(player, saveDelay)
end

local function notice(player, text: string, kind: string)
	ctx.Net.fire("Notice", player, text, kind)
end

-- API -------------------------------------------------------------------------------------------

function Progression.getRunBonuses(player)
	local profile = ctx.PlayerData.get(player)
	if not profile then return {} end
	local out = bonusesOf(profile)
	-- equipped perks add to the same stat keys (contract 15.2)
	local perks = ctx.Perks
	if perks and type(perks.runBonuses) == "function" then
		local ok, extra = pcall(perks.runBonuses, player, profile)
		if ok and type(extra) == "table" then
			for k, v in extra do
				if type(k) == "string" and type(v) == "number" and v == v then out[k] = (out[k] or 0) + v end
			end
		end
	end
	return out
end

-- Shop multipliers for one finished run (passes, active tickets). nil when there is no shop.
local TOTAL_MUL_CAP = 4 -- shop (its own cap is 3) x perks x friends x difficulty tier, all together
local function boostsFor(player, profile, result)
	local xp, scrap = 1, 1
	local function fold(name, fn)
		local sys = ctx[name]
		if sys and type(sys[fn]) == "function" then
			local ok, v = pcall(sys[fn], player, profile, result)
			if ok and type(v) == "table" then
				xp *= math.max(1, tonumber(v.xp) or 1)
				scrap *= math.max(1, tonumber(v.scrap) or 1)
			end
		end
	end
	fold("Shop", "consumeRunBoosts")
	fold("Perks", "accountMuls")
	fold("Social", "runBoost")
	local pay = Tiers.get(result.tier).pay
	xp *= pay
	scrap *= pay
	return { xp = math.min(xp, TOTAL_MUL_CAP), scrap = math.min(scrap, TOTAL_MUL_CAP) }
end

-- Never yields. nil while the profile is still loading; the result is then paid out on load.
function Progression.applyRunResult(player, result)
	local profile = ctx.PlayerData.get(player)
	if not profile then
		if player.Parent then
			pending[player] = pending[player] or {}
			table.insert(pending[player], result)
		end
		return nil
	end
	local progress = applyToProfile(profile, result, boostsFor(player, profile, result))
	changed(player, 1)
	-- badges, announcements (contract 15.4); never allowed to break the payout
	local social = ctx.Social
	if social and type(social.onRunResult) == "function" then task.spawn(pcall, social.onRunResult, player, result, progress) end
	return progress
end

-- Out-of-run rewards (shop, daily check-in, AFK lounge). Never yields. nil while the profile is loading.
function Progression.grant(player, reward, saveDelay: number?)
	local profile = ctx.PlayerData.get(player)
	if not profile or type(reward) ~= "table" then return nil end
	local levelBefore = profile.level
	local xp, scrap = math.floor(num(reward.xp)), math.floor(num(reward.scrap))
	if xp > 0 then addXp(profile, xp) end
	if scrap > 0 then profile.scrap += scrap end
	local newUnlocks = grantUnlocks(profile)
	changed(player, saveDelay or 5)
	return { levelBefore = levelBefore, levelAfter = profile.level, newUnlocks = newUnlocks }
end

-- Never yields. false when the profile is missing or the scrap is not there.
function Progression.spend(player, scrap: number): boolean
	local profile = ctx.PlayerData.get(player)
	local cost = math.floor(num(scrap))
	if not profile or type(scrap) ~= "number" or cost ~= scrap or profile.scrap < cost then return false end
	profile.scrap -= cost
	changed(player, 5)
	return true
end

-- Shop purchases: shop-only scrap (bought with Robux) is used first, earned scrap covers the rest.
-- Never yields. false when the two together are not enough.
function Progression.spendShop(player, scrap: number): boolean
	local profile = ctx.PlayerData.get(player)
	local cost = math.floor(num(scrap))
	if not profile or type(scrap) ~= "number" or cost ~= scrap then return false end
	local wallet = math.floor(num(profile.shopScrap))
	if wallet + profile.scrap < cost then return false end
	local fromWallet = math.min(wallet, cost)
	profile.shopScrap = wallet - fromWallet
	profile.scrap -= cost - fromWallet
	changed(player, 5)
	return true
end

-- After another system changed profile fields: attributes, ProfileSync and a queued save.
function Progression.touch(player, saveDelay: number?)
	changed(player, saveDelay or 5)
end

local function onSelectCharacter(player, charId)
	if type(charId) ~= "string" then return end
	local def = CharDefs.byId[charId]
	local profile = ctx.PlayerData.get(player)
	if not def or not profile or profile.charId == charId then return end
	if not profile.unlockedChars[charId] then
		notice(player, ("%s: 계정 레벨 %d에 열려요"):format(def.name, def.unlockLevel or 1), "warn")
		sync(player)
		return
	end
	if inRun(player) then
		notice(player, "캐릭터는 로비에서 바꿀 수 있어요", "warn")
		sync(player)
		return
	end
	profile.charId = charId
	changed(player, 5)
end

-- The tier this player's runs start with (RunHost asks the party leader's).
function Progression.tierOf(player): number
	local profile = ctx.PlayerData.get(player)
	return Tiers.get(profile and profile.tier).id
end

-- The final boss of a tier fell while this player was in the run.
function Progression.onTierCleared(player, tier: number)
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	local before = profile.tierCleared
	if not noteClear(profile, tier) then return end
	changed(player, 1)
	-- tell the player which tiers this clear opened
	for _, def in Tiers.list do
		if def.needs > before and def.needs <= profile.tierCleared and def.id > profile.tierCleared then
			notice(player, ("%s 난이도가 열렸다! 로비 난이도 창에서 골라라"):format(def.name), "info")
		end
	end
end

local function onTierSet(player, tier)
	if type(tier) ~= "number" or tier % 1 ~= 0 then return end
	local def = Tiers.byId[tier]
	local profile = ctx.PlayerData.get(player)
	if not def or not profile or profile.tier == tier then return end
	if not Tiers.unlocked(tier, profile.tierCleared) then
		notice(player, ("%s: %s 난이도를 한 번 깨면 열려요"):format(def.name, Tiers.get(def.needs).name), "warn")
		sync(player)
		return
	end
	if inRun(player) then
		notice(player, "난이도는 로비에서 바꿀 수 있어요", "warn")
		sync(player)
		return
	end
	profile.tier = tier
	changed(player, 5)
end
Progression._onTierSet = onTierSet

local BUY_REASON = { max = "이미 끝까지 강화했어요", poor = "고철이 모자라요" }

local function onBuyUpgrade(player, id)
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	local ok, reason = buy(profile, id)
	if ok then
		local def = Workbench.byId[id]
		notice(player, ("%s %d단계 완료!"):format(def.name, profile.workbench[id]), "info")
		changed(player, 5)
	elseif BUY_REASON[reason] then
		notice(player, BUY_REASON[reason], "warn")
		sync(player) -- the client's numbers may be stale
	end
end
Progression._onSelectCharacter = onSelectCharacter
Progression._onBuyUpgrade = onBuyUpgrade

local LOAD_NOTICE = {
	error = "저장 서버에 연결하지 못했어요. 이번 접속의 기록은 저장되지 않아요",
	locked = "다른 서버가 기록을 아직 쓰고 있어요. 이번 접속은 저장되지 않으니 몇 분 뒤 다시 들어와 주세요",
	newer_schema = "이 서버는 이전 버전이라 기록이 저장되지 않아요. 다시 들어와 주세요",
	unreadable = "기록을 읽지 못했어요. 이번 접속의 기록은 저장되지 않아요",
}

local function onLoaded(player, profile)
	reconcile(profile)
	local queue = pending[player]
	pending[player] = nil
	if queue then
		for _, result in queue do applyToProfile(profile, result, boostsFor(player, profile, result)) end
		ctx.PlayerData.saveSoon(player, 1)
	end
	if not player.Parent then return end
	refresh(player)
	sync(player)
	local text = LOAD_NOTICE[ctx.PlayerData.status(player)]
	if text then notice(player, text, "warn") end
end
Progression._onLoaded = onLoaded

local function setup(player)
	refresh(player)
	-- leaving a run: show the character the profile actually has selected
	player:GetAttributeChangedSignal("RunId"):Connect(function()
		if (player:GetAttribute("RunId") or 0) == 0 then refresh(player) end
	end)
end

function Progression.init(c)
	ctx = c
	ctx.PlayerData.Loaded:Connect(onLoaded)
	ctx.PlayerData.StatusChanged:Connect(function(player)
		if not player.Parent then return end
		sync(player)
		notice(player, "다른 서버에 접속해서 여기 기록은 더 저장되지 않아요", "warn")
	end)
	ctx.Net.onServer("SelectCharacter", onSelectCharacter, { rate = 3, burst = 5 })
	ctx.Net.onServer("BuyUpgrade", onBuyUpgrade, { rate = 4, burst = 6 })
	ctx.Net.onServer("TierSet", onTierSet, { rate = 3, burst = 5 })
	ctx.Net.onServer("RequestProfile", sync, { rate = 0.5, burst = 4 })
	Players.PlayerRemoving:Connect(function(player) pending[player] = nil end)
	Players.PlayerAdded:Connect(setup)
	for _, player in Players:GetPlayers() do setup(player) end
end

return Progression
