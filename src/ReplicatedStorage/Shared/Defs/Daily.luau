--!nonstrict
-- Daily check-in ("출근 도장") as data (owner: lead). Numbers follow docs/research/05_monetization.md 7.4.
-- A day is a UTC day (dayNo = os.time() // 86400), so the card resets at 09:00 Korean time.
-- Rewards grow with the account level. No random rewards. Pure functions only.
local Curves = require(script.Parent.Parent.Curves)

local Daily = {}

Daily.CYCLE = 7
Daily.RESET_ON_MISS = false   -- a missed day keeps your place on the card; only the streak count restarts

local SCRAP = { 25, 30, 35, 40, 50, 60, 120 }                    -- at account level 1
local XP = { 0.05, 0.05, 0.06, 0.06, 0.075, 0.075, 0.13 }        -- share of the XP the next account level needs
local TICKETS = { [3] = { tk_lunch = 1 }, [5] = { tk_lunch = 1 }, [7] = { tk_lunch = 2, tk_capsule = 1 } }
-- A full card is 360 scrap at level 1 (about a tenth to a quarter of a casual week) and half a level of XP.

-- One-time gifts by total stamps (not streak). items are Defs.Shop cosmetic ids.
Daily.MILESTONES = {
	{ total = 28, items = { "t_perfect" }, text = "출근 도장 28번! 칭호 '개근상'을 받았어요" },
}

function Daily.levelMul(level: number): number
	return 1 + 0.04 * (math.clamp(level, 1, 50) - 1)
end

-- day: 1..CYCLE. Returns a fresh table: { scrap, xp, tickets = { [id] = n }?, big = bool }
function Daily.rewardFor(day: number, level: number)
	local d = math.clamp(math.floor(tonumber(day) or 1), 1, Daily.CYCLE)
	local l = math.max(1, math.floor(tonumber(level) or 1))
	local tickets
	if TICKETS[d] then
		tickets = {}
		for id, n in TICKETS[d] do tickets[id] = n end
	end
	return {
		scrap = math.floor(SCRAP[d] * Daily.levelMul(l) / 5 + 0.5) * 5,
		xp = math.floor(Curves.accountXpNeed(l) * XP[d] + 0.5),
		tickets = tickets,
		big = d == Daily.CYCLE,
	}
end

return Daily
