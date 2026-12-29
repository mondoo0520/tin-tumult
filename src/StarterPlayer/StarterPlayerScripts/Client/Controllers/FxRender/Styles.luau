--!nonstrict
-- THE VISUAL LANGUAGE. Everything the game draws in a run follows these rules; keep them when adding an effect.
--
-- HOSTILE (can hurt you): hot magenta to crimson, hue 325-355. Nothing friendly and no pickup may use that range.
--   Black heart: a near-black core or a black rim, so it reads on bright ground and against friendly glow.
--   Shot = black ball in a magenta flare. Ground warning = dark area with a glowing edge and a magenta fill that grows until it hits.
--   Blast = magenta ring and flare, black smoke inside, black splinters flying out. Wind-up = body turns magenta + a spike over the head.
--   Lane warning = the same, and the fill has an arrow tip that runs down the lane; pale chevrons point the same way.
--   Off-screen boss winding up = the same spike at the screen edge (controller BossEdge).
-- FRIENDLY (yours and your team's): hue 40-250 (gold, green, cyan, blue).
--   White heart: a white core plus a coloured halo and a light trail. Smooth, slim shapes, never spiked, never black.
--   Lasting ground areas have a white edge and never fill up.
-- PICKUPS: matte (no neon body), upright, turning on the spot, no trail until collected. See PickupRender.
-- ENEMIES AT REST: dull amber lamps, so bright magenta on a robot always means "about to attack". See EnemyRender.Models.
--   Elites: pale steel with a dark wine crest. Dark and matte on purpose; it only lights up magenta for a wind-up.
--
-- a = main colour, b = accent. shot = { width, length, arc?, spin?, can? (tumbling can instead of a bolt), rod? (steel rod inside the bolt), trail? (length in bolts) }
local C = Color3.fromRGB

local Styles = {}

Styles.HOT = C(255, 25, 105)       -- hostile glow
Styles.HOT_PALE = C(255, 120, 175) -- hostile flash when a marked area goes off (never white: white is ours)
Styles.RIMS = { Styles.HOT, C(255, 105, 170), C(200, 0, 75) } -- neighbouring warnings take turns, so crossing rims stay apart
Styles.DARK = C(38, 0, 20)         -- hostile black
Styles.WHITE = C(255, 255, 255)    -- friendly core

local S = {
	snap_nailer     = { a = C(255, 215, 90), b = C(255, 240, 190), shot = { 0.6, 3.2, trail = 4 } },
	rebar_skewer    = { a = C(120, 170, 255), b = C(215, 230, 255), shot = { 0.8, 8.5, rod = true } },
	clatter_bomb    = { a = C(255, 200, 60), b = C(225, 230, 240), shot = { 1.5, 2, arc = 0.28, spin = 14, can = true } },
	sludge_can      = { a = C(45, 190, 120), b = C(150, 255, 190), shot = { 1.4, 1.8, arc = 0.28, spin = 11, can = true } },
	whirl_wrench    = { a = C(140, 200, 255), b = C(235, 245, 255) },
	hot_torch       = { a = C(255, 175, 30), b = C(255, 235, 150) },
	zap_cable       = { a = C(110, 225, 255), b = C(255, 255, 255) },
	homing_hubcap   = { a = C(60, 235, 200), b = C(225, 230, 240) },
	redline_cutter  = { a = C(40, 190, 255), b = C(255, 255, 255) },
	cooker_mine     = { a = C(255, 205, 70), b = C(240, 240, 235) },
	rattlebuddy     = { a = C(70, 230, 160), b = C(225, 255, 240), shot = { 0.4, 2 } },
	popping_lid     = { a = C(150, 220, 255), b = C(240, 245, 255) },
	hum_transformer = { a = C(80, 125, 255), b = C(190, 210, 255) },
}
for _, s in S do s.friendly = true end

local HOSTILE = { a = Styles.HOT, b = Styles.DARK }
local OURS = { a = C(80, 225, 205), b = C(220, 255, 250), friendly = true }
-- a boiler shot down in time only hurts other robots: it must not look like a threat
Styles.STEAM = { a = C(225, 215, 180), b = C(255, 245, 215), friendly = true }
local DEFAULT_SHOT = { 0.45, 2.4 }

-- owned: the payload carries a player index, so an unknown style is still a player's effect
function Styles.get(s, owned: boolean?)
	return S[s] or (if owned then OURS else HOSTILE)
end
function Styles.shot(st) return st.shot or DEFAULT_SHOT end

Styles.PLAYER = {
	hurt = Styles.HOT, down = C(130, 130, 145), revive = C(90, 240, 190),
	levelup = C(255, 210, 70), shield = C(110, 200, 255), heal = C(100, 240, 120),
}

return Styles
