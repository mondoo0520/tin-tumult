--!nonstrict
-- End-of-run settlement screen (owner: UI / POLISH). Payload: RunEnd in contract section 7; progress may be nil.
-- The reveal is a list of steps { wait, play, final }. Any input jumps to the end: every step has a final state.
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Kit = require(script.Parent:WaitForChild("HUD"):WaitForChild("UiKit"))
local C, new = Kit.C, Kit.new
local XRIGHT, XCENTER = Enum.TextXAlignment.Right, Enum.TextXAlignment.Center

local ResultsUI = {}
local ctx
local charDefs, tierDefs = { byId = {} }, { byId = {} }

local REASON = {
	Wipe = "전원 고철이 됐다", TimeUp = "마감 시간까지 버텼다", Extract = "무사히 퇴근했다",
	Abandon = "작업을 접었다", Left = "중간에 빠져나왔다",
}
-- { caption, icon, field, formatter, newBests key }
local ROWS = {
	{ "버틴 시간", "clock", "time", Kit.time, "Time" },
	{ "내 처치", "skull", "kills", Kit.num, "Kills" },
	{ "팀 처치", "skull", "teamKills", Kit.num },
	{ "런 레벨", "xp", "level", Kit.num },
	{ "준 피해", "clatter_bomb", "damage", Kit.num },
	{ "모은 볼트", "bolt", "bolts", Kit.num },
	{ "잡은 대장", "crown", "bossesKilled", Kit.num },
}

local function sfx(name) if Kit.bus then Kit.bus.fire("Sfx", name) end end
local function mulText(m) return ("×%s"):format(("%.2f"):format(m):gsub("%.?0+$", "")) end

-- Pure: scrap this run would have added with the double-scrap pass; 0 when owned, unknown or cut by a cap.
-- meta = MetaSync from before the payout, so its shop multiplier is the one this run was paid with.
function ResultsUI.missedScrap(payload, meta, shop, scrapFor): number
	local r, p = payload.result, payload.progress
	local item = shop.byId.pass_scrap2
	if not p or not item or type(meta) ~= "table" or type(meta.perks) ~= "table" or (meta.passes or {}).pass_scrap2 then return 0 end
	local now, total = tonumber(meta.perks.scrapMul) or 1, tonumber(p.scrapMul) or 1
	local after = math.min(now * (item.perks.scrapMul or 1), shop.raw.MUL_CAP or 1)
	local ok, base = pcall(scrapFor, r)
	if not ok or after <= now then return 0 end
	-- 4 = Progression's limit on all sources together
	return math.max(0, math.floor(base * math.min(4, total * after / now) + 1e-6) - (tonumber(p.scrapGained) or 0))
end

-- Pure: builds the screen. Returns view.show(payload, instant, missedScrap?), view.skip(), view.setCountdown(sec), view.button
function ResultsUI.build(root, onReturn)
	local view = {}
	Kit.dimmer(root, 0.25)
	local panel = Kit.plate({
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(960, 528), rivets = true, Parent = root,
	})
	view.panel = panel
	Kit.hazard({ Position = UDim2.fromOffset(28, 6), Size = UDim2.new(1, -56, 0, 9), Parent = panel })
	local portrait = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(28, 24), Size = UDim2.fromOffset(74, 74), Parent = panel })
	local title = Kit.text({ size = 42, heavy = true, Position = UDim2.fromOffset(114, 22), Size = UDim2.fromOffset(500, 48), Parent = panel })
	local sub = Kit.text({ size = 19, TextColor3 = C.dim, Position = UDim2.fromOffset(114, 70), Size = UDim2.fromOffset(500, 26), Parent = panel })
	local scoreCap = Kit.text({ Text = "점수", size = 19, heavy = true, TextColor3 = C.dim, TextXAlignment = XRIGHT, Position = UDim2.new(1, -350, 0, 20), Size = UDim2.fromOffset(318, 22), Parent = panel })
	local score = Kit.text({ size = 52, heavy = true, TextColor3 = C.gold, TextXAlignment = XRIGHT, Position = UDim2.new(1, -350, 0, 42), Size = UDim2.fromOffset(318, 54), Parent = panel })
	local scoreStamp = Kit.stamp({ Text = "신기록!", size = 24, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(1, -300, 0, 40), Visible = false, Parent = panel })

	-- difficulty tier and what it pays, right of the title
	local tierTag = Kit.sticker({ size = 18, Rotation = 2, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromOffset(606, 32), Visible = false, Parent = panel })

	-- left: run numbers
	local left = Kit.well({ Position = UDim2.fromOffset(28, 110), Size = UDim2.fromOffset(430, 322), Parent = panel })
	local rows = {}
	for i, def in ROWS do
		local f = new("Frame", { BackgroundColor3 = C.plate, BackgroundTransparency = i % 2 == 0 and 1 or 0.65, Position = UDim2.fromOffset(6, 7 + (i - 1) * 44), Size = UDim2.new(1, -12, 0, 43), Parent = left }, { Kit.corner(4) })
		Kit.icon(def[2], 30, f).Position = UDim2.fromOffset(9, 6)
		Kit.text({ Text = def[1], size = 20, TextColor3 = C.dim, Position = UDim2.fromOffset(50, 0), Size = UDim2.new(0.5, -50, 1, 0), Parent = f })
		local value = Kit.text({ size = 26, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.new(0.4, 0, 0, 0), Size = UDim2.new(0.6, -12, 1, 0), Parent = f })
		local stamp
		if def[5] then
			stamp = Kit.stamp({ Text = "신기록!", size = 18, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.52, 0, 0.5, 0), Visible = false, Parent = f })
		end
		rows[i] = { frame = f, value = value, stamp = stamp, def = def }
	end

	-- right: account progress
	local right = Kit.well({ Position = UDim2.fromOffset(474, 110), Size = UDim2.fromOffset(458, 322), Parent = panel })
	local none = Kit.text({ Text = "이번 런은 계정 기록에 반영되지 않았다", size = 20, TextColor3 = C.dim, TextWrapped = true, TextXAlignment = XCENTER, Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -60, 1, 0), Parent = right })
	local prog = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = right })
	local level = Kit.text({ size = 26, heavy = true, Position = UDim2.fromOffset(18, 10), Size = UDim2.new(0, 230, 0, 36), Parent = prog })
	local gained = Kit.text({ size = 22, heavy = true, TextColor3 = C.orange, TextXAlignment = XRIGHT, Position = UDim2.new(1, -198, 0, 10), Size = UDim2.fromOffset(180, 36), Parent = prog })
	local bar = Kit.bar({ color = C.orange, size = 16, Position = UDim2.fromOffset(18, 50), Size = UDim2.new(1, -36, 0, 26), Parent = prog })
	local scrapRow = Kit.plate({ BackgroundColor3 = C.plate, flat = true, Position = UDim2.fromOffset(14, 88), Size = UDim2.new(1, -28, 0, 54), Parent = prog })
	Kit.icon("scrap", 42, scrapRow).Position = UDim2.fromOffset(8, 6)
	local scrapGain = Kit.text({ size = 24, heavy = true, TextColor3 = C.gold, Position = UDim2.fromOffset(60, 0), Size = UDim2.new(0.5, -60, 1, 0), Parent = scrapRow })
	local scrapTotal = Kit.text({ size = 26, heavy = true, TextXAlignment = XRIGHT, Position = UDim2.new(0.5, 0, 0, 0), Size = UDim2.new(0.5, -14, 1, 0), Parent = scrapRow })
	local missed = Kit.text({ size = 15, TextColor3 = C.dim, Visible = false, Position = UDim2.fromOffset(18, 144), Size = UDim2.new(1, -36, 0, 20), Parent = prog })
	local tags = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(18, 150), Size = UDim2.new(1, -36, 0, 30), Parent = prog }, { Kit.list(true, 10, nil, Enum.VerticalAlignment.Center) })
	local news = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(14, 150), Size = UDim2.new(1, -28, 1, -156), ClipsDescendants = true, Parent = prog }, { Kit.list(false, 9), Kit.pad(5, 5) })

	local foot = Kit.text({ size = 18, TextColor3 = C.dim, Position = UDim2.new(0, 32, 1, -70), Size = UDim2.fromOffset(500, 44), Parent = panel })
	view.button = Kit.button({ text = "로비로", size = 28, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -28, 1, -24), Size = UDim2.fromOffset(270, 58), Parent = panel, onClick = onReturn })

	local function news1(text, color, icon)
		local f = Kit.plate({ Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = C.plate, stroke = color, flat = true, Visible = false, Parent = news })
		if icon then Kit.icon(icon, 34, f).Position = UDim2.fromOffset(8, 5) end
		Kit.text({ Text = text, size = 19, heavy = true, TextColor3 = color, TextTruncate = Enum.TextTruncate.AtEnd, Position = UDim2.fromOffset(icon and 52 or 14, 0), Size = UDim2.new(1, icon and -62 or -24, 1, 0), Parent = f })
		return f
	end

	-- scrap pieces hop from the gain to the total
	local function flyScrap(amount)
		if Kit.calm() then return end
		for i = 1, math.clamp(math.ceil(amount / 15), 3, 8) do
			local p = Kit.icon("scrap", 26, scrapRow)
			p.AnchorPoint, p.ZIndex = Vector2.new(0.5, 0.5), 8
			p.Position = UDim2.new(0, 130, 0.5, 0)
			local wait = i * 0.05
			Kit.tween(p, 0.2, { Position = UDim2.new(0.42, 0, 0.5, -30 - (i % 3) * 10), Rotation = 120 }, nil, nil, wait)
			task.delay(wait + 0.2, function()
				if not p.Parent then return end
				Kit.tween(p, 0.22, { Position = UDim2.new(1, -46, 0.5, 0), Rotation = 300 }, nil, Enum.EasingDirection.In)
				task.wait(0.22)
				p:Destroy()
				Kit.pop(scrapTotal, 1.15)
				sfx("coin")
			end)
		end
	end

	local token, steps, nextStep = 0, {}, 1
	local function run()
		token += 1
		local mine = token
		nextStep = 1
		task.spawn(function()
			while nextStep <= #steps do
				local s = steps[nextStep]
				task.wait(s[1])
				if mine ~= token then return end
				nextStep += 1
				s[2](function() return mine == token end)
			end
			view.done = true
		end)
	end
	function view.skip()
		if view.done then return end
		view.done = true
		token += 1
		for _, s in steps do s[3]() end
	end

	-- account level and XP bar
	local function levelSteps(p)
		local before, after = tonumber(p.levelBefore) or 1, tonumber(p.levelAfter) or 1
		local need = math.max(tonumber(p.xpNeed) or 1, 1)
		local function final()
			Kit.setText(level, before < after and ("계정 Lv.%d ▶ %d"):format(before, after) or ("계정 Lv.%d"):format(after))
			level.TextColor3 = before < after and C.green or C.text
			bar.set((tonumber(p.xp) or 0) / need, ("%s / %s"):format(Kit.num(p.xp), Kit.num(need)))
			Kit.count(gained, tonumber(p.xpGained) or 0, { dur = 0, fmt = function(n) return "+" .. Kit.num(n) .. " XP" end })
		end
		level.TextColor3 = C.text
		Kit.setText(level, ("계정 Lv.%d"):format(before))
		-- the start fraction is only known when no level was gained
		local startFrac = before == after and math.max(0, ((tonumber(p.xp) or 0) - (tonumber(p.xpGained) or 0)) / need) or 0
		bar.value = -1
		bar.set(startFrac, "", true)
		table.insert(steps, { 0.1, function(alive)
			Kit.count(gained, tonumber(p.xpGained) or 0, { from = 0, dur = 0.6, fmt = function(n) return "+" .. Kit.num(n) .. " XP" end })
			for l = before + 1, math.min(after, before + 6) do
				Kit.tween(bar.fill, 0.28, { Size = UDim2.fromScale(1, 1) })
				task.wait(0.3)
				if not alive() then return end
				bar.value = -1
				bar.set(0, "", true)
				Kit.setText(level, ("계정 Lv.%d"):format(l))
				level.TextColor3 = C.green
				Kit.pop(level, 1.35)
				Kit.flash(bar.frame, C.gold, 0.4, 0)
				sfx("levelup")
			end
			final()
		end, final })
	end

	function view.show(payload, instant, missedScrap: number?)
		local r = type(payload) == "table" and payload.result or {}
		local p = type(payload) == "table" and payload.progress or nil
		token += 1
		view.done = false
		table.clear(steps)
		title.Text = r.cleared and "난장 정리 끝!" or "오늘 작업 종료"
		title.TextColor3 = r.cleared and C.teal or C.orange
		local who = charDefs.byId[r.charId]
		sub.Text = ("%s  /  %s%s"):format(r.mode == "Coop" and ("협동 %d인"):format(tonumber(r.partySize) or 2) or "솔로", REASON[r.reason] or "작업이 끝났다", who and "  /  " .. who.name or "")
		local tier = tierDefs.byId[r.tier]
		local tierPay = tier and tier.pay or 1
		tierTag.Visible = tier ~= nil and tier.id > 1
		if tierTag.Visible then
			tierTag.Text = ("%s  보상 %s"):format(tier.name, mulText(tierPay))
			tierTag.BackgroundColor3 = tier.color
		end
		Kit.clear(portrait)
		Kit.icon(who and tostring(r.charId) or "skull", 74, portrait)
		local best = {}
		for _, b in p and type(p.newBests) == "table" and p.newBests or {} do best[b] = true end

		-- 1. title lands like a stamp
		scoreCap.Visible, score.Visible, scoreStamp.Visible = false, false, false
		table.insert(steps, { 0.05, function() Kit.pop(title, 1.9); Kit.pop(portrait, 0.3); sfx("stamp") end, function() end })
		-- 2. numbers, one by one
		for _, row in rows do
			local value, fmt = tonumber(r[row.def[3]]) or 0, row.def[4]
			local isBest = row.stamp and best[row.def[5]]
			row.frame.Visible = false
			if row.stamp then row.stamp.Visible = false end
			table.insert(steps, { 0.09, function()
				row.frame.Visible = true
				Kit.slide(row.frame, -46, 0, 0.18)
				Kit.count(row.value, value, { from = 0, dur = 0.4, fmt = fmt })
				sfx("tick")
				if isBest then Kit.stampIn(row.stamp, 0.4) end
			end, function()
				row.frame.Visible = true
				Kit.count(row.value, value, { dur = 0, from = value, fmt = fmt })
				if isBest then row.stamp.Visible = true end
			end })
		end
		-- 3. the score runs up and punches
		local total = tonumber(r.score) or 0
		table.insert(steps, { 0.3, function(alive)
			scoreCap.Visible, score.Visible = true, true
			Kit.count(score, total, { from = 0, dur = 0.7, done = function()
				if not alive() then return end
				Kit.pop(score, 1.5)
				Kit.shake(panel, 0.6, 0.25)
				sfx("stamp")
				if best.Score then Kit.stampIn(scoreStamp, 0.2) end
			end })
		end, function()
			scoreCap.Visible, score.Visible, scoreStamp.Visible = true, true, best.Score == true
			Kit.count(score, total, { from = total, dur = 0 })
		end })

		-- 4. account progress
		Kit.clear(news)
		Kit.clear(tags)
		none.Visible = p == nil
		none.Text = r.flagged and "이상 이동이 감지되어 이번 런은 기록되지 않는다" or "이번 런은 계정 기록에 반영되지 않았다"
		prog.Visible = p ~= nil
		local cards = {}
		if p then
			Kit.setText(gained, "")
			steps[#steps + 1] = { 0.45, function() end, function() end }
			levelSteps(p)
			local gain, have = tonumber(p.scrapGained) or 0, tonumber(p.scrap) or 0
			Kit.setText(scrapGain, "+" .. Kit.num(gain))
			Kit.count(scrapTotal, have - gain, { from = have - gain, dur = 0 })
			table.insert(steps, { 0.1, function()
				Kit.pop(scrapRow, 0.9)
				if gain > 0 then flyScrap(gain) end
				Kit.count(scrapTotal, have, { dur = 0.7 })
			end, function() Kit.count(scrapTotal, have, { from = have, dur = 0 }) end })

			local boosted = false
			for _, m in { { p.xpMul, "야근 수당: 경험치 ", C.orange }, { p.scrapMul, "야근 수당: 고철 ", C.gold } } do
				local mul = (tonumber(m[1]) or 1) / tierPay -- the tier's share is on its own tag
				if mul > 1.001 then
					boosted = true
					local s = Kit.sticker({ Text = m[2] .. mulText(mul), size = 17, color = m[3], Visible = false, Parent = tags })
					table.insert(steps, { 0.12, function() Kit.stampIn(s, 0, "stamp") end, function() s.Visible = true end })
				end
			end
			local extra = tonumber(missedScrap) or 0
			local down = extra > 0 and 18 or 0
			missed.Visible = extra > 0
			Kit.setText(missed, "두 배 고철 자루였다면 +" .. Kit.num(extra))
			tags.Position = UDim2.fromOffset(18, 150 + down)
			news.Position = UDim2.fromOffset(14, (boosted and 184 or 150) + down)
			news.Size = UDim2.new(1, -28, 1, (boosted and -190 or -156) - down)
			for _, id in type(p.newUnlocks) == "table" and p.newUnlocks or {} do
				local d = charDefs.byId[id]
				table.insert(cards, news1("새 고물상 합류: " .. (d and d.name or tostring(id)), C.green, tostring(id)))
			end
		end
		if r.flagged then
			table.insert(cards, news1("이상 이동이 감지되어 랭킹에는 오르지 않는다", C.red, "lock"))
		elseif #cards == 0 then
			table.insert(cards, news1(next(best) and "개인 최고 기록을 갈아치웠다!" or "다음엔 기록을 깨 보자", next(best) and C.gold or C.dim, next(best) and "star" or nil))
		end
		for _, card in cards do
			table.insert(steps, { 0.12, function() card.Visible = true; Kit.pop(card, 0.5); Kit.flash(card, C.paper, 0.4) end, function() card.Visible = true end })
		end
		if instant then view.skip() else run() end
	end
	function view.setCountdown(sec)
		Kit.setText(foot, ("%d초 뒤 로비로 돌아간다"):format(math.max(0, math.ceil(sec))))
	end
	function view.stop()
		token += 1
		view.done = true
	end
	return view
end

----------------------------------------------------------------- controller
local gui, view, player
local closeAt
local openedAt = 0
local shopDefs, lastMeta

local function close()
	closeAt = nil
	gui.Enabled = false
	view.stop()
	Kit.setMenu("results", false)
end

function ResultsUI.loadDefs(shared)
	charDefs = Kit.defs(shared, "Characters")
	shopDefs = Kit.defs(shared, "Shop")
	tierDefs = Kit.defs(shared, "Tiers")
end

local SKIP = {
	[Enum.UserInputType.Keyboard] = true, [Enum.UserInputType.MouseButton1] = true, [Enum.UserInputType.Touch] = true, [Enum.UserInputType.Gamepad1] = true,
}

function ResultsUI.init(c)
	ctx = c
	Kit.bus = ctx.Bus
	player = Players.LocalPlayer
	ResultsUI.loadDefs(ctx.Shared)
	local root
	gui, root = Kit.screen("TT_Results", 40, true)
	gui.Enabled = false
	view = ResultsUI.build(root, function()
		-- after "Leave" the player already stands in the lobby and RunId is 0
		if (player:GetAttribute("RunId") or 0) ~= 0 then ctx.Net.send("RunRequest", "Return") end
		close()
	end)

	ctx.Net.on("MetaSync", function(m) lastMeta = m end)
	ctx.Net.on("RunEnd", function(payload)
		if type(payload) ~= "table" or type(payload.result) ~= "table" then return end
		closeAt = os.clock() + ctx.Config.RUN.RESULT_HOLD
		openedAt = os.clock()
		view.show(payload, nil, ResultsUI.missedScrap(payload, lastMeta, shopDefs, ctx.Curves.scrapFor))
		view.setCountdown(ctx.Config.RUN.RESULT_HOLD)
		gui.Enabled = true
		Kit.pop(view.panel, 0.85)
		Kit.setMenu("results", true)
		Kit.focus(view.button)
		ctx.Bus.fire("Sfx", payload.result.cleared and "boss_die" or "ui_open")
	end)
	-- a new run started while the old result was still up
	ctx.Net.on("RunInit", function() if closeAt then close() end end)
	-- any press jumps to the end of the reveal; ignore the keys still held from the fight
	UserInputService.InputBegan:Connect(function(io)
		if closeAt and SKIP[io.UserInputType] and os.clock() - openedAt > 0.8 then view.skip() end
	end)
end

function ResultsUI.start()
	while true do
		if closeAt then
			local left = closeAt - os.clock()
			view.setCountdown(left)
			if left <= 0 then close() end
		end
		task.wait(0.2)
	end
end

return ResultsUI
