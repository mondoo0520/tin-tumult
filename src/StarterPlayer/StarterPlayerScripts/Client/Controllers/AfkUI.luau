--!nonstrict
-- AFK lounge widget (owner: ATTEND). Shown only while the server says this player is resting (attribute Afk).
-- Not a menu: it takes no input and never frees the mouse.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local HUD = script.Parent:WaitForChild("HUD")
local Kit = require(HUD:WaitForChild("UiKit"))
local Icons = require(HUD:WaitForChild("Icons"))
local C, new = Kit.C, Kit.new
local XCENTER = Enum.TextXAlignment.Center

local AfkUI = {}

local IDLE_KICK = 20 * 60   -- Roblox disconnects after this long without input
local IDLE_FIRST = 120      -- Player.Idled starts firing about this long after the last input
local IDLE_LINE = "20분 동안 아무 입력이 없으면 Roblox가 접속을 끊어요"

-- rates can be fractional with perks (the server carries the fraction over)
local function amount(n): string
	n = tonumber(n) or 0
	if math.abs(n - math.round(n)) < 0.05 then return Kit.num(n) end
	return ("%.1f"):format(n)
end

----------------------------------------------------------------- build
-- Sits low on the screen over the controls hint, clear of chat, player list and touch controls.
function AfkUI.build(root)
	local view = {}
	local p = Kit.plate({
		Name = "AfkWidget", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -42), Size = UDim2.fromOffset(380, 94), -- low on the screen: under the lobby strip it hid the player's own nameplate
		BackgroundTransparency = 0.12, stroke = C.rust, Parent = root,
	})
	view.panel = p
	local stove = Icons.make("stove", 32, p)
	stove.Position = UDim2.fromOffset(9, 9)
	Kit.text({ Text = "난로 쉼터에서 쉬는 중", size = 15, heavy = true, TextColor3 = C.orange, Position = UDim2.fromOffset(50, 5), Size = UDim2.fromOffset(180, 20), Parent = p })
	-- what one payout gives
	local give = new("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 5), Size = UDim2.fromOffset(140, 20), Parent = p,
	}, { Kit.list(true, 5, Enum.HorizontalAlignment.Right, Enum.VerticalAlignment.Center) })
	local function gives(icon, color, order)
		Icons.make(icon, 17, give).LayoutOrder = order
		return Kit.text({ size = 14, heavy = true, TextColor3 = color, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 20), LayoutOrder = order + 1, Parent = give })
	end
	local giveScrap, giveXp = gives("scrap", C.gold, 1), gives("xp", C.teal, 3)
	local bar = Kit.bar({ color = C.orange, size = 12, Position = UDim2.fromOffset(50, 28), Size = UDim2.new(1, -60, 0, 14), Parent = p })

	local function total(icon, color, x)
		local pic = Icons.make(icon, 18, p)
		pic.Position = UDim2.fromOffset(x, 49)
		return Kit.text({ size = 13, heavy = true, TextColor3 = color, Position = UDim2.fromOffset(x + 23, 48), Size = UDim2.fromOffset(155, 20), Parent = p })
	end
	local scrap, xp = total("scrap", C.gold, 12), total("xp", C.teal, 194)
	local idle = Kit.text({ Text = IDLE_LINE, size = 12, TextColor3 = C.dim, TextXAlignment = XCENTER, TextScaled = true, Position = UDim2.fromOffset(10, 71), Size = UDim2.new(1, -20, 0, 17), Parent = p })
	new("UITextSizeConstraint", { MaxTextSize = 12, MinTextSize = 8, Parent = idle })

	local done = false
	-- a = MetaSync.afk
	function view.set(a)
		local scrapDone, xpDone = a.scrap >= a.capScrap, a.xp >= a.capXp
		done = scrapDone and xpDone
		Kit.setText(giveScrap, scrapDone and "끝" or "+" .. amount(a.rateScrap))
		Kit.setText(giveXp, xpDone and "끝" or "+" .. amount(a.rateXp))
		Kit.setText(scrap, ("오늘 고철 %s / %s"):format(Kit.num(a.scrap), Kit.num(a.capScrap)))
		Kit.setText(xp, ("오늘 경험치 %s / %s"):format(Kit.num(a.xp), Kit.num(a.capXp)))
		bar.fill.BackgroundColor3 = done and C.edge or C.orange
	end
	function view.progress(left: number, tick: number)
		if done then
			bar.set(1, "오늘 수당 끝! 내일 다시")
		else
			left = math.clamp(left, 0, tick)
			bar.set(1 - left / tick, left > 0 and "다음 수당까지 " .. Kit.time(math.ceil(left)) or "수당 봉투 챙기는 중")
		end
	end
	-- minutes until Roblox disconnects this idle client, or nil while there is input
	function view.idle(minutes: number?)
		Kit.setText(idle, minutes and ("입력이 없어서 약 %d분 뒤 접속이 끊겨요"):format(minutes) or IDLE_LINE)
		idle.TextColor3 = minutes and C.orange or C.dim
	end
	function view.pop(gotScrap: boolean, gotXp: boolean)
		if gotScrap then Kit.pop(scrap, 1.35) end
		if gotXp then Kit.pop(xp, 1.35) end
	end
	return view
end

----------------------------------------------------------------- controller
local ctx, player, gui, view
local afk            -- last MetaSync.afk
local payAt = 0      -- os.clock() of the next payout
local askAt = 0
local idleSince      -- os.clock() of the last input, known only while Player.Idled keeps firing
local idleHeard = 0

local function refresh()
	local on = afk ~= nil and player:GetAttribute("Afk") == true and (player:GetAttribute("RunId") or 0) == 0
	if on and not gui.Enabled then
		view.progress(payAt - os.clock(), afk.tick)
		Kit.pop(view.panel, 0.85)
	end
	gui.Enabled = on
end

local function onMeta(meta)
	local a = type(meta) == "table" and meta.afk
	if type(a) ~= "table" or type(a.capScrap) ~= "number" then return end
	local before = afk
	afk = a
	payAt = os.clock() + (tonumber(a.nextIn) or 0)
	view.set(a)
	refresh()
	if before and gui.Enabled then
		local s, x = a.scrap > before.scrap, a.xp > before.xp
		if s or x then
			view.pop(s, x)
			ctx.Bus.fire("Sfx", "coin")
		end
	end
end

-- Honest warning only: we show the time left and never touch the input or the disconnect.
local function watchIdle()
	player.Idled:Connect(function(sec)
		local now = os.clock()
		idleHeard = now
		local since = now - math.max(tonumber(sec) or 0, IDLE_FIRST)
		idleSince = idleSince and math.min(idleSince, since) or since
	end)
	UserInputService.InputBegan:Connect(function() idleSince = nil end)
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement then idleSince = nil end
	end)
end

function AfkUI.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	player = Players.LocalPlayer
	local root
	gui, root = Kit.screen("TT_Afk", 11)
	gui.Enabled = false
	view = AfkUI.build(root)
	ctx.Net.on("MetaSync", onMeta)
	player:GetAttributeChangedSignal("Afk"):Connect(refresh)
	player:GetAttributeChangedSignal("RunId"):Connect(refresh)
	watchIdle()
end

function AfkUI.start()
	while true do
		task.wait(0.25)
		local now = os.clock()
		-- the event repeats every 30 s while idle; silence means the player is back
		if idleSince and now - idleHeard > 45 then idleSince = nil end
		if player:GetAttribute("Afk") == true then
			if afk and gui.Enabled then
				view.progress(payAt - now, afk.tick)
				view.idle(idleSince and math.max(1, math.floor((IDLE_KICK - (now - idleSince)) / 60)) or nil)
			end
			-- no data yet, or a payout that never arrived
			if (not afk or now > payAt + 3) and now >= askAt then
				askAt = now + 5
				ctx.Net.send("RequestMeta")
			end
		end
	end
end

return AfkUI
