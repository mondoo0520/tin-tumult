--!nonstrict
-- Icons (owner: ICONS): pictograms drawn from plain GuiObjects, no image assets.
-- Icons.make(id, size?, parent?, opts?) -> Frame   square, never errors; unknown id = generic nut; opts.tint = Color3
-- Icons.has(id) -> boolean
--
-- Every icon is composed on a 100 x 100 canvas. All positions, sizes, corner radii and stroke widths are stored as
-- scale values, so the returned frame can be resized freely.
local Icons = {}

local rgb = Color3.fromRGB
-- Same values as UiKit's palette, plus a few metal and material tones.
local INK = rgb(18, 21, 25)
local ORANGE, TEAL, RED, GREEN = rgb(255, 146, 43), rgb(46, 200, 186), rgb(226, 66, 56), rgb(112, 205, 98)
local GOLD, VIOLET, RUST, CREAM = rgb(255, 209, 72), rgb(178, 130, 250), rgb(178, 92, 52), rgb(244, 240, 230)
local STEEL, IRON, SLATE = rgb(206, 214, 220), rgb(142, 155, 168), rgb(92, 104, 118)
local WOOD, GLASS, SLUDGE = rgb(190, 122, 68), rgb(150, 232, 240), rgb(158, 190, 62)

local LINE = 4.5 -- outline width in canvas units
local SHADE = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)), ColorSequenceKeypoint.new(0.56, Color3.new(1, 1, 1)),
	ColorSequenceKeypoint.new(0.57, Color3.new(0.78, 0.78, 0.8)), ColorSequenceKeypoint.new(1, Color3.new(0.78, 0.78, 0.8)),
})

-- Helpers ---------------------------------------------------------------------------------------------------------

-- Hard-edged transparency mask: `a` before position `t`, `b` after it.
local function mask(t: number, a: number, b: number)
	t = math.clamp(t, 0.002, 0.99)
	return NumberSequence.new({
		NumberSequenceKeypoint.new(0, a), NumberSequenceKeypoint.new(t, a),
		NumberSequenceKeypoint.new(t + 0.004, b), NumberSequenceKeypoint.new(1, b),
	})
end

local function frame(p, cx, cy, w, h, rot)
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(cx / 100, cy / 100)
	f.Size = UDim2.fromScale(w / 100, h / 100)
	f.Rotation = rot or 0
	f.BorderSizePixel = 0
	f.Parent = p
	return f
end

local function stroke(f, width, minSide, color, pos)
	local s = Instance.new("UIStroke")
	s.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	s.BorderStrokePosition = pos or Enum.BorderStrokePosition.Outer
	s.LineJoinMode = Enum.LineJoinMode.Round
	s.Thickness = width / minSide
	s.Color = color
	s.Parent = f
	return s
end

-- Tilted layer: draw into the result to rotate a whole group.
local function tilt(p, deg)
	local f = frame(p, 50, 50, 100, 100, deg)
	f.BackgroundTransparency = 1
	return f
end

-- Rounded rectangle. o.rot, o.r (0..0.5), o.c = {tl, tr, bl, br} radii, o.flat = no outline,
-- o.s = shade direction in degrees (default 90, false = none).
local function box(p, cx, cy, w, h, color, o)
	o = o or {}
	local f = frame(p, cx, cy, w, h, o.rot)
	f.BackgroundColor3 = color
	local r = o.r or 0.12
	if o.c or r > 0 then
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(r, 0)
		if o.c then
			c.TopLeftRadius, c.TopRightRadius = UDim.new(o.c[1], 0), UDim.new(o.c[2], 0)
			c.BottomLeftRadius, c.BottomRightRadius = UDim.new(o.c[3], 0), UDim.new(o.c[4], 0)
		end
		c.Parent = f
	end
	if not o.flat then stroke(f, LINE, math.min(w, h), INK) end
	if o.s ~= false and (o.s or not o.flat) then
		local g = Instance.new("UIGradient")
		g.Color = SHADE
		g.Rotation = o.s or 90
		g.Parent = f
	end
	return f
end

local function dot(p, cx, cy, d, color, o)
	o = o or {}
	o.r = 0.5
	return box(p, cx, cy, d, d, color, o)
end

local function flat(p, cx, cy, w, h, color, rot, r)
	return box(p, cx, cy, w, h, color, { flat = true, rot = rot, r = r })
end

-- Bar from point to point.
local function bar(p, x1, y1, x2, y2, w, color, o)
	o = o or {}
	o.rot = math.deg(math.atan2(y2 - y1, x2 - x1))
	o.r = o.r or 0.3
	return box(p, (x1 + x2) / 2, (y1 + y2) / 2, math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2), w, color, o)
end

-- Drop with its point up (rot turns it).
local function drop(p, cx, cy, d, color, rot, isFlat)
	return box(p, cx, cy, d, d, color, { rot = 45 + (rot or 0), c = { 0.04, 0.5, 0.5, 0.5 }, flat = isFlat, s = false })
end

-- Right triangle filling half of a frame; side = 1 keeps the bottom-right half, -1 the bottom-left half.
local function wedge(p, cx, cy, w, h, color, rot, side)
	local f = frame(p, cx, cy, w, h, rot)
	f.BackgroundColor3 = color
	local g = Instance.new("UIGradient")
	local a = math.deg(math.atan2(w, h))
	g.Rotation = if side == 1 then a else 180 - a
	g.Transparency = mask(0.5, 1, 0)
	g.Parent = f
end

-- Any triangle, as two wedges split at the altitude on the longest side. color2 shades the second half.
local function triFill(p, ax, ay, bx, by, cx, cy, color, color2)
	local ab, bc, ca = (bx - ax) ^ 2 + (by - ay) ^ 2, (cx - bx) ^ 2 + (cy - by) ^ 2, (ax - cx) ^ 2 + (ay - cy) ^ 2
	if bc >= ab and bc >= ca then
		ax, ay, bx, by, cx, cy = bx, by, cx, cy, ax, ay
	elseif ca >= ab then
		ax, ay, bx, by, cx, cy = cx, cy, ax, ay, bx, by
	end
	if (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) > 0 then ax, ay, bx, by = bx, by, ax, ay end
	local len = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	local ux, uy = (bx - ax) / len, (by - ay) / len -- along the base
	local vx, vy = uy, -ux -- towards the apex
	local along = (cx - ax) * ux + (cy - ay) * uy
	local h = (cx - ax) * vx + (cy - ay) * vy
	local rot = math.deg(math.atan2(uy, ux))
	local function half(from, to, side, col)
		local m = (from + to) / 2
		wedge(p, ax + ux * m + vx * h / 2, ay + uy * m + vy * h / 2, to - from, h, col, rot, side)
	end
	half(0, along + 0.4, 1, color)
	half(along - 0.4, len, -1, color2 or color)
end

-- Outlined triangle: an ink copy grown about the incentre, then the fill.
local function tri(p, ax, ay, bx, by, cx, cy, color, color2, line)
	local a = math.sqrt((cx - bx) ^ 2 + (cy - by) ^ 2)
	local b = math.sqrt((ax - cx) ^ 2 + (ay - cy) ^ 2)
	local c = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
	local sum = a + b + c
	local ix, iy = (a * ax + b * bx + c * cx) / sum, (a * ay + b * by + c * cy) / sum
	local r = math.abs((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)) / sum
	local k = (r + (line or LINE)) / r
	triFill(p, ix + (ax - ix) * k, iy + (ay - iy) * k, ix + (bx - ix) * k, iy + (by - iy) * k,
		ix + (cx - ix) * k, iy + (cy - iy) * k, INK)
	triFill(p, ax, ay, bx, by, cx, cy, color, color2)
end

-- Band along a rounded outline (circle, or arch when h > w). Only the top `keep` share is drawn; rot turns it.
local function arcPart(p, cx, cy, w, h, th, color, keep, rot)
	local f = frame(p, cx, cy, w, h, rot)
	f.BackgroundTransparency = 1
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = f
	local s = stroke(f, th, math.min(w, h), color, Enum.BorderStrokePosition.Center)
	if keep < 1 then
		local g = Instance.new("UIGradient")
		g.Rotation = 90
		g.Transparency = mask(keep, 0, 1)
		g.Parent = s
	end
end

local function arc(p, cx, cy, w, h, th, color, keep, rot, isFlat)
	keep = keep or 1
	if not isFlat then
		arcPart(p, cx, cy, w, h, th + LINE * 2, INK, if keep < 1 then keep + LINE / (h + th) else 1, rot)
	end
	arcPart(p, cx, cy, w, h, th, color, keep, rot)
end

-- Hexagon with flat top and bottom, h = height across the flats.
local function hexFill(p, cx, cy, h, color)
	for i = 0, 2 do flat(p, cx, cy, h * 0.577, h, color, i * 60, 0) end
end
local function hex(p, cx, cy, h, color)
	hexFill(p, cx, cy, h + LINE * 2, INK)
	hexFill(p, cx, cy, h, color)
end

-- Gear with 2 * n teeth.
local function gear(p, cx, cy, d, color, n, tooth)
	dot(p, cx, cy, d * 0.76, color, { s = false })
	for i = 0, n - 1 do
		box(p, cx, cy, tooth or d * 0.2, d, color, { rot = i * 180 / n, r = 0.15, s = false })
	end
	dot(p, cx, cy, d * 0.77, color, { flat = true, s = 90 })
	dot(p, cx, cy, d * 0.3, INK, { flat = true })
end

local function zigzag(p, cx, cy, k, color)
	local function X(v) return cx + v * k end
	local function Y(v) return cy + v * k end
	local line = LINE * 0.8
	-- Each half of the lightning bolt is a single right triangle.
	local function half(x, y, w, h, side, col)
		local f = frame(p, x, y, w, h, side)
		f.BackgroundColor3 = col
		local g = Instance.new("UIGradient")
		g.Rotation = math.deg(math.atan2(w, h))
		g.Transparency = mask(0.5, 1, 0)
		g.Parent = f
	end
	half(X(-6) - 1, Y(-20) - 2, 26 * k + line * 3, 44 * k + line * 3.4, 0, INK)
	half(X(6) + 1, Y(20) + 2, 26 * k + line * 3, 44 * k + line * 3.4, 180, INK)
	half(X(-6), Y(-20), 26 * k, 44 * k, 0, color)
	half(X(6), Y(20), 26 * k, 44 * k, 180, color)
end

-- Drawings --------------------------------------------------------------------------------------------------------
-- Each gets (canvas, T) where T(default) returns the tint when one was given.
local draw = {}

-- Weapons
function draw.snap_nailer(p, T)
	local g = tilt(p, -10)
	box(g, 58, 60, 13, 40, IRON, { rot = 14, s = 0 })
	box(g, 28, 66, 20, 44, SLATE, { rot = 12, r = 0.3, s = 0 })
	bar(g, 82, 36, 97, 36, 5, STEEL, { r = 0 })
	box(g, 74, 36, 18, 16, STEEL)
	box(g, 38, 34, 62, 30, T(ORANGE), { r = 0.3 })
	flat(g, 28, 30, 26, 6, INK, 0, 0.5)
	dot(g, 54, 34, 8, CREAM, { flat = true })
end

function draw.whirl_wrench(p, T)
	arc(p, 50, 50, 84, 84, 6, TEAL, 0.3, 80)
	arc(p, 50, 50, 84, 84, 6, TEAL, 0.3, 260)
	local g = tilt(p, 40)
	arc(g, 50, 25, 33, 33, 10, T(STEEL), 0.6, 180)
	arc(g, 50, 82, 16, 16, 8, T(STEEL))
	box(g, 50, 57, 13, 25, T(STEEL), { r = 0.1, s = 0 })
	flat(g, 50, 57, 4, 15, SLATE, 0, 0.5)
end

function draw.hot_torch(p, T)
	local g = tilt(p, 32)
	drop(g, 50, 26, 34, T(ORANGE))
	drop(g, 50, 31, 19, GOLD, 0, true)
	box(g, 50, 50, 12, 14, IRON, { s = 0 })
	box(g, 50, 59, 24, 8, SLATE, { s = 0 })
	box(g, 50, 80, 34, 34, RED, { s = 0, c = { 0.4, 0.4, 0.15, 0.15 } })
	flat(g, 50, 82, 34, 8, CREAM, 0, 0)
end

function draw.zap_cable(p, T)
	arc(p, 50, 56, 62, 62, 8, SLATE, 0.5, 180)
	for i, x in { 18, 82 } do
		box(p, x, 18, 12, 18, STEEL, { s = 0, r = 0.2 })
		box(p, x, 42, 21, 32, if i == 1 then RED else IRON, { s = 0, r = 0.25 })
	end
	zigzag(p, 50, 44, 0.86, T(GOLD))
end

function draw.sludge_can(p, T)
	box(p, 52, 86, 80, 14, T(SLUDGE), { r = 0.5 })
	local g = tilt(p, 24)
	box(g, 46, 42, 44, 56, ORANGE, { r = 0.1, s = 0 })
	box(g, 46, 16, 50, 9, STEEL, { r = 0.3, s = 0 })
	box(g, 46, 42, 50, 7, RUST, { r = 0.3, s = false })
	box(p, 62, 66, 15, 40, T(SLUDGE), { r = 0.5, s = false })
	dot(p, 62, 52, 22, T(SLUDGE), { s = false })
	flat(p, 62, 74, 13, 30, T(SLUDGE), 0, 0.3)
end

function draw.homing_hubcap(p, T)
	arc(p, 50, 54, 78, 78, 7, TEAL, 0.42, -62)
	tri(p, 52, 5, 52, 25, 68, 15, TEAL)
	dot(p, 54, 57, 58, T(STEEL))
	for i = 0, 4 do
		local a = math.rad(i * 72 - 90)
		dot(p, 54 + math.cos(a) * 19, 57 + math.sin(a) * 19, 12, INK, { flat = true })
	end
	dot(p, 54, 57, 17, ORANGE)
end

function draw.redline_cutter(p, T)
	local g = tilt(p, -35)
	bar(g, 48, 50, 98, 50, 10, T(RED), { s = false })
	flat(g, 73, 50, 50, 4, CREAM, 0, 0)
	box(g, 16, 68, 14, 28, SLATE, { rot = 10, r = 0.3, s = 0 })
	box(g, 22, 48, 42, 28, IRON, { r = 0.2 })
	box(g, 47, 48, 10, 20, ORANGE, { r = 0.3 })
	flat(g, 19, 44, 22, 6, INK, 0, 0.5)
	dot(g, 96, 50, 20, GOLD, { s = false })
	dot(g, 96, 50, 9, CREAM, { flat = true })
end

function draw.cooker_mine(p, T)
	box(p, 50, 62, 92, 12, SLATE, { r = 0.4 })
	box(p, 50, 66, 66, 42, T(CREAM), { c = { 0.05, 0.05, 0.35, 0.35 } })
	box(p, 50, 20, 22, 12, SLATE, { r = 0.4 })
	box(p, 50, 36, 72, 24, RED, { c = { 0.5, 0.5, 0.1, 0.1 } })
	dot(p, 50, 67, 22, GOLD)
	flat(p, 50, 64, 5, 9, INK, 0, 0.4)
	dot(p, 50, 73, 4, INK, { flat = true })
end

function draw.rattlebuddy(p, T)
	bar(p, 50, 26, 50, 12, 5, IRON)
	dot(p, 50, 12, 14, RED)
	dot(p, 28, 85, 20, SLATE)
	dot(p, 72, 85, 20, SLATE)
	box(p, 50, 72, 74, 18, IRON, { r = 0.35 })
	box(p, 50, 44, 58, 38, T(TEAL), { r = 0.3 })
	flat(p, 50, 44, 44, 20, INK, 0, 0.45)
	dot(p, 39, 44, 11, GOLD, { flat = true })
	dot(p, 61, 44, 11, GOLD, { flat = true })
end

function draw.hum_transformer(p, T)
	arc(p, 50, 46, 86, 86, 6, TEAL, 0.24, 90)
	arc(p, 50, 46, 86, 86, 6, TEAL, 0.24, 270)
	box(p, 50, 48, 14, 58, IRON, { s = 0 })
	for i = 0, 3 do
		box(p, 50, 34 + i * 13, 46 - (3 - i) * 3, 9, T(ORANGE), { r = 0.5 })
	end
	box(p, 50, 88, 62, 14, SLATE, { r = 0.25 })
	dot(p, 50, 16, 19, GOLD)
end

function draw.clatter_bomb(p, T)
	local g = tilt(p, -12)
	bar(g, 50, 32, 66, 17, 6, WOOD)
	box(g, 71, 14, 19, 19, ORANGE, { rot = 0, r = 0.05, s = false })
	flat(g, 71, 14, 17, 17, GOLD, 45, 0)
	box(g, 46, 64, 48, 48, T(RED), { r = 0.05, s = 0 })
	box(g, 46, 39, 54, 9, STEEL, { r = 0.4, s = 0 })
	box(g, 46, 89, 54, 9, STEEL, { r = 0.4, s = 0 })
	flat(g, 46, 64, 48, 20, CREAM, 0, 0)
	for i = 0, 2 do flat(g, 32 + i * 14, 64, 6, 18, INK, 20, 0) end
end

function draw.rebar_skewer(p, T)
	local g = tilt(p, 42)
	box(g, 50, 60, 13, 92, T(RUST), { r = 0.1, s = 0 })
	tri(g, 38, 14, 62, 14, 50, -8, STEEL, IRON)
	for _, y in { 24, 34, 90, 100 } do box(g, 50, y, 19, 4, T(RUST), { rot = -14, r = 0.3, s = false }) end
	box(g, 50, 61, 38, 30, STEEL, { r = 0.1, s = 0 })
	flat(g, 50, 61, 38, 14, TEAL, 0, 0)
end

-- Modules
function draw.boost_valve(p, T)
	box(p, 50, 88, 86, 13, IRON, { r = 0.15 })
	box(p, 50, 72, 15, 28, IRON, { s = 0 })
	box(p, 50, 76, 30, 8, SLATE, { r = 0.3 })
	box(p, 50, 37, 56, 6, T(RED), { rot = 45, s = false })
	box(p, 50, 37, 56, 6, T(RED), { rot = -45, s = false })
	arc(p, 50, 37, 60, 60, 9, T(RED))
	dot(p, 50, 37, 14, GOLD)
end

function draw.hasty_spring(p, T)
	local g = tilt(p, 28)
	box(g, 61, 82, 16, 10, T(GOLD), { r = 0.1 })
	box(g, 50, 65, 13, 48, T(GOLD), { r = 0.15, s = 0 })
	arc(g, 30, 30, 22, 26, 11, T(GOLD))
	arc(g, 70, 30, 22, 26, 11, T(GOLD))
	box(g, 50, 34, 20, 18, ORANGE, { r = 0.3 })
	bar(p, 62, 70, 84, 70, 6, TEAL, { s = false })
	bar(p, 56, 86, 92, 86, 6, TEAL, { s = false })
end

function draw.loud_funnel(p, T)
	local g = tilt(p, -14)
	arc(g, 64, 50, 34, 34, 6, TEAL, 0.32, 90)
	arc(g, 64, 50, 62, 62, 6, TEAL, 0.24, 90)
	tri(g, 56, 14, 56, 86, 16, 50, T(ORANGE), T(ORANGE))
	box(g, 17, 50, 24, 17, SLATE, { r = 0.2 })
	box(g, 57, 50, 9, 78, CREAM, { r = 0.5, s = false })
end

function draw.twin_splitter(p, T)
	bar(p, 26, 34, 50, 64, 14, IRON, { r = 0.1, s = false })
	bar(p, 74, 34, 50, 64, 14, IRON, { r = 0.1, s = false })
	tri(p, 6, 38, 42, 38, 22, 12, T(TEAL))
	tri(p, 58, 38, 94, 38, 78, 12, T(TEAL))
	box(p, 50, 78, 16, 28, IRON, { s = 0 })
	dot(p, 50, 62, 26, ORANGE)
	box(p, 50, 90, 28, 9, SLATE, { r = 0.3 })
end

function draw.sharp_file(p, T)
	local g = tilt(p, 42)
	tri(g, 38, 17, 62, 17, 50, -2, T(STEEL), IRON)
	box(g, 50, 39, 23, 44, T(STEEL), { r = 0.04, s = 0 })
	for i = 0, 3 do flat(g, 50, 24 + i * 10, 23, 4, SLATE, -24, 0) end
	box(g, 50, 85, 22, 34, WOOD, { r = 0.45, s = 0 })
	box(g, 50, 66, 17, 8, GOLD, { r = 0.2, s = 0 })
end

function draw.lucky_nut(p, T)
	bar(p, 54, 60, 68, 94, 7, GREEN, { s = false })
	local r = { { 0.5, 0.5, 0.5, 0.05 }, { 0.5, 0.5, 0.05, 0.5 }, { 0.5, 0.05, 0.5, 0.5 }, { 0.05, 0.5, 0.5, 0.5 } }
	for i, c in { { 28, 26 }, { 72, 26 }, { 28, 68 }, { 72, 68 } } do
		box(p, c[1], c[2], 37, 37, GREEN, { c = r[i] })
	end
	hex(p, 50, 47, 32, T(GOLD))
	dot(p, 50, 47, 14, INK, { flat = true })
end

function draw.horseshoe_magnet(p, T)
	local g = tilt(p, 35)
	arc(g, 50, 56, 44, 84, 19, T(RED), 0.6)
	box(g, 28, 75, 19, 15, STEEL, { r = 0.05, s = 0 })
	box(g, 72, 75, 19, 15, STEEL, { r = 0.05, s = 0 })
	bar(g, 28, 89, 28, 98, 5, GOLD, { s = false })
	bar(g, 50, 82, 50, 95, 5, GOLD, { s = false })
	bar(g, 72, 89, 72, 98, 5, GOLD, { s = false })
end

function draw.potlid_armor(p, T)
	bar(p, 12, 22, 20, 32, 6, GOLD, { s = false })
	bar(p, 32, 8, 35, 20, 6, GOLD, { s = false })
	local g = tilt(p, 12)
	box(g, 50, 24, 12, 14, IRON, { s = 0 })
	box(g, 50, 17, 30, 12, ORANGE, { r = 0.45 })
	box(g, 50, 51, 76, 42, T(STEEL), { c = { 0.5, 0.5, 0.05, 0.05 } })
	flat(g, 31, 47, 8, 20, CREAM, 28, 0.5)
	box(g, 50, 75, 90, 13, IRON, { r = 0.4 })
	for _, x in { 20, 50, 80 } do dot(g, x, 75, 6, INK, { flat = true }) end
end

function draw.patch_kit(p, T)
	arc(p, 50, 34, 32, 36, 8, SLATE, 0.5)
	box(p, 50, 62, 82, 50, T(TEAL), { r = 0.14 })
	flat(p, 50, 45, 82, 4.5, INK, 0, 0)
	box(p, 22, 46, 9, 13, GOLD, { r = 0.2 })
	box(p, 78, 46, 9, 13, GOLD, { r = 0.2 })
	box(p, 50, 64, 34, 13, CREAM, { r = 0.15, s = false })
	box(p, 50, 64, 13, 34, CREAM, { r = 0.15, s = false })
	flat(p, 50, 64, 32, 13, CREAM, 0, 0)
end

function draw.greased_rollers(p, T)
	for _, x in { 32, 74 } do
		box(p, x, 58, 12, 20, SLATE, { s = 0 })
		dot(p, x, 74, 32, T(ORANGE))
		dot(p, x, 74, 12, CREAM)
	end
	box(p, 53, 48, 80, 13, IRON, { r = 0.4 })
	drop(p, 53, 21, 23, GOLD)
	bar(p, 4, 66, 10, 66, 5, TEAL, { s = false })
	bar(p, 4, 82, 10, 82, 5, TEAL, { s = false })
end

function draw.coil_insoles(p, T)
	box(p, 50, 91, 58, 8, SLATE, { r = 0.4 })
	for i = 0, 2 do box(p, 50, 63 + i * 9.5, 46, 5.5, STEEL, { rot = -9, r = 0.5, s = false }) end
	box(p, 34, 26, 32, 38, T(ORANGE), { r = 0.12, s = false })
	box(p, 52, 40, 68, 20, T(ORANGE), { c = { 0.05, 0.5, 0.1, 0.1 }, s = false })
	flat(p, 34, 33, 32, 20, T(ORANGE), 0, 0)
	box(p, 34, 10, 38, 8, CREAM, { r = 0.4, s = false })
	box(p, 52, 53, 74, 8, SLATE, { r = 0.3 })
end

function draw.teardown_manual(p, T)
	local g = tilt(p, -8)
	box(g, 55, 54, 62, 78, CREAM, { r = 0.08, s = false })
	box(g, 49, 48, 62, 78, T(VIOLET), { r = 0.08, s = false })
	flat(g, 24, 48, 11, 78, INK, 0, 0.1)
	gear(g, 54, 42, 36, GOLD, 3, 9)
	flat(g, 54, 72, 32, 6, CREAM, 0, 0.4)
end

-- Characters: shared cap-and-goggles bust, then one or two personal details.
local SKIN = { duchil = rgb(236, 184, 140), madam_gu = rgb(246, 204, 170), bonggu = rgb(222, 164, 118), nasami = rgb(250, 212, 178) }
local function bust(p, id, color)
	box(p, 50, 88, 68, 18, color, { c = { 0.5, 0.5, 0.05, 0.05 }, s = false })
	box(p, 50, 56, 46, 48, SKIN[id], { r = 0.42, s = false })
	box(p, 50, 30, 54, 28, color, { c = { 0.5, 0.5, 0.05, 0.05 } })
	flat(p, 50, 52, 46, 8, INK, 0, 0)
	dot(p, 38, 52, 19, GLASS, { s = 45 })
	dot(p, 62, 52, 19, GLASS, { s = 45 })
end
function draw.duchil(p, T)
	local c = T(rgb(230, 170, 70))
	bust(p, "duchil", c)
	box(p, 60, 42, 56, 8, c, { r = 0.4, s = false })
	box(p, 50, 69, 24, 7, WOOD, { r = 0.4, s = false })
	bar(p, 64, 76, 82, 70, 4, STEEL, { s = false })
	flat(p, 50, 28, 6, 14, INK, 0, 0.2)
	flat(p, 50, 21, 16, 5, INK, 0, 0.2)
end
function draw.madam_gu(p, T)
	local c = T(rgb(230, 90, 60))
	local hair = rgb(92, 44, 58)
	dot(p, 50, 11, 18, hair)
	box(p, 27, 56, 13, 44, hair, { r = 0.5, s = false })
	box(p, 73, 56, 13, 44, hair, { r = 0.5, s = false })
	bust(p, "madam_gu", c)
	drop(p, 50, 31, 15, GOLD, 0, true)
	flat(p, 50, 71, 14, 6, RED, 0, 0.5)
end
function draw.bonggu(p, T)
	local c = T(rgb(70, 170, 230))
	dot(p, 50, 11, 17, CREAM)
	bust(p, "bonggu", c)
	box(p, 50, 40, 60, 10, CREAM, { r = 0.4 })
	flat(p, 50, 71, 20, 8, INK, 0, 0.5)
	flat(p, 50, 69, 16, 4, CREAM, 0, 0.2)
	drop(p, 83, 34, 14, GLASS)
end
function draw.nasami(p, T)
	local c = T(rgb(120, 210, 140))
	dot(p, 18, 58, 22, ORANGE)
	dot(p, 82, 58, 22, ORANGE)
	bar(p, 50, 20, 50, 8, 5, IRON)
	dot(p, 50, 9, 13, GOLD)
	bust(p, "nasami", c)
	box(p, 50, 42, 60, 8, c, { r = 0.4, s = false })
	flat(p, 50, 71, 12, 5, INK, 0, 0.5)
end

-- Currency and generic
function draw.scrap(p, T)
	box(p, 28, 72, 40, 22, RUST, { rot = -24, r = 0.05 })
	box(p, 76, 74, 36, 18, IRON, { rot = 28, r = 0.05 })
	gear(p, 52, 44, 72, T(GOLD), 4, 15)
	box(p, 50, 89, 76, 11, SLATE, { rot = -3, r = 0.2 })
end

function draw.robux(p, T)
	hex(p, 50, 50, 80, T(GOLD))
	hexFill(p, 50, 50, 62, rgb(196, 132, 34))
	hexFill(p, 50, 50, 54, T(GOLD))
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.AnchorPoint = Vector2.new(0.5, 0.5)
	t.Position = UDim2.fromScale(0.5, 0.5)
	t.Size = UDim2.fromScale(0.5, 0.5)
	t.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
	t.Text = "R"
	t.TextScaled = true
	t.TextColor3 = INK
	t.Parent = p
end

function draw.xp(p, T)
	box(p, 50, 50, 62, 62, T(TEAL), { rot = 45, r = 0.12, s = 0 })
	for _, y in { 36, 56 } do
		bar(p, 34, y + 13, 51, y - 2, 9, CREAM, { flat = true, r = 0.2 })
		bar(p, 66, y + 13, 49, y - 2, 9, CREAM, { flat = true, r = 0.2 })
	end
end

function draw.bolt(p, T)
	local g = tilt(p, 35)
	box(g, 50, 66, 23, 56, T(IRON), { s = 0, c = { 0, 0, 0.35, 0.35 } })
	for i = 0, 3 do box(g, 50, 53 + i * 11, 28, 4, T(STEEL), { rot = -12, r = 0.4, s = false }) end
	box(g, 50, 36, 60, 8, T(IRON), { r = 0.4 })
	box(g, 50, 20, 48, 24, T(STEEL), { r = 0.12, s = 0 })
	flat(g, 38, 20, 4, 24, SLATE, 0, 0)
end

function draw.heart(p, T)
	local c = T(RED)
	local ink = { s = false }
	box(p, 50, 54, 46, 46, c, { rot = 45, r = 0.06, s = false })
	dot(p, 33.7, 37.7, 46, c, ink)
	dot(p, 66.3, 37.7, 46, c, ink)
	flat(p, 50, 54, 46, 46, c, 45, 0.06)
	flat(p, 30, 32, 9, 18, CREAM, 40, 0.5)
end

function draw.shield(p, T)
	local c = T(TEAL)
	box(p, 50, 34, 72, 46, c, { r = 0.1, s = 0 })
	box(p, 50, 57, 50.9, 50.9, c, { rot = 45, r = 0.05, s = -45 })
	box(p, 50, 34, 72, 46, c, { flat = true, c = { 0.12, 0.12, 0, 0 } })
	box(p, 70.2, 34, 31.6, 46, c:Lerp(INK, 0.22), { flat = true, c = { 0, 0.12, 0, 0 } })
	box(p, 50, 43, 27, 27, GOLD, { rot = 45, r = 0.1, s = 0 })
end

function draw.ticket(p, T)
	local g = tilt(p, -16)
	box(g, 50, 50, 90, 50, T(GOLD), { r = 0.12 })
	dot(g, 68, 26, 11, INK, { flat = true })
	dot(g, 68, 74, 11, INK, { flat = true })
	for _, y in { 38, 50, 62 } do flat(g, 68, y, 4, 7, INK, 0, 0) end
	gear(g, 34, 50, 32, RUST, 3, 8)
	flat(g, 82, 50, 8, 28, RUST, 0, 0.3)
end

function draw.pass(p, T)
	arc(p, 50, 19, 26, 24, 6, RED)
	box(p, 50, 60, 58, 70, T(TEAL), { r = 0.12 })
	box(p, 50, 27, 20, 9, STEEL, { r = 0.4 })
	flat(p, 50, 56, 42, 34, CREAM, 0, 0.1)
	dot(p, 50, 50, 15, SLATE, { flat = true })
	box(p, 50, 66, 28, 14, SLATE, { flat = true, c = { 0.5, 0.5, 0, 0 } })
	flat(p, 50, 83, 36, 7, INK, 0, 0.4)
end

function draw.vip(p, T)
	box(p, 34, 78, 20, 36, RED, { rot = 18, r = 0.05, s = false })
	box(p, 66, 78, 20, 36, RED, { rot = -18, r = 0.05, s = false })
	dot(p, 50, 42, 72, T(GOLD))
	arc(p, 50, 42, 56, 56, 4, rgb(196, 132, 34), 1, 0, true)
	bar(p, 35, 28, 50, 57, 11, INK, { flat = true, r = 0.1 })
	bar(p, 65, 28, 50, 57, 11, INK, { flat = true, r = 0.1 })
end

function draw.gift(p, T)
	box(p, 36, 18, 26, 20, GOLD, { rot = 24, c = { 0.5, 0.5, 0.5, 0.1 }, s = false })
	box(p, 64, 18, 26, 20, GOLD, { rot = -24, c = { 0.5, 0.5, 0.1, 0.5 }, s = false })
	box(p, 50, 67, 68, 48, T(TEAL), { r = 0.08 })
	box(p, 50, 38, 82, 18, T(TEAL), { r = 0.15 })
	flat(p, 50, 67, 14, 48, GOLD, 0, 0)
	flat(p, 50, 38, 14, 18, GOLD, 0, 0)
end

function draw.clock(p, T)
	bar(p, 26, 82, 18, 93, 9, SLATE)
	bar(p, 74, 82, 82, 93, 9, SLATE)
	dot(p, 24, 17, 22, T(ORANGE))
	dot(p, 76, 17, 22, T(ORANGE))
	dot(p, 50, 52, 76, T(ORANGE))
	dot(p, 50, 52, 56, CREAM, { flat = true })
	bar(p, 50, 52, 50, 32, 7, INK, { flat = true })
	bar(p, 48, 52, 66, 59, 7, INK, { flat = true })
	dot(p, 50, 52, 10, RED, { flat = true })
end

function draw.check(p, T)
	local c = T(GREEN)
	bar(p, 17, 52, 41, 76, 19, c, { r = 0.2, s = false })
	bar(p, 34, 78, 84, 24, 19, c, { r = 0.2, s = false })
	bar(p, 17, 52, 41, 76, 19, c, { r = 0.2, flat = true })
end

function draw.lock(p, T)
	arc(p, 50, 38, 38, 48, 12, STEEL, 0.6)
	box(p, 50, 66, 70, 50, T(GOLD), { r = 0.16 })
	dot(p, 50, 60, 16, INK, { flat = true })
	flat(p, 50, 71, 7, 18, INK, 0, 0.3)
end

function draw.trail(p, T)
	local c = T(TEAL)
	local g = tilt(p, -28)
	bar(g, 8, 30, 66, 30, 9, c:Lerp(INK, 0.35), { r = 0.5, s = false })
	bar(g, 0, 50, 66, 50, 13, c, { r = 0.5, s = false })
	bar(g, 16, 70, 66, 70, 9, c:Lerp(INK, 0.35), { r = 0.5, s = false })
	dot(g, 70, 50, 50, c)
	dot(g, 74, 46, 22, CREAM, { flat = true })
end

function draw.aura(p, T)
	local c = T(VIOLET)
	arc(p, 50, 50, 84, 84, 7, c)
	for _, a in { 45, 135, 225, 315 } do
		dot(p, 50 + math.cos(math.rad(a)) * 42, 50 + math.sin(math.rad(a)) * 42, 13, c:Lerp(CREAM, 0.5), { s = false })
	end
	box(p, 50, 65, 40, 26, CREAM, { c = { 0.5, 0.5, 0.1, 0.1 }, s = false })
	dot(p, 50, 38, 25, CREAM, { s = false })
end

function draw.title(p, T)
	local c = T(GOLD)
	box(p, 16, 60, 26, 32, c:Lerp(INK, 0.35), { r = 0.05, s = false })
	box(p, 84, 60, 26, 32, c:Lerp(INK, 0.35), { r = 0.05, s = false })
	flat(p, 2, 62, 15, 15, INK, 45, 0)
	flat(p, 98, 62, 15, 15, INK, 45, 0)
	box(p, 50, 48, 68, 38, c, { r = 0.08 })
	flat(p, 50, 42, 46, 7, INK, 0, 0.4)
	flat(p, 50, 55, 30, 7, INK, 0, 0.4)
end

function draw.namecolor(p, T)
	local c = T(ORANGE)
	box(p, 50, 76, 88, 32, CREAM, { r = 0.2, s = false })
	flat(p, 42, 76, 56, 13, c, 0, 0.4)
	local g = tilt(p, 40)
	box(g, 56, 12, 12, 40, WOOD, { r = 0.4, s = 0 })
	box(g, 56, 36, 21, 13, STEEL, { r = 0.1, s = 0 })
	box(g, 56, 52, 21, 20, c, { c = { 0.05, 0.05, 0.1, 0.5 }, s = false })
end

function draw.stove(p, T)
	box(p, 50, 14, 16, 26, SLATE, { s = 0 })
	box(p, 27, 91, 10, 12, SLATE)
	box(p, 73, 91, 10, 12, SLATE)
	box(p, 50, 59, 66, 54, T(IRON), { r = 0.22, s = 0 })
	box(p, 50, 32, 78, 10, SLATE, { r = 0.4 })
	box(p, 50, 63, 42, 34, rgb(96, 34, 26), { r = 0.2, s = false })
	drop(p, 50, 65, 22, ORANGE, 0, true)
	drop(p, 50, 69, 12, GOLD, 0, true)
end

function draw.stamp(p, T)
	box(p, 50, 90, 80, 7, T(RED), { r = 0.4, s = false })
	box(p, 50, 44, 17, 36, WOOD, { s = 0 })
	dot(p, 50, 22, 34, WOOD)
	box(p, 50, 68, 70, 22, SLATE, { c = { 0.4, 0.4, 0.08, 0.08 } })
	flat(p, 50, 72, 70, 6, T(RED), 0, 0)
	flat(p, 42, 16, 8, 8, CREAM, 0, 0.5)
end

function draw.cart(p, T)
	local c = T(ORANGE)
	bar(p, 6, 17, 24, 17, 7, IRON, { s = false })
	bar(p, 23, 17, 36, 70, 7, IRON, { s = false })
	bar(p, 34, 71, 82, 71, 7, IRON, { s = false })
	dot(p, 40, 87, 16, SLATE)
	dot(p, 76, 87, 16, SLATE)
	box(p, 59, 42, 62, 36, c, { c = { 0.08, 0.08, 0.3, 0.3 } })
	for _, x in { 43, 59, 75 } do flat(p, x, 42, 5, 24, INK, 0, 0.4) end
end

function draw.crown(p, T)
	local c = T(GOLD)
	tri(p, 14, 74, 46, 74, 14, 24, c)
	tri(p, 86, 74, 54, 74, 86, 24, c)
	tri(p, 24, 74, 76, 74, 50, 18, c)
	box(p, 50, 80, 76, 15, c, { r = 0.15 })
	dot(p, 50, 80, 9, RED, { flat = true })
end

function draw.star(p, T)
	local c = T(GOLD)
	-- A five-point star is three wide triangles turned by 72 degrees.
	local function star(R, col, col2)
		local a, b = R * 0.951, R * 0.309
		for i = -1, 1 do
			local t = math.rad(i * 72)
			local s, k = math.sin(t), math.cos(t)
			local function at(x, y) return 50 + x * k - y * s, 53 + x * s + y * k end
			local ax, ay = at(-a, -b)
			local bx, by = at(a, -b)
			local cx, cy = at(0, R * 0.382)
			triFill(p, ax, ay, bx, by, cx, cy, col, col2)
		end
	end
	star(53, INK)
	star(40, c)
end

function draw.skull(p, T)
	local c = T(CREAM)
	box(p, 50, 78, 44, 26, c, { r = 0.2, s = false })
	box(p, 50, 43, 76, 62, c, { r = 0.45, s = false })
	flat(p, 50, 70, 42, 20, c, 0, 0)
	dot(p, 33, 47, 21, INK, { flat = true })
	dot(p, 67, 47, 21, INK, { flat = true })
	dot(p, 34, 48, 8, RED, { flat = true })
	dot(p, 66, 48, 8, RED, { flat = true })
	flat(p, 50, 62, 8, 8, INK, 45, 0)
	flat(p, 42, 83, 4, 14, INK, 0, 0)
	flat(p, 58, 83, 4, 14, INK, 0, 0)
end

local function generic(p, T)
	hex(p, 50, 50, 76, T(IRON))
	dot(p, 50, 50, 42, T(STEEL), { flat = true })
	dot(p, 50, 50, 31, INK, { flat = true })
end

-- API -------------------------------------------------------------------------------------------------------------

function Icons.has(id: string): boolean
	return type(id) == "string" and draw[id] ~= nil
end

function Icons.make(id: string, size: number?, parent: Instance?, opts: { tint: Color3? }?): Frame
	local px = if type(size) == "number" and size > 0 and size < 10000 then size else 64
	local tint = if type(opts) == "table" and typeof(opts.tint) == "Color3" then opts.tint else nil
	local f = Instance.new("Frame")
	f.Name = "Icon_" .. tostring(id)
	f.Size = UDim2.fromOffset(px, px)
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	Instance.new("UIAspectRatioConstraint").Parent = f
	local paint = if Icons.has(id) then draw[id] else generic
	paint(f, function(default) return tint or default end)
	if typeof(parent) == "Instance" then f.Parent = parent end
	return f
end

return Icons
