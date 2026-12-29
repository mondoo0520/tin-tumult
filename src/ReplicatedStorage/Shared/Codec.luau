--!native
--!optimize 2
--!nonstrict
-- Binary formats for RunSnap / RunEv / RunHit (owner: ENEMY). The server encodes, the client decodes.
--
-- header, 8 bytes : kind u8 | epoch u8 | tick u32 | count u16
-- snap record 6 B : slot u16 | u32 { x:12, z:12, yaw:5, state:3 }
-- hit record 4 B  : u16 { slot:15, crit:1 } | damage u16
-- ev records      : op u8, then
--   1 spawn        slot u16 | typeId:7 + elite:1 (u8) | u32 { x:12, z:12 }        8 B
--   2 die          slot u16 | cause u8                                            4 B
--   3 pickupAdd    id u32 | u32 { x:12, z:12, kind:3, tier:5 }                    9 B
--   4 pickupTake   id u32 | playerIdx u8                                          6 B
--
-- Positions are arena-local, 4096 steps over [0, Config.ARENA_SIZE) (3/16 stud at 768). Height is never sent
-- (use the heightfield).
-- yaw: forward = (sin(yaw), cos(yaw)) in (x, z), decoded into [0, 2pi) in steps of 2pi/32.
local floor, clamp = math.floor, math.clamp
local TAU = math.pi * 2
local HDR = 8
local STEPS = 4096 / require(script.Parent:WaitForChild("Config")).ARENA_SIZE -- position steps per stud

local Codec = {}

Codec.KIND_SNAP = 1
Codec.KIND_EV = 2
Codec.KIND_HIT = 3
Codec.HEADER = HDR
Codec.SNAP_REC = 6
Codec.SNAP_PER_PACKET = 148 -- 8 + 148 * 6 = 896 bytes; unreliable payloads over 1000 bytes are dropped
Codec.HIT_REC = 4
Codec.HIT_PER_PACKET = 220  -- 888 bytes

local function packPos(x: number, z: number): number
	return clamp(floor(x * STEPS + 0.5), 0, 4095) + clamp(floor(z * STEPS + 0.5), 0, 4095) * 4096
end
Codec.packPos = packPos

function Codec.unpackPos(w: number): (number, number)
	return bit32.extract(w, 0, 12) / STEPS, bit32.extract(w, 12, 12) / STEPS
end

function Codec.writeHeader(b: buffer, kind: number, epoch: number, tick: number, count: number)
	buffer.writeu8(b, 0, kind)
	buffer.writeu8(b, 1, epoch % 256)
	buffer.writeu32(b, 2, tick)
	buffer.writeu16(b, 6, count)
end

-- Reads only the header, so a stale packet can be dropped before decoding: tick, epoch, kind, count
function Codec.peek(buf: buffer): (number, number, number, number)
	return buffer.readu32(buf, 2), buffer.readu8(buf, 1), buffer.readu8(buf, 0), buffer.readu16(buf, 6)
end

---------------------------------------------------------------- server: encode

-- Encodes one packet holding list[first .. first + count - 1] (count <= SNAP_PER_PACKET).
function Codec.encodeSnap(epoch: number, tick: number, list: { number }, first: number, count: number,
	px: { number }, pz: { number }, yaw: { number }, state: { number }): buffer
	local b = buffer.create(HDR + count * 6)
	Codec.writeHeader(b, 1, epoch, tick, count)
	local o = HDR
	for k = first, first + count - 1 do
		local slot = list[k]
		local y5 = floor((yaw[slot] / TAU) % 1 * 32 + 0.5) % 32
		buffer.writeu16(b, o, slot)
		buffer.writeu32(b, o + 2, packPos(px[slot], pz[slot]) + y5 * 16777216 + (state[slot] % 8) * 536870912)
		o += 6
	end
	return b
end

-- Event writers: write at offset o, return the next offset. The caller keeps 9 free bytes and the count.
function Codec.writeSpawn(b: buffer, o: number, slot: number, typeId: number, x: number, z: number, elite: boolean?): number
	buffer.writeu8(b, o, 1)
	buffer.writeu16(b, o + 1, slot)
	buffer.writeu8(b, o + 3, typeId % 128 + (if elite then 128 else 0))
	buffer.writeu32(b, o + 4, packPos(x, z))
	return o + 8
end

function Codec.writeDie(b: buffer, o: number, slot: number, cause: number): number
	buffer.writeu8(b, o, 2)
	buffer.writeu16(b, o + 1, slot)
	buffer.writeu8(b, o + 3, cause)
	return o + 4
end

function Codec.writePickupAdd(b: buffer, o: number, id: number, kind: number, x: number, z: number, tier: number): number
	buffer.writeu8(b, o, 3)
	buffer.writeu32(b, o + 1, id)
	buffer.writeu32(b, o + 5, packPos(x, z) + (kind % 8) * 16777216 + clamp(floor(tier), 0, 31) * 134217728)
	return o + 9
end

function Codec.writePickupTake(b: buffer, o: number, id: number, playerIdx: number): number
	buffer.writeu8(b, o, 4)
	buffer.writeu32(b, o + 1, id)
	buffer.writeu8(b, o + 5, playerIdx)
	return o + 6
end

-- Parallel arrays [1..count], count <= HIT_PER_PACKET. Damage is rounded, at least 1, at most 65535.
function Codec.encodeHit(epoch: number, tick: number, slots: { number }, damage: { number }, crit: { boolean }, count: number): buffer
	local b = buffer.create(HDR + count * 4)
	Codec.writeHeader(b, 3, epoch, tick, count)
	local o = HDR
	for k = 1, count do
		buffer.writeu16(b, o, slots[k] + (if crit[k] then 32768 else 0))
		buffer.writeu16(b, o + 2, clamp(floor(damage[k] + 0.5), 1, 65535))
		o += 4
	end
	return b
end

---------------------------------------------------------------- client: decode
-- All three return tick, epoch. With the optional expectEpoch, a packet from another run is skipped
-- without any callback (the return values are the same).

-- onEnemy(slot, x, z, yaw, state)
function Codec.decodeSnap(buf: buffer, onEnemy, expectEpoch: number?): (number, number)
	local epoch, tick = buffer.readu8(buf, 1), buffer.readu32(buf, 2)
	if buffer.readu8(buf, 0) ~= 1 or (expectEpoch and expectEpoch ~= epoch) then return tick, epoch end
	local o = HDR
	for _ = 1, buffer.readu16(buf, 6) do
		local w = buffer.readu32(buf, o + 2)
		onEnemy(buffer.readu16(buf, o), bit32.extract(w, 0, 12) / STEPS, bit32.extract(w, 12, 12) / STEPS,
			bit32.extract(w, 24, 5) * (TAU / 32), bit32.extract(w, 29, 3))
		o += 6
	end
	return tick, epoch
end

-- handlers: spawn(slot, typeId, x, z, elite), die(slot, cause), pickupAdd(id, kind, x, z, tier),
-- pickupTake(id, playerIdx). A missing handler is skipped. Records come in the order they happened.
function Codec.decodeEv(buf: buffer, handlers, expectEpoch: number?): (number, number)
	local epoch, tick = buffer.readu8(buf, 1), buffer.readu32(buf, 2)
	if buffer.readu8(buf, 0) ~= 2 or (expectEpoch and expectEpoch ~= epoch) then return tick, epoch end
	local onSpawn, onDie, onAdd, onTake = handlers.spawn, handlers.die, handlers.pickupAdd, handlers.pickupTake
	local o = HDR
	for _ = 1, buffer.readu16(buf, 6) do
		local op = buffer.readu8(buf, o)
		if op == 1 then
			local t, w = buffer.readu8(buf, o + 3), buffer.readu32(buf, o + 4)
			if onSpawn then
				onSpawn(buffer.readu16(buf, o + 1), t % 128, bit32.extract(w, 0, 12) / STEPS, bit32.extract(w, 12, 12) / STEPS, t >= 128)
			end
			o += 8
		elseif op == 2 then
			if onDie then onDie(buffer.readu16(buf, o + 1), buffer.readu8(buf, o + 3)) end
			o += 4
		elseif op == 3 then
			local w = buffer.readu32(buf, o + 5)
			if onAdd then
				onAdd(buffer.readu32(buf, o + 1), bit32.extract(w, 24, 3), bit32.extract(w, 0, 12) / STEPS,
					bit32.extract(w, 12, 12) / STEPS, bit32.extract(w, 27, 5))
			end
			o += 9
		elseif op == 4 then
			if onTake then onTake(buffer.readu32(buf, o + 1), buffer.readu8(buf, o + 5)) end
			o += 6
		else
			break -- unknown op: the rest of the batch cannot be parsed
		end
	end
	return tick, epoch
end

-- onHit(slot, damage, crit)
function Codec.decodeHit(buf: buffer, onHit, expectEpoch: number?): (number, number)
	local epoch, tick = buffer.readu8(buf, 1), buffer.readu32(buf, 2)
	if buffer.readu8(buf, 0) ~= 3 or (expectEpoch and expectEpoch ~= epoch) then return tick, epoch end
	local o = HDR
	for _ = 1, buffer.readu16(buf, 6) do
		local s = buffer.readu16(buf, o)
		onHit(s % 32768, buffer.readu16(buf, o + 2), s >= 32768)
		o += 4
	end
	return tick, epoch
end

return Codec
