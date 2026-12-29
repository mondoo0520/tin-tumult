--!nonstrict
-- BossEdge (owner: RENDER): while a boss winds up and its warning spike is off the screen, the same spike
-- (magenta, black ball at the tail) sits near the screen edge and points at it. Reads EnemyRender.bossWarnings().
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local BossEdge = {}

local MAX = 2
-- share of the screen kept free on each side: the HUD owns the top and the bottom
local SIDE, TOP, BOTTOM = 0.07, 0.31, 0.26
local HOT, DARK = Color3.fromRGB(255, 25, 105), Color3.fromRGB(38, 0, 20) -- FxRender.Styles HOT, DARK

local ctx, gui, conn
local marks = {}
local calm = false

-- rel: the target in camera space (x right, y up, -z ahead). Returns screen x, y and the rotation of an arrow drawn
-- pointing up. A target behind the camera pulls the arrow to the bottom edge.
function BossEdge.place(rel: Vector3, w: number, h: number): (number, number, number)
	local dx, dy = rel.X, -rel.Y + math.max(rel.Z, 0)
	if math.abs(dx) + math.abs(dy) < 1e-3 then dy = 1 end
	local x0, x1, y0, y1 = w * SIDE, w * (1 - SIDE), h * TOP, h * (1 - BOTTOM)
	local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
	local kx = if dx == 0 then math.huge else (x1 - cx) / math.abs(dx)
	local ky = if dy == 0 then math.huge else (y1 - cy) / math.abs(dy)
	local k = math.min(kx, ky)
	return cx + dx * k, cy + dy * k, math.deg(math.atan2(dx, -dy))
end

local function piece(view, ballShape, size, color, y, z)
	local p = Instance.new("Part")
	p.Anchored, p.Size, p.Color, p.Material = true, size, color, Enum.Material.SmoothPlastic
	p.CFrame = CFrame.new(0, y, z)
	if ballShape then
		p.Shape = Enum.PartType.Ball
	else -- stretched ball, like the spike in the world
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
	end
	p.Parent = view
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "BossEdge"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = -2 -- under the HUD and every menu
	gui.ScreenInsets = Enum.ScreenInsets.None -- same space as WorldToViewportPoint
	gui.Enabled = false
	for i = 1, MAX do
		local view = Instance.new("ViewportFrame")
		view.BackgroundTransparency = 1
		view.AnchorPoint = Vector2.new(0.5, 0.5)
		view.Size = UDim2.fromScale(0.17, 0.17)
		view.SizeConstraint = Enum.SizeConstraint.RelativeYY
		view.Ambient, view.LightColor = Color3.new(1, 1, 1), Color3.new(0, 0, 0) -- flat colour, no shading
		view.Visible = false
		local cam = Instance.new("Camera")
		cam.FieldOfView = 20
		cam.CFrame = CFrame.lookAt(Vector3.new(0, 0, 16), Vector3.zero)
		cam.Parent = view
		view.CurrentCamera = cam
		piece(view, false, Vector3.new(1.7, 4.5, 0.4), DARK, 0.3, -1) -- black outline
		piece(view, false, Vector3.new(1.2, 3.8, 0.4), HOT, 0.4, 0)
		piece(view, true, Vector3.new(1.3, 1.3, 1.3), DARK, -1.7, 1)
		local scale = Instance.new("UIScale")
		scale.Parent = view
		view.Parent = gui
		marks[i] = { view = view, scale = scale }
	end
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function step()
	local list = ctx.EnemyRender.bossWarnings()
	local camera = workspace.CurrentCamera
	local shown = 0
	if camera and list.n > 0 then
		local size = camera.ViewportSize
		for i = 1, list.n do
			if shown >= MAX then break end
			local pos = list.pos[i]
			local _, onScreen = camera:WorldToViewportPoint(pos)
			if not onScreen then
				shown += 1
				local m = marks[shown]
				local x, y, turn = BossEdge.place(camera.CFrame:PointToObjectSpace(pos), size.X, size.Y)
				m.view.Position = UDim2.fromOffset(x, y)
				m.view.Rotation = turn
				m.scale.Scale = if calm then 1 else 1 + 0.12 * math.sin(os.clock() * 12)
			end
		end
	end
	for i = 1, MAX do
		local on = i <= shown
		if marks[i].view.Visible ~= on then marks[i].view.Visible = on end
	end
	if gui.Enabled ~= (shown > 0) then gui.Enabled = shown > 0 end
end

local function stop()
	if conn then conn:Disconnect() conn = nil end
	if gui then gui.Enabled = false end
end

function BossEdge.init(c)
	ctx = c
	ctx.Bus.on("SettingChanged", function(id, value)
		if id == "flash" then calm = value == "less" end
	end)
	ctx.Bus.on("RunStarted", function()
		stop()
		if not gui then build() end
		conn = RunService.PreRender:Connect(step)
	end)
	ctx.Bus.on("RunStopped", stop)
end

return BossEdge
