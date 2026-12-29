--!nonstrict
-- All gameplay input (owner: MOVE), built on the Input Action System.
-- Works with either value of Workspace.PlayerScriptsUseInputActionSystem: the server turns the default
-- movement controls off per player (Dev*MovementMode = Scriptable), so ours are the only ones.
-- Fires Bus "Action:<Name>"(pressed). Movement polls getMove() and isDown().
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local K = Enum.KeyCode
local Input = {}

-- when: "play" = no menu, "always", "pad" = no gamepad UI selection, "padmenu" = pad + menu open
local SPEC = {
	{ name = "TT_Play", when = "play", priority = 2000, sink = true, actions = {
		Jump = { K.Space, K.ButtonA },
		Slide = { K.LeftControl, K.C, K.ButtonL2, K.ButtonB },
		Dash = { K.LeftShift, K.ButtonR2 },
		FreeMouse = { K.LeftAlt },
	} },
	{ name = "TT_Keys", when = "always", priority = 1900, sink = false, actions = {
		Menu = { K.M },
		Card1 = { K.One, K.KeypadOne }, Card2 = { K.Two, K.KeypadTwo }, Card3 = { K.Three, K.KeypadThree },
		Reroll = { K.R }, Skip = { K.X },
	} },
	{ name = "TT_Pad", when = "pad", priority = 1900, sink = false, actions = {
		Menu = { K.DPadDown },
	} },
	{ name = "TT_PadMenu", when = "padmenu", priority = 1900, sink = false, actions = {
		Card1 = { K.DPadLeft }, Card2 = { K.DPadUp }, Card3 = { K.DPadRight },
		Reroll = { K.ButtonY }, Skip = { K.ButtonB },
	} },
}

local PAD_DEADZONE = 0.15

local Bus
local contexts = {}      -- { ctx = InputContext, when = string }
local actions = {}       -- [name] = { InputAction }
local moveAction, touchMove
local playContext
local menuOpen, typing = false, false
local touchGui, stickReset

local function isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

local function refresh()
	local selecting = GuiService.SelectedObject ~= nil
	for _, c in contexts do
		local on = not typing
		if c.when == "play" then on = on and not menuOpen
		elseif c.when == "pad" then on = on and not selecting
		elseif c.when == "padmenu" then on = on and menuOpen and not selecting end
		if c.ctx.Enabled ~= on then c.ctx.Enabled = on end
	end
	if touchGui then
		local show = isTouch() and not menuOpen
		if not show and touchGui.Enabled and stickReset then stickReset() end
		touchGui.Enabled = show
	end
end

local function bindKey(action, key)
	local b = Instance.new("InputBinding")
	b.Name = key.Name
	b.KeyCode = key
	b.Parent = action
end

local function buildContexts()
	local parent = ReplicatedStorage:FindFirstChild("Inputs")
	if not parent then
		parent = Instance.new("Folder")
		parent.Name = "Inputs"
		parent.Parent = ReplicatedStorage
	end
	for _, spec in SPEC do
		local context = Instance.new("InputContext")
		context.Name = spec.name
		context.Priority = spec.priority
		context.Sink = spec.sink
		for name, keys in spec.actions do
			local action = Instance.new("InputAction")
			action.Name = "TT_" .. name
			action.Type = Enum.InputActionType.Bool
			for _, key in keys do bindKey(action, key) end
			action.Pressed:Connect(function() Bus.fire("Action:" .. name, true) end)
			action.Released:Connect(function() Bus.fire("Action:" .. name, false) end)
			action.Parent = context
			actions[name] = actions[name] or {}
			table.insert(actions[name], action)
		end
		if spec.name == "TT_Play" then
			playContext = context
			moveAction = Instance.new("InputAction")
			moveAction.Name = "TT_Move"
			moveAction.Type = Enum.InputActionType.Direction2D
			local wasd = Instance.new("InputBinding")
			wasd.Name = "WASD"
			wasd.Up, wasd.Down, wasd.Left, wasd.Right = K.W, K.S, K.A, K.D
			wasd.Parent = moveAction
			bindKey(moveAction, K.Thumbstick1)
			touchMove = Instance.new("InputBinding")
			touchMove.Name = "TouchStick"
			touchMove.Type = Enum.InputBindingType.Scriptable
			touchMove.Parent = moveAction
			moveAction.Parent = context
		end
		context.Parent = parent
		table.insert(contexts, { ctx = context, when = spec.when })
	end
end

local function round(parent, name, size, transparency)
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Size = UDim2.fromOffset(size, size)
	f.BackgroundColor3 = Color3.fromRGB(245, 235, 215)
	f.BackgroundTransparency = transparency
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = f
	f.Visible = false
	f.Parent = parent
	return f
end

local function buildTouch()
	local gui = Instance.new("ScreenGui")
	gui.Name = "TouchControls"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -1 -- HUD buttons stay on top
	gui.Enabled = false

	-- floating stick: a touch that starts in this area drives TT_Move through a Scriptable binding
	local area = Instance.new("Frame")
	area.Name = "StickArea"
	area.Active = true -- keeps the default touch camera from using these touches
	area.BackgroundTransparency = 1
	area.AnchorPoint = Vector2.new(0, 1)
	area.Position = UDim2.fromScale(0, 1)
	area.Size = UDim2.fromScale(0.42, 0.62)
	area.Parent = gui
	local RADIUS = 52
	local ring = round(area, "Ring", RADIUS * 2, 0.75)
	local knob = round(area, "Knob", 50, 0.35)
	local finger, origin

	stickReset = function()
		finger = nil
		ring.Visible, knob.Visible = false, false
		touchMove:Fire(Vector2.zero)
	end
	area.InputBegan:Connect(function(io)
		if io.UserInputType ~= Enum.UserInputType.Touch or finger or io.UserInputState ~= Enum.UserInputState.Begin then return end
		finger = io
		origin = Vector2.new(io.Position.X, io.Position.Y)
		local p = origin - area.AbsolutePosition
		ring.Position, knob.Position = UDim2.fromOffset(p.X, p.Y), UDim2.fromOffset(p.X, p.Y)
		ring.Visible, knob.Visible = true, true
	end)
	UserInputService.InputChanged:Connect(function(io)
		if io ~= finger then return end
		local d = Vector2.new(io.Position.X, io.Position.Y) - origin
		if d.Magnitude > RADIUS then d = d.Unit * RADIUS end
		local p = origin + d - area.AbsolutePosition
		knob.Position = UDim2.fromOffset(p.X, p.Y)
		touchMove:Fire(Vector2.new(d.X, -d.Y) / RADIUS)
	end)
	UserInputService.InputEnded:Connect(function(io)
		if io == finger then stickReset() end
	end)

	local pad = Instance.new("Frame")
	pad.Name = "Buttons"
	pad.BackgroundTransparency = 1
	pad.AnchorPoint = Vector2.new(1, 1)
	pad.Position = UDim2.new(1, -12, 1, -12)
	pad.Size = UDim2.fromOffset(210, 210)
	pad.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = pad
	local function rescale()
		local s = gui.AbsoluteSize
		scale.Scale = math.clamp(math.min(s.X, s.Y) / 400, 0.85, 1.5)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(rescale)
	rescale()

	for _, b in {
		{ "Jump", "점프", 92, 160, 150 },
		{ "Slide", "미끄럼", 72, 62, 170 },
		{ "Dash", "대시", 72, 150, 52 },
	} do
		local btn = Instance.new("TextButton")
		btn.Name = b[1]
		btn.Text = b[2]
		btn.AnchorPoint = Vector2.new(0.5, 0.5)
		btn.Size = UDim2.fromOffset(b[3], b[3])
		btn.Position = UDim2.fromOffset(b[4], b[5])
		btn.BackgroundColor3 = Color3.fromRGB(40, 36, 32)
		btn.BackgroundTransparency = 0.35
		btn.TextColor3 = Color3.fromRGB(255, 240, 215)
		btn.TextSize = 18
		btn.Font = Enum.Font.GothamBold
		btn.Selectable = false
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = btn
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Color = Color3.fromRGB(230, 170, 70)
		stroke.Thickness = 2
		stroke.Parent = btn
		btn.Parent = pad
		local binding = Instance.new("InputBinding")
		binding.Name = "Touch"
		binding.UIButton = btn
		binding.Parent = actions[b[1]][1]
	end

	touchGui = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

-- stick / WASD: x right, y forward, length 0..1. Zero while a menu is open or the player types.
function Input.getMove(): Vector2
	if not moveAction or not playContext.Enabled then return Vector2.zero end
	local v = moveAction:GetState()
	local m = v.Magnitude
	if m < PAD_DEADZONE then return Vector2.zero end
	return if m > 1 then v / m else v
end

function Input.isDown(name: string): boolean
	local list = actions[name]
	if not list then return false end
	for _, a in list do
		if a.Parent.Enabled and a:GetState() == true then return true end
	end
	return false
end

function Input.isMenuOpen(): boolean return menuOpen end
function Input.isTyping(): boolean return typing end

-- key label for prompts on the current device ("" on touch)
function Input.getPrompt(name: string): string
	if isTouch() then return "" end
	for _, a in actions[name] or {} do
		local b = a.PreferredBinding
		if b and b.KeyCode ~= K.None then
			if b.DisplayName ~= "" then return b.DisplayName end
			local text = UserInputService:GetStringForKeyCode(b.KeyCode)
			return if text ~= "" then text else b.KeyCode.Name
		end
	end
	return ""
end

function Input.init(ctx)
	Bus = ctx.Bus
	buildContexts()
	refresh()
	Bus.on("MenuOpen", function(open)
		menuOpen = open == true
		refresh()
	end)
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refresh)
	GuiService:GetPropertyChangedSignal("SelectedObject"):Connect(refresh)
	UserInputService.TextBoxFocused:Connect(function() typing = true; refresh() end)
	UserInputService.TextBoxFocusReleased:Connect(function() typing = false; refresh() end)
end

function Input.start()
	buildTouch()
	refresh()
end

return Input
