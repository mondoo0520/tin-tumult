--!nonstrict
-- Draws the leaderboards on the lobby wall parts (owner: UI). Client-only SurfaceGuis in PlayerGui.
local Players = game:GetService("Players")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local XRIGHT, XCENTER = Enum.TextXAlignment.Right, Enum.TextXAlignment.Center

local Boards = {}
local ctx

local PAGE_SECONDS = 7
local ROWS = 10
local HEIGHT = 900 -- canvas units
local MODE = { Solo = "솔로", Coop = "협동" }
local METRIC = { Time = "오래 버티기", Kills = "많이 부수기", Score = "최고 점수" }
local RANGE = { All = "전체", Week = "이번 주", Friends = "친구" }
local MEDAL = { C.gold, Color3.fromRGB(205, 213, 222), Color3.fromRGB(214, 138, 84) }

local function format(metric, value)
	return metric == "Time" and Kit.time(value) or Kit.num(value)
end

-- A real name stays as it is; only the server's stand-ins for a missing name are translated.
local function shownName(name): string
	if type(name) ~= "string" then return Kit.translate("플레이어") end
	if name == "이름 모를 고물상" or name:match("^시험 고물상 %d+$") then return Kit.translate(name) end
	return name
end

-- Pure: fills `parent` (size known through aspect) and returns view.show(mode, metric, range, entries, localUserId)
function Boards.build(parent)
	local bg = new("Frame", { BackgroundColor3 = C.ink, Size = UDim2.fromScale(1, 1), Parent = parent })
	Kit.hazard({ Size = UDim2.new(1, 0, 0, 18), Parent = bg })
	Kit.hazard({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 18), Parent = bg })
	local head = Kit.icon("crown", 84, bg)
	head.Position = UDim2.fromOffset(44, 34)
	local title = Kit.text({ size = 70, heavy = true, TextColor3 = C.orange, TextScaled = true, Position = UDim2.fromOffset(146, 32), Size = UDim2.new(1, -440, 0, 92), Parent = bg })
	new("UITextSizeConstraint", { MaxTextSize = 70, MinTextSize = 30, Parent = title })
	local range = Kit.sticker({
		size = 44, color = C.teal, Rotation = 3, AutomaticSize = Enum.AutomaticSize.None, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -46, 0, 42), Size = UDim2.fromOffset(230, 70), Parent = bg,
	})
	local empty = Kit.text({ Text = "아직 기록이 없다. 첫 자리를 노려 보자!", size = 50, TextColor3 = C.dim, TextXAlignment = XCENTER, Position = UDim2.fromOffset(0, 140), Size = UDim2.new(1, 0, 1, -170), Parent = bg })
	local list = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(40, 140), Size = UDim2.new(1, -80, 1, -170), Parent = bg }, { Kit.list(false, 6) })
	local rows = {}
	for i = 1, ROWS do
		local f = new("Frame", { BackgroundColor3 = C.steel, Size = UDim2.new(1, 0, 1 / ROWS, -6), LayoutOrder = i, Visible = false, Parent = list }, { Kit.corner(8) })
		local stroke = new("UIStroke", { Color = C.orange, Thickness = 4, Enabled = false, Parent = f })
		new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(190, 176, 168)), Parent = f })
		-- the first three get a medal: a coin with a dark rim behind the number
		local disc = MEDAL[i] and new("Frame", {
			BackgroundColor3 = MEDAL[i], AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0, 55, 0.5, 0), Size = UDim2.new(1, -10, 1, -10),
			SizeConstraint = Enum.SizeConstraint.RelativeYY, Parent = f,
		}, { new("UICorner", { CornerRadius = UDim.new(0.5, 0) }), new("UIStroke", { Color = C.ink, Thickness = 4 }) }) or nil
		local crown
		if i == 1 then
			crown = Kit.icon("crown", 50, f)
			crown.AnchorPoint, crown.Position = Vector2.new(1, 0.5), UDim2.new(1, -350, 0.5, 0)
		end
		local rank = Kit.text({ size = 44, heavy = true, TextXAlignment = XCENTER, Size = UDim2.new(0, 110, 1, 0), Parent = f })
		local pic = new("ImageLabel", { BackgroundColor3 = C.plate, Position = UDim2.new(0, 116, 0, 5), Size = UDim2.new(1, 0, 1, -10), SizeConstraint = Enum.SizeConstraint.RelativeYY, Parent = f }, { Kit.corner(8) })
		local name = Kit.text({ size = 42, AutoLocalize = false, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(200, 0), Size = UDim2.new(1, -610, 1, 0), Parent = f })
		local value = Kit.text({ size = 46, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.new(1, -340, 0, 0), Size = UDim2.new(0, 316, 1, 0), Parent = f })
		rows[i] = { frame = f, stroke = stroke, rank = rank, disc = disc, crown = crown, pic = pic, name = name, value = value }
	end

	local view = {}
	function view.show(mode, metric, rangeKey, entries, me)
		title.Text = ("%s %s"):format(MODE[mode] or "", METRIC[metric] or metric)
		range.Text = RANGE[rangeKey] or rangeKey
		entries = type(entries) == "table" and entries or {}
		empty.Visible = #entries == 0
		-- keep the local player on the board when they are ranked below the visible rows
		local mine
		for i, e in entries do
			if e.userId == me then mine = i break end
		end
		for i, r in rows do
			local e = entries[i]
			if i == ROWS and mine and mine > ROWS then e = entries[mine] end
			r.frame.Visible = e ~= nil
			if e then
				local rank = tonumber(e.rank) or i
				local self = e.userId == me
				r.rank.Text = tostring(rank)
				local medal = MEDAL[rank]
				if r.disc then r.disc.Visible = medal ~= nil end
				if r.disc and medal then r.disc.BackgroundColor3 = medal end
				if r.crown then r.crown.Visible = rank == 1 end
				r.rank.TextColor3 = r.disc and medal and C.ink or medal or C.dim
				r.name.Text = shownName(e.name) .. (self and Kit.translate("  (나)") or "")
				r.name.TextColor3 = self and C.orange or C.text
				r.value.Text = format(metric, e.value)
				r.value.TextColor3 = medal or C.text
				r.stroke.Enabled = self
				r.frame.BackgroundColor3 = self and Color3.fromRGB(112, 66, 30) or medal and C.steel:Lerp(medal, 0.22) or i % 2 == 0 and C.steel or C.plate
				local image = Kit.headshot(tonumber(e.userId) or 1)
				if r.pic.Image ~= image then r.pic.Image = image end
			end
		end
	end
	return view
end

-- Canvas in the part's face proportions, so nothing is stretched.
function Boards.canvasSize(part)
	local face = part:GetAttribute("BoardFace")
	local ok, normal = pcall(function() return Enum.NormalId[face] end)
	normal = ok and normal or Enum.NormalId.Front
	local s = part.Size
	local w, h = s.X, s.Y
	if normal == Enum.NormalId.Left or normal == Enum.NormalId.Right then w = s.Z
	elseif normal == Enum.NormalId.Top or normal == Enum.NormalId.Bottom then h = s.Z end
	return Vector2.new(math.clamp(math.round(HEIGHT * w / math.max(h, 0.1)), 900, 2000), HEIGHT), normal
end

----------------------------------------------------------------- controller
local data = {}
local mounted = {} -- [part] = { gui, view }
local pages, page = {}, 1
local friendsPage = false

local function draw(part)
	local m = mounted[part]
	local mode = part:GetAttribute("BoardMode") == "Coop" and "Coop" or "Solo"
	local pg = pages[page]
	local board = data[("%s_%s_%s"):format(mode, pg[1], pg[2])]
	m.view.show(mode, pg[1], pg[2], type(board) == "table" and board.entries, Players.LocalPlayer.UserId)
end

local function mount(part)
	if mounted[part] or not part:IsA("BasePart") then return end
	local size, face = Boards.canvasSize(part)
	local gui = new("SurfaceGui", {
		Name = "TT_Board_" .. part.Name, ResetOnSpawn = false, Adornee = part, Face = face, CanvasSize = size,
		SizingMode = Enum.SurfaceGuiSizingMode.FixedSize, LightInfluence = 0, MaxDistance = 260, Active = false,
		ClipsDescendants = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	mounted[part] = { gui = gui, view = Boards.build(gui) }
	draw(part)
end

local function unmount(part)
	local m = mounted[part]
	if m then
		mounted[part] = nil
		m.gui:Destroy()
	end
end

-- Streaming may add or drop the folder and the parts at any time; reconciling is simpler than chasing events.
local function sync()
	local lobby = workspace:FindFirstChild("Lobby")
	local folder = lobby and lobby:FindFirstChild("Boards")
	for part in table.clone(mounted) do
		if not folder or part.Parent ~= folder then unmount(part) end
	end
	if folder then
		for _, part in folder:GetChildren() do mount(part) end
	end
end

function Boards.init(c)
	ctx = c
	for _, range in ctx.Config.BOARDS.RANGES do
		for _, metric in ctx.Config.BOARDS.METRICS do table.insert(pages, { metric, range }) end
	end
	ctx.Net.on("BoardData", function(boards)
		if type(boards) ~= "table" then return end
		for key, b in boards do data[key] = b end
		if not friendsPage and data.Solo_Score_Friends then -- sent by Server.Systems.Social only when there is something to show
			friendsPage = true
			table.insert(pages, { "Score", "Friends" })
		end
		for part in mounted do draw(part) end
	end)
end

function Boards.start()
	ctx.Net.send("RequestBoards")
	local nextPage, asked = os.clock() + PAGE_SECONDS, os.clock()
	while true do
		sync()
		local now = os.clock()
		if now >= nextPage then
			nextPage = now + PAGE_SECONDS
			page = page % #pages + 1
			for part in mounted do draw(part) end
		end
		if next(data) == nil and now - asked > 10 then
			asked = now
			ctx.Net.send("RequestBoards")
		end
		task.wait(1)
	end
end

return Boards
