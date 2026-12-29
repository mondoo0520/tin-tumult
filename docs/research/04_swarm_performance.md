# 04. 대군(horde) 시뮬레이션·복제·렌더링 설계

작성 2026-12-29. 대상: 깡통난장(Tin Tumult), 런당 적 200~400, 서버당 최대 6런·16명, 저사양 폰 포함.

**근거 표기**
- `[문서]` 현행 Roblox 공식 문서(2026-12-18 갱신본)에서 확인
- `[측정]` 이번 조사에서 직접 측정. Studio Edit, 개발 PC, 인스턴스 생성 없음. **실서버·폰 수치가 아니다**
- `[포럼]` DevForum 개인 측정·의견. 비공식
- `[추정]` 설계 판단. 실기 검증 전까지 가설

## 0. 요약

```
[Server, 런마다]                                   [Client, 자기 런만]
플랫 배열 sim 20Hz ─ 위치 스냅샷 10Hz ─ UnreliableRemoteEvent ─▶ 슬롯별 샘플 4개 링버퍼
  steering / grid / heightfield                                  175ms 과거를 보간
  무기·피격 판정       ─ 생성/사망/픽업 ─ RemoteEvent(배치) ─────▶ 풀링된 앵커 파트
  픽업·XP              ─ 피해 숫자 ─ UnreliableRemoteEvent ──────▶ BulkMoveTo 프레임당 1회
서버 Workspace에 적 인스턴스 0개
```

| 항목 | 값 | 근거 |
|---|---|---|
| sim tick | 20 Hz 고정, 조향은 절반씩 교대(개체당 10 Hz) | [추정]+[측정] |
| 스냅샷 | 10 Hz (먼 적은 5 Hz 옵션) | [추정] |
| 적 1마리 | **6 B**, 패킷 헤더 8 B | 아래 코덱 |
| 패킷 | 최대 148마리 = 896 B (한도 1,000 B) | [문서] 한도 |
| 400마리 10 Hz | 2,424 B/회, **약 24.6 KB/s/인** | [측정] 오버헤드 12 B/패킷 가정 |
| 적 상한 | 1/2/3/4인 = 200/260/320/400, 서버 합계 2,000 | [추정] |
| 픽업 상한 | 런당 300, 초과 시 병합 | [추정] |
| 적 투사체 | 런당 64 | [추정] |
| 보간 지연 | 3.5 tick = 175 ms | [측정] 시뮬레이션 |

## 1. 적 표현 방식 비교

| | (a) Humanoid 모델 | (b) 서버 앵커 파트 + BulkMoveTo | (c) 서버 데이터 + 클라 렌더 |
|---|---|---|---|
| 서버 비용 | 약 50체에 2 ms, 상태머신 끄면 0.45 ms [포럼] | Luau + 속성 복제 | 400체 step 0.23 ms [측정] |
| 네트워크 | 200체 약 110, 500체 약 160 KB/s [포럼] | 엔진이 결정, 주기·정밀도 제어 불가 | 400체 24.6 KB/s, 직접 제어 |
| 런별 격리 | 스트리밍 거리에 의존 | 스트리밍 거리에 의존 | 보낼 플레이어를 직접 고름 |
| 클라 비용 | 애니메이터·관절·FastCluster | 파트 수만큼 | 파트 수만큼 + 보간 0.16 ms [측정] |
| 결론 | 보스도 불필요 | 탈락 | **채택** |

- 공식 문서도 NPC가 많으면 Humanoid 대안, 클라이언트 애니메이션, 풀링을 권한다 [문서].
- (a) 2 ms/50체를 단순 비례하면 400체 16 ms로, 한 런이 서버 프레임 16.67 ms를 다 쓴다. 비례는 가정이다.
- `NextGenerationReplication`은 데이터와 물리를 한 스트림으로 합치며, NPC가 늘면 수신량도 는다는 보고에 Roblox 직원이 의도된 동작이라고 답했다 [포럼]. 적 인스턴스가 없는 (c)는 영향이 없다.
- 엘리트·보스도 같은 데이터 경로를 쓰고 클라 외형만 파트가 많은 모델로 바꾼다.

## 2. 복제

### 2.1 확인된 한도

| 항목 | 내용 | 근거 |
|---|---|---|
| `UnreliableRemoteEvent` 페이로드 | **1,000 B 초과 시 폐기**. Studio Output에 초과 바이트 표시. 900 B는 옛 수치(2025-03 상향) | [문서]/[포럼 공지] |
| 전달·순서 | 보장 없음. 혼잡·유실·리스너 없음이면 폐기 | [문서] |
| `RemoteEvent` | 신뢰·순서 보장. 서로 다른 RemoteEvent 사이에서도 순서 유지 | [문서] |
| 두 종류 사이 순서 | 보장 없음 → tick 번호 필수 | [문서] |
| 클라→서버 호출 | 종류별로 합산 약 500회/초/클라 | [문서] |
| 서버→클라 호출 횟수 | 문서화된 한도 없음 | - |
| 인당 대역폭 | **공식 권장치를 찾지 못함**. 약 50 KB/s는 오래된 포럼 수치 | [포럼] |
| buffer 전송 | 복사본 전달, 엔진이 압축. 실제 전송 크기를 미리 알기 어렵다 | [문서] |
| 호출 오버헤드 | 약 9 B + buffer 약 3 B | [포럼] |

목표: 런 플레이어 1인당 **평균 30 KB/s 이하, 순간 최대 40 KB/s**.

### 2.2 채널

| 채널 | 종류 | 주기 | 내용 | 예상 |
|---|---|---|---|---|
| `Snap` | Unreliable | 10 Hz | 적 위치 | 17~25 KB/s |
| `Ev` | RemoteEvent | 10 Hz 배치 | 생성, 사망, 픽업 생성/획득, 투사체, 무기 발동 | 2~4 KB/s |
| `Hit` | Unreliable | 10 Hz | slot u16 + damage u16, 최대 60건 | 최대 2.4 KB/s |
| `RunInit` | RemoteEvent | 1회 | 전체 상태 + heightfield | 약 33 KB + 상태 |

- 유실되면 안 되는 것은 `Ev`, 다음 값이 덮어쓰는 것은 `Snap`.
- 런 필터링: `FireAllClients` 금지. 런의 `players` 배열만 돌며 `FireClient`. 같은 buffer를 최대 4명에게 재사용하므로 인코딩은 런당 1회.
- 위치에 delta 압축은 쓰지 않는다. 유실 채널에서 delta는 기준 스냅샷 ack가 필요하다. 절대좌표 6 B로 목표 안에 든다.
- 부분 갱신은 **거리 단계**로 한다. 어느 플레이어로부터든 100 studs 이내는 매번, 밖은 slot 짝홀로 격번. 모의 측정에서 24.6 → 16.8 KB/s.

### 2.3 비트 배치

```
헤더 8 B : kind u8 | epoch u8 | tick u32 | count u16
적 6 B   : slot u16 | u32 { x:12, z:12, yaw:5, state:3 }
x,z      : 아레나 512 studs / 4096 = 0.125 stud 간격, 최대 오차 0.0625 [측정 확인]
y        : 보내지 않음. 클라가 같은 heightfield로 계산. 비행형은 타입별 고정 높이
```

| Ev 레코드 | 크기 |
|---|---|
| SPAWN op u8, slot u16, type u8, pos u32 | 8 B |
| DIE op u8, slot u16, cause u8 | 4 B |
| PICKUP_ADD op u8, id u16, u32{x12,z12,tier8} | 7 B |
| PICKUP_TAKE op u8, id u16, playerIdx u8 | 4 B |

**slot 재사용 규칙**: 죽은 slot은 1초 격리 후 재사용한다. 클라는 살아 있는 slot이면서 `tick > last[slot]`인 레코드만 받는다. 늦게 온 스냅샷이 새 적을 옛 위치로 옮기는 버그를 막는다. `epoch`은 이전 런의 패킷을 거른다.

### 2.4 코덱 (왕복 검증 완료)

```lua
--!native
--!optimize 2
-- ReplicatedStorage/Swarm/Codec
local HALF, HDR, REC, PER = 256, 8, 6, 148
local floor, clamp = math.floor, math.clamp
local Codec = {}

function Codec.packPos(x: number, z: number): number -- 아레나 로컬 좌표
	return clamp(floor((x + HALF) * 8 + 0.5), 0, 4095)
		+ clamp(floor((z + HALF) * 8 + 0.5), 0, 4095) * 4096
end

function Codec.unpackPos(w: number): (number, number)
	return bit32.extract(w, 0, 12) / 8 - HALF, bit32.extract(w, 12, 12) / 8 - HALF
end

-- list[1..n]: 이번에 보낼 slot 목록
function Codec.encode(epoch: number, tick: number, list: { number }, n: number,
	px: { number }, pz: { number }, yaw: { number }, state: { number }): { buffer }
	local out, k = {}, 1
	while k <= n do
		local c = math.min(PER, n - k + 1)
		local b = buffer.create(HDR + c * REC)
		buffer.writeu8(b, 0, 1)
		buffer.writeu8(b, 1, epoch)
		buffer.writeu32(b, 2, tick)
		buffer.writeu16(b, 6, c)
		local o = HDR
		for q = k, k + c - 1 do
			local i = list[q]
			local y5 = floor((yaw[i] / (2 * math.pi) % 1) * 32 + 0.5) % 32
			buffer.writeu16(b, o, i)
			buffer.writeu32(b, o + 2, Codec.packPos(px[i], pz[i]) + y5 * 2 ^ 24 + state[i] * 2 ^ 29)
			o += REC
		end
		out[#out + 1] = b
		k += c
	end
	return out
end
return Codec
```

## 3. 서버 시뮬레이션

### 3.1 예산 [측정]

| 마릿수 | step (격자+조향+분리+높이) | 최악 1회 | 반경 20 쿼리 24회 | 인코딩 |
|---|---|---|---|---|
| 200 | 0.118 ms | 0.270 | 0.039 | 0.030 |
| 300 | 0.173 ms | 0.366 | 0.049 | 0.041 |
| 400 | 0.232 ms | 0.430 | 0.059 | 0.050 |

6런 × 400 × 20 Hz이면 step만 초당 28 ms, 60 Hz 프레임당 평균 **0.46 ms**. 실서버가 3배 느리고 쿼리·이벤트를 더해도 2 ms 안팎으로 본다 [추정].

- 서버 heartbeat 상한 60, 프레임 예산 16.67 ms [문서]. 대군 전체 목표 **평균 2 ms, 경보 4 ms**.
- `--!native`는 서버와 **Android 클라**에서만 동작한다 [문서]. 수치 연산 모듈에만 붙인다.

### 3.2 고정 timestep + 런 분산

```lua
-- ServerScriptService/Horde/Scheduler  (구조 예시, 실서버 미실행)
local RunService = game:GetService("RunService")
local DT, MAX_CATCHUP = 1 / 20, 2
local runs = {} -- { acc, tick, players, sim }

local function addRun(run)
	run.acc = (#runs % 3) * (DT / 3) -- 60Hz 3프레임에 런을 분산
	run.tick = 0
	table.insert(runs, run)
end

RunService.Heartbeat:Connect(function(dt)
	debug.profilebegin("HordeSim")
	for _, run in runs do
		run.acc = math.min(run.acc + dt, DT * MAX_CATCHUP) -- 밀린 시간은 버린다
		while run.acc >= DT do
			run.acc -= DT
			run.tick += 1
			run.sim:step(run.tick)
			if run.tick % 2 == 0 then
				run.sim:flush(run.tick, run.players) -- Snap/Ev/Hit 10Hz
			end
		end
	end
	debug.profileend()
end)
return { addRun = addRun }
```

### 3.3 2D 공간 격자 (전수검사와 150회 비교, 불일치 0)

아레나가 유한하므로 해시 테이블 대신 밀집 배열 + 연결 리스트를 쓴다. 매 tick 재구축하며 할당이 없다.

```lua
--!native
--!optimize 2
-- Horde/Grid : 512x512 studs, 셀 8, 64x64
local HALF, CELL, DIM = 256, 8, 64
local clamp = math.clamp
local Grid = {}
Grid.__index = Grid

function Grid.new(maxN: number)
	return setmetatable({ head = table.create(DIM * DIM, 0), nxt = table.create(maxN, 0) }, Grid)
end

function Grid.rebuild(self, px: { number }, pz: { number }, alive: { number }, n: number)
	local head, nxt = self.head, self.nxt
	table.clear(head)
	for k = 1, n do
		local i = alive[k]
		local c = clamp((px[i] + HALF) // CELL, 0, DIM - 1)
			+ clamp((pz[i] + HALF) // CELL, 0, DIM - 1) * DIM + 1
		nxt[i] = head[c] or 0
		head[c] = i
	end
end

-- out에 slot을 채우고 개수를 반환. out은 호출자가 재사용
function Grid.query(self, px: { number }, pz: { number },
	x: number, z: number, r: number, out: { number }): number
	local head, nxt = self.head, self.nxt
	local x0, x1 = clamp((x - r + HALF) // CELL, 0, DIM - 1), clamp((x + r + HALF) // CELL, 0, DIM - 1)
	local z0, z1 = clamp((z - r + HALF) // CELL, 0, DIM - 1), clamp((z + r + HALF) // CELL, 0, DIM - 1)
	local r2, n = r * r, 0
	for cz = z0, z1 do
		for cx = x0, x1 do
			local i = head[cx + cz * DIM + 1]
			while i and i ~= 0 do
				local dx, dz = px[i] - x, pz[i] - z
				if dx * dx + dz * dz <= r2 then
					n += 1
					out[n] = i
				end
				i = nxt[i]
			end
		end
	end
	return n
end
return Grid
```

### 3.4 조향 + 분리

- 가장 가까운 플레이어 방향 + 분리. 분리는 자기 셀과 가까운 이웃 3셀, 셀당 최대 4마리만 본다. 밀집해도 비용 상한이 고정된다.
- 벽이 있는 아레나는 8-stud 격자에서 플레이어 전원을 시작점으로 BFS한 flow field를 2 Hz로 갱신하고, 직진 방향 대신 셀의 방향을 읽는다. `PathfindingService`를 적마다 부르지 않는다.

```lua
-- Sim:step 핵심부 (측정에 쓴 로직)
for k = 1, n do
	local i = alive[k]
	local x, z = px[i], pz[i]
	if i % 2 == tick % 2 then -- 절반씩 재계산
		local best, bx, bz = math.huge, 0, 0
		for p = 1, playerCount do
			local dx, dz = plx[p] - x, plz[p] - z
			local d = dx * dx + dz * dz
			if d < best then best, bx, bz = d, dx, dz end
		end
		local inv, sx, sz = 1 / math.sqrt(best + 1e-4), 0, 0
		local cx0, cz0 = clamp((x + HALF) // CELL, 0, DIM - 1), clamp((z + HALF) // CELL, 0, DIM - 1)
		local ox = if (x + HALF) % CELL < CELL / 2 then -1 else 1
		local oz = if (z + HALF) % CELL < CELL / 2 then -1 else 1
		for q = 0, 3 do
			local cx, cz = cx0 + (q % 2) * ox, cz0 + (q // 2) * oz
			if cx >= 0 and cx < DIM and cz >= 0 and cz < DIM then
				local j, cap = head[cx + cz * DIM + 1], 4
				while j and j ~= 0 and cap > 0 do
					if j ~= i then
						local dx, dz = x - px[j], z - pz[j]
						local d2 = dx * dx + dz * dz
						if d2 < 12.25 then -- 간격 3.5 studs
							local d = math.sqrt(d2)
							local w = (3.5 - d) / (d + 0.05)
							sx += dx * w
							sz += dz * w
						end
					end
					cap -= 1
					j = nxt[j]
				end
			end
		end
		local sp = if best > 9 then speed[i] else 0
		local vxi, vzi = bx * inv * sp + sx * 4, bz * inv * sp + sz * 4
		local v2, vmax = vxi * vxi + vzi * vzi, speed[i] * 1.33
		if v2 > vmax * vmax then
			local s = vmax / math.sqrt(v2)
			vxi *= s
			vzi *= s
		end
		vx[i], vz[i] = vxi, vzi
	end
	px[i] = clamp(x + vx[i] * DT, -HALF, HALF - 0.13)
	pz[i] = clamp(z + vz[i] * DT, -HALF, HALF - 0.13)
	py[i] = height:at(px[i], pz[i])
end
```

### 3.5 지면 높이: heightfield + 분산 raycast

- 4-stud 간격 129×129, `i16`(1/64 stud) = **33,282 B**. raycast는 적 수와 무관하게 아레나 로드 때 한 번.
- raycast 1,000회 1.37 ms [측정, 거의 빈 플레이스. 실제 맵은 더 비쌈]. 프레임당 256회면 16,641점이 65프레임, 약 1.1초.
- 같은 아레나를 복제했으면 heightfield도 공유한다.
- 한계: 한 (x, z)에 높이 하나. 다리 밑·다층 구조는 적 진입 금지 셀로 막거나 아레나에서 뺀다.
- 클라에는 `RunInit`으로 보낸다. 클라가 직접 raycast하면 스트리밍 안 된 땅에서 틀린다.

```lua
-- ReplicatedStorage/Swarm/HeightField   (at()은 측정에 사용, 샘플링부는 미실행)
local HALF, GS, GD = 256, 4, 129
local HeightField = {}
HeightField.__index = HeightField

function HeightField.fromBuffer(b: buffer)
	return setmetatable({ b = b, dirty = {} }, HeightField)
end

local function sample(b: buffer, ix: number, iz: number, origin: Vector3, params: RaycastParams)
	local from = origin + Vector3.new(ix * GS - HALF, 200, iz * GS - HALF)
	local hit = workspace:Raycast(from, Vector3.new(0, -400, 0), params)
	local y = if hit then hit.Position.Y - origin.Y else 0
	buffer.writei16(b, (iz * GD + ix) * 2, math.clamp(math.round(y * 64), -32768, 32767))
end

-- 서버 전용, yield함. 적이 나오기 전에 호출. params는 지형/바닥만 Include
function HeightField.build(origin: Vector3, params: RaycastParams, perFrame: number)
	local b = buffer.create(GD * GD * 2)
	for k = 0, GD * GD - 1 do
		sample(b, k % GD, k // GD, origin, params)
		if (k + 1) % perFrame == 0 then task.wait() end
	end
	return HeightField.fromBuffer(b)
end

-- 바닥이 바뀐 점만 dirty에 {ix, iz}로 넣고 tick마다 조금씩 재샘플
function HeightField.refresh(self, origin: Vector3, params: RaycastParams, budget: number)
	for _ = 1, math.min(budget, #self.dirty) do
		local c = table.remove(self.dirty)
		sample(self.b, c[1], c[2], origin, params)
	end
end

function HeightField.at(self, x: number, z: number): number
	local b = self.b
	local gx = math.clamp((x + HALF) / GS, 0, GD - 1.001)
	local gz = math.clamp((z + HALF) / GS, 0, GD - 1.001)
	local ix, iz = math.floor(gx), math.floor(gz)
	local fx, fz = gx - ix, gz - iz
	local o = (iz * GD + ix) * 2
	local a, c = buffer.readi16(b, o), buffer.readi16(b, o + GD * 2)
	local top = a + (buffer.readi16(b, o + 2) - a) * fx
	local bot = c + (buffer.readi16(b, o + GD * 2 + 2) - c) * fx
	return (top + (bot - top) * fz) / 64
end
return HeightField
```

i16의 범위는 원점 기준 ±512 studs. 바닥 변화를 refresh했으면 그 점의 값을 `Ev`로 클라에도 보낸다.

### 3.6 Parallel Luau

**처음에는 쓰지 않는다.** 이 규모의 계산은 직렬로 예산 안이다. 제약 [문서]:
- 같은 Actor 안의 스크립트는 서로 직렬. 병렬 효과를 내려면 Actor가 여러 개 필요
- 병렬 구간에서 `require()` 불가, 인스턴스 쓰기 대부분 불가
- `WorldRoot:Raycast`는 Safe. `BulkMoveTo`, `FireClient`는 Unsafe라 직렬 구간 필요
- buffer는 Actor 간 공유가 안 되고 복사된다. 공유는 `SharedTable`

대비책: 런끼리 상태를 공유하지 않으므로 나중에 **런 1개 = Actor 1개**로 옮길 수 있다. 그래서 Sim은 입력(플레이어 위치 배열)과 출력(buffer)만으로 통신하게 짠다. 전환 조건은 `HordeSim` 평균 4 ms 초과.

## 4. 클라이언트 렌더링

### 4.1 파트 예산 [추정, 폰 검증 필수]

| 단계 | 거리 | 파트/마리 | 최대 수 | 갱신 |
|---|---|---|---|---|
| Near | 60 studs 이내 | 3 (몸통, 다리 2) | 폰 30 / PC 80 | 매 프레임 |
| Mid | 60~140 | 1 | 나머지 | 매 프레임 |
| Far | 140 초과 | 1 | 나머지 | 2~3프레임마다 |
| 엘리트 | - | 8 이하 | 6 | 매 프레임 |
| 보스 | - | 25 이하 | 1 | 매 프레임 |

폰 최대: 적 400 + Near 추가 60 + 엘리트·보스 약 75 = **약 535 파트**.

- 문서 예시의 드로우콜 1,000 / 삼각형 100만은 기준 기기를 정하는 **예**이지 공식 한도가 아니다 [문서]. 폰 목표는 전체 드로우콜 500, 삼각형 30만으로 잡는다 [추정].
- 같은 MeshContent + 같은 텍스처/SurfaceAppearance는 한 드로우콜로 묶인다 [문서]. 잡몹 메시 6종 이하, 텍스처 아틀라스 1장. 메시당 삼각형 500 이하(Near 몸통 800 이하).
- 색 변형이 인스턴싱을 깨는지는 문서로 확인하지 못했다. 측정 전까지 색도 종류별로 고정.
- 스킨드 메시는 쓰지 않는다. Humanoid 없는 Model에서 움직이면 FastCluster 재구축 비용이 든다 [문서]. 걷기는 좌우 기울임 + 위아래 흔들림을 CFrame으로 만든다. 깡통 로봇에 어울리고 거의 공짜다.
- SLIM은 **적에 못 쓴다**. NPC, 애니메이션 모델, 런타임 생성 모델이 모두 제외 대상이다 [문서]. 아레나 정적 소품에만 쓴다.

### 4.2 이동 API

| 방법 | 판단 |
|---|---|
| `workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)` | **채택**. 프레임당 1회. 두 배열 길이가 같아야 한다 |
| `Model:PivotTo` | 엘리트·보스 정도의 소수에만 |
| 개별 `CFrame` 대입 | 문서는 대부분 이걸로 충분하다고 하지만, 수백 개를 매 프레임이면 Bulk가 맞다 |

파트 속성: `Anchored=true`, `CanCollide=false`, `CanTouch=false`, `CanQuery=false`, `CastShadow=false`, `Massless=true`, `CollisionFidelity=Box`(에셋 단계에서 설정). 부모는 클라가 만든 Folder. 클라 생성 인스턴스는 서버 인스턴스 아래에 두지 않는 한 스트림 아웃되지 않는다 [문서].

풀: 로딩 때 종류별로 미리 만들고 `Destroy` 하지 않는다. 반납할 때는 `y = +5000`으로 옮긴다. 이 플레이스의 `FallenPartsDestroyHeight`가 -500이므로 아래쪽 보관은 피한다.

### 4.3 디코드 + 보간

모의망 테스트 [측정]: 5% 유실, 50~90 ms 지연, 순서 뒤바뀜, 400마리.

| | 대역폭 | 평균 오차 | 최대 오차 | 프레임당 최대 이동 (정상 0.2) |
|---|---|---|---|---|
| 전부 10 Hz | 24.6 KB/s | 0.04 studs | 0.26 | 0.41 |
| 근 10 / 원 5 Hz | 16.8 KB/s | 0.04 studs | 2.65 | 2.87 |

먼 적은 유실이 겹치면 드물게 약 3 studs 튄다. 100 studs 밖이라 허용하되, 눈에 띄면 렌더 위치 이동량을 프레임당 1 stud로 제한한다. 400마리 보간 + CFrame 생성은 0.16 ms(PC).

```lua
--!native
--!optimize 2
-- StarterPlayerScripts/Swarm/View  (new~sample은 위 모의망에서 검증)
local DT, DELAY, MAX_EXTRA, HALF, HDR, REC = 1 / 20, 3.5, 4, 256, 8, 6
local View = {}
View.__index = View

function View.new(epoch: number)
	return setmetatable({ epoch = epoch, offset = nil :: number?, alive = {}, last = {}, h = {},
		t = {}, x = {}, z = {}, yaw = {}, state = {} }, View)
end

local function push(self, slot: number, tick: number, x: number, z: number)
	local h = self.h[slot] % 4 + 1
	local o = (slot - 1) * 4 + h
	self.t[o], self.x[o], self.z[o] = tick, x, z
	self.h[slot], self.last[slot] = h, tick
end

function View.spawn(self, slot: number, tick: number, x: number, z: number) -- Ev: SPAWN
	for k = 1, 4 do self.t[(slot - 1) * 4 + k] = -1 end
	self.h[slot], self.alive[slot] = 0, true
	push(self, slot, tick, x, z)
end

function View.kill(self, slot: number) -- Ev: DIE
	self.alive[slot] = nil
end

function View.onSnapshot(self, b: buffer, now: number)
	if buffer.readu8(b, 0) ~= 1 or buffer.readu8(b, 1) ~= self.epoch then return end
	local tick = buffer.readu32(b, 2)
	-- 가장 빨리 도착한 패킷을 시계 기준으로 삼고, 늦은 쪽으로는 1%씩만 따라간다
	local s, off = now - tick * DT, self.offset
	self.offset = if off == nil or s < off then s else off + (s - off) * 0.01
	local o = HDR
	for _ = 1, buffer.readu16(b, 6) do
		local slot, w = buffer.readu16(b, o), buffer.readu32(b, o + 2)
		if self.alive[slot] and tick > self.last[slot] then
			push(self, slot, tick, bit32.extract(w, 0, 12) / 8 - HALF, bit32.extract(w, 12, 12) / 8 - HALF)
			self.yaw[slot] = bit32.extract(w, 24, 5) * (2 * math.pi / 32)
			self.state[slot] = bit32.extract(w, 29, 3)
		end
		o += REC
	end
end

function View.renderTick(self, now: number): number
	return (now - (self.offset or now)) / DT - DELAY
end

function View.sample(self, slot: number, rt: number): (number, number)
	local base, h = (slot - 1) * 4, self.h[slot]
	local T, X, Z = self.t, self.x, self.z
	local b = base + h
	for back = 1, 3 do
		local a = base + (h - back - 1) % 4 + 1
		if T[a] < 0 or T[a] >= T[b] then break end
		if rt >= T[a] then
			local span = T[b] - T[a]
			local f = math.min((rt - T[a]) / span, 1 + MAX_EXTRA / span) -- 외삽 최대 200ms
			return X[a] + (X[b] - X[a]) * f, Z[a] + (Z[b] - Z[a]) * f
		end
		b = a
	end
	return X[b], Z[b]
end
return View
```

```lua
-- StarterPlayerScripts/Swarm/Renderer  (구조 예시, 실기 미실행)
local RunService = game:GetService("RunService")
local FAR = 140
local PARK = CFrame.new(0, 5000, 0)
local free: { [number]: { BasePart } } = {} -- 종류별 풀. 로딩 때 채운다
local partOf: { [number]: BasePart } = {}
local typeOf: { [number]: number } = {}
local rotY: { [number]: number } = {}
local parts, cfs = {}, {} -- 매 프레임 재사용

local function acquire(slot: number, kind: number)
	partOf[slot], typeOf[slot] = table.remove(free[kind]), kind -- 풀이 비면 nil: 그리지 않음
end

local function release(slot: number)
	local p = partOf[slot]
	if p then
		p.CFrame = PARK
		table.insert(free[typeOf[slot]], p)
	end
	partOf[slot] = nil
end

local function start(view, height, origin: Vector3)
	local frame = 0
	return RunService.PreRender:Connect(function(dt: number)
		debug.profilebegin("SwarmRender")
		frame += 1
		table.clear(parts)
		table.clear(cfs)
		local now = os.clock()
		local rt, n = view:renderTick(now), 0
		local cam = workspace.CurrentCamera.CFrame.Position - origin
		local turn = 1 - math.exp(-12 * dt)
		for slot, part in partOf do
			local x, z = view:sample(slot, rt)
			local dx, dz = x - cam.X, z - cam.Z
			if dx * dx + dz * dz < FAR * FAR or (slot + frame) % 3 == 0 then
				local target = view.yaw[slot] or 0
				local cur = rotY[slot] or target
				cur += ((target - cur + math.pi) % (2 * math.pi) - math.pi) * turn
				rotY[slot] = cur
				local w = math.sin(now * 9 + slot)
				n += 1
				parts[n] = part
				-- 메시 앞면이 -Z이므로 서버의 yaw = atan2(vx, vz)에 pi를 더한다
				cfs[n] = CFrame.new(origin.X + x, origin.Y + height:at(x, z) + math.abs(w) * 0.25, origin.Z + z)
					* CFrame.Angles(0, cur + math.pi, w * 0.12)
			end
		end
		if n > 0 then
			workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
		end
		debug.profileend()
	end)
end
return { start = start, acquire = acquire, release = release, free = free }
```

`release` 때 `rotY[slot] = nil`도 함께 하면 재사용된 slot이 이전 방향에서 돌기 시작하지 않는다. 연결: `Snap.OnClientEvent:Connect(function(b) view:onSnapshot(b, os.clock()) end)`. 메시 피벗은 발바닥 기준으로 맞춘다.

### 4.4 VFX 상한 [추정]

| | 폰 | PC |
|---|---|---|
| 피해 숫자 `BillboardGui` 풀 | 12 | 32 |
| 활성 `ParticleEmitter` | 12 | 32 |
| 살아 있는 파티클 | 250 | 1,000 |
| 투사체·탄 외형 | 40 | 100 |
| 동시 사망 연출 | 10 | 30 |
| 그림자 켠 `Light` | 0 | 2 |

- 살아 있는 파티클 ≈ `Rate × Lifetime` [문서]. 이미터는 켜 두지 말고 풀링한 뒤 `:Emit(n)`. 파티클은 배칭이 잘 안 되고 이미터 속성 변경도 비싸다 [문서].
- 피해 숫자: 같은 적은 0.15초 동안 합산. 치명타 > 엘리트 > 가까운 적 순으로 표시하고, 꽉 차면 버린다.
- 체력바는 엘리트·보스만. 잡몹은 피격 시 크기 펄스 대신 짧은 기울임으로 표시한다(크기 변경은 비용이 더 클 수 있음).
- 반투명 겹침은 폰에서 특히 비싸다. 장판은 불투명 링으로.
- `SavedQualityLevel`로 이펙트를 분기하지 말라고 문서가 권한다 [문서]. 대신 최근 2초 평균 프레임 시간으로 상한을 낮춘다: 22 ms 초과 2초 → 한 단계 내림, 17 ms 미만 10초 → 올림.

## 5. 픽업 (XP 조각)

- **서버가 전부 결정한다.** 클라의 "먹었다" 요청 리모트를 아예 두지 않으므로 검증할 입력도 없다.
- 서버: 10 Hz로 플레이어마다 픽업용 Grid를 자석 반경 쿼리 → 바로 획득 처리, XP 가산 → `PICKUP_TAKE`.
- 클라: 이벤트를 받으면 0.25~0.35초 동안 플레이어에게 빨려 가는 연출. 경험치 바는 연출이 끝날 때 올린다. 서버 확정이 먼저라 롤백이 없다.
- 대기 중인 픽업은 움직이지 않으므로 네트워크 0. 회전·둥실거림은 카메라 60 studs 안의 최대 80개만.
- 상한 300. 넘으면 가장 가까운 기존 조각에 가치를 합치고 등급을 올린다. XP 총량은 보존된다.
- 대역폭: 초당 40개 생성 + 40개 획득 = 40 × (7+4) = **440 B/s**.
- 전체 흡수 아이템: 300 × 4 B = 1.2 KB. 전용 op 하나(`TAKE_ALL playerIdx`)로 보내면 2 B.

## 6. 피격 판정

- 물리 `Touched`를 쓰지 않는다. 서버가 10 Hz로 플레이어마다 `Grid.query(접촉 반경)` + 높이차 4 studs 이내 확인.
- 한 번에 가장 센 피해 하나만 적용, i-frame 0.5초. 400마리에 둘러싸여도 초당 최대 2회.

```lua
-- 구조 예시. now = run.tick * DT
if now >= pl.iframeUntil then
	local n, worst = grid:query(px, pz, pl.x, pl.z, 3.2, hits), 0
	for k = 1, n do
		local i = hits[k]
		if math.abs(py[i] - pl.footY) < 4 then worst = math.max(worst, contactDmg[i]) end
	end
	if worst > 0 then
		pl.iframeUntil = now + 0.5
		applyDamage(pl, worst)
	end
end
```

- **지연 문제**: 화면의 적은 서버보다 약 175 ms + 편도 지연만큼 과거다. 속도 12 studs/s면 약 2.5~3 studs 어긋난다. 대응: 접촉 반경을 외형보다 작게, 접촉 후 0.2초 유지돼야 피해, 원거리·돌진 공격은 0.6초 이상 예고. 예고 장판은 서버 tick 기준으로 보낸다.
- 적 투사체: 서버는 `origin + dir * speed * t`로 계산하고, 클라에는 발사 이벤트 1회만 보낸다.
- 예측 허용: 자기 무기의 발사음·총구 연출, 발사 모션, 피격 화면 흔들림. 예측 금지: 적 HP, 사망, XP, 드롭, 플레이어 HP.
- 플레이어 위치는 서버의 HumanoidRootPart를 읽는다. 기본 권한 모델에서는 위치를 클라가 정하므로 속도 검사 또는 Server Authority가 필요하다(8절).

## 7. 한 서버에 아레나 여러 개

| Workspace 속성 | 값 | 이유 |
|---|---|---|
| `StreamingEnabled` | true | 현재 플레이스도 true |
| `StreamingMinRadius` | 64 | 문서 권장 기본값 |
| `StreamingTargetRadius` | 512 | 문서 권장은 1024. 메모리를 위해 낮춤. 아레나 가장자리가 비어 보이면 768 |
| `StreamOutBehavior` | Opportunistic | 로비로 돌아온 뒤 아레나 메모리 회수 |
| `ModelStreamingBehavior` | Improved | 문서 권장 |
| `StreamingIntegrityMode` | PauseOutsideLoadedArea | 문서 권장 |

이 속성들은 스크립트로 못 바꾸고 Studio에서 설정한다 [문서].

- 배치: 로비 (0, 0, 0), 아레나 6개를 반경 **4,096** 원에 60° 간격. 이웃 중심 간 거리도 4,096이라 512 반경은 물론 1,024에서도 겹치지 않는다.
- 다른 런의 적은 애초에 전송하지 않으므로 화면·메모리·대역폭 비용이 0이다. 서버가 `Sound`나 VFX 인스턴스를 만들면 이 격리가 깨지니 금지.
- 이동: 서버에서 `Player:RequestStreamAroundAsync(pos, timeOut)` → `RunInit` 전송 → 클라 준비 신호 → `character:PivotTo()`. 이 호출은 yield하고 로드를 보장하지 않으므로 타임아웃 5초와 로딩 화면을 둔다.
- `AddReplicationFocus`는 쓰지 않는다. 포커스마다 서버·클라 부담이 는다 [문서].
- 아레나는 **편집 단계에서 미리 배치**한다. SLIM은 런타임에 생성·복제한 모델에 적용되지 않는다 [문서]. 같은 메시 ID를 재사용해 메모리를 공유한다.
- 서버 메모리: 6.25 GiB + 100 MiB × 최대 접속자. 16명이면 약 7.8 GiB, 50% 미만 유지 권장 [문서]. 대시보드 기준 3 GB 이하도 함께 본다 [문서]. 대군 배열은 런당 수백 KB 수준이라 문제가 아니다.
- 런 종료: 적·픽업·이벤트 큐 배열을 비우고 `epoch = epoch % 255 + 1`. 클라 풀은 유지.

## 8. Server Authority의 영향

**대군 자체는 영향받지 않는다.** 예측과 롤백은 Simulation Access가 있는 속성과 예측 대상 인스턴스의 속성에 적용된다. 우리 적은 서버 배열이고 클라 외형은 로컬 장식이다.

- 적을 `BindToSimulation`에 넣지 않는다. 재시뮬레이션마다 비용이 곱해져 폰에서 입력 지연으로 돌아온다.
- 적을 attribute로 복제하지 않는다. 인스턴스가 필요하고 인스턴스당 64개까지만 복제된다 [문서].
- RemoteEvent는 그대로 쓸 수 있다. 다만 속성 복제와 순서가 보장되지 않는다 [문서]. 리모트는 `Heartbeat`에서 발사하고 시뮬레이션 콜백 안에서는 쏘지 않는다.
- 적용 대상은 **플레이어 이동·대시**다. 랭킹이 있는 게임이라 속도핵 방지 가치가 있다. 단, 켜면 Deferred 시그널, 고정 시뮬레이션, 입력 액션 시스템, NextGenerationReplication 등이 함께 켜진다 [문서].
- 넉백·감속처럼 적이 플레이어를 움직이는 효과는 서버만 아는 사건이라 예측이 틀린다. 작고 부드럽게 주거나 예고를 넣는다. 적과 플레이어의 몸 충돌은 없앤다.
- 권장: 이동 담당 파트가 Server Authority 기준으로 설계하되, 저사양 폰에서 비용을 재고 확정. 대군 모듈은 어느 쪽이든 같은 코드.
- 현재 플레이스의 `AuthorityMode`는 `Automatic`이다 [확인].

## 9. 측정과 예산

| 지표 | 보는 곳 | 목표 | 경보 |
|---|---|---|---|
| 서버 heartbeat | `Stats.HeartbeatTime`, 콘솔 Server Jobs | 60 Hz | 1분 평균 55 미만 |
| `HordeSim` | MicroProfiler, `debug.profilebegin` | 평균 2 ms | 4 ms |
| 서버 전체 CPU | Performance 대시보드 | 8 ms | 12 ms |
| 클라 수신 | `Stats.DataReceiveKbps` (단위는 KB/s로 설명됨) | 평균 30 | 40 |
| 서버 송신 합계 | `Stats.DataSendKbps` | 480 이하(16명) | 640 |
| data ping − network ping | Shift+F3 | 30 ms 이내 | 80 ms (큐 적체) |
| 폰 프레임 | `Stats.FrameTime` | 33 ms (30 FPS) 하한, 목표 22 ms | 40 ms |
| PC 프레임 | 〃 | 16.67 ms | 20 ms |
| 폰 `SwarmRender` | MicroProfiler | 3 ms | 5 ms |
| 드로우콜/삼각형 | `Stats.SceneDrawcallCount`, `SceneTriangleCount` | 500 / 30만 | 1,000 / 100만 |
| 폰 메모리 | `Stats:GetTotalMemoryUsageMb()` | 1.0 GB | 1.3 GB |

기기: Android가 이용자의 약 65%, 그중 약 60%가 RAM 2~4 GB다 [문서]. 문서가 예로 든 Moto G05, Oppo A18급 한 대를 기준 기기로 정한다. Studio 에뮬레이터는 메모리·프레임 판단에 쓰지 않는다.

**첫 주 검증 순서**
1. 폰에서 `BulkMoveTo` 400 / 535 / 800파트 프레임 비용 → 4.1 표 확정
2. 게시한 빈 서버에서 6런 × 400 더미 sim → 3.1을 실서버 값으로 교체
3. `Snap` 실제 수신량과 896 B 패킷 폐기 여부
4. 네트워크 시뮬레이션 3G/4G, 유실 5%에서 보간 확인
5. 폰 15분 연속 플레이로 발열 저하 확인

**자동 완화 (서버)**: `HordeSim` 4 ms 또는 heartbeat 55 미만이 5초 지속되면 ① 신규 적 상한 25% 감소, 남은 적의 체력·XP를 올려 총량 유지 ② 먼 적 스냅샷 5 Hz ③ 새 런 시작 대기. 이미 나온 적은 지우지 않는다.

최적화 후에도 CPU가 모자라면 Extended Services for Compute(인당 CPU 2배 이상, 월 10만 플레이시간 무료 후 시간당 $0.001) [문서] 또는 런을 예약 서버로 분리한다.

## 10. 미검증 항목

- 폰 렌더 비용과 4.1, 4.4의 모든 상한
- 실서버 CPU: 측정은 개발 PC의 Studio Edit에서 했다
- 인당 대역폭의 실제 한계와 초과 시 거동
- buffer 압축 후 실제 크기. 896 B는 원시 크기 + 약 12 B로 한도 안이지만 `Snap` 유실률로 확인
- Renderer, Scheduler, heightfield 샘플링부는 구조 예시이며 실행하지 않았다

## 11. 출처

공식(create.roblox.com/docs): `performance-optimization/{design,identify,improve,test-on-hardware}`, `scripting/events/remote`, `scripting/multithreading`, `luau/native-code-gen`, `workspace/streaming`, `workspace/streaming/{slim,techniques}`, `projects/server-authority`, `cloud-services/extended-services`, `production/analytics/performance`, `reference/engine/classes/{UnreliableRemoteEvent,WorldRoot,Stats,Player,ParticleEmitter}`, `reference/engine/libraries/buffer`

포럼(비공식):
- [커스텀 NPC 복제 대역폭 측정](https://devforum.roblox.com/t/performance-tips-network-bandwidth-client-framerate-etc-for-custom-npc-replication/4202236)
- [Humanoid 서버 비용](https://devforum.roblox.com/t/exploring-a-bit-of-performance-on-humanoids/4598686)
- [NextGenerationReplication과 NPC 수신량](https://devforum.roblox.com/t/workspacenextgenerationreplication-will-make-network-recive-be-affected-by-npc-amounts/4186233)
- [UnreliableRemoteEvent 공지와 한도 변경](https://devforum.roblox.com/t/introducing-unreliableremoteevents/2724155)
- [50 KB/s 언급(2021)](https://devforum.roblox.com/t/network-optimization-2021-preventing-high-latency-reducing-lag/1046078)

## 결정 권고

1. **적은 서버 배열 데이터, 외형은 클라 풀.** 런당 400과 런별 격리를 동시에 만족하는 유일한 방식이다.
2. **sim 20 Hz, 스냅샷 10 Hz, 보간 지연 175 ms.** 모의 유실 5%에서 평균 오차 0.04 studs였다.
3. **적당 6 B 절대좌표, 패킷당 148마리, y 미전송.** 유실에 강하고 1,000 B 한도에 여유가 있다.
4. **위치는 `UnreliableRemoteEvent`, 생성·사망·픽업은 배치한 `RemoteEvent`.** 덮어쓸 값과 잃으면 안 되는 사건을 나눈다.
5. **인당 평균 30 KB/s 이하.** 공식 수치가 없어 비공식 50 KB/s보다 낮게 잡는다.
6. **적 상한 200/260/320/400(1~4인), 서버 2,000.** CPU보다 폰 렌더링이 먼저 막힌다.
7. **지면은 4-stud heightfield, 아레나는 단층.** raycast 비용이 적 수와 무관해진다. 레벨 디자인에 바로 공유할 것.
8. **Parallel Luau는 보류, 런 단위로 격리해 작성.** 직렬로 충분하고 필요하면 런을 Actor로 옮긴다.
9. **폰은 잡몹 1파트, 근접 30마리만 3파트, `BulkMoveTo` 1회.** 총 535파트 안팎으로 묶는다.
10. **잡몹 메시 6종 이하, 텍스처 1장, 스킨드 메시 금지.** 인스턴싱을 살리고 FastCluster 재구축을 피한다.
11. **픽업은 서버가 획득까지 결정.** 클라 요청이 없으니 조작할 입력도 없다.
12. **피격은 서버 거리 판정 + i-frame 0.5초 + 예고.** 물리 접촉 비용을 없애고 175 ms 지연을 가린다.
13. **아레나 6개를 반경 4,096에 미리 배치, TargetRadius 512.** 스트리밍만으로 분리되고 SLIM도 쓸 수 있다.
14. **Server Authority는 플레이어 이동에만.** 대군에는 이득 없이 재시뮬레이션 비용만 늘린다.
15. **첫 주에 저사양 폰과 게시 서버에서 재측정.** 가장 큰 미지수가 폰 렌더링이다.
