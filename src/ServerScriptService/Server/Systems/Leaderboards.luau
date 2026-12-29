--!nonstrict
-- Leaderboards (owner: DATA): 12 boards (mode x metric x range) on OrderedDataStores.
-- * key User_<UserId>, one player per key. Co-op stores the team's result once per member, so Roblox can
--   delete one player's data on request.
-- * weekly boards reuse one store: stored = weekIndex * 1e9 + value, read back with a min/max range.
-- * values are integers: Time in whole seconds, Kills, Score.
-- * a finished run shows on this server's boards at once (`recent`); the store write is queued.
local Players = game:GetService("Players")
local UserService = game:GetService("UserService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Shared").Config)
local Backend = require(script.Parent.Backend)

local BOARDS = Config.BOARDS
local WEEK_BASE = 1_000_000_000
local MONDAY_EPOCH = 345_600   -- 1970-01-05 00:00 UTC, so weeks turn on Monday 09:00 in Korea
local WEEK_SECONDS = 604_800
local RECENT_TTL = 600         -- how long an own record is laid over store reads that may be stale
local WORKERS = 4
local MAX_TRIES = 5
local NAME_TTL, NAME_FAIL_TTL = 3600, 60
local UNKNOWN_NAME = "이름 모를 고물상"

local Leaderboards = {}

local ctx
local defs = {}     -- { key, mode, metric, weekly, store }
local defByKey = {}
local boards = {}   -- [boardKey] = { updated, entries }  (the BoardData payload)
local recent = {}   -- [boardKey][userId] = { stored, at }
local queue = {}    -- array of { def, userId, stored, tries }
local queued = {}   -- [boardKey|userId] = item still waiting in `queue`
local busyWorkers = 0
local closing = false

for _, mode in BOARDS.MODES do
	for _, range in BOARDS.RANGES do
		for _, metric in BOARDS.METRICS do
			local weekly = range == "Week"
			local key = ("%s_%s_%s"):format(mode, metric, range)
			local def = {
				key = key, mode = mode, metric = metric, weekly = weekly,
				store = ("Board_%s_%s_%s"):format(weekly and "Weekly" or "AllTime", mode, metric),
			}
			table.insert(defs, def)
			defByKey[key] = def
			boards[key] = { updated = 0, entries = {} }
			recent[key] = {}
		end
	end
end

local function weekIndex(now: number): number
	return math.floor((now - MONDAY_EPOCH) / WEEK_SECONDS)
end

local function encode(def, value: number, now: number): number
	if not def.weekly then return value end
	return weekIndex(now) * WEEK_BASE + math.min(value, WEEK_BASE - 1)
end

local function decode(def, stored: number): number
	return if def.weekly then stored % WEEK_BASE else stored
end

local function inRange(def, stored: number, now: number): boolean
	return not def.weekly or math.floor(stored / WEEK_BASE) == weekIndex(now)
end
Leaderboards._weekIndex = weekIndex
Leaderboards._encode = encode

-- names -------------------------------------------------------------------------------------------

local names = {} -- [userId] = { name, expires }

local function rememberOnline()
	local expires = os.clock() + NAME_TTL
	for _, p in Players:GetPlayers() do names[p.UserId] = { name = p.DisplayName, expires = expires } end
end

-- Yields when it has to ask Roblox. Studio test ids are negative and cannot be looked up.
local function resolveNames(ids: { number })
	rememberOnline()
	local now, missing = os.clock(), {}
	for _, id in ids do
		local hit = names[id]
		if id > 0 and (not hit or hit.expires <= now) then table.insert(missing, id) end
	end
	if #missing == 0 then return end
	local ok, infos = pcall(UserService.GetUserInfosByUserIdsAsync, UserService, missing)
	local found = {}
	if ok then
		for _, info in infos do found[info.Id] = info.DisplayName end
	end
	now = os.clock()
	for _, id in missing do
		local old = names[id]
		if found[id] then
			names[id] = { name = found[id], expires = now + NAME_TTL }
		else
			names[id] = { name = old and old.name or UNKNOWN_NAME, expires = now + NAME_FAIL_TTL }
		end
	end
end

local function nameOf(id: number): string
	local hit = names[id]
	if hit then return hit.name end
	return if id <= 0 then ("시험 고물상 %d"):format(-id) else UNKNOWN_NAME
end
Leaderboards._nameOf = nameOf

-- cached boards -----------------------------------------------------------------------------------

local broadcastQueued = false
local function broadcast()
	if broadcastQueued or not ctx then return end
	broadcastQueued = true
	task.delay(0.5, function() -- one message even when a run touches six boards
		broadcastQueued = false
		ctx.Net.fireAll("BoardData", boards)
	end)
end

local function sameEntries(a, b): boolean
	if #a ~= #b then return false end
	for i, x in a do
		local y = b[i]
		if x.userId ~= y.userId or x.value ~= y.value or x.name ~= y.name then return false end
	end
	return true
end

-- rows: { [userId] = stored }. Lays recent own records on top, sorts, trims, names. May yield for names.
local function publish(def, rows, updated: number)
	def.version = (def.version or 0) + 1
	local version = def.version
	local now, clock = os.time(), os.clock()
	for userId, r in recent[def.key] do
		if clock - r.at > RECENT_TTL then
			recent[def.key][userId] = nil
		elseif r.stored > (rows[userId] or 0) then
			rows[userId] = r.stored
		end
	end
	local list = {}
	for userId, stored in rows do
		if inRange(def, stored, now) and decode(def, stored) > 0 then
			table.insert(list, { userId = userId, value = decode(def, stored) })
		end
	end
	table.sort(list, function(a, b)
		if a.value == b.value then return a.userId < b.userId end
		return a.value > b.value
	end)
	local ids, entries = {}, {}
	for i = 1, math.min(BOARDS.TOP, #list) do ids[i] = list[i].userId end
	resolveNames(ids)
	if def.version ~= version then return end -- a newer publish started while names were loading
	for i, id in ids do
		entries[i] = { rank = i, userId = id, name = nameOf(id), value = list[i].value }
	end
	local board = boards[def.key]
	local changed = not sameEntries(board.entries, entries) or board.updated == 0
	board.entries, board.updated = entries, updated
	if changed then broadcast() end
end

-- Reads one board from the store. A failed read keeps the old entries.
local function refreshBoard(def): boolean
	local ok, page = pcall(function()
		local store = Backend.ordered(def.store)
		local pages
		if def.weekly then
			local low = weekIndex(os.time()) * WEEK_BASE
			pages = store:GetSortedAsync(false, BOARDS.TOP, low, low + WEEK_BASE - 1)
		else
			pages = store:GetSortedAsync(false, BOARDS.TOP)
		end
		return pages:GetCurrentPage()
	end)
	if not ok then
		warn(("[Leaderboards] read %s: %s"):format(def.key, tostring(page)))
		return false
	end
	local rows = {}
	for _, entry in page do
		local userId = tonumber(string.match(entry.key, "^User_(%-?%d+)$"))
		if userId and type(entry.value) == "number" then rows[userId] = entry.value end
	end
	publish(def, rows, os.time())
	return true
end
Leaderboards._refreshBoard = function(key) return refreshBoard(defByKey[key]) end

-- Shows new records without waiting for the store.
local function showNow(def)
	local now, rows = os.time(), {}
	local board = boards[def.key]
	-- entries read last week must not be re-stamped as this week's
	if not def.weekly or weekIndex(board.updated) == weekIndex(now) then
		for _, e in board.entries do rows[e.userId] = encode(def, e.value, now) end
	end
	publish(def, rows, now)
end

-- writes ------------------------------------------------------------------------------------------

local WRITE_BUDGET = { Enum.DataStoreRequestType.OrderedRead, Enum.DataStoreRequestType.OrderedWrite }

local function writeOnce(item): boolean
	local ok, err = pcall(function()
		Backend.waitBudget(WRITE_BUDGET, if closing then 2 else 60)
		Backend.ordered(item.def.store):UpdateAsync(("User_%d"):format(item.userId), function(old)
			if type(old) == "number" and old >= item.stored then return nil end -- only if better
			return item.stored
		end)
	end)
	if not ok then warn(("[Leaderboards] write %s: %s"):format(item.def.key, tostring(err))) end
	return ok
end

local pump
local function work()
	while #queue > 0 do
		local item = table.remove(queue, 1)
		queued[item.id] = nil
		if not writeOnce(item) then
			item.tries += 1
			if item.tries < MAX_TRIES then
				task.wait(math.min(16, 2 ^ item.tries) * (0.5 + math.random() * 0.5) * (closing and 0.2 or 1))
				local newer = queued[item.id]
				if not newer then
					queued[item.id] = item
					table.insert(queue, item)
				elseif newer.stored < item.stored then
					newer.stored = item.stored
				end
			end
		end
	end
end

function pump()
	while busyWorkers < WORKERS and busyWorkers < #queue do
		busyWorkers += 1
		task.spawn(function()
			task.wait() -- keeps submit() free of store work
			work()
			busyWorkers -= 1
			if #queue > 0 then pump() end
		end)
	end
end

local function enqueue(def, userId: number, stored: number)
	local id = def.key .. "|" .. userId
	local item = queued[id]
	if item then
		item.stored = math.max(item.stored, stored)
		return
	end
	item = { id = id, def = def, userId = userId, stored = stored, tries = 0 }
	queued[id] = item
	table.insert(queue, item)
end

-- API ---------------------------------------------------------------------------------------------

-- Never yields. data = { time, kills, score, cleared }, all counted by the server.
function Leaderboards.submit(mode: string, userIds: { number }, data)
	if type(userIds) ~= "table" or type(data) ~= "table" then return end
	local values = { Time = data.time, Kills = data.kills, Score = data.score }
	local now, clock = os.time(), os.clock()
	rememberOnline()
	for _, def in defs do
		local value = values[def.metric]
		if def.mode == mode and type(value) == "number" and value == value and value >= 1 and value < 1e15 then
			local stored = encode(def, math.floor(value), now)
			local touched = false
			for _, userId in userIds do
				local r = recent[def.key][userId]
				if not r or r.stored < stored then
					recent[def.key][userId] = { stored = stored, at = clock }
					enqueue(def, userId, stored)
					touched = true
				end
			end
			if touched then task.spawn(showNow, def) end
		end
	end
	pump()
end

-- The current cache, same shape as the BoardData payload. Read only.
function Leaderboards.getBoards()
	return boards
end

-- Yields until queued writes are done or the time is up.
function Leaderboards.flush(timeout: number)
	local deadline = os.clock() + timeout
	pump()
	while (#queue > 0 or busyWorkers > 0) and os.clock() < deadline do task.wait(0.1) end
end

function Leaderboards.init(c)
	ctx = c
	ctx.Net.onServer("RequestBoards", function(player)
		ctx.Net.fire("BoardData", player, boards)
	end, { rate = 0.2, burst = 3 })
	game:BindToClose(function()
		closing = true
		Leaderboards.flush(20)
	end)
end

-- One board at a time. Sorted reads allow only 5 + 2 * players per minute per server, and the budget
-- call reads 0 for them, so the pace is ours: a few quick reads at boot, then one every 15 s.
function Leaderboards.start()
	local memory = Backend.getMode() == "memory"
	if not memory then task.wait(math.random() * 5) end -- servers that boot together drift apart
	local order = {} -- headline boards first
	for _, metric in { "Score", "Kills", "Time" } do
		for _, def in defs do if def.metric == metric then table.insert(order, def) end end
	end
	local i, reads = 0, 0
	while not closing do
		i = i % #order + 1
		reads += 1
		refreshBoard(order[i])
		task.wait(if memory then (reads < #order and 0.1 or 5) elseif reads < 4 then 1 else 15)
	end
end

return Leaderboards
