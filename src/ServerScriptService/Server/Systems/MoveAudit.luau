--!nonstrict
-- Loose movement audit (owner: MOVE). Never kicks: a run with impossible movement is flagged, which
-- keeps it off the boards. Three checks: sustained horizontal speed, distance beyond the cap added up
-- over the whole run (a hop every few seconds), and hanging in the air (enemies cannot reach up there),
-- which also puts the player back on the ground.
local Players = game:GetService("Players")

local INTERVAL = 0.5
local SLACK = 1.4              -- times ABS_CAP; MoveMath can never pass ABS_CAP, dash included
local GRACE = 2.5              -- seconds ignored after a teleport
local STRIKES = 6              -- about 3 s over the limit; one lag spike is one strike
local EXCESS_BUDGET = 900      -- studs beyond the limit in one run; a 2 s stall at full speed costs about 180
local AIR_CLEAR = 7            -- studs of nothing under the feet that count as hanging in the air
local AIR_TIME = 10            -- seconds in one go; a jump or a launch is 1 to 4
local ROOT_TO_FEET = 3

local MoveAudit = {}
local ctx
local recs = {}                -- [Player] = { x, z, at, strikes, excess, air, ignoreUntil }

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

-- nothing solid within AIR_CLEAR studs under the feet
local function hanging(char, root): boolean
	rayParams.FilterDescendantsInstances = { char }
	return workspace:Raycast(root.Position, Vector3.new(0, -(ROOT_TO_FEET + AIR_CLEAR), 0), rayParams) == nil
end

local function putDown(player, char, root)
	rayParams.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -2000, 0), rayParams)
	if hit then task.spawn(ctx.RunHost.teleport, player, CFrame.new(hit.Position + Vector3.new(0, 4, 0))) end
end

function MoveAudit.reset(player: Player)
	local r = recs[player]
	if not r then
		if player.Parent ~= Players then return end
		r = { strikes = 0 }
		recs[player] = r
	end
	r.at = nil
	r.ignoreUntil = os.clock() + GRACE
end

-- pure part: one sample. Returns true when the player should be flagged.
function MoveAudit.sample(r, x: number, z: number, now: number, limit: number): boolean
	local px, pz, at = r.x, r.z, r.at
	r.x, r.z, r.at = x, z, now
	if now < (r.ignoreUntil or 0) then
		r.at = nil
		return false
	end
	if not at or now <= at then return false end
	local dist, allowed = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2), limit * (now - at)
	if dist > allowed then
		r.strikes += 1
		r.excess = (r.excess or 0) + dist - allowed
	else
		r.strikes = math.max(0, r.strikes - 0.5)
	end
	if r.strikes >= STRIKES or (r.excess or 0) > EXCESS_BUDGET then
		r.strikes, r.excess = 0, 0
		return true
	end
	return false
end

function MoveAudit.init(c)
	ctx = c
end

function MoveAudit.start()
	Players.PlayerRemoving:Connect(function(player) recs[player] = nil end)
	local limit = ctx.Config.MOVE.ABS_CAP * SLACK
	while true do
		task.wait(INTERVAL)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local run = ctx.RunHost and ctx.RunHost.getRunOf(player)
			local char = player.Character
			local root = char and char:FindFirstChild("HumanoidRootPart")
			if run and run.state == "Active" and root then
				local r = recs[player]
				if not r then
					r = { strikes = 0 }
					recs[player] = r
				end
				if MoveAudit.sample(r, root.Position.X, root.Position.Z, now, limit) then
					ctx.RunHost.flag(player, "speed")
				end
				if now >= (r.ignoreUntil or 0) and hanging(char, root) then
					r.air = (r.air or 0) + INTERVAL
					if r.air >= AIR_TIME then
						r.air = 0
						ctx.RunHost.flag(player, "air")
						putDown(player, char, root)
					end
				else
					r.air = 0
				end
			elseif recs[player] then
				local r = recs[player]
				r.at, r.strikes, r.excess, r.air = nil, 0, 0, 0
			end
		end
	end
end

return MoveAudit
