class_name Run
extends RefCounted
## 한 판의 진행 상태 —— 원본 HTML 의 S 와 진행 규칙(4. 상태 · 5. 조합(환전은 뺐다) · 8. 진행)을 옮겼다.
## 화면과 떨어져 있어 헤드리스로 점검할 수 있다. 저장은 to_dict / from_dict (user://save.json).
##
## 원본과 다른 점 —— 전투 결과는 전투를 시작할 때가 아니라 끝날 때 반영한다.
## 전투 중에 고유기·군령을 넣으면 결과가 바뀌기 때문이다. 시작할 때 전투 재료(시드·덱)를
## battle 에 적어 두고, 끝나면 finish_battle(res) 로 보상을 준다. 전투 도중 앱이 꺼지면
## 다음에 열 때 적어 둔 재료와 입력으로 다시 계산해 마무리한다(resolve_pending).

const PHASE_N := ["오전", "오후", "저녁"]
const DAYNAME := ["월", "화", "수", "목", "금", "토", "일"]
const FREE_TIER_CAP := 5      # 무상으로 주는 패의 천장. 초월 이상은 조합으로만 오른다
const STRIKE_MAX := 4         # 토벌 실패 경고 한도 —— 3일차부터 닿으면 멸망
const SKILL_LO := 1.15        # 봇 실력 계수 (11/2 난이도 상승: 0.98 ~ 1.38 → 1.08 ~ 1.45, 11/9 폭을 좁혀 1.15 ~ 1.35 —— 평균은 거의 그대로, 너무 센 봇을 줄인다)
const SKILL_HI := 1.35
const SAVE_PATH := "user://save.json"
const Tac := preload("res://scripts/tactics.gd")      # 11/15 군략 카드 규칙 (class_name 없이 —— 낡은 .godot 캐시에서도)
const Kit := preload("res://scripts/kit.gd")          # 11/27 장수 키트 Q · W · E · R · P —— 칸 정의 · 강화 표 (재화 「전공」 · 강화 명령은 아래 '장수 키트 강화' 절)

var rng := RandomNumberGenerator.new()
var day := 0
var phase := 0
var inv := {}                 # 카드 id -> 장수 (손패)
var bag := {}                 # 아이템 id -> 개수
var board := []               # 9칸 —— 카드 id 또는 null
var equip := []               # 9칸 —— 무기 칸: 아이템 id 또는 null
var equip2 := []              # 9칸 —— 갑옷 칸 (11/13 사용자: 장수의 아이템 슬롯을 2개로 —— 무기 · 갑옷. DB.item_slot)
var form := "eorin"
var tac := "균형"            # 작전 —— 전투 전에 고른다. 전투 중 AI 가 이 방침으로 고유기 · 군령을 쓴다 (11/1)
var drawn := false
var picked := false
var granted := false
var quest_done := false
var quest_hard := false       # 11/12 험지 토벌 —— 이번 페이즈 토벌을 어렵게 고른다 (set_quest_hard). 페이즈마다 꺼진다
var pvp_done := false
var tickets := {}           # 선택권 —— 등급("4") -> 남은 장수. 등급마다 따로 쓴다 (끄고 켜도 남는다)
var strikes := 0              # 토벌 실패 횟수 (기록용 —— 11/9 멸망 조건은 민심(hp)으로)
## 11/9 사용자: 패배 보상을 깎지 말고 유저 HP 를 깎자 —— 지기 시작하면 보급이 줄어 뒤집을 수가 없었다.
## 민심 100 에서 시작, 토벌 · 대전에 지면 일차별 피해(크게 질수록 더) 만큼 깎이고 0 이면 멸망. 보상은 이겼을 때와 같다
const HP_MAX := 100
## 11/9 조정 (tests/hp_dist · 오토 90판 + 승률별 모의): 처음 [10..22] 는 능숙한 사람(토벌 80% · 대전 70%)도 44% 가 멸망, 오토는 3~4일차에 전멸이었다.
## [4,5,7,9,11,13,15] 로 —— 능숙 ≈ 57 깎임(생존), 보통(65/55%) ≈ 38% 멸망, 토벌 35% 이하는 5~6일차 멸망, 1~2일차 패배는 3~5 로 가볍다
## 11/10 변경(사용자: 날짜가 지날수록 · 남은 적에 비례해 더): 일차별 값을 가파르게, 적 남은 비 계수 0.6 + 0.4 → 0.35 + 1.0. 측정은 작업현황 65절
## 11/12 사용자(최후 1인): 민심 피해를 더 —— 온라인 실제 로그(사람 2 · 봇 2, 7일)에서 둘 다 민심 65~66 으로 끝났다(패배당 3~12). 일차별 값 ×1.8 (옛 [4, 5, 6, 7, 10, 13, 17]).
## 7일차가 끝나도 판은 이어진다(최후 1인까지) —— 가속은 4일차(day 3)부터 일차 × HP_LATE_MUL^(일차 − 3) (hp_base · 11/25 에 8일차 → 4일차로 당김)
const HP_QUEST := [7, 9, 11, 13, 18, 23, 31]      # 토벌 패배 기본 피해 (일차별) —— × (HP_FOE_MIN + HP_FOE_MUL × 적 남은 병력 비)
## 11/25 사용자: "게임이 50분 이상 흘러 9슬롯이 다 완성된 판은 바람직하지 않다" —— 실제 온라인 기록(1.2e~1.2m 완주 7판)에서 판이 35~51분(5~8일차)에 끝났다.
## 가속을 8일차 → 4일차(day 3)로 당기고 배율도 1.25 → 1.4: 4 · 5 · 6 · 7일차 값이 ×1.4 · ×1.96 · ×2.74 · ×3.84 (1~3일차는 그대로).
## 기록의 패배 장면에 새 식을 대입하면 끝나는 일차가 평균 한 일차 가까이 당겨진다 (5일차 안쪽 ≈ 35~40분, 50분 넘는 판 없음)
const HP_LATE_MUL := 1.2                           # 4일차부터 하루마다 패배 피해 배율 —— 12/4 사용자: 1.4 → 1.2 완화 (4~7일차 ×1.2 · ×1.44 · ×1.73 · ×2.07), 대신 온라인 방 기본 민심 배율 ×1.5
const HP_LATE_START := 2                           # 이 일차(0 = 1일차)까지는 가속 없음 —— 다음 일차(4일차)부터 ×HP_LATE_MUL
const HP_FOE_MIN := 0.35                             # 적이 하나도 안 남은 채 진(무승부에 가까운) 판의 배율
const HP_FOE_MUL := 0.9                              # 11/28 1.0 → 0.85 → 0.9 —— 피해 ×1.7 · 지속 ×1.7 에서 BU5A 96판 이긴 쪽 남은 병력 71% → 진 쪽 배율 0.35 + 0.9 × 0.71 ≈ 0.99 (조정 전 0.997, 판 30분 유지)
const HP_PVP_MUL := 0.6                              # 대전 패배는 토벌의 0.6배 (혼자 하기)
## 11/11 사용자(온라인): 대전 패배의 민심 피해를 토벌과 같게 —— 온라인 방(mp)의 Run 만. 혼자 하기는 HP_PVP_MUL 그대로
const HP_PVP_MUL_ONLINE := 1.0
## 11/11 사용자(온라인): 토벌은 1~3일차(day 0~2)만 —— 4일차(day 3)부터는 점심(토벌) 단계가 없다. 없어진 토벌 보상은 그 일차의 대전이 대신 준다 (pvp_quest_equiv)
## 11/19 사용자: 온라인도 4일차 이후 토벌을 계속한다 —— 사실상 끝없음 (값을 3 으로 되돌리면 예전 규칙: 토벌 종료 알림 · 타이머 절반 · 대전이 토벌 보상 대신)
const ONLINE_NOON_DAYS := 9999
const LAST_TABLE_DAY := 6      # 표(보급 · 토벌 편성 · 선택권 …)가 있는 마지막 일차 —— 8일차 이후는 7일차 표를 그대로 쓴다 (td)
var hp := HP_MAX
## 11/26 사용자: "민심 배율도 옵션으로, 온라인에서" —— 방 옵션(Room.hp_mul · ×0.5 / ×1 / ×1.5 / ×2). 패배 민심 피해 전체에 곱한다 (토벌 · 대전 · 봇 모두).
## 서버가 판 시작 때 넣는다. 혼자 하기는 늘 1.0
var hp_rule := 1.0
## 12/3 사용자: "온라인대전에서 토벌 없는 옵션" —— 방 옵션 「토벌 없음」이면 false. 서버가 판 시작 때 넣는다 (혼자 하기 · 옛 저장은 늘 true).
## 꺼진 판은 점심(토벌) 단계가 없고, 토벌이 끝나던 시점(아침 끝)에 quest_auto_win 으로 '보통 토벌 승리'와 같은 보상을 받는다
var quest_on := true


## 가속 배율 —— 4일차(day 3)부터 매일 ×HP_LATE_MUL (3일차까지 1.0)
static func hp_late_mul(day_i: int) -> float:
	return pow(HP_LATE_MUL, maxi(0, day_i - HP_LATE_START))


## 이 일차(0 = 1일차)의 패배 기본 피해 —— HP_QUEST(7일차 뒤는 7일차 값) × 가속 배율 (온라인 · 혼자 하기 · 봇 모두 같은 식)
static func hp_base(day_i: int) -> float:
	return float(HP_QUEST[clampi(day_i, 0, LAST_TABLE_DAY)]) * hp_late_mul(day_i)


## 이 판의 오늘 패배 기본 피해 —— hp_base × 방 옵션 배율(hp_rule)
func hp_today() -> float:
	return hp_base(day) * hp_rule


## 표를 찾을 일차 —— 7일차(6)를 넘으면 7일차 표
func td() -> int:
	return clampi(day, 0, LAST_TABLE_DAY)


## 대전 패배 민심 배율 —— 온라인(mp)은 HP_PVP_MUL_ONLINE, 혼자 하기는 HP_PVP_MUL
func pvp_mul() -> float:
	return HP_PVP_MUL_ONLINE if mp else HP_PVP_MUL


## 온라인 방은 이 일차(0 = 1일차)에 토벌 단계가 있나
static func online_noon(day_i: int) -> bool:
	return day_i < ONLINE_NOON_DAYS


## 토벌이 없는 온라인 일차의 대전 —— 그날 토벌이 줬을 보상(전리품 · 선택권 · 성과 보너스)을 대전이 대신 얹어 준다
func pvp_quest_equiv() -> bool:
	return mp and not online_noon(day)
## 점검용 —— 11/9 이전 사람 기록(패배 보상 감액 규칙)을 되살릴 때(tests/replay_log) 켠다. 보상이 달라지면 되살린 덱이 기록과 달라져 난이도 측정이 틀어진다
static var legacy_rewards := false
static var dev_hp_log := []      # 11/9 점검용 —— 패배마다 [일차, 종류, 기본 피해, 적 남은 비, 무승부] (tests/hp_dist)
static var dev_bonus_log := []   # 11/10 점검용 —— 토벌마다 [일차, 이김, 잔존 비 r, 보너스 기본패, 보너스 선택권, 그날 기본패] (tests/hp_dist)
var last_hp_loss := 0         # 방금 전투에서 깎인 민심 (결과 화면용)
var last_draw := []
var last_item = null
var uniq_offer := []          # 유니크 보급 —— 지금 보이는 신화 재료 (11/27 부터 늘 한 개짜리 배열 · 고르면 비운다)
var uniq_rerolled := false    # 옛 필드 (11/11 다시 뽑기 한 번) —— 11/27 부터는 uniq_rerolls 가 0 인가를 따라 적는다 (옛 클라이언트 · 옛 저장 호환)
const UNIQ_REROLLS := 3       # 11/27 사용자: 유니크 보급은 한 번에 하나만 보이고 다시 뽑기 3번 —— 한 사람이 볼 수 있는 유니크는 최대 4개
const UNIQ_DECK_N := 4        # 한 사람 몫 순서의 길이 (1 + 다시 뽑기 3)
var uniq_rerolls := UNIQ_REROLLS      # 이번 보급에서 남은 다시 뽑기 수
var uniq_deck := []           # 11/27 이 사람의 유니크 순서 —— 온라인 방은 서버(Room.deal_uniques)가 판 시작 때 방 사람마다 겹치지 않게 넣고, 혼자 하기는 보급 때 rng 로 짓는다
var uniq_avoid := []          # 다른 사람 몫(서버가 넣는다) —— 순서가 바닥났을 때 채울 것을 고르며 되도록 피한다
var uniq_seen := []           # 이번 보급에서 이미 보인 것 —— 다시 나오지 않는다
var myth_made := false        # 신화를 이미 만들었다 (한 판에 하나)
var kiin_made: Array = []     # 만든 기인 (11/3 —— 한 판에 각 1장)
var last_spoil = null         # {n, src} —— 방금 받은 기본패
var tour = null               # 옛 최종 토너먼트 —— 11/12 최후 1인 규칙으로 없어졌다. 옛 저장 · 점검 코드가 읽어도 깨지지 않게 늘 null
var my_w := 0
var my_l := 0
## 11/19 사용자: 연승 · 연패 보너스 —— 대전을 잇달아 이기거나 지면 군량을 더 받는다 (이기는 쪽은 기세, 지는 쪽은 추스를 밑천).
## streak: 양수 = 연승 수, 음수 = 연패 수, 무승부면 0. 보너스는 STREAK_GRAIN[연속 수] (2연 +1 · 3연 +2 · 4연 이상 +3) —— 온라인은 다른 보상처럼 다음 아침에 지급
var streak := 0
const STREAK_GRAIN := {2: 1, 3: 2, 4: 3}


static func streak_grain(n: int) -> int:
	n = absi(n)
	if n < 2:
		return 0
	return int(STREAK_GRAIN.get(mini(n, 4), 0))


## 대전 한 판의 승패를 연속 기록에 넣고 보너스 군량을 돌려준다 (0 이면 없음)
func streak_push(won: bool, draw: bool) -> int:
	if draw:
		streak = 0
	elif won:
		streak = streak + 1 if streak > 0 else 1
	else:
		streak = streak - 1 if streak < 0 else -1
	return streak_grain(streak)


static func streak_text(n: int) -> String:
	return ("%d연승" % n) if n > 0 else ("%d연패" % -n)
var news := []                # [{who, unit, id?, when?}] —— id = 소식 번호(안 읽은 소식 뱃지가 비교, 11/10) · when = "3일차 오전" 같은 시점. 옛 저장에는 없다
var news_seq := 0             # 소식 번호를 매기는 카운터 (솔로 · 판마다 0 에서)
var bots := []
## 판의 끝 {win, msg, rank, of, by?} —— 11/12 최후 1인: rank = 최종 순위(1 = 천하 통일), of = 처음 세력 수, by = 마지막에 나를 꺾은 상대 이름(있으면).
## 혼자 하기는 Run 이, 온라인은 Room 이 채운다 (Room 은 방 정보에 winner · 자리마다 rank 도 싣는다). 멸망 연출은 이것만 본다
var over = null
var battle = null             # 진행 중인 전투 {kind, p(재료), inputs, ...} —— 끝나면 null
var last_result = null        # 마지막 전투 요약 —— 전투 탭에 다시 보여 준다
var toasts := []              # 화면이 가져가 띄우는 알림 [text, kind]
var mp := false               # 여럿이 하는 판 —— 봇(bots)은 다른 자리의 거울이라 서버가 채운다
var held := {}                # 11/12 사용자: 온라인은 모든 보상을 1페이즈(아침)에 —— 토벌 · 대전 보상을 쌓아 두는 곳 {"inv": {카드: 장수}, "tickets": {등급: 장수}}. advance 가 지급
## 11/12 온라인 방 규칙 —— 등용할 수 없는 장수 id -> {"by": 먼저 등용한 유저} (장수 선점제) · {"dead": 1} (장수 사망룰).
## 서버(Room._sync_locks)가 채우고 상태로 보낸다. 혼자 하기는 늘 비어 있다. can_forge · pick 이 거부하고, 화면은 회색 + lock_text
var locked := {}
# 11/15 군략 카드 (docs/군략_카드_초안.md) —— 손패 · 이번 계획(3칸) · 3택1 대기 · 내 최근 대전 계획 계열 · 영구 효과
var tk_hand := {}             # 군략 id -> 가진 수 (기본 3장은 처음부터)
var tk_plan := ["", "", ""]   # 단계 1 · 2 · 3 에 놓은 카드 (빈 글 = 없음) —— 전투마다 그대로 쓴다
var tk_offer := []            # 하루 끝 3택1 —— 고를 카드 id (비면 대기 없음)
var tk_hist := []             # 내가 최근 대전 두 판에 쓴 계열 [[계열 × 3], …] (앞이 최근) —— 상대 화면에 보인다
var tk_perm := {}             # 능력치 · 경제 카드의 영구 효과 {parts: [부품], morale, hp_cut, grain_day, notes: [글]}
var tk_more := false          # 군략 연구 —— 다음 3택1 선택지 4장
var tk_reroll := 0            # 기책 —— 3택1 다시 굴리기 남은 수
var tk_draw := 0              # 징병 —— 다음 기본 징집에 더하는 장수
var tk_rolls := 0             # 3택1 뽑기 횟수 (씨앗 —— 본 난수를 쓰지 않는다)
## 11/22 사용자: 군략을 군략 · 연구 두 트리로 —— 아침마다 군략 3택1 을 고르고 이어서 연구 3택1 (tactics.json econ = 연구 트리)
var rs_offer := []            # 연구 3택1 —— 고를 연구 id (비면 대기 없음)
var rs_done := {}             # 고른 연구 id -> 횟수 (트리 앞 단계 · 횟수 판정)
## 11/27 사용자 "군략은 제거, 연구는 유지" —— 군략 카드 스위치. 끄면 아침 군략 3택1 · 단계 계획 · 늘 카드 · 봇 · 우두머리 계획 · 대전 준비(군략만 고치는 단계)가 빠진다.
## 연구(rs_offer · rs_done · tk_perm 영구 효과 · 사기 · 군량 · 징병 …)는 그대로 —— 영구 부품은 빈 계획 짐(perm 만)으로 전투에 간다 (tac_rt 가 카드 없이 부품만 건다)
static var tac_on := false
var on_forge := Callable()    # 서버 전용 —— 조합에 성공하면 결과 id 로 부른다 (Room 이 선점 기록에 쓴다). 저장 · 전송하지 않는다


func new_game(seed_value := -1, with_bots := true) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()
	day = 0
	phase = 0
	inv = {}
	bag = {}
	board = _nine()
	equip = _nine()
	equip2 = _nine()
	gacha_pity = 0
	last_gacha = []
	form = "eorin"
	tac = "균형"
	drawn = false
	picked = false
	granted = false
	quest_done = false
	quest_hard = false
	pvp_done = false
	tickets = {}
	strikes = 0
	hp = HP_MAX
	last_hp_loss = 0
	last_draw = []
	last_item = null
	uniq_offer = []
	uniq_rerolled = false
	uniq_rerolls = UNIQ_REROLLS
	uniq_deck = []
	uniq_avoid = []
	uniq_seen = []
	myth_made = false
	kiin_made = []
	last_spoil = null
	tour = null
	my_w = 0
	my_l = 0
	news = []
	news_seq = 0
	over = null
	battle = null
	last_result = null
	held = {}
	grain = 0
	merit = 0
	kit = {}
	sell_on = true
	hp_rule = 1.0
	tk_reset()
	bots = []
	var bot_names := DB.gen_bot_names(rng.seed, DB.D.BOTNAME.size())      # 11/10 봇 이름은 판마다 랜덤 (DB.gen_bot_names)
	for i in (DB.D.BOTNAME.size() if with_bots else 0):
		var b: Array = DB.D.BOTNAME[i]
		bots.append({"name": bot_names[i], "epi": b[1], "fac": b[2], "style": DB.D.STYLES[i], "pv": 0.0,
			"w": 0, "l": 0, "strikes": 0, "top": 0, "skill": snappedf(rng.randf_range(SKILL_LO, SKILL_HI), 0.01), "hp": HP_MAX, "dead": false, "material": true})
	for b in bots:
		bot_grow(b, int(rng.seed), 0)      # 11/12 봇 군세는 한 번 만들어 PV 를 따라 자란다 (난수를 쓰지 않는다 —— 이 판의 다른 진행은 그대로)
	give("spear", 3)
	give("horse", 3)
	give("bow", 2)
	give("strat", 2)
	gain_item()


func _nine() -> Array:
	var a := []
	a.resize(9)
	return a


# ───────── 카드 ─────────

func give(k: String, n := 1) -> void:
	inv[k] = inv.get(k, 0) + n


func on_board(k: String) -> int:
	return board.count(k)


func have(k: String) -> int:
	return inv.get(k, 0) + on_board(k)


## 손패부터 빼고, 모자라면 편성판에서 내린다 (편성판 카드도 재료로 쓰인다)
func take(k: String, n := 1) -> void:
	var need := n
	var from_inv: int = mini(need, inv.get(k, 0))
	if from_inv > 0:
		inv[k] -= from_inv
		need -= from_inv
		if inv[k] <= 0:
			inv.erase(k)
	for i in 9:
		if need <= 0:
			break
		if board[i] == k:
			board[i] = null
			equip[i] = null
			equip2[i] = null
			need -= 1


func pool() -> Dictionary:
	var o := inv.duplicate()
	for k in board:
		if k != null:
			o[k] = o.get(k, 0) + 1
	return o


## 손패 + 편성판의 카드 장수
func _card_count() -> int:
	var n := 0
	var p := pool()
	for k in p:
		n += int(p[k])
	return n


func my_pv() -> int:
	var s := 0
	var p := pool()
	for k in p:
		s += DB.C[k].pv * p[k]
	return s


func board_power() -> int:
	var s := 0
	for k in board:
		if k != null:
			s += DB.C[k].tr
	return s


func placed() -> int:
	return board.filter(func(k): return k != null).size()


## 11/12 사용자: 전투 시작 사기는 대전 승패와 상관없다 (예전 100 + 승×3 − 패×4, 상한 130 —— 온라인 기록에서 130 대 73 까지 벌어져 눈덩이).
## 시작 사기를 올리고 내리는 것은 특기뿐 —— 군주 · 대의 · 왕좌 · 명문(아군 +), 만인적 · 폭군 · 위진 · 경국(적 −) (passives.json 의 morale · foe_morale, Battle 이 개전에 반영)
func my_morale() -> int:
	return 100 + int(tk_perm.get("morale", 0))      # 11/15 군략 사기 진작


func rank() -> int:
	if over != null and over.has("rank"):
		return int(over.rank)
	var mine := my_pv()
	var n := 1
	for b in bots:
		if not bool(b.get("dead", false)) and b.pv > mine:
			n += 1
	return n


## 아직 살아 있는 봇 (혼자 하기) —— 온라인은 Room 의 거울(bots)이라 멸망한 자리도 dead 로 들어 있다
func alive_bots() -> Array:
	return bots.filter(func(b): return not bool(b.get("dead", false)))


func phase_idx() -> int:
	return day * 3 + phase


static func sort_cards(ks: Array) -> Array:
	var order: Array = DB.D.TAGORDER
	var out := ks.duplicate()
	out.sort_custom(func(a, b):
		if DB.C[a].tier != DB.C[b].tier:
			return DB.C[a].tier > DB.C[b].tier
		var ta := order.find(DB.C[a].tag)
		var tb := order.find(DB.C[b].tag)
		if ta != tb:
			return ta < tb
		return DB.C[a].name < DB.C[b].name)
	return out


static func by_tier_tag(t: int, tag: String) -> Array:
	return DB.by_tier(t).filter(func(k): return DB.C[k].tag == tag)


## 선택권 · 배급으로 받을 수 있는 카드 —— 기인은 조합으로만 (11/3 사용자: 전설 선택권에 기인이 나오지 않게)
static func pickable(t: int, tag := "") -> Array:
	return DB.by_tier(t).filter(func(k): return not DB.is_kiin(k) and (tag == "" or DB.C[k].tag == tag))


# ───────── 아이템 ─────────

func gain_item() -> String:
	var p := phase_idx()
	var grade := "일반"
	if DB.D.UNIQUE_PHASES.any(func(x): return int(x) == p):      # JSON 숫자는 실수라 has(p) 는 늘 거짓이었다 (11/2)
		grade = "유니크"           # 정해진 아침에만 확정 지급 (11/2 사용자: 1 · 3 · 5일차 아침 → 11/5 2 · 4 · 6일차 아침, DB.ECON)
	else:
		var tbl: Dictionary = {}
		for d in DB.D.DROP:
			if p <= int(d.upto):
				tbl = d.w
				break
		var tot := 0.0
		for g in tbl:
			tot += tbl[g]
		var r := rng.randf() * tot
		for g in tbl:
			r -= tbl[g]
			if r <= 0:
				grade = g
				break
	var cand: Array = DB.IT.keys().filter(func(k): return DB.IT[k].grade == grade)
	if grade == "유니크":
		_offer_unique()      # 11/3 플레이어가 만들 수 있는 신화의 재료만 (DB.MYTH_ITEMS)
		return ""
	# 보급은 지금 세운 군세에 맞는 물건이 온다
	var tags := {}
	for k in board:
		if k != null:
			tags[DB.C[k].tag] = true
	for k in inv:
		if DB.C[k].tier >= 5:
			tags[DB.C[k].tag] = true
	if not tags.is_empty():
		var fit := cand.filter(func(k): return tags.has(DB.IT[k].tag))
		if not fit.is_empty() and rng.randf() < 0.7:
			cand = fit
	var id: String = cand[rng.randi() % cand.size()]
	bag[id] = bag.get(id, 0) + 1
	last_item = id
	return id


## 11/12 사용자: 사망한 장수의 유니크 아이템은 나오지 않아야 한다 —— 이 판에 만들 수 없는 신화(사망 · 하위 불멸 사망 · 다른 사람이 선점, 곧 locked 에 든 신화)의 유니크 재료 id 집합.
## 유니크 보급(_offer_unique · reroll_unique)이 거른다. 유니크 아이템은 그 둘뿐이다 (다른 보급 gain_item 은 일반 · 매직 · 레어만). 서버가 locked 를 채우지 않는 혼자 하기는 늘 빈 집합
func blocked_uniques() -> Dictionary:
	var out := {}
	for k in locked:
		if DB.C.has(k) and int(DB.C[k].tier) >= 8 and not DB.is_foe(k):
			var ni = need_item(str(k))
			if ni != null:
				out[ni] = true
	return out


## 유니크 보급 (DB.ECON.UNIQUE_PHASES —— 2일차 오전 한 번) —— 11/27 사용자: 한 번에 하나만 보이고 다시 뽑기 3번(최대 4개를 본다), 고르면 끝.
## 보이는 것은 이 사람의 순서(uniq_deck)에서 앞에서부터 —— 가진 것(가방 · 가진 신화의 재료) · 막힌 것(선점 · 사망, blocked_uniques) · 이미 본 것은 건너뛴다.
## 온라인 방은 서버가 사람마다 서로 겹치지 않는 4개 순서를 미리 나눠 주어(Room.deal_uniques) 두 사람이 같은 신화의 재료를 보고 선점으로 막히는 일이 보급 때문에 생기지 않는다.
## 순서가 비었으면(혼자 하기) 여기서 rng 로 4개를 짓는다. 신화는 한 판에 하나뿐이라 일찍 받은 것으로 빨리 만들지가 선택이 된다
func _offer_unique() -> void:
	uniq_seen = []
	uniq_rerolls = UNIQ_REROLLS
	uniq_rerolled = false
	if uniq_deck.is_empty():
		var cand := _uniq_cand()
		while uniq_deck.size() < UNIQ_DECK_N and not cand.is_empty():
			uniq_deck.append(cand.pop_at(rng.randi() % cand.size()))
	var nx := _uniq_next()
	uniq_offer = [nx] if nx != "" else []
	if nx != "":
		uniq_seen.append(nx)
		toasts.append(["아이템 보급 도착 · 유니크 하나 (다시 뽑기 %d번)" % uniq_rerolls, "gold"])


## 지금 받을 수 있는 유니크 —— 신화 재료(DB.MYTH_ITEMS) 중 가진 것 · 막힌 것을 뺀다 (이미 본 것도 뺀다). 순서는 DB.IT 의 순서 그대로
func _uniq_cand() -> Array:
	# 11/4 사용자: 가진 유니크는 나오지 않게 —— 가방에 있는 것 + 신화 조합에 써서 장수에게 붙은 것(가진 신화의 재료)
	var owned := {}
	for k in bag:
		owned[k] = true
	for k in pool():
		var inn = innate_item(k)
		if inn != null:
			owned[inn] = true
	var b := blocked_uniques()
	return DB.IT.keys().filter(func(k): return DB.IT[k].grade == "유니크" and DB.MYTH_ITEMS.has(k) and not owned.has(k) and not b.has(k) and not uniq_seen.has(k))


## 다음에 보일 유니크 —— 순서(uniq_deck)에서 받을 수 있는 첫 것. 순서가 바닥났으면(막힘 · 가짐) 남은 것 중 다른 사람 몫(uniq_avoid)이 아닌 것부터 무작위. 없으면 ""
func _uniq_next() -> String:
	var cand := _uniq_cand()
	for k in uniq_deck:
		if cand.has(k):
			return str(k)
	if cand.is_empty():
		return ""
	var free: Array = cand.filter(func(k): return not uniq_avoid.has(k))
	var src: Array = free if not free.is_empty() else cand
	var k: String = src[rng.randi() % src.size()]
	uniq_deck.append(k)      # 지은 것은 순서에 붙여 저장 · 되불러오기에도 같게
	return k


## 11/12 보급이 이미 열려 있는데 그 사이 신화가 잠겼다(다른 사람의 선점) —— 보이는 것이 막혔으면 순서의 다음 것으로 바꾼다 (다시 뽑기 수는 그대로).
## 서버 Room._sync_locks 가 부른다. 바뀌었으면 참
func prune_unique_offer() -> bool:
	var b := blocked_uniques()
	if uniq_offer.is_empty() or not uniq_offer.any(func(k): return b.has(k)):
		return false
	var nx := _uniq_next()
	uniq_offer = [nx] if nx != "" else []
	if nx != "":
		uniq_seen.append(nx)
	return true


## 다시 뽑을 수 있나 —— 보급이 열려 있고, 남은 수가 있고, 다음에 보일 것이 있다
func can_reroll_unique() -> bool:
	if uniq_offer.is_empty() or uniq_rerolls <= 0:
		return false
	var cand := _uniq_cand()
	return not cand.is_empty()


## 11/27 사용자: 다시 뽑기 —— 보이던 것 대신 순서의 다음 것 (앞에 본 것은 다시 나오지 않는다). 남은 수가 0 이거나 바꿀 것이 없으면 거짓 (수는 쓰지 않는다)
func reroll_unique() -> bool:
	if not can_reroll_unique():
		return false
	var nx := _uniq_next()
	if nx == "":
		return false
	uniq_offer = [nx]
	uniq_seen.append(nx)
	uniq_rerolls -= 1
	uniq_rerolled = uniq_rerolls <= 0
	return true


## 유니크 보급에서 고른다 (보이는 것만) —— 고르면 이번 보급은 끝
func pick_unique(id: String) -> bool:
	if not uniq_offer.has(id):
		return false
	bag[id] = bag.get(id, 0) + 1
	last_item = id
	uniq_offer = []
	uniq_seen = []
	uniq_rerolls = UNIQ_REROLLS
	uniq_rerolled = false
	return true


## 신화는 한 판에 하나만 (11/2 사용자 —— 원랜디 초월처럼). 이미 만들었거나 가지고 있으면 더 못 만든다
func has_myth() -> bool:
	if myth_made:
		return true
	for k in inv:
		if DB.C[k].tier >= 8:
			return true
	for k in board:
		if k != null and DB.C[k].tier >= 8:
			return true
	return false


func bag_keys() -> Array:
	var g: Array = DB.IGRADE_ORDER
	var order: Array = DB.D.TAGORDER
	var ks: Array = bag.keys()
	ks.sort_custom(func(a, b):
		var ga := g.find(DB.IT[a].grade)
		var gb := g.find(DB.IT[b].grade)
		if ga != gb:
			return ga < gb
		return order.find(DB.IT[a].tag) < order.find(DB.IT[b].tag))
	return ks


## 신화 장수는 조합 때 쓴 유니크 아이템을 영구히 장착한다
static func innate_item(k: String):
	var need: String = DB.C[k].need
	return DB.ITEM_BY_NAME.get(need) if need != "" else null


## 11/13 칸이 둘(무기 · 갑옷)이라 신화 장수도 유니크가 차지하지 않은 다른 칸에는 낄 수 있다
func can_equip(k, item_id) -> bool:
	if k == null or item_id == null or not DB.IT.has(item_id):
		return false
	var inn = innate_item(k)
	if inn != null and DB.item_slot(inn) == DB.item_slot(item_id):
		return false
	return DB.IT[item_id].tag == DB.C[k].tag


## 그 칸 부대의 [무기, 갑옷] —— 신화의 유니크는 제 칸을 차지한다. 빈 칸은 null
func gear_of_slot(i: int) -> Array:
	var k = board[i]
	if k == null:
		return [null, null]
	var out := [equip[i], equip2[i]]
	var inn = innate_item(k)
	if inn != null:
		out[1 if DB.item_slot(inn) == "armor" else 0] = inn
	return out


func item_of_slot(i: int):
	var g := gear_of_slot(i)
	return g[0] if g[0] != null else g[1]


func equipped_count() -> int:
	return equip.filter(func(e): return e != null).size() + equip2.filter(func(e): return e != null).size()


## 전투로 넘기는 장비 —— 칸마다 [무기, 갑옷] (둘 다 없으면 null). Battle._gear 가 푼다 (봇 · 토벌 적은 예전처럼 id 하나)
func gear_pairs() -> Array:
	var out := []
	for i in 9:
		out.append([equip[i], equip2[i]] if equip[i] != null or equip2[i] != null else null)
	return out


## 가방에서 병종이 맞는 최상 등급을 칸마다(무기 · 갑옷) 고른다 —— [무기 9칸, 갑옷 9칸]. 높은 등급 장수부터.
## (11/3 사용자: 자동 편성이 상위 아이템을 끼우지 않는다 · 11/4 유니크도 끼운다 —— 끼워도 가방에 남아 신화 조합에 쓸 수 있고, 조합하면 그 칸은 비운다)
func recommend_gear() -> Array:
	var used := {}
	var eq := _nine()
	var eq2 := _nine()
	var slots := []
	for i in 9:
		if board[i] != null:
			slots.append(i)
	slots.sort_custom(func(a, b):
		if DB.C[board[a]].tier != DB.C[board[b]].tier:
			return DB.C[board[a]].tier > DB.C[board[b]].tier
		return DB.C[board[a]].pv > DB.C[board[b]].pv)
	for sl in ["weapon", "armor"]:
		for i in slots:
			var best = _best_gear(board[i], sl, used)
			if best == null:
				continue
			(eq2 if sl == "armor" else eq)[i] = best
			used[best] = used.get(best, 0) + 1
	return [eq, eq2]


## 가방에서 그 장수가 낄 수 있는 그 칸(weapon · armor)의 최상 등급 아이템 —— used(아이템 id -> 이미 낀 수)를 빼고 남는 것만. 없으면 null
func _best_gear(k: String, sl: String, used: Dictionary):
	var order: Array = DB.IGRADE_ORDER
	var cand: Array = bag.keys().filter(func(it): return DB.item_slot(it) == sl and can_equip(k, it) and bag[it] - used.get(it, 0) > 0)
	if cand.is_empty():
		return null
	cand.sort_custom(func(a, b):
		var ga := order.find(DB.IT[a].grade)
		var gb := order.find(DB.IT[b].grade)
		if ga != gb:
			return ga < gb
		return DB.IT[a].pa + DB.IT[a].sa > DB.IT[b].pa + DB.IT[b].sa)
	return cand[0]


func recommend_items() -> Array:
	return recommend_gear()[0]


# ───────── 조합 ─────────

static func mat_count(mats: Array) -> Dictionary:
	var m := {}
	for x in mats:
		m[x] = m.get(x, 0) + 1
	return m


static func need_item(out: String):
	return innate_item(out)


func can_forge(out: String) -> bool:
	if not DB.RECOF.has(out) or locked.has(out):
		return false
	if DB.C[out].tier >= 8 and has_myth():
		return false
	if DB.is_kiin(out) and (kiin_made.has(out) or have(out) > 0):      # 기인은 한 판에 각 1장
		return false
	var m := mat_count(DB.RECOF[out])
	for k in m:
		if have(k) < m[k]:
			return false
	var ni = need_item(out)
	if ni != null and bag.get(ni, 0) <= 0:
		return false
	return true


func forge(out: String) -> bool:
	if not can_forge(out):
		return false
	var m := mat_count(DB.RECOF[out])
	for k in m:
		take(k, m[k])
	var ni = need_item(out)
	if ni != null:
		bag[ni] -= 1
		if bag[ni] <= 0:
			bag.erase(ni)
		var left := int(bag.get(ni, 0))      # 조합에 쓴 유니크를 끼고 있던 칸은 비운다 (가방 수보다 많이 끼지 않게)
		for i in 9:
			for arr in [equip, equip2]:
				if arr[i] == ni:
					if left > 0:
						left -= 1
					else:
						arr[i] = null
	if DB.C[out].tier >= 8:
		myth_made = true
	if DB.is_kiin(out):
		kiin_made.append(out)
	give(out)
	if on_forge.is_valid():
		on_forge.call(out)
	return true


## 11/19 조합 미리 보기 —— forge() 의 take() 와 같은 규칙(손패 먼저, 모자라면 편성판 0→8칸)으로 계산만 한다 (Run · RNG 를 바꾸지 않는다)
##   board_lost: 재료로 내려가는 편성 칸의 카드 · gear_lost: 그 칸에서 빠지는 장비 수
##   bonds_lost: 지금 이어진 인연 중 조합 뒤 끊기는 것 (편성판 기준 —— 손패에만 있는 인연과 구분) · roles_lost: 편성에서 없어지는 역할
func forge_preview(out: String) -> Dictionary:
	var res := {"board_lost": [], "gear_lost": 0, "bonds_lost": [], "roles_lost": []}
	if not DB.RECOF.has(out):
		return res
	var after := board.duplicate()
	var m := mat_count(DB.RECOF[out])
	for k in m:
		var need: int = maxi(0, int(m[k]) - int(inv.get(k, 0)))
		for i in 9:
			if need <= 0:
				break
			if after[i] == k:
				after[i] = null
				res.board_lost.append(k)
				res.gear_lost += (1 if equip[i] != null else 0) + (1 if equip2[i] != null else 0)
				need -= 1
	if res.board_lost.is_empty():
		return res
	var now_b := {}
	for l in DB.inyeon_links(board.filter(func(k): return k != null)):
		now_b[l.n] = true
	var aft_b := {}
	for l in DB.inyeon_links(after.filter(func(k): return k != null)):
		aft_b[l.n] = true
	for nm in now_b:
		if not aft_b.has(nm):
			res.bonds_lost.append(nm)
	var roles_now := deck_roles(board)
	var roles_aft := deck_roles(after)
	for r in roles_now:
		if not roles_aft.has(r):
			res.roles_lost.append(r)
	return res


## 11/19 카드의 지원 역할 —— "치료"(유생: 엔진에서 치료 전담) · "깎기"(갑옷 · 결계 깎기 특기). 추천 · 미리 보기의 사실 문구용
static func card_roles(k: String) -> Array:
	var out := []
	if not DB.C.has(k):
		return out
	if DB.C[k].tag == "유생":
		out.append("치료")
	var ps = DB.passives_of(k)
	if ps != null:
		for t in ps.traits:
			if t.m.has("shred") or t.m.has("first_shred") or t.m.has("wshred") or t.name in ["위진", "요언"]:
				out.append("깎기")
				break
	return out


static func deck_roles(cards: Array) -> Dictionary:
	var o := {}
	for k in cards:
		if k != null:
			for r in card_roles(k):
				o[r] = true
	return o


## 11/19 추천 조합의 이유 한 마디 (사실만) —— 유니크 보유 · 편성 승급 · 역할 보강 · 인연. 없으면 ""
func goal_reason(out: String) -> String:
	if myth_item_goals().has(out):
		return "유니크 보유"
	var p := DB.person(out)
	if board.any(func(k): return k != null and DB.person(k) == p):
		return "편성 승급"
	var have_r := deck_roles(board)
	for r in card_roles(out):
		if not have_r.has(r):
			return r + " 보강"
	var n := bond_links(out, owned_persons())
	if n > 0:
		return "인연 %d명" % n
	return ""


## 등용할 수 없는 까닭 —— "정지 세력이 등용" · "사망" · "" (등용 가능)
func lock_text(k: String) -> String:
	if not locked.has(k):
		return ""
	var e = locked[k]
	if e is Dictionary and e.has("by"):
		return "%s 세력이 등용" % str(e.by)
	return "사망"


## 11/25 재료 선점 —— 이 장수를 이번 판에 만들 길이 잠긴 재료(다른 세력이 등용 · 사망)로 막혔으면 그 재료 id, 아니면 "".
## 가진 수가 모자란 재료만 아래까지 따진다: 모자란 재료가 잠겼거나, 조합으로만 얻는 재료(초월 이상 · 기인 —— 선택권 천장 FREE_TIER_CAP 위)를
## 만들 길이 다시 잠긴 재료로 막혔으면 막힘. 선택권으로 받을 수 있는 재료(전설 이하)는 그 아래를 보지 않는다.
## 가진 장수 · 스스로 잠긴 장수는 "" (그쪽은 lock_text). 화면 표시 · 추천 거르기 전용 —— 서버 판정(can_forge · pick)과 무관
func mat_block(out: String) -> String:
	if locked.is_empty() or not DB.RECOF.has(out) or locked.has(out) or have(out) > 0:
		return ""
	return _path_block(out, 0)


func _path_block(out: String, depth: int) -> String:
	if depth > 10:
		return ""
	var m := mat_count(DB.RECOF[out])
	for q in m:
		if have(q) >= int(m[q]):
			continue
		if locked.has(q):
			return q
		if DB.RECOF.has(q) and (DB.is_kiin(q) or int(DB.C[q].tier) > FREE_TIER_CAP):
			var r := _path_block(q, depth + 1)
			if r != "":
				return r
	return ""


## 재료 선점으로 막힌 장수 전부 {장수 id: 막은 재료 id} —— 화면(MiniTile.blocked)이 render 마다 한 번 받는다. 잠금이 없으면(혼자 하기) 빈 것
func mat_blocks() -> Dictionary:
	var o := {}
	if locked.is_empty():
		return o
	for k in DB.RECOF:
		var q := mat_block(str(k))
		if q != "":
			o[k] = q
	return o


## 이 장수를 이번 판에 얻을 수 없는 까닭 (짧게) —— "정지 세력이 등용" · "사망" · "재료 무신 관우 — 정지 세력이 등용" · "" (길 있음)
func block_text(k: String) -> String:
	var lt := lock_text(k)
	if lt != "":
		return lt
	var q := mat_block(k)
	if q == "":
		return ""
	return "재료 %s — %s" % [DB.C[q].name, lock_text(q)]


## 재료 부족 수 (아이템 포함)
func miss_count(out: String) -> int:
	var m := mat_count(DB.RECOF.get(out, []))
	var miss := 0
	for q in m:
		miss += maxi(0, m[q] - have(q))
	var ni = need_item(out)
	if ni != null and bag.get(ni, 0) <= 0:
		miss += 1
	return miss


## 추천 목표 (11/5 사용자: 플레이에 도움이 되게) —— 점수 = 덱이 얻는 전력 − 모자란 재료를 구하는 수고 + 줄기 · 병종 맞춤
##   덱 이득: 결과 전력값(pv). 편성이 꽉 찼으면 가장 약한 편성 장수 대신 들어간다고 보고 그만큼 뺀다.
##            편성에 앉은 카드가 재료로 빠지면(남는 장이 없으면) 그 전력도 뺀다 (같은 인물의 승급은 빼지 않는다).
##   수고: 모자란 재료마다 —— 기본 1 · 고급 3 · 희귀 6 · 전설 12(무작위 보급뿐) · 그 위는 만들어야 해서 20,
##         그 등급 선택권이 있으면 고를 수 있어 1/3, 지금 바로 조합되는 재료면 2. 유니크가 없으면 40 (2일차 오전 보급뿐 —— UNIQUE_PHASES)
##   맞춤: 편성 장수와 같은 인물(승급) +18 · 편성에 많은 병종 +6 (11/9 진형 우대 병종 +4 는 삭제)
##   빼는 것: 이미 만들 수 있는 것(따로 띄운다) · 같은 인물을 이미 그 등급 이상으로 가진 것 · 만든 기인 ·
##            신화를 가졌으면 신화 · 가진 최고 등급보다 한 단계 넘게 낮은 것 · 수고가 GOAL_EFFORT 를 넘는 것
const GOAL_EFFORT := 14.0
const GOAL_MISS := {1: 1.0, 3: 3.0, 4: 6.0, 5: 12.0}


## 11/26 사용자: "재료가 거의 모인 조합도 단순 개수로 하니까 전설 2개가 남았는데 고급 하나 있다는 이유로 되게 가깝게 표현된다"
## → 가까움을 장 수가 아니라 기본패로 환산한 수고로 잰다. 장수 하나를 맨바닥에서 만드는 데 드는 기본패: 고급 4 · 희귀 약 10 · 전설 약 28 · 초월 약 76 · 불멸 약 95 · 신화 약 125.
## base_cost: 그 환산값 (조합법이 없으면 1) · base_lack: 가진 재료 · 가진 중간 장수를 빼고 아직 구해야 하는 몫 (아래 단계까지, 같은 카드를 두 번 쓰지 않는다)
## goal_progress: (모은 몫, 전체 몫) —— 화면의 진행 막대 · 퍼센트
static var _base_cost := {}

static func base_cost(k: String) -> int:
	if _base_cost.has(k):
		return _base_cost[k]
	_base_cost[k] = 1      # 돌고 도는 조합법 방지
	var c := 0
	if DB.RECOF.has(k):
		for q in DB.RECOF[k]:
			if DB.C.has(str(q)):
				c += base_cost(str(q))
	_base_cost[k] = maxi(1, c)
	return _base_cost[k]


func base_lack(out: String) -> int:
	var used := {}
	var lack := 0
	var m := mat_count(DB.RECOF.get(out, []))
	for q in m:
		if DB.C.has(str(q)):
			lack += _base_lack(str(q), int(m[q]), used, 0)
	return lack


func _base_lack(k: String, n: int, used: Dictionary, depth: int) -> int:
	var take := mini(n, maxi(0, have(k) - int(used.get(k, 0))))
	used[k] = int(used.get(k, 0)) + take
	var rem := n - take
	if rem <= 0:
		return 0
	if not DB.RECOF.has(k) or depth >= 8:
		return rem * base_cost(k)
	var lack := 0
	var m := mat_count(DB.RECOF[k])
	for q in m:
		if DB.C.has(str(q)):
			lack += _base_lack(str(q), int(m[q]) * rem, used, depth + 1)
	return lack


func goal_progress(out: String) -> Vector2i:
	var need := base_cost(out)
	return Vector2i(clampi(need - base_lack(out), 0, need), need)


## 진행 퍼센트 (0 ~ 100). 재료를 다 모았으면 100 —— 유니크 아이템만 없는 경우도 100 (그건 ◆ 로 따로 보인다)
func goal_pct(out: String) -> int:
	var pg := goal_progress(out)
	return 100 if pg.y <= 0 else int(floor(100.0 * pg.x / pg.y))


func goal_effort(out: String) -> float:
	var m := mat_count(DB.RECOF.get(out, []))
	var e := 0.0
	for q in m:
		var short: int = int(m[q]) - have(q)
		if short <= 0 or not DB.C.has(q):
			continue
		var t: int = DB.C[q].tier
		var per: float = GOAL_MISS.get(t, 20.0)
		if int(tickets.get(str(mini(FREE_TIER_CAP, t)), 0)) >= short and not (LEGEND_RANDOM and t == 5):
			per /= 3.0
		if DB.RECOF.has(q) and can_forge(q):
			per = minf(per, 2.0)
		e += per * short
	e = minf(e, float(base_lack(out)) * 0.45)      # 11/26 아래 단계까지 따진 실제 남은 몫 (전설 한 장 ≈ 기본패 28 ≈ 12.6 —— 위 표와 같은 눈금). 재료의 재료를 이미 가졌으면 그만큼 가깝다
	var ni = need_item(out)
	if ni != null and bag.get(ni, 0) <= 0:
		e += 40.0
	return e


func goal_score(out: String) -> float:
	var c: Dictionary = DB.C[out]
	var gain := float(c.pv)
	var placed_ := board.filter(func(k): return k != null)
	var p := DB.person(out)
	var upgrade := placed_.any(func(k): return DB.person(k) == p)
	if placed_.size() >= 9 and not upgrade:
		var weakest := 1 << 30
		for k in placed_:
			weakest = mini(weakest, int(DB.C[k].pv))
		gain -= weakest
	var m := mat_count(DB.RECOF.get(out, []))
	for q in m:
		if DB.C.has(q) and on_board(q) > 0 and DB.person(q) != p:
			var spare := int(inv.get(q, 0))
			var from_board := mini(on_board(q), maxi(0, m[q] - spare))
			gain -= float(DB.C[q].pv) * from_board
	var fit := 0.0
	if upgrade:
		fit += 18.0
	var tc := {}
	for k in placed_:
		tc[DB.C[k].tag] = int(tc.get(DB.C[k].tag, 0)) + 1
	if int(tc.get(c.tag, 0)) >= 2:
		fit += 6.0
	return gain + fit - goal_effort(out) * 6.0


## 추천 목표 등급 하한 —— 11/4 사용자: 가진 최고 등급보다 한 단계 넘게 낮은 등급은 빼고
func goal_min_tier() -> int:
	var top := 3
	for k in pool():
		if DB.C[k].tier >= 3:
			top = maxi(top, DB.C[k].tier)
	return maxi(3, top - 1)


## 추천 후보로 둘 수 있는가 (수고 한도는 따로) —— 잠김 · 적 · 지금 조합됨 · 낮은 등급 · 신화 중복 · 만든 기인 · 이미 그 등급 이상 가진 인물은 뺀다
func goal_ok(out: String, min_t: int) -> bool:
	if not DB.RECOF.has(out) or DB.is_foe(out) or locked.has(out) or can_forge(out) or DB.C[out].tier < min_t:
		return false
	if mat_block(out) != "":      # 11/25 재료가 선점 · 사망으로 잠겨 만들 길이 없다 (추천 · 인연 추천 —— 화면 전용 함수라 봇 판단과 무관)
		return false
	if DB.C[out].tier >= 8 and has_myth():
		return false
	if DB.is_kiin(out) and (kiin_made.has(out) or have(out) > 0):
		return false
	var p := DB.person(out)
	var t: int = DB.C[out].tier
	return not pool().keys().any(func(k): return DB.C[k].tier >= t and DB.C[k].tier >= 3 and DB.person(k) == p)


func forge_goals(keys: Array, limit := 4, max_effort := GOAL_EFFORT) -> Array:
	var min_t := goal_min_tier()
	var cand := []
	for out in keys:
		if not goal_ok(out, min_t):
			continue
		if goal_effort(out) > max_effort:
			continue
		cand.append([goal_score(out), out])
	cand.sort_custom(func(a, b): return a[0] > b[0])
	var out_ := []
	var seen := {}
	for c in cand:
		var p := DB.person(c[1])
		if seen.has(p):
			continue
		seen[p] = true
		out_.append(c[1])
		if out_.size() >= limit:
			break
	return out_


## 11/13 사용자: 추천 조합칸 한 줄을 둘로 —— 왼쪽 「가장 가까운」(신화 아이템 길 myth_item_goals 가 맨 앞 + forge_goals) · 오른쪽 「인연」 bond_goals
##   신화: 신화가 없고, 신화 장수의 고유 아이템(유니크 · need_item)을 가방에 가졌으면 그 신화 장수 (재료가 몇 장 모자라든, 11/5 규칙)
##   인연: 가진 장수(손패 · 편성의 인물)와 같은 인연으로 묶인 수(bond_links)가 많은 순 —— 같으면 모자란 재료 적은 것 · 높은 등급.
##         겹치는 장수가 없는 인물은 빼므로 1일차처럼 아무와도 안 이어졌으면 빈 목록
##   빼는 것: exclude(인물 이름 -> true) —— 왼쪽 칸에 이미 뜬 인물 · goal_ok 에 걸리는 것 (수고 한도는 보지 않는다)
func myth_item_goals() -> Array:
	var out_ := []
	if has_myth():
		return out_
	for k in DB.by_tier(8):
		var it = need_item(k)
		if it != null and bag.get(it, 0) > 0 and DB.RECOF.has(k) and not DB.is_foe(k) and not locked.has(k):
			out_.append(k)
	return out_


## 이 장수의 인물이 가진 장수(owned: 인물 이름 -> true)와 같은 인연으로 묶인 수 (인연이 여럿이면 각각 센다)
static func bond_links(out: String, owned: Dictionary) -> int:
	var p := DB.person(out)
	var n := 0
	for nm in DB.INYEON_OF.get(p, []):
		for q in DB.INYEON[nm]:
			if q != p and owned.has(q):
				n += 1
	return n


func owned_persons() -> Dictionary:
	var o := {}
	for k in pool():
		o[DB.person(k)] = true
	return o


func bond_goals(exclude: Dictionary, limit := 4) -> Array:
	if limit <= 0:
		return []
	var out_ := []
	var seen := exclude.duplicate()
	var owned := owned_persons()
	var min_t := mini(goal_min_tier(), 5)
	var cand := []
	for k: String in DB.RECOF:
		if seen.has(DB.person(k)) or not goal_ok(k, min_t):
			continue
		var n := bond_links(k, owned)
		if n > 0:
			cand.append([n, miss_count(k), int(DB.C[k].tier), k])
	cand.sort_custom(func(a, b):
		if a[0] != b[0]:
			return a[0] > b[0]
		if a[1] != b[1]:
			return a[1] < b[1]
		if a[2] != b[2]:
			return a[2] > b[2]
		return a[3] < b[3])
	for c in cand:
		if out_.size() >= limit:
			break
		var p := DB.person(c[3])
		if seen.has(p):
			continue
		seen[p] = true
		out_.append(c[3])
	# 불멸·신화로만 찼으면 마지막 칸에 남은 전설·초월 후보를 한 명 넣는다.
	if limit > 1 and out_.size() == limit and out_.all(func(k): return DB.C[k].tier >= 7):
		seen.erase(DB.person(out_[-1]))
		for c in cand:
			if c[2] < 7 and not seen.has(DB.person(c[3])):
				out_[-1] = c[3]
				break
	return out_


## 연관 조합 —— 지금 손패로 얼마나 가까운지 순으로
func near_recipes(limit := 12) -> Array:
	var out := []
	for r in DB.D.RECDEF:
		var o: String = r[0]
		var m := mat_count(r[1])
		var short := 0
		var tot := 0
		for k in m:
			tot += m[k]
			short += maxi(0, m[k] - have(k))
		if short == tot:
			continue
		var ni = need_item(o)
		out.append({"out": o, "short": short, "tot": tot, "no_item": ni != null and bag.get(ni, 0) <= 0})
	out.sort_custom(func(a, b):
		if a.short != b.short:
			return a.short < b.short
		return DB.C[a.out].tier > DB.C[b.out].tier)
	return out.slice(0, limit)


## 이 카드를 재료로 쓰는 조합들
static func used_in(k: String) -> Array:
	var out := []
	for r in DB.D.RECDEF:
		if r[1].has(k):
			out.append(r[0])
	return out


func tier_stock(t: int) -> Dictionary:
	var p := pool()
	var o := {}
	for k in sort_cards(p.keys()):
		if DB.C[k].tier == t:
			o[k] = p[k]
	return o


# ───────── 편성 ─────────

## 같은 인물이 이미 앉은 칸 (i 는 빼고) —— 없으면 -1. 11/3 솔국지 확장: 같은 인물은 한 부대만 (등급이 달라도)
func dup_slot(i: int, k: String) -> int:
	for j in 9:
		if j != i and board[j] != null and DB.person(board[j]) == DB.person(k) and DB.C[k].tier >= 3:
			return j
	return -1


func place(i: int, k: String) -> void:
	if i < 0 or i > 8 or inv.get(k, 0) <= 0:
		return
	var dj := dup_slot(i, k)      # 같은 인물이 다른 칸에 있으면 그 카드를 손패로 돌리고 이 칸에 앉힌다
	if dj >= 0:
		unplace(dj)
	var prev = board[i]
	board[i] = null
	if prev != null:
		give(prev)
	take(k)
	board[i] = k
	if equip[i] != null and not can_equip(k, equip[i]):
		equip[i] = null
	if equip2[i] != null and not can_equip(k, equip2[i]):
		equip2[i] = null


func unplace(i: int) -> void:
	if i < 0 or i > 8:
		return
	if board[i] != null:
		give(board[i])
	board[i] = null
	equip[i] = null
	equip2[i] = null


func swap(i: int, j: int) -> void:
	if i < 0 or i > 8 or j < 0 or j > 8:
		return
	var k = board[i]
	board[i] = board[j]
	board[j] = k
	var e = equip[i]
	equip[i] = equip[j]
	equip[j] = e
	var e2 = equip2[i]
	equip2[i] = equip2[j]
	equip2[j] = e2


## 병력 큰 순으로 9장을 골라 진형에 앉히고 아이템을 붙인다
func auto_deploy(stable_ties := false) -> void:
	var all := []
	for k in inv:
		for i in inv[k]:
			all.append(k)
	for k in board:
		if k != null:
			all.append(k)
	all.sort_custom(func(a, b):
		return str(a) < str(b) if stable_ties and DB.C[a].tr == DB.C[b].tr else DB.C[a].tr > DB.C[b].tr)
	inv = {}
	var pick9 := []
	var seen := {}
	for k in all:                      # 같은 인물은 한 부대만 (병졸 · 기본패는 여럿 가능)
		var p: String = DB.person(k) if DB.C[k].tier >= 3 else ""
		if pick9.size() < 9 and (p == "" or not seen.has(p)):
			pick9.append(k)
			if p != "": seen[p] = true
		else:
			give(k)
	board = DB.auto_place(pick9, form)
	var gear := recommend_gear()
	equip = gear[0]
	equip2 = gear[1]


## 강한 순 —— 등급 → 병력(tr) → 전력(pv) → id (같으면 늘 같은 순서)
static func stronger(a: String, b: String) -> bool:
	if DB.C[a].tier != DB.C[b].tier:
		return DB.C[a].tier > DB.C[b].tier
	if DB.C[a].tr != DB.C[b].tr:
		return DB.C[a].tr > DB.C[b].tr
	if DB.C[a].pv != DB.C[b].pv:
		return DB.C[a].pv > DB.C[b].pv
	return a < b


## 11/27 사용자: 편성을 다 못 채우고 전투로 넘어가면 손패에 남은 장수를 강한 순으로 빈 칸에 채운다.
## 사람이 놓은 칸 · 장비는 그대로 —— 빈 칸 수만큼, 같은 인물은 한 부대만(auto_deploy 와 같은 규칙), 자리는 DB.auto_place(병종 선호 · 선봉 먼저)가 빈 칸 안에서 고른다.
## 새로 앉은 장수에게는 가방에 남은 장비(낀 것 빼고)를 강한 순으로 끼운다. 판이 비어 있으면 auto_deploy 몫이라 여기선 하지 않는다. 돌려주는 값 = 채운 칸 수
func fill_empty() -> int:
	if placed() == 0 or inv.is_empty() or not DB.FORM.has(form):
		return 0
	var nslot := mini(9, (DB.FORM[form].slots as Array).size())
	var empty := 0
	for i in nslot:
		if board[i] == null:
			empty += 1
	if empty == 0:
		return 0
	var seen := {}
	for k in board:
		if k != null and DB.C[k].tier >= 3:
			seen[DB.person(k)] = true
	var cand := []
	for k in inv:
		for n in int(inv[k]):
			cand.append(k)
	cand.sort_custom(stronger)
	var pick := []
	for k in cand:
		if pick.size() >= empty:
			break
		var p: String = DB.person(k) if DB.C[k].tier >= 3 else ""
		if p != "" and seen.has(p):
			continue
		pick.append(k)
		if p != "":
			seen[p] = true
	if pick.is_empty():
		return 0
	var out := DB.auto_place(pick, form, board)
	var used := {}
	for j in 9:
		for e in [equip[j], equip2[j]]:
			if e != null:
				used[e] = used.get(e, 0) + 1
	var added := []
	for i in 9:
		if board[i] == null and i < out.size() and out[i] != null:
			take(out[i])
			board[i] = out[i]
			added.append(i)
	added.sort_custom(func(a, b): return stronger(board[a], board[b]))
	for sl in ["weapon", "armor"]:
		for i in added:
			var it = _best_gear(board[i], sl, used)
			if it != null:
				if sl == "armor":
					equip2[i] = it
				else:
					equip[i] = it
				used[it] = used.get(it, 0) + 1
	return added.size()


func clear_board() -> void:
	for i in 9:
		unplace(i)


## 작전 —— 정책 문자열 (Battle tac:<고유기>:<군령>) 과 설명. 셋이 서로 물고 물리게 맞췄다 (11/1 측정, ±5%p)
const TACS := {
	"균형": {"pol": "tac:영리:영리", "d": "고유기는 값어치 있을 때 쓴다"},
	"맹공": {"pol": "tac:즉시:공세", "d": "고유기는 차면 바로 쓴다"},      # 11/9 사용자: 군령은 사라졌다 —— 문구에서 뺌
	"굳히기": {"pol": "tac:위기:수비", "d": "고유기는 꺾일 때까지 아껴 배수진 위력 ×1.6"},
}


## 덱에 맞는 작전 —— 물리(공격 ≥ 지력) 장수가 많으면 맹공, 지략 장수가 많으면 굳히기 (11/1 tests/tac_fit 측정:
## 기병 · 창병 · 궁병 · 도적 덱은 맹공 +4~15%p, 책사 · 모사 · 유생 덱은 맹공 -4~-11 · 굳히기 +2~11%p). [작전, 물리 수, 지략 수]
static func recommend_tac(cards: Array) -> Array:
	var ph := 0
	var it := 0
	for k in cards:
		if k == null or not DB.C.has(k):
			continue
		if DB.PHYS_TAGS.has(DB.C[k].tag):      # 11/6 #15 책략 능력치 통합 —— 성향은 병종으로
			ph += 1
		else:
			it += 1
	var t := "균형"
	if ph >= it + 3:
		t = "맹공"
	elif it >= ph + 3:
		t = "굳히기"
	return [t, ph, it]


func set_tac(t: String) -> void:
	if TACS.has(t):
		tac = t


## 진형을 바꾸면 같은 칸 번호에 그대로 둔다 (원본과 같다)
func set_form(f: String) -> void:
	if DB.FORM.has(f):
		form = f


## 아이템 장착 —— 칸은 아이템이 정한다 (무기 → equip · 갑옷 → equip2). id 가 null 이면 두 칸 다 해제
func set_equip(i: int, id) -> void:
	if i < 0 or i > 8 or board[i] == null:
		return
	if id == null:
		equip[i] = null
		equip2[i] = null
		return
	if not DB.IT.has(id):
		return
	var used := 0
	for j in 9:
		if j != i:
			used += (1 if equip[j] == id else 0) + (1 if equip2[j] == id else 0)
	if can_equip(board[i], id) and bag.get(id, 0) - used > 0:
		if DB.item_slot(id) == "armor":
			equip2[i] = id
		else:
			equip[i] = id


## 한 칸만 해제 —— slot: "weapon" · "armor"
func unequip(i: int, slot) -> void:
	if i < 0 or i > 8:
		return
	if str(slot) == "armor":
		equip2[i] = null
	else:
		equip[i] = null


# ───────── 징집 ─────────

func draws_n() -> int:
	return int(DB.D.DRAWS[td()])


func do_draw() -> Array:
	if drawn:
		return []
	var nd := draws_n() + tk_draw      # 11/15 군략 징병
	tk_draw = 0
	var got := _draw_cards(nd)
	last_draw = got
	drawn = true
	return got


## 11/25 자동 징집 —— 준비 단계가 열리면 누르지 않아도 기본패를 받는다 (온라인: Room._stage("morning") · 혼자 하기: GameScreen.render).
## 이미 받았거나 받을 것이 없으면 [] —— 재접속 · 대행(bot_prepare) · 이어하기와 겹쳐도 한 단계에 한 번
func auto_draw() -> Array:
	if drawn or draws_n() <= 0 or over != null or battle != null:
		return []
	return do_draw()


## 기본패 n 장 —— 난수 한 번에 한 장 (do_draw 와 징병의 바로 받기가 같이 쓴다)
func _draw_cards(n: int) -> Array:
	var got := []
	for i in n:
		var k: String = DB.BASE[rng.randi() % DB.BASE.size()]
		give(k)
		got.append(k)
	return got


func pick_list() -> Array:
	var l: Array
	if day >= 6 and DB.ECON_ON:
		l = DB.DAY7_PICKS[phase]      # 11/7 보급 줄임 (DB.ECON 주석) —— 8일차 이후도 7일차 표
	elif day >= 6:
		l = [{"t": 6, "n": 1}] if phase == 0 else ([{"t": 5, "n": 1}] if phase == 1 else [{"t": 6, "n": 1}, {"t": 4, "n": 2}])
	else:
		l = DB.D.PICKS[day]
	return no_empty_tier(l.map(func(p): return {"t": mini(FREE_TIER_CAP, int(p.t)), "n": int(p.n)}))


## 11/3 일반 등급 삭제 —— 원본 표(PICKS · QUEST_REWARD)의 일반 선택권은 일반 둘 = 고급 하나, 남는 일반 하나 = 기본 둘로 바꾼다
## (고급 = 기본 넷, 예전 일반 ≈ 기본 둘 반)
static func no_empty_tier(l: Array) -> Array:
	var out := []
	for p in l:
		var t := int(p.t)
		var n := int(p.n)
		if DB.PLAY_TIERS.has(t):
			out.append({"t": t, "n": n})
			continue
		if n >= 2:
			out.append({"t": DB.next_tier(t), "n": n / 2})
		if n % 2 == 1:
			out.append({"t": 1, "n": 2})
	var merged := {}
	for p in out:
		merged[p.t] = merged.get(p.t, 0) + p.n
	var keys := merged.keys()
	keys.sort()
	keys.reverse()
	return keys.map(func(t): return {"t": t, "n": merged[t]})


func random_grant() -> Array:
	if granted:
		return []
	var got := []
	for p in DB.D.RANDOM_GRANT[td()]:
		var t := mini(FREE_TIER_CAP, int(p.t))
		var src: Array = pickable(t).filter(func(x): return DB.C[x].tier < 8)
		if src.is_empty():
			continue
		for i in int(p.n):
			var k: String = src[rng.randi() % src.size()]
			give(k)
			got.append(k)
	granted = true
	return got


func grant_list() -> Array:
	return DB.D.RANDOM_GRANT[td()]


# ───────── 진행 ─────────

## 봇 성장 (페이즈마다) —— 11/4 사용자: 대전이 거의 늘 이긴다 → 봇을 더 강하게. 예전 22 + 일차×4 (+저녁 4) 의 약 1.6~1.75배
## (2일차 저녁 봇 약 180 → 약 310 PV, 7일차 끝 약 890 → 약 1,570 PV, 실력 계수 평균 1.27 기준). 서버(room.gd)도 이것을 쓴다
static func bot_pv_gain(d: int, p: int) -> float:
	return (24 + d * 4.7 + (4 if p == 2 else 0)) * BOT_LATE[clampi(d, 0, 6)]      # 11/6 밸런스: 자동 진행 기준 2일차 대전 승률 13% · 3일차 0% → 약 0.85배


## 11/7 4일차부터 보급을 줄인 만큼 봇 성장도 줄인다 —— 일차 끝 봇 PV 가 예전의 0.94 · 0.86 · 0.80 · 0.78 배
## (자동 진행 편성 PV 가 새 보급에서 예전의 0.95 · 0.86 · 0.77 · 0.77 배, tests/supply_check --econ=new)
## 11/9 사용자: 봇 대전도 너무 쉽다 —— tests/replay_log(11/8 사람 기록, k=8)로 일차마다 봇 PV / 내 편성 PV 를 0.9 ~ 1.15 에 맞춘다.
##   대전 승률 1~7일 71 · 63 · 58 · 79 · 54 · 71 · 81% (예전 값 78 · 14 · 14 · 11 · 14 · 56 · 46% —— 그때는 되살리기가 1-1 에서 어긋나 장비 없는 덱)
## 11/9 2차 사용자: 봇 대전도 여전히 쉽다 —— 일차별 값을 올려 4 · 5일차 이후 봇 덱이 전설 8~9 · 초월 1~2 (예전 전설 7~8 · 기본 아래 칸 1~2). 봇은 토벌 때마다 PV ×0.94(run.gd finish_battle)라 값이 누적된다
##   diff_probe 대역 대전 승률 예전 55 · 50 · 67 · 77 · 52 · 65 · 50% → 55~63 · 50~63 · 65~73 · 55~60 · 35~42 · 55~65 · 35~42% (판 수 적어 ±10%p), 토너먼트 우승 33 → 28%
## 11/9 첫 유저 기록(user_log_1109, 우승 · 대전 승률 2일차 이후 83~100% · 봇 최고 PV / 내 PV 가 0.65 → 0.35 로 내려앉음): 사용자 "지더라도 올려라".
##   replay_log --orig=now 로 그날 끝 봇 최고 PV / 기록의 내 PV 0.94 · 0.79 · 0.66 · 0.56 · 0.52 · 0.50 · 0.48 (예전 0.93 · 0.65 · 0.59 · 0.53 · 0.37 · 0.39 · 0.35),
##   그 사람 덱의 대전 승률 50 · 38 · 58 · 46 · 50 · 17 · 13% (예전 50 · 58 · 71 · 83 · 100 · 100 · 100%), 토너먼트 우승 100% → 0%.
##   6~7일차 · 토너먼트가 급락하는 건 봇 덱에 초월이 들어오는 계단(봇 PV ×1.08 ×1.3 이 약 700 을 넘으면) —— 초월 한 칸 값의 문제, 마지막 밸런스 때
## 11/10 진행 밸런스(작업현황 70): 대전 승률 목표 1~2일 55~70 · 5~7일 40~60, 일차별로 매끄럽게. replay_log(user_1109) 승 47 · 58 · 56 · 83 · 81 · 72 · 38% → 69 · 51 · 79 · 68 · 60 · 58 · 44% (k=24)
##   일차 끝 봇 최고 PV 116 · 210 · 309 · 388 · 471 · 546 · 590 → 97 · 198 · 297 · 429 · 542 · 597 · 602 (내 PV 비 .80 .75 .64 .62 .60 .54 .47). 값은 `1.4(첫날 0 에서 시작) 뒤로 0.85 ~ 1.17 사이의 낮은 언덕`, 7일차는 사람 덱이 더 안 자라는 구간이라 일부러 낮게 — 토너먼트는 별도 배율(TOUR_BOT_MUL)
static var BOT_LATE := [1.4, 0.85, 1.05, 1.1, 1.17, 0.85, 0.6]


func _bot_pv_gain(d: int, p: int) -> float:
	return bot_pv_gain(d, p)


## 봇 등용 소식 —— 실제로 군세에 든 최고 등급이 올라갔을 때만 (11/12 군세가 유지되므로 그 군세의 가장 높은 장수가 소식의 주인공)
func bot_news() -> Array:
	var out := []
	for b in alive_bots():
		var hit := bot_top_card(b)
		if hit == "":
			continue
		var top: int = DB.C[hit].tier
		if top < 6 or top <= int(b.top):
			continue
		b.top = top
		out.append({"who": b.name, "unit": hit})
	return out


## 군세에서 가장 높은 등급의 카드 (같으면 앞 칸) —— 군세가 없으면 ""
static func bot_top_card(b: Dictionary) -> String:
	var army: Array = b.get("army", [])
	var best := ""
	var bt := 0
	for k in army:
		if DB.C.has(k) and int(DB.C[k].tier) > bt:
			bt = int(DB.C[k].tier)
			best = str(k)
	return best


func advance() -> void:
	grant_held()
	# 11/9 사용자: 기본 징집을 못 했어도 사라지지 않아야 한다 —— 페이즈를 넘길 때 안 뽑은 공짜 징집은 그 자리에서 뽑아 준다
	if not drawn and draws_n() > 0 and not legacy_rewards:
		do_draw()
		toasts.append(["안 뽑은 기본 징집 %d장을 받았습니다" % last_draw.size(), "gain"])
	# 11/12 (작업현황 94): 선택권 · 배급도 같다 —— 페이즈를 넘길 때 안 받은 것은 아래에서 flag 가 지워져 통째로 사라졌다 (징집만 받아 줬다)
	# 온라인은 서버(Room._fill)가 단계 끝에 같은 것을 하므로 겹치지 않는다. 혼자 하기에서 선택권 타일 · 배급 타일을 안 누르고 넘긴 경우
	if not legacy_rewards:
		if not picked and not pick_list().is_empty():
			var tk_before := ticket_left()
			var inv_before := _card_count()
			begin_picks("phase")
			toasts.append(["안 받은 선택권을 받았습니다 —— 선택권 +%d%s" % [ticket_left() - tk_before, (" · 전설 %d장" % (_card_count() - inv_before)) if _card_count() > inv_before else ""], "gain"])
		if not granted and not grant_list().is_empty():
			var got := random_grant()
			if not got.is_empty():
				toasts.append(["안 받은 배급 %d장을 받았습니다" % got.size(), "gain"])
	drawn = false      # 11/25 하루 끝(tk_day_end)에 안 고른 연구가 「징병」이면 지난 단계에 바로 받지 않고 다음 (자동) 징집에 더한다 (_tk_econ)
	phase += 1
	if phase > 2:
		phase = 0
		day += 1
		tk_day_end()      # 11/15 하루가 끝났다 —— 군략 3택1 (서버도 같은 길: Room._advance → advance)
	drawn = false
	picked = false
	granted = false
	quest_done = false
	quest_hard = false
	grain += GRAIN_PER_PHASE      # 11/13 군량을 페이즈마다 지급
	pvp_done = false
	last_result = null
	last_draw = []
	last_spoil = null
	# 11/12 사용자(최후 1인): 7일차가 끝나도 판은 이어진다 —— 마지막 한 세력이 남을 때까지 (예전: 8일째 아침에 「일주일을 살아남았다」 승리)
	if hp <= 0 and not dev_immortal and not dev_keep_me:      # 11/9 민심이 바닥났으면 (finish_battle 에서 이미 끝났어야 한다)
		over = {"win": false, "msg": "민심이 바닥났다 —— 세력이 멸망했다", "rank": 1 + alive_bots().size(), "of": 1 + bots.size()}
		if not mp:
			return
		# 11/12 (작업현황 94): 여럿이 하는 판은 이어서 아이템 보급을 준다 —— 점검 방은 멸망하지 않아(Room 이 over 를 지운다) 민심이 0 인 채로 계속 가는데,
		# 여기서 돌아가 버리면 그 뒤로 매 아침 아이템 보급(gain_item)이 사라졌다. 실제 방은 곧 멸망 처리라 한 개 더 받아도 보이지 않는다
	gain_item()
	if mp:
		return
	for b in alive_bots():      # 11/12 멸망한 봇은 자라지 않는다
		var growth: float = _bot_pv_gain(day, phase) * b.skill * rng.randf_range(0.9, 1.1)
		if not b.get("material", false):
			b.pv += growth
		bot_grow(b, int(rng.seed), phase_idx())      # 11/12 PV 가 오른 만큼 군세도 (필요한 칸만) 자란다
	for n in bot_news():
		news_seq += 1
		n["id"] = news_seq
		n["when"] = when_text()
		news.push_front(n)
		toasts.append(["%s %s 등용했습니다" % [Battle.ga(str(n.who)), Battle.eul(DB.C[n.unit].name)], "news"])
	news = news.slice(0, 12)


## 소식의 시점 글 —— "3일차 오전" (혼자 하기의 DAY 번호 · 오전 / 오후 / 저녁). 온라인은 서버(Room.when_text)가 단계 이름으로 적는다
func when_text() -> String:
	return "%d일차 %s" % [day + 1, PHASE_N[phase]]


## 옛 최종 토너먼트 페이즈 —— 11/12 최후 1인 규칙으로 없어졌다 (점검 코드가 부르므로 늘 거짓으로 남긴다)
func is_tour_phase() -> bool:
	return false


func can_next() -> bool:
	return over == null and battle == null and quest_done and pvp_done


# ───────── 전투 —— 시작에 재료를 적고, 끝에 보상 ─────────

func _my_side() -> Dictionary:
	return {"cards": board.duplicate(), "form": form, "morale": my_morale(), "equip": gear_pairs(), "tac": tac, "plan": tac_load(), "kit": kit_side()}


func _bot_side(pv: float, style: String) -> Dictionary:
	return bot_side(pv * BOT_PV_MUL * (MYTH_BOT_PV if myth_on_board() else 1.0), style, phase_idx(), rng)


## 11/12 사용자(작업현황 94): 봇 대전 편성은 그 봇의 군세(b.army) —— 전투마다 새로 뽑지 않는다. extra = 이번 전투만의 PV 배율(토너먼트 라운드 배율 등, 1.0 이면 군세 그대로)
func _bot_side_of(b: Dictionary, extra := 1.0) -> Dictionary:
	return bot_side_of(b, int(rng.seed), phase_idx(), extra * (MYTH_BOT_PV if myth_on_board() else 1.0))


## 봇 · 토벌 적 군세 —— 11/2 사용자: 너무 허접하다 → 장비를 끼우고(그 때 보급 등급으로, 사람보다 조금 많이) 덱에 맞는 작전을 쓴다
const BOT_PV_MUL := 1.08
const QUEST_PV_MUL := 1.05      # 11/6 밸런스: 3일차 토벌 병력비 0.43 → 1.2 에서 내림
## 11/9 사용자: 첫날 아침 봇 대전은 늘 조합 안 된 1등급 병사뿐이었다 —— 봇 PV 가 0 에서 시작해서. 첫 대전만 바닥을 둔다 (약 9칸 중 4칸이 3등급, 이후는 성장 그대로)
const BOT_OPEN_PV := 32.0
static func bot_side(pv: float, style: String, p_idx: int, r: RandomNumberGenerator) -> Dictionary:
	if p_idx <= 0:
		pv = maxf(pv, BOT_OPEN_PV)
	var eb := DB.gen_board(pv, style, r)
	var cards := DB.auto_place(eb.cards, eb.form)
	return {"cards": cards, "form": eb.form, "morale": 100, "equip": bot_equip(cards, p_idx, r), "tac": recommend_tac(cards)[0],
		"plan": bot_plan_load(cards, p_idx, DB.mix_seed(p_idx, int(pv), 17), DB.mix_seed(int(pv), 0, 19))}


## 봇의 표준 PV (대전 전투 기준) —— 봇 전력 × BOT_PV_MUL, 첫 페이즈만 바닥(BOT_OPEN_PV)
static func bot_std_pv(b: Dictionary, p_idx: int, extra := 1.0) -> float:
	var pv: float = float(b.pv) * BOT_PV_MUL * extra
	if p_idx <= 0:
		pv = maxf(pv, BOT_OPEN_PV)
	return pv


## 봇의 군세 씨앗 —— 방 · 판의 씨앗(base)과 봇 이름으로 한 번 정해 b.aseed 에 둔다 (31비트 —— JSON 을 오가도 안 깨진다)
static func bot_aseed(b: Dictionary, base: int) -> int:
	if not b.has("aseed"):
		b["aseed"] = DB.mix_seed(base, str(b.get("name", "")).hash(), 11)
	return int(b.aseed)


## 11/12 군세를 표준 PV 에 맞춘다 (저장) —— 비었으면 처음 만들고, 아니면 필요한 칸만 바꾼다 (DB.army_fit). 난수 · 전역 상태 없음
static func bot_grow(b: Dictionary, base: int, p_idx: int) -> void:
	var sd := bot_aseed(b, base)
	if b.get("material", false):
		_bot_material_grow(b, sd, p_idx)
		return
	b["army"] = DB.army_fit(b.get("army", []), bot_std_pv(b, p_idx), str(b.get("style", "균형")), sd)

## 플레이어와 같은 보급표, 선택권과 조합 비용을 쓰는 유저봇의 개인 장부.
static func _bot_material_grow(b: Dictionary, seed_value: int, p_idx: int) -> void:
	if int(b.get("forge_phase", -1)) >= p_idx:
		return
	var r := Run.new()
	var next_phase := 0
	if b.has("forge_state"):
		r.from_dict(b.forge_state)
		next_phase = int(b.forge_phase) + 1
	else:
		r.new_game(seed_value, false)
		r.mp = true
		r.form = DB.STYLE_FORM[str(b.get("style", "균형"))]
		r.uniq_deck = b.get("uniq_deck", []).duplicate()      # 11/27 방이 나눠 준 유니크 순서 (Room.deal_uniques —— 사람 몫과 겹치지 않는 남은 것에서)
		r.uniq_avoid = b.get("uniq_avoid", []).duplicate()
		if b.get("army", []).size() == 9:
			# 기존 저장은 편성된 9장을 자산으로 이어받는다.
			r.board = b.army.duplicate()
			r.inv.clear()
			r.myth_made = r.board.any(func(k): return DB.C.has(k) and DB.C[k].tier >= 8)
			next_phase = p_idx
			r.day = p_idx / 3
			r.phase = p_idx % 3
	r.sell_on = bool(b.get("forge_sell", r.sell_on))
	r.locked = b.get("forge_locks", {}).duplicate()
	for p in range(next_phase, p_idx + 1):
		if p > next_phase or b.has("forge_state"):
			r._bot_material_rewards()
			r.advance()
		if r.sell_on and r.phase == 2:
			# 11/25 사용자 "유저 기록을 토대로 유저봇 강화" —— 1.2k~1.2m 온라인 기록의 사람 하루 평균 구매: 기본 랜덤권 0 · 5.7 · 0 · 0.8 · 4.2 · 5.5 · 2장,
			# 5일차부터 남는 군량으로 전설 랜덤권 · 6일차부터 10연 뽑기(사람 5 · 6일차 하루 1 · 2번). 군량이 모자라면 buy · gacha 가 거절한다
			var base_buys: Array = [0, 6, 0, 1, 4, 6, 2] if bot_human_econ else [0, 1, 1, 3, 2, 1, 1]
			for i in base_buys[r.td()]:
				r.buy(1)
			if bot_human_econ and r.td() >= 4:
				r.buy(5)
			if bot_human_econ and r.td() >= 5:
				r.gacha(GACHA_TEN)
		r.bot_prepare(true, true)
	b["forge_phase"] = p_idx
	b["forge_state"] = r.to_dict()
	b["army"] = r.board.duplicate()
	b["pv"] = float(r.my_pv())

const BOT_QUEST_WIN := 0.85      # 유저봇 장부의 토벌 승률 · 이긴 판 중 험지 돌파 비율 (사람 온라인 기록)
const BOT_HARD_WIN := 0.65
static var bot_human_econ := true      # 점검용 —— 끄면 11/25 이전 유저봇 장부(전리품 · 험지 보상 없음, 옛 구매표) (tests/bot_fit --old=1)

func _bot_material_rewards() -> void:
	var d := clampi(day, 0, LAST_TABLE_DAY)
	# 오전·오후·저녁 각각 대전 보상이 있고, 1~3일차에는 같은 단계에 토벌도 있다.
	for i in int(DB.D.PVP_BASE.win):
		give(DB.BASE[rng.randi() % DB.BASE.size()])
	add_ticket(4 if day >= 3 else 3, 1, true)
	merit += MERIT_PVP + MERIT_QUEST_WIN      # 12/4 전공 —— 사람 온라인 기록은 단계마다 +3 (대전 2 + 토벌 승리 1). 난수를 쓰지 않아 뒤 보상 순서는 그대로
	if pvp_quest_equiv():
		_pvp_quest_reward({})
	else:
		for reward in no_empty_tier(DB.D.QUEST_REWARD[d]):
			add_ticket(int(reward.t), int(reward.n), true)
		var bonus := quest_bonus({}, day, true)
		for i in int(DB.D.QUEST_BASE[d]) + int(bonus.base):
			give(DB.BASE[rng.randi() % DB.BASE.size()])
		if int(bonus.ticket) > 0:
			add_ticket(mini(quest_top_tier(day), QUEST_BONUS_TICKET_TIER), 1, true)
		# 11/25 사용자 "유저 기록을 토대로 유저봇 강화": 사람은 토벌을 이기면 전리품 장비 한 점, 험지를 골라 이기면 한 등급 높은 선택권을 받는데 봇 장부엔 없었다
		# (1.2k~1.2m 기록 87판: 토벌 승률 85% · 이긴 판의 65% 가 험지 돌파). 장비를 낀 칸이 사람 2~4일차 4.3 · 5.9 · 6.9 에 봇 2.8 · 3.3 · 4.5 였다
		if bot_human_econ and rng.randf() < BOT_QUEST_WIN:
			gain_item_grade(quest_loot_grade())
			if rng.randf() < BOT_HARD_WIN:
				add_ticket(quest_hard_tier(), 1, true)


## 봇 한 명의 대전 편성 —— 군세(b.army)를 표준 PV 에 맞추고(저장), extra != 1 이면 이번 전투만 그 PV 로 한 번 더 맞춘 복사본을 쓴다 (저장하지 않음 ·
## 같은 입력이면 같은 카드). 장비는 (봇 · 페이즈)마다 정해진 씨앗으로 —— 같은 페이즈에 몇 번 싸워도 같고, 페이즈가 바뀌면 새 보급표로 다시 낀다
static func bot_side_of(b: Dictionary, base: int, p_idx: int, extra := 1.0) -> Dictionary:
	bot_grow(b, base, p_idx)
	if b.has("forge_state"):
		var state: Dictionary = b.forge_state
		var gear := []
		for i in state.board.size():
			var weapon = state.equip[i]
			var armor = state.equip2[i]
			gear.append([weapon, armor] if weapon != null or armor != null else null)
		var bkit := {}      # 12/4 유저봇 장부의 키트 강화 (전공 —— bot_kit_spend). 편성한 장수 것만
		var skit := Kit.norm(state.get("kit", {}))
		for k in state.board:
			if k != null and skit.has(str(k)):
				bkit[str(k)] = skit[str(k)]
		return {"cards": state.board.duplicate(), "form": state.form, "morale": 100, "equip": gear,
			"tac": recommend_tac(state.board)[0], "plan": Tac.payload(state.tk_plan, state.tk_hand, state.tk_perm) if tac_on else Tac.payload([], {}, state.tk_perm), "kit": bkit}
	var sd := bot_aseed(b, base)
	var style := str(b.get("style", "균형"))
	var army: Array = b.army
	if not is_equal_approx(extra, 1.0):
		army = DB.army_fit(army, bot_std_pv(b, p_idx, extra), style, sd)
	var cards := DB.auto_place(army, DB.STYLE_FORM[style])
	var er := RandomNumberGenerator.new()
	er.seed = DB.mix_seed(sd, p_idx, 7)
	return {"cards": cards, "form": DB.STYLE_FORM[style], "morale": 100, "equip": bot_equip(cards, p_idx, er), "tac": recommend_tac(cards)[0],
		"plan": bot_plan_load(cards, p_idx, DB.mix_seed(sd, p_idx, 13), DB.mix_seed(sd, 0, 19))}      # 11/15 군략 —— 손패는 봇마다 한 씨앗(날이 갈수록 같은 순서로 는다) · 계획은 (봇 · 페이즈) 씨앗


## 높은 등급 장수부터 (보급 수 + 2)명까지, 그 때의 보급 등급표로 병종이 맞는 장비를 끼운다.
## 11/13 사용자: 봇도 아이템 두 칸을 쓴다 —— 고른 장수마다 무기 · 갑옷을 따로 굴려 [무기, 갑옷] (Battle._gear 가 푼다)
static func bot_equip(cards: Array, p_idx: int, r: RandomNumberGenerator) -> Array:
	var eq := []
	eq.resize(cards.size())
	var tbl: Dictionary = {}
	for d in DB.D.DROP:
		if p_idx <= int(d.upto):
			tbl = d.w
			break
	var slots := []
	for i in cards.size():
		if cards[i] != null and innate_item(cards[i]) == null:
			slots.append(i)
	slots.sort_custom(func(a, b): return DB.C[cards[a]].tier > DB.C[cards[b]].tier)
	var n := mini(slots.size(), p_idx + 2)
	for j in n:
		var i: int = slots[j]
		var tag: String = DB.C[cards[i]].tag
		var pair := [null, null]
		for si in 2:
			var sl: String = ["weapon", "armor"][si]
			var tot := 0.0
			for g in tbl:
				tot += tbl[g]
			var x := r.randf() * tot
			var grade := "일반"
			for g in tbl:
				x -= tbl[g]
				if x <= 0:
					grade = g
					break
			var cand: Array = DB.IT.keys().filter(func(k): return DB.IT[k].grade == grade and DB.IT[k].tag == tag and DB.IT[k].use != "myth" and DB.item_slot(k) == sl)
			if not cand.is_empty():
				pair[si] = cand[r.randi() % cand.size()]
		if pair[0] != null or pair[1] != null:
			eq[i] = pair
	return eq


## 토벌 고정 편성 (황건적 소탕, 11/2) —— 없으면 null (예전처럼 PV 로 무작위)
func quest_roster():
	if DB.QUEST_ROSTERS.is_empty():
		return null
	return DB.QUEST_ROSTERS[td()][phase]


## 11/3 수입을 약 70% 로 줄이며 (DB.ECON) 토벌 황건 편성은 예전 수입에 맞춘 그대로라 —— 적 사기로 낮춘다 (사기는 모든 능력치에, 70 → 0.88배)
## 11/10 진행 밸런스(작업현황 70): 5일차 사기 0.62 → 0.92 —— 병력 ×3 에만 기대던 5일차 혹을 사기로 나눠 진다 (docs/밸런스_1110_진행.md)
static var QUEST_MORALE := [0.8, 0.68, 0.62, 0.7, 1.05, 0.7, 0.65]      # 11/25 5일차 0.92 → 1.05 (병력 3.0 → 1.1 로 낮춘 몫)
## 11/6 밸런스: 토벌 고정 편성 병력 배율 —— 3일차부터 병력이 두 배 넘게 뛰어(자동 진행 병력비 0.44, 승률 18%) 일차마다 줄인다
## 11/7 4일차부터 보급을 줄인 만큼(편성 PV 0.95 · 0.86 · 0.77 · 0.77 배) 4~7일차를 낮춘다 —— 예전 0.5 · 0.52 · 0.55 · 0.6
## 11/9 사용자: 토벌이 여전히 너무 쉽다 —— 적이 황건 잡병으로 바뀐 뒤 tests/replay_log(11/8 사람 기록, 1-2 까지 되살린 덱)로 다시:
##   남은 병력 첫 토벌 35% · 1~7일 60 · 52 · 62 · 41 · 52 · 54 · 50% (기준 첫 토벌 30~60 · 그 뒤 40~65), 병사 최대 8.4천
## 11/9 첫 유저 기록: 5~7일차 토벌이 내 병력 87~98% 남기고 끝난다(적 7등급 부대 병력 2,820 vs 내 7등급 48,551). 병력 ×8 · 사기 ×2.5 로도 71% 남음 —— 배율 자체를 1 근처로.
##   replay_log --orig=now --qtr 로 그 사람 덱 기준 토벌 승 · 남은 병력: 첫 토벌 100 · 60% / 1~7일 100 · 45% · 65 · 40 · 60 · 25 · 55 · 40 · 50 · 35 · 50 · 40 · 50 · 40% 어림 (예전 2일차 이후 75 · 46 → 100 · 96%)
##   0.6 → 0.9 사이에서 승률이 90% → 10% 로 꺾인다 (6 · 7일차) —— 병력이 같아지면 적 7등급 아홉이 내 전설을 녹인다
## 11/10 진행 밸런스: [0.25, 0.85, 1.1, 1.3, 3.0, 0.75, 0.42] → 아래. replay_log(user_1109) 토벌 남은 병력 첫 토벌 62 · 1~7일 67 · 46 · 46 · 47 · 61 · 53 · 26% → 38 · 43 · 47 · 41 · 41 · 45 · 47 · 35%.
##   원 병력(DB 편성 ÷ TR)은 일차마다 오르는 매끈한 곡선(약 5천 · 1.7만 · 6만 · 10만 · 15만 · 30만 · 42만)이라 TR 이 들쭉날쭉한 것은 등급별 병력 · 능력치 척도 차이를 메우는 값 —— 5일차 3.0 은 5~6등급 우두머리 · 잡병이 사람의 6~7등급 장비 덱에 병력만으로 맞서야 해서(사기를 올려 부담을 나눔)
## 11/25 사용자: "5일차 토벌 병력이 백만이 넘는 경우가 있다 · 6일차에 다시 내려온다" —— 원인: 5일차(day 4)만 3.0 이고 그 앞뒤가 1.5 · 0.85 · 0.34 라 적 병력이 74만~109만 → 34만~41만 → 24만~25만 (6일차 뒤에는 0.34 로 도로 쪽 빠졌다).
##   병력비(내 병력 ÷ 적)가 3~5일차 0.3 ~ 1.0 으로 일차마다 들쭉날쭉 —— 병력만 보면 5일차에 갑자기 솟는 비단조. 일차 · 시점이 오를수록 적 병력이 매끄럽게 오르게 다듬는다
##   (적 병력 어림: 4일차 20~21만 → 5일차 27~40만 → 6일차 40~48만 → 7일차 49~52만). 5일차는 병력이 줄어든 만큼 사기(QUEST_MORALE)로 보탠다
static var QUEST_TR := [0.55, 0.85, 1.1, 1.5, 1.1, 1.0, 0.7]
## 11/9 2차: 잡병을 질로 올리면서(DROP · FLOOR) 총 병력이 늘지 않게 3~7일차를 낮춤 (적 병력 총합이 예전의 +10% 안).
##   diff_probe 대역(자동 진행 편성 PV × 일차별 사람 배율)으로 토벌 남은 병력 첫 토벌 21% · 1~7일 51 · 37 · 40 · 31 · 43 · 44 · 33% (예전 대역 68 · 53 · 57 · 46 · 47 · 45 · 40)
## 11/7 사용자: 황건적은 물량이 많았다 —— 진형이 4행 5열(20칸)로 늘어난 만큼 토벌 적은 우두머리 9부대 + 잡병 부대로 몰려온다.
## 잡병은 우두머리 편성의 가장 낮은 등급보다 두 등급 아래 (DB.horde_rabble) —— 내 장수가 쓸어 버리는 맛. 일차마다 늘어 4일차부터 20칸을 다 채운다
## (자동 진행 12판: 7 · 9 부대였을 때 2 · 3일차 토벌 승이 28/36 → 22/36 · 12/33 → 8/30 으로 떨어져 5 · 7 로)
static var QUEST_HORDE := [5, 5, 7, 11, 11, 11, 11]
## 11/9 사용자: 후반에도 낮은 등급 잡병이 20칸 중 11칸을 채워 의미 없이 쓸려 나간다 (잡병 병력이 적 전체의 4~9%) ——
## 잡병 등급 = 우두머리 가장 낮은 등급 − DROP, 단 일차별 FLOOR 아래로는 안 내려간다 (DB.horde_rabble). 일차가 오를수록 3 → 5 등급 황건 · 황천 정예
static var QUEST_RABBLE_DROP := [1, 1, 1, 1, 1, 1, 1]
static var QUEST_RABBLE_FLOOR := [2, 3, 4, 4, 5, 5, 5]      # 11/9 첫 유저 기록: 5일차 토벌은 병력 ×2.4 로도 내 병력 65~84% 남음(적 4~6등급이 내 7~8등급을 못 깎는다) —— 잡병 바닥을 5로
static var horde_enabled := true      # 점검용 —— 끄면 예전 9부대
func quest_horde_n() -> int:
	return int(QUEST_HORDE[clampi(day, 0, 6)]) if horde_enabled else 0


func quest_morale_mul() -> float:
	return float(QUEST_MORALE[clampi(day, 0, 6)]) if DB.ECON_ON else 1.0      # 11/4 사용자: 토벌은 내 패와 상관없이 고정


## 11/4 사용자: 신화를 만들면 대전이 너무 쉬워진다 —— 신화가 편성에 있으면 대전 봇 PV 를 올린다 (토벌은 고정)
const MYTH_BOT_PV := 1.3

func myth_on_board() -> bool:
	return board.any(func(k): return k != null and DB.C[k].tier >= 8)


func quest_name() -> String:
	var q = quest_roster()
	return q.name if q != null else DB.D.QUESTS[td()][phase]


## 11/12 사용자: 험지 토벌 —— 아침에 「보통 / 험지」를 고른다. 험지는 적 병력 · 사기가 오르고, 이기면 선택권을 한 장 더 준다 (quest_hard_tier —— 11/13 한 등급 낮은 것으로)
## (지면 민심은 보통 토벌과 같은 식 —— 적이 더 남으니 더 깎인다). 수치는 아직 측정 전 (사용자: 밸런스 체크 없이 먼저 진행)
static var QUEST_HARD_TR := 1.5          # 적 병력 배율 (QUEST_TR 에 곱한다)
static var QUEST_HARD_MORALE := 1.15     # 적 사기 배율


## 지금 토벌 난이도를 고를 수 있나 —— 이번 페이즈 토벌이 아직 남았고(온라인은 토벌이 있는 일차만) 전투 중이 아닐 때
func quest_open() -> bool:
	return over == null and battle == null and not quest_done and not is_tour_phase() and (not mp or (quest_on and online_noon(day)))


func set_quest_hard(on) -> bool:
	if not quest_open():
		return false
	quest_hard = bool(on)
	return true


## 험지 토벌 보상 선택권 등급 —— 11/13 사용자: "험지 보상은 험지가 아닌 보상보다 약간만 좋아야 한다 · 전설 랜덤권이 확정으로 나오면 안 된다".
## 그날 토벌 선택권 최고 등급보다 한 등급 낮은 것 한 장 (고급 ~ 희귀). 예전: 최고 등급 + 1 (전설 랜덤권이 확정으로 나왔다)
const QUEST_HARD_TIER_MIN := 3
const QUEST_HARD_TIER_MAX := 4
func quest_hard_tier() -> int:
	return clampi(quest_top_tier(day) - 1, QUEST_HARD_TIER_MIN, QUEST_HARD_TIER_MAX)


## 「전설 랜덤권」 · 「희귀 랜덤권」 (전투 보상이라 희귀 이상은 랜덤권)
func quest_hard_reward_text() -> String:
	var t := quest_hard_tier()
	return "%s %s" % [DB.TIER[t].n, ticket_noun(t, true)]


func quest_pv() -> int:
	var q = quest_roster()
	return int(q.pv) if q != null else int(DB.D.QPV[td()][phase] * QUEST_PV_MUL)


## 11/19 사용자: 토벌은 고정 난이도로 두고 온라인 기록으로 값을 맞춘다 —— 온라인(mp) 토벌의 날짜 · 시간대별 적 병력 배율 (QUEST_TR 에 곱한다, 험지는 그 위에)
## tests/quest_fit (온라인 기록 토벌 266판 —— 그때 플레이어 덱으로 다시 싸움). 목표: 보통 덱의 일반 토벌 승률 약 80% 를 매 시점 고르게
##   실제 승률 월 57 · 82 · 84 / 화 76 · 91 · 89 / 수 86 · 80 · 94% —— 첫날 아침 낭떠러지 · 화요일 거저
##   월 아침 ×0.55 (재현 47 → 약 76%) · 월 저녁 ×1.15 · 화 아침 ×0.8 · 화 낮 ×1.3 · 수 저녁 ×1.2. 화 저녁은 배율에 반응이 없어 그대로
const QUEST_PH_TR_ONLINE := [[0.55, 1.0, 1.15], [0.8, 1.3, 1.0], [1.0, 1.0, 1.2]]

func start_quest() -> Dictionary:
	var pv := quest_pv()
	var q = quest_roster()
	var foe: Dictionary
	if q != null:
		# 정해진 황건 편성 —— 장비 없이, 덱에 맞는 작전 (11/2 사용자: 토벌이 너무 어려워졌다)
		var cards := DB.auto_place(q.cards, q.form)
		var eq: Array = q.get("equip", [])
		var form: String = q.form
		var hn := quest_horde_n()
		if hn > 0 and DB.FORM.has(DB.HORDE_PFX + form):
			cards.append_array(DB.horde_rabble(q.cards, hn, rng, int(QUEST_RABBLE_DROP[clampi(day, 0, 6)]), int(QUEST_RABBLE_FLOOR[clampi(day, 0, 6)])))      # 대군 진형 9 번 칸부터 —— 우두머리 자리는 그대로
			form = DB.HORDE_PFX + form
			if not eq.is_empty():
				eq = eq.duplicate()
				eq.resize(cards.size())
		foe = {"cards": cards, "form": form, "morale": int(int(q.get("morale", 100)) * quest_morale_mul()),
			"equip": eq, "tac": recommend_tac(cards)[0], "tr_mul": float(QUEST_TR[clampi(day, 0, 6)])}      # 장비는 맞출 때 auto_place 자리 그대로 (같은 순서라 자리가 같다)
	else:
		var styles := ["물리", "지략", "균형"]
		foe = _bot_side(pv, styles[rng.randi() % 3])
	if mp and day < QUEST_PH_TR_ONLINE.size():      # 11/19 온라인 토벌 시점별 병력 보정 (고정 난이도 그대로)
		foe["tr_mul"] = float(foe.get("tr_mul", 1.0)) * float(QUEST_PH_TR_ONLINE[day][phase])
	foe["plan"] = quest_load() if tac_on else {}      # 11/15 토벌 우두머리의 그날 고정 계획 (전투 탭에 미리 보인다)
	foe["trait"] = DB.quest_trait(day)      # 11/8 토벌 우두머리 성질 (docs/역할_재설계_1108.md 7.3) · 11/19 총대장 · 행동 성질 (7일차 뒤로도 날마다 바뀐다)
	if quest_hard:      # 11/12 험지 토벌 —— 적 병력 · 사기 배율
		foe["tr_mul"] = float(foe.get("tr_mul", 1.0)) * QUEST_HARD_TR
		foe["morale"] = int(round(float(foe.morale) * QUEST_HARD_MORALE))
	battle = {"kind": "quest", "a": _my_side(), "b": foe, "seed": rng.randi() % 1000000,
		"title": "토벌 · %s%s" % [quest_name(), " (험지)" if quest_hard else ""], "foe": quest_name(), "pv": pv, "inputs": []}
	if quest_hard:
		battle["hard"] = true
	return battle


## 12/3 사용자: "토벌 없이도 보상은 똑같이 받아야함" —— 「토벌 없음」 방에서 토벌이 끝나던 시점에 부른다.
## 보통 토벌을 이긴 것과 똑같이 정산한다 (_finish_battle 의 quest 길 그대로: 토벌 선택권 · 기본패 · 온라인 고정 보너스 · 전리품 장비 · 전공 · 기인 승리 효과).
## 12/3 사용자 "험지 돌파도 넣어줘": 험지 돌파 보상은 보통 승리 보상 위에 '추가'되는 구조라(_finish_battle 의 bt.hard) 험지 돌파 승리로 정산한다 —— 둘 다 받는다.
## 전투가 없으니 약탈 군량(군략)은 없다. 온라인이면 finish_battle 이 held 로 옮겨 다음 아침에 준다 (진짜 토벌과 같은 때)
func quest_auto_win() -> void:
	if quest_done or over != null or battle != null:
		return
	quest_hard = false
	battle = {"kind": "quest", "a": {}, "b": {}, "seed": 0, "title": "토벌 · %s (토벌 없음 —— 승리 처리)" % quest_name(), "foe": quest_name(), "pv": 0, "inputs": [], "auto": true, "hard": true}
	finish_battle({"win": true, "draw": false, "left": 0, "eLeft": 0, "turns": 0, "mvp": null, "roster": []})
	if last_spoil != null:
		last_spoil["auto"] = true


func start_pvp() -> Dictionary:
	var alive := alive_bots()      # 11/12 최후 1인 —— 남은 세력끼리만 (멸망한 봇은 상대가 되지 않는다)
	var b: Dictionary = alive[rng.randi() % alive.size()] if not alive.is_empty() else bots[0]
	var bi := bots.find(b)
	battle = {"kind": "pvp", "a": _my_side(), "b": _bot_side_of(b), "seed": rng.randi() % 1000000,
		"title": "대전 · %s" % b.name, "foe": b.name, "bot": bi, "inputs": []}
	return battle


## 정책 —— 각 진영이 고른 작전 (없으면 영리). foe_ai 가 있으면 적은 그것 (11/2 부터 토벌 적도 작전을 쓴다)
static func policy_for(bt: Dictionary) -> Dictionary:
	if bt.has("pol"):
		return bt.pol
	var p := {"A": side_pol(bt.a), "B": bt.get("foe_ai", side_pol(bt.b))}
	var pa = bt.a.get("plan", {})
	var pb = bt.b.get("plan", {})
	if not Tac.empty_load(pa) or not Tac.empty_load(pb):      # 11/15 군략 —— 양쪽 계획은 정책과 같은 길로 엔진에 (RtBattle.run 이 떼어 낸다)
		p["plan"] = {"A": pa if pa is Dictionary else {}, "B": pb if pb is Dictionary else {}}
	var ka = bt.a.get("kit", {})      # 11/27 장수 키트 강화 —— 계획과 같은 길 (scripts/kit.gd 맨 위). 둘 다 비면 싣지 않는다 (강화 없는 판은 예전 정책 그대로)
	var kb = bt.b.get("kit", {})
	if (ka is Dictionary and not ka.is_empty()) or (kb is Dictionary and not kb.is_empty()):
		p["kit"] = {"A": ka if ka is Dictionary else {}, "B": kb if kb is Dictionary else {}}
	return p


static func side_pol(side: Dictionary) -> String:
	return TACS.get(side.get("tac", ""), {}).get("pol", "smart")


## 진영 뒤집기 —— 사람끼리 대전은 한 번만 계산하고, B 쪽 사람에게는 A·B 를 바꾼 결과를 준다
## (화면은 늘 A 가 나). 부대 키 "A3"↔"B3", camp·c·pts·정책·승패·잔존을 바꾸고 기록의 "적 " 을 뗀다.
static func flip_res(res: Dictionary) -> Dictionary:
	var out: Dictionary = _flip(res)
	out.win = not res.win and not res.draw
	out.left = res.eLeft
	out.eLeft = res.left
	out.aForm = res.bForm
	out.bForm = res.aForm
	out.aSyn = _flip(res.bSyn)
	out.bSyn = _flip(res.aSyn)
	out.mvp = _camp_mvp(res.get("roster", []), "B")   # 11/17 뒤집은 쪽도 수훈을 보인다 (전엔 null —— B 자리 결과 화면 · 기록에 MVP 가 비었다)
	if res.has("track"):          # 실시간 엔진 위치 —— 좌우를 바꾼다 (x → -x, 방향각 a → π - a)
		out.track = res.track.map(func(fr): return [fr[0], fr[1].map(func(p): return [-p[0], p[1], snappedf(wrapf(PI - float(p[2]), -PI, PI), 0.01), p[3], p[4]])])
		out.terrain = res.get("terrain", []).map(func(z): var o: Dictionary = z.duplicate(); o.x = -int(z.x); return o)
		for e in out.ev:
			for field in ["area", "warn_shapes", "warn"]:
				for sh in e.get(field, []):
					sh.x = -sh.x
					if sh.has("x2"):
						sh.x2 = -sh.x2
					for point in sh.get("boundary", []):
						point[0] = -point[0]
	return out


## battle.gd 결과의 mvp 와 같은 공적 공식 (피해 + 사기피해·회복 ×420 + 처치 ×3200) —— roster 의 camp 는 원본 기준
static func _camp_mvp(roster: Array, camp: String):
	var best = null
	var bm := 0.0
	for u in roster:
		if str(u.get("camp", "")) != camp:
			continue
		var m := float(u.get("dmg", 0)) + float(u.get("mdmg", 0)) * 420.0 + float(u.get("heal", 0)) * 420.0 + float(u.get("kills", 0)) * 3200.0
		if m > bm:
			bm = m
			best = {"name": u.name, "id": u.id, "kills": int(u.get("kills", 0)), "dmg": int(u.get("dmg", 0))}
	return best


static func _flip(v):
	match typeof(v):
		TYPE_DICTIONARY:
			var o := {}
			for k in v:
				var nk = k
				if k is String and (k == "A" or k == "B"):
					nk = "B" if k == "A" else "A"
				if k == "pts" and v[k] is Array:
					o[nk] = [v[k][1], v[k][0]]
				elif (k == "camp" or k == "c") and v[k] is String and (v[k] == "A" or v[k] == "B"):
					o[nk] = "B" if v[k] == "A" else "A"
				elif k == "t" and v[k] is String:
					o[nk] = v[k].replace("적 ", "")
				else:
					o[nk] = _flip(v[k])
			return o
		TYPE_ARRAY:
			return v.map(func(x): return _flip(x))
		TYPE_STRING:
			if v.length() >= 2 and (v[0] == "A" or v[0] == "B") and v.substr(1).is_valid_int():
				return ("B" if v[0] == "A" else "A") + v.substr(1)
			return v
	return v


## 전투 계산 —— 화면(BattleView)과 같은 식. 입력과 정책을 받는다
static func simulate(bt: Dictionary, inputs: Array, policy: Dictionary) -> Dictionary:
	Battle.tr_mul = {"A": float(bt.a.get("tr_mul", 1.0)), "B": float(bt.b.get("tr_mul", 1.0))}
	Battle.side_trait = {"A": bt.a.get("trait", {}), "B": bt.b.get("trait", {})}      # 11/8 토벌 우두머리 성질
	var r := RtBattle.make(bt.seed).run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip,
		bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, inputs, policy)
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	return r


## 전투가 끝났다 —— 보상·경고·토너먼트 진행
## 11/9 패배 → 민심 피해. 크게 질수록(적이 많이 남을수록) 더. 무승부는 절반. 0 이면 멸망
## 11/10 새 식: base × (HP_FOE_MIN + HP_FOE_MUL × 적 남은 비) (옛 0.6 + 0.4 × 적 남은 비) —— 아슬하게 진 판은 가볍고 완패는 무겁다
## 피해량만 따로 —— _hp_hit 와 화면(결과 화면의 「민심 −N」 연출, 전투가 끝나고 결과를 정리하기 전에 미리 보여 준다)이 같은 식을 쓴다
static func foe_left_ratio(res: Dictionary) -> float:
	var mx := 0
	var left := 0
	for u in res.get("roster", []):
		if u.camp == "B":
			mx += int(u.max)
			left += maxi(0, int(u.left))
	return clampf(float(left) / float(mx), 0.0, 1.0) if mx > 0 else 0.0


## 식 한 곳 —— 점검(tests/hp_dist 모의)도 이걸 부른다
static func hp_dmg_f(base: float, foe_left: float, draw: bool) -> int:
	return maxi(1, int(round(base * (HP_FOE_MIN + HP_FOE_MUL * foe_left) * (0.5 if draw else 1.0))))


static func hp_dmg(res: Dictionary, base: float) -> int:
	return hp_dmg_f(base, foe_left_ratio(res), res.get("draw", false))


## 11/10 토벌 성과 보너스 —— 이겼을 때만, 내 편 잔존 병력 비 r 로. 못해도 기본 보상은 그대로(11/9 "져도 보상은 그대로 · 민심으로 벌")
## 기본패 +QUEST_BONUS_BASE × clamp((r − R0) / (1 − R0)) × 그날 기본패 (r ≥ 1.0 이면 최대 +30%, r ≤ 0.3 이면 0). 대승(r ≥ BIG)이고 4일차~ 이면 그날 토벌 선택권의 가장 높은 등급 +1
## 난수를 쓰지 않는다(선택권을 랜덤권으로 받는 add_ticket 만 기존 방식) —— 보너스가 없는 판은 전과 같은 결과
const QUEST_BONUS_BASE := 0.30
const QUEST_BONUS_R0 := 0.30
const QUEST_BONUS_BIG := 0.70
const QUEST_BONUS_TICKET_DAY := 3      # 일차 번호(0 = 1일차)가 이 값 이상 = 4일차~
const PVP_BONUS_TICKET_TIER := 4       # 11/12 사용자: 토벌이 없는 온라인 일차의 대전 보너스 선택권은 희귀(4) 한정 (토벌 보너스는 고급 그대로)
const QUEST_BONUS_TICKET_TIER := 3     # 11/10 사용자: 보너스 선택권은 고급(3) 이하 한정 —— 그날 토벌 선택권의 최고 등급이 이보다 높아도 이 등급까지만


## 내 편(camp A) 잔존 병력 비 0~1 (결과 roster 의 left 합 / max 합)
static func my_left_ratio(res: Dictionary) -> float:
	var mx := 0
	var left := 0
	for u in res.get("roster", []):
		if u.camp == "A":
			mx += int(u.max)
			left += maxi(0, int(u.left))
	return clampf(float(left) / float(mx), 0.0, 1.0) if mx > 0 else 0.0


## {r, base, ticket} —— 이기지 않았으면 base · ticket 0 (r 은 그대로 기록용)
## flat(11/12 사용자: 온라인은 승패 · 성과에 따른 보상 차등 없음 —— 어차피 민심이 깎이고, 앞선 사람이 더 받으면 역전이 안 된다): 항상 r = 1.0 의 보너스를 준다
static func quest_bonus(res: Dictionary, day_i: int, flat := false) -> Dictionary:
	var r := 1.0 if flat else my_left_ratio(res)
	var out := {"r": r, "base": 0, "ticket": 0}
	if not flat and (not res.get("win", false) or res.get("draw", false)):
		return out
	var d := clampi(day_i, 0, 6)
	var f := clampf((r - QUEST_BONUS_R0) / (1.0 - QUEST_BONUS_R0), 0.0, 1.0)
	out.base = int(round(float(DB.D.QUEST_BASE[d]) * QUEST_BONUS_BASE * f))
	if r >= QUEST_BONUS_BIG and d >= QUEST_BONUS_TICKET_DAY:
		out.ticket = 1
	return out


## 그날 토벌 선택권의 가장 높은 등급 (일반 선택권은 no_empty_tier 로 바꾼 뒤)
static func quest_top_tier(day_i: int) -> int:
	var top := 0
	for p in no_empty_tier(DB.D.QUEST_REWARD[clampi(day_i, 0, 6)]):
		top = maxi(top, int(p.t))
	return top


## 보너스 알림 글 「토벌 대승! 보너스 기본패 +M · 선택권 +1」 —— 기본패 · 선택권 둘 다 0 이면 빈 글. 가운데 띠(gold 알림)는 " · " 앞을 큰 글씨로 쓴다
## 대승(r ≥ QUEST_BONUS_BIG)이 아닌 좋은 성과는 "토벌 선전!"
static func quest_bonus_text(base: int, ticket: int, big := true, what := "토벌", flat := false) -> String:
	if base <= 0 and ticket <= 0:
		return ""
	var head := (what + " 보너스") if flat else (what + (" 대승! 보너스" if big else " 선전! 보너스"))
	head += (" 기본패 +%d" % base if base > 0 else "")
	if ticket > 0:
		return head + " · " + bonus_ticket_text(what, ticket)
	return head


## 보너스 선택권 등급 이름 —— 대전(토벌 없는 온라인 일차)은 희귀, 토벌은 고급
static func bonus_ticket_name(what: String) -> String:
	return DB.TIER[PVP_BONUS_TICKET_TIER if what.begins_with("대전") else QUEST_BONUS_TICKET_TIER].n


## 선택권 이름 —— 랜덤이면 랜덤권 (add_ticket 규칙: 전설(5) 은 늘 랜덤, 희귀(4) 는 전투 보상일 때만 랜덤)
static func ticket_noun(t: int, random_flag: bool) -> String:
	var tt := mini(FREE_TIER_CAP, t)
	return "랜덤권" if ((LEGEND_RANDOM and tt == 5) or (random_flag and tt == 4)) else "선택권"


## 11/12 사용자: 랜덤이면 랜덤권으로 부른다 —— 희귀(4) 보상 선택권은 받는 즉시 그 등급 카드 한 장(add_ticket random), 전설도 마찬가지. 고급 이하는 고르는 선택권
static func bonus_ticket_text(what: String, n: int) -> String:
	var t := PVP_BONUS_TICKET_TIER if what.begins_with("대전") else QUEST_BONUS_TICKET_TIER
	var rnd := t == 4 or (LEGEND_RANDOM and t == 5)
	return "%s %s +%d" % [DB.TIER[t].n, "랜덤권" if rnd else "선택권", n]


## 11/11 사용자: 토벌이 없는 온라인 일차(4일차~)의 대전이 그날 토벌 보상을 얹어 준다 —— 토벌의 비난수 규칙(QUEST_REWARD 선택권 · QUEST_BASE 전리품 · 성과 보너스)을 그대로 재사용한다.
## 이기면 풀로(보너스 포함), 지면 토벌 패배와 같게(기본 보상은 그대로 · 보너스 없음 · 민심은 따로). last_spoil 은 대전 몫에 합치고 perf_r · bonus · bonus_ticket 을 같은 키로 둔다(클라이언트 보너스 연출이 그대로 쓴다)
func _pvp_quest_reward(res: Dictionary) -> void:
	var d := clampi(day, 0, 6)
	for p in no_empty_tier(DB.D.QUEST_REWARD[d]):
		add_ticket(int(p.t), int(p.n), true)
	var n := int(DB.D.QUEST_BASE[d])
	for i in n:
		give(DB.BASE[rng.randi() % DB.BASE.size()])
	if last_spoil == null:
		last_spoil = {"n": 0, "src": ""}
	last_spoil["n"] = int(last_spoil.n) + n
	last_spoil["quest_n"] = n
	var bb := quest_bonus(res, day, true)      # 11/12 승패 · 성과와 상관없이 같은 보너스 (온라인 전용 함수)
	last_spoil["perf_r"] = snappedf(float(bb.r), 0.001)
	last_spoil["flat"] = true
	last_spoil["bonus"] = int(bb.base)
	last_spoil["bonus_ticket"] = int(bb.ticket)
	for i in int(bb.base):
		give(DB.BASE[rng.randi() % DB.BASE.size()])
	if int(bb.ticket) > 0:
		add_ticket(mini(quest_top_tier(day), PVP_BONUS_TICKET_TIER), 1, true)


## 이 전투 결과(아직 finish_battle 전)로 민심이 얼마나 깎일지 —— 이기면 · 토너먼트면 0 (화면 전용, 상태는 건드리지 않는다)
func hp_preview(bt: Dictionary, res: Dictionary) -> int:
	if res.get("win", false):
		return 0
	match str(bt.get("kind", "")):
		"quest": return roundi(hp_dmg(res, hp_today()) * hp_cut_mul())
		"pvp": return roundi(hp_dmg(res, hp_today() * pvp_mul()) * hp_cut_mul())
	return 0


func _hp_hit(res: Dictionary, base: float, what: String) -> void:
	var dmg := roundi(hp_dmg(res, base) * hp_cut_mul())      # 11/15 군략 군의
	var foe_left := foe_left_ratio(res)
	hp = maxi(0, hp - dmg)
	last_hp_loss = dmg
	if dev_log or dev_immortal:
		dev_hp_log.append([day, what.begins_with("대전"), base, foe_left, res.get("draw", false)])
	# 11/10 사용자: 민심은 결과 화면의 「민심 −N」 연출 · 머리띠 게이지가 보여 준다 —— 글 알림은 걷었다
	if hp <= 0 and not dev_immortal and not dev_keep_me:
		over = {"win": false, "msg": "%s 패배 —— 민심이 바닥나 세력이 멸망했다" % what}
		if not mp:      # 혼자 하기의 최종 순위 = 아직 남은 봇 수 + 1 (온라인은 Room._fallen 이 방 기준으로 적는다)
			over["rank"] = 1 + alive_bots().size()
			over["of"] = 1 + bots.size()


## 11/19 사용자(토벌 차별화 C): 장비는 토벌만 떨군다 —— 이기면 그날 아이템 보급표(DROP)의 가장 높은 등급 장비 한 점 (유니크 없음)
const LOOT_GRADES := ["일반", "매직", "레어"]
func quest_loot_grade() -> String:
	var p := phase_idx()
	var gi := 0
	for d in DB.D.DROP:
		if p <= int(d.upto):
			for g in d.w:
				gi = maxi(gi, LOOT_GRADES.find(g))
			break
	return LOOT_GRADES[gi]


## 이 등급 장비 한 점을 가방에 —— 11/19 사용자: 스마트 드롭 없이 그 등급 안에서 완전 무작위 (군세 병종을 보지 않는다)
func gain_item_grade(grade: String) -> String:
	var cand: Array = DB.IT.keys().filter(func(k): return DB.IT[k].grade == grade and DB.IT[k].get("use", "") != "myth")
	if cand.is_empty():
		return ""
	var id: String = cand[rng.randi() % cand.size()]
	bag[id] = bag.get(id, 0) + 1
	return id


## 11/12 사용자(온라인 페이즈 개편): 모든 보상은 1페이즈(아침)에 —— 여럿이 하는 판의 토벌 · 대전 보상(기본패 · 선택권 · 보급 · 기인 효과)은
## 정산은 그대로 하되(난수 순서 불변) 손패 · 선택권에 늘어난 만큼을 held 로 옮겨 두고, 다음 아침(advance)에 grant_held 가 준다. 민심 · 전적은 바로
func finish_battle(res: Dictionary) -> void:
	if battle == null:
		return
	if not (mp and str(battle.kind) in ["quest", "pvp"]):
		_finish_battle(res)
		return
	var inv0 := inv.duplicate()
	var tk0 := tickets.duplicate()
	var bag0 := bag.duplicate()
	var merit0 := merit
	var kind0 := str(battle.kind)
	_finish_battle(res)
	var h_inv: Dictionary = held.get("inv", {})
	var h_tk: Dictionary = held.get("tickets", {})
	for k in inv.keys():
		var d := int(inv[k]) - int(inv0.get(k, 0))
		if d > 0:
			h_inv[k] = int(h_inv.get(k, 0)) + d
			if inv0.has(k):
				inv[k] = int(inv0[k])
			else:
				inv.erase(k)
	for k in tickets.keys():
		var d := int(tickets[k]) - int(tk0.get(k, 0))
		if d > 0:
			h_tk[k] = int(h_tk.get(k, 0)) + d
			if tk0.has(k):
				tickets[k] = int(tk0[k])
			else:
				tickets.erase(k)
	var h_bag: Dictionary = held.get("bag", {})      # 11/19 토벌 전리품 장비도 아침에
	for k in bag.keys():
		var d := int(bag[k]) - int(bag0.get(k, 0))
		if d > 0:
			h_bag[k] = int(h_bag.get(k, 0)) + d
			if bag0.has(k):
				bag[k] = int(bag0[k])
			else:
				bag.erase(k)
	var h_grain := int(held.get("grain", 0))      # 11/19 연승 · 연패 보너스 군량도 아침에 (결과가 미리 새지 않게)
	if kind0 == "pvp" and last_spoil != null and int(last_spoil.get("streak_g", 0)) > 0:
		var sg := int(last_spoil.streak_g)
		grain -= sg
		h_grain += sg
	var h_merit := int(held.get("merit", 0))      # 11/27 전공도 아침에 —— 토벌은 이겨야 받으므로 바로 주면 전투를 보기 전에 머리띠 숫자로 승패가 샌다
	if merit > merit0:
		h_merit += merit - merit0
		merit = merit0
	held = {"inv": h_inv, "tickets": h_tk, "bag": h_bag, "grain": h_grain, "merit": h_merit}
	if last_spoil != null:
		last_spoil["held"] = true      # 결과 줄에 '아침 지급'


## 쌓아 둔 전투 보상을 준다 (아침) —— 알림 한 줄
func grant_held() -> void:
	if held.is_empty():
		return
	var n := 0
	for k in held.get("inv", {}):
		give(str(k), int(held.inv[k]))
		n += int(held.inv[k])
	var t := 0
	for k in held.get("tickets", {}):
		tickets[str(k)] = int(tickets.get(str(k), 0)) + int(held.tickets[k])
		t += int(held.tickets[k])
	var it := 0
	for k in held.get("bag", {}):
		bag[str(k)] = int(bag.get(str(k), 0)) + int(held.bag[k])
		it += int(held.bag[k])
	var hg := int(held.get("grain", 0))
	grain += hg
	var hm := int(held.get("merit", 0))      # 11/27 전공
	merit += hm
	held = {}
	if n + t + it + hg + hm > 0:
		toasts.append(["지난 전투 보상 —— 장수 %d장%s%s%s%s" % [n, (" · 선택권 %d" % t) if t > 0 else "", (" · 장비 %d" % it) if it > 0 else "",
			(" · %s 군량 +%d" % [streak_text(streak) if streak != 0 else "연속", hg]) if hg > 0 else "",
			(" · %s +%d" % [Kit.CUR_N, hm]) if hm > 0 else ""], "gold"])


func _finish_battle(res: Dictionary) -> void:
	var bt: Dictionary = battle
	battle = null
	last_result = {"title": bt.title, "win": res.win, "draw": res.draw, "left": res.left, "eLeft": res.eLeft,
		"turns": res.turns, "mvp": res.mvp.name if res.mvp else "", "kind": bt.kind}
	if res.win and bt.kind in ["quest", "pvp"]:      # 11/3 전투 밖 기인 —— 편성에 있으면 이길 때마다
		if board.has(DB.kiin_card("ticket")):          # 거상 미축: 그날 보급 등급 선택권 +1
			var mt: int = int(pick_list()[0].t) if not pick_list().is_empty() else 3
			add_ticket(mt, 1)
			toasts.append(["거상 미축의 재물 —— %s %s +1" % [DB.TIER[mini(FREE_TIER_CAP, mt)].n, ticket_noun(mt, false)], "gold"])      # 11/12 랜덤이면 랜덤권
		if board.has(DB.kiin_card("heal_cut")):        # 흑산 장연: 약탈 —— 기본패 +2
			for i in 2:
				give(DB.BASE[rng.randi() % DB.BASE.size()])
			toasts.append(["흑산 장연의 약탈 —— 기본패 +2", "gold"])
	last_hp_loss = 0
	tk_after_battle(bt, res)      # 11/15 군략 —— 약탈 군량 · 대전 계획 기록
	match bt.kind:
		"quest":
			quest_done = true
			# 11/9 사용자: 져도 보상은 그대로 (예전엔 기본패 절반 · 선택권 한 등급 아래) —— 대신 민심을 깎는다
			if legacy_rewards and not res.win:
				var top := 0
				for p in DB.D.QUEST_REWARD[td()]:
					top = maxi(top, int(p.t))
				if top > 0:
					add_ticket(top - 1, 1, true)
				var nl := int(ceil(int(DB.D.QUEST_BASE[td()]) / 2.0))
				for i in nl:
					give(DB.BASE[rng.randi() % DB.BASE.size()])
				last_spoil = {"n": nl, "src": "토벌 패배 · " + quest_name()}
			else:
				for p in no_empty_tier(DB.D.QUEST_REWARD[td()]):
					add_ticket(int(p.t), int(p.n), true)      # 11/6 #6 전투 보상의 희귀는 랜덤권
				var n := int(DB.D.QUEST_BASE[td()])
				for i in n:
					give(DB.BASE[rng.randi() % DB.BASE.size()])
				last_spoil = {"n": n, "src": ("토벌 · " if res.win else "토벌 패배 · ") + quest_name()}
				if not legacy_rewards:
					# 11/10 토벌 성과 보너스 —— 기본 보상을 다 준 뒤에 얹는다(보너스가 없는 판은 난수 순서가 전과 같다). 알림은 혼자 하기만 여기서
					# (온라인은 서버 알림이 단계 끝에야 가니, 결과를 보는 순간 클라이언트가 last_spoil 로 직접 띄운다)
					var bb := quest_bonus(res, day, mp)      # 11/12 온라인은 승패 · 성과 차등 없음
					last_spoil["perf_r"] = snappedf(float(bb.r), 0.001)
					if mp:
						last_spoil["flat"] = true
					if dev_immortal:
						dev_bonus_log.append([day, bool(res.win), float(bb.r), int(bb.base), int(bb.ticket), int(DB.D.QUEST_BASE[td()])])
					if res.win or mp:
						last_spoil["bonus"] = int(bb.base)
						last_spoil["bonus_ticket"] = int(bb.ticket)
						if not mp:
							var bt_txt := quest_bonus_text(int(bb.base), int(bb.ticket), float(bb.r) >= QUEST_BONUS_BIG)
							if bt_txt != "":
								toasts.append([bt_txt, "gold"])
						for i in int(bb.base):
							give(DB.BASE[rng.randi() % DB.BASE.size()])
						if int(bb.ticket) > 0:
							add_ticket(mini(quest_top_tier(day), QUEST_BONUS_TICKET_TIER), 1, true)
			if res.win and bt.get("hard", false):      # 11/12 험지 토벌 돌파 —— 한 등급 높은 선택권 한 장 (맨 뒤에 얹어 보통 토벌의 난수 순서는 그대로)
				var ht := quest_hard_tier()
				add_ticket(ht, 1, true)
				if last_spoil != null:
					last_spoil["hard_tier"] = ht
				if not mp:
					toasts.append(["험지 돌파! %s +1" % quest_hard_reward_text(), "gold"])
			if res.win:      # 11/19 토벌 전리품 장비 —— 맨 뒤에 얹어 앞 보상의 난수 순서는 그대로
				var lid := gain_item_grade(quest_loot_grade())
				if lid != "" and last_spoil != null:
					last_spoil["loot"] = lid
				if lid != "" and not mp:
					toasts.append(["황건 전리품 —— %s" % DB.IT[lid].name, "gold"])
				merit_gain(MERIT_QUEST_WIN)      # 11/27 전공 —— 토벌은 이겨야 (난수를 쓰지 않는다)
			if not res.win:
				strikes += 1       # 기록용
				_hp_hit(res, hp_today(), quest_name())
			if not mp:
				for b in alive_bots():
					if b.pv < bt.pv * 0.95 * rng.randf_range(0.92, 1.08):
						b.strikes += 1
						if not b.get("material", false):
							b.pv *= 0.94
				_solo_fallen()
		"pvp":
			pvp_done = true
			var nb := int(DB.D.PVP_BASE.win if (res.win or not legacy_rewards) else DB.D.PVP_BASE.lose)      # 11/9 져도 이긴 만큼 (예전 lose 4)
			for i in nb:
				give(DB.BASE[rng.randi() % DB.BASE.size()])
			last_spoil = {"n": nb, "src": "대전 · " + bt.foe}
			var b = bots[bt.bot] if bt.has("bot") else null      # 여럿이 하는 판은 서버가 상대 전적을 센다
			add_ticket((4 if day >= 3 else 3) - (1 if legacy_rewards and not res.win else 0), 1, true)      # 11/6 #6 대전 보상의 희귀는 랜덤권 —— 11/9 승패 같게
			if pvp_quest_equiv():
				_pvp_quest_reward(res)
			var sg := streak_push(bool(res.win), bool(res.get("draw", false)))
			if sg > 0:
				grain += sg
				last_spoil["streak"] = streak
				last_spoil["streak_g"] = sg
				if not mp:
					toasts.append(["%s 보너스 —— 군량 +%d" % [streak_text(streak), sg], "gold"])
			merit_gain(MERIT_PVP)      # 11/27 전공 —— 대전은 승패와 상관없이 (대전 보상은 승패가 같다)
			if res.win:
				my_w += 1
				if b: b.l += 1
			else:
				my_l += 1
				if b: b.w += 1
				_hp_hit(res, hp_today() * pvp_mul(), "대전 · " + str(bt.foe))
				if over != null and not over.win:
					over["by"] = str(bt.foe)      # 11/12 엔딩 연출(GameScreen.show_ending) —— 나를 멸망시킨 상대
					over["by_human"] = false        # 온라인은 Room._reap 이 사람 자리면 참으로 고친다
			if b and not mp:
				# 11/12 사용자(최후 1인): 봇도 민심이 있다 —— 나에게 지면 같은 식(봇 쪽에서 본 적 남은 비 = 내 잔존 비)으로 깎인다. 무승부는 양쪽 다 절반
				if res.win or res.get("draw", false):
					bot_hp_hit(b, hp_dmg_f(hp_today() * pvp_mul(), my_left_ratio(res), res.get("draw", false)))
				_bot_duels(int(bt.bot))      # 나머지 봇끼리도 이 저녁에 겨룬다
				_solo_fallen()


## 전투 도중 꺼졌던 판 —— 적어 둔 입력으로 다시 계산해 마무리한다 (남은 부분은 자동 전투)
func resolve_pending() -> Dictionary:
	if battle == null:
		return {}
	var inputs: Array = battle.inputs.duplicate(true)
	var res := simulate(battle, inputs, policy_for(battle))
	finish_battle(res)
	return res


# ───────── 최후 1인 (11/12 사용자: 7일차 토너먼트 대신 마지막 한 세력이 남을 때까지) ─────────

## 봇 두 세력의 승부 어림 —— 전투를 돌리지 않는다(혼자 하기의 봇끼리 · 온라인 방의 봇끼리 · 봇 대 유랑군이 같이 쓴다).
## 이길 확률 = pa^k / (pa^k + pb^k) (pa · pb = 전력 × 실력), 진 쪽이 본 '적 남은 병력 비'는 이긴 쪽의 전력 우위가 클수록 크다 (0.05 ~ 0.9)
const DUEL_K := 3.0
static func bot_duel(pa: float, pb: float, r: RandomNumberGenerator) -> Dictionary:
	pa = maxf(pa, 1.0)
	pb = maxf(pb, 1.0)
	var p := pow(pa, DUEL_K) / (pow(pa, DUEL_K) + pow(pb, DUEL_K))
	var a_win := r.randf() < p
	var ratio := pa / pb if a_win else pb / pa
	var left := clampf(0.3 + 0.35 * log(ratio) / log(2.0) + r.randf_range(-0.15, 0.15), 0.05, 0.9)
	return {"a_win": a_win, "foe_left": left}


## 봇 민심을 깎는다 —— 0 이 되면 멸망(dead). 방금 멸망했으면 참
static func bot_hp_hit(b: Dictionary, dmg: int) -> bool:
	if bool(b.get("dead", false)):
		return false
	b["hp"] = maxi(0, int(b.get("hp", HP_MAX)) - dmg)
	if int(b.hp) <= 0 and not dev_immortal:
		b["dead"] = true
		return true
	return false


## 혼자 하기 —— 내 상대(skip)를 뺀 남은 봇끼리 짝을 지어 겨룬다 (홀수면 하나는 유랑군과). 진 쪽은 온라인 대전 패배와 같은 식(×1.0)으로 민심이 깎인다
## (나와의 대전은 혼자 하기 배율 ×0.6 그대로 —— 봇은 토벌 피해가 없어 봇끼리는 ×1.0. ×0.6 이면 나만 불멸인 측정에서 봇이 모두 무너지는 데 평균 12.5일)
func _bot_duels(skip: int) -> void:
	var ls := alive_bots().filter(func(b): return bots.find(b) != skip)
	for i in range(ls.size() - 1, 0, -1):      # 섞는다 (이 판의 rng)
		var j := rng.randi() % (i + 1)
		var t = ls[i]
		ls[i] = ls[j]
		ls[j] = t
	for m in ls.size() / 2:
		var a: Dictionary = ls[m * 2]
		var c: Dictionary = ls[m * 2 + 1]
		var d := bot_duel(float(a.pv) * float(a.skill), float(c.pv) * float(c.skill), rng)
		var w: Dictionary = a if d.a_win else c
		var l: Dictionary = c if d.a_win else a
		w.w = int(w.w) + 1
		l.l = int(l.l) + 1
		bot_hp_hit(l, hp_dmg_f(hp_today() * HP_PVP_MUL_ONLINE, float(d.foe_left), false))
	if ls.size() % 2 == 1:      # 홀수면 남은 하나는 유랑군(남은 봇 평균 전력)과 겨룬다 —— 온라인 방의 유랑군과 같다 (쉬면 마지막 봇이 끝까지 안 깎인다)
		var o: Dictionary = ls[ls.size() - 1]
		var avg := 0.0
		for b in alive_bots():
			avg += float(b.pv)
		avg /= maxf(1.0, alive_bots().size())
		var d := bot_duel(float(o.pv) * float(o.skill), avg, rng)
		if d.a_win:
			o.w = int(o.w) + 1
		else:
			o.l = int(o.l) + 1
			bot_hp_hit(o, hp_dmg_f(hp_today() * HP_PVP_MUL_ONLINE, float(d.foe_left), false))


## 혼자 하기 —— 방금 멸망한 봇 소식 · 마지막 한 세력이면 천하 통일 (내가 이미 멸망했으면 패배 그대로)
func _solo_fallen() -> void:
	for b in bots:
		if bool(b.get("dead", false)) and not bool(b.get("fall_told", false)):
			b["fall_told"] = true
			toasts.append(["%s의 나라가 무너졌습니다 —— 남은 세력 %d" % [b.name, 1 + alive_bots().size()], "news"])
	if over == null and alive_bots().is_empty() and not dev_immortal:
		over = {"win": true, "msg": "천하를 통일했다 —— 마지막까지 남은 세력", "rank": 1, "of": 1 + bots.size()}


# ───────── 선택권 ─────────

## 이번 페이즈 선택권을 받는다 —— 등급별 선택권(tickets)에 더한다. src 는 예전 명령 모양을 지키려고 남겨 둠
func begin_picks(src: String, _i := -1) -> void:
	if src != "phase" or picked:
		return
	picked = true
	for p in pick_list():
		add_ticket(int(p.t), int(p.n))


## 11/5 사용자: 전설 보급은 고르지 않고 무작위 —— 전설 선택권이 들어오면 바로 무작위 전설로 (기인 제외). 받은 카드는 last_legend · 알림
const LEGEND_RANDOM := true
var last_legend: Array = []


## random: 11/6 사용자 #6 —— 전투 보상(토벌 · 대전)의 희귀는 고르지 않고 무작위 '희귀 랜덤권'. 징집 선택권의 희귀는 고르는 채로
func add_ticket(t: int, n: int, random := false) -> void:
	var tt := mini(FREE_TIER_CAP, t)
	if (LEGEND_RANDOM and tt == 5) or (random and tt == 4):
		var src: Array = pickable(tt)
		for i in n:
			var k: String = src[rng.randi() % src.size()]
			give(k)
			last_legend.append(k)
			toasts.append(["%s 보급 —— %s" % [DB.TIER[tt].n, DB.C[k].name], "gain"])
		return
	if not DB.PLAY_TIERS.has(mini(FREE_TIER_CAP, t)):      # 일반 선택권 → 고급 · 기본 (어디서 들어오든)
		for p in no_empty_tier([{"t": mini(FREE_TIER_CAP, t), "n": n}]):
			add_ticket(p.t, p.n)
		return
	var key := str(mini(FREE_TIER_CAP, t))
	tickets[key] = int(tickets.get(key, 0)) + n


## 선택권이 남은 등급 —— 높은 등급 먼저
func ticket_tiers() -> Array:
	var ts: Array = tickets.keys().map(func(x): return int(x)).filter(func(t): return int(tickets[str(t)]) > 0)
	ts.sort()
	ts.reverse()
	return ts


func ticket_left() -> int:
	var n := 0
	for k in tickets:
		n += int(tickets[k])
	return n


## 선택권 하나 —— 그 카드 등급의 선택권을 쓴다
func pick(k: String) -> bool:
	if not DB.C.has(k) or DB.is_kiin(k) or DB.is_foe(k) or locked.has(k):
		return false
	var key := str(DB.C[k].tier)
	if int(tickets.get(key, 0)) <= 0:
		return false
	give(k)
	tickets[key] = int(tickets[key]) - 1
	if tickets[key] <= 0:
		tickets.erase(key)
	return true


# ───────── 유닛 판매 · 군량 상점 (11/13) ─────────
## 11/13 사용자: "유닛 판매 추가 (옵션 기본 true). 판매를 통해 군량으로 지급. 군량으로 전설 or 희귀 or 고급 랜덤권 구매".
## 값의 잣대 = 기본패 환산(재료를 끝까지 풀어 센 기본패 수 —— tests/supply_check 의 비용과 같다, 유니크 아이템은 세지 않는다).
## 판매가 = 그 등급 판매 가능 장수(sellable) 값의 평균 × SELL_RATE (반올림, 고급 이상만 —— 기인은 기인끼리), 상점가 = 그 등급 랜덤권으로 나올 수 있는 장수(pickable) 값의 평균 × SHOP_RATE (올림).
## 12/2 사용자: "같은 등급인데 판매 시 가격이 다른 애가 있음" —— 판매가는 장수마다가 아니라 등급마다 하나다.
## 등급 판매가가 상점가보다 낮아 팔고-사기를 되풀이해 이득을 볼 수 없다 (tests/shop_rules 가 확인).
## 온라인은 방 옵션(Room.sell_on, 기본 켜짐)을 sell_on 으로 받는다 —— 꺼진 방은 판매 · 구매를 거부. 혼자 하기는 늘 켜짐.
## 명령 종류는 '징집 · 조합'(Room.FORM_CMDS 가 아님) —— 아침 · 전투를 다 본 뒤 기다리는 시간에 되고, 대전 준비 단계에는 안 된다
const SELL_RATE := 0.45
const SHOP_RATE := 1.0             # (옛 값 —— 등급별 SHOP_RATE_T 를 쓴다)
## 11/28 사용자: "군량 뽑기의 값과 필요 재화가 거의 일치 —— 다들 기본권만 뽑는다. 잘못됐다" (BU5A 판: 산 110장 중 102장이 기본권).
## 기본패는 어디에나 쓰이는 재료라 같은 값이면 늘 기본권이 낫다 —— 기본권을 비싸게(1 → 2). 희귀 · 전설은 그대로(싸게 하면 높은 등급이 쏟아진다)
const SHOP_RATE_T := {1: 2.0, 3: 1.0, 4: 1.0, 5: 1.0}      # 11/28 높은 등급을 싸게 하면 전설이 계속 풀린다(사용자) —— 기본권만 비싸게
const SHOP_TIERS := [1, 3, 4, 5]      # 기본 · 고급 · 희귀 · 전설 랜덤권 (11/16 사용자: "상점에 기본 랜덤권도 존재해야함" —— 값은 같은 식: 기본패 값 1 → 군량 1)
var grain := 0                     # 군량 —— 판매로 얻고 상점에서 쓴다
var sell_on := true                # 이 판에서 판매 · 상점을 쓸 수 있나 (온라인 방 옵션 —— 서버가 시작 때 넣는다)
static var _val_cache := {}


## 기본패 환산 값 —— 기본패 1, 조합 장수는 재료 값의 합
static func base_value(k: String) -> float:
	if _val_cache.has(k):
		return _val_cache[k]
	var v := 1.0
	if DB.C.has(k) and int(DB.C[k].tier) > 1 and DB.RECOF.has(k):
		v = 0.0
		for m in DB.RECOF[k]:
			if DB.C.has(str(m)):
				v += base_value(str(m))
	_val_cache[k] = v
	return v


## 팔 수 있는 장수인가 —— 고급 이상(기인 포함), 적 전용 · 옛 명단 제외
static func sellable(k: String) -> bool:
	return DB.C.has(k) and int(DB.C[k].tier) >= 3 and not DB.is_foe(k) and str(DB.C[k].get("kind", "")) != "retired"


## 판매가 —— 등급마다 하나 (그 등급 판매 가능 장수 값의 평균 × SELL_RATE, 반올림). 기인은 등급과 상관없이 기인끼리 한 값
static func sell_price(k: String) -> int:
	if not sellable(k):
		return 0
	var kiin := DB.is_kiin(k)
	var t := int(DB.C[k].tier)
	var key := "sell_kiin" if kiin else "sell%d" % t
	if _val_cache.has(key):
		return int(_val_cache[key])
	var s := 0.0
	var n := 0
	for x in DB.C:
		if sellable(x) and DB.is_kiin(x) == kiin and (kiin or int(DB.C[x].tier) == t):
			s += base_value(x)
			n += 1
	var p := int(round(s / maxf(1.0, n) * SELL_RATE))
	_val_cache[key] = p
	return p


## 상점 랜덤권 값 —— 그 등급 랜덤권으로 나올 수 있는 장수 값의 평균 × SHOP_RATE (올림)
static func shop_price(t: int) -> int:
	if not t in SHOP_TIERS:
		return 0
	var key := "shop%d" % t
	if _val_cache.has(key):
		return int(_val_cache[key])
	var src: Array = pickable(t).filter(func(x): return str(DB.C[x].get("kind", "")) != "retired")
	var s := 0.0
	for k in src:
		s += base_value(k)
	var p := int(ceil(s / maxf(1.0, src.size()) * float(SHOP_RATE_T.get(t, SHOP_RATE))))
	_val_cache[key] = p
	return p


## 판매를 받을 수 없는 까닭 —— "" 이면 된다 (서버가 거부 이유로 보낸다)
func sell_block(k: String) -> String:
	if not sell_on:
		return "유닛 판매가 꺼진 방입니다"
	if not sellable(k):
		return "팔 수 없는 장수입니다"
	if have(k) <= 0:
		return "가지고 있지 않은 장수입니다"
	return ""


func buy_block(t: int) -> String:
	if not sell_on:
		return "유닛 판매가 꺼진 방입니다 (상점 없음)"
	if not t in SHOP_TIERS:
		return "살 수 없는 등급입니다"
	if grain < shop_price(t):
		return "군량이 모자랍니다 (%d / %d)" % [grain, shop_price(t)]
	return ""


## 한 장 판다 —— 손패부터, 손패에 없으면 편성에서 내려 판다 (화면이 먼저 확인을 받는다). 군량 = sell_price
func sell(k: String) -> bool:
	if sell_block(k) != "":
		return false
	var g := sell_price(k)
	take(k, 1)
	grain += g
	toasts.append(["%s 판매 —— 군량 +%d" % [DB.C[k].name, g], "gain"])
	return true


## 랜덤권 하나를 사서 바로 연다 (전투 보상 랜덤권처럼 그 등급에서 무작위, 기인 제외) —— 받은 카드 id, 못 사면 null
func buy(t) -> Variant:
	t = int(t)
	if buy_block(t) != "":
		return null
	var src: Array = pickable(t).filter(func(x): return str(DB.C[x].get("kind", "")) != "retired")
	if src.is_empty():
		return null
	grain -= shop_price(t)
	var k: String = src[rng.randi() % src.size()]
	give(k)
	toasts.append(["상점 %s 랜덤권 · %s" % [DB.TIER[t].n, DB.C[k].name], "gold"])
	return k


# ───────── 군량 지급 · 아이템 뽑기 (11/13) ─────────
## 11/13 사용자: "군량을 페이즈마다 n개씩 지급 · 군량으로 아이템 뽑기(가챠) · 레어와 유니크 사이에 고대 아이템 · x1 과 x10 · k 번 뽑으면 확정 고대(천장) · 아이템은 판매할 수 없다".
## 수치(n · 값 · 확률 · k)는 사용자가 정하기 전의 임시값 —— 여기 상수만 바꾸면 된다. 점검 tests/gacha_rules
## 뽑기는 일반 ~ 고대만 나온다 (유니크는 신화 재료라 보급으로만). 그 등급 아이템 가운데 완전 무작위 —— 군세 병종에 맞춰 주지 않는다 (11/13 사용자: 스마트 뽑기 X).
## 천장: 고대가 안 나온 뽑기를 세어 GACHA_PITY 번째는 고대 확정, 고대가 나오면 0 으로. 10연은 레어 이상 하나 보장.
## 유닛 판매가 꺼진 방(sell_on=false)에서도 군량 지급 · 뽑기는 된다 (판매 · 랜덤권 상점만 꺼진다).
const GRAIN_PER_PHASE := 3
const GACHA_PRICE := 5
const GACHA_TEN := 10
const GACHA_PITY := 30
const GACHA_W := {"일반": 45, "매직": 35, "레어": 18, "고대": 2}
const GACHA_TEN_MIN := "레어"
var gacha_pity := 0                # 고대가 안 나온 뽑기 수 (천장까지 GACHA_PITY - gacha_pity)
var last_gacha := []               # 방금 뽑은 아이템 id 들 (화면이 결과로 보인다)


static func gacha_cost(n: int) -> int:
	return GACHA_PRICE * n


func gacha_block(n: int) -> String:
	if n != 1 and n != GACHA_TEN:
		return "한 번 또는 %d번만 뽑을 수 있습니다" % GACHA_TEN
	if grain < gacha_cost(n):
		return "군량이 모자랍니다 (%d / %d)" % [grain, gacha_cost(n)]
	return ""


func _gacha_pick(grade: String) -> String:
	var cand: Array = DB.IT.keys().filter(func(k): return DB.IT[k].grade == grade)
	return cand[rng.randi() % cand.size()]


## n 번(1 또는 10) 뽑는다 —— 받은 아이템 id 배열, 못 뽑으면 null
func gacha(n) -> Variant:
	n = int(n)
	if gacha_block(n) != "":
		return null
	grain -= gacha_cost(n)
	var order: Array = DB.IGRADE_ORDER
	var grades := []
	var tot := 0.0
	for g in GACHA_W:
		tot += GACHA_W[g]
	for i in n:
		gacha_pity += 1
		var grade := "일반"
		if gacha_pity >= GACHA_PITY:
			grade = "고대"
		else:
			var r := rng.randf() * tot
			for g in GACHA_W:
				r -= GACHA_W[g]
				if r <= 0:
					grade = g
					break
		if grade == "고대":
			gacha_pity = 0
		grades.append(grade)
	if n >= GACHA_TEN and not grades.any(func(g): return order.find(g) <= order.find(GACHA_TEN_MIN)):
		grades[n - 1] = GACHA_TEN_MIN
	var out := []
	for g in grades:
		var id := _gacha_pick(g)
		bag[id] = int(bag.get(id, 0)) + 1
		out.append(id)
	last_gacha = out
	last_item = out[out.size() - 1]
	return out


# ───────── 장수 키트 강화 · 전공 (11/27) ─────────
## 11/27 사용자: "군량 외에 제 3의 재화로 q,w,e,r,p 를 선택해서 강화할 수 있음. 강화된 스킬은 추가효과를 가진다 —— 나만의 덱을 더 강화시키는 묘미. 일단은 신화 장수만."
## 11/27 저녁(새 방식): "강화는 1번씩만, 장수당 1개 많으면 2개 · 자리 개념이 아니라 그냥 1~2개를 강화하면 바로 끝남" —— 칸마다 고유 강화 하나(data/kit.json 의 up),
##   장수당 Kit.MAX_UP 칸까지, 되돌릴 수 없다(옮기기 · 환불 없음). 값은 그 장수의 1 · 2번째 강화마다 Kit.UP_COST.
## 재화 「전공」(merit) —— 전투로만 번다: 대전 한 번 +MERIT_PVP (승패 무관) · 토벌 승리 +MERIT_QUEST_WIN (패배 0).
##   온라인은 다른 전투 보상처럼 held 에 쌓였다가 다음 아침(grant_held)에 들어온다. 결과 줄에는 last_spoil.merit 로 「전공 +N」.
## 강화 상태 kit —— { 카드 id: ["q", "w"] } 강화한 칸 목록 (형식 · 규칙은 scripts/kit.gd 「새 방식」). 카드 id 에 붙는다 —— 그 장수를 팔아도 지워지지 않고 돌려주지도 않는다 (다시 얻으면 그대로).
## 명령 "kit_up" [카드, 칸] —— 종류는 '징집 · 조합'(Room.FORM_CMDS 가 아님): 아침 · 전투를 다 본 뒤 기다리는 동안 되고, 대전 준비 단계에는 안 된다.
##   전투는 시작할 때의 강화를 복사해 가므로(_my_side → kit_side) 이미 계산된 판은 바뀌지 않는다.
## 전투로는 정책과 같은 길: policy_for 가 policy["kit"] = {"A": …, "B": …}. 봇 · 토벌 적은 강화가 없다. 점검 tests/kit_run
const MERIT_PVP := 2
const MERIT_QUEST_WIN := 1
var merit := 0                     # 전공 —— 전투로 얻고 키트 강화에 쓴다
var kit := {}                      # 강화 상태 (Kit.norm 을 거친 것만 들어 있다)


## 전공을 얻는다 —— 방금 정산 중인 전투의 보상 글(last_spoil)에도 적는다
func merit_gain(n: int) -> void:
	if n <= 0:
		return
	merit += n
	if last_spoil != null:
		last_spoil["merit"] = int(last_spoil.get("merit", 0)) + n


## 전투에 넘기는 내 강화 —— 편성한 장수의 것만 (사본 · 전투 재료는 그 뒤의 강화에 바뀌지 않는다)
func kit_side() -> Dictionary:
	var out := {}
	for k in board:
		if k == null or out.has(k):
			continue
		var ups := Kit.ups_of(kit, k)
		if not ups.is_empty():
			out[k] = ups
	return out


## 그 장수의 다음 강화 값 (전공) —— 더 강화할 수 없으면 −1
func kit_cost(k) -> int:
	return Kit.up_cost(kit, k)


## 강화를 받을 수 없는 까닭 —— "" 이면 된다 (서버가 거부 이유로 보낸다 · 화면은 버튼을 끄거나 놓을 수 없는 까닭으로 보인다)
func kit_block(k, slot) -> String:
	var id := str(k)
	var why := Kit.up_block(kit, id, str(slot))
	if why != "":
		return why
	if have(id) <= 0:
		return "가지고 있지 않은 장수다"
	var cost := Kit.up_cost(kit, id)
	if merit < cost:
		return "%s 부족 %d/%d" % [Kit.CUR_N, merit, cost]
	return ""


## 그 칸을 강화한다 —— 전공을 내고 그 장수의 강화한 칸 목록에 더한다 (되돌릴 수 없다). 못 하면 false (까닭은 kit_block)
func kit_up(k, slot) -> bool:
	if kit_block(k, slot) != "":
		return false
	var id := str(k)
	var ups := Kit.ups_of(kit, id)
	merit -= Kit.up_cost(kit, id)
	ups.append(str(slot))
	kit[id] = ups
	return true


## 12/4 봇의 전공 쓰기 —— 편성한 장수 가운데 등급 높은 장수부터, 칸은 BOT_KIT_ORDER 차례로 강화 효과가 있는 첫 칸.
##   그 장수의 다음 강화 값이 모자라면 멈추고 모은다 (낮은 장수에 먼저 써 버리지 않게 —— 사람도 신화 · 불멸부터 강화한다). 난수를 쓰지 않는다
const BOT_KIT_ORDER := ["r", "q", "w", "e", "p"]
func bot_kit_spend() -> int:
	var n := 0
	var ks := []
	for k in board:
		if k != null and not ks.has(k) and Kit.can_up(k):
			ks.append(k)
	ks.sort_custom(func(a, b): return int(DB.C[a].tier) > int(DB.C[b].tier) or (int(DB.C[a].tier) == int(DB.C[b].tier) and str(a) < str(b)))
	for k in ks:
		while Kit.up_cost(kit, k) > 0:
			var slot := ""
			for s in BOT_KIT_ORDER:
				if Kit.up_block(kit, k, s) == "":
					slot = s
					break
			if slot == "":
				break      # 이 장수는 더 강화할 칸이 없다 —— 다음 장수
			if merit < Kit.up_cost(kit, k):
				return n      # 이 장수 몫을 모은다
			if not kit_up(k, slot):
				break
			n += 1
	return n


## 서버가 받아 주는 명령 —— 이름 -> 인자 수
const COMMANDS := {"do_draw": 0, "random_grant": 0, "begin_picks": 2, "pick": 1, "forge": 1, "pick_unique": 1, "reroll_unique": 0,
	"place": 2, "unplace": 1, "swap": 2, "set_form": 1, "set_tac": 1, "auto_deploy": 0, "clear_board": 0, "set_equip": 2, "set_quest_hard": 1,
	"sell": 1, "buy": 1, "gacha": 1, "unequip": 2, "set_plan": 2, "pick_tac": 1, "reroll_tac": 0, "pick_res": 1, "kit_up": 2}


func command(m: String, a: Array):
	if not COMMANDS.has(m) or a.size() != COMMANDS[m]:
		return null
	for j in a.size():
		if a[j] is float:
			a[j] = int(a[j])      # JSON 숫자는 float 로 온다 —— 칸 번호 등
	DB.legacy_ids(a)      # 11/27 옛 클라이언트가 보낸 술사 기본패(occul) —— 모사 기본패로 읽는다
	return callv(m, a)


# ───────── 저장 ─────────

const _KEYS := ["day", "phase", "inv", "bag", "board", "equip", "equip2", "gacha_pity", "last_gacha", "form", "tac", "drawn", "picked", "granted",
	"quest_done", "quest_hard", "pvp_done", "tickets", "strikes", "hp", "last_hp_loss", "last_draw", "last_item", "uniq_offer", "uniq_rerolled", "uniq_rerolls", "uniq_deck", "uniq_avoid", "uniq_seen", "myth_made", "kiin_made", "last_spoil",
	"my_w", "my_l", "streak", "news", "news_seq", "bots", "over", "battle", "last_result", "mp", "held", "locked", "grain", "sell_on", "hp_rule", "quest_on",
	"tk_hand", "tk_plan", "tk_offer", "tk_hist", "tk_perm", "tk_more", "tk_reroll", "tk_draw", "tk_rolls", "rs_offer", "rs_done", "merit", "kit"]


func to_dict() -> Dictionary:
	var d := {"v": 1, "rng_seed": str(rng.seed), "rng_state": str(rng.state)}
	for k in _KEYS:
		d[k] = get(k)
	return d


func from_dict(d: Dictionary) -> void:
	for k in _KEYS:
		if d.has(k):
			set(k, d[k])
	rng.seed = int(d.get("rng_seed", "0"))
	rng.state = int(d.get("rng_state", "0"))
	# JSON 은 숫자를 float 로 돌려준다 —— 개수·번호는 int 로 되돌린다
	for dict in [inv, bag]:
		for k in dict:
			dict[k] = int(dict[k])
	for k in ["day", "phase", "strikes", "my_w", "my_l", "streak", "hp", "last_hp_loss", "news_seq", "grain", "gacha_pity"]:
		set(k, int(get(k)))
	if not d.has("equip2") or equip2.size() != 9:      # 예전 저장 · 옛 서버 —— 갑옷 칸 없음
		equip2 = _nine()
	sell_on = bool(d.get("sell_on", true))
	hp_rule = float(d.get("hp_rule", 1.0))
	quest_on = not (d.get("quest_on") is bool and not d.quest_on)      # 12/3 「토벌 없음」 —— 옛 저장 · 옛 서버는 켜짐      # 옛 저장 · 옛 서버 —— 1.0
	merit = int(d.get("merit", 0)) if (d.get("merit") is int or d.get("merit") is float) else 0      # 11/27 전공 —— 옛 저장 · 옛 서버는 0
	_uniq_load(d)
	kit = Kit.norm(d.get("kit"))      # 11/27 키트 강화 —— 옛 저장 · 옛 서버는 빈 것, 옛 형식(칸 → 강화 배열)은 새 형식(강화한 칸 목록)으로, 모르는 카드 · 칸은 버린다
	tk_load(d)      # 11/15 군략 —— 옛 저장 · 옛 서버는 기본 3장으로      # 옛 저장 · 옛 서버 —— 켜짐 (화면은 옛 서버면 방 정보에 sell 이 없어 상점을 숨긴다)
	if not d.has("hp"):      # 예전 저장 —— 경고 수를 민심으로 어림
		hp = maxi(1, HP_MAX - strikes * 20)
	if not d.has("tickets"):
		tickets = {}
		for p in d.get("pending_picks", []) + d.get("pick_queue", []):     # 예전 저장 —— 줄 선 선택권을 등급별로
			add_ticket(int(p.t), int(p.n))
	for k in tickets:
		tickets[k] = int(tickets[k])
	for b in bots:
		for k in ["w", "l", "strikes", "top"]:
			b[k] = int(b[k])
		b["hp"] = int(b.get("hp", HP_MAX))      # 옛 저장의 봇은 민심이 없었다 —— 가득으로
		b["dead"] = bool(b.get("dead", false))
		if b.has("aseed"):
			b["aseed"] = int(b.aseed)
		if not mp:
			b["material"] = true
	if battle != null:
		battle.seed = int(battle.seed)
		if battle.has("bot"):
			battle.bot = int(battle.bot)
		for inp in battle.inputs:
			inp[0] = int(inp[0])
	tour = null      # 옛 저장의 토너먼트는 버린다 (11/12 최후 1인) —— 7일차 저녁의 대전부터 이어 간다
	_legacy_cards()


## 11/27 술사 병종 삭제 —— 옛 저장 · 옛 서버 상태의 술사 기본패(occul)를 모사 기본패(schem)로 (DB.LEGACY_ID). 다른 카드는 id 가 그대로라 둔다.
## 봇 장부(forge_state)는 그 장부를 from_dict 할 때 같은 길로 바뀐다
func _legacy_cards() -> void:
	DB.legacy_counts(inv)
	DB.legacy_ids(board)
	DB.legacy_ids(last_draw)
	if held is Dictionary:
		DB.legacy_counts(held.get("inv"))
	for b in bots:
		if b is Dictionary:
			DB.legacy_ids(b.get("army"))
	if battle is Dictionary:
		DB.legacy_params(battle)


## 11/27 유니크 보급 필드 되살리기 —— 옛 저장 · 옛 서버(uniq_rerolled 한 번 · 셋이 보이는 offer)는 새 규칙으로:
## 보이던 셋 중 첫 것만 보이고 나머지 둘은 순서 앞에 둔다, 다시 뽑기는 옛것을 썼으면 0 · 아니면 3
func _uniq_load(d: Dictionary) -> void:
	if not d.has("uniq_rerolls"):
		uniq_rerolls = 0 if bool(d.get("uniq_rerolled", false)) else UNIQ_REROLLS
	uniq_rerolls = clampi(int(uniq_rerolls), 0, UNIQ_REROLLS)
	for k in ["uniq_deck", "uniq_avoid", "uniq_seen", "uniq_offer"]:
		if not (get(k) is Array):
			set(k, [])
		set(k, get(k).map(func(x): return str(x)))
	if uniq_offer.size() > 1:
		var old: Array = uniq_offer.duplicate()
		uniq_offer = [old[0]]
		var rest := old.slice(1).filter(func(x): return not uniq_deck.has(x))
		uniq_deck = [old[0]] + rest + uniq_deck.filter(func(x): return x != old[0])
	if not uniq_offer.is_empty() and not uniq_seen.has(uniq_offer[0]):
		uniq_seen.append(uniq_offer[0])
	uniq_rerolled = uniq_rerolls <= 0


## 11/20 점검 실행(--gnew 등 점검 인자)은 사용자 저장을 쓰지 않는다 —— 점검을 돌릴 때마다 save.json · pins.json 이 덮여
## 백업 · 복구를 손으로 해야 했고, 사용자가 게임을 켜 둔 채면 그 판의 저장을 덮을 수 있었다 (GameScreen 이 켠다)
static var dev_nosave := false

func save() -> void:
	if dev_nosave:
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict(), "", false, true))     # 키 순서 그대로 · 실수를 다 살린다 —— 아니면 불러온 판이 갈라진다


static func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


static func load_saved() -> Run:
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return null
	var d = JSON.parse_string(f.get_as_text())
	if typeof(d) != TYPE_DICTIONARY:
		return null
	var r := Run.new()
	r.from_dict(d)
	# 11/3 일반 등급 삭제 전 저장 —— 가진 일반 카드는 같은 병종 기본패 둘로, 일반 선택권은 바꿔 준다
	for k in r.inv.keys():
		if DB.C.has(k) and DB.C[k].tier == 2:
			var n := int(r.inv[k])
			r.inv.erase(k)
			var base: String = DB.BASE.filter(func(b): return DB.C[b].tag == DB.C[k].tag)[0]
			r.inv[base] = int(r.inv.get(base, 0)) + n * 2
	# 11/5 신화 명단 정리 —— 빠진 신화(장비 · 조운 · 손책, 적 전용)는 같은 인물의 불멸로 돌려주고 신화를 다시 만들 수 있게
	for k in r.inv.keys() + r.board.filter(func(x): return x != null):
		if DB.C.has(k) and DB.C[k].tier == 8 and DB.C[k].kind == "retired":
			var imm: Array = DB.by_tier(7).filter(func(x): return DB.person(x) == DB.person(k))
			if r.inv.has(k):
				var n8 := int(r.inv[k])
				r.inv.erase(k)
				if not imm.is_empty():
					r.give(imm[0], n8)
			for i in r.board.size():
				if r.board[i] == k:
					r.board[i] = imm[0] if not imm.is_empty() else null
			r.myth_made = false
	# 11/5 이름값 구간 정리 —— 빠진 희귀(전설이 있는 인물의 희귀판)는 희귀 선택권으로, 빠진 초월(희귀 구간으로 내린 인물)은
	# 같은 인물의 희귀 + 전설 보급 둘로 (초월 = 제 희귀 + 전설 2 였다)
	for k in r.inv.keys() + r.board.filter(func(x): return x != null):
		if not DB.C.has(k) or DB.C[k].kind != "retired" or not (DB.C[k].tier == 4 or DB.C[k].tier == 6):
			continue
		var nk := int(r.inv.get(k, 0)) + r.board.count(k)
		r.inv.erase(k)
		for i in r.board.size():
			if r.board[i] == k:
				r.board[i] = null
		if DB.C[k].tier == 4:
			r.add_ticket(4, nk)
		else:
			var rare: Array = DB.by_tier(4).filter(func(x): return DB.person(x) == DB.person(k))
			if not rare.is_empty():
				r.give(rare[0], nk)
			r.add_ticket(5, 2 * nk)
	# 11/5 고급 명단 정리 —— 명단에서 빠진 고급(적 전용)은 같은 병종 기본패 넷으로 (고급 = 기본패 4장)
	for k in r.inv.keys():
		if DB.C.has(k) and DB.C[k].tier == 3 and DB.C[k].kind == "retired":
			var n3 := int(r.inv[k])
			r.inv.erase(k)
			var b3: String = DB.BASE.filter(func(b): return DB.C[b].tag == DB.C[k].tag)[0]
			r.inv[b3] = int(r.inv.get(b3, 0)) + n3 * 4
	for i in r.board.size():
		if r.board[i] != null and (DB.C[r.board[i]].tier == 2 or DB.C[r.board[i]].kind == "retired"):
			r.board[i] = null
	if int(r.tickets.get("2", 0)) > 0:
		var n2 := int(r.tickets["2"])
		r.tickets.erase("2")
		for p in no_empty_tier([{"t": 2, "n": n2}]):
			r.add_ticket(p.t, p.n)
	return r


static func delete_save() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(SAVE_PATH)


# ───────── 점검용 —— 사람 대신 단순한 규칙으로 한 페이즈를 진행한다 (tests/game.gd · --gplay) ─────────

static var dev_snap_on := false
static var dev_snap: Array = []

func dev_autoplay() -> void:
	if over != null:
		return
	bot_prepare()
	var q := start_quest()
	if dev_snap_on:      # 점검용 —— 토벌 직전 내 편성 (tests/quest_tune --snap)
		dev_snap.append({"d": day, "p": phase, "a": q.a.duplicate(true)})
	_dev_fight(q)
	if over != null:
		return
	_dev_spend()
	_dev_fight(start_pvp())
	if dev_log: PlayLog.phase_end(self)
	advance()
	if dev_log and over != null: PlayLog.over(self)


## 봇 플레이 —— 사람 대신 이 판의 자산으로 한 단계를 준비한다: 징집 · 선택권 · 배급 · 유니크 보급 · 조합 · 편성.
## 점검용 자동 진행(dev_autoplay)과 온라인 방(room.gd)의 무응답 플레이어 대행이 같이 쓴다 (11/7 멀티플레이).
## full 이 false 면 '행동은 했지만 끝내지 못한' 사람 몫만 채운다 —— 공짜 징집 · 배급과 빈 편성판. 선택권 · 조합은 그대로 둔다
func bot_prepare(full := true, reserve_materials := false) -> void:
	if not drawn and draws_n() > 0:
		do_draw()
	if not picked:
		begin_picks("phase")
	if not granted and not grant_list().is_empty():
		random_grant()
	if not full:
		if placed() == 0:
			auto_deploy()
		else:
			fill_empty()      # 11/27 다 못 채운 편성 —— 놓은 칸은 그대로, 빈 칸만 강한 순으로
		tk_auto()
		return
	if not tk_offer.is_empty():      # 11/15 군략 3택1 —— 군략 카드부터
		pick_tac(str(tk_offer[0]))
	if not rs_offer.is_empty():      # 11/22 이어서 연구 3택1
		pick_res(str(rs_offer[0]))
	if not uniq_offer.is_empty():
		# 11/3 신화에 가장 가까운 유니크를 고른다 (예전엔 첫 번째 —— 신화를 한 번도 못 만들었다)
		var bu: String = uniq_offer[0]
		var bs := 999
		for id in uniq_offer:
			for k in DB.C:
				if DB.C[k].tier >= 8 and not DB.is_foe(k) and need_item(k) == id:
					var s := _chain_miss(k)
					if s < bs:
						bs = s
						bu = id
		pick_unique(bu)
	_dev_spend(reserve_materials)
	bot_kit_spend()      # 12/4 전공 —— 편성한 장수의 키트 강화 (빈 자리 봇 · 대행 · 유저봇 장부 모두)
	tk_auto()


static var dev_keep_me := false    # 점검용 —— 나만 멸망하지 않는다(봇은 멸망) : 봇이 모두 무너지는 데 며칠 걸리나 (tests/game --keep)
static var dev_immortal := false   # 점검용 —— 자동 진행(--gplay · 봇 기준선)은 멸망하지 않는다 (11/5 사용자). 경고는 그대로 쌓인다
static var dev_log := false      # 점검용 —— 봇 자동 진행도 플레이 기록(PlayLog)에 남긴다 (사람 플레이와 비교할 기준선, tests/play_log_bot)


func _dev_fight(bt: Dictionary) -> void:
	if dev_log: PlayLog.battle_start(self, bt)
	var res := simulate(bt, [], policy_for(bt))
	if dev_log: PlayLog.battle_end(self, bt, res, 0.0, [], {})
	finish_battle(res)
	if dev_log: PlayLog.after_battle(self)


## 점검용 —— 신화 줄기(신화 · 그 불멸 · 그 전설)까지 모자란 재료 수
func _chain_miss(m: String) -> int:
	var n := miss_count(m)
	for x in DB.RECOF.get(m, []):
		if DB.C.has(str(x)) and have(str(x)) <= 0 and DB.RECOF.has(str(x)):
			n += miss_count(str(x))
	return n


## 점검용 —— 가방의 유니크로 만들 신화와 그 아래 줄기 재료 (선택권에서 먼저 고른다)
func _dev_chain() -> Dictionary:
	var out := {}
	if has_myth():
		return out
	for k in DB.C:
		if DB.C[k].tier >= 8 and not DB.is_foe(k) and need_item(k) != null and bag.has(need_item(k)):
			for x in DB.RECOF.get(k, []):
				out[str(x)] = true
				for y in DB.RECOF.get(str(x), []):
					out[str(y)] = true
	return out


func _material_wants(card: String, count: int, wants: Dictionary) -> void:
	var before := int(wants.get(card, 0))
	wants[card] = before + count
	var stock := have(card)
	var missing := maxi(0, before + count - stock) - maxi(0, before - stock)
	if missing > 0:
		for material in DB.RECOF.get(card, []):
			if DB.C.has(material) and DB.C[material].tier < DB.C[card].tier:
				_material_wants(material, missing, wants)

func _dev_spend(reserve_materials := false) -> void:
	var chain := _dev_chain()
	var goal := ""
	# 온라인 사람 덱의 신화 비중은 3일차 54%, 4일차 80%였다.
	# 나머지 봇은 불멸을 먼저 완성하는 경로를 선택한다.
	var myth_focus := int(rng.seed) % 100
	var myth_day := 1 if myth_focus < 55 else (3 if myth_focus < 80 else 4)
	var pursue_myth := not reserve_materials or day >= myth_day
	if reserve_materials and pursue_myth and not has_myth():
		for k in myth_item_goals():
			if goal == "" or _chain_miss(k) < _chain_miss(goal):
				goal = k
	if reserve_materials and day >= 1 and goal == "":
		var closest := INF
		var established := {}
		for k in pool():
			if DB.C[k].tier >= 7:
				established[DB.person(k)] = true
		for k in DB.by_tier(7):
			if established.has(DB.person(k)) or locked.has(k) or not DB.RECOF.has(k):
				continue
			var effort := goal_effort(k)
			if effort < closest:
				closest = effort
				goal = k
	while ticket_left() > 0:
		# 조합에 가장 가까워지는 카드를 고른다 (11/2: 줄기 재편 뒤 아무 카드나 고르면 전설을 못 만든다 —— 사람처럼 노리고 고른다)
		var pl: Array = pickable(ticket_tiers()[0])
		var best := []
		var best_s := 999
		var wants := {}
		if goal != "":
			_material_wants(goal, 1, wants)
		for k in pl:
			if locked.has(k):
				continue
			var sc := 99
			for o in used_in(k):
				if DB.C[o].tier < 8:
					sc = mini(sc, miss_count(o))
			if chain.has(k) and have(k) <= 0:
				sc -= 2
			if int(wants.get(k, 0)) > have(k):
				sc -= 100
			if sc < best_s:
				best_s = sc
				best = [k]
			elif sc == best_s:
				best.append(k)
		if best.is_empty() or not pick(best[rng.randi() % best.size()]):
			break
	if reserve_materials:
		auto_deploy(true)
	var made := true
	while made:
		made = false
		var wants := {}
		if goal != "" and have(goal) == 0:
			_material_wants(goal, 1, wants)
		for t in range(8, 1, -1):
			if t == 8 and not pursue_myth:
				continue
			for k in DB.by_tier(t):
				if can_forge(k):
					if reserve_materials and int(wants.get(k, 0)) <= have(k) and goal_score(k) < 0:
						continue
					if not wants.is_empty():
						if int(wants.get(k, 0)) <= have(k):
							var need := mat_count(DB.RECOF[k])
							if need.keys().any(func(c): return have(c) - int(need[c]) < int(wants.get(c, 0))):
								continue
					forge(k)
					made = true
					if reserve_materials:
						break
			if made and reserve_materials:
				break
	auto_deploy(reserve_materials)


# ───────── 11/15 군략 카드 (docs/군략_카드_초안.md · scripts/tactics.gd 규칙 · scripts/tac_rt.gd 전투) ─────────

## 11/19 사용자: 군략의 기본은 돌진 · 방어 · 기동을 하나씩 채워 놓는다 —— 단계 1 · 2 · 3 = 돌격 · 방진 · 우회 (tactics.json rule.plan).
## 가진 카드만, 놓을 수 있는 칸에만 놓는다 (못 놓는 칸은 빈 채로)
func tk_default_plan() -> Array:
	var p := ["", "", ""]
	var want: Array = Tac.data().rule.get("plan", [])
	for i in mini(want.size(), p.size()):
		var id := str(want[i])
		if Tac.plan_block(p, tk_hand, i, id) == "":
			p[i] = id
	return p


## 처음 상태 —— 기본 3장 (돌격 · 우회 · 방진), 계획은 돌격 · 방진 · 우회로 채워 둔다
func tk_reset() -> void:
	tk_hand = {}
	for id in Tac.data().rule.start:
		tk_hand[str(id)] = 1
	tk_plan = tk_default_plan()
	tk_offer = []
	tk_hist = []
	tk_perm = {}
	tk_more = false
	tk_reroll = 0
	tk_draw = 0
	tk_rolls = 0
	rs_offer = []
	rs_done = {}


## 불러오기 —— 옛 저장(키 없음)은 처음 상태. JSON 숫자(float)는 int 로
func tk_load(d: Dictionary) -> void:
	if not d.has("tk_hand") or not (tk_hand is Dictionary):
		tk_reset()
		return
	var h := {}
	for k in tk_hand:
		if Tac.has(str(k)):
			h[str(k)] = int(tk_hand[k])
	tk_hand = h
	tk_plan = Tac.norm(tk_plan)
	if tk_plan == ["", "", ""]:      # 11/19 세 칸이 다 빈 옛 저장도 기본으로 채운다
		tk_plan = tk_default_plan()
	tk_offer = (tk_offer if tk_offer is Array else []).map(func(x): return str(x)).filter(func(x): return Tac.has(x))
	if not tac_on:      # 11/27 군략이 꺼졌다 —— 옛 저장 · 옛 서버에 남은 군략 3택1 은 버린다 (연구 3택1 은 그대로)
		tk_offer = []
	tk_more = bool(tk_more)
	tk_reroll = int(tk_reroll)
	tk_draw = int(tk_draw)
	tk_rolls = int(tk_rolls)
	if not (tk_perm is Dictionary):
		tk_perm = {}
	if not (tk_hist is Array):
		tk_hist = []
	rs_offer = (rs_offer if rs_offer is Array else []).map(func(x): return str(x)).filter(func(x): return Tac.is_res(x))
	if d.has("rs_done") and rs_done is Dictionary:
		var rd := {}
		for k in rs_done:
			rd[str(k)] = int(rs_done[k])
		rs_done = rd
	else:      # 11/22 옛 저장 —— 영구 효과 이름(tk_perm.notes)으로 고른 연구를 어림 (트리 앞 단계가 이어지게)
		rs_done = {}
		for nm in (tk_perm.get("notes", []) as Array):
			var base := str(nm).get_slice(" (", 0)
			if Tac.is_res(base):
				rs_done[base] = int(rs_done.get(base, 0)) + 1


## 전투에 넘길 내 짐 {p, own, perm}
func tac_load() -> Dictionary:
	return Tac.payload(tk_plan, tk_hand, tk_perm) if tac_on else Tac.payload([], {}, tk_perm)      # 11/27 군략이 꺼지면 연구 영구 부품만


## 11/21 남에게 보이는 군략 —— 늘 켜짐 · 영구 효과 이름 · 지난 대전 계획 (Tac.pub). 서버 방 정보 seats[].tk · 군략 현황 화면
func tk_pub() -> Dictionary:
	return Tac.pub(tk_hand, tk_perm, tk_hist) if tac_on else {}


## 11/21 남의 단계 계획을 보여도 되는 단계 (서버 Room.info 의 seats[].plan · 화면 tac_ui 가 같이 쓴다).
## 계획은 동시 선택 —— 고르는 동안(아침 · 대전 준비)과 그 사이 토벌 단계(대전 준비에 또 바꿀 수 있다)는 가리고 '고르는 중 · 선택 완료'만, 대전 단계(전투가 계산돼 단계마다 뒤집힌다)와 판 끝에는 내용까지.
## 지난 대전 계획(tk_hist) · 늘 켜짐 · 영구 효과는 언제나 보인다. 11/25 유저봇 계획도 사람처럼 가린다 (Room._mirror · TacUI.side_bot · GameScreen.bot_row).
## 토벌 우두머리 계획만 그날 고정이라 언제나 보인다 (받아치는 퍼즐)
static func tk_plan_open(stage: String) -> bool:
	return stage in ["evening", "over"]


## 봇 계획 —— 손패는 사람과 같은 규칙(기본 3장 + 지난 날 수만큼 3택1, 씨앗 hsd), 계획은 씨앗 sd (같은 봇 · 페이즈면 같다)
static func bot_plan_load(cards: Array, p_idx: int, sd: int, hsd: int) -> Dictionary:
	if not tac_on:
		return {}
	var r := RandomNumberGenerator.new()
	r.seed = sd
	return Tac.hand_load(cards, Tac.sim_hand(cards, p_idx / 3, hsd), r)


## 오늘 토벌 우두머리의 계획 —— 그날 · 페이즈로 정해진다 (전투 탭에 미리 보인다 —— 받아치는 퍼즐)
func quest_plan() -> Array:
	return quest_load().p


## 우두머리 짐 —— 손패는 사람과 같은 규칙(지난 날 수만큼 3택1, 그날 씨앗), 계획은 그날 · 페이즈 고정
func quest_load() -> Dictionary:
	var q = quest_roster()
	var cards: Array = q.cards if q != null else []
	var r := RandomNumberGenerator.new()
	r.seed = DB.mix_seed(day + 101, phase, 23)
	return Tac.hand_load(cards, Tac.sim_hand(cards, day, DB.mix_seed(day + 101, 0, 19)), r)


## i 칸(0 ~ 2)에 카드를 놓는다 —— 빈 글이면 비운다. 규칙에 어긋나면 까닭 알림
func set_plan(i: int, id: String) -> bool:
	if not tac_on:      # 11/27 군략이 꺼졌다 —— 옛 클라이언트의 계획 명령은 조용히 거른다
		return false
	var p := Tac.norm(tk_plan)
	var why := Tac.plan_block(p, tk_hand, i, id)
	if why != "":
		toasts.append([why, "bad"])
		return false
	p[i] = id
	tk_plan = p
	return true


## 대행 · 자동 진행 —— 계획이 비었으면 손패로 채운다
func tk_auto() -> void:
	if not tac_on or Tac.norm(tk_plan) != ["", "", ""]:
		return
	var r := RandomNumberGenerator.new()
	r.seed = DB.mix_seed(int(rng.seed), phase_idx(), 41)
	tk_plan = Tac.bot_plan(board, tk_hand.keys(), r, tk_hand)


## 3택1 씨앗 —— 본 난수(rng)를 쓰지 않아 다른 진행의 난수 순서가 그대로다
func _tk_rng(salt: int) -> RandomNumberGenerator:
	tk_rolls += 1
	var r := RandomNumberGenerator.new()
	r.seed = DB.mix_seed(int(rng.seed) + tk_rolls, phase_idx(), salt)
	return r


## 하루 끝 —— 안 고른 3택1 은 첫 카드를 받고(사라지지 않게) 새 3택1 을 편다. 둔전 군량
func tk_day_end() -> void:
	if not tac_on:      # 11/27 군략이 꺼져도 연구 3택1 · 둔전 군량은 돈다
		tk_offer = []
	if not tk_offer.is_empty():
		var id := str(tk_offer[0])
		pick_tac(id)
		toasts.append(["안 고른 군략 3택1 —— 「%s」%s 받았습니다" % [id, Battle.eul(id).substr(id.length())], "gain"])
	if not rs_offer.is_empty():
		var rid := str(rs_offer[0])
		pick_res(rid)
		toasts.append(["안 고른 연구 3택1 —— 「%s」%s 받았습니다" % [rid, Battle.eul(rid).substr(rid.length())], "gain"])
	var gd := int(tk_perm.get("grain_day", 0))
	if gd > 0:
		grain += gd
	tk_new_offer()


## 11/22 아침마다 군략 3장(연구 「군략 연구」면 4장) → 이어서 연구 3장 (옛: 군략 2장 + 능력치 · 경제 1장)
func tk_new_offer() -> void:
	var n := 4 if tk_more else 3
	tk_more = false
	tk_offer = Tac.offer(board, tk_hand, n, _tk_rng(29), false) if tac_on else []      # 11/27 군략이 꺼지면 연구 3택1 만
	rs_offer = Tac.res_offer(board, rs_done, 3, _tk_rng(43))


## 연구 고르기 —— 효과는 능력치 · 경제 카드와 같은 길(_tk_econ), 트리 횟수 기록
func pick_res(id: String) -> bool:
	if not rs_offer.has(id):
		return false
	rs_offer = []
	rs_done[id] = int(rs_done.get(id, 0)) + 1
	_tk_econ(Tac.card(id))
	return true


func pick_tac(id: String) -> bool:
	if not tac_on or not tk_offer.has(id):      # 11/27 군략이 꺼지면 군략 3택1 고르기도 없다 (옛 클라이언트 명령)
		return false
	tk_offer = []
	var c := Tac.card(id)
	if str(c.get("kind", "")) == "econ":
		if Tac.is_res(id):      # 11/22 옛 저장의 3택1 에 남은 능력치 · 경제 카드 —— 이제 연구라 트리 횟수에도 센다
			rs_done[id] = int(rs_done.get(id, 0)) + 1
		_tk_econ(c)
	else:
		tk_hand[id] = int(tk_hand.get(id, 0)) + 1
	return true


## 기책 —— 3택1 을 다시 굴린다 (같은 장 수)
func reroll_tac() -> bool:
	if not tac_on or tk_reroll <= 0 or tk_offer.is_empty():
		return false
	tk_reroll -= 1
	tk_offer = Tac.offer(board, tk_hand, tk_offer.size(), _tk_rng(31), false)
	return true


## 능력치 · 경제 카드 —— 즉시 또는 영구 (tk_perm)
func _tk_econ(c: Dictionary) -> void:
	var notes: Array = tk_perm.get("notes", [])
	for part in c.fx:
		var v := float(part.get("v", 0))
		match str(part.k):
			"perm":
				var pp: Dictionary = (part.part as Dictionary).duplicate(true)
				var nm := str(c.id)
				if bool(part.get("rand_tag", false)):
					var tags: Array = DB.D.TAGORDER
					var t: String = tags[_tk_rng(37).randi() % tags.size()]
					pp["who"] = [t]
					nm += " (%s)" % t
				var parts: Array = tk_perm.get("parts", [])
				parts.append(pp)
				tk_perm["parts"] = parts
				notes.append(nm)
			"start_morale":
				tk_perm["morale"] = int(tk_perm.get("morale", 0)) + int(v)
				notes.append(str(c.id))
			"grain":
				grain += int(v)
			"draw":
				# 11/25 자동 징집: 이번 단계 기본패를 이미 받았으면(준비 단계가 열리자마자 받는다) 다음 징집까지 미루지 않고 바로 더 받는다 ——
				# 예전에 징집을 누르기 전에 징병을 고르면 그 징집에 더해졌던 것과 같은 몫 (last_draw 에 이어 붙여 공개 연출이 더 받은 만큼 보여 준다)
				if drawn:
					last_draw.append_array(_draw_cards(int(v)))
				else:
					tk_draw += int(v)
			"ticket":
				var pl := pick_list()
				add_ticket(int(pl[0].t) if not pl.is_empty() else 3, int(v))
			"hp_cut":
				tk_perm["hp_cut"] = minf(0.6, float(tk_perm.get("hp_cut", 0.0)) + v)
				notes.append(str(c.id))
			"hp":
				hp = mini(HP_MAX, hp + int(v))
			"more":
				tk_more = true
			"reroll":
				tk_reroll += int(v)
			"grain_day":
				tk_perm["grain_day"] = int(tk_perm.get("grain_day", 0)) + int(v)
				notes.append(str(c.id))
	tk_perm["notes"] = notes


## 군의 —— 패배 민심 피해 배율
func hp_cut_mul() -> float:
	return 1.0 - float(tk_perm.get("hp_cut", 0.0))


## 전투 뒤 —— 약탈 군량, 대전이면 내 계획 계열 기록(상대 화면용) · 혼자 하기 봇 상대의 계획도
func tk_after_battle(bt: Dictionary, res: Dictionary) -> void:
	var tr = res.get("tac")
	if not (tr is Dictionary):
		return
	var g := int((tr.get("grain", {}) as Dictionary).get("A", 0))
	if g > 0:
		grain += g
		toasts.append(["약탈 —— 군량 +%d" % g, "gold"])
	if str(bt.get("kind", "")) != "pvp" or not tac_on:      # 11/27 군략이 꺼지면 대전 계획 기록도 없다
		return
	tk_hist = tk_hist_push(tk_hist, tr, "A")
	if bt.has("bot") and not mp:
		var b: Dictionary = bots[int(bt.bot)]
		b["tk_hist"] = tk_hist_push(b.get("tk_hist", []), tr, "B")


## 최근 두 판 기록에 한 판을 더한다 —— 결과의 단계 기록(tac.log)에서 그 진영이 낸 카드 id (없으면 빈 글).
## 11/21 계열 → 카드 id: 전투에서 이미 뒤집혀 공개된 카드라 군략 현황에 이름까지 보인다 (옛 저장의 계열 글은 화면이 계열로 읽는다 —— tac_ui.hist_line)
static func tk_hist_push(h: Array, tr: Dictionary, cp: String) -> Array:
	var fs := []
	for e in tr.get("log", []):
		fs.append(str((e.get(cp, {}) as Dictionary).get("id", "")))
	var out := [fs] + h
	return out.slice(0, 2)
