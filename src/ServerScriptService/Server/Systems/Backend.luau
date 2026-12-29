--!nonstrict
-- Backend (owner: DATA): the only door to DataStoreService.
-- mode "live"   = real stores (always on a live server, or Studio with API access on)
-- mode "memory" = MockStore. Studio only. A live server never falls back: its errors reach the
--                 caller, which keeps the session playable and turns saving off.
-- Nothing here touches DataStoreService during require: GetDataStore itself throws in an unpublished place.
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Mock = require(script.Parent.MockStore)

local Backend = {}

local IS_STUDIO = RunService:IsStudio()
local PREFIX = if IS_STUDIO then "Dev_" else "" -- Studio never writes over live data

local mode: string? = if not IS_STUDIO then "live" elseif game.GameId == 0 then "memory" else nil
local detecting = false

-- Known mode without yielding; nil until the Studio probe has finished.
function Backend.peekMode(): string?
	return mode
end

-- Yields the first time in a published place opened in Studio (one read to see if API access is on).
function Backend.getMode(): string
	while detecting do task.wait() end
	if not mode then
		detecting = true
		local ok, err = pcall(function()
			return DataStoreService:GetDataStore(PREFIX .. "PlayerData"):GetAsync("__probe")
		end)
		mode = if ok then "live" else "memory"
		detecting = false
		if not ok then warn("[Backend] Studio session uses memory storage: " .. tostring(err)) end
	end
	return mode :: string
end

function Backend.isLive(): boolean
	return mode == "live"
end

-- Both may yield and may throw: call them inside the same pcall as the request itself.
function Backend.standard(name: string)
	if Backend.getMode() == "memory" then return Mock.get(name, false) end
	return DataStoreService:GetDataStore(PREFIX .. name)
end

function Backend.ordered(name: string)
	if Backend.getMode() == "memory" then return Mock.get(name, true) end
	return DataStoreService:GetOrderedDataStore(PREFIX .. name)
end

-- Waits until the per-server budget covers one request of every given type, or maxWait has passed.
-- Do not use it for OrderedList: that budget is documented to read 0 at all times.
function Backend.waitBudget(types: { Enum.DataStoreRequestType }, maxWait: number)
	if Backend.getMode() == "memory" then return end
	local deadline = os.clock() + maxWait
	while os.clock() < deadline do
		local ready = true
		for _, t in types do
			local ok, n = pcall(DataStoreService.GetRequestBudgetForRequestType, DataStoreService, t)
			if ok and n < 1 then ready = false; break end
		end
		if ready then return end
		task.wait(1)
	end
end

function Backend.start()
	if Backend.getMode() == "memory" then
		print("[Backend] memory storage: progress lasts until this test session stops")
	end
end

return Backend
