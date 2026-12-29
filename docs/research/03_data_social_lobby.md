# 03. 데이터 · 랭킹 · 소셜 · 로비 · 오디오 리서치

- 근거: Roblox Studio MCP `get_best_practices`(2026-12-15 갱신) + `create.roblox.com/docs`(2026-12-18 갱신)
- 표기
  - **[문서]** 공식 문서로 확인
  - **[실측]** 지금 열린 미게시 Studio 플레이스의 Edit 모드에서 읽기 전용으로 확인
  - **[설계]** 문서 API로 우리가 짠 방식. 공식 패턴 아님
  - **[미확인]** 문서에서 못 찾음. 게시 후 직접 테스트 필요
- 코드 상태: 3.4 Mock, 2.3 락 로직, 1.4 주간 인코딩은 축약 버전을 `execute_luau`로 돌려 동작 확인. 6장 오디오는 속성 이름만 부모 없는 인스턴스로 확인. 나머지는 실행 안 해 봄. 플레이 모드 테스트는 전부 안 했음

---

## 0. 현재 플레이스 상태 [실측]

| 항목 | 값 |
|---|---|
| `game.GameId` / `game.PlaceId` / `game.JobId` | `0` / `0` / `""` |
| `DataStoreService:GetDataStore()` | **즉시 에러** `You must publish this place to the web to access DataStore.` |
| `DataStoreService:GetOrderedDataStore()` | 위와 같은 에러 |
| `GetRequestBudgetForRequestType()` | 정상 반환(858). **가용성 판별에 쓰면 안 됨** |
| `MemoryStoreService:GetSortedMap()` | **즉시 에러** `You must publish this place to use MemoryStoreService.` |
| `UserService:GetUserInfosByUserIdsAsync({1,156})` | 정상. 미게시에서도 됨 |
| 같은 함수에 `{-1}` | 성공하지만 결과 0개 |
| `Players:GetNameFromUserIdAsync(-1)` | 에러 `Unknown user` |
| `Players.MaxPlayers` | 30 |
| `StreamingEnabled` / Min / Target | `true` / 64 / 1024 |
| `StreamOutBehavior` | `Opportunistic` |
| `StreamingIntegrityMode` | `PauseOutsideLoadedArea` |
| `SoundService.DefaultListenerLocation` | `Camera` |

> **핵심:** 에러는 `GetAsync`가 아니라 **`GetDataStore()`에서 이미 터진다.** 모듈 최상단에 `local store = DataStoreService:GetDataStore("X")`를 `pcall` 없이 쓰면 그 모듈 `require`가 통째로 실패한다. 공식 샘플 대부분이 이 형태라 그대로 복붙 금지.

---

## 1. 랭킹 보드

### 1.1 지금 가이드가 말하는 것 [문서]

이제 **내장 기능이 있다.** 기본 PlayerList에 탭 3개가 있다.

| 탭 | 데이터 출처 |
|---|---|
| Here | 플레이어 밑의 `leaderstats` 폴더(세션) |
| Friends | Creator Hub에 등록한 `OrderedDataStore` |
| Global | 위와 같은 `OrderedDataStore` |

- 여러 개 등록 가능하지만 **동시에 활성은 1개**
- 조건: ODS 1개, 플레이어당 숫자 1개, 키는 UserId 또는 UserId가 든 고정 형식, 쓰기는 서버
- 플랫폼은 읽기만 한다. 쓰기·검증·부정 기록 정리는 우리 몫
- 베스트 프랙티스: 점수가 없는 사람도 입장 때 **기본값을 써 둔다**
- **게시된 게임**에서만 됨. 등록과 활성화는 소유자가 Creator Hub에서 직접

**우리에게 부족한 점:** 보드가 여러 개(생존 시간·킬·점수 × 솔로·코옵 × 전체·주간)라 1개짜리 내장 탭으로는 안 된다. 내장 탭은 대표 지표 1개에 쓰고, 로비의 3D 보드는 커스텀으로 만든다. 내장 탭에는 저장한 정수가 뜨므로 **합성·인코딩한 값을 등록하면 안 된다.**

### 1.2 API

```
DataStoreService:GetOrderedDataStore(name: string, scope?: string): OrderedDataStore
OrderedDataStore:GetSortedAsync(ascending: boolean, pagesize: int, minValue: Variant, maxValue: Variant): DataStorePages
GlobalDataStore:UpdateAsync(key: string, transformFunction: Function): Tuple
GlobalDataStore:BatchGetAsync(keys: Array, options?): Dictionary     -- ODS 전용, 최대 100키
Player:GetFriendsWhoPlayedAsync(): Array                              -- UserId 배열
```

- ODS 값은 **정수만**. 버전·메타데이터 없음. `SetAsync`/`IncrementAsync`의 `userIds` 인자도 미지원
- `pagesize` 최대 100. `minValue`/`maxValue`도 정수
- `BatchGetAsync` 결과는 `{ [key] = { value = n } }`. 없는 키는 빠져서 온다
- 동점 처리 순서와 저장 가능한 최대 정수는 **[미확인]**

### 1.3 한도 [문서]

서버당 기본값(분당). `n` = 그 서버 인원.

| ODS 요청 | enum | 서버 한도 | 게임 전체 한도 |
|---|---|---|---|
| Get / BatchGet / Update의 읽기 | `OrderedRead` | 60 + 40n | 300 + 40×CCU |
| Set / Increment / Update의 쓰기 | `OrderedWrite` | 30 + 5n | 300 + 20×CCU |
| `GetSortedAsync`, `AdvanceToNextPageAsync` | `OrderedList` | **5 + 2n** | 300 + 2×CCU |
| Remove | `OrderedRemove` | 30 + 5n | 300 + 40×CCU |

- `BatchGetAsync`는 **키 개수만큼** 읽기 차감
- `UpdateAsync`는 읽기와 쓰기 둘 다 차감
- 혼자 있는 서버의 `OrderedList`는 분당 **7회**. 보드 12개를 한꺼번에 새로고침하면 바로 초과
- 큐는 종류별 30개. 넘치면 301~306 에러로 버려진다

**새로고침:** 보드를 하나씩 돌아가며 **15초에 1개**(분당 4회). 12개 한 바퀴 3분. 서버마다 시작 시점을 랜덤으로 어긋나게 한다. 내 기록은 런이 끝난 직후 로컬 캐시에 바로 반영해 체감 지연을 없앤다. 공식 튜토리얼의 3초 폴링은 따라 하지 말 것.

### 1.4 전체 / 주간 보드

**비교**

| 방식 | 장점 | 단점 |
|---|---|---|
| 주마다 새 ODS 이름(`..._W2973`) | 단순. 지난주 보드 보존 | RTBF 템플릿은 `data_store_name`을 지정하는 방식이라 매주 이름이 바뀌면 자동 삭제가 안 걸린다. 스토어도 계속 쌓임 |
| `MemoryStoreSortedMap` + 만료 | 자동 소멸. 실시간성 | 최대 45일. 메모리 한도 `64KB + 1.2KB×유저 수`. 읽은 항목 수만큼 요청 단위 차감 |
| **고정 ODS + `주차 × 1e9 + 점수`** | 스토어 1개, 플레이어당 키 1개, RTBF 템플릿 1개, 청소 불필요 | 이번 주에 플레이한 사람의 지난주 기록은 덮어써진다 |

**추천: 세 번째** [설계]. `minValue`/`maxValue`로 이번 주 구간만 뽑는다. Mock으로 정렬·주 전환 확인했다. 실제 ODS가 1e12대 정수를 받는지는 **[미확인]**. `2^53`보다 훨씬 작아 Luau 쪽 정밀도 문제는 없다. 게시 후 1번 테스트 항목이다.

```lua
-- ServerScriptService/Data/Boards (ModuleScript)
local WEEK_BASE = 1_000_000_000            -- 주간 점수 상한 999,999,999
local MONDAY_EPOCH = 345_600               -- 1970-01-05(월) 00:00 UTC
local WEEK_SECONDS = 604_800
-- UTC 월요일 00:00 = 한국 월요일 09:00 초기화

local function weekIndex(now: number): number
	return math.floor((now - MONDAY_EPOCH) / WEEK_SECONDS)
end

local function encodeWeekly(score: number, now: number): number
	return weekIndex(now) * WEEK_BASE + math.clamp(math.floor(score), 0, WEEK_BASE - 1)
end

-- 최고 기록일 때만 갱신. 재시도해도 결과가 같다
local function submitMax(store, userId: number, value: number): boolean
	local ok, err = pcall(function()
		store:UpdateAsync(`User_{userId}`, function(old)
			if old and old >= value then
				return nil                   -- nil이면 쓰기 취소
			end
			return value
		end)
	end)
	if not ok then warn("[Boards] submit failed", err) end
	return ok
end

local function fetchTop(store, count: number, weekly: boolean)
	local ok, pages = pcall(function()
		if weekly then
			local lo = weekIndex(os.time()) * WEEK_BASE
			return store:GetSortedAsync(false, count, lo, lo + WEEK_BASE - 1)
		end
		return store:GetSortedAsync(false, count)
	end)
	if not ok then return nil end            -- nil이면 이전 캐시 유지
	local rows = {}
	for rank, entry in pages:GetCurrentPage() do
		local userId = tonumber(string.match(entry.key, "^User_(%-?%d+)$"))
		if userId then
			table.insert(rows, {
				rank = rank, userId = userId,
				value = if weekly then entry.value % WEEK_BASE else entry.value,
			})
		end
	end
	return rows
end
```

**스토어 이름**(최대 50자, 키도 50자)

```
Board_AllTime_<Solo|Coop>_<Time|Kills|Score>     6개
Board_Weekly_<Solo|Coop>_<Time|Kills|Score>      6개
```

- 생존 시간은 정수로 저장. 초 단위면 충분하고, 동점이 싫으면 1/10초(`math.floor(sec*10)`)
- **코옵 보드는 팀이 아니라 개인 키**로 저장한다. 한 키에 여러 명을 넣으면 RTBF 자동 삭제가 안 된다
- 쓰기량: 런 종료 시 한 사람당 최대 6회. 프로필에 전체·주간 최고 기록을 캐시해 두고 **신기록일 때만** `UpdateAsync`

### 1.5 합성 점수

- 내장 탭에 등록할 전체 보드: 화면에 보일 값 그대로 저장
- 동점 정렬이 필요하면 별도 비공개 보드에 `주지표 × M + 보조지표`. 보조지표는 `[0, M-1]`로 clamp, 전체 값은 `2^53` 미만
- 1차 버전은 합성 안 하고 단일 지표로 간다. `Score` 공식에 시간·킬·보스를 이미 섞으면 된다

### 1.6 내 순위

순위를 바로 주는 API는 못 찾았다. ODS는 정렬된 페이지만 준다.

1. 캐시한 상위 100명 안에 있으면 그 순위
2. 없으면 프로필의 내 최고 기록과 **"100위 밖"**
3. 전체 페이지를 넘기며 세는 건 금지. 페이지마다 `OrderedList`를 쓴다

### 1.7 친구 보드 [문서 API 조합]

```lua
local function fetchFriends(store, player: Player)
	local ok, ids = pcall(function()
		return player:GetFriendsWhoPlayedAsync()      -- 이 게임을 해 본 친구만
	end)
	if not ok then return nil end
	table.insert(ids, 1, player.UserId)
	local rows = {}
	for start = 1, #ids, 100 do                         -- BatchGetAsync 최대 100키
		local keys = {}
		for i = start, math.min(start + 99, #ids) do
			table.insert(keys, `User_{ids[i]}`)
		end
		local got, result = pcall(function()
			return store:BatchGetAsync(keys)
		end)
		if got then
			for key, entry in result do
				table.insert(rows, { userId = tonumber(string.sub(key, 6)), value = entry.value })
			end
		end
	end
	table.sort(rows, function(a, b) return a.value > b.value end)
	return rows
end
```

- 플레이어가 친구 탭을 **열 때만** 호출. 서버에서 플레이어·보드별 최소 120초 캐시
- 주간 친구 보드는 `BatchGetAsync` 결과를 `math.floor(v / WEEK_BASE) == 이번 주차`로 걸러야 한다

### 1.8 내장 탭용 `leaderstats`

```lua
local function setupLeaderstats(player: Player, best: number)
	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"              -- 전부 소문자 필수
	local score = Instance.new("IntValue")
	score.Name = "Score"
	score.Value = best
	score.Parent = folder
	folder.Parent = player
end
```

소유자가 할 일: 게시 → 점수가 실제로 쌓였는지 확인 → Creator Hub의 Leaderboard 페이지에서 `Board_AllTime_Solo_Score` 등록 → 활성화.

---

## 2. 플레이어 프로필

### 2.1 키와 RTBF [문서]

- RTBF = 유저가 자기 데이터 삭제를 요청하면 Roblox가 자동으로 지워 주는 기능. **베타** 표시가 붙어 있다
- 필요한 것
  1. 스토어 이름·스코프·키 중 하나에 **UserId가 고정 패턴**으로 들어감. 우리는 `User_{UserId}`
  2. 소유자가 **Creator Hub > Configurations > Data stores manager > RTBF Deletion**에서 템플릿 생성. **안 만들면 아무것도 안 지워진다**
  3. 토큰은 `{UserId}` 대소문자 구분. 기본 스코프면 `global`
- 템플릿은 최대 100개. 우리는 13개(프로필 1 + 전체 보드 6 + 주간 보드 6)

| Type | Data Store | Key Pattern | Scope |
|---|---|---|---|
| Standard Key | `PlayerData` | `User_{UserId}` | `global` |
| Ordered Key | 보드 12개 각각 | `User_{UserId}` | `global` |

- 스코프는 레거시. 새 게임은 키 접두사로 정리하라고 문서가 권한다
- 한 키에 여러 플레이어 데이터 금지
- `UpdateAsync` 콜백은 두 번째 값으로 `{userId}`, 세 번째로 메타데이터를 **매번** 돌려줘야 한다. 안 그러면 지워진다
- **Scoped user ID**: 앞으로 신규 유저의 `Player.UserId`가 게임별 ID가 될 수 있다. 아직 널리 적용 전. 같은 게임 안에서는 정수로 안정적이라 `User_{UserId}` 키는 그대로 안전하다. 다른 게임이나 외부 앱과 ID를 공유하지만 않으면 된다

### 2.2 저장 규칙 [문서]

| 주제 | 규칙 |
|---|---|
| 키 개수 | 플레이어당 1개 키에 전부. 한도 4MB(4,194,304자) |
| `UpdateAsync` vs `SetAsync` | 기존 값에 의존하거나 여러 서버가 쓸 수 있으면 `UpdateAsync`. 콜백은 **yield 금지**, 여러 번 다시 불릴 수 있음 |
| 자동 저장 | 공식 샘플 180초. 플레이어별로 첫 저장을 랜덤하게 늦춘다. 잠금 만료보다 짧아야 함 |
| 잠금 | 키 메타데이터에 `LockId`(GUID). 읽기 자체를 `UpdateAsync`로 하면서 동시에 잠근다 |
| 재시도 | 지수 백오프 + 랜덤 지터 + 상한. **키별로 순서대로**. 늦게 끝난 옛 재시도가 새 값을 덮는 사고 방지 |
| 로드 실패 | 기본값으로 플레이시키되 **그 세션은 저장 금지**하고 화면에 알린다 |
| 쓰기 실패 응답 | 실제로는 저장됐을 수도 있다. 확인할 땐 `DataStoreGetOptions.UseCache = false`로 읽기 |
| `GetAsync` 캐시 | 4초 |
| 종료 | `BindToClose` 전체 30초. 플레이어별 저장을 **병렬**로 |
| 버전 백업 | 표준 스토어는 UTC 시간당 첫 쓰기 기준으로 백업, 덮인 뒤 30일 보관. 복구에 사용 |
| 저장 용량 | 게임당 500MB + 누적 유저당 1MB |

서버당 표준 스토어 한도는 읽기·쓰기 각각 `60 + 40n`/분. 프로필만으로는 닿을 일 없다.

**`DataStoreService`보다 새 대안?** 플레이어 프로필용 완성품 서비스는 가이드에 없다. 지금도 `DataStoreService`가 정답이다. 문서는 서드파티 모듈도 괜찮다고 하지만 DataStore2는 새 게임에 쓰지 말라고 명시한다. Roblox 샘플 코드도 "그대로 쓰지 말고 테스트하라"는 경고가 있다.

### 2.3 코드: 잠금 포함 프로필

```lua
-- ServerScriptService/Data/Profiles (ModuleScript), 서버 전용
local HttpService = game:GetService("HttpService")
local Backend = require(script.Parent.Backend)           -- 3장

local SCHEMA = 1
local AUTOSAVE = 180
local LOCK_EXPIRY = 600                                  -- AUTOSAVE보다 충분히 길게
local LOCK_ID = HttpService:GenerateGUID(false)          -- Studio에선 JobId가 비어 있어 GUID 사용

local DEFAULT = {
	schema = SCHEMA, xp = 0, level = 1, coins = 0,
	upgrades = {}, characters = { starter = true }, best = {},
}

local function deepCopy(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in v do t[k] = deepCopy(x) end
	return t
end

-- yield 금지. 모르는 상위 버전이면 nil
local function migrate(data)
	if data == nil then return deepCopy(DEFAULT) end
	if data.schema > SCHEMA then return nil end
	-- if data.schema == 1 then ... data.schema = 2 end
	for k, v in DEFAULT do
		if data[k] == nil then data[k] = deepCopy(v) end
	end
	return data
end

local function openOnce(store, userId: number)
	local status = "error"
	local ok, value = pcall(function()
		return store:UpdateAsync(`User_{userId}`, function(old, info)
			local meta = if info then info:GetMetadata() else {}
			local age = os.time() - (tonumber(meta.LockAt) or 0)
			if meta.LockId and meta.LockId ~= LOCK_ID and age < LOCK_EXPIRY then
				status = "locked"
				return nil
			end
			local data = migrate(old)
			if not data then
				status = "newer_schema"
				return nil
			end
			meta.LockId = LOCK_ID
			meta.LockAt = tostring(os.time())
			status = "ok"
			return data, { userId }, meta
		end)
	end)
	if not ok then
		warn("[Profiles] open", value)
		return nil, "error"
	end
	return value, status
end

local function saveOnce(store, userId: number, snapshot, release: boolean): string
	local status = "error"
	local ok, err = pcall(function()
		store:UpdateAsync(`User_{userId}`, function(_, info)
			local meta = if info then info:GetMetadata() else {}
			if meta.LockId ~= LOCK_ID then
				status = "lock_lost"
				return nil
			end
			if release then
				meta.LockId, meta.LockAt = nil, nil
			else
				meta.LockAt = tostring(os.time())
			end
			status = "ok"
			return snapshot, { userId }, meta
		end)
	end)
	if not ok then
		warn("[Profiles] save", err)
		return "error"
	end
	return status
end

local function retry(fn, attempts: number)
	local value, status
	for i = 1, attempts do
		value, status = fn()
		if status ~= "error" and status ~= "locked" then break end
		if i < attempts then
			task.wait(math.min(16, 2 ^ i) * (0.5 + math.random() * 0.5))
		end
	end
	return value, status
end

type Session = { data: any, canSave: boolean, closing: boolean, busy: boolean, status: string }
local sessions: { [number]: Session } = {}
local M = {}

function M.open(player: Player): Session?
	local userId = player.UserId
	-- 같은 서버 재접속: 이전 세션의 최종 저장이 끝날 때까지 대기
	while sessions[userId] do task.wait(0.1) end
	local s: Session = { data = nil, canSave = false, closing = false, busy = true, status = "loading" }
	sessions[userId] = s
	local data, status = retry(function()
		return openOnce(Backend.standard("PlayerData"), userId)
	end, 5)
	s.data = data or deepCopy(DEFAULT)
	s.canSave = data ~= nil and status == "ok"
	s.status = if s.canSave then "ok" else status     -- ok가 아니면 "이번 판은 저장 안 됨" 배너
	s.busy = false
	if not player.Parent then
		M.close(userId)
		return nil
	end
	task.spawn(function()
		task.wait(math.random() * AUTOSAVE)
		while sessions[userId] == s and not s.closing do
			M.save(userId, false)
			task.wait(AUTOSAVE)
		end
	end)
	return s
end

function M.get(userId: number): Session?
	return sessions[userId]
end

function M.save(userId: number, release: boolean): string
	local s = sessions[userId]
	if not s or not s.canSave then return "skipped" end
	while s.busy do task.wait() end                    -- 키별 순서 보장
	if not s.canSave then return "skipped" end         -- 기다리는 동안 잠금을 잃었을 수 있음
	s.busy = true
	local snapshot = deepCopy(s.data)                  -- 저장 중 변경과 분리
	local _, status = retry(function()
		return nil, saveOnce(Backend.standard("PlayerData"), userId, snapshot, release)
	end, if release then 4 else 2)
	if status == "lock_lost" then s.canSave = false end
	s.busy = false
	return status
end

function M.close(userId: number)
	local s = sessions[userId]
	if not s or s.closing then return end
	s.closing = true
	while s.busy do task.wait() end
	M.save(userId, true)
	sessions[userId] = nil
end

function M.closeAll()
	local pending = 0
	for userId in table.clone(sessions) do
		pending += 1
		task.spawn(function()
			M.close(userId)
			pending -= 1
		end)
	end
	local deadline = os.clock() + 25
	while os.clock() < deadline and (pending > 0 or next(sessions) ~= nil) do task.wait(0.1) end
end

return M
```

```lua
-- ServerScriptService/Data/DataBootstrap (Script)
local Players = game:GetService("Players")
local Profiles = require(script.Parent.Profiles)

Players.PlayerAdded:Connect(function(p) Profiles.open(p) end)
Players.PlayerRemoving:Connect(function(p) Profiles.close(p.UserId) end)
for _, p in Players:GetPlayers() do task.spawn(Profiles.open, p) end
game:BindToClose(Profiles.closeAll)
```

**저장 시점:** 입장 / 180초마다 / **런 종료 직후** / 상점 구매 직후 / 퇴장 / 서버 종료. 킬·경험치는 메모리에서만 갱신한다.

**주의**
- 메타데이터는 키 50자, 값 250자, 전체 300자. GUID 하나와 시각이면 여유 있음
- 서버가 죽으면 잠금이 최대 10분 남는다. 그동안 재접속한 사람은 "저장 안 됨" 상태가 된다. 문서 권장은 추방보다 안내 후 플레이 허용
- 배열이 아닌 숫자 키 테이블은 JSON 저장 때 문자열 키가 될 수 있다. 업그레이드·캐릭터 ID는 처음부터 문자열로
- `inf`, `nan`, `Vector3`, `Instance` 저장 금지

---

## 3. 미게시 / API 꺼짐 상태 테스트

### 3.1 상태별 동작

| 상태 | `DataStoreService`·`OrderedDataStore` | `MemoryStoreService` |
|---|---|---|
| 미게시(`GameId == 0`) | `GetDataStore`/`GetOrderedDataStore`부터 에러 **[실측]** | `GetSortedMap`부터 에러 **[실측]**. 문서 코드명 `UnpublishedPlace` |
| 게시 + Studio API 접근 꺼짐 | 요청 시 `403 StudioAccessToApisNotAllowed` **[문서]** | **[미확인]** |
| 게시 + Studio API 접근 켜짐 | 동작. **실서비스와 같은 데이터** **[문서]** | 동작. Studio와 실서비스가 분리됨 **[문서]** |
| 실제 서버 | 동작 | 동작 |

### 3.2 폴백 규칙

1. **Studio에서만** 메모리로 폴백한다
2. 실제 서버에서 DataStore가 실패하면 메모리로 바꾸지 않는다. 그 세션을 `canSave = false`로 두고 알린다. 안 그러면 저장된 척하고 날아간다
3. 게임 코드는 `Backend.standard()`/`Backend.ordered()`만 쓴다. `DataStoreService` 직접 호출 금지
4. Mock도 같은 메서드 이름을 갖는다. 잠금·마이그레이션·보드 코드가 **똑같은 경로**로 테스트된다
5. Studio와 실서비스의 스토어 이름을 분리한다(`Dev_` 접두사). 켜진 뒤 실데이터를 덮는 사고 방지

### 3.3 `Backend`

```lua
-- ServerScriptService/Data/Backend (ModuleScript)
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local Mock = require(script.Parent.MockStore)

local isStudio = RunService:IsStudio()
local prefix = if isStudio then "Dev_" else ""

local function detect(): string
	if not isStudio then return "live" end
	if game.GameId == 0 then return "memory" end        -- 미게시
	local ok, err = pcall(function()                    -- 읽기 1회로 API 설정 확인
		return DataStoreService:GetDataStore(prefix .. "PlayerData"):GetAsync("__probe")
	end)
	if ok then return "live" end
	warn("[Backend] Studio 메모리 저장으로 전환:", err)
	return "memory"
end

local mode: string? = nil
local detecting = false
local function getMode(): string
	while detecting do task.wait() end                  -- detect()가 yield하므로 중복 호출 방지
	if not mode then
		detecting = true
		mode = detect()
		detecting = false
		workspace:SetAttribute("SaveMode", mode)         -- UI: "테스트 저장(종료하면 사라짐)"
	end
	return mode :: string
end

return {
	getMode = getMode,
	standard = function(name: string)
		if getMode() == "memory" then return Mock.get(name, false) end
		return DataStoreService:GetDataStore(prefix .. name)
	end,
	ordered = function(name: string)
		if getMode() == "memory" then return Mock.get(name, true) end
		return DataStoreService:GetOrderedDataStore(prefix .. name)
	end,
}
```

### 3.4 `MockStore`

```lua
-- ServerScriptService/Data/MockStore (ModuleScript)
local HttpService = game:GetService("HttpService")
local Mock = {}
Mock.__index = Mock
local stores = {}
Mock.failRate = 0                                        -- 0.3으로 올리면 장애 테스트

-- JSON 왕복. 저장 불가능한 값과 숫자 키 문제를 Studio에서 미리 잡는다
local function copy(v)
	if v == nil then return nil end
	return HttpService:JSONDecode(HttpService:JSONEncode({ v = v })).v
end

local function maybeFail()
	task.wait(0.05)                                      -- 실제처럼 yield
	if math.random() < Mock.failRate then error("Mock failure") end
end

function Mock.get(name: string, ordered: boolean)
	local id = (if ordered then "O/" else "S/") .. name
	stores[id] = stores[id] or setmetatable({ data = {}, ordered = ordered }, Mock)
	return stores[id]
end

function Mock:GetAsync(key: string)
	maybeFail()
	local e = self.data[key]
	return if e then copy(e.value) else nil
end

function Mock:UpdateAsync(key: string, transform)
	maybeFail()
	local e = self.data[key]
	local info = nil                                     -- ODS는 실제로도 항상 nil
	if e and not self.ordered then
		info = {
			GetMetadata = function() return copy(e.meta) end,
			GetUserIds = function() return copy(e.userIds) end,
		}
	end
	local value, userIds, meta = transform(if e then copy(e.value) else nil, info)
	if value == nil then return nil end
	if self.ordered then
		assert(type(value) == "number" and value % 1 == 0, "ordered value must be an integer")
	end
	self.data[key] = { value = copy(value), userIds = userIds or {}, meta = meta or {} }
	return copy(value)
end

function Mock:BatchGetAsync(keys)
	maybeFail()
	assert(self.ordered and #keys >= 1 and #keys <= 100, "BatchGetAsync: 1..100 keys, ordered only")
	local out = {}
	for _, k in keys do
		if self.data[k] then out[k] = { value = self.data[k].value } end
	end
	return out
end

function Mock:GetSortedAsync(ascending: boolean, pageSize: number, minValue, maxValue)
	maybeFail()
	assert(pageSize >= 1 and pageSize <= 100, "page size 1..100")
	local list = {}
	for k, e in self.data do
		if (not minValue or e.value >= minValue) and (not maxValue or e.value <= maxValue) then
			table.insert(list, { key = k, value = e.value })
		end
	end
	table.sort(list, function(a, b)
		if ascending then return a.value < b.value end
		return a.value > b.value
	end)
	local page = table.move(list, 1, math.min(pageSize, #list), 1, {})
	return { IsFinished = true, GetCurrentPage = function() return page end }  -- 첫 페이지만
end

return Mock
```

- Stop을 누르면 데이터가 사라진다. 의도된 동작. 메타 진행 테스트용으로 Studio 전용 "코인 지급" 치트를 따로 둔다
- 보드 UI 확인용 가짜 기록은 Mock에만 넣고 이름에 `[테스트]`를 붙인다
- 여러 클라이언트 테스트의 가짜 플레이어 UserId 처리: 음수 ID는 이름 조회가 안 된다 **[실측]**. 키 패턴의 `%-?`가 그래서 필요하다. 이름은 접속 중인 `Player.DisplayName`을 먼저 쓴다

### 3.5 나중에 소유자가 할 일

1. **File > Publish to Roblox**로 게시. 처음엔 비공개 유지
2. Studio에서 실제 저장을 시험하려면 **File > Experience Settings > Security > Enable Studio Access to API Services** 켜고 Save. 문서는 라이브 게임에서는 끄고 **별도 테스트 게임**에서만 켜라고 한다
3. Creator Dashboard에서 서버 최대 인원 설정. `Players.MaxPlayers`는 스크립트로 못 바꾼다
4. RTBF 템플릿 13개 등록(2.1). `Dev_`는 실유저 데이터가 없으면 불필요
5. Leaderboard 등록·활성화(1.8)
6. 게시된 실제 서버에서 입장 → 획득 → 퇴장 → 재입장 확인. 실제 서버는 Studio API 토글과 무관

---

## 4. 로비 → 런 구조

### 4.1 비교

| | (a) 한 플레이스, 같은 서버에 아레나 | (b) 텔레포트로 예약 서버 |
|---|---|---|
| 미게시 Studio 테스트 | **전부 됨.** 혼자와 Server & Clients(최대 8명) 모두 | 목적지 `PlaceId`가 필요한데 지금은 0. 사실상 불가 |
| 게시 후 Studio 테스트 | 됨 | `TeleportAsync`는 이제 Studio 테스트 모드에서도 됨. 목적지 플레이스가 새 테스트 서버로 열린다 |
| 인원 | 서버 1개를 로비와 모든 런이 나눠 씀 | 런마다 서버 1개. 텔레포트 1회 최대 50명 |
| 서버 성능 | 모든 런의 적 AI가 한 서버에 몰림. **진짜 병목** | 런끼리 완전 분리 |
| 전환 | 즉시(좌표 이동 + 스트리밍) | 로딩 화면. 실패·재시도 처리 필요 |
| 데이터 | 세션 하나 유지. 잠금 넘기기 없음 | 텔레포트 전에 저장하고 잠금 해제, 도착지에서 다시 획득 |
| 로비 분위기 | 런 끝나면 바로 그 로비. 진행 중인 런 표시 쉬움 | 돌아올 때 다른 로비일 수 있음 |
| 서버가 죽으면 | 모든 런이 같이 날아감 | 그 런만 |
| 복잡도 | 낮음 | 높음 |

문서에는 "게시 없이 텔레포트 테스트 가능"이라고 돼 있지만, 동시에 **같은 `GameId`의 플레이스끼리만** 된다는 제한이 있다. 한 번도 게시 안 한 `GameId = 0` 플레이스에서 되는지는 **[미확인]**이고 두 번째 플레이스도 없다. 변경분을 매번 게시할 필요가 없다는 뜻으로 읽는 게 안전하다.

### 4.2 추천: (a)로 시작, `RunHost` 뒤에 숨기기

런 시작 코드는 "어디서 도는지"를 모르게 만든다. 나중에 (b)로 바꿔도 전투 코드는 그대로다.

```lua
export type RunRequest = { mode: "Solo" | "Coop", players: { Player }, mapId: string, seed: number }
-- RunHost.start(request) -> (boolean, string?)
--   LocalRunHost      빈 아레나 슬롯 배정, 이 서버에서 실행       <- 지금 구현
--   ReservedRunHost   저장 -> 잠금 해제 -> TeleportAsync         <- 게시 후 필요할 때
```

**규칙:** 런 상태는 전부 `Run` 객체 안에. 전역 `workspace.Enemies` 같은 이름 금지. 모든 전투 함수가 `run`을 받는다.

### 4.3 아레나 배치 [설계]

```
슬롯 간격 2048 studs, 로비는 원점
(-2048, 2048) (0, 2048) (2048, 2048)
(-2048, 0)    [로비]    (2048, 0)
(-2048,-2048) (0,-2048) (2048,-2048)      -> 슬롯 8개
```

- `StreamingTargetRadius` 1024 기준. 아레나와 로비가 각각 중심에서 반경 256 안이면 가장자리 사이가 최소 1536이라 서로 안 스트리밍된다
- 원점에서 너무 멀면 부동소수점 떨림이 생긴다. 공식 영상이 언급한 자체 월드는 약 8,000 studs 규모. 우리 최대 좌표는 약 2,300이라 여유 있음
- 슬롯이 다 차면 패드에 "아레나 대기 중". **동시 런 상한은 부하 테스트로 정한다.** 시작값 제안: 서버 12명, 동시 런 4개. 문서 수치가 아니라 우리 제안이다
- `MaxPlayers`는 게시 전 30으로 보인다. 게시 후 대시보드에서 12로 낮춘다

### 4.4 스트리밍 주의점 [문서]

| 항목 | 처리 |
|---|---|
| 대상 | `Workspace`의 `BasePart`와 스트리밍 대상 `Model`만. 폴더, Value 객체, `ReplicatedStorage`는 거리와 무관하게 **전원에게** 복제 |
| 기준점 | 기본은 캐릭터 `PrimaryPart`. `Player.ReplicationFocus`로 변경 가능 |
| 런 진입 | 좌표 이동 전에 `player:RequestStreamAroundAsync(pos, timeout)`. 완료 보장은 없음 |
| 추가 포커스 | `Player:AddReplicationFocus(part)`는 서버 부하가 커서 평소엔 안 쓴다 |
| `CFrame` 이동 직후 | `PauseOutsideLoadedArea`라 덜 불러왔으면 게임플레이가 잠깐 멈춘다. `Player.GameplayPaused`로 자체 화면 표시 |
| 클라이언트 코드 | `workspace.X.Y` 직접 접근 금지. `WaitForChild(name, timeout)`나 nil 체크 |
| `CollectionService` 신호 | 스트림 인·아웃 때도 발생. 스폰 연출을 여기 걸면 중복 재생 |
| 스트림 아웃된 인스턴스 | 속성이 옛 값에 멈춤. 거리 판정은 서버에서 |
| 3D 물체 밑 `AudioPlayer` | 물체가 스트림 아웃되면 소리도 멈춤 |
| `ProximityPrompt`, `Touched` | 그 파트가 스트림 인된 클라이언트에서만 동작 |
| 설정 | 스트리밍 속성 대부분은 스크립트로 못 바꿈. `ModelStreamingBehavior = Improved`는 Properties에서 직접 설정 권장 |

**플레이어별 표시:** 다른 런의 이펙트·적 정보가 새지 않게 하는 1순위는 리모트 대상 제한이다. 스트리밍은 리모트를 걸러 주지 않는다.

```lua
-- FireAllClients 금지. 항상 런 멤버에게만
for _, member in run.members do
	enemyBatch:FireClient(member, payload)
end
```

채팅과 PlayerList는 서버 전체 공유다. 런 전용 채팅이 필요하면 `TextChatService`의 `TextChannel` + `TextChannel:AddUserAsync(userId)`를 쓴다.

### 4.5 런 입장 (서버)

```lua
local function movePlayerTo(player: Player, target: CFrame): boolean
	pcall(function()
		player:RequestStreamAroundAsync(target.Position, 5)   -- yield, 최대 5초
	end)
	local character = player.Character
	if not player.Parent or not character or not character.Parent then return false end
	character:PivotTo(target)
	return true
end
```

Server Authority를 켜기로 하면 캐릭터 이동 코드는 `rbx-server-authority` 스킬로 다시 확인할 것. 이 문서 범위 밖이다.

### 4.6 나중에 (b)로 갈 때의 최신 방식 [문서]

**`ReserveServerAsync()`는 새 코드에 권장하지 않는다.** `ReservedServerAccessCode`와 `ShouldReserveServer`는 deprecated. 지금은 GUID를 직접 만들어 `ReservedServerId`에 넣는다.

```lua
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")

local function teleportRun(placeId: number, players: { Player }, runInfo): (boolean, any)
	local options = Instance.new("TeleportOptions")
	options.ReservedServerId = HttpService:GenerateGUID(false)   -- 첫 사용 때 서버 생성
	options:SetTeleportData({ mapId = runInfo.mapId, mode = runInfo.mode })  -- 클라에 보임. 보안값 금지
	return pcall(function()
		return TeleportService:TeleportAsync(placeId, players, options)       -- 서버 전용
	end)
end

TeleportService.TeleportInitFailed:Connect(function(player, result, message, placeId, options)
	-- pcall이 성공해도 나중에 실패할 수 있다. Flooded면 15초, Failure면 1초 뒤 횟수 제한 재시도
end)
```

- 도착지 판별: `game.PrivateServerId ~= "" and game.PrivateServerOwnerId == 0`
- Studio **Test** 모드에선 `PrivateServerId`가 항상 비어서 이 판별이 틀린다. Team Test는 반대로 항상 차 있다
- 라우팅 필드(`ReservedServerId`, `VipServerId`, `ServerInstanceId` 등)는 **하나만**. 둘 이상이면 에러
- 돌아올 때 원래 VIP 서버로 보내려면 `VipServerId`를 들고 다녀야 한다
- 대시보드 **Access Control for Places = Secure within universe only** 권장(예약 서버 전용 플레이스)
- 전환 순서: 프로필 저장 + 잠금 해제 → 텔레포트 → 도착지에서 잠금. 텔레포트 실패 시 다시 `open`

---

## 5. 파티

### 5.1 플랫폼 Party API [문서]

```
Player.PartyId: string                                  -- 파티 없으면 "". 서버에서만 읽을 것
SocialService:GetPlayersByPartyId(partyId: string): List<Player>   -- 이 서버에 있는 멤버
SocialService:GetPartyAsync(partyId: string): Array                -- 다른 서버 멤버까지. pcall 필수
  -- { UserId, PlaceId, JobId, PrivateServerId, ReservedServerAccessCode }
```

- `TeleportPartyAsync`는 deprecated. 친구 목록으로 파티를 추측하지 말 것
- 파티는 접속 중에도 바뀐다. `player:GetPropertyChangedSignal("PartyId")` 감시
- **미게시 테스트 가능:** Studio의 **Party Simulator** + Server & Clients. 문서에 게시 불필요라고 명시. 기기·계정 여러 개도 필요 없음

### 5.2 로비 패드와 합치기 [설계]

**원칙:** 최종 명단은 항상 패드가 정한다. 플랫폼 파티는 자동 모집 도우미다. 멀리 있는 사람을 동의 없이 런으로 끌고 가지 않는다.

1. 패드에 올라가면 그 패드의 명단에 추가(최대 4명)
2. 올라온 사람이 파티에 있으면 같은 서버의 파티원에게 "합류할래?" 버튼 표시. 누르면 패드로 이동
3. 빈자리는 먼저 온 순서. 단 파티원 전용 예약을 10초만 걸어 둔다
4. 방장(첫 번째 사람)이 시작하거나 전원 준비 → 5초 카운트다운 → 명단 확정
5. 서버가 확정 직전에 다시 검증: 접속 중, 살아 있음, 다른 런에 없음, `Presence == Connected`, 1~4명
6. 솔로 패드는 별도. 혼자 코옵 패드를 써도 기록은 솔로 보드로

```lua
local SocialService = game:GetService("SocialService")

local function partyMembersHere(player: Player): { Player }
	if player.PartyId == "" then return {} end
	return SocialService:GetPlayersByPartyId(player.PartyId)
end

local MAX = 4
type Pad = { zone: BasePart, members: { Player }, locked: boolean }

-- Touched/TouchEnded는 놓칠 수 있어 0.25초마다 서버에서 위치로 판정
local function scanPad(pad: Pad, candidates: { Player })
	if pad.locked then return end
	local inside: { [Player]: boolean } = {}
	local half = pad.zone.Size / 2
	for _, player in candidates do
		local root = player.Character and player.Character.PrimaryPart
		if root then
			local p = pad.zone.CFrame:PointToObjectSpace(root.Position)
			if math.abs(p.X) <= half.X and math.abs(p.Z) <= half.Z and math.abs(p.Y) <= 12 then
				inside[player] = true
			end
		end
	end
	for i = #pad.members, 1, -1 do
		if not inside[pad.members[i]] then table.remove(pad.members, i) end
	end
	for player in inside do
		if #pad.members < MAX and not table.find(pad.members, player) then
			table.insert(pad.members, player)
		end
	end
end
```

다른 서버에 있는 파티원은 1차 버전에서 "다른 서버에 있음" 안내만. `ServerInstanceId` 텔레포트로 데려오기는 게시 후 기능이다.

---

## 6. 이름 · 아바타 표시

### 6.1 이름

`Players:GetNameFromUserIdAsync(userId)`도 되지만 한 명씩이고 없는 계정이면 에러다. 보드에는 **일괄 조회**가 낫다.

```
UserService:GetUserInfosByUserIdsAsync(userIds: Array): Array   -- { Id, Username, DisplayName, HasVerifiedBadge }
```

- 분당 결과 **250개** 제한. 넘으면 429
- 순서가 입력과 다를 수 있으니 `Id`로 매칭. 잘못된 ID는 조용히 빠진다
- 이름은 바뀔 수 있으니 DataStore에 저장하지 말 것. 서버 메모리에 1시간 캐시

```lua
local Players = game:GetService("Players")
local UserService = game:GetService("UserService")
local TTL, FAIL_TTL = 3600, 60
local cache: { [number]: { name: string, expires: number } } = {}

local function resolveNames(userIds: { number }): { [number]: string }
	local names, missing, now = {}, {}, os.clock()
	for _, id in userIds do
		local online = Players:GetPlayerByUserId(id)
		local hit = cache[id]
		if online then
			names[id] = online.DisplayName
		elseif hit and hit.expires > now then
			names[id] = hit.name
		elseif id > 0 then
			table.insert(missing, id)
		end
	end
	if #missing > 0 then
		local ok, infos = pcall(function()
			return UserService:GetUserInfosByUserIdsAsync(missing)
		end)
		local found = {}
		if ok then
			for _, info in infos do
				found[info.Id] = info.DisplayName
			end
		end
		for _, id in missing do
			local name = found[id]
			names[id] = name
			cache[id] = { name = name or "플레이어", expires = now + (if name then TTL else FAIL_TTL) }
		end
	end
	for _, id in userIds do names[id] = names[id] or "플레이어" end
	return names
end
```

보드는 상위 100명을 받아도 **이름은 화면에 보일 20명만** 조회한다. 보드 12개 × 20명이어도 중복 제거와 캐시로 분당 250 아래에 머문다.

### 6.2 아바타 이미지

클라이언트에서 문자열만 넣으면 된다. 스크립트 요청도 대기도 없다.

```lua
image.Image = `rbxthumb://type=AvatarHeadShot&id={userId}&w=100&h=100`
```

- `AvatarHeadShot` 지원 크기: 48, 60, 100, 150, 180, 352, 420. 그 외 크기 금지
- 음수·0 ID면 자리표시 이미지. 배경색을 깔아 두면 로딩 실패도 자연스럽다
- 준비 여부가 필요하면 `Players:GetUserThumbnailAsync(userId, thumbnailType, thumbnailSize)`가 `(content, isReady)`를 준다

### 6.3 텍스트 필터

- **우리가 쓴 고정 문구와 숫자는 필터 불필요** [문서]
- Roblox 계정 이름·표시 이름은 플레이어가 게임에 입력한 글이 아니다. 문서 예제도 필터 없이 보드에 표시한다. "면제"라고 못 박은 문장은 **[미확인]**
- 자유 입력을 하나라도 넣는 순간(팀 이름, 칭호, 간판) 규칙 적용
  - 서버에서 `TextService:FilterStringAsync(text, player.UserId)` → `GetNonChatStringForBroadcastAsync()`
  - 플레이어당 **60초에 1회**, 서버에서 강제. 실패하면 아무것도 표시 안 함
- 랜덤 글자로 단어를 만드는 것(런 코드 등)도 필터 대상. 코드가 필요하면 숫자나 우리가 정한 단어 목록 사용
- **결정: 1차 버전은 자유 입력 0개.** 팀 이름도 목록에서 고르기

---

## 7. 오디오

### 7.1 규칙 [문서]

- 새 작업은 `AudioPlayer` + `Wire`. `Sound`는 권장하지 않지만 deprecated는 아니다
- `AudioPlayer.Asset` 사용. **`AssetId`는 deprecated**. 일부 가이드 본문은 아직 `AssetID`라고 적혀 있다
- 2D: `AudioPlayer → Wire → AudioDeviceOutput`
- 3D: `AudioPlayer → Wire → AudioEmitter` ))) `AudioListener → Wire → AudioDeviceOutput`
- `DefaultListenerLocation`이 `Camera`나 `Character`면 리스너·출력·Wire를 엔진이 자동 생성. 지금 `Camera`라 그대로 사용
- `AudioEmitter`는 부모가 `Attachment`/`Camera`/`PVInstance`일 때만 들린다
- `Play()`는 현재 `TimePosition`부터 재생. 재사용 전에 `TimePosition = 0`
- 전원에게 똑같이 들릴 필요 없는 소리는 **클라이언트에서 생성**. 서버에서 만들면 복제되고, `AudioDeviceOutput.Player`가 비어 있으면 모두에게 들린다

### 7.2 최소 구현

```lua
-- StarterPlayer/StarterPlayerScripts/AudioController (ModuleScript, LocalScript가 require)
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local function connect(source: Instance, target: Instance)
	local w = Instance.new("Wire")
	w.SourceInstance = source
	w.TargetInstance = target
	w.Parent = source
	return w
end

local root = Instance.new("Folder")
root.Name = "ClientAudio"
root.Parent = SoundService

local output = Instance.new("AudioDeviceOutput")
output.Parent = root

local function newBus(name: string)
	local f = Instance.new("AudioFader")
	f.Name = name
	f.Parent = root
	connect(f, output)
	return f
end
local musicBus, uiBus = newBus("Music"), newBus("UI")
local sfxVolume = 1                                     -- 3D는 리스너를 거치므로 설정 배율을 직접 곱한다

local Audio = {}

function Audio.setVolumes(music: number, sfx: number)
	musicBus.Volume = music
	uiBus.Volume = sfx
	sfxVolume = sfx
end

---------------------------------------------------------------- 2D UI (소리별 3개 돌려쓰기)
local uiPools = {}
function Audio.playUI(asset: string, volume: number?)
	local pool = uiPools[asset]
	if not pool then
		pool = { index = 0, voices = {} }
		for i = 1, 3 do
			local p = Instance.new("AudioPlayer")
			p.Asset = asset
			p.Parent = root
			connect(p, uiBus)
			pool.voices[i] = p
		end
		uiPools[asset] = pool
	end
	pool.index = pool.index % #pool.voices + 1
	local p = pool.voices[pool.index]
	p:Stop()
	p.TimePosition = 0
	p.Volume = volume or 0.5
	p:Play()
end

---------------------------------------------------------------- 음악 크로스페이드
local decks = {}
for i = 1, 2 do
	local p = Instance.new("AudioPlayer")
	p.Looping = true
	p.Volume = 0
	p.Parent = root
	connect(p, musicBus)
	decks[i] = p
end
local active, musicToken = 1, 0

function Audio.playMusic(asset: string, fade: number?)
	if decks[active].Asset == asset and decks[active].IsPlaying then return end
	musicToken += 1
	local token, seconds = musicToken, fade or 1.5
	local from = decks[active]
	active = 3 - active
	local to = decks[active]
	to:Stop()
	to.Asset = asset
	to.TimePosition = 0
	to.Volume = 0
	to:Play()
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Linear)
	TweenService:Create(to, info, { Volume = 0.5 }):Play()
	TweenService:Create(from, info, { Volume = 0 }):Play()
	task.delay(seconds, function()
		if token == musicToken then from:Stop() end     -- 그 사이 곡이 또 바뀌면 건드리지 않음
	end)
end

---------------------------------------------------------------- 3D 원샷 풀
-- 클라이언트가 만든 앵커 파트는 스트림 아웃 대상이 아니다
local host = Instance.new("Part")
host.Name = "AudioHost"
host.Anchored, host.CanCollide, host.CanTouch, host.CanQuery = true, false, false, false
host.Transparency, host.Size = 1, Vector3.one
host.Parent = workspace

local worldPools, lastPlayed = {}, {}
function Audio.playAt(asset: string, position: Vector3, volume: number?)
	local now = os.clock()
	if now - (lastPlayed[asset] or 0) < 0.05 then return end   -- 떼죽음 때 같은 소리 폭주 방지
	local camera = workspace.CurrentCamera
	if camera and (camera.CFrame.Position - position).Magnitude > 100 then return end
	lastPlayed[asset] = now

	local pool = worldPools[asset]
	if not pool then
		pool = { index = 0, voices = {} }
		for i = 1, 4 do
			local at = Instance.new("Attachment")
			at.Parent = host
			local emitter = Instance.new("AudioEmitter")
			emitter.DistanceAttenuationMode = Enum.DistanceAttenuationMode.InverseTapered
			emitter.DistanceAttenuationBounds = NumberRange.new(10, 100)
			emitter.Parent = at
			local p = Instance.new("AudioPlayer")
			p.Asset = asset
			p.Parent = at
			connect(p, emitter)
			pool.voices[i] = { player = p, at = at }
		end
		worldPools[asset] = pool
	end
	pool.index = pool.index % #pool.voices + 1
	local v = pool.voices[pool.index]
	v.at.WorldPosition = position
	v.player:Stop()
	v.player.TimePosition = 0
	v.player.Volume = (volume or 0.6) * sfxVolume
	v.player.PlaybackSpeed = 0.94 + math.random() * 0.12       -- 반복감 완화
	v.player:Play()
end

return Audio
```

- `DistanceAttenuationMode`는 `Custom`(기본, `SetDistanceAttenuation` 곡선), `InverseTapered`, `Linear`, `LinearSquared`, `Inverse`. `Custom` 외엔 `DistanceAttenuationBounds` 사용
- 박자에 맞춘 전환은 `SoundService:GetMixerTime()` + `Play(atTime)`/`Stop(atTime)`. 기계마다 값이 달라 네트워크 동기화용은 아니다
- 문이나 벽 울림은 `AcousticSimulationEnabled`(SoundService·Emitter·Listener 전부 true). 호드 게임엔 불필요

### 7.3 무료 오디오 찾기

1. **Studio:** Toolbox > Creator Store > Audio > 우클릭 > **Copy Asset ID**. 그냥 클릭하면 구형 `Sound`가 들어간다
2. **MCP:** `search_asset(assetType: "Audio", scope: "creator_store", priceFilter: "free", audioMaxDuration: ...)`. 실제로 작동 확인
3. **직접 업로드:** mp3/ogg/wav/flac, 20MB·7분 미만, 48kHz 이하. 30일에 100개(본인 인증 시 2,000개). 권리가 있는 것만

아래 ID는 문서나 실제 검색 결과다. **들어 보지 않았고** 우리 플레이스에서 재생 확인도 안 했다. 음악은 검색 품질이 나빠서(제목 무관한 상업곡이 섞임) 사람이 들어 보고 골라야 한다.

| ID | 출처 | 설명 |
|---|---|---|
| `1841461968` | 공식 2D 오디오 튜토리얼 | 밝은 배경음악 |
| `9113723699` | 공식 2D 오디오 튜토리얼 | 씹는 소리(줍기 후보) |
| `3422389728` | 공식 2D 오디오 튜토리얼 | 복고풍 징글 |
| `127645268874265` | 공식 2D 오디오 튜토리얼 | 화폐 구매음 |
| `88442833509532` | Creator Store 검색, AmbientSorcery | ui-simple-button-click |
| `87437544236708` | Creator Store 검색, SodaBreadle | UI - Click 1 |
| `1848275378` | Creator Store 검색, APMOfficial | 60초 장난스러운 왈츠. 로비 후보 |

ID는 `ReplicatedStorage/Shared/AudioIds` 한 파일에 모으고, 빈 값이면 소리 없이 넘어가게 한다.

---

## 8. 유료 랜덤 아이템

### 8.1 지금 규칙이 적용되지 않게 하는 조건 [문서]

"유료"는 **Robux로 직접, 또는 Robux로 산 게임 화폐로 간접** 구매하는 것 전부다. 플레이로만 얻는 랜덤 레벨업 선택지와 상자는 해당 없다. 확률 공개 의무도 없다.

아래를 **하나라도** 하면 적용된다.

- [ ] 메타 화폐(코인)를 Robux로 판매. **이게 제일 흔한 함정이다.** 코인으로 여는 상자·리롤이 전부 유료 랜덤이 된다
- [ ] 열쇠, 리롤권, 상자, 뽑기권을 Robux로 판매
- [ ] 행운 증가, 드롭률 증가, 천장(pity)을 Robux로 판매
- [ ] 상점 새로고침 유료화
- [ ] 유료 구매 여러 번 끝에 "무료 랜덤 보상" 지급
- [ ] 유료 아이템 거래

별도 금지: **비디오 광고 시청 보상으로 랜덤 아이템 지급 금지**(광고 기준).

### 8.2 도박 연출 주의

콘텐츠 등급 문서에 별도 규칙이 있다.

- **플레이 가능한 도박 금지:** 베팅, 판돈, 카지노식 메커니즘, 작동하는 슬롯머신. 게임 안 가치 있는 물건을 걸고 운에 맡기는 것도 포함
- 슬롯머신·룰렛·칩 **모형만 있어도** "플레이 불가 도박 콘텐츠"로 신고 대상이고 만 13세 이상으로 제한

**우리 상자는 뚜껑이 열리고 아이템이 튀어나오는 연출로.** 슬롯머신식 릴 회전, 룰렛, "코인 걸고 두 배" 이벤트는 넣지 않는다.

### 8.3 소유자가 나중에 유료 아이템을 추가할 때

- **안전한 상품:** 정해진 스킨, 정해진 캐릭터. 내용이 확정된 직접 구매
- 랜덤을 팔겠다면
  1. 서버에서 플레이어마다 `pcall` + `PolicyService:GetPolicyInfoForPlayerAsync(player)`
  2. `ArePaidRandomItemsRestricted == true`면 숨기거나 직접 구매·무료 경로 제공. **서버에서도 차단**
  3. 구매 전에 모든 결과의 % 확률 표시, 합계 100%. 행운 증가가 켜져 있으면 바뀐 확률로
  4. 거래는 `IsPaidItemTradingAllowed == true`일 때만
  5. 등급 설문에서 디지털 구매와 유료 랜덤을 "예"로
  6. Studio **Test > Player Emulator**에서 지역 바꿔 테스트

```lua
local PolicyService = game:GetService("PolicyService")
local function canBuyRandom(player: Player): boolean
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	return ok and info.ArePaidRandomItemsRestricted == false   -- 조회 실패면 막는다
end
```

---

## 9. 그 밖에 지켜야 할 것

`data`, `social`, `players`, `safety`, `audio`, `monetization`, `streaming`, `networking` 영역을 확인했다.

### 9.1 `Player.Presence` (players)

모바일 유저는 로딩 중 광고를 볼 수 있어서 `PlayerAdded`가 실제 플레이 가능 시점보다 한참 빠르다. `game:IsLoaded()`를 클라이언트가 알리는 방식은 대체됐다.

```lua
local function whenConnected(player: Player, callback: () -> ())
	if player.Presence == Enum.PlayerPresence.Connected then
		callback()
		return
	end
	local c
	c = player:GetPropertyChangedSignal("Presence"):Connect(function()
		if player.Presence == Enum.PlayerPresence.Connected then
			c:Disconnect()
			callback()
		end
	end)
end
```

- 튜토리얼, 패드 인원 집계, 런 타이머는 `Connected` 이후에만
- 프로필 로드는 `PlayerAdded`에서 바로 시작해도 된다. 로딩 시간을 번다
- 에셋이나 스트리밍 완료를 뜻하지는 않는다. 캐릭터가 필요하면 둘 다 기다린다
- 테스트: Player Emulator의 **Show Preroll Ad**

### 9.2 텍스트 (safety)

6.3 참고. 플레이어끼리의 대화는 `TextChatService`만. 어기면 최소 24시간 게임 전체 텍스트 제한, 반복되면 게임이 내려간다.

### 9.3 SLIM (streaming, 베타)

멀리 있는 모델·아바타의 저비용 대체 렌더링. **게시된 플레이스 + Team Create**가 필요하니 1차 버전 제외. 켜면 스트림 아웃된 먼 아바타도 보이게 되므로, 다른 아레나 사람이 멀리 보이지 않는지 확인할 것.

### 9.4 Server Authority (networking)

속도·비행 핵 방지를 엔진이 맡는 방식. 켜는 것은 `Workspace.AuthorityMode`를 Properties에서 직접 바꿔야 한다. 이 문서의 데이터·로비 설계와는 독립이다. 어느 쪽이든 **점수·킬·시간은 서버만 계산하고, 클라이언트가 보낸 점수는 절대 저장하지 않는다.**

### 9.5 점수 검증

- 생존 시간은 서버 시계로. 킬 수는 서버 판정만
- 저장 전 상한 검사: `kills <= 스폰 수`, `time <= 서버 측정 시간`, 정수, `nan` 아님
- Studio 치트를 쓴 런은 `run.cheated = true`로 표시하고 보드 제출 금지

---

## 10. 게시 후 첫 검증 목록

1. ODS가 `주차 × 1e9 + 점수`(약 3e12)를 저장하고 `minValue`/`maxValue`로 정확히 거르는지
2. 내장 Friends/Global 탭이 `User_<id>` 키 형식을 등록 화면에서 받는지
3. 프로필 메타데이터(`LockId`, `LockAt`) 왕복과 해제
4. 퇴장 직후 재입장, 서버 종료 중 저장
5. API 접근이 꺼진 Studio에서 메모리 전환이 되는지
6. 실제 기기 여러 대로 Party 동작
7. 아레나 런 4개를 동시에 돌린 서버 프레임 시간. **이건 게시 전 Studio에서 먼저**

---

## 결정 권고

| # | 결정 | 이유 |
|---|---|---|
| 1 | 로비 보드는 커스텀 ODS 12개, 내장 Friends/Global 탭은 `Board_AllTime_Solo_Score` 하나 등록 | 내장은 동시에 1개만 활성화된다 |
| 2 | 주간 보드는 고정 ODS에 `주차 × 1e9 + 점수` | 매주 새 스토어를 만들면 RTBF 자동 삭제가 안 걸리고 계속 쌓인다 |
| 3 | 보드 새로고침은 15초에 1개씩, 순위는 상위 100 + "100위 밖" | 1인 서버의 정렬 조회 한도가 분당 7회다 |
| 4 | 코옵 기록도 개인 키로 저장 | 한 키에 여러 명이 있으면 삭제 요청을 자동 처리 못 한다 |
| 5 | 프로필은 `PlayerData` 스토어, `User_{UserId}` 키 1개, `UpdateAsync` + 메타데이터 잠금, 180초 자동 저장 | 현재 공식 권장과 같고 복제·롤백 사고를 막는다 |
| 6 | 데이터 접근은 전부 `Backend` 모듈로. Studio에서만 메모리 폴백 | 미게시에선 `GetDataStore()`부터 에러라 직접 호출하면 게임이 안 켜진다 |
| 7 | 실제 서버에서 로드 실패 시 플레이는 허용, 저장은 금지, 화면에 안내 | 기본값이 진짜 데이터를 덮는 걸 막는다 |
| 8 | 한 플레이스, 같은 서버 아레나 방식 + `RunHost` 인터페이스 | 미게시에서 전부 테스트되는 유일한 방식이고 나중에 예약 서버로 바꿀 수 있다 |
| 9 | 슬롯 간격 2048, 시작값 서버 12명·동시 런 4개 | 스트리밍 반경 1024보다 넓게 떨어진다. 인원은 부하 테스트로 조정 |
| 10 | 전투 리모트는 런 멤버에게만 전송 | 스트리밍은 리모트를 걸러 주지 않는다 |
| 11 | 런 명단은 패드가 결정, `PartyId`는 초대 도우미 | 동의 없는 이동을 막고 Party Simulator로 지금 테스트 가능하다 |
| 12 | 텔레포트를 도입하면 `ReservedServerId` + GUID | `ReserveServerAsync` 방식은 새 작업에 권장되지 않는다 |
| 13 | 이름은 `UserService` 일괄 조회 + 1시간 캐시, 얼굴은 `rbxthumb://` | 분당 250개 제한과 개별 조회 에러를 피한다 |
| 14 | 플레이어 자유 입력 0개 | 텍스트 필터·속도 제한·제재 위험이 통째로 사라진다 |
| 15 | 오디오는 `AudioPlayer`/`Wire`로 클라이언트에서 재생, 풀 사용 | 새 표준이고 복제 비용이 없다 |
| 16 | 코인·리롤·행운을 Robux로 팔지 않고 슬롯머신·룰렛 연출도 금지 | 유료 랜덤 규칙과 도박 등급 제한을 둘 다 피한다 |
| 17 | 런·튜토리얼 시작은 `Presence == Connected` 이후 | 광고나 로딩 중인 사람이 죽는 걸 막는다 |

**가장 큰 위험:** 한 서버에서 호드 런 여러 개를 동시에 돌리는 비용. 적 시스템의 첫 시제품이 나오면 바로 런 4개 동시 부하부터 잰다. 못 버티면 동시 런 수를 줄이거나 `ReservedRunHost`로 넘긴다.
