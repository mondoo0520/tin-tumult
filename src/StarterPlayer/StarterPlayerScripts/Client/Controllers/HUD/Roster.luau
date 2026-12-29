--!nonstrict
-- Lobby roster (owner: POLISH): our replacement for the stock player list. Tab or a tap on the header folds it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(script.Parent:WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new

local Roster = {}
local WIDTH, ROW = 196, 34
local MAX_ROWS = 12
local PARTY_COLORS = { C.orange, C.violet, C.green, C.gold, C.red, C.teal } -- one per Roblox party in this server

-- Pure: view.set({ { key, userId, name, level, tag?, tagColor?, me?, mark?, party? } }), view.fold(on), view.canInvite(on)
function Roster.build(root, onToggle, onInvite)
	local view = { folded = false }
	local box = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 6), Size = UDim2.fromOffset(WIDTH, 400), Parent = root, -- the lobby strip sits above, in the top bar row
	})
	local head = new("TextButton", { Text = "", AutoButtonColor = false, Selectable = false, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 44), Parent = box }) -- taller than the plate: a finger-sized target
	local bar = Kit.plate({ BackgroundColor3 = C.rust, Size = UDim2.new(1, 0, 0, 26), flat = true, Parent = head })
	local title = Kit.text({ size = 15, heavy = true, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -70, 1, 0), Parent = bar })
	local cap = Kit.keycap("Tab", bar, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, -1), Size = UDim2.fromOffset(20, 17), TextSize = 11 })
	Kit.onInput(function(mode) cap.Visible = mode == "keys" end)
	head.Activated:Connect(onToggle or function() end)
	local body = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 32), Size = UDim2.new(1, 0, 1, -32), Parent = box }, { Kit.list(false, 4) })

	-- hidden until Roblox says this player can send invites
	local inviteButton = Kit.button({
		text = "친구 초대", size = 15, color = C.teal, LayoutOrder = 0, Size = UDim2.new(1, 0, 0, 28), Visible = false, Parent = body, onClick = onInvite,
	})
	Kit.onInput(function(mode) inviteButton.Size = UDim2.new(1, 0, 0, mode == "touch" and 44 or 28) end)
	function view.canInvite(on) inviteButton.Visible = on end

	local rows = {} -- pooled by index
	local function row(i)
		local r = rows[i]
		if r then return r end
		local f = Kit.plate({ Size = UDim2.new(1, 0, 0, ROW), LayoutOrder = i, flat = true, Parent = body })
		local pic = new("ImageLabel", { BackgroundColor3 = C.plate, Size = UDim2.fromOffset(26, 26), Position = UDim2.fromOffset(4, 4), Parent = f }, { Kit.corner(4), new("UIStroke", { Color = C.ink, Thickness = 1.5 }) })
		local name = Kit.text({ size = 14, AutoLocalize = false, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(36, 1), Size = UDim2.new(1, -42, 0, 17), Parent = f }) -- a player's name is never translated
		local level = Kit.text({ size = 12, heavy = true, TextColor3 = C.orange, Position = UDim2.fromOffset(36, 17), Size = UDim2.fromOffset(60, 15), Parent = f })
		local tag = Kit.text({ size = 12, heavy = true, TextXAlignment = Enum.TextXAlignment.Right, Position = UDim2.new(1, -96, 0, 17), Size = UDim2.fromOffset(90, 15), Parent = f })
		local mark = Kit.text({ size = 12, heavy = true, TextColor3 = C.teal, Position = UDim2.fromOffset(82, 17), Size = UDim2.fromOffset(60, 15), Parent = f })
		local party = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(0, -3, 0, 3), Size = UDim2.new(0, 6, 1, -6), Visible = false, Parent = f }, { Kit.corner(2) })
		r = { frame = f, pic = pic, name = name, level = level, tag = tag, mark = mark, party = party, rim = f:FindFirstChildOfClass("UIStroke") }
		rows[i] = r
		return r
	end
	function view.set(list)
		Kit.setText(title, ("출근자 %d명"):format(#list))
		for i = 1, math.max(math.min(#list, MAX_ROWS), #rows) do
			local p, r = list[i], row(i)
			local on = p ~= nil and i <= MAX_ROWS
			r.frame.Visible = on
			if on then
				if r.userId ~= p.userId then
					r.userId = p.userId
					r.pic.Image = Kit.headshot(p.userId)
				end
				Kit.setText(r.name, p.name)
				Kit.setText(r.level, "Lv." .. p.level)
				Kit.setText(r.tag, p.tag or "")
				r.tag.TextColor3 = p.tagColor or C.dim
				Kit.setText(r.mark, p.mark or "")
				r.party.Visible = p.party ~= nil
				if p.party then r.party.BackgroundColor3 = PARTY_COLORS[(p.party - 1) % #PARTY_COLORS + 1] end
				r.rim.Color = p.me and C.orange or C.ink
			end
		end
	end
	function view.fold(on)
		view.folded = on
		body.Visible = not on
		if not on then Kit.slide(body, 40, 0, 0.2) end
	end
	return view
end

----------------------------------------------------------------- controller
local gui, view
local order = {}
local function partyOf(p): number? -- "P3" -> 3 (attribute Party, written by the server)
	return tonumber(string.match(tostring(p:GetAttribute("Party") or ""), "^P(%d+)$"))
end

local partySize = {}
function Roster.collect(list, me)
	table.clear(order)
	table.clear(partySize)
	for _, p in list do
		local n = partyOf(p)
		if n then partySize[n] = (partySize[n] or 0) + 1 end
	end
	local mine = partyOf(me)
	for _, p in list do
		local party = partyOf(p)
		if party and partySize[party] < 2 then party = nil end -- the rest of that party is elsewhere
		local marks = {}
		if p:GetAttribute("TT_Friend") == true then table.insert(marks, "친구") end
		if party and party == mine then table.insert(marks, "파티") end
		local inRun = (p:GetAttribute("RunId") or 0) ~= 0
		local tag, color
		if inRun then tag, color = "작업 중", C.red
		elseif p:GetAttribute("Afk") == true then tag, color = "쉬는 중", C.teal
		elseif p:GetAttribute("Vip") == true then tag, color = "VIP", C.gold end
		table.insert(order, {
			userId = p.UserId, name = p.DisplayName, level = tonumber(p:GetAttribute("AccountLevel")) or 1,
			tag = tag, tagColor = color, me = p == me, mark = table.concat(marks, "·"), party = party,
			group = party and (party == mine and 0 or party) or math.huge, -- own party first, then the others
		})
	end
	table.sort(order, function(a, b)
		if a.me ~= b.me then return a.me end
		if a.group ~= b.group then return a.group < b.group end
		if a.level ~= b.level then return a.level > b.level end
		return a.userId < b.userId
	end)
	return order
end

local function toggle()
	if not gui.Enabled then return end
	view.fold(not view.folded)
	if Kit.bus then Kit.bus.fire("Sfx", "ui_click") end
end

local function bindTab()
	local parent = ReplicatedStorage:FindFirstChild("Inputs")
	if not parent then
		parent = new("Folder", { Name = "Inputs", Parent = ReplicatedStorage })
	end
	local context = new("InputContext", { Name = "TT_Roster", Priority = 1800, Sink = false })
	local action = new("InputAction", { Name = "TT_RosterToggle", Type = Enum.InputActionType.Bool, Parent = context })
	new("InputBinding", { Name = "Tab", KeyCode = Enum.KeyCode.Tab, Parent = action })
	action.Pressed:Connect(toggle)
	context.Parent = parent
end

function Roster.init()
	local root
	gui, root = Kit.screen("TT_Roster", 9)
	view = Roster.build(root, toggle, function() if Kit.bus then Kit.bus.fire("InviteFriends") end end)
	view.fold(Kit.input() == "touch") -- a phone has no room to spare
	pcall(bindTab)
end

function Roster.start()
	local player = Players.LocalPlayer
	local function mode() gui.Enabled = (player:GetAttribute("RunId") or 0) == 0 end
	player:GetAttributeChangedSignal("RunId"):Connect(mode)
	mode()
	while true do
		if gui.Enabled then
			local ok, err = pcall(function()
				view.canInvite(player:GetAttribute("TT_CanInvite") == true) -- set by the Social controller
				view.set(Roster.collect(Players:GetPlayers(), player))
			end)
			if not ok then warn("[Roster] " .. tostring(err)); task.wait(5) end
		end
		task.wait(1)
	end
end

return Roster
