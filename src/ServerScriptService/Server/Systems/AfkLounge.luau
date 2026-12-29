--!nonstrict
-- AFK lounge "난로 쉼터" (owner: ATTEND). Standing in the zone pays a little every Defs.Afk.TICK seconds,
-- up to a daily cap. It pays only while the player is really connected; Roblox's idle kick is left alone.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Defs = require(Shared.Defs.Afk)

local AfkLounge = {}

local SCAN_DT = 1
local GRACE = 10       -- seconds outside before the unfinished payout is dropped
local FIND_DT = 3      -- how often to look for the zone while it is missing

local ctx
local zone: BasePart? = nil
-- [Player] = { resting, partial = seconds toward the next payout, leftAt, carryScrap, carryXp, noticeDay }
local states = {}

local function newState()
	return { resting = false, partial = 0, leftAt = 0, carryScrap = 0, carryXp = 0, noticeDay = -1 }
end

local function today(): number
	local daily = ctx.Daily
	if daily and type(daily.today) == "function" then return daily.today() end
	return os.time() // 86400
end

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

local function insideZone(part: BasePart, pos: Vector3): boolean
	local p, half = part.CFrame:PointToObjectSpace(pos), part.Size / 2
	return math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z
end

local function sync(player)
	local shop = ctx.Shop
	if shop and type(shop.sync) == "function" then pcall(shop.sync, player) end
end

local function muls(player): (number, number)
	local shop = ctx.Shop
	if shop and type(shop.perksOf) == "function" then
		local ok, p = pcall(shop.perksOf, player)
		if ok and type(p) == "table" then
			return math.max(1, tonumber(p.afkMul) or 1), math.max(1, tonumber(p.afkCapMul) or 1)
		end
	end
	return 1, 1
end

-- Per payout (may be fractional with perks) and per day, for this player right now.
local function terms(player, level: number): (number, number, number, number)
	local mul, capMul = muls(player)
	local rs, rx = Defs.rateFor(level)
	local cs, cx = Defs.capFor(level)
	return rs * mul, rx * mul, math.floor(cs * capMul + 1e-6), math.floor(cx * capMul + 1e-6)
end

local function rollDay(afk): boolean
	local d = today()
	if afk.day == d then return false end
	afk.day, afk.scrap, afk.xp, afk.seconds = d, 0, 0, 0
	return true
end

-- Whole units to pay now, and the fraction kept for the next payout.
local function portion(rate: number, carry: number, left: number): (number, number)
	if left <= 0 then return 0, 0 end
	local want = rate + carry
	local whole = math.floor(want + 1e-6)
	if whole >= left then return left, 0 end
	return whole, math.max(0, want - whole)
end

-- One payout. Returns true when something was paid. Never yields.
local function payout(player, profile, st): boolean
	local afk = profile.afk
	local rs, rx, cs, cx = terms(player, profile.level)
	local scrap, xp
	scrap, st.carryScrap = portion(rs, st.carryScrap, cs - afk.scrap)
	xp, st.carryXp = portion(rx, st.carryXp, cx - afk.xp)
	if scrap <= 0 and xp <= 0 then return false end
	afk.scrap += scrap
	afk.xp += xp
	local result = ctx.Progression.grant(player, { scrap = scrap, xp = xp }, 30)
	if result and result.levelAfter > result.levelBefore then
		ctx.Net.fire("Notice", player, ("계정 레벨 %d 달성!"):format(result.levelAfter), "info")
	end
	if afk.scrap >= cs and afk.xp >= cx and st.noticeDay ~= afk.day then
		st.noticeDay = afk.day
		ctx.Net.fire("Notice", player, "오늘 쉼터 수당은 다 받았어요. 내일 다시!", "info")
	end
	return true
end

-- One scan of one player; dt = seconds since the last scan, now = os.clock().
local function stepPlayer(player, resting: boolean, dt: number, now: number)
	local st = states[player]
	if not st then
		st = newState()
		states[player] = st
		player:SetAttribute("Afk", false)
	end
	local entered, changed = false, false
	if st.resting ~= resting then
		st.resting = resting
		player:SetAttribute("Afk", resting)
		changed, entered = true, resting
		if not resting then st.leftAt = now end
	end
	-- unfinished seconds survive a short step outside, nothing more
	if (entered or not resting) and now - st.leftAt > GRACE then st.partial = 0 end

	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	if rollDay(profile.afk) and resting then changed = true end
	if resting and not entered then -- the second in which the player walked in is not counted
		st.partial += dt
		profile.afk.seconds += dt
		if st.partial >= Defs.TICK then
			st.partial -= Defs.TICK
			payout(player, profile, st)
			changed = true
		end
	end
	if changed then sync(player) end
end
AfkLounge._stepPlayer = stepPlayer -- for tests

local function findZone()
	local lobby = workspace:FindFirstChild("Lobby")
	local lounge = lobby and lobby:FindFirstChild("AfkLounge")
	local part = lounge and lounge:FindFirstChild("Zone")
	return part and part:IsA("BasePart") and part or nil
end

-- API ---------------------------------------------------------------------------------------------

-- The `afk` block of MetaSync. Never yields. Rates can be fractional with perks; fractions are carried over.
function AfkLounge.snapshot(player, profile)
	local st = states[player]
	local afk = profile.afk
	rollDay(afk)
	local rs, rx, cs, cx = terms(player, profile.level)
	return {
		inZone = st ~= nil and st.resting, scrap = afk.scrap, xp = afk.xp, capScrap = cs, capXp = cx,
		rateScrap = rs, rateXp = rx, tick = Defs.TICK, nextIn = math.max(0, Defs.TICK - (st and st.partial or 0)),
	}
end

-- Tests: n payouts now, as if the player had rested n * TICK seconds.
function AfkLounge._debugTick(player, n: number)
	local profile = ctx.PlayerData.get(player)
	if not profile then return end
	local st = states[player]
	if not st then
		st = newState()
		states[player] = st
	end
	rollDay(profile.afk)
	for _ = 1, math.clamp(math.floor(tonumber(n) or 1), 0, 1440) do
		profile.afk.seconds += Defs.TICK
		payout(player, profile, st)
	end
	sync(player)
end

function AfkLounge.init(c)
	ctx = c
	Players.PlayerRemoving:Connect(function(player) states[player] = nil end)
end

function AfkLounge.start()
	local last, findAt = os.clock(), 0
	while true do
		task.wait(SCAN_DT)
		local now = os.clock()
		local dt = math.min(now - last, 5)
		last = now
		if (not zone or not zone:IsDescendantOf(workspace)) and now >= findAt then
			findAt = now + FIND_DT
			zone = findZone() -- built by another part of the game; idle quietly until it exists
		end
		local z = zone
		for _, player in Players:GetPlayers() do
			local root = z and not inRun(player) and rootOf(player)
			local ok, err = pcall(stepPlayer, player, root and insideZone(z, root.Position) or false, dt, now)
			if not ok then warn("[AfkLounge] " .. tostring(err)) end
		end
	end
end

return AfkLounge
