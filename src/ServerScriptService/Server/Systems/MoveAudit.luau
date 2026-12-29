--!nonstrict
-- Loose speed audit (owner: MOVE). Never kicks or corrects: a run with sustained impossible
-- horizontal speed is only flagged, which keeps it off the boards.
local Players = game:GetService("Players")

local INTERVAL = 0.5
local SLACK = 1.4              -- times ABS_CAP; MoveMath can never pass ABS_CAP, dash included
local GRACE = 2.5              -- seconds ignored after a teleport
local STRIKES = 6              -- about 3 s over the limit; one lag spike is one strike

local MoveAudit = {}
local ctx
local recs = {}                -- [Player] = { x, z, at, strikes, ignoreUntil }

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
	local speed = math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) / (now - at)
	if speed > limit then
		r.strikes += 1
	else
		r.strikes = math.max(0, r.strikes - 0.5)
	end
	if r.strikes >= STRIKES then
		r.strikes = 0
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
			elseif recs[player] then
				recs[player].at = nil
				recs[player].strikes = 0
			end
		end
	end
end

return MoveAudit
