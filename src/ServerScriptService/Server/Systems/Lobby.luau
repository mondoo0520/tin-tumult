--!nonstrict
-- Lobby (owner: WORLD): departure pads, their signs and countdowns, kiosk prompts.
-- The pad decides the run roster; RunHost does everything after that.
local Players = game:GetService("Players")

local Lobby = {}

local SCAN_DT = 0.25
local RETRY_COOLDOWN = 4      -- seconds a pad waits after startRun failed
local KIOSK_COOLDOWN = 0.5

local REASON_TEXT = {
	ServerFull = "지금은 빈 고물장이 없습니다. 자리가 나면 다시 출발합니다.",
	NoPlayers = "출발할 사람이 없습니다. 발판에 다시 올라서 주세요.",
}
local DEFAULT_REASON = "출발하지 못했습니다. 잠시 뒤 다시 시도합니다."

local ctx, Config, Net
local pads = {}          -- array of pad states
local dismissed = {}     -- [player] = pad they asked to leave; ignored there until they step off
local kioskAt = {}       -- [player] = os.clock() of the last kiosk use

local function inRun(player): boolean
	local id = player:GetAttribute("RunId")
	if id ~= nil and id ~= 0 then return true end
	local host = ctx.RunHost
	return host ~= nil and type(host.isInRun) == "function" and host.isInRun(player)
end

local function rootOf(player): BasePart?
	local char = player.Character
	if not char or not char.Parent then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return nil end
	local root = char:FindFirstChild("HumanoidRootPart")
	return (root and root:IsA("BasePart")) and root or nil
end

local function insideZone(zone: BasePart, pos: Vector3): boolean
	local p, half = zone.CFrame:PointToObjectSpace(pos), zone.Size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

local function notify(players, text, kind)
	for _, p in players do
		if p.Parent == Players then Net.fire("Notice", p, text, kind) end
	end
end

local function setSign(pad, status: string)
	if pad.statusLabel then pad.statusLabel.Text = status end
	if pad.rosterLabel then
		local names = {}
		for i, p in pad.roster do names[i] = p.DisplayName end
		local text = ("%d/%d"):format(#pad.roster, pad.max)
		if #names > 0 then text ..= "  " .. table.concat(names, ", ") end
		pad.rosterLabel.Text = text
	end
end

local function launch(pad, now)
	local players = table.clone(pad.roster)
	-- one person on a co-op pad is a solo run, so co-op records stay co-op
	local mode = (pad.mode == "Coop" and #players > 1) and "Coop" or "Solo"
	local ok, run, reason = pcall(ctx.RunHost.startRun, players, mode)
	if ok and run then
		table.clear(pad.roster)
		pad.startAt = nil
		setSign(pad, "출발했습니다!")
		return true
	end
	if not ok then
		warn("[Lobby] startRun failed: " .. tostring(run))
		reason = nil
	end
	pad.startAt = nil
	pad.retryAt = now + RETRY_COOLDOWN
	notify(players, REASON_TEXT[reason] or DEFAULT_REASON, "warn")
	setSign(pad, "잠시 대기 중")
	return false
end

-- One scan of one pad. `inside` = eligible players standing in the zone right now.
local function tickPad(pad, inside, now)
	local roster = pad.roster
	local changed = false
	for i = #roster, 1, -1 do
		if not table.find(inside, roster[i]) then
			table.remove(roster, i)
			changed = true
		end
	end
	for _, p in inside do
		if #roster >= pad.max then break end
		if not table.find(roster, p) then
			table.insert(roster, p)
			changed = true
		end
	end

	if #roster == 0 then
		pad.startAt, pad.retryAt, pad.waitNotified = nil, nil, false
		setSign(pad, "발판에 올라서면 출발")
		return
	end

	-- wait here, with the roster kept, while every arena is in use
	if ctx.RunHost.freeSlots() <= 0 then
		pad.startAt = nil
		if changed or not pad.waitNotified then
			pad.waitNotified = true
			notify(roster, REASON_TEXT.ServerFull, "warn")
		end
		setSign(pad, "빈 고물장을 기다리는 중")
		return
	end
	pad.waitNotified = false

	if pad.retryAt then
		if now < pad.retryAt then
			setSign(pad, "잠시 대기 중")
			return
		end
		pad.retryAt = nil
	end

	if changed or not pad.startAt then
		pad.startAt = now + (pad.mode == "Solo" and Config.LOBBY.SOLO_COUNTDOWN or Config.LOBBY.COUNTDOWN)
	end
	local left = pad.startAt - now
	if left <= 0 then
		launch(pad, now)
	else
		setSign(pad, ("%d초 뒤 출발"):format(math.ceil(left)))
	end
end
Lobby._tickPad = tickPad -- for tests

local function scan()
	local insideOf = {}
	for i in pads do insideOf[i] = {} end
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		-- a profile that is still loading would start the run on default values
		local loaded = not ctx.PlayerData or ctx.PlayerData.get(player) ~= nil
		local pos = root and loaded and not inRun(player) and root.Position or nil
		local at
		if pos then
			for i, pad in pads do
				if insideZone(pad.zone, pos) then at = i; break end
			end
		end
		if dismissed[player] and dismissed[player] ~= pads[at] then dismissed[player] = nil end
		if at and not dismissed[player] then table.insert(insideOf[at], player) end
	end
	local now = os.clock()
	for i, pad in pads do tickPad(pad, insideOf[i], now) end
end

local function addPad(model: Instance)
	if not model:IsA("Model") then return end
	local zone = model:FindFirstChild("Zone")
	if not zone or not zone:IsA("BasePart") then
		warn("[Lobby] pad without a Zone part: " .. model.Name)
		return
	end
	local mode = model:GetAttribute("Mode") == "Coop" and "Coop" or "Solo"
	local max = tonumber(model:GetAttribute("MaxPlayers")) or Config.MAX_PARTY
	max = mode == "Solo" and 1 or math.clamp(math.floor(max), 1, Config.MAX_PARTY)
	local statusLabel = model:FindFirstChild("Status", true)
	local rosterLabel = model:FindFirstChild("Roster", true)
	table.insert(pads, {
		id = model:GetAttribute("PadId") or model.Name, zone = zone, mode = mode, max = max, roster = {},
		statusLabel = statusLabel, rosterLabel = rosterLabel,
	})
end

local function hookKiosk(kiosk: Instance?, menu: string)
	local prompt = kiosk and kiosk:FindFirstChildWhichIsA("ProximityPrompt", true)
	if not prompt then
		warn("[Lobby] kiosk prompt missing for " .. menu)
		return
	end
	prompt.Triggered:Connect(function(player)
		local now = os.clock()
		if now - (kioskAt[player] or 0) < KIOSK_COOLDOWN then return end
		kioskAt[player] = now
		local root, part = rootOf(player), prompt.Parent
		if not root or inRun(player) or not part:IsA("BasePart") then return end
		if (root.Position - part.Position).Magnitude > prompt.MaxActivationDistance + 12 then return end
		Net.fire("OpenMenu", player, menu)
	end)
end

-- "Leave": step the player off the pad they stand on, toward the plaza centre line.
local function onPadRequest(player, action)
	if action ~= "Leave" then return end
	local root = rootOf(player)
	if not root or inRun(player) then return end
	for _, pad in pads do
		if insideZone(pad.zone, root.Position) then
			dismissed[player] = pad
			local z = pad.zone
			local dir = z.Position.X > 0 and -1 or 1
			-- height from the zone, not the world: the pads stand on a raised deck
			local pos = Vector3.new(z.Position.X + dir * (z.Size.X / 2 + 6), z.Position.Y - z.Size.Y / 2 + 3.4, z.Position.Z)
			task.spawn(ctx.RunHost.teleport, player, CFrame.lookAt(pos, pos + Vector3.new(dir, 0, 0)))
			return
		end
	end
end

function Lobby.init(c)
	ctx, Config, Net = c, c.Config, c.Net
	Net.onServer("PadRequest", onPadRequest, { rate = 2, burst = 3 })
	Players.PlayerRemoving:Connect(function(player)
		dismissed[player] = nil
		kioskAt[player] = nil
	end)
end

function Lobby.start()
	local model = workspace:WaitForChild("Lobby", 10)
	if not model then
		warn("[Lobby] workspace.Lobby is missing")
		return
	end
	local padFolder = model:FindFirstChild("Pads")
	if padFolder then
		for _, m in padFolder:GetChildren() do addPad(m) end
	end
	local kiosks = model:FindFirstChild("Kiosks")
	hookKiosk(kiosks and kiosks:FindFirstChild("CharacterKiosk"), "Character")
	hookKiosk(kiosks and kiosks:FindFirstChild("WorkbenchKiosk"), "Workbench")
	hookKiosk(kiosks and kiosks:FindFirstChild("ShopKiosk"), "Shop")
	hookKiosk(kiosks and kiosks:FindFirstChild("DailyKiosk"), "Daily")

	while true do
		local ok, err = pcall(scan)
		if not ok then
			warn("[Lobby] scan failed: " .. tostring(err))
			task.wait(2)
		end
		task.wait(SCAN_DT)
	end
end

return Lobby
