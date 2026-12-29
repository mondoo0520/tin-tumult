# 02. 이동 / 입력 / 권한(Authority) 조사

조사일 2026-12-29. Studio MCP `get_best_practices`(2026-12-15 갱신본), `rbx-server-authority` 스킬, create.roblox.com 문서(2026-12-18 갱신본), DevForum 출시 글을 근거로 씀.

표기
- **[문서]** 공식 문서/스킬에서 확인
- **[포럼]** DevForum 글을 요약 도구로 읽은 것. 원문 재확인 권장
- **[미검증]** 문서에 없거나 플레이테스트가 필요한 것
- 아래 Luau는 이 게임용으로 새로 쓴 것이고 **아직 실행해 보지 않았다**. API 이름과 시그니처만 문서와 대조했다.

## 0. 한눈에

| 항목 | 상태 | 우리 선택 |
|---|---|---|
| Server Authority (SA) | 정식 출시 2026-07-09 [포럼], 퍼블리시 가능, 베타 토글 불필요로 보임 | v1에서는 **끔** (`AuthorityMode = Automatic`). 이동 코드는 나중에 옮길 수 있게 분리 |
| Character Controller Library (CCL) | 기본 능력은 라이브 가능 [포럼], **커스텀 능력은 Studio 베타 필요** [문서] | v1에서는 **안 씀** |
| 이동 구현 | - | Humanoid 유지 + 클라이언트 속도 제어 + 순수 함수 모듈 |
| Input Action System (IAS) | 현행 표준. `ContextActionService`는 퇴역 중 [문서] | **전면 사용** |
| `PreferredInput`, `Player.Presence` | 현행 표준 [문서] | **사용** |
| Avatar Joint Upgrade | 2027-02-18부터 모든 R15에 강제 [문서] | 처음부터 `AnimationConstraint` 기준 |

---

## 1. Server Authority

### 무엇인가
서버가 상태의 유일한 기준이고 클라이언트는 입력만 보낸다. 클라이언트는 몇 스텝 앞을 예측하고, 서버 결과와 다르면 롤백 후 재시뮬레이션한다. [문서]

### 켜는 법 [문서]
`Workspace.AuthorityMode` (`Enum.AuthorityMode`): `Server`(0) / `Automatic`(1, 기존 네트워크 소유권 방식). **플레이스 전체 설정**이라 로비는 끄고 아레나만 켜는 식은 안 된다.

`Server`로 바꾸면 같이 켜지는 것:

| 속성 | 값 | 부작용 |
|---|---|---|
| `NextGenerationReplication` | 켜짐 | - |
| `PlayerScriptsUseInputActionSystem` | `Enabled` | 기본 조작 스크립트가 IAS로 바뀜 |
| `SignalBehavior` | `Deferred` | 이벤트가 조금 늦게 발생 |
| `UseFixedSimulation` | 켜짐 | 고정 스텝 |
| `StreamingEnabled` | 켜짐 | 먼 파트가 클라이언트에 없을 수 있음 |

스킬은 코드로 `workspace.AuthorityMode = Enum.AuthorityMode.Server`를 시도하고 실패하면 Properties 창에서 직접 바꾸라고 한다.

### SA에서 코드가 지켜야 할 것 [문서]
1. 시뮬레이션은 `ReplicatedStorage`의 ModuleScript 하나. 서버 Script와 클라이언트 Script가 둘 다 require.
2. 게임플레이 변경은 바인딩된 함수 안에서만:
   `RunService:BindToSimulation(function: (number) -> (), frequency?: StepFrequency, priority?: int): RBXScriptConnection`
3. 변하는 상태는 전부 **예측되는 인스턴스의 Attribute**(보통 HumanoidRootPart). Luau 변수와 Player의 Attribute는 롤백되지 않는다.
4. 입력은 **Player의 자손인** InputContext의 `InputAction:GetState()`로만 읽는다.
5. 시간은 `time()`만. `os.clock()`, `tick()`, `math.random()`, yield는 금지.
6. 안에서 못 하는 것: `Humanoid.Health` 쓰기, `TakeDamage`, `Destroy`, 기존 인스턴스의 `Parent` 변경, `Sound:Play`, RemoteEvent 발사. Attribute에 의도를 적고 `PostSimulation`(서버)이나 `RenderStepped`(연출)에서 처리한다.
7. 카메라 방향은 `Player:GetCameraState()`. SA 전용이고 `CFrame`은 입력과 동기화된다.

예측 제어: `RunService:GetPredictionStatus(instance)`, `RunService:SetPredictionMode(instance, Enum.PredictionMode.Automatic | On | Off)`, `RunService:IsResimulating()`.

| 대상 | 클라이언트가 예측하나 [문서] |
|---|---|
| 내 캐릭터 | 항상 |
| 근처의 비고정 파트 | 자동 |
| Anchored 파트 | 안 함 (`On`으로 강제해야 함) |
| 다른 플레이어 | 안 함. 약간 과거 모습으로 보임 |

한도: 인스턴스당 Attribute 앞 64개만 복제, 이름과 문자열 값은 50자까지.

### 문서끼리 어긋나는 점
`BindToSimulation` 기본 주기가 레퍼런스에는 `Hz60`, 스킬에는 "실측 30 Hz"로 적혀 있다. **항상 `Enum.StepFrequency.Hz60`을 명시한다.**

### 켰을 때 우리 게임에서 어려워지는 것

| 상황 | 문제 |
|---|---|
| 버니합·대시·에어스트레이프 | 반응이 급할수록 예측 실패 보정이 크게 보인다. 문서도 느린 가속이 더 매끄럽다고 설명 |
| 적의 넉백·피격 | 서버만 아는 사건이라 매번 예측이 틀리고 위치가 보정됨 |
| 저사양 모바일 + 높은 핑 | 재시뮬레이션을 감당 못 하면 엔진이 **입력 지연을 넣는다** |
| 레벨업 배율 | 이동에 쓰는 값은 예측 인스턴스의 Attribute로 옮겨야 함 |
| 적 수백 마리 | 비고정 파트면 자동 예측 대상이 되어 비용 증가. Anchored 렌더용 모델이면 피할 수 있음 |
| `Tool` | 완전 지원 아님. 우리는 자동 발사라 영향 적음 |
| 서버 CPU | 사용량 증가 [포럼]. 적 시뮬레이션과 예산을 나눠 써야 함 |

얻는 것: 기본 캐릭터의 속도핵·비행핵이 원천 차단된다.

### 권고: v1에서는 켜지 않는다
- PvE 협동이라 이동 치트의 피해가 작다. **적, 피해, 처치, 경험치, 드롭, 랭킹 점수는 어차피 서버 코드가 정한다.**
- 자기 캐릭터를 클라이언트가 소유하면 이동에 네트워크 지연도, 롤백도 없다.
- 공식 가이드는 SA가 서버 속도 검사를 대체한다고 권한다. 우리는 이 권고를 **알고도 따르지 않는 것**이므로 아래 최소 방어는 반드시 넣는다.

**가장 싼 올바른 조합**
1. `AuthorityMode = Automatic`, 캐릭터는 클라이언트 소유
2. 전투·보상·점수는 전부 서버 판정. 클라이언트가 피해량이나 점수를 보내는 Remote는 만들지 않음
3. 서버의 느슨한 이동 검사. 킥 대신 **그 런을 랭킹에서 제외**
4. 이동 계산을 순수 함수로 분리(§2). SA로 갈 때 드라이버만 교체

```lua
-- ServerScriptService/MoveAudit.server.lua  (서버)
local Players = game:GetService("Players")
local WINDOW, BASE, CAP, SLACK = 1, 24, 3, 1.35
local last: { [Player]: Vector3 } = {}
local strikes: { [Player]: number } = {}

-- 서버가 텔레포트시킨 직후에는 last[player] = nil 로 비워 오탐을 막는다.
task.spawn(function()
	while true do
		local dt = task.wait(WINDOW)
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not root then last[player] = nil; continue end
			local flat = root.Position * Vector3.new(1, 0, 1)
			local prev = last[player]
			last[player] = flat
			if not prev then continue end
			local limit = BASE * (player:GetAttribute("SpeedMul") or 1) * CAP * SLACK
			if (flat - prev).Magnitude / dt > limit then
				strikes[player] = (strikes[player] or 0) + 1
				if strikes[player] >= 3 then player:SetAttribute("RunUnranked", true) end
			end
		end
	end
end)
Players.PlayerRemoving:Connect(function(p) last[p] = nil; strikes[p] = nil end)
```
대시 속도(§2의 `DASH_SPEED`)가 `limit`을 넘지 않게 두 값을 같이 조정한다.

**SA로 전환할 조건**: PvP 추가, 보상이 걸린 경쟁 랭킹, 또는 `RunUnranked` 비율이 실제로 높을 때.

---

## 2. Character Controller Library와 이동 세트

### 무엇인가 [문서]
`ControllerManager` 위에서 도는 Luau 캐릭터 컨트롤러. 능력(ability) 단위로 달리기, 점프, 등반 등을 구성한다. 삽입할 에셋이 아니라 내장 패키지다: `require("@rbx/AvatarAbilities")`.

켜기: 저장 → **Avatar 탭 > Avatar Settings > Movement > Motion System > Classic Movement**.

### 상태가 출처마다 다름

| 출처 | 내용 |
|---|---|
| CCL 문서 | "베타". `File > Beta Features > AvatarAbilities Character Controller Library`를 켜야 함 |
| `get_best_practices` | 신규 게임에 권장. **커스텀 능력은 Studio 베타 필요** |
| DevForum 2026-04-08 [포럼] | 기본 능력은 라이브 사용 가능. 커스텀 능력 API는 "곧" |

→ 커스텀 능력이 퍼블리시된 서버에서 도는지는 **확인하지 못했다**. 우리 이동은 거의 전부 커스텀이라 이것 하나로 v1 탈락이다.

[포럼]의 알려진 문제: 가파른 경사에서 미끄러짐, 평평한 벽에 점프하면 달라붙음, `Humanoid:MoveTo` 미지원. 경사와 벽은 우리 게임의 핵심 상황이다.

SA와의 관계: 능력 콜백은 예측 클라이언트와 서버 양쪽에서 돌고, `abilityCtx.State`는 롤백되며 `abilityCtx.Local`은 안 된다 [문서]. SA와 호환된다고 하고 [포럼], opt-in 설정도 별개지만, SA 없이 **커스텀** 능력이 어떻게 도는지는 [미검증].

### CCL로 만든다면

| 기능 | CCL 방식 |
|---|---|
| 지면 가감속·마찰 | `GroundController.AccelerationTime`, `DecelerationTime`, `Friction`, `FrictionWeight` |
| 공중 관성 | `AirController.MaintainLinearMomentum`, `MoveMaxForce`, `MoveSpeedFactor` |
| 속도 배율 | `getAbilityConfigurationForCharacter(character, "Running")`의 `SpeedMultiplier` Attribute |
| 점프 배율 | `"Jumping"`의 `JumpHeight` Attribute (`UseJumpPower` 확인) |
| 대시, 더블점프, 슬라이드 | 커스텀 능력. 슬라이드는 `Input.Mode = "Hold"` |
| 버니합, 에어스트레이프 | 해당 옵션 없음. `OnUpdate`에서 직접 속도 계산 |

형태 참고용 더블점프:
```lua
-- ReplicatedStorage/CustomAbilities/AirHop (ModuleScript, 공유)
local AA = require("@rbx/AvatarAbilities")
local Sensor, Rule = AA.Identifiers.Sensor, AA.Rule

local AirHop: AA.AbilityDefinition = {
	Name = "AirHop",
	Input = { InputName = "AirHop", Mode = "Press", ActionSlot = 7 },
	StartsWhen = Rule.All(Rule.Not(Sensor.Ground), Rule.Not("AirHopSpent")),
	RunsWhile = "AirHopWindow",
	TimedLabels = { OnStart = { AirHopWindow = 0.1 }, OnStop = { AirHopSpent = 0.8 } },
}
function AirHop.OnStart(managerCtx, _abilityCtx)
	local root = managerCtx.AbilityOwner.PrimaryPart
	if root then
		local v = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(v.X, 52, v.Z)
	end
end
return AirHop
-- 등록(서버): AvatarAbilities.waitForAbilityManager(character, 10):AddAbility(module)
-- addAbilityForCharacter()는 deprecated. 콜백 안에서 yield 금지.
```

### 대안 비교

| 방법 | 장점 | 단점 |
|---|---|---|
| **A. Humanoid + 속도 제어 (채택)** | 계단, 높이 유지, 애니메이션, 사망 처리를 그대로 씀. 베타 의존 없음 | Humanoid 내부 힘과 충돌할 수 있어 튜닝 필요. 공식이 권하는 새 방식은 아님 |
| B. `ControllerManager` 직접 구성 | 정식 물리 컨트롤러, 속성 다수가 SA 접근 가능 | 센서, 상태 전환, 애니메이션 연결을 직접 구현 |
| C. `Humanoid.EvaluateStateMachine = false` | Humanoid 간섭 완전 제거 | 바닥 감지와 지지력도 사라져 전부 직접 구현 |

A의 요령: 매 스텝 `Humanoid:Move(현재 속도 방향)`과 `WalkSpeed = 현재 속력`을 함께 넣어 **Humanoid의 목표를 우리 속도와 일치**시킨다. 그러면 서로 당기지 않는다. [미검증: 첫 스파이크 과제]

### 계산 모듈 (순수 함수, 단위 테스트 가능)
```lua
--!strict
-- ReplicatedStorage/Shared/MoveMath (ModuleScript, 공유)
export type State = {
	groundTime: number, coyote: number, buffer: number, lock: number,
	airJumps: number, dashLeft: number, dashReady: number, dashDir: Vector3,
}
export type Input = {
	wish: Vector3,          -- 수평, 크기 0..1, 월드 기준
	jumpPressed: boolean, jumpHeld: boolean, slideHeld: boolean, dashPressed: boolean,
	grounded: boolean, normal: Vector3, look: Vector3,
}
export type Stats = { speed: number, jump: number, airJumps: number }

local M = {}
M.BASE_SPEED = 24
M.JUMP_HEIGHT = 8
M.SPEED_CAP = 3            -- 기본 속도의 배수
M.GROUND_ACCEL, M.GROUND_FRICTION = 10, 8
M.SLIDE_FRICTION = 0.4
M.AIR_ACCEL, M.AIR_WISH = 90, 6
M.HOP_GRACE, M.HOP_BONUS = 0.1, 1.04
M.BUFFER, M.COYOTE = 0.12, 0.1
M.DASH_SPEED, M.DASH_TIME, M.DASH_COOLDOWN = 70, 0.16, 1.2

function M.newState(): State
	return { groundTime = 0, coyote = 0, buffer = 0, lock = 0, airJumps = 0,
		dashLeft = 0, dashReady = 0, dashDir = Vector3.zero }
end

-- 원하는 방향의 속도 성분이 target에 못 미칠 때만 더한다. 이 규칙이 에어스트레이프를 만든다.
local function accelerate(v: Vector3, dir: Vector3, target: number, amount: number): Vector3
	local missing = target - v:Dot(dir)
	if missing <= 0 then return v end
	return v + dir * math.min(missing, amount)
end

-- 반환: 새 수평 속도, 수직 속도(점프한 스텝에만 값이 있음)
function M.step(s: State, i: Input, stats: Stats, h: Vector3, g: number, dt: number): (Vector3, number?)
	local base = M.BASE_SPEED * stats.speed
	s.lock = math.max(0, s.lock - dt)
	s.dashReady = math.max(0, s.dashReady - dt)
	s.buffer = if i.jumpPressed or i.jumpHeld then M.BUFFER else math.max(0, s.buffer - dt)

	local grounded = i.grounded and s.lock == 0
	if grounded then
		s.groundTime += dt
		s.coyote = M.COYOTE
		s.airJumps = stats.airJumps
	else
		s.groundTime = 0
		s.coyote = math.max(0, s.coyote - dt)
	end

	local wishMag = math.min(i.wish.Magnitude, 1)
	local dir = if wishMag > 0.05 then i.wish.Unit else Vector3.zero

	-- 대시
	if i.dashPressed and s.dashReady == 0 then
		s.dashDir = if wishMag > 0.05 then dir else i.look
		s.dashLeft, s.dashReady = M.DASH_TIME, M.DASH_COOLDOWN
	end
	if s.dashLeft > 0 then
		s.dashLeft -= dt
		h = s.dashDir * math.max(M.DASH_SPEED, h.Magnitude)
		if s.dashLeft <= 0 then h = s.dashDir * math.min(h.Magnitude, base * 1.5) end
	elseif grounded then
		-- 착지 직후 유예 시간에는 마찰이 없어 연속 점프가 속도를 보존한다
		if s.groundTime > M.HOP_GRACE then
			local friction = if i.slideHeld then M.SLIDE_FRICTION else M.GROUND_FRICTION
			h *= math.max(0, 1 - friction * dt)
		end
		if i.slideHeld then
			h += Vector3.new(i.normal.X, 0, i.normal.Z) * (g * i.normal.Y * dt) -- 내리막 가속
		elseif wishMag > 0 then
			h = accelerate(h, dir, base * wishMag, M.GROUND_ACCEL * base * dt)
		end
	elseif wishMag > 0 then
		h = accelerate(h, dir, M.AIR_WISH * stats.speed, M.AIR_ACCEL * dt)
	end

	-- 점프
	local vy: number? = nil
	local jumpV = math.sqrt(2 * g * M.JUMP_HEIGHT * stats.jump)
	if s.buffer > 0 and s.lock == 0 and s.coyote > 0 then
		if grounded and s.groundTime <= M.HOP_GRACE and h.Magnitude > base * 0.9 then
			h *= M.HOP_BONUS
		end
		vy, s.buffer, s.coyote, s.lock = jumpV, 0, 0, 0.12
	elseif i.jumpPressed and not grounded and s.airJumps > 0 then
		s.airJumps -= 1
		vy, s.buffer = jumpV * 0.9, 0
	end

	local cap = math.max(base * M.SPEED_CAP, if s.dashLeft > 0 then M.DASH_SPEED else 0)
	if h.Magnitude > cap then h = h.Unit * cap end
	return h, vy
end
return M
```
튜닝 메모: `jumpHeld`로 버퍼를 채우므로 점프를 누르고 있으면 자동으로 연속 점프한다. 터치와 게임패드 접근성을 위한 의도다. 숫자는 전부 시작값이다.

### 드라이버 (클라이언트)
```lua
--!strict
-- StarterPlayer/StarterCharacterScripts/MoveDriver.client.lua  (LocalScript)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local MoveMath = require(RS:WaitForChild("Shared"):WaitForChild("MoveMath"))
local Actions = require(RS.Shared:WaitForChild("InputActions")) -- §3

local player = Players.LocalPlayer
local character = script.Parent :: Model
local humanoid = character:WaitForChild("Humanoid") :: Humanoid
local root = character:WaitForChild("HumanoidRootPart") :: BasePart
local FLAT = Vector3.new(1, 0, 1)

humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false) -- 점프는 우리가 처리
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.FilterDescendantsInstances = { character }

local state = MoveMath.newState()
local wish, jumpQueued, dashQueued = Vector3.zero, false, false
local conns = {
	Actions.get("Hop").Pressed:Connect(function() jumpQueued = true end),
	Actions.get("Dash").Pressed:Connect(function() dashQueued = true end),
}

-- 기본 조작 스크립트가 이번 프레임에 넣은 값을 읽는다(키보드, 스틱, 가상 스틱 공통).
RunService:BindToRenderStep("ReadWish", Enum.RenderPriority.Character.Value + 1, function()
	wish = humanoid.MoveDirection * FLAT
end)

table.insert(conns, RunService.PreSimulation:Connect(function(dt)
	if humanoid.Health <= 0 or player:GetAttribute("MoveLocked") then
		jumpQueued, dashQueued = false, false
		return
	end
	local reach = humanoid.HipHeight + root.Size.Y / 2 + 0.6
	local hit = workspace:Raycast(root.Position, Vector3.yAxis * -reach, rayParams)
	local v = root.AssemblyLinearVelocity
	local h, vy = v * FLAT, nil :: number?
	local stats = {
		speed = player:GetAttribute("SpeedMul") or 1,
		jump = player:GetAttribute("JumpMul") or 1,
		airJumps = player:GetAttribute("AirJumps") or 0,
	}
	local look = root.CFrame.LookVector * FLAT
	local steps = math.clamp(math.ceil(dt * 60), 1, 4) -- 저프레임에서도 같은 느낌
	for n = 1, steps do
		local newVy
		h, newVy = MoveMath.step(state, {
			wish = wish,
			jumpPressed = jumpQueued and n == 1,
			jumpHeld = Actions.get("Hop"):GetState(),
			slideHeld = Actions.get("Slide"):GetState(),
			dashPressed = dashQueued and n == 1,
			grounded = hit ~= nil,
			normal = if hit then hit.Normal else Vector3.yAxis,
			look = if look.Magnitude > 0.01 then look.Unit else Vector3.zAxis,
		}, stats, h, workspace.Gravity, dt / steps)
		vy = newVy or vy
	end
	jumpQueued, dashQueued = false, false

	humanoid.WalkSpeed = h.Magnitude
	humanoid:Move(if h.Magnitude > 0.1 then h.Unit else Vector3.zero)
	root.AssemblyLinearVelocity = Vector3.new(h.X, vy or v.Y, h.Z)
	if vy then humanoid:ChangeState(Enum.HumanoidStateType.Freefall) end
end))

script.Destroying:Connect(function()
	RunService:UnbindFromRenderStep("ReadWish")
	for _, c in conns do c:Disconnect() end
end)
```
- 배율은 **서버만** `player:SetAttribute("SpeedMul", 1.2)`로 쓴다. 서버 값이 클라이언트로 복제되고, 다음 스텝부터 적용된다.
- `ChangeState`와 `WalkSpeed` 조작은 CCL을 쓰는 게임에서는 피해야 할 옛 방식이다. CCL을 켜지 않으므로 여기서는 유효하지만, 둘을 섞으면 안 된다.
- 서버발 넉백은 서버가 직접 속도를 쓰지 말고 Remote로 알려 소유 클라이언트가 적용한다.

**반드시 실기로 확인할 것 [미검증]**
1. `MoveDirection`이 해당 렌더 스텝에서 우리 `Move()` 값이 아니라 원본 입력인지. 아니면 자체 `Move` 액션(§3)과 자체 가상 스틱으로 교체
2. `Freefall` 전환과 착지 애니메이션이 자연스러운지
3. 가파른 내리막에서 뜨지 않는지. 뜨면 슬라이드 중 아래 방향 속도 추가

### 나중에 SA로 옮길 때
`MoveMath.step`은 그대로 쓴다. 바꿀 것: `State` 필드를 HumanoidRootPart Attribute로 읽고 쓰기, `PreSimulation` → `BindToSimulation(fn, Enum.StepFrequency.Hz60)`, `Pressed` 이벤트 → 이전 스텝 값과 `GetState()` 비교, InputContext를 서버가 각 Player 아래에 생성, 배율을 Player가 아닌 HumanoidRootPart Attribute로 이동.

---

## 3. Input Action System

### 구조 [문서]
```
InputContext   Enabled, Priority, Sink
└─ InputAction    Type, Enabled, PreferredBinding / GetState() / Pressed, Released, StateChanged(value)
   └─ InputBinding   KeyCode | Up/Down/Left/Right | UIButton, Scale, PressedThreshold, Type / Fire(state)
```
- 위치: SA가 꺼져 있으면 `ReplicatedStorage`, 켜면 Player의 자손.
- `Type`: `Bool`, `Direction1D`, `Direction2D`, `Direction3D`, `ViewportPosition`
- `Pressed`/`Released`는 `Bool`에서만. `StateChanged`는 값이 **바뀔 때만** 발생하므로 스틱은 매 프레임 `GetState()`로 읽는다.
- `Sink = true`이면 그 컨텍스트가 **바인딩한 키만** 낮은 우선순위에서 막는다. 같은 우선순위는 둘 다 받는다.
- `Enabled`를 끄면 누르고 있던 입력에 종료 신호가 한 번 온다. 슬라이드가 눌린 채 남지 않는다.
- `KeyCode`가 있는 바인딩은 `UIButton`을 무시한다. **장치마다 바인딩을 따로** 만든다.
- 마우스 버튼은 `Enum.KeyCode.MouseLeftButton` 등.
- `InputAction:Fire()`는 deprecated. `Type = Scriptable`인 바인딩의 `InputBinding:Fire(state)`를 쓴다.
- 내장 액션 `JumpAction`과 이름이 겹치지 않게 한다(그래서 우리는 `Hop`).

**설정**: `Workspace.PlayerScriptsUseInputActionSystem = Enabled`. 스크립트로 못 바꾸므로 **사람이 Properties에서** 설정한다. 문서상 기본값이 이미 켜짐이지만 명시한다.

### 키 배치

| 동작 | 키보드/마우스 | 게임패드 | 터치 |
|---|---|---|---|
| 이동 | 기본 WASD | 기본 왼쪽 스틱 | 기본 가상 스틱 |
| 점프 `Hop` | `Space` | `ButtonA` | 버튼 |
| 슬라이드 `Slide`(홀드) | `LeftControl` | `ButtonB` | 버튼 |
| 대시 `Dash` | `LeftShift` | `ButtonX` | 버튼 |
| 상호작용 `Interact` | `E` | `ButtonY` | 버튼 |
| 메뉴 `Menu` | `M` | `DPadUp` | 버튼 |

`LeftShift`는 기본 마우스 고정 토글과 겹치므로 `StarterPlayer.EnableMouseLockOption = false`. `Tab`(플레이어 목록), `Esc`, `/`는 피한다.

### 코드
```lua
--!strict
-- ReplicatedStorage/Shared/InputActions (ModuleScript, 클라이언트에서 require)
local K = Enum.KeyCode
local SPEC = {
	Move  = { priority = 2000, sink = false, actions = {
		Hop = { K.Space, K.ButtonA }, Slide = { K.LeftControl, K.ButtonB },
		Dash = { K.LeftShift, K.ButtonX } } },
	World = { priority = 2000, sink = false, actions = { -- 로비와 런 공통
		Interact = { K.E, K.ButtonY }, Menu = { K.M, K.DPadUp } } },
	Modal = { priority = 3000, sink = true, actions = {  -- 메뉴가 열린 동안
		CloseMenu = { K.M, K.ButtonB },
		Block = { K.Space, K.E, K.LeftShift, K.LeftControl, K.ButtonX, K.ButtonY } } },
}

local M = {}
local contexts: { [string]: InputContext } = {}
local actions: { [string]: InputAction } = {}

local folder = Instance.new("Folder")
folder.Name = "ClientInputs"
for contextName, spec in SPEC do
	local context = Instance.new("InputContext")
	context.Name, context.Priority, context.Sink = contextName, spec.priority, spec.sink
	context.Enabled = contextName ~= "Modal"
	for actionName, keys in spec.actions do
		local action = Instance.new("InputAction")
		action.Name, action.Type = actionName, Enum.InputActionType.Bool
		for _, key in keys do
			local binding = Instance.new("InputBinding")
			binding.Name, binding.KeyCode = key.Name, key
			binding.Parent = action
		end
		action.Parent = context
		actions[actionName] = action
	end
	context.Parent = folder
	contexts[contextName] = context
end
folder.Parent = script

function M.get(name: string): InputAction
	return actions[name]
end

-- 터치 버튼은 PlayerGui에 생긴 뒤 연결
function M.bindButton(name: string, button: GuiButton)
	local binding = Instance.new("InputBinding")
	binding.Name, binding.UIButton = "Touch", button
	binding.Parent = actions[name]
	button.Destroying:Once(function() binding:Destroy() end)
end

local menuOpen = false
local function refresh()
	contexts.Move.Enabled = not menuOpen
	contexts.World.Enabled = not menuOpen
	contexts.Modal.Enabled = menuOpen
end
function M.setMenuOpen(open: boolean) menuOpen = open; refresh() end
function M.isMenuOpen(): boolean return menuOpen end
return M
```
로비와 런이 `Move`, `World`를 함께 쓴다(로비가 이동 연습장이 됨). 런에서만 쓰는 액션이 생기면 `RunOnly` 컨텍스트를 추가하고 런 시작/종료 때 `Enabled`를 바꾼다.

이동 중지: 터치 스틱과 WASD까지 `Sink`로 막는 것은 [미검증]이다. 메뉴가 열리면 로컬에서 `player:SetAttribute("MoveLocked", true)`를 함께 설정한다. 협동에서는 세계가 멈추지 않으므로 메뉴 중 캐릭터는 무방비다. 레벨업 선택창에는 이동을 잠그지 않는 편이 낫다.

**자체 `Move` 액션이 필요할 때** (드라이버 검증 1번 실패 시)
```lua
local move = Instance.new("InputAction")
move.Name, move.Type = "RunMove", Enum.InputActionType.Direction2D
local wasd = Instance.new("InputBinding")
wasd.Up, wasd.Down, wasd.Left, wasd.Right = K.W, K.S, K.A, K.D
wasd.Parent = move
local stick = Instance.new("InputBinding")
stick.KeyCode = K.Thumbstick1
stick.Parent = move
-- 매 스텝 move:GetState() -> Vector2. 위쪽이 +Y. 카메라 기준으로 회전해 사용.
```

---

## 4. UserInputService.PreferredInput

`Enum.PreferredInput`: `KeyboardAndMouse`, `Gamepad`, `Touch`. `TouchEnabled`나 `LastInputType`으로 UI를 고르지 않는다(터치 노트북에서 틀리고 값이 자주 튐). [문서]

```lua
-- StarterPlayerScripts/InputUi.client.lua  (LocalScript)
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local Actions = require(RS.Shared.InputActions)
local gui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui"):WaitForChild("Hud")

for _, name in { "Hop", "Slide", "Dash", "Interact", "Menu" } do
	Actions.bindButton(name, gui.TouchButtons:WaitForChild(name))
end

local function hint(label: TextLabel, action: InputAction)
	local function update()
		local b = action.PreferredBinding
		label.Text = if not b then ""
			elseif b.DisplayName ~= "" then b.DisplayName
			elseif b.UIButton then ""
			else UIS:GetStringForKeyCode(b.KeyCode)
	end
	action:GetPropertyChangedSignal("PreferredBinding"):Connect(update)
	update()
end
hint(gui.Hints.Dash, Actions.get("Dash"))

local function layout()
	gui.TouchButtons.Visible = UIS.PreferredInput == Enum.PreferredInput.Touch
end
UIS:GetPropertyChangedSignal("PreferredInput"):Connect(layout)
layout()
```
- `Hud`는 `ResetOnSpawn = false`여야 터치 연결이 유지된다.
- 아이콘은 `UserInputService:GetImageForKeyCode()`.
- `InputActionLabel`은 자동 표시 UI지만 **Studio 베타**라 쓰지 않는다.

---

## 5. Player.Presence

`PlayerAdded`는 로딩이나 프리롤 광고가 끝나기 전에 발생한다. `Player.Presence`가 `Enum.PlayerPresence.Connected`가 된 뒤 시작한다. 한 번만 바뀌고 되돌아가지 않는다. [문서]

```lua
-- ServerScriptService/PlayerEntry.server.lua  (서버)
local Players = game:GetService("Players")
Players.CharacterAutoLoads = false -- 가능하면 Studio 속성에서도 꺼 둔다

local function whenConnected(player: Player, fn: () -> ())
	if player.Presence == Enum.PlayerPresence.Connected then fn() return end
	local c: RBXScriptConnection
	c = player:GetPropertyChangedSignal("Presence"):Connect(function()
		if player.Presence ~= Enum.PlayerPresence.Connected then return end
		c:Disconnect()
		fn()
	end)
end

local function onPlayer(player: Player)
	whenConnected(player, function()
		if player.Parent ~= Players then return end
		player:LoadCharacterAsync()
		player:SetAttribute("Ready", true) -- 매치메이킹은 이 값이 true인 사람만 받음
	end)
end
Players.PlayerAdded:Connect(onPlayer)
for _, p in Players:GetPlayers() do task.spawn(onPlayer, p) end
```
- `CharacterAutoLoads = false`이면 **리스폰도 직접** 해야 한다. 런 중 사망 → 관전/부활 흐름에 오히려 맞다.
- `Connected`는 에셋이나 스트리밍 완료를 뜻하지 않는다. 필요한 `PreloadAsync`는 따로 둔다.
- 응답 없는 기기는 몇 분 뒤 `Connected`가 된다. 파티 시작에는 별도 제한 시간을 둔다.
- 테스트: Player Emulator의 **Show Preroll Ad**.

---

## 6. 3인칭 카메라 + 마우스 고정

확인된 사실 [문서]
- 내장 마우스 고정은 플레이어가 Shift로 켜고 끄며 오른쪽 어깨로 치우친다. 관련 속성은 `StarterPlayer.EnableMouseLockOption`, 서버 전용 `Player.DevEnableMouseLock`. **스크립트로 강제로 켜는 공식 방법은 찾지 못했다.** `PlayerModule` 내부 접근은 권장되지 않는다.
- 어깨너머 시점은 `Camera.CameraType = Scriptable`로 직접 구현하고, `Camera.Focus`도 매 프레임 갱신한다.
- `UserInputService.MouseBehavior`: `Default`, `LockCenter`, `LockCurrentPosition`. `GetMouseDelta()`는 고정 상태에서만 값을 준다.

채택: **PC·게임패드는 자체 카메라, 터치는 기본 카메라.** 터치 드래그는 버튼·스틱과 충돌을 직접 해결해야 해서 기본 카메라가 싸다.

```lua
-- StarterPlayerScripts/RunCamera.client.lua  (LocalScript)
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local player = game:GetService("Players").LocalPlayer
local Actions = require(game:GetService("ReplicatedStorage").Shared.InputActions)

local look = Instance.new("InputAction") -- 게임패드 오른쪽 스틱
look.Name, look.Type = "RunLook", Enum.InputActionType.Direction2D
local stick = Instance.new("InputBinding")
stick.KeyCode, stick.ResponseCurve = Enum.KeyCode.Thumbstick2, 2
stick.Parent = look
local ctx = Instance.new("InputContext")
ctx.Name, ctx.Priority, ctx.Sink = "RunCamera", 2000, true
look.Parent = ctx
ctx.Parent = script

local SHOULDER, DIST = Vector3.new(1.75, 2.25, 0), 13
local yaw, pitch, owned = 0, -0.2, false
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude

RunService:BindToRenderStep("RunCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
	local camera = workspace.CurrentCamera
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local active = root ~= nil and UIS.PreferredInput ~= Enum.PreferredInput.Touch
	ctx.Enabled = active and not Actions.isMenuOpen()
	if not active or not root then
		if owned then
			owned = false
			camera.CameraType = Enum.CameraType.Custom
			UIS.MouseBehavior = Enum.MouseBehavior.Default
			UIS.MouseIconEnabled = true
		end
		return
	end
	owned = true
	camera.CameraType = Enum.CameraType.Scriptable
	local menu = Actions.isMenuOpen()
	UIS.MouseBehavior = if menu then Enum.MouseBehavior.Default else Enum.MouseBehavior.LockCenter
	UIS.MouseIconEnabled = menu
	if not menu then
		local d, s = UIS:GetMouseDelta(), look:GetState()
		yaw -= d.X * 0.003 + s.X * 3 * dt
		pitch = math.clamp(pitch - d.Y * 0.003 + s.Y * 2 * dt, -1.2, 1)
	end
	local pivot = CFrame.new(root.Position) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
	local from = pivot * SHOULDER
	local back = -pivot.LookVector * DIST
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local hit = workspace:Raycast(from, back, params)
	local dist = if hit then math.max(hit.Distance - 0.5, 1) else DIST
	camera.CFrame = CFrame.lookAlong(from + back.Unit * dist, pivot.LookVector)
	camera.Focus = root.CFrame
end)
```
- 마우스는 IAS `MouseDelta` 대신 `GetMouseDelta()`를 쓴다. 가이드는 `MouseDelta`를 "픽셀", KeyCode 문서는 "초당 픽셀"이라 적어 단위가 어긋난다. 카메라에 `UserInputService`를 쓰는 것은 SA 규칙에서도 허용된다.
- 적과 이펙트는 레이캐스트에서 제외해야 카메라가 튀지 않는다(적 폴더를 필터에 추가).
- 메뉴의 `GuiButton.Modal = true`도 마우스 고정을 푸는 공식 수단이다.
- 자동 발사 게임이라 캐릭터가 카메라를 볼 필요는 없다. `Humanoid.AutoRotate`는 기본값 유지.
- [미검증] `Scriptable` 상태에서 기본 조작의 카메라 기준 이동과 게임패드 스틱이 정상인지.

---

## 7. Avatar Joint Upgrade

2027-02-18부터 모든 R15 캐릭터가 `AnimationConstraint`/`BallSocketConstraint` 관절을 쓰고 해제할 수 없다. R6와 저장된 Motor6D 리그는 그대로다. [문서]

| 하지 말 것 | 대신 |
|---|---|
| `IsA("Motor6D")`로 관절 찾기 | `AnimationConstraint`를 먼저 찾기 |
| `C0`/`C1`/`Part0`/`Part1` 쓰기 | `Transform`에 곱하기. 앞의 넷은 읽기 전용 |
| `RigAttachment.CFrame` 이동 | `Transform` 또는 `IKControl` |
| 서버에서 관절 자세 설정 | Attribute로 복제하고 클라이언트가 적용 |
| Motor6D를 떼어 랙돌 만들기 | `StarterPlayer.CharacterBreakJointsOnDeath = false` |

```lua
-- 클라이언트. 슬라이드 때 상체를 젖히는 예
RunService.PreSimulation:Connect(function()
	if animator.EvaluationThrottled then return end
	waist.Transform = CFrame.Angles(leanRadians, 0, 0) * waist.Transform
end)
```
무기 모델은 관절이 아니라 `WeldConstraint`로 손이나 등에 붙인다. 부착점은 `character:FindFirstChild(name, true)`로 찾는다. 로봇 적은 우리 리그라 영향이 없다.

---

## 8. 그 밖에 지킬 것

다섯 영역(characters, input, players, camera, networking)의 항목은 위에서 다룬 여섯 가지와 직교 카메라가 전부다. 직교 카메라는 Studio 베타라 퍼블리시 불가이고 우리와 무관하다.

- `StarterPlayer.AutoJumpEnabled = false`: 터치 자동 점프가 우리 점프와 충돌할 수 있음 [미검증]
- 아바타 충돌은 Avatar Settings > Movement > Collision의 **Single Collider** 권장. 체형에 따른 이동 차이를 줄인다
- 클라이언트의 `SetStateEnabled`는 서버로 복제되지 않는다 [문서]
- 같은 플레이스 안의 로비↔아레나 이동은 서버가 위치를 옮긴다. 이때 `MoveAudit` 기록을 비운다

### Studio에서 사람이 설정할 것

| 위치 | 값 |
|---|---|
| Workspace.PlayerScriptsUseInputActionSystem | `Enabled` |
| Workspace.AuthorityMode | `Automatic` |
| StarterPlayer.EnableMouseLockOption | `false` |
| StarterPlayer.AutoJumpEnabled | `false` |
| StarterPlayer.CharacterBreakJointsOnDeath | `false` |
| Players.CharacterAutoLoads | `false` |
| Avatar Settings | R15, Single Collider, CCL 끔 |

### 첫 스파이크 (다른 시스템보다 먼저)
1. 빈 판, 경사로, 벽에서 `MoveMath` + `MoveDriver`
2. 키보드, 게임패드 에뮬레이터, 터치 에뮬레이터 각각 확인
3. 30 / 60 / 144 FPS에서 최고 속도와 점프 높이 비교
4. 2인 로컬 서버에서 상대 움직임이 매끄러운지 확인

---

## 결정 권고

| # | 결정 | 이유 |
|---|---|---|
| 1 | Server Authority는 v1에서 끔 | PvE라 이득이 작고, 급격한 이동과 서버발 넉백에서 보정이 눈에 띈다 |
| 2 | 전투·보상·점수는 전부 서버 판정 + 느슨한 이동 검사, 위반 런은 랭킹 제외 | 가장 싸게 랭킹을 지키고 오탐으로 정상 플레이를 망치지 않는다 |
| 3 | 이동 계산을 순수 함수 `MoveMath`로 분리 | 단위 테스트가 되고, SA나 CCL로 옮길 때 드라이버만 바꾼다 |
| 4 | CCL은 v1에서 쓰지 않음 | 핵심 기능인 커스텀 능력이 Studio 베타이고 라이브 동작이 확인되지 않았다 |
| 5 | Humanoid 유지 + 클라이언트 속도 제어 | 계단, 애니메이션, 사망 처리를 공짜로 얻는다 |
| 6 | 입력은 모두 IAS, `ContextActionService` 금지 | 현행 표준이고 SA 전환의 전제 조건이다 |
| 7 | 로비에서도 런과 같은 이동 사용 | 컨텍스트가 단순해지고 로비가 연습장이 된다 |
| 8 | UI 전환은 `PreferredInput`, 키 표시는 `PreferredBinding` | 혼합 입력 기기에서 틀리지 않는다 |
| 9 | 스폰과 매치 참가는 `Presence == Connected` 이후 | 광고나 로딩 중인 사람이 죽는 것을 막는다 |
| 10 | PC·패드는 자체 카메라, 터치는 기본 카메라 | 마우스 고정을 강제할 공식 수단이 없고 터치 카메라 재구현은 비싸다 |
| 11 | 관절은 `AnimationConstraint` 기준 | 2027-02-18 강제 전환까지 두 달도 안 남았다 |
| 12 | 이동 스파이크를 가장 먼저 진행 | Humanoid와의 힘 충돌이 최대 미검증 위험이다 |

## 출처
- https://create.roblox.com/docs/projects/server-authority , `/techniques`
- https://create.roblox.com/docs/characters/character-controller-library , `/quick-start`, `/custom-abilities`
- https://create.roblox.com/docs/input , `/input/input-action-system`
- https://create.roblox.com/docs/workspace/camera
- 엔진 레퍼런스: RunService, Workspace, Player, StarterPlayer, Humanoid, UserInputService, InputContext, InputAction, InputBinding, ControllerManager, GroundController, AirController, AnimationConstraint, AuthorityMode, StepFrequency
- https://devforum.roblox.com/t/full-release-ship-fair-and-competitive-games-with-server-authority/4727993
- https://devforum.roblox.com/t/full-release-the-future-of-character-movement-character-controller-library/4565267
