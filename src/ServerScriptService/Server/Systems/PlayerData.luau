--!nonstrict
-- PlayerData (owner: DATA): one profile per player, key User_<UserId> in store PlayerData.
-- Opening a profile is an UpdateAsync that also takes a session lock (kept in key metadata), so two
-- servers cannot both write it. If opening fails the player still plays on defaults, but that session
-- never saves: defaults must not overwrite the real profile.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Signal = require(Shared.Util.Signal)
local CharDefs = require(Shared.Defs.Characters)
local Backend = require(script.Parent.Backend)

local STORE = "PlayerData"
local SCHEMA = 1
local AUTOSAVE = 120
local LOCK_EXPIRY = 420      -- longer than three autosaves; a crashed server frees its locks after this
local LOCK_ID = HttpService:GenerateGUID(false) -- JobId is empty in Studio
local CLOSE_DEADLINE = 25    -- BindToClose allows 30 s in total

local PlayerData = {}
PlayerData.Loaded = Signal.new()        -- (player, profile)
PlayerData.StatusChanged = Signal.new() -- (player) saving stopped working mid-session

local ctx
local byPlayer = {} -- [Player] = session
local byUser = {}   -- [userId] = session that owns the key on this server
local shuttingDown = false

local function deepCopy(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in v do t[k] = deepCopy(x) end
	return t
end

local function defaults()
	local first = CharDefs.list[1].id
	return {
		v = SCHEMA, level = 1, xp = 0, scrap = 0,
		charId = first, unlockedChars = { [first] = true }, workbench = {},
		bests = {
			Solo = { Time = 0, Kills = 0, Score = 0 },
			Coop = { Time = 0, Kills = 0, Score = 0 },
		},
		totals = { runs = 0, kills = 0, clears = 0 },
		-- shop, daily check-in, AFK lounge (contract 14.3). Old profiles get these through fill().
		shopScrap = 0, -- scrap bought with Robux: only the shop accepts it, never the workbench
		owned = {},
		equipped = { trail = "", aura = "", title = "", nameColor = "" },
		tickets = {},
		active = {},
		daily = { last = 0, streak = 0, day = 0, total = 0 },
		afk = { day = 0, scrap = 0, xp = 0, seconds = 0 },
		receipts = {},
		-- contract section 15
		perks = { owned = {}, equipped = { "", "", "", "" }, draws = 0 },
		settings = {},
		badges = {},
		-- difficulty tiers (contract section 16)
		tier = 1,        -- selected
		tierCleared = 0, -- highest one cleared
	}
end

-- [n] upgrades version n to n + 1 in place. Must not yield.
local MIGRATIONS = {}

local function fill(data, template)
	for k, want in template do
		local have = data[k]
		if type(have) ~= type(want) then
			data[k] = deepCopy(want)
		elseif type(want) == "table" then
			fill(have, want)
		elseif type(want) == "number" and (have ~= have or have < 0 or have == math.huge) then
			data[k] = want
		end
	end
end

-- Runs inside UpdateAsync: no yielding. Returns nil, reason when this server must not touch the data.
local function migrate(old)
	if old == nil then return defaults() end
	if type(old) ~= "table" then return nil, "unreadable" end
	local v = if type(old.v) == "number" then old.v else 1
	if v > SCHEMA then return nil, "newer_schema" end
	while v < SCHEMA do
		if MIGRATIONS[v] then MIGRATIONS[v](old) end
		v += 1
	end
	old.v = SCHEMA
	fill(old, defaults())
	old.level = math.max(1, math.floor(old.level))
	return old
end
PlayerData._migrate = migrate
PlayerData._defaults = defaults

local function keyOf(userId: number): string
	return ("User_%d"):format(userId)
end

local function openOnce(userId: number)
	local status = "error"
	local ok, value = pcall(function()
		return (Backend.standard(STORE):UpdateAsync(keyOf(userId), function(old, info)
			local meta = info and info:GetMetadata() or {}
			local age = os.time() - (tonumber(meta.LockAt) or 0)
			if meta.LockId and meta.LockId ~= LOCK_ID and age < LOCK_EXPIRY then
				status = "locked"
				return nil
			end
			local data, reason = migrate(old)
			if not data then
				status = reason
				return nil
			end
			meta.LockId = LOCK_ID
			meta.LockAt = tostring(os.time())
			status = "ok"
			return data, { userId }, meta
		end))
	end)
	if not ok then
		warn(("[PlayerData] load %d: %s"):format(userId, tostring(value)))
		return nil, "error"
	end
	if status == "ok" then return value, "ok" end
	return nil, status
end

local function saveOnce(userId: number, snapshot, release: boolean): string
	local status = "error"
	local ok, err = pcall(function()
		Backend.standard(STORE):UpdateAsync(keyOf(userId), function(_, info)
			local meta = info and info:GetMetadata() or {}
			if meta.LockId ~= LOCK_ID then
				status = "lock_lost"
				return nil
			end
			if release then
				meta.LockId, meta.LockAt = nil, nil
			else
				meta.LockAt = tostring(os.time())
			end
			status = "ok"
			return snapshot, { userId }, meta
		end)
	end)
	if not ok then
		warn(("[PlayerData] save %d: %s"):format(userId, tostring(err)))
		return "error"
	end
	return status
end

local function backoff(attempt: number)
	task.wait(math.min(8, 2 ^ (attempt - 1)) * (0.5 + math.random() * 0.5))
end

-- Saves are strictly one at a time per session, so a late retry can never overwrite a newer snapshot.
local function save(s, release: boolean): string
	while s.busy do task.wait() end
	if not s.canSave then return "skipped" end
	s.busy = true
	local snapshot = deepCopy(s.data)
	local attempts = if release then 4 else 2
	local status = "error"
	for i = 1, attempts do
		status = saveOnce(s.userId, snapshot, release)
		-- a release whose reply was lost has already dropped our lock: that is success, not theft
		if status == "lock_lost" and release and i > 1 then status = "ok" end
		if status ~= "error" then break end
		if i < attempts then backoff(i) end
	end
	if status == "lock_lost" or (release and status == "ok") then s.canSave = false end
	s.busy = false
	if status == "lock_lost" then
		warn(("[PlayerData] %d: another server owns this profile; saving is off"):format(s.userId))
		if not s.closing then PlayerData.StatusChanged:Fire(s.player) end
	end
	return status
end

local function close(s)
	if s.closing then return end
	s.closing = true
	task.wait() -- let RunHost's own PlayerRemoving handler pay out the run first
	save(s, true)
	if byUser[s.userId] == s then byUser[s.userId] = nil end
	if byPlayer[s.player] == s then byPlayer[s.player] = nil end
end

local function open(player)
	if byPlayer[player] or shuttingDown then return end
	local userId = player.UserId
	local s = {
		player = player, userId = userId, data = nil, status = "loading", loading = true,
		canSave = false, busy = false, closing = false, left = false, saveQueued = false,
	}
	byPlayer[player] = s
	-- quick rejoin: wait for the previous session's last save
	while byUser[userId] do
		task.wait(0.1)
		if s.left then byPlayer[player] = nil; return end
	end
	byUser[userId] = s

	local data, status
	for i = 1, 6 do
		data, status = openOnce(userId)
		if status ~= "error" and status ~= "locked" then break end
		if s.left or i == 6 then break end
		backoff(i)
		if s.left then break end
	end
	s.data = data or defaults()
	s.canSave = data ~= nil
	s.status = status
	s.loading = false
	if s.left then close(s); return end
	if not s.canSave then
		warn(("[PlayerData] %d plays without saving (%s)"):format(userId, tostring(status)))
	end
	PlayerData.Loaded:Fire(player, s.data)

	task.spawn(function()
		task.wait(AUTOSAVE * (0.5 + math.random() * 0.5)) -- spread players out
		while not s.closing and s.canSave do
			save(s, false)
			task.wait(AUTOSAVE)
		end
	end)
end
PlayerData._open = open

local function leave(player)
	local s = byPlayer[player]
	if not s then return end
	s.left = true
	if not s.loading then close(s) end -- otherwise open() closes it when the request returns
end
PlayerData._leave = leave

-- API -----------------------------------------------------------------------------------------

-- Never yields. nil until the profile is ready.
function PlayerData.get(player)
	local s = byPlayer[player]
	return if s and not s.loading then s.data else nil
end

function PlayerData.waitFor(player, timeout: number?)
	local deadline = os.clock() + (timeout or 10)
	local profile = PlayerData.get(player)
	while not profile and os.clock() < deadline and player.Parent do
		task.wait(0.1)
		profile = PlayerData.get(player)
	end
	return profile
end

-- True only when progress really outlives this server (false on MockStore and after a failed load).
function PlayerData.canSave(player): boolean
	local s = byPlayer[player]
	return s ~= nil and s.canSave and Backend.isLive()
end

-- True while this session's writes go through (the Studio mock store counts). False while loading,
-- after a failed load and after the lock was lost: nothing given now would outlive the session.
function PlayerData.writable(player): boolean
	local s = byPlayer[player]
	return s ~= nil and not s.loading and s.canSave == true
end

-- "loading" | "ok" | "error" | "locked" | "newer_schema" | "unreadable"
function PlayerData.status(player): string
	local s = byPlayer[player]
	return if s then s.status else "loading"
end

-- Yields. Writes now and tells whether the write went through (used before confirming a receipt).
function PlayerData.saveNow(player): boolean
	local s = byPlayer[player]
	if not s or s.loading or s.closing then return false end
	return save(s, false) == "ok"
end

-- Never yields. Several calls inside the delay become one write.
function PlayerData.saveSoon(player, delay: number?)
	local s = byPlayer[player]
	if not s or s.loading or s.saveQueued or not s.canSave then return end
	s.saveQueued = true
	task.delay(delay or 3, function()
		s.saveQueued = false
		if not s.closing then save(s, false) end
	end)
end

local function closeAll()
	shuttingDown = true
	-- pay out runs that are still going, so a shutdown does not eat their progress
	local host = ctx and ctx.RunHost
	if host and host.getRunOf and host.removeMember then
		for player in table.clone(byPlayer) do
			pcall(function()
				local run = host.getRunOf(player)
				if run and not run.ended then host.removeMember(run, player, "Shutdown") end
			end)
		end
	end
	for player in table.clone(byPlayer) do task.spawn(leave, player) end
	local deadline = os.clock() + CLOSE_DEADLINE
	while next(byPlayer) ~= nil and os.clock() < deadline do task.wait(0.1) end
end
PlayerData._closeAll = closeAll

function PlayerData.init(c)
	ctx = c
	Players.PlayerAdded:Connect(open)
	Players.PlayerRemoving:Connect(leave)
	game:BindToClose(closeAll)
end

function PlayerData.start()
	for _, player in Players:GetPlayers() do task.spawn(open, player) end
end

return PlayerData
