--!nonstrict
-- LevelUp (owner: PLAYER): team XP, bolts, card offers, loadout, stat recompute.
-- State: member.levelup = { queue, current, stat, boltFrac, levelOffers, shieldAt }
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Curves = require(Shared.Curves)
local StatCalc = require(Shared.StatCalc)
local WeaponDefs = require(Shared.Defs.Weapons)
local ModuleDefs = require(Shared.Defs.Modules)
local PartDefs = require(Shared.Defs.Parts)
local CharDefs = require(Shared.Defs.Characters)

local LevelUp = {}

local SLOTS = Config.SLOTS
local KINDS = { level = true, chest = true, stake = true }
local OWNED_WEIGHT = 1.5      -- owned items show up more often than new ones
local REPEAT_WEIGHT = 0.25    -- cards just rerolled away
local SKIP_BOLTS = 10
local FALLBACK_BOLTS = 30
local MAX_QUEUE = 80
local MAX_RUN_LEVEL = 250
local SHIELD_REUSE = 15       -- co-op: seconds between two offer shields
local RARITY_WEIGHT = { 70, 20, 8, 2 }
local RARITY_MUL = { 1, 1.4, 2, 3 }

-- stake choices. key = StatBlock key, amount is for rarity 1
local STATS = {
	{ id = "st_damage",   name = "묵직한 손맛",     label = "피해",          key = "damageMul",    amount = 0.06, pct = true },
	{ id = "st_cooldown", name = "빨라진 손놀림",   label = "재사용 대기",   key = "cooldownMul",  amount = -0.03, pct = true },
	{ id = "st_area",     name = "넓어진 품",       label = "범위",          key = "areaMul",      amount = 0.06, pct = true },
	{ id = "st_duration", name = "질긴 근성",       label = "지속 시간",     key = "durationMul",  amount = 0.08, pct = true },
	{ id = "st_crit",     name = "매서운 눈썰미",   label = "치명타 확률",   key = "critChance",   amount = 0.03, pct = true },
	{ id = "st_hp",       name = "든든한 뱃심",     label = "최대 체력",     key = "maxHp",        amount = 12 },
	{ id = "st_armor",    name = "두꺼운 작업복",   label = "방어",          key = "armor",        amount = 3 },
	{ id = "st_regen",    name = "따뜻한 새참",     label = "초당 재생",     key = "regen",        amount = 0.25 },
	{ id = "st_speed",    name = "가벼운 발걸음",   label = "이동 속도",     key = "moveSpeedMul", amount = 0.04, pct = true },
	{ id = "st_pickup",   name = "긴 집게",         label = "줍기 범위",     key = "pickupRange",  amount = 1.8, unit = " studs" },
	{ id = "st_luck",     name = "좋은 예감",       label = "행운",          key = "luck",         amount = 10 },
	{ id = "st_xp",       name = "배우는 재미",     label = "경험치",        key = "xpMul",        amount = 0.04, pct = true },
}

local ctx
local nextOfferId = 0

local function state(member)
	local s = member.levelup
	if not s then
		s = { queue = {}, current = nil, stat = {}, boltFrac = 0, levelOffers = 0, shieldAt = -math.huge }
		member.levelup = s
	end
	return s
end

local function find(list, id)
	for i, it in list do
		if it.id == id then return it, i end
	end
	return nil
end

local function fx(run, name, payload)
	if ctx.Replication and ctx.Replication.fx then ctx.Replication.fx(run, name, payload) end
end

local function send(member, payload)
	if member.player and member.player.Parent then ctx.Net.fire("LevelUpOffer", member.player, payload) end
end

---------------------------------------------------------------- loadout and stats

local function loadoutJson(member)
	local w, m, p = {}, {}, {}
	for i, it in member.weapons do w[i] = { it.id, it.level } end
	for i, it in member.modules do m[i] = { it.id, it.level } end
	for id, n in member.parts do p[id] = n end
	return HttpService:JSONEncode({ w = w, m = m, p = p })
end

local function compute(member)
	local bonus = table.clone(member.metaBonus or {})
	for k, v in state(member).stat do
		bonus[k] = (type(bonus[k]) == "number" and bonus[k] or 0) + v
	end
	member.stats = StatCalc.compute(member.charId, member.level, member.modules, member.parts, bonus)
	local player, st = member.player, member.stats
	if player and not member.left then
		player:SetAttribute("MoveSpeedMul", st.moveSpeedMul)
		player:SetAttribute("JumpMul", st.jumpMul)
		player:SetAttribute("ExtraJumps", st.extraJumps)
		player:SetAttribute("Loadout", loadoutJson(member))
	end
end

function LevelUp.recompute(run, member)
	compute(member)
	if ctx.PlayerState and ctx.PlayerState.refreshMax then ctx.PlayerState.refreshMax(run, member) end
	if ctx.Weapons and ctx.Weapons.onLoadoutChanged then ctx.Weapons.onLoadoutChanged(run, member) end
end

function LevelUp.getWeaponLevel(member, id: string): number
	local it = find(member.weapons, id)
	return it and it.level or 0
end

local function grant(run, member, defs, list, id, maxSlots, maxLevel, isWeapon)
	if not defs.byId[id] then return false end
	local it = find(list, id)
	if it then
		if it.level >= maxLevel then return false end
		it.level += 1
	else
		if #list >= maxSlots then return false end
		table.insert(list, isWeapon and { id = id, level = 1, state = {} } or { id = id, level = 1 })
	end
	LevelUp.recompute(run, member)
	return true
end

function LevelUp.grantWeapon(run, member, id: string): boolean
	return grant(run, member, WeaponDefs, member.weapons, id, SLOTS.WEAPONS, SLOTS.WEAPON_MAX, true)
end

function LevelUp.grantModule(run, member, id: string): boolean
	return grant(run, member, ModuleDefs, member.modules, id, SLOTS.MODULES, SLOTS.MODULE_MAX, false)
end

function LevelUp.grantPart(run, member, id: string): boolean
	if not PartDefs.byId[id] then return false end
	member.parts[id] = (member.parts[id] or 0) + 1
	LevelUp.recompute(run, member)
	return true
end

-- run-only additive bonus on one StatBlock key (stakes, scale, overflow cards)
function LevelUp.addStat(run, member, key: string, amount: number)
	local s = state(member)
	s.stat[key] = (s.stat[key] or 0) + amount
	LevelUp.recompute(run, member)
end

---------------------------------------------------------------- xp and bolts

function LevelUp.addXp(run, amount: number)
	if run.ended or type(amount) ~= "number" or not (amount > 0) or amount == math.huge then return end
	for _, m in run.memberList do
		if not m.left then
			m.xp += amount * (m.stats.xpMul or 1)
			local before = m.level
			while m.xp >= m.xpNeed and m.level < MAX_RUN_LEVEL do
				m.xp -= m.xpNeed
				m.level += 1
				m.xpNeed = Curves.runXpNeed(m.level)
				LevelUp.offer(run, m, "level")
			end
			if m.level > before then
				fx(run, "PlayerFx", { p = m.idx, kind = "levelup" })
				-- level-based passives step every 5 levels at the finest
				if math.floor(m.level / 5) ~= math.floor(before / 5) then LevelUp.recompute(run, m) end
			end
		end
	end
end

-- n > 0 is income (multiplied by boltMul, fractions carried over); n < 0 spends exactly n
function LevelUp.addBolts(run, member, n: number)
	if member.left or type(n) ~= "number" or n ~= n then return end
	if n <= 0 then
		member.bolts = math.max(0, member.bolts + n)
		return
	end
	local s = state(member)
	local total = n * (member.stats.boltMul or 1) + s.boltFrac + 1e-9
	local whole = math.floor(total)
	s.boltFrac = total - whole
	member.bolts += whole
end

---------------------------------------------------------------- cards

function LevelUp.rollRarity(run, luck: number, minRarity: number?): number
	local e = math.log((luck or 0) / 100 + 1)
	local from, sum = minRarity or 1, 0
	for i = from, 4 do sum += RARITY_WEIGHT[i] * 1.6 ^ ((i - 1) * e) end
	local r = run.rng:NextNumber() * sum
	for i = from, 4 do
		r -= RARITY_WEIGHT[i] * 1.6 ^ ((i - 1) * e)
		if r <= 0 then return i end
	end
	return 4
end

function LevelUp.rollPart(run, member, minRarity: number?): string
	local pool = PartDefs.byRarity[LevelUp.rollRarity(run, member.stats.luck or 0, minRarity)]
	return pool[run.rng:NextInteger(1, #pool)].id
end

local function itemCard(kind, def, level)
	local text = level > 1 and def.levels and def.levels[level] and def.levels[level].text
	return { kind = kind, id = def.id, name = def.name, desc = text or def.desc, level = level, isNew = level == 1, rarity = 1 }
end

local function partCard(member, id)
	local def = PartDefs.byId[id]
	local n = member.parts[id] or 0
	return { kind = "part", id = id, name = def.name, desc = def.desc, level = n + 1, isNew = n == 0, rarity = def.rarity }
end

local function trimNumber(v)
	local s = string.format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")
	return s
end

local function statCard(def, rarity)
	local amount = def.amount * RARITY_MUL[rarity]
	if not def.pct and math.abs(def.amount) >= 3 then amount = math.floor(amount + 0.5) end
	local shown = def.pct and trimNumber(amount * 100) .. "%" or trimNumber(amount) .. (def.unit or "")
	return {
		kind = "stat", id = def.id, name = def.name, level = 1, isNew = false, rarity = rarity,
		desc = def.label .. " " .. (amount > 0 and "+" or "") .. shown,
		key = def.key, amount = amount,
	}
end

-- every legal weapon / module card: { card, weight }
local function legalItems(member, avoid)
	local out = {}
	local function scan(kind, defs, list, maxSlots, maxLevel)
		for _, def in defs.list do
			local it = find(list, def.id)
			local level = it and it.level + 1 or 1
			if level <= maxLevel and (it or #list < maxSlots) then
				local w = it and OWNED_WEIGHT or 1
				if avoid and avoid[def.id] then w *= REPEAT_WEIGHT end
				table.insert(out, { card = itemCard(kind, def, level), weight = w })
			end
		end
	end
	scan("weapon", WeaponDefs, member.weapons, SLOTS.WEAPONS, SLOTS.WEAPON_MAX)
	scan("module", ModuleDefs, member.modules, SLOTS.MODULES, SLOTS.MODULE_MAX)
	return out
end

-- removes and returns one weighted entry that passes `filter`
local function draw(run, pool, filter)
	local sum = 0
	for _, e in pool do if not filter or filter(e.card) then sum += e.weight end end
	if sum <= 0 then return nil end
	local r, last = run.rng:NextNumber() * sum, nil
	for i, e in pool do
		if not filter or filter(e.card) then
			last = i
			r -= e.weight
			if r <= 0 then break end
		end
	end
	return table.remove(pool, last).card
end

local function isNewWeapon(card) return card.kind == "weapon" and card.isNew end
local function isOwned(card) return not card.isNew end

local function fillFallback(member, cards)
	local extra = {
		{ kind = "stat", id = "more_damage", name = "자투리 강화", desc = "피해 +2%", level = 1, isNew = false, rarity = 1, key = "damageMul", amount = 0.02 },
		{ kind = "stat", id = "more_hp", name = "덧댄 철판", desc = "최대 체력 +5", level = 1, isNew = false, rarity = 1, key = "maxHp", amount = 5 },
		{ kind = "bolts", id = "bolts", name = "볼트 한 줌", desc = "볼트 +" .. FALLBACK_BOLTS, level = 1, isNew = false, rarity = 1, amount = FALLBACK_BOLTS },
	}
	if member.hp < member.maxHp * 0.6 then
		table.insert(extra, 1, { kind = "heal", id = "heal", name = "도시락", desc = "체력 40% 회복", level = 1, isNew = false, rarity = 1, amount = 0.4 })
	end
	for _, c in extra do
		if #cards >= SLOTS.CARDS then break end
		table.insert(cards, c)
	end
end

function LevelUp.buildCards(run, member, kind: string, opts, avoid)
	local cards = {}
	if kind == "stake" then
		local pool = {}
		for _, def in STATS do table.insert(pool, { card = def, weight = (avoid and avoid[def.id]) and REPEAT_WEIGHT or 1 }) end
		for _ = 1, SLOTS.CARDS do
			local def = draw(run, pool)
			table.insert(cards, statCard(def, LevelUp.rollRarity(run, member.stats.luck or 0)))
		end
	elseif kind == "chest" then
		-- one upgrade of something owned, the rest are parts
		local up = draw(run, legalItems(member, avoid), isOwned)
		if up then table.insert(cards, up) end
		local used, tries = {}, 0
		while #cards < SLOTS.CARDS and tries < 40 do
			tries += 1
			local id = LevelUp.rollPart(run, member, opts and opts.minRarity)
			if not used[id] and (tries > 12 or not (avoid and avoid[id])) then
				used[id] = true
				table.insert(cards, partCard(member, id))
			end
		end
	else
		local pool = legalItems(member, avoid)
		if opts and opts.first then
			local c = draw(run, pool, isNewWeapon) -- the first level-up always shows a new weapon
			if c then table.insert(cards, c) end
		end
		while #cards < SLOTS.CARDS do
			local c = draw(run, pool)
			if not c then break end
			table.insert(cards, c)
		end
	end
	if #cards < SLOTS.CARDS then fillFallback(member, cards) end
	return cards
end

---------------------------------------------------------------- offers

local function present(run, member, kind, opts, avoid)
	local s = state(member)
	nextOfferId += 1
	local timeout = run.mode == "Solo" and Config.PLAYER.AUTOPICK_SOLO or Config.PLAYER.AUTOPICK_COOP
	local cur = {
		id = nextOfferId, kind = kind, opts = opts, timeLeft = timeout,
		cards = LevelUp.buildCards(run, member, kind, opts, avoid),
	}
	s.current = cur
	local out = {}
	for i, c in cur.cards do
		out[i] = { kind = c.kind, id = c.id, name = c.name, desc = c.desc, level = c.level, isNew = c.isNew, rarity = c.rarity }
	end
	send(member, {
		offerId = cur.id, kind = kind, timeout = timeout, rerolls = member.rerolls, queued = #s.queue, cards = out,
	})
end

local function openNext(run, member)
	local s = state(member)
	if s.current or #s.queue == 0 or run.ended or member.left then return end
	local q = table.remove(s.queue, 1)
	local opts = q.opts
	if q.kind == "level" then
		s.levelOffers += 1
		if s.levelOffers == 1 then opts = { first = true } end
	end
	present(run, member, q.kind, opts)
	if run.mode == "Solo" then
		if ctx.PlayerState and ctx.PlayerState.syncAttributes then ctx.PlayerState.syncAttributes(run, member) end
		ctx.RunHost.setPaused(run, "levelup", true)
	elseif run.time - s.shieldAt >= SHIELD_REUSE and not member.downed then
		s.shieldAt = run.time
		if ctx.PlayerState and ctx.PlayerState.setInvuln then
			ctx.PlayerState.setInvuln(run, member, Config.PLAYER.LEVELUP_SHIELD_TIME)
		end
	end
end

local function closeCurrent(run, member)
	local s = state(member)
	if s.current then
		send(member, { offerId = s.current.id, closed = true })
		s.current = nil
	end
	openNext(run, member)
	if not s.current and run.mode == "Solo" then
		ctx.RunHost.setPaused(run, "levelup", false)
		if ctx.PlayerState and ctx.PlayerState.setInvuln then ctx.PlayerState.setInvuln(run, member, 0.6) end
	end
end

local function apply(run, member, card)
	local ok = true
	if card.kind == "weapon" then
		ok = LevelUp.grantWeapon(run, member, card.id)
	elseif card.kind == "module" then
		ok = LevelUp.grantModule(run, member, card.id)
	elseif card.kind == "part" then
		ok = LevelUp.grantPart(run, member, card.id)
	elseif card.kind == "stat" then
		LevelUp.addStat(run, member, card.key, card.amount)
	elseif card.kind == "heal" then
		if ctx.PlayerState then ctx.PlayerState.heal(run, member, member.maxHp * card.amount) end
	else
		LevelUp.addBolts(run, member, card.amount)
	end
	if not ok then LevelUp.addBolts(run, member, FALLBACK_BOLTS) end -- loadout changed while the card was open
end

-- opts (optional): { minRarity } for chests
function LevelUp.offer(run, member, kind: string, opts)
	if not KINDS[kind] or run.ended or member.left then return end
	local s = state(member)
	if #s.queue < MAX_QUEUE then table.insert(s.queue, { kind = kind, opts = opts }) end
end

-- the remote handler body; every argument comes from the client
function LevelUp.pick(player, offerId, choice)
	if type(offerId) ~= "number" then return false end
	local run = ctx.RunHost.getRunOf(player)
	local member = run and run.members[player]
	if not member or member.left or run.ended then return false end
	local cur = state(member).current
	if not cur or cur.id ~= offerId then return false end
	if choice == "reroll" then
		if member.rerolls <= 0 then return false end
		member.rerolls -= 1
		local avoid = {}
		for _, c in cur.cards do avoid[c.id] = true end
		present(run, member, cur.kind, cur.opts, avoid)
		return true
	elseif choice == "skip" then
		LevelUp.addBolts(run, member, SKIP_BOLTS)
		closeCurrent(run, member)
		return true
	elseif type(choice) == "number" then
		local card = cur.cards[choice]
		if not card then return false end
		apply(run, member, card)
		closeCurrent(run, member)
		return true
	end
	return false
end

---------------------------------------------------------------- hooks

function LevelUp.init(c)
	ctx = c
	ctx.Net.onServer("LevelUpPick", LevelUp.pick, { rate = 6, burst = 10 })
end

function LevelUp.onRunStart(run)
	for _, m in run.memberList do
		state(m)
		local extra = m.metaBonus and m.metaBonus.rerolls
		if type(extra) == "number" then m.rerolls += math.floor(extra) end
		local char = CharDefs.byId[m.charId] or CharDefs.list[1]
		LevelUp.grantWeapon(run, m, char.startWeapon)
	end
end

function LevelUp.step(run, dt)
	for _, m in run.memberList do
		if not m.left then
			local cur = state(m).current
			if cur then
				cur.timeLeft -= dt
				if cur.timeLeft <= 0 then
					apply(run, m, cur.cards[1])
					closeCurrent(run, m)
				end
			else
				openNext(run, m)
			end
		end
	end
end

local function clear(member)
	local s = state(member)
	table.clear(s.queue)
	if s.current then
		send(member, { offerId = s.current.id, closed = true })
		s.current = nil
	end
end

function LevelUp.onMemberLeave(run, member)
	clear(member)
end

function LevelUp.onRunEnd(run)
	for _, m in run.memberList do clear(m) end
end

return LevelUp
