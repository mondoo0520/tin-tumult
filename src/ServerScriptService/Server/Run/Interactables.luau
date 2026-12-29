--!nonstrict
-- Interactables (owner: PLAYER): stake, crate, scale, siren, crane, bell. Real instances; state shows on them.
-- run.inter = { items = { item }, folder, ownFolder, acc }, member.inter = { paid }
-- item = { kind, model, root, label, prompt, x, z, used, progress, votes, opened, free, readyAt }
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local PartDefs = require(Shared.Defs.Parts)

local Interactables = {}

local STEP = 0.2
local PROMPT_RANGE = 14
local STAKE_RADIUS, STAKE_TIME, STAKE_EXTRA, STAKE_DECAY = 10, 4, 0.5, 0.15
local CRATE_BASE, CRATE_GROWTH, FREE_CRATES = 20, 1.18, 2
local SCALE_PCT, SCALE_BOLTS, SCALE_BOLT_MUL = 0.06, 40, 0.10
local BELL_REUSE = 60

-- count, r: default ring around the arena centre when there are no markers
local KINDS = {
	Stake = { name = "충전탑",        count = 8,  r = 110, size = Vector3.new(2, 9, 2),   color = Color3.fromRGB(90, 220, 255) },
	Crate = { name = "고물 궤짝",     count = 14, r = 165, size = Vector3.new(5, 4, 4),   color = Color3.fromRGB(180, 125, 70), action = "열기",        hold = 0.3 },
	Scale = { name = "웃돈 저울",     count = 3,  r = 80,  size = Vector3.new(5, 6, 2),   color = Color3.fromRGB(240, 200, 70), action = "웃돈 얹기",   hold = 0.8, vote = true },
	Siren = { name = "시비 사이렌",   count = 3,  r = 140, size = Vector3.new(3, 8, 3),   color = Color3.fromRGB(230, 70, 60),  action = "시비 걸기",   hold = 0.8 },
	Crane = { name = "왕자석 기중기", count = 2,  r = 60,  size = Vector3.new(4, 14, 4),  color = Color3.fromRGB(230, 90, 160), action = "손잡이 당기기", hold = 0.5 },
	Bell  = { name = "출하 벨",       count = 1,  r = 14,  size = Vector3.new(4, 7, 4),   color = Color3.fromRGB(250, 220, 110), action = "벨 울리기",  hold = 1, vote = true },
}
local ORDER = { "Stake", "Crate", "Scale", "Siren", "Crane", "Bell" }
Interactables.KINDS = KINDS

local ctx

local function notice(member, text, kind)
	if member.player and member.player.Parent then ctx.Net.fire("Notice", member.player, text, kind or "info") end
end

local function fx(run, name, payload)
	if ctx.Replication and ctx.Replication.fx then ctx.Replication.fx(run, name, payload) end
end

local function activeCount(run)
	local n = 0
	for _, m in run.memberList do if not m.left then n += 1 end end
	return n
end

local function mstate(member)
	local s = member.inter
	if not s then s = { paid = 0 }; member.inter = s end
	return s
end

function Interactables.cratePrice(member): number
	return math.floor(CRATE_BASE * CRATE_GROWTH ^ mstate(member).paid + 0.5)
end

---------------------------------------------------------------- building

local function groundY(run, x, z)
	if run.hf and type(run.hf.sample) == "function" then
		local ok, y = pcall(run.hf.sample, run.hf, x, z)
		if ok and type(y) == "number" then return run.origin.Y + y end
	end
	return run.origin.Y
end

local function fallbackModel(kind)
	local k = KINDS[kind]
	local model = Instance.new("Model")
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = k.size
	root.Color = k.color
	root.Material = Enum.Material.Metal
	root.Anchored = true
	root.Parent = model
	model.PrimaryPart = root
	return model
end

local function makeModel(kind)
	local templates = ServerStorage:FindFirstChild("Templates")
	local set = templates and templates:FindFirstChild("Interactables")
	local t = set and set:FindFirstChild(kind)
	if t and t:IsA("Model") and (t.PrimaryPart or t:FindFirstChildWhichIsA("BasePart", true)) then
		local m = t:Clone()
		if not m.PrimaryPart then m.PrimaryPart = m:FindFirstChildWhichIsA("BasePart", true) end
		return m, true
	end
	return fallbackModel(kind), false
end

local function makeLabel(root, height)
	local gui = Instance.new("BillboardGui")
	gui.Name = "Info"
	gui.Size = UDim2.fromOffset(190, 44)
	gui.StudsOffsetWorldSpace = Vector3.new(0, height, 0)
	gui.MaxDistance = 90
	gui.LightInfluence = 0
	gui.Adornee = root
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 17
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.35
	label.TextWrapped = true
	label.Parent = gui
	gui.Parent = root
	return label
end

local function build(run, kind, x, z, rot, marker)
	local k = KINDS[kind]
	local model, isTemplate = makeModel(kind)
	local root = model.PrimaryPart
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then d.Anchored = true end
	end
	local gy = marker and marker.Position.Y or groundY(run, x, z)
	local pos = Vector3.new(run.origin.X + x, gy, run.origin.Z + z)
	model:PivotTo(CFrame.new(pos) * rot)
	local bb, size = model:GetBoundingBox()
	if not isTemplate then -- templates already have their pivot at ground level
		model:PivotTo(CFrame.new(0, gy - (bb.Position.Y - size.Y / 2) - 0.2, 0) * model:GetPivot())
	end
	model.Name = kind
	model:SetAttribute("Kind", kind)
	model:SetAttribute("Used", false)

	local it = { kind = kind, model = model, root = root, x = x, z = z, used = false, progress = 0, votes = {}, opened = {}, readyAt = 0 }
	it.label = makeLabel(root, (gy + size.Y - root.Position.Y) + 2.5)
	it.label.Text = k.name

	if kind == "Stake" then
		-- the ring, the filling column and the rest are drawn on each client from these (FxRender.Pylon, contract section 20)
		model:SetAttribute("Progress", 0)
		model:SetAttribute("Radius", STAKE_RADIUS)
		CollectionService:AddTag(model, "TT_Pylon")
	else
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "Prompt"
		prompt.ActionText = k.action
		prompt.ObjectText = k.name
		prompt.HoldDuration = k.hold
		prompt.MaxActivationDistance = PROMPT_RANGE
		prompt.RequiresLineOfSight = false
		prompt.Triggered:Connect(function(player) Interactables.use(run, it, player) end)
		prompt.Parent = root
		it.prompt = prompt
	end
	return it
end

local function finish(it, text)
	it.used = true
	it.model:SetAttribute("Used", true)
	it.label.Text = text or ""
	if it.prompt then it.prompt.Enabled = false end
	if it.kind == "Stake" then return end -- a charged pylon stays lit
	for _, d in it.model:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 then d.Transparency = math.max(d.Transparency, 0.55) end
	end
end

-- prices are personal, so co-op lists them by player number
local function refreshCrates(run)
	local parts = {}
	for _, m in run.memberList do
		if not m.left then
			local price = Interactables.cratePrice(m)
			table.insert(parts, run.mode == "Solo" and tostring(price) or (m.idx .. "P " .. price))
		end
	end
	local text = "볼트 " .. table.concat(parts, " · ")
	for _, it in run.inter.items do
		if it.kind == "Crate" and not it.used then
			it.prompt.ObjectText = it.free and "고물 궤짝 (공짜)" or ("고물 궤짝 · " .. text)
			it.label.Text = it.free and "공짜 궤짝" or ("고물 궤짝\n" .. text)
		end
	end
end

---------------------------------------------------------------- behaviour

-- more than half of the party has to agree. Returns true when passed.
local function vote(run, it, member)
	it.votes[member] = true
	local yes = 0
	for m in it.votes do if not m.left then yes += 1 end end
	local total = activeCount(run)
	if yes * 2 > total then return true end
	local text = ("찬성 %d/%d"):format(yes, math.floor(total / 2) + 1)
	it.prompt.ObjectText = KINDS[it.kind].name .. " · " .. text
	it.label.Text = KINDS[it.kind].name .. "\n" .. text
	return false
end

local function openCrate(run, it, member)
	if it.opened[member] then
		notice(member, "이 궤짝은 이미 열었어", "warn")
		return
	end
	if not it.free then
		local price = Interactables.cratePrice(member)
		if member.bolts < price then
			notice(member, ("볼트가 모자라 (필요 %d, 보유 %d)"):format(price, math.floor(member.bolts)), "warn")
			return
		end
		ctx.LevelUp.addBolts(run, member, -price)
		mstate(member).paid += 1
	end
	it.opened[member] = true
	it.model:SetAttribute("Opened_" .. member.idx, true)
	local id = ctx.LevelUp.rollPart(run, member)
	ctx.LevelUp.grantPart(run, member, id)
	local def = PartDefs.byId[id]
	notice(member, ("%s 획득: %s"):format(def.name, def.desc), "info")
	fx(run, "Text", { x = math.floor(it.x * 10) / 10, z = math.floor(it.z * 10) / 10, txt = def.name })
	refreshCrates(run)
end

local function settleCrate(run, it)
	for _, m in run.memberList do
		if not m.left and not it.opened[m] then return end
	end
	finish(it, "")
end

local function useBell(run, it, member)
	if run.time < it.readyAt then
		notice(member, "벨이 아직 울리는 중이야", "warn")
		return
	end
	if not vote(run, it, member) then return end
	table.clear(it.votes)
	it.prompt.ObjectText = KINDS.Bell.name
	it.label.Text = KINDS.Bell.name
	local ok = ctx.Director and ctx.Director.callBossEarly and ctx.Director.callBossEarly(run)
	if not ok then
		notice(member, "지금은 앞당길 보스가 없어", "warn")
		return
	end
	it.readyAt = run.time + BELL_REUSE
	-- the bonus crate drops from the early boss itself (Director)
	fx(run, "Announce", { txt = "출하 벨이 울렸다! 보스가 일찍 온다", kind = "warn" })
end

function Interactables.use(run, it, player)
	if run.ended or run.paused or run.state ~= "Active" or it.used then return end
	local member = run.members[player]
	if not member or not ctx.PlayerState.isTargetable(member) then return end
	local reach = PROMPT_RANGE + 10
	if (member.x - it.x) ^ 2 + (member.z - it.z) ^ 2 > reach * reach then return end

	if it.kind == "Crate" then
		openCrate(run, it, member)
		settleCrate(run, it)
	elseif it.kind == "Scale" then
		if not vote(run, it, member) then return end
		finish(it, "거래 끝")
		if ctx.Director and ctx.Director.addDifficulty then ctx.Director.addDifficulty(run, SCALE_PCT) end
		for _, m in run.memberList do
			if not m.left then
				ctx.LevelUp.addBolts(run, m, SCALE_BOLTS)
				ctx.LevelUp.addStat(run, m, "boltMul", SCALE_BOLT_MUL)
			end
		end
		fx(run, "Announce", { txt = "웃돈을 얹었다! 난이도 +6%, 볼트 획득 +10%", kind = "warn" })
	elseif it.kind == "Siren" then
		if not (ctx.Director and ctx.Director.spawnEliteEvent) then return end
		finish(it, "시끌시끌")
		ctx.Director.spawnEliteEvent(run, it.x, it.z)
	elseif it.kind == "Crane" then
		finish(it, "전원 나감")
		ctx.Pickups.vacuumAll(run)
		fx(run, "Announce", { txt = "왕자석이 경험치를 끌어모은다!", kind = "info" })
	elseif it.kind == "Bell" then
		useBell(run, it, member)
	end
end

local function stepStake(run, it, dt, targets)
	local near = 0
	for _, m in targets do
		if (m.x - it.x) ^ 2 + (m.z - it.z) ^ 2 <= STAKE_RADIUS * STAKE_RADIUS then near += 1 end
	end
	local before = it.progress
	if near > 0 then
		it.progress = math.min(1, before + dt * (1 + STAKE_EXTRA * (near - 1)) / STAKE_TIME)
	elseif before > 0 then
		it.progress = math.max(0, before - dt * STAKE_DECAY)
	end
	if it.progress == before then return end
	if it.progress >= 1 - 1e-6 then
		it.model:SetAttribute("Progress", 1)
		finish(it, "충전 완료")
		for _, m in targets do
			if (m.x - it.x) ^ 2 + (m.z - it.z) ^ 2 <= STAKE_RADIUS * STAKE_RADIUS then
				ctx.LevelUp.offer(run, m, "stake")
			end
		end
		return
	end
	local shown = math.floor(it.progress * 100)
	it.model:SetAttribute("Progress", shown / 100)
	it.label.Text = shown > 0 and ("충전 중 %d%%"):format(shown) or KINDS.Stake.name
end

---------------------------------------------------------------- hooks

function Interactables.init(c)
	ctx = c
end

function Interactables.onRunStart(run)
	local folder, own = run.arena and run.arena:FindFirstChild("Live"), false
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = run.arena and "Live" or ("RunLive_" .. run.id)
		folder.Parent = run.arena or workspace
		own = true
	end
	local st = { items = {}, folder = folder, ownFolder = own, acc = 0 }
	run.inter = st

	local spots = {}
	for kind in KINDS do spots[kind] = {} end
	local markers = run.arena and run.arena:FindFirstChild("Markers")
	if markers then
		for _, p in markers:GetChildren() do
			local kind = p:IsA("BasePart") and p.Name:match("^%a+")
			if kind and spots[kind] then
				local _, yaw = p.CFrame:ToOrientation()
				table.insert(spots[kind], { x = p.Position.X - run.origin.X, z = p.Position.Z - run.origin.Z, rot = CFrame.Angles(0, yaw, 0), marker = p })
			end
		end
	end
	local half = Config.ARENA_SIZE / 2
	for n, kind in ORDER do
		local list, k = spots[kind], KINDS[kind]
		if #list == 0 then
			for i = 1, k.count do
				local a = (i / k.count) * math.pi * 2 + n * 0.7
				table.insert(list, { x = half + math.cos(a) * k.r, z = half + math.sin(a) * k.r, rot = CFrame.Angles(0, a, 0) })
			end
		end
		if kind == "Crate" then
			for i = 1, math.min(FREE_CRATES, #list) do -- partial shuffle: the first ones are free
				local j = run.rng:NextInteger(i, #list)
				list[i], list[j] = list[j], list[i]
				list[i].free = true
			end
		end
		for _, spot in list do
			local ok, it = pcall(build, run, kind, spot.x, spot.z, spot.rot, spot.marker)
			if ok then
				it.free = spot.free
				if it.free then it.model:SetAttribute("Free", true) end
				table.insert(st.items, it)
				it.model.Parent = folder
			else
				warn("[Interactables] could not build " .. kind .. ": " .. tostring(it))
			end
		end
	end
	refreshCrates(run)
end

function Interactables.step(run, dt)
	local st = run.inter
	if not st then return end
	st.acc += dt
	if st.acc < STEP - 1e-6 then return end
	local elapsed = st.acc
	st.acc = 0
	local targets = ctx.PlayerState.targets(run)
	for _, it in st.items do
		if it.kind == "Stake" and not it.used then stepStake(run, it, elapsed, targets) end
	end
end

function Interactables.onMemberLeave(run, member)
	if not run.inter or run.ended then return end
	for _, it in run.inter.items do
		if it.kind == "Crate" and not it.used and next(it.opened) and activeCount(run) > 0 then settleCrate(run, it) end
	end
	refreshCrates(run)
end

function Interactables.onRunEnd(run)
	local st = run.inter
	if not st then return end
	run.inter = nil
	for _, it in st.items do it.model:Destroy() end
	if st.ownFolder then st.folder:Destroy() end
end

return Interactables
