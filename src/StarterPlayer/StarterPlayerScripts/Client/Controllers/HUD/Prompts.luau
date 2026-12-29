--!nonstrict
-- Draws every ProximityPrompt ourselves (owner: POLISH): key cap, object line, action line, hold bar.
-- Prompts are created by the server without a style, so each one is switched to Custom on this client as it appears.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")

local Kit = require(script.Parent:WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new

local Prompts = {}
local HEIGHT = 62

local PAD = {
	[Enum.KeyCode.ButtonA] = "A", [Enum.KeyCode.ButtonB] = "B", [Enum.KeyCode.ButtonX] = "X", [Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonL1] = "LB", [Enum.KeyCode.ButtonR1] = "RB", [Enum.KeyCode.ButtonL2] = "LT", [Enum.KeyCode.ButtonR2] = "RT",
}
local function keyText(prompt, inputType)
	if inputType == Enum.ProximityPromptInputType.Touch then return "터치" end
	if inputType == Enum.ProximityPromptInputType.Gamepad then return PAD[prompt.GamepadKeyCode] or prompt.GamepadKeyCode.Name end
	local ok, s = pcall(UserInputService.GetStringForKeyCode, UserInputService, prompt.KeyboardKeyCode)
	if ok and s ~= "" and s ~= " " then return s:upper() end
	return prompt.KeyboardKeyCode.Name
end

-- Pure: builds one prompt under `parent` (a BillboardGui or any frame). view.set(object, action), view.hold(on, seconds), view.done()
function Prompts.build(parent, key: string)
	local box = new("TextButton", {
		Name = "Prompt", Text = "", AutoButtonColor = false, Selectable = false, BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(200, HEIGHT), Parent = parent,
	}, { new("UIScale") })
	local plate = Kit.plate({ Size = UDim2.new(1, -30, 1, 0), Position = UDim2.fromOffset(30, 0), Parent = box })
	local cap = Kit.keycap(key, box, {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 32, 0.5, -2), Size = UDim2.fromOffset(46, 46), TextSize = #key > 3 and 17 or 24, ZIndex = 3,
	})
	local object = Kit.text({ size = 16, TextColor3 = C.dim, Position = UDim2.fromOffset(36, 6), Size = UDim2.new(1, -48, 0, 20), Parent = plate })
	local action = Kit.text({ size = 23, heavy = true, Position = UDim2.fromOffset(36, 24), Size = UDim2.new(1, -48, 0, 28), Parent = plate })
	local track = new("Frame", { BackgroundColor3 = C.ink, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 34, 1, -5), Size = UDim2.new(1, -44, 0, 6), Visible = false, Parent = plate }, { Kit.corner(2) })
	local fill = new("Frame", { BackgroundColor3 = C.orange, Size = UDim2.fromScale(0, 1), Parent = track }, { Kit.corner(2) })

	local function fit()
		local w = math.max(object.Visible and object.TextBounds.X or 0, action.TextBounds.X)
		box.Size = UDim2.fromOffset(math.clamp(w + 86, 150, 520), HEIGHT)
	end
	-- the translated text arrives a frame or more after the source text
	for _, label in { object, action } do label:GetPropertyChangedSignal("TextBounds"):Connect(fit) end

	local view = { button = box, plate = plate }
	function view.set(objectText, actionText, hold)
		local has = objectText ~= nil and objectText ~= ""
		object.Visible = has
		Kit.setText(object, objectText or "")
		Kit.setText(action, actionText or "")
		action.Position = UDim2.fromOffset(36, has and 24 or 15)
		track.Visible = (hold or 0) > 0
		plate.Size = UDim2.new(1, -30, 1, 0)
		fit()
	end
	local tween
	function view.hold(on, seconds)
		if tween then tween:Cancel() end
		tween = Kit.tween(fill, on and math.max(seconds, 0.05) or 0.15, { Size = UDim2.fromScale(on and 1 or 0, 1) }, Enum.EasingStyle.Linear)
		Kit.tween(cap, 0.1, { Position = UDim2.new(0, 32, 0.5, on and 1 or -2) })
	end
	function view.done()
		Kit.flash(plate, C.orange, 0.3)
		Kit.pop(box, 1.12)
	end
	return view
end

----------------------------------------------------------------- controller
local folder
local live = {} -- [prompt] = { gui, conns, view }

local function hide(prompt)
	local e = live[prompt]
	if not e then return end
	live[prompt] = nil
	for _, c in e.conns do c:Disconnect() end
	-- let a running hold end cleanly if the finger or button is still down on our button
	if e.down then pcall(prompt.InputHoldEnd, prompt) end
	e.gui:Destroy()
end

local function show(prompt, inputType)
	hide(prompt)
	if prompt.Style ~= Enum.ProximityPromptStyle.Custom then prompt.Style = Enum.ProximityPromptStyle.Custom end
	local camera = workspace.CurrentCamera
	local k = math.clamp((camera and camera.ViewportSize.Y or 720) / 1080, 0.75, 1.3) -- at least 46 px tall: it is tapped on phones
	local gui = new("BillboardGui", {
		Name = "TT_Prompt", Adornee = prompt.Parent, AlwaysOnTop = true, Active = true, ResetOnSpawn = false, LightInfluence = 0,
		Size = UDim2.fromOffset(560 * k, 90 * k), ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		SizeOffset = Vector2.new(prompt.UIOffset.X / (560 * k), prompt.UIOffset.Y / (90 * k)), Parent = folder,
	})
	local base = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1 / k, 1 / k), Parent = gui }, { new("UIScale", { Scale = k }) })
	local view = Prompts.build(base, keyText(prompt, inputType))
	local e = { gui = gui, view = view, conns = {} }
	live[prompt] = e
	local function text() view.set(prompt.ObjectText, prompt.ActionText, prompt.HoldDuration) end
	text()
	task.defer(function() if live[prompt] == e then text() end end) -- TextBounds is only right once rendered
	Kit.pop(view.button, 0.6)

	local function on(signal, fn) table.insert(e.conns, signal:Connect(fn)) end
	for _, p in { "ObjectText", "ActionText", "HoldDuration" } do
		on(prompt:GetPropertyChangedSignal(p), function() text(); task.defer(function() if live[prompt] == e then text() end end) end)
	end
	on(prompt.PromptButtonHoldBegan, function() view.hold(true, prompt.HoldDuration) end)
	on(prompt.PromptButtonHoldEnded, function() view.hold(false) end)
	on(prompt.Triggered, function() view.done() end)
	on(prompt.Destroying, function() hide(prompt) end)
	-- tap or click on the prompt itself
	local function pointer(io)
		return io.UserInputType == Enum.UserInputType.Touch or io.UserInputType == Enum.UserInputType.MouseButton1
	end
	on(view.button.InputBegan, function(io)
		if pointer(io) and io.UserInputState == Enum.UserInputState.Begin and not e.down then
			e.down = true
			prompt:InputHoldBegin()
		end
	end)
	on(view.button.InputEnded, function(io)
		if pointer(io) and e.down then
			e.down = false
			prompt:InputHoldEnd()
		end
	end)
end

local function restyle(inst)
	if inst:IsA("ProximityPrompt") and inst.Style ~= Enum.ProximityPromptStyle.Custom then
		inst.Style = Enum.ProximityPromptStyle.Custom
	end
end

function Prompts.init(ctx)
	folder = new("Folder", { Name = "TT_Prompts", Parent = Players.LocalPlayer:WaitForChild("PlayerGui") })
	ProximityPromptService.Enabled = true
	ProximityPromptService.PromptShown:Connect(show)
	ProximityPromptService.PromptHidden:Connect(hide)
	-- a prompt behind an open panel must not react to the interact key
	ctx.Bus.on("MenuOpen", function(open) ProximityPromptService.Enabled = not open end)
	-- prompts only live in these two places; watching all of workspace would see every enemy part
	for _, name in { "Lobby", "Arenas" } do
		task.spawn(function()
			local root = workspace:WaitForChild(name, 60)
			if not root then return end
			root.DescendantAdded:Connect(restyle)
			for _, d in root:GetDescendants() do restyle(d) end
		end)
	end
end

return Prompts
