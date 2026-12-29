--!nonstrict
-- "Lv.N name" billboards above player heads, with a downed marker in runs (owner: UI / POLISH).
-- Cosmetics (contract 14): title line and name colour from the `Cosmetics` attribute, VIP tag from `Vip`.
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new

local Nameplates = {}
local plates = {} -- [Player] = view
local folder
local shop -- Defs.Shop.byId, {} when the module is missing

-- raw JSON -> { title = style?, nameColor = style? }. Bad JSON and unknown ids simply give no style.
function Nameplates.styles(raw, shared)
	if not shop then
		local ok, defs = pcall(function() return require(shared.Defs.Shop) end)
		shop = ok and type(defs) == "table" and type(defs.byId) == "table" and defs.byId or {}
	end
	local out = {}
	if type(raw) ~= "string" or raw == "" then return out end
	local ok, worn = pcall(HttpService.JSONDecode, HttpService, raw)
	if not ok or type(worn) ~= "table" then return out end
	for _, key in { "title", "nameColor" } do
		local item = type(worn[key]) == "string" and shop[worn[key]]
		local style = item and item.style
		if type(style) == "table" and typeof(style.color) == "Color3" then out[key] = style end
	end
	if out.title and type(out.title.text) ~= "string" then out.title = nil end
	return out
end

-- Pure: builds one billboard. view.set(level, name, downed, revive), view.dress(styles, vip)
function Nameplates.build(parent)
	local gui = new("BillboardGui", {
		Name = "TT_Nameplate", ResetOnSpawn = false, Size = UDim2.fromOffset(320, 84), StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0),
		MaxDistance = 140, LightInfluence = 0, Active = false, Enabled = false, Parent = parent,
	})
	local down = new("TextLabel", {
		Text = "쓰러짐", FontFace = Kit.FONT_HEAVY, TextSize = 17, TextColor3 = C.text, BackgroundColor3 = C.red,
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.fromOffset(110, 26), Visible = false, Parent = gui,
	}, { Kit.corner(4) })
	local title = Kit.text({
		size = 16, heavy = true, Visible = false, BackgroundColor3 = C.ink, BackgroundTransparency = 0.25, AutomaticSize = Enum.AutomaticSize.X,
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -31), Size = UDim2.fromOffset(0, 22), Parent = gui,
	})
	Kit.corner(4).Parent = title
	Kit.pad(8, 0).Parent = title
	local row = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 28), Parent = gui,
	}, { Kit.list(true, 6, Enum.HorizontalAlignment.Center, Enum.VerticalAlignment.Center) })
	local chip = new("TextLabel", {
		FontFace = Kit.FONT_HEAVY, TextSize = 16, TextColor3 = C.orange, BackgroundColor3 = C.ink, BackgroundTransparency = 0.15,
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), LayoutOrder = 1, Parent = row,
	}, { Kit.corner(4), Kit.pad(6, 0) })
	local vipTag = new("TextLabel", {
		Text = "VIP", FontFace = Kit.FONT_HEAVY, TextSize = 15, TextColor3 = C.ink, BackgroundColor3 = C.gold, Visible = false,
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), LayoutOrder = 2, Parent = row,
	}, { Kit.corner(4), Kit.pad(6, 0) })
	-- shown only to that player's friends (attribute TT_Friend, set by the Social controller)
	local friendTag = new("TextLabel", {
		Name = "Friend", Text = "친구", FontFace = Kit.FONT_HEAVY, TextSize = 15, TextColor3 = C.ink, BackgroundColor3 = C.teal, Visible = false,
		AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), LayoutOrder = 2, Parent = row,
	}, { Kit.corner(4), Kit.pad(6, 0) })
	-- a dark chip keeps every cosmetic colour readable over the world
	local label = Kit.text({
		size = 19, heavy = true, BackgroundColor3 = C.ink, BackgroundTransparency = 0.25, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 26), LayoutOrder = 3, Parent = row,
		AutoLocalize = false, -- a player's name is never translated
	})
	Kit.corner(4).Parent = label
	Kit.pad(7, 0).Parent = label
	local weight = label:FindFirstChildOfClass("UIStroke")
	local gradient, gradient2
	local view = { gui = gui }
	function view.friend(on) friendTag.Visible = on end
	function view.dress(styles, vip)
		vipTag.Visible = vip == true
		title.Visible = styles.title ~= nil
		if styles.title then
			Kit.setText(title, styles.title.text)
			title.TextColor3 = styles.title.color
		end
		local nc = styles.nameColor
		if gradient then gradient:Destroy() gradient2:Destroy() gradient, gradient2 = nil, nil end
		if nc and typeof(nc.color2) == "Color3" then
			label.TextColor3 = Color3.new(1, 1, 1)
			gradient = new("UIGradient", { Rotation = 90, Color = ColorSequence.new(nc.color, nc.color2), Parent = label })
			gradient2 = gradient:Clone()
			gradient2.Parent = weight
		else
			label.TextColor3 = nc and nc.color or C.text
		end
	end
	function view.set(level, name, downed, revive)
		Kit.setText(chip, ("Lv.%d"):format(level))
		Kit.setText(label, name)
		down.Visible = downed
		if downed then
			local helped = revive > 0
			Kit.setText(down, helped and ("부활 %d%%"):format(math.floor(revive * 100)) or "쓰러짐")
			down.BackgroundColor3 = helped and C.teal or C.red
			down.TextColor3 = helped and C.ink or C.text
		end
		gui.AlwaysOnTop = downed
		gui.MaxDistance = downed and 600 or 140
	end
	return view
end

local shared
local function update(player)
	local char = player.Character
	local head = char and (char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart"))
	local view = plates[player]
	if not head then
		if view then view.gui.Enabled = false end
		return
	end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		if hum.DisplayDistanceType ~= Enum.HumanoidDisplayDistanceType.None then hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end
		if hum.HealthDisplayType ~= Enum.HumanoidHealthDisplayType.AlwaysOff then hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff end
	end
	if not view then
		view = Nameplates.build(folder)
		plates[player] = view
	end
	if view.gui.Adornee ~= head then view.gui.Adornee = head end
	local inRun = (player:GetAttribute("RunId") or 0) ~= 0
	-- our own plate would only block the view during a run
	view.gui.Enabled = not (inRun and player == Players.LocalPlayer)
	local raw, vip = player:GetAttribute("Cosmetics"), player:GetAttribute("Vip") == true
	if not view.dressed or view.raw ~= raw or view.vip ~= vip then
		view.dressed, view.raw, view.vip = true, raw, vip
		view.dress(Nameplates.styles(raw, shared), vip)
	end
	view.friend(player:GetAttribute("TT_Friend") == true)
	view.set(tonumber(player:GetAttribute("AccountLevel")) or 1, player.DisplayName, inRun and player:GetAttribute("Downed") == true, tonumber(player:GetAttribute("ReviveProgress")) or 0)
end

function Nameplates.init(ctx)
	shared = ctx.Shared
	folder = new("Folder", { Name = "TT_Nameplates", Parent = Players.LocalPlayer:WaitForChild("PlayerGui") })
	Players.PlayerRemoving:Connect(function(p)
		if plates[p] then
			plates[p].gui:Destroy()
			plates[p] = nil
		end
	end)
end

-- Characters and heads stream in and out, so a slow reconcile beats a pile of connections.
function Nameplates.start()
	while true do
		for _, p in Players:GetPlayers() do
			local ok, err = pcall(update, p)
			if not ok then warn("[Nameplates] " .. tostring(err)); task.wait(2) end
		end
		task.wait(0.25)
	end
end

return Nameplates
