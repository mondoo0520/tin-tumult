--!nonstrict
-- Shared look and helpers for every screen (owner: UI / POLISH). "Stamped scrap metal": warm iron plates with a
-- pressed bevel and a hard drop shadow, screw heads, sticker tags, chunky numerals.
-- One canvas unit is one pixel up to 1080p; bigger screens grow gently and small ones shrink until the layout fits
-- (HUD 700 x 330, modals 1110 x 545). Contract section 19.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Kit = {}

local rgb = Color3.fromRGB
Kit.C = {
	ink = rgb(27, 20, 18),        -- deepest background, outlines
	steel = rgb(62, 50, 44),      -- panels
	plate = rgb(88, 72, 62),      -- raised parts
	edge = rgb(140, 116, 95),     -- outlines
	rust = rgb(170, 78, 42),
	orange = rgb(255, 142, 32),
	teal = rgb(58, 207, 186),
	red = rgb(235, 66, 50),
	green = rgb(138, 210, 88),
	gold = rgb(255, 207, 66),
	violet = rgb(190, 138, 252),
	text = rgb(255, 242, 219),
	dim = rgb(207, 189, 166),
	paper = rgb(243, 226, 190),   -- sticker / label stock
}
local C = Kit.C
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new()

Kit.RARITY = {
	{ name = "보통", color = rgb(190, 180, 166) },
	{ name = "고급", color = C.teal },
	{ name = "희귀", color = C.violet },
	{ name = "전설", color = C.gold },
}

-- Every Roblox family falls back to the same Hangul glyphs, so the character comes from the Latin digits
-- and from Kit.embolden (a thin stroke in the text colour), which gives Hangul the heavy weight it lacks.
Kit.FONT = Font.new("rbxasset://fonts/families/HighwayGothic.json", Enum.FontWeight.Regular)
Kit.FONT_HEAVY = Font.new("rbxasset://fonts/families/DenkOne.json", Enum.FontWeight.Regular)
Kit.FONT_SHOUT = Font.new("rbxasset://fonts/families/Bangers.json", Enum.FontWeight.Regular)
local FONT_STRIPE = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)

Kit.FAST = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
Kit.POP = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

function Kit.new(class: string, props, children)
	local o = Instance.new(class)
	if o:IsA("GuiObject") then o.BorderSizePixel = 0 end
	local parent
	if props then
		for k, v in props do
			if k == "Parent" then parent = v else o[k] = v end
		end
	end
	if children then
		for _, c in children do c.Parent = o end
	end
	if parent then o.Parent = parent end
	return o
end
local new = Kit.new

local function apply(o, props)
	for k, v in props do
		if k ~= "Parent" then o[k] = v end
	end
	if props.Parent then o.Parent = props.Parent end
	return o
end

function Kit.corner(px: number)
	return new("UICorner", { CornerRadius = UDim.new(0, px) })
end

function Kit.stroke(color: Color3?, thickness: number?)
	return new("UIStroke", {
		Color = color or C.edge, Thickness = thickness or 2,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border, LineJoinMode = Enum.LineJoinMode.Round,
	})
end

function Kit.pad(x: number, y: number?)
	local ux, uy = UDim.new(0, x), UDim.new(0, y or x)
	return new("UIPadding", { PaddingLeft = ux, PaddingRight = ux, PaddingTop = uy, PaddingBottom = uy })
end

function Kit.list(horizontal: boolean?, gap: number?, h, v)
	return new("UIListLayout", {
		FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap or 6), SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = h or Enum.HorizontalAlignment.Left,
		VerticalAlignment = v or Enum.VerticalAlignment.Top,
	})
end

----------------------------------------------------------------- surface treatment
-- Hard drop shadow (no blur) that makes a part look like a thick cut-out.
function Kit.shadow(obj, depth: number?, transparency: number?)
	return new("UIShadow", {
		Name = "Drop", Color = BLACK, Transparency = transparency or 0.45, BlurRadius = UDim.new(0, 0),
		Offset = UDim2.fromOffset(0, depth or 4), Spread = UDim2.fromOffset(4, 4), ShowBehindParent = false, Parent = obj,
	})
end

-- Pressed-metal inner edge: light on top, dark at the bottom.
function Kit.bevel(obj, thickness: number?, strength: number?)
	local k = strength or 1
	local s = new("UIStroke", {
		Name = "Bevel", Thickness = thickness or 1.5, Color = WHITE, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		BorderStrokePosition = Enum.BorderStrokePosition.Inner, ZIndex = 2, Transparency = 0.25,
	})
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(rgb(222, 190, 158):Lerp(BLACK, 1 - k), rgb(24, 17, 15)), Parent = s })
	s.Parent = obj
	return s
end

-- Heavy weight for any label, Hangul included.
function Kit.embolden(label, amount: number?)
	local s = new("UIStroke", {
		Name = "Weight", StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize, Thickness = amount or 0.022,
		Color = label.TextColor3, Transparency = label.TextTransparency, Parent = label,
	})
	label:GetPropertyChangedSignal("TextColor3"):Connect(function() s.Color = label.TextColor3 end)
	label:GetPropertyChangedSignal("TextTransparency"):Connect(function() s.Transparency = label.TextTransparency end)
	return s
end

-- Text label. Extra keys: heavy (black weight), outline (dark contour), size (text size).
function Kit.text(props)
	local heavy, outline, size = props.heavy, props.outline, props.size
	props.heavy, props.outline, props.size = nil, nil, nil
	local t = new("TextLabel", {
		BackgroundTransparency = 1, FontFace = heavy and Kit.FONT_HEAVY or Kit.FONT,
		TextColor3 = C.text, TextSize = size or 20, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, (size or 20) + 8),
	})
	if outline and heavy and (size or 20) >= 24 then
		-- display text over the 3D world: full weight plus a dark halo
		new("UIShadow", {
			Name = "Halo", Mode = Enum.ApplyShadowMode.Text, Color = Color3.fromRGB(16, 10, 8), Transparency = 0,
			BlurRadius = UDim.new(0, math.ceil(size * 0.1)), Offset = UDim2.fromOffset(0, math.ceil(size * 0.07)), Parent = t,
		})
		outline = false
	elseif outline then
		-- one text stroke per label: the contour wins over the extra weight
		new("UIStroke", { Name = "Contour", Color = C.ink, Thickness = 2, Transparency = 0.05, Parent = t })
	end
	local parent = props.Parent
	props.Parent = nil
	apply(t, props)
	if not outline then Kit.embolden(t, heavy and 0.022 or 0.011) end
	if parent then t.Parent = parent end
	return t
end

function Kit.setText(label, s: string)
	if label.Text ~= s then label.Text = s end
end

-- Text in the player's language, for what the engine does not replace by itself: chat, prompts, and labels that
-- hold a player's name (AutoLocalize = false). Never yields; the Korean source comes back when nothing matches.
local LocalizationService = game:GetService("LocalizationService")
local translator, translatorAsked
local function loadTranslator()
	for i = 1, 5 do
		local ok, t = pcall(LocalizationService.GetTranslatorForPlayerAsync, LocalizationService, Players.LocalPlayer)
		if ok and t then translator = t return end
		task.wait(5 * i)
	end
end
function Kit.translate(s: string): string
	if not translatorAsked and Players.LocalPlayer then
		translatorAsked = true
		task.spawn(loadTranslator)
	end
	local ok, out = pcall(function()
		local first = translator and translator:Translate(game, s)
		if first and first ~= "" and first ~= s then return first end
		return (LocalizationService:FindFirstChild("TT_Strings") :: any):GetTranslator(Players.LocalPlayer.LocaleId):Translate(game, s)
	end)
	return ok and type(out) == "string" and out ~= "" and out or s
end

local function rivet(x, y)
	return new("Frame", {
		Name = "Rivet", AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(11, 11), Rotation = x * 70 + y * 35 + 20,
		Position = UDim2.new(x, x == 0 and 13 or -13, y, y == 0 and 13 or -13), BackgroundColor3 = C.edge,
	}, {
		Kit.corner(6), new("UIStroke", { Color = C.ink, Thickness = 1.5 }),
		new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(9, 2), BackgroundColor3 = C.ink }),
	})
end

-- Steel plate. Extra keys: accent (top stripe colour), rivets (bool), stroke (colour), round (px), flat (no drop shadow).
function Kit.plate(props)
	local accent, rivets, stroke, round, flat = props.accent, props.rivets, props.stroke, props.round or 5, props.flat
	props.accent, props.rivets, props.stroke, props.round, props.flat = nil, nil, nil, nil, nil
	-- the first UIStroke is the coloured rim; callers may look it up and recolour it
	local f = new("Frame", { BackgroundColor3 = C.steel }, { Kit.corner(round), Kit.stroke(stroke or C.ink, 2.5) })
	Kit.bevel(f)
	if not flat then Kit.shadow(f) end
	new("UIGradient", {
		Rotation = 80, Parent = f,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, WHITE), ColorSequenceKeypoint.new(0.45, rgb(238, 232, 228)), ColorSequenceKeypoint.new(1, rgb(196, 184, 176)),
		}),
	})
	if accent then
		new("Frame", {
			Name = "Accent", BackgroundColor3 = accent, Size = UDim2.new(1, -8, 0, 5),
			Position = UDim2.fromOffset(4, 4), Parent = f,
		}, { Kit.corner(2) })
	end
	if rivets then
		for _, r in { rivet(0, 0), rivet(1, 0), rivet(0, 1), rivet(1, 1) } do r.Parent = f end
	end
	return apply(f, props)
end

-- Recessed well for lists and grids. Same props as a Frame.
function Kit.well(props)
	local f = new(props.class or "Frame", { BackgroundColor3 = C.ink, BackgroundTransparency = 0.25 }, { Kit.corner(5) })
	props.class = nil
	new("UIShadow", { Inset = true, Color = BLACK, Transparency = 0.45, BlurRadius = UDim.new(0, 14), Offset = UDim2.fromOffset(0, 4), Parent = f })
	return apply(f, props)
end

-- Hazard stripe used on warnings and boss plates: slashes clipped to a thin orange strip.
function Kit.hazard(props)
	local f = new("TextLabel", {
		BackgroundColor3 = C.orange, Size = UDim2.new(1, 0, 0, 8), ClipsDescendants = true, Text = string.rep("/", 150),
		FontFace = FONT_STRIPE, TextSize = 34, TextColor3 = C.ink,
	})
	return apply(f, props)
end

-- Sticker tag: paper or coloured label, slightly crooked, sized by its text.
-- props: Text, size, color, textColor, Rotation, Position ...
function Kit.sticker(props)
	local size, color, textColor = props.size or 16, props.color or C.paper, props.textColor or C.ink
	props.size, props.color, props.textColor = nil, nil, nil
	local t = new("TextLabel", {
		Name = "Sticker", FontFace = Kit.FONT_HEAVY, TextSize = size, TextColor3 = textColor, BackgroundColor3 = color, Rotation = -3,
		Size = UDim2.fromOffset(0, size + 9), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 4,
	}, { Kit.corner(3), Kit.pad(8, 0), new("UIStroke", { Color = C.ink, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
	Kit.shadow(t, 2)
	Kit.embolden(t)
	return apply(t, props)
end

-- Rubber stamp: hollow frame and text in one colour. Play it with Kit.stampIn(obj).
function Kit.stamp(props)
	local size, color = props.size or 22, props.color or C.red
	props.size, props.color = nil, nil
	local t = new("TextLabel", {
		Name = "Stamp", FontFace = Kit.FONT_HEAVY, TextSize = size, TextColor3 = color, BackgroundColor3 = C.ink, BackgroundTransparency = 0.45,
		Rotation = -9, Size = UDim2.fromOffset(0, size + 12), AutomaticSize = Enum.AutomaticSize.X, ZIndex = 6,
	}, { Kit.corner(4), Kit.pad(9, 0), Kit.stroke(color, 3) })
	Kit.embolden(t)
	return apply(t, props)
end

-- Key cap. Returns the frame and set(text). Width follows the text.
function Kit.keycap(text: string, parent, props)
	local f = new("TextLabel", {
		Name = "Key", Text = text, FontFace = Kit.FONT_HEAVY, TextSize = 17, TextColor3 = C.ink, BackgroundColor3 = C.paper,
		Size = UDim2.fromOffset(28, 28), AutomaticSize = Enum.AutomaticSize.X,
	}, { Kit.corner(5), Kit.pad(6, 0), new("UIStroke", { Color = C.ink, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
	new("UIShadow", { Inset = true, Color = rgb(120, 90, 60), Transparency = 0.2, BlurRadius = UDim.new(0, 0), Offset = UDim2.fromOffset(0, -4), Parent = f })
	Kit.shadow(f, 3)
	apply(f, props or {})
	if parent then f.Parent = parent end
	return f, function(s) Kit.setText(f, s) end
end

-- Pictogram from HUD.Icons; falls back to a lettered tile. opts.tint = Color3.
local Icons
function Kit.icon(id: string, size: number?, parent, opts)
	if Icons == nil then
		local m = script.Parent and script.Parent:FindFirstChild("Icons")
		local ok, r = pcall(function() return m and require(m) end)
		Icons = ok and type(r) == "table" and r or false
	end
	local px = size or 48
	if Icons then
		local ok, f = pcall(Icons.make, id, px, parent, opts)
		if ok and typeof(f) == "Instance" then return f end
	end
	local f = new("Frame", { Name = "Icon_" .. tostring(id), Size = UDim2.fromOffset(px, px), BackgroundColor3 = C.plate }, { Kit.corner(6) })
	new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = tostring(id):sub(1, 1):upper(), TextSize = px * 0.55,
		FontFace = Kit.FONT_HEAVY, TextColor3 = opts and opts.tint or C.text, Parent = f,
	})
	if parent then f.Parent = parent end
	return f
end
function Kit.hasIcon(id: string): boolean
	if Icons == nil then Kit.icon("scrap", 8):Destroy() end
	local ok, r = pcall(function() return Icons and Icons.has(id) end)
	return ok and r == true
end

----------------------------------------------------------------- motion
local function calm() -- the player asked the system for less motion
	local ok, r = pcall(function() return GuiService.ReducedMotionEnabled end)
	return ok and r
end
Kit.calm = calm

function Kit.tween(obj, dur: number, goals, style, dir, delay: number?)
	local t = TweenService:Create(obj, TweenInfo.new(dur, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out, 0, false, delay or 0), goals)
	t:Play()
	return t
end

local function scaler(obj)
	return obj:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = obj })
end

-- Scale from `from` back to 1. from < 1 grows in, from > 1 punches.
function Kit.pop(obj, from: number?)
	local s = scaler(obj)
	if calm() then s.Scale = 1 return end
	s.Scale = from or 0.8
	TweenService:Create(s, Kit.POP, { Scale = 1 }):Play()
end

-- Slides an object in from an offset to the place it was built at. Not for children of a UIListLayout.
local rest = setmetatable({}, { __mode = "k" })
function Kit.slide(obj, dx: number, dy: number, dur: number?, delay: number?)
	local home = rest[obj]
	if not home then
		home = obj.Position
		rest[obj] = home
	end
	if calm() then obj.Position = home return end
	obj.Position = home + UDim2.fromOffset(dx, dy)
	return Kit.tween(obj, dur or 0.28, { Position = home }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, delay)
end
-- Tells Kit.slide that the layout moved the object on purpose.
function Kit.setHome(obj, position: UDim2)
	rest[obj] = position
	obj.Position = position
end

-- Short rattle through Rotation, so it also works inside layouts. `deg` is the first swing.
local shaking = setmetatable({}, { __mode = "k" })
function Kit.shake(obj, deg: number?, dur: number?)
	if calm() then return end
	local home = shaking[obj]
	if home and home.busy then return end
	home = home or { angle = obj.Rotation }
	shaking[obj] = home
	home.busy = true
	local total, amp = dur or 0.28, deg or 3
	task.spawn(function()
		for i = 1, 5 do
			Kit.tween(obj, total / 6, { Rotation = home.angle + amp * (i % 2 == 0 and -1 or 1) * (1 - (i - 1) / 5) }, Enum.EasingStyle.Sine)
			task.wait(total / 6)
		end
		Kit.tween(obj, total / 6, { Rotation = home.angle }, Enum.EasingStyle.Sine)
		home.busy = false
	end)
end

-- One reusable colour overlay per object.
function Kit.flash(obj, color: Color3?, dur: number?, from: number?)
	local f = obj:FindFirstChild("Flash")
	if not f then
		local corner = obj:FindFirstChildOfClass("UICorner")
		f = new("Frame", { Name = "Flash", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 20 })
		if corner then new("UICorner", { CornerRadius = corner.CornerRadius, Parent = f }) end
		f.Parent = obj
	end
	f.BackgroundColor3 = color or WHITE
	f.BackgroundTransparency = from or 0.15
	Kit.tween(f, dur or 0.35, { BackgroundTransparency = 1 })
end

-- Rubber-stamp entrance: falls in big and lands with a thud. Optional sound.
function Kit.stampIn(obj, delay: number?, sound: string?)
	local s = scaler(obj)
	obj.Visible = false
	task.delay(delay or 0, function()
		if not obj.Parent then return end
		obj.Visible = true
		s.Scale = calm() and 1 or 2.4
		Kit.tween(s, 0.16, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		if Kit.bus then task.delay(0.13, Kit.bus.fire, "Sfx", sound or "stamp") end
	end)
end

-- Number tween. Kit.count(label, to, { from?, dur?, fmt?(n) -> string, done?() }). A newer call on the same label wins.
-- All running counters share one connection that goes away when nothing runs.
local counters, counterConn = {}, nil
local shown = setmetatable({}, { __mode = "k" })
local function stepCounters(dt)
	for label, c in counters do
		c.t += dt
		local a = math.min(1, c.t / c.dur)
		local v = c.from + (c.to - c.from) * (1 - (1 - a) * (1 - a))
		if a >= 1 then v = c.to end
		shown[label] = v
		Kit.setText(label, c.fmt(v))
		if a >= 1 then
			counters[label] = nil
			if c.done then task.defer(c.done) end
		end
	end
	if next(counters) == nil and counterConn then
		counterConn:Disconnect()
		counterConn = nil
	end
end
function Kit.count(label, to: number, opts)
	opts = opts or {}
	to = tonumber(to) or 0
	local from = opts.from or shown[label] or to
	local fmt = opts.fmt or Kit.num
	local running = counters[label]
	if running and running.to == to and not opts.from then return end
	if from == to or (opts.dur or 0.4) <= 0 then
		counters[label] = nil
		shown[label] = to
		Kit.setText(label, fmt(to))
		if opts.done then opts.done() end
		return
	end
	counters[label] = { from = from, to = to, t = 0, dur = opts.dur or 0.4, fmt = fmt, done = opts.done }
	if not counterConn then counterConn = RunService.Heartbeat:Connect(stepCounters) end
end

----------------------------------------------------------------- controls
-- Filled bar. Returns { frame, fill, label, ghost?, set(fraction, text?, instant?) }. Extra keys: color, size, ghost (delayed loss segment).
function Kit.bar(props)
	local color, size, wantGhost = props.color or C.orange, props.size or 16, props.ghost
	props.color, props.size, props.ghost = nil, nil, nil
	local f = new("Frame", { BackgroundColor3 = C.ink, ClipsDescendants = false }, { Kit.corner(3), Kit.stroke(C.ink, 2) })
	Kit.bevel(f, 1, 0.7)
	local ghost = wantGhost and new("Frame", { Name = "Ghost", BackgroundColor3 = C.paper, Size = UDim2.fromScale(0, 1), Parent = f }, { Kit.corner(3) }) or nil
	local fill = new("Frame", { Name = "Fill", BackgroundColor3 = color, Size = UDim2.fromScale(0, 1), Parent = f }, { Kit.corner(3) })
	new("UIGradient", {
		Rotation = 90, Parent = fill,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, WHITE), ColorSequenceKeypoint.new(0.42, rgb(240, 240, 240)),
			ColorSequenceKeypoint.new(0.46, rgb(204, 204, 204)), ColorSequenceKeypoint.new(1, rgb(158, 158, 158)),
		}),
	})
	local label = Kit.text({
		size = size, heavy = true, outline = true, Size = UDim2.fromScale(1, 1), ZIndex = 3,
		TextXAlignment = Enum.TextXAlignment.Center, Parent = f,
	})
	apply(f, props)
	local bar = { frame = f, fill = fill, ghost = ghost, label = label, value = -1 }
	function bar.set(frac: number, text: string?, instant: boolean?)
		if frac ~= frac then frac = 0 end
		frac = math.clamp(frac, 0, 1)
		if math.abs(frac - bar.value) > 0.001 then
			local goal = UDim2.fromScale(frac, 1)
			if instant or bar.value < 0 then
				fill.Size = goal
				if ghost then ghost.Size = goal end
			else
				TweenService:Create(fill, Kit.FAST, { Size = goal }):Play()
				if ghost then
					if frac < bar.value then Kit.tween(ghost, 0.45, { Size = goal }, nil, nil, 0.3) else ghost.Size = goal end
				end
			end
			fill.Visible = true
			bar.value = frac
		end
		if text then Kit.setText(label, text) end
	end
	return bar
end

-- Gamepad / keyboard focus ring shared by every control (replaces the stock Roblox one).
local ring
local function focusRing()
	if not ring then
		ring = new("Frame", {
			-- a selection image is laid out against the selected object and ignores AnchorPoint,
			-- so the 5 px margin is a plain offset
			Name = "Focus", BackgroundTransparency = 1, Position = UDim2.fromOffset(-5, -5), Size = UDim2.new(1, 10, 1, 10),
		}, { Kit.corner(8), Kit.stroke(C.gold, 4) })
	end
	return ring
end
-- Gives any clickable object the focus ring.
function Kit.focusable(obj)
	obj.SelectionImageObject = focusRing()
	return obj
end

Kit.TOUCH_MIN = 44 -- smallest touch target on screen, in pixels

-- Button. Extra keys: text, size, color, textColor, onClick, icon (Icons id), key (key cap text, hidden off keyboard).
-- Fires Bus "Sfx" ui_click when Kit.bus is set; a disabled button rattles instead.
function Kit.button(props)
	local text, size = props.text or "", props.size or 24
	local color, textColor, onClick = props.color or C.orange, props.textColor or C.ink, props.onClick
	local icon, key = props.icon, props.key
	props.text, props.size, props.color, props.textColor, props.onClick, props.icon, props.key = nil, nil, nil, nil, nil, nil, nil
	local b = new("TextButton", {
		Text = text, TextSize = size, FontFace = Kit.FONT_HEAVY, TextColor3 = textColor,
		BackgroundColor3 = color, AutoButtonColor = false, Size = UDim2.fromOffset(200, 56),
	}, { Kit.corner(6), new("UIStroke", { Color = C.ink, Thickness = 2.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }) })
	Kit.bevel(b, 2)
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(WHITE, rgb(222, 214, 208)), Parent = b })
	-- the thick lower lip is what makes it look like a physical switch; pressing squashes it
	local lip = new("UIShadow", {
		Name = "Lip", Inset = true, Color = BLACK, Transparency = 0.66, BlurRadius = UDim.new(0, 0), Offset = UDim2.fromOffset(0, -6), Parent = b,
	})
	local drop = Kit.shadow(b, 4)
	Kit.embolden(b)
	local scale = new("UIScale", { Parent = b })
	apply(b, props)
	if icon then
		local px = math.floor(math.min(b.Size.Y.Offset > 0 and b.Size.Y.Offset or 50, 60) * 0.62)
		new("UIPadding", { PaddingLeft = UDim.new(0, px + 8), Parent = b })
		local pic = Kit.icon(icon, px, b)
		pic.AnchorPoint, pic.Position = Vector2.new(0, 0.5), UDim2.new(0, -px, 0.5, -2)
	end
	if key then
		local cap = Kit.keycap(key, b, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, -2) })
		Kit.onInput(function(mode) if cap.Parent then cap.Visible = mode == "keys" end end)
	end
	Kit.focusable(b)

	local held, over = false, false
	local function settle()
		local on = b.Active
		Kit.tween(scale, 0.1, { Scale = held and on and 0.95 or over and on and 1.035 or 1 })
		Kit.tween(lip, 0.06, { Offset = UDim2.fromOffset(0, held and on and -1 or -6) })
		Kit.tween(drop, 0.06, { Offset = UDim2.fromOffset(0, held and on and 1 or 4) })
	end
	b.MouseEnter:Connect(function() over = Kit.input() ~= "touch"; settle() end)
	b.MouseLeave:Connect(function() over, held = false, false; settle() end)
	b.MouseButton1Down:Connect(function() held = true; settle() end)
	b.MouseButton1Up:Connect(function() held = false; settle() end)
	b.SelectionGained:Connect(function() over = true; settle() end)
	b.SelectionLost:Connect(function() over, held = false, false; settle() end)
	local function fire()
		if not b.Active then
			Kit.shake(b, 2)
			if Kit.bus then Kit.bus.fire("Sfx", "deny") end
			return
		end
		held = false
		scale.Scale = 0.94
		TweenService:Create(scale, Kit.POP, { Scale = over and 1.035 or 1 }):Play()
		Kit.tween(lip, 0.12, { Offset = UDim2.fromOffset(0, -6) })
		if Kit.bus then Kit.bus.fire("Sfx", "ui_click") end
		if onClick then onClick() end
	end
	b.Activated:Connect(fire)

	-- Touch: a button drawn smaller than 44 px (a modal scaled down on a phone) gets an unseen 44 px hit area.
	local hit
	local function target()
		local a = b.AbsoluteSize
		local need = a.X > 1 and a.Y > 1 and (a.X < Kit.TOUCH_MIN or a.Y < Kit.TOUCH_MIN) and Kit.input() == "touch"
		if need and not hit then
			hit = new("TextButton", {
				Name = "Hit", Text = "", BackgroundTransparency = 1, AutoButtonColor = false, Selectable = false,
				AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Parent = b,
			})
			hit.Activated:Connect(fire)
			hit.MouseButton1Down:Connect(function() held = true; settle() end)
			hit.MouseButton1Up:Connect(function() held = false; settle() end)
		end
		if hit then
			hit.Visible = need
			-- sized against the button itself, so the canvas scale does not matter
			if need then hit.Size = UDim2.fromScale(math.max(1, Kit.TOUCH_MIN / a.X), math.max(1, Kit.TOUCH_MIN / a.Y)) end
		end
	end
	b:GetPropertyChangedSignal("AbsoluteSize"):Connect(target)
	target()
	return b
end

function Kit.setEnabled(button, on: boolean, color: Color3?)
	button.Active = on
	button.AutoButtonColor = false
	button.Selectable = on
	button.BackgroundColor3 = on and (color or C.orange) or C.steel
	button.TextColor3 = on and C.ink or C.dim
	local lip = button:FindFirstChild("Lip")
	if lip then lip.Enabled = on end
end

-- Row of small level pips. Returns set(level, max, color?).
function Kit.pips(parent, props)
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 8), Parent = parent })
	for k, v in props or {} do row[k] = v end
	Kit.list(true, 2, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center).Parent = row
	local dots = {}
	return function(level: number, max: number, color: Color3?)
		local full = level >= max
		for i = 1, math.max(max, #dots) do
			local d = dots[i]
			if not d and i <= max then
				d = new("Frame", { LayoutOrder = i, Parent = row }, { Kit.corner(1), new("UIStroke", { Color = C.ink, Thickness = 1 }) })
				dots[i] = d
			end
			if d then
				d.Visible = i <= max
				d.Size = UDim2.new(1 / max, -2, 1, 0)
				d.BackgroundColor3 = i <= level and (full and C.gold or color or C.orange) or C.steel:Lerp(C.ink, 0.4)
			end
		end
	end
end

function Kit.clear(parent, class: string?)
	for _, c in parent:GetChildren() do
		if c:IsA(class or "GuiObject") then c:Destroy() end
	end
end

----------------------------------------------------------------- screens
-- Interface size chosen by the player (game setting "uiScale"); every canvas fits itself again.
local uiScale, refits = 1, {}
function Kit.setUiScale(n: number)
	uiScale = n
	for _, fit in refits do fit() end
end

-- 1 up to 1920 x 1080, then 3/4 of the extra size
local function growth(): number
	local camera = workspace.CurrentCamera
	local v = camera and camera.ViewportSize or Vector2.new(1920, 1080)
	local over = math.min(v.X / 1920, v.Y / 1080)
	return over > 1 and math.min(1 + (over - 1) * 0.75, 2) or 1
end

-- Virtual canvas that always holds at least minW x minH units. `area` is any GuiBase2d with AbsoluteSize.
-- cap = largest scale up to 1080p (default 1). touchFull = never below 1 on touch, so 44-unit buttons stay 44 px.
function Kit.canvas(area, minW: number?, minH: number?, cap: number?, touchFull: boolean?)
	local scale = new("UIScale", {})
	local root = new("Frame", {
		Name = "Root", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
	}, { scale })
	local function fit()
		local s = area.AbsoluteSize
		if s.X < 50 or s.Y < 20 then return end
		local room = math.min(s.X / (minW or 700), s.Y / (minH or 330))
		local base = math.clamp(math.min(room, growth() * (cap or 1)), 0.3, 2.3)
		local k = base * uiScale
		-- it may grow only while it still fits on the screen
		if k > base then k = math.max(base, math.min(k, room)) end
		if touchFull and k < 1 and Kit.input() == "touch" then k = 1 end
		scale.Scale = k
		root.Size = UDim2.fromOffset(s.X / k, s.Y / k)
	end
	area:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	root.Parent = area
	table.insert(refits, fit)
	if touchFull then Kit.onInput(fit) else fit() end
	return root
end

local MODAL_CAP = 1.15
-- ScreenGui in PlayerGui. modal = true uses the full device-safe area (under the top bar) instead of the core-safe one;
-- cap = largest scale of a modal up to 1080p.
function Kit.screen(name: string, order: number, modal: boolean?, cap: number?)
	local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = new("ScreenGui", {
		Name = name, DisplayOrder = order, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = modal and Enum.ScreenInsets.DeviceSafeInsets or Enum.ScreenInsets.CoreUISafeInsets,
		ClipToDeviceSafeArea = false, Parent = pg,
	})
	return gui, Kit.canvas(gui, modal and 1110 or nil, modal and 545 or nil, cap or (modal and MODAL_CAP or nil))
end

-- ScreenGui for the top bar row: the engine keeps its area clear of the Roblox buttons and the notch.
function Kit.topbar(name: string, order: number, minW: number)
	local gui = new("ScreenGui", {
		Name = name, DisplayOrder = order, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.TopbarSafeInsets, ClipToDeviceSafeArea = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	return gui, Kit.canvas(gui, minW, 48, nil, true)
end

-- Keeps `obj` (AnchorPoint 0.5, 0.5) of a top bar canvas on the middle of the whole screen, `left`/`right` units clear of the ends.
function Kit.screenMiddle(root, obj, left: number, right: number)
	local scale = root:FindFirstChildOfClass("UIScale")
	local function place()
		local camera, k = workspace.CurrentCamera, scale.Scale
		if not camera then return end
		local x = (camera.ViewportSize.X / 2 - GuiService.TopbarInset.Min.X) / k
		obj.Position = UDim2.new(0, math.max(left, math.min(x, root.Size.X.Offset - right)), 0.5, 0)
	end
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(place)
	root:GetPropertyChangedSignal("Size"):Connect(place)
	place()
end

-- Dimmer behind a modal; larger than the canvas so it also covers the insets. Swallows clicks.
function Kit.dimmer(parent, transparency: number?)
	return new("TextButton", {
		Name = "Dim", Text = "", AutoButtonColor = false, Selectable = false, BackgroundColor3 = C.ink,
		BackgroundTransparency = transparency or 0.35, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(2, 2), ZIndex = 0, Parent = parent,
	})
end

-- The stock player list, health bar, backpack and emote wheel stay off; ours replace them.
function Kit.hideCore()
	task.spawn(function()
		for _, name in { "PlayerList", "Health", "Backpack", "EmotesMenu" } do
			for _ = 1, 20 do
				if pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType[name], false) then break end
				task.wait(0.5)
			end
		end
	end)
end

----------------------------------------------------------------- modal state
-- Several of our screens can be open at once; the Bus only hears about the combined state.
local openKeys, menuOpen = {}, false
function Kit.setMenu(key: string, on: boolean)
	openKeys[key] = on or nil
	local now = next(openKeys) ~= nil
	if now ~= menuOpen then
		menuOpen = now
		if Kit.bus then Kit.bus.fire("MenuOpen", now) end
		if not now then GuiService.SelectedObject = nil end
	end
end
function Kit.isMenu(key: string): boolean return openKeys[key] == true end
function Kit.anyMenu(): boolean return menuOpen end

-- Gives a gamepad something to start from.
function Kit.focus(obj)
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then GuiService.SelectedObject = obj end
end

function Kit.input(): string
	local p = UserInputService.PreferredInput
	if p == Enum.PreferredInput.Touch then return "touch" end
	if p == Enum.PreferredInput.Gamepad then return "pad" end
	return "keys"
end
local inputListeners, inputConn = {}, nil
function Kit.onInput(fn)
	if not inputConn then
		inputConn = UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
			for _, f in inputListeners do task.spawn(f, Kit.input()) end
		end)
	end
	table.insert(inputListeners, fn)
	fn(Kit.input())
end

----------------------------------------------------------------- formatting
function Kit.time(sec): string
	sec = math.max(0, math.floor(tonumber(sec) or 0))
	return ("%02d:%02d"):format(sec // 60, sec % 60)
end

function Kit.num(n): string
	local s = tostring(math.floor((tonumber(n) or 0) + 0.5))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""):gsub("^%-,", "-"))
end

function Kit.headshot(userId: number): string
	return ("rbxthumb://type=AvatarHeadShot&id=%d&w=100&h=100"):format(math.max(userId or 1, 1))
end

-- Safe lookup in Shared.Defs: returns {} for stubs and failed modules.
function Kit.defs(shared, name: string)
	local ok, d = pcall(function() return require(shared.Defs[name]) end)
	if not ok or type(d) ~= "table" then d = {} end
	return { list = d.list or {}, byId = d.byId or {}, raw = d }
end

return Kit
