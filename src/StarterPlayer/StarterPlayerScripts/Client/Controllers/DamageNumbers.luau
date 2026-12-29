--!nonstrict
-- DamageNumbers (owner: RENDER): pooled floating numbers and short world texts.
local DamageNumbers = {}

local CAP = { 8, 14, 20 }
local TEXT_CAP = 10
local MERGE_WINDOW, MERGE_MAX = 0.3, 1.5   -- hits this close together on one enemy grow one number, for at most MERGE_MAX s
local LIFE, CRIT_LIFE, TEXT_LIFE = 0.5, 0.7, 1.4
-- text heights in px, scaled a little with the window height (contract section 19)
local SMALL_PX, NORMAL_PX, CRIT_PX, CRIT_MAX_PX, TEXT_PX = 20, 22, 26, 34, 20
local FULL_DIST, FAR_SHRINK = 45, 0.75 -- full size up to this many studs from the camera, then smaller
local NEAR2 = 10 * 10
local CRIT_COLOR, NORMAL_COLOR = Color3.fromRGB(255, 165, 40), Color3.fromRGB(255, 255, 255)

local ctx, folder, holder
local free, active = {}, {}
local bySlot = {}   -- [enemy slot] = active number
local numbers, texts = 0, 0
local enabled = true -- game setting "dmgNumbers"; world texts always show

local function build()
	if not holder then
		holder = Instance.new("Part")
		holder.Name = "NumberHolder"
		holder.Anchored, holder.Transparency = true, 1
		holder.CanCollide, holder.CanTouch, holder.CanQuery, holder.CastShadow = false, false, false, false
		holder.Size = Vector3.one
		holder.CFrame = CFrame.identity
		holder.Parent = folder
	end
	local at = Instance.new("Attachment")
	at.Parent = holder
	local gui = Instance.new("BillboardGui")
	gui.Adornee = at
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 130
	gui.Enabled = false
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.GothamBlack
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 1.5
	stroke.Color = Color3.fromRGB(30, 22, 18)
	stroke.Parent = label
	gui.Parent = holder
	return { at = at, gui = gui, label = label, stroke = stroke }
end

local function format(n: number): string
	if n >= 100000 then return ("%dk"):format(n // 1000) end
	if n >= 10000 then return ("%.1fk"):format(n / 1000) end
	return tostring(math.floor(n + 0.5))
end

-- fixed screen size: a close enemy no longer throws a number across half the screen
local function setSize(e, px)
	local camera = workspace.CurrentCamera
	if camera then
		px *= math.clamp(camera.ViewportSize.Y / 900, 0.8, 1.6)
		px *= math.clamp(FULL_DIST / math.max((camera.CFrame.Position - e.pos).Magnitude, 1), FAR_SHRINK, 1)
	end
	e.label.TextSize = math.round(px)
	e.gui.Size = UDim2.fromOffset(px * 14, px * 1.4)
end

local function setLook(e)
	if e.text then return end
	e.label.Text = if e.crit then format(e.sum) .. "!" else format(e.sum)
	e.label.TextColor3 = if e.crit then CRIT_COLOR else NORMAL_COLOR
	local big = math.clamp(math.log10(math.max(e.sum, 1)) / 3, 0, 1) -- 1 at 1,000 damage
	setSize(e, if e.crit then CRIT_PX + (CRIT_MAX_PX - CRIT_PX) * big else SMALL_PX + (NORMAL_PX - SMALL_PX) * math.min(1, big * 2))
end

local function retire(i)
	local e = active[i]
	active[i] = active[#active]
	active[#active] = nil
	e.gui.Enabled = false
	if e.text then texts -= 1 else numbers -= 1 end
	if e.slot and bySlot[e.slot] == e then bySlot[e.slot] = nil end
	table.insert(free, e)
end

local function show(pos: Vector3, life: number)
	local e = table.remove(free) or build()
	e.t0, e.life, e.pos = os.clock(), life, pos
	e.first, e.last, e.faded = e.t0, e.t0, false
	e.dx = (math.random() - 0.5) * 3
	e.at.Position = pos -- holder sits at the world origin
	e.label.TextTransparency, e.stroke.Transparency = 0, 0
	e.gui.Enabled = true
	table.insert(active, e)
	return e
end

function DamageNumbers.hit(slot: number, pos: Vector3, damage: number, crit: boolean)
	if not enabled then return end
	local now = os.clock()
	local e = bySlot[slot]
	if e and now - e.last < MERGE_WINDOW and now - e.first < MERGE_MAX then
		e.sum += damage
		e.last = now
		e.t0 = math.max(e.t0, now - e.life * 0.3) -- keep it alive and unfaded while it grows
		e.crit = e.crit or crit
		if e.crit then e.life = CRIT_LIFE end
		setLook(e)
		return
	end
	if numbers >= CAP[ctx.RunClient.quality()] then
		-- full: add to a fresh number close by, or push out the oldest plain one for a crit
		local oldest, oldestAt = nil, math.huge
		for i, a in active do
			if not a.text then
				local d = a.pos - pos
				if now - a.t0 < 0.3 and d.X * d.X + d.Z * d.Z < NEAR2 then
					a.sum += damage
					a.crit = a.crit or crit
					setLook(a)
					return
				end
				if not a.crit and a.t0 < oldestAt then oldest, oldestAt = i, a.t0 end
			end
		end
		if not crit or not oldest then return end
		retire(oldest)
	end
	e = show(pos, if crit then CRIT_LIFE else LIFE)
	e.text, e.slot, e.sum, e.crit = false, slot, damage, crit
	numbers += 1
	bySlot[slot] = e
	setLook(e)
end

-- free text in the world (Fx Text)
function DamageNumbers.text(pos: Vector3, txt: string, color: Color3?)
	if texts >= TEXT_CAP then return end
	local e = show(pos, TEXT_LIFE)
	e.text, e.slot, e.crit, e.dx = true, nil, false, 0
	texts += 1
	e.label.Text = txt
	e.label.TextColor3 = color or Color3.fromRGB(255, 225, 160)
	setSize(e, TEXT_PX)
end

function DamageNumbers.begin(_, f) folder = f end

function DamageNumbers.stop()
	for i = #active, 1, -1 do retire(i) end
	table.clear(bySlot)
end

function DamageNumbers.step(frame)
	local now = frame.now
	for i = #active, 1, -1 do
		local e = active[i]
		local f = (now - e.t0) / e.life
		if f >= 1 then
			retire(i)
		else
			local out = 1 - (1 - f) * (1 - f)
			e.at.Position = e.pos + Vector3.new(e.dx * out, out * (if e.crit then 4.5 else 3), 0)
			if f > 0.6 then
				local a = (f - 0.6) / 0.4
				e.label.TextTransparency, e.stroke.Transparency = a, a
				e.faded = true
			elseif e.faded then
				e.label.TextTransparency, e.stroke.Transparency = 0, 0
				e.faded = false
			end
		end
	end
end

function DamageNumbers.prewarm(f)
	folder = folder or f
	for i = 1, 30 do
		table.insert(free, build())
		if i % 6 == 0 then task.wait() end
	end
end

function DamageNumbers.init(c)
	ctx = c
	ctx.Bus.on("SettingChanged", function(id, value)
		if id == "dmgNumbers" then enabled = value end
	end)
end

return DamageNumbers
