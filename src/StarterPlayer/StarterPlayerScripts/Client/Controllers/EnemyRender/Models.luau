--!nonstrict
-- Scrap robots built from plain parts. Front is +Z, origin is the body centre, coordinates are fractions
-- of def.size, so a size change in Defs.Enemies carries over. Piece order = importance: low detail keeps the first ones.
local V, C = Vector3.new, Color3.fromRGB
local M = Enum.Material
local rad = math.rad

local RUST, DARK, STEEL = C(135, 78, 48), C(48, 48, 54), C(165, 170, 178)
local ORANGE, TEAL, CREAM = C(255, 140, 40), C(60, 225, 205), C(235, 225, 200)
local PALE, WINE = C(172, 182, 200), C(104, 18, 54) -- elites: pale steel, dark wine crest
local YELLOW, SLATE = C(250, 205, 60), C(95, 110, 140)
-- FxRender.Styles holds the colour rules: magenta belongs to attacks, so a robot at rest only has dull amber lamps that do not glow
local CLAW = C(168, 142, 88)
local LAMP = C(205, 160, 85)
local HOT, BLACK = C(255, 25, 105), C(38, 0, 20)
-- bodies whose colour in Defs sits too close to the attack colour
local BODY = { flash_captain = PALE, lady_clamp = C(92, 100, 132), bubble_boiler = C(165, 128, 74) }

-- piece: { shape, size, pos, color, opts }
-- opts: rot(CFrame), mat, transp, tint(bool: takes the state colour), eye(bool), anim, arg, piv(Vector3: rotation centre)
-- anim: roll | leg | spinX | spinY | spinZ | orbit | pump | jaw | arm | blink
local function box(size, pos, color, o) return { "Block", size, pos, color, o or {} } end
local function ball(d, pos, color, o) return { "Ball", V(d, d, d), pos, color, o or {} } end
local function cyl(size, pos, color, o) return { "Cylinder", size, pos, color, o or {} } end -- axis = X
local function wedge(size, pos, color, o) return { "Wedge", size, pos, color, o or {} } end
local function dart(size, pos, color, o) return { "Dart", size, pos, color, o or {} } end -- stretched ball, long axis = Z
local UP = CFrame.Angles(0, 0, rad(90))   -- cylinder axis to Y
local FWD = CFrame.Angles(0, rad(90), 0)  -- cylinder axis to Z
local N = M.Neon

local B = {}

-- walking crate with one wide lamp
B.box = function(c)
	return { gait = "waddle", mid = 2, pieces = {
		box(V(1, .68, 1), V(0, .12, 0), c, { mat = M.CorrodedMetal, tint = true }),
		box(V(.7, .16, .08), V(0, .2, .5), LAMP, { mat = M.SmoothPlastic, eye = true }),
		box(V(.32, .3, .5), V(-.27, -.36, 0), DARK, { anim = "leg", arg = 1 }),
		box(V(.32, .3, .5), V(.27, -.36, 0), DARK, { anim = "leg", arg = -1 }),
	} }
end
-- a lone tyre with a lamp riding on the axle
B.wheel = function(c)
	return { gait = "roll", mid = 2, pieces = {
		cyl(V(.75, 1, 1), V(0, 0, 0), c, { mat = M.Rubber, tint = true, anim = "roll" }),
		box(V(.95, .2, .72), V(0, 0, 0), STEEL, { anim = "roll" }),
		box(V(.5, .22, .2), V(0, .56, .18), LAMP, { mat = M.SmoothPlastic, eye = true }),
	} }
end
-- tall, door slightly ajar
B.tall = function(c)
	return { gait = "heavy", mid = 3, pieces = {
		box(V(1, .92, .85), V(0, .04, -.05), c, { mat = M.Metal, tint = true }),
		box(V(.62, .06, .06), V(0, .3, .47), LAMP, { mat = M.SmoothPlastic, eye = true }),
		box(V(.94, .5, .1), V(0, -.13, .41), RUST, { mat = M.CorrodedMetal, anim = "jaw", arg = .45, piv = V(-.47, -.13, .4) }),
		box(V(.34, .14, .5), V(-.28, -.45, .05), DARK, { anim = "leg", arg = 1 }),
		box(V(.34, .14, .5), V(.28, -.45, .05), DARK, { anim = "leg", arg = -1 }),
	} }
end
-- squat pot with a wide tube
B.turret = function(c)
	return { gait = "waddle", mid = 2, pieces = {
		cyl(V(.55, 1, 1), V(0, -.05, 0), c, { rot = UP, mat = M.Metal, tint = true }),
		cyl(V(.85, .42, .42), V(0, .28, .35), DARK, { rot = CFrame.Angles(rad(-25), 0, 0) * FWD, anim = "arm", arg = .35, piv = V(0, .2, 0) }),
		ball(.3, V(0, .4, -.12), LAMP, { mat = M.SmoothPlastic, eye = true }),
		box(V(1.15, .2, .3), V(0, -.42, 0), RUST, { anim = "leg", arg = .6 }),
	} }
end
-- knot of screws
B.ball = function(c)
	return { gait = "hop", mid = 1, pieces = {
		ball(.8, V(0, 0, 0), c, { mat = M.Metal, tint = true, anim = "roll" }),
		cyl(V(1.5, .24, .24), V(0, 0, 0), ORANGE, { anim = "spinY", arg = 9 }),
	} }
end
-- boiler about to go
B.barrel = function(c)
	return { gait = "waddle", mid = 2, pieces = {
		cyl(V(.85, 1, 1), V(0, 0, 0), c, { rot = UP, mat = M.CorrodedMetal, tint = true }),
		ball(.42, V(0, .48, 0), LAMP, { mat = M.SmoothPlastic, eye = true }),
		cyl(V(.14, 1.12, 1.12), V(0, .02, 0), DARK, { rot = UP }),
		box(V(.8, .14, .5), V(0, -.46, 0), DARK, { anim = "leg", arg = .7 }),
	} }
end
-- hides behind a pot lid
B.shield = function(c)
	return { gait = "heavy", mid = 2, pieces = {
		box(V(.7, .8, .7), V(0, .05, -.15), c, { mat = M.Metal, tint = true }),
		cyl(V(.3, 1.1, 1.1), V(0, -.02, .55), STEEL, { rot = FWD, mat = M.DiamondPlate }),
		ball(.22, V(0, -.02, .78), ORANGE, {}),
		box(V(.5, .1, .1), V(0, .38, .25), LAMP, { mat = M.SmoothPlastic, eye = true }),
	} }
end
-- elite: pale steel officer, wine crest over a flashbulb head
B.captain = function(c)
	return { gait = "heavy", big = true, pieces = {
		box(V(.8, .42, .6), V(0, .05, 0), c, { mat = M.Metal, tint = true }),
		ball(.42, V(0, .42, 0), C(228, 226, 216), { mat = M.SmoothPlastic, eye = true, anim = "blink" }),
		dart(V(.12, .24, .72), V(0, .56, -.04), WINE, { eye = true, anim = "blink" }), -- crest: turns magenta with the wind-up
		cyl(V(.07, .62, .62), V(0, .3, 0), WINE, { rot = UP }),
		box(V(.24, .5, .26), V(-.56, .05, .05), c, { tint = true, anim = "arm", arg = 1, piv = V(-.56, .26, 0) }),
		box(V(.24, .5, .26), V(.56, .05, .05), c, { tint = true, anim = "arm", arg = 1, piv = V(.56, .26, 0) }),
		box(V(.28, .32, .34), V(-.22, -.34, 0), DARK, { anim = "leg", arg = 1 }),
		box(V(.28, .32, .34), V(.22, -.34, 0), DARK, { anim = "leg", arg = -1 }),
		box(V(.42, .1, .06), V(0, .14, .32), WINE, {}),
		box(V(.34, .1, .42), V(-.56, .32, 0), WINE, {}),
		box(V(.34, .1, .42), V(.56, .32, 0), WINE, {}),
	} }
end
-- boss 1: scrapyard grabber in a wide skirt, two claw arms
B.boss_clamp = function(c)
	local p = {
		cyl(V(.38, .85, .85), V(0, -.28, 0), C(62, 52, 74), { rot = UP, mat = M.DiamondPlate, tint = true }),
		box(V(.52, .34, .42), V(0, .06, 0), c, { mat = M.Metal, tint = true }),
		box(V(.44, .2, .38), V(0, .34, .03), CREAM, { mat = M.Metal }),
		box(V(.12, .07, .05), V(-.11, .35, .23), LAMP, { mat = M.SmoothPlastic, eye = true }),
		box(V(.12, .07, .05), V(.11, .35, .23), LAMP, { mat = M.SmoothPlastic, eye = true }),
		cyl(V(.06, .85, .85), V(0, .46, 0), DARK, { rot = UP }),
		cyl(V(.12, .36, .36), V(0, .53, 0), c, { rot = UP }),
	}
	for _, s in { -1, 1 } do
		local sh = V(.32 * s, .14, 0)
		table.insert(p, box(V(.16, .16, .66), V(.42 * s, .14, .28), RUST, { anim = "arm", arg = .7, piv = sh, mat = M.CorrodedMetal }))
		table.insert(p, ball(.26, V(.4 * s, .14, .02), DARK, {}))
		table.insert(p, box(V(.08, .3, .46), V(.55 * s, .14, .82), CLAW, { anim = "jaw", arg = .7 * s, piv = V(.5 * s, .14, .6) }))
		table.insert(p, box(V(.08, .3, .46), V(.29 * s, .14, .82), CLAW, { anim = "jaw", arg = -.7 * s, piv = V(.34 * s, .14, .6) }))
	end
	table.insert(p, cyl(V(.05, .96, .96), V(0, -.44, 0), ORANGE, { rot = UP }))
	table.insert(p, box(V(.3, .05, .05), V(0, .25, .23), DARK, {}))
	return { gait = "boss", big = true, pieces = p }
end
-- boss 2: washing drum with laundry whirling round it
B.boss_cyclone = function(c)
	local p = {
		box(V(.78, .62, .68), V(0, -.02, 0), C(225, 235, 240), { mat = M.Metal, tint = true }),
		cyl(V(.1, .56, .56), V(0, -.04, .36), DARK, { rot = FWD }),
		box(V(.4, .1, .04), V(0, -.04, .42), LAMP, { mat = M.SmoothPlastic, eye = true, anim = "spinZ", arg = 5 }),
		box(V(.1, .3, .04), V(0, -.04, .425), STEEL, { mat = M.Metal, anim = "spinZ", arg = 5 }),
		box(V(.82, .14, .7), V(0, .34, 0), c, { mat = M.Metal }),
		box(V(.16, .06, .04), V(-.2, .35, .36), LAMP, { mat = M.SmoothPlastic, eye = true }),
		box(V(.16, .06, .04), V(.2, .35, .36), LAMP, { mat = M.SmoothPlastic, eye = true }),
		cyl(V(.12, .5, .5), V(0, -.4, 0), DARK, { rot = UP }),
		cyl(V(.3, .12, .12), V(-.28, .5, -.18), RUST, { rot = UP }),
	}
	local cloth = { ORANGE, CREAM, c, SLATE, TEAL, YELLOW, C(150, 120, 200), CREAM }
	for i = 1, 8 do
		local a = i / 8 * math.pi * 2
		local r, y = i % 2 == 0 and .78 or .66, i % 2 == 0 and -.22 or .16
		table.insert(p, box(V(.3, .2, .03), V(math.sin(a) * r, y, math.cos(a) * r), cloth[i],
			{ rot = CFrame.Angles(0, a, rad(18)), mat = M.Fabric, anim = "orbit", arg = i % 2 == 0 and 2.6 or -2 }))
	end
	return { gait = "float", big = true, pieces = p }
end
-- boss 3: walking car press; the top plate pumps
B.boss_crusher = function(c)
	local p = {
		box(V(.95, .24, .85), V(0, -.24, 0), C(80, 80, 88), { mat = M.DiamondPlate, tint = true }),
		box(V(.86, .2, .78), V(0, .3, 0), c, { mat = M.Metal, tint = true, anim = "pump", arg = .11 }),
		box(V(.2, .1, .04), V(-.2, .31, .41), LAMP, { mat = M.SmoothPlastic, eye = true, anim = "pump", arg = .11 }),
		box(V(.2, .1, .04), V(.2, .31, .41), LAMP, { mat = M.SmoothPlastic, eye = true, anim = "pump", arg = .11 }),
		box(V(.13, .74, .3), V(-.5, .08, -.1), YELLOW, { mat = M.Metal }),
		box(V(.13, .74, .3), V(.5, .08, -.1), YELLOW, { mat = M.Metal }),
		box(V(1.14, .1, .34), V(0, .47, -.1), DARK, { mat = M.Metal }),
		box(V(.26, .16, 1), V(-.4, -.42, 0), DARK, { mat = M.Rubber }),
		box(V(.26, .16, 1), V(.4, -.42, 0), DARK, { mat = M.Rubber }),
		box(V(.6, .12, .4), V(0, -.06, 0), LAMP, { mat = M.SmoothPlastic, anim = "blink" }),
		cyl(V(.24, .1, .1), V(-.3, .6, -.2), RUST, { rot = UP }),
		cyl(V(.24, .1, .1), V(.3, .6, -.2), RUST, { rot = UP }),
	}
	for i = -2, 2 do -- teeth
		table.insert(p, wedge(V(.12, .12, .12), V(i * .17, .15, .33), CREAM, { rot = CFrame.Angles(math.pi, 0, 0), anim = "pump", arg = .11 }))
		table.insert(p, wedge(V(.12, .1, .12), V(i * .17, -.07, .36), CREAM, {}))
	end
	return { gait = "boss", big = true, pieces = p }
end

-- puppets
B.buddy = function(c)
	return { gait = "none", mid = 3, pieces = {
		cyl(V(.6, 1, 1), V(0, -.1, 0), c, { rot = UP, tint = true }),
		box(V(.5, .2, .1), V(0, 0, .48), C(255, 255, 255), { mat = N, eye = true }),
		box(V(1.1, .15, .3), V(0, -.36, .45), ORANGE, { anim = "spinY", arg = 14 }),
	} }
end
-- enemy shots: a star of magenta spikes round a black ball, faint tail behind it. Fixed colours, drawn larger than the def.
local function star(core, spike, width, tail)
	return { gait = "none", mid = 5, pieces = {
		ball(core, V(0, 0, 0), BLACK, {}),
		dart(V(width, width, spike), V(0, 0, 0), HOT, { mat = N, anim = "spinY", arg = 5 }),
		dart(V(width, width, spike), V(0, 0, 0), HOT, { mat = N, rot = FWD, anim = "spinY", arg = 5 }),
		dart(V(width, width, spike), V(0, 0, 0), HOT, { mat = N, rot = CFrame.Angles(rad(90), 0, 0) }),
		dart(V(core * .8, core * .8, tail), V(0, 0, -tail * .45), HOT, { mat = N, transp = .55 }),
	} }
end
B.glob = function(_c) return star(1.45, 3.1, .75, 3.6) end
B.can = function(c)
	return { gait = "none", mid = 2, pieces = {
		cyl(V(1, 1, 1), V(0, 0, 0), c, { rot = UP, mat = M.Metal, anim = "spinX", arg = 11 }),
		cyl(V(.4, 1.08, 1.08), V(0, 0, 0), ORANGE, { rot = UP, anim = "spinX", arg = 11 }),
	} }
end
B.orb = function(_c) return star(1.4, 2.9, .7, 3) end
B.disc = function(c)
	return { gait = "none", mid = 2, pieces = {
		cyl(V(.6, 1, 1), V(0, 0, 0), c, { rot = UP, mat = M.Metal }),
		box(V(.9, .9, .18), V(0, .05, 0), ORANGE, { anim = "spinY", arg = 16 }),
	} }
end

local Models = {}

-- Turns a def into arrays the renderer can walk without lookups.
-- elite = true: 1.5 times bigger, pale steel body, two wine-red bolts circling it, always full detail.
function Models.compile(def, elite: boolean?)
	local S = if elite then def.size * 1.5 else def.size
	local body = BODY[def.id] or def.color
	local src = (B[def.shape] or B.box)(if elite then body:Lerp(PALE, .65) else body)
	if elite then
		src.big = true
		table.insert(src.pieces, 3, box(V(.28, .16, .28), V(.95, .1, 0), WINE, { mat = M.Metal, anim = "orbit", arg = 3 }))
		table.insert(src.pieces, 4, box(V(.28, .16, .28), V(-.95, .1, 0), WINE, { mat = M.Metal, anim = "orbit", arg = 3 }))
	end
	local m = {
		def = def, n = #src.pieces, gait = src.gait, big = src.big == true, mid = src.mid or #src.pieces,
		off = {}, inner = {}, anim = {}, arg = {}, tint = {}, eye = {}, color = {}, spec = {},
		centerY = S.Y / 2 + (def.hover or 0), height = S.Y, puppet = def.puppet == true, strideAmp = S.Z * 0.22,
	}
	for i, p in src.pieces do
		local shape, sz, pos, color, o = p[1], p[2], p[3], p[4], p[5]
		local size
		if shape == "Ball" then
			local d = sz.X * math.min(S.X, S.Y, S.Z)
			size = V(d, d, d)
		elseif shape == "Cylinder" then
			-- sz = (length, diameter, diameter); length follows the axis it is turned to
			local ax = (o.rot or CFrame.identity).RightVector
			local len = math.abs(ax.X) * S.X + math.abs(ax.Y) * S.Y + math.abs(ax.Z) * S.Z
			local d = if math.abs(ax.Y) > .7 then S.X else math.min(S.Y, S.Z)
			size = V(sz.X * len, sz.Y * d, sz.Z * d)
		else
			size = sz * S
		end
		local piv = (o.piv or pos) * S
		m.off[i] = CFrame.new(piv)
		m.inner[i] = CFrame.new(pos * S - piv) * (o.rot or CFrame.identity)
		m.anim[i], m.arg[i] = o.anim or false, o.arg or 1
		m.tint[i], m.eye[i], m.color[i] = o.tint == true, o.eye == true, color
		m.spec[i] = { shape = shape, size = size, mat = o.mat or M.SmoothPlastic, transp = o.transp }
		if not o.anim then
			m.off[i] *= m.inner[i]
		end
	end
	return m
end

function Models.newPart(spec, color: Color3): BasePart
	local p
	if spec.shape == "Wedge" then
		p = Instance.new("WedgePart")
	elseif spec.shape == "Dart" then
		p = Instance.new("Part")
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	else
		p = Instance.new("Part")
		p.Shape = Enum.PartType[spec.shape]
	end
	p.Anchored = true
	p.CanCollide, p.CanTouch, p.CanQuery, p.CastShadow = false, false, false, false
	p.Massless = true
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Material, p.Size, p.Color = spec.mat, spec.size, color
	p.Transparency = spec.transp or 0
	return p
end

return Models
