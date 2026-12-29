# 05. 수익화, 출근 도장, 난로 쉼터 조사

조사일 2026-12-29. 대상은 `CONTRACT.md` 14장의 `Defs.Shop`, `Defs.Daily`, `Defs.Afk`에 넣을 숫자다. 바로 넣을 표는 **7장**이다.

## 0. 읽는 법

| 표시 | 뜻 |
|---|---|
| [실측] | 2026-12-29에 Roblox 공개 웹 API(게임 스토어 탭이 쓰는 목록)에서 직접 읽은 판매 중 가격. 로그인 없이 읽은 기본가(`userBasePriceInRobux`)다. 지역 가격과 구독 할인에 따라 실제로 보이는 값은 다를 수 있다 |
| [문서] | create.roblox.com 문서 또는 Roblox 커뮤니티 표준 원문을 직접 읽음 |
| [요약] | 원문이 막혀 검색 결과 요약만 봄. 약한 근거 |
| [의견] | 개인 글, 포럼 답변. 수치 근거 없음 |
| [미확인] | 확인하지 못함 |
| [판단] | 근거를 놓고 내가 정한 값 |

표본은 43개 게임이다. 개발자 상품 목록에는 게임 안에서 이제 안 파는 옛 상품이 섞여 있을 수 있다. 문서 규칙은 원문 인용 대신 풀어서 적고 주소를 달았다.

### 먼저 볼 것: LEAD가 결정해야 하는 충돌 세 가지

1. **고철 묶음과 작업대가 14.1 원칙과 부딪친다.** 산 고철로 작업대 강화(런 안의 힘)를 살 수 있으면 그건 힘을 파는 것이고, 랭킹도 돈과 무관하지 않게 된다. 게다가 작업대에 행운이나 다시 뽑기 같은 항목이 있으면 로벅스로 산 재화로 확률에 손대는 셈이라 유료 랜덤 규칙에 걸릴 수 있다(3.3).
   → 권장: 프로필에 `shopScrap`을 하나 더 두고 **로벅스로 산 고철은 매점에서만** 쓰게 한다. 작업대는 번 고철(`scrap`)만 받는다. 매점은 `shopScrap`부터 깎는다. 상품 설명에 "매점 전용, 작업대에는 못 씀"을 꼭 적는다.
2. **Premium은 신규 판매가 끝났고 Roblox Plus로 바뀌었다.** `Defs.Shop.PREMIUM`을 `MembershipType`으로만 판정하면 새 구독자를 놓친다. `Player.HasRobloxSubscription`을 써야 한다(3.6).
3. **매점 화면에 로벅스 가격을 고정값으로 그리면 안 된다.** 새 게임은 지역 가격과 가격 실험에 자동 등록된다. `item.price`는 미게시 상태의 대체값으로만 쓰고, 게시 뒤에는 `GetProductInfoAsync`의 `PriceInRobux`를 그린다(3.2).

---

## 1. 게임패스 시세

### 1.1 종류별 요약 [실측]

| 종류 | 표본 | 범위 (R$) | 가운데 절반 | 중앙값 | 가장 흔한 값 |
|---|---|---|---|---|---|
| VIP | 26 | 149~849 | 299~599 | 399 | 299 (6개), 399 (4개) |
| 재화 2배 (1.5배 포함) | 14 | 79~498 | 299~399 | 359 | 299, 345~399대 |
| 경험치 추가 | 6 | 99~450 | 199~350 | 349 | 뚜렷하지 않음 |
| 스타터 팩을 게임패스로 | 4 | 49~499 | - | - | 49 (2개) |

경험치와 스타터 패스는 표본이 적으니 방향만 참고한다.

| 종류 | 관찰 값 [실측] |
|---|---|
| 자동 사냥·자동 수집·편의 | Pet Simulator 99 Auto Farm 175, Auto Tap 350 / Arise Crossover Auto Clicker 129, Auto Attack 549 / Garden Tower Defense 자동 수집 199 / Pixel Survivors Nocturne 상자 모두 열기 198 / Final Swarm 상자 빨리 열기 149 |
| 자석 | Bullet Heaven 499, 799. 조사 때 접속자가 0명이라 시세 근거로는 못 쓴다 |
| 칸·보관함 | Anime Vanguards 계열, Toilet Tower Defense, Re:Rangers X 모두 149 / World // Zero 399 / Dead Rails +5칸 95 / Arise Crossover 299~1999 |
| 라디오 | Zombie Attack 350, Evade 300, TDS DJ 부스 음악 85 |
| 꾸미기 | Evade 세트 대부분 500, 오라 추가 1200 / Forsaken 감정표현 묶음 189 / Zombie Uprising 머리 위 글자색 99 / Velmar 색상환 149 / Ink Game 이름표 199 |
| 시즌·배틀 패스 | Pixel Zombie Arena 299 / Hunty Zombie, Survive Dr Doom 399 / Pixel Survivors Nocturne 이벤트 패스 498 / Zombie Uprising 499 / Anime Defenders 699~799 / Survive The Swarm 899 / Arise Crossover 999. 게임패스가 아니라 개발자 상품으로 파는 곳이 많다 |

### 1.2 우리와 가장 비슷한 게임 [실측]

접속자는 조사 시점 값이다. 앞의 셋이 우리 가격의 주 근거다.

| 게임 | 접속자 | 2배 재화 | 경험치 | VIP | 스타터 | 비고 |
|---|---|---|---|---|---|---|
| [Pixel Zombie Arena](https://www.roblox.com/games/133429828096108) | 6,799 | 299 | 299 (2배) | 399 | 49 | 4인 협동 웨이브 |
| [Pixel Survivors Nocturne](https://www.roblox.com/games/78985652277148) | 1,905 | 498 (1.5배) | 498 (1.5배) | - | 298 (상품) | 자동 발사, 4인 협동 로그라이트. 우리와 가장 닮음 |
| [Survive a Million Monkeys](https://www.roblox.com/games/99409088950210) | 861 | 359 | - | - | 49 | 직업 묶음 399~1299 |
| [Survive Zombie Arena](https://www.roblox.com/games/114204398207377) | 3,750 | 359 | - | 649 | 9 (상품) | |
| [Survive 1 Billion Zombies](https://www.roblox.com/games/77973837140217) | 570 | 159 | - | 349 | 9 (상품) | |
| [Final Swarm](https://www.roblox.com/games/99521272836282) | 182 | - | - | 799 | 49 (상품) | |
| [Survive The Swarm](https://www.roblox.com/games/100227226022278) | 71 | 800 (상품) | - | - | 59 (상품) | |
| [Anime: Swarm Survivors](https://www.roblox.com/games/116626666250778) | 0 | 399 | - | 149 | 49 (상품) | 베타 |

### 1.3 다른 장르의 큰 게임 [실측]

| 게임 | 값 (R$) |
|---|---|
| [Blox Fruits](https://www.roblox.com/games/2753915549) | 2배 돈 450, 2배 숙련도 450, 보스 드롭 2배 350, 빠른 배 350 |
| [Pet Simulator 99](https://www.roblox.com/games/8737899170) | VIP 400, 자동 사냥 175, 행운 275, 상위 행운 800 |
| [Toilet Tower Defense](https://www.roblox.com/games/13775256536) | 2배 코인 79, 2배 경험치 199, VIP 229, 2배속 299 |
| [Tower Defense Simulator](https://www.roblox.com/games/3260590327) | VIP 375, 타워 340~2249 |
| [Forsaken](https://www.roblox.com/games/18687417158) | VIP 599, 감정표현 묶음 189 |
| [Ink Game](https://www.roblox.com/games/99567941238278) | VIP 649, 이름표 199 |
| [Arise Crossover](https://www.roblox.com/games/87039211657390) | VIP 849, 2배 젬 349, 2배 경험치 349 |
| [Garden Tower Defense](https://www.roblox.com/games/108533757090220) | VIP 349, 2배 씨앗 495 |
| [Tower of Hell](https://www.roblox.com/games/1962086868) | 2배 코인 195 |
| [99 Nights in the Forest](https://www.roblox.com/games/79546208627805) | 패스는 꾸미기 하나, 199 |

### 1.4 VIP가 묶는 것 [실측, 상품 설명]

| 게임 | 내용 |
|---|---|
| Pixel Zombie Arena 399 | 돈 +25%, 판마다 무료 부활 1회, 판 시작 다이아, 이름표 배지 |
| Forsaken 599 | 경험치 +25%, 칭호, 전용 스킨 |
| Ink Game 649 | 행운·재화·경험치 각 +25%, 칭호, 입장 알림 |
| TDS 375 | 경험치 +25%, 무지개 이름표, 맵 투표 |
| Survive the Killer 399 | 경험치 +25%, 채팅 태그, 무기, 코인 |
| Toilet Tower Defense 229 | 4시간마다 보상, 이름표, AFK 구역 분당 +1코인 |
| All Star Tower Defense X 399 | AFK 보상 추가, 금색 이름표 |
| Anime Vanguards 계열 299 | AFK 젬 2배, 경험치 +10%, 뽑기 할인, 무지개 이름표 |

공통분모는 **재화나 경험치 +20~30%, 금색 이름표와 칭호, 방치 보상 추가**다. 우리 VIP도 이대로 간다.

---

## 2. 개발자 상품 시세 [실측]

### 2.1 재화 묶음

| 게임 | 단계 (R$) | 맨 위 단계의 R$당 이득 |
|---|---|---|
| Pixel Zombie Arena | 49 / 149 / 399 | +38% |
| Survive Dr Doom | 49 / 99 / 199 / 499 / 999 | +96% |
| Survive Zombie Arena | 39 / 159 / 349 / 1199 / 2999 | +271% |
| Survive a Million Monkeys | 149 / 339 / 1099 / 3499 / 6999 | +610% |
| Survive 1 Billion Zombies | 159 / 349 / 1499 / 2999 | +33% |
| Tower Defense Simulator 코인 | 70 / 200 / 350 / 650 | +8% |
| Zombie Uprising | 40 / 180 / 399 / 699 / 1199 / 1999 | +100% |
| Anime Defenders | 79 / 399 / 799 / 1599 | 수량 미표시 |
| Arise Crossover | 29 / 139 / 249 / 399 / 659 / 1349 | 수량 미표시 |
| 99 Nights in the Forest | 99 / 400 / 900 / 2500 | +39% |

정리: 단계는 보통 **3~6개**. 맨 아래는 **29~99, 흔히 49**. 맨 위는 비슷한 규모에서 **399~2999**. 덤은 8%에서 수백 %까지 벌어지는데, 덤이 크면 작은 묶음이 바가지로 보인다. 우리는 한 자릿수~20%대로 둔다 [판단].

### 2.2 부활

최저가만 모으면 21개 게임에서 9~79, 중앙값 **29**.

- 반복할수록 오르는 방식: Anime Swarm Survivors 25→49→79→99→149, Million Monkeys 29→49→69→99→129, Final Swarm 65→99→149→199→249, 99 Nights 70→120.
- 묶음: Pixel Zombie Arena 1개 25, 5개 99, 20개 299 / DOORS 1개 40, 5개 145, 10개 239, 25개 479.
- 팀 전체 부활: 35~499.

### 2.3 다시 뽑기, 건너뛰기, 한시 버프, 후원, 스타터

| 종류 | 값 (R$) |
|---|---|
| 레벨업 카드 다시 뽑기 | Survive The Swarm 25 (5회 110, 10회 200, 20회 360) / Anime Swarm Survivors 25 / Final Swarm 25 (10회 199) |
| 건너뛰기 | 시즌 한 칸 39~149 (흔히 49, 79) / 일일 퀘스트 새로고침 39~125 / 출석 하루 건너뛰기 49, 99 |
| 재화 2배 한시 | Million Monkeys 30분 49, 1시간 79, 3시간 179 / Hunty Zombie 1시간 59 / DOORS 3판 129 |
| 경험치 한시 | Blox Fruits 15분 25, 1시간 99, 24시간 1499 / Evade 15분 19, 1시간 49, 하루 349 / Forsaken +25% 1시간 60 / Dead Rails 3판 100 |
| 후원 | 2~10에서 시작해 10만 이상까지. 네 게임에서 봄 |
| 스타터 팩 | 23개 게임 최저가 9~499, 중앙값 79, 가장 흔한 값 **49** |

---

## 3. 플랫폼 규칙

### 3.1 가격과 몫

| 항목 | 사실 | 출처 |
|---|---|---|
| 개발자 상품 최저·최고 | 1 R$, 10억 R$ | [개발자 상품](https://create.roblox.com/docs/production/monetization/developer-products) |
| 게임패스 최저 | **[미확인]**. 패스 문서에 최저가가 없다. 우리 최저가는 49라 영향 없음 | [패스](https://create.roblox.com/docs/production/monetization/passes) |
| 개발자 몫 | 100 R$짜리를 팔면 70 R$ (70%) | [Roblox Plus](https://create.roblox.com/docs/production/monetization/roblox-plus) |
| 스토어 밖 노출 | 패스는 항상 목록에 뜨고 게임 밖에서도 팔린다. 들어왔을 때 바로 적용돼야 한다 | [Shop](https://create.roblox.com/docs/production/monetization/shop) |

### 3.2 지역 가격과 가격 실험 [문서]

- 두 기능이 Managed pricing으로 합쳐졌고 **새 게임과 새 상품은 기본으로 등록**된다. 상품별로 끌 수 있다. ([문서](https://create.roblox.com/docs/production/monetization/managed-pricing))
- 지역 가격은 기본가의 30~100% 사이. 가격 실험은 보통 30일에 6만 건 이상 거래가 있어야 의미가 있다. ([가격 실험](https://create.roblox.com/docs/production/monetization/price-optimization))
- 그래서 화면 가격은 반드시 `MarketplaceService`에서 읽는다. 고정값이면 Plus 회원에게도 틀린 값이 보인다.

### 3.3 유료 랜덤 [문서]

[유료 랜덤 규칙](https://create.roblox.com/docs/production/monetization/paid-random-items), [커뮤니티 표준](https://about.roblox.com/community-standards)

- 로벅스로 직접 사는 것뿐 아니라 **로벅스로 산 게임 재화로 사는 것도** 유료 랜덤이다.
- 행운 증가, 드롭 강화, 다시 뽑기권, 유료 상점 새로고침도 대상으로 예시에 있다.
- 팔려면 사기 전에 모든 결과의 확률을 합계 100%로 보여야 하고, `ArePaidRandomItemsRestricted`가 참인 사람은 막거나 다른 길을 줘야 한다.
- 우리에게 주는 뜻
  - 레벨업 카드 다시 뽑기는 비교 게임들이 25 R$에 팔지만 **우리는 팔지 않는다.**
  - 고철 묶음을 파는 순간, 고철로 사는 것 중 결과가 무작위인 것은 전부 걸린다. 매점 고철 탭은 **내용이 정해진 것만** 둔다. 매일 바뀌는 진열은 돈 받고 새로고침하게 만들지 않는다.
  - 고철 2배 패스는 런이 끝난 뒤 정산액에 곱한다. 드롭 확률을 건드리지 않는다.

### 3.4 무엇을 팔아도 되나

- 게임 밖 가치로 사고파는 것, 외부 서비스로 게임 안 물건을 파는 것은 금지. 산 기능을 알리지 않고 없애는 것도 금지. ([커뮤니티 표준](https://about.roblox.com/community-standards)) [문서]
- 돈 내고 세지는 것 자체를 막는 규칙은 찾지 못했다. 공식 문서도 패스 예시로 영구 강화를 든다. ([패스](https://create.roblox.com/docs/production/monetization/passes)) 다만 사용자가 싫어하면 싫어요를 받는다고 경고한다. ([수익화](https://create.roblox.com/docs/production/monetization))
- 상품 설명은 정확하고 사실이어야 한다고 권한다. ([수익화 기초](https://create.roblox.com/docs/production/game-design/monetization-foundations)) 오해를 부르는 상품 설명 금지는 행동 규칙 문서에 있다고 하나 원문은 막혀서 [요약]이다.
- **가짜 할인, 가짜 카운트다운**을 콕 집은 규칙은 [미확인]. 속이는 행위 일반 금지에 걸릴 여지가 있으니 정가를 부풀린 취소선, 되감기는 타이머는 쓰지 않는다 [판단].
- 기부 모금처럼 꾸미는 거래는 금지다. 후원 상품은 v1에서 뺀다. [문서]

### 3.5 영수증과 소유 확인 [문서]

- 개발자 상품은 `ProcessReceipt`로 지급한다. `PromptProductPurchaseFinished`로 지급하면 안 된다. 같은 `PurchaseId`를 두 번 지급하지 않고, 저장까지 성공한 뒤에만 완료를 돌려준다.
- 처리 못 한 구매는 다음 구매 때나 재접속 때 다시 불린다. 자동 환불은 없다. 콜백이 아예 없으면 영수증이 자동 완료돼 되찾을 수 없다.
- 새 API `MarketplaceService:BindReceiptHandler`가 있다. 기존 콜백과 같이 쓸 수 있고 바인드한 쪽이 먼저다. ([MarketplaceService](https://create.roblox.com/docs/reference/engine/classes/MarketplaceService))
- **패스 무료 체험**이 2026-12-02부터 생겼다(기본 꺼짐). 체험 중에는 `UserOwnsGamePassAsync`가 참을 준다. 고철이나 꾸미기를 영구 지급하는 패스(신입 보급 상자, 세트류)는 `GetPassOwnershipAsync`의 `Owned`로 확인한 뒤 준다. ([패스](https://create.roblox.com/docs/production/monetization/passes))

### 3.6 Premium, Plus, 구독 [문서]

- Roblox Plus는 2026-04-30에 월 4.99달러로 시작했다. Premium은 새로 가입할 수 없고 기존 회원만 유지된다. ([발표](https://devforum.roblox.com/t/introducing-roblox-plus/4567894/1), 가격과 날짜는 [요약])
- Plus 회원은 로벅스 구매가 10%, 셋째 달부터 20% 싸다. 할인분은 Roblox가 내서 개발자 수입은 같다. 게임 안에서 가입시키면 최대 750 R$를 받는다. ([Roblox Plus](https://create.roblox.com/docs/production/monetization/roblox-plus))
- 확인은 `Player.HasRobloxSubscription`. 문서가 `MembershipType` 대신 이것을 쓰라고 한다. ([Player](https://create.roblox.com/docs/reference/engine/classes/Player))
- 게임 구독은 있다. 로벅스 가격은 49 이상 자유, 현지 화폐는 2.99, 4.99, 7.99, 9.99, 14.99달러. `IsEligibleToPurchaseSubscription` 확인이 필요하다. ([구독](https://create.roblox.com/docs/production/monetization/subscriptions)) 매달 줄 새 꾸미기가 없으니 v1에서는 하지 않는다 [판단].

### 3.7 방치와 광고 [문서]

- 입력이 없으면 약 2분 뒤 `Player.Idled`가 뜨고 **20분에 접속이 끊긴다.** 문서가 이 이벤트를 끊기기 전 경고와 AFK 기능에 쓰라고 안내한다. ([Player.Idled](https://create.roblox.com/docs/reference/engine/classes/Player#Idled))
- 방치 보상을 금지하거나 제한하는 공식 규칙은 찾지 못했다 [미확인]. 게임 플레이용 자동화를 권하는 근거로 쓰지 않는다.
- 보상형 광고: 게임은 월 순방문 2천 명 이상, 운영자는 만 13세 이상에 신원 확인. 보상은 정해진 개발자 상품이어야 하고 랜덤은 안 된다. 경제를 부풀리지 말라는 조건도 있다. ([보상형 광고](https://create.roblox.com/docs/production/promotion/rewarded-video-ads)) 출시 뒤에 검토한다.

---

## 4. 출석 보상 사례

| 게임 | 주기 | 빠지면 | 특징 | 근거 |
|---|---|---|---|---|
| Tower Defense Simulator | 30일 반복 | 초기화 | 30일 뒤에도 연속 기록은 31로 이어짐 | [요약] |
| Toilet Tower Defense | - | 유지 | 하루 빠져도 연속 유지 | [요약] |
| Grow a Garden 새해 이벤트 | 7일 | 초기화 | 7일째 전용 씨앗 | [요약] |
| Dress to Impress 달력 | 달력 | 그날 것만 놓침 | | [요약] |
| Fisch 달력 | 달력 | 49 R$로 복구 | | [요약] |
| Archero 2 | 7일 | - | 7일째 보상을 직접 고름 | [요약] |
| Survive Dr Doom | - | - | 출석 하루 건너뛰기 99, 일주일 619 | [실측] |
| Ink Game | - | 초기화 추정 | 연속 복구 129 | [실측] |
| Roblox 공식 Engagement Rewards 묶음 | 7일 예시 | 연속 기준 | 앞쪽은 소모품, 7일째 오래 쓰는 물건 | [문서](https://create.roblox.com/docs/resources/feature-packages/engagement-rewards) |

- 레벨에 따라 커지는 사례: Jujutsu Zero의 AFK 보상이 등급에 따라 커진다([글](https://allthings.how/jujutsu-zero-how-to-get-afk-rewards-roblox/)). 출석 보상이 계정 레벨에 따라 커지는 로블록스 사례는 확인하지 못했다 [미확인]. 우리 식은 [판단]이다.
- 효과 수치는 약하다. 출석만 따로 떼어 낸 믿을 만한 실험을 찾지 못했다.
  - 한 로블록스 개발자는 A/B 실험에서 1인당 총 플레이 시간이 늘지 않았다고 적었다. 같은 글에서 다른 개발자들은 5~7일 주기를 먼저 해 보고, 보상이 주 수입이 되지 않게 하라고 했다. ([DevForum, 2025-03](https://devforum.roblox.com/t/do-daily-rewards-actually-keep-players-retention/3556728)) [의견]
  - 연속 초기화는 벌로 느껴져 그만두게 만들 수 있다는 지적이 있다. ([Game Developer, 2016](https://www.gamedeveloper.com/business/the-science-craft-of-designing-daily-rewards-and-why-ftp-games-need-them)) [의견, 오래됨]
  - 짧게 받고 나가는 습관만 만든다는 비판도 있다. ([RoWatcher, 2026-06](https://rowatcher.com/news/reward-schedules-in-roblox-why-daily-login-bonuses-backfire)) [의견]
- 결론: 7칸, 안 빠지게 벌주지 않기, 고철은 보조 수입 수준, 게임을 하게 만드는 식권을 섞기.

---

## 5. 방치 구역 사례

| 게임 | 보상 | 유료 가산 | 근거 |
|---|---|---|---|
| Anime Defenders | 90초마다 젬 | VIP, Premium이 각각 2배 | [요약] |
| Anime Mania | 500초마다 젬 15, 골드 48 | - | [요약] |
| All Star Tower Defense | 500초마다 젬 약 10 | Premium이나 VIP면 2배 | [요약] |
| Anime Vanguards | 시간제 젬 | VIP 2배, Premium 1.5배 | VIP는 [실측], Premium은 [요약] |
| Toilet Tower Defense | 분당 코인 | VIP +1/분 | [실측] |
| Anime Expeditions | 고른 스테이지를 돌린 것처럼 지급 | VIP, Plus 25% 빠름 | [글, 2026-07](https://allthings.how/anime-expeditions-afk-mode-in-roblox-how-the-afk-world-works/) |
| Jujutsu Zero | 100초마다 1회분, 등급에 따라 커짐 | - | [글, 2026-09](https://allthings.how/jujutsu-zero-how-to-get-afk-rewards-roblox/) |
| Garden Tower Defense | 방치 정원 | 자동 수집 199, 추가 밭 99~449 | [실측] |
| Final Swarm | 접속 안 한 동안 보상 | 2배 수령 39 | [실측] |

**활동 대비 비율.** 숫자가 나온 건 한 건뿐이다. Anime Vanguards 겨울 이벤트에서 방치 방은 8~9시간에 약 12.6만, 자동에 가까운 무한 모드는 시간당 약 12.5만, 손으로 하는 일반 모드는 40만 이상이라고 한다. 계산하면 방치는 무한 모드의 **약 11~13%, 손 플레이의 약 4%**다. ([글, 2026-02 수정](https://nerdschalk.com/roblox-anime-vanguards-afk-farm-400k-presents-every-hour/)) 다른 글은 이보다 훨씬 낮은 값을 적어서 서로 안 맞는다. 그래도 목표 10~25%의 아래쪽이 시장과 맞는다.

**하루 한도.** 로블록스 쪽 한도 숫자는 찾지 못했다 [미확인]. 비교 게임 글 대부분이 한도를 언급하지 않는다.

**20분 끊김.** 끄는 공식 방법은 없다. 포럼에는 다른 서버로 옮겨 시간을 되돌리는 방법이 돌지만 비공식이고, 이제 안 된다는 보고도 있으며 규칙 위반일 수 있다는 의견이 있다. 우리는 쓰지 않는다. 정직한 방식은 이렇다.
- 지급을 잘게 나눠 바로 저장해서, 끊겨도 번 것은 남긴다.
- 화면에 "가만히 있으면 20분 뒤 접속이 끊겨요"를 처음부터 적고, `Idled` 시간이 17분쯤 되면 한 번 더 알린다.
- 직접 다시 들어오면 그날 남은 한도를 이어서 받는다. 자동 이동, 가짜 입력, 자동 재접속은 없다.

---

## 6. 과금 불만에서 얻은 교훈

협동 생존 장르의 불만을 직접 모은 자료는 부족했다. 근거 세기를 같이 적는다.

1. **벽을 만들고 돈으로 넘게 하면 크게 데인다.** Anime Defenders는 업데이트 뒤 과한 노가다와 과금 불만으로 사과하고 무과금 개선을 약속했다. [요약] → 작업대와 매점 모두 플레이만으로 끝까지 살 수 있게 한다.
2. **재미를 멈추는 타이머는 로블록스에서 인기가 없다.** 공식 문서가 말한다. [문서](https://create.roblox.com/docs/production/monetization) → 체력, 입장권, 대기 시간 판매를 넣지 않는다. 출근 도장도 못 찍었다고 벌주지 않는다.
3. **반복을 줄이는 편의는 힘보다 덜 미움받는다.** 개발자 포럼의 주장이다. [의견](https://devforum.roblox.com/t/creating-and-maintaining-a-high-income-game-while-avoiding-pay-to-win-tactics/2200208) → 속도는 팔되 상한은 모두 같게 한다.
4. **센 것을 로벅스로 바로 팔면 그게 게임의 평판이 된다.** TDS는 상위 타워를 바로 살 수 있다는 점이 부모용 소개 글에서 단점으로 적힌다. [요약] → 협동에서 옆 사람이 산 힘 때문에 내가 구경꾼이 되는 상황을 만들지 않는다.
5. **순위표에 돈이 섞이면 순위의 뜻이 사라진다.** 직접 인용할 불만 자료는 찾지 못했다 [판단]. → 7.3의 규칙으로 막는다.

---

## 7. 권장안

가정: 새 플레이어가 12분 런에서 고철 95개, 로비 시간을 넣어 한 시간에 네 판, 즉 **시간당 고철 380개**. 계정 경험치는 런당 약 630, 필요량은 `40 × 레벨 + 60`으로 봤다(01 문서 20장의 표에서 역산). 실제 `Curves` 값이 다르면 7.4와 7.5의 경험치는 비율로 다시 맞춘다.

### 7.1 A. 로벅스 탭

**게임패스 7종**

| id | 이름 | 설명 | 효과 | R$ | 가격 이유 |
|---|---|---|---|---|---|
| `pass_scrap2` | 두 배 고철 자루 | 출동에서 버는 고철이 영원히 두 배 | `scrapMul = 2` (런 정산만) | 299 | Pixel Zombie Arena 299와 같고 중앙값 359보다 낮음 |
| `pass_xp2` | 숙련공 수첩 | 출동에서 얻는 계정 경험치가 영원히 두 배 | `xpMul = 2` (런 정산만) | 249 | 시세 199~350의 아래쪽. 레벨은 해금 말고 힘을 안 줘서 고철보다 싸게 |
| `pass_vip` | 매점 단골증 | 고철 덤, 두둑한 도장, 금빛 이름표 | `scrapMul = 1.25, afkMul = 1.25, afkCapMul = 1.25, dailyMul = 1.2, vip = true` + 칭호 `t_regular` | 399 | VIP 26개 중앙값 399. 묶음 구성도 1.4와 같음 |
| `pass_stove` | 난로 앞 지정석 | 쉼터에서 하루에 쉴 수 있는 시간이 두 배 | `afkCapMul = 2` (속도는 그대로) | 149 | 방치 관련 패스 99~449, 보관함류 149 |
| `pass_starter` | 신입 보급 상자 | 첫 출근 기념, 딱 한 번 | 매점 고철 600, `tk_lunch` 3장, 꼬리 `tr_newbie` | 49 | 스타터 팩에서 가장 흔한 값 49 |
| `pass_neon` | 네온 간판 세트 | 망가진 간판 불빛을 온몸에 | `tr_neon`, `au_neon`, `nc_neon`, `t_neon` | 199 | 글자색 99, 색상환 149, 이름표 199 |
| `pass_furnace` | 용광로 세트 | 뜨끈한 쇳물빛 꾸미기 한 벌 | `tr_furnace`, `au_furnace`, `nc_furnace`, `t_furnace` | 349 | Evade 세트 500보다 싸게. 우리는 옷 모델이 없음 |

**개발자 상품 4종**

| id | 이름 | 설명 | 효과 | R$ | 가격 이유 |
|---|---|---|---|---|---|
| `prod_scrap_s` | 고철 한 봉지 | 매점 전용 고철 500 | `shopScrap + 500` | 49 | 가장 흔한 첫 단계. 10.2개/R$ |
| `prod_scrap_m` | 고철 한 수레 | 매점 전용 고철 1,650 | `shopScrap + 1650` | 149 | 덤 +9% |
| `prod_scrap_l` | 고철 한 트럭 | 매점 전용 고철 4,800 | `shopScrap + 4800` | 399 | Pixel Zombie Arena와 같은 49/149/399 사다리. 덤 +18% |
| `prod_rush` | 특근 식권 | 다섯 판 동안 고철과 경험치 두 배 | `tk_rush` 1장 (`scrapMul = 2, xpMul = 2, runs = 5`) | 79 | 다섯 판이면 약 1시간. Million Monkeys 재화 2배 1시간 79 |

- 999짜리 큰 묶음은 두지 않는다. 고철 탭의 꾸미기를 다 사도 8,400개라 살 것이 없다. 꾸미기 총액이 2만 개를 넘으면 그때 더한다.
- `MUL_CAP = 3`. 패스, VIP, 식권을 다 겹치면 2 × 1.25 × 2 = 5배라서 상한이 필요하다. 상한 때문에 두 배 고철 자루 주인에게는 특근 식권의 고철 효과가 1.5배(VIP까지 있으면 1.2배)로 줄어든다. 사기 전에 **내 계정 기준 실제 배율**을 보여 준다.
- 신입 보급 상자는 만료 타이머 없이 늘 같은 값에 둔다.

**팔지 않는 것**

| 항목 | 이유 |
|---|---|
| 부활 | 시세는 29지만 런 안의 힘이다. 나중에 판다면 팀이 전멸해 런이 끝날 순간에만 쓰게 하고, 그때의 시간과 점수를 순위용으로 먼저 확정한 뒤 이어 가게 한다 |
| 카드 다시 뽑기, 제외, 행운, 드롭률 | 유료 랜덤 규칙(3.3) |
| 자석, 피해, 체력, 시작 볼트, 배속 | 런 안의 힘 |
| 캐릭터 바로 해금 | 레벨 해금의 뜻이 사라짐 |
| 라디오 | 음원 권리와 소음 관리 부담 |
| 출석 복구, 하루 건너뛰기 | 빠져도 벌이 없으니 팔 이유가 없음 |

### 7.2 B. 고철 탭

두 번째 재화는 만들지 않는다. `shopScrap`은 새 재화가 아니라 로벅스로 산 고철의 표시다. 화면에는 "고철 1,240 (+매점 전용 500)"처럼 보인다.

새 플레이어 기준 한 판 95개, 가볍게 하는 한 주가 1,500~3,000개.

| id | 종류 | 이름 | 설명 | 모양 | 고철 | 판 수 |
|---|---|---|---|---|---|---|
| `tr_rust` | trail | 녹가루 꼬리 | 지나간 자리에 녹이 폴폴 | 적갈색, 짧음 | 150 | 1.6 |
| `tr_weld` | trail | 용접 불꽃 꼬리 | 발꿈치에서 불티가 튄다 | 노랑→주황, 빛남 | 450 | 4.7 |
| `tr_oil` | trail | 기름 무지개 꼬리 | 웅덩이 기름처럼 일렁 | 보라→청록 | 1,000 | 10.5 |
| `au_magnet` | aura | 자석 먼지 고리 | 쇳가루가 발밑을 빙빙 | `ring`, 회청색 | 700 | 7.4 |
| `au_smoke` | aura | 과열 연기 | 너무 열심히 일한 흔적 | `smoke`, 짙은 회색 | 1,200 | 12.6 |
| `t_screw` | title | 나사 빠진 신입 | 어딘가 하나 헐겁다 | 회색 글자 | 100 | 1.1 |
| `t_sort` | title | 분리수거 장인 | 캔은 캔끼리 | 초록 글자 | 300 | 3.2 |
| `t_night` | title | 야간반장 | 밤에도 눈이 반짝 | 하늘색, `minLevel = 10` | 600 | 6.3 |
| `t_king` | title | 고철왕 | 이 동네 고철은 다 내 거 | 금색, `minLevel = 25` | 2,500 | 26 |
| `nc_rust` | nameColor | 녹빛 이름 | 오래된 간판 색 | 적갈색 | 150 | 1.6 |
| `nc_copper` | nameColor | 구리녹 이름 | 푸르스름한 멋 | 청록 | 350 | 3.7 |
| `nc_brass` | nameColor | 놋쇠 이름 | 잘 닦은 놋쇠 | 노랑→갈색 | 900 | 9.5 |
| `tk_lunch` | ticket | 야근 식권 | 한 판 동안 경험치 1.5배, 고철 1.25배 | `runs = 1` | 40 | 0.4 |
| `tk_manual` | ticket | 기술 교본 | 한 판 동안 경험치 2배 | `runs = 1` | 60 | 0.6 |

- 꾸미기 총액 8,400개. 매점에만 써도 3~6주, 작업대와 나눠 쓰면 두 배쯤 걸린다. 첫 구매는 두 판이면 된다.
- 야근 식권은 새 플레이어에게 24개를 돌려줘 실제로는 16개짜리다. 고철을 불리는 도구가 되면 안 된다. **한 판 고철이 160개를 넘으면 본전이 되므로** 레벨이 오른 플레이어의 실측 수입이 그 이상이면 값을 `한 판 수입 × 0.4`로 올리거나 고철 효과를 뺀다. 2배 패스 주인도 덤이 48개라 본전을 넘는다. 막으려면 식권의 고철 효과를 패스 적용 전 금액에만 더한다.
- 처치 효과 색(400, 800)과 로비 몸짓(300, 500)은 지금 `SLOTS`에 자리가 없다. 다음 업데이트 후보로 둔다.
- 세트 전용 꾸미기는 고철 탭에 "네온 간판 세트에 들어 있음"으로 보이거나 숨긴다. 14.4의 짝 규칙에 패스 전용 꾸미기를 나타낼 표시(예: `exclusive = "pass_neon"`)가 필요하다.

### 7.3 순위표 공정 규칙

| 효과 | 런 안의 힘 | 점수 | 처리 |
|---|---|---|---|
| 고철·경험치 배율, 식권 | 없음 | 없음 | 정산 뒤에만 곱한다. 점수, 시간, 처치 수에는 절대 곱하지 않는다 |
| 로벅스로 산 고철 | 없음 | 없음 | `shopScrap`으로 분리. 작업대 사용 불가 |
| 꼬리, 오라, 이름색 | 없음 | 없음 | 충돌 없음, 적 예고 표시보다 뒤에 그림 |
| 쉼터, 출근 고철 | 간접 | 없음 | 모두에게 열려 있음. VIP 덤은 작다 |

남는 구멍 하나: 고철 2배 패스는 작업대를 **더 빨리** 채우게 한다. 상한은 모두 같고 직접 뛰어야 벌린다. 14.1의 "돈과 무관"을 글자 그대로 지키려면 배율로 늘어난 몫만 `shopScrap`에 넣으면 된다. 대신 패스의 매력은 줄어든다. 기본 권장은 번 고철로 인정하되, 순위표에 작업대 총 단계를 같이 보여 주는 것이다.

### 7.4 C. 출근 도장

- `CYCLE = 7`, `RESET_ON_MISS = false`. 빠진 날은 그냥 멈춘다. 다음에 오면 다음 칸을 찍는다.
- 하루 기준은 UTC 0시, 한국 시간 **오전 9시**. 서버 시간만 쓴다.

```lua
local SCRAP = { 25, 30, 35, 40, 50, 60, 120 }
local XP    = { 0.10, 0.10, 0.12, 0.12, 0.15, 0.15, 0.26 }  -- 다음 레벨 필요량의 비율, 합계 1.00
local LUNCH = { [3] = 1, [5] = 1, [7] = 2 }                 -- tk_lunch 장수

function Daily.rewardFor(day, level)
	local L = math.clamp(level, 1, 50)
	local scrap = math.floor(SCRAP[day] * (1 + 0.04 * (L - 1)) / 5 + 0.5) * 5
	local xp = math.floor(Curves.accountXpNeed(L) * XP[day] + 0.5)
	local n = LUNCH[day]
	return { scrap = scrap, xp = xp, tickets = n and { tk_lunch = n } or nil, big = day == 7 or nil }
end
```

| 레벨 | 배율 | 1일 | 2일 | 3일 | 4일 | 5일 | 6일 | 7일 | 한 주 고철 |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 1.00 | 25 | 30 | 35 | 40 | 50 | 60 | 120 | 360 |
| 10 | 1.36 | 35 | 40 | 50 | 55 | 70 | 80 | 165 | 495 |
| 25 | 1.96 | 50 | 60 | 70 | 80 | 100 | 120 | 235 | 715 |
| 50 | 2.96 | 75 | 90 | 105 | 120 | 150 | 180 | 355 | 1,075 |

- 레벨 1에서 한 주 360개는 가볍게 하는 한 주 수입의 12~24%다. 보조 수입 선을 지킨다.
- 경험치는 비율이라 어느 레벨이든 **한 바퀴 다 찍으면 딱 한 레벨어치**다.
- VIP는 `dailyMul = 1.2`. Plus 회원에게는 고철 덤을 주지 않고 전용 이름색 하나만 준다. 결제 여부로 성장 차이를 더 벌리지 않으려는 선택이다 [판단].
- 도장을 28번 찍으면 칭호 "개근상"을 주는 것을 권한다. `daily.total`을 쓰면 되고, 연속이 아니어도 된다.
- 식권은 14.4의 `ticket` 정의를 그대로 쓴다. 무작위 보상은 없다.

### 7.5 D. 난로 쉼터

```lua
Afk.TICK = 120  -- 초

function Afk.rateFor(level)
	local L = math.clamp(level, 1, 50)
	return math.floor(2 + 0.04 * (L - 1) + 0.5), 12   -- scrap, xp (2분마다)
end

function Afk.capFor(level)
	local s, x = Afk.rateFor(level)
	return s * 45, x * 45                             -- 하루 90분
end
```

| 레벨 | 시간당 고철 | 시간당 경험치 | 하루 한도 고철 | 하루 한도 경험치 |
|---|---|---|---|---|
| 1~13 | 60 | 360 | 90 | 540 |
| 14~38 | 90 | 360 | 135 | 540 |
| 39~50 | 120 | 360 | 180 | 540 |

- 활동 대비: 새 플레이어 고철 60 / 380 = **16%**. 경험치 360 / 2,520 = **14%**. 시장에서 본 11~13%와 가깝다.
- **하루 한도를 꽉 채워도 한 판 값(95개)이 안 된다.** 90분 세워 두는 것보다 12분 뛰는 게 낫다.
- VIP가 있으면 시간당 75개(20%), 하루 약 112개. 지정석까지 있으면 하루 225분, 고철 약 281개. 시간당 비율은 20%에 머문다.
- 고철 2배, 경험치 2배 패스와 식권은 쉼터에 **적용하지 않는다.** `afkMul`, `afkCapMul`만 적용한다.
- 소수점(2 × 1.25 = 2.5)은 버리지 말고 세션 안에서 이월한다.
- 중급 이상 플레이어의 실제 시간당 수입은 모른다. 플레이 자료가 나오면 레벨대별로 재서 25%를 넘는 구간의 값을 내린다.
- 끊김 안내는 5장의 정직한 방식 그대로.

### 7.6 E. 가격 점검

| 상품 | 계산 | 우리 | 비교 |
|---|---|---|---|
| 두 배 고철 자루 299 | 특근 식권(1시간 79) 몇 시간치인가 | **3.8시간** | Million Monkeys 359 ÷ 79 = 4.5시간 |
| 숙련공 수첩 249 | 같은 방식 | **3.2시간** | Blox Fruits 숙련도 2배 450 ÷ 경험치 1시간 99 = 4.5시간. 재화 종류가 달라 어림값 |
| 고철 한 봉지 49 | 500 ÷ 시간당 380 = 1.3시간 절약 | **시간당 37 R$** | 특근 식권은 고철 380개에 경험치까지 79 R$. 서로 안 어긋남 |

- 두 배 고철 자루를 고철 묶음 값(약 11개/R$)으로 바꾸면 3,300개, 약 35판(9시간)이면 본전이다. 오래 할 사람에게는 패스가, 하나만 갖고 싶은 사람에게는 묶음이 이득이라 역할이 나뉜다.
- 단골증 399는 시간당 고철 95개, 쉼터와 도장 덤, 이름표를 합친 것이다. 고철만 보면 비싸고 표시 가치로 사는 상품인데, 시장 VIP도 그렇다.
- 비교 게임의 시간당 재화 수입은 공개되지 않아 재화 묶음끼리 "시간당 R$"를 직접 비교하지는 못했다 [미확인].

---

## 8. 만들 때 꼭 지킬 것

1. 로벅스 가격 글자는 `GetProductInfoAsync`에서. `item.price`는 대체값.
2. 영수증은 `PurchaseId`로 중복을 막고 저장 성공 뒤에만 완료 처리.
3. 영구 지급이 있는 패스 셋(`pass_starter`, `pass_neon`, `pass_furnace`)과 단골증 칭호는 무료 체험 여부를 걸러서 준다.
4. 고철로 사는 것 중 무작위 결과는 0개.
5. 산 고철은 작업대로 못 간다. 상품 설명에 적는다.
6. 구독 확인은 `HasRobloxSubscription`.

## 9. 확인하지 못한 것

- 게임패스 최저가, 가짜 할인·타이머 전용 규칙, 방치 보상 전용 규칙
- 방치 보상의 하루 한도 관행, 출석만의 잔존율 효과
- 협동 생존 게임 순위표의 과금 불만 직접 사례
- 실제 `Curves`의 런당 경험치와 필요량, 작업대 8종에 행운·다시 뽑기가 있는지 (Studio를 열지 않아 확인 안 함)
- 팬덤 위키 등 여러 원문이 403, 402로 막혀 [요약]으로만 본 것들

## Sources

**공식 문서 (직접 읽음)**
- https://create.roblox.com/docs/production/monetization
- https://create.roblox.com/docs/production/monetization/passes
- https://create.roblox.com/docs/production/monetization/developer-products
- https://create.roblox.com/docs/production/monetization/shop
- https://create.roblox.com/docs/production/monetization/managed-pricing
- https://create.roblox.com/docs/production/monetization/price-optimization
- https://create.roblox.com/docs/production/monetization/regional-pricing
- https://create.roblox.com/docs/production/monetization/paid-random-items
- https://create.roblox.com/docs/production/monetization/subscriptions
- https://create.roblox.com/docs/production/monetization/roblox-plus
- https://create.roblox.com/docs/production/promotion/rewarded-video-ads
- https://create.roblox.com/docs/production/game-design/monetization-foundations
- https://create.roblox.com/docs/resources/feature-packages/engagement-rewards
- https://create.roblox.com/docs/reference/engine/classes/MarketplaceService
- https://create.roblox.com/docs/reference/engine/classes/Player
- https://create.roblox.com/docs/reference/engine/classes/PolicyService
- https://about.roblox.com/community-standards
- https://devforum.roblox.com/t/introducing-roblox-plus/4567894/1

**가격 실측 (2026-12-29)**
- `https://apis.roblox.com/game-passes/v1/universes/{universeId}/game-passes?passView=Full`
- `https://apis.roblox.com/developer-products/v2/universes/{universeId}/developerproducts`
- 게임 주소는 1장 표에 있음

**글과 포럼 (직접 읽음)**
- https://devforum.roblox.com/t/do-daily-rewards-actually-keep-players-retention/3556728
- https://devforum.roblox.com/t/is-an-afk-system-agaisnt-roblox-tos/3026316
- https://www.gamedeveloper.com/business/the-science-craft-of-designing-daily-rewards-and-why-ftp-games-need-them
- https://rowatcher.com/news/reward-schedules-in-roblox-why-daily-login-bonuses-backfire
- https://allthings.how/anime-expeditions-afk-mode-in-roblox-how-the-afk-world-works/
- https://allthings.how/jujutsu-zero-how-to-get-afk-rewards-roblox/
- https://nerdschalk.com/roblox-anime-vanguards-afk-farm-400k-presents-every-hour/

**검색 요약으로만 봄 (원문 미확인)**
- https://tds.fandom.com/wiki/Login_Rewards
- https://allstartd.fandom.com/wiki/Time_Chamber
- https://progameguides.com/roblox/anime-defenders-afk-zone-explained/
- https://progameguides.com/roblox/roblox-anime-mania-best-way-to-get-gems-gold/
- https://www.gameskinny.com/tips/how-to-passively-afk-farm-in-anime-vanguards/
- https://www.sportskeeda.com/roblox-news/toilet-tower-defense-rewards-update-daily-rewards-toilet-man
- https://khelnow.com/gaming/grow-a-garden-new-years-free-rewards-202512
- https://games.gg/roblox/guides/all-fisch-advent-calendar-2026-rewards/
- https://progameguides.com/roblox/after-negative-fan-reactions-roblox-developer-promises-improved-f2p-experience
- https://screenwiseapp.com/guides/tower-defense-simulator-roblox
- https://devforum.roblox.com/t/creating-and-maintaining-a-high-income-game-while-avoiding-pay-to-win-tactics/2200208
- https://about.roblox.com/newsroom/2026/04/introducing-roblox-plus-subscription
- https://en.help.roblox.com/hc/en-us/articles/203313410-Roblox-Rules-of-Conduct
- https://devforum.roblox.com/t/how-to-bypass-the-afk-kick-system/3030343
