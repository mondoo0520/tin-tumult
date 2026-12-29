--!nonstrict
-- One list of remotes, one wrapper (owner: lead). The server creates them; clients wait.
-- "R" = RemoteEvent (reliable, ordered), "U" = UnreliableRemoteEvent (payload over 1000 bytes is dropped).
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Net = {}

local DEFS = {
	-- run, server -> client
	RunInit = "R", RunSnap = "U", RunEv = "R", RunHit = "U", RunFx = "R", RunEnd = "R", LevelUpOffer = "R",
	-- run, client -> server
	LevelUpPick = "R", RunRequest = "R",
	-- lobby and meta, server -> client
	ProfileSync = "R", BoardData = "R", OpenMenu = "R", Notice = "R",
	-- lobby and meta, client -> server
	SelectCharacter = "R", BuyUpgrade = "R", RequestProfile = "R", RequestBoards = "R", PadRequest = "R",
	-- shop, daily check-in, AFK lounge (contract section 14)
	MetaSync = "R",                                              -- server -> client
	ShopBuy = "R", ShopEquip = "R", ShopUse = "R", DailyClaim = "R", RequestMeta = "R", -- client -> server
	-- perks, settings, social (contract section 15)
	PerkSync = "R", PerkResult = "R", SettingsSync = "R", SocialSync = "R", Announce = "R", -- server -> client
	PerkEquip = "R", PerkDraw = "R", PerkPick = "R", RequestPerks = "R", SettingsSave = "R", -- client -> server
	TierSet = "R",                                               -- client -> server (contract section 16)
}
Net.DEFS = DEFS

local IS_SERVER = RunService:IsServer()
local folder
if IS_SERVER then
	folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
	end
	for name, kind in DEFS do
		if not folder:FindFirstChild(name) then
			local r = Instance.new(kind == "U" and "UnreliableRemoteEvent" or "RemoteEvent")
			r.Name = name
			r.Parent = folder
		end
	end
	folder.Parent = ReplicatedStorage
else
	folder = ReplicatedStorage:WaitForChild("Remotes")
end

local function get(name: string)
	local r = folder:FindFirstChild(name)
	if not r and not IS_SERVER then r = folder:WaitForChild(name, 10) end
	if not r then error("Net: unknown remote " .. tostring(name), 3) end
	return r
end
Net.get = get

-- server -> client
function Net.fire(name: string, player: Player, ...)
	get(name):FireClient(player, ...)
end

function Net.fireList(name: string, players: { Player }, ...)
	local r = get(name)
	for _, p in players do
		if p.Parent then r:FireClient(p, ...) end
	end
end

function Net.fireAll(name: string, ...)
	get(name):FireAllClients(...)
end

-- client -> server, with a per-player token bucket. opts: { rate: number per second, burst: number }
-- Handlers must still validate every argument: type, range, ownership.
local buckets = {}
function Net.onServer(name: string, handler, opts)
	local rate = (opts and opts.rate) or 10
	local burst = (opts and opts.burst) or rate
	return get(name).OnServerEvent:Connect(function(player, ...)
		local pb = buckets[player]
		if not pb then pb = {}; buckets[player] = pb end
		local b = pb[name]
		local now = os.clock()
		if not b then b = { tokens = burst, last = now }; pb[name] = b end
		b.tokens = math.min(burst, b.tokens + (now - b.last) * rate)
		b.last = now
		if b.tokens < 1 then return end
		b.tokens -= 1
		handler(player, ...)
	end)
end
if IS_SERVER then
	Players.PlayerRemoving:Connect(function(p) buckets[p] = nil end)
end

-- client side
function Net.send(name: string, ...)
	get(name):FireServer(...)
end

function Net.on(name: string, handler)
	return get(name).OnClientEvent:Connect(handler)
end

return Net
