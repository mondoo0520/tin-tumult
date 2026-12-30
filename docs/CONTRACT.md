# 깡통난장 (Tin Tumult) 공용 설계 계약서 v1

파트를 나눠 동시에 만드는 사람(에이전트) 모두가 지키는 약속이다. 여기 적힌 경로, 함수 이름, 페이로드는 바꾸지 않는다. 바꿔야 하면 코드를 고치지 말고 보고서에 적는다.

## 0. 원칙

- **오리지널 게임이다.** 이름, 캐릭터, 적, 무기, 맵, 문구, 모양은 전부 우리 창작이다 (`docs/research/01_genre_design.md` 2부). 다른 게임의 고유명사, 문구, 에셋을 쓰지 않는다.
- 3인칭 3D 떼몹 생존 로그라이트. 무기는 자동 발동, 플레이어는 이동과 선택만 한다.
- 전투, 보상, 점수는 **서버가 판정**한다. 클라이언트는 입력과 표현만 한다.
- 한 플레이스 안에 로비(원점 근처)와 아레나 6개가 있다. 한 서버가 런 여러 개를 동시에 돌린다.
- 미게시 Studio에서 전부 돌아가야 한다. DataStore는 `Backend` 폴백으로 처리한다.
- 조사 문서: `docs/research/01~04`. 자기 파트에 해당하는 문서는 반드시 읽는다. 계약서와 조사 문서가 다르면 **계약서가 이긴다**.

## 1. 경로와 담당

스텁은 이미 만들어져 있고 내용은 정확히 `return {} -- STUB` 한 줄이다. 자기 담당 스텁을 채운다. 자기 모듈 아래에 자식 ModuleScript를 더 만드는 것은 자유다.

| 경로 | 담당 |
|---|---|
| `ReplicatedStorage.Shared.Config`, `Curves`, `Net`, `Types`, `Util.Signal` | LEAD (완성됨, 수정 금지) |
| `ReplicatedStorage.Shared.Defs.Enemies` | LEAD 작성. DIRECTOR가 필드 추가 가능 (기존 필드와 typeId 변경 금지) |
| `ReplicatedStorage.Shared.Defs.Weapons` | WEAPONS (뼈대 있음. 필드 추가) |
| `ReplicatedStorage.Shared.Defs.Modules`, `Defs.Characters`, `Defs.Parts`, `Shared.StatCalc` | PLAYER |
| `ReplicatedStorage.Shared.Defs.Workbench` | DATA |
| `ReplicatedStorage.Shared.Defs.Timeline` | DIRECTOR |
| `ReplicatedStorage.Shared.Codec`, `Shared.Heightfield` | ENEMY |
| `ReplicatedStorage.Shared.MoveMath` | MOVE |
| `ReplicatedStorage.Assets` (적·이펙트 외형) | RENDER |
| `ServerScriptService.Server` (엔트리), `Server.Systems.RunHost` | LEAD (완성됨, 수정 금지) |
| `Server.Systems.Backend`, `MockStore`, `PlayerData`, `Leaderboards`, `Progression` | DATA |
| `Server.Systems.Lobby` + 월드 전체 (`workspace.Lobby`, `workspace.Arenas`, Terrain, Lighting, `ServerStorage.Templates`) | WORLD |
| `Server.Systems.Characters`, `Server.Systems.MoveAudit` | MOVE |
| `Server.Run.EnemySim`, `Server.Run.Replication` | ENEMY |
| `Server.Run.Director`, `Server.Run.EnemyAI` | DIRECTOR |
| `Server.Run.Weapons` | WEAPONS |
| `Server.Run.PlayerState`, `Pickups`, `LevelUp`, `Interactables` | PLAYER |
| `StarterPlayerScripts.Client` (엔트리), `Client.Bus` | LEAD (완성됨, 수정 금지) |
| `Client.Controllers.RunClient`, `EnemyRender`, `PickupRender`, `FxRender`, `DamageNumbers` | RENDER |
| `Client.Controllers.Input`, `Movement`, `CameraCtl` | MOVE |
| `Client.Controllers.HUD`, `LevelUpUI`, `ResultsUI`, `LobbyUI`, `Boards`, `Nameplates`, `Audio` | UI |

## 2. 모듈 형식

모든 모듈은 테이블을 반환한다. 엔트리 스크립트가 폴더의 모듈을 전부 `require`한 뒤 두 단계로 부른다.

- `init(ctx)`: 동기. 의존성 연결, 리모트 핸들러 등록. 여기서 yield 하지 않는다.
- `start()`: 별도 스레드. 루프나 대기는 여기서.

`ctx`에는 `Shared`, `Config`, `Curves`, `Net`과, 로드된 모듈이 이름으로 들어 있다 (`ctx.EnemySim`, `ctx.PlayerState`, `ctx.RunHost`, `ctx.PlayerData` ...). 클라이언트 `ctx`에는 `Bus`와 컨트롤러들이 있다.

**다른 담당의 모듈을 `require`하지 않는다.** 항상 `ctx.X`로 접근하고, `init`에서 `ctx`를 저장만 한 뒤 실제 호출은 나중에 한다 (로드 순서가 알파벳순이라 `init` 시점에는 상대가 아직 `init` 전일 수 있다). `Shared` 아래 모듈과 자기 모듈의 자식은 `require`해도 된다. `_G`, `shared` 금지.

Run 모듈(서버 `Server.Run.*`)은 추가로 아래 훅을 가질 수 있고, RunHost가 부른다.

| 훅 | 시점 | 호출 순서 |
|---|---|---|
| `onRunStart(run)` | 런 생성 직후, 플레이어 이동 전 | Replication, EnemySim, LevelUp, PlayerState, Weapons, Pickups, Interactables, EnemyAI, Director |
| `step(run, dt)` | 매 sim tick (dt = 0.05), `Active`이고 일시정지가 아닐 때 | Director, EnemyAI, EnemySim, Weapons, Pickups, PlayerState, Interactables, LevelUp |
| `Replication.step(run, dt)` | 매 tick 항상 (Starting, 일시정지 포함) | 위 step들 뒤 |
| `onMemberLeave(run, member)` | 플레이어가 런에서 빠질 때 | onRunStart와 같은 순서 |
| `onRunEnd(run)` | 런 종료. 자기 상태와 인스턴스 정리 | onRunStart와 같은 순서 |

일시정지 중에는 `LevelUp.step`만 돈다. 훅에서 에러가 나면 RunHost가 경고만 찍고 계속 간다. 그래도 에러를 내지 않게 짠다.

## 3. 좌표와 아레나

- 아레나 로컬 좌표: `x, z ∈ [0, Config.ARENA_SIZE) (1536, 21장 전에는 768)`, `y`는 아레나 기준 높이. 월드 = `run.origin + Vector3.new(x, y, z)`.
- 서버 시뮬레이션은 전부 로컬 2D `(x, z)`로 한다. 높이는 heightfield로 구한다.
- `Config.slotOrigin(i)`: i번 아레나의 `(0, 0)` 모서리 월드 좌표 (i = 1..6, 반경 4096 링). `Config.slotCenter(i)`.
- **yaw 약속**: 전방 벡터 = `(sin(yaw), cos(yaw))` (x, z 순서). `yaw = math.atan2(dirX, dirZ)`.
- heightfield: 8-stud 간격 193×193 샘플 (21장 전에는 4-stud). `run.hf:sample(x, z) -> y(로컬)`. 6개 아레나의 지형은 원점 기준으로 완전히 같다 (WORLD가 같은 함수로 만든다). 아레나는 **단층**이다. 밑으로 지나갈 수 있는 다리나 지붕을 만들지 않는다.
- 적과 스폰은 `[Config.ARENA_MARGIN, ARENA_SIZE - Config.ARENA_MARGIN]` 안에 둔다.

## 4. Run과 Member

RunHost가 만든다. 전체 필드는 `Shared.Types` 참고.

```
run = {
  id, epoch(0..255), slot, arena(Model?), origin(Vector3), mode("Solo"|"Coop"),
  players, members[Player] = member, memberList[idx] = member,
  time(초, sim 기준), tick, state("Starting"|"Active"|"Ended"), paused, ended,
  kills, cleared, bossesKilled, flagged,
  enemyHpMul, enemyDmgMul, enemySpeedMul, spawnMul,   -- Director가 갱신. 기본 1
  rng(Random), folder(Configuration: ReplicatedStorage.Runs.Run_<id>),
}
member = {
  player, userId, idx(1..4), charId,
  x, y, z, yaw, vx, vy, vz, speed, airborne,          -- RunHost가 매 tick 캐릭터에서 읽어 넣는다
  alive, downed, left,
  hp, maxHp, shield, iframeUntil(run.time 기준),
  level, xp, xpNeed, bolts, kills, damage, revives, downs, rerolls,
  weapons = { {id, level, state} }, modules = { {id, level} }, parts = { [id] = count },
  stats(StatBlock), metaBonus({ [StatBlock 키] = 더할 값 }),
}
```

- 각 모듈은 자기 상태를 `run`의 자기 키 아래에만 둔다: `run.enemies`, `run.hf` (ENEMY), `run.rep` (ENEMY/Replication), `run.director`, `run.ai` (DIRECTOR), `run.weapons` (WEAPONS), `run.pickups`, `run.inter`, `run.levelup`, `run.ps` (PLAYER).
- `member`에는 자기 모듈 이름으로 된 키 하나만 추가한다 (`member.wstate`, `member.ps` 등). 위 표의 공용 필드는 담당만 쓴다: `hp, maxHp, shield, iframeUntil, alive, downed, downs, revives` = PlayerState. `level, xp, xpNeed, bolts, weapons, modules, parts, stats, rerolls` = LevelUp. `kills, damage` = EnemySim.damage가 올린다.
- 대상이 될 수 있는 멤버: `member.alive and not member.downed and not member.left`.

**RunHost API** (완성됨): `startRun(players, mode) -> run | nil, reason`, `endRun(run, reason)`, `removeMember(run, player, reason)`, `getRunOf(player)`, `getRun(id)`, `getRuns()`, `isInRun(player)`, `freeSlots()`, `activeMembers(run)`, `setPaused(run, key, on)`, `flag(player, reason)`, `teleport(player, cf)`, `returnToLobby(player)`, 시그널 `RunStarted(run)`, `RunEnded(run, reason)`.

종료 사유: `"Wipe"`(전원 쓰러짐, PlayerState가 호출), `"TimeUp"`, `"Extract"`, `"Abandon"`. 최종 보스를 잡으면 DIRECTOR가 `run.cleared = true`로 하고 `run.folder:SetAttribute("Cleared", true)`. 보스를 잡을 때마다 `run.bossesKilled += 1`.

## 5. 서버 Run 모듈 API

호출은 전부 `ctx.<Module>.<fn>(...)`. 아래 함수는 반드시 있어야 한다.

### EnemySim (ENEMY)
적은 서버 Workspace에 인스턴스가 **없다**. `run.enemies`의 평면 배열(SoA)이다. slot은 1..`Config.ENEMY_SLOTS`.

```
EnemySim.spawn(run, typeId, x, z, opts?) -> slot?      -- opts { hpMul?, hp?, elite?, noDrop? }. 상한이면 nil
EnemySim.remove(run, slot, cause?)                      -- 보상 없이 제거
EnemySim.damage(run, slot, amount, member?, opts?) -> killed: boolean
        -- opts { crit?, silent?(피해 숫자 생략), kbX?, kbZ?, kbDist? }
        -- member.damage += 실제 피해. 처치 시 run.kills += 1, member.kills += 1,
        -- Replication.hit / enemyDie 호출, 그리고 훅 호출 (아래)
EnemySim.knockback(run, slot, dirX, dirZ, dist)         -- def.kbResist 반영
EnemySim.slow(run, slot, factor, dur)                   -- factor 0.6 = 속도 60%
EnemySim.stun(run, slot, dur)
EnemySim.setIntent(run, slot, mode, a?, b?)             -- "chase"(기본) | "hold" | "dash"(a=dirX, b=dirZ) | "goto"(a=x, b=z) | "flee"
EnemySim.setState(run, slot, state)                     -- Defs.Enemies.STATE 값. 스냅샷에 실린다
EnemySim.setSpeedMul(run, slot, mul)
EnemySim.queryCircle(run, x, z, r, out) -> n            -- out 배열에 slot을 채운다 (재사용 가능한 배열)
EnemySim.queryCone(run, x, z, dirX, dirZ, len, halfAngleRad, out) -> n
EnemySim.queryLine(run, x1, z1, x2, z2, halfWidth, out) -> n
EnemySim.nearest(run, x, z, maxR) -> slot?, dist
EnemySim.toughest(run, x, z, maxR) -> slot?             -- 현재 hp가 가장 높은 적
EnemySim.densest(run, x, z, maxR, r) -> x, z, count     -- 반경 r 안에 적이 가장 많은 지점 (근사)
EnemySim.count(run) -> number                            -- 살아 있는 적 수 (puppet 제외)
EnemySim.spawnPuppet(run, typeId, x, z, yaw?) -> slot?  -- 서버가 직접 움직이는 외형 (소환물, 적 투사체)
EnemySim.movePuppet(run, slot, x, z, yaw?)
읽기 전용 배열: run.enemies.alive[slot], .typeId, .x, .z, .yaw, .hp, .maxHp, .radius, .state, .elite, .puppet
```

- 질의 함수는 puppet을 반환하지 않는다. puppet은 조향, 접촉 피해, 상한 계산에서 빠진다.
- 접촉 피해: 대상 가능한 멤버와 `radius + Config.PLAYER.CONTACT_PAD` 안에 있는 적은 `ctx.PlayerState.damage(run, member, def.contact * run.enemyDmgMul, { slot = slot })`.
- 스폰 시 hp = `def.hp * run.enemyHpMul * (opts.hpMul or 1)` (opts.hp가 있으면 그 값 그대로).
- 처치 훅 (있으면 호출): `ctx.Pickups.onEnemyKilled(run, slot, def, x, z, member)`, `ctx.Director.onEnemyKilled(...)`, `ctx.Weapons.onEnemyKilled(...)`, `ctx.EnemyAI.onEnemyKilled(...)`. 인자는 같다. 훅이 불리는 동안 그 slot의 배열 값은 아직 읽을 수 있어야 한다.
- `run.hf`는 EnemySim.onRunStart가 넣는다.

### Replication (ENEMY)
```
Replication.extendInit(run, member, payload)            -- RunInit 페이로드에 hf 등 추가
Replication.enemySpawn(run, slot, typeId, x, z)
Replication.enemyDie(run, slot, cause)                  -- cause: 0 처치, 1 소멸, 2 자폭
Replication.hit(run, slot, damage, crit)                -- 피해 숫자
Replication.pickupAdd(run, id, kind, x, z, tier)        -- kind: 1 xp, 2 볼트, 3 회복, 4 자석, 5 상자
Replication.pickupTake(run, id, playerIdx)              -- playerIdx 0 = 소멸
Replication.fx(run, name, payload)                      -- 런 전원에게. 7장 FX 목록
Replication.fxTo(run, member, name, payload)            -- 한 명에게
Replication.step(run, dt)                               -- 스냅샷과 배치 전송
```
`FireAllClients` 금지. 항상 런 멤버에게만 보낸다. 바이너리 배치(`RunEv`)와 테이블 FX(`RunFx`)는 Replication이 tick마다 모아서 한 번에 보낸다.

### PlayerState (PLAYER)
```
PlayerState.damage(run, member, amount, info?) -> dealt -- i-frame, 방어, 보호막 처리. 0이면 무시됨
PlayerState.heal(run, member, amount)
PlayerState.addShield(run, member, amount, dur)
PlayerState.setInvuln(run, member, dur)
PlayerState.isTargetable(member) -> boolean
PlayerState.nearestMember(run, x, z) -> member?, dist   -- 대상 가능한 멤버 중
PlayerState.targets(run) -> { member }                   -- 대상 가능한 멤버 배열 (tick 안에서 재사용)
```
전원이 쓰러지면 `ctx.RunHost.endRun(run, "Wipe")`. 부활: 쓰러진 동료 반경 `REVIVE_RADIUS` 안에 `REVIVE_TIME`초.
플레이어 속성(6장)을 0.2초 간격으로 동기화하는 것도 PlayerState 몫이다.

### LevelUp (PLAYER)
```
LevelUp.addXp(run, amount)                              -- 팀 공유: 빠지지 않은 전원이 amount * 자기 xpMul
LevelUp.addBolts(run, member, n)
LevelUp.grantWeapon(run, member, id) -> ok              -- 새로 얻거나 레벨 +1
LevelUp.grantModule(run, member, id) -> ok
LevelUp.grantPart(run, member, id)
LevelUp.offer(run, member, kind)                        -- kind "level" | "chest" | "stake": 카드 제안을 대기열에 넣는다
LevelUp.recompute(run, member)                          -- StatCalc로 member.stats 갱신 + 속성 반영 + Weapons.onLoadoutChanged
LevelUp.getWeaponLevel(member, id) -> number            -- 없으면 0
```
카드: 3장, 무기 4칸/모듈 4칸, 최대 레벨 8/5 (`Config.SLOTS`). 솔로는 카드가 떠 있는 동안 `RunHost.setPaused(run, "levelup", true)`. 협동은 멈추지 않고 `LEVELUP_SHIELD_TIME` 무적을 준다. 제한 시간이 지나면 첫 카드를 자동 선택한다.

### Pickups (PLAYER)
```
Pickups.drop(run, kind, x, z, value)                    -- kind "xp" | "bolt" | "heal" | "magnet" | "crate"
Pickups.onEnemyKilled(run, slot, def, x, z, member)
Pickups.vacuumAll(run)                                  -- 맵의 경험치를 전부 끌어온다
```
획득은 서버가 결정한다 (멤버 `stats.pickupRange` 안). 클라이언트 요청은 없다. 상한 `Config.PICKUP_CAP`, 넘으면 가까운 것끼리 합친다.

### Weapons (WEAPONS)
```
Weapons.onLoadoutChanged(run, member)
Weapons.onEnemyKilled(run, slot, def, x, z, member)     -- 필요하면
```
피해 계산은 `member.stats` (StatBlock)만 읽는다. 적 탐색은 EnemySim 질의만 쓴다. 표현은 7장의 FX 프리미티브로 보낸다.

### Director / EnemyAI (DIRECTOR)
```
Director.onEnemyKilled(run, slot, def, x, z, member)
Director.callBossEarly(run) -> ok                       -- 출하 벨
Director.spawnEliteEvent(run, x, z)                     -- 시비 사이렌: 정예 + 호위
Director.addDifficulty(run, pct)                        -- 웃돈 저울: 0.06 = +6%
```
Director는 시간표, 출현 곡선, 구성 비율, 상한, 배율(`run.enemyHpMul` 등), 보스 등장과 `run.folder` 속성 `Phase`/`BossName`/`BossHP`/`BossMaxHP`를 맡는다. EnemyAI는 특수 행동(돌진, 원거리, 자폭, 방패, 정예 충격파, 보스 패턴)과 예고(`Telegraph` FX), 적 투사체(puppet)를 맡는다.

### Interactables (PLAYER)
아레나 `Markers`의 위치에 `ServerStorage.Templates.Interactables.<이름>`을 복제해 `workspace.Arenas.Slot_i.Live`에 둔다. 조작은 `ProximityPrompt.Triggered`(서버)로 받는다. 종류: `Stake`(충전 말뚝), `Crate`(고물 궤짝), `Scale`(웃돈 저울), `Siren`(시비 사이렌), `Crane`(왕자석 기중기), `Bell`(출하 벨). 템플릿이 없으면 기본 Part를 만들어 쓴다.

## 6. 속성 (자동 복제. HUD는 이것만 읽으면 된다)

**Player 속성** (서버가 쓴다)

| 속성 | 담당 | 내용 |
|---|---|---|
| `RunId`, `PlayerIdx` | RunHost | 로비에서는 0 |
| `HP`, `MaxHP`, `Shield`, `Downed`(bool), `ReviveProgress`(0..1) | PlayerState | |
| `RunLevel`, `XP`, `XPNeed`, `Bolts`, `Kills`, `Rerolls` | PlayerState (LevelUp 값 반영) | |
| `Loadout` | LevelUp | JSON 문자열 `{"w":[["snap_nailer",3]],"m":[["boost_valve",1]],"p":{"id":2}}` |
| `MoveSpeedMul`, `JumpMul`, `ExtraJumps` | LevelUp.recompute | 로비에서는 1, 1, 0 |
| `CharId`, `AccountLevel` | Progression | 항상 |

**런 폴더 속성** `ReplicatedStorage.Runs.Run_<id>`: `Mode`, `PartySize`, `Slot`, `Time`, `Kills`, `EnemyCount`, `Paused`, `Cleared` (RunHost) / `Phase`("Starting"|"Normal"|"Boss"|"Overtime"|"Ended"), `BossName`, `BossHP`, `BossMaxHP` (Director).

## 7. 네트워크

리모트는 `Shared.Net`의 목록이 전부다. 새 리모트를 만들지 않는다. 서버 `Net.fire(name, player, ...)`, `Net.fireList(name, players, ...)`, `Net.onServer(name, handler, { rate, burst })`. 클라 `Net.send(name, ...)`, `Net.on(name, handler)`. 클라가 보낸 값은 타입, 범위, 소유를 전부 검사한다.

| 이름 | 종류 | 방향 | 페이로드 | 담당(보냄 → 받음) |
|---|---|---|---|---|
| `RunInit` | R | S→C | `{ runId, epoch, origin, size, mode, slot, playerIdx, players = { {userId, idx, charId, name} }, startDelay, + Replication이 추가한 hf 등 }` | RunHost+ENEMY → RENDER |
| `RunSnap` | U | S→C | buffer (Codec) | ENEMY → RENDER |
| `RunEv` | R | S→C | buffer (Codec 배치) | ENEMY → RENDER |
| `RunHit` | U | S→C | buffer (Codec) | ENEMY → RENDER |
| `RunFx` | R | S→C | `{ {name, payload}, ... }` 배열 | ENEMY → RENDER |
| `RunEnd` | R | S→C | `{ result, progress }` (아래) | RunHost → UI, RENDER |
| `LevelUpOffer` | R | S→C | 아래 | PLAYER → UI |
| `LevelUpPick` | R | C→S | `(offerId: number, choice: number \| "reroll" \| "skip")` | UI → PLAYER |
| `RunRequest` | R | C→S | `("Leave" \| "Return" \| "Extract")` | UI → RunHost |
| `ProfileSync` | R | S→C | 아래 | DATA → UI |
| `BoardData` | R | S→C | `(boards)` 아래 | DATA → UI |
| `OpenMenu` | R | S→C | `("Character" \| "Workbench")` | WORLD → UI |
| `Notice` | R | S→C | `(text: string, kind: "info" \| "warn")` | 누구나 → UI |
| `SelectCharacter` | R | C→S | `(charId)` | UI → DATA |
| `BuyUpgrade` | R | C→S | `(upgradeId)` | UI → DATA |
| `RequestProfile`, `RequestBoards` | R | C→S | 없음 | UI → DATA |
| `PadRequest` | R | C→S | `("Leave")` 패드에서 내리기 | UI → WORLD |

**Codec** (`Shared.Codec`, ENEMY 담당)은 서버 인코딩과 클라 디코딩을 한 파일에 둔다. RENDER는 디코딩 함수만 쓴다. ENEMY는 아래 디코딩 API를 반드시 제공한다.

```
Codec.decodeSnap(buf, onEnemy)   -- onEnemy(slot, x, z, yaw, state); 반환 tick, epoch
Codec.decodeEv(buf, handlers)    -- handlers.spawn(slot, typeId, x, z), .die(slot, cause),
                                 -- .pickupAdd(id, kind, x, z, tier), .pickupTake(id, playerIdx); 반환 tick, epoch
Codec.decodeHit(buf, onHit)      -- onHit(slot, damage, crit)
```

**FX 프리미티브** (`RunFx`의 name과 payload). 좌표는 아레나 로컬 x, z (소수 1자리). `p` = 주인의 playerIdx, `s` = 스타일 문자열(무기 id나 적 능력 id. 클라가 모르는 스타일이면 기본 모양).

| name | payload | 뜻 |
|---|---|---|
| `Shot` | `{s, p?, x, z, x2, z2, spd}` | (x,z)에서 (x2,z2)로 날아가는 투사체. 표현만 |
| `Orbit` | `{s, p, n, r, w, on}` | 주인 주위를 도는 것 n개, 반경 r, 각속도 w(rad/s). k번째 각도 = `w * runTime + 2πk/n`. `on=false`면 제거 |
| `Cone` | `{s, p, yaw, len, ang, dur}` | 주인 앞 부채꼴 (ang = 전체 각도, 라디안) |
| `Chain` | `{s, pts = {x1, z1, x2, z2, ...}}` | 번개 꺾은선 |
| `Zone` | `{s, id, x, z, r, dur}` / `ZoneEnd` `{id}` | 바닥 장판 |
| `Boom` | `{s, x, z, r}` | 폭발 |
| `Rang` | `{s, p, x, z, x2, z2, dur}` | (x2,z2)까지 갔다가 주인에게 돌아옴 |
| `Beam` | `{s, p, yaw, sweep, len, w, dur}` | 주인에게 붙은 광선. yaw에서 시작해 dur 동안 sweep만큼 회전 |
| `Mine` | `{s, id, x, z}` / `MineEnd` `{id, r?}` | 지뢰 설치 / 제거(r이 있으면 폭발) |
| `Aura` | `{s, p, r, on}` | 주인 주위 원 |
| `Telegraph` | `{s, shape, x, z, r?, r2?, x2?, z2?, w?, yaw?, ang?, dur}` | 위험 예고. shape: `"circle"`(r) `"ring"`(r~r2) `"line"`(x2,z2,w) `"cone"`(yaw,ang,r). dur 뒤에 서버가 판정 |
| `Text` | `{x, z, txt, col?}` | 월드에 뜨는 글자 |
| `PlayerFx` | `{p, kind}` | kind: `"hurt" "down" "revive" "levelup" "shield" "heal"` |
| `Announce` | `{txt, kind, dur?}` | 화면 배너. kind: `"boss" "elite" "swarm" "info" "warn"` |

RENDER의 RunClient는 받은 FX를 전부 `Bus.fire("Fx:" .. name, payload)`로도 내보낸다. UI는 `Fx:Announce` 등을 Bus로 받는다.

**LevelUpOffer 페이로드**
```
{ offerId, kind = "level" | "chest" | "stake", timeout(초), rerolls, queued(뒤에 남은 제안 수),
  cards = { { kind = "weapon" | "module" | "part" | "stat" | "heal" | "bolts",
              id, name, desc, level(선택 후 레벨), isNew, rarity(1..4) } } }
```
이름과 설명 문자열은 서버가 만들어 보낸다. UI는 콘텐츠 표를 몰라도 된다. 제안이 끝나면(선택 또는 자동) 서버는 `LevelUpOffer`로 `{ offerId, closed = true }`를 보낸다.

**RunEnd 페이로드**
```
result   = { runId, mode, reason, cleared, time, teamKills, kills, level, bolts, damage, revives, downs,
             bossesKilled, score, flagged, partySize, charId }
progress = { xpGained, levelBefore, levelAfter, xp, xpNeed, scrapGained, scrap, newUnlocks = { charId... },
             newBests = { "Time" | "Kills" | "Score" ... } } 또는 nil (데이터 모듈이 없을 때)
```

**ProfileSync 페이로드**
```
{ level, xp, xpNeed, scrap, charId, unlockedChars = { [id] = true }, workbench = { [id] = rank },
  bests = { Solo = { Time, Kills, Score }, Coop = { Time, Kills, Score } }, totals = { runs, kills, clears },
  canSave(bool: 실제 저장이 되는 세션인지) }
```

**BoardData 페이로드**: `boards[boardKey] = { updated(os.time), entries = { { rank, userId, name, value } } }`, boardKey = `"<Solo|Coop>_<Time|Kills|Score>_<All|Week>"`. 서버는 갱신될 때 전원에게, `RequestBoards`를 받으면 그 사람에게 전체를 보낸다.

## 8. 클라이언트

컨트롤러끼리는 `require`하지 않고 **Bus**로 말한다. 예외: 다른 컨트롤러가 `ctx.RunClient`의 조회 함수를 부르는 것은 된다 (`start()` 이후).

**RunClient API** (RENDER): `RunClient.current() -> info?` (`nil`이면 로비). `info = { runId, origin, mode, playerIdx, players = { [idx] = Player }, sampleY(x, z) -> y, toWorld(x, z, yOff?) -> Vector3, time() -> 런 시간 추정 }`.

**Bus 이벤트**

| 이름 | 인자 | 내보내는 쪽 |
|---|---|---|
| `RunStarted` | `(info)` | RENDER |
| `RunStopped` | `()` 런 화면 정리 시점 | RENDER |
| `Fx:<name>` | `(payload)` | RENDER |
| `Action:<Name>` | `(pressed: boolean)` | MOVE (Input). Name: `Jump Slide Dash Menu Card1 Card2 Card3 Reroll Skip` |
| `MenuOpen` | `(open: boolean)` 메뉴나 카드가 열리면 마우스를 풀고 이동 입력을 막는다 | UI → MOVE |
| `CameraShake` | `(amount 0..1)` | RENDER, UI → MOVE |
| `Sfx` | `(name: string, worldPos: Vector3?)` | 누구나 → UI(Audio) |
| `LocalDamaged` | `(amount)` | RENDER 또는 UI |

Sfx 이름: `hit kill levelup pickup hurt down revive boss_spawn boss_die ui_click ui_open card_pick chest explosion dash jump`.

**입력** (MOVE): 전부 Input Action System. `ContextActionService` 금지. 이동(`Humanoid` 유지 + 클라 속도 제어)은 `Shared.MoveMath`의 순수 함수로 계산한다. 능력치는 Player 속성 `MoveSpeedMul`, `JumpMul`, `ExtraJumps`, `Downed`, `CharId`(→ `Defs.Characters[...].moveSpeed`, `slideBonus`)에서 읽는다. 로비에서도 같은 이동을 쓴다.

**캐릭터** (MOVE의 `Characters` 시스템): `Players.CharacterAutoLoads = false`로 되어 있다. `Player.Presence`가 Connected가 된 뒤 로비에 스폰한다. API: `Characters.teleport(player, cf)` (스트리밍 요청 후 이동, MoveAudit 기록 초기화), `Characters.sendToLobby(player)`, `Characters.spawnInLobby(player)`. 런 중 "죽음"은 Humanoid 사망이 아니라 `Downed` 속성이다. Humanoid 체력은 건드리지 않게 하고 기본 체력바는 숨긴다.

## 9. 월드 (WORLD)

```
workspace.Lobby (Model)
  SpawnPoints (Folder)  Part 여러 개
  Pads (Folder)         패드 Model: 속성 PadId(string), Mode("Solo"|"Coop"), MaxPlayers. 자식 Zone(Part), 상태 표시판
  Kiosks (Folder)       CharacterKiosk, WorkbenchKiosk: ProximityPrompt → 서버가 Net.fire("OpenMenu", player, ...)
  Boards (Folder)       Part 여러 개: 속성 BoardMode("Solo"|"Coop"). 내용은 UI가 클라에서 SurfaceGui로 그린다
workspace.Arenas (Folder)
  Slot_1 .. Slot_6 (Model): 속성 Origin(Vector3) = Config.slotOrigin(i)
    Markers (Folder)    투명 Part. 이름: PlayerSpawn(4), Stake(8), Crate(14), Scale(3), Siren(3), Crane(2), Bell(1). 지면 위에 놓는다
    Live (Folder)       런 중 복제되는 상호작용물 (PLAYER가 채움)
    Bounds              가장자리 투명 벽
ServerStorage.Templates.Interactables.<Stake|Crate|Scale|Siren|Crane|Bell> (Model, PrimaryPart 있음)
```
지형은 Roblox Terrain으로 Edit 모드에서 미리 만들어 둔다 (6개 아레나가 원점 기준으로 같은 모양, 단층, 완만한 언덕과 경사로). 스트리밍은 켜져 있다 (`StreamingTargetRadius` 832).

**로비 배치 (LOBBY, 2026-12-29 확장)**: 바닥 430×616, 중심 (0, 55). 스폰은 z 70~88에서 -Z를 본다.

| 구역 | 위치 (x, z) |
|---|---|
| 중앙 광장(톱니바퀴 바닥), 순환 도로 | 원점, 광장 반지름 111, 도로 112~138 |
| 매점 / 난로 쉼터 / 출근 도장 | (-86, 2) / (88, 4) / (0, 6) |
| 고물상 명부 / 작업대 | (-90, -46) / (90, -46) |
| 기록판 2개 | (±55, -92), 높이 19 |
| 출발 발판 4개 | 높이 5 단상 위, z -196, x -78 / -44 / 42 / 80 |
| 연습 코스와 달리기 구역 | z 146 너머 (하프파이프, 미끄럼틀, 도약대) |

- 발판 옆 이동 높이는 `Zone` 바닥에서 계산한다(`onPadRequest`). 월드 높이를 숫자로 박지 않는다.
- 움직이는 소품은 태그 `LobbyFx` + 속성 `Fx`(Spin/Stamp/Flicker/Blink). `StarterPlayerScripts.LobbyFx`가 클라에서만 돌린다.
- 이전 로비와 지형은 `ServerStorage.LobbyOld_Backup`에 있다. 새 로비가 확정되면 지운다.

로비 서버 로직(`Systems.Lobby`): 패드 위 인원 집계, 카운트다운(`Config.LOBBY`), `ctx.RunHost.startRun(players, mode)` 호출, 키오스크 프롬프트. 런 명단은 패드가 결정한다. 프로필이 로드되지 않은 사람도 플레이는 된다.

## 10. 데이터와 진행 (DATA)

```
PlayerData.get(player) -> profile?            -- 로드 전이면 nil. yield 하지 않는다
PlayerData.waitFor(player, timeout) -> profile?
Progression.getRunBonuses(player) -> { [StatBlock 키] = 더할 값 }   -- 작업대 영구 강화. 없으면 {}
Progression.applyRunResult(player, result) -> progress            -- 7장 progress. yield 하지 않는다
Leaderboards.submit(mode, userIds, { time, kills, score, cleared })  -- yield 하지 않는다 (내부에서 task.spawn)
```
profile: `{ v, level, xp, scrap, charId, unlockedChars = { [id] = true }, workbench = { [id] = rank }, bests = {...}, totals = {...} }`.
계정 경험치와 고철 지급은 `Curves.accountXpFor(result)`, `Curves.scrapFor(result)`, 레벨업 필요량은 `Curves.accountXpNeed(level)`. 캐릭터 해금은 `Defs.Characters[...].unlockLevel`(계정 레벨). 서버는 `CharId`, `AccountLevel` 속성을 항상 최신으로 둔다.
모든 DataStore 접근은 `Backend`를 거친다. 미게시/Studio에서는 `MockStore`(메모리)로 떨어지고 게임은 그대로 돈다. 플레이어가 자유 텍스트를 입력하는 곳은 없다.

## 11. 콘텐츠 ID (고정)

- 캐릭터: `duchil`, `madam_gu`, `bonggu`, `nasami`
- 무기: `snap_nailer`, `whirl_wrench`, `hot_torch`, `zap_cable`, `sludge_can`, `homing_hubcap`, `redline_cutter`, `cooker_mine`, `rattlebuddy`, `hum_transformer`, `clatter_bomb`, `rebar_skewer`
- 모듈: `boost_valve`, `hasty_spring`, `loud_funnel`, `twin_splitter`, `sharp_file`, `lucky_nut`, `horseshoe_magnet`, `potlid_armor`, `patch_kit`, `greased_rollers`, `coil_insoles`, `teardown_manual`
- 적 typeId: 1 덜컹이, 2 쌩바퀴, 3 뚱냉장, 4 퉤퉤포, 5 나사떼, 6 부글통, 7 뚜껑지기, 8 번쩍대장(정예), 9 집게마님, 10 빨래태풍, 11 폐차왕 납작(보스). puppet: 20 털털이, 21 나사 덩이, 22 깡통, 23 보스 탄, 24 바퀴덮개.
- `Defs.X`는 `list`(배열)와 `byId`를 가진다. 이름과 설명은 한국어.

v1에서 뺀 것: 무기 개조(Jury-Rig), 떠돌이 만물트럭, 연장전 압착 구역. 넣지 않는다.

## 12. Studio 작업 규칙 (여럿이 한 Studio를 같이 쓴다)

- Studio MCP 도구를 쓴다. `studio_id`는 과제 설명에 있다. `datamodel_type`은 항상 `"Edit"`.
- **플레이 모드를 켜거나 끄지 않는다** (`start_stop_play` 금지). 저장, 플레이스 열기/닫기도 하지 않는다. 통합 플레이 테스트는 LEAD가 한다.
- 자기 담당 경로만 만들고 고친다. 남의 모듈이 계약과 다르게 보여도 고치지 말고 보고서에 적는다.
- 스크립트 쓰기: `multi_edit` (`file_path` 예: `game.ServerScriptService.Server.Run.EnemySim`). 스텁은 `old_string`을 `return {} -- STUB`로 주고 전체 내용으로 바꾼다. 새 자식 모듈은 `className = "ModuleScript"`, 빈 `old_string`.
- 쓴 뒤에는 `execute_luau`로 문법을 확인한다: `local f, e = loadstring(script.Source)`. 순수 로직은 Edit 모드에서 모듈을 `:Clone()`해 `require`하고 작은 테스트를 돌려 본다. `execute_luau` 안의 긴 루프에는 `task.wait()`를 넣는다.
- `wait()`, `spawn()`, `delay()` 대신 `task.*`. 연결은 정리한다 (런 종료, 플레이어 퇴장). 뜨거운 루프에서 테이블을 새로 만들지 않는다.
- 최신 Roblox 권장을 따른다. 확실하지 않은 API는 `get_best_practices`, `http_get`(create.roblox.com 문서)으로 확인한다.
- 사람에게 보이는 글자는 한국어. 코드 주석은 영어로 짧게.
- 끝나면 보고한다: 쓴 스크립트 목록, 계약과 다르게 한 점, 다른 파트에 바라는 점, 돌려 보지 못한 부분.

## 13. 파트 사이 세부 약속 (추가)

1. **피해 보정 훅**: `EnemySim.damage`는 피해를 적용하기 전에, 있으면 `ctx.EnemyAI.modifyDamage(run, slot, amount, member?, opts?) -> amount`를 부른다 (뚜껑지기 정면 방패, 보스 갑옷 등). 반환값이 숫자가 아니면 원래 값을 쓴다.
2. **조건부 피해 배율**: `member.dynDamageMul` (숫자, 기본 1). PlayerState가 캐릭터 고유 패시브(근처 적 수, 이동 속도 등)로 매 tick 갱신한다. Weapons는 최종 피해에 `(member.dynDamageMul or 1)`을 곱한다.
3. **heightfield 전송 형식**: `RunInit` 페이로드에 `hf`(buffer), `hfN`(193), `hfCell`(4). buffer는 `hfN * hfN`개의 i16 little-endian, 값 = 로컬 높이 × 8 (1/8 stud 단위), 인덱스 = `iz * hfN + ix` (0부터). `Shared.Heightfield` API: `Heightfield.fromBuffer(buf, n, cell) -> hf`, `Heightfield.toBuffer(hf) -> buffer`, `hf:sample(x, z) -> y` (쌍선형 보간, 범위 밖은 가장자리 값), `Heightfield.flat(n, cell, y?) -> hf`. 서버는 시작할 때 Slot_1의 Terrain을 위에서 아래로 raycast해 한 번 굽고 모든 런이 같은 것을 쓴다. Terrain이 없으면 평평한 0.
4. **무기 레벨 문구**: `Defs.Weapons.byId[id].levels[n]` (n = 1..8) 에 `text`(그 레벨에서 더해지는 것을 한 줄 한국어로)가 있다. LevelUp은 카드 설명에 `levels[선택 후 레벨].text`를 쓰고, 없으면 `desc`를 쓴다. 모듈은 `Defs.Modules.byId[id].levels[n].text` (n = 1..5).
5. **상호작용물 템플릿**: `ServerStorage.Templates.Interactables.<이름>`은 PrimaryPart(이름 `Root`, Anchored)가 있는 Model이다. ProximityPrompt는 PLAYER가 런타임에 `Root`에 붙인다. WORLD는 템플릿에 프롬프트를 넣지 않는다.
6. **입력 설정**: `Workspace.PlayerScriptsUseInputActionSystem`은 스크립트로 바꿀 수 없다 (RobloxScript 권한). 이 값이 무엇이든 돌아가게 짠다. 이미 적용된 설정: `Players.CharacterAutoLoads = false`, `StarterPlayer.EnableMouseLockOption = false`, `StarterPlayer.AutoJumpEnabled = false`, `StreamingTargetRadius = 640`, `StreamingMinRadius = 192`.
7. **Studio 테스트 계정**: 로컬 테스트의 UserId는 음수일 수 있다. 이름 조회, 썸네일, 저장 키가 음수에서도 에러 없이 돌아가야 한다.
8. **Orbit 축**: k번째 궤도체의 위치 = 주인 위치 + `(sin(a), cos(a)) * r` (x, z 순서), `a = w * runTime + 2πk/n`. yaw와 같은 (sin, cos) 약속이다.
9. **런 종료 정리**: RunHost는 종료 때 다른 모듈의 `onRunEnd`를 먼저 부르고, `Replication.step`을 한 번 더 돌린 뒤 `Replication.onRunEnd`를 부른다. 그래도 클라이언트는 `RunEnd`/`RunStopped`에서 지속 FX(Orbit, Aura, Zone, Mine, Beam, Telegraph)와 적·픽업 외형을 스스로 전부 지운다. 장판과 지뢰는 주인이 쓰러져도 계속 작동한다.
10. **모드 결정**: 런의 모드는 인원수로 정한다. 1명이면 어느 패드에서 시작했든 `"Solo"`, 2명 이상이면 `"Coop"`.
11. **통합 중 확정된 것들**: `stats.summonBonus`(0~2)는 소환 수에 더한다. `stats.moveSpeedMul`에는 캐릭터의 `moveSpeed`가 들어 있지 않다(클라이언트 이동이 `CharId`로 따로 곱한다). 접촉 피해는 발이 적 머리 위에 있으면 들어가지 않는다. 보스는 기절을 무시하고 감속은 0.8까지만 먹으며, 정예는 기절·감속 시간이 절반이다. 리롤은 `closed` 없이 새 `offerId`의 `LevelUpOffer`를 보낸다. 쓰러짐은 `Downed` 속성으로만 표현하고 Humanoid는 죽이지 않는다.

## 14. 2차 작업: 매점, 출근 도장, 난로 쉼터, 다듬기

1차(0~13장) 규칙은 전부 그대로다. 12장 Studio 규칙도 같다 (`Edit`만, 플레이 켜지 않기, 자기 경로만). 조사 문서 `docs/research/05_monetization.md`는 가격과 상품 구성의 근거다. 숫자는 LEAD가 그 문서를 보고 `Defs.Shop`, `Defs.Daily`, `Defs.Afk`에 넣는다. 로직은 이 표들의 **형식**만 믿고 짠다 (지금 들어 있는 값은 자리 채우기다).

### 14.1 원칙

- 로벅스로는 **런 안의 힘을 팔지 않는다.** 로벅스 상품은 계정 성장 속도(계정 경험치, 고철), 쉼터·출근 보상 배율, 꾸미기, 고철 묶음뿐이다. 랭킹 보드는 돈과 무관하게 둔다.
- 확률형 유료 상품(뽑기, 상자)은 없다.
- 지급은 전부 서버가 한다. 클라이언트가 보낸 가격, 수량, 보상 값은 받지 않는다 (id만 받는다).
- 미게시 Studio에서는 상품 ID가 0이다. 그래도 화면은 전부 뜨고, 로벅스 상품을 누르면 "아직 판매 준비 중"이라고만 알린다. 고철 구매, 출근 도장, 쉼터는 Studio에서 끝까지 돌아가야 한다.
- 세계관 이름: 상점 = **매점**, 일일 출석 = **출근 도장**, AFK 구역 = **난로 쉼터**. 재화는 고철 하나다.

### 14.2 경로와 담당

| 경로 | 담당 |
|---|---|
| `Shared.Defs.Shop`, `Defs.Daily`, `Defs.Afk`, `Shared.Net`, `Server.Systems.PlayerData`, `Progression`, `DebugHooks`, `RunHost` | LEAD (수정 금지. 필요한 변경은 보고서에) |
| `Server.Systems.Shop`, `Client.Controllers.ShopUI`, `Client.Controllers.Cosmetics` | SHOP |
| `Server.Systems.Daily`, `Server.Systems.AfkLounge`, `Client.Controllers.DailyUI`, `Client.Controllers.AfkUI` | ATTEND |
| `workspace.Lobby`에 새 구조물, `Server.Systems.Lobby` | WORLD2 |
| `Client.Controllers.HUD.Icons` | ICONS |
| `Client.Controllers.HUD`, `HUD.UiKit`, `LevelUpUI`, `ResultsUI`, `LobbyUI`, `Boards`, `Nameplates`, `Audio` | POLISH |
| `Defs.Timeline`, `Defs.Enemies`·`Defs.Weapons`·`Config`의 **수치**, `Server.Run.*`, `Client.Controllers.RunClient`, `EnemyRender`, `PickupRender`, `FxRender`, `DamageNumbers`, `CameraCtl` | FEEL |

`HUD.UiKit`은 POLISH 것이지만 SHOP, ATTEND도 읽어서 쓴다. POLISH는 기존 `Kit.*` 함수의 이름과 인자, `Kit.C`의 색 이름을 **그대로 둔다** (모양을 바꾸고 함수를 더하는 것은 된다).

### 14.3 프로필 추가 필드 (LEAD가 `PlayerData`에 넣어 둠)

```
owned    = { [itemId] = true }                              -- 가진 꾸미기, 한 번만 주는 묶음의 지급 표시
equipped = { trail = "", aura = "", title = "", nameColor = "" }   -- 슬롯마다 itemId, 없으면 ""
tickets  = { [itemId] = 개수 }                               -- 쿠폰(소모품)
active   = { [itemId] = 남은 런 수 }                          -- 사용 중인 쿠폰
daily    = { last = 0, streak = 0, day = 0, total = 0 }     -- last = 마지막 도장의 UTC 일 번호(os.time() // 86400), day = 마지막으로 찍은 칸(1..CYCLE)
afk      = { day = 0, scrap = 0, xp = 0, seconds = 0 }      -- day = UTC 일 번호, 그날 쉼터에서 번 양
receipts = { [purchaseId] = os.time() }                     -- 처리한 개발자 상품 영수증 (최근 50개만)
```

`Progression` 추가 API (전부 yield 없음. 프로필이 없으면 nil/false):

```
Progression.grant(player, { scrap = n?, xp = n? }, saveDelay?) -> { levelBefore, levelAfter, newUnlocks }?   -- 런 밖 지급. 레벨업, 해금, 속성, ProfileSync, 저장 예약까지
Progression.spend(player, scrap) -> boolean          -- 모자라면 false. 성공하면 ProfileSync, 저장 예약까지
Progression.touch(player, saveDelay?)                -- 다른 시스템이 프로필 필드를 고친 뒤: 속성, ProfileSync, 저장 예약
PlayerData.saveNow(player) -> boolean                -- yield 함. 지금 저장하고 성공 여부. 영수증 처리용
```

런 종료 때 `Progression`은 `ctx.Shop.consumeRunBoosts(player, profile, result)`를 부르고(있으면), 받은 배율로 계정 경험치와 고철을 곱한다. `RunEnd`의 `progress`에 `xpMul`, `scrapMul`(숫자, 기본 1)이 추가된다.

### 14.4 정의 표 (LEAD)

**`Defs.Shop`**: `list`, `byId`, `SLOTS = { "trail", "aura", "title", "nameColor" }`, `PREMIUM`(Roblox Premium 회원에게 주는 perks, 비어 있을 수 있다), `MUL_CAP`(배율 합산 상한).

```
item = { id, kind = "pass" | "product" | "cosmetic" | "ticket", currency = "robux" | "scrap", price(로벅스 또는 고철),
         assetId(게임패스 또는 개발자 상품 ID. 0 = 아직 없음. robux 상품만), name, desc, icon(Icons id), tint(Color3?), order,
         perks = { xpMul?, scrapMul?, afkMul?, afkCapMul?, dailyMul?, vip? },      -- pass: 가진 동안 / ticket: 사용 중인 동안
         grants = { scrap?, xp?, tickets = { [id] = n }?, items = { id, ... }? },   -- product: 살 때마다 / pass: 처음 한 번
         runs(ticket: 한 장이 버티는 런 수), slot·style(cosmetic), minLevel? }
style: trail { color, color2?, width, life, glow? } / aura { color, color2?, kind = "ring" | "sparks" | "smoke" }
       title { text, color } / nameColor { color, color2? }
```

종류와 재화의 짝은 넷뿐이다: `pass`+robux, `product`+robux, `cosmetic`+scrap, `ticket`+scrap. perks 배율은 출처끼리 곱하고 `MUL_CAP`에서 자른다.

**`Defs.Daily`**: `CYCLE`(칸 수), `RESET_ON_MISS`(하루 빠지면 1번 칸으로 돌아가는지), `rewardFor(day, level) -> { scrap, xp, tickets = { [id] = n }?, big = bool? }` (계정 레벨이 오르면 커진다. `dailyMul`은 로직이 scrap, xp에 곱한다).

**`Defs.Afk`**: `TICK`(지급 간격, 초), `rateFor(level) -> scrapPerTick, xpPerTick`, `capFor(level) -> scrapCap, xpCap`(UTC 하루 한도). `afkMul`은 지급량에, `afkCapMul`은 한도에 곱한다.

### 14.5 리모트 (Net에 이미 있음)

| 이름 | 방향 | 페이로드 | 담당(보냄 → 받음) |
|---|---|---|---|
| `MetaSync` | S→C | 아래 | SHOP → SHOP, ATTEND, POLISH |
| `ShopBuy` | C→S | `(itemId: string)` | SHOP |
| `ShopEquip` | C→S | `(slot: string, itemId: string)` `""`이면 해제 | SHOP |
| `ShopUse` | C→S | `(ticketId: string)` 쿠폰 한 장 사용 | SHOP |
| `DailyClaim` | C→S | 없음 | ATTEND |
| `RequestMeta` | C→S | 없음 | SHOP |
| `OpenMenu` | S→C | 값 추가: `"Shop"`, `"Daily"` | WORLD2 → SHOP, ATTEND |

```
MetaSync = {
  owned, equipped, tickets, active,                    -- 프로필 그대로
  passes = { [passId] = true },                        -- 서버가 확인한 게임패스
  perks  = { xpMul, scrapMul, afkMul, afkCapMul, dailyMul, vip },   -- 지금 적용 중인 합계
  daily  = Daily.snapshot() 결과:  { canClaim, day(다음에 찍을 칸 1..cycle), streak, cycle, nextIn(다음 도장까지 초, 찍을 수 있으면 0),
                                     rewards = { [1..cycle] = { scrap, xp, tickets?, big? } } (이 사람 레벨·배율 기준) },
  afk    = AfkLounge.snapshot() 결과: { inZone, scrap, xp(오늘 번 양), capScrap, capXp, rateScrap, rateXp(지급 1회분, 배율 적용),
                                        tick(초), nextIn(다음 지급까지 초) } }
```

`MetaSync`는 SHOP의 `Shop.sync(player)`만 보낸다. 프로필 로드 직후, 내용이 바뀔 때, `RequestMeta`를 받을 때 보낸다. `Net.on`은 한 리모트에 여러 번 걸어도 된다 (각자 받는다).

### 14.6 서버 모듈 API

```
Shop.perksOf(player) -> { xpMul, scrapMul, afkMul, afkCapMul, dailyMul, vip }      -- yield 없음. 기본 1 / false
Shop.consumeRunBoosts(player, profile, result) -> { xp = 배율, scrap = 배율 }       -- yield 없음, 에러 없음. 60초 미만 런은 쿠폰을 깎지 않는다
Shop.grant(player, grants) -> boolean                                              -- 14.4의 grants 형식. scrap/xp는 Progression.grant로
Shop.sync(player)                                                                  -- MetaSync 전송
Shop.hasPass(player, passId) -> boolean
Shop._debugSetPass(player, passId, owned)                                          -- Studio 테스트용
Daily.snapshot(player, profile) -> table        Daily._debugShift(days)            -- 테스트: 서버가 보는 날짜를 days만큼 민다
AfkLounge.snapshot(player, profile) -> table    AfkLounge._debugTick(player, n)    -- 테스트: 지급 n회를 즉시 처리
```

서로 `ctx.X`로만 부르고, 상대가 없거나 스텁이어도 죽지 않게 짠다 (`ctx.Daily and ctx.Daily.snapshot` 확인, `pcall`).

**Player 속성 추가** (서버가 쓴다): `Cosmetics`(SHOP, JSON 문자열 `{"trail":"id","aura":"id","title":"id","nameColor":"id"}`, 빈 슬롯은 키 없음), `Vip`(SHOP, bool), `Afk`(ATTEND, bool: 지금 쉼터에서 쉬는 중).

### 14.7 클라이언트

- 패널 규칙 (Bus). `OpenPanel(name)`: 그 패널을 열어 달라는 요청. name = `"Character" | "Workbench" | "Shop" | "Daily"`. 주인이 듣고 연다. `PanelOpened(name)`: 주인이 열 때 낸다. 다른 패널 주인은 이걸 받으면 자기 패널을 닫는다. 메뉴 상태는 각자 다른 키로 `Kit.setMenu(key, on)`. `Action:Menu`를 누르면 열린 패널을 닫는다. 런 중(`RunId ~= 0`)에는 열지 않고, 런에 들어가면 닫는다.
- 로비 상단 띠(POLISH의 `LobbyUI`)에 "매점", "출근" 버튼을 둔다. 누르면 `Bus.fire("OpenPanel", ...)`. 출근 버튼에는 `MetaSync.daily.canClaim`일 때 알림 점을 찍는다.
- `Icons.make(id, size?, parent?, opts?) -> Frame`: 이미지 에셋 없이 GuiObject로 그린 픽토그램. `opts.tint`(Color3). 모르는 id면 기본 모양. `Icons.has(id)`. id 목록: 무기 12, 모듈 12, 캐릭터 4의 id와 `scrap robux xp bolt heart shield ticket pass vip gift clock check lock trail aura title namecolor stove stamp cart crown star skull`.
- 이름표(POLISH의 `Nameplates`)는 `Cosmetics` 속성의 `title`, `nameColor`와 `Vip`를 `Defs.Shop.byId[id].style`로 그린다. 꼬리(trail)와 오라(aura)는 SHOP의 `Cosmetics` 컨트롤러가 모든 플레이어 캐릭터에 클라이언트에서 붙인다 (로비와 런 모두).
- 출근 패널은 접속 후 로비에서 찍을 수 있으면 한 번 스스로 뜬다. 쉼터 표시는 `Afk` 속성이 켜진 동안만 보인다.

### 14.8 월드 (WORLD2)

```
workspace.Lobby.Kiosks.ShopKiosk   (Model, ProximityPrompt → OpenMenu "Shop")     매점
workspace.Lobby.Kiosks.DailyKiosk  (Model, ProximityPrompt → OpenMenu "Daily")    출근 도장기
workspace.Lobby.AfkLounge          (Model)  난로 쉼터
  Zone (Part, 투명, CanCollide=false, Anchored)  이 상자 안에 서 있으면 쉬는 중
```
위치는 9장의 로비 배치 표를 따른다. 모든 시설은 스폰에서 한눈에 보여야 한다.

### 14.9 소리, 손맛, 측정값

- Sfx 이름 추가 (POLISH의 `Audio`가 받는다. 다른 파트는 `Bus.fire("Sfx", name, pos?)`로 쏘기만 한다): `crit streak magnet elite_die stamp coin buy equip deny tick`. 모르는 이름은 조용히 무시한다.
- 손맛 기준선 (LEAD가 솔로 런을 가만히 선 채 자동 선택으로 돌려 잰 값): 살아 있는 적 수가 1분 6, 2분 9, 4분 12, 6분 22, 8분 40, 10분 29, 12분 43마리. 상한 150에 한참 못 미친다. 처치 12분에 2,497. 화면이 휑하다는 것이 가장 큰 문제다.
- FEEL의 목표: 솔로에서 살아 있는 적 0:30에 25 안팎, 2:00에 60 안팎, 4:00부터 100~140 유지. 12분 런 처치 3,000~5,000. 서버 step은 상한에서 2 ms 이내, 클라이언트는 외형 300개에서 프레임당 4 ms 이내, `RunSnap` 한 패킷은 1000바이트 미만.
- Studio 테스트 훅 (LEAD의 `ServerStorage.TT_Debug:Invoke(op, a, b)`, 플레이 중 서버에서만): 기존 것에 더해 `speed(배속 1~8)`, `trace(간격 초)` / `traceDump`, `vacuum(초)`, `pass(id, on)`, `day(n)`, `afk(n)`, `meta`.

### 14.10 시장조사 뒤 확정한 것 (05 문서 7장 기준, 14.1~14.9와 다르면 이쪽이 이긴다)

1. **매점 전용 고철**: 로벅스로 산 고철은 `profile.shopScrap`(숫자)에 들어가고 매점에서만 쓴다. 작업대는 받지 않는다 (로벅스가 작업대 강화, 곧 런 안의 힘이 되면 안 된다). `grants.shopScrap = n`. 매점의 고철 상품은 `Progression.spendShop(player, price) -> boolean`으로 값을 치른다 (전용 고철을 먼저 쓰고 모자란 만큼 번 고철을 쓴다. yield 없음). `ProfileSync`에 `shopScrap`이 추가됐다. 화면에는 "고철 1,240 (+매점 전용 500)"처럼 보인다. 새 재화가 아니라 표시만 다른 고철이다.
2. `Defs.Shop`은 확정본이다 (패스 7, 개발자 상품 4, 쿠폰 3, 꾸미기 23). 자리 채우기 id는 없어졌다. `MUL_CAP = 3`. `PREMIUM`은 비어 있다 (Plus/Premium 회원 혜택 없음). 탭에서 팔지 않고 지급만 되는 것은 `hidden = true`이고 `from`에 주는 쪽 id가 있다.
3. 고철로 사는 쿠폰은 계정 경험치만 올린다 (고철 배율이 있으면 쿠폰이 제 값을 벌어 버린다). 고철·경험치 2배 쿠폰 `tk_rush`는 로벅스 상품 `prod_rush`로만 받는다.
4. 로벅스 가격 글자: `assetId ~= 0`이면 `MarketplaceService:GetProductInfoAsync`로 읽은 값을 보여 준다 (지역 가격, 가격 관리 때문에 고정값이면 틀린다). 실패하거나 `assetId == 0`이면 `item.price`.
5. 영구 지급이 딸린 패스(`grants`가 있는 패스)는 무료 체험이 아니라 진짜 소유일 때만 지급한다. 공식 문서의 소유 확인 API를 확인하고 쓴다.
6. `Defs.Daily`: 7칸, 빠져도 칸은 유지, 고철은 레벨당 +4%, 경험치는 다음 레벨 필요량의 비율(한 바퀴에 반 레벨). `Daily.MILESTONES = { { total, items, text } }`: 도장 누적 횟수가 `total`이 되는 순간 `Shop.grant(player, { items })`와 Notice.
7. `Defs.Afk`: 120초마다 지급, 하루 45회(90분)까지. `afkMul`로 생기는 소수점은 버리지 않고 그 접속 동안 다음 지급으로 넘긴다. 런 배율과 쿠폰은 쉼터에 적용하지 않는다.
8. **한 번만 사는 상품**: `product` 행에 `once = true`가 있으면 계정당 한 번이다 (`profile.owned[id] = true`로 표시). 신입 보급 상자는 패스가 아니라 이 방식의 개발자 상품 `prod_starter`다 (저장되는 재화는 패스에 넣지 말라는 공식 권고). 그래서 구성은 패스 6, 개발자 상품 5, 쿠폰 3, 꾸미기 23이다.
9. 패스 무료 체험 중에는 배율(perks)만 적용하고 영구 지급(`grants`)은 진짜 소유(`GetPassOwnershipAsync`의 `Owned`)일 때만 한다. 소유 여부는 접속 내내 믿지 않고 180초마다 다시 확인한다.
10. 프로필 로드 전에 끝난 런을 로드 뒤 정산할 때도 `Shop.consumeRunBoosts`를 적용한다.

---

## 15. 3차: 요령(특성) · 설정 · 로블록스 전용 기능

### 15.1 원칙
- **요령**(특성/퍽)은 계정 레벨과 무작위 캡슐로 얻는다. 모든 요령은 플레이만으로 전부 얻을 수 있다. 로벅스는 "앞당기기"(칸 조기 개방, 선택권)와 **부업 칸**만 판다. 부업 칸에는 전투 능력이 없는 요령(`side = true`)만 들어간다.
- 무작위 캡슐은 **번 고철**(`profile.scrap`)과 무료 캡슐표(`tk_capsule`)로만 연다. 로벅스로 산 매점 전용 고철로는 못 연다: `Progression.spend`만 쓰고 `spendShop`은 금지. 확률은 화면에 숫자로 항상 보여 준다(등급별 %, 합 100).
- 구매 유도는 팝업 금지. 이미 열려 있는 화면에 한 줄로만.
- 판정은 전부 서버. 클라이언트는 id만 보낸다. Roblox API 호출은 전부 `pcall`. 스튜디오에서 안 되는 기능은 조용히 숨는다.
- 12절(스튜디오 규칙)과 14.7(패널 규약, UiKit, Icons)은 그대로 적용.

### 15.2 요령 (담당 PERKS)
소유: `Shared.Defs.Perks`, `Server.Systems.Perks`, `Client.Controllers.PerksUI`.

**Defs.Perks**
```lua
Perks.list / Perks.byId
-- { id, name, desc, icon (Icons id), rarity = "common"|"rare"|"epic", order,
--   bonus = { [statKey] = 1랭크 값 },         -- 전투 요령
--   side = true, account = { scrap = 1.06, xp = 1.06 }, -- 부업 요령 (bonus 없음)
--   char = charId,   -- 그 고물상으로 출동할 때만 효과
--   level = n }      -- 계정 레벨 n이 되면 자동 지급 (캡슐에서는 안 나옴)
Perks.MAX_RANK = 3
Perks.RANK_MUL = { 1, 1.5, 2 }
Perks.SLOTS = { { level = 1 }, { level = 5 }, { level = 15 }, { pass = "pass_knack", side = true } }
Perks.CAPSULE = { cost = 250, odds = { common = 72, rare = 23, epic = 5 }, pity = 10, dupRefund = 100 }
Perks.bonusOf(def, rank) -> { [statKey] = number }   -- account 요령은 1 + (값-1)*RANK_MUL
```
- statKey는 `StatCalc`의 meta 키만: `damageMul`(+0.04 = +4%), `cooldownMul`(-0.03 = 3% 빠름), `areaMul`, `durationMul`, `critChance`(+0.02), `critMul`(+0.08), `luck`(+6), `pickupRange`(스터드), `armor`, `maxHp`, `regen`(초당), `moveSpeedMul`, `jumpMul`, `extraJumps`, `xpMul`(런 안 경험치), `boltMul`, `reviveSpeedMul`, `summonDurMul`, `knockbackMul`. `projBonus`는 금지.
- 수치 예산: 1랭크는 작업대 한 줄 최대치의 절반쯤(흔함: 피해 +4%, 체력 +8, 방어 +2, 재생 0.2, 이속 +2%). 쓸만함은 약 1.5배, 비법은 약 2배이거나 두 능력 + 약점 하나. 전투 칸 3개를 3랭크로 채워도 체감 전투력 +30%를 넘기지 않는다.
- 구성: 전투 흔함 12, 쓸만함 8, 비법 4. 부업 4(흔함 2: 고철 ×1.06 / 계정 경험치 ×1.06, 쓸만함 2: ×1.12). 고물상 전용 4(쓸만함, `char`, `level` = 4 / 6 / 9 / 13). 레벨 지급: 2, 3, 5, 7, 8, 10, 12, 14, 17, 20, 24, 28레벨(28은 비법). 나머지는 캡슐에서만.
- 이름은 한국어, 고물상 분위기. 다른 게임의 이름·문구 금지.

**프로필** `profile.perks = { owned = { [id] = rank }, equipped = { id1, id2, id3, id4 } ("" = 빈칸), draws = n }`, 표는 `profile.tickets.tk_capsule` / `tk_pick`.

**칸** 1번은 처음부터, 2번은 5레벨, 3번은 15레벨. `ctx.Shop.hasPass(player, "pass_knack")`이면 2·3번이 바로 열리고 4번(부업 요령만)이 생긴다. 부업 요령은 아무 칸에나 들어간다. 같은 요령 중복 장착 불가. 닫힌 칸의 요령은 효과만 없고 기록은 남는다.

**리모트** C→S `PerkEquip(slot 1..4, id | "")`, `PerkDraw()`, `PerkPick(id)`, `RequestPerks()`. S→C `PerkSync { owned, equipped, slots = { { open, side, needLevel?, needPass? } ×4 }, capsules, picks, cost, draws, level }`, `PerkResult { kind = "draw"|"pick"|"level", id, rank, dup, refund }`.

**뽑기 규칙** `PerkDraw`: `tk_capsule`이 있으면 그것부터, 없으면 번 고철 250(`Progression.spend`). 등급을 확률로 정하고(10번째마다 쓸만함 이상 보장) 그 등급의 캡슐 대상(`char`·`level` 없는 것) 중 균등. 가진 요령이면 랭크 +1, 최대 랭크면 고철 100 환급(`Progression.grant`). `PerkPick`: `tk_pick` 1장으로 흔함·쓸만함 중 없는 것 하나(전부 있으면 최대 랭크 미만 하나 +1).

**3차 보정(구현 반영됨)**
- 캡슐 대상: `level`이 있는 요령(고물상 전용, 28레벨 비법 포함)도 **이미 가진 뒤에는** 캡슐에서 나온다. 안 가진 레벨 지급 요령은 캡슐에서 안 나오고 그 레벨에 지급된다. 그래서 모든 요령이 플레이만으로 3랭크까지 간다. 선택권은 앞당기기일 뿐이다.
- 선택권이 헛돈이 되지 않게: `Perks.hasPickTarget(player)`가 거짓이면 `Defs.Shop`의 `sellIf = "pick"` 상품(`prod_pick`)은 `ShopBuy`가 구매창을 띄우지 않는다("더 배울 요령이 없어요").
- 유료 무작위 아이템 정책: 프로필 로드 때 `PolicyService:GetPolicyInfoForPlayerAsync`의 `ArePaidRandomItemsRestricted`를 읽어 둔다(pcall, 3회 재시도, 조회 전·실패 시 제한으로 취급). 제한 대상은 `PerkDraw`가 무작위가 아니라 `order` 순서대로 준다(없는 것 먼저, 다 있으면 랭크 낮은 것). `PerkSync.fixedOrder = true`이면 패널은 확률표 대신 "정해진 순서" 안내와 다음에 배울 요령을 보여 준다. 테스트: `Perks._debugRestricted(player, on)`, 디버그 op `restricted(on|"off")`.
- 런 중에는 장착을 바꿀 수 없다(정산 직전에 부업 요령으로 갈아끼우기 방지).

**서버 API**
- `Perks.runBonuses(player, profile) -> { [statKey] = number }`: 열린 칸에 낀 전투 요령만, `char`는 `profile.charId`와 같을 때만.
- `Perks.accountMuls(player, profile, result) -> { xp, scrap }`: 낀 부업 요령의 곱(각 1 이상).
- `Perks.sync(player)`: 레벨 지급분을 맞춘 뒤 `PerkSync` 전송. **이 안에서 `Progression.grant/spend/touch`를 부르지 말 것**(Progression이 프로필이 바뀔 때마다 `Perks.sync`를 부른다). 저장은 `ctx.PlayerData.saveSoon(player, 2)`.
- `Perks._debugGive(player, id, rank) -> string`.
- 비법을 뽑으면 `ctx.Social.announce(text)`가 있을 때만 호출.

**화면** 패널 이름 `"Perks"`(상단 띠 "요령" 버튼이 `OpenPanel("Perks")`를 쏜다). 칸 4개(잠긴 칸은 "Lv.5에 열림" / "요령 가방"), 요령 수첩 격자(가진 것은 랭크 점, 없는 것은 얻는 방법), 캡슐 상자(등급별 확률 표, "10번째는 쓸만함 이상 보장", 가격, 남은 무료 캡슐), 선택권 모드. 뽑기 연출은 짧고 건너뛸 수 있게. 효과음은 있는 이름만.

### 15.3 설정 (담당 SETTINGS)
소유: `Shared.Defs.Settings`, `Server.Systems.Settings`, `Client.Controllers.Settings`(저장소), `Client.Controllers.SettingsUI`. 고칠 수 있는 남의 파일: `CameraCtl`, `Audio`, `DamageNumbers`, `FxRender`, `RunClient.Quality`, `HUD.UiKit`(전역 UIScale 고리 하나), `HUD`(런 메뉴에 항목 하나), 필요하면 `Input`, `Movement`.

- `Defs.Settings.list`: `{ id, group = "조작"|"소리"|"화면"|"편의", kind = "slider"|"toggle"|"choice", name, desc, default, min, max, step, choices = { { value, text } } }`, `Settings.clean(id, value)`(범위 밖·모르는 id는 nil), `Settings.defaults()`.
- 최소 항목: `mouseSens`(0.2~3, 1), `padSens`(0.2~3, 1), `invertY`, `fov`(60~100), `camDist`(0.7~1.5배), `shake`(0~1), `volMaster` / `volMusic` / `volSfx`(0~1), `dmgNumbers`, `flash`("full"|"less"), `quality`("auto"|"low"|"mid"|"high"), `uiScale`(0.8~1.3). **실제로 뭔가 바뀌는 항목만** 넣는다. 장식용 금지.
- 클라이언트 저장소: `ctx.Settings.get(id)`, Bus `SettingChanged(id, value)`. 바꾸면 즉시 적용, 서버 저장은 1.5초 모아서 `SettingsSave({ [id] = value })`(서버: `clean`으로 거르고 `profile.settings`에 저장, rate 1/s). 서버는 프로필 로드 때 `SettingsSync(settings)`. 서버 답이 없어도 기본값으로 동작.
- 패널 이름 `"Settings"`(띠의 "설정" 버튼). 런 중에는 런 메뉴 항목으로 연다. 슬라이더는 마우스 드래그, 키보드·패드 좌우, 터치 모두. "기본값으로" 버튼. `AudioMute` Bus는 그대로 동작(전체 음량 0과 같은 효과).
- Roblox 자체 설정은 건드리지 않는다. 마우스 감도는 Roblox 감도 위에 곱해진다.

### 15.4 로블록스 전용 기능 (담당 SOCIAL)
소유: `Server.Systems.Social`, `Client.Controllers.Social`, `Shared.Defs.Badges`. 고칠 수 있는 남의 파일: `HUD.Roster`, `Nameplates`, (친구 순위를 하면) `Boards`.

1. **친구 초대**: 명단(Roster)에 버튼. `SocialService` 초대 프롬프트(보낼 수 있는지 먼저 확인, 안 되면 버튼 숨김).
2. **친구 표시**: 명단과 이름표에 내 친구 표시. 친구가 들어오면 토스트.
3. **의리 수당**: `Social.runBoost(player, profile, result) -> { xp = 1.1, scrap = 1.1 }`. `result.mates`(같이 뛴 사람 user id 목록) 중 친구가 있으면. 친구 여부는 서버가 직접 확인하고 캐시한다. 클라이언트 말은 안 믿는다.
4. **파티**: `Player.PartyId`(서버) → Player 속성 `Party`(짧은 표식, 없으면 ""). 명단에서 파티원 묶어 보이기. 파티원이 협동 발판에 서면 로비의 다른 파티원에게 Notice.
5. **채팅**: TextChatService. 이름색·칭호·단골 표시를 채팅 이름 앞에(속성 `Cosmetics`, `Vip` 기준). 서버 알림은 리모트 `Announce(text)` → 일반 채널 시스템 메시지: 정규 작업 클리어, 계정 레벨 10단위, 비법 요령 획득. `Social.announce(text)`는 20초에 1건, 대기 5건까지.
6. **배지**: `Defs.Badges = { { key, id = 0, name, desc } }` — `first_run`, `first_clear`, `kills_1000`(한 판), `level_10`, `level_25`, `streak_7`, `coop_clear`, `friend_run`. `Social.award(player, key)`는 id가 0이면 건너뛰고 `profile.badges[key] = true`로 기억. 8개 모두 만들어 id를 채웠다 (2026-12-30, 플레이스 버전 28).
7. (여유 있으면) **친구 순위**: 문서로 확인한 친구 리더보드 API를 `Backend`를 통해서만. 안 되면 탭 자체를 숨김.

서버 API: `Social.runBoost`, `Social.onRunResult(player, result, progress)`(리드가 정산 직후 호출), `Social.announce(text)`, `Social.award(player, key)`, `Social._debug() -> string`.

### 15.5 매점 후속 (담당 SHOP)
- `use` 필드가 있는 표(`tk_pick`, `tk_capsule`)는 런 부스트가 아니다. `ShopUse`는 거절하고, 보관함 카드 버튼은 "요령 수첩 열기"로 `OpenPanel("Perks")`를 쏜다.
- 은근한 구매 유도(각 한 줄, 팝업 없음): 매점 고철 탭에서 고철이 모자랄 때 로벅스 탭 고철 봉지 안내, 결과 화면 고철 줄 아래 "두 배 고철 자루였다면 +N"(패스 없을 때만, 흐린 글씨), 출근 창에 "단골증이면 도장 보상 ×1.2"(단골 아닐 때만).

### 15.6 리드가 이미 넣은 것
- `Net`: S→C `PerkSync`, `PerkResult`, `SettingsSync`, `SocialSync`, `Announce` / C→S `PerkEquip`, `PerkDraw`, `PerkPick`, `RequestPerks`, `SettingsSave`.
- `PlayerData` 기본값: `perks`, `settings = {}`, `badges = {}`.
- `Progression`: `getRunBonuses`가 `ctx.Perks.runBonuses`를 더한다. 정산 배율 = `Shop.consumeRunBoosts` × `Perks.accountMuls` × `Social.runBoost`(합쳐서 최대 4배). 정산 직후 `ctx.Social.onRunResult`. 프로필이 바뀔 때마다 `ctx.Perks.sync`.
- `RunHost`: 결과에 `mates`(다른 팀원 user id 목록). `Config.RUN.RESULT_HOLD = 20`.
- `LobbyUI` 띠: 고물상 / 작업대 / 요령 / 매점 / 출근 / 설정 (소리 끄기 버튼은 설정으로 들어감).
- `Defs.Shop`: `pass_knack`(249), `prod_pick`(99), 숨김 표 `tk_pick`, `tk_capsule`. `Defs.Daily` 7일차에 `tk_capsule` 1.
- 디버그: `perk(id, rank)`, `capsule(n)`, `acclevel(n)`, `perks`, `social`.

## 16. 난이도 단계

정의: `Shared.Defs.Tiers`. `list` / `byId`(숫자 키), `{ id, name, desc, color, add, late, pay, needs }`. `Tiers.get(id)`(모르는 값은 1단계), `Tiers.unlocked(id, tierCleared)`, `Tiers.addAt(def, frac)`.

- 단계: 1 보통, 2 매운맛(×1.25), 3 지옥(×1.6, 2단계를 한 번 깨야 열림). 1단계는 `add = late = 0`이고 초반 4분에만 `early`가 붙는다.
- **세기**: `add`는 0:00, `late`는 정규 작업 끝(12:00)과 그 뒤의 추가 난이도이고 사이는 직선이다. 적 체력, 피해, 스폰 수에 `1 + d.difficulty + addAt`을 곱한다(대장 체력은 등장 시점 값). `d.difficulty`는 0에서 시작하고 런 중 `Director.addDifficulty`만 올린다. 숫자 하나로는 새 계정과 다 키운 계정의 목표를 동시에 맞출 수 없어 둘로 나눴다.
- **초반 가중(`early`, 1단계에만 있음)**: `early = { dmg = 0.45, crowd = 0.3, hold = 180, fade = 240 }`. 접촉 피해에 `1 + dmg`, 스폰 수와 필드 목표에 `1 + crowd`를 곱한다. 0:00~3:00은 전부, 4:00까지 직선으로 줄어 0이 된다. 4:00 이후와 2·3단계는 그대로다. 비율은 `Tiers.earlyShare(def, t)`, 적용은 `Director`의 `multipliers`. 접촉 피해 배율은 0:00 1.20→1.74, 2:00 1.33→1.93, 3:00 1.49→2.16이고 같은 시각의 2단계(2.04, 2.11, 2.28)보다 낮게 둔다(`dmg`가 0.53을 넘으면 3:00 무렵 1단계 접촉 피해가 2단계보다 커진다).
- **초반 가중 측정**(16배속, 새 프로필, 무적·회복·흡수 없음, 자동 선택 0.4초, 칸마다 5판, 값은 중앙값):

  | 값 (dmg / crowd / hold / fade) | good 0~4분 피해 | good 최저 체력 | avg 0~4분 피해 | avg 최저 체력 | avg 4분 전 절반 아래 | avg 생존 |
  |---|---|---|---|---|---|---|
  | 이전 (없음) | 120 | 67% | 223 | 36% | 4/5 | 385초 (n=6, 앞선 측정) |
  | 1차 0.35 / 0.15 / 210 / 285 | 130 | 83% | - | - | - | - |
  | 2차 0.6 / 0.3 / 210 / 285 | 278 | 51% | 340 | 45% | 3/5 | 308초 (기준 330초 미달) |
  | **3차 0.45 / 0.3 / 180 / 240 (현재)** | 284 | 30% | 269 | 52% | 1/5 | 476초 |

  5판으로는 판마다 차이가 커서(현재 값 good 최저 10~68%, avg 생존 200~535초) 2차와 3차의 우열은 가릴 수 없다. 가장 뚜렷한 변화는 good이 받는 피해(중앙값 2배 남짓)이고, avg의 차이는 판마다 흔들리는 폭 안이다.
- 디버그: `early(dmg, crowd)`는 서버가 멈출 때까지만 1단계 값을 바꾼다. `benchDump` 줄 끝 `to 4:00`은 처음 4분의 피해와 최저 체력.
- **프로필**: `tier`(고른 단계, 기본 1), `tierCleared`(깬 최고 단계, 기본 0). `ProfileSync`에 둘 다 실린다.
- **리모트** C→S `TierSet(id)`: 정수, 존재, 해금 여부를 서버가 확인한다. 런 중에는 거절. rate 3/s, burst 5.
- **런**: `run.tier` = `startRun` 목록 첫 사람(파티장)의 단계. 런 폴더 속성 `Tier`. `RunEnd`의 `result.tier`.
- **클리어 기록**: 최종 대장이 쓰러진 틱에 `RunHost`가 남아 있는 멤버마다 `Progression.onTierCleared(player, tier)`를 부른다.
- **보상**: `pay`를 고철·계정 경험치 배율에 곱한다. 매점 × 요령 × 의리 × 단계, 합쳐서 최대 4배.
- **화면**: 패널 이름 `"Tier"`(띠의 "난이도"). 2단계부터 HUD 시계 옆과 결과 화면에 단계 이름표.
- 디버그: `tier(n)`(잠금 무시), `info`와 `profile` 출력에 단계 포함.

## 17. 현지화 (Localization)

- **위치**: `LocalizationService.TT_Strings`(`LocalizationTable`, 원문 `ko-kr`, 번역 `en`). 스크립트의 한글 문자열이 원문이고, 화면 글자는 `AutoLocalize`가 바꾼다. 한국어 플레이어에게는 원문이 그대로 나온다.
- **항목 규칙**
  - `Source`는 화면에 뜨는 완성된 문장과 글자, 공백까지 같아야 한다. 조각이 아니라 `format`이 끝난 뒤의 문장으로 적는다. `Key`, `Context`는 비운다.
  - 바뀌는 값: `{1:int}`은 쉼표 없는 정수만, `{1}`은 아무 글자나(쉼표, 소수, `×2`), `{1:translate}`은 표에 있는 이름(무기, 요령, 단계 등). `{1:translate}`은 다른 틀 문장까지 풀지는 않는다.
  - 같은 한글에는 영어가 하나뿐이다("보통"은 카드 등급, 그래픽 품질, 난이도 모두 Normal).
- **문자열을 추가할 때**: 한글로 쓰고 표에 항목을 더한다. 영어가 칸에 들어가는지 확인한다. 문장을 고치면 표의 `Source`도 같이 고친다.
- **코드로 처리하는 것**
  - `Kit.translate(s)`: 엔진이 바꿔 주지 않는 글자용. 맞는 항목이 없으면 원문을 돌려준다. 채팅 방송(`Social`), 채팅 칭호, 초대 문구, 순위판의 "(나)"와 대체 이름에 쓴다. 서버는 한글 문장을 보내고 클라이언트가 바꾼다.
  - 플레이어 이름이 들어가는 라벨은 `AutoLocalize = false`(HUD 팀 줄, `Roster`, `Nameplates`, `Boards`, 로비 발판 명단).
  - `TextBounds`로 크기를 잡으면 `TextBounds` 변경 신호에 다시 맞춘다. 번역문은 원문보다 늦게 들어온다(`HUD.Prompts`).
- **Studio에서 영어로 보기**: 언어 강제 설정은 스크립트로 먹지 않는다. 플레이 전에 표를 잠시 바꿔 끼운다. 원본을 `ServerStorage`로 옮기고, `SourceLocaleId = "ja-jp"`에 영어를 `ko-kr` 값으로 넣은 같은 이름의 복사본을 둔다. 끝나면 반드시 원본을 되돌린다.
- **게시 후 주인이 할 일(Creator Dashboard > Localization)**: 원문 언어를 한국어로 설정, 영어 추가, 자동 텍스트 수집 켜기, 다른 언어는 자동 번역 켜기. 게임 이름과 설명, 배지, 패스, 상품 이름은 이 표가 아니라 대시보드에서 따로 번역한다.

## 18. Speed pass

- **아레나**: `ARENA_SIZE` 768, `HF_N` 193 (크기와 아래 반경들은 21장에서 2배가 됐다). 지형 함수는 `ServerStorage.TT_ArenaGen`(편집용, 게임은 쓰지 않음)에 있다. `G.write(centre)`가 한 아레나의 지형을 쓰고, `G.bounds`가 벽과 `Origin`을 맞추고, `G.copy`가 Slot_1의 소품과 마커를 다른 슬롯으로 복사한다. 6곳은 항상 같아야 한다.
  - 벽 안쪽에 `Rock`을 쓰지 않는다. 엔진이 Rock 표면을 월드 좌표에 따라 흔들어서 슬롯마다 높이가 달라진다.
  - 구조: 가운데 광장, 반경 232의 순환 도로(바깥쪽 경사), 남북 하프파이프(순환 도로를 끊어 점프 구간을 만든다), 동서 물결길, 반경 140의 도약대 4개, 네 모서리 고원, 가장자리 쿼터파이프. 구역 색: 북동 주황, 남동 분홍, 남서 노랑, 북서 청록.
- **이동**: 상수는 `Config.MOVE`와 `Shared.MoveMath`. 달리다 슬라이드하면 `SLIDE_KICK`배로 튀어 나가고(`SLIDE_KICK_COOLDOWN`), 슬라이드 점프는 `SLIDE_JUMP_GAIN`만큼 속도를 더한다(`BHOP_CAP`까지). 오르막에서 뛰면 오르던 속도가 점프에 더해진다.
- **`TT_SpeedPad`** (CollectionService 태그): 특성 `Speed`, `Up`. 방향은 파트의 LookVector. `Up = 0`은 가속 띠(양방향), `Up > 0`은 발사판.
- **Bus**: `MoveBurst("dash" | "pad" | "strip")`를 `Movement`가 보낸다. 듣는 곳은 `CameraCtl`, `SpeedFx`.
- **`Movement`**: `getVelocity()`, `isGrounded()`, `getRoot()` 추가. **`Audio.setWind(k)`**: 바람 소리 세기 0..1.
- **`Controllers.SpeedFx`**: 화면 가장자리 줄무늬(카메라 앞의 Beam), 바람, 발밑 먼지와 불꽃. 시야각과 기울기는 `CameraCtl`.
- **설정 `speedFx`** ("속도 연출", 기본 켜짐): 위 연출을 모두 끈다. `flash = "less"`는 약하게 남긴다. 기기의 동작 줄이기 설정도 따른다.
- **`Config.ENEMY_PACE`**: 일반 적과 보스의 이동 속도에 곱한다. 이동 속도를 바꾸면 이 값으로 난이도를 맞춘다.
- **Codec**: 위치는 `ARENA_SIZE`를 4096칸으로 나눈 값(0.1875 stud, 21장 이후 0.375).
- **런 시작과 스트리밍**: `Characters.isMoving(player)`가 참이면(이동 중, 지면을 받는 중) `RunHost`가 시작을 최대 6초 더 미룬다.
- **시험 도구**: `bench("1,2,3", "avg|good|run|hop,횟수,배속[,멈출 초]")`, `benchDump`, `kite "off"`. 봇은 서버 틱 안에서 움직여 배속과 무관하게 같은 실력이다. `run`과 `hop`은 아무것도 안 보고 순환 도로만 돈다(그냥 달리면 안전한지 보는 용). 결과 줄의 `low`는 가장 낮았던 체력, `half@`는 체력이 처음 절반 아래로 간 시각, `dmg/min`은 분당 받은 피해다.

## 19. 화면 가림 줄이기 (Screen clarity pass)

**배율 규칙** (`HUD.UiKit`)
- 캔버스 1단위 = 1px. 1920×1080까지는 확대하지 않고, 그보다 큰 화면은 늘어난 만큼의 3/4만 커진다(최대 2배). 작은 화면은 최소 캔버스(HUD 700×330, 모달 1110×545)가 들어갈 때까지 줄어든다.
- 모달은 최대 1.15배(`MODAL_CAP`), 레벨 업 카드는 0.85배. `Kit.screen(name, order, modal, cap)`.
- 설정 "UI 크기" 80~130%는 이 값에 곱한다. 화면에 들어가는 만큼만 커진다.
- **상단 바 줄**: `Kit.topbar(name, order, minW)`(`ScreenInsets = TopbarSafeInsets`). 높이를 숫자로 박지 않는다. 터치에서는 배율이 1 밑으로 내려가지 않는다(버튼 44px 유지). 화면 한가운데에 두려면 `Kit.screenMiddle(root, obj, left, right)`.

**항상 떠 있는 HUD** (단위 px, 배율 1). 가운데 60%×60%에는 아무것도 두지 않는다. 목표는 화면의 8% 이하.

| 요소 | 크기 | 자리 |
|---|---|---|
| 타이머 | 112×34 | 상단 바 줄, 화면 가운데 |
| 처치·볼트 칩 / 메뉴 | 88×32 둘 / 44×32 (터치 44×44) | 상단 바 줄 오른쪽 |
| 연속 처치 | 150×62 (숫자 24~30) | 칩 아래 오른쪽 |
| 체력 / 경험치 / 레벨 | 380×16 / 380×6 / 40×26 | 아래 가운데 |
| 무기·모듈 칸 | 44×44 여덟 (폰은 아래 묶음 전체 0.78배) | 맨 아래 한 줄 |
| 대장 체력 | 420×14 + 이름 한 줄 | 타이머 아래 |
| 팀 줄 | 150×26 | 왼쪽 가장자리, 협동만 |
| 퇴근 버튼 | 160×44 | 칩 아래 오른쪽, 클리어 뒤만 |
| 알림 배너 (잠깐) | 400×42 | 위쪽 가운데 |

**로비**: 띠 684×46(상단 바 줄 오른쪽), 폰은 아이콘만 있는 44×44 버튼 7개. 명단 폭 196, 난로 쉼터 표시 380×94, 토스트 높이 32, 조작 안내 높이 28.

**피해 숫자**: 고정 화면 크기. 보통 20~22, 치명타 26~34(창 높이 900 기준, 0.8~1.6배), 45 studs보다 멀면 0.75배까지 줄어든다. 동시에 8/14/20개(품질 낮음/보통/높음), 0.5초(치명타 0.7초).

**내 편 이펙트 한도** (`FxRender`). 적의 예고와 탄은 건드리지 않는다.
- 카메라에서 내 캐릭터까지의 선(과 캐릭터)에서 10 studs 안에 들면 남은 불투명도의 최대 70%를 더 뺀다: `veil`, `veilParts`.
- 광선: 심 0.8, 번짐 2.2 studs 이하(투명도 0.78 이상). 캐릭터에서 10 studs까지는 심 0.66, 번짐 0.91. 실제 판정 폭은 서버 값 그대로다.
- 부채꼴: 불꽃 0.55 이상, 바닥 0.86 이상, 0.28초 이하. 폭발 껍질 0.78, 심 0.35에 지름 절반. 장판 0.72, 오라 0.93.

**터치 영역** (`Kit.button`, `Kit.TOUCH_MIN = 44`): 터치 입력에서 버튼이 화면에 44px보다 작게 그려지면(폰에서 줄어든 모달) 보이지 않는 자식 버튼 `Hit`을 가운데에 두고 44px까지 넓힌다. 모양은 그대로다. `Kit.button`을 거치지 않는 버튼은 해당 없음.

**18장 속도 패스 수치 (전 → 후)**

| 값 | 전 | 후 |
|---|---|---|
| `RUN_SPEED` / `BHOP_CAP` / `SLIDE_CAP` / `ABS_CAP` | 20 / 42 / 55 / 75 | 26 / 56 / 72 / 98 |
| `DASH_SPEED` / `DASH_COOLDOWN` / `JUMP_HEIGHT` | 60 / 2.5 / 9 | 80 / 2.0 / 10 |
| `FLAT_SLIDE_DECAY` / `SLIDE_KICK` / `SLIDE_JUMP_GAIN` | 0.40 / 없음 / 없음 | 0.30 / 1.55 / 0.05 |
| `BASE_PICKUP_RANGE` / `ENEMY_PACE` | 12 / 없음(1) | 16 / 1.25 |
| `Timeline.RING` near / far / `RELOCATE_DIST` | 45 / 72 / 95 | 57 / 92 / 125 |

## 20. 이펙트 다시 만들기 (Effects pass)

판정, 반경, 시간, 네트워크 형식은 그대로다. 그리는 방법만 바꿨다. 전투 이펙트에 네모나 단색 Part를 쓰지 않는다. Part는 실제 물건(렌치, 깡통, 바퀴덮개, 밥솥, 적 탄의 검은 공)에만 쓴다.

**도구** (`FxRender.Kit`)
- `Kit.rec(e, "line" | "arc" | "flat", 그림, 색, 빛, z, important)`: 그림을 입힌 Beam. `line`은 카메라를 보는 띠, `arc`는 바닥의 고리나 부채꼴 테두리(4분원마다 Beam 1개), `flat`은 바닥에 누운 띠.
- `Kit.area`: 빛나는 테두리 밑에 까는 바닥 면(CylinderHandleAdornment 1개).
- `Kit.puff(종류, 위치, 색, 크기, 개수, 속도, 가림, important)`: 풀에 있는 ParticleEmitter로 한 번 터뜨린다. `Kit.hold` / `Kit.fire`는 이펙트 하나가 빌려 쓰는 방출기.
- Beam의 폭은 Attachment의 Y축, 진행은 X축이다. Beam 그림에는 데칼 ID가 아니라 이미지 ID를 넣는다.
- 그림: `line` 11437109125(데칼 11437109182), `plasma` 119094363918228(데칼 86406621856457), 나머지는 `rbxasset://textures/particles/`.

**상한** (품질 낮음 / 보통 / 높음)

| 것 | 상한 |
|---|---|
| Beam | 130 / 240 / 400, 위험 예고, 몸에 붙는 것, 충전탑은 +250. 넘으면 `Kit.rec`이 nil을 돌려주니 목록에 구멍이 생길 수 있다 |
| 바닥 면 | 60 / 90 / 120 |
| Part | 40 / 70 / 110, 중요한 것은 +40 |
| ParticleEmitter | 전부 합쳐 69개를 미리 만들어 돌려 쓴다. 기본은 꺼져 있고 `Emit`만 쓴다 |
| 내 편 입자 | 초당 160 / 340 / 620, 개수 배율 0.45 / 0.75 / 1. 적 것은 줄이지 않는다 |

**종류별**

| 이펙트 | 만드는 법 |
|---|---|
| `Shot` 내 탄 | 흰 심 + 색 번짐 + 가늘어지는 꼬리, 총구 빛, 끝에서 불꽃. 철근은 안에 강철 봉 |
| `Shot` 깡통 | 구르는 금속 깡통 + 도화선 빛 + 꼬리 |
| `Shot` 적 | 검은 공 + 마젠타 번짐 + 가로 가시 + 꼬리 |
| `Orbit` | 강철 렌치 + 도구 쪽으로 넓어지는 휘두른 자국 |
| `Cone` | 불길 입자 + 노즐의 밝은 줄기 + 앞으로 밀려나는 부드러운 호 |
| `Chain` | 감기는 전류 그림 + 0.055초마다 길이 바뀌는 흰 심 + 마디 불꽃 |
| `Zone` | 천천히 도는 웅덩이 그림 두 장 + 부드러운 테두리 + 거품. 적 장판은 검은 바닥과 마젠타 테두리 |
| `Boom` | 내 것: 색 충격파 고리, 흰 심, 불꽃, 옅은 연기. 적 것: 마젠타 고리와 번짐, 가운데 검은 연기, 검은 파편 |
| `Rang` | 도는 금속 덮개 + 빛 고리 + 꼬리 |
| `Beam` | 19장 한도 그대로. 부드러운 심과 번짐, 끝점 빛과 바닥 자국, 불꽃 |
| `Mine` | 밥솥 + 숨쉬는 램프 빛 + 흰 바닥 고리 |
| `Aura` | 옅은 바닥 빛 + 테두리 + 퍼지는 물결 + 테두리의 작은 전류 |
| `Telegraph` | 검은 바닥 + 차오르는 마젠타 면과 밝은 앞선 + 단단한 선이 든 빛나는 테두리. 부채꼴은 옆선도 그린다. 직선은 레일과 화살촉 |
| `PlayerFx` | 입자, 부드러운 고리. 보호막은 ForceField 재질 구 |
| 명중 / 치명타 | 불꽃 / 별빛. `Bus`의 `Sfx` `hit`, `crit`(이미 속도 제한됨)을 듣는다 |
| 처치 | 연기 + 불꽃. 정예와 보스는 고리와 큰 번짐 추가 |

- `flash = "less"`: 흰 번쩍임, 별빛, 전류 떨림, 예고의 맥박을 없애거나 약하게 한다.
- 내 편 이펙트는 카메라와 캐릭터 사이에 들면 흐려진다(`inWay`, 19장). 입자도 같은 규칙을 4단계로 따른다.

**충전탑** (`FxRender.Pylon`). 서버는 상태만 가진다. 모델 태그 `TT_Pylon`, 속성 `Progress`(0..1), `Used`, `Radius`. 클라이언트가 이것만 읽어 부드럽게 잇는다.
- 어디 있나: 하늘로 솟는 청록 빛기둥(아레나 어디서나). 다 쓰면 꺼진다.
- 어디 서나: `Radius`의 청록 테두리. 조각 16개가 각자 밑의 땅에 붙어서 도랑과 비탈에서도 묻히지 않는다. 190 studs 안에서만 그린다.
- 충전 중: 빛기둥과 테두리가 밝아지고, 고리가 탑으로 빨려 들고, 불빛이 솟고, 탑 머리에서 안에 있는 플레이어(최대 4명)까지 전류가 이어진다.
- 얼마나: 테두리 안쪽 눈금 20칸이 한 바퀴 돌며 켜지고, 탑 몸통이 아래에서 위로 차고, 탑 위에 10칸 계기가 뜬다.
- 줄어들 때: 셋 다 짙은 파랑으로 깜빡이며 되돌아간다.
- 끝: 충격파 두 겹, 큰 번짐, 불꽃. 몸통은 계속 켜져 있다.
- 바닥 면이 가운데서 바깥으로 차오르는 표현은 적의 예고만 쓴다. 충전탑에는 쓰지 않는다.

**시험할 때**
- 서버가 뜨고 몇 초 뒤에야 지형 높이를 다 읽는다(`EnemySim.start`). 그 전에 `start`를 부르면 높이가 전부 0인 런이 되어 적과 바닥 이펙트가 땅속에 그려진다.
- `screen_capture`에는 `AlwaysOnTop` BillboardGui가 찍히지 않는다. 충전탑 계기가 그렇다.

## 21. 크기 패스 (Scale pass)

사용자 요청(2026-12-30): 맵이 작다. 맵을 키우고 속도를 올리고 몹을 키워, 거인이 있는 세계에 들어간 것 같은 크기감과 속도감을 낸다.

**방법**: 스터드 값을 전부 같은 비율로 늘리지 않았다 (그러면 화면에 보이는 것이 그대로다). 세계는 2배, 이동은 1.3배, 적 몸집은 1.4배로 따로 늘렸다. 캐릭터 크기, 무기 사거리와 판정, 플레이어 피격 반경은 그대로다. 그래서 캐릭터가 상대적으로 작아지고, 같은 시간에 지나가는 지형이 줄어드는 대신 달릴 거리가 4배 넓이로 늘었다.

| 값 | 전 | 후 |
|---|---|---|
| `ARENA_SIZE` / `ARENA_MARGIN` / `HF_CELL` (`HF_N`은 193 그대로) | 768 / 6 / 4 | 1536 / 12 / 8 |
| 지형 높이, 소품, 벽, 마커 (슬롯 6개) | 1배 | 2배 (경사는 그대로) |
| `RUN_SPEED` / `BHOP_CAP` / `SLIDE_CAP` / `ABS_CAP` | 26 / 56 / 72 / 98 | 34 / 72 / 94 / 128 |
| `DASH_SPEED` / `JUMP_HEIGHT` | 80 / 10 | 104 / 12 |
| `Config.ENEMY_SCALE` (적과 대장의 반경, 겉모습) / `Config.SHOT_SCALE` (적 탄) | 1 / 1 | 1.4 / 1.2 |
| `ENEMY_PACE` | 1.25 | 1.6 |
| `BASE_PICKUP_RANGE` / `REVIVE_RADIUS` | 16 / 8 | 20 / 10 |
| `Timeline.RING` near / far / frontNear / safe / fastFrom / maxHeightDiff | 57 / 92 / 78 / 50 / 31 / 25 | 80 / 129 / 109 / 70 / 40 / 50 |
| `Timeline.RING` circleNear / circleFar / fallback, `RELOCATE_DIST`, 떼 반경 | 64 / 80 / 66, 125, 9 | 90 / 112 / 92, 175, 13 |
| `EnemyAI` 거리 (돌진, 침, 끓는 폭발, 반장 오라, 대장 `REACH`와 갑옷 반경) | 1배 | 1.4배 (침 속도는 31 → 40) |
| `EnemySim` 격자 `CELL` / `GRID_RADIUS` | 8 / 4 | 12 / 6 |
| `CameraCtl` `DIST_RUN` | 19 | 22 |
| `EnemyRender` 세부 거리 NEAR / MID / FAR | 45·75·120 / 90·140·200 / 170 | 58·98·156 / 117·182·260 / 220 |
| `PickupRender` 보이는 거리 | 130 / 190 / 260 | 170 / 250 / 340 |
| 상호작용 구조물 템플릿, `PROMPT_RANGE` / `STAKE_RADIUS` | 1배, 14 / 10 | 1.5배, 18 / 14 |
| 발사판 `Speed` / `Up`, 가속 띠 `Speed` | 88 / 80, 78 / 125, 62·66 | 124 / 113, 110 / 176, 81·86 |
| `StreamingMinRadius` / `StreamingTargetRadius` | 192 / 832 | 320 / 1536 |
| `Atmosphere.Density` | 0.3 | 0.2 |

- **적 크기**: `Defs.Enemies`의 표는 처음 값 그대로 두고, 모듈이 불릴 때 `radius`와 `size`에 `ENEMY_SCALE`(적, 대장)이나 `SHOT_SCALE`(털털이를 뺀 퍼펫)을 한 번 곱한다. 크기를 바꾸려면 설정 숫자만 고친다.
- **지형**: `ServerStorage.TT_ArenaGen`의 `G.K = 2`. `G.height` / `G.material` / `G.onRoad`는 처음 크기(768)의 모양이고, 실제 땅 높이는 `G.heightK(u, v) = K × G.height(u / K, v / K)`다. `G.write`와 `G.bounds`는 큰 크기로 쓴다 (지형 반폭 864, y −8부터 128까지, 벽 높이 600). 18장의 반경(순환 도로 232, 도약대 140 등)은 전부 2배로 읽는다.
- **슬롯**: `Slot_i`마다 피벗을 아레나 가운데 y 0에 두고 `ScaleTo(2)`를 했다. 속성 `ScaleK = 2`가 표시다 (두 번 늘리지 않게 한다). `Origin`은 가운데 − (768, 0, 768).
- **다시 만들 때**: Slot_1을 고친 뒤 `G.copy`로 복사하고, 6곳에 `G.write`와 `G.bounds`를 다시 돌린다. 지형을 쓰기 전에 옛 지형이 있던 범위를 Air로 비운다.
- **봇**: `DebugHooks`의 순환 도로 봇 반경은 `ARENA_SIZE × 0.302`, 봇의 시야와 내다보는 거리는 1.3배.
- **늘리지 않은 것**: 무기 사거리와 판정, 플레이어 몸 반경, 로비. 난이도는 `ENEMY_PACE`와 `Timeline.RING`으로 맞춘다. 측정값은 `docs/TESTPLAN.md`의 S 항목.

**같은 날 들어간 수정 (버전 30)**

- `PlayerData.writable(player)`: 이번 접속의 기록이 저장되는지 (불러오는 중, 불러오기 실패, 잠금을 잃은 뒤에는 false. Studio 모의 저장소는 true). `Shop.buyRobux`와 `processReceipt`가 이것으로 로벅스 구매를 막는다.
- `Lobby.scan`: 프로필이 아직 없는 플레이어는 발판 인원에 넣지 않는다.
- `MoveAudit`: 한도를 넘은 거리의 합(`EXCESS_BUDGET = 900`)으로도 `speed` 표시를 한다. 발밑 7 studs 안에 땅이 없는 채로 10초가 넘으면 `air` 표시를 하고 땅에 내려놓는다. `RunHost.keepInside`는 벽 밖으로 나간 횟수(5초 간격으로 셈)가 3이 되면 `bounds` 표시를 한다.
- `Client.Controllers.SelfMark`: 런 중(`RunId ~= 0`) 내 캐릭터에 청록 `Highlight`(`TT_SelfMark`, `AlwaysOnTop`) 하나. 적 떼와 이펙트 너머로 캐릭터 위치가 보인다.
- `HUD`: 작은 "퇴근하기" 버튼 왼쪽에 키보드 입력일 때 "M" 키 표시. M 메뉴를 열면 퇴근하기에 초점.
