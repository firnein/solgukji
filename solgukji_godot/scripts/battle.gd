class_name Battle
extends RefCounted
## 전투 엔진 —— 원본 runBattle() 이식. 판정과 계수는 원본과 같다.
## 원본의 텍스트 로그에 연출용 필드를 더했다:
##   fx  : phys / int / morale / heal / buff / status / tick / cleanse / dodge / skill / rout / turn / end
##   a   : 행동한 유닛 key,  f : 대상 유닛 key,  n : 병력 수치,  m : 사기 수치,  st : 상태이상 종류
##   ai  : 행동 묶음 번호 (한 유닛의 한 차례 행동, 또는 턴 끝 정산),  ph : act / end,  who : 행동한 유닛 key
##   turn: 몇 번째 턴인지 —— 실시간 연출은 이 셋으로 행동을 시간축에 다시 깐다
##   s   : 이벤트 직후 모든 유닛의 [병력, 사기, 생존, 상태이상 목록] 스냅샷

const Kit := preload("res://scripts/kit.gd")      # 11/27 장수 키트 Q · W · E · R · P (class_name 없이)
const MYTH_AMP := 1.3     # 신화 장수가 제 유니크를 들면 아이템 효과 배율 (11/2 1.6 → 1.3 하향)
## 턴 배율 —— 솔국지 확장 (10/30). 전투를 이만큼 더 많은 턴으로 늘린다 (같은 등급 평균 4~10턴 → 15턴 안팎).
## 매 턴 반복되는 것(피해 · 회복 · 상태이상 확률 · 지속 턴)은 pace 로 나눠지거나 턴당 비율이 같아 그대로 둔다.
## 한 판에 한 번뿐인 것은 이만큼 키운다 —— 고유기 위력 · 고유기와 전투 시작 효과와 군령의 지속 턴 · 군령 사기.
## 이만큼 천천히 차는 것 —— 고유기 게이지 · 군령 포인트 · 같은 진영 고유기 간격. 턴마다 굴리는 패주 확률은 전체 빈도가 같게 줄인다.
## 턴 상한(원본 K.cap 20)과 첫 턴 기병 돌격 · 첫 공격 보너스도 이만큼 늘린다. 바꿀 때는 set_turn_mul().
## 등급마다 전투 길이가 달라(배율 3 에서 고급 10턴 · 초월 28턴) 전투에 나온 카드의 평균 등급으로 배율을 고른다 —— 어느 등급이든 15턴 안팎.
const BASE_PACE := 0.35
const MORALE_MAX := 150.0      # 12/2 사용자: 사기 상한 200 → 150 (morale_mul 최대 ×1.2). 사기를 올리는 곳은 모두 이 값으로 자른다
const TURN_MUL := {1: 4.9, 2: 4.9, 3: 4.9, 4: 5.9, 5: 3.7, 6: 2.8, 7: 3.75, 8: 9.8}   # 10/30 시너지 없앤 뒤 다시 맞춤
static var auto_turn := true      # 전투마다 평균 등급으로 배율을 고른다 (점검 장면이 --tmul 로 고정하면 false)
static var turn_mul := 3.0
## 전투 속도 —— 솔국지 확장 (원본에 없음). 턴마다 흐르는 양(병력·사기 피해, 지속 피해, 회복)을 모두 이만큼 곱한다. = BASE_PACE / turn_mul
## 원본 계수 그대로면 같은 등급끼리 2~3턴에 끝나 상태이상·디버프가 쓸 틈이 없다. 0.35 면 같은 등급끼리 평균 4~11턴
## (tests/turns.tscn). 비율은 그대로라 원본의 균형(피해 대 회복, 직접 대 지속)은 유지된다. 일회성 기준값
## (반파·괴멸 사기 하락, 패주 확률, 처형 문턱)은 바꾸지 않는다.
static var pace := BASE_PACE / 3.0
var _sg = null             # 11/19 장수 개성 (sig_rt.gd) —— 실시간 엔진이 개성 키가 있는 판에만 만든다
static var sig_enabled := true
static var atk_up := 2.125   # 11/19 사용자: 전체 공격력을 올려 판 길이를 줄인다 —— 직접 피해(평타 · 기술 · 고유기)에만 곱한다. 11/28 1.25 → 1.6 (×1.28) → 2.125 (×1.7, 사용자 "체력이 7만인데 서로 백딜씩 언제 죽여")
static var dot_up := 1.7     # 11/28 지속 피해(화상 · 출혈 · 불길 폭발)도 직접 피해와 같은 폭으로 (사용자 "지속피해도 올리고")
## 11/22 사용자 "전투가 너무 빨리 끝난다" (불멸 · 신화 판 30초 이상) —— 판의 평균 등급(tier_avg)으로 고르는 직접 피해 배율. 표 사이는 잇고, 표 아래 등급은 1.
## 한 판의 모든 부대에 같은 값이라 카드 사이 β 는 그대로다 (tests/battle_len 으로 잰다)
static var len_dmg := {}      # 11/29 사용자 "판 평균 등급에 따른 피해배율 다 1로 해봐" (옛 {4: 0.75, 5: 0.5, 6: 0.55, 7: 0.4, 8: 0.45} —— 신화 · 불멸 판 피해가 0.4~0.45 배라 한 번에 200~300 만 들어갔다). 비면 len_dmg_for = 1
var _len_k := 1.0


static func len_dmg_for(t: float) -> float:
	if len_dmg.is_empty():
		return 1.0
	var ks: Array = len_dmg.keys()
	ks.sort()
	if t <= float(ks[0]):
		return lerpf(1.0, float(len_dmg[ks[0]]), clampf(t - float(ks[0]) + 1.0, 0.0, 1.0))      # 첫 등급 한 칸 아래에서 1 로 잇는다
	for i in range(ks.size() - 1):
		if t <= float(ks[i + 1]):
			return lerpf(float(len_dmg[ks[i]]), float(len_dmg[ks[i + 1]]), (t - float(ks[i])) / float(ks[i + 1] - ks[i]))
	return float(len_dmg[ks[-1]])


static func set_turn_mul(m: float) -> void:
	turn_mul = m
	pace = BASE_PACE / m


## 평균 등급 t 의 턴 배율 —— 표 사이는 잇는다
static func turn_mul_for(t: float) -> float:
	var lo := clampi(floori(t), 1, 8)
	var hi := clampi(lo + 1, 1, 8)
	return lerpf(TURN_MUL[lo], TURN_MUL[hi], clampf(t - lo, 0.0, 1.0))


## 그 등급 전투의 pace (카드 설명의 턴당 수치용)
static func pace_for(t: float) -> float:
	return BASE_PACE / turn_mul_for(t)


## 한 판에 한 번뿐인 효과의 턴당 세기 (고유기 · 군령 설명용) —— 턴 배율과 상관없이 같다
static func burst() -> float:
	return pace * turn_mul
## 사기는 '결과' —— 솔국지 확장. 책략 한 대마다 능력치에 비례해 사기를 깎던 것(원본 K.morale)을 없앴다.
## 사기 통은 등급과 관계없이 100 이라 낮은 등급에선 그 피해가 거의 0 이었고(책사가 약한 까닭), 높은 등급에선 과했다.
## 대신 책략은 병력 피해가 int_troop 배로 오르고, 패주는 병력이 꺾여도 일어난다(rout_hp 아래, 비율에 따라).
## 스킬·고유기·특기의 고정 사기 효과, 아군 이탈·반파 충격, 역병 같은 '사건'은 그대로다.
static var int_troop := 1.7
static var rout_hp := 0.3          # 병력이 이 비율 아래면 턴 끝마다 패주를 굴린다
static var rout_hp_slope := 1.5    # (rout_hp - 남은 비율) × 이만큼 —— 10% 남으면 30%
static var rout_keep := 0.5        # 11/28 사용자: 병력이 이 비율 넘게 남은 부대는 사기가 바닥이어도 사기 패주를 굴리지 않는다 (사기 낮음 → 능력치 감소는 그대로 · 결전 · 총붕괴도 같다). 1.0 이면 예전처럼
static var ults_enabled := true     # 고유기 켜기 (밸런스 비교용으로 끌 수 있다)
static var passives_enabled := true  # 특기(개인·단체) 켜기
static var temper_enabled := true    # 11/7 고유기 기질 —— 장수별 게이지 원천 · 발동 조건 (끄면 모두 같은 원천 · 시간 대기만)
static var fire_enabled := true      # 화공 계열 켜기 (솔국지 확장 —— 비교용으로 끌 수 있다)
static var water_enabled := true     # 수공 계열 켜기 (수몰 이감 규칙 포함)
static var axis_off := {}            # 특기 축 끄기 (점검용) —— {"물리": true, …} 이면 그 축의 특기가 붙지 않는다
static var axis_off_camp := ""       # 축 끄기를 한쪽 진영에만 ("A" · "B", 비우면 양쪽) —— 점검할 덱 쪽만 끄려고
static var tr_mul := {"A": 1.0, "B": 1.0}      # 진영 병력 배율 —— Run.simulate · BattleView 가 전투 전에 넣고 뒤에 되돌린다 (11/6)
static var myth_power := 1.0     # 신화 능력치 배율 (속도 제외) —— 11/2 사용자: 단순 전투력은 1.15, 대신 위세(data/myth_aura.json)로 판을 바꾼다. 11/8 신화 몸값: 1.0 (카드 수치만으로 불멸의 공격 ×1.17 · 방어 ×1.21)
static var aura_enabled := true   # 위세 켜기 (비교용)
static var myth_troop := 1.0    # 11/8 신화 몸값 —— 신화 병력 배율 (mk_unit). 11/29 사용자 "병력 배율은 왜 또 있어 빼고" 0.75 → 1.0 (병력은 카드 숫자 그대로 —— 신화 7만~9만)
static var paeup_enabled := true   # 11/8 패업 켜기 (비교용 —— 끄면 모두 불발)
static var paeup_camp := ""       # 11/10 점검용 —— 한쪽 진영만 패업 ("A" · "B", 비우면 양쪽). 위세는 그대로 (tests/card_value mirror)
static var aura_camp := ""        # 한쪽 진영만 위세 ("A" · "B", 비우면 양쪽) —— 점검용
static var synergy_enabled := false  # 세력 · 병종 시너지 (원본 SYN · TAGSYN) —— 10/30 사용자 결정으로 끔. 덱의 개성은 특기 · 기술이 맡는다
static var cut_enabled := true       # 수치 깎기 켜기 (위축 · 산란 · 파갑 —— 솔국지 확장)
static var guard_enabled := true     # 철벽 계열 켜기 (방진 · 반격 · 사수 —— 솔국지 확장)
static var counter_charge := false   # 반격을 맞은 쪽도 고유기 게이지가 차는가 —— 차면 반격이 적 고유기를 앞당겨 철벽이 손해를 봤다(10/29 측정)
static var scheme_enabled := true    # 계략 계열 켜기 (혼란 걸기 · 키우기 · 옮기기 · 미인계)
## 11/25 혼란 연쇄 방지 (사용자: 혼란이 거듭 걸려 고등급 장수도 아무것도 못 하고 죽는다) —— tests/confuse_guard
##  ① 내성: 혼란이 풀리면 max(cf_imm_min, 겪은 혼란 × cf_imm_mul) 초 동안 다시 걸리지 않는다. 혼란 중에 또 걸어도 늘지 않는다
##  ② 등급 저항: 6급 이상은 혼란 지속이 짧다 (실시간 엔진 —— 혼란을 초 단위로 끝낸다. 턴 엔진은 내성만)
static var cf_guard := true
static var cf_imm_mul := 2.0
static var cf_imm_min := 6.0
static var cf_tier_res := {6: 0.15, 7: 0.30, 8: 0.40}
static var cf_max_sec := 5.0      # 한 번 혼란의 상한 (초) —— 개전 군략 혼란(반목 · 반간 등, 한 번뿐인 효과 배율)이 7급에게도 9 ~ 14초 걸려 한 번에 판의 절반을 날렸다
static var virtue_enabled := true    # 인덕 계열 켜기 (치료 · 분발 · 도원결의 · 단량)
## 11/3 8병종 역할 (사용자: 병종이 제 역할을 못 한다 —— tests/tag_role.tscn: 창병이 탱커 · 딜러를 겸하고 도적은 하는 일이 없었다)
## 창병 = 벽(도발 · 피해는 낮게) · 기병 = 첫 돌격 · 궁병 = 엄호받는 화력 · 도적 = 후열 암살 · 고유기 끊기
## 책사 = 범위 책략 화력 · 유생 = 치료 전담 · 모사 = 사기 깎기 (11/27 사용자: 상태이상 전담 술사는 없앴다 —— 장수는 책사 · 유생 · 모사로 옮김)
static var tag_roles := true
## 11/29 사용자 "회피 같은 거는 특기나 스킬 쪽에 묻어야지 저런 식으로 히든 요소로 들어가면 안 됨" —— 병종이면 저절로 붙던 숨은 효과를 끈다 (docs/숨은효과_제거_1129.md).
##   도적 물리 45% 회피 · 창병 70% 반격(둘 다 병종 시너지 cap —— 10/30 시너지를 끈 뒤로는 이미 죽은 길) · 도적이 맞히면 상대 고유기 게이지 −5 · 기술 충전 −0.15 · 키트 기술 대기 +0.3초.
##   그 몫은 키트 칸 P 의 보이는 수치(data/kit.json p.m —— dodge 회피 · jam 교란)로 일부 장수에게만. true 면 예전 그대로
const HIDDEN_CLASS_ON := false
static var hidden_class_on := HIDDEN_CLASS_ON
const JAM_CHARGE := 0.03      # 교란(jam) 1점마다 깎는 기술 충전 (옛 도적 5 → 0.15 와 같은 비)
static var sk_split := true      # 11/23 사용자: 기술마다 충전 따로 (끄면 11/3 방식: 하나를 나눠 쓴다)
static var sk_rotate := true     # 11/23 기술 고르기 —— 조건 맞는 기술 중 덜 쓴 것을 노리고 그 비용까지 기다린다 (끄면 예전: 앞에서부터 비용 되는 첫 기술)
## 11/6 밸런스: 기병 3장 덱 30% → 돌격 뒤 배율 0.8 → 0.9 · 전체 0.9 → 1.0, 책략계 피격 감면(int_guard)은 방어 통합으로 대신
## (11/8 ROLE · CHARGE · SPEAR_ATK 는 점검 장면 tests/mono_league 가 바꿔 볼 수 있게 static var)
## 11/8 병종 균형: 유생 치료 schol_heal 1.6 → 0.6 (몰빵 리그전 유생 덱 84% —— 치료가 분발 · 인의 방진을 내내 켰다. 분발 재발동 대기 moved_cd 와 함께).
##   병종마다 준 피해 · 받는 피해 · 사거리 배율(등급 무관 한 값)은 data/cards_ext.json class_guard 의 dmg · taken · range (class_tune), 지원 등급 성장은 sup, 맞붙음 상성은 engage
static var ROLE := {"charge": 2.0, "horse_after": 0.9, "horse_all": 1.0, "int_guard": 1.0, "bow_cover": 1.25, "rogue_vs_int": 1.7, "rogue_vs_bow": 1.3, "rogue_all": 0.92,
	"rogue_gauge": 5.0, "rogue_charge": 0.15, "strat_int": 2.4, "schol_heal": 0.6, "schol_int": 1.3,      # 11/6 밸런스: 유생 3장 덱 70% → 치료 2.5 → 2.0 (11/27 술사 몫 occul_heal · occul_status · occul_int 는 병종과 함께 없앴다)
	"schem_morale": 2.2, "schem_int": 2.0}      # 12/2 schol_heal · schem_morale 은 전투에서 읽지 않는다 (카드 수치로 녹임 —— DB.FOLD_HEAL · FOLD_MORALE)
## 낮은 등급 책략계 피해 (원본은 높은 등급에서야 책략이 세다 —— 희귀 책략계 3장 덱 승률 13~33%) · 기병 첫 돌격도 등급마다
const INT_LOW := {3: 1.6, 4: 1.6, 5: 1.3, 6: 1.1}
## 높은 등급 책사 책략 배율 —— 11/5 사용자: 책사계가 너무 약하다 (불멸 책사 피해 0.44 · 팀 평균 1.0)
const STRAT_HI := {7: 1.6, 8: 1.6}
static var CHARGE := {3: 1.15, 4: 1.15, 5: 1.3, 6: 1.45, 7: 1.7, 8: 1.9}
## 창병 피해 배율 —— 낮은 등급일수록 선호 자리 보너스(공격 ×1.22)가 커 더 낮춘다
static var SPEAR_ATK := {3: 0.45, 4: 0.45, 5: 0.5, 6: 0.55, 7: 0.6, 8: 0.65}
const INT_TAG := ["책사", "유생", "모사"]

static var counter_enabled := true   # 병종 상성 켜기 (솔국지 확장 —— DB.cls_mul)
## 11/8 피해 두 갈래 · 병종 갑옷 · 결계 · 깎기 (docs/역할_재설계_1108.md 9.1, 수치는 data/cards_ext.json class_guard → DB.GUARD)
static var kiin_matchup_share_enabled := true   # 11/10 기인 교변 장합(불리한 상성 피해 −) · 단복 서서(피해 분담) —— 끄면 두 기인은 효과가 없다 (점검 비교용)
static var kiin_fx_off := {}      # 11/26 점검용 (tests/kiin_value) —— "진영:칸" → 1: 그 기인의 기인 기능만 끔 · 2: 위세까지 끔. 기본 빔 = 지금 그대로
static var shield_enabled := true    # 끄면 예전 판정 그대로 (지문 비교 · 점검용)
static var side_trait := {"A": {}, "B": {}}    # 토벌 우두머리 성질 {t: armor · ward · mix, v} —— tr_mul 처럼 Run.simulate · BattleView 가 전투 전에 넣고 뒤에 되돌린다
static var guard_over := {}          # 점검용 병종 막 덮어쓰기 {병종: 값} (--guard=창병:0.3,…) —— 물리 병종은 갑옷, 책략 병종은 결계
## 11/8 병종 균형 —— 병종 단위 배율 (data/cards_ext.json class_guard 의 dmg 준 피해(건 화상 · 출혈 포함) · taken 받는 피해 · range 원거리 사거리: {병종: 배율 또는 {등급: 배율}}).
## 점검 장면은 tune_over 로 덮어쓴다 (--set=dmg:창병:1.2 → {"dmg": {"창병": 1.2}})
static var tune_over := {}
## 11/8 분발 재발동 대기 (턴) —— 0 이면 예전처럼 치료받을 때마다 분발 · 인의 방진을 늘려 준다.
## 1 이상이면 분발은 새로 일어날 때만 걸리고(늘리지 않는다) 끝난 뒤 이만큼 지나야 다시 —— 여러 유생이 치료를 겹쳐 분발 · 방진이 내내 켜지던 것을 끊는다
static var moved_cd := 4

## 전투 중 개입 —— 고유기 직접 발동과 군령.
## 입력은 [행동 번호, 진영, 종류, 값]. 같은 시드 + 같은 입력이면 언제나 같은 결과다(결정적).
## 화면은 입력이 생길 때마다 처음부터 다시 계산한다 —— 입력 앞부분은 똑같이 나오고 뒤만 달라진다.
## 정책: auto(충전되면 제 차례에 바로 · 군령은 늘 돌격) · smart(상황을 보고 끼어든다) · manual(입력만)
##       tac:<고유기>:<군령> —— 덱 주인이 정하는 비동기 상대 AI 전술. smart = tac:영리:영리
##         고유기  즉시(차면 바로) · 영리(값어치 볼 때) · 위기(아군이 꺾였을 때만)
##         군령    공세(늘 돌격) · 영리(상대를 보고) · 수비(방진·재정비로 버틴다)
const GAUGE_ACT := 30.0       # 제 차례마다 —— 11/9 56 으로 올렸다가 되돌림: 공통 시간 몫을 키우니 토벌(적 우두머리 · 잡병)도 고유기를 너무 써 사용자 덱 토벌 승률이 0% 로 무너졌다. 발동률 차이는 기질 가중치(act · wait)로만 맞춘다
const GAUGE_HIT := 80.0       # 병력을 잃은 비율 × 이만큼
const GAUGE_HIT_FLAT := 2.0   # 11/19 사용자: 모든 병종이 맞을 때 일정 기가 찬다 —— 타격마다 이만큼 더 (기질 · 등급 무관. 반격으로 맞은 것은 counter_charge 를 따른다)
const GAUGE_DEAL := 6.0       # 때릴 때마다
## 교란은 실제 잃은 병력 1%당 사기 2를 넘지 않는다. 막아 낸 잔타로 사기만 붕괴하는 문제 방지.
const JOLT_PER_HP_PERCENT := 2.0
## 11/7 고유기 기질(temper) —— 사용자: 발동 조건을 단순 시간 대기만이 아니라 장수별로. 장수마다 기질 하나 (data/ultimates.json "temper", 없으면 temper_of 규칙):
##   맹장 = 때릴 때 차고 적을 무너뜨리면 더, 맞닿은 적이 있을 때 쓴다 · 수호 = 맞을 때 · 아군이 잃을 때 차고 아군이 다쳤을 때 쓴다
##   지략 = 차례마다 꾸준히 + 상태이상을 걸 때, 맞힐 적이 둘 이상일 때 · 저격 = 때릴 때 · 적을 무너뜨릴 때, 병력 60% 아래 적이 사거리 안일 때
##   분노 = 맞을 때 · 아군이 잃을 때 · 아군이 무너지면 크게, 아군이 무너졌거나 자기 병력 70% 아래일 때
## 값: act 차례 배율 · deal 때릴 때 배율 · hit 맞을 때 배율 · ally 아군이 잃은 비율 × GAUGE_HIT 의 몫 · kill 적을 무너뜨리면 + · fall 아군이 무너지면 + · status 상태이상 걸면 + · wait 대기 시간 배율
const TEMPER := {
	## 11/9 사용자: 고유기 발동 횟수 차이가 너무 크다 —— tests/ult_rate(30판) 기질별 발동률 맹장 89 · 66 · 69% vs 지략 58 · 45 · 67 · 저격 56 · 43 · 48 · 수호 74 · 11 · 45% (초월 · 불멸 · 신화),
	## 첫 발동 맹장 22초 vs 저격 · 지략 30초. 맹장을 낮추고(deal 2.2 → 1.7 · kill 25 → 18) 지략 · 저격 · 수호의 꾸준히 차는 몫(act)을 올려 60~75% 로 모은다
	"맹장": {"act": 0.85, "deal": 1.3, "hit": 1.0, "ally": 0.0, "kill": 15.0, "fall": 0.0, "status": 0.0, "wait": 0.9},      # 11/19 wait 1.25 → 0.9: 대기 14.6초라 기 찬 채 기다리다 쓰러져 발동 35% (tests/temper_block)
	"수호": {"act": 2.8, "deal": 0.6, "hit": 1.6, "ally": 0.7, "kill": 0.0, "fall": 40.0, "status": 0.0, "wait": 0.75},     # 11/7 측정: 0.8 · 1.6 · 0.5 · 30 에선 불멸 · 신화 수호가 19~22% 만 터졌다
	"지략": {"act": 2.4, "deal": 0.8, "hit": 0.6, "ally": 0.0, "kill": 0.0, "fall": 0.0, "status": 14.0, "wait": 0.8},
	"저격": {"act": 2.2, "deal": 2.2, "hit": 0.8, "ally": 0.0, "kill": 40.0, "fall": 0.0, "status": 0.0, "wait": 0.75},     # 11/7 측정: 0.8 · 1.6 · 35 에선 26~44% · 첫 발동 30초
	"분노": {"act": 1.2, "deal": 1.2, "hit": 1.4, "ally": 0.6, "kill": 0.0, "fall": 40.0, "status": 0.0, "wait": 1.1},
}
const TEMPER_FREE := 11.0     # 전투 이 초(턴 엔진은 6턴)가 지나면 기질 발동 조건 없이 —— 쓰지도 못하고 끝나지 않게 · 11/30 22 → 11 (판 길이 15~20초)
const ULT_CHARGES := {5: 1, 6: 3, 7: 3, 8: 3}   # 일반 전설 미니는 1회. 기인은 기존 초월 기준 3회.
static var legend_minis_enabled := true # 실험용 비교 손잡이. 일반 게임에서는 켜 둔다.
## 고유기 횟수 —— 기인은 등급 번호가 전설(5)이라 표에 없어 1번이 되던 것 (11/21): 대기 시간(first) · 한 방 상한처럼 초월 값을 쓴다
static func ult_charges_of(c: Dictionary) -> int:
	return int(ULT_CHARGES.get(6 if str(c.get("kind", "")) == "kiin" else int(c.tier), 1))
## 11/7 고유기 재사용 체감 —— 쓴 뒤 게이지 0 에서 다시 모으되 n번 쓴 장수는 기 모이는 속도 × reult_decay^n, 다음 발동은 제 대기 시간 × reult_wait 가 지나야.
## 목표(사용자): 두 번째 발동은 가끔(장수 20~30%), 세 번째는 거의 없음, 전투 길이 35초 안팎. 사람이 누르는 can_ult 도 같은 규칙
static var reult_decay := 0.7      # 11/7 측정: 2회 이상 발동 초월 9 · 불멸 4 · 신화 3%, 3회 0~1% —— 두 번째를 제 속도로 해도 같았다(전투 36~42초에 첫 발동 22~25초라 시간이 한계). 목표 20~30% 는 사용자 결정
static var reult_wait := 0.5
## 11/7 고유기 밸런스 2차 (사용자: "발동이 잦은 장수가 많다(주태 등) · 고유기 한 방으로 게임이 그냥 끝난다(신화 주유) · 거의 모든 범위에 효과가 있다")
## 고유기 한 방 상한 —— 고유기 한 번이 한 부대에서 앗는 병력은 그 부대 최대 병력의 이 몫까지 (쓴 장수 등급별, 기인은 초월 값). 처형 · 화상 같은 지속 피해는 따로.
## 높은 등급 고유기가 낮은 등급 부대(희귀 · 기인)를 한 번에 지우던 것 (리그전 덱: 한 부대 30% 넘게 7% · 50% 넘게 3% · 최대 100%)
## 측정(리그전 덱 40판): 한 부대 30% 넘게 7 → 2% · 50% 넘게 3 → 0% · 최대 100 → 30% · 고유기 한 번에 무너진 부대 0.22 → 0.12. 같은 등급끼리는 거의 걸리지 않는다(30% 넘는 피해 0~2%)
static var ult_cap := {5: 0.15, 6: 0.25, 7: 0.25, 8: 0.3}

static func ult_cap_for(tier: int, mini := false, cap_bonus := 0.0) -> float:
	var base := float(ult_cap.get(5 if mini else clampi(tier, 6, 8), 0.0))
	return base + cap_bonus if base > 0.0 else 0.0
## 기질별 재발동 대기 배율 —— 없으면 reult_wait. 수호 · 분노는 아군이 다칠수록 기가 차서 늘 먼저 차 있고, 같은 진영 고유기 순번(먼저 찬 장수부터)만 기다리다
## 판 후반에 거듭 터졌다 (기준 60판: 주태(초월) 보유 부대당 1.27번 · 2회 이상 36%, 하후돈 · 마초 · 장비(불멸) 0.96~1.22번 —— 등급 평균 0.65 · 0.53).
## 재사용 감쇠를 0.55 로 낮추거나 쓴 뒤 아군 피해로 받는 기를 절반으로 해도 주태는 그대로였다(1.26번 · 31%) —— 기가 아니라 시간으로 막는다
## 측정(30판 짝 비교): 수호 ×2.5 · 분노 ×2.0 —— 주태 1.26 → 1.08번 · 2회 이상 31 → 13% · 재발동 간격 24 → 35초, 하후돈 2회 이상 18 → 5%. 다른 기질 · 등급 평균은 그대로
static var reult_temper := {"맹장": 0.4, "수호": 3.3, "지략": 0.56, "저격": 0.57, "분노": 1.55}
var _ult_by: Unit = null       # 지금 고유기를 쓰는 장수 (상한 등급)
var _ult_taken := {}           # 이번 고유기에 부대마다 잃은 병력 (상한용)
## 11/11 인연 합동 고유기 (RtBattle) —— 켜면 한 장수가 기를 모을 때 같은 인연의 게이지 찬 아군(최대 둘)이 합류해 함께 터진다.
## 합동 한 번이 한 부대에서 앗는 병력은 (합류한 장수 중 가장 큰 ult_cap) × inyeon_cap_mul 까지 (장수 개별 상한도 그대로)
static var inyeon_enabled := true
static var inyeon_cap_mul := 1.5
static var inyeon_cap_n := {}      # 11/22 연쇄 인원(대표 포함, 터지기 시작할 때)별 합동 상한 배수 —— 없는 인원은 inyeon_cap_mul (기인이 연 연쇄는 × yeon_kiin_cap_mul / inyeon_cap_mul)
var _ult_grp := {}             # 지금 터지는 합동 고유기 {members, taken, ...} (비면 단독 고유기)
var _ult_extra := {}           # 이번 고유기 사건('ult')에 덧붙일 항목 (합동이면 inyeon · mates · lead)
var _ult_amp_x := 1.0          # 11/12 인연 주제 —— 기인이 연 연쇄의 마무리 장수 피해 배율 (RtBattle 이 정한다, 평소 1.0)
var _gain_up := {}             # 11/12 인연 주제 —— 유닛 -> [같은 인연 초월 유닛들] (살아 있으면 게이지 inyeon_up_gain 배, RtBattle 이 채운다)
static var inyeon_up_gain := 1.15
const SK_BANK := 2.0       # 일반 기술 충전 상한 —— 조건이 안 맞는 동안 두 번까지 모아 둔다
const ULT_SIDE_GAP := 4       # 같은 진영 고유기 사이 최소 행동 수
const PTS_EVERY := 6          # 행동 6번마다 군령 포인트 1
const PTS_MAX := 3.0
const CMD_COST := 2.0
const CMD_TURNS := 2
const CRISIS_LOSS := 0.35     # 위기 —— 아군 평균 병력 손실이 이만큼 넘거나
const CRISIS_UNITS := 5       #        살아 있는 부대가 이만큼 이하면
static var crisis_amp := 1.3  # 위기에 쓴 고유기 위력 배율 (배수진) —— 점검용으로 바꿀 수 있어 static
static var cmd_links := true   # 특기–군령 연결 켜기 (비교용)
static var cmd_on := false     # 11/12 사용자: 군령은 안 쓴다 —— 돌격 · 방진 · 재정비를 아무도 내리지 않는다 (true 면 예전대로)
## 작전 (덱 주인이 전투 전에 고른다 —— 11/1 덱 감상 전투). 영리가 늘 이기지 않게 작전마다 강점을 하나씩
static var tac_rush_pts := 2.0     # 공세 군령 —— 군령 포인트를 이만큼 들고 시작 (첫 돌격이 바로)
static var tac_rush_atk := 0.25    # 공세 군령 —— 돌격의 공격 상승 +이만큼 (맹진처럼)
static var tac_hold_amp := 1.6     # 위기 고유기 —— 배수진 위력 배율 (영리 · 즉시는 crisis_amp)
static var breach := 0.0      # 돌격 중인 공격자가 무시하는 적 방진 피해 감소 비율 —— 0 이 기본 (올리면 조작 효과가 사라진다, 기획 문서 참고)
const CMDS := {
	"돌격": {"d": "공격 +20% · 방어 -25%", "buffs": [{"stat": "atk", "amt": 0.20}, {"stat": "def", "amt": -0.25}, {"stat": "breach", "amt": 1.0}]},
	"방진": {"d": "받는 피해 -30% · 속도 -10% · 받는 고유기 피해 추가 -35%", "buffs": [{"stat": "guard", "amt": 0.30}, {"stat": "spd", "amt": -0.10}, {"stat": "uguard", "amt": 0.35}]},
	"재정비": {"d": "사기 +9 · 패주 확률 -60%", "buffs": [{"stat": "calm", "amt": 0.6}], "morale": 25.0},     # 사기는 heal_morale 에서 pace(0.35)를 곱해 +9
}


class Unit:
	var strat_aura := 0.0     # 책략 오라 세기 (이웃 책사 · 모사, _settle 마다 갱신)
	var minor_n := -1         # 잔기술 차례 세기 (-1 = 아직 시작 전)
	var c: Dictionary
	var line: String
	var side: String
	var camp: String
	var slot: int
	var key: String
	var item = null
	var item2 = null      # 11/13 갑옷 칸
	var troops: float
	var max: float
	var morale: float
	var syn_atk: float
	var syn_spd: float
	var ts = null           # 병종 시너지 {stat, v, lv}
	var caps := {}
	var regen_up := false
	var fast_side := false
	var buffs := []
	var alive := true
	var hit50 := false
	var hit25 := false
	var sg := {}              # 11/19 장수 개성 상태 (sig_rt.gd —— 맞힌 수 · 제자리 시간 · 물러남 등)
	var sga := {}             # 11/19 장수 개성 오라 몫 {atk · def · spd} —— eff 가 (1 + 값)을 곱한다
	var m := {}               # 특기 수정치 (data/passives.json 의 m 키) —— mv() 로 읽는다
	var avenge_n := 0         # 비장 —— 아군이 무너진 횟수
	var opens := 0            # 첫 공격 보너스를 쓴 횟수 (기신·강행·습격) —— 턴 배율만큼 나눠 쓴다
	var night_used := false   # 야습 —— 첫 공격의 확정 점화를 썼는가
	var cut_used := false     # 쇄갑 —— 첫 물리 공격의 큰 파갑을 썼는가
	var cut := {"atk": 0.0, "int": 0.0, "def": 0.0}   # 수치 깎기 (위축 · 산란 · 파갑) —— 전투 끝까지 쌓이고 0 까지
	var boss := false         # 11/19 토벌 총대장 —— 무너지면 그 진영이 모두 흩어진다 (_boss_setup)
	var shield := {"phys": 0.0, "int": 0.0}   # 11/8 갑옷(받는 물리 피해 −) · 결계(받는 책략 피해 −) —— 병종 기본, 토벌 우두머리는 그날 성질
	var shred := {"phys": {"v": 0.0, "t": 0, "by": ""}, "int": {"v": 0.0, "t": 0, "by": ""}}   # 갑옷 · 결계 깎기 (값 · 남은 턴 · 출처 부대 키) —— 종류별 가장 센 하나. 출처를 Unit 으로 들면 순환 참조가 생겨 키로
	var kill_amp := 0.0       # 기세 —— 적을 무너뜨린 뒤 다음 공격 피해 +
	var chase_turn := -1      # 추격 —— 이 턴에 한 번 더 쳤다
	var in_skill := false     # 기술을 쓰는 중 (신산)
	var cleaving := false     # 휩쓸기 · 파상 피해 중 (다시 번지지 않게)
	var steady_used := false  # 진정 —— 사기 60 아래에서 한 번 추스름을 썼는가
	var moved_next := -999    # 11/8 분발을 다시 받을 수 있는 턴 (moved_cd)
	var stand_used := false   # 사수 —— 방진 중 병력 1에서 버티기를 썼는가
	var countering := false   # 반격 중 (점검 통계용)
	var taken := 0.0          # 받은 병력 피해 합 (결과표 —— 11/3: '처음 − 남은' 은 쓰러진 부대가 모두 최대 병력으로 같아 보였다)
	var theal := 0.0          # 병력 치료 합 (최대 병력 대비 · 점검용)
	var charged := false      # 기병 첫 돌격을 했는가 (11/3 병종 역할)
	var dmg := 0.0
	var dot := 0.0            # 11/9 내가 건 화상 · 출혈이 낸 지속 피해 합 (dmg 에도 들어간다 —— 결과창 준 피해. 기록만, 판정에 안 쓴다)
	var gain := 0.0           # 11/9 결과창 역할 기여 —— 내가 건 갑옷 · 결계 깎기로 아군이 더 넣은 피해 (기록만, 판정에 안 쓴다)
	var mdmg := 0.0
	var heal := 0.0
	var over := 0.0           # 11/19 준 피해 중 남은 병력을 넘친 몫 (기록만)
	var blk := 0.0            # 11/22 내 피해 중 적 갑옷 · 결계에 막힌 몫 (근사 —— 막 뒤 피해 × 막/(1−막). 기록만, 판정에 안 쓴다)
	var htr := 0.0            # 11/19 실제로 되살린 병력 (초과 회복 제외 · 결과창 치료. 기록만, 판정에 안 쓴다)
	var hmo := 0.0            # 11/19 실제로 올린 사기 (상한 MORALE_MAX 넘친 몫 제외 · 기록만)
	var kills := 0
	var last_hit: Unit = null
	var st := []
	var ult = null            # 고유기 (초월·불멸·신화) —— DB.ult_of 참고
	var gauge := 0.0          # 고유기 게이지 (100 이면 준비)
	var ult_ready_t := -1.0   # 게이지가 100 에 닿은 시각 (실시간 엔진) —— 먼저 찬 부대가 먼저 쓴다 (11/6 #14)
	var temper := ""          # 고유기 기질 (11/7, TEMPER 의 열쇠. 고유기가 없으면 빈 글)
	var ult_n := 0            # 이 전투에서 고유기를 쓴 횟수 (11/7 재사용 체감 —— 쓸수록 게이지가 느리게 찬다)
	var ult_tm := -99.0       # 마지막으로 고유기를 쓴 시각 (실시간 엔진, 초)
	var ult_turn := -99       # 마지막으로 고유기를 쓴 턴 (턴 엔진)
	var cf_t0 := -1.0         # 11/25 지금 혼란이 걸린 시각 (풀리면 -1)
	var cf_imm := -99.0       # 11/25 이 시각까지 혼란 내성
	var cf_sec := 0.0         # 11/25 이 판에 혼란으로 보낸 시간 (초 · 기록만)
	var cf_n := 0             # 11/25 이 판에 혼란에 걸린 횟수 (기록만)
	var sk_cnt := {}          # 11/23 기술마다 이 판에 쓴 횟수 (기술 번호 → 수) —— 덜 쓴 기술부터 노린다 (Battle.sk_rotate)
	var sk_ch := []           # 기술 충전 —— 11/3 부터 [0] 하나를 모든 기술이 나눠 쓴다
	var charges := 0          # 남은 고유기 횟수
	# 실시간 엔진(RtBattle) —— 전장 위치와 행동 준비. 턴 엔진은 쓰지 않는다
	var pos := Vector2.ZERO
	var fwd := Vector2.RIGHT
	var tgt: Unit = null      # 지금 노리는 적
	var atb := 0.0            # 행동 준비 (1 이 되면 사거리 안의 적을 친다)
	var retgt := 0.0          # 다음 대상 다시 고르기까지 (초)
	var ran := 0.0            # 마지막 공격 뒤 달려온 거리 (기병 돌격)
	var opened := false       # 11/19 첫 일격을 썼는가 (RtBattle.first_strike)
	var atk_n := 0            # 11/19 공격한 차례 수 (RtBattle.heavy_every —— 몇 번째마다 결정타)
	var atk_act := -1         # 마지막으로 센 차례 번호 (한 차례의 여러 타격은 한 번만 센다)
	# 11/7 군집 강체 (RtBattle) —— 대열 발자국 · 속도
	var hw := 28.0            # 발자국 반폭 (좌우)
	var hd := 28.0            # 발자국 반깊이 (앞뒤) —— 병력에 따라 뒤에서부터 줄어든다
	var hd0 := 28.0           # 처음 반깊이
	var vel := Vector2.ZERO   # 속도 (px/초)
	var block_t := 0.0        # 앞이 막힌 채 지난 시간 (초)
	var steer_side := 0.0     # 11/19 비켜 가는 쪽 (+1 · −1, 0 = 정하지 않음) —— 한 번 고르면 그 길이 막힐 때까지 지킨다 (RtBattle._steer)
	var steer_keep := 0.0     # 막힘이 풀린 뒤에도 같은 쪽으로 비켜 가는 남은 시간 (초)
	var ranged := false       # 원거리(궁병 · 책략계)인가 —— RtBattle.mk_unit 이 한 번 정한다 (11/15 성능: 틱마다 수백 번 묻는다)
	# 11/27 장수 키트 (scripts/kit.gd · kit_rt.gd) —— c(카드) · ult 는 키트 기술 · 바탕 배율을 입힌 사본이다 (원본 DB.C 는 그대로)
	var kit = null            # 강화한 칸 목록 ["q", "w"] (없으면 빈 배열). 키트 장수가 아니면 null
	var kit_p := ""           # 붙은 고유 특기 이름 (특기가 꺼져 있으면 빈 글)
	var kit_pm := 1.0         # 고유 특기 배율 (Kit.p_mul —— 바탕 배율)
	var sk_next := []         # 키트 장수 —— 기술마다 다음에 쓸 수 있는 시각 (재사용 대기, kit_rt)
	var kt := {}              # 키트 효과가 건 상태 (끝 시각 · 깃발 —— 보호 · 표식 · 버팀 · 묶임 · 점찍은 적 …). 키트 장수가 아닌 부대에도 걸린다
	var ult_shift := 0.0      # 고유기 장수 대기에 더하는 초 (키트 —— 늦춤 + · 당김 −)
	var ult_hold := 0.0       # 이 시각까지 고유기를 시작하지 못한다 (키트 —— 늦춤)


var K: Dictionary
var rng := RandomNumberGenerator.new()
var units: Array[Unit] = []
var ev := []
var _ai := 0
var _ph := "act"
var _who := ""
var _turn := 0
var inputs := []              # 받을 입력 [행동 번호, 진영, 종류, 값]
var applied := []             # 실제로 적용된 입력 (재생·검증용)
var rejected := []            # 거절된 입력과 까닭 (점검용)
var policy := {"A": "auto", "B": "auto"}
var act_n := 0                # 지금까지 끝낸 행동 수 —— 입력 시점의 기준
var pts := {"A": 0.0, "B": 0.0}
var cmdm := {"A": {}, "B": {}}    # 특기–군령 연결 (data/passives.json catalog 의 cmd) —— 진영 단위
var _ult_last := {"A": -99, "B": -99}
var _bdone := -1              # 입력 판정(_between)을 마친 행동 번호 —— 사건에 bd 로 적어 화면이 입력 시점을 고른다
var _sk_on := false           # 일반 기술 타격 중 (점검 통계)
var _in_ult := false          # 고유기 타격 중 —— 방진이 이만큼 막는다
var _one := 1.0               # 한 번뿐인 효과(고유기 · 군령 사기)의 세기 배율 —— 그동안 turn_mul
var _long := 1.0              # 한 번뿐인 효과(고유기 · 전투 시작 · 군령)의 지속 턴 배율 —— 그동안 turn_mul
var _myths: Array[Unit] = []   # 위세를 가진 장수 (신화 · 초월 —— 전투 준비 때 모은다)
var _aura_m: Array[Unit] = []  # 그 가운데 특수 효과(m)를 주는 장수 —— mv() 가 더한다
var _tm := 0.0                # 전장 시각(초) —— 실시간 엔진만 쓴다. 사건에 tm 으로 적는다
var tac = null                # 11/15 군략 카드 전투 처리 (scripts/tac_rt.gd) —— 계획이 없는 전투는 null (예전과 같다)
var kit_st := {"A": {}, "B": {}}   # 11/27 장수 키트 강화 상태 (진영별 {카드 id: [강화한 칸 …]}) —— 정책의 "kit" 로 온다 (_setup 이 Kit.norm 으로 거른다)
var _kt = null                # 11/27 장수 키트 실행부 (scripts/kit_rt.gd) —— 실시간 엔진이 키트 장수가 있는 판에만 만든다
var _kt_hits := []            # 지금 고유기가 노린 적들 (키트 고유기 강화가 쓴다)
var stats := {"dmg": 0.0, "ult_dmg": 0.0, "sk_dmg": 0.0, "sk_n": 0, "blocked": 0, "ult_hits": 0,    # 점검용
	"burn": 0.0, "fire_amp": 0.0, "ignites": 0, "spreads": 0, "doused": 0, "terror": 0.0, "blazes": 0, "scorched": 0,
	"flood": 0.0, "water_amp": 0.0, "soaks": 0, "flows": 0, "drowned": 0, "tides": 0, "steams": 0,
	"tac_amp": 0.0, "cuts": 0.0, "cut_n": 0, "execs": 0, "kills_amp": 0, "chases": 0, "cleaves": 0.0, "awes": 0, "rallied": 0.0,
	"phalanx": 0, "counters": 0, "counter_dmg": 0.0, "stands": 0, "phys": 0.0, "intd": 0.0, "ph_taken": 0.0,
	"scheme_amp": 0.0, "confuses": 0, "passes": 0, "turncoats": 0, "jolts": 0.0,
	"mends": 0.0, "moved": 0, "oaths": 0, "shreds": 0,
	"mu_n": 0, "mu_cut": 0.0, "share_n": 0, "share_dmg": 0.0}      # 11/10 기인 교변(불리한 상성 −) · 서서(분담) 발동 횟수 · 줄인 / 나눈 병력
var _oath_used := {"A": false, "B": false}
## 11/4 연출 점검 —— 승부가 갈린 뒤 평타만 30초 넘게 이어지던 '정리 시간'을 끊는다.
## 총붕괴: 한쪽 병력이 처음의 20% 아래이고 적 병력의 35%에도 못 미치면 남은 부대 사기가 초마다 크게 깎여 줄줄이 무너진다.
## 결전: 45초가 넘으면 양군 사기 회복이 멈추고 조금씩 깎인다 —— 약한 쪽부터 무너진다.
const COLLAPSE_TROOPS := 0.2    # 12/3 사용자: 더 까다롭게 (0.3 → 0.2) —— 남은 병력이 처음의 이 비율 아래이고
const COLLAPSE_VS_FOE := 0.35   # 12/3 사용자: 더 까다롭게 (0.5 → 0.35) —— 적 병력의 이 비율에도 못 미치면 총붕괴 (부대 수는 보지 않는다 —— 신화 한 부대가 군세의 반일 수 있다)
const COLLAPSE_MORALE := 45.0   # 한 턴(period)마다 깎이는 사기
const COLLAPSE_ROUT := 3.0      # 총붕괴 진영의 패주 확률 배율
const COLLAPSE_HOLD_TIER := 7   # 이 등급부터(불멸 · 신화)는 총붕괴에 휩쓸리지 않는다 —— 9부대 중 신화 하나가 남아도 버틴다
const DECISIVE_T := 45.0
const DECISIVE_MORALE := 12.0
# 11/19 사용자: 병력이 많은데 사기로 패주하는 것 완화 —— 아직 성한 부대는 총붕괴 사기 감소를 덜 받고, 결전 감소는 남은 병력에 따라 준다
static var collapse_hold_ratio := 0.6   # 병력이 최대의 이 비율 이상이면
static var collapse_hold_mul := 0.5     # 총붕괴 사기 감소에 이 배율
static var decisive_late_t := 60.0      # 이 시각부터 결전이 세진다 —— 병력 완화 없이 decisive_late_mul 배 (11/19 사용자: 긴 꼬리 자르기)
static var decisive_late_mul := 2.0
static var decisive_full_mul := 0.4     # 결전 감소 배율 —— 병력 가득이면 이 값, 병력 0이면 1.0 (그 사이 선형)
const ROUT_SPREAD := 1.5        # 패주 전염 (K.routSame · routOther 배율) —— 아군이 무너지면 사기가 깎인다
const ROUT_SHOCK_FLOOR := 31.0  # 11/12 패주 충격으로 내려갈 수 있는 사기 바닥 —— 패주 문턱(30) 바로 위라 연쇄 패주가 안 난다
var _collapsed := {"A": false, "B": false}
## 11/19 사용자(토벌 차별화 A): 토벌은 총대장을 베면 이긴다 —— 우두머리 9부대 가운데 가장 높은 등급(같으면 병력이 많은) 부대가 총대장.
## 총대장은 병력 × boss_tr · 패주 저항 + BOSS_ROUT. 무너지면 그 진영의 남은 부대가 모두 패주한다 (잡병 · 우두머리 모두). side_trait.B.boss 가 켠다
static var boss_tr := 1.3
static var boss_dr := 0.25      # 11/22 총대장 받는 피해 감소 (phys_hit 의 dr 수정치) —— 너무 쉽게 죽었다. 헤드리스 토벌 승률 평균 66→63%
const BOSS_ROUT := 0.5
var boss_u: Unit = null
var _boss_fell := false
## 11/19 사용자(토벌 차별화 B): 우두머리 행동 성질 —— 갑옷 · 결계(t)와 따로 하루 하나 (side_trait.B.x). 우두머리 9부대에 특기 수정치로 얹는다
## regen 재생(턴마다 병력 회복 —— 화상 · 몰아치기) · rage 광폭(병력 절반 아래 공격 + —— 공깎 · 기절) · rush 질주(속도 + —— 수공 둔화) · stand 결사(패주 저항 —— 화력 · 참수)
const QUEST_X := {"regen": {"regen": 0.05}, "rage": {"low_atk": 0.4}, "rush": {"spd": 0.25}, "stand": {"rout": 0.5}}
var _decisive := false
var _start_troops := {"A": 0.0, "B": 0.0}
var _kiin_u := {}              # 11/3 기인 —— 기능 키 -> 유닛 배열
var _kiin_used := {}           # "키:진영" -> 쓴 횟수
var _paeup := {}               # 11/8 패업(霸業) —— "효과키:진영" -> 신화 유닛 (전투 전 편성으로 정한다. 기인 kiin 과 따로)
var _paeup_used := {}          # "효과키:진영" -> 쓴 횟수
var _stolen := {}             # 11/9 협천자 —— 빼앗긴 적 위세 장수 -> 빼앗은 쪽 진영
var _omen := {}               # 11/9 천문 —— 기를 모으는 적 장수 -> 그 고유기가 칠 아군 칸 키들
var _pass_busy := false       # 오관참장 돌진 중 (연쇄로 또 돌진하지 않게)
var _paeup_log := []           # 결과 기록 —— [{camp, id, n, on, have, need}]
const PAEUP_ST := ["burn", "flood", "plague", "seal", "confuse"]      # 태평요술이 세는 상태이상 (출혈은 빼다 —— 설계 문서 4.2)
var _ult_null := false         # 서성 장강방벽 —— 이번 고유기는 피해가 없다
const KIIN_MID_TURN := 10      # 좌자 · 초선 —— 중반 한 번 더
## 덱 연쇄 —— 진영별 특기 연쇄 횟수 (결과표 · 전투 중 강조). 1 · 3 · 6 · 10 · 15 · 20 · 30 · 50 번째에 사건을 남긴다
var chains := {"A": {}, "B": {}}
const CHAIN_MARKS := [1, 3, 6, 10, 15, 20, 30, 50]


func _init(seed_value: int = -1) -> void:
	K = DB.K
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


func rnd(a: float, b: float) -> float:
	return a + rng.randf() * (b - a)


func pick(a: Array):
	return a[rng.randi() % a.size()]


static func jong(w: String) -> bool:
	if w.is_empty():
		return false
	var c := w.unicode_at(w.length() - 1) - 0xAC00
	return c >= 0 and c < 11172 and c % 28 != 0


static func ga(w: String) -> String: return w + ("이" if jong(w) else "가")
static func eul(w: String) -> String: return w + ("을" if jong(w) else "를")
static func eun(w: String) -> String: return w + ("은" if jong(w) else "는")
static func nm(u: Unit) -> String: return ("적 " if u.camp == "B" else "") + u.c.name


# ───────── 시너지 ─────────

static func fac_syn(cards: Array, form: String) -> Dictionary:
	var fc := {}
	var tc := {}
	for k in cards:
		if k == null:
			continue
		var c: Dictionary = DB.C[k]
		fc[c.fac] = fc.get(c.fac, 0) + 1
		tc[c.tag] = tc.get(c.tag, 0) + 1
	var out := {"morale": 0.0, "atk": 1.0, "spd": 1.0, "troop": 1.0, "list": [], "tag": {},
		"tagList": [], "caps": {}}
	if not synergy_enabled:      # 10/30 세력 · 병종 시너지 없앰 (11/9 진형 우대도 없앰 —— 빈 값을 돌려준다)
		return out
	for f in fc:
		var s = DB.D.SYN.get(f)
		if s == null:
			continue
		var lv := -1
		for i in DB.D.SYN_STEP.size():
			if fc[f] >= DB.D.SYN_STEP[i]:
				lv = i
		if lv < 0:
			continue
		var v: float = s.v[lv]
		if s.stat == "morale":
			out.morale += v
		else:
			out[s.stat] *= (1.0 + v)
		out.list.append({"fac": f, "n": fc[f], "lv": lv + 1, "v": v})
		if f == "촉" and fc[f] >= 5: out.regenUp = true
		if f == "오" and fc[f] >= 5: out.fastSide = true
	for t in tc:
		var s = DB.D.TAGSYN.get(t)
		if s == null:
			continue
		var lv := -1
		for i in DB.D.TAGSYN_STEP.size():
			if tc[t] >= DB.D.TAGSYN_STEP[i]:
				lv = i
		if lv < 0:
			continue
		out.tag[t] = {"stat": s.stat, "v": float(s.v[lv]), "lv": lv + 1}
		out.tagList.append({"tag": t, "n": tc[t], "lv": lv + 1})
		if tc[t] >= 5:
			out.caps[t] = s.cap
	return out


func mk_unit(cid: String, slot_info: Dictionary, camp: String, morale: float, slot: int, item, syn: Dictionary) -> Unit:
	var u := Unit.new()
	u.c = DB.C[cid]
	u.line = slot_info.line
	u.side = slot_info.side
	u.camp = camp
	u.slot = slot
	u.key = camp + str(slot)
	var gear := _gear(cid, item)      # 11/13 아이템 칸 둘 —— item: 무기 칸 · item2: 갑옷 칸
	u.item = gear[0]
	u.item2 = gear[1]
	u.ts = syn.tag.get(u.c.tag)
	var tr: float = u.c.tr * syn.troop * (1.0 + u.ts.v if u.ts and u.ts.stat == "troop" else 1.0)
	if u.c.tier >= 8: tr *= myth_troop
	tr *= float(tr_mul.get(camp, 1.0))      # 11/6 밸런스: 진영 병력 배율 (토벌 고정 편성을 일차에 맞춰 줄인다 —— Run.QUEST_TR)
	u.troops = roundf(tr)
	u.max = roundf(tr)
	u.morale = minf(MORALE_MAX, morale + syn.morale)
	u.syn_atk = syn.atk
	u.syn_spd = syn.spd
	u.caps = syn.caps
	u.regen_up = syn.get("regenUp", false)
	u.fast_side = syn.get("fastSide", false)
	var ps = DB.passives_of(cid)
	var kon: bool = Kit.on(cid)      # 11/27 장수 키트 —— 이 진영의 강화 상태로 기술 · 고유기 · 고유 특기 사본을 만든다 (아래 _kit_unit)
	var kp := ""
	if kon:
		var ks = kit_st.get(camp, {}).get(cid)
		u.kit = (ks as Array).duplicate() if ks is Array else []
		u.kit_pm = Kit.p_mul_of(cid)
		kp = Kit.p_name(cid)
	if ps != null:
		for t in ps.traits:
			if not _trait_on(t, camp):
				continue
			var pk: bool = kon and t.name == kp      # 고유 특기(칸 P) —— 수치에 배율 (깃발 · 행동 키는 그대로, Kit.p_scales)
			if pk:
				u.kit_p = kp
			for k in t.m:
				var mk: String = _shred_key(t.name, k) if shield_enabled else k      # 11/8 방어 깎기 특기 → 갑옷 · 결계 깎기 키
				if pk and u.kit_pm != 1.0 and Kit.p_scales(k):
					u.m[mk] = u.m.get(mk, 0.0) + t.m[k] * u.kit_pm
				else:
					u.m[mk] = u.m.get(mk, 0.0) + t.m[k]
		if kon and u.kit_p == "" and kp != "":      # 주인 수치 없이 단체 효과만 있는 고유 특기
			for g in ps.groups:
				if g.name == kp and _trait_on(g, camp):
					u.kit_p = kp
	if kon:      # 11/29 키트 칸 P 의 보이는 수치 (data/kit.json p.m —— 회피 dodge · 교란 jam. 글은 p.d 에 적혀 있다 · 배율 없이 그대로)
		var pm = Kit.cell(cid, "p").get("m")
		if pm is Dictionary:
			for k in pm:
				u.m[k] = u.m.get(k, 0.0) + float(pm[k])
	# 11/3 특기 점검 (tests/trait_probe): 수엄칠군(drown)을 가진 관우에게 수몰을 거는 수단이 없어, 아군에 수공 장수가 없으면 한 번도 발동하지 않았다.
	# 설명대로 "자신의 수공이 칠군을 잠근다" —— 스스로 맞힐 때 수몰을 건다
	if u.m.get("drown", 0.0) > 0 and u.m.get("soak", 0.0) <= 0 and _trait_on({"attr": "수공"}, camp):
		u.m["soak"] = DROWN_SOAK
	# 11/27 장수 키트 —— 유비 「인의」(분발한 아군은 방진을 친다 · 분발이 길어진다)는 일반 특기 「분발」에 기대고 있었다. 키트 장수는 일반 특기를 쓰지 않아
	# 아군에 분발 장수가 없으면 인의의 그 몫이 한 번도 발동하지 않는다 —— 위 수엄칠군과 같은 까닭으로 인의의 주인이 스스로 분발을 일으킨다
	if kon and u.m.get("moved_phalanx", 0.0) > 0 and u.m.get("moved", 0.0) <= 0 and _trait_on({"attr": "인덕"}, camp):
		u.m["moved"] = 1.0
	if shield_enabled:
		_set_shield(u, camp, slot)
	if DB.has_ult(cid) and (legend_minis_enabled or not DB.is_mini_ult(cid)):
		u.ult = DB.ult_of(cid)
		if u.ult:
			u.charges = ult_charges_of(u.c)
			u.temper = temper_of(u)
	if kon:
		_kit_unit(u)
	return u


## 11/27 장수 키트 —— 키트 장수의 기술(q · w · e)을 키트 기술(data/kit.json —— 새 기술 · 재사용 대기 · 바탕 배율)로, 고유기(r)를 바탕 배율을 입힌 사본으로 바꾼다.
## 카드 사전은 얕은 사본에 sks 만 갈아 끼운다 (DB.C 는 그대로 —— 같은 카드가 양 진영에 있어도 진영마다 따로)
func _kit_unit(u: Unit) -> void:
	var sks: Array = Kit.skills_of(str(u.c.id)) if _by_distance() else (u.c.get("sks", []) as Array).map(func(x): return Kit.apply_skill(x))      # 턴 엔진(비교용)은 카드 기술을 충전 방식 그대로
	if not sks.is_empty():
		var c2: Dictionary = u.c.duplicate()
		c2["sks"] = sks
		u.c = c2
	if u.ult != null and not Kit.is_low(u.c.id):      # 11/29 낮은 등급(자동 키트)은 고유기(전설 미니 고유기)를 예전 리듬 그대로 —— 칸 r 표시만
		u.ult = Kit.ult_of(str(u.c.id))      # 바탕 배율 + 그 장수 r 칸의 배율
		if u.ult != null:      # 11/27 고유기는 드물게 · 크게 —— 횟수 상한 · 한 방 상한 · 기 차는 속도 (_gain)
			u.charges = mini(u.charges, Kit.ult_charges)
			u.ult["cap_bonus"] = float(u.ult.get("cap_bonus", 0.0)) + Kit.ult_cap_bonus
			u.ult["gauge_mul"] = Kit.ult_gauge


## 키트 장수의 사건에 붙이는 칸 표시 —— {"slot": 칸} + 그 칸을 강화했으면 {"up": true} (키트 장수가 아니면 빈 사전)
func _kit_tag(u: Unit, slot: String) -> Dictionary:
	if u == null or u.kit == null:
		return {}
	return {"slot": slot, "up": true} if (u.kit as Array).has(slot) else {"slot": slot}


## 기술 · 고유기 효과의 대상 —— 「확산」으로 넓힌 효과(tgt0 = 원래 범위)는 넓힌 범위에 원래 범위의 대상도 더한다 (넓혔는데 원래 대상을 놓치지 않게)
func _targets(e: Dictionary, foes: Array, u: Unit, allies: Array) -> Array:
	var ts := resolve_targets(e.tgt, foes, u, allies)
	if e.has("tgt0"):
		for t in resolve_targets(str(e.tgt0), foes, u, allies):
			if not ts.has(t):
				ts.append(t)
	return ts


## 11/8 병종 갑옷 · 결계 —— 점검 덮어쓰기(guard_over)가 먼저. 토벌 우두머리(B 진영 고정 편성 9부대 —— 잡병은 9번 칸부터)는
## 그날 성질로 바꿔 쓴다 (더하지 않는다): armor 갑옷만 · ward 결계만 · mix 선봉 · 전군 줄은 갑옷, 중군 · 후군 줄은 결계
func _set_shield(u: Unit, camp: String, slot: int) -> void:
	var tag: String = u.c.tag
	if guard_over.has(tag):
		var gv := float(guard_over[tag])
		u.shield = {"phys": 0.0 if INT_TAG.has(tag) else gv, "int": gv if INT_TAG.has(tag) else 0.0}
	else:
		u.shield = DB.guard_of(tag)
	var tr: Dictionary = side_trait.get(camp, {})
	if camp != "B" or slot >= 9 or str(tr.get("t", "")) == "":
		return
	var t := str(tr.t)
	var v := float(tr.get("v", 0.0))
	if t == "mix":
		t = "armor" if u.line in ["선봉", "전군"] else "ward"
	u.shield = {"phys": v if t == "armor" else 0.0, "int": v if t == "ward" else 0.0}


## 점검 인자 --guard=창병:0.3,기병:0.15,… → guard_over (병종: 막)
static func guard_arg(s: String) -> Dictionary:
	var out := {}
	for kv in s.split(",", false):
		var p := kv.split(":")
		if p.size() == 2:
			out[p[0].strip_edges()] = float(p[1])
	return out


## 11/8 방어 깎기 특기 키 → 갑옷 · 결계 깎기 키 (켬 = 1, 수치는 엔진 등급표 class_guard.shred).
## passives.json 이 아직 예전 키라 특기 이름으로 가른다 —— 현혹(책략이 맞을 때) · 요언(개전 적 전원)은 결계, 나머지는 갑옷.
## 2단계에서 데이터 키를 shred · first_shred · wshred · open_wshred 로 바꾸면 그대로 지나간다
const SHRED_KEY := {"cut_def": "shred", "first_cut": "first_shred", "open_cut_def": "open_wshred"}
static func _shred_key(tn: String, k: String) -> String:
	if k == "cut_def" and tn == "현혹":
		return "wshred"
	return SHRED_KEY.get(k, k)


## 특기 켜짐 —— 축(attr)이 axis_off 에 있으면 끈다. 철벽 · 인덕은 guard_enabled · virtue_enabled 로도 끈다
func _trait_on(t: Dictionary, camp := "") -> bool:
	if not passives_enabled:
		return false
	if axis_off.has(t.attr) and (axis_off_camp == "" or camp == "" or camp == axis_off_camp):
		return false
	match t.attr:
		"도트": return fire_enabled
		"철벽": return guard_enabled
		"인덕": return virtue_enabled
	return true


func innate_item(cid: String):
	var need: String = DB.C[cid].need
	return DB.ITEM_BY_NAME.get(need) if need != "" else null


func is_signature(u: Unit) -> bool:
	return u.c.need != "" and DB.ITEM_BY_NAME.get(u.c.need) in [u.item, u.item2]


## 그 아이템이 이 장수의 전용 유니크인가 (신화 —— MYTH_AMP 를 받는 것은 그 아이템뿐)
func _sig_item(u: Unit, id) -> bool:
	return u.c.need != "" and DB.ITEM_BY_NAME.get(u.c.need) == id


## 전투에 넘어온 장비 한 칸을 [무기, 갑옷] 으로 푼다 —— e 는 null · 아이템 id 하나(봇 · 토벌 적 · 옛 기록) · [무기, 갑옷](Run.gear_pairs).
## 신화의 유니크(innate)는 제 칸을 차지한다
func _gear(cid: String, e) -> Array:
	var out := [null, null]
	if e is Array:
		for x in e:
			if x != null and DB.IT.has(x):
				out[1 if DB.item_slot(x) == "armor" else 0] = x
	elif e != null and DB.IT.has(e):
		out[1 if DB.item_slot(e) == "armor" else 0] = e
	var inn = innate_item(cid)
	if inn != null:
		out[1 if DB.item_slot(inn) == "armor" else 0] = inn
	return out


# ───────── 실효 수치 ─────────

## 12/3 사용자 "조합 증폭 줄여줘" —— 한 장수에게 겹치는 증폭(줄 · 자리 · 특기 · 장비 · 연대 · 병종 연대 · 버프 · 개성 오라 · 위세 · 패업)을
## 곱(Π(1+a))이 아니라 합(1 + Σa)으로 더한다 (amp_add). 줄이는 쪽(1 미만)은 그대로 곱한다. 사기 배율 · 카드 기본 수치(신화 배율)는 따로 곱.
## 합에는 상한 amp_cap (음수 = 없음). 화면 능력치도 이 eff() 하나를 쓴다 —— 보이는 수치 = 실제
static var amp_add := true
static var amp_cap := 1.0      # 12/3 H3 41대진 × 12시드 비교: 합 + 상한 +100% 가 전승 대진 · 민감도를 가장 고르게 낮췄다
static var amp_soft := 0.0
var _up := 0.0
var _dn := 1.0

func _ad(f: float) -> void:
	if f >= 1.0 and amp_add:
		_up += f - 1.0
	else:
		_dn *= f


func eff(u: Unit, stat: String) -> float:
	# 11/15 성능: 실시간 엔진이 틱마다 부대 수 × 2 번(이동 속도 · 행동 간격) 부른다 —— 쓰지 않는 조회(줄 배율 · 선호 대열 표)를 건너뛰고
	# 선호 대열(zone)은 부대마다 한 번만 찾는다
	stat = S(stat)      # 11/6 #15 int → atk
	var c := u.c
	var v: float = c[stat]
	var is_atk := stat == "atk"
	var su := _up
	var sd := _dn
	_up = 0.0
	_dn = 1.0
	if c.tier >= 8 and stat != "spd": v *= myth_power      # 11/2 사용자: 신화 한 장이 불멸 · 초월보다 확실히 세게 (카드 기본 수치 —— 합에 넣지 않는다)
	if is_atk:
		var lm: Dictionary = DB.D.LINE[u.line]
		_ad(lm.int if INT_TAG.has(c.tag) else lm.atk)      # 책략계는 예전 책략 줄 배율(뒤에서 세다)
		if mv(u, "front_atk") != 0.0 and _is_front(u): _ad(1 + mv(u, "front_atk"))
		if mv(u, "back_int") != 0.0 and _is_back(u): _ad(1 + mv(u, "back_int"))
	elif stat == "def":
		_ad(DB.D.LINE[u.line].def)
		if tac != null: _ad(tac.def_mul(u))      # 11/15 군략 —— 방어 + · 적 방어 −
	var m0 := mv(u, stat)
	if m0 != 0.0: _ad(1 + m0)
	if is_atk:
		if u.troops < u.max * 0.5:
			var la := mv(u, "low_atk")
			if la != 0.0: _ad(1 + la)
		if u.avenge_n > 0: _ad(1 + mv(u, "avenge") * u.avenge_n)
	var zone = _zone_of.get(u)
	if zone == null:
		zone = DB.aff_of(c.tag, u.line, u.side)
		_zone_of[u] = zone
	if zone == "pref": _ad(_sm(DB.aff_mod(c.tag, "pref"), stat))      # 11/28 병종 배율을 끄면 모든 병종이 같은 값 (DB.AFF_FLAT)
	elif zone == "bad": _ad(_sm(DB.aff_mod(c.tag, "bad"), stat))
	if u.item != null or u.item2 != null:
		for iid in [u.item, u.item2]:
			if iid:
				var it: Dictionary = DB.IT[iid]
				var amp := MYTH_AMP if _sig_item(u, iid) else 1.0
				if S(it.pri) == stat: _ad(1 + it.pa * amp)
				if S(it.sec) == stat: _ad(1 + it.sa * amp)
	if is_atk: _ad(u.syn_atk)
	elif stat == "spd":
		_ad(u.syn_spd)
		_ad(_flood_slow(u))
	if u.ts and S(u.ts.stat) == stat: _ad(1 + u.ts.v)
	for b in u.buffs:
		var bs = b.stat
		if bs == stat or (is_atk and bs == "int"): _ad(1 + b.amt)      # S(b.stat) == stat 와 같다 (int 는 atk 의 옛 이름)
	if not u.sga.is_empty(): _ad(maxf(0.2, 1.0 + float(u.sga.get(stat, 0.0))))      # 11/19 장수 개성 오라 (sig_rt)
	if aura_enabled and not _myths.is_empty():
		_aura_add(u, stat)
	if u.strat_aura > 0.0 and stat == "def":
		_ad(1.0 + STRAT_AURA_DEF * u.strat_aura)
	if stat == "atk" and not _paeup.is_empty():
		_ad(_paeup_atk(u))      # 손권 제왕술 · 여포 무쌍
	var up := _up if amp_cap < 0.0 else minf(_up, amp_cap)
	if amp_soft > 0.0: up = up / (1.0 + up / amp_soft)      # 부드러운 상한 (줄어드는 이득)
	v *= (1.0 + up) * _dn
	_up = su
	_dn = sd
	v *= morale_mul(u)               # 사기 —— 모든 능력치에 (2026-10-30 사용자 결정) · 합과 따로 곱한다
	v -= u.cut.get(stat, 0.0) + u.cut.get(STAT_INV.get(stat, "_"), 0.0)        # 위축 · 산란 · 파갑 —— 0 까지
	return maxf(1, v)


## 11/6 사용자 #15 "마법 개념 삭제 · 모두 그냥 피해로 통일 · 책략 / 책략방어 제거"
## 카드의 공격 = 공 · 책 중 높은 쪽, 방어 = 방 · 책방 중 높은 쪽 (DB.merge_stats). 피해 경로는 phys_hit 하나.
## 옛 데이터(특기 · 아이템 · 위세 · 기술 · 진형 우대)의 int 와 책략 전용 키는 아래 별칭으로 공격 쪽에 합친다.
## 책략방어(res)는 11/7 데이터에서 지웠다 —— 방어(def)로 옮기고, 한 효과에 둘이 같이 있으면 큰 값 하나만 남겼다 (tools/scripts/extract.py drop_res)
## 책략계 병종(INT_TAG)은 '원거리 · 범위 · 상태이상' 역할로만 남고, 줄 배율은 예전 책략 줄 배율(LINE.int)을 공격에 쓴다
const STAT_ALIAS := {"int": "atk"}
const STAT_INV := {"atk": "int"}
const MV_ALIAS := {"atk": "int", "crit": "icrit", "dr": "idr", "cleave": "icleave", "cut_atk": "cut_int"}
static func S(stat: String) -> String:
	return STAT_ALIAS.get(stat, stat)
static func is_caster(c: Dictionary) -> bool:
	return INT_TAG.has(c.tag)
## 사전에서 stat 과 그 옛 별칭을 합쳐 읽는다 (더하는 값)
static func _sv(d: Dictionary, stat: String, dflt := 0.0) -> float:
	var v := float(d.get(stat, dflt))
	if STAT_INV.has(stat) and d.has(STAT_INV[stat]):
		v = (v if d.has(stat) else 0.0) + float(d[STAT_INV[stat]])
	return v
## 곱하는 값 —— 둘 다 있으면 곱
static func _sm(d: Dictionary, stat: String) -> float:
	var v := float(d.get(stat, 1.0))
	if STAT_INV.has(stat) and d.has(STAT_INV[stat]):
		v *= float(d[STAT_INV[stat]])
	return v


## 책략 오라 (11/4 지시서: 책사 · 모사가 기술 쿨타임 중에도 무기력하지 않게) —— 살아 있는 책사 · 모사 이웃(같은 열 · 실시간은 가까운 거리,
## 자기 자신 포함)이 있으면 방어 +5% (11/7 방어 4% · 책략방어 5% 를 큰 값 하나로). 둘 이상은 1.6 배까지만. 정산마다 한 번 센다 (eff 가 매번 세지 않게)
## 잔기술 3차 (11/5 사용자: 병종이 아니라 장수 특징으로 —— 책략계 평타가 약해 무기력하다. 일정 차례마다 가벼운 불 · 독병 · 거짓 정보 ·
## 랜스 돌격 · 암습 · 단도 던지기 같은 기본기). 장수(고급 이상)마다 하나, 특기 축(도트 → 화계, 혼란 → 거짓 정보 …)으로 고르고
## 축이 없으면 병종 기본기. 평타 every 번에 한 번 평타 대신 쓴다. 충전 · 비용 · 조건 없음, 난수 없음.
## 타격 사건에 이름(mn) · 종류(mk)만 붙인다 —— 화면이 종류별 이펙트를 그린다 (War3D.minor_fx)
##   mult 위력 · back 적 후열을 노린다 · kind phys/int 타격 종류(없으면 장수 주 능력치) · st [상태, 세기, 턴] · foe / self 짧은 능력치(턴)
##   morale 적 사기 − · extra 같은 적에게 한 번 더 · mend/cheer 가장 지친 아군 병력 + / 사기 +
static var minor_enabled := true
const MINOR := {
	"fire": {"n": "화계", "every": 3, "mult": 0.9, "kind": "int", "st": ["burn", 0.05, 2]},
	"poison": {"n": "독병", "every": 3, "mult": 0.7, "st": ["plague", 3.0, 2], "foe": {"stat": "atk", "amt": -0.06, "dur": 2}},
	"rumor": {"n": "유언비어", "every": 5, "mult": 0.6, "kind": "int", "st": ["confuse", 1.0, 1], "morale": 3.0},
	"curse": {"n": "저주", "every": 3, "mult": 1.0, "kind": "int", "foe": {"stat": "def", "amt": -0.1, "dur": 2}},
	"thunder": {"n": "낙뢰", "every": 4, "mult": 1.5, "kind": "int"},
	"cheer": {"n": "격려", "every": 3, "mult": 0.9, "mend": 0.01, "cheer": 4.0},
	"guard": {"n": "방벽", "every": 3, "mult": 1.0, "self": {"stat": "def", "amt": 0.1, "dur": 2}},
	"lance": {"n": "창기 돌격", "every": 4, "mult": 1.2, "kind": "phys", "morale": 3.0},
	"ambush": {"n": "암습", "every": 3, "mult": 1.4, "kind": "phys", "back": true},
	"dagger": {"n": "단도 던지기", "every": 3, "mult": 0.8, "kind": "phys", "back": true, "st": ["bleed", 0.04, 2]},
	"thrust": {"n": "찌르기", "every": 3, "mult": 1.3, "kind": "phys", "foe": {"stat": "def", "amt": -0.05, "dur": 2}},
	"volley": {"n": "연사", "every": 3, "mult": 1.0, "kind": "phys", "extra": 0.6},
	# 11/5 사용자: 장비가 거짓 정보(책략 피해)를 쓴다 —— 책략 잔기술을 무장(공격 ≥ 책략)이 받으면 같은 축의 무력판으로 (MINOR_PHYS)
	"fire_arrow": {"n": "불화살", "every": 3, "mult": 0.9, "kind": "phys", "st": ["burn", 0.04, 2]},                  # 화계의 무력판 (적벽 · 박망파의 불화살)
	"roar": {"n": "일갈", "every": 5, "mult": 0.7, "kind": "phys", "st": ["confuse", 1.0, 1], "morale": 4.0},          # 거짓 정보의 무력판 (장판교의 일갈)
	"shatter": {"n": "방패 깨기", "every": 3, "mult": 1.0, "kind": "phys", "foe": {"stat": "def", "amt": -0.1, "dur": 2}},   # 저주의 무력판
	"spark": {"n": "도술 일격", "every": 4, "mult": 1.3, "kind": "phys"},          # 낙뢰의 무력판 (드물다)
	"awe": {"n": "위압", "every": 3, "mult": 0.9, "kind": "phys", "morale": 3.0, "foe": {"stat": "atk", "amt": -0.08, "dur": 2}}}   # 독병의 무력판 —— 위세로 적을 움츠리게 (관우의 위진화하)
## 11/5 사용자: 격려가 69명에게 몰렸다 —— 인물마다 연의 일화로 나눈다 (MINOR_PERSON 이 축 · 병종보다 먼저)
const MINOR_STORY := {
	"vanguard": {"n": "선봉 돌파", "every": 3, "mult": 1.4, "kind": "phys", "morale": 3.0},
	"duel": {"n": "일기토", "every": 4, "mult": 1.2, "kind": "phys", "self": {"stat": "atk", "amt": 0.08, "dur": 2}},           # 사수관 · 백마 · 반하의 일기토
	"lone_ride": {"n": "단기 돌파", "every": 3, "mult": 1.2, "kind": "phys", "back": true, "self": {"stat": "spd", "amt": 0.1, "dur": 2}},   # 장판파
	"xiliang": {"n": "서량 철기", "every": 3, "mult": 1.1, "kind": "phys", "foe": {"stat": "spd", "amt": -0.1, "dur": 2}},
	"white_horse": {"n": "백마의종", "every": 3, "mult": 0.9, "kind": "phys", "back": true, "extra": 0.4},
	"cleave": {"n": "방천화극", "every": 4, "mult": 1.0, "kind": "phys", "extra": 0.2},
	"conquer": {"n": "소패왕의 돌격", "every": 3, "mult": 1.2, "kind": "phys", "morale": 4.0},
	"tiger": {"n": "사호", "every": 3, "mult": 1.5, "kind": "phys", "back": true},                  # 범을 쏘아 잡은 손권
	"raid": {"n": "강상 기습", "every": 3, "mult": 1.4, "kind": "phys", "back": true, "morale": 2.0},   # 수적 · 설중분전 · 백의도강
	"plunder": {"n": "약탈", "every": 3, "mult": 1.2, "kind": "phys", "morale": 4.0, "foe": {"stat": "atk", "amt": -0.05, "dur": 2}},
	"last_stand": {"n": "결사 항전", "every": 3, "mult": 1.1, "kind": "phys", "self": {"stat": "def", "amt": 0.12, "dur": 2}},   # 관을 지고 나선 방덕
	"ambush_shot": {"n": "매복 사격", "every": 3, "mult": 1.5, "kind": "phys", "back": true},        # 낙봉파 · 현산의 매복
	"surprise": {"n": "우회 기습", "every": 3, "mult": 1.4, "kind": "phys", "back": true, "st": ["bleed", 0.03, 2]},   # 자오곡
	"plan": {"n": "계책", "every": 3, "mult": 1.1, "kind": "int", "foe": {"stat": "def", "amt": -0.06, "dur": 2}},
	"secret": {"n": "밀고", "every": 4, "mult": 1.2, "kind": "int", "back": true, "morale": 3.0},      # 오소를 알린 허유
	"omen": {"n": "점괘", "every": 3, "mult": 0.9, "kind": "int", "foe": {"stat": "def", "amt": -0.1, "dur": 2}},
	"proclaim": {"n": "격문", "every": 4, "mult": 0.7, "kind": "int", "morale": 6.0},                 # 원소를 위해 쓴 진림의 격문
	"remonstrate": {"n": "간언", "every": 3, "mult": 0.9, "kind": "int", "morale": 3.0, "foe": {"stat": "def", "amt": -0.08, "dur": 2}},
	"diplomacy": {"n": "설득", "every": 3, "mult": 0.6, "kind": "int", "foe": {"stat": "atk", "amt": -0.08, "dur": 2}},   # 손유 동맹 · 거짓 항복서
	"supply": {"n": "군량 보급", "every": 3, "mult": 0.5, "mend": 0.02, "cheer": 3.0},
	"recommend": {"n": "인재 천거", "every": 3, "mult": 0.6, "cheer": 6.0},                          # 순욱 · 수경 선생
	"zither": {"n": "금음", "every": 3, "mult": 0.6, "kind": "int", "cheer": 5.0, "foe": {"stat": "spd", "amt": -0.06, "dur": 2}},   # 이교의 거문고 · 호가십팔박
	"heal_bone": {"n": "괄골요독", "every": 3, "mult": 0.4, "mend": 0.03},                           # 관우의 뼈를 긁어 독을 뺀 화타
	"benevolence": {"n": "인의", "every": 3, "mult": 0.6, "mend": 0.015, "cheer": 6.0},
	# 11/5 2차 —— 위압 · 방벽 · 유언비어 묶음도 나눈다
	"rescue": {"n": "주군 호위", "every": 3, "mult": 1.1, "kind": "phys", "mend": 0.01, "cheer": 3.0},                       # 몸에 상처 열두 곳 —— 손권을 구한 주태 · 능통
	"sword_dance": {"n": "검무", "every": 3, "mult": 1.2, "kind": "phys", "extra": 0.4},                                     # 칼 찬 시녀를 거느린 손상향
	"hefei": {"n": "합비 돌격", "every": 4, "mult": 1.4, "kind": "phys", "back": true, "morale": 5.0},                       # 팔백 기로 십만을 친 장료
	"divine_bow": {"n": "신궁", "every": 3, "mult": 1.6, "kind": "phys", "back": true},                                      # 태사자의 활
	"forced_march": {"n": "질풍 급습", "every": 3, "mult": 1.3, "kind": "phys", "self": {"stat": "spd", "amt": 0.12, "dur": 2}},   # 사흘에 오백 리, 엿새에 천 리
	"hold_fort": {"n": "농성", "every": 3, "mult": 0.9, "self": {"stat": "def", "amt": 0.15, "dur": 2}},                     # 진창의 학소 · 번성의 조인 · 업성의 심배
	"repeat_xbow": {"n": "연노", "every": 3, "mult": 0.8, "kind": "phys", "extra": 0.6},                                     # 황월영의 연노
	"old_general": {"n": "노익장", "every": 3, "mult": 1.5, "kind": "phys", "self": {"stat": "atk", "amt": 0.08, "dur": 2}},     # 늙어서 더 굳센 황충 · 정보
	"trap_camp": {"n": "함진영", "every": 3, "mult": 1.5, "kind": "phys", "foe": {"stat": "def", "amt": -0.08, "dur": 2}},      # 고순의 함진영 —— 치면 반드시 깨뜨린다
	"discipline": {"n": "엄정한 군율", "every": 3, "mult": 1.1, "kind": "phys", "self": {"stat": "def", "amt": 0.08, "dur": 2}, "foe": {"stat": "atk", "amt": -0.05, "dur": 2}},   # 주아부에 비긴 서황 · 우금의 군기
	"multitude": {"n": "하북 대군", "every": 3, "mult": 1.0, "kind": "phys", "cheer": 4.0},
	"imperial_seal": {"n": "전국옥새", "every": 4, "mult": 0.8, "kind": "int", "cheer": 4.0, "morale": 3.0},                 # 옥새를 쥐고 황제를 칭한 원술
	"bodyguard": {"n": "쌍철극", "every": 3, "mult": 1.4, "kind": "phys", "self": {"stat": "def", "amt": 0.1, "dur": 2}},      # 조조를 지킨 악래 전위
	"eye": {"n": "발시담정", "every": 4, "mult": 1.5, "kind": "phys", "morale": 5.0, "self": {"stat": "atk", "amt": 0.1, "dur": 2}},   # 화살 박힌 눈을 삼킨 하후돈
	"bare": {"n": "나의 출전", "every": 3, "mult": 1.7, "kind": "phys", "self": {"stat": "def", "amt": -0.08, "dur": 2}},     # 갑옷을 벗고 마초와 싸운 허저
	"sow": {"n": "이간계", "every": 5, "mult": 0.7, "kind": "int", "st": ["confuse", 1.0, 1], "morale": 3.0},               # 마초와 한수를 갈라놓은 가후
	"taoist_book": {"n": "태평요술", "every": 3, "mult": 1.2, "kind": "int", "foe": {"stat": "def", "amt": -0.06, "dur": 2}},
	"haunt": {"n": "원혼", "every": 4, "mult": 1.0, "kind": "int", "morale": 4.0, "foe": {"stat": "def", "amt": -0.08, "dur": 2}},   # 손책을 괴롭힌 우길의 혼
	"yellow": {"n": "창천이사", "every": 5, "mult": 0.8, "kind": "int", "st": ["confuse", 1.0, 1], "morale": 4.0},          # 푸른 하늘은 이미 죽었다
	"ten_ambush": {"n": "십면매복", "every": 4, "mult": 1.0, "kind": "int", "back": true, "morale": 4.0},
	"plum": {"n": "망매지갈", "every": 3, "mult": 0.8, "kind": "int", "cheer": 6.0}}                                          # 매실 숲 이야기로 목마름을 잊게 한 조조
const MINOR_PERSON := {
	"하후패": "vanguard", "안량": "vanguard", "오의": "vanguard", "한당": "vanguard", "반장": "vanguard", "오반": "vanguard", "곽회": "vanguard",
	"화웅": "duel", "문추": "duel", "마초": "duel", "조운": "lone_ride", "마대": "xiliang", "마등": "xiliang", "공손찬": "white_horse",
	"여포": "cleave", "손책": "conquer", "손권": "tiger",
	"정봉": "raid", "장흠": "raid", "주환": "raid", "여몽": "raid", "엄백호": "raid",
	"장연": "plunder", "장만성": "plunder", "관해": "plunder", "주창": "plunder", "장패": "plunder",
	"방덕": "last_stand", "고람": "last_stand", "기령": "last_stand", "관흥": "last_stand",
	"황조": "ambush_shot", "엄안": "ambush_shot", "장임": "ambush_shot", "왕평": "ambush_shot",
	"위연": "surprise", "장포": "surprise", "장합": "surprise",
	"이적": "plan", "유엽": "plan", "서서": "plan", "강유": "plan", "제갈각": "plan", "마속": "plan", "동소": "plan", "보즐": "plan",
	"허유": "secret", "맹달": "secret", "주건평": "omen", "우번": "omen", "진림": "proclaim", "공융": "proclaim", "전풍": "remonstrate",
	"제갈근": "diplomacy", "감택": "diplomacy", "마량": "diplomacy", "노숙": "diplomacy", "여범": "diplomacy",
	"미축": "supply", "간옹": "supply", "진군": "supply", "비의": "supply", "순욱": "recommend", "사마휘": "recommend",
	"대교": "zither", "소교": "zither", "채문희": "zither", "화타": "heal_bone", "유비": "benevolence",
	"관평": "last_stand", "능조": "vanguard", "능통": "rescue", "주태": "rescue", "손상향": "sword_dance", "여상": "volley",
	"장료": "hefei", "태사자": "divine_bow", "하후연": "forced_march", "학소": "hold_fort", "조인": "hold_fort", "이전": "hold_fort", "심배": "hold_fort",
	"황월영": "repeat_xbow", "황충": "old_general", "정보": "old_general", "고순": "trap_camp", "서황": "discipline", "우금": "discipline",
	"악진": "vanguard", "요화": "vanguard", "원소": "multitude", "원술": "imperial_seal", "장소": "remonstrate", "장완": "supply",
	"전위": "bodyguard", "하후돈": "eye", "허저": "bare", "가후": "sow", "관로": "omen", "초주": "omen", "남화노선": "taoist_book",
	"우길": "haunt", "장각": "yellow", "저수": "remonstrate", "정욱": "ten_ambush", "조조": "plum", "진궁": "plan"}
const MINOR_PHYS := {"fire": "fire_arrow", "rumor": "roar", "curse": "shatter", "thunder": "spark", "poison": "awe"}
const MINOR_AXIS := {"도트": "fire", "혼란": "rumor", "공깎": "poison", "둔화": "poison", "책략깎": "curse", "방깎": "curse",
	"인덕": "cheer", "사기": "cheer", "철벽": "guard"}
const MINOR_TAG := {"창병": "thrust", "기병": "lance", "궁병": "volley", "도적": "ambush", "책사": "fire", "유생": "cheer",
	"모사": "rumor"}
## 11/23 사용자: "평타 3번당 쓰는 잔기술 다 똑같다" —— 이름 60개가 모두 '조금 센 한 방 + 거의 안 보이는 덧붙임'이었다.
## 병종마다 잔기술이 '하는 일'을 하나씩 준다 (리듬 every 도 병종 몫). 인물 · 특기 축 잔기술은 이름 · 덧붙임을 그대로 두고 그 위에 얹는다.
##   push 밀쳐 냄(px · 행동 준비 깎기) · through 뚫고 뒤 부대까지 · rain 둘레 적 여럿에 나눠 · steal 후열을 치고 고유기 게이지를 뺏음
##   zone 땅에 불 · 독 장판(초 동안 들어선 적에게 상태) · rout 사기 크게 · 혼란 · rally 지친 아군 둘 회복 · burst 둘레 폭발
## act_x (인물 잔기술) —— 그 장수 특징으로 하는 일을 이만큼 세게 (합비 돌격은 더 멀리 뚫는다 …)
static var minor_act_enabled := true
const MINOR_ACT := {
	"창병": {"act": "push", "every": 3, "px": 45.0, "delay": 0.45},
	"기병": {"act": "through", "every": 4, "n": 2, "mult": 0.45},
	"궁병": {"act": "rain", "every": 3, "n": 3, "mult": 0.45},
	"도적": {"act": "steal", "every": 2, "gauge": 7.0},
	"책사": {"act": "zone", "every": 4, "r": 70.0, "sec": 4.0},
	"모사": {"act": "rout", "every": 4, "morale": 10.0},
	"유생": {"act": "rally", "every": 3, "n": 2, "mend": 0.02, "cheer": 6.0}}
const MINOR_ACT_X := {"hefei": 2.0, "cleave": 1.5, "lone_ride": 1.5, "divine_bow": 1.5, "tiger": 1.3, "yellow": 1.5, "sow": 1.3,
	"benevolence": 1.5, "heal_bone": 1.5, "trap_camp": 1.5, "bodyguard": 1.3, "ten_ambush": 1.3, "taoist_book": 1.3, "plum": 1.3}
static var _minor_cache := {}
var _minor_nm := ""
var _minor_mk := ""


## 이 카드의 잔기술 종류 —— 특기 축(카드 등급에서 열린 첫 축) → 병종. 도적이 책략형이면 단도 (11/27 술사의 책략깎 · 방깎 → 낙뢰는 병종과 함께 없앴다)
static func minor_kind(k: String) -> String:
	if _minor_cache.has(k):
		return _minor_cache[k]
	var c: Dictionary = DB.C[k]
	var out := ""
	if c.tier >= 3 and MINOR_PERSON.has(DB.person(k)):
		out = MINOR_PERSON[DB.person(k)]
	elif c.tier >= 3:
		for e in DB.PSV.ladder.get(DB.person(k), []):
			if c.tier < int(e[1]) or (e.size() > 2 and c.tier > int(e[2])):
				continue
			var a: String = DB.PSV.traits.get(e[0], {}).get("attr", "")
			if MINOR_AXIS.has(a):
				out = MINOR_AXIS[a]
				break
		if out == "":
			out = MINOR_TAG.get(c.tag, "")
		if out == "ambush" and is_caster(c):
			out = "dagger"
		if MINOR_PHYS.has(out) and not is_caster(c):      # 무장은 책략 잔기술 대신 무력판 (책략 0 이면 피해가 1 이었다)
			out = MINOR_PHYS[out]
	_minor_cache[k] = out
	return out


## 잔기술 정의 —— 축 · 병종 잔기술(MINOR) 또는 인물 잔기술(MINOR_STORY)
static func minor_def(mk: String) -> Dictionary:
	return MINOR[mk] if MINOR.has(mk) else MINOR_STORY.get(mk, {})


## 이번 평타가 잔기술인가 —— [정의, 종류] 또는 []
func _minor(u: Unit, t: Unit = null) -> Array:
	if not minor_enabled or has_st(u, "seal"):
		return []
	var mk := minor_kind(u.c.id)
	if mk == "":
		return []
	var m: Dictionary = minor_def(mk)
	var g = _minor_gate(u, mk, t)      # 11/24 장수마다 발동 조건 (실시간 엔진 · minor_trig.gd) —— null 이면 아래 평타 N 번
	if g != null:
		return [_minor_boost(m), mk, g] if g is Unit else []
	var every := int(m.every)
	if minor_act_enabled and MINOR_ACT.has(u.c.tag):
		every = int(MINOR_ACT[u.c.tag].every)      # 11/23 리듬은 병종 몫
	if u.minor_n < 0:
		u.minor_n = u.slot % every      # 부대마다 차례를 어긋나게
	u.minor_n += 1
	if u.minor_n < every:
		return []
	u.minor_n = 0
	return [m, mk]


func _minor_gate(_u: Unit, _mk: String, _t: Unit):
	return null


## 조건으로 터진 잡기술의 위력 배율 (실시간 엔진이 덮어쓴다) —— m 의 amp 로 싣는다
func _minor_boost(m: Dictionary) -> Dictionary:
	return m


## 잔기술 한 번 —— 타격(대상은 back 이면 적 후열) + 덧붙임. 상태이상은 inflict(저항 판정 · 기록 포함)
func _do_minor(u: Unit, t: Unit, m: Dictionary, mk: String, foes: Array, allies: Array) -> void:
	var act: Dictionary = MINOR_ACT.get(u.c.tag, {}) if minor_act_enabled else {}
	if m.get("back", false) or act.get("act", "") == "steal":
		var bt := resolve_targets("back1", foes, u, allies)
		if not bt.is_empty() and bt[0].alive:
			t = bt[0]
	var phys: bool = (m.kind == "phys") if m.has("kind") else not is_caster(u.c)
	var tl := clampf(0.8 + 0.1 * (u.c.tier - 3), 0.8, 1.3) * float(m.get("amp", 1.0))      # 등급이 높을수록 조금 세게 · 11/24 조건 잡기술 배율
	_minor_nm = m.n
	_minor_mk = mk
	if phys: phys_hit(u, t, float(m.mult) * tl)
	else: int_hit(u, t, float(m.mult) * tl, 1)
	_minor_nm = ""
	_minor_mk = ""
	if m.has("self"):
		u.buffs.append({"stat": m.self.stat, "amt": float(m.self.amt), "dur": int(m.self.dur)})
	if t.alive:
		if m.has("st"):
			var st: Array = m.st
			inflict(u, t, st[0], float(st[1]) * (1.0 if st[0] == "confuse" else tl), int(st[2]))
		if m.has("foe"):
			t.buffs.append({"stat": m.foe.stat, "amt": float(m.foe.amt), "dur": int(m.foe.dur)})
		if m.has("morale"):
			morale_loss(t, float(m.morale), u)
			t.morale = maxf(0.0, t.morale)
		if m.has("extra"):
			if phys: phys_hit(u, t, float(m.extra) * tl, true)
			else: int_hit(u, t, float(m.extra) * tl, 1)
	if not act.is_empty():
		_minor_act(u, t, act, float(MINOR_ACT_X.get(mk, 1.0)) * float(m.get("amp", 1.0)), tl, phys, m, foes, allies)
		if act.act == "rally":
			return
	if m.has("cheer") or m.has("mend"):
		var low: Unit = null
		for o in allies:
			if o.alive and (low == null or o.troops / o.max < low.troops / low.max):
				low = o
		if low != null:
			if m.has("cheer"):
				low.morale = minf(MORALE_MAX, low.morale + float(m.cheer))
			if m.has("mend") and not _scorched(low):
				low.troops = minf(low.max, low.troops + roundf(low.max * float(m.mend)))


## 잔기술 간격 (화면 설명용) —— 병종 리듬, 병종 잔기술이 꺼져 있으면 잔기술 자체 값
static func minor_every(k: String) -> int:
	var c: Dictionary = DB.C[k]
	if minor_act_enabled and MINOR_ACT.has(c.tag):
		return int(MINOR_ACT[c.tag].every)
	return int(minor_def(minor_kind(k)).get("every", 3))


## 병종 잔기술이 하는 일 한 줄 (화면 설명용)
## 12/1 이 카드 잔기술이 실제로 받는 위력 배율 —— 실시간 엔진에서 발동 조건이 있는 잔기술(minor_trig.gd STORY · CLASS)은 RtBattle.minor_trig_amp 배
static func minor_amp_of(k: String) -> float:
	if not RtBattle.minor_trig:
		return 1.0
	var mt = load("res://scripts/minor_trig.gd")
	var tr: Array = mt.STORY.get(minor_kind(k), mt.CLASS.get(DB.C[k].tag, ["every"]))      # minor_trig.gate 와 같은 길 —— "every" 는 평타 N 번마다 (배율 없음)
	return 1.0 if str(tr[0]) == "every" else RtBattle.minor_trig_amp


static func minor_act_text(k: String) -> String:
	var c: Dictionary = DB.C[k]
	if not minor_act_enabled or not MINOR_ACT.has(c.tag):
		return ""
	var a: Dictionary = MINOR_ACT[c.tag]
	var mk := minor_kind(k)
	var x := float(MINOR_ACT_X.get(mk, 1.0))
	var xa := x * minor_amp_of(k)      # 12/1 실제 수(부대 수 · 게이지 · 사기 · 회복)는 조건 잡기술 위력 배율까지 곱해 나간다 (_do_minor 의 amp) —— 설명도 그 값으로
	var m: Dictionary = minor_def(mk)
	match str(a.act):
		"push": return "맞은 적을 밀쳐 내 멈칫하게%s" % (" (더 멀리)" if x > 1.0 else "")
		"through": return "뒤에 선 적 %d부대까지 뚫고 친다" % roundi(float(a.n) * xa)
		"rain": return "둘레 적 %d부대에도 화살" % roundi(float(a.n) * xa)
		"steal": return "맞은 적 고유기 게이지 −%d" % roundi(float(a.gauge) * xa)
		"zone":
			var st: Array = m.get("st", ["burn"])
			var k2 := str(st[0]) if str(st[0]) in ["burn", "plague", "bleed"] else "burn"
			return "%d초 동안 땅에 남아 들어선 적에게 %s" % [roundi(float(a.sec)), DB.D.STATUS[k2].n]
		"rout": return "적 사기 −%d%s" % [roundi(float(a.morale) * xa), "" if m.has("st") else " · 혼란"]
		"rally": return "가장 지친 아군 %d부대 병력 +%s%% · 사기 +%d" % [int(a.n), str(snappedf(maxf(float(a.mend), float(m.get("mend", 0.0))) * xa * 100.0, 0.1)), roundi(maxf(float(a.cheer), float(m.get("cheer", 0.0))) * xa)]
		"burst": return "둘레 적에게 폭발%s" % (" (넓게)" if x > 1.0 else "")
	return ""


## 11/23 병종 잔기술이 하는 일 (MINOR_ACT). x = 인물 특징 배율 · tl = 등급 배율
func _minor_act(u: Unit, t: Unit, a: Dictionary, x: float, tl: float, phys: bool, m: Dictionary, foes: Array, allies: Array) -> void:
	match str(a.act):
		"push":
			if t.alive: _mi_push(u, t, float(a.px) * x, float(a.delay) * x)
		"through":
			for o in _mi_behind(u, t, foes, roundi(float(a.n) * x)):
				if phys: phys_hit(u, o, float(a.mult) * tl, true)
				else: int_hit(u, o, float(a.mult) * tl, 1)
		"rain", "burst":
			var r := float(a.get("r", 95.0))
			var n := roundi(float(a.get("n", 9)) * x)
			for o in _mi_near(t, r * (x if a.act == "burst" else 1.0), foes).slice(0, n):
				if phys: phys_hit(u, o, float(a.mult) * tl * (1.0 if a.act == "rain" else x), true)
				else: int_hit(u, o, float(a.mult) * tl * (1.0 if a.act == "rain" else x), 1)
		"steal":
			if t.alive and t.ult != null:
				var g := minf(t.gauge, float(a.gauge) * x)
				t.gauge -= g
				_gain(u, g * 0.5)
		"zone":
			var st: Array = m.get("st", ["burn", 0.05, 2])
			if not (str(st[0]) in ["burn", "plague", "bleed"]):
				st = ["burn", 0.05, 2]
			_mi_zone(u, t, str(st[0]), float(st[1]) * tl, int(st[2]), float(a.r) * x, float(a.sec))
		"rout":
			if t.alive:
				var ml := morale_loss(t, float(a.morale) * x, u)
				t.morale = maxf(0.0, t.morale)
				u.mdmg += ml
				if not m.has("st"):
					inflict(u, t, "confuse", 1.0, 1)
		"rally":
			var al := allies.filter(func(o): return o.alive)
			al.sort_custom(func(p, q): return p.troops / p.max < q.troops / q.max)
			var mend := maxf(float(a.mend), float(m.get("mend", 0.0))) * x
			var cheer := maxf(float(a.cheer), float(m.get("cheer", 0.0))) * x
			for o in al.slice(0, int(a.n)):
				o.morale = minf(MORALE_MAX, o.morale + cheer)
				if not _scorched(o):
					o.troops = minf(o.max, o.troops + roundf(o.max * mend))


## 잔기술 자리 계산 —— 턴 엔진은 같은 열로, 실시간(RtBattle)은 실제 거리로 덮어쓴다
func _mi_near(t: Unit, _r: float, foes: Array) -> Array:
	return foes.filter(func(o): return o.alive and o != t and _same_line(o, t))
func _mi_behind(u: Unit, t: Unit, foes: Array, n: int) -> Array:
	return _mi_near(t, 0.0, foes).slice(0, n)
func _mi_push(_u: Unit, _t: Unit, _px: float, _delay: float) -> void:
	pass
func _mi_zone(u: Unit, t: Unit, k: String, v: float, dur: int, _r: float, _sec: float) -> void:
	if t.alive: inflict(u, t, k, v, dur)


static var strat_aura_enabled := false     # 11/4 사용자: 밸런스는 나중에 —— 꺼 둔다
const STRAT_TAGS := ["책사", "모사"]
const STRAT_AURA_DEF := 0.05      # 방어 +5% (11/7 방어 0.04 · 책략방어 0.05 를 큰 값 하나로)
func _strat_step() -> void:
	if not strat_aura_enabled:
		return
	for u in units:
		u.strat_aura = 0.0
		if not u.alive:
			continue
		var n := 0
		for o in units:
			if o.alive and o.camp == u.camp and STRAT_TAGS.has(o.c.tag) and (o == u or _same_line(o, u)):
				n += 1
		u.strat_aura = 0.0 if n == 0 else (1.0 if n == 1 else 1.6)


static func _sv_m(d: Dictionary, k: String) -> float:
	return float(d.get(k, 0.0)) + (float(d.get(MV_ALIAS[k], 0.0)) if MV_ALIAS.has(k) else 0.0)


## 위세 (신화 · 초월) —— 살아 있는 장수마다 아군 전체(ally, tag 가 있으면 그 병종만) · 적 전체(foe) 배율
## 11/15 성능: eff() 가 부를 때마다 위세 장수를 다 훑었다 (불멸 · 신화 판은 18명) —— 능력치마다 그 능력치를 실제로 바꾸는 위세 장수만 추려 둔다
## (_myths 순서 그대로. 빠지는 장수는 곱이 정확히 ×1.0 이라 결과가 한 비트도 달라지지 않는다). _myths 는 전투 준비 때 한 번 채워진다
var _myth_k := {}             # 능력치 -> 위세 장수들
var _myth_n := -1
func _aura_add(u: Unit, stat: String) -> void:      # 12/3 위세 장수마다 _ad (합 · 감소는 곱)
	if _myth_n != _myths.size():
		_myth_k.clear()
		_myth_n = _myths.size()
	var lst = _myth_k.get(stat)
	if lst == null:
		lst = []
		for mu in _myths:
			var a0: Dictionary = DB.AURA[mu.c.id]
			if (a0.has("ally") and _sv(a0.ally, stat) != 0.0) or (a0.has("foe") and _sv(a0.foe, stat) != 0.0):
				lst.append(mu)
		_myth_k[stat] = lst
	var half_on: bool = _kiin_u.has("aura_half")      # 노숙이 없는 판은 찾지 않는다
	for mu in lst:
		if not mu.alive:
			continue
		var a: Dictionary = DB.AURA[mu.c.id]
		var mc: String = mu.camp if _stolen.is_empty() else _acamp(mu)
		var h := 0.5 if (half_on and _kv(_foe(mc), "aura_half")) else 1.0      # 연합 노숙 —— 적 위세 절반
		if mc == u.camp:
			if a.has("ally") and not _no_ally(u) and _aura_on(mu, a, u):
				_ad(1.0 + _sv(a.ally, stat) * h)
		elif a.has("foe") and _aura_foe_on(a, u):
			_ad(1.0 + _sv(a.foe, stat) * h)


## 위세가 이 아군에게 닿는가 —— to: all · front · back · fac · rel · low · tag (11/2 (6))
func _aura_on(mu: Unit, a: Dictionary, u: Unit) -> bool:
	match a.get("to", "all"):      # 전열 · 후열은 진형 칸의 열 (11/3 사용자 —— 거리 판정은 맞붙기 전 전원이 후열이 된다)
		"front": return pri(u) <= 2
		"back": return pri(u) >= 3
		"fac": return u.c.fac == mu.c.fac
		"rel": return u == mu or a.rel.has(DB.person(u.c.id))
		"low": return u.troops < u.max * 0.5
		"tag": return u.c.tag == a.tag
	return not a.has("tag") or u.c.tag == a.tag


## 위세가 이 적에게 닿는가 —— foe_to: all · front · back · tag:병종
func _aura_foe_on(a: Dictionary, u: Unit) -> bool:
	var ft: String = a.get("foe_to", "all")
	if ft == "front": return pri(u) <= 2
	if ft == "back": return pri(u) >= 3
	if ft.begins_with("tag:"): return u.c.tag == ft.substr(4)
	return true


const DROWN_SOAK := 0.2              # 수엄칠군 장수의 침수 확률 (스스로 수몰을 건다)
static var probe_on := false           # 점검용 (tests/trait_probe) —— mv 로 읽힌 특기 효과 키를 센다
static var probe := {}

func mv(u: Unit, k: String) -> float:
	var v: float = u.m.get(k, 0.0) + (float(u.m.get(MV_ALIAS[k], 0.0)) if MV_ALIAS.has(k) else 0.0)      # 11/6 #15 책략 전용 키를 합친다
	if probe_on and v != 0.0:
		probe[k] = int(probe.get(k, 0)) + 1
	if not _aura_m.is_empty():
		# 11/15 성능: mv() 는 판정마다 수십 번 불리는데 그때마다 위세 장수를 다 훑었다 —— 키마다 그 키(또는 옛 별칭)를 주는 장수만 추려 둔다 (_aura_m 순서 그대로, 더하는 값 · 순서는 같다)
		if _aura_m_n != _aura_m.size():
			_aura_m_k.clear()
			_aura_m_n = _aura_m.size()
		var lst = _aura_m_k.get(k)
		if lst == null:
			lst = []
			for mu in _aura_m:
				var am: Dictionary = DB.AURA[mu.c.id].m
				if am.has(k) or (MV_ALIAS.has(k) and am.has(MV_ALIAS[k])):
					lst.append(mu)
			_aura_m_k[k] = lst
		for mu in lst:
			if mu.alive and _acamp(mu) == u.camp and not _no_ally(u):
				var a: Dictionary = DB.AURA[mu.c.id]
				if _aura_on(mu, a, u):
					v += _sv_m(a.m, k) * (0.5 if _kv(_foe(_acamp(mu)), "aura_half") else 1.0)
	return v


var _aura_m_k := {}           # 효과 키 -> 그 키를 주는 위세 장수들 (mv)
var _aura_m_n := -1
var _zone_of := {}            # 부대 -> 선호 대열 판정 ("pref" · "bad" · "") —— 병종 · 줄 · 좌우는 전투 중 바뀌지 않는다 (eff)


func has_st(u: Unit, k: String) -> bool:
	for s in u.st:      # 11/15 성능: any(람다) → 그냥 훑기 (같은 답, 틱마다 수백 번 불린다)
		if s.k == k:
			return true
	return false


func sk_rate(u: Unit) -> float:
	if has_st(u, "seal"):
		return 0.0
	var r: float = DB.D.RATE.get(str(u.c.tier), 0.0)
	for iid in [u.item, u.item2]:
		if iid:
			r += DB.IT[iid].rb / 100.0 * (MYTH_AMP if _sig_item(u, iid) else 1.0)
	if u.ts and u.ts.stat == "rate": r += u.ts.v
	return r + mv(u, "rate")


## 사기 —— 모든 능력치(공격 · 방어 · 책략 · 책방 · 속도)에 곱한다 (2026-10-30 사용자 결정). 사기 0 → 0.6배, 100 → 1배, 상한 150(MORALE_MAX) → 1.2배 (12/2 사용자: 200 → 150).
## 예전(원본)은 주는 피해에만 0.5 + 사기/200 을 곱했다. 사기 30 이하에서 패주를 굴리는 것은 그대로
static var morale_w := 0.4

func morale_mul(u: Unit) -> float:
	return 1.0 + morale_w * (clampf(u.morale, 0, MORALE_MAX) - 100.0) / 100.0


func m_mul(_u: Unit) -> float:
	return 1.0


func morale_guard(atk: Unit, def: Unit) -> float:
	if atk == null or def.c.tier < K.guardFrom:
		return 1.0
	var gap: int = def.c.tier - atk.c.tier
	return 1.0 if gap <= 0 else maxf(0.18, pow(K.guard, gap))


# ───────── 대상 선정 ─────────

func pri(u: Unit) -> int:
	return int(DB.D.LINE[u.line].pri)


# ───────── 열 판정 —— 턴 엔진은 진형의 열, 실시간 엔진(RtBattle)은 거리로 바꿔 쓴다 (10/31 사용자: 특기를 거리 기준으로) ─────────

## 거리로 판정하는 엔진인가 (실시간 엔진이 true)
func _by_distance() -> bool:
	return false


## 같은 열 이웃인가 (번짐 · 휩쓸기 · 반간 · 독전 · 패주 충격)
func _same_line(a: Unit, b: Unit) -> bool:
	return a.line == b.line


## 앞쪽 묶음 / 뒤쪽 묶음 (us 는 한 진영의 살아 있는 유닛들)
func _front_of(us: Array) -> Array:
	if us.is_empty(): return []
	var mn: int = us.map(pri).min()
	return us.filter(func(o): return pri(o) == mn)


func _back_of(us: Array) -> Array:
	if us.is_empty(): return []
	var mx: int = us.map(pri).max()
	return us.filter(func(o): return pri(o) == mx)


## 앞에 섰나 / 뒤에 섰나 (전방 공격 · 후방 책략 특기)
func _is_front(u: Unit) -> bool:
	return pri(u) <= 2


func _is_back(u: Unit) -> bool:
	return pri(u) >= 3


## 가장 빽빽한 무리의 수 (기술 조건 dense)
func _dense_max(us: Array) -> int:
	var g := {}
	for o in us:
		g[o.line] = g.get(o.line, 0) + 1
	return 0 if g.is_empty() else int(g.values().max())


func resolve_targets(spec: String, foes: Array, me: Unit, allies: Array) -> Array:
	if spec == "self": return [me]
	if spec == "allyLow2":
		var hurt := allies.filter(func(u): return u.alive)
		hurt.sort_custom(func(a, b): return a.troops / maxf(1.0, a.max) < b.troops / maxf(1.0, b.max))
		return hurt.slice(0, 2)
	if spec == "allyAll": return allies.filter(func(u): return u.alive)
	if spec == "allyFront":
		var al := allies.filter(func(u): return u.alive)
		if al.is_empty(): return []
		var p: int = al.map(pri).min()
		return al.filter(func(u): return pri(u) == p)
	var live := foes.filter(func(u): return u.alive)
	if live.is_empty(): return []
	var ps := live.map(pri)
	var mn: int = ps.min()
	var mx: int = ps.max()
	var front := live.filter(func(u): return pri(u) == mn)
	var back := live.filter(func(u): return pri(u) == mx)
	match spec:
		"front1": return [pick(front)]
		"back1": return [pick(back)]
		"back2":
			var s := live.duplicate()
			s.sort_custom(func(a, b): return pri(a) > pri(b))
			return s.slice(0, 2)
		"front3":
			var s := live.duplicate()
			s.sort_custom(func(a, b): return pri(a) < pri(b))
			return s.slice(0, 3)
		"all": return live
		"denseLine":
			var g := {}
			for u in live:
				if not g.has(u.line): g[u.line] = []
				g[u.line].append(u)
			var best: Array = []
			for l in g:
				if g[l].size() > best.size(): best = g[l]
			return best
	if spec.begins_with("line:"):
		var want := spec.substr(5).split("+")
		var m := live.filter(func(u): return want.has(u.line))
		return m if not m.is_empty() else front
	return front


func basic_target(u: Unit, foes: Array) -> Array:
	var back: bool = (u.c.tag == "궁병" and (u.caps.has("궁병") or DB.aff_of(u.c.tag, u.line, u.side) == "pref")) 		or u.c.tag == "도적" or is_caster(u.c)
	return resolve_targets("back1" if back else "front1", foes, u, [])


# ───────── 로그 ─────────

func L(cls: String, text: String, extra: Dictionary = {}) -> void:
	var snap := []
	for u in units:
		snap.append([maxi(0, roundi(u.troops)), roundi(u.morale), 1 if u.alive else 0, _shown_st(u),
			int(u.gauge), u.charges])     # 내림 —— 100 은 정말 다 찼을 때만
	var e := {"c": cls, "t": text, "s": snap, "ai": _ai, "ph": _ph, "who": _who, "turn": _turn, "tm": snappedf(_tm, 0.01),
		"an": act_n, "pts": [pts.A, pts.B], "bd": _bdone == act_n}
	e.merge(extra)
	if _minor_nm != "" and (e.get("fx") == "phys" or e.get("fx") == "int"):      # 잔기술 이름 · 종류는 그 타격 사건에
		e["mn"] = _minor_nm
		e["mk"] = _minor_mk
		_minor_nm = ""
	ev.append(e)


static func num(v: float) -> String:
	var s := str(roundi(v))
	var out := ""
	var neg := s.begins_with("-")
	if neg: s = s.substr(1)
	for i in s.length():
		if i > 0 and (s.length() - i) % 3 == 0: out += ","
		out += s[i]
	return ("-" if neg else "") + out


# ───────── 타격 ─────────

func phys_hit(a: Unit, d: Unit, mult: float, no_counter := false, pierce := 0.0) -> void:
	var pre := _mu_pre      # 11/28 실시간 엔진이 넘긴 자리 배율 (창벽 · 창병끼리) —— 합성 배율(_matchup)에 넣는다
	_mu_pre = 1.0
	var rpre := _rp_pre     # 11/28 점검 —— 실시간 엔진이 넘긴 옛 병종 배율 몫 (돌격 cav_charge · 책략계 원거리 병종 차)
	_rp_pre = 1.0
	var amb := _ambush(a, d)      # 11/29 은신 뒤 첫 공격 (윈드워크) —— 피해 +AMBUSH_X, 치고 나면 은신이 풀린다
	if hidden_class_on and d.caps.has("도적") and d.c.tag == "도적" and rng.randf() < 0.45:
		L("mo", "%s 몸을 틀어 흘려냈다" % ga(nm(d)), {"fx": "dodge", "a": a.key, "f": d.key})
		return
	var dg := mv(d, "dodge")      # 11/29 보이는 회피 —— 키트 칸 P 수치 (data/kit.json p.m.dodge)
	if dg > 0.0 and not a.countering and rng.randf() < dg:
		L("mo", "%s 몸을 틀어 흘려냈다" % ga(nm(d)), {"fx": "dodge", "a": a.key, "f": d.key})
		if amb:
			_unhide(a)      # 빗나가도 공격했으니 드러난다
		return
	var A := eff(a, "atk")
	var Dv := eff(d, "def")
	if pierce > 0: Dv *= (1 - pierce)
	Dv *= 1.0 - mv(a, "rpierce")
	if a.ts and a.ts.stat == "brk": Dv *= (1 - a.ts.v)
	var crit: bool = rng.randf() < DB.PSV.base_crit + mv(a, "crit")
	var cm: float = (DB.PSV.base_critd + mv(a, "critd")) if crit else 1.0
	var op := 1.0 if a.opens >= roundi(turn_mul) else 1.0 + mv(a, "opener")
	a.opens += 1
	var dmg := A * (A / (A + Dv)) * m_mul(a) * rnd(0.9, 1.1) * mult * cm * op * (1.0 - mv(d, "dr")) * _amp_once(a)
	if amb:
		dmg *= 1.0 + AMBUSH_X
	var shf := 0.0
	if shield_enabled:
		shf = _shield(d, dmg_kind(a))      # 11/8 갑옷 · 결계 —— 피해 종류는 때리는 장수의 병종 (평타 · 기술 · 고유기 · 잔기술 · 반격 모두 여기로 온다). 11/28 곱하기는 _matchup 에서
	if d.troops / d.max <= 0.5:
		dmg *= 1.0 + mv(a, "int_low")          # 기책 —— 병력 절반 아래인 적에게
	if a.in_skill:
		dmg *= 1.0 + mv(a, "sk_amp")           # 신산 —— 기술 피해
	dmg *= 1.0 - _guard(a, d)
	dmg *= _omen_mul(a, d)      # 제갈량 천문
	dmg *= _late_mul(d)         # 사마의 후발제인
	if _in_ult:
		dmg *= (1.0 - _buff_sum(d, "uguard")) * (0.0 if _ult_null else 1.0)
	var fm := _fire_mul(a, d)
	var wm := 1.0
	var tm := _tac_mul(a, d)
	var sm := _scheme_mul(a, d)
	if _phalanx(d):
		dmg *= 1.0 - float(DB.PSV.guard.dr)        # 방진 —— 받는 물리 피해 감소
	dmg *= fm * wm * tm * sm
	dmg *= _matchup(a, d, shf, pre)      # 11/28 상대 병종 · 자리 때문에 생기는 배율을 한데 모아 MU_LO ~ MU_HI 로 묶는다
	dmg *= _role_mul(a, d, true)
	var mu := _kiin_matchup(a, d)      # 교변 장합 —— 상성이 불리한 공격은 아군이 덜 받는다
	dmg *= mu
	var loss := _stand(d, _kiin_guard(d, maxf(1, roundf(dmg * K.troop * pace * atk_up * _len_k * _one))))
	if ratio_probe_on and a.camp != d.camp:
		_ratio_probe(a, d, loss, A, Dv, rpre)
	if _in_ult and _ult_by != null and not ult_cap.is_empty():
		loss = _ult_clamp(d, loss)
	var shared := 0.0
	if mu < 1.0:
		stats.mu_n += 1
		stats.mu_cut += loss / mu - loss
	var sh_to: Array = _kiin_share(d, loss)      # 단복 서서 —— 받는 피해의 일부를 가까운 아군이 나눠 받는다 (분담 피해는 다시 나누지 않는다)
	if not sh_to.is_empty():
		shared = float(sh_to[0].amt) * sh_to.size()
		loss -= shared
		stats.dmg += shared      # 분담한 몫도 받은 피해 합계에 (맞은 부대 n + 분담 sh = 원래 피해)
	var jam: float = ROLE.rogue_gauge if (hidden_class_on and tag_roles and a.c.tag == "도적") else mv(a, "jam")      # 11/29 숨은 도적 효과는 끔 —— 보이는 교란(키트 칸 P 의 jam)만
	if jam > 0.0 and not a.countering:      # 교란 —— 맞힌 적의 고유기 게이지 · 기술 충전을 깎는다
		d.gauge = maxf(0.0, d.gauge - jam)
		if not d.sk_ch.is_empty():
			for jj in d.sk_ch.size():      # 따로 충전이면 기술마다 깎는다
				d.sk_ch[jj] = maxf(0.0, d.sk_ch[jj] - jam * JAM_CHARGE)
		if _kt != null and d.kit != null:
			_kt.rogue_hit(d, jam / ROLE.rogue_gauge)      # 11/27 키트 장수는 충전이 없다 —— 재사용 대기가 조금 밀린다
	var assists := []
	if shield_enabled:      # 11/9 깎기 기여 기록 —— 깎기가 없었다면 막 그대로였을 몫과의 차이를 건 장수에게
		var gk := dmg_kind(a)
		var gs: Dictionary = d.shred[gk]
		if int(gs.t) > 0 and str(gs.by) != "":
			var gb := clampf(float(d.shield[gk]), 0.0, _gv("cap", 0.75))
			var gc := _shield(d, gk)
			if gc < gb:
				for gu in units:
					if gu.key == gs.by:
						var gain := loss * (1.0 - (1.0 - gb) / (1.0 - gc))
						gu.gain += gain
						if gain > 0.0:
							assists.append({"from": gu.key, "st": "shred_" + gk, "n": gain})
						break
	stats.tac_amp += loss * (1.0 - 1.0 / tm)
	stats.scheme_amp += loss * (1.0 - 1.0 / sm)
	if a.countering:
		stats.counter_dmg += loss
	if not _in_ult:
		if _hit_kind == "int": stats.intd += loss
		else: stats.phys += loss
		if _phalanx(d): stats.ph_taken += loss
	stats.fire_amp += loss * (1.0 - 1.0 / fm)
	stats.water_amp += loss * (1.0 - 1.0 / wm)
	_stat(d, loss)
	a.over += maxf(0.0, loss - maxf(0.0, d.troops))      # 11/19 남은 병력을 넘친 몫 (기록만 —— 결과창은 dmg − over 를 실제 피해로)
	var blocked := loss * shf / maxf(0.25, 1.0 - shf)
	a.blk += blocked      # 11/22 막힌 몫 (기록만 —— 플레이 기록 battle_end.units[].blk)
	d.troops -= loss
	a.dmg += loss + shared
	d.last_hit = a
	_charge(d, a, loss)
	_paeup_snipe(a, d)
	if amb:
		_unhide(a)
		L("sk", "%s의 기습 —— 은신에서 뛰쳐나와 일격 (피해 +%d%%)" % [nm(a), roundi(AMBUSH_X * 100)], {"fx": "skill", "a": a.key, "name": "기습", "kind": dmg_kind(a)})
	_paeup_kin(d)
	var hx := {"fx": _hit_kind, "a": a.key, "f": d.key, "n": loss, "crit": crit, "fire": fm > 1.0, "water": wm > 1.0}
	if blocked > 0.0:
		hx["guard_kind"] = dmg_kind(a)
		hx["guard_blocked"] = blocked
	if not assists.is_empty():
		hx["assists"] = assists
	if mu < 1.0:
		hx["mu"] = true                      # 교변 장합 —— 상성이 불리한 공격이라 줄어든 타격
	if shared > 0.0:
		hx["sh"] = shared                    # 단복 서서 —— 나눠 준 병력 합 (n 은 맞은 부대가 남긴 몫, n + sh = 원래 피해)
		hx["sh_to"] = sh_to.map(func(x): return x.key)
	L(a.camp, "%s%s %s %s — 병력 %s 손실" % ["치명타! " if crit else "", ga(nm(a)), eul(nm(d)), "쳤다" if _hit_kind == "int" else "들이쳤다", num(loss)], hx)
	_ignite(a, d)
	_soak(a, d)
	_wash(a)
	_tac_hit(a, d, true)
	_after_hit(a, d, loss)
	_cleave(a, d, mult, true)
	if not no_counter and d.alive:
		var stance = null
		for b in d.buffs:
			if b.stat == "counter": stance = b
		var ph := _phalanx(d)
		var p: float = (0.70 if hidden_class_on and d.caps.has("창병") and d.c.tag == "창병" else 0.0) + (stance.amt if stance else 0.0) + mv(d, "counter")
		if ph:
			p += float(DB.PSV.guard.counter)           # 방진 —— 반격 확률 +
		if p > 0 and rng.randf() < p:
			L("sk", "%s 창을 되받아 찔렀다" % ga(nm(d)), {"fx": "buff", "f": d.key})
			var cmul := 1.28
			if ph:
				cmul *= 1.0 + float(DB.PSV.guard.amp)       # 방진 —— 반격 피해 +
			if guard_enabled:
				cmul *= 1.0 + mv(d, "counter_hit") + (mv(d, "phalanx_amp") if ph else 0.0)     # 반격(즉발) · 역습
			var yc := _buff_sum(d, "counter_amp")      # 11/12 인연 주제 『반격』 —— 반격 피해 + (없으면 그대로)
			if yc > 0.0:
				cmul *= 1.0 + yc
			stats.counters += 1
			_chain(d.camp, "반격", d.key)
			d.countering = true
			phys_hit(d, a, cmul, true)
			d.countering = false
			if ph and mv(d, "phalanx_break") > 0 and a.alive:            # 일신시담 —— 방진 중 되받아치면 적 방어를 크게 깎는다
				if shield_enabled:
					_shred(d, a, "phys", _shred_v(d) * _gv("shred_big", 1.5), int(_gv("shred_dur", 3)), "일신시담")      # 11/8 갑옷을 크게 벗긴다
				else:
					_cut(d, a, "def", 0.15 * d.c.atk, "일신시담")


func int_hit(a: Unit, d: Unit, mult: float, spread: int) -> void:
	# 11/6 사용자 #15: 책략 피해 경로를 없앤다 —— 계산은 phys_hit 와 같다 (공격 vs 방어). 범위(aoe) · 반격 없음 · 반목(sow)만 남긴다.
	# 사건 종류는 "int" 로 남겨 화면이 책략 연출(보랏빛 숫자 · 투사체)을 그대로 쓴다
	_hit_kind = "int"
	phys_hit(a, d, mult * (K.aoe if spread >= 3 else 1.0), true, 0.0)
	_hit_kind = "phys"
	if scheme_enabled and d.alive and d.troops > 0 and mv(a, "sow") > 0 and rng.randf() < mv(a, "sow"):     # 반목 —— 책략이 맞으면 혼란
		stats.confuses += 1
		stats["sig_sow"] = int(stats.get("sig_sow", 0)) + 1
		_chain(a.camp, "반목", a.key)
		inflict(a, d, "confuse", 1, int(DB.PSV.scheme.dur))


var _hit_kind := "phys"      # phys_hit 가 기록할 사건 종류 (int_hit 가 바꾼다)


# ───────── 11/8 피해 두 갈래 · 갑옷 · 결계 · 깎기 (docs/역할_재설계_1108.md 3장) ─────────

## 피해 종류 —— 때리는 장수의 병종 ("phys" 물리 · "int" 책략). 기술의 kind · _hit_kind 는 연출에만
func dmg_kind(u: Unit) -> String:
	return DB.dmg_kind(u.c.tag)


## 받는 쪽의 막 —— 병종(또는 우두머리 성질) 막 − 걸린 깎기, 0 ~ cap
func _shield(d: Unit, k: String) -> float:
	var s: Dictionary = d.shred[k]
	return clampf(float(d.shield[k]) - (float(s.v) if int(s.t) > 0 else 0.0), 0.0, _gv("cap", 0.75))


static func _gv(k: String, dflt: float) -> float:
	return float(DB.GUARD.get(k, dflt))


## 병종 배율 —— 점검 덮어쓰기 → class_guard 순으로 찾고 없으면 1. 값이 등급표면 그 등급 값
## 11/28 병종 배율을 끄면(DB.class_ratio_on 거짓) 준 피해 dmg · 받는 피해 taken 은 1 (점검 덮어쓰기 tune_over 는 그대로 먹는다. raw 는 끈 상태에서도 데이터 값 —— 점검용)
static func class_tune(key: String, tag: String, tier: int, raw := false) -> float:
	if not raw and not DB.class_ratio_on and key in ["dmg", "taken"] and not tune_over.get(key, {}).has(tag):
		return 1.0
	var v = tune_over.get(key, {}).get(tag, DB.GUARD.get(key, {}).get(tag, 1.0))
	if v is Dictionary:
		return float(v.get(str(tier), 1.0))
	return float(v)


## 깎는 양 —— 장수 등급표 (1단계는 등급만, 장수별 레벨 차이는 2단계). 11/9 기인은 기인 값 (DB.shred_val)
static func _shred_v(a: Unit) -> float:
	return DB.shred_val(a.c.id)


## 갑옷(k = "phys") · 결계("int") 깎기 —— 대상마다 종류별 가장 센 하나. 난수를 쓰지 않는다.
## 지금 걸린 값 이하면 다른 출처는 무시(같은 값은 먼저 건 것 유지), 같은 출처는 남은 턴만 갱신. 더 크면 바꿔 끼운다 (출처 a.key —— 기여 계산용)
func _shred(a: Unit, d: Unit, k: String, v: float, dur: int, why: String) -> void:
	if not cut_enabled or not d.alive or v <= 0.0 or dur <= 0:
		return
	var s: Dictionary = d.shred[k]
	if int(s.t) > 0 and v <= float(s.v):
		if s.by == a.key:
			s.t = maxi(int(s.t), dur)
		return
	s.v = v
	s.t = dur
	s.by = a.key
	stats.shreds += 1
	if float(d.shield[k]) > 0.0:      # 막이 없는 적은 기록만 줄인다 (걸린 것은 같다)
		L("st", "『%s』 %s의 %s −%d%%" % [why, nm(d), "갑옷" if k == "phys" else "결계", roundi(v * 100)],
			{"fx": "debuff", "f": d.key, "st": "shred_" + k, "n": v, "from": a.key})


## 깎기 남은 턴 —— 턴 끝마다 (실시간 엔진은 period 마다) tick_status 가 부른다
func _shred_tick() -> void:
	if not shield_enabled:
		return
	for u in units:
		for k in u.shred:
			if int(u.shred[k].t) > 0:
				u.shred[k].t = int(u.shred[k].t) - 1

## 병종 역할 배율 (tag_roles) —— 준 피해에 곱한다
func _role_mul(a: Unit, d: Unit, phys: bool) -> float:
	if not tag_roles or not DB.class_ratio_on:      # 11/28 병종 배율 끔 —— 창병 SPEAR_ATK · 기병 CHARGE · horse_after · 궁병 bow_cover · 도적 rogue_all · dmg 모두 1 (몫은 class_base 능력치로)
		return 1.0
	var g := 1.0
	if phys and INT_TAG.has(d.c.tag):      # 책략계는 물리에 덜 맞는다 (후열이 먼저 무너져 3장 덱 승률 21~42%) —— 11/5 책사도 (생존 26~33%)
		g = ROLE.int_guard
	if a.c.tag == "기병":
		g *= ROLE.horse_all
	return _role_tag(a, d, phys) * g * class_tune("dmg", a.c.tag, a.c.tier)      # 11/6 #15 책략 전용 배율(INT_LOW · strat_int …)은 쓰지 않는다 —— 피해 경로가 하나. 11/8 병종 배율. 11/28 받는 쪽 병종 배율(taken) · 맞붙음 상성은 _matchup 으로


## 11/28 점검 (tests/cls_audit --mode=fold) —— 병종 배율을 끈 판에서 타격마다 「켜져 있었다면 곱해졌을 옛 배율」을 피해 무게로 센다.
##   key "병종:등급" (기인은 "병종:기인") → [피해 합, 피해 × 옛 배율 합, 피해 × 상대 방어/내 공격 합]. 옛 배율 = _role_tag · horse_all · dmg (+ 실시간 cav_charge · 원거리 병종 차)
static var ratio_probe_on := false
static var ratio_probe := {}
var _rp_pre := 1.0
var _rp_charged := {}


func _ratio_probe(a: Unit, d: Unit, loss: float, A: float, Dv: float, rpre: float) -> void:
	var m := rpre * class_tune("dmg", a.c.tag, a.c.tier, true)
	match a.c.tag:
		"창병":
			m *= SPEAR_ATK.get(a.c.tier, 0.6)
		"기병":
			m *= ROLE.horse_all
			if not a.countering and not _rp_charged.has(a):
				_rp_charged[a] = true
				m *= ROLE.horse_after if _kv(d.camp, "no_charge") else CHARGE.get(a.c.tier, ROLE.charge) * (1.5 if _kv(a.camp, "charge_up") else 1.0)
			else:
				m *= ROLE.horse_after
		"궁병":
			if units.any(func(o): return o.alive and o.camp == a.camp and o.c.tag == "창병"):
				m *= ROLE.bow_cover
		"도적":
			m *= ROLE.rogue_all
	var key := "%s:%s" % [a.c.tag, "기인" if str(a.c.get("kind", "")) == "kiin" else str(a.c.tier)]
	var r: Array = ratio_probe.get(key, [0.0, 0.0, 0.0])
	r[0] += loss
	r[1] += loss * m
	r[2] += loss * Dv / maxf(1.0, A)
	ratio_probe[key] = r


## 11/28 사용자: "병종 상성을 없애고 일부 특기로 대처 · −85% 같은 극단은 없어야" (docs/상성_제거_1128.md)
## 한 타격에서 상대 병종 · 자리 때문에 생기는 배율 —— 병종 상성표(꺼짐) × 받는 쪽 병종 배율(taken) × 맞붙음 상성(_engage_mul, 꺼짐 ENGAGE_ON)
##   × 실시간 엔진 자리 배율(pre: 창벽 · 창병끼리, 꺼짐) × 상성 특기(_counter_trait) —— 적에게 친 타격만 MU_LO ~ MU_HI 로 묶는다. 갑옷 · 결계(깎기 반영)는 묶지 않고 그 위에 곱한다
const MU_LO := 0.5
const MU_HI := 1.6
static var mu_clamp_on := true       # 점검(tests/cls_audit --old)만 끈다
static var counter_trait_on := true  # 상성 특기 —— 점검만 끈다
static var mu_probe_on := false      # 점검 —— 합성 배율(묶기 전) 분포를 mu_probe 에 센다
static var mu_probe := {}
var _mu_pre := 1.0


func _matchup(a: Unit, d: Unit, shf: float, pre: float) -> float:
	var mu := pre * (DB.cls_mul(a.c.tag, d.c.tag, a.c.tier) if counter_enabled else 1.0)
	if tag_roles:
		mu *= class_tune("taken", d.c.tag, d.c.tier) * _engage_mul(a, d)
	if a.camp == d.camp:
		return mu * (1.0 - shf)
	mu *= 1.0 + _counter_trait(a, d)
	if mu_probe_on:
		var b := "<0.5" if mu < 0.5 else (">1.6" if mu > 1.6 else "%.1f~" % (floorf(mu * 10.0) / 10.0))
		mu_probe[b] = int(mu_probe.get(b, 0)) + 1
	return (1.0 - shf) * (clampf(mu, MU_LO, MU_HI) if mu_clamp_on else mu)      # 갑옷 · 결계(토벌 우두머리 막 0.45~0.6 포함)는 묶지 않는다


## 11/28 상성 특기 —— 상대 병종에 맞는 키(vs_cav 기병 · vs_bow 궁병 · vs_spear 창병 · vs_int 책략계)의 값만큼 주는 피해 + (passives.json counter)
func _counter_trait(a: Unit, d: Unit) -> float:
	if not counter_trait_on:
		return 0.0
	match d.c.tag:
		"기병": return mv(a, "vs_cav")
		"궁병": return mv(a, "vs_bow")
		"창병": return mv(a, "vs_spear")
		"책사", "모사", "유생": return mv(a, "vs_int")
	return 0.0


## 11/8 맞붙음 상성 —— 실제 자리에서 생기는 상성 (묶인 원거리 · 창병 정면의 도적 · 묶이지 않은 후열을 노리는 도적). 자리가 없는 턴제 엔진은 1, 실시간 엔진(RtBattle)이 덮어쓴다
func _engage_mul(_a: Unit, _d: Unit) -> float:
	return 1.0


## 11/8 맞붙음 · 지원 값 (class_guard.engage) —— 점검 덮어쓰기(tune_over.engage) 먼저
## 11/28 사용자: "창병 정면에 막힌 기병 돌격 ×0.3, 창병 정면에 선 도적 ×2.5 등 이런 것도 없애줘" —— 병종 조합으로 걸리는 맞붙음 배율을 모두 끈다 (값은 데이터에 남김, true 면 예전 그대로)
const ENGAGE_ON := false
static var engage_on := ENGAGE_ON      # 점검(tests/cls_audit --old)만 바꾼다
static func engage_v(k: String, dflt: float) -> float:
	if not engage_on:
		return 1.0
	return float(tune_over.get("engage", {}).get(k, DB.GUARD.get("engage", {}).get(k, dflt)))


## 11/8 지원 병종 등급 성장(sup_mul —— 유생 치료 · 모사 사기 깎기 등급 배율, ROLE.schol_heal · schem_morale)은 12/2 없앴다 ——
##   전투 중에 곱하지 않고 카드 기술 · 고유기 수치에 한 번 녹였다 (DB.fold_sup_eff · _fold_sup_ult, Kit._fold_sup_kit). 화면 설명 = 실제


func _role_tag(a: Unit, d: Unit, phys: bool) -> float:
	match a.c.tag:
		"창병":
			return SPEAR_ATK.get(a.c.tier, 0.6)
		"기병":
			if phys and not a.charged and not a.countering:
				a.charged = true
				if _kv(d.camp, "no_charge"):       # 함진 고순 —— 적 기병 첫 돌격 막음
					return ROLE.horse_after
				return CHARGE.get(a.c.tier, ROLE.charge) * (1.5 if _kv(a.camp, "charge_up") else 1.0)      # 서량 마등
			return ROLE.horse_after
		"궁병":
			if units.any(func(o): return o.alive and o.camp == a.camp and o.c.tag == "창병"):
				return ROLE.bow_cover
		"도적":      # 11/8 후열 가산(rogue_vs_int 1.7 · rogue_vs_bow 1.3)은 맞붙음 상성(engage.rogue_free —— 묶이지 않은 후열)과 병종 상성표로 합쳤다
			return ROLE.rogue_all
		"책사":
			if not phys: return ROLE.strat_int * STRAT_HI.get(a.c.tier, 1.0)
		"모사":
			if not phys: return ROLE.schem_int
		"유생":
			if not phys: return ROLE.schol_int
	return 1.0


func morale_hit(d: Unit, amt: float, who: String, spread: int, src: Unit) -> void:
	var a: float = amt * pace * _one * (K.aoe if spread >= 3 else 1.0) * morale_guard(src, d)
	if src: a *= 1.0 + mv(src, "mdeal")
	if morale_one:
		a = morale_cap(d, a * (1.0 - mshield_of(d)))
	else:
		a *= 1.0 - mv(d, "mshield")
	d.morale -= a
	if src: src.mdmg += a
	L("mo", "『%s』에 %s의 군세가 술렁인다 — 사기 %d 감소" % [who, nm(d), roundi(a)],
		{"fx": "morale", "f": d.key, "m": a})


## 11/28 사기 일원화 (docs/사기_피해_조정_1128.md, 사용자 "1,2,3 진행해") —— 적이 일으킨 사기 감소는 모두 이 길로:
## 등급 저항(morale_guard —— 낮은 등급이 높은 등급의 사기를 꺾으면 준다) · 받는 사기 피해 −(mshield + 초월 지휘 오라) · 초당 상한.
## 개성(sig_rt) · 키트(kit_rt) · 패업 · 개전 특기 · 기인 개전 · 역병 · 공포(terror) · 잡기술 · 군략이 옛날에는 o.morale -= 값 으로 바로 깎았다 (저항 · 감소 · 상한 없음).
## 반파 · 괴멸 · 총붕괴 · 결전 · 패주 전염(정산 구조 사기)은 적이 직접 깎는 것이 아니라 여기로 오지 않는다.
static var morale_one := true          # false 면 옛 길 (직접 깎기는 저항 · 감소 · 상한 없이) —— 점검 장면 비교용
static var morale_cap_sec := 8.0       # 한 부대가 1초 창마다 적에게 잃는 사기 상한 (0 이면 끔 · 실시간 엔진만 —— 턴 엔진은 _tm 이 없다)
var _mcap := {}                        # 부대 key -> [창 시작 초, 그 창에서 잃은 사기]
static var cmd_aura_on := true         # 초월 지휘 오라를 쓴다 (점검 장면 비교용)
var _cmd_u: Array = []                 # 초월 지휘 오라 장수 (mshield_aura —— 원술 칭제 · 소교 청아, passives.json sig · _cmd_setup)


## 받는 사기 피해 − (0 ~ 0.9) —— 특기 mshield + 같은 진영 지휘 오라 중 가장 센 것 (살아 있는 동안)
func mshield_of(d: Unit) -> float:
	var x := mv(d, "mshield")
	var c := 0.0
	for o in _cmd_u:
		if o.alive and o.camp == d.camp:
			c = maxf(c, float(o.m.get("mshield_aura", 0.0)))
	return clampf(x + c, 0.0, 0.9)


## 초당 상한 —— 1초 창마다 morale_cap_sec 까지만 깎는다. 실제로 깎을 양을 돌려준다
func morale_cap(d: Unit, a: float) -> float:
	if morale_cap_sec <= 0.0 or a <= 0.0 or not _by_distance():
		return a
	var w: Array = _mcap.get(d.key, [-9.0, 0.0])
	if _tm - float(w[0]) >= 1.0:
		w = [_tm, 0.0]
	var x := minf(a, maxf(0.0, morale_cap_sec - float(w[1])))
	w[1] = float(w[1]) + x
	_mcap[d.key] = w
	return x


## 적이 일으킨 사기 감소 하나 —— 실제로 깎은 양을 돌려준다 (src 가 없으면 등급 저항 없음). timed = false 는 개전 · 군략 단계처럼 시각 밖의 일 (상한 밖)
func morale_loss(d: Unit, v: float, src: Unit, timed := true) -> float:
	if d == null or v <= 0.0:
		return 0.0
	var a := v
	if morale_one:
		a *= morale_guard(src, d) * (1.0 - mshield_of(d))
		if timed:
			a = morale_cap(d, a)
	d.morale -= a
	return a


func _cmd_setup() -> void:
	_cmd_u.clear()
	_mcap.clear()
	if not cmd_aura_on:
		return
	for u in units:
		if float(u.m.get("mshield_aura", 0.0)) > 0.0:
			_cmd_u.append(u)


## 진영에서 살아 있는 가장 높은 등급 장수 (행동 장수가 없는 사기 감소의 등급 저항 —— 개전 특기)
func _side_top(cp: String) -> Unit:
	var best: Unit = null
	for o in units:
		if o.alive and o.camp == cp and (best == null or o.c.tier > best.c.tier):
			best = o
	return best


func heal_troop(d: Unit, ratio: float, who: String, src: Unit) -> void:
	if not d.alive or _scorched(d): return
	if _kt != null and not d.kt.is_empty() and _kt.no_heal(d): return      # 11/27 키트 —— 치료를 받지 못하는 동안 (미혹 · 단량 · 열화)
	if _no_ally(d) and src != d: return      # 여포 무쌍 —— 아군의 치료를 받지 않는다
	if virtue_enabled and _side_max(_foe(d.camp), "starve") > 0:
		ratio *= 1.0 - float(DB.PSV.virtue.starve)      # 단량 —— 적이 군량을 끊었다
	if _kv(_foe(d.camp), "heal_cut"):      # 흑산 장연 —— 적 회복 −50%
		ratio *= 0.5
	var g := minf(roundf(d.max * ratio * pace * _len_k * _one), d.max - d.troops)      # 11/22 _len_k —— 치료도 피해와 같이 줄여 비율을 지킨다
	if g <= 0: return
	d.troops += g
	if src:
		src.heal += g / 300.0
		src.htr += g
		src.theal += g / d.max      # 점검용 —— 병력 치료만 (최대 병력 대비)
	var hx := {"fx": "heal", "f": d.key, "n": g}
	if src and src != d:
		hx["healer"] = src.key      # 11/19 화면 출처 (기록만)
	L("hl", "『%s』에 %s의 대오가 정비된다 — 병력 +%s" % [who, nm(d), num(g)], hx)
	if virtue_enabled and _side_max(d.camp, "moved") > 0:
		_give_moved(d)


## flat —— 값을 그대로 준다 (12/3 카드 기술의 사기 회복 heal: pace 를 카드를 만들 때 값에 녹였다 —— DB.fold_sup_eff)
func heal_morale(d: Unit, amt: float, who: String, src: Unit, flat := false) -> void:
	if _no_ally(d) and src != d: return      # 여포 무쌍
	if _kt != null and not d.kt.is_empty() and _kt.no_morale(d): return      # 11/27 키트 —— 사기가 회복되지 않는 동안 (오소기습)
	var b := d.morale
	d.morale = minf(MORALE_MAX, d.morale + (amt if flat else amt * pace * _one))
	var g := d.morale - b
	if src and g > 0:
		src.heal += g
		src.hmo += g
	if g > 0.5:
		L("hl", "『%s』에 %s의 군세가 다시 일어선다 — 사기 +%d" % [who, nm(d), roundi(g)],
			{"fx": "heal", "f": d.key, "m": g})


## src —— 같은 기술에서 온 같은 능력치 버프 · 디버프는 겹치지 않고 지속만 새로 고친다 (11/25 조운 기술 71회 조사).
## 예전엔 쌓여 곱해졌다: 용담창술(자신 속도 +35%)이 행동 간격을 줄이고 → 기술이 더 잦아지고 → 속도가 또 쌓여 한 판에 속도 136 → 8,700 (틱마다 행동, 17초에 기술 71회)
static var buff_src := true      # false 면 예전처럼 쌓인다 (점검 비교용)
func add_buff(u: Unit, b: Dictionary, src := "") -> void:
	if _no_ally(u) and b.amt > 0 and not u.in_skill and not (_in_ult and _ult_by == u): return      # 여포 무쌍 —— 아군이 거는 버프를 받지 않는다
	var dur := roundi(int(b.dur) * _long)
	if src != "" and buff_src:
		for x in u.buffs:
			if x.get("src", "") == src and x.stat == b.stat:
				x.dur = maxi(int(x.dur), dur)
				if absf(float(b.amt)) > absf(float(x.amt)): x.amt = float(b.amt)
				return
	u.buffs.append({"stat": b.stat, "amt": float(b.amt), "dur": dur, "src": src} if src != "" else {"stat": b.stat, "amt": float(b.amt), "dur": dur})
	var up: bool = b.amt > 0
	L("sk", "%s의 %s %s · %s%d%%" % [nm(u), ga(DB.D.STATNM.get(b.stat, b.stat)), "올랐다" if up else "꺾였다",
		"+" if up else "", roundi(b.amt * 100)], {"fx": "buff", "f": u.key, "up": up})


## 한 턴의 실제 길이 (초) —— 전투 기록에 지속을 초로 적을 때. 턴 엔진은 기본 길이로 어림, 실시간 엔진은 이번 전투의 period
func _turn_sec() -> float:
	return RtBattle.period_base


func inflict(a: Unit, d: Unit, kind: String, val: float, dur: int) -> void:
	if not d.alive: return
	if _kt != null and _kt.st_block(a, d, kind): return      # 11/27 키트 —— 장각 태평도 (상태이상에 걸리지 않는 동안)
	if kind == "confuse" and cf_guard:
		if has_st(d, "confuse"):
			return      # 혼란 중에 또 걸어도 늘지 않는다
		if _cf_now() < d.cf_imm:
			stats["cf_block"] = int(stats.get("cf_block", 0)) + 1
			L("st", "%s 정신을 다잡아 혼란에 걸리지 않는다" % ga(nm(d)), {"fx": "resist", "f": d.key, "st": "confuse", "guard": true})
			return
	if mv(d, "stres") > 0 and rng.randf() < mv(d, "stres"):
		stats["sig_resist"] = int(stats.get("sig_resist", 0)) + 1
		L("st", "%s 『%s』%s 버텨냈다" % [ga(nm(d)), DB.D.STATUS[kind].n, "을" if jong(DB.D.STATUS[kind].n) else "를"],
			{"fx": "resist", "f": d.key, "st": kind})
		return
	var stx: float = (1 + a.ts.v) if a and a.ts and a.ts.stat == "stx" else 1.0
	var ext := 1 if a and a.caps.has("책사") else 0      # 11/27 술사 현혹(저항 무시 · 지속 +1)은 병종과 함께 없앴다
	var resist := morale_guard(a, d) if d.c.tier >= K.guardFrom else 1.0
	var scale: float = d.max * pace if kind in ["burn", "flood", "bleed"] else (pace if kind == "plague" else 1.0)
	var fire := 1.0
	var sp := 0.0
	if kind == "burn":
		fire = _burn_mul(a, d)
		ext += int(mv(a, "burn_dur")) if a else 0
		sp = mv(a, "spread") if a else 0.0
	elif kind == "flood" and water_enabled:
		fire = 1.0 - minf(0.9, mv(d, "flood_res"))
	var amp := 1.0 + (mv(a, "st_amp") if a and kind in ["burn", "flood", "bleed", "plague"] else 0.0)     # 요술
	var cd := class_tune("dmg", a.c.tag, a.c.tier) if a and kind in ["burn", "bleed"] else 1.0      # 11/8 병종 배율 —— 지속 피해(화상 · 출혈)도 건 장수 병종의 준 피해 배율을 받는다
	var v := maxf(1, roundf(val * scale * stx * resist * fire * amp * cd))
	var t := roundi((maxi(dur, 1) + ext) * _long)
	if kind == "flood":
		_steam(d)
	var old = null
	for s in d.st:
		if s.k == kind: old = s
	if old:
		var spread_by := str(old.get("spread_by", old.get("by", "")))
		if sp > float(old.get("sp", 0.0)) and a:
			spread_by = a.key
		old["spread_by"] = spread_by
		if v > old.val and a:
			old.by = a.key      # 더 센 쪽이 덮어쓰면 출처도 그쪽 (지속 피해 기록)
		old.val = maxf(old.val, v)
		old.dur = maxi(old.dur, t)
		old.sp = maxf(old.get("sp", 0.0), sp)
	else:
		if d.st.size() >= _st_cap(d):
			var w = d.st[0]
			for s in d.st:
				if s.dur <= w.dur: w = s
			d.st.erase(w)
			if w.k == "confuse": _cf_off(d)
		d.st.append({"k": kind, "val": v, "dur": t, "sp": sp, "by": a.key if a else "", "spread_by": a.key if a else ""})
		if kind == "confuse" and cf_guard:
			var ent: Dictionary = d.st[d.st.size() - 1]
			d.cf_t0 = _cf_now()
			d.cf_n += 1
			if _by_distance():      # 실시간 —— 평균 길이는 예전(턴 경계에서 풀림: (t − ½) 턴)과 같게, 등급 저항만큼 줄여 초로 끝낸다
				var sec := minf(cf_max_sec, maxf(0.5, float(t) - 0.5) * _turn_sec() * (1.0 - float(cf_tier_res.get(int(d.c.tier), 0.0))))
				ent["end"] = d.cf_t0 + sec
				_cf_live += 1
				L("st", "%s 『%s』에 걸렸다 — %s" % [ga(nm(d)), DB.D.STATUS[kind].n, DB.sec_str(sec)],
					{"fx": "status", "f": d.key, "st": kind, "from": a.key if a else "", "spread": false})
				if temper_enabled and a and a.alive and a.camp != d.camp and not _in_ult:
					_gauge_add(a, _tw(a, "status"))
				return
	L("st", "%s 『%s』에 걸렸다 — %s" % [ga(nm(d)), DB.D.STATUS[kind].n, DB.sec_str(t * _turn_sec())],
		{"fx": "status", "f": d.key, "st": kind, "from": a.key if a else "", "spread": false})
	if temper_enabled and a and a.alive and a.camp != d.camp and not _in_ult:      # 11/7 지략 —— 상태이상을 걸 때마다 찬다
		_gauge_add(a, _tw(a, "status"))


## 반간 —— 풀린 혼란이 같은 열 이웃에게 옮겨 간다 (한 번만)
func _cf_pass(u: Unit) -> void:
	var cand := units.filter(func(o): return o.alive and o != u and o.camp == u.camp and _same_line(o, u) and not has_st(o, "confuse"))
	if cand.is_empty(): return
	var t: Unit = cand[rng.randi() % cand.size()]
	stats.passes += 1
	_chain(_foe(u.camp), "반간")
	inflict(null, t, "confuse", 1, int(DB.PSV.scheme.dur))
	var c = _st_of(t, "confuse")
	if c: c.passed = true


## 11/25 혼란 연쇄 방지 —— 지금 시각 (실시간은 초, 턴 엔진은 턴 × 기본 턴 길이)
func _cf_now() -> float:
	return _tm if _by_distance() else float(_turn) * _turn_sec()


var _cf_live := 0      # 초로 끝나는 혼란이 걸린 부대 수 (0 이면 _cf_tick 을 건너뛴다)

## 혼란이 풀렸다 —— 겪은 길이를 적고 내성을 건다
func _cf_off(u: Unit) -> void:
	if not cf_guard or u.cf_t0 < 0.0:
		return
	var now := _cf_now()
	var took := maxf(0.0, now - u.cf_t0)
	u.cf_sec += took
	u.cf_t0 = -1.0
	u.cf_imm = now + maxf(cf_imm_min, took * cf_imm_mul)


## 실시간 —— 끝 시각이 지난 혼란을 푼다 (틱마다, 걸린 부대가 있을 때만)
func _cf_tick() -> void:
	if _cf_live <= 0:
		return
	var done := []
	for u in units:
		for s in u.st:
			if s.k == "confuse" and s.has("end"):
				if not u.alive or _tm >= float(s.end):
					u.st.erase(s)
					done.append([u, s])
				break
	for x in done:
		var u: Unit = x[0]
		_cf_off(u)
		var kp: bool = _kt != null and x[1].has("kt_pass")      # 11/27 키트 —— 제갈량 팔문 (그 고유기의 혼란만)
		if u.alive and not x[1].get("passed", false) and scheme_enabled and (kp or _side_max(_foe(u.camp), "confuse_pass") > 0):
			if kp:
				_kt.cf_passed(u, x[1])
			_cf_pass(u)      # 반간 —— 옮겨 간 혼란도 초로 끝난다
	var live := 0      # 옮겨 간 혼란까지 다시 센다 (앞서 훑은 부대에 걸려도 놓치지 않게)
	for u in units:
		for s in u.st:
			if s.k == "confuse" and s.has("end"):
				live += 1
				break
	_cf_live = live


func cleanse(u: Unit) -> bool:
	if u.st.is_empty(): return false
	if _kt != null:      # 11/27 키트 —— 장각 대현량사: 장각이 건 혼란은 풀어 낼 수 없다 (풀 수 있는 첫 상태를 씻는다)
		var ci := -1
		for i in u.st.size():
			if not _kt.cleanse_block(u, u.st[i]):
				ci = i
				break
		if ci < 0:
			return false
		if ci > 0:
			var keep = u.st[ci]
			u.st.remove_at(ci)
			u.st.push_front(keep)
	var k: String = u.st.pop_front().k
	if k == "confuse": _cf_off(u)
	var sn: String = DB.D.STATUS[k].n
	L("hl", "%s의 『%s』%s 씻겼다" % [nm(u), sn, "이" if jong(sn) else "가"], {"fx": "cleanse", "f": u.key, "st": k})
	return true


## 지속 피해(화상 · 출혈) 한 틱 —— 병력을 깎고, 실제로 깎인 만큼(남은 병력 한도)을 건 장수의 준 피해(dmg · dot)와 맞은 쪽의 받은 피해(taken)에 적는다
func _dot_hit(u: Unit, s: Dictionary, amt: float) -> void:
	amt *= _len_k * dot_up      # 11/22 판 길이 배율 —— 직접 피해와 같이 (시간축만 늘인다)
	var sh_to: Array = _kiin_share(u, amt)      # 11/10 단복 서서 —— 지속 피해도 일부를 가까운 아군이 나눠 받는다
	if not sh_to.is_empty():
		amt -= float(sh_to[0].amt) * sh_to.size()
	var real := maxf(0.0, minf(amt, u.troops))
	u.troops -= amt
	u.taken += real
	var by := str(s.get("by", ""))
	if by == "" or real <= 0.0:
		return
	for g in units:
		if g.key == by:
			g.dmg += real
			g.dot += real
			return


func tick_status(frac := 1.0, final := true) -> void:
	var spreads := []
	var passes := []
	for u: Unit in _tick_units():
		if not u.alive or u.st.is_empty(): continue
		for s in u.st:
			match s.k:
				"burn":
					var bv: float = s.val * frac
					if scheme_enabled and has_st(u, "confuse") and _side_max(_foe(u.camp), "confuse_burn") > 0:
						_dot_hit(u, s, bv)          # 팔진화계 —— 혼란된 적의 화상이 두 배로 탄다
						stats.burn += bv
					_dot_hit(u, s, bv)
					stats.burn += bv
					var tr := _side_max(_foe(u.camp), "terror")
					if tr > 0:
						stats.terror += morale_loss(u, tr * pace * frac, null)
					if s.get("sp", 0.0) > 0 and rng.randf() < 1.0 - pow(1.0 - float(s.sp), frac):
						spreads.append([u, s])
					if final:
						L("st", "%s 불길에 휩싸인다 — 병력 %s 손실" % [ga(nm(u)), num(s.val * _len_k * dot_up)], {"fx": "tick", "f": u.key, "st": "burn", "n": s.val * _len_k * dot_up})      # 11/27 실제로 깎이는 몫(_dot_hit 의 _len_k)과 같게 —— 화면 숫자가 병력 손실보다 2배 넘게 컸다
				"flood":
					pass       # 둔화 —— 피해 없이 느려지기만 한다 (eff 의 _flood_slow)
				"bleed":
					_dot_hit(u, s, s.val * frac)
					if final:
						L("st", "%s의 상처가 벌어진다 — 병력 %s 손실" % [nm(u), num(s.val * _len_k * dot_up)], {"fx": "tick", "f": u.key, "st": "bleed", "n": s.val * _len_k * dot_up})
				"plague":
					morale_loss(u, s.val * frac, null)      # (등급 저항은 걸 때 inflict 가 이미 입혔다)
					if final:
						L("st", "%s의 군세에 역병이 돈다 — 사기 %d 감소" % [nm(u), roundi(s.val)], {"fx": "tick", "f": u.key, "st": "plague", "m": s.val})
		if not final:
			continue
		for s in u.st:
			if not s.has("end"): s.dur -= 1      # 초로 끝나는 혼란(실시간 · cf_guard)은 _cf_tick 이 푼다
		for s in u.st:
			if s.k == "confuse" and s.dur <= 0:
				_cf_off(u)
				if not s.get("passed", false) and scheme_enabled and _side_max(_foe(u.camp), "confuse_pass") > 0:
					passes.append(u)
		u.st = u.st.filter(func(s): return s.dur > 0)
	for sp in spreads:
		_spread_burn(sp[0], sp[1])
	if not final:
		return
	_shred_tick()      # 11/8 갑옷 · 결계 깎기
	for u in passes:      # 반간 —— 풀린 혼란이 같은 열 이웃에게 옮겨 간다 (한 번만)
		_cf_pass(u)
	_drown()
	for cp in ["A", "B"]:
		var side := units.filter(func(u): return u.alive and u.camp == cp)
		if side.is_empty() or not side[0].caps.has("유생"): continue
		for u in side:
			if not u.st.is_empty():
				cleanse(u)
				break


# ───────── 화공 (솔국지 확장) ─────────

## 불타는 적을 칠 때 피해 배율 —— 공격자의 fire_amp, 대상의 fire_res 가 깎는다
func _fire_mul(a: Unit, d: Unit) -> float:
	if a == null or not fire_enabled:
		return 1.0
	var res := 1.0 - minf(1.0, mv(d, "fire_res"))
	var m := 1.0 + mv(a, "fire_hit") * res          # 화염일격 —— 즉발 (고급·희귀)
	if has_st(d, "burn"):
		m *= 1.0 + mv(a, "fire_amp") * res
	return m


## 화상 세기 배율 —— 건 쪽 burn_amp, 받는 쪽 fire_weak 는 올리고 fire_res 는 내린다
func _burn_mul(a: Unit, d: Unit) -> float:
	var m := (1.0 + (mv(a, "burn_amp") if a else 0.0)) * (1.0 + mv(d, "fire_weak"))
	return m * (1.0 - minf(0.9, mv(d, "fire_res")))


## 점화로 거는 화상 세기 —— 거는 카드 등급별 (data/passives.json fire.burn.val)
func _fire_burn(a: Unit) -> float:
	return float(DB.PSV.fire.burn.val[str(clampi(a.c.tier, 3, 8))])


## 점화 —— 맞힐 때마다 ignite 확률로 화상
func _ignite(a: Unit, d: Unit) -> void:
	var p := mv(a, "ignite")
	if mv(a, "night") > 0 and not a.night_used:
		a.night_used = true
		p = 1.0
	if p <= 0 or d.troops <= 0 or not d.alive:
		return
	if p >= 1.0 or rng.randf() < p:
		stats.ignites += 1
		stats["u%s:ignite" % a.key] = int(stats.get("u%s:ignite" % a.key, 0)) + 1      # 1.2 장수별 점화 횟수 (점검용)
		_chain(a.camp, "점화", a.key)
		inflict(a, d, "burn", _fire_burn(a), int(DB.PSV.fire.burn.dur))


## 번짐 —— 같은 열의 이웃(없으면 아무 아군)에게 화상이 옮겨 붙는다. 세기는 spread_val 배, 번진 불은 반만 다시 번진다
func _spread_burn(u: Unit, s: Dictionary) -> void:
	var cand := units.filter(func(o): return o.alive and o != u and o.camp == u.camp and not has_st(o, s.k))
	if cand.is_empty():
		return
	var same := cand.filter(func(o): return _same_line(o, u))
	_spread_burn_to(u, s, pick(same if not same.is_empty() else cand))


func _spread_burn_to(u: Unit, s: Dictionary, t: Unit, triggered_by := "") -> void:
	var water: bool = s.k == "flood"
	var res := mv(t, "flood_res") if water else mv(t, "fire_res")
	var weak := 0.0 if water else mv(t, "fire_weak")
	var v := maxf(1, roundf(s.val / u.max * t.max * float(DB.PSV.water.flow_val if water else DB.PSV.fire.spread_val) * (1.0 + weak) * (1.0 - minf(0.9, res))))
	if t.st.size() >= _st_cap(t):
		var w = t.st[0]
		for x in t.st:
			if x.dur <= w.dur: w = x
		t.st.erase(w)
	var spread_by := str(s.get("spread_by", s.get("by", "")))
	var contributor := str(s.get("by", "")) if water else spread_by
	if triggered_by != "":
		contributor = triggered_by
	t.st.append({"k": s.k, "val": v, "dur": maxi(1, s.dur), "sp": s.sp * 0.5, "by": s.get("by", ""), "spread_by": spread_by})
	if water:
		stats.flows += 1
		_chain(_foe(t.camp), "물길")
		L("st", "물길이 %s의 진영으로 흘러들었다" % nm(t), {"fx": "status", "f": t.key, "st": "flood", "from": u.key, "contributor": contributor, "spread": true})
	else:
		stats.spreads += 1
		_chain(_foe(t.camp), "불길 번짐")
		L("st", "불길이 %s에게 번졌다" % nm(t), {"fx": "status", "f": t.key, "st": "burn", "from": u.key, "contributor": contributor, "spread": true})


## 진영에서 가장 센 수정치 (살아 있는 부대 중)
func _side_max(cp: String, k: String) -> float:
	var v := 0.0
	for o in units:
		if o.alive and o.camp == cp:
			v = maxf(v, mv(o, k))
	return v


## 화선돌격·박망파 —— 전투 시작에 적 선봉 전체에 화상 (가진 장수마다)
func _kindle() -> void:
	for u in units:
		if mv(u, "kindle") <= 0:
			continue
		var foes := units.filter(func(o): return o.camp != u.camp)
		var front := resolve_targets("allyFront", [], u, foes)
		L("sk", "%s의 불길이 적 선봉을 덮친다" % nm(u), {"fx": "skill", "a": u.key, "name": "화공", "kind": "int"})
		for t in front:
			inflict(u, t, "burn", _fire_burn(u), int(DB.PSV.fire.burn.dur))


## 칠백리 —— 불타던 부대가 무너지면 그 불이 같은 열 전체로
func _blaze(u: Unit) -> void:
	var s = null
	for x in u.st:
		if x.k == "burn": s = x
	if s == null:
		return
	var contributor := ""
	var strongest := 0.0
	for candidate in units:
		if candidate.alive and candidate.camp != u.camp:
			var strength := mv(candidate, "blaze")
			if strength > strongest:
				strongest = strength
				contributor = candidate.key
	for t in units:
		if t.alive and t != u and t.camp == u.camp and _same_line(t, u) and not has_st(t, "burn"):
			_spread_burn_to(u, s, t, contributor)
			stats.blazes += 1
			_chain(_foe(u.camp), "연소")


## 오소 —— 불타는 부대는 (적에게 오소가 있으면) 병력을 회복하지 못한다
func _scorched(d: Unit) -> bool:
	if not fire_enabled or not has_st(d, "burn") or _side_max(_foe(d.camp), "scorch") <= 0:
		return false
	stats.scorched += 1
	return true


# ───────── 수공 (솔국지 확장) ─────────

## 수몰된 부대의 속도 배율 (이감) —— 기본 water.slow + 적 진영의 격류, 제방이 깎는다
func _flood_slow(u: Unit) -> float:
	if not water_enabled or not has_st(u, "flood"):
		return 1.0
	var sl := minf(float(DB.PSV.water.get("slow_cap", 0.7)), float(DB.PSV.water.slow) + _side_max(_foe(u.camp), "flood_slow"))
	return 1.0 - sl * (1.0 - minf(1.0, mv(u, "flood_res")))


## 침수로 거는 수몰 세기 —— 거는 카드 등급별
func _water_flood(a: Unit) -> float:
	return float(DB.PSV.water.flood.val[str(clampi(a.c.tier, 3, 8))])


## 침수 —— 맞힐 때마다 soak 확률로 수몰
func _soak(a: Unit, d: Unit) -> void:
	var p := mv(a, "soak")
	if p <= 0 or d.troops <= 0 or not d.alive:
		return
	if rng.randf() < p:
		stats.soaks += 1
		_chain(a.camp, "침수", a.key)
		inflict(a, d, "flood", _water_flood(a), int(DB.PSV.water.flood.dur))


## 백의도강 —— 전투 시작에 적 후군 전체에 수몰 (가진 장수마다)
func _tide() -> void:
	for u in units:
		if mv(u, "tide") <= 0:
			continue
		var live := units.filter(func(o): return o.camp != u.camp and o.alive)
		if live.is_empty():
			continue
		L("sk", "%s의 군사가 강을 건너 적 후군을 덮친다" % nm(u), {"fx": "skill", "a": u.key, "name": "수공", "kind": "int"})
		for t in _back_of(live):
			stats.tides += 1
			_chain(u.camp, "백의도강", u.key)
			inflict(u, t, "flood", _water_flood(u), int(DB.PSV.water.flood.dur))


## 수엄칠군 —— 적에게 수엄칠군이 있으면, 잠긴 채 병력이 drown_at 아래로 떨어진 부대는 휩쓸려 무너진다
func _drown() -> void:
	if not water_enabled:
		return
	for u in units:
		if not u.alive or not has_st(u, "flood") or u.troops / u.max >= float(DB.PSV.water.drown_at):
			continue
		if _side_max(_foe(u.camp), "drown") > 0:
			stats.drowned += 1
			_chain(_foe(u.camp), "수엄칠군")
			rout(u, "물에 휩쓸려 무너졌다")


# ───────── 수치 깎기 · 물리 · 책략 (솔국지 확장, 2026-10-30) ─────────

func _st_of(u: Unit, k: String):
	for x in u.st:
		if x.k == k:
			return x
	return null


const CUT_NAME := {"atk": "공격", "int": "책략", "def": "방어"}
const CUT_ST := {"atk": "cut_atk", "int": "cut_int", "def": "cut_def"}   # 화면 상태 이름 (위축 · 산란 · 파갑 —— 현혹(책략방어)은 11/7 파갑으로 합쳤다)


## 수치로 깎는다 (위축 · 산란 · 파갑) —— 전투 끝까지 쌓이고 0 까지. 명경(stres)이 막을 수 있다
func _cut(a: Unit, d: Unit, stat: String, amt: float, why: String) -> void:
	stat = S(stat)      # 11/6 #15
	if not cut_enabled or not d.alive or amt <= 0:
		return
	if mv(d, "stres") > 0 and rng.randf() < mv(d, "stres"):
		return
	var room := eff(d, stat) - 1.0
	var v := minf(amt, maxf(0, room))
	if v <= 0:
		return
	d.cut[stat] += v
	stats.cuts += v
	stats.cut_n += 1
	L("st", "『%s』 %s의 %s −%d" % [why, nm(d), CUT_NAME[stat], roundi(v)], {"fx": "debuff", "f": d.key, "st": CUT_ST[stat], "n": v, "from": a.key if a else ""})


## 맞힐 때마다 깎는 양 —— 특기 값 × 자기 능력치(물리는 공격, 책략은 책략). 10/30 턴 배율로 나누던 것을 뺐다 (높은 등급에서 거의 0 이 됐다)
func _cut_amt(a: Unit, key: String, phys: bool) -> float:
	return mv(a, key) * (a.c.atk if phys else a.c["int"])


## 디버프에 걸린 적인가 (약점) —— 화상 · 둔화 · 혼란 · 봉인 · 역병, 또는 깎인 수치
func _debuffed(d: Unit) -> bool:
	if d.st.any(func(x): return x.k in ["burn", "bleed", "flood", "confuse", "seal", "plague"]):
		return true
	for k in d.cut:
		if d.cut[k] > 0:
			return true
	if shield_enabled and (int(d.shred.phys.t) > 0 or int(d.shred["int"].t) > 0):      # 11/8 갑옷 · 결계 깎기
		return true
	return false


## 피해 배율 —— 약점(디버프 걸린 적에게)
func _tac_mul(a: Unit, d: Unit) -> float:
	if a == null:
		return 1.0
	var m := 1.0 + (mv(a, "weak_amp") if _debuffed(d) else 0.0)
	if water_enabled and has_st(d, "flood"):
		m *= 1.0 + float(DB.PSV.water.get("weak", 0.0))      # 둔화 —— 발이 묶인 적은 더 아프게 맞는다
	return m


## 한 번 쓰고 사라지는 피해 배율 —— 기세(적을 무너뜨린 뒤 다음 공격)
func _amp_once(a: Unit) -> float:
	if a == null or a.kill_amp <= 0 or a.cleaving:
		return 1.0
	var m := 1.0 + a.kill_amp
	a.kill_amp = 0.0
	stats.kills_amp += 1
	_chain(a.camp, "기세", a.key)
	return m


## 맞힌 뒤 —— 위축 · 산란 · 파갑(현혹 포함) · 쇄갑 · 위압(사기 낮은 적 혼란) · 일기당천(깎인 적 처형)
func _tac_hit(a: Unit, d: Unit, phys: bool) -> void:
	if d.troops <= 0 or not d.alive or a.cleaving:
		return
	if mv(a, "cut_atk") > 0:
		_cut(a, d, "atk", _cut_amt(a, "cut_atk", not is_caster(a.c)), "위축")
	if phys and shield_enabled:      # 11/8 갑옷 · 결계 깎기 —— 수치는 등급표, 특기 키는 켬/끔만 (깎기 특기를 둘 가진 장수도 한 번)
		if mv(a, "shred") > 0:
			_shred(a, d, "phys", _shred_v(a), int(_gv("shred_dur", 3)), "파갑")
		if mv(a, "first_shred") > 0 and not a.cut_used:
			a.cut_used = true
			_shred(a, d, "phys", _shred_v(a) * _gv("shred_big", 1.5), int(_gv("shred_big_dur", 6)), "쇄갑")
		if mv(a, "wshred") > 0:
			_shred(a, d, "int", _shred_v(a), int(_gv("shred_dur", 3)), "현혹")
	elif phys:
		if mv(a, "cut_def") > 0:
			_cut(a, d, "def", _cut_amt(a, "cut_def", true), "파갑")
		if mv(a, "first_cut") > 0 and not a.cut_used:
			a.cut_used = true
			_cut(a, d, "def", mv(a, "first_cut") * a.c.atk, "쇄갑")
	else:
		if mv(a, "cut_int") > 0:
			_cut(a, d, "int", _cut_amt(a, "cut_int", false), "산란")
	if scheme_enabled and has_st(d, "confuse") and mv(a, "confuse_break") > 0:      # 경국(초선) —— 혼란된 적의 방어가 무너진다
		_cut(a, d, "def", 0.06 * maxf(a.c.atk, a.c["int"]) / turn_mul, "경국")
		stats["sig_confuse_break"] = int(stats.get("sig_confuse_break", 0)) + 1
	if mv(a, "awe") > 0 and d.morale <= 60 and rng.randf() < mv(a, "awe"):      # 위압 —— 꺾인 적은 겁에 질려 차례를 날린다
		stats.awes += 1
		_chain(a.camp, "위압", a.key)
		inflict(a, d, "confuse", 1, int(DB.PSV.scheme.dur))
	var ex := mv(a, "exec_break")
	if ex > 0 and (int(d.shred.phys.t) > 0 if shield_enabled else d.cut.def > 0) and d.troops / d.max <= ex:      # 비장(여포) —— 방어(11/8 갑옷)가 깎인 적을 베어 넘긴다
		stats.execs += 1
		_chain(a.camp, "비장", a.key)
		rout(d, "한 칼에 베였다")


## 휩쓸기(물리) · 파상(책략) —— 맞힌 적의 같은 열 이웃에게 피해 일부
func _cleave(a: Unit, d: Unit, mult: float, phys: bool) -> void:
	var r := mv(a, "cleave" if phys else "icleave")
	if r <= 0 or a.cleaving or a.countering:
		return
	var near := units.filter(func(o): return o.alive and o != d and o.camp == d.camp and _same_line(o, d))
	if near.is_empty():
		return
	stats["u%s:cleave" % a.key] = int(stats.get("u%s:cleave" % a.key, 0)) + 1      # 1.2 장수별 휩쓸기 횟수 (점검용)
	a.cleaving = true
	for t in near:
		var b: float = t.troops
		if phys: phys_hit(a, t, mult * r, true)
		else: int_hit(a, t, mult * r, 1)
		stats.cleaves += b - t.troops
	a.cleaving = false


## 전투 시작 —— 위진(장료, 적 선봉 방어) · 기선(적 선봉 공격) · 이간(적 후군 책략) · 요언(적 전원 방어) · 수계(적 전원 둔화)
func _tac_open() -> void:
	for u in units:
		var live := units.filter(func(o): return o.camp != u.camp and o.alive)
		if live.is_empty():
			continue
		var front := _front_of(live)
		var back := _back_of(live)
		if mv(u, "rush") > 0:
			L("sk", "%s의 기병이 적 선봉을 들이친다" % nm(u), {"fx": "skill", "a": u.key, "name": "위진", "kind": "phys"})
			for t in front:
				if shield_enabled: _shred(u, t, "phys", _shred_v(u) * _gv("shred_big", 1.5), roundi(_gv("shred_big_dur", 6) * _long), "위진")      # 11/8 적 선봉 갑옷을 크게 —— 지속은 다른 시작 효과처럼 턴 배율만큼 (6턴 × turn_mul)
				else: _cut(u, t, "def", 0.2 * u.c.atk, "위진")
		if mv(u, "open_cut_atk") > 0:
			for t in front: _cut(u, t, "atk", mv(u, "open_cut_atk") * maxf(u.c.atk, u.c["int"]), "기선")
		if mv(u, "open_cut_int") > 0:
			for t in back: _cut(u, t, "int", mv(u, "open_cut_int") * u.c["int"], "이간")
		if mv(u, "open_cut_def") > 0:
			for t in live: _cut(u, t, "def", mv(u, "open_cut_def") * u.c["int"], "요언")
		if mv(u, "open_wshred") > 0:      # 11/8 요언 —— 적 전원 결계를 크게 (shield_enabled 면 open_cut_def 가 이 키로 바뀐다)
			for t in live: _shred(u, t, "int", _shred_v(u) * _gv("shred_big", 1.5), roundi(_gv("shred_big_dur", 6) * _long), "요언")      # 지속은 턴 배율만큼 (위진과 같게)
		if water_enabled and mv(u, "open_slow") > 0:
			L("sk", "%s 둑을 터뜨려 적진을 늦춘다" % ga(nm(u)), {"fx": "skill", "a": u.key, "name": "수계", "kind": "int"})
			for t in live: inflict(u, t, "flood", 1, 1)


## 무너질 때 —— 기세(무너뜨린 쪽 다음 공격 +) · 추격(한 번 더 칠 차례를 줄 세운다)
var _chase_q: Array = []

func _tac_rout(u: Unit) -> void:
	var k = u.last_hit
	if k == null or k.camp == u.camp or not k.alive:
		return
	if mv(k, "kill_amp") > 0:
		k.kill_amp = mv(k, "kill_amp")
	if mv(k, "chase") > 0 and k.chase_turn != _turn:
		k.chase_turn = _turn
		_chase_q.append(k)


## 추격 —— 줄 선 장수가 곧바로 기본 공격 한 번
func _do_chase() -> void:
	while not _chase_q.is_empty():
		var k: Unit = _chase_q.pop_front()
		if not k.alive:
			continue
		var foes := units.filter(func(o): return o.camp != k.camp)
		var tt := basic_target(k, foes)
		if tt.is_empty() or not tt[0].alive:
			continue
		stats.chases += 1
		_chain(k.camp, "추격", k.key)
		L("sk", "%s 달아나는 적을 몰아친다" % ga(nm(k)), {"fx": "skill", "a": k.key, "name": "추격", "kind": "phys"})
		if is_caster(k.c): int_hit(k, tt[0], 1, 1)
		else: phys_hit(k, tt[0], 1, true)


# ───────── 철벽 · 계략 · 인덕 (솔국지 확장) ─────────

## 머리표에 보일 상태 —— 상태이상에 방진 · 분발 버프를 더한다 (표시용, 판정에 쓰지 않는다)
func _shown_st(u: Unit) -> Array:
	var out: Array = []      # 11/15 성능: 사건마다 부대 수만큼 불린다 —— map · any(람다) 대신 그냥 훑기 (같은 값)
	for x in u.st:
		out.append(x.k)
	if u.cf_t0 < 0.0 and u.cf_imm > -1.0 and _cf_now() < u.cf_imm:
		out.append("cf_guard")      # 11/25 혼란 내성 딱지
	var bf: Array = u.buffs
	if not bf.is_empty():
		if _phalanx(u):
			out.append("phalanx")
		for b in bf:
			if b.get("moved", false):
				out.append("moved")
				break
	var cut: Dictionary = u.cut
	for k in cut:
		if cut[k] > 0:
			out.append(CUT_ST[k])
	if shield_enabled:
		if int(u.shred.phys.t) > 0 and float(u.shield.phys) > 0.0 and not out.has("cut_def"):
			out.append("cut_def")      # 11/8 갑옷 깨짐 —— 제 아이콘은 3단계, 지금은 파갑 표지를 같이 쓴다
		if int(u.shred["int"].t) > 0 and float(u.shield["int"]) > 0.0:
			out.append("cut_res")      # 11/9 결계 깨짐 —— 화면 표지 (기록만)
	if _sg != null and not u.sg.is_empty():
		_sg.shown(u, out)      # 11/21 도발에 걸림(taunted) · 불사 버팀(undying) 딱지
	elif _kt != null and u.sg.has("tnt") and _kt.taunt_of(u) != null:
		out.append("taunted")      # 11/27 키트 도발(주유 고육계) —— 개성 장수가 없는 판에서도 같은 딱지
	if (u.sg.has("hide") or (_tm < 8.0 and not _paeup.is_empty())) and _hidden(u):
		out.append("stealth")      # 11/27 숨어 있는 동안 (위장 · 거짓 항복 · 백기야습 · 키트 은신) —— 화면이 숨은 부대를 알아보게 (표시용, 판정은 _hidden)
	return out


## 방진 중인가 (철벽)
func _phalanx(u: Unit) -> bool:
	return guard_enabled and _buff_sum(u, "phalanx") > 0


## 방진을 친다 —— 버프 stat "phalanx" (eff() 가 읽지 않는 표시용), 이미 있으면 남은 턴만 늘린다
func _give_phalanx(u: Unit, dur: int, why: String) -> void:
	if not guard_enabled or not u.alive:
		return
	for b in u.buffs:
		if b.stat == "phalanx":
			b.dur = maxi(b.dur, roundi(dur * _long))
			return
	u.buffs.append({"stat": "phalanx", "amt": 1.0, "dur": roundi(dur * _long)})
	stats.phalanx += 1
	L("sk", "%s 방진을 친다 (%s)" % [ga(nm(u)), why], {"fx": "buff", "f": u.key, "up": true})


## 사수 —— 방진 중 이 피해로 무너질 참이면 한 번, 병력 1을 남긴다
func _stand(d: Unit, loss: float) -> float:
	if d.troops - loss <= 0 and not d.stand_used and mv(d, "last_stand") > 0 and _phalanx(d):
		d.stand_used = true
		stats.stands += 1
		L("sk", "%s 방진을 지키며 끝내 버틴다" % ga(nm(d)), {"fx": "buff", "f": d.key, "up": true})
		return maxf(0, d.troops - 1)
	return loss


## 철옹성 —— 전투 시작에 아군 전열(가장 앞 열) 전원 방진 1턴 (턴 시작에 1 줄어 2로 준다)
func _guard_open() -> void:
	if not guard_enabled:
		return
	for u in units:
		if mv(u, "wall") <= 0 or not u.alive:
			continue
		var mine := units.filter(func(o): return o.camp == u.camp and o.alive)
		L("sk", "%s의 명으로 전열이 성벽처럼 늘어선다" % nm(u), {"fx": "skill", "a": u.key, "name": "철옹성", "kind": "phys"})
		for t in _front_of(mine):
			_give_phalanx(t, 2, "철옹성")


## 혼란 · 봉인된 적을 칠 때 (허실) · 초선 폐월(혼란된 적은 와해된 것으로)
func _scheme_mul(a: Unit, d: Unit) -> float:
	if a == null or not scheme_enabled:
		return 1.0
	var m := 1.0
	var dazed := has_st(d, "confuse") or has_st(d, "seal")
	if dazed:
		m *= 1.0 + mv(a, "confuse_amp")
	return m


## 사기를 채운다 (사기 축 —— 함성 · 독전 · 결사 · 진정 · 고무). log=false 면 기록 없이 (차례마다 조금씩 차는 것)
func _rally(u: Unit, amt: float, why: String, log := true) -> void:
	if not u.alive or amt <= 0:
		return
	if _kt != null and not u.kt.is_empty() and _kt.no_morale(u):      # 11/27 키트 —— 사기가 회복되지 않는 동안 (오소기습)
		return
	var b := u.morale
	u.morale = minf(MORALE_MAX, u.morale + amt)
	stats.rallied += u.morale - b
	if log and u.morale - b >= 1:
		L("hl", "『%s』 %s의 사기 +%d" % [why, nm(u), roundi(u.morale - b)], {"fx": "heal", "f": u.key, "m": u.morale - b})


## 자기 차례 시작 —— 방진(철벽) · 인술(가장 지친 아군 치료) · 독전 · 진정
func _turn_start(u: Unit) -> void:
	if mv(u, "cheer_turn") > 0:      # 독전 —— 차례마다 같은 열 아군 사기 + (턴 배율만큼 나눠 전투 전체로는 같게)
		for o in units:
			if o.alive and o.camp == u.camp and _same_line(o, u):
				_rally(o, mv(u, "cheer_turn") / turn_mul, "", false)
	if mv(u, "steady") > 0 and not u.steady_used and u.morale < 60:      # 진정 —— 사기가 60 아래로 떨어지면 한 번 추스른다
		u.steady_used = true
		_rally(u, mv(u, "steady"), "진정")
	if guard_enabled and mv(u, "phalanx") > 0 and rng.randf() < mv(u, "phalanx"):
		_give_phalanx(u, int(DB.PSV.guard.dur), "방진")
	if virtue_enabled and mv(u, "mend") > 0:
		var t = _most_hurt(u.camp)
		if t:
			var b: float = t.troops
			heal_troop(t, mv(u, "mend"), "인술", u)
			stats.mends += t.troops - b


func _most_hurt(cp: String):
	var al := units.filter(func(o): return o.alive and o.camp == cp and o.troops < o.max and not _scorched(o))
	if al.is_empty():
		return null
	al.sort_custom(func(x, y): return x.troops / x.max < y.troops / y.max)
	return al[0]


## 맞힌 뒤 (물리 · 책략 공통) —— 교란(즉발 사기 -) · 위무(즉발 아군 치료)
func _after_hit(a: Unit, d: Unit, loss: float) -> void:
	if scheme_enabled and d.alive and mv(a, "jolt") > 0:
		var jolt := minf(mv(a, "jolt") * pace, maxf(0.0, loss) / maxf(1.0, d.max) * 100.0 * JOLT_PER_HP_PERCENT)
		if morale_one:
			jolt = morale_cap(d, jolt * morale_guard(a, d) * (1.0 - mshield_of(d)))
		else:
			jolt *= morale_guard(a, d) * clampf(1.0 - mv(d, "mshield"), 0.0, 1.0)
		d.morale -= jolt
		a.mdmg += jolt
		stats.jolts += jolt
		if jolt >= 0.5:
			L("mo", "교란 — %s 사기 %.1f 감소" % [nm(d), jolt], {"fx": "morale", "a": a.key, "f": d.key, "m": jolt, "cause": "jolt"})
	if virtue_enabled and mv(a, "cheer_hit") > 0:
		var t = _most_hurt(a.camp)
		if t:
			var b: float = t.troops
			heal_troop(t, mv(a, "cheer_hit"), "위무", a)
			stats.mends += t.troops - b


## 분발 —— 치료받은 아군이 2턴 동안 공격 · 책략 + (이미 있으면 남은 턴만 늘린다). 유비 「인의」면 방진도 친다
## 11/23 사용자 (유비 강화 B): 유비 「인의」(moved_lord)가 살아 있으면 분발이 길고(moved_dur_lord) 재발동 대기가 없다 —— 치료가 닿을 때마다 남은 턴을 채운다 (방진은 새로 일어날 때만)
func _give_moved(u: Unit) -> void:
	var lord := _side_max(u.camp, "moved_lord") > 0.0
	var dur: int = int(DB.PSV.virtue.get("moved_dur_lord", 8)) if lord else int(DB.PSV.virtue.moved_dur)
	var found := false
	for b in u.buffs:
		if b.get("moved", false):
			if moved_cd <= 0 or lord:
				b.dur = maxi(b.dur, dur)
			found = true
	if lord and found:
		return
	if moved_cd > 0 and not lord and (found or _turn < u.moved_next):
		return          # 11/8 분발 중이거나 끝난 뒤 대기 중 —— 늘리지도 (인의) 방진을 다시 치지도 않는다
	if not found:
		u.moved_next = _turn + dur + moved_cd
		var amt: float = DB.PSV.virtue.moved
		u.buffs.append({"stat": "atk", "amt": amt, "dur": dur, "moved": true})
		u.buffs.append({"stat": "int", "amt": amt, "dur": dur, "moved": true})
		stats.moved += 1
		L("sk", "%s 분발해 힘을 낸다" % ga(nm(u)), {"fx": "buff", "f": u.key, "up": true})
	if _side_max(u.camp, "moved_phalanx") > 0:
		_give_phalanx(u, dur, "인의")


## 증기 —— 주유의 수륙병진: 수몰된 부대의 불길이 더 거세진다 (화공의 맞수가 아니라 짝). 수몰이 불을 끄지는 않는다 (11/8 수공 제어 전담)
func _steam(d: Unit) -> void:
	if fire_enabled and water_enabled and _side_max(_foe(d.camp), "steam") > 0:
		for x in d.st:
			if x.k == "burn":
				x.val = roundf(x.val * 1.3)
				stats.steams += 1
				_chain(_foe(d.camp), "증기")
				L("st", "묶인 %s의 진영에 불길이 더 거세진다" % nm(d), {"fx": "status", "f": d.key, "st": "burn"})


## 수공 장수인가 —— 수몰을 걸거나 · 깔거나 · 막는 특기를 가진 부대
func _is_water(u: Unit) -> bool:
	for k in ["soak", "tide", "drown", "flood_slow", "flood_res", "open_slow"]:
		if u.m.get(k, 0.0) > 0:
			return true
	return false


## 물길 정화 —— 수공 장수가 공격할 때마다 가장 가까운 아군(자신 포함) 한 부대의 화상을 씻는다 (적 화공의 맞수)
func _wash(a: Unit) -> void:
	if not water_enabled or not _is_water(a):
		return
	var best: Unit = null
	var bd := 1e18
	for o in units:
		if o.camp != a.camp or not o.alive or not has_st(o, "burn"):
			continue
		var dd := o.pos.distance_squared_to(a.pos)
		if dd < bd:
			bd = dd
			best = o
	if best == null:
		return
	for x in best.st:
		if x.k == "burn":
			best.st.erase(x)
			break
	stats.doused += 1
	_chain(a.camp, "물길 정화", a.key)
	L("st", "%s의 물길이 %s의 불길을 꺼뜨렸다" % [nm(a), nm(best)], {"fx": "cleanse", "f": best.key, "st": "burn"})


## 11/8 패업(霸業) —— 신화의 덱 조건 (data/myth_aura.json 의 paeup). 전투 전 편성만 보고 정한다 (결정성 · 온라인 재현)
## cond: status = 상태이상(PAEUP_ST)을 거는 장수 · burn = 화상을 거는 장수, 자신 외 need 명 이상
func _paeup_setup() -> void:
	for u in units:
		if not paeup_enabled or not aura_enabled or not DB.AURA.has(u.c.id) or not DB.AURA[u.c.id].has("paeup") or (aura_camp != "" and u.camp != aura_camp) or (paeup_camp != "" and u.camp != paeup_camp):
			continue
		var pa: Dictionary = DB.AURA[u.c.id].paeup
		var cond := str(pa.cond)
		var have := 0
		if cond != "none":
			for o in units:
				if o != u and o.camp == u.camp and paeup_counts(o.c.id, cond):
					have += 1
		var on := have >= int(pa.need)
		var dtxt := str(pa.get("d", ""))
		if on and str(pa.fx) == "steal_aura":      # 협천자 —— 적 위세 하나를 빼앗는다 (없으면 불발)
			var vic = _paeup_steal_pick(u)
			if vic == null:
				on = false
			else:
				_stolen[vic] = u.camp
				dtxt = "적 %s의 위세 『%s』를 빼앗아 아군 편으로 쓴다" % [nm(vic), str(DB.AURA[vic.c.id].n)]
		if on:
			_paeup[str(pa.fx) + ":" + u.camp] = u
		_paeup_log.append({"camp": u.camp, "id": u.c.id, "key": u.key, "who": nm(u), "n": str(pa.n), "d": dtxt, "fx": str(pa.fx),
			"what": str(pa.get("what", "화상" if cond == "burn" else "상태이상")), "on": on, "have": have, "need": int(pa.need)})


## 이 카드가 패업 조건(cond)에 들어가는가
static func paeup_counts(cid: String, cond: String) -> bool:
	if cond.begins_with("fac:"):      # 세력 —— 유비 한실부흥 (촉)
		return str(DB.C[cid].fac) == cond.substr(4)
	if cond.begins_with("tag:"):      # 병종 —— 사마의 후발제인 (창병 · 유생)
		return cond.substr(4).split(",").has(str(DB.C[cid].tag))
	var ks := st_kinds_of(cid)
	if cond == "burn":
		return ks.has("burn")
	return PAEUP_ST.any(func(k): return ks.has(k))


## 카드가 거는 상태이상 종류 (정적) —— 특기 축(도트 → 화상 · 둔화 → 수몰 · 혼란 → 혼란) + 잔기술 · 기술 · 고유기의 status
static var _stk_cache := {}
static func st_kinds_of(cid: String) -> Dictionary:
	if _stk_cache.has(cid):
		return _stk_cache[cid]
	var out := {}
	var ps = DB.passives_of(cid)
	if ps != null:
		for t in ps.traits + ps.groups:
			match str(t.attr):
				"도트": out["burn"] = true
				"둔화": out["flood"] = true
				"혼란": out["confuse"] = true
	var mk := minor_kind(cid)
	if mk != "" and minor_def(mk).has("st"):
		out[str(minor_def(mk).st[0])] = true
	for sk in DB.C[cid].get("sks", []):
		if sk.has("eff") and sk.eff.has("status"):
			out[str(sk.eff.status.k)] = true
	if DB.has_ult(cid):
		var ul = DB.ult_of(cid)
		if ul:
			for comp in ul.eff:
				if comp.has("status"):
					out[str(comp.status.k)] = true
	_stk_cache[cid] = out
	return out


## 한 부대가 동시에 걸리는 상태이상 한도 —— 2 (11/9 장각의 옛 시험판 태평요술(한도 3)은 태평환생(부활)로 바꿨다)
func _st_cap(_d: Unit) -> int:
	return 2


## 11/9 패업 3차 —— 유비 한실부흥 · 사마의 후발제인 · 주유 적벽 불바다 · 장각 태평환생
## 불바다 · 후발제인은 시간이 들어가 실시간 엔진(RtBattle)에서만 움직인다. 난수 없이 시각 · 슬롯으로만 정한다 (결정성)

## 11/9 패업 2차 —— 조조 협천자 · 관우 오관참장 · 제갈량 천문 · 감녕 백기야습 · 장료 위진소요진 · 손권 제왕술 · 여포 무쌍
## 시간 · 거리가 들어가는 것(감녕 · 장료 · 손권 · 천문)은 실시간 엔진(RtBattle)에서만 움직인다. 난수 없이 슬롯 · 시각으로만 고른다 (결정성)

const CROWN_ATK := 0.3      # 손권 제왕술 —— 손권의 공격 배율 (예전 0 = 공격하지 않는다). 11/12 사용자: 신화인데 아예 안 때리는 것은 아쉽다 → 약간만
const CROWN_EVERY := 8.0     # 손권 제왕술 —— 대도독을 세우는 간격(초). 11/10 밸런스: 15 → 8 (측정: 패업을 켠 쪽이 −18%p —— 직접 공격을 안 하는 값을 못 했다)
const LATE_T := 12.0      # 사마의 후발제인 —— 버티는 시간(초)
const LATE_DR := 0.20     # 버티는 동안 아군이 받는 피해 − (11/10 밸런스: 0.25 → 0.20, 패업을 켠 쪽 +24%p 로 너무 셌다)
const LATE_ATK := 0.15    # 버틴 뒤 아군 전원 공격 + (11/10 밸런스: 0.20 → 0.15)
const SEA_T0 := 10.0      # 주유 불바다 —— 깔리는 시각(초)
const SEA_LEN := 15.0     # 불바다가 타는 시간
const SEA_R := 230.0      # 불바다 반지름 (깔릴 때 적 진영 중심)
const SEA_MARGIN := 60.0
const SEA_EVERY := 2.5    # 불바다가 적에게 화상을 거는 간격
const SEA_SLOW := 0.7     # 불바다 안 적의 이동 배율
var _fire_sea := {}       # 진영 -> {x, y, t1, next} (그 진영 주유가 깐 불바다)

## 패업 효과가 켜져 있는가 (이 진영의 신화가 살아 있어야 한다) —— 켜졌으면 그 신화
func _pa(fx: String, cp: String):
	var z = _paeup.get(fx + ":" + cp)
	return z if z != null and z.alive else null


func _pa_use(fx: String, cp: String, cap: int) -> bool:
	var k := fx + ":" + cp
	if int(_paeup_used.get(k, 0)) >= cap:
		return false
	_paeup_used[k] = int(_paeup_used.get(k, 0)) + 1
	return true


## 위세를 빼앗은 쪽으로 본 이 위세 장수의 진영 (협천자)
func _acamp(mu: Unit) -> String:
	return str(_stolen.get(mu, mu.camp))


## 협천자 —— 훔칠 적 위세 장수 (신화 · 초월 먼저, 등급 높은 순 · 칸 번호 순). 없으면 null
func _paeup_steal_pick(u: Unit):
	var best = null
	for v in _myths:
		if v.camp == u.camp or _stolen.has(v):
			continue
		if best == null or v.c.tier > best.c.tier or (v.c.tier == best.c.tier and v.slot < best.slot):
			best = v
	return best


## 여포 무쌍 —— 아군의 치료 · 버프 · 위세를 받지 않는 여포인가
func _no_ally(u: Unit) -> bool:
	return not _paeup.is_empty() and _paeup.get("peerless:" + u.camp) == u


## 공격 배율 —— 손권 제왕술(공격 배율 CROWN_ATK = 0.3) · 여포 무쌍(쓰러진 아군마다 +12%, 최대 +60%)
func _paeup_atk(u: Unit) -> float:
	if _paeup.get("crown:" + u.camp) == u:
		return CROWN_ATK      # 11/12 사용자: 0 이 아니라 약간의 공격력 —— 신화다
	if _paeup.get("peerless:" + u.camp) == u:
		return 1.0 + minf(0.6, 0.12 * float(_paeup_used.get("peerless_n:" + u.camp, 0)))
	return 1.0


## 감녕 백기야습 —— 개전 8초 동안 숨는다 (적의 목표가 되지 않는다)
func _hidden(u: Unit) -> bool:
	if u.alive and u.sg.has("hide") and _tm < float(u.sg.hide):      # 11/19 여몽 위장 —— 처음 몇 초 표적이 안 된다
		return true
	return u.alive and not _paeup.is_empty() and _by_distance() and _tm < 8.0 and _paeup.get("hide:" + u.camp) == u and not u.sg.has("unhid")


## 11/29 은신 뒤 첫 공격 (윈드워크) —— 사용자 "은신하고 계속 평타를 몇 번이나 때리는데 대처가 안 된다".
## 숨은 부대가 적을 치면 그 한 번은 피해 +AMBUSH_X, 그리고 바로 드러난다 (반격은 공격이 아니다)
const AMBUSH_X := 0.5


func _ambush(a: Unit, d: Unit) -> bool:
	return not a.countering and a.camp != d.camp and _hidden(a)


## 은신을 지금 끝낸다 —— 타이머 은신(sg.hide)은 지금 시각으로, 패업 개전 은신(감녕 백기야습)은 꺼짐 표시로
func _unhide(u: Unit) -> void:
	if u.sg.has("hide"):
		u.sg["hide"] = minf(float(u.sg.hide), _tm)
	u.sg["unhid"] = true


## 장료 위진소요진 —— 적이 거리를 두 배로 치는 장료인가
func _pa_wei(o: Unit) -> bool:
	return not _paeup.is_empty() and o.alive and _paeup.get("wei_aura:" + o.camp) == o


## 실시간 틱 —— 장료 위진소요진(둘레 250 안 적 사기 초당 −1) · 손권 제왕술(15초마다 고유기 장수 하나의 기를 가득)
func _paeup_tick(dt: float) -> void:
	if _paeup.is_empty():
		return
	for cp in _tick_camps():
		var z = _pa("wei_aura", cp)
		if z != null:
			var hit := false
			for o in units:
				if o.alive and o.camp != cp and o.pos.distance_to(z.pos) <= 250.0:
					morale_loss(o, 1.0 * dt, z)      # 11/28 −2 → −1 (장료 1 대 초월 · 불멸 3 에서 적이 병력을 남긴 채 사기로만 무너지던 것)
					hit = true
			if hit and _pa_use("wei_aura_log", cp, 1):
				L("sk", "%s의 위진소요진 —— 둘레의 적이 기세에 눌린다" % nm(z), {"fx": "skill", "a": z.key, "name": "위진소요진", "kind": "phys"})
		_paeup_late_tick(cp)
		_paeup_sea_tick(cp)
		var sq = _pa("crown", cp)
		if sq != null:
			var n := int(_paeup_used.get("crown_n:" + cp, 0))
			if _tm >= CROWN_EVERY * float(n + 1):
				_paeup_used["crown_n:" + cp] = n + 1
				var last := str(_paeup_used.get("crown_last:" + cp, ""))
				var best: Unit = null
				for o in units:
					if o.alive and o.camp == cp and o != sq and o.ult != null and o.charges > 0 and o.key != last and (best == null or o.gauge < best.gauge):
						best = o
				if best != null:
					best.gauge = 100.0
					_paeup_used["crown_last:" + cp] = best.key
					L("sk", "%s의 제왕술 —— %s 대도독으로 세워 기를 가득 채운다" % [nm(sq), nm(best)], {"fx": "skill", "a": sq.key, "name": "제왕술", "kind": "int"})


## 감녕 백기야습 —— 숨은 동안 처음 닿은 고유기 장수의 기를 0 으로 (기 모으는 중이면 취소)
func _paeup_snipe(a: Unit, d: Unit) -> void:
	if _paeup.is_empty() or a.countering or a.camp == d.camp or not _hidden(a) or d.ult == null:
		return
	if not _pa_use("hide_hit", a.camp, 1):
		return
	d.gauge = 0.0
	_paeup_unwind(d)
	L("sk", "%s의 백기야습 —— %s의 기가 흩어진다" % [nm(a), nm(d)], {"fx": "skill", "a": a.key, "name": "백기야습", "kind": "phys"})


## 기 모으기 취소 (실시간 엔진이 덮어쓴다)
func _paeup_unwind(_d: Unit) -> void:
	pass


## 제갈량 천문 —— 적이 기를 모으기 시작하면 그 고유기가 칠 아군(keys)이 받는 피해를 절반으로 (전투당 처음 세 번)
func _paeup_omen(caster: Unit, keys: Array) -> void:
	var cp := _foe(caster.camp)
	var z = _pa("omen", cp)
	if z == null or not _pa_use("omen", cp, 3):
		return
	_omen[caster] = keys
	L("sk", "%s의 천문 —— %s의 기운을 읽어 아군이 받을 피해를 줄인다" % [nm(z), nm(caster)], {"fx": "skill", "a": z.key, "name": "천문", "kind": "int"})


func _omen_mul(a: Unit, d: Unit) -> float:
	if not _omen.is_empty() and _in_ult and _omen.has(a) and _omen[a].has(d.key):
		return 0.5
	return 1.0


## 쓰러짐에 반응하는 패업 —— 여포 무쌍(아군이 쓰러질 때마다 공격 +) · 관우 오관참장(무너뜨린 뒤 가장 가까운 적으로 돌진)
func _paeup_fall(u: Unit) -> void:
	if _paeup.is_empty():
		return
	var lb = _pa("peerless", u.camp)
	if lb != null and lb != u:
		_paeup_used["peerless_n:" + u.camp] = int(_paeup_used.get("peerless_n:" + u.camp, 0)) + 1
		if int(_paeup_used["peerless_n:" + u.camp]) <= 5:
			var bonus := int(_paeup_used["peerless_n:" + u.camp]) * 12
			L("sk", "%s의 무쌍 —— %s 쓰러지자 분노가 쌓인다 (공격 +%d%%)" % [nm(lb), nm(u), bonus],
				{"fx": "skill", "a": lb.key, "name": "무쌍", "kind": "phys", "peerless_bonus": bonus})
	var lh = u.last_hit
	if lh != null and lh.camp != u.camp and lh.alive and _pa("pass5", lh.camp) == lh and not _pass_busy:
		var seq := int(_paeup_used.get("pass5_n:" + lh.camp, 0))
		var last_t := float(_paeup_used.get("pass5_t:" + lh.camp, -99.0))
		var now := _tm if _by_distance() else float(_turn) * 3.0
		seq = mini(5, seq + 1) if now - last_t <= 10.0 else 0
		_paeup_used["pass5_n:" + lh.camp] = seq
		_paeup_used["pass5_t:" + lh.camp] = now
		var best: Unit = null
		for o in units:
			if o.alive and o.camp != lh.camp and o != u and (best == null or (lh.pos.distance_to(o.pos) < lh.pos.distance_to(best.pos)) or (lh.pos.distance_to(o.pos) == lh.pos.distance_to(best.pos) and o.slot < best.slot)):
				best = o
		if best != null:
			var mult: float = float(CHARGE.get(lh.c.tier, ROLE.charge)) * (1.0 + 0.15 * seq)
			L("sk", "%s의 오관참장 —— 곧바로 %s에게 돌진한다 (연속 %d · 돌진 피해 +%d%%)" % [nm(lh), nm(best), seq + 1, seq * 15], {"fx": "skill", "a": lh.key, "name": "오관참장", "kind": "phys"})
			_pass_busy = true
			phys_hit(lh, best, mult, true)
			_pass_busy = false


## 사마의 후발제인 —— 버티는 동안(개전 LATE_T 초) 아군이 받는 피해 −25%
func _late_mul(d: Unit) -> float:
	if _paeup.is_empty() or not _by_distance() or _tm >= LATE_T or _pa("late", d.camp) == null:
		return 1.0
	return 1.0 - LATE_DR


## 후발제인 틱 —— 버틴 시간이 끝나면 아군 전원 공격 +20% (한 번, 15초)
func _paeup_late_tick(cp: String) -> void:
	var z = _pa("late", cp)
	if z == null or _tm < LATE_T or not _pa_use("late_go", cp, 1):
		return
	for o in units:
		if o.alive and o.camp == cp and not _no_ally(o):
			o.buffs.append({"stat": "atk", "amt": LATE_ATK, "dur": 15})
	L("sk", "%s의 후발제인 —— 버텨 낸 군세가 일제히 반격에 나선다 (아군 전원 공격 +%d%%)" % [nm(z), roundi(LATE_ATK * 100)], {"fx": "skill", "a": z.key, "name": "후발제인", "kind": "int"})


## 주유 적벽 불바다 —— 개전 SEA_T0 초에 적 진영 한가운데가 불바다가 된다 (SEA_LEN 초, 주유가 살아 있는 동안). 그 안의 적은 SEA_EVERY 초마다 화상이 걸리고 이동이 느려진다
func _paeup_sea_tick(cp: String) -> void:
	var z = _pa("fire_sea", cp)
	var sea: Dictionary = _fire_sea.get(cp, {})
	if z == null or (not sea.is_empty() and _tm > float(sea.t1)):
		if not sea.is_empty():
			_fire_sea.erase(cp)
			L("sk", "%s의 불바다가 잦아든다" % nm(z) if z != null else "불바다가 잦아든다", {"sea_end": sea.source})
		return
	var foes := units.filter(func(o): return o.alive and o.camp != cp)
	if foes.is_empty():
		return
	if sea.is_empty():
		if _tm < SEA_T0 or not _pa_use("fire_sea_go", cp, 1):
			return
		var c := Vector2.ZERO
		for o in foes:
			c += o.pos
		c /= float(foes.size())
		sea = {"x": c.x, "y": c.y, "t1": _tm + SEA_LEN, "next": _tm, "source": z.key}
		_fire_sea[cp] = sea
		L("sk", "%s의 적벽 불바다 —— 적진 한가운데가 불길에 잠긴다" % nm(z), {"fx": "skill", "a": z.key, "name": "불바다", "kind": "int", "sea_duration": SEA_LEN,
			"sea_margin": SEA_MARGIN, "area": [{"k": "circle", "x": c.x, "y": c.y, "r": SEA_R}]})
	if _tm < float(sea.next):
		return
	sea.next = _tm + SEA_EVERY
	var burned := []
	for o in foes:
		if _in_sea(o) and not has_st(o, "burn"):
			inflict(z, o, "burn", _fire_burn(z), int(DB.PSV.fire.burn.dur))
			burned.append(o)
	if not burned.is_empty():
		L("sk", "불바다가 %s 휘감는다" % eul(", ".join(burned.map(func(o): return nm(o)))), {"fx": "skill", "a": z.key, "name": "불바다", "kind": "int",
			"sea_targets": burned.map(func(o): return o.key), "area": [{"k": "circle", "x": sea.x, "y": sea.y, "r": SEA_R}]})


## 이 부대가 상대 진영 주유의 불바다 안인가 (발자국이 반지름에 걸치면 안 —— 여유 60)
func _in_sea(u: Unit) -> bool:
	if _fire_sea.is_empty():
		return false
	var sea: Dictionary = _fire_sea.get(_foe(u.camp), {})
	if sea.is_empty() or _pa("fire_sea", _foe(u.camp)) == null or _tm > float(sea.t1):
		return false
	return u.pos.distance_to(Vector2(sea.x, sea.y)) <= SEA_R + SEA_MARGIN


## 유비 한실부흥 —— 아군 부대의 병력이 30% 아래로 떨어지면 유비가 일으켜 세운다 (병력 +15% · 사기 +10, 부대마다 한 번 · 전투당 3번)
func _paeup_kin(d: Unit) -> void:
	if _paeup.is_empty() or not d.alive or d.troops <= 0.0 or d.troops > d.max * 0.3:
		return
	var z = _pa("kin", d.camp)
	if z == null or _paeup_used.has("kin_u:" + d.key) or _no_ally(d) or _scorched(d):
		return
	if not _pa_use("kin", d.camp, 3):
		return
	_paeup_used["kin_u:" + d.key] = 1
	var ratio := 0.15 * (0.5 if _kv(_foe(d.camp), "heal_cut") else 1.0)
	var g := minf(roundf(d.max * ratio), d.max - d.troops)
	d.troops += g
	d.morale = minf(MORALE_MAX, d.morale + 10.0)
	z.heal += g / 300.0
	z.htr += g
	L("hl", "%s의 한실부흥 —— 아군 %s 일으켜 세운다 — 병력 +%s" % [nm(z), eul(nm(d)), num(g)], {"fx": "heal", "f": d.key, "n": g,
		"kin_by": z.key, "kin_ratio": d.troops / d.max})


## 장각 태평환생 —— 무너질 아군 부대를 일으켜 세운다. 병력 15% + 적 상태이상 부대 하나마다 +10% (최대 45%), 부대마다 한 번 · 전투당 2번.
## 상태이상을 건 덱일수록 크게 일어선다 (장각 본인이 무너질 때도 한 번 쓴다)
func _paeup_revive(u: Unit) -> bool:
	if _paeup.is_empty() or _paeup_used.has("rev_u:" + u.key):
		return false
	var z = _pa("revive", u.camp)
	if z == null or not _pa_use("revive", u.camp, 2):
		return false
	_paeup_used["rev_u:" + u.key] = 1
	var n := 0
	for o in units:
		if o.alive and o.camp != u.camp and o.st.any(func(x): return PAEUP_ST.has(x.k)):
			n += 1
	var ratio := minf(0.45, 0.15 + 0.10 * float(n))
	z.htr += maxf(0.0, roundf(u.max * ratio) - maxf(0.0, u.troops))      # 11/19 기록만 (넘친 피해로 병력이 음수여도 0 부터 센다)
	u.troops = maxf(u.troops, roundf(u.max * ratio))
	u.morale = maxf(u.morale, 60.0)
	L("hl", "%s의 태평환생 —— %s 다시 일어선다 (병력 %d%% · 상태이상에 걸린 적 %d부대)" % [nm(z), ga(nm(u)), roundi(ratio * 100), n], {"fx": "heal", "f": u.key, "n": u.troops})
	return true


func rout(u: Unit, why: String, cause := "effect") -> void:
	if not u.alive: return
	if _kt != null and _kt.hold_rout(u, cause):      # 11/27 키트 —— 쓰러지지 않는 동안 · 패주하지 않는 동안 · 예약된 되살리기
		return
	if _sg != null and _sg.hold_rout(u, cause):      # 11/19 주태 불사 · 하후돈 분노
		return
	var ht := _kv(u.camp, "revive")      # 신의 화타 —— 처음 무너진 아군 2부대를 병력 40%로
	if ht and ht != u and int(_kiin_used.get("revive:" + u.camp, 0)) < 2:
		_kiin_used["revive:" + u.camp] = int(_kiin_used.get("revive:" + u.camp, 0)) + 1
		ht.htr += maxf(0.0, roundf(u.max * 0.4) - maxf(0.0, u.troops))      # 11/19 기록만 (병력 음수여도 0 부터)
		u.troops = maxf(u.troops, roundf(u.max * 0.4))
		u.morale = maxf(u.morale, 60.0)
		L("hl", "%s의 기사회생 —— %s 다시 일어선다" % [nm(ht), ga(nm(u))], {"fx": "heal", "f": u.key, "n": u.troops})
		return
	if virtue_enabled and not _oath_used[u.camp] and _side_max(u.camp, "oath") > 0:      # 도원결의 —— 진영에서 한 번, 무너질 부대를 일으켜 세운다
		_oath_used[u.camp] = true
		stats.oaths += 1
		_chain(u.camp, "도원결의", u.key)
		u.troops = maxf(u.troops, roundf(u.max * float(DB.PSV.virtue.oath)))
		u.morale = maxf(u.morale, 60.0)
		L("hl", "도원의 맹세 —— %s 다시 일어선다" % ga(nm(u)), {"fx": "heal", "f": u.key, "n": u.troops})
		return
	if _paeup_revive(u):      # 장각 태평환생 —— 무너질 부대가 다시 일어선다
		return
	u.alive = false
	if tac != null:
		tac.on_fall(u)      # 11/15 군략 상벌 분명
	if _kt != null:
		_kt.on_fall(u)      # 11/27 키트 —— 제갈량 출사표
	if DB.AURA.has(u.c.id) and DB.AURA[u.c.id].get("kiin", "") == "death_gauge" and not kiin_fx_off.has(u.camp + ":" + str(u.slot)):      # 유계 곽가 —— 쓰러지면 아군 전원 고유기 게이지 +50
		for o in units:
			if o.alive and o.camp == u.camp:
				o.gauge = minf(100.0, o.gauge + 70.0)
				o.morale = minf(MORALE_MAX, o.morale + 15.0)
		L("sk", "%s의 유계 —— 남긴 계책이 펼쳐진다" % nm(u), {"fx": "skill", "a": u.key, "name": "유계", "kind": "int"})
	if fire_enabled and has_st(u, "burn") and _side_max(_foe(u.camp), "blaze") > 0:
		_blaze(u)
	_paeup_fall(u)
	_tac_rout(u)
	if u.last_hit and u.last_hit.camp != u.camp: u.last_hit.kills += 1
	if _sg != null:
		_sg.on_kill(u.last_hit, u)      # 11/19 여포 무쌍 · 장패 약탈 · 맹달 변절 유도
	if temper_enabled:      # 11/7 기질 —— 적을 무너뜨린 맹장 · 저격은 기세가 오르고, 아군이 무너지면 수호 · 분노가 끓는다
		if u.last_hit and u.last_hit.camp != u.camp and u.last_hit.alive:
			_gauge_add(u.last_hit, _tw(u.last_hit, "kill"))
		for o in units:
			if o.alive and o.camp == u.camp and o != u:
				_gauge_add(o, _tw(o, "fall"))
	for o in units:
		if not o.alive or o.camp != u.camp: continue
		# 11/12 사용자: 옆 부대가 패주했다고 줄줄이 패주하지 않게 —— 패주 충격은 사기를 ROUT_SHOCK_FLOOR 아래로는 못 끌어내린다
		# (사기 패주는 30 이하에서 굴린다 → 충격만으로는 패주 문턱에 못 든다. 이미 그 아래면 더 깎지 않는다)
		var shock: float = (K.routSame if _same_line(o, u) else K.routOther) * ROUT_SPREAD * (1.0 - mv(o, "rout_loss"))
		o.morale = minf(o.morale, maxf(ROUT_SHOCK_FLOOR, o.morale - shock))
		if mv(o, "avenge") > 0 and o.avenge_n < 3:
			o.avenge_n += 1
		if mv(o, "resolve") > 0:      # 결사 —— 아군이 무너지면 오히려 사기가 오른다
			_rally(o, mv(o, "resolve"), "결사")
	var lh = u.last_hit
	if lh and lh.camp != u.camp and lh.alive and mv(lh, "rally_kill") > 0:      # 함성 —— 적을 무너뜨리면 아군 전원 사기 +
		for o in units:
			if o.alive and o.camp == lh.camp:
				_rally(o, mv(lh, "rally_kill"), "함성")
	L("rt", "%s의 군세가 %s" % [nm(u), why], {"fx": "rout", "f": u.key,
		"rout_cause": cause, "morale": u.morale, "troop_ratio": clampf(u.troops / u.max, 0.0, 1.0)})
	if u == boss_u and not _boss_fell:
		_boss_fell = true
		stats["boss_t"] = snappedf(_tm, 0.1)
		L("rt", "총대장 %s 쓰러졌다 —— 황건이 흩어진다" % ga(u.c.name), {"fx": "collapse", "camp": u.camp, "boss": u.key})
		for o in units:
			if o.alive and o.camp == u.camp:
				o.morale = 0.0
				rout(o, "총대장을 잃고 흩어졌다", "boss")


## 총붕괴 · 결전 판정 (정산마다) —— 전투 끝을 당긴다 (위 상수 설명)
func _check_collapse(frac: float) -> void:
	if _start_troops.A <= 0.0:
		for u in units:
			_start_troops[u.camp] += u.max
	for cp in ["A", "B"]:
		if _collapsed[cp]:
			for u in units:
				if u.alive and u.camp == cp and u.c.tier < COLLAPSE_HOLD_TIER:      # 불멸 · 신화는 홀로 남아도 버틴다 (11/4 사용자)
					u.morale -= COLLAPSE_MORALE * frac * (collapse_hold_mul if u.troops >= u.max * collapse_hold_ratio else 1.0) * _steadfast(u)
			continue
		if _collapsed[_foe(cp)]:
			continue
		# 11/4 사용자: 부대 수가 아니라 병력(군세)으로 —— 신화 한 부대가 남아 전황을 뒤집을 수 있으면 붕괴가 아니다.
		# 남은 병력이 처음의 20% 아래이고, 적 병력의 35%에도 못 미칠 때만
		var total := 0
		var tr := 0.0
		var foe_tr := 0.0
		for u in units:
			if u.camp != cp:
				if u.alive: foe_tr += u.troops
				continue
			total += 1
			if u.alive:
				tr += u.troops
		if total < 3 or tr <= 0.0:
			continue
		if tr < _start_troops[cp] * COLLAPSE_TROOPS and tr < foe_tr * COLLAPSE_VS_FOE:
			_collapsed[cp] = true
			stats["collapse_" + cp] = snappedf(_tm, 0.1)
			L("rt", "%s 총붕괴 —— 남은 부대가 줄줄이 무너진다" % ("아군" if cp == "A" else "적군"), {"fx": "collapse", "camp": cp})
	if _tm > DECISIVE_T:
		if not _decisive:
			_decisive = true
			L("div", "해가 기운다 —— 결전. 양군의 사기가 흔들린다", {"fx": "decisive"})
		for u in units:
			if u.alive and not _collapsed[u.camp]:
				var dm: float = decisive_late_mul if _tm > decisive_late_t else lerpf(1.0, decisive_full_mul, clampf(u.troops / maxf(u.max, 1.0), 0.0, 1.0))
				u.morale -= DECISIVE_MORALE * frac * dm * _steadfast(u)


## 11/19 사용자: 불굴 계열(쉽게 패주하지 않음 —— 불굴 · 독안 · 엄정 · 만인적 · 일신시담 · 군주 · 결속)이 총붕괴 · 결전에도 듣게 —— 받는 몫
func _steadfast(u) -> float:
	return clampf(1.0 - mv(u, "rout"), 0.0, 1.0)


func check_rout() -> void:
	for o: Unit in _tick_units():
		if o.alive and o.troops <= 0: rout(o, "병력이 다해 무너졌다", "annihilated")
	if not _chase_q.is_empty():
		_do_chase()
		check_rout()


# ───────── 본 전투 ─────────

func run(a_cards: Array, a_form: String, a_morale: float, a_equip, b_cards: Array, b_form: String,
		b_morale: float, b_equip, title := "", foe_name := "", inputs_ := [], policy_ := {}) -> Dictionary:
	_setup(a_cards, a_form, a_morale, a_equip, b_cards, b_form, b_morale, b_equip, title, foe_name, inputs_, policy_)
	var turn := 0
	var winner := ""
	var cap := roundi(K.cap * turn_mul)
	while turn < cap and winner == "":
		turn += 1
		_turn_begin(turn)
		var order := []
		for u in units:
			if not u.alive: continue
			var sp: float
			if mv(u, "first") > 0: sp = eff(u, "spd") * 1.25
			else: sp = eff(u, "spd") * (1 + rnd(-0.15, 0.15))
			if turn <= roundi(turn_mul) and u.caps.has("기병") and u.c.tag == "기병": sp *= 1.6
			if u.fast_side: sp *= 1.12
			order.append([u, sp])
		order.sort_custom(func(x, y): return x[1] > y[1])
		for o in order:
			_act_one(o[0])
		winner = _turn_end()
	return _result(winner, turn)


var _meta := {}               # run 재료 중 결과에 그대로 돌려줄 것 (진형 · 시너지 · 제목)


## 11/19 토벌 총대장 · 행동 성질 (side_trait.B 의 boss · x) —— 우두머리는 B 진영 9번 칸 앞 (잡병은 9번 칸부터)
func _boss_setup() -> void:
	var tr: Dictionary = side_trait.get("B", {})
	var xm: Dictionary = QUEST_X.get(str(tr.get("x", "")), {})
	for u in units:
		if u.camp != "B" or u.slot >= 9:
			continue
		for k in xm:
			u.m[k] = float(u.m.get(k, 0.0)) + float(xm[k])
		if bool(tr.get("boss", false)) and (boss_u == null or u.c.tier > boss_u.c.tier or (u.c.tier == boss_u.c.tier and u.max > boss_u.max)):
			boss_u = u
	if boss_u == null:
		return
	boss_u.boss = true
	boss_u.troops = roundf(boss_u.troops * boss_tr)
	boss_u.max = roundf(boss_u.max * boss_tr)
	if boss_dr > 0.0:
		boss_u.m["dr"] = float(boss_u.m.get("dr", 0.0)) + boss_dr
	boss_u.m["rout"] = float(boss_u.m.get("rout", 0.0)) + BOSS_ROUT


## 전투 준비 —— 유닛 만들기 · 턴 배율 · 단체 특기 · 전투 시작 효과
func _setup(a_cards: Array, a_form: String, a_morale: float, a_equip, b_cards: Array, b_form: String,
		b_morale: float, b_equip, title: String, foe_name: String, inputs_: Array, policy_: Dictionary) -> void:
	inputs = inputs_
	for cp in policy_:
		policy[cp] = policy_[cp]
	# 11/27 장수 키트 —— 양쪽 강화 상태는 정책과 같은 길로 온다 (policy["kit"] = {"A": …, "B": …} · 군략 plan 과 같다). 유닛을 만들기 전에 규칙대로 거른다 (Kit.norm).
	# 거른 값은 정책에 그대로 남는다 —— 결과의 policy 로 클라이언트 전투 화면이 같은 엔진을 준비시킨다 (BattleView.start_stats 도 이 함수를 지난다)
	var kt = policy_.get("kit")
	kit_st = {"A": Kit.norm(kt.get("A")) if kt is Dictionary else {}, "B": Kit.norm(kt.get("B")) if kt is Dictionary else {}}
	if kt is Dictionary:
		policy["kit"] = kit_st.duplicate(true)
	var a_syn := fac_syn(a_cards, a_form)
	var b_syn := fac_syn(b_cards, b_form)
	var aS: Array = DB.FORM[a_form].slots
	var bS: Array = DB.FORM[b_form].slots
	for i in a_cards.size():
		var k = a_cards[i]
		if k and i < aS.size():
			units.append(mk_unit(k, aS[i], "A", a_morale, i, a_equip[i] if a_equip and i < a_equip.size() else null, a_syn))
	for i in b_cards.size():
		var k = b_cards[i]
		if k and i < bS.size():
			units.append(mk_unit(k, bS[i], "B", b_morale, i, b_equip[i] if b_equip and i < b_equip.size() else null, b_syn))
	for u in units:
		if not kiin_fx_off.is_empty() and DB.is_kiin(u.c.id):      # 11/26 점검용 —— 그 칸 기인의 기능(· 위세)을 뺀다
			var off := int(kiin_fx_off.get(u.camp + ":" + str(u.slot), 0))
			if off >= 2:
				continue
			if off == 1:
				if aura_enabled and DB.AURA.has(u.c.id) and (aura_camp == "" or u.camp == aura_camp):
					_myths.append(u)
					if DB.AURA[u.c.id].has("m"):
						_aura_m.append(u)
				continue
		if DB.AURA.has(u.c.id) and DB.AURA[u.c.id].has("kiin"):
			var kk: String = DB.AURA[u.c.id].kiin
			if not _kiin_u.has(kk): _kiin_u[kk] = []
			_kiin_u[kk].append(u)
		if aura_enabled and DB.AURA.has(u.c.id) and (aura_camp == "" or u.camp == aura_camp):
			_myths.append(u)
			if DB.AURA[u.c.id].has("m"):
				_aura_m.append(u)
	_boss_setup()
	_paeup_setup()
	if not units.is_empty():
		var ts := 0.0
		for u in units:
			ts += u.c.tier
		tier_avg = ts / units.size()
		_len_k = len_dmg_for(tier_avg)
		if auto_turn:
			set_turn_mul(turn_mul_for(tier_avg))
	if passives_enabled or fire_enabled:
		_apply_group_passives()
		for cp in ["A", "B"]:
			pts[cp] = minf(PTS_MAX, cmdm[cp].get("pts_start", 0.0) + (tac_rush_pts if _tac(cp, 2) == "공세" else 0.0))
			if _tac(cp, 2) == "공세":
				cmdm[cp]["assault"] = cmdm[cp].get("assault", 0.0) + tac_rush_atk

	_long = turn_mul                 # 전투 시작 효과는 한 번뿐 —— 지속 턴을 턴 배율만큼
	if fire_enabled:
		_kindle()
	if water_enabled:
		_tide()
	_tac_open()
	_guard_open()
	if aura_enabled:
		for u in _myths:
			L("sk", "%s의 %s —— %s" % [nm(u), "기인" if DB.is_kiin(u.c.id) else "위세", DB.aura_text(u.c.id)])
		for p in _paeup_log:      # 개전 뒤 공개 —— 발동 · 불발 한 줄
			L("sk", "%s의 패업 『%s』 %s (%s 장수 %d/%d)%s" % [p.who, p.n, "발동" if p.on else "불발", p.what, p.have, p.need, " —— " + p.d if p.on else ""],
				{"fx": "skill", "a": p.key, "name": p.n, "kind": "int"} if p.on else {})
	_kiin_open()
	_long = 1.0
	_meta = {"title": title, "foe": foe_name, "aForm": a_form, "bForm": b_form, "aSyn": a_syn, "bSyn": b_syn}


## 11/3 기인 —— 살아 있는 그 기능의 유닛 (없으면 null)
func _kv(cp: String, key: String) -> Unit:
	for u in _kiin_u.get(key, []):
		if u.alive and u.camp == cp:
			return u
	return null


## 전투 시작 기인 —— 습격 · 사기 · 봉인 · 이간
func _kiin_open() -> void:
	if _kiin_u.is_empty():
		return
	for cp in ["A", "B"]:
		var fo := _foe(cp)
		var sx := _kv(cp, "ambush")       # 궁요 손상향 —— 적 후열 하나 습격
		if sx:
			var back := units.filter(func(o): return o.camp == fo and o.alive)
			back.sort_custom(func(x, y): return pri(x) > pri(y))
			if not back.is_empty():
				morale_loss(back[0], 40.0, sx, false)      # 개전 —— 상한 밖
				inflict(sx, back[0], "confuse", 1, 2)
				L("sk", "%s 적 후열 %s 습격했다" % [ga(nm(sx)), eul(nm(back[0]))], {"fx": "skill", "a": sx.key, "name": "백인시비", "kind": "phys"})
		var gh := _kv(cp, "morale_crash")  # 난무 가후 —— 적 전원 사기 −25
		if gh:
			for o in units:
				if o.alive and o.camp == fo: morale_loss(o, 18.0, gh, false)
			L("sk", "%s의 난무 —— 적진이 흔들린다" % nm(gh), {"fx": "skill", "a": gh.key, "name": "난무", "kind": "int"})
	_kiin_wave()


## 좌자 봉인 · 초선 이간 —— 개전 (좌자는 KIIN_MID_TURN 에 한 번 더 —— 초선은 개전만)
func _kiin_wave() -> void:
	var mid := _turn >= KIIN_MID_TURN
	for cp in _tick_camps():
		var fo := _foe(cp)
		var foes := units.filter(func(o): return o.camp == fo and o.alive)
		var zz := _kv(cp, "seal")
		if zz:
			for o in foes: inflict(zz, o, "seal", 1, 1)
			L("sk", "%s의 둔갑 —— 적의 기술이 막혔다" % nm(zz), {"fx": "skill", "a": zz.key, "name": "봉인부적", "kind": "int"})
		var cs := _kv(cp, "turncoat")
		if cs and not foes.is_empty() and not mid:
			foes.sort_custom(func(x, y): return x.slot < y.slot)
			inflict(cs, foes[_turn % foes.size()], "confuse", 1, 1)      # 하나만 (둘이면 판이 기울었다 —— 값어치 88~91%)
			L("sk", "%s의 이간 —— 적이 서로를 의심한다" % nm(cs), {"fx": "skill", "a": cs.key, "name": "양호상쟁", "kind": "int"})


## 전위 호위 —— 병력 절반 아래 아군이 받는 피해의 40%를 대신 받는다
func _kiin_guard(d: Unit, loss: float) -> float:
	var g := _kv(d.camp, "guard")
	if g == null or g == d or d.troops >= d.max * 0.7:
		return loss
	var share := roundf(loss * 0.5)
	if g.troops <= share + 1:
		return loss
	g.troops -= share
	return loss - share


## 11/10 교변 장합 —— 살아 있는 동안 상성이 불리한 공격에 아군이 받는 피해가 줄어든다 (곱할 값: 1 - DB.KIIN_MATCHUP_DR, 아니면 1).
## 불리 판정은 기존 판정을 그대로 쓴다 —— 병종 상성표(DB.cls_mul > 1: 때리는 쪽이 이기는 병종)나 맞붙음 상성(_engage_mul > 1: 묶인 원거리 · 창병 정면의 도적 · 꺾인 적을 노리는 기병 …). 적의 공격에만(혼란 아군 타격 제외)
func _kiin_matchup(a: Unit, d: Unit) -> float:
	if not kiin_matchup_share_enabled or not counter_enabled or a.camp == d.camp or _kiin_u.is_empty():
		return 1.0
	if _kv(d.camp, "matchup_dr") == null:
		return 1.0
	if DB.cls_mul(a.c.tag, d.c.tag, a.c.tier) > 1.0 or _engage_mul(a, d) > 1.0 or _counter_trait(a, d) > 0.0:      # 11/28 상성표가 꺼져 맞붙음 불리 · 상성 특기로 판정
		return 1.0 - DB.KIIN_MATCHUP_DR
	return 1.0


## 11/10 단복 서서 —— 살아 있는 동안 아군이 받는 피해의 KIIN_SHARE 를 가장 가까운 다른 아군 KIIN_SHARE_N 부대가 똑같이 나눠 받는다.
## 가까운 순서는 전장 거리(pos, 턴 엔진은 모두 같은 자리라 슬롯 순) 다음 슬롯 번호 —— 난수 없음. 나눠 받는 부대는 살아 있는 부대만 (패주한 부대 제외).
## 분담받은 병력은 여기서 바로 깎고(다시 나누지 않는다) 무너지면 정산의 check_rout 가 한 줄로 알린다. 돌려주는 값: [{key, amt}, …] (분담 없으면 빈 배열)
func _kiin_share(d: Unit, loss: float) -> Array:
	if not kiin_matchup_share_enabled or _kiin_u.is_empty() or loss <= 0.0 or _kv(d.camp, "share") == null:
		return []
	var near := units.filter(func(o): return o != d and o.alive and o.camp == d.camp and o.troops > 0.0)
	if near.is_empty():
		return []
	near.sort_custom(func(x, y):
		var dx := d.pos.distance_squared_to(x.pos)
		var dy := d.pos.distance_squared_to(y.pos)
		return dx < dy if dx != dy else x.slot < y.slot)
	var n := mini(DB.KIIN_SHARE_N, near.size())
	var per := floorf(roundf(loss * DB.KIIN_SHARE) / float(n))
	if per < 1.0:
		return []
	var out := []
	for i in n:
		var r: Unit = near[i]
		r.troops -= per
		r.taken += per
		out.append({"key": r.key, "amt": per})
	stats.share_n += 1
	stats.share_dmg += per * n
	return out


## 턴 시작 —— 버프 지속 턴을 하나 줄인다
func _turn_begin(turn: int) -> void:
	_turn = turn
	if turn == KIIN_MID_TURN and not _kiin_u.is_empty():
		_kiin_wave()
	_ai += 1
	_ph = "act"
	_who = ""
	L("div", "", {"fx": "turn", "turn": turn})
	for u in units:
		for b in u.buffs: b.dur -= 1
		u.buffs = u.buffs.filter(func(b): return b.dur > 0)


## 한 유닛의 한 차례 —— 입력 판정 · 행동 · 패주 확인 · 군령 포인트
func _act_one(u: Unit) -> void:
	_between()
	if not u.alive:
		act_n += 1
		return
	_ai += 1
	_ph = "act"
	_who = u.key
	act(u)
	check_rout()
	act_n += 1
	if act_n % PTS_EVERY == 0:
		for cp in ["A", "B"]:
			pts[cp] = minf(PTS_MAX, pts[cp] + (1.0 + cmdm[cp].get("pts_rate", 0.0)) / turn_mul)


## 턴 끝 정산 —— 사기 · 회복 · 상태이상 · 패주. 승부가 났으면 "A" · "B" · "draw"
func _turn_end() -> String:
	return _settle(1.0, true)


## 정산 —— 턴 끝의 흐름(사기 · 회복 · 지속 피해 · 패주)을 frac(그 턴의 몫)만큼. 11/3 사용자: 실시간 엔진은 0.2초마다 나눠
## 부른다 (RtBattle.SETTLE). 지속 시간 줄이기 · 기록 문구는 턴 경계(final)에서만. 턴제는 frac 1 로 한 번 —— 예전과 같다
func _settle(frac: float, final: bool) -> String:
	_strat_step()
	_ai += 1
	_ph = "end"
	_who = ""

	for u in units:
		if not u.alive: continue
		var r := u.troops / u.max
		var tg := 1.0 - mv(u, "shock")
		if not u.hit50 and r <= 0.5:
			u.hit50 = true
			u.morale -= K.hit50 * tg
		if not u.hit25 and r <= 0.25:
			u.hit25 = true
			u.morale -= K.hit25 * tg
		if u.morale > 30 and u.morale < 100 and not _collapsed[u.camp] and not _decisive and not (_kt != null and not u.kt.is_empty() and _kt.no_morale(u)):
			var rg: float = K.regen * pace * frac * (1.5 if u.regen_up else 1.0)
			if u.caps.has("유생"): rg *= 2
			u.morale = minf(100, u.morale + rg)
	_check_collapse(frac)
	for cp in ["A", "B"]:
		var side := units.filter(func(u): return u.alive and u.camp == cp)
		if side.is_empty() or not side[0].caps.has("유생"): continue
		for u in side:
			if _scorched(u): continue
			var g := minf(u.max * 0.045 * pace * frac, u.max - u.troops)
			if g > 0: u.troops += g
		if final:
			L("hl", "대오를 추스른다 — 진영 병력 %.1f%% 회복" % (4.5 * pace), {"fx": "heal", "f": side[0].key})
	tick_status(frac, final)
	check_rout()
	for cp in ["A", "B"]:
		var healed := ""
		for u in units:
			if not u.alive or u.camp != cp: continue
			if mv(u, "mregen") > 0 and not (_kt != null and not u.kt.is_empty() and _kt.no_morale(u)):
				u.morale = minf(MORALE_MAX, u.morale + mv(u, "mregen") * pace * frac)
			if mv(u, "regen") > 0 and u.troops < u.max and not _scorched(u):
				u.troops = minf(u.max, u.troops + u.max * mv(u, "regen") * pace * _len_k * frac)
				healed = u.key
		if healed != "" and final:
			L("hl", "특기로 대오를 추스른다", {"fx": "heal", "f": healed})
	for u: Unit in _tick_units():
		if not u.alive: continue
		var r := u.troops / u.max
		if tac != null and tac.no_rout(u):      # 11/15 군략 부동여산 —— 이 단계 패주 안 함
			continue
		var pm := maxf(K.routMin, (30 - u.morale) * K.routSlope) if u.morale <= 30 and r <= rout_keep else 0.0
		var pt := (rout_hp - r) * rout_hp_slope if r < rout_hp else 0.0
		if pm <= 0 and pt <= 0: continue
		var p := 1.0 - (1.0 - pm) * (1.0 - pt)
		p *= 1.0 + _side_max(_foe(u.camp), "fear")      # 위압 —— 적 진영에서 가장 센 값 하나
		p *= 1.0 - mv(u, "rout")
		p *= 1.0 - _buff_sum(u, "calm")
		if _sg != null: p *= 1.0 - _sg.calm(u)      # 11/19 우금 군율
		if u.caps.has("유생"): p *= 0.5
		if _collapsed[u.camp] and u.c.tier < COLLAPSE_HOLD_TIER: p *= 1.0 + (COLLAPSE_ROUT - 1.0) * _steadfast(u)
		p = 1.0 - pow(1.0 - minf(p, 1.0), frac / turn_mul)     # 턴이 늘어난 만큼 · 나눠 부른 몫만큼 —— 전투 전체로 보면 같은 빈도
		if rng.randf() < p:
			if pm > 0.0 and pt > 0.0:
				rout(u, "사기와 병력이 꺾여 패주했다 (사기 %d · 병력 %d%%)" % [maxi(0, roundi(u.morale)), roundi(r * 100)], "mixed")
			elif pm > 0.0:
				rout(u, "사기 %d에서 끝내 패주했다" % maxi(0, roundi(u.morale)), "morale")
			else:
				rout(u, "병력이 꺾여 패주했다 (남은 병력 %d%%)" % roundi(r * 100), "troops")
	var aA := live_count("A")
	var bA := live_count("B")
	if aA == 0 and bA == 0: return "draw"
	if bA == 0: return "A"
	if aA == 0: return "B"
	return ""


## 결과 —— 시간이 다 되면 잔존 병력으로 가린다
func _result(winner: String, turn: int) -> Dictionary:
	_ai += 1
	_ph = "end"
	if winner == "":
		var at := 0.0
		var bt := 0.0
		for u in units:
			if not u.alive: continue
			if u.camp == "A": at += u.troops
			else: bt += u.troops
		winner = "A" if at > bt else ("B" if bt > at else "draw")
		L("div", "해가 기운다 — 잔존 병력 %s 대 %s" % [num(at), num(bt)], {"fx": "turn"})

	for u in units:
		u.last_hit = null       # 순환 참조를 끊어 RefCounted 가 풀리게 한다
		u.tgt = null
	var roster := []
	for u in units:
		roster.append({"id": u.c.id, "name": u.c.name, "tier": u.c.tier, "tag": u.c.tag, "fac": u.c.fac,
			"line": u.line, "side": u.side, "camp": u.camp, "max": u.max, "key": u.key, "slot": u.slot,
			"item": u.item, "item2": u.item2, "morale": u.morale, "gain": roundi(u.gain), "sh": [snappedf(float(u.shield.phys), 0.001), snappedf(float(u.shield["int"]), 0.001)], "dmg": roundi(u.dmg), "dot": roundi(u.dot), "heal": roundi(u.heal), "kills": u.kills,
			"mdmg": snappedf(u.mdmg, 0.1), "left": roundi(u.troops), "alive": u.alive, "theal": snappedf(u.theal, 0.001), "taken": roundi(u.taken), "htr": roundi(u.htr), "hmo": roundi(u.hmo), "over": roundi(u.over), "blk": roundi(u.blk), "boss": u.boss})   # 끝난 뒤 결과표 (mdmg · left · alive: 점검용)
		if u.kit != null:
			roster[-1]["kit"] = (u.kit as Array).duplicate()      # 11/27 키트 장수 —— 강화한 칸 목록 (화면이 칸 딱지에 쓴다)
	var merit := func(u: Unit): return u.dmg + u.mdmg * 420 + u.heal * 420 + u.kills * 3200
	var mine := units.filter(func(u): return u.camp == "A" and merit.call(u) > 0)
	mine.sort_custom(func(x, y): return merit.call(x) > merit.call(y))
	var mvp = null
	if not mine.is_empty():
		mvp = {"name": mine[0].c.name, "id": mine[0].c.id, "kills": mine[0].kills, "dmg": roundi(mine[0].dmg)}
	return {"win": winner == "A", "draw": winner == "draw", "ev": ev, "roster": roster, "title": _meta.title, "guard_stats": true,
		"foe": _meta.foe, "aForm": _meta.aForm, "bForm": _meta.bForm, "aSyn": _meta.aSyn, "bSyn": _meta.bSyn, "mvp": mvp,
		"left": live_count("A"), "eLeft": live_count("B"), "beheaded": _boss_fell, "turns": turn, "applied": applied, "rejected": rejected, "policy": policy.duplicate(), "stats": stats, "chains": chains,
		"paeup": _paeup_log.map(func(p): return {"camp": p.camp, "id": p.id, "n": p.n, "on": p.on, "have": p.have, "need": p.need, "used": int(_paeup_used.get(p.fx + ":" + p.camp, 0))})}


func live_count(cp: String) -> int:
	var n := 0      # 11/15 성능: filter(람다).size() → 세기만
	for u in units:
		if u.alive and u.camp == cp:
			n += 1
	return n


func act(u: Unit) -> void:
	if not u.alive: return
	if has_st(u, "confuse"):
		if scheme_enabled and _side_max(_foe(u.camp), "turncoat") > 0:      # 미인계 —— 혼란된 적이 제 편을 친다
			var own := units.filter(func(o): return o.alive and o != u and o.camp == u.camp)
			if not own.is_empty():
				var t: Unit = own[rng.randi() % own.size()]
				stats.turncoats += 1
				stats["sig_turncoat"] = int(stats.get("sig_turncoat", 0)) + 1
				_chain(_foe(u.camp), "미인계")
				L("st", "혼란에 빠진 %s 제 편 %s 들이친다" % [ga(nm(u)), eul(nm(t))], {"fx": "status", "f": u.key, "st": "confuse"})
				if is_caster(u.c): int_hit(u, t, 1, 1)
				else: phys_hit(u, t, 1, true)
				return
		L("st", "%s 혼란에 빠져 움직이지 못한다" % ga(nm(u)), {"fx": "status", "f": u.key, "st": "confuse"})
		return
	_turn_start(u)
	var foes := units.filter(func(o): return o.camp != u.camp)
	var allies := units.filter(func(o): return o.camp == u.camp)
	if not foes.any(func(o): return o.alive): return
	# 고유기 —— 자동 정책이면 준비된 차례에 바로 쓴다 (영리한 AI·사람은 _between 에서 끼어든다)
	_gain(u, GAUGE_ACT / gauge_div() * _tw(u, "act"))      # 11/4 신화 1.2배 뺌 (너무 빨랐다). 11/7 기질 배율 · 재사용 감쇠
	var sk = null
	var used := false
	# 일반 기술 (솔국지 확장) —— 원본은 차례마다 확률로 발동. 이제 그 확률만큼 충전이 쌓이고, 다 찬 채로 조건(cards_ext skill_cond)이 맞는 차례에 비용 없이 발동.
	# 11/3 사용자 (빈도 리밸런싱): 기술이 여럿이어도 충전은 하나를 나눠 쓴다 —— 예전엔 기술마다 따로 돌아 신화(기술 3개)는 부대당 한 판에 7.5번 터지고
	# 피해의 73%가 기술이었다. 이제 기술이 많으면 '더 자주'가 아니라 '고를 것이 많다'. 한 차례에 하나만, 앞 기술(고유 기술)부터 조건을 본다
	var sks: Array = u.c.get("sks", [])
	var kcd: bool = _kt != null and u.kit != null      # 11/27 키트 장수 —— 충전 대신 기술마다 재사용 대기 (kit_rt.pick · fire)
	if not sks.is_empty() and not kcd:
		if sk_split:      # 11/23 사용자: 기술마다 충전을 따로 —— 하나를 써도 다른 기술 충전은 그대로. 차례에 하나만 쓰는 건 같다
			while u.sk_ch.size() < sks.size():
				u.sk_ch.append(0.5)
			for j in sks.size():
				u.sk_ch[j] = minf(float(sks[j].get("cost", 1.0)), u.sk_ch[j] + sk_rate(u))
		else:
			if u.sk_ch.is_empty():
				u.sk_ch.append(0.5)
			var cap := 0.0
			for x in sks:
				cap = maxf(cap, float(x.get("cost", 1.0)))
			u.sk_ch[0] = minf(cap, u.sk_ch[0] + sk_rate(u))      # 가장 비싼 기술 비용만큼 모은다 (더 모아 두지 않는다)
	# 11/23 사용자: 싼 기술이 충전을 먼저 가져가 비싼 기술(사마의 인내지계 2.4 ← 저주 1.9)이 거의 안 나갔다 ——
	# 조건이 맞는 기술 가운데 이 판에 덜 쓴 기술(같으면 앞 기술)을 노리고, 그 비용이 모일 때까지 기다린다. 조건이 안 맞는 기술은 기다리지 않는다
	var order: Array = range(sks.size())
	if kcd:
		var kj: int = _kt.pick(u, foes, allies, false)
		order = [kj] if kj >= 0 else []
	elif _kt != null and has_st(u, "seal"):
		order = []      # 봉인 —— 키트 판에서는 이미 찬 기술도 쓰지 못한다 (키트의 봉인 효과가 뜻대로 듣게)
	elif sk_rotate and sks.size() > 1 and u.alive and foes.any(func(o): return o.alive):
		var best := -1
		for j in sks.size():
			if sk_split and u.sk_ch[j] < float(sks[j].get("cost", 1.0)): continue      # 따로 충전이면 다 찬 기술 가운데서 고른다
			if (best < 0 or int(u.sk_cnt.get(j, 0)) < int(u.sk_cnt.get(best, 0))) and _sk_cond(u, str(sks[j].get("cond", "always")), foes, allies):
				best = j
		order = [best] if best >= 0 else []
	for j in order:
		if used or not u.alive or not foes.any(func(o): return o.alive):
			break
		var ci: int = j if sk_split else 0
		if not kcd and (u.sk_ch[ci] < float(sks[j].get("cost", 1.0)) or not _sk_cond(u, str(sks[j].get("cond", "always")), foes, allies)):
			continue
		sk = sks[j]
		var e: Dictionary = sk.eff
		var ok := true
		if e.get("cond") == "hurt" and u.troops / u.max > 0.5: ok = false
		if ok and not kcd: u.sk_ch[ci] -= float(sk.get("cost", 1.0))
		if ok:
			used = true
			if kcd:
				_kt.fire(u, j, foes, allies)
			else:
				_sk_cast(u, j, sk, foes, allies)
	u.in_skill = false
	_sk_on = false
	if not used:
		var tt := basic_target(u, foes)
		if not tt.is_empty() and tt[0].alive:
			var mn := _minor(u, tt[0])
			if not mn.is_empty():
				_do_minor(u, mn[2] if mn.size() > 2 else tt[0], mn[0], mn[1], foes, allies)
			elif is_caster(u.c): int_hit(u, tt[0], 1, 1)
			else: phys_hit(u, tt[0], 1)


## 기술 한 번 —— 횟수 · 연계 · 사건 · 효과. 돌려주는 값은 맞은(노린) 적들 (키트 강화 효과가 쓴다). act() 의 예전 본문 그대로 (11/27 키트 다시 쓰기 · 기다리는 차례에도 쓰려고 떼어 냈다)
## extra: 사건에 덧붙일 항목 (키트 —— kup · again · act). eff.act 가 있는 기술(키트 고유 동작)은 효과를 kit_rt 가 처리한다
func _sk_cast(u: Unit, j: int, sk: Dictionary, foes: Array, allies: Array, extra := {}) -> Array:
	var e: Dictionary = sk.eff
	u.sk_cnt[j] = int(u.sk_cnt.get(j, 0)) + 1
	u.in_skill = true
	_sk_on = true
	stats.sk_n += 1
	for o in allies:
		if o != u and o.alive and mv(o, "ally_sk") > 0:      # 연계 —— 아군이 기술을 쓰면 내 기술 충전이 모두 찬다
			for jj in o.sk_ch.size():
				o.sk_ch[jj] = minf(SK_BANK, o.sk_ch[jj] + mv(o, "ally_sk"))
	L("sk", "%s 『%s』%s %s" % [ga(nm(u)), sk.n, "을" if jong(sk.n) else "를", str(e.get("verb", "펼친다"))],      # (11/27 키트 —— 던지는 · 쏘는 기술은 그렇게 적는다: eff.verb)
		{"fx": "skill", "a": u.key, "name": sk.n, "kind": e.kind}.merged(_kit_tag(u, Kit.SLOTS[j]) if j < 3 else {}).merged(extra))      # 11/27 키트 장수 —— 칸(q · w · e) · 강화 여부
	if e.has("act"):
		return []
	return _sk_apply(u, sk, foes, allies)


## 기술 효과 (카드 기술의 eff —— 물리 · 책략) —— 돌려주는 값은 맞은 적들
func _sk_apply(u: Unit, sk: Dictionary, foes: Array, allies: Array) -> Array:
	var e: Dictionary = sk.eff
	var hit: Array = []
	match e.kind:
		"phys":
			var ts := _targets(e, foes, u, allies)
			hit = ts
			for t in ts:
				if not t.alive: continue
				phys_hit(u, t, e.mult, false, e.get("pierce", 0.0))
				if e.has("exec") and t.troops > 0 and t.troops / t.max <= e.exec: rout(t, "한 칼에 짓밟혔다")
				if e.has("morale"): morale_hit(t, e.morale, sk.n, ts.size(), u)
				if e.has("spd"): add_buff(t, {"stat": "spd", "amt": e.spd.amt, "dur": e.spd.dur}, "sk:" + sk.n)
				if e.has("foeSpd"): add_buff(t, {"stat": "spd", "amt": e.foeSpd.amt, "dur": e.foeSpd.dur}, "sk:" + sk.n)
				if e.has("defDown"): add_buff(t, {"stat": "def", "amt": float(e.defDown.amt), "dur": e.defDown.get("dur", 3)}, "sk:" + sk.n)      # 11/29 방어 감소는 적힌 지속만 (예전엔 판 끝까지 쌓이는 파갑 _cut 이라 1:1 에서 방어가 0 가까이 —— 여몽 괄목상대)
				if e.has("status2"): inflict(u, t, e.status2.k, e.status2.val, int(e.status2.dur))      # 11/27 키트 강화가 덧붙인 두 번째 상태이상 —— 먼저 건다 (한도 2 에 걸리면 기술 본래 상태가 남게)
				if e.has("status"): inflict(u, t, e.status.k, e.status.val, int(e.status.dur))
			if e.has("selfBuff"): add_buff(u, e.selfBuff, "sk:" + sk.n)
			if e.has("heal"):      # 범용 사기 기술 (진두지휘 · 고함)
				for t in allies:
					if t.alive: _rally(t, e.heal, sk.n) if e.get("rally", false) else heal_morale(t, e.heal, sk.n, u, true)
			if e.has("stance"): u.buffs.append({"stat": "counter", "amt": float(e.stance.amt), "dur": int(e.stance.dur)})
			if e.has("allyBuff"):
				for t in resolve_targets(e.allyBuff.tgt, foes, u, allies): add_buff(t, e.allyBuff, "sk:" + sk.n)
		"int":
			var ts := _targets(e, foes, u, allies)
			hit = ts
			for t in ts:
				if not t.alive: continue
				int_hit(u, t, e.mult, ts.size())
				if e.has("morale"): morale_hit(t, e.morale, sk.n, ts.size(), u)
				if e.has("defDown"): add_buff(t, {"stat": "def", "amt": float(e.defDown.amt), "dur": e.defDown.get("dur", 3)}, "sk:" + sk.n)      # 11/29 방어 감소는 적힌 지속만 (예전엔 판 끝까지 쌓이는 파갑 _cut 이라 1:1 에서 방어가 0 가까이 —— 여몽 괄목상대)
				if e.has("status2"): inflict(u, t, e.status2.k, e.status2.val, int(e.status2.dur))      # 11/27 키트 강화의 두 번째 상태이상 (위 물리 기술과 같다)
				if e.has("status"): inflict(u, t, e.status.k, e.status.val, int(e.status.dur))
				# 11/2 책략 기술의 속도 깎기 (수공 · 혹세의 foeSpd 가 적혀만 있고 쓰이지 않았다)
				if e.has("foeSpd"): add_buff(t, {"stat": "spd", "amt": e.foeSpd.amt, "dur": e.foeSpd.dur}, "sk:" + sk.n)
				if e.has("spd"): add_buff(t, {"stat": "spd", "amt": e.spd.amt, "dur": e.spd.dur}, "sk:" + sk.n)
				if u.caps.has("모사") and rng.randf() < 0.30: inflict(u, t, "confuse", 1, 1)      # 봉인은 혼란으로 합쳤다
			if e.has("heal"):
				for t in allies:
					if t.alive: _rally(t, e.heal, sk.n) if e.get("rally", false) else heal_morale(t, e.heal, sk.n, u, true)
			if e.has("selfBuff"): add_buff(u, e.selfBuff, "sk:" + sk.n)
			if e.has("tHeal"):
				for t in allies:
					if t.alive: heal_troop(t, e.tHeal, sk.n, u)
			if e.has("cleanse"):
				var n: int = e.cleanse
				for t in allies:
					if n <= 0: break
					if t.alive and not t.st.is_empty() and cleanse(t): n -= 1
			if e.has("allyBuff"):
				for t in resolve_targets(e.allyBuff.tgt, foes, u, allies): add_buff(t, e.allyBuff, "sk:" + sk.n)
	return hit


## 일반 기술 발동 조건 —— DB.cond_text 와 같은 문법. '|' 는 또는
func _sk_cond(u: Unit, cond: String, foes: Array, allies: Array) -> bool:
	var lf := foes.filter(func(o): return o.alive)
	var la := allies.filter(func(o): return o.alive)
	for one in cond.split("|"):
		var kv := one.split(":")
		var v: String = kv[1] if kv.size() > 1 else ""
		match kv[0]:
			"always": return true
			"hurt":
				if u.troops / u.max <= float(v): return true
			"ally_hurt":
				if la.any(func(o): return o.troops / o.max <= float(v)): return true
			"foe_hurt":
				if lf.any(func(o): return o.troops / o.max <= float(v)): return true
			"dense":
				if _dense_max(lf) >= int(v): return true
			"front_n":
				if _front_of(lf).size() >= int(v): return true
			"foe_n":
				if lf.size() >= int(v): return true
			"back_n":      # 11/3 적 후열에 v 부대 이상 (후열을 노리는 기술)
				if lf.filter(func(o): return _is_back(o)).size() >= int(v): return true
			"line":
				var lp: int = int(DB.D.LINE[v].pri) if DB.D.LINE.has(v) else 1
				if lf.any(func(o): return (o.line == v) if not _by_distance() else (_is_front(o) if lp <= 2 else _is_back(o))): return true
			"no_st":
				if lf.any(func(o): return not has_st(o, v)): return true
			"ally_st":
				if la.any(func(o): return o.st.any(func(x): return x.k in ["burn", "bleed", "flood", "plague", "confuse", "seal", "break", "mark"])): return true
			"ally_morale":      # 11/23 아군 '평균' 사기 → 사기가 그 아래인 아군이 '하나라도' (평균은 거의 안 떨어져 진두지휘 등 88% 가 한 번도 못 터졌다)
				if la.any(func(o): return o.morale <= float(v)): return true
			"foe_morale":
				if not lf.is_empty() and not la.is_empty():
					var fm: float = lf.reduce(func(s, o): return s + o.morale, 0.0) / lf.size()
					var am: float = la.reduce(func(s, o): return s + o.morale, 0.0) / la.size()
					if fm >= am: return true
	return false


func _do_ult(u: Unit, foes: Array, allies: Array) -> void:
	var ul: Dictionary = u.ult
	u.charges -= 1
	u.gauge = 0.0
	u.ult_n += 1          # 11/7 재사용 체감 —— 이제부터 게이지가 느리게 찬다
	u.ult_tm = _tm
	u.ult_turn = _turn
	_ult_last[u.camp] = act_n
	var cheer := _side_max(u.camp, "ult_rally")      # 고무 —— 아군이 고유기를 쓰면 아군 전원 사기 +
	if cheer > 0:
		for o in units:
			if o.alive and o.camp == u.camp:
				_rally(o, cheer, "고무")
	_in_ult = true
	_ult_by = u
	_ult_taken = {}
	_one = turn_mul
	_long = turn_mul
	var ss := _kv(_foe(u.camp), "ult_block")      # 의성 서성 —— 적의 첫 고유기 한 번은 피해가 없다
	_ult_null = ss != null and int(_kiin_used.get("ult_block:" + ss.camp, 0)) < 2      # 두 번까지
	if _ult_null:
		_kiin_used["ult_block:" + ss.camp] = int(_kiin_used.get("ult_block:" + ss.camp, 0)) + 1
		L("sk", "%s의 장강방벽 —— 고유기를 받아 낸다" % nm(ss), {"fx": "skill", "a": ss.key, "name": "장강방벽", "kind": "phys"})
	var nm_: String = ul.name
	var amp := (tac_hold_amp if _tac(u.camp, 1) == "위기" else crisis_amp) if _crisis(u.camp) else 1.0
	var amp_c := amp * _ult_amp_x      # 11/12 기인이 연 연쇄의 마무리 —— 피해 배율 (평소 1.0 이라 그대로)
	L("sk", "%s %s 『%s』 —— “%s”%s" % [nm(u), "미니 고유기" if ul.get("mini", false) else "고유기", nm_, ul.shout, " (배수진 —— 위력 ×%.1f)" % amp if amp > 1.0 else ""],
		{"fx": "ult", "a": u.key, "name": nm_, "shout": ul.shout, "vfx": ul.vfx, "crisis": amp > 1.0}.merged(_ult_extra).merged({"mini": true} if ul.get("mini", false) else {}).merged(_kit_tag(u, "r")))      # 11/27 키트 장수 —— 칸 r · 강화
	_kt_hits = []
	for comp_ in ul.eff:
		var comp: Dictionary = _amp_comp(comp_, amp_c)
		var ts := _targets(comp, foes, u, allies)
		if _kt != null and u.kit != null and comp.t != "ally":      # 11/27 키트 —— 고유기 강화(r 칸)가 맞은 적을 쓴다
			for t in ts:
				if not _kt_hits.has(t):
					_kt_hits.append(t)
		match comp.t:
			"hit":
				for t in ts:
					if not t.alive: continue
					if comp.kind == "phys":
						phys_hit(u, t, comp.mult, false, comp.get("pierce", 0.0))
					else:
						int_hit(u, t, comp.mult, ts.size())
					if comp.has("exec") and t.alive and t.troops > 0 and t.troops / t.max <= comp.exec:
						rout(t, "고유기에 짓밟혔다")
					if comp.has("morale") and t.alive:
						morale_hit(t, comp.morale, nm_, ts.size(), u)
					if comp.has("status2") and t.alive:      # 11/27 키트 강화가 덧붙인 두 번째 상태이상 —— 먼저 건다 (한도 2 에 걸리면 고유기 본래 상태가 남게)
						inflict(u, t, comp.status2.k, comp.status2.val, int(comp.status2.dur))
					if comp.has("status") and t.alive:
						inflict(u, t, comp.status.k, comp.status.val, int(comp.status.dur))
			"ally":
				for t in ts:
					if not t.alive: continue
					if comp.has("heal"):
						heal_troop(t, comp.heal, nm_, u)
					if comp.has("morale"):
						heal_morale(t, comp.morale, nm_, u)
					if comp.has("buff"):
						add_buff(t, comp.buff)
					if comp.has("cleanse"):
						for i in int(comp.cleanse):
							if not cleanse(t): break
			"foe":
				for t in ts:
					if not t.alive: continue
					if comp.has("morale"):
						morale_hit(t, comp.morale, nm_, ts.size(), u)
					if comp.has("buff"):
						add_buff(t, comp.buff)
					if comp.has("status2"):
						inflict(u, t, comp.status2.k, comp.status2.val, int(comp.status2.dur))
					if comp.has("status"):
						inflict(u, t, comp.status.k, comp.status.val, int(comp.status.dur))
	_in_ult = false
	_ult_by = null
	_ult_null = false
	_one = 1.0
	_long = 1.0


## 단체 특기 —— 전투 시작에 한 번. 같은 이름은 둘까지 겹친다 (센 것 하나 + 두 번째는 절반).
func _apply_group_passives() -> void:
	var got := {}             # 유닛 -> {특기 이름: [배율, …]}
	var owner := {}           # [진영, 이름] -> 가장 센 주인 (기록용)
	for u in units:
		var ps = DB.passives_of(u.c.id)
		if ps == null:
			continue
		for g in ps.groups:
			if _trait_on(g, u.camp):
				if u.kit != null and u.kit_pm != 1.0 and g.name == u.kit_p:      # 11/27 키트 장수의 고유 특기 단체 효과 —— 배율(바탕 × 각성)을 입힌 사본으로 (캐시는 그대로)
					var g2: Dictionary = g.duplicate()
					g2["scale"] = float(g.scale) * u.kit_pm
					g2["fscale"] = float(g.get("fscale", g.scale)) * u.kit_pm
					_group_from(u, g2, got, owner)
				else:
					_group_from(u, g, got, owner)
	_finish_groups(got, owner)


func _group_from(u: Unit, g: Dictionary, got: Dictionary, owner: Dictionary) -> void:
	var n := 0
	for t in units:
		if _scope_hits(g.scope, u, t):
			if not got.has(t):
				got[t] = {}
			if not got[t].has(g.name):
				got[t][g.name] = []
			got[t][g.name].append([g.scale, float(g.get("fscale", g.scale))])      # 11/22 [세기, 고정값 키 세기]
			n += 1
	var ok: String = u.camp + g.name
	if not owner.has(ok) or g.scale > owner[ok][1]:
		owner[ok] = [u, g.scale, n, g]


func _finish_groups(got: Dictionary, owner: Dictionary) -> void:
	for t in got:
		for nm_ in got[t]:
			var sc: Array = got[t][nm_]
			sc.sort_custom(func(a, b): return a[0] > b[0])
			var total: float = sc[0][0] + (sc[1][0] * 0.5 if sc.size() > 1 else 0.0)
			var ftotal: float = sc[0][1] + (sc[1][1] * 0.5 if sc.size() > 1 else 0.0)
			var base: Dictionary = DB.group_def(nm_).m
			for k in base:
				t.m[k] = t.m.get(k, 0.0) + base[k] * (1.0 if k == "burn_dur" else (ftotal if k in DB.GROUP_FLAT else total))
	var p_said := {}      # 11/27 고유 특기(칸 P) 알림을 이미 낸 키트 장수
	for ok in owner:
		var o: Array = owner[ok]
		var cm: Dictionary = DB.group_def(o[3].name).get("cmd", {}) if cmd_links else {}
		for k in cm:
			cmdm[o[0].camp][k] = maxf(cmdm[o[0].camp].get(k, 0.0), cm[k] * o[1])
		var px := {}
		if o[0].kit != null and o[0].kit_p == o[3].name:      # 키트 장수의 고유 특기 —— 이 알림이 칸 P 알림을 겸한다
			px = _kit_tag(o[0], "p")
			p_said[o[0]] = true
		L("sk", "%s의 단체 특기 『%s』 — %s" % [nm(o[0]), o[3].name, o[3].d],
			{"fx": "passive", "a": o[0].key, "name": o[3].name, "n": o[2]}.merged(px))
	# 11/27 장수 키트 —— 고유 특기(칸 P)는 개전 때 키트 장수마다 한 번 알린다. 단체 효과가 없는 고유 특기(여포 · 감녕 · 사마의)와
	# 같은 이름의 더 센 주인이 따로 있는 경우는 위 알림이 없어 여기서 낸다 (n = 단체 효과를 받은 부대 수 —— 단체 효과가 없으면 0)
	for u in units:
		if u.kit != null and u.kit_p != "" and not p_said.has(u):
			var pn := 0
			var ups = DB.passives_of(u.c.id)
			if ups != null:
				for g in ups.groups:
					if g.name == u.kit_p and _trait_on(g, u.camp):
						for t in units:
							if _scope_hits(g.scope, u, t):
								pn += 1
			L("sk", "%s의 고유 특기 『%s』 — %s" % [nm(u), u.kit_p, str(DB.PSV.traits[u.kit_p].get("d", ""))],
				{"fx": "passive", "a": u.key, "name": u.kit_p, "n": pn}.merged(_kit_tag(u, "p")))
	# 병력·사기는 시작 값에 바로 반영한다
	_cmd_setup()
	for u in units:
		if mv(u, "troop") > 0:
			u.max = roundf(u.max * (1.0 + mv(u, "troop")))
			u.troops = u.max
		u.morale = clampf(u.morale + mv(u, "morale"), 0, MORALE_MAX)
		morale_loss(u, mv(u, "foe_morale"), _side_top(_foe(u.camp)), false)      # 11/28 개전 특기(적 시작 사기 −)도 등급 저항 · 받는 사기 피해 − 를 거친다 (상한 밖)
		u.morale = clampf(u.morale, 0, MORALE_MAX)


func _scope_hits(scope: String, u: Unit, t: Unit) -> bool:
	if scope == "foe":
		return t.camp != u.camp
	if t.camp != u.camp:
		return false
	if scope == "all":
		return true
	if scope == "fac":
		return t.c.fac == u.c.fac
	if scope.begins_with("tag:"):
		return t.c.tag == scope.substr(4)
	if scope.begins_with("line:"):
		return scope.substr(5).split(",").has(t.line)
	return false



# ───────── 전투 중 개입 ─────────

func _stat(d: Unit, loss: float) -> void:
	stats.dmg += loss
	d.taken += loss
	if _sk_on:
		stats.sk_dmg += loss
	if _in_ult:
		stats.ult_dmg += loss
		stats.ult_hits += 1
		if _buff_sum(d, "uguard") > 0:
			stats.blocked += 1


func _charge(d: Unit, a: Unit, loss: float) -> void:
	if a.countering and not counter_charge:
		return
	_gain(d, GAUGE_HIT * loss / d.max * _tw(d, "hit") + (GAUGE_HIT_FLAT if loss > 0.0 else 0.0))
	_gain(a, GAUGE_DEAL / gauge_div() * _tw(a, "deal"))
	if temper_enabled:      # 11/7 수호 · 분노 —— 아군이 병력을 잃으면 함께 찬다
		for o in units:
			if o != d and o.alive and o.camp == d.camp and o.temper != "":
				var w := _tw(o, "ally")
				if w > 0.0:
					_gain(o, GAUGE_HIT * loss / d.max * w)


## 고유기 게이지가 차는 속도의 나눗수 —— 11/3: 신화 전투(turn_mul 9.8)는 게이지가 판이 끝날 때쯤에야 차서 고유기가 부대당 0.15번뿐이었다.
## 턴 배율이 GAUGE_DIV_MAX 를 넘는 등급은 거기서 멈춘다
const GAUGE_DIV_MAX := 4.5

func gauge_div() -> float:
	return minf(turn_mul, GAUGE_DIV_MAX)


func _buff_sum(u: Unit, stat: String) -> float:
	var s := 0.0
	for b in u.buffs:
		if b.stat == stat:
			s += b.amt
	return s


func can_ult(u: Unit) -> bool:
	return ults_enabled and u.alive and u.ult != null and u.charges > 0 and u.gauge >= 100.0 \
		and not has_st(u, "seal") and act_n - _ult_last[u.camp] >= ULT_SIDE_GAP * turn_mul and _reult_ok(u)


## 행동 사이 —— 이번 행동 번호에 걸린 입력을 처리하고, 영리한 AI 가 판단한다
func _between() -> void:
	_bdone = act_n
	# 양쪽 AI 는 이번 판단 직전의 같은 상황을 보고 동시에 정한다. 예전엔 A 가 먼저 군령을 내리면 B 가 그걸 보고
	# 같은 순간에 방진으로 받아쳐 B 쪽이 늘 유리했다 (영리 대 영리, 덱을 바꿔 붙여도 A 승률 40% 안팎).
	# 사람(A)의 입력도 이 뒤에 처리되므로 AI 가 사람의 군령을 보고 맞대응하지 못한다.
	var seen := {}
	for cp in ["A", "B"]:
		seen[cp] = {"charging": _side_has(_foe(cp), "atk"), "threat": _ult_threat(cp)}
	for inp in inputs:
		if int(inp[0]) == act_n:
			_apply_input(inp)
	for cp in _camp_order():      # 11/19 고유기 선수 —— 늘 A 가 먼저 정하면 전역 간격 때문에 A 가 유리하다 (RtBattle._camp_order)
		if policy[cp] == "smart":
			_smart(cp, "영리", "영리", seen[cp])
		elif str(policy[cp]).begins_with("tac:"):
			var tp: PackedStringArray = str(policy[cp]).split(":")
			_smart(cp, tp[1], tp[2], seen[cp])
		elif policy[cp] == "auto":
			for u in units:
				if u.camp == cp and can_ult(u):
					_interrupt_ult(u)
					break
			if pts[cp] >= CMD_COST:
				_command(cp, "돌격")


## 양쪽 AI 가 고유기 · 군령을 정하는 순서 —— 턴 엔진은 예전대로 A · B. 실시간 엔진이 덮어쓴다
func _camp_order() -> Array:
	return ["A", "B"]


## 11/29 거울전 치우침 —— 한 틱 안에서 부대 · 진영을 차례로 처리하는 곳(정산의 지속 피해 · 패주 굴림 · 무너짐, 패업 · 기인 틱)의 순서.
## 턴 엔진은 예전대로 units 순서 · A 먼저. 실시간 엔진(RtBattle)이 틱마다 먼저 하는 진영을 바꾼 순서로 덮어쓴다 (_tick_units · fair_order)
func _tick_units() -> Array:
	return units


func _tick_camps() -> Array:
	return ["A", "B"]


func _apply_input(inp: Array) -> void:
	var cp: String = inp[1]
	match inp[2]:
		"ult":
			for u in units:
				if u.key == inp[3] and u.camp == cp:
					if can_ult(u):
						_interrupt_ult(u)
						applied.append(inp)
					else:
						rejected.append([inp, "alive=%s ult=%s charges=%d gauge=%.1f seal=%s gap=%d" % [u.alive, u.ult != null, u.charges, u.gauge, has_st(u, "seal"), act_n - _ult_last[cp]]])
		"cmd":
			if pts[cp] >= CMD_COST and CMDS.has(inp[3]):
				_command(cp, inp[3])
				applied.append(inp)
		"policy":
			policy[cp] = inp[3]
			applied.append(inp)


func _interrupt_ult(u: Unit) -> void:
	_ai += 1
	_ph = "act"
	_who = u.key
	var foes := units.filter(func(o): return o.camp != u.camp)
	var allies := units.filter(func(o): return o.camp == u.camp)
	_do_ult(u, foes, allies)
	check_rout()


func _command(cp: String, name_: String) -> void:
	if not cmd_on:
		return
	pts[cp] -= CMD_COST
	_ai += 1
	_ph = "act"
	_who = ""
	var c: Dictionary = CMDS[name_]
	L("sk", "%s 진영 군령 『%s』 —— %s" % ["아군" if cp == "A" else "적", name_, c.d],
		{"fx": "cmd", "camp": cp, "name": name_})
	for u in units:
		if not u.alive or u.camp != cp:
			continue
		for b in c.buffs:
			u.buffs.append({"stat": b.stat, "amt": _cmd_amt(cp, name_, b), "dur": roundi(CMD_TURNS * turn_mul)})
		if c.has("morale"):
			_one = turn_mul
			heal_morale(u, c.morale * (1.0 + cmdm[cp].get("rally", 0.0)), name_, null)
			_one = 1.0


## 특기가 세게 해 주는 군령 수치 —— 맹진은 돌격의 공격, 창진은 방진의 피해 감소, 군주는 재정비
func _cmd_amt(cp: String, name_: String, b: Dictionary) -> float:
	var up := 0.0
	if name_ == "돌격" and b.stat == "atk":
		up = cmdm[cp].get("assault", 0.0)
	elif name_ == "방진" and b.stat == "guard":
		up = cmdm[cp].get("phalanx", 0.0)
	elif name_ == "재정비" and b.stat == "calm":
		return minf(0.9, b.amt * (1.0 + cmdm[cp].get("rally", 0.0)))
	return b.amt * (1.0 + up)


## 영리한 AI —— 고유기는 값어치가 있을 때, 군령은 상대를 보고 고른다
func _smart(cp: String, ult_t: String, cmd_t: String, seen: Dictionary) -> void:
	# 기본은 자동과 같다 (충전되면 쓰고, 포인트는 돌격). 다른 점:
	#  ① 적이 돌격 중이면 방진으로 받는다 —— 적의 공격 상승은 막고, 방어가 내려간 적을 친다
	#  ② 적 광역 고유기가 터지기 직전이면 방진
	#  ③ 회복·격려형 고유기는 아군이 꺾일 때까지 아껴 둔다
	var threat: float = seen.threat
	var foe_charging: bool = seen.charging
	if cmd_t != "공세" and pts[cp] >= CMD_COST and not _side_has(cp, "uguard") and (foe_charging or threat >= 75.0):
		_command(cp, "방진")
	# 11/6 사용자 #14 "책사 고유기가 거의 안 터진다": units 순서(선봉부터)에서 첫 번째 가능한 부대를 쓰고 끝내 뒷줄 책사는 늘 밀렸다
	# → 게이지가 먼저 찬 부대부터, 같으면 등급이 높은 부대
	var ready := []
	for u in units:
		if u.camp == cp and u.gauge >= 100.0 and can_ult(u) and _ult_ok(u, ult_t):      # 11/19 성능: 게이지가 안 찼으면 묻지 않는다 (can_ult 도 같은 답 —— 행동마다 부대 수만큼 불렸다)
			ready.append(u)
	if not ready.is_empty():
		ready.sort_custom(func(x, y):
			var stx := _ult_starved(x)      # 11/22 오래 굶은 장수 먼저 (오래 기다린 순)
			if stx != _ult_starved(y):
				return stx
			if stx and _ult_open_t(x) != _ult_open_t(y):
				return _ult_open_t(x) < _ult_open_t(y)
			if support_first:      # 11/11 기 충전 수정 1: 지원형(전부 아군 대상) 고유기가 먼저 —— 늘 뒤로 밀려 0번 쓰던 유비
				var sx := _ult_support(x)
				if sx != _ult_support(y):
					return sx
			if ult_danger > 0.0:      # 11/19 곧 쓰러질 장수 먼저 —— 기 찬 순서만 보면 늦게 차고 먼저 쓰러지는 전열(맹장)이 늘 밀려 못 썼다
				var dx: bool = x.troops / x.max < ult_danger
				if dx != (y.troops / y.max < ult_danger):
					return dx
			if x.ult_ready_t != y.ult_ready_t:
				return (x.ult_ready_t if x.ult_ready_t >= 0.0 else 1e9) < (y.ult_ready_t if y.ult_ready_t >= 0.0 else 1e9)
			return x.c.tier > y.c.tier)
		_interrupt_ult(ready[0])
	if pts[cp] < CMD_COST:
		return
	match cmd_t:
		"공세":
			_command(cp, "돌격")
		"수비":
			# 돌격은 하지 않는다. 사기가 꺾이면 재정비, 포인트가 넘치면 방진을 미리 친다
			if _avg_morale(cp) < 60.0:
				_command(cp, "재정비")
			elif pts[cp] >= PTS_MAX and not _side_has(cp, "guard"):
				_command(cp, "방진")
		_:
			if not foe_charging and threat < 50.0:
				_command(cp, "돌격")


## 작전 정책의 한 부분 —— tac:<고유기>:<군령> 에서 i 번째 (아니면 "")
func _tac(cp: String, i: int) -> String:
	var p := str(policy.get(cp, ""))
	return p.split(":")[i] if p.begins_with("tac:") else ""


func _ult_ok(u: Unit, ult_t: String) -> bool:
	if not _temper_ok(u):
		return false
	match ult_t:
		"즉시":
			return true
		"위기":
			return _crisis(u.camp) or u.troops / u.max < 0.4      # 쓰지도 못하고 쓰러지지 않게
	return _ult_worth(u)


## 덱 연쇄 한 번 —— 세고, 고비(CHAIN_MARKS)마다 사건을 남긴다 (화면이 크게 알린다)
func _chain(cp: String, name_: String, key := "") -> void:
	var n: int = chains[cp].get(name_, 0) + 1
	chains[cp][name_] = n
	if n in CHAIN_MARKS:
		L("sk", "%s 진영 연쇄 『%s』 ×%d" % ["아군" if cp == "A" else "적", name_, n], {"fx": "chain", "camp": cp, "name": name_, "n": n, "a": key})


## 위기 —— 아군이 꺾였는가. 이때 쓴 고유기는 crisis_amp 배 (배수진)
func _crisis(cp: String) -> bool:
	var mine := units.filter(func(o): return o.alive and o.camp == cp)
	var hurt := 0.0
	for o in mine:
		hurt += 1.0 - o.troops / o.max
	return hurt / maxf(1, mine.size()) > CRISIS_LOSS or mine.size() <= CRISIS_UNITS


func _amp_comp(comp: Dictionary, amp: float) -> Dictionary:
	if amp == 1.0:
		return comp
	var c := comp.duplicate()
	if c.t == "hit":
		c.mult = c.mult * amp
	elif c.t == "ally":
		for k in ["heal", "morale"]:
			if c.has(k):
				c[k] = c[k] * amp
	return c


## 방진의 피해 감소 —— 돌격 중인 공격자는 그 일부를 무시한다
func _guard(a: Unit, d: Unit) -> float:
	return _buff_sum(d, "guard") * (1.0 - (breach if _buff_sum(a, "breach") > 0 else 0.0))


func _avg_morale(cp: String) -> float:
	var n := 0
	var m := 0.0
	for o in units:
		if o.alive and o.camp == cp:
			m += o.morale
			n += 1
	return m / maxf(1, n)


func _foe(cp: String) -> String:
	return "B" if cp == "A" else "A"


## 적 진영에서 가장 많이 찬 광역 고유기 게이지
func _ult_threat(cp: String) -> float:
	var g := 0.0
	for u in units:
		if u.camp != cp and u.alive and u.ult != null and u.charges > 0 and _ult_wide(u):
			g = maxf(g, u.gauge)
	return g


func _foe_has_ult(cp: String) -> bool:
	for u in units:
		if u.camp != cp and u.alive and u.ult != null and u.charges > 0:
			return true
	return false


func _side_has(cp: String, stat: String) -> bool:
	for u in units:
		if u.camp == cp and u.alive and _buff_sum(u, stat) > 0:
			return true
	return false


func _ult_wide(u: Unit) -> bool:
	for comp in u.ult.eff:
		if comp.t == "hit" and (comp.tgt in ["all", "front3", "denseLine"] or str(comp.tgt).begins_with("line:")):
			return true
	return false


func _ult_phys(u: Unit) -> bool:
	for comp in u.ult.eff:
		if comp.t == "hit" and comp.kind == "phys":
			return true
	return false


## 11/7 기질 —— 고유기 데이터의 "temper" 가 있으면 그것, 없으면 규칙: 아군 회복 · 강화만 하면 수호, 책략계 병종이면 지략,
## 궁병 · 도적은 저격, 타격 없이 적 상태이상만 걸면 지략, 그 밖은 맹장
func temper_of(u: Unit) -> String:
	if u.ult == null:
		return ""
	return temper_name(u.c, u.ult)


## 카드 · 고유기 데이터만으로 기질 이름 (화면도 쓴다 —— 디테일창)
static func temper_name(c: Dictionary, ult: Dictionary) -> String:
	var t := str(ult.get("temper", ""))
	if TEMPER.has(t):
		return t
	var ally_only := true
	var foe_status := false
	var hit := false
	for comp in ult.eff:
		if comp.t == "hit":
			hit = true
			ally_only = false
		elif comp.t == "foe":
			ally_only = false
			if comp.has("status"):
				foe_status = true
	if ally_only:
		return "수호"
	if is_caster(c):
		return "지략"
	if c.tag == "궁병" or c.tag == "도적":
		return "저격"
	if foe_status and not hit:
		return "지략"
	return "맹장"


## 기질 한 줄 설명 (디테일창 · 카드)
const TEMPER_DESC := {
	"맹장": "때릴수록 기가 빨리 찬다. 적과 맞닿으면 쓴다",
	"수호": "맞거나 아군이 다칠수록 기가 찬다. 아군이 다쳤을 때 쓴다",
	"지략": "가만히 있어도 기가 꾸준히 찬다. 상태이상을 걸면 더 찬다. 고유기로 맞힐 적이 둘 이상이면 쓴다",
	"저격": "때리고 적을 무너뜨릴수록 기가 찬다. 약해진 적이 사거리 안이면 쓴다",
	"분노": "맞거나 아군이 무너질수록 기가 빨리 찬다. 아군이 무너지거나 병력 70% 아래면 쓴다",
}


## 기질 가중치 —— 기질이 없거나(고유기 없음) 꺼져 있으면 배율 1 · 덧셈 0
func _tw(u: Unit, key: String) -> float:
	if not temper_enabled or u.temper == "" or not TEMPER.has(u.temper):
		return 1.0 if key in ["act", "deal", "hit", "wait"] else 0.0
	return float(TEMPER[u.temper][key])


func _gauge_add(u: Unit, v: float) -> void:
	if v > 0.0 and u.alive and u.ult != null and u.charges > 0:
		_gain(u, v)


## 게이지 더하기 —— 11/7 재사용 체감: n번 쓴 장수는 reult_decay^n 배로 느리게 찬다
func _gain(u: Unit, v: float) -> void:
	if v <= 0.0:
		return
	if not _gain_up.is_empty() and _gain_up.has(u) and _gain_up[u].any(func(o): return o.alive):      # 11/12 같은 인연 초월이 살아 있으면 기가 빨리 찬다
		v *= inyeon_up_gain
	if u.ult != null:
		v *= float(u.ult.get("gauge_mul", 1.0))      # 11/27 키트 장수는 기가 느리게 찬다 (Kit.ult_gauge)
	u.gauge = minf(100.0, u.gauge + v * (pow(reult_decay, u.ult_n) if u.ult_n > 0 else 1.0))      # n번 쓴 장수는 reult_decay^n 배로 (쓸수록 어렵게)


## 고유기 한 방 상한 (11/7 2차) —— 이번 고유기에 이 부대가 잃는 병력은 최대 병력 × ult_cap[쓴 장수 등급] 까지.
## 사람이 누른 고유기 · AI 고유기 모두 _do_ult 를 지나므로 같다. 고유기 중 받은 반격(쓴 장수가 잃는 병력)에도 같은 상한
func _ult_clamp(d: Unit, loss: float) -> float:
	var cap := ult_cap_for(int(_ult_by.c.tier), bool(_ult_by.ult.get("mini", false)), float(_ult_by.ult.get("cap_bonus", 0.0)))
	if cap <= 0.0:
		return loss
	var got: float = _ult_taken.get(d, 0.0)
	var out := clampf(cap * d.max - got, 0.0, loss)
	if not _ult_grp.is_empty() and inyeon_cap_mul > 0.0:      # 합동 고유기 —— 한 부대가 합동 전체에서 받는 몫의 상한
		var gc := 0.0
		for m in _ult_grp.members:
			gc = maxf(gc, ult_cap_for(int(m.c.tier), bool(m.ult.get("mini", false)), float(m.ult.get("cap_bonus", 0.0))))
		var cm := float(inyeon_cap_n.get(int(_ult_grp.get("n0", 0)), inyeon_cap_mul))
		if _ult_grp.has("cap_mul"):      # 11/12 기인이 연 연쇄는 더 높게 (인원별 배수에 같은 비율로)
			cm *= float(_ult_grp.cap_mul) / inyeon_cap_mul
		gc *= cm
		var gg: float = _ult_grp.taken.get(d, 0.0)
		var o2 := clampf(gc * d.max - gg, 0.0, out)
		if o2 < out:
			stats["inyeon_capped"] = int(stats.get("inyeon_capped", 0)) + 1
		out = o2
		_ult_grp.taken[d] = gg + out
	_ult_taken[d] = got + out
	if out < loss:
		stats["ult_capped"] = int(stats.get("ult_capped", 0)) + 1
	return out


## 다시 쓸 수 있는가 —— 턴 엔진: 쓴 지 3턴 (RtBattle 은 대기 시간 × reult_wait 초로 덮어쓴다)
func _reult_ok(u: Unit) -> bool:
	return u.ult_n == 0 or _turn - u.ult_turn >= 3


## 기질 발동 조건 (영리 AI · 자동 판단에만 —— 사람이 직접 누르는 것은 그대로). TEMPER_FREE 가 지나면 조건 없이
func _temper_ok(u: Unit) -> bool:
	if not temper_enabled or u.temper == "" or _ult_free_now() or _ult_starved(u):
		return true
	var foes := units.filter(func(o): return o.alive and o.camp != u.camp)
	var mine := units.filter(func(o): return o.alive and o.camp == u.camp)
	match u.temper:
		"맹장":
			return _touching_foe(u)
		"수호":
			var hurt := 0.0
			for o in mine:
				hurt += 1.0 - o.troops / o.max
			return hurt / maxf(1, mine.size()) > 0.10 or _crisis(u.camp)
		"지략":
			return _ult_reach_n(u, foes) >= 2 or foes.size() <= 3
		"저격":
			return _foe_low_in_reach(u, foes)
		"분노":
			return u.troops / u.max < 0.7 or units.any(func(o): return o.camp == u.camp and not o.alive)
	return true


## 기질 조건이 풀리는 때 —— 실시간 엔진은 TEMPER_FREE 초 (RtBattle 이 덮어쓴다), 턴 엔진은 6턴
func _ult_free_now() -> bool:
	return _turn > 6


## 맞닿은 적이 있는가 —— 턴 엔진은 자리가 없어 늘 참 (RtBattle 이 덮어쓴다)
func _touching_foe(_u: Unit) -> bool:
	return true


## 병력 60% 아래인 적이 사거리 안에 있는가 (RtBattle 이 사거리로 덮어쓴다)
func _foe_low_in_reach(_u: Unit, foes: Array) -> bool:
	return foes.any(func(o): return o.troops / o.max < 0.7)


## 11/11 기 충전 수정 —— 지원형(아군만 대상) 고유기는 아군이 이만큼(평균) 다쳐야 값어치가 있다고 본다 (예전 0.3)
static var support_hurt := 0.18
static var support_first := true
var tier_avg := 0.0       # 11/19 이 전투의 평균 등급 (고유기 간격 등급 배율용)
static var ult_danger := 0.7      # 11/19 병력이 이 비율 아래인 장수는 고유기 줄 앞으로 (0 이면 예전 —— 기 찬 순서만)
## 11/22 굶주림 보장 —— 기가 찼고 대기도 끝났는데 이 초 넘게 못 쓴 장수는 기질 조건을 보지 않고 고유기 줄 맨 앞 (오래 기다린 순).
## 사용자: 도적끼리 맞물리면(감녕 vs 장연) 서로 고유기를 못 쓴다 → 저격 기질(사거리 안 병력 70% 아래 적)이 맞물린 성한 도적끼리는 안 서고,
## 줄 순서가 다친 장수 · 지원형 먼저라 숨어서 성한 감녕은 22초(TEMPER_FREE) 뒤에도 늘 밀려 끝내 못 썼다. 0 이면 끈다
static var ult_starve := 3.0      # 11/30 6 → 3 (판 길이 15~20초)


func _ult_open_t(u: Unit) -> float:
	var w := float(u.ult.get("wait", 14.0)) * _tw(u, "wait")
	var t := maxf(u.ult_ready_t, w)
	if u.ult_n > 0:
		t = maxf(t, u.ult_tm + w * float(reult_temper.get(u.temper, reult_wait)))
	return t


func _ult_starved(u: Unit) -> bool:
	if ult_starve <= 0.0 or u.ult == null or u.ult_ready_t < 0.0 or u.gauge < 100.0:
		return false
	return _tm - _ult_open_t(u) >= ult_starve


func _ult_support(u: Unit) -> bool:
	if u.ult == null:
		return false
	for comp in u.ult.eff:
		if comp.t != "ally":
			return false
	return true


func _ult_worth(u: Unit) -> bool:
	var mine := units.filter(func(o): return o.alive and o.camp == u.camp)
	var foes := units.filter(func(o): return o.alive and o.camp != u.camp)
	if foes.is_empty() or mine.is_empty():
		return false
	var hurt := 0.0
	var low_morale := 0.0
	for o in mine:
		hurt += 1.0 - o.troops / o.max
		low_morale += 1.0 if o.morale < 60 else 0.0
	hurt /= mine.size()
	var support := true
	var wide := false
	for comp in u.ult.eff:
		if comp.t != "ally":
			support = false
		if comp.has("tgt") and comp.tgt in ["all", "front3", "denseLine"] or str(comp.get("tgt", "")).begins_with("line:"):
			wide = true
	if support:
		return hurt > support_hurt or low_morale >= mine.size() * 0.3      # 아군이 꺾였을 때 아껴 둔 회복·격려 (11/11 기 충전 수정: 0.3 · 40% → support_hurt · 30% —— 유비가 다 차고도 안 터졌다)
	if wide:      # 11/6 사용자 #14 "책사 고유기가 거의 안 터진다": '적 4부대 이상' 이라 게이지가 찰 무렵엔 영영 못 썼다 → 맞힐 수 있는 적 2 이상이거나 적이 3 이하로 줄었으면
		return _ult_reach_n(u, foes) >= 2 or foes.size() <= 3
	return true                                                    # 단일 대상은 바로


## 광역 고유기가 지금 맞힐 수 있는 적 수 —— 턴 엔진은 자리가 없어 전부, 실시간 엔진은 사거리 안만 (RtBattle 이 덮어쓴다)
func _ult_reach_n(_u: Unit, foes: Array) -> int:
	return foes.size()


func _pick_cmd(cp: String) -> String:
	var mine := units.filter(func(o): return o.alive and o.camp == cp)
	var foes := units.filter(func(o): return o.alive and o.camp != cp)
	if mine.is_empty() or foes.is_empty():
		return ""
	var morale := 0.0
	var phys := 0
	for o in mine:
		morale += o.morale
		if DB.PHYS_TAGS.has(o.c.tag):
			phys += 1
	morale /= mine.size()
	var foe_melee := 0
	for o in foes:
		if o.c.tag in ["창병", "기병", "도적"]:
			foe_melee += 1
	var foe_int := foes.size() - foe_melee
	if morale < 55:
		return "재정비"                     # 사기가 꺾였으면 무너지기 전에 추스른다
	if foe_melee * 3 >= foes.size() * 2:
		return "방진"                       # 근접이 몰려오면 버틴다
	if foe_int * 3 >= foes.size() * 2 and morale < 80:
		return "재정비"                     # 책략으로 사기를 깎는 상대
	return "돌격"
