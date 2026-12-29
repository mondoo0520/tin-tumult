--!nonstrict
-- AFK lounge ("난로 쉼터") as data (owner: lead). Numbers follow docs/research/05_monetization.md 7.5.
-- Resting stays clearly worse than playing: about 16% of a new player's active scrap per hour, and a
-- whole day's cap is worth less than one run. Run boosts (scrapMul, xpMul, tickets) never apply here;
-- only afkMul (amount per payout) and afkCapMul (daily cap). Pure functions only.
local Afk = {}

Afk.TICK = 120          -- seconds of resting per payout
Afk.CAP_TICKS = 45      -- payouts per UTC day before perks: 90 minutes

-- Per payout, before perks: scrap, account xp.
function Afk.rateFor(level: number): (number, number)
	local l = math.clamp(math.floor(tonumber(level) or 1), 1, 50)
	return math.floor(2 + 0.04 * (l - 1) + 0.5), 12
end

-- Per UTC day, before perks: scrap, account xp.
function Afk.capFor(level: number): (number, number)
	local s, x = Afk.rateFor(level)
	return s * Afk.CAP_TICKS, x * Afk.CAP_TICKS
end

return Afk
