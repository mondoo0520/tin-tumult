--!nonstrict
-- Pure formulas both sides use (owner: lead). The server result is the one that counts.
local Curves = {}

-- XP needed to go from run level L to L + 1.
function Curves.runXpNeed(level: number): number
	local n = level - 1
	return math.floor(11 + 13 * math.min(n, 18) + 16 * math.max(0, n - 18))
end

-- XP needed to go from account level L to L + 1.
function Curves.accountXpNeed(level: number): number
	local n = level - 1
	return math.floor(100 + 60 * n + 8 * n * n)
end

-- result: { time, kills, cleared, bossesKilled, bolts }
function Curves.accountXpFor(result): number
	local xp = result.time / 6 + result.kills / 10 + (result.bossesKilled or 0) * 30 + (result.cleared and 150 or 0)
	return math.max(0, math.floor(xp))
end

function Curves.scrapFor(result): number
	return math.max(0, math.floor((result.bolts or 0) * 0.2 + result.time / 12 + (result.cleared and 50 or 0)))
end

function Curves.score(time: number, kills: number, level: number, cleared: boolean): number
	return math.floor(time * 10 + kills * 5 + level * 100 + (cleared and 5000 or 0))
end

function Curves.overtimeMul(overtimeSeconds: number, growth: number?): number
	return (growth or 1.35) ^ (math.max(0, overtimeSeconds) / 60)
end

return Curves
