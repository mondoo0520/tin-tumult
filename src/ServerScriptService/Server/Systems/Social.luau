--!nonstrict
-- Social (owner: SOCIAL, contract 15.4): friends, parties, badges and server announcements.
-- Friendship is always asked by this server; clients only receive the answer. Roblox calls fail or return
-- nothing in Studio and in unpublished places: every one is in pcall and the feature then stays quiet.
local Players = game:GetService("Players")
local BadgeService = game:GetService("BadgeService")
local UserService = game:GetService("UserService")

local Social = {}

local FRIEND_MUL = 1.1
local MIN_FRIEND_RUN = 60      -- seconds a run must last for the friend_run badge
local KILLS_BADGE = 1000
local ASK_RETRY = { 5, 20 }    -- seconds before asking for friends again after a failure
local LINGER = 15              -- a leaver's last run may be paid out after PlayerRemoving
local WATCH_DT = 1             -- party pad scan
local CHECK_EVERY = 10         -- profile badges and level announcements
local PAD_NOTICE_GAP = 20      -- seconds between two "standing on the pad" notices of one player
local BADGE_RETRY = 300
local QUEUE_MAX, TEXT_MAX = 5, 160
local FRIEND_ROWS = 30         -- friends looked up for the friends board (one data store read each)
local FRIEND_BOARD_PACE = 20   -- seconds between two players' lookups

-- every Roblox call of this module in one table, so tests can replace them
local api = {
	players = function() return Players:GetPlayers() end,
	friendsInServer = function(player) return player:GetFriendsInServerAsync() end,
	isFriend = function(player, userId) return player:IsFriendsWithAsync(userId) end,
	partyId = function(player) return player.PartyId end,
	badgeInfo = function(id) return BadgeService:GetBadgeInfoAsync(id) end,
	awardBadge = function(userId, id) return BadgeService:AwardBadgeAsync(userId, id) end,
	hasBadge = function(userId, id) return BadgeService:UserHasBadgeAsync(userId, id) end,
	friendsWhoPlayed = function(player) return player:GetFriendsWhoPlayedAsync() end,
	userInfos = function(ids) return UserService:GetUserInfosByUserIdsAsync(ids) end,
}
Social._api = api
Social._announceGap = 20 -- contract: one announcement per 20 s

local ctx
local badges = { list = {}, byKey = {} }
local states = {}     -- [Player] = { tens, onPad, padTold, padAt, badgeBusy = {}, badgeRetry = {} }
local friends = {}    -- [userId][userId] = true. Only ever added to while either of the two is here.
local partyTags = {}  -- [PartyId] = "P1", ...: clients never see the real id
local partyCount = 0
local clearsTold = {} -- [runId] = true

local function stateOf(player)
	local st = states[player]
	if not st then
		st = { badgeBusy = {}, badgeRetry = {} }
		states[player] = st
	end
	return st
end

local function notice(player, text: string, kind: string)
	if player.Parent then ctx.Net.fire("Notice", player, text, kind) end
end

local function inRun(player): boolean
	return (player:GetAttribute("RunId") or 0) ~= 0
end

-- friends -----------------------------------------------------------------------------------------

local function areFriends(a: number, b: number): boolean
	return friends[a] ~= nil and friends[a][b] == true
end

-- true when this pair was not known yet
local function link(a: number, b: number): boolean
	if a == b or areFriends(a, b) then return false end
	friends[a] = friends[a] or {}
	friends[b] = friends[b] or {}
	friends[a][b], friends[b][a] = true, true
	return true
end

-- SocialSync { friends = { userId, ... } }: this player's friends who are in the server now
local function sync(player)
	if not player.Parent then return end
	local list = {}
	for _, p in api.players() do
		if areFriends(player.UserId, p.UserId) then table.insert(list, p.UserId) end
	end
	ctx.Net.fire("SocialSync", player, { friends = list })
end

-- Yields. nil when Roblox did not answer.
local function askFriends(player, others): { number }?
	local ok, list = pcall(api.friendsInServer, player)
	local found = {}
	if ok and type(list) == "table" then
		for _, p in list do table.insert(found, p.UserId) end
		return found
	end
	local answered = false
	for _, other in others do
		if other.UserId > 0 then -- Studio test players have negative ids nobody is friends with
			local good, yes = pcall(api.isFriend, player, other.UserId)
			answered = answered or good
			if good and yes == true then table.insert(found, other.UserId) end
		end
	end
	return answered and found or nil
end

-- Yields. Warms the cache for one player; greet = tell friends that this player just came in.
local function refreshFriends(player, greet: boolean?)
	for try = 1, #ASK_RETRY + 1 do
		local others = {}
		for _, p in api.players() do
			if p ~= player then table.insert(others, p) end
		end
		if #others == 0 or not player.Parent then return end
		local found = askFriends(player, others)
		if found then
			local changed = false
			for _, p in others do
				if table.find(found, p.UserId) and p.Parent and link(player.UserId, p.UserId) then changed = true end
			end
			for _, p in others do
				if p.Parent and areFriends(player.UserId, p.UserId) then
					if changed or greet then sync(p) end
					if greet and player.Parent then
						notice(p, ("친구 %s 님이 들어왔어요!"):format(player.DisplayName), "info")
					end
				end
			end
			if changed or greet then sync(player) end
			return
		end
		if not ASK_RETRY[try] then return end
		task.wait(ASK_RETRY[try])
	end
end
Social._refreshFriends = refreshFriends

local function friendAmong(player, mates): boolean
	if type(mates) ~= "table" then return false end
	for _, userId in mates do
		if type(userId) == "number" and areFriends(player.UserId, userId) then return true end
	end
	return false
end

-- Called while a run is paid out. Never yields: reads the cache only.
function Social.runBoost(player, _profile, result)
	local mul = friendAmong(player, type(result) == "table" and result.mates) and FRIEND_MUL or 1
	return { xp = mul, scrap = mul }
end

-- parties -----------------------------------------------------------------------------------------

local function updateParty(player)
	local ok, id = pcall(api.partyId, player)
	local tag = ""
	if ok and type(id) == "string" and id ~= "" then
		if not partyTags[id] then
			partyCount += 1
			partyTags[id] = "P" .. partyCount
		end
		tag = partyTags[id]
	end
	if player:GetAttribute("Party") ~= tag then player:SetAttribute("Party", tag) end
end
Social._updateParty = updateParty

local function insideAny(zones, pos: Vector3): boolean
	for _, zone in zones do
		local p, half = zone.CFrame:PointToObjectSpace(pos), zone.Size / 2
		if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then return true end
	end
	return false
end

-- One look at the co-op pads: a party member who steps on one calls the rest of the party in the lobby.
local function scanPads(zones)
	local list = api.players()
	for _, player in list do
		local st = states[player]
		local tag = player:GetAttribute("Party")
		if st and type(tag) == "string" and tag ~= "" then
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			st.onPad = root ~= nil and not inRun(player) and insideAny(zones, root.Position)
		elseif st then
			st.onPad = false
		end
	end
	for _, player in list do
		local st = states[player]
		if st and st.onPad and not st.padTold then
			st.padTold = true
			if os.clock() - (st.padAt or -math.huge) >= PAD_NOTICE_GAP then
				local tag = player:GetAttribute("Party")
				for _, p in list do
					local other = states[p]
					if p ~= player and p:GetAttribute("Party") == tag and not inRun(p) and not (other and other.onPad) then
						st.padAt = os.clock()
						notice(p, ("파티원 %s 님이 협동 발판에서 기다려요. 같이 출발해요!"):format(player.DisplayName), "info")
					end
				end
			end
		elseif st and not st.onPad then
			st.padTold = false
		end
	end
end
Social._scanPads = scanPads

-- announcements -----------------------------------------------------------------------------------

local queue, sending, lastSent = {}, false, -math.huge

local function drain()
	while #queue > 0 do
		local left = lastSent + Social._announceGap - os.clock()
		if left > 0 then task.wait(left) end
		lastSent = os.clock()
		pcall(ctx.Net.fireAll, "Announce", table.remove(queue, 1))
	end
	sending = false
end

-- Server-written text only (fixed templates and DisplayName). false when it was refused or the queue is full.
function Social.announce(text: string): boolean
	if type(text) ~= "string" then return false end
	text = text:gsub("%c", " ")
	local length = utf8.len(text)
	if not length or length == 0 or length > TEXT_MAX or #queue >= QUEUE_MAX then return false end
	table.insert(queue, text)
	if not sending then
		sending = true
		task.spawn(drain)
	end
	return true
end

-- Announces every tenth account level. The first look only sets the starting point.
local function trackLevel(player, level)
	if type(level) ~= "number" then return end
	local st, tens = stateOf(player), level // 10
	if st.tens and tens > st.tens then
		Social.announce(("%s 님이 계정 레벨 %d 달성!"):format(player.DisplayName, tens * 10))
	end
	st.tens = math.max(st.tens or tens, tens)
end

local function announceClear(player, result)
	if result.cleared ~= true or result.flagged or result.runId == nil or clearsTold[result.runId] then return end
	clearsTold[result.runId] = true -- one line per run, not one per member
	local names = { player.DisplayName }
	for _, p in api.players() do
		if type(result.mates) == "table" and table.find(result.mates, p.UserId) then table.insert(names, p.DisplayName) end
	end
	Social.announce(("%s 님이 정규 작업을 끝까지 버텼다!"):format(table.concat(names, ", ")))
end

-- badges ------------------------------------------------------------------------------------------

-- Yields. Returns whether the player has the badge now.
local function giveBadge(player, def): boolean
	local ok, info = pcall(api.badgeInfo, def.id)
	if not ok or type(info) ~= "table" or not info.IsEnabled then return false end
	local okAward, awarded = pcall(api.awardBadge, player.UserId, def.id)
	if okAward and awarded == true then return true end
	local okHas, has = pcall(api.hasBadge, player.UserId, def.id) -- earned before, e.g. in a session that never saved
	return okHas and has == true
end

-- Never yields. true when an award was started. Remembered in the profile only once Roblox confirms.
function Social.award(player, key: string): boolean
	local def = badges.byKey[key]
	local profile = ctx.PlayerData.get(player)
	if not def or not profile or (def.id or 0) == 0 or profile.badges[key] then return false end
	local st = stateOf(player)
	if st.badgeBusy[key] or os.clock() < (st.badgeRetry[key] or 0) then return false end
	st.badgeBusy[key] = true
	task.spawn(function()
		local has = giveBadge(player, def)
		st.badgeBusy[key] = nil
		if has then
			profile.badges[key] = true
			ctx.PlayerData.saveSoon(player, 5)
		else
			st.badgeRetry[key] = os.clock() + BADGE_RETRY
		end
	end)
	return true
end

-- Everything that can be read off the profile. Also catches badges missed while an id was 0.
local function checkProfile(player)
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	trackLevel(player, profile.level)
	if profile.totals.runs >= 1 then Social.award(player, "first_run") end
	if profile.totals.clears >= 1 then Social.award(player, "first_clear") end
	if profile.level >= 10 then Social.award(player, "level_10") end
	if profile.level >= 25 then Social.award(player, "level_25") end
	if profile.daily.streak >= 7 then Social.award(player, "streak_7") end
end
Social._checkProfile = checkProfile

-- Called by Progression right after the payout.
function Social.onRunResult(player, result, _progress)
	if type(result) ~= "table" then return end
	local withFriend = friendAmong(player, result.mates)
	if withFriend then notice(player, "의리 수당! 친구와 같이 뛰어서 고철과 계정 경험치를 더 받았어요", "info") end
	announceClear(player, result)
	checkProfile(player)
	if result.flagged then return end
	if (tonumber(result.kills) or 0) >= KILLS_BADGE then Social.award(player, "kills_1000") end
	if result.mode == "Coop" and result.cleared == true then Social.award(player, "coop_clear") end
	if withFriend and (tonumber(result.time) or 0) >= MIN_FRIEND_RUN then Social.award(player, "friend_run") end
end

-- friends board -----------------------------------------------------------------------------------
-- Sent as two extra BoardData keys, "Solo_Score_Friends" and "Coop_Score_Friends"; the client shows the
-- page only after it has received them. Needs real data stores, so it never appears in a memory session.

local function friendEntries(store, names, ids)
	local keys = {}
	for i, id in ids do keys[i] = ("User_%d"):format(id) end
	local rows = ctx.Backend.ordered(store):BatchGetAsync(keys)
	local entries = {}
	for i, id in ids do
		local row = rows[keys[i]]
		if row and type(row.value) == "number" and row.value > 0 then
			table.insert(entries, { userId = id, name = names[id] or "이름 모를 고물상", value = row.value })
		end
	end
	table.sort(entries, function(a, b)
		if a.value == b.value then return a.userId < b.userId end
		return a.value > b.value
	end)
	for i, e in entries do e.rank = i end
	return entries
end

-- Yields. true when a board was sent.
local function sendFriendBoards(player): boolean
	if ctx.Backend.getMode() ~= "live" then return false end
	local ok, played = pcall(api.friendsWhoPlayed, player)
	if not ok or type(played) ~= "table" or #played == 0 then return false end
	local ids = table.move(played, 1, math.min(#played, FRIEND_ROWS), 1, {})
	local names = { [player.UserId] = player.DisplayName }
	local okNames, infos = pcall(api.userInfos, ids)
	if okNames then
		for _, info in infos do names[info.Id] = info.DisplayName end
	end
	table.insert(ids, player.UserId)
	local payload, some = {}, false
	for _, mode in { "Solo", "Coop" } do
		local good, entries = pcall(friendEntries, ("Board_AllTime_%s_Score"):format(mode), names, ids)
		if not good then return false end
		for _, e in entries do some = some or e.userId ~= player.UserId end
		payload[mode .. "_Score_Friends"] = { updated = os.time(), entries = entries }
	end
	if not some or not player.Parent then return false end
	ctx.Net.fire("BoardData", player, payload)
	return true
end
Social._sendFriendBoards = sendFriendBoards

local boardQueue = {}
local function friendBoardLoop()
	while true do
		local player = table.remove(boardQueue, 1)
		if player and player.Parent then
			pcall(sendFriendBoards, player)
			task.wait(FRIEND_BOARD_PACE)
		else
			task.wait(2)
		end
	end
end

-- lifecycle ---------------------------------------------------------------------------------------

local function forget(player)
	states[player] = nil
	local here = {}
	for _, p in api.players() do here[p.UserId] = true end
	local id = player.UserId
	if here[id] or not friends[id] then return end -- rejoined, or nothing known
	for other in table.clone(friends[id]) do
		if not here[other] then -- a friend who is still here may yet be paid for a run with this one
			friends[id][other] = nil
			friends[other][id] = nil
			if next(friends[other]) == nil then friends[other] = nil end
		end
	end
	if next(friends[id]) == nil then friends[id] = nil end
end
Social._forget = forget

local function onJoin(player)
	stateOf(player)
	updateParty(player)
	pcall(function()
		player:GetPropertyChangedSignal("PartyId"):Connect(function() updateParty(player) end)
	end)
	table.insert(boardQueue, player)
	task.spawn(refreshFriends, player, true)
end

function Social._debug(): string
	local out = { ("announce queue %d, parties %d"):format(#queue, partyCount) }
	for _, p in api.players() do
		local names = {}
		for _, o in api.players() do
			if areFriends(p.UserId, o.UserId) then table.insert(names, o.DisplayName) end
		end
		local profile = ctx.PlayerData.get(p)
		local got = {}
		for key in profile and profile.badges or {} do table.insert(got, key) end
		table.insert(out, ("%s party=%s friends={%s} badges={%s}"):format(p.DisplayName, tostring(p:GetAttribute("Party")), table.concat(names, ","), table.concat(got, ",")))
	end
	return table.concat(out, " | ")
end

function Social.init(c)
	ctx = c
	badges = require(ctx.Shared.Defs.Badges)
	local host = ctx.RunHost
	if host and host.RunStarted then
		-- friends made in the lobby since joining count for the run that starts now
		host.RunStarted:Connect(function(run)
			if #run.memberList < 2 then return end
			for _, m in run.memberList do task.spawn(refreshFriends, m.player) end
		end)
	end
end

function Social.start()
	Players.PlayerAdded:Connect(onJoin)
	Players.PlayerRemoving:Connect(function(player) task.delay(LINGER, forget, player) end)
	for _, player in api.players() do onJoin(player) end
	task.spawn(friendBoardLoop)

	local zones = {}
	local lobby = workspace:WaitForChild("Lobby", 10)
	local pads = lobby and lobby:FindFirstChild("Pads")
	for _, pad in pads and pads:GetChildren() or {} do
		local zone = pad:FindFirstChild("Zone")
		if pad:GetAttribute("Mode") == "Coop" and zone and zone:IsA("BasePart") then table.insert(zones, zone) end
	end
	local nextCheck = 0
	while true do
		local ok, err = pcall(function()
			if partyCount > 0 then scanPads(zones) end
			if os.clock() >= nextCheck then
				nextCheck = os.clock() + CHECK_EVERY
				for _, player in api.players() do checkProfile(player) end
			end
		end)
		if not ok then
			warn("[Social] " .. tostring(err))
			task.wait(30)
		end
		task.wait(WATCH_DT)
	end
end

return Social
