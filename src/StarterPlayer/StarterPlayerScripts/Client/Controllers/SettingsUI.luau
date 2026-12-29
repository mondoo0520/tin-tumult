--!nonstrict
-- Settings panel "설정" (owner: SETTINGS). Rows are built from Shared.Defs.Settings; ctx.Settings holds the values.
-- Mouse and touch drag the sliders; arrow keys, d-pad and left stick change the focused row.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local XCENTER, XRIGHT = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right

local SettingsUI = {}

local PANEL_W, PANEL_H = 1070, 574
local ROW_H, HEAD_H, GAP = 50, 24, 4
local COLUMNS = { { "조작", "소리" }, { "화면", "편의" } }
local HINT = {
	keys = "마우스로 끌거나 방향키로 바꾼다", pad = "위아래로 고르고 좌우로 바꾼다", touch = "손가락으로 밀어서 바꾼다",
}

local function format(def, value): string
	if def.unit == "%" then return ("%d%%"):format(math.round(value * 100)) end
	if def.unit == "deg" then return ("%d도"):format(value) end
	return ("x%.2f"):format(value)
end

----------------------------------------------------------------- build
-- Each control returns { hit = focusable object, show(value), nudge(dir) -> new value or nil }.
local CONTROL = {}

function CONTROL.slider(parent, def, change)
	local value = def.default
	local label = Kit.text({ size = 19, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.new(1, -72, 0, 0), Size = UDim2.new(0, 62, 1, 0), Parent = parent })
	local hit = new("TextButton", {
		Name = "Slider", Text = "", AutoButtonColor = false, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -74, 0.5, 0), Size = UDim2.fromOffset(196, 42), Parent = parent,
	})
	local track = Kit.bar({ color = C.orange, size = 10, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(1, -24, 0, 12), Parent = hit })
	local knob = new("Frame", { Name = "Knob", BackgroundColor3 = C.paper, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(18, 30), ZIndex = 4, Parent = track.frame }, { Kit.corner(5), Kit.stroke(C.ink, 2.5) })
	local control = { hit = hit }
	function control.show(v, text)
		value = v
		local f = (v - def.min) / (def.max - def.min)
		track.set(f, nil, true)
		knob.Position = UDim2.fromScale(f, 0.5)
		Kit.setText(label, text or format(def, v))
	end
	function control.nudge(dir)
		return math.clamp(value + dir * def.step, def.min, def.max)
	end
	-- x in screen pixels
	function control.dragTo(x: number)
		local w = track.frame.AbsoluteSize.X
		if w < 1 then return end
		local f = math.clamp((x - track.frame.AbsolutePosition.X) / w, 0, 1)
		change(def.min + f * (def.max - def.min))
	end
	return control
end

function CONTROL.toggle(parent, def, change)
	local value = def.default
	local hit = new("TextButton", {
		Name = "Toggle", Text = "", AutoButtonColor = false, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(112, 38), Parent = parent,
	}, { Kit.corner(6), Kit.stroke(C.ink, 2.5) })
	local label = Kit.text({ size = 18, heavy = true, TextXAlignment = XCENTER, Parent = hit })
	local knob = new("Frame", { Name = "Knob", BackgroundColor3 = C.paper, Size = UDim2.fromOffset(28, 30), Parent = hit }, { Kit.corner(5), Kit.stroke(C.ink, 2) })
	local control = { hit = hit }
	function control.show(v)
		value = v
		hit.BackgroundColor3 = v and C.teal or C.steel
		Kit.setText(label, v and "켜짐" or "꺼짐")
		label.TextColor3 = v and C.ink or C.dim
		label.Position, label.Size = UDim2.fromOffset(v and 4 or 36, 0), UDim2.new(1, -40, 1, 0)
		knob.Position = v and UDim2.new(1, -32, 0, 4) or UDim2.fromOffset(4, 4)
	end
	function control.nudge(dir) return dir > 0 end
	hit.Activated:Connect(function() change(not value) end)
	return control
end

function CONTROL.choice(parent, def, change)
	local index = 1
	local hit = new("TextButton", {
		Name = "Choice", Text = "", AutoButtonColor = false, BackgroundColor3 = C.ink, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -56, 0.5, 0),
		Size = UDim2.fromOffset(152, 38), Parent = parent,
	}, { Kit.corner(6), Kit.stroke(C.ink, 2.5) })
	local label = Kit.text({ size = 19, heavy = true, TextXAlignment = XCENTER, Size = UDim2.fromScale(1, 1), Parent = hit })
	local control = { hit = hit }
	local arrows = {}
	for _, dir in { -1, 1 } do
		arrows[dir] = Kit.button({
			text = dir < 0 and "<" or ">", size = 22, color = C.plate, textColor = C.text, AnchorPoint = Vector2.new(1, 0.5), Selectable = false,
			Position = UDim2.new(1, dir < 0 and -214 or -10, 0.5, 0), Size = UDim2.fromOffset(40, 38), Parent = parent,
			onClick = function() change(control.nudge(dir)) end,
		})
	end
	function control.show(v)
		for i, c in def.choices do
			if c.value == v then
				index = i
				Kit.setText(label, c.text)
			end
		end
		-- a dimmed arrow means there is nothing further that way
		arrows[-1].TextTransparency = index == 1 and 0.65 or 0
		arrows[1].TextTransparency = index == #def.choices and 0.65 or 0
	end
	function control.nudge(dir)
		return def.choices[math.clamp(index + dir, 1, #def.choices)].value
	end
	hit.Activated:Connect(function() change(def.choices[index % #def.choices + 1].value) end)
	return control
end

-- actions: { close(), reset(), change(id, value) }. Works on any GuiObject root, so it can be looked at without a client.
function SettingsUI.build(root, defs, actions)
	local view = { rows = {}, order = {} }
	Kit.dimmer(root, 0.4)
	local p = Kit.plate({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(PANEL_W, PANEL_H),
		accent = C.teal, rivets = true, Parent = root,
	})
	view.panel = p
	Kit.text({ Text = "설정", size = 32, heavy = true, Position = UDim2.fromOffset(32, 16), Size = UDim2.fromOffset(90, 44), Parent = p })
	local hint = Kit.text({ size = 17, TextColor3 = C.dim, Position = UDim2.fromOffset(122, 20), Size = UDim2.fromOffset(500, 40), Parent = p })
	view.close = Kit.button({
		text = "닫기", size = 21, color = C.plate, textColor = C.text, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -28, 0, 15), Size = UDim2.fromOffset(96, 44), Parent = p, onClick = actions.close,
	})
	-- two presses, so a slip does not wipe everything
	local armed = 0
	local function disarm()
		armed += 1
		view.reset.Text, view.reset.BackgroundColor3 = "기본값으로", C.rust
		view.sure = false
	end
	view.reset = Kit.button({
		text = "기본값으로", size = 20, color = C.rust, textColor = C.text, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -136, 0, 15), Size = UDim2.fromOffset(214, 44), Parent = p,
		onClick = function()
			if view.sure then
				disarm()
				actions.reset()
				return
			end
			armed += 1
			local mine = armed
			view.sure = true
			view.reset.Text, view.reset.BackgroundColor3 = "한 번 더 누르면 되돌린다", C.red
			task.delay(3, function() if mine == armed then disarm() end end)
		end,
	})
	view.disarm = disarm

	local heads = {}
	local function buildRow(column, def, order)
		local f = new("Frame", {
			Name = def.id, BackgroundColor3 = C.plate, BackgroundTransparency = 0.35, Size = UDim2.new(1, 0, 0, ROW_H), LayoutOrder = order, Parent = column,
		}, { Kit.corner(5) })
		local rim = Kit.stroke(C.gold, 2)
		rim.Enabled = false
		rim.Parent = f
		Kit.text({ Text = def.name, size = 19, heavy = true, Position = UDim2.fromOffset(12, 3), Size = UDim2.new(1, -280, 0, 24), Parent = f })
		Kit.text({ Text = def.desc, size = 15, TextColor3 = C.dim, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(12, 26), Size = UDim2.new(1, -278, 0, 20), Parent = f })
		local control = CONTROL[def.kind](f, def, function(v) actions.change(def.id, v) end)
		local hit = control.hit
		Kit.focusable(hit)
		-- left and right change the value, so the selection has to stay
		hit.NextSelectionLeft, hit.NextSelectionRight = hit, hit
		local row = { def = def, frame = f, control = control, hit = hit, rim = rim }
		control.show(def.default)
		f.MouseEnter:Connect(function() if Kit.input() == "keys" then view.setCurrent(row) end end)
		view.rows[def.id] = row
		table.insert(view.order, row)
		return row
	end
	for c, groups in COLUMNS do
		local column = new("Frame", {
			Name = "Column" .. c, BackgroundTransparency = 1, Position = UDim2.new(c == 1 and 0 or 0.5, c == 1 and 24 or 6, 0, 72), Size = UDim2.new(0.5, -30, 1, -84), Parent = p,
		}, { Kit.list(false, GAP) })
		local order = 0
		for _, group in groups do
			order += 1
			local head = { rows = {}, label = Kit.text({ Text = group, size = 18, heavy = true, TextColor3 = C.orange, Size = UDim2.new(1, 0, 0, HEAD_H), LayoutOrder = order, Parent = column }) }
			table.insert(heads, head)
			for _, def in defs.list do
				if def.group == group and CONTROL[def.kind] then
					order += 1
					table.insert(head.rows, buildRow(column, def, order))
				end
			end
		end
	end

	function view.set(id, value, text)
		local row = view.rows[id]
		if row then row.control.show(value, text) end
	end
	-- the row the arrow keys work on while nothing is selected
	function view.setCurrent(row)
		if view.current == row then return end
		if view.current then view.current.rim.Enabled = false end
		view.current = row
		if row then row.rim.Enabled = true end
	end
	local function shown()
		local t = {}
		for _, row in view.order do if row.frame.Visible then table.insert(t, row) end end
		return t
	end
	function view.step(dir)
		local rows = shown()
		local i = table.find(rows, view.current)
		view.setCurrent(rows[i and math.clamp(i + dir, 1, #rows) or 1])
	end
	-- what left / right should change: the selected row, else the highlighted one
	function view.target(selected)
		if not selected then return view.current end
		for _, row in view.order do if row.hit == selected then return row end end
		return nil
	end
	function view.nudge(row, dir)
		actions.change(row.def.id, row.control.nudge(dir))
	end
	function view.setMode(mode)
		Kit.setText(hint, HINT[mode])
		if mode ~= "keys" then view.setCurrent(nil) end
		for _, head in heads do
			local any = false
			for _, row in head.rows do
				row.frame.Visible = mode ~= "touch" or row.def.touch ~= false
				any = any or row.frame.Visible
			end
			head.label.Visible = any
		end
		-- one chain down both columns, because left / right are taken
		local rows = shown()
		for i, row in rows do
			row.hit.NextSelectionUp = i > 1 and rows[i - 1].hit or view.close
			row.hit.NextSelectionDown = i < #rows and rows[i + 1].hit or view.reset
		end
		view.close.NextSelectionDown, view.reset.NextSelectionDown = rows[1].hit, rows[1].hit
		view.first = rows[1].hit
	end
	view.setMode("keys")
	return view
end

----------------------------------------------------------------- controller
local ctx, player, gui, view
local isOpen, muted = false, false
local drag        -- { row, io }
local holdToken = 0
local stickDir = 0

local function inRun(): boolean
	return (player:GetAttribute("RunId") or 0) ~= 0
end

local function show(id, value)
	view.set(id, value, id == "volMaster" and muted and "꺼 둠" or nil)
end

local function change(id, value)
	-- touching the main volume is a clear wish to hear something again
	if id == "volMaster" and muted and type(value) == "number" and value > 0 then ctx.Bus.fire("AudioMute", false) end
	if ctx.Settings.set(id, value) then ctx.Bus.fire("Sfx", "tick") end
end

local function letGo()
	drag = nil
	holdToken += 1
	stickDir = 0
end

local function close()
	if not isOpen then return end
	isOpen = false
	letGo()
	gui.Enabled = false
	view.disarm()
	view.setCurrent(nil)
	Kit.setMenu("settings", false)
	ctx.Settings.flush()
end

local function open()
	if isOpen or Kit.isMenu("levelup") or Kit.isMenu("results") then return end
	isOpen = true
	for id in view.rows do show(id, ctx.Settings.get(id)) end
	gui.Enabled = true
	Kit.pop(view.panel, 0.9)
	Kit.setMenu("settings", true) -- before PanelOpened: the menu state must not blink while the other panel closes
	ctx.Bus.fire("PanelOpened", "Settings")
	ctx.Bus.fire("Sfx", "ui_open")
	Kit.focus(view.first)
end

-- one step now, then a steady run while the key stays down (sliders only)
local function press(dir)
	local row = view.target(GuiService.SelectedObject)
	if not row then return end
	holdToken += 1
	local mine = holdToken
	view.nudge(row, dir)
	if row.def.kind ~= "slider" then return end
	task.delay(0.35, function()
		while isOpen and mine == holdToken do
			view.nudge(row, dir)
			task.wait(0.06)
		end
	end)
end

local K = Enum.KeyCode
local SIDE = { [K.Left] = -1, [K.DPadLeft] = -1, [K.Right] = 1, [K.DPadRight] = 1 }
local function isPointer(io) return io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch end

local function connectInput()
	for _, row in view.order do
		if row.control.dragTo then
			row.hit.InputBegan:Connect(function(io)
				if drag or not isPointer(io) or io.UserInputState ~= Enum.UserInputState.Begin then return end
				drag = { row = row, io = io }
				row.control.dragTo(io.Position.X)
			end)
		end
	end
	UserInputService.InputChanged:Connect(function(io)
		if not isOpen then return end
		if drag then
			local mouse = drag.io.UserInputType == Enum.UserInputType.MouseButton1 and io.UserInputType == Enum.UserInputType.MouseMovement
			if mouse or io == drag.io then drag.row.control.dragTo(io.Position.X) end
		elseif io.KeyCode == K.Thumbstick1 then
			local x = io.Position.X
			local dir = if x > 0.6 then 1 elseif x < -0.6 then -1 elseif math.abs(x) < 0.4 then 0 else stickDir
			if dir ~= stickDir then
				stickDir = dir
				if dir == 0 then holdToken += 1 else press(dir) end
			end
		end
	end)
	UserInputService.InputBegan:Connect(function(io)
		if not isOpen or UserInputService:GetFocusedTextBox() then return end
		if SIDE[io.KeyCode] then press(SIDE[io.KeyCode])
		elseif io.KeyCode == K.ButtonB then close()
		elseif not GuiService.SelectedObject then
			if io.KeyCode == K.Up then view.step(-1) elseif io.KeyCode == K.Down then view.step(1) end
		end
	end)
	UserInputService.InputEnded:Connect(function(io)
		if drag and (io == drag.io or io.UserInputType == Enum.UserInputType.MouseButton1 and drag.io.UserInputType == io.UserInputType) then drag = nil end
		if SIDE[io.KeyCode] then holdToken += 1 end
	end)
end

function SettingsUI.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	player = Players.LocalPlayer
	local root
	gui, root = Kit.screen("TT_Settings", 25, true)
	gui.Enabled = false
	view = SettingsUI.build(root, require(ctx.Shared.Defs.Settings), { close = close, reset = function() ctx.Settings.reset() end, change = change })
	connectInput()
	Kit.onInput(function(mode)
		view.setMode(mode)
		if isOpen then Kit.focus(view.first) end
	end)

	ctx.Bus.on("SettingChanged", show)
	ctx.Bus.on("AudioMute", function(on)
		muted = on == true
		show("volMaster", ctx.Settings.get("volMaster"))
	end)
	ctx.Bus.on("OpenPanel", function(name) if name == "Settings" then open() end end)
	ctx.Bus.on("PanelOpened", function(name) if name ~= "Settings" then close() end end)
	ctx.Bus.on("Action:Menu", function(pressed) if pressed then close() end end)
	-- cards and results take over the screen; deferred so their menu state is set before ours goes away
	ctx.Net.on("LevelUpOffer", function(p) if type(p) == "table" and not p.closed then task.defer(close) end end)
	ctx.Net.on("RunEnd", function() task.defer(close) end)
	player:GetAttributeChangedSignal("RunId"):Connect(close)
end

return SettingsUI
