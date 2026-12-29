--!nonstrict
-- Everything a run sends every tick (owner: ENEMY): position snapshots, spawn/die/pickup batches,
-- damage numbers, FX. Only to that run's own members. State lives in run.rep.
-- Order inside one tick: RunHit, RunEv, RunFx, then RunSnap every Config.SNAP_EVERY ticks. Hits go
-- before events so the client usually still knows the enemy a killing blow belongs to.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Codec = require(Shared.Codec)
local Heightfield = require(Shared.Heightfield)

local Replication = {}

local HIT_CAP = 48        -- damage numbers per tick and run; the rest is dropped
local EV_START = 2048     -- bytes, grows when needed
local ctx

local function refreshPlayers(run)
	local list = {}
	for _, m in run.memberList do
		if not m.left then table.insert(list, m.player) end
	end
	run.rep.players = list
end

function Replication.init(c)
	ctx = c
end

function Replication.onRunStart(run)
	run.rep = {
		players = {},
		ev = buffer.create(EV_START), evAt = Codec.HEADER, evCount = 0,
		hitSlot = table.create(HIT_CAP, 0), hitDmg = table.create(HIT_CAP, 0),
		hitCrit = table.create(HIT_CAP, false), hitAt = {}, hitCount = 0,
		fx = {},
		fxTo = {},   -- [member] = { {name, payload}, ... }
	}
	refreshPlayers(run)
end

function Replication.onMemberLeave(run, member)
	local rep = run.rep
	if not rep then return end
	rep.fxTo[member] = nil
	refreshPlayers(run)
end

function Replication.onRunEnd(run)
	run.rep = nil -- later calls for this run are ignored
end

function Replication.extendInit(run, _member, payload)
	local hf = run.hf or Heightfield.flat(Config.HF_N, Config.HF_CELL)
	payload.hf = Heightfield.toBuffer(hf)
	payload.hfN = hf.n
	payload.hfCell = hf.cell
	payload.tick = run.tick
end

-- makes room for one record and returns the buffer
local function evRoom(rep): buffer
	local b = rep.ev
	if rep.evAt + 16 > buffer.len(b) then
		local bigger = buffer.create(buffer.len(b) * 2)
		buffer.copy(bigger, 0, b, 0, rep.evAt)
		rep.ev = bigger
		b = bigger
	end
	rep.evCount += 1
	return b
end

function Replication.enemySpawn(run, slot, typeId, x, z)
	local rep = run.rep
	if not rep then return end
	local e = run.enemies
	local b = evRoom(rep)
	rep.evAt = Codec.writeSpawn(b, rep.evAt, slot, typeId, x, z, e ~= nil and e.elite[slot] == true)
end

function Replication.enemyDie(run, slot, cause)
	local rep = run.rep
	if not rep then return end
	local b = evRoom(rep)
	rep.evAt = Codec.writeDie(b, rep.evAt, slot, cause or 0)
end

function Replication.pickupAdd(run, id, kind, x, z, tier)
	local rep = run.rep
	if not rep then return end
	local b = evRoom(rep)
	rep.evAt = Codec.writePickupAdd(b, rep.evAt, id, kind, x, z, tier or 0)
end

function Replication.pickupTake(run, id, playerIdx)
	local rep = run.rep
	if not rep then return end
	local b = evRoom(rep)
	rep.evAt = Codec.writePickupTake(b, rep.evAt, id, playerIdx or 0)
end

-- Several hits on one enemy in the same tick are added up into one number.
function Replication.hit(run, slot, damage, crit)
	local rep = run.rep
	if not rep then return end
	local k = rep.hitAt[slot]
	if k then
		rep.hitDmg[k] += damage
		if crit then rep.hitCrit[k] = true end
		return
	end
	k = rep.hitCount + 1
	if k > HIT_CAP then return end
	rep.hitCount = k
	rep.hitAt[slot] = k
	rep.hitSlot[k], rep.hitDmg[k], rep.hitCrit[k] = slot, damage, crit == true
end

function Replication.fx(run, name, payload)
	local rep = run.rep
	if not rep then return end
	table.insert(rep.fx, { name, payload })
end

function Replication.fxTo(run, member, name, payload)
	local rep = run.rep
	if not rep or member.left then return end
	local list = rep.fxTo[member]
	if not list then
		list = {}
		rep.fxTo[member] = list
	end
	table.insert(list, { name, payload })
end

local slots = table.create(Config.ENEMY_SLOTS, 0) -- scratch: slots in this snapshot

local function sendSnapshot(run, players)
	local e = run.enemies
	local n = 0
	if e then
		n = e.n
		table.move(e.list, 1, n, 1, slots)
		table.move(e.puppetList, 1, e.puppetN, n + 1, slots)
		n += e.puppetN
	end
	local per, first = Codec.SNAP_PER_PACKET, 1
	-- an empty snapshot is still sent: it keeps the client's clock in sync
	repeat
		local count = math.min(per, n - first + 1)
		local b
		if count > 0 then
			b = Codec.encodeSnap(run.epoch, run.tick, slots, first, count, e.x, e.z, e.yaw, e.state)
		else
			b = buffer.create(Codec.HEADER)
			Codec.writeHeader(b, Codec.KIND_SNAP, run.epoch, run.tick, 0)
		end
		ctx.Net.fireList("RunSnap", players, b)
		first += per
	until first > n
end

function Replication.step(run, _dt)
	local rep = run.rep
	if not rep then return end
	local Net, players = ctx.Net, rep.players

	local hits = rep.hitCount
	if hits > 0 then
		Net.fireList("RunHit", players, Codec.encodeHit(run.epoch, run.tick, rep.hitSlot, rep.hitDmg, rep.hitCrit, hits))
		rep.hitCount = 0
		table.clear(rep.hitAt)
	end

	if rep.evCount > 0 then
		Codec.writeHeader(rep.ev, Codec.KIND_EV, run.epoch, run.tick, rep.evCount)
		local out = buffer.create(rep.evAt)
		buffer.copy(out, 0, rep.ev, 0, rep.evAt)
		rep.evAt, rep.evCount = Codec.HEADER, 0
		Net.fireList("RunEv", players, out)
	end

	if #rep.fx > 0 then
		local batch = rep.fx
		rep.fx = {}
		Net.fireList("RunFx", players, batch)
	end
	for member, list in rep.fxTo do
		rep.fxTo[member] = nil
		if not member.left and member.player.Parent then
			Net.fire("RunFx", member.player, list)
		end
	end

	if run.tick % Config.SNAP_EVERY == 0 then
		sendSnapshot(run, players)
	end
end

return Replication
