class_name BattleView
extends Control
## 실시간 3D 전장 —— 판정은 Battle(턴제 엔진)이 끝낸다. 그리기는 War3D 가 맡는다.
## 판정은 Battle(턴제 엔진)이 끝낸다. 이 화면은 그 결과를 시간축에 다시 깔아
## 행동들이 겹쳐 흐르게 재생한다. 근접 부대는 실제로 달려가 맞붙고, 궁병은 화살을 날리고,
## 지략 계열은 불·물·혼란을 퍼뜨린다. 병력이 줄면 병사 인형이 쓰러진다.
##
## 시간 배치: 입장 OPEN 초 → 행동 하나마다 STEP 초씩 어긋나게 시작 → 턴 끝 정산.
## 근접 행동은 부대가 상대에 닿을 때까지 결과 적용을 미룬다. 병력은 이벤트별 증감(델타)으로
## 적용하므로 행동끼리 순서가 뒤섞여도 최종 병력은 엔진과 같다.
##
## 피해 흘려 넣기: 이벤트가 오면 목표 병력(cur)만 바꾸고, 화면 병력(shown)은 그 부대가
## 다음에 피해를 받을 때까지(0.8~3.5초) 꾸준히 따라간다. 그래서 맞붙어 있는 동안 병사가
## 한 명씩 계속 쓰러진다. 병력이 다해 무너지는 패주는 남은 병사가 다 쓰러진 뒤에 표시한다.
## 다음 이벤트가 오기 전에 따라잡으므로 최종 값은 엔진과 같다 (_finish 에서 확인한다).
##
## 화면(휴대폰 세로): 위 띠(제목 · 배속 · [한마디] · [결과로] · ⋯ 메뉴) / 전장 / 아래 독(아군 장수 카드 격자).
## ⋯ 메뉴는 오른쪽에서 열린다 —— 진행(배속 · 결과로 건너뛰기) · 전투 기록 (11/9 정리).
## 온라인 재생(locked)은 서버 결과를 그대로 재생한다 —— 11/10 사용자: 멀티플레이에서 전투 스킵은 없다 ('결과로' 버튼은 숨기고 skip() 도 막는다).
## 한마디(say_cb): 온라인이면 위 띠에 [한마디] 가 보이고, 받은 한마디는 전장 왼쪽 위에 작은 줄로 잠시 뜬다 (say_line).
## 3D 는 화면 실제 해상도(× 품질 배율)로 그린다 —— 논리 크기로 그리면 휴대폰에서 흐리다.

const LEVELS := [["초반 · 1일차", 60], ["중반 · 4일차", 300], ["후반 · 6일차", 700], ["신화전", -1]]
const OPEN := 2.2
const OPEN_RT := 0.8        # 실시간 엔진 —— 엔진 0초가 화면 이 시각. 이후는 엔진 시각 그대로 (1배속 = 실제 시간)
const STEP := 0.6
const MELEE_WAIT := 6.0
const PVP_LEN := 52.0       # 대전·토너먼트 목표 길이(초, 1배속) —— 행동 간격을 벌려 맞춘다. 끝맺음까지 50~60초
# 11/21 사용자: "모든 전투 배속은 1로 함. 멀티에서는 1배속 외에 존재하지 않음. 싱글에서는 1, 1.25, 1.5 존재, 기본값 1."
const DEFAULT_SPEED := 1.0  # 모든 전투(혼자 하기 토벌 · 대전, 온라인)의 시작 배속
const ONLINE_SPEED := 1.0   # 온라인 재생은 1배속 하나만 —— 배속 단추 · 일시정지는 숨긴다 (토벌도 같다)
var pace := 1.0             # 행동 간격 배율 (STEP · 턴 끝 정산에 곱한다)
var target_len := 0.0       # 0 이면 늘리지 않는다

var stage: Control          # 전장 영역
var port: SubViewport
var field: War3D
var hud: Hud
var cards_bar: AutoGrid
var log_box: RichTextLabel
var title_label: Label
var level_pick: OptionButton
var speed_btns := []
var _speed_seg: Control = null       # 위 띠의 배속 묶음 (온라인 재생에서는 숨김)
var _speed_row_menu: Control = null  # ⋯ 메뉴의 배속 줄 (온라인 재생에서는 숨김)

var res: Dictionary
var rng := RandomNumberGenerator.new()
var speed := 1.0
## 11/21 온라인 관전 —— 이 전투 시각까지는 빨리 감는다 (다른 사람이 지금 보고 있는 지점 근처부터 보게). 화면 연출만, 결과는 서버 것 그대로
var ff_until := 0.0
const FF_SPD := 8.0
var speed_sec := {}       # 배속마다 본 실제 초 (플레이 기록 —— PlayLog)
var clock := 0.0
var running := false
var finished := false
var finish_t := -1.0

var groups := []            # 행동 묶음
var group_of := []          # 이벤트 번호 -> 그 이벤트가 속한 행동 묶음 (치명타 판정에 쓴다)
var gi := 0
var _ahead := {}            # 11/26 기다리는 고유기 묶음을 앞질러 먼저 시작한 묶음 번호 (gi 보다 뒤) —— gi 가 따라오면 지운다
var pending := []           # 상대에 닿기를 기다리는 근접 행동
var due := []               # [시각, 이벤트 번호]
var changes := []           # 이벤트별 [[유닛 번호, 병력 증감, 사기 증감], …]
var cur := []               # 유닛별 [병력, 사기] —— 지금까지 적용한 값
var idx_of := {}            # key -> 유닛 번호
var plans := {}             # key -> [[시각, 상대 key], …] —— 부대가 미리 달려갈 상대 순서
var shown := []             # 유닛별 [병력, 사기] —— 화면에 보이는 값. cur 를 향해 흘러간다
var drain := []             # 유닛별 [병력 초당 변화량, 사기 초당 변화량]
var src := []               # 유닛별 마지막 공격자 key (쓰러지는 병사를 고르는 데 쓴다)
var loss_times := []        # 유닛별 병력 손실이 예정된 행동 시각 (정렬)
var rout_wait := {}         # 유닛 번호 -> 빠른 고유기 여부. 병력이 다 흘러간 뒤 무너뜨린다.
var fixed_seed := -1         # 0 이상이면 같은 전투를 다시 만든다 (점검용)
var slow_t := 0.0           # 고유기 슬로모션이 남은 시간 (실시간)
const CLASH_STAGGER := 0.55 # 11/26 받아치기 묶음의 고유기가 잇달아 터지는 간격 (전장 시간) —— 같은 순간에 겹치면 이펙트가 서로 묻힌다
var _clash_gap_until := -99.0
var _ult_imp_until := -99.0   # 11/28 막 시작한 고유기가 맞는 순간(ULT_DELAY) + 첫 터짐(CLASH_IMP_SHOW)을 보일 때까지 —— 받아치기 컷인은 그 뒤에 (_clash_cut_waits)
const CLASH_IMP_SHOW := 0.6   # 11/28 사용자: "받아치기에 연출 이펙트가 빠진듯" —— 받아치기 사선 컷인이 바로 앞 고유기의 맞는 순간을 덮었다. 그 고유기의 첫 터짐을 이만큼(전장 시간) 보여 준 뒤 컷인
const CLASH_BAND := false   # 11/26 받아치기 컷인 모양 —— false: 화면 전체 사선 컷인(원래) · true: 위쪽 작은 띠 (전투 화면을 덮지 않는다)
const CLASH_T := 1.8         # 11/25 고유기 받아치기 사선 컷인 길이 (실시간 초) —— 양쪽 고유기가 터지는 본 연출은 그 뒤 기존대로
const CUT_T := 1.8           # 고유기 컷인 길이 (실시간 초) —— 11/4 1.6 → 0.95, 11/6 사용자: 초상 · 글이 너무 빨리 사라진다 → 1.8 (터지는 순간은 컷인이 걷힌 뒤)
const MORALE_ROUT_TXT := "끝내 패주"     # 사건 글에 이 말이 있으면 사기 패주 (병력 패주는 「병력이 꺾여」 · 「병력이 다해」)
const SLOW := 0.25          # 슬로모션 배속
## 11/11 인연 합동 연출 (사용자: "메인 발동 장수가 뜨고, 그다음 연계장수 A, B 가 샥 나오는 느낌 · 내가 돕겠다 같은 투게더 멘트") —— 모두 실시간 초
## 컷인(CUT_T 1.8 그대로): 대표 초상 0.05~0.30 → 『인연』 글 0.34 → 짝 A 0.42 · 짝 B 0.66 이 바깥에서 날아와 자리에 선다 → 말풍선 → YEON_SURGE_AT 부터 셋이 앞으로 슉
const YEON_POP_AT := 0.42       # 첫 짝이 날아들기 시작하는 컷인 시각
const YEON_POP_STAGGER := 0.24  # 짝 사이 간격 (A → B)
const YEON_DASH := 0.26         # 바깥에서 자리까지 날아오는 시간 (TRANS_BACK · EASE_OUT 로 살짝 넘쳤다 돌아온다)
const YEON_SCALE_FROM := 0.6    # 날아올 때 시작 크기 → YEON_SCALE_PEAK 까지 YEON_SCALE_UP 초 → 1.0 까지 YEON_SCALE_SETTLE 초
const YEON_SCALE_PEAK := 1.08
const YEON_SCALE_UP := 0.18
const YEON_SCALE_SETTLE := 0.1
const YEON_LAND_FX := 0.16      # 자리 잡은 뒤 번쩍 · 테두리 퍼짐 · 흔들림이 가시는 시간
const YEON_SAY_DELAY := -0.04   # 말풍선이 뜨는 때 (자리 잡는 순간 기준, 음수면 그만큼 먼저)
const YEON_SAY_POP := 0.14      # 말풍선이 톡 커지는 시간 (TRANS_BACK)
const YEON_SURGE_AT := 1.3      # 이 컷인 시각부터 셋이 앞으로 슉 (터지는 쪽으로 커지며 다가선다)
const YEON_SURGE_DUR := 0.45
const YEON_SURGE_ZOOM := 0.12   # 슉 끝에서의 확대 (화면 중앙 띠 기준)
const YEON_MATE3_SCALE := 0.8   # 11/12 짝이 셋이면 컷인 짝 · 합류 칩을 이만큼 작게
const YEON_MATE3_RISE := 0.82   # 셋째 짝은 첫 짝 위로 (짝 높이 비율)
const YEON_CHIP := Vector2(64.0, 80.0)   # 기 모으는 중 합류 칩(작은 초상) 크기 —— 합류하면 같은 방식으로 옆에서 날아든다
const YEON_LINES_PATH := "res://data/inyeon_lines.json"      # 투게더 멘트 표 —— bold(물리) · polite(책사) · by_inyeon(인연 전용)
## 11/3 임팩트 프리즈 —— 큰 한 방이 꽂히는 순간 화면 시간을 거의 멈춘다 (판정 · 결과와 상관없는 연출 시계만).
## Engine.time_scale 을 건드리면 UI 트윈 · 소리까지 멎어 화면 시계(clock)만 늦춘다
var freeze_t := 0.0          # 남은 프리즈 (실시간 초)
var _freeze_cd := 0.0        # 너무 잦지 않게 —— 다음 프리즈까지 (실시간 초)
var _ace_cd := 0.0           # 에이스(불멸 · 신화) 기술 줌인 간격
const FREEZE_SPD := 0.04
const FIN_DELAY := 0.95      # 11/12 인연기 —— 합동 고유기(ULT_DELAY + 합류 간격)가 다 꽂힌 뒤에 터진다 (전장 시간)
const FIN_VFX := {"fire": "firestorm", "duel": "slash", "rally": "aura"}      # 인연기 틀 → 전장 이펙트(UltFx)
const FIN_COL := {"fire": Color("#ff7a2a"), "duel": Color("#ffe6a0"), "rally": Color("#ffd76e")}
## 11/12 인연 주제 (inyeon_theme 사건) —— 주제 → 인연기 틀(이펙트 · 색)을 빌려 쓴다. 새 이미지 없음
const THEME_FIN := {"ignite": "fire", "spread": "fire", "blaze": "fire", "steam": "fire", "flood": "rally", "tide": "duel",
	"counter": "rally", "chase": "duel", "momentum": "rally", "exec": "duel", "confuse": "rally", "slow": "rally", "ambush": "duel",
	"plague": "rally", "cleanse": "rally", "duel": "duel"}
const THEME_COL := {"flood": Color("#6fb0ff"), "tide": Color("#6fb0ff"), "steam": Color("#ffa86a"), "confuse": Color("#c69cff"),
	"plague": Color("#a6d86a"), "cleanse": Color("#8FD4C2"), "slow": Color("#8ab8ff"), "ambush": Color("#c0c8d8"), "counter": Color("#7fc4ff")}
const ULT_DELAY := 0.52    # 고유기 발동 뒤 피해가 터지기까지 (전장 시간 —— 슬로모션 중이라 실제로는 약 2.1초, 컷인 1.8초가 걷힌 뒤 맞는 순간을 보여 준다 11/6)
var dbg_nolog := false      # 점검용 —— 전투 기록을 쓰지 않는다
## 전투 중 개입 —— 탭할 때마다 (시드 + 입력 전부)로 처음부터 다시 계산하고, 입력 앞부분은 그대로 둔 채 뒤만 바꾼다
var _p := {}                # 지금 전투의 재료 (덱·진형·시드)
var inputs := []            # 플레이어 입력 [행동 번호, "A", 종류, 값]
var direct := false         # 직접 지휘 —— 고유기 버튼을 보인다. 꺼져 있어도 내 쪽은 영리한 AI 가 쓴다 (11/1 덱 감상 전투)
var _cmd_row: Control
var live_e = null           # 화면에 마지막으로 반영된 사건 —— 게이지·포인트 표시용
var live_i := 0
var _shift := 0.0           # 개입을 바로 보여 주려고 당긴 시간 합
var smooth := true          # false 면 예전처럼 이벤트 순간에 한꺼번에 깎는다 (비교용)
var ambient := {}           # key -> 다음 자유 사격·시전 시각 (궁병·지략 계열)
## 게임 모드 —— 게임 화면(GameScreen)이 덱을 주고 띄운다. 연습용 단계 고르기·새 전투는 숨긴다
signal ended(res: Dictionary, inputs: Array)
signal info_requested(cid: String)      # 11/4 사용자: 아래 장수 칸을 누르면 장수정보간략창
signal unit_requested(key: String)      # 11/6 사용자: 전투 중 꾹 누르면 '전투장수창' (재료 · 갈무리 대신 전투 능력치)
signal inputs_changed(inputs: Array)
signal quick_requested(index: int)      # 11/9 사용자: 전투 중 퀵 메시지 —— 말풍선 목록에서 고른 번호 (quick_list 의 순서)
var quick_list: Array = []              # 미리 적힌 퀵 메시지 글 (게임 화면 · 온라인이 채운다) —— 비어 있으면 말풍선 버튼이 숨는다
var _quick_btn: Button
var _quick_grid: GridContainer
var game_mode := false
var end_clock := 0.0        # 점검용 —— 전투가 끝난 전장 시각(초, 1배속 기준)
var locked := false         # 온라인 1단계 —— 서버가 준 결과를 재생만 한다 (고유기 입력 없음)
var _auto_btn: CheckButton
var _skip_btn: Button        # 결과로 건너뛰기 (⋯ 메뉴) —— 온라인 재생에서도 보인다 (11/9 사용자: 리플레이를 나갈 방법이 없었다)
var _skip_top: Button        # 위 띠의 '결과로' —— 온라인 재생(locked)에서만
var _say_btn: Button         # 위 띠의 '한마디' —— say_cb 가 있을 때(온라인)만
var leave_cb := Callable()   # 11/12 사용자: 전투 메뉴에서 게임 나가기 —— 게임 화면이 넣는다 (점검 화면에는 없다)
var _leave_btn: Button
var say_cb := Callable()     # 한마디 시트를 여는 함수 (Online.quick_sheet) —— 게임 화면이 전투를 띄울 때 넣는다
var _say_box: VBoxContainer  # 받은 한마디 줄 (전장 왼쪽 위)
var _dev_row: Control
var _side: Control
var _side_mask: ColorRect
var _box: SubViewportContainer
var _rscale := 1.0         # 3D 해상도 / 논리 크기
var _touches := {}          # 손가락 번호 -> 위치 (두 손가락 확대·회전)
var _pinch := []            # [거리, 각도]
var dots: DotView          # 점묘 전장 (scripts/field/dot_view.gd)
var type2: Type2View       # 타입2 전장 (scripts/field/type2_view.gd)
var spot: ColorRect        # 집중 비네트
var spot_t := 0.0          # 남은 집중 시간 (실시간 초)
var spot_len := 0.0
var spot_sq: Squad = null
const SPOT_SHADER := preload("res://shaders/spotlight.gdshader")
const TacUI := preload("res://scripts/ui/tac_ui.gd")      # 11/15 군략 단계 공개 연출 (class_name 없이)
const Kit := preload("res://scripts/kit.gd")                 # 11/27 장수 키트 Q · W · E · R · P (칸 정의 · 칸 색)
const KitFx := preload("res://scripts/field/painted_kit.gd") # 11/27 칸이 보이는 발동 표시 (칸 풀이 resolve · 딱지 draw_chip · 삽화 고리 · 맞은 표식)
var _kit_warn := {}               # 부대 key -> 기 모으기(ult_warn)에서 읽은 R 칸 {slot, up, name} —— 받아치기 컷인이 ◆ 를 붙인다
var _kit_ups := {}                # 부대 key -> 강화한 칸 목록 (결과 명단의 "kit" 에서 —— 사건에 up 이 없어도 강화 여부를 안다)
var _kit_p_ev := false            # 이번 결과에 "slot": "p" 사건이 있다 (없으면 개전 P 알림 · 개성 말풍선을 대비책으로 띄운다)
var kit_seen := {}                # 점검용 —— 칸마다 띄운 수 (tests/kit_fx_shot)
var _tac_box: Control = null      # 지금 떠 있는 단계 공개 (다음 단계가 오면 갈아 끼운다)
var _tac_list = null              # 11/22 위 띠 아래 양쪽 군략 목록 (scripts/ui/tac_hud.gd)
var warn_until := -1.0     # 적 고유기가 터지는 시각 (기 모으는 중) —— 방진 버튼을 깜빡인다
var warn_key := ""
var _yeon_say := {}         # 11/11 인연 합류자 key -> 투게더 멘트 (합류 때 정해 두고 컷인 때 같은 말을 한다)
var _yeon_used := {}        # 대표 key -> 이번 합동에서 이미 나온 멘트 (같은 말 겹침 방지)
var _yeon_turn := {}        # 11/15 "합류자>대표|인연" -> 이번 전투에서 말한 횟수 (나설 때마다 다음 멘트로 돌린다 · 화면만)
var _yeon_last := {}        # 11/15 같은 키 -> 지난번에 한 말 (연달아 같은 말을 하지 않는다)
static var _yeon_tbl := {}  # data/inyeon_lines.json (처음 쓸 때 한 번 읽는다)
var warn_name := ""         # 경고 띠에 쓰는 적 장수 · 고유기 이름
var _press := []            # 꾹 누르기 [화면 위치, 누른 시각 ms] —— 가만히 LONG_PRESS 초 누르면 — 2D 전장은 그 메달의 전투장수창(unit_requested), 3D 는 그 부대를 따라간다
const LONG_PRESS := Press.LONG_PRESS      # 11/20 조작: 꾹 누름 시간은 Press 한 벌 (0.45)
# 11/4 연출 점검 —— 리듬
const OPEN_HOLD := 0.8      # 12/2 개전 대치 —— 양군이 줄지어 선 채 이만큼(실제 초) 멈췄다가 「돌격!」 (화면만, 엔진 그대로)
var _hold_t := 0.0
const MARCH_SPD := 1.0      # 맞닿기 전(다가오기만 하는 개전 구간) 배속 —— 11/4 저녁 사용자: 1배속인데 배속 돌린 듯 어색하다 → 1.0 (끔)
const LEAD_ON := 0.58       # 병력 비율이 이만큼 넘으면 '우세'
const LEAD_OFF := 0.5
var _met := false           # 양군이 한 번이라도 맞닿았다
var _duels := {}            # 일기토를 띄운 장수 짝 (11/5)
var _duel_cd := 0.0
var _lead := 0              # 1 아군 우세 · -1 적 우세 · 0 미정
var _turns_n := 0           # '전세 역전' 띄운 횟수 (한 판 둘까지)
const SHOWDOWN_LEFT := 2      # 12/2 최후의 대결 —— 양쪽 다 이만큼 이하 남았거나
const SHOWDOWN_CLOSE := 0.12  # 승률이 50% 에서 이만큼 안이고 남은 병력 합이 처음의 SHOWDOWN_TROOPS 아래면
const SHOWDOWN_TROOPS := 0.4
var _showdown := false
var _sd_beat := 0.0
var _sd_k := 0.0              # 긴장 세기 0~1 (승률이 50% 에 가까울수록)
var _tot0 := 0.0              # 처음 병력 합
var _by := {}                 # 12/2 격파 기록 —— 부대 키 → 마지막으로 때린 부대 키 (화면 기록, 엔진 사건의 a)
var wp_hist := []             # 12/2 승률 흐름 [전투 초, 아군 승률]
var _wp_t := -1.0
const CRUSH := 0.75         # 12/2 병력 비율이 이만큼이면 '압도' (진영마다 한 판 한 번)
var _crush := {}
var _kill_cd := 0.0         # 격파 카메라 당김 간격
var _tac := ""              # 내 작전 (Run.TACS 키) —— 개전 한 줄
const TAC_LINE := {"균형": "작전 『균형』 —— 상대를 보고 돌격 · 방진을 고른다",
	"맹공": "작전 『맹공』 —— 바로 돌격, 돌격 공격 +25%",
	"굳히기": "작전 『굳히기』 —— 방진으로 버티다 배수진 고유기 ×1.6"}



func _ready() -> void:
	rng.randomize()
	var bg := ColorRect.new()
	bg.color = Color("#0b0f1a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.add_theme_constant_override("separation", 0)
	add_child(col)
	col.add_child(_build_top())

	stage = Control.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.clip_contents = true
	stage.gui_input.connect(_flat_input)      # 11/9 2D 전장(타입2 · 점묘)은 3D 상자가 숨어 입력이 이리로 온다 —— 꾹 누르기만 본다
	col.add_child(stage)
	_box = SubViewportContainer.new()
	_box.stretch = false
	_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_box.gui_input.connect(_stage_input)
	apply_style()
	stage.add_child(_box)
	port = SubViewport.new()
	port.own_world_3d = true
	port.msaa_3d = Viewport.MSAA_4X
	port.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	port.positional_shadow_atlas_size = 4096
	_box.add_child(port)
	field = War3D.new()
	field.defer_assets = true      # 11/15 하늘 · 지형 텍스처는 3D 전장을 실제로 보일 때만 (apply_style)
	port.add_child(field)
	# 점묘 전장 (Settings.dots) —— 3D 위에 덮는다. 켜면 3D 는 그리지 않고 계산만 한다
	dots = DotView.new()
	dots.view = self
	dots.field = field
	dots.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(dots)
	# 타입2 전장 (Settings.type2, 11/3) —— 삼국지11 식. 점묘와 같은 자리에 들어간다
	type2 = Type2View.new()
	type2.view = self
	type2.field = field
	type2.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(type2)
	# 가장자리를 살짝 어둡게 —— 눈이 가운데 싸움으로 간다
	var vg := GradientTexture2D.new()
	vg.width = 128
	vg.height = 128
	vg.fill = GradientTexture2D.FILL_RADIAL
	vg.fill_from = Vector2(0.5, 0.5)
	vg.fill_to = Vector2(1.08, 0.5)
	var vgr := Gradient.new()
	vgr.offsets = PackedFloat32Array([0.0, 0.62, 1.0])
	vgr.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.05), Color(0.02, 0.02, 0.05, 0.5)])
	vg.gradient = vgr
	var vig := TextureRect.new()
	vig.texture = vg
	vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vig.stretch_mode = TextureRect.STRETCH_SCALE
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(vig)
	# 11/3 사용자: 에이스 · 신화 기술의 집중 비네트 —— 시전 부대 둘레만 밝고 나머지 전장은 어둡게 (셰이더 한 장, 평소엔 숨김)
	spot = ColorRect.new()
	spot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spot.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var sm := ShaderMaterial.new()
	sm.shader = SPOT_SHADER
	spot.material = sm
	spot.visible = false
	stage.add_child(spot)
	hud = Hud.new()
	hud.view = self
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.add_child(hud)
	if Run.tac_on:      # 11/27 군략이 꺼지면 군략 목록 띠도 없다
		_tac_list = load("res://scripts/ui/tac_hud.gd").new()      # 11/22 양쪽 군략 목록 (접기 · 펼치기)
		_tac_list.view = self
		stage.add_child(_tac_list)
	field.ult_flash.connect(hud.flash)
	stage.resized.connect(fit_port)
	# 11/9 사용자: 전투를 보는 중에도 다른 사람의 한마디가 보여야 한다 —— 전장 왼쪽 위에 작은 줄, 4초 뒤 사라진다
	_say_box = UI.vbox(UI.SP_XS)
	_say_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_say_box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_say_box.offset_left = 10
	_say_box.offset_top = 70      # 위 띠 바로 아래의 병력 막대 · 알림(announce) 아래 —— 11/22 그 아래 군략 목록 칩(47 ~ 66) 밑으로
	_say_box.offset_right = 290
	stage.add_child(_say_box)

	# 아래 독 —— 아군 장수 카드 격자 (금빛이면 눌러 고유기). 11/9 사용자: 군령은 없어진 기능 —— 점수 · 버튼 줄을 뺐다 (_cmd_row 는 빈 줄로 남긴다)
	var dock := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0f1424")
	sb.border_color = DB.PAL.ink3
	sb.border_width_top = 1
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	dock.add_theme_stylebox_override("panel", sb)
	col.add_child(dock)
	# 11/27 사용자: "세로 휴대폰 화면에서는 기존처럼 하단에, 가로 PC 의 경우 좌측에" —— 가로면 독을 숨기고 카드 격자(cards_bar)를 전장 왼쪽 세로 열로 옮긴다 (_place_cards)
	_dock = dock
	var dv := VBoxContainer.new()
	_dock_box = dv
	dv.add_theme_constant_override("separation", 8)
	dock.add_child(dv)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	dv.add_child(row)
	_cmd_row = row
	row.visible = false
	cards_bar = UI.grid(64, 5)
	cards_bar.max_cols = 5
	cards_bar.center_last = true      # 11/7 9장이면 5 + 4 —— 둘째 줄이 왼쪽으로 쏠리지 않게
	dv.add_child(cards_bar)
	# 가로 화면의 왼쪽 세로 열 —— 반투명 먹빛 바탕, 전장 위에 얹는다 (hud 컷인보다 아래)
	_card_col = PanelContainer.new()
	_card_col.add_theme_stylebox_override("panel", UI.flat(Color(0.03, 0.04, 0.07, 0.72), Color(1, 1, 1, 0.08), 1, UI.R, CARD_COL_PAD))
	_card_col.visible = false
	stage.add_child(_card_col)
	stage.move_child(_card_col, hud.get_index())
	stage.resized.connect(_place_cards, CONNECT_DEFERRED)      # 크기 정렬 도중에 카드 격자를 옮기지 않게 (프레임 끝에서)

	_build_side()


var _dock: Control
var _dock_box: Control
var _card_col: PanelContainer
const CARD_COL_TOP := 96.0      # 위 병력 · 사기 막대와 군략 목록 · 한마디 줄 아래
const CARD_COL_BOTTOM := 44.0    # 왼쪽 아래 전투 소식 한 줄 위까지
const CARD_COL_PAD := 8
const CARD_COL_SEP := 6


## 11/27 가로(전장 가로 > 세로 × 1.15)면 장수 카드를 왼쪽 세로 열에, 세로면 예전 아래 독에. 높이가 모자라면 두 열 · 세 열(작은 카드)
func _place_cards() -> void:
	if stage == null or cards_bar == null or _card_col == null:
		return
	var n := 0
	for c in cards_bar.get_children():
		if not c.is_queued_for_deletion():
			n += 1
	# 독을 뺀 전장 세로로 잰다 —— 독을 켜고 끈 전장 세로로 재면 정사각에 가까운 창에서 독 ↔ 열이 끝없이 뒤집혔다
	var full_h := stage.size.y + (_dock.size.y if _dock.visible else 0.0)
	var wide := stage.size.x > full_h * 1.15
	var home: Control = _card_col if wide else _dock_box
	if cards_bar.get_parent() != home:
		cards_bar.reparent(home, false)
	_dock.visible = not wide
	_card_col.visible = wide and n > 0
	if type2 != null:
		type2.side_pad = 0.0
	if not wide:
		cards_bar.min_w = 64
		cards_bar.max_cols = 5
		cards_bar.sep = 8
		cards_bar.center_last = true
		return
	var avail_h := stage.size.y - CARD_COL_TOP - CARD_COL_BOTTOM - CARD_COL_PAD * 2
	# 11/27 사용자: "좌측에 그냥 세로로 쭉 나열" —— 늘 한 열. 높이가 모자라면 열 전체를 줄인다(scale)
	var cols := 1
	var cw := 150.0
	var ch := MiniCard.H_WIDE
	var rows := n
	cards_bar.min_w = cw
	cards_bar.max_cols = cols
	cards_bar.sep = CARD_COL_SEP
	cards_bar.center_last = false
	var w := cols * cw + (cols - 1) * CARD_COL_SEP + CARD_COL_PAD * 2
	var h := rows * ch + (rows - 1) * CARD_COL_SEP + CARD_COL_PAD * 2
	var k := clampf((avail_h + CARD_COL_PAD * 2) / maxf(h, 1.0), 0.4, 1.0)
	_card_col.size = Vector2(w, h)
	_card_col.scale = Vector2(k, k)
	_card_col.position = Vector2(8.0, CARD_COL_TOP + maxf(0.0, (stage.size.y - CARD_COL_TOP - CARD_COL_BOTTOM - h * k) * 0.5))
	if type2 != null:
		type2.side_pad = w * k + 8.0      # 카메라 맞춤이 열 폭만큼 양옆을 비운다 —— 양 끝 부대가 카드 밑에 숨지 않게


## 위 띠 —— 전투 이름 · 배속 · ⋯ 메뉴
func _build_top() -> Control:
	var bar := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#0f1424")
	sb.border_color = DB.PAL.ink3
	sb.border_width_bottom = 1
	sb.content_margin_left = 12
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	bar.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	bar.add_child(h)
	title_label = Label.new()
	title_label.add_theme_font_override("font", DB.title_font(16))      # 11/10 작은 글자는 굵은 고딕
	title_label.add_theme_font_size_override("font_size", UI.FS_LABEL)
	title_label.text = "전장"
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.clip_text = true
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_label.size_flags_vertical = Control.SIZE_FILL
	h.add_child(title_label)
	var seg := PanelContainer.new()
	seg.add_theme_stylebox_override("panel", UI.flat(DB.PAL.ink2, Color(0, 0, 0, 0), 0, UI.R, 3))      # 11/9 규칙: 테두리 없는 먹색 면, 고른 배속만 금 얇은 선
	var sp := HBoxContainer.new()
	sp.add_theme_constant_override("separation", 2)
	seg.add_child(sp)
	# 11/14 UI 4단계: 위 띠는 [일시정지] [배속 순환] 두 칸 (모바일 관례 —— 칸마다 손가락이 넉넉히 들어간다). 1 · 1.25 · 1.5 를 하나씩 고르는 줄은 ⋯ 메뉴에
	_pause_top = _top_btn(func():
		UI.buzz()
		_set_speed(_run_speed if speed == 0.0 else 0.0))
	sp.add_child(_pause_top)
	_cycle_top = _top_btn(func():
		UI.buzz()
		if speed == 0.0:
			_set_speed(_run_speed)
		else:
			var i := SPEEDS.find(speed)
			_set_speed(SPEEDS[(i + 1) % SPEEDS.size()]))
	_cycle_top.custom_minimum_size.x = 58
	sp.add_child(_cycle_top)
	_sync_top()
	h.add_child(seg)
	_speed_seg = seg
	# 11/9 사용자: 온라인 —— 한마디(미리 적힌 글) · 결과로 건너뛰기 (리플레이를 나갈 방법). 둘 다 온라인에서만 보인다
	_say_btn = _bar_btn("한마디", func():
		UI.buzz()
		if say_cb.is_valid():
			say_cb.call()
		elif not quick_list.is_empty():
			set_side_visible(true))
	_say_btn.visible = false
	h.add_child(_say_btn)
	_skip_top = _bar_btn("결과로 ▶", func():
		UI.buzz()
		skip())
	_skip_top.visible = false
	h.add_child(_skip_top)
	var mb := TouchButton.new()
	mb.text = "⋯"
	mb.custom_minimum_size = Vector2(UI.ICON_BTN.x, UI.BH_S)
	mb.add_theme_font_size_override("font_size", UI.FS_TITLE)
	mb.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	mb.pressed.connect(func():
		UI.buzz()      # 11/20 조작: ⋯ 버튼에도 소리 · 진동
		toggle_menu())
	h.add_child(mb)
	return bar


## 위 띠의 작은 글 버튼 —— 테두리 없는 먹색 면 (11/9 규칙)
func _bar_btn(text: String, cb: Callable) -> Button:
	var b := TouchButton.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, UI.BH_S)
	b.add_theme_font_size_override("font_size", UI.FS_BODY)
	b.add_theme_stylebox_override("normal", UI.flat(DB.PAL.ink3, Color(0, 0, 0, 0), 0, UI.R, 8))
	b.add_theme_stylebox_override("hover", UI.flat(DB.PAL.ink4, Color(0, 0, 0, 0), 0, UI.R, 8))
	b.add_theme_stylebox_override("pressed", UI.flat(DB.PAL.ink4, DB.PAL.gold, 1, UI.R, 8))
	b.pressed.connect(cb)
	return b


const SPEEDS := [1.0, 1.25, 1.5]      # 11/21 사용자: 혼자 하기는 1 · 1.25 · 1.5배속 (기본 1)
var _pause_top: TouchButton = null
var _cycle_top: TouchButton = null
var _run_speed := DEFAULT_SPEED      # 멈췄다 다시 갈 때의 배속


## 위 띠의 일시정지 · 배속 칸 —— 테두리 없는 면, 멈춤일 때만 금 얇은 선
func _top_btn(cb: Callable) -> TouchButton:
	var b := TouchButton.new()
	b.custom_minimum_size = Vector2(48, UI.BH_S)
	b.add_theme_font_size_override("font_size", UI.FS_BODY)
	b.add_theme_stylebox_override("hover", UI.flat(DB.PAL.ink3, Color(0, 0, 0, 0), 0, UI.R, 4))
	b.add_theme_stylebox_override("pressed", UI.flat(DB.PAL.ink4, Color(0, 0, 0, 0), 0, UI.R, 4))
	b.add_theme_color_override("font_color", DB.PAL.paper)
	b.pressed.connect(cb)
	return b


func _sync_top() -> void:
	if _pause_top == null:
		return
	var paused := speed == 0.0
	_pause_top.text = "▶" if paused else "❚❚"
	_pause_top.add_theme_stylebox_override("normal", UI.flat(DB.PAL.ink3 if paused else Color(0, 0, 0, 0), DB.PAL.gold if paused else Color(0, 0, 0, 0), 1 if paused else 0, UI.R, 4))
	_cycle_top.text = ("%s×" % str(_run_speed)) if _run_speed != floorf(_run_speed) else ("%d×" % int(_run_speed))
	_cycle_top.add_theme_color_override("font_color", DB.PAL.text_dim if paused else DB.PAL.paper)
	_cycle_top.disabled = locked
	if OS.has_feature("mobile"):
		_pause_top._no_sticky_hover()
		_cycle_top._no_sticky_hover()


## 배속 버튼 하나 —— 위 띠와 ⋯ 메뉴가 같은 목록(speed_btns)을 써서 어느 쪽을 눌러도 함께 바뀐다. 고른 것만 금 얇은 선
func _speed_btn(s: float, h: int, fs: int) -> Button:
	var b := TouchButton.new()
	b.hit.x = 0.0      # 배속 칸은 다닥다닥 붙어 있다 —— 누르는 범위는 위아래로만 넓힌다
	b.text = "❚❚" if s == 0.0 else ("%s×" % str(s) if s != floorf(s) else "%d×" % s)
	b.toggle_mode = true
	b.button_pressed = s == DEFAULT_SPEED
	b.custom_minimum_size = Vector2(38, h)
	b.add_theme_font_size_override("font_size", fs)
	b.add_theme_stylebox_override("normal", UI.flat(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, UI.R, 4))
	b.add_theme_stylebox_override("hover", UI.flat(DB.PAL.ink3, Color(0, 0, 0, 0), 0, UI.R, 4))
	b.add_theme_stylebox_override("pressed", UI.flat(DB.PAL.ink3, DB.PAL.gold, 1, UI.R, 4))
	b.add_theme_stylebox_override("hover_pressed", UI.flat(DB.PAL.ink4, DB.PAL.gold, 1, UI.R, 4))
	b.add_theme_color_override("font_color", DB.PAL.bamboo)
	b.add_theme_color_override("font_pressed_color", DB.PAL.paper)
	b.add_theme_color_override("font_hover_pressed_color", DB.PAL.paper)
	b.pressed.connect(func():
		UI.buzz()
		_set_speed(s))
	speed_btns.append([b, s])
	return b


## 받은 퀵 메시지 —— 전장 위쪽에 "누구: 글" 한 줄이 3초 떠 있다 흐려진다 (11/9 사용자). say_line 은 같은 것의 옛 이름
func say_line(who: String, text: String) -> void:
	show_quick(who, text)


func show_quick(who: String, text: String) -> void:
	if _say_box == null:
		return
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_theme_stylebox_override("panel", UI.flat(Color(DB.PAL.ink, 0.82), Color(0, 0, 0, 0), 0, UI.R, 6))
	pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var r := UI.rich("[color=#D9A64B][b]%s[/b][/color]  %s" % [who, text], UI.FS_BODY)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	pc.add_child(r)
	_say_box.add_child(pc)
	while _say_box.get_child_count() > 4:
		_say_box.get_child(0).free()
	var tw := pc.create_tween()
	tw.tween_interval(3.0)
	tw.tween_property(pc, "modulate:a", 0.0, 0.5)
	tw.tween_callback(pc.queue_free)


## ⋯ 메뉴 —— 오른쪽에서 열린다. 진행(배속 · 결과로 건너뛰기) · 전투 기록. 점검 화면(main.gd)에서만 단계 고르기 · 새 전투 줄 (game_mode 가 아닐 때)
## 11/9 사용자: 전투 기록실 정리 —— 묶음마다 머리말 + 구분선(hairline), 글자 크기 13 으로 통일, 상자는 테두리 없는 먹색 면
func _build_side() -> void:
	_side_mask = ColorRect.new()
	_side_mask.color = Color(0, 0, 0, 0.45)
	_side_mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_side_mask.visible = false
	_side_mask.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			set_side_visible(false))
	TouchScroll.block(_side_mask)
	add_child(_side_mask)
	var panel := PanelContainer.new()
	var psb := UI.flat(DB.PAL.ink2, Color(0, 0, 0, 0), 0, 0, 14)      # 테두리 · 둥근 모서리 없이 (11/9 규칙)
	panel.add_theme_stylebox_override("panel", psb)
	panel.anchor_left = 1
	panel.anchor_right = 1
	panel.anchor_top = 0
	panel.anchor_bottom = 1
	panel.visible = false
	add_child(panel)
	_side = panel
	_fit_side()
	resized.connect(_fit_side)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var top := HBoxContainer.new()
	var tl := UI.lbl("전투 메뉴", UI.FS_TITLE, DB.PAL.paper, true)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(tl)
	var x := UI.btn("✕", func(): set_side_visible(false), "ghost", UI.BH_S)
	x.custom_minimum_size = UI.ICON_BTN
	x.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	top.add_child(x)
	v.add_child(top)
	v.add_child(UI.hair())

	# 점검 화면(전투 실험실)에서만 —— 단계 고르기 · 새 전투. 게임에서는 play · play_res 가 숨긴다
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	level_pick = OptionButton.new()
	for l in LEVELS:
		level_pick.add_item(l[0])
	level_pick.selected = 2
	level_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_pick.custom_minimum_size = Vector2(0, 44)
	level_pick.focus_mode = Control.FOCUS_NONE      # 11/20 조작: 포커스가 남으면 스페이스가 일시정지 대신 이 버튼을 누른다
	row.add_child(level_pick)
	var nb := UI.btn("새 전투", func():
		set_side_visible(false)
		new_battle(), "", UI.BH_S)
	row.add_child(nb)
	v.add_child(row)
	_dev_row = row

	# 진행 —— 배속(위 띠와 함께 바뀐다) · 결과로 건너뛰기
	v.add_child(UI.eyebrow("진행"))
	var spd := HBoxContainer.new()
	spd.add_theme_constant_override("separation", 4)
	for sv in [0.0] + SPEEDS:      # 11/21 일시정지 · 1 · 1.25 · 1.5 (위 띠 순환과 같은 목록)
		var sb2 := _speed_btn(sv, UI.BH_S, UI.FS_BODY)
		sb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spd.add_child(sb2)
	v.add_child(spd)
	_speed_row_menu = spd
	var auto_btn := CheckButton.new()
	auto_btn.text = "직접 지휘 (고유기 버튼)"
	auto_btn.button_pressed = direct
	auto_btn.custom_minimum_size = Vector2(0, 44)
	auto_btn.focus_mode = Control.FOCUS_NONE
	UI.wrap_text(auto_btn)
	auto_btn.toggled.connect(set_direct)
	_auto_btn = auto_btn
	auto_btn.visible = false      # 11/4 사용자: 직접 지휘 개념은 없앤다
	v.add_child(auto_btn)
	_skip_btn = UI.btn("결과로 건너뛰기", func():
		set_side_visible(false)
		skip(), "ghost", UI.BH_S)
	v.add_child(_skip_btn)
	_leave_btn = UI.btn(LEAVE_TEXT, _leave_press, "warn", UI.BH_S)
	_leave_btn.visible = false
	v.add_child(_leave_btn)
	# 12/6 폴리싱: 삽화 전용이면 전장은 확대 · 이동이 없다 (war_painting 은 카메라를 따르지 않는다) —— 그 안내는 뺀다
	var hint := UI.lbl("장수 칸을 꾹 누르면 전투 능력치" if Settings.PAINTING_ONLY else "두 손가락 확대·회전 · 한 손가락 이동 · 장수 칸을 꾹 누르면 전투 능력치", UI.FS_CAP, DB.PAL.text_dim)
	UI.wrap_text(hint)
	v.add_child(hint)
	v.add_child(UI.hair())

	# 말풍선 —— 퀵 메시지 (quick_list 가 있을 때만). 누르면 2열 목록이 펴지고, 고르면 quick_requested 가 나간다
	_quick_btn = UI.btn("말풍선", func():
		_quick_grid.visible = not _quick_grid.visible, "ghost", UI.BH_S)
	v.add_child(_quick_btn)
	_quick_grid = GridContainer.new()
	_quick_grid.columns = 2
	_quick_grid.add_theme_constant_override("h_separation", 4)
	_quick_grid.add_theme_constant_override("v_separation", 4)
	_quick_grid.visible = false
	v.add_child(_quick_grid)
	v.add_child(UI.hair())

	# 전투 기록 —— 먹색 면 상자 안에서 스크롤, 글자 13
	v.add_child(UI.eyebrow("전투 기록"))
	var lp := PanelContainer.new()
	lp.add_theme_stylebox_override("panel", UI.flat(DB.PAL.ink, Color(0, 0, 0, 0), 0, UI.R, 8))
	lp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box = RichTextLabel.new()
	log_box.bbcode_enabled = true
	log_box.scroll_following = true
	log_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.add_theme_font_size_override("normal_font_size", UI.FS_BODY)
	log_box.add_theme_font_size_override("bold_font_size", UI.FS_BODY)
	log_box.add_theme_constant_override("line_separation", 3)
	TouchScroll.add(log_box)
	lp.add_child(log_box)
	v.add_child(lp)


## 퀵 메시지 버튼 · 목록을 quick_list 에 맞춘다 (전투를 띄울 때마다)
func _refresh_quick() -> void:
	if quick_list.is_empty() and "--gquick" in OS.get_cmdline_user_args():      # 점검용 —— 퀵 메시지 목록 모양 보기
		quick_list = ["잘 싸웠다", "한 판 더", "좋은 수다", "방심했다", "대단하군", "다음엔 이긴다"]
	var has := not quick_list.is_empty()
	_quick_btn.visible = has
	_quick_grid.visible = false
	for c in _quick_grid.get_children():
		c.queue_free()
	for i in quick_list.size():
		var b := UI.btn(str(quick_list[i]), func():
			set_side_visible(false)
			quick_requested.emit(i), "ghost", UI.BH_S)
		b.add_theme_font_size_override("font_size", UI.FS_BODY)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_quick_grid.add_child(b)
	_say_btn.visible = say_cb.is_valid() or has


func _fit_side() -> void:
	if _side == null:
		return
	var w := minf(340.0, size.x * 0.86)
	_side.offset_left = -w
	_side.offset_right = 0


func toggle_menu() -> void:
	set_side_visible(not _side.visible)


## 11/20 조작: '게임 나가기'는 두 번 눌러야 나간다 —— 한 번 누르면 글이 바뀌고 LEAVE_SEC 안에 다시 눌러야 한다 (예전엔 한 번에 바로 나갔다)
const LEAVE_TEXT := "게임 나가기"
const LEAVE_SEC := 2.5
var _leave_arm := 0      # 첫 누름 시각 (ms). 0 이면 아직 누르지 않았다


func _leave_press() -> void:
	var now := Time.get_ticks_msec()
	if _leave_arm > 0 and now - _leave_arm <= int(LEAVE_SEC * 1000.0):
		set_side_visible(false)
		if leave_cb.is_valid():
			leave_cb.call()
		return
	_leave_arm = now
	_leave_btn.text = "한 번 더 누르면 나간다"
	get_tree().create_timer(LEAVE_SEC).timeout.connect(func():
		if _leave_arm == now:
			_leave_reset())


func _leave_reset() -> void:
	_leave_arm = 0
	if _leave_btn != null:
		_leave_btn.text = LEAVE_TEXT


## 11/20 조작: 결과표의 [종료] 버튼 —— 게임 화면이 전투 화면 옆(같은 부모)에 띄운다. done_btn 을 넣어 주면 그것을, 아니면 보이는 형제 버튼을 찾는다
var done_btn: Button = null


func _done_btn() -> Button:
	if is_instance_valid(done_btn):
		return done_btn if done_btn.is_visible_in_tree() and not done_btn.disabled else null
	var p := get_parent()
	if p != null and game_mode:      # 점검 화면(전투만 띄운 곳)에서는 찾지 않는다
		for c in p.get_children():
			if c is Button and c.visible and not c.disabled:
				return c
	return null


## 11/20 조작: 결과표가 떠 있다 —— 표 뒤의 메달 꾹 누름 · 아래 장수 칸 누름을 받지 않는다 (깔개는 누름을 막지 않는다: 위 띠 메뉴는 그대로)
func _result_up() -> bool:
	return finished and _done_btn() != null


## 3D 해상도 맞추기 —— 화면 실제 픽셀(× 품질 배율)로 그리고 논리 크기로 줄여 보인다
func fit_port() -> void:
	if stage == null or stage.size.x < 2 or stage.size.y < 2:
		return
	var win := get_tree().root.get_final_transform().get_scale().x
	var q: float = Settings.RES_SCALE[clampi(Settings.quality, 0, 2)]
	_rscale = clampf(win * q, 0.75, 3.0)
	var px := Vector2i(int(stage.size.x * _rscale), int(stage.size.y * _rscale))
	port.size = px
	_box.size = Vector2(px)
	_box.scale = Vector2.ONE / _rscale
	field.screen_scale = _rscale
	field.set_portrait(stage.size.x < stage.size.y)


## 온라인 재생에서는 배속 단추 · 일시정지를 숨긴다 (1배속 고정)
func _show_speed_ui(on: bool) -> void:
	if _speed_seg != null:
		_speed_seg.visible = on
	if _speed_row_menu != null:
		_speed_row_menu.visible = on


func _set_speed(s: float) -> void:
	if locked and s != ONLINE_SPEED:      # 온라인 재생은 어느 경로로 불려도 1배속 (11/21 —— 일시정지도 없다)
		s = ONLINE_SPEED
	speed = s
	if s > 0.0:
		_run_speed = s
	for p in speed_btns:
		p[0].button_pressed = p[1] == s
	_sync_top()


var _side_swipe_p := Vector2.INF


## 11/11 사용자: 모든 팝업은 왼쪽에서 오른쪽으로 쓸어 닫는다 —— ⋯ 메뉴(오른쪽에서 열리는 옆 패널)도
func _input(e: InputEvent) -> void:
	if _side == null or not _side.visible or not is_visible_in_tree():
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			_side_swipe_p = e.position if not UI.swipe_blocked_at(_side, e.position) else Vector2.INF
		elif _side_swipe_p != Vector2.INF:
			var d: Vector2 = e.position - _side_swipe_p
			_side_swipe_p = Vector2.INF
			if d.x > Press.SWIPE_CLOSE and absf(d.y) < d.x * 0.5 and not get_viewport().gui_is_dragging():
				# 11/20 조작: 쓸어 닫을 때 손가락 밑 버튼(배속 · 결과로 · 나가기)도 눌렸다 —— 밑의 누름을 취소하고 이 떼기는 삼킨다
				TouchScroll._cancel_press()
				get_viewport().set_input_as_handled()
				UI.buzz()
				set_side_visible(false)


## 11/20 조작: 전투 키보드 —— 스페이스 일시정지 · Esc 메뉴 · 숫자 1 2 3 배속(SPEEDS 순서) · 결과표가 떠 있으면 Enter = [종료].
## 게임 화면 안에서는 Esc 를 GameScreen.back() 이 먼저 받는다(_unhandled_key_input) —— 여기 Esc 는 점검 화면처럼 전투 화면만 떠 있을 때
func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey) or not e.pressed or e.echo or not is_visible_in_tree():
		return
	var kc: int = e.keycode
	if kc == KEY_SPACE:
		if finished:
			return
		if locked:      # 온라인 재생은 멈출 수 없다 —— 까닭을 알린다
			hud.announce("온라인 전투는 멈출 수 없습니다", DB.PAL.bamboo)
		else:
			_set_speed(_run_speed if speed == 0.0 else 0.0)
	elif kc == KEY_ESCAPE:
		toggle_menu()
	elif kc == KEY_ENTER or kc == KEY_KP_ENTER:
		var db := _done_btn() if finished else null
		if db == null:
			return
		db.pressed.emit()
	elif (kc >= KEY_1 and kc <= KEY_9) or (kc >= KEY_KP_1 and kc <= KEY_KP_9):
		var i: int = (kc - KEY_1) if kc <= KEY_9 else (kc - KEY_KP_1)
		if i >= SPEEDS.size() or finished:
			return
		if locked:
			hud.announce("온라인 전투는 배속이 고정입니다", DB.PAL.bamboo)
		else:
			_set_speed(SPEEDS[i])
	else:
		return
	get_viewport().set_input_as_handled()


# ───────── 카메라 ─────────

func fit_camera() -> void:
	field.reset_camera()


func focus(sq: Squad) -> void:
	field.focus(sq)


func _stage_input(e: InputEvent) -> void:
	# 두 손가락: 벌리면 확대, 돌리면 회전. 그동안 한 손가락 끌기(이동)는 막는다
	if e is InputEventScreenTouch:
		if e.pressed:
			_touches[e.index] = e.position
			if e.double_tap:
				field.auto_camera()
				hud.announce("자동 카메라", DB.PAL.bamboo)
		else:
			_touches.erase(e.index)
		if _touches.size() >= 2:
			_press = []
		_pinch = []
		return
	if e is InputEventScreenDrag:
		_touches[e.index] = e.position
		if _touches.size() >= 2:
			var ps: Array = _touches.values()
			var d: Vector2 = ps[1] - ps[0]
			var now := [d.length(), d.angle()]
			if not _pinch.is_empty() and now[0] > 1.0:
				field.pinch(_pinch[0] / now[0], wrapf(now[1] - _pinch[1], -PI, PI))
			_pinch = now
		return
	# 두 번 누르기 —— 자동 카메라로 돌아간다
	if e is InputEventMouseButton and e.pressed and e.double_click and e.button_index == MOUSE_BUTTON_LEFT:
		field.auto_camera()
		hud.announce("자동 카메라", DB.PAL.bamboo)
		return
	_track_press(e)
	if e is InputEventMagnifyGesture:
		field.pinch(1.0 / e.factor, 0.0)
		return
	if e is InputEventMouseMotion and _touches.size() >= 2:
		return
	field.camera_input(e)


## 꾹 누르기 기록 —— 왼쪽 버튼(손가락)을 누른 자리 · 시각. Press.TAP_SLOP 넘게 움직이면 취소 (11/20 조작: 14px → 한 벌 값. 결과표가 떠 있으면 받지 않는다)
func _track_press(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_press = [e.position, Time.get_ticks_msec()] if e.pressed and _touches.size() < 2 and not _result_up() else []
	elif e is InputEventMouseMotion and not _press.is_empty() and e.position.distance_to(_press[0]) > Press.TAP_SLOP:
		_press = []


## 2D 전장(field.flat)에서 오는 입력 —— 카메라는 없고(자동 맞춤) 꾹 누르기로 메달의 전투장수창만 연다 (11/9 사용자)
func _flat_input(e: InputEvent) -> void:
	if field != null and field.flat != null:
		_track_press(e)


# ───────── 전투 준비 ─────────

func new_battle() -> void:
	if fixed_seed >= 0:
		rng.seed = fixed_seed
	var lv: int = level_pick.selected
	var pv: int = LEVELS[lv][1]
	var styles := ["물리", "지략", "균형"]
	var a: Dictionary
	var b: Dictionary
	if pv < 0:
		var myth: Array = _shuffled(DB.by_tier(8))
		var imm: Array = _shuffled(DB.by_tier(7))
		a = {"cards": myth.slice(0, 5) + imm.slice(0, 4), "form": ["eorin", "hagik", "bongsi", "anwol"][rng.randi() % 4]}
		b = DB.gen_board(1200, styles[rng.randi() % 3], rng)
	else:
		a = DB.gen_board(pv, styles[rng.randi() % 3], rng)
		b = DB.gen_board(pv * rng.randf_range(0.85, 1.1), styles[rng.randi() % 3], rng)
	var foe: Array = DB.D.BOTNAME[rng.randi() % DB.D.BOTNAME.size()]
	var quest: String = DB.D.QUESTS[clampi(lv * 2, 0, 6)][rng.randi() % 3]
	var title := "대전 · %s" % foe[0] if rng.randf() < 0.5 else "토벌 · %s" % quest
	_p = {"a": DB.auto_place(a.cards, a.form), "fa": a.form, "b": DB.auto_place(b.cards, b.form), "fb": b.form,
		"seed": fixed_seed if fixed_seed >= 0 else rng.randi() % 1000000, "title": title, "foe": foe[0],
		"policy": {"A": "smart", "B": "smart"}}
	inputs = []
	res = _simulate()
	_begin()


## 전투장수창용 —— 같은 재료로 엔진을 '준비'만 시켜(유닛 · 단체 특기 · 전투 시작 효과) 시작 능력치를 잰다. 재생에는 손대지 않는다.
## {atk: [기본, 실제], def, spd, line, side, item} · 재료가 없으면(온라인 재생) 빈 사전
func start_stats(key: String) -> Dictionary:
	if _p.is_empty() or not _p.has("a") or _loading:      # 11/19 계산 스레드가 도는 동안은 엔진 정적 값(병력 배율 · 턴 배율)을 건드리지 않는다
		return {}
	Battle.tr_mul = {"A": float(_p.get("tra", 1.0)), "B": float(_p.get("trb", 1.0))}
	Battle.side_trait = {"A": {}, "B": _p.get("tb", {})}      # 11/8 토벌 우두머리 성질
	var tm := Battle.turn_mul
	var bt: Battle = RtBattle.make(_p.seed)
	bt._setup(_p.a, _p.fa, _p.get("ma", 100), _p.get("ea"), _p.b, _p.fb, _p.get("mb", 100), _p.get("eb"),
		_p.title, _p.foe, [], _p.policy)
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	Battle.turn_mul = tm      # 준비가 정적 턴 배율을 다시 정한다 —— 같은 값이지만 되돌려 둔다
	var out := {}
	for u in bt.units:
		if u.key == key:
			var cut: Dictionary = u.cut.duplicate()
			var full := {}
			for st in ["atk", "def", "spd"]:
				full[st] = bt.eff(u, st)
			u.cut = {}      # 깎임(위축 · 파갑 …)을 빼고 한 번 더 —— 늘어난 몫과 깎인 몫을 따로 보여 준다
			for st in ["atk", "def", "spd"]:
				out[st] = [float(u.c[st]), full[st], bt.eff(u, st)]      # [기본, 실제, 깎임 전]
			u.cut = cut
			out["line"] = u.line
			out["side"] = u.side
			out["item"] = u.item
			out["item2"] = u.item2
			out["tr"] = u.max
			break
	return out


func _simulate() -> Dictionary:
	Battle.tr_mul = {"A": float(_p.get("tra", 1.0)), "B": float(_p.get("trb", 1.0))}
	Battle.side_trait = {"A": {}, "B": _p.get("tb", {})}      # 11/8 토벌 우두머리 성질 (직접 지휘 다시 계산도 같은 값 —— Run.simulate 와 같다)
	var r: Dictionary = RtBattle.make(_p.seed).run(_p.a, _p.fa, _p.get("ma", 100), _p.get("ea"), _p.b, _p.fb, _p.get("mb", 100), _p.get("eb"),
		_p.title, _p.foe, inputs.duplicate(true), _p.policy)
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	return r


## 게임에서 부른다 —— bt 는 Run.battle (a·b 진영 {cards, form, morale, equip}, seed, title, foe, inputs)
func play(bt: Dictionary, direct_ := false) -> void:
	end_clock = 0.0
	ff_until = 0.0
	speed_sec = {}
	game_mode = true
	locked = false
	_show_speed_ui(true)
	_skip_btn.visible = true
	_skip_top.visible = false
	_refresh_quick()
	_auto_btn.disabled = false
	_auto_btn.text = "직접 지휘 (고유기 버튼)"
	_auto_btn.set_pressed_no_signal(direct_)
	_dev_row.visible = false
	set_direct(direct_)
	_p = {"a": bt.a.cards, "fa": bt.a.form, "ma": bt.a.morale, "ea": bt.a.equip,
		"b": bt.b.cards, "fb": bt.b.form, "mb": bt.b.morale, "eb": bt.b.equip,
		"seed": bt.seed, "title": bt.title, "foe": bt.foe,
		"policy": Run.policy_for(bt), "tra": float(bt.a.get("tr_mul", 1.0)), "trb": float(bt.b.get("tr_mul", 1.0)), "tb": bt.b.get("trait", {})}
	inputs = bt.get("inputs", []).duplicate(true)
	# 11/19 혼자 하기 전투 계산(PC 약 0.5초, 휴대폰은 몇 초)을 다른 스레드에서 —— 그동안 화면이 멈추지 않는다. 결과는 같은 식 · 같은 시드라 그대로
	if async_sim and OS.has_feature("threads"):
		var my := _sim_id + 1
		var r = await _simulate_async()
		if r == null:
			if my == _sim_id and is_inside_tree():      # 11/21 다른 전투가 끼어든 것이 아닌데 결과가 없다 —— 덮개만 남기지 않고 바로 다시 계산
				print("[전투] 계산 스레드 결과 없음 —— 바로 다시 계산한다 (%s · 시드 %s)" % [str(_p.get("title", "")), str(_p.get("seed", ""))])
				_loading = false
				_show_load_cover(false)
				r = _simulate()
			else:
				return      # 기다리는 사이 다른 전투가 시작됐거나 화면이 닫혔다
		res = r
	else:
		res = _simulate()
	_pace_for(str(bt.get("kind", "")))
	_tac = str(bt.a.get("tac", ""))
	_start_checked()
	_set_speed(DEFAULT_SPEED)      # 11/21 사용자: 혼자 하기도 늘 1배속으로 시작 (1.25 · 1.5 는 위 띠에서)


## 11/21 토벌이 0:00 에서 멈춘 채 남았다 (위 띠 · 부대 독은 그려졌는데 병사도 시계도 안 움직임) —— 계산 결과가 비었거나 시작 도중 오류가 나면
## 오류를 찍고 바로(스레드 없이) 한 번 다시 계산해 시작한다. 그래도 안 되면 결과로 넘어갈 수 있게 안내를 띄운다
func _res_ok(r) -> bool:
	return r is Dictionary and r.get("ev") is Array and not r.ev.is_empty() and r.get("roster") is Array and not r.roster.is_empty()


func _start_checked() -> void:
	_stall_retry = false
	if not _res_ok(res):
		print("[전투] 계산 결과가 비었다 (ev %d · roster %d) —— 바로 다시 계산한다" % [res.get("ev", []).size() if res.get("ev") is Array else -1, res.get("roster", []).size() if res.get("roster") is Array else -1])
		res = _simulate()
	running = false
	_begin()
	if not running and _res_ok(res):
		print("[전투] 시작 도중 멈춤 (running=false) —— 한 번 더 시작한다")
		_begin()
	if not running:
		print("[전투] 전투를 시작하지 못했다 —— 결과로 넘어가기를 띄운다")
		_stall_notice()


var _stall_retry := false      # 재생이 멈춘 것을 한 번 되살렸다 (같은 판에 두 번은 하지 않는다)
var _stall_ms := -1            # 시계가 마지막으로 움직인 실제 시각 (ms, -1 = 아직 안 잼)
var _stall_clock := -1.0


## 재생 감시 —— 혼자 하기 전투가 도는데(배속 > 0) 시계가 3초 넘게 그대로면 오류를 찍고, 같은 결과로 한 번 다시 시작한다
func _watch_stall() -> void:
	if not running or finished or speed <= 0.0 or locked or _loading or not is_visible_in_tree():
		_stall_ms = -1
		return
	var now := Time.get_ticks_msec() + 1      # 0 부터 세는 시각과 '안 잼'(-1)이 섞이지 않게
	if _stall_ms < 0 or clock != _stall_clock:
		_stall_ms = now
		_stall_clock = clock
		return
	if now - _stall_ms < 3000:
		return
	_stall_ms = -1
	print("[전투] 재생이 멈췄다 —— 시계 %.2f · 묶음 %d/%d · 사건 %d (%s)" % [clock, gi, groups.size(), res.get("ev", []).size(), str(_p.get("title", ""))])
	if _stall_retry:
		_stall_notice()
		return
	_stall_retry = true
	_begin()
	_set_speed(_run_speed)


func _stall_notice() -> void:
	if hud != null:
		hud.announce("전투 화면이 멈췄습니다 —— 위의 「결과로」를 눌러 주세요", DB.PAL.danger)
	if not locked:
		if _skip_btn != null:
			_skip_btn.visible = true
		if _skip_top != null:
			_skip_top.visible = true


## 11/19 전투 계산을 스레드로 (play 전용 —— 연습 전투 · 다시 계산(_resim)은 예전처럼 바로 계산)
## 엔진(Battle · RtBattle)은 씬 트리를 건드리지 않는다. 함께 쓰는 지연 캐시(DB.passives_of · Battle.minor_kind · st_kinds_of)는 스레드를 띄우기 전에
## 이 전투의 카드로 미리 채워, 계산 스레드가 사전을 고치는 동안 화면 쪽이 같은 사전을 읽는 일이 없게 한다. 계산이 도는 동안에는
## 전투장수창의 시작 능력치(start_stats —— 같은 엔진을 준비시킨다)를 재지 않는다 (_loading)
static var async_sim := true
var _loading := false
var _sim_thread: Thread = null
var _sim_id := 0
var _load_cover: ColorRect = null


func _simulate_async():
	_sim_id += 1
	var my := _sim_id
	if _sim_thread != null:      # 앞 전투 계산이 아직 돈다 (연달아 눌렀다) —— 끝내고 버린다
		_sim_thread.wait_to_finish()
		_sim_thread = null
	running = false
	_loading = true
	_show_load_cover(true)
	load("res://scripts/sig_rt.gd")      # 11/21 장수 개성 · 군략 스크립트를 스레드가 처음 읽지 않게 화면 쪽에서 먼저 (RtBattle.run 안의 load 는 캐시를 쓴다)
	load("res://scripts/tac_rt.gd")
	for k in _p.a + _p.b:
		if k != null and DB.C.has(str(k)):
			DB.passives_of(str(k))
			Battle.st_kinds_of(str(k))      # minor_kind 도 함께 채운다
	Battle.tr_mul = {"A": float(_p.get("tra", 1.0)), "B": float(_p.get("trb", 1.0))}
	Battle.side_trait = {"A": {}, "B": _p.get("tb", {})}
	var th := Thread.new()
	_sim_thread = th
	var p: Dictionary = _p
	var inp: Array = inputs.duplicate(true)
	th.start(func() -> Dictionary:
		return RtBattle.make(p.seed).run(p.a, p.fa, p.get("ma", 100), p.get("ea"), p.b, p.fb, p.get("mb", 100), p.get("eb"),
			p.title, p.foe, inp, p.policy))
	while th.is_alive():
		await get_tree().process_frame
	if _sim_thread != th:
		if my == _sim_id:      # 화면이 닫혀 스레드를 거뒀다 —— 덮개를 걷는다 (다음 전투가 거둬 갔으면 그쪽 덮개는 그대로)
			_loading = false
			_show_load_cover(false)
		return null      # 그사이 다음 전투가 이 스레드를 거둬 갔다
	var r = th.wait_to_finish()      # 11/21 스레드 안 스크립트 오류면 null —— 타입을 박아 두면 여기서 다시 오류가 나 덮개 · _loading 이 남았다
	_sim_thread = null
	if not _res_ok(r):
		print("[전투] 계산 스레드가 결과를 내지 못했다 (%s) —— 바로 다시 계산한다" % type_string(typeof(r)))
		r = _simulate()
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	_loading = false
	_show_load_cover(false)
	if my != _sim_id:
		return null
	return r


func _show_load_cover(on: bool) -> void:
	if _load_cover == null:
		if not on:
			return
		_load_cover = ColorRect.new()
		_load_cover.color = Color("#0b0f1a")
		_load_cover.mouse_filter = Control.MOUSE_FILTER_STOP
		_load_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var lb := Label.new()
		lb.text = "전투 준비 중…"
		lb.add_theme_font_override("font", DB.title_font(18))
		lb.add_theme_font_size_override("font_size", 18)
		lb.add_theme_color_override("font_color", DB.PAL.gold)
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_load_cover.add_child(lb)
		stage.add_child(_load_cover)
	_load_cover.visible = on


## 온라인 —— 서버가 계산한 결과(사람끼리 대전이면 내 쪽이 A 가 되게 뒤집은 것)를 그대로 재생한다.
## 11/9 사용자: 재생 중 전투장수창의 버프 수치가 비어 있었다(_p 가 빈 사전) —— 서버가 결과에 실은 재료(res.bp: 양쪽 편성 · 장비 · 진형 · 사기 · 병력 배율 · 작전)로
## _p 를 혼자 할 때(play)와 같은 꼴로 채운다. start_stats 가 그것으로 같은 엔진을 '준비'만 시켜 같은 수치를 낸다. 재생 자체는 서버 결과 그대로
## params(선택) —— 서버가 전투마다 실은 재료. 평평한 꼴 {a, fa, ma, ea, b, fb, mb, eb, seed, title, foe, policy, tra, trb, tb}(play 가 _p 에 넣는 것과 같다)
## 이거나 res.bp 같은 {a:{cards,form,morale,equip}, b:{…}, seed, pol} 꼴 둘 다 받는다. 없으면 res.bp, 그것도 없으면 빈 재료(전투장수창 버프 수치만 빈다)
func play_res(r: Dictionary, kind := "", params := {}) -> void:
	_sim_id += 1      # 혼자 하기 계산이 돌고 있었다면 그 결과는 버린다
	DB.legacy_res(r)      # 11/27 옛 서버 결과 —— 없앤 병종 「술사」는 모사 그림으로, 술사 기본패(occul)는 모사 기본패로 읽는다 (같은 사전을 쓰는 결과표도 함께)
	DB.legacy_params(params)
	_show_load_cover(false)
	end_clock = 0.0
	speed_sec = {}
	game_mode = true
	locked = true
	_show_speed_ui(false)      # 11/21 온라인: 1배속 고정 (토벌 · 대전 모두) —— 배속 단추 · 일시정지를 숨긴다
	_skip_btn.visible = false      # 11/10 사용자: 멀티플레이에서 전투 스킵은 없어야 한다 (11/9 에 넣었던 '결과로' 를 뺀다)
	_skip_top.visible = false
	_refresh_quick()
	_dev_row.visible = false
	_auto_btn.disabled = true
	_auto_btn.text = "온라인 1단계 — 양쪽 모두 자동 전투"
	set_direct(false)
	_p = {}
	var bp = params if not params.is_empty() else r.get("bp")
	if bp is Dictionary and bp.get("a") is Array and bp.has("fa") and bp.has("seed"):
		_p = bp.duplicate()
		_p.title = str(_p.get("title", r.get("title", "")))
		_p.foe = str(_p.get("foe", r.get("foe", "")))
		_p.policy = _p.get("policy", {"A": "smart", "B": "smart"})
	elif bp is Dictionary and bp.has("a") and bp.has("b"):
		var pa: Dictionary = bp.a
		var pb: Dictionary = bp.b
		_p = {"a": pa.get("cards", []), "fa": str(pa.get("form", "eorin")), "ma": float(pa.get("morale", 100)), "ea": pa.get("equip"),
			"b": pb.get("cards", []), "fb": str(pb.get("form", "eorin")), "mb": float(pb.get("morale", 100)), "eb": pb.get("equip"),
			"seed": int(bp.get("seed", 0)), "title": str(r.get("title", "")), "foe": str(r.get("foe", "")),
			"policy": bp.get("pol", {"A": "smart", "B": "smart"}), "tra": float(pa.get("tr_mul", 1.0)), "trb": float(pb.get("tr_mul", 1.0)), "tb": pb.get("trait", {})}
	inputs = []
	res = r
	ff_until = 0.0
	_pace_for(kind)
	_tac = ""
	_begin()
	_set_speed(ONLINE_SPEED)


## 11/21 관전: t 초(전투 시계)까지 빨리 감기 —— 끝나기 3초 전보다 뒤로는 감지 않는다 (결과 직전부터는 1배속으로 본다)
func fast_to(t: float) -> void:
	var end_t := 0.0
	for g in groups:      # 마지막 묶음(끝 정산)은 시각이 없을 수 있다 —— 가장 늦은 묶음
		end_t = maxf(end_t, float(g.t))
	ff_until = clampf(t, 0.0, maxf(0.0, end_t - 3.0))


## 모든 전투를 1배속 기준 50~60초에 맞춘다
var _bgm_kind := ""      # 이번 전투 종류 (quest · pvp · tour) —— 배경 음악 고르기


func _pace_for(kind: String) -> void:
	target_len = PVP_LEN
	_bgm_kind = kind


## 전장 화풍 —— 수묵(삼국지11 시안)이면 3D 화면 위에 먹선 · 종이 후처리를 입힌다 (Settings.sumuk)
func apply_style() -> void:
	if dots:
		var t2: bool = Settings.type2 and type2 != null
		var flat_on: bool = Settings.dots or t2
		if field._gpu and flat_on and not t2:
			flat_on = false           # GPU 병사로 시작한 전투는 병사 위치를 CPU 가 모른다 —— 점묘는 다음 전투부터 (11/4 점검). 타입2 는 GPU 병사를 직접 그린다 (11/6)
		dots.visible = flat_on and not t2
		if type2:
			type2.visible = t2
		field.flat = (type2 if t2 else dots) if flat_on else null
		port.render_target_update_mode = SubViewport.UPDATE_DISABLED if flat_on else SubViewport.UPDATE_ALWAYS
		_box.visible = not flat_on
		if not flat_on:
			field.ensure_3d_assets()
	if Settings.sumuk and not Settings.type2:
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/sumuk.gdshader")
		_box.material = m
	else:
		_box.material = null


## 실시간 엔진의 결과인가 (위치 기록 track 이 있다)
func _rt() -> bool:
	return res.get("rt", false)


func set_side_visible(on: bool) -> void:
	_leave_reset()      # 11/20 조작: 메뉴를 여닫으면 '한 번 더 누르면 나간다' 는 처음으로
	if on and _leave_btn != null:
		_leave_btn.visible = leave_cb.is_valid()
	_side.visible = on
	_side_mask.visible = on


## 입력 반영 —— 처음부터 다시 계산하고 뒷부분 시간표만 갈아 끼운다. 입력이 실제로 먹혔는지 돌려준다
func _resim() -> bool:
	var before: int = res.applied.size()
	res = _simulate()
	_build_timeline(true)
	if gi < groups.size() and groups[gi].t > clock and not _rt():
		var d: float = groups[gi].t - clock
		_shift += d
		for j in range(gi, groups.size()):
			groups[j].t -= d
	return res.applied.size() > before


## 입력을 걸 행동 번호 —— 바로 앞 사건이 그 번호의 입력 판정 뒤에 나왔다면 다음 번호로
func _input_an() -> int:
	var i := _next_idx()
	var prev: Dictionary = res.ev[maxi(0, i - 1)]
	return prev.an + 1 if prev.get("bd", false) else res.ev[i].an


func _next_idx() -> int:
	return groups[gi].ev[0] if gi < groups.size() else -1


## 다음 행동 직전의 엔진 상태 (입력이 걸리는 시점)
func _engine_state():
	var i := _next_idx()
	if i < 0 or not running or finished:
		return null
	return res.ev[maxi(0, i - 1)]


## [게이지, 남은 횟수, 기 모으는 중]. 11/19 사용자: 엔진은 기 모으기를 시작할 때 게이지를 0 으로 둔다(다시 누르지 못하게) ——
## 화면에서는 막대가 "차다가 빠지는" 것처럼 보였다. 모으는 동안은 가득 찬 채로 보이고, 터지거나(횟수 −1) 끊기면(게이지 30 · 0) 그때 내려간다
func unit_live(key: String) -> Array:
	if live_e == null or not idx_of.has(key):
		return [0, 0, false]
	var s: Array = live_e.s[idx_of[key]]
	if _winding.has(key):
		var w: Array = _winding[key]
		if s[2] != 1 or int(s[5]) < int(w[0]) or float(s[4]) > 0.0 or float(live_e.get("tm", 0.0)) > float(w[1]) + 6.0:
			_winding.erase(key)
		else:
			return [100.0, s[5], true]
	return [s[4], s[5], false]


var _winding := {}             # 기 모으는 부대 key -> [그때 남은 횟수, 시작 시각(엔진)] —— unit_live 가 막대를 가득 찬 채로 보인다


func _wind_mark(e: Dictionary) -> void:
	var k := str(e.get("a", ""))
	if idx_of.has(k) and e.has("s"):
		_winding[k] = [int(e.s[idx_of[k]][5]), float(e.get("tm", 0.0))]


func ult_ready(key: String) -> bool:
	var e = _engine_state()
	if e == null or not idx_of.has(key):
		return false
	var s: Array = e.s[idx_of[key]]
	return s[2] == 1 and s[4] >= 100 and s[5] > 0 and not s[3].has("seal")


func cmd_points() -> float:
	var e = _engine_state()
	return e.pts[0] if e != null else 0.0


func request_ult(key: String) -> void:
	if locked:
		hud.float_text(key, "온라인 대전은 자동 전투", Color("#9aa3b8"), 12)
		return
	if not ult_ready(key):
		hud.float_text(key, "아직 준비 중", Color("#9aa3b8"), 12)
		return
	inputs.append([_input_an(), "A", "ult", key])
	if not _resim():
		inputs.pop_back()
		hud.float_text(key, "잠시 뒤에 —— 앞 고유기 직후", Color("#9aa3b8"), 12)
	else:
		inputs_changed.emit(inputs)


func request_cmd(name_: String) -> void:
	if locked:
		return
	if cmd_points() < Battle.CMD_COST:
		return
	inputs.append([_input_an(), "A", "cmd", name_])
	if not _resim():
		inputs.pop_back()
	else:
		inputs_changed.emit(inputs)


## 직접 지휘 켜기 · 끄기 —— 버튼만 보이고 숨긴다. 내 쪽 AI(영리)는 그대로 돌고, 누르면 그보다 먼저 쓴다
func set_direct(on: bool) -> void:
	direct = false and on and not locked      # 11/4 직접 지휘 없음 (점검 화면 main.gd 만 battle.direct 를 직접 켠다)
	if _cmd_row:
		_cmd_row.visible = direct


## 전투 난수로 섞는다 —— 같은 시드면 같은 신화전이 나오도록 (Array.shuffle 은 전역 난수를 쓴다)
func _shuffled(a: Array) -> Array:
	var out := a.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var t = out[i]
		out[i] = out[j]
		out[j] = t
	return out


func _begin() -> void:
	set_side_visible(false)
	fit_port()
	field.setup(res)
	_fr_reset()
	fit_camera()
	apply_style()
	if Settings.type2 and type2:
		type2.setup()
	elif Settings.dots:
		dots.setup()
	hud.reset()
	if _tac_list != null:      # 11/22 군략 목록 —— 정책의 계획(혼자 하기) 또는 결과의 단계 기록(아군 몫)
		var tl: Array = []
		var tr = res.get("tac")
		if tr is Dictionary:
			for en in tr.get("log", []):
				tl.append(en.get("A", {}) if en is Dictionary else {})
		_tac_list.setup((_p.get("policy", {}) as Dictionary).get("plan", {}) if _p.get("policy") is Dictionary else {}, tl)
	# 11/6 컷인 초상을 처음 그릴 때 큰 그림을 불러오느라 프레임이 튀었다 —— 고유기가 있는 장수 그림을 미리 읽어 둔다
	hud.prewarm.clear()
	hud.prewarm_txt.clear()
	for q in field.order:
		if DB.has_ult(q.cid):
			var ftx := DB.face_tex(q.cid)      # 11/15 얼굴 메달이 있으면 전투는 원본 초상을 쓰지 않는다 —— 원본을 괜히 올리지 않는다
			var textures := [ftx if ftx != null else DB.portrait(q.cid)]
			if not DB.is_mini_ult(q.cid):
				textures.append(DB.ult_art(q.cid))
			for tx in textures:
				if tx != null:
					hud.prewarm.append(tx)      # 첫 그리기 때 안 보이게 한 번 찍어 그래픽카드에 미리 올린다 (컷인 첫 프레임 10ms)
			if DB.is_mini_ult(q.cid):
				continue # 미니는 큰 컷인 그림과 큰 글씨를 만들지 않는다.
			var ud = DB.ult_of(q.cid)
			if ud != null:      # 컷인 큰 글씨도 —— 처음 쓰는 크기 · 글자는 그 자리에서 글리프를 만든다
				hud.prewarm_txt.append(["『%s』" % ud.name, "“%s”" % str(ud.get("shout", "")), _ult_short(ud, q.tier) if ud.has("eff") else "", str(q.row.name)])
	log_box.clear()
	title_label.text = res.title
	for c in cards_bar.get_children():
		cards_bar.remove_child(c)      # 11/27 지울 카드를 격자째 옮기면(_place_cards) 프레임 끝 정리에서 지워진 노드를 밟아 멈췄다 —— 먼저 떼어 낸다
		c.queue_free()
	var mine: Array = field.order.filter(func(s): return s.camp == "A")
	mine.sort_custom(func(x, y): return x.row.slot < y.row.slot)
	for sq in mine:
		var mc := MiniCard.new()
		mc.sq = sq
		mc.view = self
		cards_bar.add_child(mc)
	_place_cards()
	_shift = 0.0
	warn_until = -1.0
	# 11/16 사용자 "잘못된 인연멘트" —— 지난 전투의 멘트 기록이 남아, 같은 자리(A2 …)에 선 다른 장수가 지난 판 장수의 말을 했다 (유비가 등애의 「농서」 멘트). 판마다 비운다
	_yeon_say.clear()
	_yeon_used.clear()
	_yeon_turn.clear()
	_yeon_last.clear()
	_met = false
	_hold_t = OPEN_HOLD
	_showdown = false
	_sd_beat = 0.0
	_sd_k = 0.0
	_tot0 = 0.0
	_by.clear()
	wp_hist.clear()
	_wp_t = -1.0
	Sfx.tension(0.0)
	_lead = 0
	_turns_n = 0
	_crush.clear()
	_kill_cd = 0.0
	live_e = res.ev[0]
	live_i = 0
	_winding.clear()
	_kit_reset()
	_build_timeline()
	_kit_open()
	clock = 0.0
	gi = 0
	_ahead.clear()
	_ult_imp_until = -99.0
	_clash_gap_until = -99.0      # 11/27 지난 판의 받아치기 간격이 남아, 같은 화면으로 다음 판을 틀면 받아치기 고유기들이 지난 판의 마지막 받아치기 시각까지 기다렸다 (판마다 비운다)
	pending.clear()
	due.clear()
	finished = false
	finish_t = -1.0
	running = true
	Sfx.music("final" if _bgm_kind == "tour" and str(_p.get("title", "")).begins_with("결승") else "battle")      # 토너먼트 결승만 가장 웅장한 곡
	Sfx.play("drums")      # 11/4 사용자: 함성(shout)은 비명처럼 들려 전투에서 뺀다
	# 지형 (실시간 엔진) —— 이번 판에 무엇이 깔렸고 무슨 효과인지 한 줄로
	var tz: Array = res.get("terrain", [])
	var tline := ""
	if not tz.is_empty():
		var parts := []
		if tz.any(func(z): return z.k == "river"): parts.append("강(이동 느림 · 받는 피해 +)")
		if tz.any(func(z): return z.k == "forest"): parts.append("숲(화살 막음 · 화공 번짐)")
		if tz.any(func(z): return z.k == "hill"): parts.append("언덕(사거리 · 내려치기 +)")
		tline = "지형 —— " + " · ".join(parts)
	# 11/4 연출 점검: 내가 고른 작전이 전투에서 어떻게 작용하는지 보이지 않았다 —— 개전에 한 줄, 지형은 2초 뒤
	# 11/5 사용자: 작전 · 군령 표시를 뺀다 (개전 작전 한 줄 삭제)
	if tline != "":
		hud.announce(tline, Color("#c9d6a3"))
	# 명세 4단계: 전투 시작에 내 덱의 핵심(위세 · 기인)을 한 줄로 —— 데일리 진행에서 "내 덱 설계가 통했는지" 확인하는 출발점
	var core := []
	for sq: Squad in field.order:
		if sq.camp != "A" or not DB.C.has(sq.cid):
			continue
		if DB.AURA.has(sq.cid):
			core.append("%s『%s』" % ["기인 " if DB.is_kiin(sq.cid) else "", DB.AURA[sq.cid].n])
	if not core.is_empty():
		var line := "내 덱 —— " + " · ".join(core.slice(0, 4))
		get_tree().create_timer(1.3).timeout.connect(func():
			if running and not finished:
				hud.announce(line, DB.PAL.gold))
	# 11/9 패업 —— 개전에 발동 · 불발을 가운데 띠 한 줄로 (엔진 기록 res.paeup: 진영 · 이름 · 발동 · 조건 장수 수)
	var pl := []
	for pp in res.get("paeup", []):
		pl.append("%s 패업『%s』 %s (%d/%d)" % ["아군" if str(pp.camp).begins_with("A") else "적", pp.n, "발동" if pp.on else "불발", int(pp.have), int(pp.need)])
	if not pl.is_empty():
		var pline := " · ".join(pl)
		var pon: bool = res.paeup.any(func(pp): return pp.on)
		get_tree().create_timer(2.6).timeout.connect(func():
			if running and not finished:
				hud.announce(pline, Color("#ff9ab4") if pon else DB.PAL.bamboo))
	log_box.append_text("[color=#A89574]아군 %s · 적 %s[/color]\n" % [_form_txt(res.aForm, res.aSyn), _form_txt(res.bForm, res.bSyn)])


func _form_txt(form: String, syn: Dictionary) -> String:
	var parts := []
	for x in syn.list:
		parts.append("%s%d" % [x.fac, x.n])
	for x in syn.tagList:
		parts.append("%s%d" % [x.tag, x.n])
	return DB.FORM[form].n + (" (" + " ".join(parts) + ")" if not parts.is_empty() else "")


## 엔진 이벤트 → 행동 묶음 + 시작 시각 + 이벤트별 병력·사기 증감
func _build_timeline(rebuild := false) -> void:
	var ev: Array = res.ev
	idx_of.clear()
	for i in res.roster.size():
		idx_of[res.roster[i].key] = i
	var base: Array = ev[0].s
	if not rebuild:
		cur = []
		for u in base:
			cur.append([float(u[0]), float(u[1])])
	changes = []
	var prev := base
	for e in ev:
		var ch := []
		for u in e.s.size():
			var dt: float = e.s[u][0] - prev[u][0]
			var dm: float = e.s[u][1] - prev[u][1]
			if dt != 0 or dm != 0:
				ch.append([u, dt, dm])
		changes.append(ch)
		prev = e.s

	groups = []
	group_of = []
	var g = null
	for i in ev.size():
		var e: Dictionary = ev[i]
		if g == null or g.ai != e.ai:
			g = {"ai": e.ai, "ph": e.ph, "who": e.who, "ev": [], "targets": [], "skill": "",
				"kind": "misc", "st": "", "phys": false, "int": false, "t": 0.0, "wait": 0.0,
				"ult": null, "fin": null, "foes": [], "allies": [], "min_t": 0.0, "big": true}
			groups.append(g)
		g.ev.append(i)
		group_of.append(g)
		var fx: String = e.get("fx", "")
		if fx == "ult":
			g.ult = e
		elif fx == "ult_clash":      # 11/28 받아치기 사선 컷인을 띄우는 묶음 —— 앞 고유기의 맞는 순간을 덮지 않게 기다린다 (_clash_cut_waits)
			g["clash_cut"] = true
		elif fx == "inyeon_fin" or fx == "inyeon_theme":
			g.fin = e
		elif fx == "skill":
			g.skill = e.name
			g["skind"] = str(e.get("kind", ""))
			var kq := _kit_of(e)      # 11/27 키트 장수의 Q · W · E —— 묶음을 시작할 때 칸 딱지 · 칸 색 고리 (_kit_cast)
			if not kq.is_empty() and str(kq.slot) in ["q", "w", "e"]:
				if not g.has("kits"):
					g["kits"] = []
				g.kits.append(kq)
				g["skill_slot"] = str(kq.slot)
		elif (fx == "phys" or fx == "int") and e.get("a") == g.who:
			if not g.targets.has(e.f):
				g.targets.append(e.f)
			g[fx] = true
		elif fx == "status" and g.st == "" and e.f != g.who:
			g.st = e.st
		# 고유기 이펙트를 뿌릴 곳 —— 적과 아군을 나눠 모은다
		var fk: String = e.get("f", "")
		if fk != "" and g.who != "" and (fk != g.who or fx == "heal"):
			var side: Array = g.foes if fk.substr(0, 1) != g.who.substr(0, 1) else g.allies
			if not side.has(fk):
				side.append(fk)
	if not rebuild:
		# 목표 길이에 맞춰 행동 간격을 벌리거나 좁힌다 (0.12~7배 —— 짧은 판은 늘리고, 긴 판은 행동을 촘촘히)
		# 턴 배율(Battle.turn_mul) 뒤로 같은 등급끼리 15턴 안팎 · 행동 약 270번이라 0.2배 근처가 된다
		var sched := 0.0
		for gr in groups if not _rt() else []:
			if gr.ph == "end":
				sched += 0.45
			elif gr.who != "":
				sched += STEP
		pace = clampf((target_len - OPEN) / maxf(1.0, sched), 0.12, 7.0) if target_len > 0 and not _rt() else 1.0
	var t := OPEN
	for gr in groups:
		if gr.who != "" and field.squads.has(gr.who):
			var cls: String = field.squads[gr.who].cls
			if gr.phys and (cls == "melee" or cls == "cav"):
				gr.kind = "melee"
			elif gr.phys and cls == "ranged":
				gr.kind = "volley"
			elif gr.phys or gr.int:
				gr.kind = "spell"
		if _rt():
			gr.t = OPEN_RT + float(ev[gr.ev[0]].get("tm", 0.0))
		elif gr.ph == "end":
			gr.t = t + 0.15 * pace
			t += 0.45 * pace
		elif gr.who == "":
			gr.t = t
		else:
			gr.t = t
			t += STEP * pace
	_mark_ult_big()
	# 유닛별 손실 예정 시각 —— 흘려 넣는 기간을 정한다
	loss_times = []
	for u in res.roster.size():
		loss_times.append([])
	for gr in groups:
		for i in gr.ev:
			for ch in changes[i]:
				if ch[1] < 0 and not loss_times[ch[0]].has(gr.t):
					loss_times[ch[0]].append(gr.t)
	for lt in loss_times:
		lt.sort()
	if not rebuild:
		shown = []
		drain = []
		src = []
		for c in cur:
			shown.append(c.duplicate())
			drain.append([0.0, 0.0])
			src.append("")
		rout_wait.clear()
		ambient.clear()
		for sq in field.order:
			ambient[sq.key] = OPEN + rng.randf_range(0.5, 2.5)
	else:
		for gr in groups:
			gr.t -= _shift
	plans.clear()
	for gr in groups:
		if gr.kind in ["melee", "volley", "spell"] and not gr.targets.is_empty():
			if not plans.has(gr.who):
				plans[gr.who] = []
			plans[gr.who].append([gr.t, gr.targets[0]])


# ───────── 재생 ─────────

## 11/19 전투 프레임 실측 —— 사용자 "여전히 전투에서 프레임 떨어진다" 인데 이 PC(내장 그래픽 포함)에서는 재현되지 않았다. 실제 기기의 수치를 받는다:
## 전투를 보는 동안 프레임 간격(실시간)을 세어, 끝나면 perf_sink(온라인이면 서버 기록 ev "perf")로 넘긴다. 판정 · 화면과 무관
static var perf_sink := Callable()
var _fr := {}
var _fr_last := 0


func _fr_reset() -> void:
	_fr = {"n": 0, "sum": 0.0, "max": 0.0, "n25": 0, "n50": 0, "lv_sum": 0, "lv_max": 0, "prof0": field.prof.duplicate() if field else {}}
	_fr_last = 0


func _fr_tick() -> void:
	var now := Time.get_ticks_usec()
	if _fr_last > 0 and not _fr.is_empty():
		var ms := (now - _fr_last) / 1000.0
		_fr.n += 1
		_fr.sum += ms
		_fr.max = maxf(_fr.max, ms)
		if ms > 25.0:
			_fr.n25 += 1
		if ms > 50.0:
			_fr.n50 += 1
		var lv: int = type2.load_lv if type2 != null else 0
		_fr.lv_sum += lv
		_fr.lv_max = maxi(_fr.lv_max, lv)
	_fr_last = now


## 이번 전투의 프레임 요약 —— {n 프레임 수, avg · max ms, s25 · s50 느린 프레임 %, lv 부하 단계 평균 · 최고, top 무거운 구간 ms/프레임, 기기 · 창 · 버전}
func frame_stats() -> Dictionary:
	if _fr.is_empty() or int(_fr.n) < 30:
		return {}
	var n := float(_fr.n)
	var top := []
	if field:
		for k in field.prof:
			if k != "_frames":
				top.append([str(k), snappedf((float(field.prof[k]) - float(_fr.prof0.get(k, 0))) / 1000.0 / n, 0.01)])
		top.sort_custom(func(x, y): return x[1] > y[1])
	return {"n": int(n), "avg": snappedf(_fr.sum / n, 0.01), "max": snappedf(_fr.max, 0.1), "s25": snappedf(_fr.n25 * 100.0 / n, 0.1), "s50": snappedf(_fr.n50 * 100.0 / n, 0.1),
		"lv": snappedf(_fr.lv_sum / n, 0.01), "lv_max": int(_fr.lv_max), "top": top.slice(0, 6), "units": field.order.size() if field else 0,
		"os": OS.get_name(), "dev": OS.get_model_name().left(40), "gpu": RenderingServer.get_video_adapter_name().left(40),
		"win": [get_window().size.x, get_window().size.y], "q": Settings.quality, "ver": Changelog.version()}


func _process(dt: float) -> void:
	var tv := Time.get_ticks_usec()
	if running and not finished:
		_fr_tick()
	else:
		_fr_last = 0
	if not _press.is_empty() and Time.get_ticks_msec() - _press[1] >= LONG_PRESS * 1000:
		var pp: Vector2 = _press[0]
		_press = []
		if field and field.flat != null:      # 2D 전장 —— 그려진 메달 자리에서 고른다. 아군 · 적군 모두 전투장수창 (11/9 사용자)
			var mq := hud.medal_at(pp)
			if mq == null and Type2View.painting_on() and type2 != null and type2.painting != null:
				mq = type2.painting.squad_at(pp)
			if mq and DB.C.has(mq.cid):
				UI.buzz(30)
				unit_requested.emit(mq.key)
		else:
			var sq := field.squad_at(pp) if field else null
			if sq:
				field.follow_squad(sq)
				UI.buzz(30)
				hud.announce("%s 따라가기" % sq.row.name, DB.PAL.gold)
	_process_inner(dt)
	_watch_stall()
	if field:
		field.pt("[화면전체]", tv)


func _process_inner(dt: float) -> void:
	if not running:
		return
	var sk := str(speed)
	speed_sec[sk] = float(speed_sec.get(sk, 0.0)) + dt
	if slow_t > 0:
		slow_t -= dt
	_freeze_cd -= dt
	# 11/5 사용자: 일기토 문구는 뺀다 (아무 효과가 없는데 기대하게 된다)
	_ace_cd -= dt
	_kill_cd -= dt
	_spot_step(dt)
	if _showdown and not finished and speed > 0:
		_sd_beat -= dt
		if _sd_beat <= 0.0:
			_sd_beat = lerpf(1.6, 1.0, _sd_k)      # 가까울수록 북이 빨라진다 (북 소리는 1초 간격이 한도)
			Sfx.play("drums", -3.0 + 3.0 * _sd_k, 0.0)
			hud.beat()
	if is_instance_valid(_tac_box):      # 11/16 군략 단계 공개 카드는 HUD 밖 위층이라 고유기 컷인 초상을 덮었다 —— 컷인 동안은 숨긴다
		_tac_box.visible = hud == null or hud.cut == null
	var spd := speed * (SLOW if slow_t > 0 else 1.0)
	if freeze_t > 0:
		freeze_t -= dt
		spd *= FREEZE_SPD
	# 11/4 개전 대기 —— 맞닿기 전까지는 빠르게 흘린다 (대열 칸을 키운 뒤 다가오기만 하는 3초가 길었다)
	if not _met:
		if field.order.any(func(q): return q.contact):
			_met = true
			_first_clash()
		elif clock > 0.3 and speed > 0:
			spd *= MARCH_SPD
	if _hold_t > 0.0 and not _met and speed > 0:
		if clock < ff_until or finished:
			_hold_t = 0.0
		else:
			_hold_t -= dt
			spd = 0.0
			if _hold_t <= 0.0:
				hud.announce("돌격!", Color("#ffd28a"))
				Sfx.play("horn", 2.0)
				field.shake = maxf(field.shake, 0.6)
	if clock < ff_until:
		spd = FF_SPD      # 관전 빨리 감기 —— 느린 화면 · 멈칫도 건너뛴다
	field.time_scale = spd
	field.active = is_visible_in_tree()
	var d := dt * spd
	clock += d
	field.clock = clock
	var t0 := Time.get_ticks_usec()
	if _rt():
		field.follow_track(res.track, clock - OPEN_RT)
	else:
		field.direct(plans)
	_ambient_fire()
	t0 = field.pt("지휘", t0)
	field.step(d)
	t0 = Time.get_ticks_usec()
	# 11/26 사용자: "응답 못 받는 것처럼 이동만 하다가 받는 순간 와라라라 진행" —— 맨 앞 고유기 묶음이 컷인 · 슬로모션 · 받아치기 간격을 기다리는 동안
	# 그 뒤의 평범한 공격 묶음까지 줄 서서 기다렸다 (부대는 기록된 길을 계속 가 이동만 보이고, 풀리면 밀린 공격이 한 프레임에 터졌다).
	# 기다리는 것은 고유기(· 인연기 마무리) 묶음뿐 —— 그들끼리는 차례를 지키고, 나머지 묶음은 제 시각에 지나간다 (_ahead = 앞질러 시작한 묶음 번호)
	var hold := false
	var gj := gi
	while gj < groups.size() and groups[gj].t <= clock:
		if not _ahead.has(gj):
			var gq: Dictionary = groups[gj]
			if (gq.ult != null or gq.fin != null) and (hold or _ult_waits(gq)):
				hold = true
			elif bool(gq.get("clash_cut", false)) and (hold or _clash_cut_waits()):      # 11/28 받아치기 컷인 묶음도 차례를 지킨다 (뒤의 묶음 고유기는 컷인 뒤에)
				hold = true
			else:
				_start_group(gq)
				_ahead[gj] = true
		gj += 1
	while _ahead.has(gi):
		_ahead.erase(gi)
		gi += 1
	for g in pending.duplicate():
		if clock >= g.min_t and (field.arrived(g.who) or clock >= g.wait):
			pending.erase(g)
			_release(g, clock)
	t0 = field.pt("감독·묶음", t0)
	while not due.is_empty() and due[0][0] <= clock:
		_apply(due.pop_front()[1])
	t0 = field.pt("감독·사건", t0)
	_drain_step(d)
	t0 = field.pt("감독·흘림", t0)
	_lead_step()
	field.pt("감독", t0)
	if not finished and gi >= groups.size() and pending.is_empty() and due.is_empty() and not _draining():
		if finish_t < 0:
			finish_t = clock + 1.0
		elif clock >= finish_t and (not Type2View.painting_on() or type2 == null or type2.painting == null or not type2.painting.has_unsettled_casualties()):
			_finish()
	var t2v = field.flat if field.flat != null and field.flat.get("load_lv") != null else null
	if t2v == null or t2v.gate("hud", dt, 0.0 if int(t2v.load_lv) < 2 else 1.0 / 30.0):
		hud.queue_redraw()      # 11/6 부하 조절 2단계면 HUD 를 30Hz 로 (11/19 실제 경과 시간 기준)


## 고유기 묶음이 지금 기다려야 하는가 —— 컷인은 한 번에 하나 (앞 연출이 끝날 때까지. 11/22 가벼운 고유기는 큰 컷인이 덮고 있을 때만),
## 11/26 받아치기 묶음은 한 번에 터지지 않고 CLASH_STAGGER 간격으로 차례로. 인연기 마무리(fin)는 앞의 고유기가 기다릴 때만 함께 기다린다 (hold)
func _ult_waits(g: Dictionary) -> bool:
	if g.ult == null:
		return false
	if (slow_t > 0 or hud.cut != null) and (bool(g.get("big", true)) or hud.cut != null):
		return true
	if hud._clash_q != null:      # 11/28 걷힌 컷인 뒤에 받아치기 컷인이 줄 서 있다 —— Hud._process 가 화면보다 늦게 돌아, 그 사이 시작한 고유기의 맞는 순간을 컷인이 덮었다
		return true
	return clock < _clash_gap_until and bool(g.ult.get("clash", false))


## 11/28 받아치기 컷인(ult_clash)이 든 묶음이 지금 기다려야 하는가 —— 다른 컷인이 떠 있거나(받아치기 컷인끼리는 덮어썼다),
## 막 시작한 고유기가 아직 맞는 순간 · 첫 터짐을 보이기 전이면 (사선 컷인이 화면을 덮어 그 고유기 이펙트가 빠진 것처럼 보였다)
func _clash_cut_waits() -> bool:
	if not Type2View.painting_on():      # 사선 컷인은 삽화 화면만
		return false
	return hud.cut != null or hud._clash_q != null or clock < _ult_imp_until


## 전환점 (11/4 연출 점검) —— 화면에 보이는 병력 비율이 뒤집히는 순간 "전세 역전!" (한 판 둘까지)
func _lead_step() -> void:
	if finished or clock < 3.0:
		return
	var tA := 0.0
	var tB := 0.0
	for u in shown.size():
		if cur[u][0] > 0.0:
			if res.roster[u].camp == "A": tA += shown[u][0]
			else: tB += shown[u][0]
	if tA + tB <= 0.0:
		return
	var r := tA / (tA + tB)
	_tot0 = maxf(_tot0, tA + tB)
	_showdown_step(tA, tB)
	var cs := 1 if r >= CRUSH else (-1 if r <= 1.0 - CRUSH else 0)
	if cs != 0 and not _crush.has(cs) and _met and hud.cut == null:      # 12/2 사용자: 흥미진진하게 —— 한쪽이 크게 앞서는 순간도 알린다
		_crush[cs] = true
		hud.announce("아군 압도!" if cs == 1 else "적군 압도…", Color("#ffd257") if cs == 1 else Color("#ff7a66"))
	var now := 1 if r >= LEAD_ON else (-1 if r <= 1.0 - LEAD_ON else 0)
	if now == 0 or now == _lead:
		return
	var was := _lead
	_lead = now
	if was == 0 or _turns_n >= 2:
		return
	_turns_n += 1
	if now == 1:
		hud.announce("전세 역전!", Color("#ffd257"))
		hud.flash(Color(1.0, 0.85, 0.4))
		Sfx.play("horn", 2.0)
	else:
		hud.announce("전세가 기운다…", Color("#ff7a66"))
		Sfx.play("rout", -4.0)
	impact(0.12, 0.8)


## 궁병·지략 계열은 제 차례 사이에도 쉬지 않고 쏘고 던진다 (피해는 엔진 이벤트 때만 들어간다)
func _ambient_fire() -> void:
	if finished or Type2View.painting_on():
		# 삽화 전장의 사격·시전 자세는 실제 공격 묶음에서만 시작한다.
		return
	for sq in field.order:
		if not sq.alive or sq.state == "flee" or (sq.cls != "ranged" and sq.cls != "caster"):
			continue
		if clock < ambient.get(sq.key, 0.0):
			continue
		ambient[sq.key] = clock + rng.randf_range(2.2, 3.6)      # 11/4 저녁 북적임으로 1.4~2.4 까지 줄였다가 번쩍거림으로 되돌림
		var p: Array = plans.get(sq.key, [])
		if p.is_empty() or not field.squads.has(p[0][1]) or not field.squads[p[0][1]].alive:
			continue
		if sq.cls == "ranged":
			field.volley(sq.key, [p[0][1]], true)
			Sfx.play("arrow", -7.0)      # 자유 사격은 작게
		else:
			field.cast(sq.key, [p[0][1]], "", true)


## 고유기 기 모으기 예고 —— 맞을 곳을 붉게(적) · 푸르게(아군) 깔고, 적이면 크게 알리고 방진 버튼을 깜빡인다
static func warning_shapes(e: Dictionary) -> Array:
	if not e.get("warn_shapes", []).is_empty():
		return e.warn_shapes
	# Previous server/replay formats only provided per-target markers.
	var shapes := []
	for w in e.get("warn", []):
		shapes.append({"k": "circle", "x": w.x, "y": w.y, "r": w.r})
	return shapes


func _ult_warn(e: Dictionary) -> void:
	if bool(e.get("mini", false)):
		# 미니는 짧은 준비만 한다. 중앙 운기 줄과 전장 전체 연출 대기는 만들지 않는다.
		return
	var mine: bool = str(e.a).begins_with("A")
	var wait: float = e.get("wait", 2.5)
	var col := Color("#6fb0ff") if mine else Color("#ff4a3a")
	for shape in warning_shapes(e):
		field.area_mark(shape, col, wait + 0.3)
	if field.squads.has(e.a):
		field.skill_fx(e.a)
	var who: String = res.roster[idx_of[e.a]].name if idx_of.has(e.a) else ""
	# 11/7 사용자: "기를 모은다 —— 2.5초" 글 대신 작은 장수 이름 · 붓글씨 기술명 · 차오르는 고리 · 「운기」 (Hud.charge_start —— 아군은 늘, 적은 직접 지휘 때만 보인다)
	hud.charge_start(e.a, who, e.name, wait, mine)
	var kq := _kit_of(e)      # 11/27 키트 R 예고 —— 기 모으기 줄의 장수 이름 앞에 R 딱지 (받아치기 컷인도 이 기록으로 ◆ 를 붙인다)
	if not kq.is_empty():
		_kit_warn[str(e.a)] = kq
		if hud.charges.has(e.a):
			hud.charges[e.a]["kit"] = kq
	_wind_mark(e)
	_yeon_used.erase(e.a)      # 새 합동 —— 투게더 멘트 겹침 기록을 비운다
	if field.flat != null and field.flat.has_method("ult_hold"):      # 11/11 기 모으는 동안 기본 행동 연출을 줄인다 (고유기가 주인공)
		field.flat.ult_hold(wait + 0.6)
	if not mine:
		warn_until = clock + wait
		warn_key = e.a
		if direct:
			UI.buzz(40)
		warn_name = "%s 『%s』" % [who, e.name]


## 11/11 인연 합동 —— 대표가 기를 모으는 동안 같은 인연의 장수가 합류한다. 그 장수도 기 모으기 표시(작은 줄 『인연』 · 장수 · 차오르는 고리) · 맞을 곳 표시
## 터질 때는 대표의 컷인 옆에 작은 초상으로 함께 선다 (_start_ult · Hud._draw_cut)
func _ult_join(e: Dictionary) -> void:
	var mine: bool = str(e.a).begins_with("A")
	var wait: float = e.get("wait", 1.5)
	var col := Color("#6fb0ff") if mine else Color("#ff4a3a")
	for shape in warning_shapes(e):
		field.area_mark(shape, col, wait + 0.3)
	if field.squads.has(e.a):
		field.skill_fx(e.a)
	var who: String = res.roster[idx_of[e.a]].name if idx_of.has(e.a) else ""
	var jcid: String = field.squads[e.a].cid if field.squads.has(e.a) else ""
	var say := _yeon_pick(e.a, str(e.get("lead", "")), str(e.get("inyeon", "")))
	hud.charge_start(e.a, who, e.name, wait, mine, str(e.get("inyeon", "")), jcid, say[0], say[1])
	_wind_mark(e)
	Sfx.play("skill", -9.0)


## 11/11 투게더 멘트 표 (data/inyeon_lines.json) —— 한 번 읽어 둔다. 없으면 빈 사전(멘트 없이 연출만)
static func yeon_table() -> Dictionary:
	if _yeon_tbl.is_empty():
		var f := FileAccess.open(YEON_LINES_PATH, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text()) if f != null else null
		_yeon_tbl = d if d is Dictionary else {"bold": [], "polite": [], "by_inyeon": {}}
	return _yeon_tbl


## 합류자의 멘트 [글, 말투(0 호방 · 1 정중), 출처("pair" 짝 · "story" 인연 · "tone" 말투 풀)] —— 병종이 책사 · 유생 · 모사면 정중, 아니면 호방.
## 11/12 서사 개편 —— 우선순위: ① 짝 멘트(pairs["합류자>대표"], 인물 이름 · 확률 1) ② 인연 이야기 멘트(by_inyeon) ③ 말투 풀(bold · polite).
## 시드 · 대표 · 합류자 key 의 해시로 고르므로(전투 난수 안 씀) 한 판 안에서 늘 같고, 같은 합동 안에서는 같은 말이 겹치지 않는다(겹치면 다음 단계에서 고른다).
## 합류자가 둘이면 각자 자기 짝 키로 따로 고른다 (서로의 짝이 아니라 대표와의 짝)
func _yeon_pick(key: String, lead: String, inyeon: String) -> Array:
	var cid: String = field.squads[key].cid if field.squads.has(key) else ""
	var tone := 1 if cid != "" and DB.C.has(cid) and DB.INT_TAGS.has(DB.C[cid].tag) else 0
	var used: Array = _yeon_used.get(lead, [])
	# 11/15 사용자 "같은 인연멘트만 반복되지 않도록" —— 같은 짝이 한 판에서 또 나서면 다음 멘트로 돌리고(turn), 지난번에 한 말은 피한다.
	# 횟수는 화면(BattleView)만 센다 —— 전투 계산 · 난수와 무관
	var slot := "%s>%s|%s" % [key, lead, inyeon]
	var turn := int(_yeon_turn.get(slot, 0))
	var avoid: Array = used.duplicate()
	if _yeon_last.has(slot):
		avoid.append(_yeon_last[slot])
	var pick := yeon_choose(yeon_table(), int(_p.get("seed", 0)), lead, key, _yeon_person(key), _yeon_person(lead), inyeon, tone, avoid, turn)
	_yeon_turn[slot] = turn + 1
	if str(pick[0]) != "":
		used.append(pick[0])
		_yeon_used[lead] = used
		_yeon_last[slot] = pick[0]
	_yeon_say[key] = pick + [lead, cid]      # 누구에게(대표) · 누가(카드) 한 말인지 함께 —— 컷인이 다른 짝의 말을 꺼내 쓰지 않게
	return pick


## 부대 key -> 인물 이름 (DB.person). 없으면 ""
func _yeon_person(key: String) -> String:
	var cid: String = field.squads[key].cid if field.squads.has(key) else ""
	return DB.person(cid) if cid != "" and DB.C.has(cid) else ""


## 멘트 고르는 순수 함수 (tests/inyeon_lines 가 직접 부른다) —— tbl: yeon_table() · jp/lp: 합류자 · 대표 인물 이름 · used: 이번 합동에서 이미 쓴 말.
## 단계마다 안 쓴 말을 해시 자리부터 찾고, 그 단계가 다 쓰였으면 다음 단계로 (셋 다 쓰였으면 처음 단계 해시 자리 그대로)
## turn (11/15): 같은 짝이 이번 전투에서 이미 말한 횟수 —— 해시 자리를 그만큼 밀어 나설 때마다 다음 멘트가 나온다
static func yeon_choose(tbl: Dictionary, seed_: int, lead: String, key: String, jp: String, lp: String, inyeon: String, tone: int, used: Array, turn := 0) -> Array:
	var h := ("%d|%s|%s" % [seed_, lead, key]).hash() + maxi(turn, 0)
	var tiers := []
	var pair: Array = tbl.get("pairs", {}).get("%s>%s" % [jp, lp], []) if jp != "" and lp != "" else []
	if not pair.is_empty():
		tiers.append(["pair", pair])
	var story: Array = tbl.get("by_inyeon", {}).get(inyeon, [])
	if not story.is_empty():
		tiers.append(["story", story])
	var pool: Array = tbl.get("polite" if tone == 1 else "bold", [])
	if not pool.is_empty():
		tiers.append(["tone", pool])
	if tiers.is_empty():
		return ["", tone, ""]
	for t in tiers:
		var lines: Array = t[1]
		for i in lines.size():
			var s := str(lines[(h + i) % lines.size()])
			if not used.has(s):
				return [s, tone, t[0]]
	var f: Array = tiers[0][1]
	return [str(f[h % f.size()]), tone, tiers[0][0]]


## 11/25 고유기 받아치기 —— 사선(11시 → 5시) 분할 컷인. 아군은 늘 7시(왼쪽 아래) · 적은 늘 1시(오른쪽 위), 각 진영 가장 높은 등급이 크게 (Hud._draw_clash)
func _ult_clash(e: Dictionary) -> void:
	if not Type2View.painting_on():
		return
	var sides := {"A": [], "B": []}
	var keys: Array = [str(e.a)]
	var nms: Array = [str(e.get("name", ""))]
	var by: Array = e.get("by", [])
	var bn: Array = e.get("by_names", [])
	for i in by.size():
		keys.append(str(by[i]))
		nms.append(str(bn[i]) if i < bn.size() else "")
	for i in keys.size():
		var k: String = keys[i]
		if not field.squads.has(k):
			continue
		var sq: Squad = field.squads[k]
		var who: String = res.roster[idx_of[k]].name if idx_of.has(k) else sq.row.name
		# 11/26 사용자: "받아치기도 대사 해줘" —— 장수의 고유기 외침을 짧은 한마디로 (말풍선과 같은 표 · Hud.short_shout)
		var say := Hud.short_shout(DB.person(sq.cid), str(DB.ult_of(sq.cid).get("shout", "")) if DB.has_ult(sq.cid) else "")
		var ckq: Dictionary = _kit_warn.get(k, {})      # 11/27 키트 R —— 큰 초상 모서리에 R 딱지 (기 모으기에서 읽은 강화 여부, 없으면 카드 · 명단으로 판단)
		if ckq.is_empty():
			ckq = KitFx.resolve({"fx": "ult", "name": nms[i]}, sq.cid)
			if not ckq.is_empty() and (_kit_ups.get(k, []) as Array).has("r"):
				ckq["up"] = true
		sides["A" if k.begins_with("A") else "B"].append({"k": sq.cid, "who": who, "name": nms[i], "tier": int(sq.tier), "first": i == 0, "say": say.strip_edges(), "kit": ckq})
	if sides.A.is_empty() or sides.B.is_empty():
		return
	for cp in ["A", "B"]:
		sides[cp].sort_custom(func(x, y): return x.tier > y.tier if x.tier != y.tier else (x.first and not y.first))
	# 11/26 받아치기 연쇄 —— 묶음 장수가 모은 인연 짝을 그 진영 곁 초상으로, 인연 이름을 이름 띠 옆에
	var yeon := {"A": "", "B": ""}
	var ch: Dictionary = e.get("chain", {})
	for lk in ch:
		var cp2 := "A" if str(lk).begins_with("A") else "B"
		yeon[cp2] = str(ch[lk].get("n", ""))
		for mk in ch[lk].get("m", []):
			if field.squads.has(str(mk)):
				var ms: Squad = field.squads[str(mk)]
				sides[cp2].append({"k": ms.cid, "who": ms.row.name, "name": "", "tier": int(ms.tier), "first": false, "join": true})
	hud.clash_cutin(sides.A, sides.B, str(e.a).begins_with("A"), yeon)
	Sfx.play("skill", -4.0)
	# 11/26 사용자: "받아치기 이펙트가 생략되는 듯" —— 컷인(1.4초)이 화면을 덮는 동안 전투가 제 속도로 흘러, 걷히면 양쪽 고유기와 밀린 공격이 한꺼번에 터졌다.
	# 큰 컷인처럼 그동안 전투를 늦춘다 (온라인 재생도 큰 컷인에서 같은 슬로모션을 쓴다)
	if speed > 0:
		slow_t = maxf(slow_t, CLASH_T + 0.1)


func _ult_cut(e: Dictionary) -> void:
	var f: String = e.get("f", "")
	if f == warn_key:
		warn_until = -1.0
	hud.charge_end(f)      # 기 모으기 표시도 걷는다
	_winding.erase(f)
	# 11/2 사용자: 맞받아치기 · 끊었다 같은 큰 글씨는 이상하다 → 띄우지 않는다
	if field.squads.has(f):
		field.squads[f].hurt = 1.0
	slow_t = maxf(slow_t, 0.6)


## 기술 · 고유기 범위를 땅에 깐다 (실시간 엔진이 사건에 area 를 적는다)
func _show_areas(g: Dictionary) -> void:
	for i in g.ev:
		var e: Dictionary = res.ev[i]
		if Type2View.painting_on() and (e.has("sea_duration") or e.has("sea_targets")):
			continue
		if e.has("area"):
			var col: Color = Color("#ffd257") if e.get("fx") == "ult" else (Color("#6fb0ff") if str(e.get("a", "A")).begins_with("A") else Color("#ff6a5a"))
			for sh in e.area:
				field.area_mark(sh, col, 1.4 if e.get("fx") == "ult" else 1.0)


# ───────── 11/27 장수 키트 Q · W · E · R · P —— 칸이 보이는 발동 표시 (삽화 화면만) ─────────
# 사용자: 「아 쟤가 q 스킬이 발동이 됐구나, e 가 발동이 됐구나를 알 수 있어야 함」. 등급 · 진영 상위 둘 제한 없이 키트 장수의 기술 전부.
#   머리 위 딱지 [칸 글자] 기술 이름 (Hud.kit_tag) + 삽화의 칸 색 고리 · 번쩍임 · 맞은 표식 (scripts/field/painted_kit.gd)
#   R 은 기존 컷인 · 말풍선 · 기 모으기 줄에 딱지를 붙인다. P 는 개전 알림 · 개성 말풍선
# 사건에서 읽는 것 (11/27 저녁 새 방식 —— scripts/kit.gd 「새 방식」):
#   "slot" ("q"|"w"|"e"|"r"|"p") —— 없으면 대비책 (KitFx.resolve: 기술 이름 = Kit.cell(카드, 칸).n)
#   "up": true —— 강화된 칸의 발동: 딱지에 겹테두리 + ◆, 시전 이펙트가 조금 더 세다. (buff · debuff 사건의 up 은 「올림」 뜻이라 명단의 "kit" 으로 판단)
#   "kup": 강화 이름 —— 강화 효과가 실제로 발동: 받은 부대(f, 없으면 시전 부대) 위에 「연참!」 처럼 칸 색 큰 글씨 + 큰 번쩍임 (_kit_kup)
#   "push": true —— 그 사건의 f 부대가 밀려났다 (엔진이 주면 읽는다. 없으면 밀어내는 강화의 kup 사건으로 판단) → 흙먼지 · 속도선, 돌아서 걷지 않는다 (_kit_shove)

## 그 사건이 어느 칸의 발동인가 —— {slot, up, name, key}. 아니면 빈 사전
## key 는 그 칸을 쓴 부대: 기술 · 고유기는 사건의 a, 개성 말풍선(sig)은 버프 f · 디버프 a · 치료 healer
func _kit_of(e: Dictionary) -> Dictionary:
	if not Type2View.painting_on() or field == null:
		return {}
	var fx := str(e.get("fx", ""))
	var key := str(e.get("a", ""))
	if bool(e.get("sig", false)):
		if fx == "heal":
			key = str(e.get("healer", e.get("f", "")))
		elif fx != "debuff" or key == "":
			key = str(e.get("f", ""))
	if key == "":
		key = str(e.get("who", ""))
		if key == "":
			key = str(e.get("f", ""))
	var sq: Squad = field.squads.get(key)
	if sq == null:
		return {}
	var kq: Dictionary = KitFx.resolve(e, sq.cid)
	if not kq.is_empty():
		kq["key"] = key
		if (_kit_ups.get(key, []) as Array).has(kq.slot):      # 명단의 강화 칸 (사건에 up 이 없거나 읽을 수 없는 buff 꼴일 때)
			kq["up"] = true
	return kq


## 칸 발동 하나를 화면에 —— 머리 위 딱지(tag) + 삽화의 칸 색 고리 · 맞은 표식 (dsts 는 맞을 부대, delay 는 맞는 순간까지 · wait 는 뜨기까지)
func _kit_show(kq: Dictionary, dsts: Array, delay: float, tag := true, wait := 0.0) -> void:
	if kq.is_empty() or not field.squads.has(str(kq.get("key", ""))):
		return
	var slot := str(kq.slot)
	var up := bool(kq.get("up", false))
	if tag:
		wait = hud.kit_tag(str(kq.key), slot, str(kq.name), up, wait)      # P 는 차례를 기다릴 수 있다 —— 삽화 고리도 같은 때에
		if wait < 0.0:
			return
	kit_seen[slot] = int(kit_seen.get(slot, 0)) + 1
	if up:
		kit_seen["up"] = int(kit_seen.get("up", 0)) + 1
	if type2 != null and type2.painting != null:
		type2.painting.kit.add(str(kq.key), slot, up, dsts, delay, wait)


## 키트 장수의 기술 묶음을 시작한다 —— 묶음 주인이 쓴 기술이면 그 묶음이 친 부대(없으면 영향을 받은 적 · 아군)가 대상
func _kit_cast(g: Dictionary, delay: float) -> void:
	for kq: Dictionary in g.get("kits", []):
		var dsts: Array = []
		if str(kq.key) == str(g.who):
			dsts = g.targets if not g.targets.is_empty() else g.foes + g.allies
		_kit_show(kq, dsts, delay)


## 강화 효과가 실제로 발동한 사건("kup": 강화 이름) —— {name, slot, src(시전 부대), dst(받은 부대)}. 칸은 사건의 slot, 없으면 시전 부대 카드의 강화 이름에서 찾는다
func _kit_kup_of(e: Dictionary) -> Dictionary:
	var nm := str(e.get("kup", ""))
	if nm == "" or not Type2View.painting_on() or field == null:
		return {}
	var slot := str(e.get("slot", ""))
	var src := ""
	for k in [e.get("a", ""), e.get("healer", ""), e.get("from", ""), e.get("who", ""), e.get("f", "")]:
		var ks := str(k)
		if ks == "" or not field.squads.has(ks):
			continue
		var s := KitFx.up_slot(field.squads[ks].cid, nm)
		if s != "":
			src = ks
			if not Kit.SLOT_N.has(slot):
				slot = s
			break
		if src == "":
			src = ks      # 강화 이름을 못 찾아도 맨 앞 후보를 시전 부대로
	if not Kit.SLOT_N.has(slot):      # 사건에 적힌 부대에서 못 찾았다 —— 전장의 키트 장수 가운데 그 강화 이름을 가진 장수
		for sq: Squad in field.order:
			var s2 := KitFx.up_slot(sq.cid, nm)
			if s2 != "":
				slot = s2
				src = sq.key
				break
	var dst := str(e.get("f", ""))
	if not field.squads.has(dst):
		dst = src
	if dst == "":
		return {}
	return {"name": nm, "slot": slot if Kit.SLOT_N.has(slot) else "", "src": src, "dst": dst}


## 강화 효과 발동을 화면에 —— 받은 부대 머리 위 「강화 이름!」 (Hud.kit_pop) + 삽화의 큰 번쩍임 · 두 겹 고리 (KitFx.add_burst). 밀어내는 강화면 밀려남 연출도
func _kit_kup(e: Dictionary) -> void:
	var kk := _kit_kup_of(e)
	if kk.is_empty():
		return
	hud.kit_pop(str(kk.dst), str(kk.slot), str(kk.name))
	kit_seen["kup"] = int(kit_seen.get("kup", 0)) + 1
	if type2 != null and type2.painting != null:
		type2.painting.kit.add_burst(str(kk.dst), str(kk.slot), str(kk.src))
	if not e.has("push") and str(kk.src) != str(kk.dst) and field.squads.has(str(kk.src)) and str(kk.slot) != "" \
			and KitFx.up_pushes(field.squads[str(kk.src)].cid, str(kk.slot)):
		_kit_shove(str(kk.dst), str(kk.src))


## 부대가 밀려났다 —— 밀린 쪽은 길 기록(다음 0.4초 동안 간 쪽)에서 읽고, 거의 안 움직였으면 민 부대의 반대쪽
func _kit_shove(key: String, from_key := "") -> void:
	if type2 == null or type2.painting == null or not field.squads.has(key):
		return
	var dir := Vector2.ZERO
	var tr: Array = res.get("track", []) if _rt() else []
	var ui := int(idx_of.get(key, -1))
	if not tr.is_empty() and ui >= 0:
		var t := clock - OPEN_RT
		var lo := 0
		var hi := tr.size() - 1
		while lo < hi:
			var mid := (lo + hi + 1) / 2
			if float(tr[mid][0]) <= t:
				lo = mid
			else:
				hi = mid - 1
		var a: Array = tr[lo][1]
		var b: Array = tr[mini(lo + 1, tr.size() - 1)][1]
		if ui < a.size() and ui < b.size():
			dir = Vector2(float(b[ui][0]) - float(a[ui][0]), float(b[ui][1]) - float(a[ui][1]))
	if dir.length() < 6.0 and field.squads.has(from_key):
		dir = field.squads[key].pos - field.squads[from_key].pos
	if dir.length() < 0.5:
		return
	type2.painting.kit.add_shove(key, dir)
	kit_seen["shove"] = int(kit_seen.get("shove", 0)) + 1


## 판을 깔기 전 —— 지난 판 기록을 비우고 명단에서 강화한 칸을 읽는다 (roster 줄의 "kit": 새 형식 [칸 …] · 옛 형식 {칸: [강화 id …]} 모두 Kit.ups_of 가 읽는다)
func _kit_reset() -> void:
	_kit_warn.clear()
	_kit_ups.clear()
	kit_seen.clear()
	_kit_p_ev = false
	if not Type2View.painting_on():
		return
	for row in res.get("roster", []):
		if row is Dictionary and row.has("kit"):
			var cid := str(row.get("id", ""))
			var ups: Array = Kit.ups_of({cid: row.kit}, cid)
			if not ups.is_empty():
				_kit_ups[str(row.key)] = ups
	for e in res.ev:
		if str(e.get("slot", "")) == "p":
			_kit_p_ev = true
			break


## 개전 —— 이번 판 키트 장수의 칸 이름 · 강화 이름 글자를 미리 찍어 두고, 엔진이 "slot": "p" 사건을 주지 않는 결과(옛 서버)면 대비책으로
## 키트 장수마다 머리 위에 [P] 고유 특기 이름을 차례로 띄운다 (개전 1초 뒤부터 · 아군 먼저 · 0.14초 간격)
func _kit_open() -> void:
	if not Type2View.painting_on():
		return
	hud.kit_prewarm = [["QWERP◆", Hud.KIT_FS], ["◆!", Hud.KIT_POP_FS]]      # 딱지 글자는 처음 뜰 때 글리프를 만든다 —— 미리 한 번 찍는다 (Hud._draw)
	var kits: Array = field.order.filter(func(sq): return DB.C.has(sq.cid) and Kit.on(sq.cid))
	for sq: Squad in kits:
		for s in Kit.SLOTS:
			var cell: Dictionary = Kit.cell(sq.cid, s)
			var sn := str(cell.get("n", Kit.slot_def(sq.cid, s).get("name", "")))
			if sn != "":
				hud.kit_prewarm.append([sn, Hud.KIT_FS])
			if (_kit_ups.get(sq.key, []) as Array).has(s) and cell.get("up") is Dictionary:
				hud.kit_prewarm.append([str(cell.up.get("n", "")), Hud.KIT_POP_FS])
	if _kit_p_ev:
		return
	var list: Array = kits.filter(func(sq): return Kit.p_name(sq.cid) != "")
	list.sort_custom(func(x, y): return x.camp < y.camp if x.camp != y.camp else int(x.row.slot) < int(y.row.slot))
	for sq: Squad in list:
		_kit_show({"key": sq.key, "slot": "p", "name": Kit.p_name(sq.cid), "up": (_kit_ups.get(sq.key, []) as Array).has("p")}, [], 0.0, true, 1.0)      # 간격은 Hud.kit_tag 가 벌린다 (KIT_P_STEP)


func _start_group(g: Dictionary) -> void:
	_show_areas(g)
	if Type2View.painting_on() and type2 != null and type2.painting != null:
		type2.painting.prepare_attack(g.who, g.targets, g.kind)
	for i in g.ev:
		var e: Dictionary = res.ev[i]
		match e.get("fx", ""):
			"ult_warn":
				_ult_warn(e)
			"ult_dash":      # 11/17 돌격 고유기 —— 실제로 달려가는 동안 속도선 · 흙먼지
				if Type2View.painting_on() and type2 != null and type2.painting != null:
					type2.painting.add_ult("charge", str(e.get("a", "")), [str(e.get("f", ""))], [], Color("#ffd257"), "dash")
			"ult_join":
				_ult_join(e)
			"ult_cut":
				_ult_cut(e)
			"ult_clash":      # 11/25 고유기 받아치기 —— 사선 분할 컷인 (삽화 화면만)
				_ult_clash(e)
	if g.ult != null and field.squads.has(g.who):
		_start_ult(g)
		return
	if g.fin != null:      # 11/12 인연기 —— 합동 고유기들이 다 꽂힌 뒤에 터진다 (연출은 _apply 의 "inyeon_fin")
		g.kind = "misc"
		g.min_t = clock + FIN_DELAY
		_release(g, clock + FIN_DELAY)
		return
	if g.skill != "":
		field.skill_fx(g.who)
		if Type2View.painting_on() and type2 != null and type2.painting != null:      # 11/23 삽화 화면 —— 기술마다 이펙트 (맞는 순간에 맞춰 늦춘다)
			type2.painting.add_skill(g.skill, g.who, g.targets, str(g.get("skind", "")), float({"volley": 0.55, "spell": 0.45}.get(g.kind, 0.1)), str(g.get("skill_slot", "")))
			_kit_cast(g, float({"volley": 0.55, "spell": 0.45}.get(g.kind, 0.1)))      # 11/27 키트 장수 —— 칸 딱지 · 칸 색 고리 · 맞은 표식
		var asq: Squad = field.squads.get(g.who)
		# 11/4 연출 점검: 5일차 한 판에 기술 현판 45~89장 —— 현판은 초월 이상과 진영 상위 둘(hud._emph)만, 나머지는 작은 글씨
		var star: bool = asq != null and (asq.tier >= 6 or hud._emph.get(g.who, 0) > 0)
		if star:
			hud.skill_banner(g.who, g.skill)
		else:
			hud.float_text(g.who, g.skill, Color("#e8d6a8"), 11)
		field.skill_hit_fx(g.targets, g.kind == "spell")
		# 11/3 에이스(불멸 · 신화) 장수 기술 —— 카메라가 잠깐 다가간다 (6초에 한 번까지, 직접 보고 있는 부대가 없을 때)
		# 11/4 고유기 없는 초반(2일차)에도 '내 장수' 순간이 있도록 —— 진영 1등 장수도
		if asq and (asq.tier >= 7 or hud._emph.get(g.who, 0) == 1) and _ace_cd <= 0 and speed > 0 and field.follow == null:
			_ace_cd = 6.0
			field.cinematic(asq, 1.1)
			spotlight(asq, 0.75)
	match g.kind:
		"melee":
			if _rt():
				field.clash(g.who, g.targets[0], g.skill != "")       # 실시간 엔진은 맞닿았을 때만 친다 —— 이미 붙어 있다
				_release(g, clock + (0.12 if Type2View.painting_on() else 0.0))
			else:
				field.order_melee(g.who, g.targets[0])
				g.wait = clock + MELEE_WAIT
				pending.append(g)
		"volley":
			field.volley(g.who, g.targets, false, g.skill != "")
			Sfx.play("arrow", 2.0 if g.skill != "" else 0.0)      # 11/4 사용자: 궁병 화살 소리 (시위 + 쉭, tools/scripts/make_arrow_sfx.py)
			_release(g, clock + 0.72)
		"spell":
			field.cast(g.who, g.targets, g.st)
			_release(g, clock + 0.6)
		_:
			_release(g, clock)


## 집중 비네트 (11/3 사용자) —— 0.12초에 어두워져 잠깐 머물고 0.3초에 걸쳐 걷힌다. 시전 부대 병사는 그동안 밝게(War3D.focus_sq)
## 첫 격돌 (11/5 사용자: 초중반이 허전하다) —— 양군이 처음 맞닿는 순간 띠 · 짧은 멈춤 · 흔들림 · 북
func _first_clash() -> void:
	if finished or not is_visible_in_tree():
		return
	hud.announce("선봉 격돌!", Color("#ffd28a"))
	impact(0.12, 1.4)
	Sfx.play("drums")      # 11/5 사용자: 함성은 불쾌하다 —— 소리 파일까지 뺐다
	for q in field.order:
		if q.contact and q.engaged != null:
			field.clash(q.key, q.engaged.key, true)


## 일기토 —— 장수(고급 이상)끼리 맞붙고 두 장수가 가까우면 한 번 이름을 띄우고 짧게 비춘다. 짝마다 한 번, 한 판 셋까지, 6초 간격
func _duel_step() -> void:
	if not _met or finished or _duel_cd > 0.0 or _duels.size() >= 3 or freeze_t > 0.0 or hud.cut != null:
		return
	for q in field.order:
		var e: Squad = q.engaged
		if q.camp != "A" or not q.contact or e == null or not e.alive or q.general == null or e.general == null:
			continue
		if not q.general.alive or not e.general.alive or maxi(q.tier, e.tier) < 4:
			continue
		var k: String = q.key + "|" + e.key
		if _duels.has(k) or q.general.pos.distance_to(e.general.pos) > 60.0:
			continue
		_duels[k] = true
		_duel_cd = 6.0
		hud.announce("일기토 —— %s  대  %s" % [DB.person(q.cid), DB.person(e.cid)], Color("#ffe6a8"))
		spotlight(q if q.tier >= e.tier else e, 1.4)
		impact(0.1, 0.9)
		Sfx.play("swing", 2.0, 0.1)
		Sfx.play("clash", 3.0)
		return


## 12/2 아군 승률 —— 남은 병력 × 사기로 센 힘의 비 (화면 표시용 어림, 엔진과 무관)
func win_prob() -> float:
	var sA := 0.0
	var sB := 0.0
	for sq in field.order:
		if sq.alive:
			var s: float = sq.troops * (0.6 + 0.4 * clampf(sq.morale, 0.0, Battle.MORALE_MAX) / 100.0)
			if sq.camp == "A": sA += s
			else: sB += s
	if sA + sB <= 0.0:
		return 0.5
	var a := pow(sA, 1.5)
	var b := pow(sB, 1.5)
	return a / (a + b)


func _wp_sample(force := false) -> void:
	if not force and clock - _wp_t < 0.5:
		return
	_wp_t = clock
	var p := win_prob()
	if force and res != null and not res.draw:
		p = 1.0 if res.win else 0.0      # 끝은 결과대로
	wp_hist.append([clock, p])


## 12/2 최후의 대결 —— 막판에 가장자리가 어두워지며 북소리가 뛰고 음악이 조금 빨라진다 (화면 · 소리만)
func _showdown_step(tA: float, tB: float) -> void:
	_wp_sample()
	if finished or not _met or clock < 6.0 or _tot0 <= 0.0:
		return
	var nA := 0
	var nB := 0
	for sq in field.order:
		if sq.alive:
			if sq.camp == "A": nA += 1
			else: nB += 1
	var p := win_prob()
	var few := nA <= SHOWDOWN_LEFT and nB <= SHOWDOWN_LEFT and nA > 0 and nB > 0
	var close := absf(p - 0.5) < SHOWDOWN_CLOSE and (tA + tB) < _tot0 * SHOWDOWN_TROOPS
	if not _showdown and (few or close):
		_showdown = true
		_sd_beat = 0.3
		hud.announce("최후의 대결!", Color("#ffb070"))
	if _showdown:
		_sd_k = clampf(1.0 - absf(p - 0.5) / 0.35, 0.0, 1.0)
		Sfx.tension(_sd_k)


func spotlight(sq: Squad, dur: float) -> void:
	spot_sq = sq
	spot_len = dur
	spot_t = dur
	field.focus_sq = sq
	field.focus_t = dur


func _spot_step(dt: float) -> void:
	if spot == null:
		return
	if spot_t <= 0.0 or spot_sq == null:
		spot.visible = false
		field.focus_t = 0.0
		return
	spot_t -= dt
	field.focus_t = spot_t
	var el := spot_len - spot_t
	var a := clampf(el / 0.12, 0, 1) * clampf(spot_t / 0.3, 0, 1)
	var p := field.to_screen(spot_sq.pos, 1.0)
	var sz := spot.size
	if sz.x < 1 or p.x < -9999:
		spot.visible = false
		return
	spot.visible = true
	var m: ShaderMaterial = spot.material
	m.set_shader_parameter("center", p / sz)
	m.set_shader_parameter("aspect", sz.x / sz.y)
	m.set_shader_parameter("radius", 0.2)
	m.set_shader_parameter("strength", 0.62 * a)
	m.set_shader_parameter("glow", DB.TIER[spot_sq.tier].c if spot_sq.tier >= 6 else Color(1, 0.85, 0.5))


## 11/15 인연기 연출 —— 모음(FIN_GATHER 초, 연출 시계) 뒤에 터진다. 판정 · 사건 순서는 그대로, 화면만.
## 연달아 터지면(FIN_WEAK_GAP 안) 뒤의 것은 약하게(어두워짐 · 섬광 · 흔들림 작게 · 모음 짧게) —— 화면이 하얗게 뒤덮이지 않게
const FIN_GATHER := 0.42
const FIN_WEAK_GAP := 2.5
var _fin_last := -99.0       # 마지막 인연기 연출 시각 (실제 초)
var _fin_busy := -99.0       # 이름 띠가 비는 시각 (실제 초)
const FIN_HOLD := 1.9        # 모음 + 터짐 + 이름 띠가 한 화면을 쓰는 시간

func _fin_show(e: Dictionary, gq: Dictionary, kind: String, fcol: Color, lbl: String, late := false) -> void:
	if Type2View.painting_on() and Settings.ult_fx != 0:
		# 합동 고유기 뒤의 후속 연출도 간단히 설정을 따른다. 큰 현판을 대기열로 쌓지 않는다.
		if field.squads.has(str(e.get("a", ""))) and smooth:
			field.ult.play(FIN_VFX.get(kind, "aura"), e.a, gq.foes, gq.allies, 0.0, true)
		return
	var now := Time.get_ticks_msec() / 1000.0
	var wait := _fin_busy - now
	if wait > 0.05 and not late:      # 앞 인연기의 이름 띠가 아직 떠 있다 —— 겹치지 않게 그 뒤로 미룬다 (인연기 → 인연 주제가 연달아 올 때)
		_fin_busy = now + wait + FIN_HOLD
		get_tree().create_timer(wait).timeout.connect(func():
			if is_instance_valid(self) and is_inside_tree():
				_fin_show(e, gq, kind, fcol, lbl, true))
		return
	var weak := late or now - _fin_last < FIN_WEAK_GAP
	if not late:
		_fin_busy = now + FIN_HOLD
	_fin_last = now
	var qi: int = Settings.quality if Settings.quality >= 0 else 2
	qi = clampi(qi, 0, 2)
	var camp := str(e.get("a", "")).substr(0, 1)
	var inyeon := str(e.get("inyeon", ""))
	var names: Array = DB.INYEON.get(inyeon, [])
	var mkeys := []
	var mates := []
	for sk in field.squads:
		var sq: Squad = field.squads[sk]
		if sq.camp == camp and names.has(_yeon_person(sk)) and DB.C.has(sq.cid):
			mkeys.append(sk)
			mates.append({"k": sq.cid})
	if mkeys.is_empty() and field.squads.has(str(e.get("a", ""))):
		mkeys.append(str(e.a))
		mates.append({"k": field.squads[e.a].cid})
	var tgt: Array = (gq.allies if kind == "rally" else gq.foes).duplicate()
	tgt = tgt.filter(func(k): return field.squads.has(k) and field.squads[k].alive)
	if tgt.size() > 12:
		tgt.resize(12)
	var total := 0.0      # 이 묶음에서 적이 잃은 병력 합 (직접 피해가 있을 때만 —— 불바다는 지속 피해라 0)
	for i in gq.ev:
		for ch in changes[i]:
			if ch[1] < 0 and not str(res.roster[ch[0]].key).begins_with(camp):
				total += -float(ch[1])
	var g: float = FIN_GATHER * (0.35 if weak else 1.0)
	var sk_: float = 0.45 if weak else 1.0
	hud.fin_start({"col": fcol, "kind": kind, "g": g, "k": sk_, "q": qi, "name": str(e.get("name", "")), "label": lbl,
		"mates": mates, "mkeys": mkeys, "tgt": tgt, "total": total})
	# 모음 소리 —— 낮은 북이 올라온다
	Sfx.play("drums", -2.0)
	var me := self
	var at := func(dl: float, fn: Callable) -> void:
		get_tree().create_timer(dl).timeout.connect(func():
			if is_instance_valid(me) and me.is_inside_tree():
				fn.call())
	at.call(g, func():
		# 터짐 —— 흰 섬광(상한 있음) · 카메라 흔들림 · 정지 프레임 · 전장 이펙트
		if not weak:
			hud.flash(Color.WHITE.lerp(fcol, 0.2), true)
		impact(0.1 if kind == "duel" else 0.16, 1.1 if weak else 2.2)
		if field.squads.has(str(e.get("a", ""))) and smooth:
			field.ult.play(FIN_VFX.get(kind, "aura"), e.a, gq.foes, gq.allies, 0.0)
		Sfx.play("ult", 0.0)
		Sfx.play("horn", 2.0)
		Sfx.play("crit_%d" % (1 + randi() % 4), 3.0)
		if kind == "fire":
			Sfx.play("burn", 3.0)
		elif kind == "duel":
			Sfx.play("swing", 4.0)
		if not weak:
			UI.buzz(45))
	# 연쇄 폭발 —— 맞은 부대마다 팡 팡 팡
	var step := 0.1 if tgt.size() <= 9 else 0.08
	for j in tgt.size():
		at.call(g + j * step, func():
			Sfx.play("hit", -2.0, 0.2)
			if j % 3 == 0:
				Sfx.play("clash", -4.0, 0.15))


## 임팩트 프리즈 + 카메라 흔들림 (11/3). dur 실시간 초, kick 흔들림 세기
func impact(dur: float, kick: float) -> void:
	if _freeze_cd > 0 or speed <= 0:
		return
	freeze_t = dur
	_freeze_cd = dur + 0.25
	field.shake = maxf(field.shake, kick)
	hud.flash(Color(1, 0.92, 0.75))        # 꽂히는 순간 화면이 하얗게 번쩍


## 휘두르는 소리 —— 실제 시간으로 세 번 (슬로모션과 상관없이)
func _swing_sounds() -> void:
	for i in 3:
		get_tree().create_timer(0.05 + i * 0.3).timeout.connect(func(): Sfx.play("swing", 2.0, 0.1))      # 칼 · 창 휘두르는 소리 (11/4 Still North Media 녹음)
	get_tree().create_timer(0.95).timeout.connect(func(): Sfx.play("crit_%d" % (1 + randi() % 4), 4.0))


## 11/22 사용자 "중후반에 고유기 연출이 쉼 없이 나온다" —— 고유기마다 큰 연출(슬로모션 2.8초 + 컷인 1.8초, 앞 연출이 끝날 때까지 다음 고유기는 기다림)인지
## 가벼운 연출(멈추지 않고 이름 · 효과만)인지 미리 정한다. 기록(93CS) 5일차 판당 고유기 15번(최대 27) —— 연출만 40초 남짓이었다.
## Settings.ult_fx: 0 모두 크게 · 2 모두 가볍게 · 1(기본) 아래 중 하나면 크게 ——
##   그 인연 합동의 첫 번째(진영마다 —— 같은 인연이 다시 터지면 가볍게) · 그 부대의 첫 고유기(아군 전부, 적은 신화만) · 상대 부대를 무너뜨린 한 방.
##   단 인연 첫 합동이 아니면 앞 큰 연출과 ULT_BIG_GAP 초 안에 겹친 것은 가볍게 (동시에 터진 나머지).
##   인연이 편성된 장수의 단독 발동은 설정·첫 발동·격파 여부와 관계없이 빠르게 재생한다.
##   측정(21페이즈 뒤 대전, 고유기 14 —— 인연 합류 8): 모두 51.4초 · 간단히 38.7초 —— 큰 연출 하나에 약 2초
const ULT_BIG_GAP := 2.5
func _mark_ult_big() -> void:
	var mode := Settings.ult_fx
	var bonded := {}
	for camp in ["A", "B"]:
		var cards := []
		for sq: Squad in field.order:
			if sq.camp == camp:
				cards.append(sq.cid)
		var people := {}
		for link in DB.inyeon_links(cards):
			for person in link["in"]:
				people[person] = true
		for sq: Squad in field.order:
			if sq.camp == camp and people.has(DB.person(sq.cid)):
				bonded[sq.key] = true
	var n_by := {}
	var yeon_seen := {}
	var last_big := -99.0
	for gr in groups:
		if gr.ult == null:
			continue
		var u: Dictionary = gr.ult
		var who := str(gr.who)
		if bool(u.get("mini", false)):
			gr.big = false
			continue
		var first: bool = int(n_by.get(who, 0)) == 0
		n_by[who] = int(n_by.get(who, 0)) + 1
		if u.has("lead"):      # 인연 합류자 —— 대표 컷인 옆에 서는 쪽 (늘 가벼운 길)
			gr.big = false
			continue
		var yeon: bool = not (u.get("mates", []) as Array).is_empty()
		if not yeon and bonded.has(who):
			gr.big = false
			continue
		var yk := who.left(1) + str(u.get("inyeon", ""))
		var yeon_first: bool = yeon and not yeon_seen.has(yk)
		if yeon:
			yeon_seen[yk] = true
		var big := mode == 0
		if mode == 1:
			var mine := who.begins_with("A")
			var myth: bool = field.squads.has(who) and int(field.squads[who].tier) >= 8
			var breaks := false
			for i in gr.ev:
				var e: Dictionary = res.ev[i]
				if str(e.get("fx", "")) == "rout" and str(e.get("f", "")).left(1) != who.left(1):
					breaks = true
					break
			big = yeon_first or (first and (mine or myth)) or breaks
			if big and not yeon_first and float(gr.t) - last_big < ULT_BIG_GAP:
				big = false
		gr.big = big
		if big:
			last_big = float(gr.t)


## 설정에서 고유기 연출을 바꾸면 지금 보는 전투에도 바로 (아직 안 터진 것만 의미가 있다)
func remark_ults() -> void:
	if not groups.is_empty():
		_mark_ult_big()


## 고유기 —— 슬로모션 + 화면 가운데 초상 컷인 + 카메라가 다가간 뒤 대형 이펙트와 함께 터진다
func _start_ult(g: Dictionary) -> void:
	var sq: Squad = field.squads[g.who]
	var u: Dictionary = g.ult
	_ult_imp_until = maxf(_ult_imp_until, clock + ULT_DELAY + CLASH_IMP_SHOW)      # 11/28 이 고유기의 맞는 순간이 보이기 전에는 받아치기 컷인을 띄우지 않는다
	hud.charge_end(g.who)      # 기 모으기 표시는 컷인이 뜨면 걷는다
	# 11/27 키트 R —— 컷인 · 말풍선에 R 딱지(강화된 칸이면 ◆), 삽화에 금빛 햇살 고리와 맞은 부대의 여덟 갈래 별 (큰 컷인 · 가벼운 고유기 · 받아치기 · 인연 합류 모두)
	var kq := _kit_of(u)
	var kit_dsts: Array = g.targets if not g.targets.is_empty() else g.foes + g.allies
	if bool(u.get("clash", false)) and Type2View.painting_on():      # 11/25 받아치기 묶음 —— 사선 컷인이 이미 대신했다. 큰 컷인 · 카메라 없이 이름과 이펙트
		# 11/26 가벼운 이펙트(lite)로 틀어 받아친 고유기가 거의 안 보였다 —— 이펙트는 큰 고유기와 같은 것으로, 묶음 장수는 CLASH_STAGGER 간격으로 차례로 터진다 (_clash_gap_until)
		g["lite"] = false
		hud.ult_notice(sq, str(u.get("name", "고유기")), false, str(u.get("shout", "")), kq)
		_kit_show(kq, kit_dsts, ULT_DELAY, false)
		get_tree().create_timer(0.2).timeout.connect(func():
			if is_instance_valid(sq):
				field.flourish(sq, 1.3)
				_swing_sounds())
		spotlight(sq, 0.9)
		field.ult.play(u.vfx, g.who, g.foes, g.allies, ULT_DELAY)
		_clash_gap_until = clock + CLASH_STAGGER
		g.min_t = clock + ULT_DELAY
		_release(g, clock + ULT_DELAY)
		return
	if not u.has("lead") and not bool(g.get("big", true)):      # 11/22 가벼운 고유기 —— 슬로모션 · 컷인 · 카메라 없이 이름과 이펙트만, 전투를 멈추지 않는다
		g["lite"] = true      # 연출 표시는 재생 묶음에만 둔다. 원본 사건은 수정하지 않는다.
		hud.ult_notice(sq, str(u.get("name", "고유기")), bool(u.get("mini", false)), str(u.get("shout", "")), kq)
		_kit_show(kq, kit_dsts, ULT_DELAY, false)
		get_tree().create_timer(0.2).timeout.connect(func():
			if is_instance_valid(sq):
				field.flourish(sq, 1.1))
		field.ult.play(u.vfx, g.who, g.foes, g.allies, ULT_DELAY, true)
		g.min_t = clock + ULT_DELAY
		if g.phys and (sq.cls == "melee" or sq.cls == "cav") and not g.targets.is_empty() and not _rt():
			field.order_melee(g.who, g.targets[0])
			g.wait = clock + MELEE_WAIT
			pending.append(g)
		else:
			_release(g, clock + ULT_DELAY)
		return
	if u.has("lead"):      # 11/11 인연 합동 —— 대표 컷인 옆에 이미 서 있다. 컷인 · 카메라 · 슬로모션 없이 제 고유기 이펙트만 (슉 나아가 휘두른다)
		var join_lite := Type2View.painting_on() and Settings.ult_fx != 0
		g["lite"] = join_lite
		if join_lite:
			hud.ult_notice(sq, str(u.get("name", "고유기")), false, str(u.get("shout", "")), kq)
		_kit_show(kq, kit_dsts, ULT_DELAY, not join_lite)      # 말풍선이 없으면(전부 큰 컷인 설정) 머리 위 R 딱지로
		hud.float_text(g.who, "인연 『%s』" % u.get("inyeon", ""), Color("#ffd257"), 13)
		get_tree().create_timer(0.35).timeout.connect(func():
			if is_instance_valid(sq):
				field.flourish(sq, 1.3))
		field.ult.play(u.vfx, g.who, g.foes, g.allies, ULT_DELAY, join_lite)
		g.min_t = clock + ULT_DELAY
		if g.phys and (sq.cls == "melee" or sq.cls == "cav") and not g.targets.is_empty() and not _rt():
			field.order_melee(g.who, g.targets[0])
			g.wait = clock + MELEE_WAIT
			pending.append(g)
		else:
			_release(g, clock + ULT_DELAY)
		return
	g["lite"] = false      # 설정을 바꿔 다시 크게 보이는 경우
	if speed > 0:
		slow_t = 2.8      # 11/4 휘두르기 · 날리기까지 슬로모션 (11/6 컷인이 길어져 2.0 → 2.8)
	var ud = DB.ult_of(sq.cid) if DB.C.has(sq.cid) else null      # 효과 문구는 카드의 고유기 정의에서 (사건 쪽 사전에는 eff 가 없다)
	var desc := _ult_short(ud, sq.tier) if ud != null and ud.has("eff") else ""
	var mates := []
	for mk in u.get("mates", []):
		hud.charge_end(mk)      # 합류 줄은 컷인의 짝 초상으로 넘어간다
		if field.squads.has(mk):
			var ms: Squad = field.squads[mk]
			var say: Array = _yeon_say.get(mk, [])
			if say.size() < 5 or str(say[3]) != str(g.who) or str(say[4]) != ms.cid:      # 합류 사건을 못 본 경우(되감기 등) · 다른 대표 · 다른 장수에게 했던 말 —— 같은 규칙으로 지금 정한다
				say = _yeon_pick(mk, g.who, str(u.get("inyeon", "")))
			mates.append({"k": ms.cid, "who": ms.row.name, "line": say[0], "tone": say[1]})
	hud.ult_cutin(sq, u.name, u.shout, u.get("crisis", false), desc, mates, str(u.get("inyeon", "")))
	if not kq.is_empty() and hud.cut != null:
		hud.cut["kit"] = kq      # 컷인의 장수 이름 낙관 옆에 R 딱지 · 강화 ◆ (Hud._draw_cut)
	_kit_show(kq, kit_dsts, ULT_DELAY, false)
	# 11/4 사용자: 숄더뷰로 다가가 장수가 무기를 크게 휘두르고(효과 · 소리), 적이 날아간 뒤 원래 카메라로
	field.cinematic(sq, 3.0, true)
	get_tree().create_timer(CUT_T * 0.7).timeout.connect(func():
		if is_instance_valid(sq):
			field.flourish(sq, 1.3)
			_swing_sounds())
	spotlight(sq, 1.3)
	field.ult.play(u.vfx, g.who, g.foes, g.allies, ULT_DELAY)
	g.min_t = clock + ULT_DELAY
	if g.phys and (sq.cls == "melee" or sq.cls == "cav") and not g.targets.is_empty() and not _rt():
		field.order_melee(g.who, g.targets[0])
		g.wait = clock + MELEE_WAIT
		pending.append(g)
	else:
		_release(g, clock + ULT_DELAY)


## 컷인 아래 한 줄 효과 —— 대상 설명은 빼고 수치만: "피해 423% · 사기 −2 · 화상" (11/6 사용자)
func _ult_short(u: Dictionary, tier: int) -> String:
	var tm := Battle.turn_mul_for(tier) if tier > 0 else 1.0
	var parts := []
	for comp in u.eff:
		var s := ""
		match str(comp.get("t", "")):
			"hit":
				s = "피해 %d%%" % roundi(float(comp.mult) * tm * 100)
				if comp.has("morale"):
					s += " · 사기 −%d" % roundi(float(comp.morale) * Battle.burst())
				if comp.has("status"):
					s += " · " + str(DB.D.STATUS.get(comp.status.k, {}).get("n", comp.status.k))
				if comp.has("exec"):
					s += " · 즉사"
			"ally":
				if comp.has("heal"):
					s = "아군 병력 +%.0f%%" % (float(comp.heal) * Battle.burst() * 100)
				elif comp.has("buff"):
					s = "아군 %s %+d%%" % [DB.D.STATNM.get(comp.buff.stat, comp.buff.stat), roundi(float(comp.buff.amt) * 100)]
				elif comp.has("morale"):
					s = "아군 사기 +%d" % roundi(float(comp.morale) * Battle.burst())
			"foe":
				if comp.has("status"):
					s = str(DB.D.STATUS.get(comp.status.k, {}).get("n", comp.status.k))
				elif comp.has("buff"):
					s = "적 %s %+d%%" % [DB.D.STATNM.get(comp.buff.stat, comp.buff.stat), roundi(float(comp.buff.amt) * 100)]
				elif comp.has("morale"):
					s = "적 사기 −%d" % roundi(float(comp.morale) * Battle.burst())
		if s != "" and not parts.has(s):
			parts.append(s)
	return " · ".join(parts)


func _release(g: Dictionary, t0: float) -> void:
	var k := 0
	for i in g.ev:
		due.append([t0 + k * 0.06, i])
		k += 1
	due.sort_custom(func(a, b): return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))


func _apply(i: int, quiet := false) -> void:
	var e: Dictionary = res.ev[i]
	var troop_updates := []
	# 11/2 고유기 묶음은 늦게 풀려 사건이 순서를 건너뛴다 —— 게이지 표시는 가장 늦은 사건만 (예전 사건으로 되돌아가면 막대가 요동쳤다)
	if i >= live_i:
		live_i = i
		live_e = e
	_log(e)
	var from: String = e.get("a", e.get("who", ""))
	for ch in changes[i]:
		var u: int = ch[0]
		cur[u][0] += ch[1]
		cur[u][1] += ch[2]
		if ch[1] != 0:
			troop_updates.append({"key": res.roster[u].key, "troops": cur[u][0]})
		if from != "":
			src[u] = from
		if quiet or not smooth:
			_snap(u)
		else:
			_retarget(u)
		field.squads[res.roster[u].key].statuses = e.s[u][3]
	var f: String = e.get("f", "")
	if f != "" and idx_of.has(f):
		field.squads[f].statuses = e.s[idx_of[f]][3]
	if e.get("fx") == "tac" and _tac_list != null:
		_tac_list.on_event(e)      # 11/22 군략 목록 —— 건너뛰기(quiet)에서도
	if quiet:
		if Type2View.painting_on() and type2 != null and type2.painting != null:
			type2.painting.sync_quiet(troop_updates)
		if e.get("fx") == "rout":
			_snap(idx_of[f])
			field.rout(f)
		elif e.get("fx") == "decisive":
			hud.decisive_on = true
		return
	if e.get("fx") == "tac" and Run.tac_on:      # 11/27 군략이 꺼지면 옛 기록의 단계 공개도 띄우지 않는다
		_tac_reveal(e)      # 11/15 군략 단계 공개 (인연기 연출과 따로)
	hud.deck_event(e)
	var painting := Type2View.painting_on()
	if not (painting and e.has("kin_by")):
		_damage_number(i, e, f)
	var gq: Dictionary = group_of[i]
	if (e.get("fx", "") == "phys" or e.get("fx", "") == "int") and f != "" and str(e.get("a", "")) != "":
		_by[f] = str(e.a)
	_sound(e, bool(gq.get("lite", false)))
	# 무쌍 —— 기술 · 고유기 타격은 병력을 바로 깎고 쓰러질 병사들을 한꺼번에 날린다
	if painting and type2 != null and type2.painting != null:
		type2.painting.play_event(e, gq.ult, troop_updates, gq)
	if not Type2View.painting_on() and not Type2View.formation_preview and (e.get("fx") == "phys" or e.get("fx") == "int") and (gq.skill != "" or gq.ult != null) and idx_of.has(f) and smooth:
		_snap(idx_of[f])
		# 11/3 사용자: 에이스 장수의 무쌍만이 전장을 지배하도록 —— 날리기 · 프리즈 · 흔들림을 예전의 약 3배로 (일반 장수 기술은 그대로)
		var ace: bool = field.squads.has(gq.who) and field.squads[gq.who].tier >= 7
		# 11/15 병사 단계 —— 높은 단계가 낮은 단계를 치면 더 멀리 날아간다 (Type2View.GRADE · 화면만)
		var gmul: float = Type2View.hit_skill_mul(field.squads[gq.who], field.squads[f]) if field.squads.has(gq.who) and field.squads.has(f) else 1.0
		field.blast(f, from, (4.5 if gq.ult != null else (3.0 if ace else 1.0)) * gmul)
		if gq.ult != null:
			if not bool(gq.get("lite", false)):
				impact(0.24, 1.5)
		elif ace:
			impact(0.15, 1.0)
	if e.has("mn") and field.squads.has(e.get("a", "")):      # 잔기술 (11/5) —— 쓴 부대 위에 이름 + 종류별 이펙트 (War3D.minor_fx)
		hud.float_text(e.a, e.mn, Color("#b9a0ff") if e.fx == "int" else Color("#f0d79a"), 12, true)      # 11/6 #16 B등급: 부대마다 하나만
		if smooth:
			field.minor_fx(str(e.get("mk", "")), e.a, f)
	if e.get("sig", false):      # 11/19 장수 개성 —— 발동한 장수 머리 위에 특성 이름 (sig_rt)
		var stx := str(e.get("t", ""))
		var who_k := str(e.get("a", f)) if e.get("fx", "") == "debuff" else f
		var sig_head := stx.split(" ——")[0]      # 1.2 카드 이름에 "의 "(대의 노숙)가 들어 있어도 특성 이름만 —— 머리글의 마지막 "의 " 뒤
		if sig_head.find("의 ") >= 0 and field.squads.has(who_k):
			hud.float_text(who_k, sig_head.substr(sig_head.rfind("의 ") + 2), Color("#ffd257"), 12, false, true)
			if field.squads[who_k].camp == "A":      # 11/21 사운드 —— 내 편 장수 행동에만 작은 소리 (종류별 간격은 Sfx.sig_cue)
				Sfx.sig_cue(stx)
	# 11/27 키트 P —— 고유 특기가 눈에 띄게 발동했다: 머리 위 [P] 고유 특기 이름 + 주황 마름모.
	# 엔진이 "slot": "p" 를 주는 결과면 그 사건만, 주지 않는 결과(옛 서버 · 병합 전)면 키트 장수의 개성 말풍선(sig)을 대비책으로
	if painting and (e.has("slot") or (not _kit_p_ev and e.get("sig", false))):
		var kp := _kit_of(e)
		if not kp.is_empty() and str(kp.slot) == "p":
			_kit_show(kp, [], 0.0)
	if painting and e.has("kup"):      # 11/27 저녁 —— 강화 효과가 실제로 발동했다: 받은 부대 위에 「강화 이름!」 + 큰 번쩍임
		_kit_kup(e)
	if painting and e.get("push") is bool and bool(e.push) and field.squads.has(f):      # 밀려남 (엔진이 주면) —— 흙먼지 · 속도선, 돌아서 걷지 않는다
		_kit_shove(f, str(e.get("a", "")))
	match e.get("fx", ""):
		"inyeon_fin", "inyeon_theme":      # 11/12 인연기 —— 11/15 강화: 모음(어두워짐 · 빛줄기) → 터짐(섬광 · 충격파 · 연쇄 폭발 · 쾅 이름 띠). 인연 주제도 같은 틀
			var th: bool = e.fx == "inyeon_theme"
			var tk := str(e.get("kind", ""))
			var kind: String = THEME_FIN.get(tk, "rally") if th else tk
			var fcol: Color = (THEME_COL.get(tk, FIN_COL.get(kind, DB.PAL.gold)) if th else FIN_COL.get(kind, DB.PAL.gold))
			var lbl := ("%s" % DB.INYEON_THEME_KIND.get(tk, "인연")) if th else "인연기"
			_fin_show(e, gq, kind, fcol, lbl)
		"phys":
			if field.squads.has(e.a) and field.squads[e.a].cls != "ranged":
				field.clash(e.a, f, e.get("crit", false) or e.has("mn") or group_of[i].skill != "" or group_of[i].ult != null)
			# 11/2 불멸 · 신화는 평타에도 적 병사가 튕겨 나간다 (압도적인 파괴력) —— 무거운 소리와 함께
			# 11/15 병사 단계 —— 단계가 둘 이상 높은 부대의 평타에도 약한 병사가 튕겨 나간다 (세기는 Type2View.hit_power: 평타 무게 + 단계 차 × 0.2).
			# 불멸 · 신화의 무거운 소리는 그대로, 단계 차로만 날리는 평타는 소리 없이 · 부하 3단계부터는 쉰다 (날아가는 병사는 CPU 가 그린다)
			if not Type2View.painting_on() and not Type2View.formation_preview and smooth and field.squads.has(e.a) and field.squads.has(f) and gq.skill == "" and gq.ult == null and idx_of.has(f):
				var heavy: bool = field.squads[e.a].tier >= 7
				var hp: float = Type2View.hit_power(field.squads[e.a], field.squads[f])
				if hp > 0.0 and (heavy or type2 == null or type2.load_lv < 3):
					_snap(idx_of[f])
					field.blast(f, e.a, hp)
					if heavy:
						Sfx.play("crit")
			if e.get("dir", "") == "후방":       # 실시간 엔진 —— 뒤에서 친 타격만 (측면은 잦아서 띄우지 않는다, 10/31)
				hud.float_text(f, "후방!", Color("#ff5e3a"), 11)
		"heal":
			field.heal_fx(f)
		"rout":
			var u: int = idx_of[f]
			if (e.get("rout_cause", "") in ["morale", "mixed"] or str(e.get("t", "")).contains(MORALE_ROUT_TXT)) and field.squads.has(f):
				hud.morale_rout(str(e.t).get_slice("의 군세가 ", 0), field.squads[f].camp)
			if smooth and cur[u][0] <= 0 and shown[u][0] > 0.5:
				# 병력이 다해 무너진다 —— 남은 병사가 0.9초에 걸쳐 다 쓰러진 뒤 무너뜨린다
				rout_wait[u] = bool(gq.get("lite", false))
				drain[u][0] = maxf(drain[u][0], shown[u][0] / 0.9)
			else:
				_do_rout(u, bool(gq.get("lite", false)))
		"dodge":
			hud.float_text(f, "회피", Color.WHITE, 12)
		"resist", "passive":
			pass          # 저항 · 단체 특기 —— 글씨를 띄우지 않는다 (화면을 덮었다)
		"chain":
			hud.chain(e)
			if e.camp == "A" and e.n >= 3:
				Sfx.play("horn", -6.0 + minf(6.0, float(e.n)))      # 11/4 횟수가 쌓일수록 크게
			if e.get("a", "") != "" and field.squads.has(e.a):
				field.squads[e.a].glow = 1.0
		"cmd":
			var col: Color = {"돌격": Color("#ff8a4a"), "방진": Color("#6fb0ff"), "재정비": Color("#8FD4C2")}.get(e.name, Color.WHITE)
			# 11/5 사용자: 군령 알림 글은 뺀다 (진영 빛만)
			field.cmd_fx(e.camp, col)
		"status", "cleanse", "debuff":
			pass          # 상태이상 · 해제 · 수치 깎기 —— 머리표 배지로 보인다
		"collapse":       # 11/4 총붕괴 —— 큰 띠 · 섬광 · 뿔나팔, 카메라가 뒤로 물러나 무너지는 전장을 담는다
			var mine: bool = e.camp == "A"
			if e.has("boss"):      # 11/19 토벌 총대장 격파 —— 적 전군이 흩어진다
				hud.announce("총대장 격파!", Color("#ffd257"))
			else:
				hud.announce("아군 총붕괴!" if mine else "적군 총붕괴!", Color("#ff7a66") if mine else Color("#ffd257"))
			hud.flash(Color(0.9, 0.3, 0.2) if mine else Color(1.0, 0.85, 0.4))
			if not bool(gq.get("lite", false)):
				impact(0.2, 1.2)
				field.pull_back(2.5)
		"decisive":
			hud.announce("결전 —— 양군의 사기가 흔들린다", Color("#e8d6a8"))
			hud.decisive_start()      # 11/11 끝날 때까지 위 띠 아래에 「결전 — 사기가 깎이는 중」


## 11/15 군략 단계 공개 —— 위 띠(병력 · 사기 · 시계, 결전 띠 45px) · 알림 글 아래에 양쪽 카드가 뒤집혀 나오고 상성 한 줄, 1.2초 뒤 사라진다.
## 전장을 오래 가리지 않게 높이 84px 한 줄만. 인연기 연출(_event 의 inyeon_fin)과 따로 둔다
func _tac_reveal(e: Dictionary) -> void:
	if is_instance_valid(_tac_box):
		_tac_box.queue_free()
	_tac_box = TacUI.reveal(e, size.x)
	var y0 := (hud.global_position.y - global_position.y) if hud != null else 0.0      # 위 띠는 Hud 가 제 원점에서 0 ~ 45px 에 그린다 (그 위는 제목 줄)
	_tac_box.position = Vector2(0, y0 + 104)      # 띠(0 ~ 45) · 결전 띠(45 ~) · 알림 글(84 언저리) 아래
	add_child(_tac_box)


## 소리 —— 사건 종류마다 (Sfx 가 잦은 소리는 건너뛴다)
func _sound(e: Dictionary, lite := false) -> void:
	match e.get("fx", ""):
		"phys":      # 11/4 사용자: 병장기 소리 —— 칼 소리와 병장기 부딪침을 섞는다
			var heavy: bool = e.get("crit", false)
			if Type2View.painting_on():
				var attacker: Squad = field.squads.get(e.get("a", ""))
				var ranged := attacker != null and attacker.cls == "ranged"
				heavy = heavy or e.get("painted_charge", "") != ""
				Sfx.play("crit" if heavy else "hit", 4.0 if heavy else(0.0 if ranged else 2.5))
				if not ranged:
					Sfx.play("clash", 1.0 if heavy else -1.0, 0.08)
			else:
				Sfx.play("crit" if heavy else "hit")
				Sfx.play("clash", -2.0, 0.1)
		"int":      # 11/4 사용자: '기공포' 같은 소리 —— RPG 효과음 팩의 마법 소리(magic · skill)를 전투에서 뺀다 (책략은 화면 효과로)
			if Type2View.painting_on():      # 11/25 책략 타격이 조용히 지나갔다 —— 마법 소리 대신 바람 가르는 소리(swing)를 작게
				Sfx.play("swing", -9.0, 0.12)
		"skill":
			if e.get("kind", "") == "phys":
				Sfx.play("crit")      # 11/4 사용자: 물리 기술은 '기공포' 같은 마법 소리 대신 병장기 소리
			elif e.get("kind", "") == "int" and Type2View.painting_on() and int(e.get("ai", 0)) > 0:
				Sfx.play("swing", -3.0, 0.1)      # 11/25 책략 기술 발동 —— 같은 소리를 조금 크게 (개전 패업 알림은 뺀다)
		"ult":
			if lite:      # 가벼운 고유기 —— 뿔나팔(음악 낮춤) 없이 병장기 한 번
				Sfx.play("crit", 0.0)
			else:
				Sfx.play("horn", -2.0)      # 고유기 —— 마법 소리(ult.wav) 대신 뿔나팔 + 병장기
				Sfx.play("crit", 2.0)
		"rout":
			Sfx.play("rout")
		"collapse":
			Sfx.play("horn", 3.0)
			Sfx.play("rout", 2.0)
		"heal": Sfx.play("heal")
		"cmd":
			Sfx.play("horn")
		"debuff": Sfx.play("debuff")
		"status", "tick":
			match str(e.get("st", "")):
				"burn": Sfx.play("burn")
				"flood": Sfx.play("splash")
				"confuse": Sfx.play("confuse")


func _exit_tree() -> void:
	Sfx.tension(0.0)
	if _sim_thread != null:      # 계산 중에 화면이 닫혔다 —— 스레드를 거둔다
		_sim_thread.wait_to_finish()
		_sim_thread = null
		_loading = false
		Battle.tr_mul = {"A": 1.0, "B": 1.0}
		Battle.side_trait = {"A": {}, "B": {}}
	Sfx.music("prep")


## 피해 숫자 —— 스킬·고유기로 들어간 타격은 치명타로 크게 찍는다 (수치는 엔진 그대로)
func _damage_number(i: int, e: Dictionary, f: String) -> void:
	var fx: String = e.get("fx", "")
	if f == "" or not e.has("n"):
		return
	var n: float = e.n
	match fx:
		"phys", "int":
			var k: String = "fire" if e.get("fire", false) else ("water" if e.get("water", false) else fx)
			# 11/4 연출 점검: 평타 치명타마다 큰 숫자가 찍혀 겹쳐 쌓였다 —— 크게 찍는 것은 기술 · 고유기 · 불멸 이상의 치명타만
			var gq: Dictionary = group_of[i]
			var big: bool = gq.skill != "" or gq.ult != null or (field.squads.has(gq.who) and field.squads[gq.who].tier >= 7)
			if Settings.dmg_numbers == 0 and not big and not e.get("crit", false):      # 11/6 #16 C등급(평타)은 '큰 것만' 에서 숨긴다
				return
			var fq: Squad = field.squads.get(f)
			if gq.ult == null and fq != null and fq.max > 0 and n >= fq.max * 0.1:      # 12/2 한 방에 병력 10% 이상 —— 짧게 멈칫
				impact(0.06, 0.5)
			hud.damage(f, n, k, e.get("crit", false) and big, Settings.dmg_numbers == 2, gq.ult != null, str(e.get("guard_kind", "")))
		"heal":
			hud.damage(f, n, "heal", false)
		"tick":
			hud.damage(f, n, "tick", false)


func _snap(u: int) -> void:
	shown[u] = cur[u].duplicate()
	drain[u] = [0.0, 0.0]
	field.apply(res.roster[u].key, shown[u][0], shown[u][1], src[u])


## 목표가 바뀌면 흘려 넣는 속도를 다시 잰다 —— 다음 손실 예정까지 다 따라잡도록
func _retarget(u: int) -> void:
	var gap: float = shown[u][0] - cur[u][0]
	if gap > 0:
		var next := -1.0
		for t in loss_times[u]:
			if t > clock + 0.05:
				next = t
				break
		# 11/28 사용자: "1500, 2400 딜이 막 박히는데 상단 체력바는 1씩 빠르게 떨어짐" —— 예전에는 다음 손실 예정까지(0.8~3.5초) 흘려 넣어
		# 큰 타격이 숫자와 따로 놀고 막대 · 병력 글이 쉬지 않고 조금씩 줄었다. 이제 타격마다 짧게(0.12~0.35초) 따라잡아 숫자가 뜰 때 함께 빠진다
		var span := clampf(0.22 * pace, 0.12, 0.35)
		if next > 0 and next - clock < span:
			span = maxf(0.08, next - clock)
		drain[u][0] = gap / span
	else:
		drain[u][0] = -gap / 0.5            # 회복은 빠르게
	drain[u][1] = absf(shown[u][1] - cur[u][1]) / 0.6


func _drain_step(dt: float) -> void:
	for u in shown.size():
		var moved := false
		if absf(cur[u][0] - shown[u][0]) > 0.01:
			shown[u][0] = move_toward(shown[u][0], cur[u][0], maxf(drain[u][0], 1.0) * dt)
			moved = true
		if absf(cur[u][1] - shown[u][1]) > 0.01:
			shown[u][1] = move_toward(shown[u][1], cur[u][1], maxf(drain[u][1], 5.0) * dt)
			moved = true
		if moved:
			field.apply(res.roster[u].key, shown[u][0], shown[u][1], src[u])
		if rout_wait.has(u) and absf(cur[u][0] - shown[u][0]) < 0.5:
			var lite := bool(rout_wait[u])
			rout_wait.erase(u)
			_do_rout(u, lite)


func _draining() -> bool:
	if not rout_wait.is_empty():
		return true
	for u in shown.size():
		if absf(cur[u][0] - shown[u][0]) > 0.5:
			return true
	return false


func _do_rout(u: int, lite := false) -> void:
	var key: String = res.roster[u].key
	_snap(u)
	var sq: Squad = field.squads.get(key)
	hud.float_text(key, "궤멸" if sq and sq.troops <= 0 else "패주!", Color("#ff6b57"), 16)
	if sq and not finished:
		hud.feed_add(str(_by.get(key, "")), key)
	# 12/2 결정적 순간 —— 장수(희귀 이상)가 무너지면 아군 · 적 모두 잠깐 느려지며 그 자리를 비춘다 (화면만)
	if sq and not finished and not lite and sq.tier >= 4 and speed > 0 and hud.cut == null:
		slow_t = maxf(slow_t, 0.45)
		if spot_t <= 0.0:
			spotlight(sq, 0.9)
		if sq.tier >= 5 and (hud.ann == null or float(hud.ann.t) > 0.9):      # 연달아 무너지면 앞 알림을 바로 덮지 않는다
			var who := DB.person(sq.cid)
			hud.announce(("적장 %s 격파!" % who) if sq.camp == "B" else ("%s 쓰러짐" % who), Color("#ffd257") if sq.camp == "B" else Color("#ff7a66"))
		if sq.camp == "A":
			impact(0.08, 0.5)
	# 11/4 격파 연출 —— 적 장수가 무너지면 메달이 깨지며 "격파!", 카메라가 그쪽으로 잠깐 당겨진다 (4초에 한 번)
	if sq and sq.camp == "B" and not finished and sq.tier >= 3:      # 병졸 부대는 메달 연출 없이 (큰 검은 원만 남았다)
		hud.kill_mark(sq)
		if not lite:
			impact(0.1, 0.5)
			if _kill_cd <= 0 and speed > 0 and field.follow == null and sq.tier >= 3 and field._cine <= 0:
				_kill_cd = 4.0
				field.cinematic(sq, 0.7)
	field.rout(key)


func _log(e: Dictionary) -> void:
	if dbg_nolog:
		return
	if e.c == "div":
		if e.t != "":
			log_box.append_text("[color=#C6AC7C]%s[/color]\n" % e.t)
		return
	# 11/27 키트 —— 기술 · 고유기 · 고유 특기 줄 앞에 칸 머리 "[Q] " (칸 색)
	var kh := ""
	if e.has("slot") or e.get("fx", "") in ["skill", "ult"] or (not _kit_p_ev and e.get("sig", false)):
		kh = KitFx.log_head(str(_kit_of(e).get("slot", "")))
	if kh == "" and e.has("kup"):
		kh = KitFx.log_head(str(_kit_kup_of(e).get("slot", "")))
	if e.get("fx") == "ult":
		log_box.append_text("[color=#5d6a88]%s[/color] %s[color=#ffd76e][b]%s[/b][/color]\n" % [clock_text(), kh, e.t])
		return
	var col: String = {"A": "#E9E3D3", "B": "#E9A79E", "sk": "#D9A64B", "mo": "#C9A2FF", "hl": "#8FD4C2",
		"st": "#E8A06A", "rt": "#FF6B57"}.get(e.c, "#E9E3D3")
	log_box.append_text("[color=#5d6a88]%s[/color] %s[color=%s]%s[/color]\n" % [clock_text(), kh, col, e.t])


func clock_text() -> String:
	var s := int(end_clock if end_clock > 0.0 else clock)      # 11/3 끝난 뒤에는 시계를 멈춘다 (결과표 시간과 달랐다)
	return "%d:%02d" % [s / 60, s % 60]


## 결과로 —— 남은 행동을 연출 없이 한꺼번에 적용한다.
## 온라인 재생(locked)도 된다 (11/9 사용자: 리플레이를 나갈 방법이 없었다) —— 끝나면 ended 가 나가 결과표 · [종료] 가 뜨고, 닫으면 본 것으로 친다 (Online.watch_next)
func skip() -> void:
	if locked:      # 11/10 온라인 재생(서버 결과)은 건너뛸 수 없다
		return
	if not running or finished:
		return
	var rest := []
	for d in due:
		rest.append(d[1])
	for g in pending:
		rest.append_array(g.ev)
	for j in range(gi, groups.size()):
		if not _ahead.has(j):      # 앞질러 시작한 묶음은 이미 due · pending 에 있다
			rest.append_array(groups[j].ev)
	rest.sort()
	due.clear()
	pending.clear()
	_ahead.clear()
	gi = groups.size()
	for u in shown.size():
		_snap(u)
	for u in rout_wait.keys():
		field.rout(res.roster[u].key)
	rout_wait.clear()
	for i in rest:
		_apply(i, true)
	_finish()


func _finish() -> void:
	finished = true
	Sfx.tension(0.0)
	_showdown = false
	_wp_sample(true)
	if perf_sink.is_valid():      # 11/19 프레임 실측을 넘긴다 (온라인: 서버 기록)
		var fs := frame_stats()
		if not fs.is_empty():
			perf_sink.call(fs)
	_fr = {}
	# 흘려 넣은 결과가 엔진의 최종 병력과 같은지 확인한다
	var final: Array = res.ev[res.ev.size() - 1].s
	for u in shown.size():
		if absf(shown[u][0] - final[u][0]) > 1.0:
			push_warning("병력 불일치 %s: 화면 %.0f / 엔진 %d" % [res.roster[u].name, shown[u][0], final[u][0]])
	if not res.draw:
		field.celebrate("A" if res.win else "B")
	var txt := "무승부" if res.draw else ("승전" if res.win else "패전")
	var col: Color = DB.PAL.jade if res.win else DB.PAL.seal
	var sub := "잔존 %d부대 대 %d부대 · %s" % [res.left, res.eLeft, clock_text()]
	if res.mvp:
		sub += "\n수훈갑  %s  · 격파 %d" % [res.mvp.name, res.mvp.kills]
	hud.stamp(txt, sub, col)
	Sfx.play("lose" if res.draw or not res.win else "win")
	Sfx.music("lose" if res.draw or not res.win else "win")      # 짧은 마무리 곡 —— 끝나면 이 장면의 곡으로
	end_clock = clock
	ended.emit(res, inputs)
	log_box.append_text("\n[color=%s][b]%s[/b][/color] — %s\n" % [col.to_html(false), txt, sub.replace("\n", " · ")])


# ───────── 화면 위 표시 (전장 확대와 상관없이 같은 크기) ─────────

class Hud extends Control:
	var view: BattleView
	var story = preload("res://scripts/field/battle_story.gd").new()
	var _story_revision := -1
	var _story_caption := ""
	var _story_width := 0.0
	var floats := []
	var stamp_info = null
	var stamp_t := 0.0
	const ULT_NOTICE_LIFE := 2.0
	## 12/2 사용자 "전투의 보는 맛이 떨어진다" —— 전장이 글 · 판때기에 묻혔다(고유기 이름표 여럿 · 말풍선 · 인연 줄 · 위험 칸 · 이야기 줄).
	## CALM 이면 고유기 이름표는 진영마다 가장 새것 하나(한마디는 남긴다 —— 12/2 사용자 "말이 없어지니 이상"), 운기 줄은 하나(인연 합류 줄 · 초상 칩은 그대로 —— 12/2 사용자), 위험 칸 · 아래 이야기 줄은 접는다
	const CALM := true
	const CALM_NOTICES := 1
	const ULT_NOTICE_LIMIT := 16
	const ULT_NOTICE_W := 156.0
	const ULT_NOTICE_PORTRAIT := Vector2(30, 34)
	var ult_notices := {"A": [], "B": []}
	var _notice_styles := {}

	## 11/24 말풍선용 짧은 외침 (data/ult_shout_short.json, 인물 → 한마디). 표에 없으면 원래 외침의 첫 마디까지만
	static var _short_shout: Dictionary = {}
	static var _short_loaded := false
	static func short_shout(person: String, speech: String) -> String:
		if not _short_loaded:
			_short_loaded = true
			var f := FileAccess.open("res://data/ult_shout_short.json", FileAccess.READ)
			if f != null:
				var d = JSON.parse_string(f.get_as_text())
				if d is Dictionary:
					_short_shout = d
		if _short_shout.has(person):
			return str(_short_shout[person])
		var line := speech.strip_edges()
		if line.length() > 12:
			for i in range(3, line.length() - 1):
				if line[i] in "!?.…":
					return line.substr(0, i + 1)
				if line[i] == ",":
					return line.substr(0, i)
		return line

	## 빠른 · 미니 고유기 알림 —— 시전한 부대 이름표 바로 위에 초상 + 말풍선(기술명 · 외침). 여럿이 동시에 뜨고 서로 밀어낸다.
	## kit —— 11/27 키트 장수의 고유기면 {slot: "r", up …}: 기술명 앞에 R 딱지, 강화된 칸이면 초상 아랫변에 ◆
	func ult_notice(sq: Squad, skill: String, mini := false, speech := "", kit := {}) -> void:
		var queue: Array = ult_notices[sq.camp]
		if queue.size() >= ULT_NOTICE_LIMIT:
			queue.remove_at(0)
		if speech.strip_edges() == "" and DB.has_ult(sq.cid):
			speech = str(DB.ult_of(sq.cid).get("shout", ""))
		speech = short_shout(DB.person(sq.cid), speech)      # 11/24 사용자 「축약된 멘트로」 —— 말풍선은 짧은 한마디
		var n := {"who": DB.person(sq.cid), "cid": sq.cid, "key": sq.key, "camp": sq.camp, "skill": skill, "mini": mini, "age": 0.0,
			"speech": speech.strip_edges(), "anchor": Vector2(-9999, -9999), "rect": Rect2(), "kit": kit}
		n["lines"] = _notice_speech_lines(n.speech, ULT_NOTICE_W - 40.0 + 16.0)
		_ult_anchor(n)
		queue.append(n)

	func _notice_speech_lines(speech: String, width: float) -> Array:
		var lines := []
		var current := ""
		var room := maxf(40.0, width - 16.0)
		for word in speech.strip_edges().replace("\n", " ").split(" ", false):
			if current != "" and DB.font_bold.get_string_size(current + " " + word, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x <= room:
				current += " " + word
				continue
			if current != "":
				lines.append(current)
				current = ""
			for ch in word:
				if current != "" and DB.font_bold.get_string_size(current + ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x > room:
					lines.append(current)
					current = ""
				current += ch
		if current.strip_edges() != "":
			lines.append(current.strip_edges())
		if lines.size() > 2:
			lines.resize(2)
			var last: String = lines[1]
			while last.length() > 0 and DB.font_bold.get_string_size(last + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x > room:
				last = last.left(last.length() - 1)
			lines[1] = last + "…"
		return lines

	## 부대 이름표 윗변 가운데. 부대가 죽거나 사라지면 마지막 자리를 그대로 쓴다.
	func _ult_anchor(n: Dictionary) -> Vector2:
		var sq: Squad = view.field.squads.get(n.key)
		if sq != null and sq.alive:
			var marker: Dictionary = _painted_medals.get(n.key, {})
			if not marker.is_empty():
				var lab: Rect2 = marker.label
				n.anchor = Vector2(lab.get_center().x, lab.position.y)
			else:
				n.anchor = view.field.to_screen(sq.pos, 0.0) + (_tok_off.get(n.key, Vector2.ZERO) as Vector2) + Vector2(0, -26)
		return n.anchor

	func ult_notice_size(n: Dictionary) -> Vector2:
		var text_h := 16.0 + maxi(1, n.lines.size()) * 12.0
		return Vector2(minf(ULT_NOTICE_W, size.x - 8.0), maxf(ULT_NOTICE_PORTRAIT.y + 8.0, text_h + 6.0))

	func ult_notice_portrait_rect(n: Dictionary) -> Rect2:
		var r: Rect2 = n.rect
		return Rect2(r.position + Vector2(4, 4), ULT_NOTICE_PORTRAIT)

	## 매 프레임: 부대를 따라가며 위치를 정하고, 겹치면 위로 밀고, 화면 안으로 끌어온다.
	func layout_ult_notices() -> void:
		var all := []
		for camp in ["A", "B"]:
			all.append_array(ult_notices[camp])
		all.sort_custom(func(a, b): return a.age > b.age)
		var placed: Array = []
		var top := 40.0
		for n in all:
			var sz := ult_notice_size(n)
			var anchor := _ult_anchor(n)
			var pos := Vector2(anchor.x - sz.x * 0.5, anchor.y - 8.0 - sz.y)
			pos.x = clampf(pos.x, 4.0, maxf(4.0, size.x - sz.x - 4.0))
			var guard := 0
			var moved := true
			while moved and guard < 24:
				moved = false
				guard += 1
				for o: Rect2 in placed:
					if Rect2(pos, sz).grow(2.0).intersects(o):
						pos.y = o.position.y - sz.y - 3.0
						moved = true
			if pos.y < top:      # 위로 더 못 가면 부대 아래쪽으로
				pos.y = minf(maxf(top, anchor.y + 30.0), size.y - sz.y - 4.0)
				for o: Rect2 in placed:
					if Rect2(pos, sz).grow(2.0).intersects(o):
						pos.y = o.end.y + 3.0
			pos.y = clampf(pos.y, 4.0, maxf(4.0, size.y - sz.y - 4.0))
			n.rect = Rect2(pos, sz)
			placed.append(n.rect)

	func _tick_ult_notices(dt: float) -> void:
		if cut != null:
			return
		for camp in ["A", "B"]:
			var queue: Array = ult_notices[camp]
			for n in queue:
				n.age += dt # 전투 배속과 별개인 HUD 시간. 전투 시계는 건드리지 않는다.
			queue.assign(queue.filter(func(n): return n.age < ULT_NOTICE_LIFE))

	func _draw_ult_notices() -> void:
		if cut != null:
			return
		if CALM:
			for camp in ["A", "B"]:
				var q: Array = ult_notices[camp]
				if q.size() > CALM_NOTICES:
					q.assign(q.slice(q.size() - CALM_NOTICES))
		layout_ult_notices()
		for camp in ["A", "B"]:
			for n: Dictionary in ult_notices[camp]:
				_draw_ult_notice(n)

	func _draw_ult_notice(n: Dictionary) -> void:
		var r: Rect2 = n.rect
		var camp: String = n.camp
		var mini := bool(n.get("mini", false))
		var col: Color = PAINT_HP_COLORS[camp]
		var fade := clampf(minf(n.age / 0.12, (ULT_NOTICE_LIFE - n.age) / 0.25), 0.0, 1.0)
		var bg := Color(0.035, 0.035, 0.045, 0.93 * fade)
		var key := camp + ("m" if mini else "n")
		if not _notice_styles.has(key):
			var style := StyleBoxFlat.new()
			style.set_border_width_all(1 if mini else 2)
			style.set_corner_radius_all(6)
			_notice_styles[key] = style
		var st: StyleBoxFlat = _notice_styles[key]
		st.bg_color = bg
		st.border_color = Color(col, (0.75 if mini else 1.0) * fade)
		var a: Vector2 = n.anchor
		var tx := clampf(a.x, r.position.x + 12.0, r.end.x - 12.0)
		var below := r.position.y > a.y
		var base_y := r.position.y if below else r.end.y
		var tip := Vector2(tx, a.y + 4.0) if below else Vector2(tx, a.y - 2.0)
		if absf(tip.y - base_y) < 40.0:
			var l := Vector2(tx - 5.0, base_y)
			var rr := Vector2(tx + 5.0, base_y)
			draw_colored_polygon(PackedVector2Array([l, tip, rr]), bg)
			draw_line(l, tip, st.border_color, 1.0)
			draw_line(tip, rr, st.border_color, 1.0)
		draw_style_box(st, r)
		var pr := ult_notice_portrait_rect(n)
		Art.draw_portrait(self, pr, n.cid, 0.0, "face")
		draw_rect(pr, Color(col, 0.9 * fade), false, 1.0)
		var text_x := r.position.x + ULT_NOTICE_PORTRAIT.x + 10.0
		var text_w := r.end.x - text_x - 5.0
		var gold := Color(0.7, 0.88, 1.0, fade) if mini else Color(1.0, 0.82, 0.34, fade)
		var head := ("미니 『%s』" if mini else "『%s』") % n.skill
		var kq: Dictionary = n.get("kit", {})
		var head_x := text_x
		if not kq.is_empty():      # 11/27 키트 R —— 기술명 앞 딱지, 강화된 칸이면 초상 아랫변에 ◆
			KitFx.draw_chip(self, Vector2(text_x + 7.0, r.position.y + 10.0), 14.0, str(kq.slot), fade, 1.0 - clampf(n.age / 0.25, 0.0, 1.0))
			head_x += 16.0
			if bool(kq.get("up", false)):
				KitFx.draw_up(self, Vector2(pr.position.x + 6.0, pr.end.y - 4.0), 11.0, str(kq.slot), fade, true)
		draw_string(DB.font_bold, Vector2(head_x, r.position.y + 14.0), head, HORIZONTAL_ALIGNMENT_LEFT, text_w - (head_x - text_x), 11, gold)
		var lines: Array = n.lines
		for i in lines.size():
			draw_string(DB.font_bold, Vector2(text_x, r.position.y + 27.0 + i * 12.0), lines[i], HORIZONTAL_ALIGNMENT_LEFT, text_w, 10, Color(0.96, 0.92, 0.83, fade))
		if lines.is_empty():
			draw_string(DB.font_bold, Vector2(text_x, r.position.y + 27.0), n.who, HORIZONTAL_ALIGNMENT_LEFT, text_w, 10, Color(col.lightened(0.3), fade))

	# ── 11/27 장수 키트 칸 딱지 —— 장수 머리 위에 [칸 글자] 기술 이름 (삽화 화면만 · 등급 · 상위 둘 제한 없이 키트 장수 전부) ──
	# 사용자: 「아 쟤가 q 스킬이 발동이 됐구나, e 가 발동이 됐구나를 알 수 있어야 함」. 칸 색 · 글자 · 모양은 KitFx (scripts/field/painted_kit.gd)
	# 강화된 칸의 발동(up)은 겹테두리 + ◆. 강화 효과가 실제로 발동하면(kup) 그 이름을 칸 색 바탕의 큰 글씨로 따로 띄운다 (kit_pop —— 「연참!」)
	# 겹침: 같은 장수가 잇달아 쓰면 새것이 머리 바로 위, 앞의 것은 위로 밀린다 (장수마다 둘까지). 여러 장수가 함께 쓰면 서로 · 고유기 말풍선을 피해 위로 쌓인다
	const KIT_TAG_LIFE := 1.7       # 보이는 시간 (HUD 초 —— 전투가 1배속보다 빠르면 그만큼 빨리 간다 · 컷인 · 일시정지 동안은 멈춘다). 11/27 저녁 1.35 → 1.7 (발동이 드물어졌다)
	const KIT_TAG_LIFE_P := 1.9
	const KIT_POP_LIFE := 2.1       # 강화 이름 글씨 —— 한 전투에 몇 번 안 나온다, 놓치지 않게 길게
	const KIT_TAG_MAX := 14         # 한 화면에 떠 있는(기다리는 것 포함 26) 딱지 상한 —— 넘으면 오래된 것부터 걷는다
	const KIT_TAG_PER_UNIT := 2     # 한 장수 머리 위에 쌓이는 수 (연속 발동)
	const KIT_CROWD := 7            # 떠 있는 딱지가 이만큼이면 붐빈다 —— 장수마다 하나만 · 보이는 시간은 넷부터 줄어 열에서 0.7배
	const KIT_P_GAP := 2.5          # 같은 장수의 P 딱지 사이 최소 간격 (개성 말풍선은 잦다)
	const KIT_P_STEP := 0.14        # P 딱지가 한꺼번에 올 때 뜨는 간격 (개전 알림 —— 장수마다 차례로)
	const KIT_TAG_VISIBLE_MAX := 4
	const KIT_TAG_H := 18.0
	const KIT_CHIP := 15.0
	const KIT_FS := 13
	const KIT_UP := 11.0            # 「강화됨」 ◆ 크기
	const KIT_POP_H := 19.0         # 강화 이름 글씨의 받침 높이
	const KIT_POP_FS := 13
	var kit_tags: Array = []        # {id, key, slot, name, up, pop(강화 이름 글씨인가), age, life, w, h, tw, camp, anchor, dy, rect, want}
	var kit_tag_n := 0              # 점검용 —— 띄운 수
	var kit_draw_us := 0            # 점검용 —— 딱지 그리기에 쓴 시간 합(µs) · 그린 횟수
	var kit_draw_n := 0
	var kit_prewarm: Array = []     # 첫 그리기 때 미리 찍어 둘 [글, 글자 크기] (기술 이름 · 칸 글자 · 강화 이름 —— BattleView._kit_open 이 채운다)
	var _kit_p_at := {}             # 부대 key -> 마지막 P 딱지 시각 (HUD 초)
	var _kit_p_next := 0.0          # 다음 P 딱지가 뜰 수 있는 시각 (HUD 초)
	var _kit_time := 0.0

	## key 장수가 slot 칸을 썼다 —— 머리 위 딱지 (up 이면 강화된 칸: 겹테두리 + ◆). wait 초 뒤에 뜬다. 띄웠으면 실제로 기다리는 초(0 이상), 띄우지 않았으면 −1
	## (같은 발동이 겹쳐 왔거나 P 가 너무 잦을 때). P 는 여럿이 한꺼번에 와도(개전 알림) KIT_P_STEP 간격으로 차례로 뜬다
	func kit_tag(key: String, slot: String, nm: String, up := false, wait := 0.0) -> float:
		if not Type2View.painting_on() or not Kit.SLOT_N.has(slot) or nm == "":
			return -1.0
		var sq: Squad = view.field.squads.get(key)
		if sq == null:
			return -1.0
		wait = maxf(0.0, wait)
		if slot == "p":
			var at := maxf(_kit_time + wait, _kit_p_next)
			if at - float(_kit_p_at.get(key, -99.0)) < KIT_P_GAP:
				return -1.0
			_kit_p_at[key] = at
			_kit_p_next = at + KIT_P_STEP
			wait = at - _kit_time
		var mine := []
		for n: Dictionary in kit_tags:
			if n.key != key or bool(n.pop):
				continue
			if n.slot == slot and n.name == nm and float(n.age) < 0.45:
				return -1.0
			mine.append(n)
		var shown := kit_tags.filter(func(n): return float(n.age) >= 0.0 and not bool(n.pop))
		# 붐빌 때(여러 장수가 한꺼번에) —— 장수마다 하나만 남기고(새것이 앞의 것을 갈아 끼운다) 더 짧게 보인다
		var crowd := shown.size()
		while mine.size() >= (KIT_TAG_PER_UNIT if crowd < KIT_CROWD else 1):
			var old_tag: Dictionary = mine.pop_front()
			kit_tags.erase(old_tag)
			shown.erase(old_tag)
		while shown.size() >= KIT_TAG_MAX:
			kit_tags.erase(shown.pop_front())
		while kit_tags.size() >= KIT_TAG_MAX + 12:
			kit_tags.pop_front()
		var life := (KIT_TAG_LIFE_P if slot == "p" else KIT_TAG_LIFE) * lerpf(1.0, 0.7, clampf((crowd - 4) / 6.0, 0.0, 1.0))
		var tw: float = DB.font_bold.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, KIT_FS).x
		var w := KIT_CHIP + 5.0 + tw + 7.0 + (KIT_UP + 3.0 if up else 0.0)
		kit_tags.append({"id": kit_tag_n, "key": key, "slot": slot, "name": nm, "up": up, "pop": false, "age": -wait, "life": life,
			"w": w, "h": KIT_TAG_H, "tw": tw, "camp": sq.camp, "anchor": Vector2(-9999, -9999), "dy": NAN, "rect": Rect2(), "want": Rect2()})
		kit_tag_n += 1
		return wait

	## 강화 효과가 실제로 발동했다 —— key 부대(그 효과를 받은 부대) 머리 위에 강화 이름을 칸 색 바탕의 큰 글씨로 (「연참!」).
	## 기술 딱지보다 한 단계 세게: 흰 번쩍임과 함께 크게 튀어나와 두어 번 맥박치고 KIT_POP_LIFE 초 머문다. 붐빔 줄이기(짧게 · 장수당 하나)에 들지 않는다
	func kit_pop(key: String, slot: String, nm: String) -> void:
		if not Type2View.painting_on() or nm == "":
			return
		var sq: Squad = view.field.squads.get(key)
		if sq == null:
			return
		var text := nm + "!"
		for n: Dictionary in kit_tags:
			if bool(n.pop) and n.key == key and n.name == text and float(n.age) < 0.3:
				return
		while kit_tags.size() >= KIT_TAG_MAX + 12:
			kit_tags.pop_front()
		var tw: float = DB.font_bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, KIT_POP_FS).x
		kit_tags.append({"id": kit_tag_n, "key": key, "slot": slot, "name": text, "up": true, "pop": true, "age": 0.0, "life": KIT_POP_LIFE,
			"w": 10.0 + 15.0 + 3.0 + tw + 11.0, "h": KIT_POP_H, "tw": tw, "camp": sq.camp, "anchor": Vector2(-9999, -9999), "dy": NAN, "rect": Rect2(), "want": Rect2()})
		kit_tag_n += 1

	func _tick_kit_tags(dt: float) -> void:
		_kit_time += dt
		if kit_tags.is_empty() or cut != null or view.speed == 0.0:
			return
		var k := dt * maxf(1.0, float(view.field.time_scale) if view.field != null else 1.0)
		for n: Dictionary in kit_tags:
			n.age += k
		kit_tags = kit_tags.filter(func(n): return float(n.age) < float(n.life))

	## 장수 머리 위 (HUD 좌표) —— 장수 인형의 정수리. 인형이 없으면 부대 가운데 조금 위. 부대가 사라지면 마지막 자리를 그대로 쓴다
	func _kit_anchor(n: Dictionary, painting, xf: Transform2D) -> Vector2:
		var sq: Squad = view.field.squads.get(n.key)
		if sq != null and sq.state != "gone" and sq.fade > 0.05:
			if painting != null and painting.hero_feet.has(n.key):
				var top: Vector2 = painting.hero_feet[n.key] - Vector2(0.0, float(painting.hero_h.get(n.key, 36.0)))
				n.anchor = xf * top
			else:
				n.anchor = view.field.to_screen(sq.pos, 0.0) + Vector2(0.0, -34.0)
		return n.anchor

	func _visible_kit_tags() -> Array:
		var painting = view.type2.painting if view.type2 != null else null
		if painting != null:
			var lead: Dictionary = painting.kit.focus_cast(float(painting.last_clock))
			if not lead.is_empty():
				for i in range(kit_tags.size() - 1, -1, -1):
					var tag: Dictionary = kit_tags[i]
					if float(tag.age) >= 0.0 and not tag.pop and tag.key == lead.key and tag.slot == lead.slot:
						return [tag]
				return []
		var visible_tags := []
		var units := {}
		for ultimate in [true, false]:
			for i in range(kit_tags.size() - 1, -1, -1):
				var tag: Dictionary = kit_tags[i]
				if float(tag.age) < 0.0 or units.has(tag.key) or (tag.slot == "r" and not tag.pop) != ultimate:
					continue
				visible_tags.append(tag)
				units[tag.key] = true
				if visible_tags.size() >= KIT_TAG_VISIBLE_MAX:
					return visible_tags
		return visible_tags

	func _layout_kit_tags(visible_tags: Array) -> void:
		var painting = view.type2.painting if view.type2 != null else null
		var xf := Transform2D()
		if painting != null:
			xf = get_global_transform_with_canvas().affine_inverse() * painting.get_global_transform_with_canvas()
		var placed: Array = []
		for camp in ["A", "B"]:      # 고유기 말풍선은 피해 간다 (먼저 놓였다)
			for nn: Dictionary in ult_notices[camp]:
				placed.append(nn.rect)
		placed.append_array(_threat_rects)
		# Damage numbers have already been drawn. Keep the opaque skill plates off them.
		var numbers: Array[Rect2] = []
		for f: Dictionary in floats:
			if f.get("num", false) and f.has("rect"):
				numbers.append((f.rect as Rect2).grow(3.0))
		placed.append_array(numbers)
		if _announcement_rect.has_area():
			placed.append(_announcement_rect)
		var pad := Vector2(1.0, 1.0)
		for n: Dictionary in visible_tags:
			var a := _kit_anchor(n, painting, xf)
			var sz := Vector2(float(n.w), float(n.h))
			var pos := Vector2(clampf(a.x - sz.x * 0.5, 3.0, maxf(3.0, size.x - sz.x - 3.0)), a.y - sz.y - 7.0)
			var probe := Rect2(pos - pad, sz + pad * 2.0)
			var guard := 0
			var moved := true
			while moved and guard < 16:
				moved = false
				guard += 1
				for o: Rect2 in placed:
					if probe.intersects(o):
						probe.position.y = o.position.y - sz.y - 3.0
						moved = true
			if probe.position.y < _float_top + 1.0:      # 위로 더 쌓을 자리가 없다 (맨 윗줄 장수) —— 머리 아래쪽으로 내려 쌓는다
				probe.position.y = maxf(_float_top + 1.0, a.y + 3.0)
				guard = 0
				moved = true
				while moved and guard < 16:
					moved = false
					guard += 1
					for o: Rect2 in placed:
						if probe.intersects(o):
							probe.position.y = o.end.y + 1.0
							moved = true
			pos.y = probe.position.y + 1.0
			placed.append(Rect2(pos, sz))
			n.want = Rect2(pos, sz)      # 자리 잡기가 정한 자리 (점검용 —— 그리는 자리 rect 는 여기로 부드럽게 따라간다)
			var want := pos.y - a.y      # 밀릴 때 튀지 않게 —— 가로는 장수를 그대로 따라가고 세로만 부드럽게
			n.dy = want if is_nan(float(n.dy)) else lerpf(float(n.dy), want, 0.45)
			n.rect = Rect2(Vector2(pos.x, a.y + float(n.dy)), sz)
			for number in numbers:
				if number.intersects(n.rect):
					n.dy = want
					n.rect = n.want
					break

	## 세 번에 나눠 그린다 —— ① 받침 · 칸 바탕(둥근 면 그림) ② 테두리(둥근 테 그림) ③ 글자 · 꼬리 · ◆.
	## 같은 그림끼리 이어 그리면 렌더러가 한 번에 그린다 (딱지마다 그림을 번갈아 쓰면 딱지 수 × 여덟 번으로 쪼개진다). 둥근 상자(StyleBoxFlat) · 다각형은 쓰지 않는다
	##   기술 딱지: 어두운 받침(아군 남빛 · 적 검붉음) + 칸 색 테두리 + 칸 색 칸 바탕에 글자 + 기술 이름. 강화된 칸이면 바깥에 밝은 테 한 겹 더(겹테두리) + 이름 뒤 ◆
	##   강화 이름(pop): 색을 뒤집는다 —— 칸 색 받침에 먹 글씨 「◆ 연참!」, 흰 테. 크게 튀어나와(1.6배 → 1) 두어 번 맥박친다
	func _draw_kit_tags() -> void:
		if kit_tags.is_empty() or cut != null:
			return
		var t0 := Time.get_ticks_usec()
		var visible_tags := _visible_kit_tags()
		_layout_kit_tags(visible_tags)
		var fb := DB.font_bold
		var K: float = KitFx.PILL_K
		var live: Array = []
		for n: Dictionary in visible_tags:      # ① 받침 · 칸 바탕
			var age := float(n.age)
			if age < 0.0:
				continue
			live.append(n)
			var r: Rect2 = n.rect
			var fade := clampf(age / 0.08, 0.0, 1.0) * clampf((float(n.life) - age) / 0.25, 0.0, 1.0)
			var col := KitFx.slot_col(str(n.slot))
			var pop := lerpf(1.08, 1.0, ease(clampf(age / 0.14, 0.0, 1.0), 0.4))

			n["fade"] = fade
			n["sc"] = pop
			draw_set_transform(r.get_center(), 0.0, Vector2.ONE * (pop / K))
			var big := Rect2(-r.size * 0.5 * K, r.size * K)
			if bool(n.pop):
				KitFx.draw_pill(self, 0, big.grow(2.0 * K), Color(0.05, 0.045, 0.04, 0.9 * fade))
				KitFx.draw_pill(self, 0, big, Color(col.lerp(Color.WHITE, 0.9 * (1.0 - clampf(age / 0.28, 0.0, 1.0))), fade))
				continue
			if bool(n.up):      # 겹테두리의 바깥 테가 설 자리까지 받침을 넓힌다
				KitFx.draw_pill(self, 0, big.grow(3.5 * K), Color(0.03, 0.03, 0.04, 0.9 * fade))
			KitFx.draw_pill(self, 0, big, Color(0.035, 0.05, 0.09, 0.74 * fade) if n.camp == "A" else Color(0.11, 0.035, 0.03, 0.74 * fade))
			if KitFx.tex("slot_" + str(n.slot)) == null:
				var flash := 1.0 - clampf(age / 0.22, 0.0, 1.0)
				var chip_r := Rect2(big.position + Vector2(2.0, 2.0) * K, Vector2(KIT_CHIP - 2.0, r.size.y - 4.0) * K)
				if str(n.slot) == "p":      # P 는 동그란 바탕 (모양으로도 갈린다)
					draw_texture_rect(KitFx.baked()[2], chip_r.grow(K), false, Color(col.lerp(Color.WHITE, 0.85 * flash), fade))
				else:
					KitFx.draw_pill(self, 0, chip_r, Color(col.lerp(Color.WHITE, 0.85 * flash), fade))
		for n: Dictionary in live:      # ② 테두리
			var r: Rect2 = n.rect
			var fade: float = n.fade
			var col := KitFx.slot_col(str(n.slot))
			draw_set_transform(r.get_center(), 0.0, Vector2.ONE * (float(n.sc) / K))
			var big := Rect2(-r.size * 0.5 * K, r.size * K)
			if bool(n.pop):
				KitFx.draw_pill(self, 1, big, Color(1.0, 0.98, 0.9, 0.95 * fade))
				continue
			if bool(n.up):      # 강화된 칸 —— 칸 색 테두리 밖에 밝은 테 한 겹 더
				KitFx.draw_pill(self, 1, big.grow(3.5 * K), Color(col.lightened(0.45), 0.95 * fade))
			KitFx.draw_pill(self, 1, big, Color(col, fade))
		for n: Dictionary in live:      # ③ 글자 · 꼬리 · ◆
			var r: Rect2 = n.rect
			var fade: float = n.fade
			var slot := str(n.slot)
			var col := KitFx.slot_col(slot)
			var c := r.get_center()
			var box := Rect2(-r.size * 0.5, r.size)
			draw_set_transform(c, 0.0, Vector2.ONE * float(n.sc))
			var a: Vector2 = n.anchor
			if absf(r.end.y - a.y) < 14.0:      # 꼬리 —— 머리 바로 위에 있을 때만 (위로 밀려 쌓인 것은 꼬리 없이)
				var tx := clampf(a.x - c.x, box.position.x + 9.0, box.end.x - 9.0)
				draw_primitive(PackedVector2Array([Vector2(tx - 4.5, box.end.y - 0.5), Vector2(tx, box.end.y + 5.0), Vector2(tx + 4.5, box.end.y - 0.5)]),
					PackedColorArray([Color(Color(1.0, 0.98, 0.9) if bool(n.pop) else col, fade)]), KitFx._no_uv)
			if bool(n.pop):      # 「◆ 연참!」 —— 칸 색 받침 위 먹 글씨
				var ink := Color(0.07, 0.06, 0.04, fade)
				draw_string(fb, Vector2(box.position.x + 9.0, 5.2), "◆", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, ink)
				draw_string(fb, Vector2(box.position.x + 10.0 + 15.0 + 3.0, 6.2), n.name, HORIZONTAL_ALIGNMENT_LEFT, -1, KIT_POP_FS, ink)
				continue
			var chip := Rect2(box.position + Vector2(2.0, 2.0), Vector2(KIT_CHIP - 2.0, box.size.y - 4.0))
			var chip_art: Texture2D = KitFx.tex("slot_" + slot)
			if chip_art != null:
				draw_texture_rect(chip_art, chip.grow(1.5), false, Color(1, 1, 1, fade))
			else:
				draw_string(fb, Vector2(chip.position.x, 4.8), str(Kit.SLOT_N[slot]), HORIZONTAL_ALIGNMENT_CENTER, chip.size.x, KIT_FS, Color(0.07, 0.06, 0.04, fade))
			var tx0 := box.position.x + KIT_CHIP + 5.0
			draw_string(fb, Vector2(tx0, 4.8), n.name, HORIZONTAL_ALIGNMENT_LEFT, -1, KIT_FS, Color(Color("#fff4d8").lerp(col, 0.12), fade))      # 외곽선 없이 (어두운 받침 위 —— 외곽선 글리프를 새로 만들지 않는다)
			if bool(n.up):
				KitFx.draw_up(self, Vector2(tx0 + float(n.tw) + 3.0 + KIT_UP * 0.5, 0.0), KIT_UP, slot, fade)
		draw_set_transform(Vector2.ZERO)
		kit_draw_us += Time.get_ticks_usec() - t0
		kit_draw_n += 1

	func reset() -> void:
		kit_tags.clear()
		_kit_p_at.clear()
		_kit_p_next = 0.0
		kit_tag_n = 0
		ult_notices.A.clear()
		ult_notices.B.clear()
		story.reset(view.res.get("roster", []))
		_story_revision = -1
		if _medal_cache.size() > 600:      # 11/9 구운 메달은 (장수 · 진영 · 등급색 · 크기 · 배율)이 키라 전투를 넘어 써도 된다 —— 너무 쌓였을 때만 비운다
			_medal_cache.clear()
		_tok_tex.clear()
		_tok_name.clear()
		_hp_grid_cache.clear()
		_hl.clear()
		for k in _medal_nodes:
			_medal_nodes[k].queue_free()
		_medal_nodes.clear()
		for k in _badge_nodes:
			_badge_nodes[k].queue_free()
		_badge_nodes.clear()
		_badge_icons.clear()
		_tok_off.clear()
		_tok_want.clear()
		_painted_medals.clear()
		_emph_n = -1
		floats.clear()
		_deck_seen.clear()
		_deck_links.clear()
		stamp_info = null
		chains_fx.clear()
		kills.clear()
		chain_pop = null
		charges.clear()
		decisive_on = false
		decisive_age = 99.0
		mrout = null

	## 격파 (11/4) —— 무너진 적 장수 자리에 메달이 크게 찍혔다가 금이 가며 떨어진다
	var kills := []

	func kill_mark(sq: Squad) -> void:
		if Type2View.painting_on():
			return
		kills.append({"p": sq.pos, "cid": sq.cid, "name": DB.person(sq.cid) if sq.tier > 2 else sq.row.name,
			"tier": sq.tier, "t0": view.clock, "r": randf_range(-0.5, 0.5)})

	func _draw_kills() -> void:
		const LIFE := 1.1
		var keep := []
		for k in kills:
			var t: float = view.clock - k.t0
			if t > LIFE:
				continue
			keep.append(k)
			var p := _to_screen(k.p, 6.0)
			if p.x < -9999:
				continue
			var u := t / LIFE
			var a := clampf(t / 0.08, 0, 1) * clampf((LIFE - t) / 0.3, 0, 1)
			var sc := lerpf(1.6, 1.0, ease(clampf(t / 0.18, 0, 1), 0.4))
			var r := 22.0 if k.tier >= 3 else 14.0
			var drop := ease(clampf((t - 0.5) / 0.6, 0, 1), 2.0) * 26.0
			draw_set_transform(p + Vector2(0, -30 + drop), lerpf(0.0, k.r, ease(clampf((t - 0.5) / 0.6, 0, 1), 2.0)), Vector2.ONE * sc)
			draw_circle(Vector2.ZERO, r + 3.0, Color(0, 0, 0, 0.6 * a))
			draw_circle(Vector2.ZERO, r + 2.0, Color(DB.tier_color(k.cid), a))
			draw_circle(Vector2.ZERO, r + 0.6, Color(War3D.TEAM.B, a))
			if k.tier >= 3:
				Art.draw_face_circle(self, Vector2.ZERO, r, k.cid, a)
			else:
				draw_circle(Vector2.ZERO, r, Color(0.3, 0.1, 0.08, a))
			draw_circle(Vector2.ZERO, r, Color(0.25, 0.02, 0.0, 0.12 * a + 0.45 * u * u))      # 떨어지며 어두워진다
			# 금 —— 비스듬한 꺾인 선, 0.25초 뒤에 간다
			if t > 0.25:
				var ca := clampf((t - 0.25) / 0.1, 0, 1) * a
				var pts := PackedVector2Array([Vector2(-r * 0.55, -r * 0.9), Vector2(-r * 0.1, -r * 0.2), Vector2(-r * 0.35, r * 0.15), Vector2(r * 0.25, r * 0.95)])
				draw_polyline(pts, Color(0.05, 0.02, 0.0, ca), 3.0)
				draw_polyline(pts, Color(1.0, 0.9, 0.7, ca), 1.2)
			draw_set_transform(Vector2.ZERO)
			var fd := DB.font_display
			var tp := p + Vector2(-80, -30 - r * sc - 12 - u * 10)
			draw_string_outline(fd, tp, "격파!", HORIZONTAL_ALIGNMENT_CENTER, 160, 20, 6, Color(0, 0, 0, a))
			draw_string(fd, tp, "격파!", HORIZONTAL_ALIGNMENT_CENTER, 160, 20, Color("#ffd257", a))
		kills = keep

	## 아군 연쇄 큰 알림 (11/4) —— 화면 위 가운데에 "연쇄 ×n" 이 쾅 찍힌다 (3회부터)
	var chain_pop = null

	func _draw_chain_pop() -> void:
		if Type2View.painting_on():
			chain_pop = null
			return
		if chain_pop == null:
			return
		var t: float = view.clock - chain_pop.t0
		if t > 1.1:
			chain_pop = null
			return
		var a := clampf(t / 0.06, 0, 1) * clampf((1.1 - t) / 0.3, 0, 1)
		var sc := lerpf(2.2, 1.0, ease(clampf(t / 0.16, 0, 1), 0.35))
		var n: int = chain_pop.n
		var txt := "%s 연쇄 ×%d" % [chain_pop.name, n]
		var fs := 22 + mini(n, 10)
		var fd := DB.font_display
		draw_set_transform(Vector2(size.x / 2, 112), 0, Vector2.ONE * sc)
		draw_string_outline(fd, Vector2(-200, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 400, fs, 8, Color(0.2, 0.08, 0, a))
		draw_string(fd, Vector2(-200, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 400, fs, Color("#ffd257").lerp(Color.WHITE, 0.3 * (1.0 - clampf(t / 0.3, 0, 1))) * Color(1, 1, 1, a))
		draw_set_transform(Vector2.ZERO)

	var ann = null
	var _flash := Color(0, 0, 0, 0)
	var _flash_t := 9.0

	## 고유기 섬광 —— 화면 전체가 그 빛으로 번쩍였다가 0.35초에 걸쳐 걷힌다
	var _flash_k := 1.0
	func flash(col: Color, big := false) -> void:
		_flash = col
		_flash_t = 0.0
		_flash_k = (0.5 if big else 0.22) if view.field.flat != null else 1.0      # 11/6 타입2: 번쩍임을 옅은 물듦으로. 고유기 폭발(big)은 세게 (명세 3단계)

	func announce(text: String, col: Color) -> void:
		ann = {"text": text, "col": col, "t": 0.0}

	# 12/2 격파 기록 줄 —— 오른쪽 위에 「관우 ⚔ 화웅」 세 줄까지 (실제 초로 FEED_LIFE 동안)
	const FEED_LIFE := 4.5
	const FEED_MAX := 3
	var feed := []
	var _beat_ms := -99999
	var _wp_show := 0.5

	func feed_add(by: String, key: String) -> void:
		var sq: Squad = view.field.squads.get(key)
		if sq == null:
			return
		var a: Squad = view.field.squads.get(by)
		if a != null and a.camp == sq.camp:
			a = null
		feed.push_front({"a": DB.person(a.cid) if a != null else "", "ac": a.camp if a != null else "", "f": DB.person(sq.cid), "fc": sq.camp, "ms": Time.get_ticks_msec()})
		feed = feed.slice(0, FEED_MAX)

	func beat() -> void:
		_beat_ms = Time.get_ticks_msec()

	func _draw_feed() -> void:
		var now := Time.get_ticks_msec()
		feed = feed.filter(func(x): return now - int(x.ms) < int(FEED_LIFE * 1000.0))
		if feed.is_empty():
			return
		var fb := DB.font_bold
		var fs := 12
		var sep := " ⚔ " if fb.has_char(0x2694) else " › "
		var y := 72.0
		for x in feed:
			var age := (now - int(x.ms)) / 1000.0
			var al := clampf(age / 0.15, 0.0, 1.0) * clampf((FEED_LIFE - age) / 0.6, 0.0, 1.0)
			var ca := Color("#a9c8f0") if x.ac == "A" else Color("#f0aaa2")
			var cf := Color("#a9c8f0") if x.fc == "A" else Color("#f0aaa2")
			var parts := []
			if str(x.a) != "":
				parts = [[str(x.a), ca], [sep, Color(DB.PAL.paper, 0.8)], [str(x.f), cf]]
			else:
				parts = [[str(x.f), cf], [" 패주", Color(DB.PAL.paper, 0.8)]]
			var w := 0.0
			for pt in parts:
				w += fb.get_string_size(pt[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var x0 := size.x - 8.0 - w
			draw_rect(Rect2(x0 - 6.0, y - fs - 3.0, w + 12.0, fs + 8.0), Color(0, 0, 0, 0.45 * al))
			for pt in parts:
				draw_string_outline(fb, Vector2(x0, y), pt[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, al))
				draw_string(fb, Vector2(x0, y), pt[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(pt[1], al))
				x0 += fb.get_string_size(pt[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			y += fs + 9.0

	## 최후의 대결 —— 가장자리 어둠 + 북소리마다 붉게 한 번 뛴다
	func _draw_showdown() -> void:
		if not view._showdown or view.finished:
			return
		var pulse := exp(-float(Time.get_ticks_msec() - _beat_ms) / 1000.0 * 5.0)
		var base := 0.10 + 0.08 * view._sd_k
		for i in 7:
			var a := (base + 0.10 * pulse) * (7 - i) / 7.0
			draw_rect(Rect2(Vector2.ZERO, size).grow(-i * 14.0), Color(0.25 * pulse, 0, 0, a), false, 14.0)

	## 끝난 뒤 승률 흐름 —— 결과 낙관 아래 작은 그래프 (위 = 아군 우세)
	func _draw_wp_graph(top: float) -> void:
		var h: Array = view.wp_hist
		if h.size() < 3:
			return
		var w := minf(220.0, size.x - 60.0)
		var gh := 46.0
		var x0 := (size.x - w) * 0.5
		var t1: float = maxf(0.1, float(h[h.size() - 1][0]))
		var a := clampf(stamp_t / 0.4, 0.0, 1.0)
		draw_rect(Rect2(x0 - 6.0, top - 4.0, w + 12.0, gh + 8.0), Color(0, 0, 0, 0.5 * a))
		draw_line(Vector2(x0, top + gh * 0.5), Vector2(x0 + w, top + gh * 0.5), Color(1, 1, 1, 0.25 * a), 1.0)
		for i in range(1, h.size()):
			var p0 := Vector2(x0 + w * float(h[i - 1][0]) / t1, top + gh * (1.0 - float(h[i - 1][1])))
			var p1 := Vector2(x0 + w * float(h[i][0]) / t1, top + gh * (1.0 - float(h[i][1])))
			var up: bool = float(h[i][1]) + float(h[i - 1][1]) >= 1.0
			draw_line(p0, p1, Color(War3D.TEAM.A if up else War3D.TEAM.B, a), 2.0, true)
		_text(DB.font_body, Vector2(x0, top + gh + 16.0), "승률 흐름", HORIZONTAL_ALIGNMENT_CENTER, w, UI.FS_CAP, Color(DB.PAL.paper, 0.7 * a))

	# ───────── 11/15 인연기 연출 강화 (화면 전용 —— 엔진 · 판정 · 사건 순서 그대로) ─────────
	## 모음(화면이 어두워지고 장수들에게서 빛줄기가 한 점으로) → 터짐(흰 섬광 · 충격파 링 · 적 부대마다 차례로 연쇄 폭발 · 틀별 연출) → 이름 띠(쾅 찍히듯)
	const FIN_LIFE := 2.4
	var fins := []

	## d: {col, kind, g(모음 초), k(세기 1/약), q(품질 0~2), name, label, mates[{k}], mkeys, tgt, total}
	func fin_start(d: Dictionary) -> void:
		d["t"] = 0.0
		fins.append(d)
		if fins.size() > 3:
			fins.pop_front()

	func _fin_tick(dt: float) -> void:
		if fins.is_empty():
			return
		for f in fins:
			f.t += dt
		fins = fins.filter(func(f): return f.t < FIN_LIFE + f.g)

	func _fin_pt(k: String, lift: float) -> Vector2:
		var sq = view.field.squads.get(k)
		if sq == null:
			return Vector2(-99999, -99999)
		return _to_screen(sq.pos, lift)

	func _draw_fins() -> void:
		for f in fins:
			_draw_fin(f)

	func _draw_fin(f: Dictionary) -> void:
		var t: float = f.t
		var G: float = f.g
		var col: Color = f.col
		var qi: int = f.q
		var kind: String = f.kind
		var sk: float = f.k
		var tb := t - G
		# 모음의 한 점 —— 장수들 위치의 평균 (없으면 화면 가운데)
		var cp := Vector2(size.x * 0.5, size.y * 0.5)
		var pts := []
		for k in f.mkeys:
			var p := _fin_pt(k, 7.0)
			if p.x > -5000.0:
				pts.append(p)
		if not pts.is_empty():
			cp = Vector2.ZERO
			for p in pts:
				cp += p
			cp /= pts.size()
			cp.y -= 18.0
		# 어두워짐
		var dim := 0.0
		if tb < 0.0:
			dim = 0.4 * sk * ease(clampf(t / maxf(G, 0.01), 0, 1), 0.6)
		else:
			dim = 0.4 * sk * clampf(1.0 - tb / 0.35, 0, 1)
		if dim > 0.01:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, dim))
		# 모음 —— 빛줄기가 한 점으로
		if tb < 0.12:
			var u := clampf(t / maxf(G, 0.01), 0, 1)
			var fade := 1.0 - clampf(tb / 0.12, 0, 1)
			for p in pts:
				var head: Vector2 = p.lerp(cp, ease(u, 2.2))
				var tail: Vector2 = p.lerp(cp, ease(maxf(0.0, u - 0.4), 2.2))
				draw_line(tail, head, Color(col, 0.8 * fade), 7.0)
				draw_line(tail, head, Color(1, 1, 1, 0.9 * fade), 2.5)
				draw_circle(head, 5.0 + 5.0 * u, Color(1, 1, 1, 0.9 * fade))
				if qi >= 1:
					var nrm := (head - tail).orthogonal().normalized() * 12.0 * (1.0 - u)
					draw_line(tail + nrm, head, Color(col, 0.45 * fade), 2.0)
					draw_line(tail - nrm, head, Color(col, 0.45 * fade), 2.0)
			draw_circle(cp, 10.0 + 34.0 * u, Color(col, 0.28 * u * fade))
			draw_circle(cp, 5.0 + 14.0 * u, Color(1, 1, 1, 0.75 * u * fade))
		if tb < 0.0:
			return
		# 흰 섬광 핵 → 틀 색 충격파 링 2~3겹
		if tb < 0.22:
			var a := 1.0 - tb / 0.22
			draw_circle(cp, 40.0 + 150.0 * tb / 0.22, Color(1, 1, 1, 0.8 * a * sk))
		for i in (2 if qi == 0 else 3):
			var d0 := i * 0.09
			var u := (tb - d0) / 0.6
			if u < 0.0 or u >= 1.0:
				continue
			var r := ease(u, 0.35) * size.y * (0.5 + 0.17 * i)
			var rc: Color = Color.WHITE.lerp(col, 0.5) if i == 0 else col
			draw_arc(cp, r, 0, TAU, 40 if qi == 0 else 64, Color(rc, 0.85 * (1.0 - u) * sk), 3.0 + 11.0 * (1.0 - u) * (1.0 - i * 0.25))
		# 일격 —— 화면을 가로지르는 큰 참격선 (엇갈려 두 줄)
		if kind == "duel":
			for s in (1 if qi == 0 else 2):
				var ts := tb - s * 0.09
				if ts < 0.0 or ts > 0.6:
					continue
				var A := Vector2(-30, size.y * 0.2) if s == 0 else Vector2(size.x + 30, size.y * 0.3)
				var B := Vector2(size.x + 30, size.y * 0.8) if s == 0 else Vector2(-30, size.y * 0.72)
				var E := A.lerp(B, ease(clampf(ts / 0.1, 0, 1), 0.5))
				var a := 1.0 - clampf((ts - 0.1) / 0.5, 0, 1)
				var hw := 30.0 * (1.0 - clampf(ts / 0.6, 0, 1) * 0.85)
				var nrm := (E - A).orthogonal().normalized() * hw
				var mid := A.lerp(E, 0.5)
				if A.distance_squared_to(E) > 9.0:      # 11/19 길이 0 인 첫 프레임은 건너뛴다 (다각형 오류)
					draw_colored_polygon(PackedVector2Array([A, mid + nrm, E, mid - nrm]), Color(col, 0.85 * a * sk))
				draw_line(A, E, Color(1, 1, 1, a), 2.0 + 4.0 * (1.0 - clampf(ts / 0.4, 0, 1)))
		# 맞은 부대마다 차례로 팡 팡 팡 (불바다: 불꽃 기둥 · 기세: 금빛이 위로 솟구침)
		var tg: Array = f.tgt
		var step := 0.1 if tg.size() <= 9 else 0.08
		var life := 1.3 if kind == "rally" else 0.85
		var nsp: int = [5, 8, 12][qi]
		for j in tg.size():
			var lt := tb - j * step
			if lt < 0.0 or lt > life:
				continue
			var p := _fin_pt(tg[j], 3.0)
			if p.x < -5000.0:
				continue
			var u := clampf(lt / 0.5, 0, 1)
			draw_circle(p, 10.0 + 34.0 * ease(clampf(lt / 0.18, 0, 1), 0.4), Color(Color.WHITE.lerp(col, clampf(lt / 0.2, 0, 1)), 0.7 * clampf(1.0 - lt / 0.3, 0, 1) * sk))
			if u < 1.0:
				draw_arc(p, 14.0 + 58.0 * ease(u, 0.4), 0, TAU, 20 if qi == 0 else 32, Color(col, 0.9 * (1.0 - u)), 1.5 + 4.0 * (1.0 - u))
				for s in nsp:
					var dir := Vector2.from_angle(TAU * s / nsp + j * 0.7)
					var l1 := 12.0 + 62.0 * ease(u, 0.4)
					draw_line(p + dir * l1 * 0.5, p + dir * l1, Color(1, 0.95, 0.8, 1.0 - u), 2.0)
			if kind == "fire":
				var h := 140.0 * ease(clampf(lt / 0.25, 0, 1), 0.5) * (1.0 - clampf((lt - 0.45) / 0.4, 0, 1))
				var w := 17.0 + 5.0 * sin(lt * 38.0 + j)
				var b := p + Vector2(0, 8)
				if h > 4.0:
					draw_colored_polygon(PackedVector2Array([b + Vector2(-w, 0), b + Vector2(-w * 0.35, -h * 0.55), b + Vector2(0, -h), b + Vector2(w * 0.35, -h * 0.5), b + Vector2(w, 0)]), Color(col, 0.78))
					draw_colored_polygon(PackedVector2Array([b + Vector2(-w * 0.5, 0), b + Vector2(0, -h * 0.65), b + Vector2(w * 0.5, 0)]), Color(Color.WHITE.lerp(col, 0.35), 0.8))
			elif kind == "rally":
				var h := 150.0 * ease(clampf(lt / 0.4, 0, 1), 0.5)
				var fa := 1.0 - clampf((lt - 0.7) / 0.6, 0, 1)
				var b := p + Vector2(0, 6)
				if h > 2.0:      # 11/19 높이 0 인 첫 프레임은 건너뛴다 (다각형 오류)
					draw_polygon(PackedVector2Array([b + Vector2(-22, 0), b + Vector2(22, 0), b + Vector2(14, -h), b + Vector2(-14, -h)]),
						PackedColorArray([Color(col, 0.5 * fa), Color(col, 0.5 * fa), Color(col, 0.0), Color(col, 0.0)]))
				var nst: int = [3, 5, 7][qi]
				for s in nst:
					var ox := (s - (nst - 1) * 0.5) * 7.0
					var ph := fmod(lt * 2.0 + s * 0.37, 1.0)
					var y0 := b.y - ph * 160.0
					draw_line(Vector2(b.x + ox, y0), Vector2(b.x + ox, y0 + 34.0), Color(1, 0.95, 0.7, (1.0 - ph) * fa), 2.5)
		# 큰 피해 숫자 —— 합쳐 한 번 크게 (세어 올라가며 쾅)
		if float(f.total) > 0.0 and tb > 0.3 and tb < 1.7:
			var u := tb - 0.3
			var sc := lerpf(1.9, 1.0, ease(clampf(u / 0.2, 0, 1), 0.3))
			var a := clampf(u / 0.08, 0, 1) * clampf((1.7 - tb) / 0.4, 0, 1)
			var txt := "-" + Battle.num(float(f.total) * ease(clampf(u / 0.4, 0, 1), 0.4))
			draw_set_transform(Vector2(size.x * 0.5, size.y * 0.52 - u * 14.0), 0, Vector2.ONE * sc)
			draw_string_outline(DB.font_display, Vector2(-160, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 320, 44, 10, Color(0.15, 0.02, 0.0, a))
			draw_string(DB.font_display, Vector2(-160, 0), txt, HORIZONTAL_ALIGNMENT_CENTER, 320, 44, Color(1, 0.96, 0.85, a))
			draw_set_transform(Vector2.ZERO)
		# 이름 띠 —— 붓글씨 큰 글자가 쾅 찍히듯 (크게 → 제자리로 튕김) + 구성원 초상
		if tb < FIN_LIFE - 0.1:
			var fade := clampf(tb / 0.06, 0, 1) * clampf((FIN_LIFE - 0.1 - tb) / 0.4, 0, 1)
			var cy := size.y * 0.33
			draw_rect(Rect2(0, cy - 52, size.x, 118), Color(0, 0, 0, 0.58 * fade))
			draw_rect(Rect2(0, cy - 52, size.x, 3), Color(col, 0.9 * fade))
			draw_rect(Rect2(0, cy + 63, size.x, 3), Color(col, 0.9 * fade))
			var fs := 48
			while fs > 20 and DB.font_display.get_string_size(f.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x - 40:
				fs -= 2
			var sc := 1.0
			if tb < 0.14:
				sc = lerpf(2.5, 0.9, ease(tb / 0.14, 2.0))
			elif tb < 0.32:
				sc = lerpf(0.9, 1.0, 1.0 - pow(1.0 - (tb - 0.14) / 0.18, 2.0)) + 0.06 * sin((tb - 0.14) / 0.18 * PI)
			_text(DB.font_bold, Vector2(0, cy - 30), f.label, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(col, fade))
			draw_set_transform(Vector2(size.x * 0.5, cy + 14), 0, Vector2.ONE * sc)
			draw_string_outline(DB.font_display, Vector2(-size.x * 0.5, 0), f.name, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 12, Color(0.1, 0.03, 0, fade))
			draw_string(DB.font_display, Vector2(-size.x * 0.5, 0), f.name, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, Color(Color.WHITE.lerp(col, clampf(tb / 0.4, 0, 1) * 0.5), fade))
			draw_set_transform(Vector2.ZERO)
			var ms: Array = f.mates
			var pw := 32.0
			var ph := 40.0
			var x0 := (size.x - ms.size() * (pw + 6.0) + 6.0) * 0.5
			for i in ms.size():
				var pa := fade * clampf((tb - 0.15 - i * 0.05) / 0.12, 0, 1)
				if pa <= 0.0:
					continue
				var mr := Rect2(x0 + i * (pw + 6.0), cy + 26, pw, ph)
				var mc: Color = DB.tier_color(ms[i].k)
				draw_rect(mr.grow(2), Color(mc, pa))
				Art.draw_portrait(self, mr, ms[i].k, t, "ult")
				if pa < 1.0:
					draw_rect(mr, Color(0, 0, 0, 1.0 - pa))

	# ───────── 11/11 사기 표시 (화면 전용 —— 엔진 · 사건 필드 그대로) ─────────
	## 사용자: 병력 56% 인데 사기가 무너져 9부대가 한꺼번에 패주 —— 이유가 안 보였다. 사기를 크게 보인다.
	const SHAKY_MORALE := 30.0       # 이 아래면 부대가 '동요' (battle.gd 사기 패주 판정 morale <= 30 과 같다)
	const ARMY_WARN := 35.0          # 진영 사기(병력 가중 평균)가 이 아래거나 동요 부대가 SHAKY_MANY 이상이면 게이지가 깜빡인다
	const SHAKY_MANY := 3
	const MROUT_LIFE := 1.2          # '사기 붕괴' 글이 머무는 실제 초 (배속과 무관 —— 마지막 패주부터)
	const MORALE_OK := Color("#6fd6a6")
	const MORALE_MID := Color("#e8d36a")
	const MORALE_LOW := Color("#ff9a4a")
	const MORALE_BAD := Color("#ff4a3d")
	var decisive_on := false         # 결전 시작 사건을 받았다 —— 끝날 때까지 띠를 띄운다 (battle.gd DECISIVE_T 45초에 엔진이 내는 fx "decisive")
	var decisive_age := 99.0         # 결전이 시작된 뒤 실제 초 (처음 번쩍임용)
	var mrout = null                 # 사기 패주 글 {n, name, camp, age, t} —— 짧은 시간 안의 연속 패주는 한 글에 모은다 (×N)

	## 사기 때문에 무너진 부대 (사건 글 "사기 N에서 끝내 패주했다") —— 한 번에 글 하나, 연이어 무너지면 ×N 으로 합친다
	func morale_rout(nm: String, camp: String) -> void:
		if mrout != null and float(mrout.t) < MROUT_LIFE:
			mrout.n += 1
			mrout.t = 0.0
			if mrout.camp != camp:
				mrout.camp = "M"
		else:
			mrout = {"n": 1, "name": nm, "camp": camp, "age": 0.0, "t": 0.0}

	func decisive_start() -> void:
		decisive_on = true
		decisive_age = 0.0

	static func shaky(sq: Squad) -> bool:
		return sq.alive and sq.morale < SHAKY_MORALE

	static func morale_color(m: float) -> Color:
		if m >= 60.0:
			return MORALE_OK
		if m >= 45.0:
			return MORALE_MID.lerp(MORALE_OK, (m - 45.0) / 15.0)
		if m >= SHAKY_MORALE:
			return MORALE_LOW.lerp(MORALE_MID, (m - SHAKY_MORALE) / 15.0)
		return MORALE_BAD

	## '동요' 작은 딱지 —— 부대 초상 · 메달 위에 얹는다 (r = 딱지 자리)
	static func draw_shaky_tag(cv: CanvasItem, r: Rect2, a := 1.0) -> void:
		cv.draw_rect(r, Color(0.78, 0.18, 0.1, 0.92 * a))
		cv.draw_rect(r, Color(1.0, 0.72, 0.4, a), false, 1.0)
		var f: Font = DB.font_bold
		cv.draw_string(f, Vector2(r.position.x, r.position.y + r.size.y - 2.5), "동요", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 9, Color(1, 0.95, 0.88, a))

	## 기술 현판 —— 부대 머리 위에 1.4초. 진영색 띠 + 금테 + 큰 기술명 (삼국지13 전법 발동)
	var banners_sk := []

	func skill_banner(key: String, nm: String) -> void:
		if Type2View.painting_on():
			return
		var sq: Squad = view.field.squads.get(key)
		if sq == null:
			return
		banners_sk = banners_sk.filter(func(b): return b.key != key)
		banners_sk.append({"key": key, "name": nm, "t0": view.clock, "camp": sq.camp})

	func _draw_skill_banners() -> void:
		var keep := []
		for b in banners_sk:
			var t: float = view.clock - b.t0
			if t > 1.0:
				continue
			keep.append(b)
			var sq: Squad = view.field.squads.get(b.key)
			if sq == null:
				continue
			var p := _to_screen(sq.pos, 7.5)
			if p.x < -9999:
				continue
			# 10/31 사용자: 작고 짧게 (글씨 17 → 12, 1.4초 → 1.0초)
			var a := clampf(t / 0.08, 0, 1) * clampf((1.0 - t) / 0.25, 0, 1)
			var sc := lerpf(1.25, 1.0, ease(clampf(t / 0.14, 0, 1), 0.4))
			var fs := 15          # 11/3 사용자: 기술명이 안 읽힌다 (12 → 15, 외곽선 두껍게)
			var fd := DB.title_font(fs)      # 11/10 작은 글자는 굵은 고딕
			var tw := fd.get_string_size(b.name, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var w := tw + 24.0
			var h := 23.0
			var bp := p + Vector2(0, -34 - t * 8)
			bp.x = clampf(bp.x, w * 0.5 + 4.0, maxf(w * 0.5 + 4.0, size.x - w * 0.5 - 4.0))      # 11/20 폴리싱: 가장자리 부대의 기술명이 화면 밖으로 잘렸다 · 위 띠 밑에서 멈춘다
			bp.y = maxf(bp.y, _float_top + h * 0.5)
			draw_set_transform(bp, 0, Vector2.ONE * sc)
			var box := Rect2(Vector2(-w / 2, -h / 2), Vector2(w, h))
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.06, 0.05, 0.04, 0.88 * a)
			sb.border_color = Color(DB.PAL.gold, a)
			sb.set_border_width_all(1)
			sb.set_corner_radius_all(3)
			draw_style_box(sb, box)
			var team: Color = War3D.TEAM[b.camp]
			draw_rect(Rect2(box.position + Vector2(2, 2), Vector2(4, h - 4)), Color(team.lightened(0.2), a))
			draw_rect(Rect2(box.end - Vector2(6, h - 2), Vector2(4, h - 4)), Color(team.lightened(0.2), a))
			draw_string_outline(fd, Vector2(-w / 2, 5.5), b.name, HORIZONTAL_ALIGNMENT_CENTER, w, fs, 5, Color(0, 0, 0, a))
			draw_string(fd, Vector2(-w / 2, 5.5), b.name, HORIZONTAL_ALIGNMENT_CENTER, w, fs, Color("#ffe6a8", a))
			draw_set_transform(Vector2.ZERO)
		banners_sk = keep

	func float_text(key: String, text: String, col: Color, fs: int, replace := false, deck_notice := false, icon := "", who := "") -> void:
		if Type2View.painting_on() and not deck_notice:
			return
		var sq: Squad = view.field.squads.get(key)
		if sq == null:
			return
		if replace:
			floats = floats.filter(func(f): return f.key != key or f.get("num", false))
		if deck_notice:
			var notices := floats.filter(func(f): return f.get("deck", false))
			while notices.size() >= 3:
				floats.erase(notices.pop_front())
		var n := 0
		for f in floats:
			if f.key == key and view.clock - f.t0 < 0.8:
				n += 1
		floats.append({"key": key, "p": sq.pos, "text": text, "col": col, "fs": fs, "t0": view.clock, "n": n, "deck": deck_notice, "icon": icon, "who": who})

	# 실제 확산 출처와 추가 피해 사건을 전장에 연결한다.
	const DECK_ST := {
		"taunted": ["도발", Color("#ff7a4a")], "undying": ["불사", Color("#ffd257")], "cf_guard": ["혼란 내성", Color("#ffd257")],      # 11/21 장수 개성 딱지 (sig_rt.shown) —— 앞에 두어 셋 안에 먼저 든다
		"burn": ["화상", Color("#ff9b45")], "flood": ["둔화", Color("#71caff")],
		"cut_def": ["방깎", Color("#ffb697")], "cut_res": ["책방깎", Color("#ed9aff")],
		"cut_atk": ["공깎", Color("#9bbcf2")], "cut_int": ["공깎", Color("#9bbcf2")],
		"shred_phys": ["갑옷 약화", Color("#ffb697")], "shred_int": ["결계 약화", Color("#ed9aff")],
		"confuse": ["혼란", Color("#c4a0ff")]
	}
	var _deck_seen := {}
	var _deck_links: Array = []
	var _badge_rects: Array = []      # 이번 그리기에서 놓인 상태 딱지 —— 딱지끼리 · 기여 알림이 피해 간다

	func deck_event(e: Dictionary) -> void:
		story.observe(e, view.clock)
		for assist in e.get("assists", []):
			if float(assist.get("n", 0.0)) > 0.0:
				deck_event({"fx": "support", "f": e.get("f", ""), "st": assist.st, "from": assist.get("from", "")})
		var target := str(e.get("f", ""))
		if not view.field.squads.has(target):
			return
		var kind := str(e.get("st", ""))
		var label := ""
		var col := Color.WHITE
		if e.get("fx") == "heal" and e.has("healer") and float(e.get("n", 0.0)) > 0.0:      # 11/19 치료 —— 받은 부대 위에 기호 + 시전자 이름 (같은 시전자 · 대상은 4초에 한 번)
			var hs := str(e.healer)
			var hk := hs + ":" + target + ":heal"
			if not view.field.squads.has(hs) or view.clock - float(_deck_seen.get(hk, -100.0)) < 4.0:
				return
			_deck_seen[hk] = view.clock
			var hq: Squad = view.field.squads[hs]
			float_text(target, "치료", Color("#7fd6a4"), 12, true, true, "heal", DB.person(hq.cid) if hq.tier > 2 else hq.row.name)
			return
		var source := str(e.get("contributor", e.get("from", e.get("a", ""))))
		var origin := str(e.get("from", source))
		if e.get("fx") == "support" and kind in ["shred_phys", "shred_int"]:
			label = "갑옷 약화 활용" if kind == "shred_phys" else "결계 약화 활용"
			col = DECK_ST[kind][1]
			kind += "_assist"
		elif e.get("fx", "") in ["status", "debuff"] and DECK_ST.has(kind):
			label = str(DECK_ST[kind][0])
			col = DECK_ST[kind][1]
			if bool(e.get("spread", e.has("from"))) and kind in ["burn", "flood"]:
				label = "불길 확산" if kind == "burn" else "물길 확산"
		elif e.get("fx", "") in ["phys", "int"]:
			if e.get("fire", false):
				kind = "fire_hit"
				label = "화상 활용"
				col = DECK_ST.burn[1]
			elif e.get("water", false):
				kind = "water_hit"
				label = "수몰 활용"
				col = DECK_ST.flood[1]
		if label == "":
			return
		# 같은 출처/대상/효과만 제한해 다른 장수의 기여가 가려지지 않게 한다.
		var key := source + ":" + target + ":" + kind
		if view.clock - float(_deck_seen.get(key, -100.0)) < 4.0:
			return
		_deck_seen[key] = view.clock
		# 11/17 사용자: 쓸데없는 글씨는 줄인다 —— 알림은 기호 + 장수 이름만 (글씨 라벨은 기호가 없는 화면용으로만 남긴다)
		var icon := kind.trim_suffix("_assist")
		if kind == "fire_hit": icon = "burn"
		elif kind == "water_hit": icon = "flood"
		if bool(e.get("spread", false)) and kind in ["burn", "flood"]:
			icon += "_spread"
		if view.field.squads.has(source) and source != target:
			float_text(source, label, col, 12, true, true, icon)
		else:
			float_text(target, label, col, 12, true, true, icon)
		if view.field.squads.has(origin) and origin != target:
			_deck_links.append({"a": origin, "b": target, "col": col, "t": view.clock})
			if _deck_links.size() > 3:
				_deck_links.pop_front()

	func _draw_deck_links() -> void:
		if Type2View.painting_on():
			_deck_links = _deck_links.filter(func(e): return view.clock - float(e.t) < 0.85)
			return
		_deck_links = _deck_links.filter(func(e): return view.clock - float(e.t) < 0.85)
		for e in _deck_links:
			var a: Squad = view.field.squads.get(e.a)
			var b: Squad = view.field.squads.get(e.b)
			if a == null or b == null or not a.alive or not b.alive:
				continue
			var t := clampf((view.clock - float(e.t)) / 0.85, 0.0, 1.0)
			var start: Vector2 = view.field.to_screen(a.pos, 0.0)
			var end: Vector2 = view.field.to_screen(b.pos, 0.0)
			var col := Color(e.col, (1.0 - t) * 0.8)
			draw_line(start, end, Color(0, 0, 0, col.a * 0.5), 4.0, true)
			draw_line(start, end, col, 1.5, true)
			draw_circle(start.lerp(end, minf(1.0, t * 2.0)), 3.0, col)

	func _deck_badges(sq: Squad, p: Vector2, radius: float, alpha: float) -> void:
		if not sq.alive:
			return
		# 11/17 사용자: 「방깎 · 공깎」 같은 글씨 딱지 대신 기호로 —— 메달 아래 작은 동그라미 기호를 셋까지
		var icons := PackedStringArray()
		for st in DECK_ST:
			var ic := _icon_of(st)
			if sq.statuses.has(st) and not icons.has(ic):
				icons.append(ic)
				if icons.size() == 3:
					break
		if icons.is_empty():
			return
		const D := 15.0
		var w := D * icons.size() + 2.0 * (icons.size() - 1)
		var r := Rect2(p + Vector2(-w * 0.5, radius + 17.0), Vector2(w, D))
		# 밀집 교전에서 기호끼리 겹치면 한 칸 아래로 비켜 보고, 그래도 겹치면 이 부대 기호는 뺀다 (아래 장수 칸 · 알림은 그대로)
		var placed := false
		for dy in [0.0, D + 2.0]:
			var cand := Rect2(r.position + Vector2(0, dy), r.size)
			if not _badge_rects.any(func(o): return (o as Rect2).intersects(cand)):
				r = cand
				placed = true
				break
		if not placed:
			return
		_badge_rects.append(r)
		for i in icons.size():
			var c := r.position + Vector2(D * 0.5 + i * (D + 2.0), D * 0.5)
			draw_circle(c, D * 0.5, Color(0.03, 0.04, 0.07, 0.92 * alpha))
			draw_arc(c, D * 0.5, 0, TAU, 20, Color(_icon_col(icons[i]), 0.9 * alpha), 1.0, true)
			_st_icon(c, icons[i], D * 0.5 - 2.0, alpha)

	## 11/19 프레임: 삽화 메달의 상태 기호 —— 무엇을 어디에 둘지만 정한다 (그리기는 MedalNode 가 바뀔 때만).
	## 예전엔 부대마다 매 프레임 원 · 고리 · 기호(다각형 · 안티에일리어싱 선)를 다시 그려 HUD 에서 가장 무거웠다 (프레임당 약 0.9ms)
	## 돌려주는 값: [기호 목록, 아래로 비킨 거리] —— 겹쳐서 뺄 때는 빈 목록
	var _badge_icons := {}      # 부대 key -> [상태 해시, 기호 목록]
	const BADGE_D := 19.0       # 11/22 사용자: 기호가 안 보인다 —— 15 → 19 (휴대폰 세로에서도 읽히게)
	const BADGE_GAP := 2.0
	const BADGE_MAX := 4        # 넘치면 셋 + 「+N」
	## 11/22 메달 딱지 순서 —— 버프(초록 · 금)를 왼쪽에, 그다음 행동 막힘 · 능력치 깎임 · 지속 피해 (빨강)
	const BADGE_ORDER := ["undying", "cf_guard", "phalanx", "moved", "taunted", "confuse", "seal",
		"cut_atk", "cut_int", "cut_def", "shred_phys", "cut_res", "shred_int", "burn", "flood", "bleed", "plague"]
	func _badge_place(sq: Squad, p: Vector2, radius: float) -> Array:
		if not sq.alive or sq.statuses.is_empty():
			return [PackedStringArray(), 0.0]
		var h: int = sq.statuses.hash()
		var c = _badge_icons.get(sq.key)
		if c == null or c[0] != h:
			var found := PackedStringArray()
			for st in BADGE_ORDER:
				var ic := _icon_of(st)
				if sq.statuses.has(st) and not found.has(ic):
					found.append(ic)
			c = [h, found, 0.0]
			_badge_icons[sq.key] = c
		var icons: PackedStringArray = c[1]
		# 평소에는 두 항목과 남은 개수, 아래 카드를 누른 동안은 네 칸을 펼친다.
		# 원본 목록을 보관해 선택 전환 때 상태 변화가 없어도 다시 펼칠 수 있다.
		var detail := highlight_k(sq.key) > 0.0 or sq == view.field.follow
		var limit := BADGE_MAX - 1 if detail else 2
		if icons.size() > (BADGE_MAX if detail else 2):
			var more := icons.size() - limit
			icons = icons.slice(0, limit)
			icons.append("+%d" % more)
		if icons.is_empty():
			return [icons, 0.0]
		var w := BADGE_D * icons.size() + BADGE_GAP * (icons.size() - 1)
		var r := Rect2(p + Vector2(-w * 0.5, radius + 7.0), Vector2(w, BADGE_D))
		# 11/22 프레임: 지난번에 놓인 줄을 먼저 본다 —— 이웃과 스칠 때마다 줄이 오르내리며 다시 그리던 것을 줄인다
		for dy in [c[2], 0.0, BADGE_D + 2.0, -(radius * 2.0 + BADGE_D + 14.0), 2.0 * (BADGE_D + 2.0)]:
			var cand := Rect2(r.position + Vector2(0, dy), r.size)
			var hit := cand.position.x < 2.0 or cand.end.x > size.x - 2.0 or cand.position.y < 94.0 or cand.end.y > size.y - 2.0
			for key in _painted_medals:
				if (_painted_medals[key].label as Rect2).grow(2.0).intersects(cand):
					hit = true
					break
			for o: Rect2 in _badge_rects:
				if o.intersects(cand):
					hit = true
					break
			if not hit:
				_badge_rects.append(cand)
				c[2] = dy
				return [icons, dy]
		return [PackedStringArray(), 0.0]

	## 상태 기호 이름 —— 같은 뜻(방어 깎기 · 갑옷 약화)은 같은 기호. 11/22 방진 = 방어↑ · 분발 = 공격↑
	static func _icon_of(st: String) -> String:
		match st:
			"cut_def", "shred_phys": return "def_down"
			"cut_res", "shred_int": return "res_down"
			"cut_atk", "cut_int": return "atk_down"
			"phalanx": return "def_up"
			"moved": return "atk_up"
		return st

	static func _icon_col(ic: String) -> Color:
		match ic.trim_suffix("_spread"):
			"burn": return Color("#ff9b45")
			"flood": return Color("#71caff")
			"def_down", "shred_phys": return Color("#ffb697")
			"res_down", "shred_int": return Color("#ed9aff")
			"atk_down", "cut_atk", "cut_int": return Color("#9bbcf2")
			"confuse": return Color("#c4a0ff")
			"heal": return Color("#7fd6a4")
			"taunted": return Color("#ff7a4a")
			"undying", "cf_guard": return Color("#ffd257")
			"def_up", "phalanx", "atk_up", "moved": return Color("#7dffa0")
			"bleed": return Color("#ff5a52")
			"plague": return Color("#a8e070")
			"seal": return Color("#d6d6d6")
		return Color.WHITE

	## 11/22 딱지 갈래 —— 0 버프(초록) · 1 버팀(금) · 2 디버프(빨강)
	static func badge_kind(ic: String) -> int:
		match ic:
			"def_up", "atk_up", "phalanx", "moved", "heal": return 0
			"undying", "cf_guard": return 1
		return 2

	## 11/22 프레임: 딱지를 한 장(아틀라스)에 미리 구워 두고 그림 조각으로만 찍는다.
	## 벡터로 그리면 딱지마다 둥근 상자 · 그림자 · 기호 선이 다각형 그리기 호출로 따로 나가(묶이지 않는다) 딱지 수십 개에 그리기 호출이 +170 쯤 늘었다.
	## 같은 그림 한 장의 사각형은 한 번에 묶인다. 굽기 전(첫 프레임 · 헤드리스)에는 예전처럼 벡터로 그린다
	static var badge_atlas: Texture2D = null
	static var badge_cells := {}         # 기호 -> 아틀라스 안 칸 (픽셀)
	static var badge_atlas_s := 0.0      # 구운 화면 배율
	static var badge_mat: CanvasItemMaterial = null      # 구운 그림은 빈 바탕 위에 섞인 색(곱해진 알파)이라 premult 섞기로 찍는다
	var _badge_baking := false
	const BADGE_PAD := 4.0      # 칸 둘레 여백 (그림자 · 테두리)

	## 이 배율의 아틀라스가 있으면 true, 없으면 굽기를 걸고 false (그동안은 벡터)
	func badge_atlas_ok(S: float) -> bool:
		if badge_atlas != null and is_equal_approx(badge_atlas_s, S):
			return true
		if not _badge_baking and DisplayServer.get_name() != "headless":
			_badge_baking = true
			_bake_badges.call_deferred(S)
		return false

	class BadgeBaker extends Node2D:
		var hud
		var keys: Array = []
		var cell := 1
		var cols := 1
		var S := 1.0
		func _draw() -> void:
			draw_set_transform(Vector2.ZERO, 0.0, Vector2(S, S))
			for i in keys.size():
				var c := Vector2((i % cols + 0.5) * cell, (i / cols + 0.5) * cell) / S
				BattleView.Hud.draw_badge(self, hud, c, BattleView.Hud.BADGE_D, keys[i])

	func _bake_badges(S: float) -> void:
		var keys := []
		for st in BADGE_ORDER:
			var ic := _icon_of(st)
			if not keys.has(ic):
				keys.append(ic)
		for n in range(1, BADGE_ORDER.size() + 1):
			keys.append("+%d" % n)
		var cell := ceili((BADGE_D + 2.0 * BADGE_PAD) * S)
		var cols := 8
		var rows := ceili(keys.size() / float(cols))
		var vp := SubViewport.new()
		vp.size = Vector2i(cols * cell, rows * cell)
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var bk := BadgeBaker.new()
		bk.hud = self
		bk.keys = keys
		bk.cell = cell
		bk.cols = cols
		bk.S = S
		vp.add_child(bk)
		add_child(vp)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img: Image = vp.get_texture().get_image() if is_instance_valid(vp) else null
		if is_instance_valid(vp):
			vp.queue_free()
		_badge_baking = false
		if img == null or img.is_empty():
			return
		badge_atlas = ImageTexture.create_from_image(img)
		badge_atlas_s = S
		badge_cells.clear()
		for i in keys.size():
			badge_cells[keys[i]] = Rect2(Vector2((i % cols) * cell, (i / cols) * cell), Vector2(cell, cell))
		if badge_mat == null:
			badge_mat = CanvasItemMaterial.new()
			badge_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		for k in _badge_nodes:      # 이미 놓인 줄은 아틀라스로 다시
			_badge_nodes[k].queue_redraw()

	const BADGE_RIM := [Color("#4cff7a"), Color("#ffd257"), Color("#ff3b30")]
	const BADGE_BG := [Color(0.03, 0.2, 0.08, 0.94), Color(0.25, 0.18, 0.02, 0.94), Color(0.3, 0.03, 0.03, 0.94)]
	static var _badge_sb := {}

	## 11/22 사용자: 버프 · 디버프 기호가 안 보인다 —— 둥근 네모 딱지 하나. 버프 = 초록 테두리 · 디버프 = 빨강 테두리 · 버팀 = 금,
	## 어두운 받침 + 그림자로 삽화 위에서도 뜬다. 「+N」 은 넘친 개수 (회색 알약)
	static func draw_badge(ci: CanvasItem, hud, c: Vector2, D: float, ic: String, a := 1.0) -> void:
		var r := Rect2(c - Vector2(D, D) * 0.5, Vector2(D, D))
		var more := ic.begins_with("+")
		var k := 3 if more else badge_kind(ic)
		var sb: StyleBoxFlat = _badge_sb.get(k)
		if sb == null:
			sb = StyleBoxFlat.new()
			sb.set_corner_radius_all(5)
			sb.set_border_width_all(2)
			sb.bg_color = Color(0.06, 0.06, 0.08, 0.92) if more else BADGE_BG[k]
			sb.border_color = Color(0.75, 0.75, 0.78) if more else BADGE_RIM[k]
			sb.shadow_color = Color(0, 0, 0, 0.75)
			sb.shadow_size = 2
			sb.anti_aliasing = true
			_badge_sb[k] = sb
		ci.draw_style_box(sb, r)      # (투명은 노드 modulate 로 —— 상자 색은 그대로)
		if more:
			var fs := roundi(D * 0.58)
			ci.draw_string_outline(DB.font_bold, Vector2(r.position.x, c.y + fs * 0.36), ic, HORIZONTAL_ALIGNMENT_CENTER, D, fs, 3, Color(0, 0, 0, a))
			ci.draw_string(DB.font_bold, Vector2(r.position.x, c.y + fs * 0.36), ic, HORIZONTAL_ALIGNMENT_CENTER, D, fs, Color(1, 1, 1, a))
			return
		if hud != null:
			hud._st_icon(c, ic, D * 0.5 - 2.5, a, ci)

	## 화살표 ↑ · ↓ —— q 가운데, 높이 h. 검은 테두리 + 채움 (능력치 오름 · 깎임)
	static func _arrow(ci: CanvasItem, q: Vector2, h: float, up: bool, a: float) -> void:
		var sy := 1.0 if up else -1.0
		var pts := PackedVector2Array()
		for v in [Vector2(0, -0.5), Vector2(0.48, 0.02), Vector2(0.17, 0.02), Vector2(0.17, 0.5), Vector2(-0.17, 0.5), Vector2(-0.17, 0.02), Vector2(-0.48, 0.02)]:
			pts.append(q + Vector2(v.x, v.y * sy) * h)
		var ol := pts.duplicate()
		ol.append(pts[0])
		ci.draw_polyline(ol, Color(0, 0, 0, 0.9 * a), 2.6, true)
		ci.draw_colored_polygon(pts, Color("#5dff86", a) if up else Color("#ff3b30", a))

	## 상태 기호 —— c 가운데, 반지름 s. 불꽃 · 물결 · 방패(방어) · 결계(책략 방어) · 칼(공격) + ↑↓ · 소용돌이(혼란) · 분노 표시(도발) · 금빛 심장(불사) ·
	## 할퀸 자국(출혈) · 거품(역병) · 자물쇠(봉인). _spread 는 옆으로 번지는 화살표를 덧붙인다
	func _st_icon(c: Vector2, ic: String, s: float, a: float, ci: CanvasItem = null) -> void:
		if ci == null:
			ci = self
		var base := ic.trim_suffix("_spread")
		base = _icon_of(base)
		var col := Color(_icon_col(base), a)
		var dark := Color(0, 0, 0, 0.7 * a)
		var ink := Color("#fff4dc", a)      # 능력치 기호 몸 —— 밝은 상아색 (뜻은 화살표 색이 말한다)
		var stat := base in ["def_down", "res_down", "atk_down", "def_up", "atk_up"]
		var g := c + (Vector2(-s * 0.22, -s * 0.12) if stat else Vector2.ZERO)      # 능력치 기호는 왼쪽 위로 비켜 화살표 자리를 낸다
		var lw := maxf(1.6, s * 0.26)
		match base:
			"burn":      # 물방울을 뒤집은 불꽃 —— 아래는 둥글고 위는 뾰족, 안쪽에 밝은 심지
				for layer in 2:
					var k := 1.0 if layer == 0 else 0.55
					var cc := c + Vector2(0, s * 0.3 + (1.0 - k) * s * 0.25)
					var pts := PackedVector2Array([cc + Vector2(s * 0.12, -s * 1.25) * k])
					for i in 11:
						var t := deg_to_rad(-25.0 + 230.0 * float(i) / 10.0)
						pts.append(cc + Vector2(cos(t), sin(t)) * s * 0.62 * k)
					ci.draw_colored_polygon(pts, col if layer == 0 else Color(1, 0.93, 0.6, a))
			"flood":
				for k in 2:
					var y := c.y - s * 0.3 + k * s * 0.65
					var pts := PackedVector2Array()
					for i in 9:
						var x := -s + 2.0 * s * float(i) / 8.0
						pts.append(Vector2(c.x + x, y + sin(float(i) / 8.0 * TAU) * s * 0.22))
					ci.draw_polyline(pts, col, lw, true)
			"def_down", "def_up":      # 방패
				var k := 0.82
				var sh := PackedVector2Array([g + Vector2(-s * 0.8, -s * 0.85) * k, g + Vector2(0, -s * 1.0) * k, g + Vector2(s * 0.8, -s * 0.85) * k,
					g + Vector2(s * 0.8, -s * 0.05) * k, g + Vector2(0, s * 1.0) * k, g + Vector2(-s * 0.8, -s * 0.05) * k])
				var ol := sh.duplicate()
				ol.append(sh[0])
				ci.draw_polyline(ol, dark, 2.4, true)
				ci.draw_colored_polygon(sh, ink)
				ci.draw_line(g + Vector2(0, -s * 0.7) * k, g + Vector2(0, s * 0.7) * k, Color(0.35, 0.3, 0.25, a), 1.2, true)
				if base == "def_down":      # 금 간 방패
					ci.draw_polyline(PackedVector2Array([g + Vector2(-s * 0.1, -s * 0.85) * k, g + Vector2(s * 0.25, -s * 0.2) * k, g + Vector2(-s * 0.15, s * 0.3) * k]), Color(0.7, 0.1, 0.08, a), 1.6, true)
			"res_down":      # 결계 고리 + 금
				ci.draw_arc(g, s * 0.72, 0, TAU, 18, dark, lw + 1.6, true)
				ci.draw_arc(g, s * 0.72, 0, TAU, 18, Color("#f0c4ff", a), lw, true)
				ci.draw_circle(g, s * 0.28, Color("#f0c4ff", a))
				ci.draw_line(g + Vector2(-s * 0.7, -s * 0.7), g + Vector2(s * 0.7, s * 0.7), Color(0.7, 0.1, 0.08, a), 1.6, true)
			"atk_down", "atk_up":      # 칼 —— 오른쪽 위로 뻗는 날 · 코등이 · 손잡이
				var p0 := g + Vector2(-s * 0.55, s * 0.55)
				var p1 := g + Vector2(s * 0.75, -s * 0.75)
				ci.draw_line(p0, p1, dark, lw + 2.2, true)
				ci.draw_line(p0, p1, ink, lw, true)
				ci.draw_line(g + Vector2(-s * 0.7, s * 0.05), g + Vector2(-s * 0.05, s * 0.7), dark, lw + 1.6, true)
				ci.draw_line(g + Vector2(-s * 0.7, s * 0.05), g + Vector2(-s * 0.05, s * 0.7), Color("#e0b060", a), lw * 0.85, true)
				ci.draw_line(p0, g + Vector2(-s * 0.85, s * 0.85), Color("#8a5a30", a), lw * 0.85, true)
			"heal":      # 십자
				ci.draw_rect(Rect2(c - Vector2(s * 0.25, s * 0.8), Vector2(s * 0.5, s * 1.6)), col)
				ci.draw_rect(Rect2(c - Vector2(s * 0.8, s * 0.25), Vector2(s * 1.6, s * 0.5)), col)
			"confuse":
				var pts := PackedVector2Array()
				for i in 22:
					var t := float(i) / 21.0
					pts.append(c + Vector2(cos(t * TAU * 1.8), sin(t * TAU * 1.8)) * s * (0.12 + 0.85 * t))
				ci.draw_polyline(pts, col.lightened(0.3), lw, true)
			"cf_guard":      # 11/25 혼란 내성 —— 금빛 소용돌이에 빗금 (막 풀려 잠시 다시 걸리지 않는다)
				var pts := PackedVector2Array()
				for i in 22:
					var t := float(i) / 21.0
					pts.append(c + Vector2(cos(t * TAU * 1.8), sin(t * TAU * 1.8)) * s * (0.12 + 0.75 * t))
				ci.draw_polyline(pts, col, lw * 0.9, true)
				ci.draw_line(c + Vector2(-s * 0.8, s * 0.8), c + Vector2(s * 0.8, -s * 0.8), dark, lw * 1.9, true)
				ci.draw_line(c + Vector2(-s * 0.8, s * 0.8), c + Vector2(s * 0.8, -s * 0.8), ink, lw * 1.1, true)
			"taunted":      # 분노 표시 —— 가운데를 향해 굽은 네 획
				for q in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
					var at: Vector2 = c + q * s * 0.95
					var ang := atan2(-q.y, -q.x)
					ci.draw_arc(at, s * 0.62, ang - 0.75, ang + 0.75, 8, Color("#ffc24a", a), lw * 1.25, true)      # 빨강 바탕에서 읽히게 밝은 주황
			"undying":      # 금빛 심장
				var pts := PackedVector2Array()
				for i in 24:
					var t := TAU * float(i) / 24.0
					var x := 16.0 * pow(sin(t), 3)
					var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
					pts.append(c + Vector2(x, y + 2.0) * s / 17.0)
				ci.draw_colored_polygon(pts, col)
				ci.draw_circle(c + Vector2(-s * 0.35, -s * 0.3), s * 0.18, Color(1, 1, 0.85, 0.8 * a))
			"bleed":      # 할퀸 자국 세 줄
				for i in 3:
					var o := Vector2(s * 0.42 * (i - 1), 0)
					ci.draw_line(c + o + Vector2(s * 0.3, -s * 0.8), c + o + Vector2(-s * 0.3, s * 0.8), col, lw, true)
			"plague":      # 거품 셋
				ci.draw_circle(c + Vector2(-s * 0.3, s * 0.3), s * 0.45, col)
				ci.draw_circle(c + Vector2(s * 0.4, s * 0.05), s * 0.32, col)
				ci.draw_circle(c + Vector2(0, -s * 0.55), s * 0.24, col)
				ci.draw_circle(c + Vector2(-s * 0.42, s * 0.15), s * 0.12, Color(1, 1, 1, 0.6 * a))
			"seal":      # 자물쇠
				ci.draw_arc(c + Vector2(0, -s * 0.15), s * 0.42, PI, TAU, 10, col, lw, true)
				ci.draw_line(c + Vector2(-s * 0.42, -s * 0.15), c + Vector2(-s * 0.42, s * 0.05), col, lw, true)
				ci.draw_line(c + Vector2(s * 0.42, -s * 0.15), c + Vector2(s * 0.42, s * 0.05), col, lw, true)
				ci.draw_rect(Rect2(c + Vector2(-s * 0.68, 0), Vector2(s * 1.36, s * 0.85)), col)
				ci.draw_circle(c + Vector2(0, s * 0.4), s * 0.14, Color(0.1, 0.1, 0.1, a))
			_:
				ci.draw_circle(c, s * 0.5, col)
		if stat:      # 오름 · 깎임 —— 오른쪽 아래 큰 화살표 (초록 ↑ · 빨강 ↓)
			_arrow(ci, c + Vector2(s * 0.68, s * 0.42), s * 1.05, base.ends_with("_up"), a)
		if ic.ends_with("_spread"):      # 번짐 —— 오른쪽으로 뻗는 화살표
			var q := c + Vector2(s * 0.55, -s * 0.55)
			ci.draw_line(q, q + Vector2(s * 0.6, 0), Color(1, 1, 1, a), 1.4, true)
			ci.draw_colored_polygon(PackedVector2Array([q + Vector2(s * 0.95, 0), q + Vector2(s * 0.55, -s * 0.28), q + Vector2(s * 0.55, s * 0.28)]), Color(1, 1, 1, a))

	const SMALL_HIT := 0.06          # 이보다 작은 타격은 모아서 띄운다 (부대 최대 병력 대비) —— 11/4 0.04 → 0.06 (숫자가 겹쳐 쌓였다)
	const SMALL_HIT_FAR := 0.1       # 멀리 볼 때 (War3D.overview) —— 큰 타격만
	var _small := {}                 # 부대 key + 종류 -> 아직 띄우지 않은 피해 합

	## 피해 숫자 —— 적이 입은 피해는 흰색, 아군이 입은 피해는 붉은색, 책략은 보랏빛, 회복은 초록.
	## 치명타는 금빛으로 크게 찍혔다가 자리를 잡고 "치명타!" 가 붙는다.
	## 11/25 ult = 고유기 타격 —— 삽화의 모으기 문턱(12%) · 1.5초 막기를 건너뛰고 늘 띄운다 (사용자: 고유기를 맞았는데 숫자가 안 나오는 경우)
	func damage(key: String, amount: float, kind: String, crit: bool, every := false, ult := false, guard_kind := "") -> void:
		if Type2View.painting_on() and amount <= 0.0:
			return
		var sq: Squad = view.field.squads.get(key)
		if sq == null:
			return
		if Type2View.painting_on() and Settings.dmg_numbers != 2:
			if kind == "tick":
				return
			# 11/19 사용자: 창병은 붙어 싸우는데 숫자가 하나도 안 뜬다 —— 한 대가 병력의 12% 아래면 버리던 것을 모아 두었다가 12% 가 차면 띄운다
			# (창병 한 대 평균 2.5% · 기병 돌격 7~16% 라 돌격만 숫자가 떴다. tests/hit_size)
			# 11/25 막는 글은 화면에 그려지는 것만 —— 삽화에서 그리지 않는 기여 알림(deck)이 숫자를 막아 고유기 숫자가 사라졌다 (신화 제갈량 고유기 26% 가 숫자 0개)
			var pk: String = key + kind + ":" + guard_kind + "@p"
			var acc: float = _small.get(pk, 0.0) + amount
			if not ult and (acc < sq.max * 0.12 or floats.any(func(f): return f.key == key and not f.get("deck", false) and view.clock - f.t0 < 1.5)):
				_small[pk] = acc
				return
			_small.erase(pk)
			amount = acc
		if ult:
			every = true      # 아래 작은 타격 모으기도 건너뛴다
		var mine: bool = sq.camp == "A"
		var col: Color
		var fs := 14                     # 10/31 작게(15 → 11) → 11/3 사용자: 군단 사이에서 안 읽힌다 → 14 + 두꺼운 외곽선 (작은 타격은 그대로 모아서 띄운다)
		var text := "-" + Battle.num(amount)
		match kind:
			"phys":
				col = Color("#ff8a78") if mine else Color("#fff1dc")
			"int":
				col = Color("#e3a2ff") if mine else Color("#b98aff")      # 11/25 적이 입은 책략 피해 —— 연보라(#d8c4ff)는 흰 숫자(물리)와 잘 갈리지 않았다
			"fire":
				col = Color("#ff7a2e") if mine else Color("#ffa040")
				fs = 15
			"water":
				col = Color("#3fa0ff") if mine else Color("#7cc4ff")
				fs = 15
			"heal":
				col = Color("#8FD4C2")
				text = "+" + Battle.num(amount)
				fs = 13
			_:
				col = Color("#ffb070")
				fs = 12
		if crit:
			col = Color("#ffd257") if not mine else Color("#ff6a4a")
			fs = 18 if CALM else 22
		var minor := false
		if not crit and kind != "heal" and sq.max > 0:      # 12/2 크기로 무게를 —— 작은 타격(병력 2% 아래)은 작고 흐리게, 큰 타격(8% 이상)은 크게
			if amount < sq.max * 0.02:
				fs -= 3
				minor = true
			elif amount >= sq.max * 0.08:
				fs += 4
		if not crit:
			for f in floats:
				if f.key == key and f.get("num", false) and not f.crit and f.kind == kind and f.get("guard_kind", "") == guard_kind and view.clock - f.t0 < 0.9 and view.clock - f.get("born", f.t0) < 1.6:
					f.amount += amount
					f.text = ("+" if kind == "heal" else "-") + Battle.num(f.amount)
					if f.get("minor", false) and f.amount >= sq.max * 0.02:      # 모여서 커지면 제 크기로
						f.minor = false
						f.fs += 3
					f.t0 = view.clock - 0.05
					f.pop = view.clock
					f.p = sq.pos
					return
			# 작은 타격(부대 병력의 SMALL_HIT 아래)은 바로 띄우지 않고 모았다가 넘치면 한 번에
			var sk: String = key + kind + ":" + guard_kind
			var acc: float = _small.get(sk, 0.0) + amount
			var thr: float = (SMALL_HIT_FAR if view.field.overview else SMALL_HIT) * (0.0 if every else 1.0)
			if kind == "tick":
				thr *= 2.0      # 11/4 화상 · 침수 지속 피해 "-64" 가 부대마다 동시에 떠서 화면을 덮었다 —— 더 모아서
			if acc < sq.max * thr:
				_small[sk] = acc
				return
			_small.erase(sk)
			amount = acc
			text = ("+" if kind == "heal" else "-") + Battle.num(amount)
		var n := 0
		for f in floats:
			if f.key == key and view.clock - f.t0 < 0.6:
				n += 1
		floats.append({"key": key, "p": sq.pos, "text": text, "col": col, "fs": fs, "t0": view.clock, "kind": kind, "amount": amount,
			"pop": view.clock, "n": n % 3, "jx": randf_range(-22, 22), "crit": crit, "num": true, "born": view.clock, "minor": minor,
			"guard_kind": guard_kind})

	var cut = null           # 고유기 컷인 {k, name, shout, camp, col, t}
	var _brush := PackedVector2Array()

	func ult_cutin(sq: Squad, nm: String, shout: String, crisis := false, desc := "", mates := [], inyeon := "") -> void:
		_say_lay.clear()      # 말풍선 글 맞춤은 컷인마다 다시 (11/20 2차)
		cut = {"k": sq.cid, "who": sq.row.name, "name": nm, "shout": shout, "camp": sq.camp, "crisis": crisis,
			"col": DB.tier_color(sq.cid), "t": 0.0, "desc": desc, "mates": mates, "inyeon": inyeon, "pop": [false, false, false], "land": [false, false, false]}
		# 붓질 띠의 거친 가장자리 —— 매번 조금씩 다르게
		_brush = PackedVector2Array()
		var r := RandomNumberGenerator.new()
		r.randomize()
		for i in 25:
			_brush.append(Vector2(i / 24.0, r.randf_range(-0.09, 0.09)))

	## 11/25 고유기 받아치기 컷인 —— a: 아군 [{k, who, name, tier}] (큰 장수 먼저) · b: 적. 앞 컷인이 떠 있으면 걷힌 뒤에 (_process)
	var _clash_q = null

	func clash_cutin(a: Array, b: Array, a_first: bool, yeon := {}) -> void:
		var c := {"clash": true, "A": a, "B": b, "a_first": a_first, "yeon": yeon, "t": 0.0, "len": CLASH_T, "k": str(a[0].k), "who": str(a[0].who),
			"name": str(a[0].name), "shout": "", "camp": "A", "crisis": false, "col": DB.tier_color(str(a[0].k)), "desc": "", "mates": [], "inyeon": "",
			"pop": [false, false, false], "land": [false, false, false]}
		if cut != null and not cut.has("clash"):
			_clash_q = c
			return
		_say_lay.clear()
		cut = c

	func stamp(text: String, sub: String, col: Color) -> void:
		stamp_info = {"text": text, "sub": sub, "col": col}
		stamp_t = 0.0

	func _to_screen(p: Vector2, lift := 3.3) -> Vector2:
		var q: Vector2 = view.field.to_screen(p, lift)
		if absf(q.x) > 6000.0 or absf(q.y) > 6000.0:
			return Vector2(-99999, -99999)      # 카메라 바로 옆 · 뒤 —— 아주 큰 좌표는 다각형 분할을 깨뜨린다 (11/3)
		return q

	func _process(dt: float) -> void:
		_tick_ult_notices(dt)
		_tick_kit_tags(dt)
		if stamp_info:
			stamp_t += dt
		if cut == null and _clash_q != null:      # 11/25 앞 컷인이 걷혔다 —— 기다리던 받아치기 컷인
			cut = _clash_q
			_clash_q = null
		if cut:
			cut.t += dt
			if cut.t > float(cut.get("len", CUT_T)):
				cut = null
			elif not cut.mates.is_empty() and cut.inyeon != "":
				_yeon_pop_events()
		_flash_t += dt
		_fin_tick(dt)
		decisive_age += dt
		# 11/20 2차: 컷인 동안은 알림 · 사기 붕괴 글을 그리지 않는다 —— 그동안 시계도 멈춰, 컷인이 걷힌 뒤에 제 시간만큼 보인다
		if mrout != null and cut == null:
			mrout.age += dt
			mrout.t += dt
			if mrout.t > MROUT_LIFE:
				mrout = null
		if ann and cut == null:
			ann.t += dt
			if ann.t > 1.8:
				ann = null

	## 덱 연쇄 띠 —— 아군은 왼쪽(금빛) · 적은 오른쪽(붉게), 진영마다 최근 셋. 횟수가 클수록 크게 (11/1 덱 감상 전투)
	var chains_fx := []

	func chain(e: Dictionary) -> void:
		chains_fx = chains_fx.filter(func(c): return not (c.camp == e.camp and c.name == e.name))
		chains_fx.append({"camp": e.camp, "name": e.name, "n": e.n, "t0": view.clock})
		if e.camp == "A" and int(e.n) >= 3:
			chain_pop = {"name": e.name, "n": int(e.n), "t0": view.clock}
			if int(e.n) >= 5:
				flash(Color(1.0, 0.85, 0.4))
		var mine := chains_fx.filter(func(c): return c.camp == e.camp)
		if mine.size() > 3:
			chains_fx.erase(mine[0])

	func _draw_chains() -> void:
		if Type2View.painting_on():
			chains_fx.clear()
			return
		const LIFE := 2.6
		chains_fx = chains_fx.filter(func(c): return view.clock - c.t0 < LIFE)
		var row := {"A": 0, "B": 0}
		for c in chains_fx:
			var t: float = view.clock - c.t0
			var a := clampf(t / 0.15, 0, 1) * clampf((LIFE - t) / 0.5, 0, 1)
			var mine: bool = c.camp == "A"
			var big := 1.0 + minf(0.5, c.n / 30.0)
			var fs := int((15 if mine else 12) * big)
			var txt := "%s ×%d" % [c.name, c.n]
			var cfd := DB.title_font(fs)
			var tw := cfd.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + 22
			var h := fs + 12.0
			var slide := (1.0 - ease(clampf(t / 0.25, 0, 1), 0.3)) * 40.0
			var x := 10.0 - slide if mine else size.x - 10.0 - tw + slide
			var y: float = 124.0 + row[c.camp] * (h + 6)
			row[c.camp] += 1
			var col := Color("#ffd257") if mine else Color("#ff7a66")
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.08, 0.06, 0.02, 0.8 * a) if mine else Color(0.1, 0.03, 0.03, 0.7 * a)
			sb.border_color = Color(col, a * (0.6 + 0.4 * sin(t * 10.0) if t < 0.8 else 0.7))
			sb.set_border_width_all(2 if mine else 1)
			sb.set_corner_radius_all(6)
			draw_style_box(sb, Rect2(x, y, tw, h))
			_text(cfd, Vector2(x + 11, y + h * 0.5 + fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col.lightened(0.2), a))
			if mine and t < 0.6:
				_text(DB.font_body, Vector2(x + tw + 6, y + h * 0.5 + 4), "연쇄!", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(col, a * (1.0 - t / 0.6)))

	var prewarm: Array = []
	var prewarm_txt: Array = []

	func _draw() -> void:
		var t0 := Time.get_ticks_usec()
		if not prewarm.is_empty():
			for tx in prewarm:
				draw_texture_rect(tx, Rect2(0, 0, 2, 2), false, Color(1, 1, 1, 0.003))
			prewarm.clear()
		if not prewarm_txt.is_empty():
			var fd := DB.font_display
			var inv := Color(1, 1, 1, 0.003)
			for e in prewarm_txt:
				for twk in [0.92, 0.56]:      # 세로 · 가로 화면의 컷인 글씨 폭 (_draw_cut 과 같은 맞춤)
					var tw: float = size.x * twk
					var tfs := 64
					while tfs > 30 and fd.get_string_size(e[0], HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > tw:
						tfs -= 2
					draw_string_outline(fd, Vector2(-9999, -9999), e[0], HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, 12, inv)
					draw_string(fd, Vector2(-9999, -9999), e[0], HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, inv)
				for fs in [20, 24]:
					draw_string(fd, Vector2(-9999, -9999), e[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, inv)
				draw_string(fd, Vector2(-9999, -9999), e[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, inv)      # 11/7 기 모으기 표시의 기술명
				draw_string(fd, Vector2(-9999, -9999), CHARGE_WORD + "기", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, inv)
				draw_string(DB.font_bold, Vector2(-9999, -9999), e[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, inv)
				draw_string(DB.font_body, Vector2(-9999, -9999), e[3], HORIZONTAL_ALIGNMENT_LEFT, -1, 15, inv)
			prewarm_txt.clear()
		if not kit_prewarm.is_empty():      # 11/27 키트 칸 딱지의 기술 이름 · 칸 글자 —— 처음 뜰 때 글리프를 만드느라 멈칫하지 않게 미리 한 번
			for pw in kit_prewarm:
				draw_string(DB.font_bold, Vector2(-9999, -9999), str(pw[0]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(pw[1]), Color(1, 1, 1, 0.003))
			kit_prewarm.clear()
		_announcement_rect = _measure_announcement()
		_draw_all()
		_draw_deck_links()
		var tq := Time.get_ticks_usec()
		_draw_kills()
		if not (cut != null and cut.inyeon != ""):      # 11/11 인연 컷인 동안은 덱 연쇄 띠를 접는다 (짝 말풍선을 가린다)
			_draw_chains()
			_draw_chain_pop()
		_draw_charges()
		_draw_ult_notices()
		_draw_threats()
		_draw_kit_tags()      # 11/27 키트 칸 딱지 —— 말풍선 · 위험 칸이 자리를 잡은 뒤에 (피해 간다)
		view.field.pt("머리표·띠", tq)
		_draw_top()
		view.field.pt("머리표", t0)

	## 11/6 #16 A등급 위험 신호 —— 화면 오른쪽 위 고정 칸: 적 고유기 준비(이름) · 아군 장수 병력 30% 아래(이름). 카메라 · 메달과 무관하게 늘 같은 자리
	var _threat_seen := {}
	var _threat_rects: Array = []      # 이번 그리기에서 놓인 위험 칸 —— 키트 칸 딱지가 피해 간다 (11/27)
	func _draw_threats() -> void:
		_threat_rects.clear()
		if CALM:
			return
		if cut != null:      # 11/12 사용자: 컷인(인연 말풍선 포함)이 떠 있는 동안은 위험 칸(적 고유기 준비 · 위태롭다)이 말풍선을 가렸다 —— 컷인이 걷힌 뒤에 보인다
			return
		var items := []
		for sq: Squad in view.field.order:
			if not sq.alive or sq.tier < 3:
				continue
			var nm: String = DB.person(sq.cid) if DB.C.has(sq.cid) else sq.row.name
			if sq.camp == "B" and sq.tier >= 6:
				var lv := view.unit_live(sq.key)
				if lv[1] > 0 and lv[0] >= 100.0:
					if not _threat_seen.has("u" + sq.key):
						_threat_seen["u" + sq.key] = view.clock
					if view.clock - float(_threat_seen["u" + sq.key]) < 3.0:
						items.append(["적 고유기 준비 · %s" % nm, Color("#ff6a4a")])
				else:
					_threat_seen.erase("u" + sq.key)
			if sq.camp == "A" and sq.troops / sq.max < 0.3 and sq.troops > 0:
				if not _threat_seen.has("h" + sq.key):
					_threat_seen["h" + sq.key] = view.clock
				pass      # 11/14 UI 4단계: 「○○ 위태롭다」 칸은 적 부대를 가렸다 —— 아래 장수 칸 테두리가 깜빡이는 것으로 대신 (적 고유기 준비 칸은 남긴다)
		var y := maxf(104.0, 66.0 + 46.0 * _charge_rows + 32.0 * _join_rows)      # 11/20 폴리싱: 기 모으기 줄 · 인연 합류 줄이 떠 있으면 그 아래로 —— 합류 줄 오른쪽 끝과 겹쳐 글씨가 가렸다
		if _chip_keys.size() >= 2:      # 11/20 2차: 둘째 짝의 합류 초상 칩은 화면 오른쪽에 선다(_draw_join_chip) —— 이 칸과 같은 자리라 그 아래로
			y += YEON_CHIP.y * (YEON_MATE3_SCALE if _chip_keys.size() >= 3 else 1.0) + 12.0
		var fd := DB.title_font(13)      # 11/10 작은 글자는 굵은 고딕
		for it in items.slice(0, 1 if Type2View.painting_on() else 3):
			var w: float = fd.get_string_size(it[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 22.0
			var r := Rect2(size.x - w - 10.0, y, w, 22.0)
			_threat_rects.append(r)
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.06, 0.05, 0.04, 0.85)
			sb.border_color = Color(it[1], 0.5 + 0.5 * sin(view.clock * 8.0))
			sb.set_border_width_all(1)
			sb.set_corner_radius_all(4)
			draw_style_box(sb, r)
			draw_string(fd, r.position + Vector2(11, 16), it[0], HORIZONTAL_ALIGNMENT_LEFT, w - 22.0, 13, it[1])
			y += 26.0

	## 고유기 기 모으기 표시 (11/7 사용자: "○○ 『기술명』 기를 모은다 —— 2.5초" 글이 밋밋하다) —— 화면 위 가운데에
	## 작은 장수 이름 / 붓글씨(font_display) 『기술명』 / 왼쪽에 차오르는 금빛 고리(남은 초 대신, 안에 "기") / 오른쪽에 진영색 「운기」 낙관.
	## 아군은 늘, 적은 직접 지휘 때만 (방진으로 받으라는 신호 —— 붉은 테가 깜빡인다). 고리는 전장 시계로 wait 초에 걸쳐 차고, 다 차면 잠깐 번쩍인다.
	## 문구 후보: 운기(運氣) · 기합 · 천지가 숨을 멈춘다 · 일촉즉발 · 필살 —— 짧고 고리 옆에 붙기 좋은 「운기」 로. 전장 메달 둘레에도 같은 고리 (_token · _medal)
	const CHARGE_WORD := "운기"
	const CHARGE_HOLD := 0.35      # 다 찬 뒤 머무는 시간 (전장 초)
	var charges := {}              # 부대 key -> {who, name, t0, wait, mine}
	var _chip_keys := []           # 이번 그림에서 합류 칩을 그릴 부대 key (매 프레임 비우고 다시 채운다)
	var _charge_rows := 0          # 지금 보이는 줄 수 —— 안내문(ann)을 그 아래로 내린다
	var _join_rows := 0            # 인연 합류 작은 줄 수 (32px)

	func charge_start(key: String, who: String, nm: String, wait: float, mine: bool, inyeon := "", cid := "", line := "", tone := 0) -> void:
		charges[key] = {"who": who, "name": nm, "t0": view.clock, "wait": maxf(wait, 0.1), "mine": mine, "inyeon": inyeon,
			"cid": cid, "line": line, "tone": tone}

	func charge_end(key: String) -> void:
		charges.erase(key)

	## 차오른 비율 0~1. 모으는 중이 아니면 -1
	func charge_k(key: String) -> float:
		if not charges.has(key):
			return -1.0
		var c: Dictionary = charges[key]
		return clampf((view.clock - c.t0) / c.wait, 0.0, 1.0)

	func _draw_charges() -> void:
		var fb := DB.font_bold
		var y := 62.0
		_charge_rows = 0
		_join_rows = 0
		_chip_keys.clear()
		for key in charges.keys():
			var c: Dictionary = charges[key]
			var t: float = view.clock - c.t0
			if t > c.wait + CHARGE_HOLD:
				charges.erase(key)
				continue
			if (not c.mine and not view.direct) or (_charge_rows >= (1 if CALM else 2) and c.get("inyeon", "") == ""):
				continue
			if c.get("inyeon", "") != "":      # 11/11 인연 합동 —— 합류한 장수는 대표 줄 아래 작은 한 줄
				y = _draw_join_row(c, t, y)
				_join_rows += 1
				_chip_keys.append(key)
				continue
			var u := clampf(t / c.wait, 0.0, 1.0)
			var a := clampf(t / 0.12, 0, 1) * clampf((c.wait + CHARGE_HOLD - t) / 0.25, 0, 1)
			var title := "『%s』" % c.name
			var tfs := 22
			while tfs > 14 and DB.title_font(tfs).get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > size.x - 140.0:
				tfs -= 1
			var tf := DB.title_font(tfs)      # 11/10 18 미만으로 줄면 굵은 고딕
			var tw := tf.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
			var R := 11.0
			var bw := DB.font_bold.get_string_size(CHARGE_WORD, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 12.0
			var total := R * 2.0 + 9.0 + tw + 9.0 + bw
			var x0 := (size.x - total) / 2.0
			var tx := x0 + R * 2.0 + 9.0
			var cy := y + 26.0
			# 받침 —— 옅은 먹. 적은 붉은 테가 깜빡인다 (방진!)
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.03, 0.03, 0.05, 0.55 * a)
			sb.set_corner_radius_all(8)
			if c.mine:
				sb.border_color = Color(MEDAL_TEAM.A, 0.35 * a)
				sb.set_border_width_all(1)
			else:
				var pulse := 0.5 + 0.5 * sin(view.clock * 12.0)
				sb.border_color = Color(Color(1.0, 0.35, 0.25).lerp(Color.WHITE, pulse * 0.4), a)
				sb.set_border_width_all(2)
			draw_style_box(sb, Rect2(x0 - 12.0, y, total + 24.0, 42.0))
			# 장수 이름 —— 작게, 기술명 위
			var who: String = c.who if c.mine else "적 · " + c.who
			var wx := tx
			var ckq: Dictionary = c.get("kit", {})
			if not ckq.is_empty():      # 11/27 키트 R 예고 —— 이름 앞에 R 딱지, 강화된 칸이면 이름 뒤에 ◆
				KitFx.draw_chip(self, Vector2(tx + 6.5, y + 8.0), 13.0, str(ckq.slot), a)
				wx += 16.0
				if bool(ckq.get("up", false)):
					KitFx.draw_up(self, Vector2(wx + fb.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 9.0, y + 8.0), 10.0, str(ckq.slot), a, true)
			draw_string_outline(fb, Vector2(wx, y + 12.0), who, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, 4, Color(0, 0, 0, 0.8 * a))
			draw_string(fb, Vector2(wx, y + 12.0), who, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#9cc8ff" if c.mine else "#ffb3a6", a))
			# 기술명 —— 붓글씨. 다 차면 금빛으로
			var tcol := Color("#eaf3ff") if c.mine else Color("#ffe0d8")
			if u >= 1.0:
				tcol = tcol.lerp(Color("#ffd257"), 0.6)
			draw_string_outline(tf, Vector2(tx, y + 35.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, 6, Color(0, 0, 0, 0.9 * a))
			draw_string(tf, Vector2(tx, y + 35.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(tcol, a))
			# 고리 —— 금빛이 시계 방향으로 찬다. 안에 "기". 다 차면 번쩍
			var rc := Vector2(x0 + R, cy)
			draw_circle(rc, R + 3.5, Color(0, 0, 0, 0.5 * a))
			draw_arc(rc, R, 0.0, TAU, 40, Color(1, 1, 1, 0.18 * a), 3.0)
			if u > 0.0:
				var gc := Color("#ffd257") if u < 1.0 else Color("#ffd257").lerp(Color.WHITE, 0.5 + 0.5 * sin(view.clock * 25.0))
				draw_arc(rc, R, -PI / 2.0, -PI / 2.0 + TAU * u, 40, Color(gc, a), 3.5)
			if u >= 1.0:
				draw_circle(rc, R - 2.0, Color(1.0, 0.9, 0.5, 0.35 * a))
			draw_string(fb, Vector2(rc.x - R, cy + 4.0), "기",HORIZONTAL_ALIGNMENT_CENTER, R * 2.0, 11, Color("#ffe6a8", a))
			# 「운기」 낙관 —— 기술명 오른쪽, 진영색 바탕
			var bb := Rect2(Vector2(tx + tw + 9.0, cy - 9.0), Vector2(bw, 18.0))
			draw_rect(bb, Color(Color("#2f6fd0") if c.mine else Color("#c8463c"), 0.9 * a))
			draw_string(fb, bb.position + Vector2(0, 13.5), CHARGE_WORD, HORIZONTAL_ALIGNMENT_CENTER, bw, 11, Color(DB.PAL.paper, a))
			y += 46.0
			_charge_rows += 1
		for i in _chip_keys.size():      # 합류한 장수는 작은 초상 칩이 옆에서 날아들어 한마디 한다 (먼저 합류 = 왼쪽, 다음 = 오른쪽 —— 컷인의 짝 자리와 같다)
			var jc: Dictionary = charges[_chip_keys[i]]
			_draw_join_chip(jc, view.clock - jc.t0, i, y + 8.0, _chip_keys.size())

	## 합류한 장수의 작은 줄 —— 옆에서 미끄러져 들어와 "인연 『이름』  장수 『고유기』" · 고리 (합류 시각에서 터질 때까지 찬다). 다음 줄 y 를 돌려준다
	func _draw_join_row(c: Dictionary, t: float, y: float) -> float:
		var fb := DB.font_bold
		var u := clampf(t / c.wait, 0.0, 1.0)
		var a := clampf(t / 0.12, 0, 1) * clampf((c.wait + CHARGE_HOLD - t) / 0.25, 0, 1)
		var slide := (1.0 - ease(clampf(t / 0.22, 0, 1), 0.3)) * (-90.0 if c.mine else 90.0)
		var lab := "인연 『%s』" % c.inyeon
		var who: String = c.who if c.mine else "적 · " + c.who
		var body := "%s 『%s』" % [who, c.name]
		var fs := 13
		var lw := fb.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var bw := fb.get_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		while fs > 10 and lw + bw + 52.0 > size.x - 40.0:
			fs -= 1
			lw = fb.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			bw = fb.get_string_size(body, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var R := 8.0
		var total := R * 2.0 + 8.0 + lw + 10.0 + bw
		var x0 := (size.x - total) / 2.0 + slide
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.04, 0.03, 0.62 * a)
		sb.set_corner_radius_all(7)
		sb.border_color = Color(Color("#e8c26a"), 0.75 * a)
		sb.set_border_width_all(1)
		draw_style_box(sb, Rect2(x0 - 10.0, y, total + 20.0, 28.0))
		var rc := Vector2(x0 + R, y + 14.0)
		draw_arc(rc, R, 0.0, TAU, 32, Color(1, 1, 1, 0.18 * a), 2.5)
		if u > 0.0:
			var gc := Color("#ffd257") if u < 1.0 else Color("#ffd257").lerp(Color.WHITE, 0.5 + 0.5 * sin(view.clock * 25.0))
			draw_arc(rc, R, -PI / 2.0, -PI / 2.0 + TAU * u, 32, Color(gc, a), 3.0)
		var tx := x0 + R * 2.0 + 8.0
		draw_string_outline(fb, Vector2(tx, y + 19.0), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85 * a))
		draw_string(fb, Vector2(tx, y + 19.0), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#ffd98a", a))
		draw_string_outline(fb, Vector2(tx + lw + 10.0, y + 19.0), body, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85 * a))
		draw_string(fb, Vector2(tx + lw + 10.0, y + 19.0), body, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color("#9cc8ff" if c.mine else "#ffb3a6", a))
		return y + 32.0

	## ───────── 11/11 인연 날아들기 —— 기 모으는 중 합류 칩과 컷인의 짝 초상이 같은 움직임 · 같은 말풍선을 쓴다 (시간 상수는 맨 위 YEON_*) ─────────
	var _sb_say := StyleBoxFlat.new()
	var _say_tail := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])

	## 날아드는 위치 진행 (0 → 1, 끝에서 살짝 넘쳤다 돌아온다) —— lt: 날아들기 시작한 뒤 초
	func _pop_prog(lt: float) -> float:
		return float(Tween.interpolate_value(0.0, 1.0, clampf(lt, 0.0, YEON_DASH), YEON_DASH, Tween.TRANS_BACK, Tween.EASE_OUT))

	## 크기 팝 0.6 → 1.08 → 1.0
	func _pop_scale(lt: float) -> float:
		if lt >= YEON_SCALE_UP + YEON_SCALE_SETTLE:
			return 1.0
		if lt < YEON_SCALE_UP:
			return lerpf(YEON_SCALE_FROM, YEON_SCALE_PEAK, ease(clampf(lt / YEON_SCALE_UP, 0.0, 1.0), 0.4))
		return lerpf(YEON_SCALE_PEAK, 1.0, smoothstep(0.0, 1.0, (lt - YEON_SCALE_UP) / YEON_SCALE_SETTLE))

	## 자리 잡은 사각형 end 를 기준으로 지금 그릴 사각형 —— 바깥에서 날아와(from_left: 왼쪽 바깥) · 커지며 · 착지에 잠깐 흔들린다
	func _pop_rect(end: Rect2, from_left: bool, lt: float) -> Rect2:
		var x0 := (-end.size.x - 30.0) if from_left else (size.x + 30.0)
		var r := Rect2(Vector2(lerpf(x0, end.position.x, _pop_prog(lt)), end.position.y), end.size)
		var k := (lt - YEON_DASH) / YEON_LAND_FX
		if k > 0.0 and k < 1.0:
			r.position += Vector2(randf_range(-4.0, 4.0), randf_range(-3.0, 3.0)) * (1.0 - k)
		var sc := _pop_scale(lt)
		return Rect2(r.get_center() - r.size * sc * 0.5, r.size * sc)

	## 잔상 둘(지난 위치의 옅은 면) + 속도선 다섯 줄 —— 날아드는 동안과 착지 직후만
	func _pop_trail(end: Rect2, from_left: bool, lt: float, col: Color, fade: float) -> void:
		if lt <= 0.0 or lt > YEON_DASH + 0.06:
			return
		var x0 := (-end.size.x - 30.0) if from_left else (size.x + 30.0)
		for g in 2:
			var gx := lerpf(x0, end.position.x, _pop_prog(lt - 0.035 * (g + 1)))
			draw_rect(Rect2(gx, end.position.y, end.size.x, end.size.y), Color(col, (0.3 - 0.12 * g) * fade))
		var cx := lerpf(x0, end.position.x, _pop_prog(lt))
		var dirx := 1.0 if from_left else -1.0
		var rear := cx if from_left else cx + end.size.x      # 꽁무니
		var life := 1.0 - clampf((lt - YEON_DASH * 0.5) / (YEON_DASH * 0.5 + 0.06), 0.0, 1.0)
		for i in 5:
			var yy := end.position.y + end.size.y * (0.1 + 0.2 * i)
			var ln := (70.0 + 46.0 * ((i * 3) % 4)) * life
			draw_line(Vector2(rear, yy), Vector2(rear - dirx * ln, yy), Color(1, 0.97, 0.88, 0.6 * life * fade), 2.0)

	## 착지 —— 하얗게 번쩍 + 테두리가 퍼지며 사라진다
	func _pop_land_fx(r: Rect2, lt: float, fade: float) -> void:
		var k := (lt - YEON_DASH) / YEON_LAND_FX
		if k < 0.0 or k >= 1.0:
			return
		draw_rect(r, Color(1, 0.96, 0.82, 0.45 * (1.0 - k) * fade))
		draw_rect(r.grow(2.0 + 16.0 * k), Color(1, 0.9, 0.6, 0.85 * (1.0 - k) * fade), false, 1.0 + 3.0 * (1.0 - k))

	## 중심 zc 기준 z 배 확대한 사각형
	func _zoom_rect(r: Rect2, zc: Vector2, z: float) -> Rect2:
		if z == 1.0:
			return r
		return Rect2(zc + (r.position - zc) * z, r.size * z)

	## 컷인에서 짝 i 가 자리 잡을 사각형 (대표 초상 pr 옆 —— A 왼쪽 · B 오른쪽, 대표 뒤에 조금 겹친다)
	func _mate_end(pr: Rect2, ph: float, i: int, n := 2) -> Rect2:
		var mh := ph * 0.72 * (YEON_MATE3_SCALE if n >= 3 else 1.0)      # 11/12 짝 셋(초월 4명 연쇄)이면 모두 조금 작게
		var mw := mh * 0.78
		var x0 := pr.position.x - mw * 0.64
		if i >= 2:      # 셋째 짝 —— 첫 짝 바로 위 바깥쪽(이름 띠는 위에 —— 아랫단만 첫 짝 뒤에 겹친다)
			return Rect2(maxf(4.0, x0 - mw * 0.25), pr.end.y - mh - mh * YEON_MATE3_RISE, mw, mh)
		return Rect2(x0 if i == 0 else (pr.end.x - mw * 0.36), pr.end.y - mh, mw, mh)

	## 컷인 짝의 날아들기 · 착지 소리 + 작은 카메라 흔들림 (한 번씩)
	func _yeon_pop_events() -> void:
		for i in mini(cut.mates.size(), 3):
			var lt: float = cut.t - (YEON_POP_AT + YEON_POP_STAGGER * i)
			if not cut.pop[i] and lt >= 0.0:
				cut.pop[i] = true
				Sfx.play("swing", -5.0, 0.1)
			if not cut.land[i] and lt >= YEON_DASH:
				cut.land[i] = true
				Sfx.play("clash", -7.0, 0.1)
				view.field.shake = maxf(view.field.shake, 0.7)

	## 말풍선 —— tip 을 가리키는 꼬리, above 면 상자가 tip 위. 상자는 [xmin, xmax] 안에서 tip 가운데에 맞춘다. lt: 날아들기 시작한 뒤 초 (착지 YEON_SAY_DELAY 부터 톡 커진다)
	## tone 0 호방(주황 테) · 1 정중(옅은 청색 테)
	func _draw_say(text: String, tip: Vector2, above: bool, xmin: float, xmax: float, lt: float, fade: float, tone: int) -> void:
		var u := lt - (YEON_DASH + YEON_SAY_DELAY)
		if text == "" or u <= 0.0:
			return
		var fb := DB.font_bold
		var lay = _say_lay.get(text)      # [글 크기, 줄들, 상자 폭] —— 컷인마다 한 번만 잰다 (ult_cutin 이 비운다)
		if lay == null:
			lay = _say_fit(text, xmax - xmin)
			_say_lay[text] = lay
		var fs: int = lay[0]
		var lines: Array = lay[1]
		var w: float = lay[2]
		var lh := float(fs) * 1.2
		var h := 30.0 + lh * (lines.size() - 1)
		var sc: float = Tween.interpolate_value(0.3, 0.7, minf(u, YEON_SAY_POP), YEON_SAY_POP, Tween.TRANS_BACK, Tween.EASE_OUT)
		var a := fade * clampf(u / 0.05, 0.0, 1.0)
		var bx := clampf(clampf(tip.x - w / 2.0, xmin, maxf(xmin, xmax - w)), 6.0, size.x - 6.0 - w) - tip.x      # 자리가 좁으면 대표 초상 쪽으로 조금 겹치되 화면 밖으로는 안 나간다 (tip 기준 상대 좌표)
		var by_ := (-9.0 - h) if above else 9.0
		var edge := by_ + h if above else by_
		var tx := clampf(0.0, bx + 12.0, bx + w - 12.0)
		var bcol := Color("#e0903a") if tone == 0 else Color("#8fbfe8")
		if _sb_say.border_width_left == 0:
			_sb_say.set_corner_radius_all(9)
			_sb_say.set_border_width_all(2)
		_sb_say.bg_color = Color(0.07, 0.05, 0.04, 0.92 * a)
		_sb_say.border_color = Color(bcol, a)
		draw_set_transform(tip, 0.0, Vector2.ONE * sc)
		_say_tail[0] = Vector2(tx - 7.0, edge)
		_say_tail[1] = Vector2(tx + 7.0, edge)
		_say_tail[2] = Vector2.ZERO
		draw_colored_polygon(_say_tail, Color(bcol, a))
		draw_style_box(_sb_say, Rect2(bx, by_, w, h))
		var tcol := Color("#ffe6bf") if tone == 0 else Color("#e8f3ff")
		var ty := by_ + 15.0 + float(fs) * 0.375      # 글자 크기가 줄어도 상자 가운데에
		for ln: String in lines:
			draw_string_outline(fb, Vector2(bx + 12.0, ty), ln, HORIZONTAL_ALIGNMENT_CENTER, w - 24.0, fs, 5, Color(0, 0, 0, 0.85 * a))
			draw_string(fb, Vector2(bx + 12.0, ty), ln, HORIZONTAL_ALIGNMENT_CENTER, w - 24.0, fs, Color(tcol, a))
			ty += lh
		draw_set_transform(Vector2.ZERO)

	var _say_lay := {}

	## 말풍선 글 맞춤 (11/20 2차) —— 고유기 외침과 같은 순서: 한 줄로 자리(space = 대표 초상 옆 빈 폭)에 들어가게 줄여 보고(16 → 14),
	## 안 되면 가운데에 가까운 띄어쓰기에서 두 줄로 나눠 다시 맞춘다(16 → 13). 예전엔 한 줄로 최소 150 폭을 잡아 긴 대사가 대표 초상을 70px 쯤 덮었다.
	## 띄어쓰기가 없는 긴 글은 예전처럼 한 줄(폭 150, 최소 12). 돌려주는 값 [글 크기, 줄들, 상자 폭]
	func _say_fit(text: String, space: float) -> Array:
		var fb := DB.font_bold
		var fs := 16
		var tw := fb.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var fit := maxf(space - 24.0, 40.0)
		while fs > 14 and tw > fit:
			fs -= 1
			tw = fb.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		if tw <= fit:
			return [fs, [text], tw + 24.0]
		var cutp := -1
		var mid := text.length() / 2
		for ci in text.length():
			if text[ci] == " " and (cutp < 0 or absi(ci - mid) < absi(cutp - mid)):
				cutp = ci
		if cutp <= 0:
			fs = 16
			tw = fb.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var room := maxf(space, 150.0) - 24.0
			if tw > room:
				fs = clampi(int(16.0 * room / tw), 12, 16)
				tw = fb.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			return [fs, [text], tw + 24.0]
		var two: Array = [text.substr(0, cutp), text.substr(cutp + 1)]
		fs = 16
		tw = maxf(fb.get_string_size(two[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, fb.get_string_size(two[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		while fs > 13 and tw > fit:
			fs -= 1
			tw = maxf(fb.get_string_size(two[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x, fb.get_string_size(two[1], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
		return [fs, two, tw + 24.0]

	## 기 모으는 중 합류한 장수의 칩 —— 작은 초상이 옆에서 샥 날아들고(먼저 합류 왼쪽 · 다음 오른쪽) 말풍선으로 한마디. 터질 때(charge_end)까지, 컷인의 짝 자리로 이어진다
	func _draw_join_chip(c: Dictionary, t: float, i: int, y: float, n := 2) -> void:
		var cid: String = c.get("cid", "")
		if i > 2 or cid == "" or not DB.C.has(cid):
			return
		var a := clampf(t / 0.1, 0.0, 1.0) * clampf((c.wait + CHARGE_HOLD - t) / 0.25, 0.0, 1.0)
		var left := i != 1      # 11/12 셋째(초월 4명 연쇄)는 첫째 오른쪽에 나란히 · 셋이면 모두 조금 작게
		var cs: Vector2 = YEON_CHIP * (YEON_MATE3_SCALE if n >= 3 else 1.0)
		var cx := 12.0 if i == 0 else (12.0 + cs.x + 14.0 if i == 2 else size.x - 12.0 - cs.x)
		var end := Rect2(Vector2(cx, y), cs)
		var col: Color = DB.tier_color(cid)
		_pop_trail(end, left, t, col, a)
		var r := _pop_rect(end, left, t)
		draw_rect(r.grow(4), Color(col, 0.4 * a))
		draw_rect(r.grow(1.5), Color(0, 0, 0, 0.9 * a))
		Art.draw_portrait(self, r, cid, t, "ult")
		draw_rect(Rect2(r.position.x, r.end.y - 18.0, r.size.x, 18.0), Color(0, 0, 0, 0.72 * a))
		draw_string(DB.font_bold, Vector2(r.position.x, r.end.y - 5.0), str(c.who).split(" ")[-1], HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, Color(1, 0.95, 0.85, a))
		if a < 1.0:
			draw_rect(r, Color(0, 0, 0, (1.0 - a) * 0.7))
		draw_rect(r, Color(Color("#ffd257"), a), false, 2.0)
		_pop_land_fx(r, t, a)
		# 11/15 사용자 "메인 고유기 발동 이전에 인연 멘트가 먼저 노출됨" —— 기 모으는 동안에는 초상 칩만 날아든다. 말풍선(인연 멘트)은
		# 대표의 고유기 컷인에서 대표 초상 · 기술명이 찍힌 뒤 짝이 자리 잡을 때 뜬다 (_draw_cut 의 _draw_say · YEON_POP_AT)

	## 강조 순위 —— 진영마다 그 전투에 나온 장수 가운데 등급(같으면 PV) 상위 둘만 1 · 2 (11/3 사용자: 등급마다 크게 하니
	## 고등급이 뭉치면 다 같이 커서 오히려 안 보였다 —— 상대적으로 높은 장수만 눈에 띄게). 나머지 0
	var _emph := {}
	var _emph_n := -1      # 11/15 성능: 순위는 전투 동안 바뀌지 않는다(등급 · PV) —— 부대 구성이 바뀔 때만 다시 센다 (그리기마다 정렬하지 않게. reset 이 −1 로)
	var _tok_name := {}    # 부대 key -> [이름, 이름에 맞춘 고정 폭, 카드, 총대장]
	var _medal_layer: Control = null
	var _medal_nodes := {}  # 부대 key -> MedalNode
	var _badge_layer: Control = null      # 11/22 상태 딱지 층 —— 메달 층 바로 위
	var _badge_nodes := {}  # 부대 key -> BadgeRow
	const PAINT_NAME_FS := 9
	const PAINT_HP_WIDTH := 40.0
	const PAINT_HP_HEIGHT := 5.0
	const PAINT_MORALE := Color("#d6bf80")
	const PAINT_HP_COLORS := {"A": Color("#65afe8"), "B": Color("#e47c70")}
	const HP_GRID_UNITS := [100.0, 1000.0, 10000.0]
	const HP_GRID_COLORS := [Color(0, 0, 0, 0.30), Color(0, 0, 0, 0.42), Color(0, 0, 0, 0.72)]
	var _hp_grid_cache := {}

	static func troop_ratio(amount: float, maximum: float) -> float:
		return clampf(amount / maximum, 0.0, 1.0) if maximum > 0.0 else 0.0

	## 고정 폭 안에 절대 병력 눈금을 놓는다. 같은 화면 픽셀에는 한 번만 그린다.
	static func troop_grid(maximum: float, scale: float) -> Array:
		var grid := [PackedVector2Array(), PackedVector2Array(), PackedVector2Array()]
		if maximum <= 0.0:
			return grid
		var pixels := maxi(1, roundi(PAINT_HP_WIDTH * scale))
		var per_pixel := maximum / pixels
		for pixel in range(1, pixels):
			var low := (pixel - 0.5) * per_pixel
			var high := (pixel + 0.5) * per_pixel
			for level in range(2, -1, -1):
				var unit: float = HP_GRID_UNITS[level]
				var amount := maxi(1, ceili(low / unit)) * unit
				if amount <= high and amount < maximum:
					var x := -PAINT_HP_WIDTH * 0.5 + pixel / scale
					var lines: PackedVector2Array = grid[level]
					lines.append(Vector2(x, 4.0 if level == 0 else (3.0 if level == 1 else 1.0)))
					lines.append(Vector2(x, 1.0 + PAINT_HP_HEIGHT))
					grid[level] = lines
					break
		return grid

	## 삽화 이름표 하나. 이름·HP·사기만 그리고 HUD가 위치와 투명도를 갱신한다.
	class MedalNode extends Control:
		var name_ := ""
		var w := 0.0
		var S := 1.0
		var boss := false
		var hp_fill := -1.0
		var hp_max := 0.0
		var hp_grid: Array = []
		var mo := -1                  # 사기 칸 (0~30 = 0~150(Battle.MORALE_MAX), 5 단위). -1 이면 막대 없음
		var camp := "A"
		var selected := false
		var contributing := false
		var guard: Texture2D
		func _draw() -> void:
			var bw: float = BattleView.Hud.PAINT_HP_WIDTH
			var tx := -bw * 0.5
			var panel := Rect2(Vector2(tx - 2.0, -1.0), Vector2(bw + 4.0, 11.0))
			draw_rect(panel, Color(0.06, 0.07, 0.07, 0.88 if selected else 0.72))
			draw_rect(panel, Color(0.22, 0.24, 0.24, 0.95), false, 1.0)
			if selected or boss or contributing:
				draw_rect(panel, Color("#ffe2a0") if boss or contributing else Color("#d8f2ff"), false, 1.0)
			var name_at := Vector2(-w * 0.5, -3.0)
			draw_string_outline(DB.font_bold, name_at, name_, HORIZONTAL_ALIGNMENT_CENTER, w, BattleView.Hud.PAINT_NAME_FS, 2, Color(0.03, 0.03, 0.02, 0.95))
			draw_string(DB.font_bold, name_at, name_, HORIZONTAL_ALIGNMENT_CENTER, w, BattleView.Hud.PAINT_NAME_FS, Color(0.98, 0.94, 0.81))
			if hp_fill >= 0.0:
				var bar := Rect2(Vector2(tx, 1.0), Vector2(bw, BattleView.Hud.PAINT_HP_HEIGHT))
				draw_rect(bar, Color("#171a1c"))
				if hp_fill > 0.0:
					draw_rect(Rect2(bar.position, Vector2(hp_fill, bar.size.y)), BattleView.Hud.PAINT_HP_COLORS[camp])
				for level in hp_grid.size():
					if not hp_grid[level].is_empty():
						draw_multiline(hp_grid[level], BattleView.Hud.HP_GRID_COLORS[level], 1.0 / S)
			if mo >= 0:      # 사기는 병력 바 아래의 가는 별도 줄로 유지한다.
				var bar := Rect2(Vector2(tx, 7.0), Vector2(bw, 2.0))
				draw_rect(bar, Color(0.02, 0.02, 0.03, 0.9))
				var m := mo * 5.0
				draw_rect(Rect2(bar.position, Vector2(bw * clampf(m / 100.0, 0.0, 1.0), 2.0)), Color("#d27865") if m < 30.0 else BattleView.Hud.PAINT_MORALE)
				if m > 100.0:
					draw_rect(Rect2(bar.position, Vector2(bw * clampf((m - 100.0) / (Battle.MORALE_MAX - 100.0), 0.0, 1.0), 2.0)), BattleView.Hud.MORALE_OVER_COL)
			if guard != null:
				draw_texture_rect(guard, Rect2(Vector2(panel.end.x - 5.0, -3.0), Vector2(15, 15)), false)
			# 11/22 상태 기호는 BadgeRow 가 따로 그린다 —— 메달 층 위 딱지 층이라 이웃 메달에 가려지지 않는다

	## 11/22 메달 아래 상태 딱지 줄 (최대 넷, 넘치면 「+N」) —— 버프 초록 · 디버프 빨강 테두리. 메달과 같은 자리에 두고 바뀔 때만 다시 그린다
	class BadgeRow extends Control:
		var hud
		var icons := PackedStringArray()
		var dy := 0.0
		var r := 8.0
		var S := 1.0
		var baked := false      # 이번 그림이 아틀라스로 찍혔나 (투명 · 섞기가 다르다)
		func _draw() -> void:
			if icons.is_empty() or hud == null:
				return
			var D: float = BattleView.Hud.BADGE_D
			var G: float = BattleView.Hud.BADGE_GAP
			var bw := D * icons.size() + G * (icons.size() - 1)
			var at: Texture2D = BattleView.Hud.badge_atlas if hud.badge_atlas_ok(S) else null
			baked = at != null
			material = BattleView.Hud.badge_mat if baked else null
			for i in icons.size():
				var c := Vector2(- bw * 0.5 + D * 0.5 + i * (D + G), r + 7.0 + dy + D * 0.5)
				if baked and BattleView.Hud.badge_cells.has(icons[i]):
					var cl: Rect2 = BattleView.Hud.badge_cells[icons[i]]
					draw_texture_rect_region(at, Rect2((c * S - cl.size * 0.5).round() / S, cl.size / S), cl)
				else:
					BattleView.Hud.draw_badge(self, hud, c, D, icons[i])
	## 11/19 메달 옆 병력 —— "47k" · "4.7k" · "820"
	static func troops_k(v: float) -> String:
		if v >= 9950.0:
			return "%dk" % roundi(v / 1000.0)
		if v >= 1000.0:
			return "%.1fk" % (v / 1000.0)
		return str(maxi(0, roundi(v)))


	## 11/19 토벌 총대장 왕관 —— 금색 세 봉우리 (글자 없이 기호로)
	static func draw_crown(ci: CanvasItem, c: Vector2, a: float, k := 1.0) -> void:
		var pts := PackedVector2Array([c + Vector2(-6, 3) * k, c + Vector2(-6, -3) * k, c + Vector2(-3, 0) * k, c + Vector2(0, -5) * k, c + Vector2(3, 0) * k, c + Vector2(6, -3) * k, c + Vector2(6, 3) * k])
		var outline := pts.duplicate()
		outline.append(pts[0])
		ci.draw_colored_polygon(pts, Color(1.0, 0.82, 0.25, a))
		ci.draw_polyline(outline, Color(0.25, 0.12, 0.02, 0.9 * a), 1.0, true)
	var _tok_tex := {}     # 부대 key -> [카드, 크기, [틀, 얼굴]] —— _token 이 찍을 구운 메달 (reset · 배율이 바뀌면 비운다)

	func _rank_emph() -> void:
		if _emph_n == view.field.squads.size():
			return
		_emph_n = view.field.squads.size()
		_emph.clear()
		for cp in ["A", "B"]:
			var gs := []
			for k in view.field.squads:
				var q: Squad = view.field.squads[k]
				if q.camp == cp and q.tier >= 3:
					gs.append(q)
			gs.sort_custom(func(x, y):
				if x.tier != y.tier:
					return x.tier > y.tier
				return int(DB.C[x.cid].pv) > int(DB.C[y.cid].pv))
			for i in mini(2, gs.size()):
				_emph[gs[i].key] = i + 1

	## 메달 지름 —— 병졸 14 · 장수 22 · 강조 2등 26 · 1등 30
	func _medal_d(sq: Squad) -> float:
		if sq.tier <= 2:
			return 14.0
		return {1: 30.0, 2: 26.0}.get(_emph.get(sq.key, 0), 22.0)

	## 둥근 메달 —— 등급은 테 색으로, 크기 · 빛 · 장식은 강조 1 · 2등만. 고유기가 차면 순위와 상관없이 번쩍. 병졸은 병종 기호만
	func _medal(pc: Vector2, rr: float, sq: Squad, a: float, ult_ready: bool) -> void:
		var team: Color = War3D.TEAM[sq.camp]
		var tc: Color = DB.tier_color(sq.cid)
		var t := sq.tier
		var em: int = _emph.get(sq.key, 0)
		var clk: float = view.clock
		var tring: Color = MEDAL_TEAM[sq.camp]
		var fl: float = 1.35 if view.field.flat != null else 1.0      # 11/6 타입2는 메달이 작아 테 · 가시를 키운다
		if sq.camp == "B":      # 적 —— 둘레의 가시 넷 (색을 못 가려도 모양으로)
			_spikes(pc, rr + (2.0 if t <= 2 else 4.5 * fl), (3.5 if t <= 2 else 5.5) * fl, tring, a)
		var hl := highlight_k(sq.key)      # 11/6 #11 아래 프로필을 누른 부대 —— 흰 고리가 퍼진다
		if hl > 0.0:
			var ph := fposmod(clk * 1.6, 1.0)
			draw_arc(pc, rr + 6.0 + ph * 14.0, 0, TAU, 40, Color(1, 1, 1, hl * (1.0 - ph) * a), 2.5)
			draw_arc(pc, rr + 5.0, 0, TAU, 40, Color(1, 1, 0.85, 0.9 * hl * a), 2.0)
		if t <= 2:      # 병졸 —— 진영색 작은 원 + 병종 기호
			draw_circle(pc, rr + 2.5, Color(0, 0, 0, 0.5 * a))
			draw_circle(pc, rr + 1.8, Color(tring, a))
			draw_circle(pc, rr, Color(team.darkened(0.35), a))
			var ic: Texture2D = DB.ICON.get(DB.C[sq.cid].tag)
			if ic:
				var s2 := rr * 1.3
				draw_texture_rect(ic, Rect2(pc - Vector2(s2, s2) / 2.0, Vector2(s2, s2)), false, Color(DB.PAL.paper, 0.9 * a))
			draw_arc(pc, rr, 0, TAU, 24, Color(team.lightened(0.3), a), 1.2)
			_guard_mark(pc, rr, sq, a)
			return
		# 빛 —— 1등만 (신화는 더 강하게), 고유기가 찬 장수는 누구든 번쩍
		var glow := 0.0
		if em == 1:
			glow = 0.36 + 0.14 * sin(clk * 3.0) if t >= 8 else 0.24 + 0.1 * sin(clk * 2.4)
		if ult_ready:
			glow += 0.3 + 0.25 * sin(clk * 10.0)
		if glow > 0.0:
			for i in 3:
				draw_circle(pc, rr + 4.0 + i * 3.0, Color(tc, glow * a / (i + 1.5)))
		# 11/5 사용자: 메달만으로 피아식별 —— 바깥 굵은 테 = 진영색(아군 파랑 · 적 빨강), 그 안 가는 테 = 등급색, 적은 가시 넷.
		# (예전엔 바깥 테가 등급색이라 전설 빨강 · 초월 하늘색이 진영색과 섞였고, 진영색은 안쪽 0.6px 뿐이었다)
		var ring := 3.0 if em == 1 else (2.5 if em == 2 else 2.0)
		draw_circle(pc, rr + ring + 4.0 * fl, Color(0, 0, 0, 0.55 * a))
		draw_circle(pc, rr + ring + 3.2 * fl, Color(tring, a))                                    # 진영색 굵은 테
		draw_circle(pc, rr + ring, Color(Color("#ffd257") if t >= 8 else tc, a))            # 등급색 가는 테 (신화는 금)
		if em > 0:
			draw_arc(pc, rr + ring + 4.6, 0, TAU, 40, Color(tc.lightened(0.3), 0.8 * a), 1.0)      # 강조 —— 두 겹
		var ck := charge_k(sq.key)      # 11/7 기 모으는 중 —— 테 바깥에 금빛 고리가 찬다
		if ck >= 0.0:
			var cr := rr + ring + 4.0 * fl + 4.0
			draw_arc(pc, cr, 0.0, TAU, 40, Color(0, 0, 0, 0.45 * a), 4.0)
			if ck > 0.0:
				draw_arc(pc, cr, -PI / 2.0, -PI / 2.0 + TAU * ck, 40, Color("#ffd257", a), 2.5)
		draw_circle(pc, rr + 0.6, Color(0, 0, 0, 0.5 * a))
		Art.draw_face_circle(self, pc, rr, sq.cid)
		var top := pc + Vector2(0, -rr - ring - 4.5)
		if DB.is_kiin(sq.cid):
			_gem(top, 3.0, DB.KIIN_COL, a)          # 기인 표시는 늘 (작은 마름모)
		elif em == 1:
			_horn(top, 5.0, Color("#ffd257") if t >= 8 else tc, a)
			if t >= 8:      # 신화 —— 둘레를 도는 빛 조각
				for i in 3:
					var ang := clk * 1.6 + TAU * i / 3.0
					var q := pc + Vector2(cos(ang), sin(ang)) * (rr + ring + 3.0)
					draw_circle(q, 2.0, Color(1.0, 0.92, 0.6, 0.9 * a))
					draw_circle(q, 3.6, Color(1.0, 0.85, 0.4, 0.3 * a))
		elif em == 2:
			_horn(top, 4.0, tc, a)
		_guard_mark(pc, rr, sq, a)

	const GUARD_ARMOR := preload("res://assets/ui/guard/icon_armor.png")
	const GUARD_ARMOR_CRACK := preload("res://assets/ui/guard/icon_armor_crack.png")
	const GUARD_WARD := preload("res://assets/ui/guard/icon_ward.png")
	const GUARD_WARD_CRACK := preload("res://assets/ui/guard/icon_ward_crack.png")

	static func _guard_icon(sq: Squad) -> Texture2D:
		if sq.camp != "B" or not sq.alive:
			return null
		var sh: Array = sq.row.get("sh", [0.0, 0.0])
		if float(sh[0]) > 0.0:
			return GUARD_ARMOR_CRACK if sq.statuses.has("cut_def") else GUARD_ARMOR
		if float(sh[1]) > 0.0:
			return GUARD_WARD_CRACK if sq.statuses.has("cut_res") else GUARD_WARD
		return null

	func _guard_mark(pc: Vector2, rr: float, sq: Squad, a: float) -> void:
		var icon := _guard_icon(sq)
		if icon == null:
			return
		var d := maxf(13.0, rr * 1.15)
		var c := pc + Vector2(rr * 0.78, rr * 0.78)
		draw_texture_rect(icon, Rect2(c - Vector2.ONE * d * 0.5, Vector2.ONE * d), false, Color(1, 1, 1, a))

	## 화면 밖(카메라 뒤 −99999 등) 좌표면 다각형 분할이 실패해 오류가 쏟아진다 (11/3) —— 그리지 않는다
	func _on_screen(p: Vector2) -> bool:
		return absf(p.x) < 8000.0 and absf(p.y) < 8000.0

	## 메달 진영색 —— 3D 진영색(TEAM)보다 밝게: 작은 테에서도 파랑 · 빨강이 또렷하게
	const MEDAL_TEAM := {"A": Color("#3d8bff"), "B": Color("#ff4a3d")}

	## 11/6 #11 아래 프로필을 누른 부대 강조 —— 2초 동안 1 → 0
	var _hl := {}
	func highlight(key: String, dur := 2.0) -> void:
		_hl[key] = view.clock + dur
	func highlight_k(key: String) -> float:
		if not _hl.has(key):
			return 0.0
		var left: float = float(_hl[key]) - view.clock
		if left <= 0.0:
			_hl.erase(key)
			return 0.0
		return clampf(left / 0.6, 0.0, 1.0)

	## 적 메달 가시 —— 비스듬한 네 방향 (위 · 아래의 등급 장식과 겹치지 않게)
	func _spikes(pc: Vector2, r0: float, len_: float, col: Color, a: float) -> void:
		if not _on_screen(pc):
			return
		for i in 4:
			var ang := PI / 4.0 + i * PI / 2.0
			var d := Vector2(cos(ang), sin(ang))
			var n := Vector2(-d.y, d.x)
			var base := pc + d * (r0 - 1.0)
			var pts := PackedVector2Array([base + n * 3.2, pc + d * (r0 + len_), base - n * 3.2])
			draw_colored_polygon(pts, Color(col, a))
			draw_polyline(pts, Color(0, 0, 0, 0.55 * a), 1.0)

	func _gem(p: Vector2, s: float, col: Color, a: float) -> void:
		if not _on_screen(p) or s < 0.5:
			return
		draw_colored_polygon(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s, 0), p + Vector2(0, s), p + Vector2(-s, 0)]), Color(col, a))
		draw_polyline(PackedVector2Array([p + Vector2(0, -s), p + Vector2(s, 0), p + Vector2(0, s), p + Vector2(-s, 0), p + Vector2(0, -s)]), Color(0, 0, 0, 0.6 * a), 1.0)

	func _horn(p: Vector2, s: float, col: Color, a: float) -> void:
		if not _on_screen(p) or s < 0.5:
			return
		var pts := PackedVector2Array([p + Vector2(-s, s * 0.4), p + Vector2(-s * 0.45, -s * 0.5), p + Vector2(0, s * 0.1), p + Vector2(s * 0.45, -s * 0.5), p + Vector2(s, s * 0.4)])
		draw_colored_polygon(pts, Color(col, a))
		draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.6 * a), 1.0)

	## 점묘 전장의 장수 토큰 —— 둥근 초상 + 진영색 테 + 병력 숫자 (블라인드삼국식)
	var _tok_sb: StyleBoxFlat = null
	var _medal_cache := {}

	## 큰 그림을 작게 줄인다 —— 한 번에 쌍선형으로 줄이면 픽셀을 건너뛰어 계단 · 지글거림이 생긴다 (11/8 사용자: 메달 밉맵 깨짐).
	## 절반씩 두 배 가까이까지 줄인 뒤 란초스로 마무리 (구울 때 한 번뿐이라 비용 · 메모리 증가 없음)
	static func _shrink(img: Image, n: int) -> void:
		while img.get_width() >= n * 4:
			img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_BILINEAR)
		img.resize(n, n, Image.INTERPOLATE_LANCZOS)

	## 11/9 사용자: 전투 메달이 또 뿌옇다 (세 번째) —— 원인: 메달을 논리 px(r=15 → 48px)로 구워 두고 그대로 찍었는데, 휴대폰은 논리 폭 400 을
	## 실제 화면 720~1080px 로 늘려 그린다(stretch canvas_items, 배율 1.8~2.7) → 구운 그림이 업스케일로 뭉개졌다 (글씨 · 호 · 다각형은 화면 해상도로 그려져 또렷해서 메달만 도드라졌다).
	## 3D · 수묵 전장은 메달을 `_medal`(벡터 + 밉맵 얼굴)로 그려 멀쩡했는데, 3D 를 숨기고 타입2 가 기본이 되면서(Settings.SHOW_3D) 구운 길이 드러났다.
	## 규칙: 구운 그림은 **화면 픽셀 크기**(논리 크기 × 화면 배율)로 굽고, 찍을 때는 논리 크기 = 굽는 크기 ÷ 배율 + 화면 픽셀에 맞춰 놓는다 (1:1). 화면 배율이 바뀌면(창 크기 · 회전) 다시 굽는다.
	var _bake_s := 1.0

	## 지금 화면 배율 —— 논리 좌표 1 이 화면 몇 px 인가. 0.25 단위로 맞추고 0.5 ~ 3 안 (PC 가로 창은 1 미만 —— 줄여 그릴 때도 1:1 로 굽는다)
	func _px_scale() -> float:
		var sc := get_viewport().get_final_transform().get_scale().x
		return clampf(snappedf(sc, 0.25), 0.5, 3.0)

	## 메달 그림 두 장 —— [틀(검은 테 + 진영 고리 + 등급 고리 + 아군▲ · 적▼, 가운데는 비어 있다), 얼굴(원)]. 틀을 먼저 찍고 얼굴을 그 위에 찍는다.
	## 틀은 (진영 · 등급색 · 크기)마다, 얼굴은 장수마다 한 번씩만 굽는다 —— 화면 배율로 굽느라 커진 비용(한 장 약 8ms → 25장이면 첫 프레임이 멈춘다)을 나눠 줄인다.
	## 얼굴은 안쪽 가장자리 반 픽셀을 틀의 안쪽 가장자리 부드러운 구멍이 덮는다 (한 장으로 굽던 때와 같은 모습). S = 화면 배율(위 11/9)
	## 한 프레임에 굽는 시간 상한(마이크로초) —— 넘으면 아직 안 구워진 메달은 다음 프레임에 (처음 한 번 몇 프레임 늦게 뜰 뿐 멈추지 않는다). 구운 그림은 전투를 넘어 쓴다
	const BAKE_US := 6000
	var _bake_frame := -1
	var _bake_us := 0

	func _frame_key(sq: Squad, r: float, S: float) -> String:
		return "F%s%s%s@%s" % [sq.camp, DB.tier_color(sq.cid).to_html(false), str(r), str(S)]

	func _face_key(sq: Squad, r: float, S: float) -> String:
		return "f%s%s%s@%s%s" % [sq.camp, sq.cid, str(r), str(S), sq.tag if sq.tier <= 2 else ""]      # 바탕이 진영색이라 진영도 키에 (11/9)

	func _medal_tex(sq: Squad, r: float, S := 1.0) -> Array:
		var fid := Engine.get_process_frames()
		if fid != _bake_frame:
			_bake_frame = fid
			_bake_us = 0
		if _bake_us > BAKE_US and not (_medal_cache.has(_frame_key(sq, r, S)) and _medal_cache.has(_face_key(sq, r, S))):
			return []
		var t0 := Time.get_ticks_usec()
		var out := [_medal_frame(sq, r, S), _medal_face(sq, r, S)]
		_bake_us += Time.get_ticks_usec() - t0
		return out

	func _medal_frame(sq: Squad, r: float, S: float) -> Texture2D:
		var tcol: Color = DB.tier_color(sq.cid)
		var key := _frame_key(sq, r, S)
		if _medal_cache.has(key):
			return _medal_cache[key]
		var rp := r * S      # 얼굴 반지름 (화면 px) —— 아래 거리 · 두께는 모두 화면 px
		var n := int(ceil((r + 9.0) * S * 2.0))
		n += n % 2      # 가운데가 화면 픽셀 모서리에 오게 짝수
		var R := n / 2.0
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		img.fill(Color(0, 0, 0, 0))
		var ring: Color = TOK_TEAM[sq.camp]
		var c := Vector2(R, R)
		var tri := PackedVector2Array([c + Vector2(-5, -rp - 3 * S) * Vector2(S, 1), c + Vector2(5, -rp - 3 * S) * Vector2(S, 1), c + Vector2(0, -rp - 9 * S)]) if sq.camp == "A" else PackedVector2Array([c + Vector2(-5, rp + 3 * S) * Vector2(S, 1), c + Vector2(5, rp + 3 * S) * Vector2(S, 1), c + Vector2(0, rp + 9 * S)])
		var ty0 := minf(tri[0].y, tri[2].y) - 1.0
		var ty1 := maxf(tri[0].y, tri[2].y) + 1.0
		var ro := rp + 5.5 * S      # 가장 바깥(검은 테) 반지름
		for y in n:
			var dy := y + 0.5 - R
			var in_ty := y + 0.5 >= ty0 and y + 0.5 <= ty1
			if absf(dy) > ro and not in_ty:
				continue
			var hw := sqrt(maxf(ro * ro - dy * dy, 0.0))      # 이 줄에서 바깥 원이 차지하는 가로 반폭
			if in_ty:
				hw = maxf(hw, 5.0 * S + 1.0)
			var x0 := maxi(0, int(floor(R - hw)) - 1)
			var x1 := mini(n - 1, int(ceil(R + hw)) + 1)
			for x in range(x0, x1 + 1):
				var q := Vector2(x + 0.5, y + 0.5)
				var d := q.distance_to(c)
				var in_tri := in_ty and Geometry2D.is_point_in_polygon(q, tri)
				if d > ro and not in_tri:
					continue
				if d < rp - 1.0 and not in_tri:      # 얼굴이 덮는 안쪽 —— 비워 둔다
					continue
				var col := Color(0, 0, 0, 0)
				if d <= rp + 5.5 * S:
					col = Color(0, 0, 0, 0.7 * clampf(rp + 5.5 * S - d, 0, 1))
				if d <= rp + 4.5 * S:
					col = col.blend(Color(ring, clampf(rp + 4.5 * S - d, 0, 1)))
				if d <= rp + 1.7 * S:
					col = col.blend(Color(tcol, clampf(rp + 1.7 * S - d, 0, 1)))
				if d < rp + 0.5:      # 안쪽 가장자리 —— 얼굴과 부드럽게 이어지는 반 픽셀
					col.a *= clampf(d - (rp - 0.5), 0.0, 1.0)
				if in_tri:
					col = col.blend(ring)
				if col.a > 0.0:
					img.set_pixel(x, y, col)
		var t := ImageTexture.create_from_image(img)
		_medal_cache[key] = t
		return t

	## 둥근 얼굴 —— 장수 얼굴(없으면 병종 기호)을 원 모양으로. 크기 (2 · 올림(rp) + 2) 짝수, 가운데가 틀과 같은 자리
	func _medal_face(sq: Squad, r: float, S: float) -> Texture2D:
		var key := _face_key(sq, r, S)
		if _medal_cache.has(key):
			return _medal_cache[key]
		var rp := r * S
		var m := 2 * int(ceil(rp)) + 2
		var half := m / 2.0
		var k: String = sq.cid
		var ft := DB.face_tex(k)
		var tex: Texture2D = ft if ft else DB.portrait(k)
		var crop: Image = null
		if tex != null:
			var src: Image = tex.get_image()
			if src != null:
				if src.is_compressed():
					src.decompress()
				var face := Rect2(Vector2.ZERO, tex.get_size()) if ft else DB.portrait_face(k)
				var fr := Rect2i(face).intersection(Rect2i(Vector2i.ZERO, src.get_size()))
				if fr.size.x > 0 and fr.size.y > 0:
					crop = src.get_region(fr)
					crop.convert(Image.FORMAT_RGBA8)
					_shrink(crop, int(round(rp * 2.0)))
		var disc := Image.create(m, m, false, Image.FORMAT_RGBA8)
		if crop != null:
			disc.fill(TOK_BG[sq.camp])
			var o := Vector2i(int(round(half - crop.get_width() / 2.0)), int(round(half - crop.get_height() / 2.0)))
			disc.blend_rect(crop, Rect2i(Vector2i.ZERO, crop.get_size()), o)
		else:
			disc.fill(TOK_BG[sq.camp].lightened(0.08))
			if DB.ICON.get(sq.tag) != null:
				var ikey := "i%s@%s" % [sq.tag, str(rp)]      # 병종 기호는 같은 병종끼리 한 번만 줄이고 색을 입힌다
				if not _medal_cache.has(ikey):
					var ic0: Image = (DB.ICON[sq.tag] as Texture2D).get_image()
					if ic0.is_compressed():
						ic0.decompress()
					ic0.convert(Image.FORMAT_RGBA8)
					_shrink(ic0, int(round(rp * 1.1)))
					for iy in ic0.get_height():
						for ix in ic0.get_width():
							ic0.set_pixel(ix, iy, Color(DB.PAL.paper, ic0.get_pixel(ix, iy).a * 0.85))
					_medal_cache[ikey] = ic0
				var ic: Image = _medal_cache[ikey]
				disc.blend_rect(ic, Rect2i(Vector2i.ZERO, ic.get_size()), Vector2i(int(round(half - ic.get_width() / 2.0)), int(round(half - ic.get_height() / 2.0))))
		var out := Image.create(m, m, false, Image.FORMAT_RGBA8)
		out.fill(Color(0, 0, 0, 0))
		var _mm := _medal_mask(m, rp)
		out.blit_rect_mask(disc, _medal_mask(m, rp), Rect2i(0, 0, m, m), Vector2i.ZERO)
		var t := ImageTexture.create_from_image(out)
		_medal_cache[key] = t
		return t

	## 얼굴 원 모양 마스크 (반지름 rp + 0.5 안쪽만) —— 가장자리는 틀의 부드러운 구멍이 덮는다
	func _medal_mask(m: int, rp: float) -> Image:
		var key := "m%d_%s" % [m, str(rp)]
		if _medal_cache.has(key):
			return _medal_cache[key]
		var mk := Image.create(m, m, false, Image.FORMAT_RGBA8)
		mk.fill(Color(0, 0, 0, 0))
		var h := m / 2.0
		for y in m:
			for x in m:
				if Vector2(x + 0.5 - h, y + 0.5 - h).length() <= rp + 0.5:
					mk.set_pixel(x, y, Color(1, 1, 1, 1))
		_medal_cache[key] = mk
		return mk
	const TOK_TEAM := {"A": Color("#2f86ff"), "B": Color("#ff3b30")}
	## 타입2 메달 얼굴 반지름(논리 px) —— 등급마다: 병졸 11 · 일반 12.5 · 희귀 13.5 · 영웅 14.5 · 전설 16 · 기인 17.5 · 신화 19 (11/9 사용자)
	const TOK_R := {1: 11.0, 2: 11.0, 3: 12.5, 4: 13.5, 5: 14.5, 6: 16.0, 7: 17.5, 8: 19.0}
	## 메달 얼굴 뒤 바탕 —— 진영색을 어둡게 (11/9 사용자: 아군 · 적군 바탕색 구분). 그림이 비치는 초상 · 병종 기호 뒤에서도 피아가 보인다
	const TOK_BG := {"A": Color("#17315e"), "B": Color("#5a1713")}
	func _token(sq: Squad, p: Vector2, painted := false, layer := -1) -> void:
		if sq.state == "gone":
			return
		# layer (삽화 메달 묶어 그리기, 11/19) —— -1 한 번에 · 0 틀 · 1 얼굴 · 2 이름 바탕 · 3 이름 글씨 · 4 기호
		var a: float = sq.fade
		var r: float = TOK_R.get(clampi(sq.tier, 1, 8), 15.0)      # 11/9 사용자: 메달 크기가 등급을 따르지 않았다 (7등급 전까지 전부 15) —— 등급마다 한 단씩
		if painted:
			r = 10.0 if sq.tier >= 7 else 8.0
		# 11/6 사용자: 메달 피아식별 —— 바깥 굵은 진영 고리(아군 파랑 · 적 빨강, 채도 높게) + 안쪽 가는 등급 고리 + 검은 테
		var ring: Color = TOK_TEAM[sq.camp]
		if sq.hurt > 0.05:
			ring = ring.lerp(Color(1, 1, 1), sq.hurt * 0.6)
		# 11/6 목표(휴대폰 대군): 메달은 전투 시작 때 그림 한 장으로 구워 두고 매 프레임 한 번만 찍는다 (원 · 고리 · 얼굴 다각형 · 뿔을 매번 그리던 것이 프레임당 약 2ms)
		var S := _bake_s      # 11/9 화면 배율에 맞춰 굽고 1:1 로 찍는다 (위 _bake_s 설명. 배율이 바뀌었는지는 _draw_all 이 그리기마다 한 번 본다)
		# 11/15 성능: 메달마다 그리기마다 캐시 열쇠 글자(진영 · 등급색 · 크기 · 배율)를 두 번씩 만들었다 —— 부대마다 찾은 그림 두 장을 기억해 둔다
		var mts: Array
		var te = _tok_tex.get(sq.key)
		if te != null and te[0] == sq.cid and te[1] == r:
			mts = te[2]
		else:
			mts = _medal_tex(sq, r, S)
			if mts.size() == 2:
				_tok_tex[sq.key] = [sq.cid, r, mts]
		for mi in mts.size():      # 틀 → 얼굴 (둘 다 가운데가 p)
			if layer >= 0 and layer != mi:
				continue
			var mt: Texture2D = mts[mi]
			var msz := Vector2(mt.get_size()) / S      # 논리 크기 = 구운 화면 px ÷ 배율
			var mpos := ((p * S - Vector2(mt.get_size()) * 0.5).round()) / S      # 화면 픽셀 칸에 맞춘다 —— 반 픽셀 걸치면 또 번진다
			draw_texture_rect(mt, Rect2(mpos, msz), false, Color(1, 1, 1, a))
		if painted:
			if layer == 0 or layer == 1:
				return
			var name_: String = DB.person(sq.cid) if sq.tier > 2 else sq.row.name
			var w := DB.font_bold.get_string_size(name_, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 8.0
			var label := Rect2(p + Vector2(- w * 0.5, r + 3.0), Vector2(w, 13.0))
			if layer < 0 or layer == 2:
				draw_rect(label, Color(0.08, 0.08, 0.06, 0.82 * a))
				_painted_medals[sq.key] = {"at": p, "radius": r, "label": label}
			if layer < 0 or layer == 3:
				draw_string(DB.font_bold, label.position + Vector2(0, 10), name_, HORIZONTAL_ALIGNMENT_CENTER, w, 10, Color(0.98, 0.94, 0.81, a))
			if layer < 0 or layer == 4:
				_deck_badges(sq, p, r, a)
			return
		var ck := charge_k(sq.key)      # 11/7 기 모으는 중 —— 메달 바깥에 금빛 고리가 찬다 (위 HUD 고리와 같은 박자)
		if ck >= 0.0:
			draw_arc(p, r + 10.0, 0.0, TAU, 36, Color(0, 0, 0, 0.45 * a), 4.0)
			if ck > 0.0:
				draw_arc(p, r + 10.0, -PI / 2.0, -PI / 2.0 + TAU * ck, 36, Color("#ffd257", a), 2.5)
		if sq.hurt > 0.05:      # 맞을 때만 고리를 흰빛으로 덧그린다
			draw_arc(p, r + 2.6, 0, TAU, 24, Color(1, 1, 1, sq.hurt * 0.6 * a), 3.0)
		_guard_mark(p, r, sq, a)      # 11/9 적 갑옷 · 결계 표지
		_deck_badges(sq, p, r, a)
		if not sq.alive:
			draw_circle(p, r, Color(0, 0, 0, 0.6))
		# 병력 —— 5.3K 처럼
		var n: float = sq.troops
		var txt := ("%.1fK" % (n / 1000.0)) if n >= 1000 else str(roundi(n))
		var fb: Font = DB.font_bold
		var tw := fb.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 10
		var br := Rect2(p + Vector2(-tw / 2, r + (9 if sq.camp == "B" else 5)), Vector2(tw, 14))
		if _tok_sb == null:      # 11/6 메달마다 매 프레임 StyleBoxFlat 을 새로 만들었다 —— 하나를 고쳐 쓴다
			_tok_sb = StyleBoxFlat.new()
			_tok_sb.set_border_width_all(1)
			_tok_sb.set_corner_radius_all(3)
		_tok_sb.bg_color = Color(ring.darkened(0.62), 0.92 * a)      # 병력 띠도 진영색 바탕
		_tok_sb.border_color = Color(ring, 0.9 * a)
		draw_style_box(_tok_sb, br)
		draw_string(fb, br.position + Vector2(0, 11), txt, HORIZONTAL_ALIGNMENT_CENTER, tw, 10, Color(0.92, 0.95, 1.0, a))
		var since: float = view.clock - sq.act_t
		if since < CombatFx.ATTACK_HOLD and sq.alive:
			_act_icon(p + Vector2(r + 4, -r + 2), sq.act_kind, a)
		if shaky(sq):      # 11/11 사기 30 아래 —— 메달 위에 「동요」 딱지
			draw_shaky_tag(self, Rect2(p + Vector2(-13.0, -r - 11.0), Vector2(26.0, 11.0)), a)

	## 2D 전장 메달 자리 —— 가까이 붙은 메달끼리 살짝 밀어낸다 (11/6 점검: 근접전에서 메달이 겹쳐 얼굴 · 병력이 가려졌다).
	## 화면에만 적용, 최대 22px, 부드럽게 따라간다 (튀지 않게)
	var _tok_off := {}
	var _tok_want := {}    # 부대 key -> 비켜날 목표 거리 (세 프레임에 한 번 다시 푼다)
	var _tok_tick := 0
	var _painted_medals := {}
	const TOK_GAP := 38.0
	func _painted_size(sq: Squad) -> Vector2:
		var boss := bool(sq.row.get("boss", false))
		var cached: Array = _tok_name.get(sq.key, [])
		if cached.size() == 4 and cached[2] == sq.cid and cached[3] == boss:
			return Vector2(cached[1], 20.0)
		var nm: String = DB.person(sq.cid) if sq.tier > 2 else sq.row.name
		if boss:
			nm = "총대장 " + nm
		var w := maxf(PAINT_HP_WIDTH + 8.0, DB.font_bold.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, PAINT_NAME_FS).x + 6.0)
		_tok_name[sq.key] = [nm, w, sq.cid, boss]
		return Vector2(w, 20.0)

	func _flat_token_pos(tags: Array, painted: bool) -> Dictionary:
		if painted:
			var fixed := {}
			var painting = view.type2.painting if view.type2 != null else null
			var to_hud := get_global_transform_with_canvas().affine_inverse()
			for tag in tags:
				var sq: Squad = tag[1]
				var half := _painted_size(sq) * 0.5
				var p: Vector2
				if painting != null and painting.hero_feet.has(sq.key):
					var foot: Vector2 = painting.get_global_transform_with_canvas() * painting.hero_feet[sq.key]
					p = to_hud * foot + Vector2(0.0, half.y + 4.0)
				else:
					var at := sq.pos
					var form = painting.formations.get(sq.key) if painting != null else null
					if form != null:
						at = form.center
					var solo: bool = painting != null and painting._shows_hero(sq)
					if not solo:
						at.x -= (sq.hd0 + 12.0) * (1.0 if sq.camp == "A" else -1.0)
					p = view.field.to_screen(at, 0.0) + Vector2(0, half.y + 4.0 if solo else 5.0)
				fixed[sq.key] = p.clamp(Vector2(half.x + 3, 94 + half.y), size - Vector2(half.x + 3, half.y + 3))
				_tok_off[sq.key] = Vector2.ZERO
			return fixed
		# 11/15 성능: 메달 18개면 쌍 153 × 4바퀴를 사전(문자열 열쇠)으로 돌던 것을 배열로 (같은 계산 —— 그리기 한 번에 약 0.5ms 였다)
		var n := tags.size()
		var base := PackedVector2Array()
		base.resize(n)
		for i in n:
			var sq: Squad = tags[i][1]
			base[i] = view.field.to_screen(sq.pos, 0.0)
		# 11/19 프레임: 밀어내기(쌍 153 × 최대 4바퀴)는 세 프레임에 한 번만 다시 풀고, 사이 프레임은 지난 목표로 따라간다
		# (메달 밑자리는 매 프레임 부대를 따라가고, 비켜난 거리만 천천히 바뀐다). 한 바퀴에 밀린 쌍이 없으면 바로 끝낸다
		_tok_tick += 1
		var solve := _tok_tick % 3 == 0 or _tok_want.size() != n
		if solve:
			var want := base.duplicate()
			var gap2 := TOK_GAP * TOK_GAP
			for _it in 4:
				var pushed := false
				for i in n:
					var a := want[i]
					for j in range(i + 1, n):
						var d := want[j] - a
						if d.length_squared() >= gap2:
							continue
						var l := d.length()
						var dir := d / l if l > 0.01 else Vector2(1, 0).rotated(i * 1.3)
						var push := dir * (TOK_GAP - l) * 0.5
						a -= push
						want[j] += push
						pushed = true
					want[i] = a
				if not pushed:
					break
			_tok_want.clear()
			for i in n:
				_tok_want[(tags[i][1] as Squad).key] = (want[i] - base[i]).limit_length(22.0)
		var out := {}
		for i in n:
			var k: String = (tags[i][1] as Squad).key
			var off: Vector2 = _tok_want.get(k, Vector2.ZERO)
			var cur: Vector2 = (_tok_off.get(k, Vector2.ZERO) as Vector2).lerp(off, 0.15)
			_tok_off[k] = cur
			out[k] = base[i] + cur
		return out

	## 2D 전장에서 화면 위치 sp 에 있는 메달(부대) —— 그리는 자리(밀어낸 _tok_off 까지)와 같은 곳에서 고른다 (11/9 꾹 누르기 → 전투장수창).
	## 선택 반경은 메달 반지름 + MEDAL_PICK_PAD, 겹치면 더 가까운 쪽(같으면 화면 아래 = 위에 그려진 쪽). 빈 곳이면 null
	const MEDAL_PICK_PAD := 13.0
	func medal_at(sp: Vector2) -> Squad:
		var best: Squad = null
		var bd := INF
		var by := -INF
		for sq in view.field.order:
			if sq.state == "gone" or sq.fade < 0.2:
				continue
			var p: Vector2
			var radius := (15.0 if sq.tier < 7 else 17.0) + MEDAL_PICK_PAD
			if Type2View.painting_on():
				var marker: Dictionary = _painted_medals.get(sq.key, {})
				if marker.is_empty():
					continue
				p = marker.at
				radius = float(marker.radius) + 4.0
				if (marker.label as Rect2).has_point(sp):
					radius = maxf(radius, p.distance_to(sp) + 0.1)
			else:
				p = view.field.to_screen(sq.pos, 0.0) + (_tok_off.get(sq.key, Vector2.ZERO) as Vector2)
			var d := p.distance_to(sp)
			if d > radius:
				continue
			if d < bd - 0.5 or (absf(d - bd) <= 0.5 and p.y > by):
				bd = d
				by = p.y
				best = sq
		return best

	## 2D 전장 글씨 자리 —— 처음 뜰 때 이미 떠 있는 글씨와 겹치면 위로 한 칸씩 (정해진 뒤에는 그대로)
	func _settle_dy(f: Dictionary, p: Vector2, w: float, h: float) -> float:
		if f.has("dy"):
			return f.dy
		var dy := 0.0
		if f.get("deck", false):
			# 11/17 기여 알림 —— 위로만 밀면 밀집 교전에서 멀리 떠올라 엉뚱한 메달을 덮었다.
			# 제자리 · 위 · 아래를 번갈아 보며 덜 가리는 자리를 고른다 (다 막히면 가장 덜 겹치는 곳)
			var best := 1 << 30
			for o in [0.0, -1.0, 1.0, -2.0, 2.0, -3.0]:
				var n := _deck_overlaps(f, Rect2(p + Vector2(-w / 2, -h + o * h * 0.9), Vector2(w, h)))
				if n < best:
					best = n
					dy = o * h * 0.9
				if n == 0:
					break
			f.dy = dy
			return dy
		for _k in 5:
			var r := Rect2(p + Vector2(-w / 2, -h + dy), Vector2(w, h))
			var hit := false
			for o in floats:
				if not is_same(o, f) and o.has("rect") and (o.rect as Rect2).intersects(r):
					hit = true
					break
			if not hit:
				break
			dy -= h * 0.9
		f.dy = dy
		return dy

	## 기여 알림 자리 r 이 가리는 것 수 —— 다른 글씨 · 상태 딱지 · 메달과 이름표 (제자리는 자기 메달 바로 위라 자기 것과는 안 겹친다)
	func _deck_overlaps(f: Dictionary, r: Rect2) -> int:
		var n := 0
		for o in floats:
			if not is_same(o, f) and o.has("rect") and (o.rect as Rect2).intersects(r):
				n += 1
		for o in _badge_rects:
			if (o as Rect2).intersects(r):
				n += 1
		for mk in _painted_medals:
			var md: Dictionary = _painted_medals[mk]
			var mr := Rect2(md.at - Vector2.ONE * float(md.radius), Vector2.ONE * float(md.radius) * 2.0).merge(md.label)
			if mr.intersects(r):
				n += 1
		return n

	## 행동 아이콘 —— 주황 동그라미 위에 흰 그림
	func _act_icon(c: Vector2, kind: String, a: float) -> void:
		var bg: Color = {"melee": Color("#e0662f"), "shoot": Color("#d8a531"), "cast": Color("#8f63d1")}.get(kind, Color("#888"))
		draw_set_transform(c, 0.0, Vector2(0.72, 0.72))       # 이름표에 맞춰 작게
		c = Vector2.ZERO
		draw_circle(c, 8.5, Color(0, 0, 0, 0.6 * a))
		draw_circle(c, 7.5, Color(bg, a))
		var wc := Color(1, 1, 1, a)
		match kind:
			"melee":       # 엇갈린 두 칼
				draw_line(c + Vector2(-4.5, 4.5), c + Vector2(4.5, -4.5), wc, 1.8)
				draw_line(c + Vector2(4.5, 4.5), c + Vector2(-4.5, -4.5), wc, 1.8)
				draw_line(c + Vector2(-5.5, 1.5), c + Vector2(-1.5, 5.5), wc, 1.4)
				draw_line(c + Vector2(5.5, 1.5), c + Vector2(1.5, 5.5), wc, 1.4)
			"shoot":       # 활과 화살
				draw_arc(c + Vector2(-2.5, 0), 5.0, -1.2, 1.2, 8, wc, 1.5)
				draw_line(c + Vector2(-0.5, -4.7), c + Vector2(-0.5, 4.7), wc, 0.8)
				draw_line(c + Vector2(-3.0, 0), c + Vector2(5.0, 0), wc, 1.4)
				draw_line(c + Vector2(5.0, 0), c + Vector2(2.5, -2.0), wc, 1.4)
				draw_line(c + Vector2(5.0, 0), c + Vector2(2.5, 2.0), wc, 1.4)
			_:             # 별
				var pts := PackedVector2Array()
				for i in 10:
					var r := 5.0 if i % 2 == 0 else 2.2
					var t := -PI / 2 + i * PI / 5
					pts.append(c + Vector2(cos(t), sin(t)) * r)
				if _on_screen(c):
					draw_colored_polygon(pts, wc)
		draw_set_transform(Vector2.ZERO)

	func _draw_battle_story() -> void:
		if CALM or cut != null or not story.active(view.clock):
			return
		if _story_revision != story.revision:
			_story_revision = story.revision
			_story_caption = story.caption(view.field.squads)
			_story_width = DB.font_bold.get_string_size(_story_caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 18.0
		if _story_caption == "":
			return
		var color := Color("#efb15d") if story.current.kind == "fire" else (Color("#90d9b0") if story.current.kind == "heal" else Color("#d9caa0"))
		var width := minf(size.x - 24.0, _story_width)
		var box := Rect2(Vector2(12, size.y - 27.0), Vector2(width, 23))
		draw_rect(box, Color(0.07, 0.06, 0.04, 0.8))
		draw_rect(Rect2(box.position, Vector2(2, box.size.y)), color)
		draw_string(DB.font_bold, box.position + Vector2(9, 16), _story_caption, HORIZONTAL_ALIGNMENT_LEFT, width - 18.0, 12, color)

	func _draw_all() -> void:
		var painted := Type2View.painting_on()
		_painted_medals.clear()
		_badge_rects.clear()
		var fb := DB.font_body
		var fd := DB.font_display
		# 부대 머리표 —— 진영색 알약 이름표 + 병력 막대(+ 사기·고유기 가는 줄). 아래쪽(가까운) 부대부터 놓고,
		# 겹치면 한 번 비켜 보고 그래도 겹치면 이름을 빼고 막대만 남긴다.
		var tags := []
		for sq in view.field.order:
			if sq.state != "gone":
				var sp := _to_screen(sq.pos, 5.0)
				if sp.x > -9999 and view.field.label_alpha(sq.pos) > 0.02:
					tags.append([sp, sq])
		if view.field.flat != null:      # 11/6 내려다보는 지도: 화면 아래(가까운) 부대가 위에 오도록 —— 위에서부터 그린다
			tags.sort_custom(func(x, y): return x[0].y < y[0].y)
		else:
			tags.sort_custom(func(x, y): return x[0].y > y[0].y)
		var placed: Array[Rect2] = []
		var fbo: Font = DB.font_bold
		var tok_pos := {}
		var tq := Time.get_ticks_usec()
		_rank_emph()
		if view.field.flat != null:
			var S := _px_scale()
			if not is_equal_approx(S, _bake_s):
				_medal_cache.clear()
				_tok_tex.clear()
				_bake_s = S
		if _medal_layer != null and (not painted or tags.is_empty()):
			_medal_layer.visible = false
			if _badge_layer != null:
				_badge_layer.visible = false
		if _badge_layer != null:
			_badge_layer.hide()      # 전장 이름표 아래 버프·디버프 줄은 표시하지 않는다.
		if painted and not tags.is_empty():
			# 삽화 이름표 —— 장수 발밑 또는 부대 뒤. 그림은 바뀐 값만 다시 그린다.
			tok_pos = _flat_token_pos(tags, painted)
			# 터치와 기여 알림이 참조하는 이름표 영역.
			for t in tags:
				var sq: Squad = t[1]
				var p: Vector2 = tok_pos.get(sq.key, view.field.to_screen(sq.pos, 0.0))
				var plate := _painted_size(sq)
				_painted_medals[sq.key] = {"at": p, "radius": 0.0, "label": Rect2(p - plate * 0.5, plate)}
			var S := _bake_s
			var seen := {}
			if _medal_layer == null:
				_medal_layer = Control.new()
				_medal_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_medal_layer.show_behind_parent = true      # HUD 가 직접 그리는 것(글씨 · 컷인 · 띠)보다 아래 —— 예전에도 메달을 가장 먼저 그렸다
				_medal_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				_medal_layer.y_sort_enabled = true      # 11/22 사용자: 총대장이 맨 위로 떴다 —— z 를 올리지 않고 화면 y 로 (아래 = 앞). 총대장도 다른 메달과 같은 깊이
				add_child(_medal_layer)
			_medal_layer.visible = true
			for t in tags:
				var sq: Squad = t[1]
				if sq.state == "gone":
					continue
				var p: Vector2 = tok_pos.get(sq.key, view.field.to_screen(sq.pos, 0.0))
				var w := _painted_size(sq).x
				var nw: Array = _tok_name[sq.key]
				var selected := highlight_k(sq.key) > 0.0 or sq == view.field.follow
				var mo := -1
				var fill := -1.0
				if sq.alive:
					fill = roundf(troop_ratio(sq.troops, sq.max) * PAINT_HP_WIDTH * S) / S
					mo = clampi(roundi(sq.morale / 5.0), 0, roundi(Battle.MORALE_MAX / 5.0))
				var grid_key := Vector2(sq.max, S)
				if not _hp_grid_cache.has(grid_key):
					_hp_grid_cache[grid_key] = troop_grid(sq.max, S)
				# 이름표는 표시 값이 바뀔 때만 다시 그리고, 매 프레임에는 위치만 갱신한다.
				var node: MedalNode = _medal_nodes.get(sq.key)
				if node == null:
					node = MedalNode.new()
					node.mouse_filter = Control.MOUSE_FILTER_IGNORE
					_medal_layer.add_child(node)
					_medal_nodes[sq.key] = node
				var bz: bool = bool(sq.row.get("boss", false)) and sq.alive
				var guard := _guard_icon(sq)
				if node.guard != guard:
					node.guard = guard
					node.queue_redraw()
				if node.name_ != nw[0] or node.S != S or node.boss != bz or node.mo != mo or node.hp_fill != fill or node.hp_max != sq.max or node.camp != sq.camp:
					node.boss = bz
					node.hp_fill = fill
					node.hp_max = sq.max
					node.hp_grid = _hp_grid_cache[grid_key]
					node.mo = mo
					node.name_ = nw[0]
					node.w = w
					node.S = S
					node.camp = sq.camp
					node.queue_redraw()
				if node.selected != selected:
					node.selected = selected
					node.queue_redraw()
				var contributing: bool = story.pulse(sq.key, view.clock)
				if node.contributing != contributing:
					node.contributing = contributing
					node.queue_redraw()
				node.position = (p * S).round() / S      # 화면 픽셀 칸에 맞춘다
				var cvr := 0.0      # 11/22 매복 그늘 —— 숲 · 바위 띠를 지나는 우회 · 매복 부대는 메달도 그늘 속처럼 (화면 전용)
				if view.type2 != null and view.type2.painting != null and view.type2.painting.has_method("cover_of"):
					cvr = maxf(0.0, view.type2.painting.cover_of(sq))
				node.modulate = Color(1.0 - 0.35 * cvr, 1.0 - 0.3 * cvr, 1.0 - 0.25 * cvr, sq.fade * (1.0 - 0.5 * cvr))
				node.visible = true
				seen[sq.key] = true
			for k in _medal_nodes:
				if not seen.has(k):
					_medal_nodes[k].visible = false
			tags.clear()
		for t in tags:
			var p: Vector2 = t[0]
			var sq: Squad = t[1]
			if view.field.flat != null:
				if tok_pos.is_empty():
					tok_pos = _flat_token_pos(tags, painted)
				_token(sq, tok_pos.get(sq.key, view.field.to_screen(sq.pos, 0.0)), painted)
				continue
			var a: float = sq.fade * view.field.label_alpha(sq.pos)
			var myth: bool = sq.tier >= 8
			var art := true      # 11/3 모든 부대에 둥근 메달 —— 장수는 얼굴, 병졸은 병종 기호 (작게)
			var team: Color = War3D.TEAM[sq.camp]
			var nm: String = DB.person(sq.cid) if sq.tier > 2 else sq.row.name
			# 10/31 사용자: 이름표를 줄인다 —— 글씨 9 · 알약 높이 13 · 초상 16 (신화 19)
			var fs := 9
			var nw := fbo.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var w := clampf(nw + 16, 34, 58)
			var ps := _medal_d(sq) + 2.0      # 11/3 사용자: 등급마다 크기 · 테 · 빛 차등 (_medal_d · _medal)
			var r := Rect2(p - Vector2(w / 2, 17), Vector2(w, 22))
			# 10/31 사용자: 평소에는 작은 초상 + 병력 막대만. 이름 · 사기 · 게이지 · 상태는 따라가는(꾹 누른) 부대와 고유기가 찬 부대만
			var lvq := view.unit_live(sq.key)
			var detail: bool = sq == view.field.follow or (sq.tier >= 6 and lvq[1] > 0 and lvq[0] >= 100)
			if not detail:
				w = 30.0
				ps = _medal_d(sq)
				r = Rect2(p - Vector2(w / 2, 4), Vector2(w, 9))
			if art:
				r = Rect2(r.position - Vector2(ps + 3, 0), r.size + Vector2(ps + 3, 0))     # 초상 자리까지 겹침 판정
			var full := detail
			for i in (3 if detail else 0):
				var hit := false
				for q in placed:
					if q.intersects(r):
						hit = true
						break
				if not hit:
					break
				if i == 0:
					r.position.y -= 11
				else:
					full = false          # 비켜도 겹친다 —— 막대만
					r = Rect2(p - Vector2(w / 2, 3), Vector2(w, 7))
			placed.append(r)
			if art:
				r = Rect2(r.position + Vector2(ps + 3, 0), r.size - Vector2(ps + 3, 0))    # 이름표 · 막대는 초상 오른쪽에
			var bar_y := r.position.y + (15.0 if full else 0.0)
			if full:
				# 알약 이름표 —— 어두운 바탕, 왼쪽에 진영색 점, 등급색 이름
				var pill := Rect2(r.position.x, r.position.y, w, 13)
				var sb := StyleBoxFlat.new()
				sb.bg_color = Color(0.04, 0.05, 0.09, 0.72 * a)
				sb.border_color = Color(DB.tier_color(sq.cid), 0.8 * a) if sq.tier >= 5 else Color(team, 0.5 * a)
				sb.set_border_width_all(1)
				sb.set_corner_radius_all(7)
				draw_style_box(sb, pill)
				draw_circle(pill.position + Vector2(6, 6.5), 2.4, Color(team.lightened(0.25), a))
				var nc: Color = DB.tier_color(sq.cid).lightened(0.35) if sq.tier >= 3 else Color(0.92, 0.9, 0.85)
				draw_string(fbo, pill.position + Vector2(10, 10), nm, HORIZONTAL_ALIGNMENT_CENTER, w - 13, fs, Color(nc, a))
				# 지금 하는 일 —— 친 뒤 잠깐 이름표 오른쪽 끝에 칼(근접) · 활(사격) · 별(책략)
				var since: float = view.clock - sq.act_t
				if since < CombatFx.ATTACK_HOLD and sq.alive:
					_act_icon(pill.position + Vector2(w + 7, 6.5), sq.act_kind, a * (1.0 - since / CombatFx.ATTACK_HOLD * 0.6))
			# 11/4 저녁 사용자: 전장에는 메달 초상만 —— 병력 · 사기 · 고유기 막대는 뜻이 불분명해 그리지 않는다 (아래 장수 칸에 있다).
			# br 은 행동 아이콘 · 상태 배지 자리 기준으로만 쓴다
			var br := Rect2(r.position.x + 3, bar_y, w - 6, 3)
			if not full and sq.alive and view.clock - sq.act_t < CombatFx.ATTACK_HOLD:
				_act_icon(Vector2(br.position.x + 6, br.position.y + 1.5), sq.act_kind, a * (1.0 - (view.clock - sq.act_t) / CombatFx.ATTACK_HOLD * 0.6))
			var x := br.position.x + (br.size.x + 5 if full else 14.0)
			# 상태 —— 색 동그라미에 첫 글자 (방 · 감 · 화 …)
			for st in (sq.statuses.slice(0, 2) if full else []):          # 상태는 둘까지만, 자세히 볼 때만 (10/31)
				var sd: Dictionary = DB.D.STATUS[st]
				var sc := Vector2(x + 4, br.position.y + 2)
				draw_circle(sc, 4.5, Color(0, 0, 0, 0.7 * a))
				draw_circle(sc, 3.8, Color(sd.c, a))
				draw_string(DB.font_bold, sc + Vector2(-5, 2.6), sd.n.left(1), HORIZONTAL_ALIGNMENT_CENTER, 10, 6, Color(0.08, 0.06, 0.04, a))
				x += 9
			# 초상 —— 이름표 왼쪽. 테두리는 등급색 (신화는 조금 크게)
			if art and a > 0.5:
				var pr := Rect2(r.position + Vector2(-ps - 3, (11.0 if full else 1.5) - ps * 0.5), Vector2(ps, ps))
				var pc := pr.get_center()
				_medal(pc, ps * 0.5, sq, a, lvq[1] > 0 and lvq[0] >= 100)
				_deck_badges(sq, pc, ps * 0.5, a)
				if bool(sq.row.get("boss", false)) and sq.alive:
					draw_crown(self, pc + Vector2(0, - ps * 0.5 - 7.0), a, 1.5)
				if not sq.alive:
					draw_circle(pc, ps * 0.5, Color(0, 0, 0, 0.6))
				elif shaky(sq):      # 11/11 사기 30 아래 —— 메달 아래에 「동요」 딱지
					draw_shaky_tag(self, Rect2(pc + Vector2(-13.0, ps * 0.5 - 3.0), Vector2(26.0, 11.0)), a)
		tq = view.field.pt("머리표·메달", tq)
		# 떠오르는 글씨
		_float_top = 62.0 if decisive_on else 58.0      # 11/20 폴리싱: 위 띠(병력 · 사기 · 시계, 결전 띠가 있으면 그 아래) 밑에서 멈춘다 —— 위쪽 부대의 숫자 · 외침이 띠 글씨 뒤로 겹쳐 들어갔다
		_number_rects.clear()
		if _announcement_rect.has_area():
			_number_rects.append(_announcement_rect.grow(3.0))
		var keep := []
		for f in floats:
			var life := 1.6 if f.get("crit", false) else 1.3
			var age: float = view.clock - f.t0
			if age >= life:
				continue
			keep.append(f)
			if painted and f.get("num", false):
				var visible_life := 1.1 if f.get("crit", false) else 0.9
				if age >= visible_life:
					f.erase("rect")
					continue
				life = visible_life
			var u := age / life
			var col: Color = f.col
			col.a = 1.0 - maxf(0, u - 0.55) / 0.45
			if f.get("num", false):
				_draw_number(f, u, col)
				continue
			if painted and f.get("deck", false):
				continue # 기여는 아래 고정 띠에서 대표 연계 하나로 보여준다.
			var p := _to_screen(f.p, 6.5) + Vector2(0, -20 - f.n * 16 - u * 26)
			if view.field.flat != null:      # 2D 전장 —— 메달 밀어낸 만큼 따라가고, 겹치면 위로
				if not painted:
					p += _tok_off.get(f.key, Vector2.ZERO)
				var tw: float = fd.get_string_size(f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, f.fs).x + 6.0
				p.y += _settle_dy(f, p + Vector2(0, u * 26), tw, f.fs * 1.2)
				p.y = maxf(p.y, _float_top + f.fs)
				f.rect = Rect2(p + Vector2(-tw / 2, -f.fs * 1.2), Vector2(tw, f.fs * 1.2))
			draw_string_outline(fd, p - Vector2(80, -2), f.text, HORIZONTAL_ALIGNMENT_CENTER, 160, f.fs, 10, Color(0, 0, 0, col.a * 0.35))
			draw_string_outline(fd, p - Vector2(80, 0), f.text, HORIZONTAL_ALIGNMENT_CENTER, 160, f.fs, 6, Color(0, 0, 0, col.a))
			draw_string(fd, p - Vector2(80, 0), f.text, HORIZONTAL_ALIGNMENT_CENTER, 160, f.fs, col)
		floats = keep
		if painted:
			_draw_battle_story()
		_draw_showdown()
		_draw_feed()
		_draw_skill_banners()
		_draw_fins()
		tq = view.field.pt("머리표·글씨", tq)
		if _flash_t < 0.35:
			var fa := (1.0 - _flash_t / 0.35)
			draw_rect(Rect2(Vector2.ZERO, size), Color(_flash.lerp(Color.WHITE, 0.55 * _flash_k), 0.55 * fa * fa * _flash_k))
		if Settings.perf_hud:      # 11/6 휴대폰 실측용 성능 표시
			var men := 0
			for q in view.field.order:
				men += q.soldiers.size()
			var t2 = view.field.flat
			var figs: int = (int(t2.drawn_figs) * (1 if t2.gpu_count > 0 or Type2View.painting_on() else Type2View.PACK) + int(t2.gpu_count)) if t2 != null and t2.get("drawn_figs") != null else men
			var lv: int = int(t2.load_lv) if t2 != null and t2.get("load_lv") != null else 0
			var pt := "fps %d · 계산 %d · 보이는 %d · 조절 %d" % [Engine.get_frames_per_second(), men, figs, lv]
			draw_string_outline(DB.font_bold, Vector2(8, 66), pt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.9))
			draw_string(DB.font_bold, Vector2(8, 66), pt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("#9fe8b8"))
		if cut == null:      # 11/20 폴리싱 2차: 고유기 · 인연 컷인이 떠 있는 동안은 위 띠(병력 · 사기 · 시계 · 결전 띠)를 그리지 않는다 —— 어두운 막 아래로 비쳐 인연 이름 · 초상과 겹쳤다. 컷인이 걷히면 바로 돌아온다
			# 위쪽 —— 세력 균형(병력) · 아래에 진영별 사기 게이지 + 가운데 시계 · 결전 띠
			var tA := 0.0
			var tB := 0.0
			var mA := 0.0      # 사기 × 병력 합 (병력 가중 평균용) —— 11/11 사용자: 사기가 작게만 보여 갑작스런 패주를 알 수 없었다
			var mB := 0.0
			var nA := 0
			var nB := 0
			var shA := 0
			var shB := 0
			for sq in view.field.order:
				if sq.alive:
					var mq: float = clampf(sq.morale, 0.0, ARMY_MORALE_MAX) * sq.troops      # 11/19 사용자: 전군 사기 상한 100 → 200 · 12/2 → 150
					var sh := 1 if sq.morale < SHAKY_MORALE else 0
					if sq.camp == "A":
						tA += sq.troops
						mA += mq
						nA += 1
						shA += sh
					else:
						tB += sq.troops
						mB += mq
						nB += 1
						shB += sh
			var bw := clampf(size.x - 190, 120, 420)
			var bx := (size.x - bw) / 2
			# 12/2 막대는 승률 (병력 × 사기 어림, BattleView.win_prob) —— 병력 글은 양옆 그대로
			_wp_show = lerpf(_wp_show, view.win_prob(), 0.08)
			var ratio := _wp_show
			draw_rect(Rect2(bx - 2, 12, bw + 4, 12), Color(0, 0, 0, 0.55))
			draw_rect(Rect2(bx, 14, bw * ratio, 8), War3D.TEAM.A)
			draw_rect(Rect2(bx + bw * ratio, 14, bw * (1 - ratio), 8), War3D.TEAM.B)
			_text(fb, Vector2(bx + 4, 22), "%d%%" % roundi(ratio * 100.0), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
			_text(fb, Vector2(bx, 22), "%d%%" % (100 - roundi(ratio * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, bw - 4, 10, Color.WHITE)
			_text(fb, Vector2(bx - 98, 23), "아군 " + Battle.num(tA), HORIZONTAL_ALIGNMENT_RIGHT, 92, 13, Color("#a9c8f0"))
			_text(fb, Vector2(bx + bw + 6, 23), Battle.num(tB) + " 적", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#f0aaa2"))
			# 진영 사기 = 살아 있는 부대 사기(0~150 으로 자름)의 병력 가중 평균. 가운데 시계 양옆에 한 줄씩
			var gh := 14.0
			var gy := 27.0
			var gw := maxf(40.0, bw * 0.5 - 34.0)
			var mAv := mA / tA if tA > 0.0 else 0.0
			var mBv := mB / tB if tB > 0.0 else 0.0
			_morale_gauge(Rect2(bx, gy, gw, gh), mAv, shA, nA, true)
			_morale_gauge(Rect2(bx + bw - gw, gy, gw, gh), mBv, shB, nB, false)
			# 11/20 폴리싱: 「사기」 머리말은 게이지 밖, 병력 글("아군 72,965") 바로 아래 같은 색으로 —— 게이지 안에 두면 "사기 100 (+20)" 이
			# 세로 화면 폭(게이지 71)에 안 들어가 100 을 넘은 쪽만 머리말이 떨어졌다 (한쪽 "사기 100" · 다른 쪽 "100 (+20)")
			_text(fb, Vector2(bx - 98, gy + 11.5), "사기", HORIZONTAL_ALIGNMENT_RIGHT, 92, UI.FS_CAP, Color("#a9c8f0"))
			_text(fb, Vector2(bx + bw + 6, gy + 11.5), "사기", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FS_CAP, Color("#f0aaa2"))
			_text(DB.title_font(16), Vector2(bx + gw, gy + 13), view.clock_text(), HORIZONTAL_ALIGNMENT_CENTER, bw - gw * 2, 16, DB.PAL.paper)
			if not decisive_on:      # 12/2 남은 부대 수 —— 몇 대 몇인지 한눈에
				var cx := bx + bw * 0.5
				_text(fb, Vector2(cx - 40, gy + gh + 12), str(nA), HORIZONTAL_ALIGNMENT_RIGHT, 32, 13, Color("#a9c8f0"))
				_text(fb, Vector2(cx - 8, gy + gh + 12), ":", HORIZONTAL_ALIGNMENT_CENTER, 16, 13, DB.PAL.paper)
				_text(fb, Vector2(cx + 8, gy + gh + 12), str(nB), HORIZONTAL_ALIGNMENT_LEFT, 32, 13, Color("#f0aaa2"))
			if decisive_on and not view.finished:
				_draw_decisive(bx + bw * 0.5, 45.0)
		if view.speed == 0.0:
			_text(fd, Vector2(0, size.y / 2), "일 시 정 지", HORIZONTAL_ALIGNMENT_CENTER, size.x, 26, DB.PAL.bamboo)
		if _announcement_rect.has_area():
			var aa: float = clampf(ann.t / 0.15, 0, 1) * clampf((1.8 - ann.t) / 0.4, 0, 1)
			var ac: Color = ann.col
			var afs: int = ann.fs
			var ay := _announcement_rect.position.y + afs + 1.0
			_plate(_announcement_rect, aa)
			_text(DB.font_display, Vector2(0, ay), ann.text, HORIZONTAL_ALIGNMENT_CENTER, size.x, afs, Color(ac, aa))
		if mrout != null and cut == null:
			_draw_morale_rout()
		tq = view.field.pt("머리표·위띠", tq)

	## 맨 위층 —— 고유기 컷인 · 결과 낙관. 11/16 사용자 "전투 때 ZOrder 안 맞는 것 (고유기 초상화와 메달)":
	## 컷인을 _draw_all 안에서 그려, 그 뒤에 그리는 격파 메달 · 덱 연쇄 띠 · 기 모으기 줄(메달 · 고리) · 위험 신호가 초상 위로 올라왔다 —— HUD 의 다른 것을 모두 그린 뒤에 그린다
	func _draw_top() -> void:
		var fb := DB.font_body
		var fd := DB.font_display
		var tq := Time.get_ticks_usec()
		if cut:
			_draw_cut()
			tq = view.field.pt("머리표·컷인", tq)
		# 결과 낙관
		if stamp_info:
			var u := clampf(stamp_t / 0.25, 0, 1)
			var sc := lerpf(2.0, 1.0, ease(u, 0.4))
			var c := size / 2 + Vector2(0, -30)
			draw_set_transform(c, deg_to_rad(-6), Vector2.ONE * sc)
			var box := Rect2(Vector2(-90, -62), Vector2(180, 124))
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.05, 0.06, 0.1, 0.75 * u)
			sb.border_color = Color(stamp_info.col, u)
			sb.set_border_width_all(5)
			sb.set_corner_radius_all(14)
			draw_style_box(sb, box)
			draw_string(fd, Vector2(-90, 18), stamp_info.text, HORIZONTAL_ALIGNMENT_CENTER, 180, 50, Color(stamp_info.col.lightened(0.25), u))
			draw_set_transform(Vector2.ZERO)
			var y := c.y + 92
			for line in stamp_info.sub.split("\n"):
				_text(fb, Vector2(0, y), line, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(DB.PAL.paper, u))
				y += 22
			_draw_wp_graph(y)

	var _float_top := 44.0      # 떠오르는 글 · 숫자가 올라갈 수 있는 맨 위 (위 띠 아래 —— _draw_all 이 매 프레임 정한다)
	var _announcement_rect := Rect2()
	var _number_rects: Array[Rect2] = []

	func _place_damage_number(rect: Rect2, previous_offset: Vector2) -> Rect2:
		var best := rect
		var least_overlap := INF
		# Try the last placement first so numbers keep drifting instead of switching lanes.
		var dx := rect.size.x * 0.65 + 3.0
		var dy := rect.size.y + 3.0
		var offsets := [previous_offset, Vector2.ZERO, Vector2(-dx, 0), Vector2(dx, 0),
			Vector2(0, -dy), Vector2(0, dy), Vector2(-dx, -dy), Vector2(dx, -dy),
			Vector2(-dx, dy), Vector2(dx, dy), Vector2(0, -2.0 * dy), Vector2(0, 2.0 * dy)]
		for offset: Vector2 in offsets:
			var candidate := Rect2(rect.position + offset, rect.size)
			candidate.position.x = clampf(candidate.position.x, 0.0, maxf(0.0, size.x - rect.size.x))
			candidate.position.y = maxf(_float_top, candidate.position.y)
			var overlap := 0.0
			for occupied in _number_rects:
				overlap += candidate.intersection(occupied).get_area()
			if overlap < least_overlap:
				least_overlap = overlap
				best = candidate
			if overlap == 0.0:
				break
		_number_rects.append(best.grow(2.0))
		return best

	func _measure_announcement() -> Rect2:
		if ann == null or cut != null:
			return Rect2()
		if ann.get("layout_width", -1.0) != size.x:
			var fs := 20
			var w := DB.font_display.get_string_size(ann.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			while fs > 12 and w > size.x - 40.0:
				fs -= 1
				w = DB.font_display.get_string_size(ann.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			ann["fs"] = fs
			ann["w"] = w
			ann["layout_width"] = size.x
		var ay := 84.0 + 46.0 * _charge_rows + 32.0 * _join_rows
		return Rect2((size.x - float(ann.w)) * 0.5 - 12.0, ay - float(ann.fs) - 1.0, float(ann.w) + 24.0, float(ann.fs) + 10.0)

	func _draw_number(f: Dictionary, u: float, col: Color) -> void:
		var base := _to_screen(f.p, 4.0)
		if base.x < -9999:
			return
		var flat: bool = view.field.flat != null
		if flat:      # 11/6 타입2 · 점묘: 숫자가 초상 메달을 덮었다 —— 메달 위로 띄우고 조금 크게
			base = view.field.to_screen(f.p, 0.0) + (_tok_off.get(f.key, Vector2.ZERO) as Vector2) + Vector2(0, -24)
		var fd := DB.font_display
		var crit: bool = f.crit
		var painted := Type2View.painting_on() and flat
		if f.get("minor", false):
			col.a *= 0.7
		var t: float = view.clock - f.t0
		var p := base + Vector2(f.jx * (0.6 if flat else 1.0), -f.n * (19 if flat else 16) - ease(u, 0.5) * (34 if crit else 24))
		var sc := 1.18 if flat else 1.0
		var pop_time: float = t if crit else view.clock - f.pop
		var peak := (1.25 if crit else 1.10) if painted else (1.9 if crit else 1.35)
		sc *= lerpf(peak, 1.0, ease(clampf(pop_time / (0.14 if crit else 0.12), 0, 1), 0.4))
		if crit and not painted:
			p += Vector2(randf_range(-2, 2), randf_range(-2, 2)) * clampf(1.0 - t / 0.25, 0, 1)
		var nf: Font = fd if crit else DB.font_bold
		var guard: Texture2D
		match f.get("guard_kind", ""):
			"phys": guard = GUARD_ARMOR
			"int": guard = GUARD_WARD
		var glyph_w := nf.get_string_size(f.text, HORIZONTAL_ALIGNMENT_LEFT, -1, f.fs).x
		var icon_size := 12.0
		var icon_space := icon_size + 3.0 if guard != null else 0.0
		if flat:
			var tw: float = (glyph_w + icon_space + 7.0) * sc
			var th: float = (nf.get_ascent(f.fs) + 4.0) * sc
			var p0 := base + Vector2(f.jx * 0.6, -f.n * 19)
			if not painted:
				p.y += _settle_dy(f, p0, tw, th)
			p.x = clampf(p.x, tw * 0.5, maxf(tw * 0.5, size.x - tw * 0.5))
			p.y = maxf(p.y, _float_top + th + (16.0 if crit and not CALM else 0.0))
			var rect := Rect2(p + Vector2(-tw / 2, -th), Vector2(tw, th + (nf.get_descent(f.fs) + 4.0) * sc))
			if painted:
				var placed := _place_damage_number(rect, f.get("number_offset", Vector2.ZERO))
				f.number_offset = placed.position - rect.position
				p += f.number_offset
				rect = placed
			elif _announcement_rect.has_area() and rect.intersects(_announcement_rect.grow(3.0)):
				var offset := _announcement_rect.end.y + 3.0 - rect.position.y
				p.y += offset
				rect.position.y += offset
			f.rect = rect
		draw_set_transform(p, 0, Vector2.ONE * sc)
		var w := 160.0
		var text_x := (icon_space - w) * 0.5
		draw_string_outline(nf, Vector2(text_x, 2), f.text, HORIZONTAL_ALIGNMENT_CENTER, w, f.fs, 12 if crit else 10, Color(0, 0, 0, col.a * 0.35))
		draw_string_outline(nf, Vector2(text_x, 0), f.text, HORIZONTAL_ALIGNMENT_CENTER, w, f.fs, 7 if crit else 6, Color(0.03, 0.02, 0.01, col.a))
		draw_string(nf, Vector2(text_x, 0), f.text, HORIZONTAL_ALIGNMENT_CENTER, w, f.fs, col)
		if guard != null:
			draw_texture_rect(guard, Rect2(Vector2(-(glyph_w + icon_space) * 0.5, -icon_size + 1.0), Vector2.ONE * icon_size), false, Color(1, 1, 1, col.a))
		if crit and not CALM:      # 12/2 정리 —— 「치명타!」 글은 접는다 (노란 큰 숫자 · 쾅 찍힘으로 충분)
			var lc := Color(1, 0.95, 0.8, col.a)
			draw_string_outline(DB.font_bold, Vector2(-w / 2, -f.fs - 2), "치명타!", HORIZONTAL_ALIGNMENT_CENTER, w, 12, 5, Color(0.35, 0.03, 0, col.a))
			draw_string(DB.font_bold, Vector2(-w / 2, -f.fs - 2), "치명타!", HORIZONTAL_ALIGNMENT_CENTER, w, 12, lc)
		draw_set_transform(Vector2.ZERO)

	## 고유기 컷인 —— 어두워진 화면, 비스듬한 먹띠, 미끄러져 들어오는 초상, 도장처럼 박히는 기술명, 외침
	func _draw_cut() -> void:
		if cut.has("clash"):
			_draw_clash()
			return
		var t: float = cut.t
		var fade := clampf(t / 0.12, 0, 1) * clampf((CUT_T - t) / 0.25, 0, 1)
		if fade <= 0.01:
			return
		var foe: bool = cut.camp == "B"
		var col: Color = cut.col
		var accent: Color = Color("#c8463c") if foe else DB.PAL.gold
		var sz := size
		var tall := sz.x < sz.y
		# 어둡게 + 가장자리 비네트
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.7 * fade))      # 11/16 0.5 → 0.7 —— 뒤의 전장 메달 · 병력 알약이 컷인과 같은 층처럼 또렷이 비쳤다
		for i in 6:
			var a := 0.08 * fade * (6 - i) / 6.0
			draw_rect(Rect2(Vector2.ZERO, sz).grow(-i * 22.0), Color(0, 0, 0, a), false, 22.0)
		# 집중선 —— 화면 가운데로 모이는 가는 선
		var c := sz / 2
		var by := c.y + (sz.y * 0.12 if tall else 0.0)     # 먹띠 가운데 높이
		# 11/11 인연 합동 —— 터지기 직전 셋이 함께 앞으로 슉 (띠 가운데를 기준으로 커지며 다가선다 · 집중선도 짙어진다)
		var mates: Array = cut.get("mates", [])
		var yeon: bool = not mates.is_empty() and str(cut.get("inyeon", "")) != ""
		var surge := ease(clampf((t - YEON_SURGE_AT) / YEON_SURGE_DUR, 0.0, 1.0), 2.2) if yeon else 0.0
		var zc := Vector2(sz.x / 2.0, by)
		var zm := 1.0 + YEON_SURGE_ZOOM * surge
		var r := RandomNumberGenerator.new()
		r.seed = int(t * 20.0)
		for i in 46:
			var ang := r.randf() * TAU
			var dir := Vector2.from_angle(ang)
			var a0 := sz.length() * 0.6
			var a1 := r.randf_range(0.28, 0.42) * sz.length()
			draw_line(c + dir * a0, c + dir * a1, Color(1, 1, 1, (0.13 + 0.16 * surge) * fade), r.randf_range(1.0, 3.0))
		# 먹띠 —— 비스듬히 화면을 가로지른다
		var band_h := 170.0
		var slide := ease(clampf(t / 0.22, 0, 1), 0.3)
		var sx := (1.0 - slide) * (sz.x if foe else -sz.x)
		var tilt := -0.12 if not foe else 0.12
		var poly := PackedVector2Array()
		for p in _brush:
			poly.append(Vector2(sx + p.x * (sz.x + 200) - 100, by - band_h / 2 + p.y * band_h + (p.x - 0.5) * sz.x * tilt))
		for i in range(_brush.size() - 1, -1, -1):
			var p: Vector2 = _brush[i]
			poly.append(Vector2(sx + p.x * (sz.x + 200) - 100, by + band_h / 2 - p.y * band_h * 0.7 + (p.x - 0.5) * sz.x * tilt))
		draw_colored_polygon(poly, Color(0.06, 0.05, 0.07, 0.92 * fade))
		draw_polyline(poly.slice(0, _brush.size()), Color(accent, 0.9 * fade), 3.0)
		# 초상 —— 띠보다 크게, 옆에서 미끄러져 들어온다
		var ph := minf(sz.y * (0.42 if tall else 0.66), 460.0) if DB.ult_art(cut.k) else minf(sz.y * (0.36 if tall else 0.62), 400.0)
		var pw := ph * 0.78
		var pin := ease(clampf((t - 0.05) / 0.25, 0, 1), 0.25)
		var px: float
		var pr: Rect2
		if tall:
			px = lerpf(-pw - 40, (sz.x - pw) / 2, pin) if not foe else lerpf(sz.x + 40, (sz.x - pw) / 2, pin)
			pr = Rect2(px, by - band_h / 2 - ph + 24, pw, ph)
		else:
			px = lerpf(-pw - 40, sz.x * 0.14, pin) if not foe else lerpf(sz.x + 40, sz.x * 0.86 - pw, pin)
			pr = Rect2(px, c.y - ph * 0.55, pw, ph)
		# 11/11 인연 합동 —— 대표 다음에 짝 A(왼쪽) · B(오른쪽)가 바깥에서 샥 날아들어 대표 양옆에 선다 (_pop_rect: TRANS_BACK 으로 살짝 넘쳤다 돌아옴 · 크기 팝 ·
		# 잔상 · 속도선 · 착지 번쩍/흔들림). 말풍선은 대표 초상 위에 겹치지 않게 맨 뒤에 그린다
		var prd := _zoom_rect(pr, zc, zm)
		var mord := [2, 0, 1] if mates.size() >= 3 else range(mini(mates.size(), 2))      # 11/12 셋째 짝은 맨 뒤에
		for i: int in mord:
			var lt: float = t - (YEON_POP_AT + YEON_POP_STAGGER * i)
			if lt <= 0.0:
				continue
			var left := i != 1
			var mend := _mate_end(pr, ph, i, mates.size())
			var mc: Color = DB.tier_color(mates[i].k)
			_pop_trail(mend, left, lt, mc, fade)
			var mr := _zoom_rect(_pop_rect(mend, left, lt), zc, zm)
			draw_rect(mr.grow(6), Color(mc, 0.35 * fade))
			draw_rect(mr.grow(2), Color(0, 0, 0, 0.9 * fade))
			Art.draw_portrait(self, mr, mates[i].k, t, "ult")
			var nstrip := Rect2(mr.position.x, (mr.position.y if i >= 2 else mr.end.y - 26.0), mr.size.x, 26.0)      # 셋째 짝은 이름 띠를 위에 (아랫단이 첫 짝에 가린다)
			draw_rect(nstrip, Color(0, 0, 0, 0.72 * fade))
			var vis_w := mr.size.x * (0.9 if i >= 2 else 0.6)      # 대표 초상에 가려지지 않는 쪽 폭 안에서 이름 (세력 · 별칭은 빼고 인물 이름)
			var nx := nstrip.position.x if left else nstrip.end.x - vis_w
			draw_string(DB.font_bold, Vector2(nx, nstrip.position.y + 19), str(mates[i].who).split(" ")[-1], HORIZONTAL_ALIGNMENT_CENTER, vis_w, 16, Color(1, 0.95, 0.85, fade))
			if fade < 1.0:
				draw_rect(mr, Color(0, 0, 0, (1.0 - fade) * 0.7))
			draw_rect(mr, Color(Color("#ffd257"), fade), false, 2.0)
			_pop_land_fx(mr, lt, fade)
		if pin > 0.02:
			draw_rect(prd.grow(8), Color(col, 0.35 * fade))
			draw_rect(prd.grow(3), Color(0, 0, 0, 0.9 * fade))
		if pin > 0.02:
			Art.draw_portrait(self, prd, cut.k, t, "ult")      # 고유기 컷인 —— 고유기용 (그 카드 등급의 그림, 없으면 얼굴)
			if fade < 1.0:
				draw_rect(prd, Color(0, 0, 0, (1.0 - fade) * 0.7))
			draw_rect(prd, Color(col, fade), false, 3.0)
		if yeon:      # 투게더 멘트 —— 짝의 머리 위, 대표 초상 옆 빈자리에 (왼쪽 짝은 대표 왼쪽 · 오른쪽 짝은 대표 오른쪽)
			for i in mini(mates.size(), 3):
				var lt: float = t - (YEON_POP_AT + YEON_POP_STAGGER * i)
				if lt <= 0.0:
					continue
				var left := i != 1
				var mr := _zoom_rect(_pop_rect(_mate_end(pr, ph, i, mates.size()), left, lt), zc, zm)
				var vc := (mr.position.x + prd.position.x) / 2.0 if left else (prd.end.x + mr.end.x) / 2.0
				_draw_say(str(mates[i].get("line", "")), Vector2(vc, mr.position.y + 2.0), true,
					8.0 if left else prd.end.x + 4.0, prd.position.x - 4.0 if left else sz.x - 8.0, lt, fade, int(mates[i].get("tone", 0)))
		if not mates.is_empty() and str(cut.get("inyeon", "")) != "":
			var it := clampf((t - 0.34) / 0.16, 0, 1)
			if it > 0.0:
				var lab := "인연 『%s』" % cut.inyeon
				var lw := sz.x * 0.9
				var lfs := 34
				while lfs > 20 and DB.font_display.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x > lw:
					lfs -= 2
				var ly := (pr.position.y - 8.0 - (34.0 if cut.crisis else 0.0)) if tall else (by - band_h / 2.0 - 30.0)
				ly = maxf(ly, lfs + 4.0)      # 11/20 폴리싱: 배수진 인연 컷인(세로)에서 이름이 화면 위로 나가 윗부분이 잘렸다
				var lsc := lerpf(1.7, 1.0, ease(it, 0.35))
				draw_set_transform(Vector2(sz.x / 2.0, ly), tilt * 0.3, Vector2.ONE * lsc)
				draw_string_outline(DB.font_display, Vector2(-lw / 2.0, 0), lab, HORIZONTAL_ALIGNMENT_CENTER, lw, lfs, 12, Color(0, 0, 0, fade))
				draw_string(DB.font_display, Vector2(-lw / 2.0, 0), lab, HORIZONTAL_ALIGNMENT_CENTER, lw, lfs, Color(Color("#ffd98a"), fade * it))
				draw_set_transform(Vector2.ZERO)
		# 기술명 —— 크게 찍혔다가 자리를 잡는다
		var fd := DB.font_display
		var nt := clampf((t - 0.22) / 0.16, 0, 1)
		if nt > 0:
			var sc := lerpf(1.9, 1.0, ease(nt, 0.35))
			var shake := Vector2(randf_range(-3, 3), randf_range(-3, 3)) * (1.0 - nt)
			var tx := sz.x * 0.04 if tall else (sz.x * 0.36 if not foe else sz.x * 0.08)
			var tw := sz.x * (0.92 if tall else 0.56)
			var title: String = "『%s』" % cut.name
			var tfs := 64
			while tfs > 30 and fd.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > tw:
				tfs -= 2
			draw_set_transform(Vector2(tx + tw / 2, by + 26) + shake, tilt * 0.5, Vector2.ONE * sc)
			draw_string_outline(fd, Vector2(-tw / 2, 0), title, HORIZONTAL_ALIGNMENT_CENTER, tw, tfs, 12, Color(0, 0, 0, fade))
			draw_string(fd, Vector2(-tw / 2, 0), title, HORIZONTAL_ALIGNMENT_CENTER, tw, tfs, Color(accent.lightened(0.35), fade * nt))
			draw_set_transform(Vector2.ZERO)
			# 외침 —— 한 글자씩 나온다
			var shout: String = "“%s”" % cut.shout
			var shown_n := int(clampf((t - 0.3) / 0.55, 0, 1) * shout.length())
			# 11/19 사용자: 장비 외침이 잘렸다 —— 한 줄에 안 들어가면 글씨를 줄이고, 그래도 넘치면 가운데 띄어쓰기에서 두 줄로 나눈다
			var sfs := 20 if tall else 24
			var lines: Array = [shout]
			while sfs > 17 and fd.get_string_size(shout, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > tw:
				sfs -= 1
			if fd.get_string_size(shout, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > tw:
				var cutp := -1
				var mid := shout.length() / 2
				for ci in shout.length():
					if shout[ci] == " " and (cutp < 0 or absi(ci - mid) < absi(cutp - mid)):
						cutp = ci
				if cutp > 0:
					lines = [shout.substr(0, cutp), shout.substr(cutp + 1)]
					sfs = 20 if tall else 24
				for ln in lines:
					while sfs > 12 and fd.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > tw:
						sfs -= 1
			var sy := (by - 40 if tall else by - 52) - (lines.size() - 1) * sfs * 1.15
			var used := 0
			for ln in lines:
				var part: String = ln.substr(0, clampi(shown_n - used, 0, ln.length()))
				if part != "":
					_text(fd, Vector2(tx, sy), part, HORIZONTAL_ALIGNMENT_CENTER, tw, sfs, Color(1, 0.95, 0.88, fade))
				used += ln.length() + 1
				sy += sfs * 1.15
			if cut.crisis:      # 위기에 쓴 고유기 —— 위력이 오른다
				_text(fd, Vector2(tx, pr.position.y + 30 if tall else by - 92), "배수진", HORIZONTAL_ALIGNMENT_CENTER, tw, 22, Color(1, 0.35, 0.25, fade * nt))
			# 장수 이름 낙관
			var who: String = cut.who
			var wsz := DB.font_body.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
			var wb := Rect2(Vector2(tx + tw / 2 - wsz.x / 2 - 10, by + 50), Vector2(wsz.x + 20, 26))
			draw_rect(wb, Color(accent, 0.85 * fade))
			draw_string(DB.font_body, wb.position + Vector2(10, 19), who, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, fade))
			var ckq: Dictionary = cut.get("kit", {})
			if not ckq.is_empty():      # 11/27 키트 R —— 이름 낙관 왼쪽에 R 딱지, 강화된 칸이면 오른쪽에 ◆
				KitFx.draw_chip(self, Vector2(wb.position.x - 19.0, wb.get_center().y), 28.0, str(ckq.slot), fade * nt, 1.0 - clampf((t - 0.22) / 0.4, 0.0, 1.0))
				if bool(ckq.get("up", false)):
					KitFx.draw_up(self, Vector2(wb.end.x + 17.0, wb.get_center().y), 20.0, str(ckq.slot), fade * nt, true)
			# 11/6 사용자: 고유기명 아래 효과 —— "적 전체 피해 320% · 화상"
			var desc: String = cut.get("desc", "")
			if desc != "":
				var dfs := 15
				while dfs > 11 and DB.font_bold.get_string_size(desc, HORIZONTAL_ALIGNMENT_LEFT, -1, dfs).x > tw:
					dfs -= 1
				var dy := wb.end.y + 22
				draw_string_outline(DB.font_bold, Vector2(tx, dy), desc, HORIZONTAL_ALIGNMENT_CENTER, tw, dfs, 6, Color(0, 0, 0, 0.85 * fade))
				draw_string(DB.font_bold, Vector2(tx, dy), desc, HORIZONTAL_ALIGNMENT_CENTER, tw, dfs, Color("#ffe6a8", fade * nt))

	## 11/25 고유기 받아치기 —— 화면을 11시 → 5시 사선으로 가르고 아군은 7시(왼쪽 아래) · 적은 1시(오른쪽 위). 드래곤볼 기 싸움처럼
	## 두 초상에서 뻗은 빛 줄기(아군 파랑 · 적 빨강)가 사선 위에서 맞부딪쳐 불꽃이 튀고 화면이 떨린다. 진영에 장수가 여럿이면 가장 높은 등급이 크게, 나머지는 작은 초상
	const CLASH_A := Color("#6fb0ff")
	const CLASH_B := Color("#ff4a3a")

	## 11/26 사용자: "받아치기 연출 원래대로" —— 화면 전체 사선 컷인(1.2n 그림 그대로) + 대사. 작은 띠(_draw_clash_band)는 CLASH_BAND 로 고른다
	func _draw_clash() -> void:
		if CLASH_BAND:
			_draw_clash_band()
			return
		var t: float = cut.t
		var ln: float = cut.get("len", CLASH_T)
		var fade := clampf(t / 0.1, 0, 1) * clampf((ln - t) / 0.25, 0, 1)
		if fade <= 0.01:
			return
		var sz := size
		var tall := sz.x < sz.y
		var c := sz / 2.0
		var dir := Vector2(0.5, 0.866)      # 11시 → 5시
		var n := Vector2(0.866, -0.5)       # 1시 쪽 (적)
		var ll := sz.length()
		var bump := ease(clampf((t - 0.3) / 0.12, 0, 1), 0.4) * clampf(1.0 - (t - 0.42) / 0.5, 0, 1)      # 맞부딪치는 순간 크게 흔들린다
		var shake := Vector2(randf_range(-1, 1), randf_range(-1, 1)) * (2.0 + 9.0 * bump) * fade if t > 0.25 else Vector2.ZERO
		draw_rect(Rect2(Vector2.ZERO, sz), Color(0, 0, 0, 0.72 * fade))
		draw_set_transform(shake)
		# 두 쪽 판 —— 제 모서리에서 미끄러져 들어온다
		var slide := 1.0 - ease(clampf(t / 0.22, 0, 1), 0.3)
		var p0 := c - dir * ll
		var p1 := c + dir * ll
		for side in [-1.0, 1.0]:
			var off: Vector2 = n * side * slide * ll * 0.6
			var poly := PackedVector2Array([p0 + off, p1 + off, p1 + n * side * ll + off, p0 + n * side * ll + off])
			var bg := Color(0.04, 0.09, 0.22, 0.88 * fade) if side < 0 else Color(0.22, 0.04, 0.04, 0.88 * fade)
			draw_colored_polygon(poly, bg)
			# 집중선 —— 제 쪽 판 안에서 사선 쪽으로 몰린다
			var r := RandomNumberGenerator.new()
			r.seed = int(t * 24.0) * 2 + (1 if side > 0 else 0)
			var lc := (CLASH_A if side < 0 else CLASH_B).lightened(0.3)
			for i in 18:
				var along := r.randf_range(-0.55, 0.55) * ll
				var dep := r.randf_range(0.15, 0.6) * ll
				var q0: Vector2 = c + dir * along + n * side * dep + off
				var q1: Vector2 = q0 - n * side * r.randf_range(0.08, 0.2) * ll
				draw_line(q0, q1, Color(lc, 0.18 * fade), r.randf_range(1.0, 2.5))
		# 초상 자리 —— 아군 왼쪽 아래 · 적 오른쪽 위 (사선을 넘지 않게)
		# 11/26 사용자: "연쇄되는 장수도 좀 크게, 메인 장수는 좀 작게 —— 비율을 맞추자" → 곁 초상이 있으면 주 초상을 줄이고(0.28 → 0.235),
		# 곁 초상은 주 초상의 0.36 → 0.6 배로 키워 옆에 나란히 세운다 (아군은 오른쪽 · 아래 맞춤, 적은 왼쪽 · 위 맞춤 —— 예전에는 주 초상 모서리에 작게 겹쳤다)
		var has_mates: bool = (cut.A as Array).size() > 1 or (cut.B as Array).size() > 1
		var ph := minf(sz.y * ((0.235 if has_mates else 0.28) if tall else (0.42 if has_mates else 0.48)), 380.0)
		var pw := ph * 0.78
		var mg := 12.0 if tall else sz.x * 0.08
		var ra := Rect2(mg, sz.y * (0.80 if tall else 0.74) - ph, pw, ph)      # 가로 화면은 위아래 글 자리를 남긴다
		var rb := Rect2(sz.x - mg - pw, sz.y * (0.16 if tall else 0.24), pw, ph)
		var pin := ease(clampf((t - 0.05) / 0.22, 0, 1), 0.25)
		ra.position += Vector2(-1, 1) * (1.0 - pin) * ll * 0.4
		rb.position += Vector2(1, -1) * (1.0 - pin) * ll * 0.4
		# 빛 줄기 —— 두 초상에서 사선 위 맞부딪치는 곳으로 (맞부딪친 곳이 사선을 따라 밀고 밀린다)
		var bt := clampf((t - 0.22) / 0.12, 0, 1)
		var k := c + dir * (sin(t * 9.0) * 0.03 + sin(t * 23.0) * 0.012) * ll
		if bt > 0.0:
			var fa := ra.get_center()
			var fb := rb.get_center()
			for s in [[fa, CLASH_A], [fb, CLASH_B]]:
				var from: Vector2 = s[0]
				var col: Color = s[1]
				var to: Vector2 = from.lerp(k, bt)
				var wob := 1.0 + 0.15 * sin(t * 40.0 + (0.0 if col == CLASH_A else 1.7))
				draw_line(from, to, Color(col, 0.25 * fade), 46.0 * wob)
				draw_line(from, to, Color(col, 0.55 * fade), 26.0 * wob)
				draw_line(from, to, Color(col.lightened(0.6), 0.9 * fade), 10.0 * wob)
				draw_circle(to, 22.0 * wob, Color(col.lightened(0.4), 0.8 * fade))
		# 기 싸움 —— 두 쪽의 기운이 사선에 맞붙어 띠처럼 빛나고, 초상에서 맞부딪친 곳으로 쐐기꼴 기운이 몰린다
		var on := 1.0 - slide
		for side in [-1.0, 1.0]:
			var gc: Color = CLASH_A if side < 0 else CLASH_B
			var push := (1.0 + 0.3 * sin(t * 31.0 + side)) * on
			draw_line(c - dir * ll + n * side * 14.0 * push, c + dir * ll + n * side * 14.0 * push, Color(gc, 0.28 * fade * on), 26.0 * push)
			draw_line(c - dir * ll + n * side * 6.0, c + dir * ll + n * side * 6.0, Color(gc.lightened(0.25), 0.6 * fade * on), 9.0)
			if bt > 0.0:
				var src: Vector2 = (ra if side < 0 else rb).get_center()
				var wedge := PackedVector2Array([src, k + dir * 110.0 * bt + n * side * 4.0, k - dir * 110.0 * bt + n * side * 4.0])
				draw_colored_polygon(wedge, Color(gc, 0.3 * fade * bt))
		# 사선 —— 두 빛의 경계 (지지직 번개)
		var r2 := RandomNumberGenerator.new()
		r2.seed = int(t * 30.0)
		for side in [-1.0, 1.0]:
			var zig := PackedVector2Array()
			for i in 25:
				var f := (i / 24.0 - 0.5) * ll * 1.2
				zig.append(c + dir * f + n * side * (3.0 + r2.randf_range(-4.0, 4.0)))
			draw_polyline(zig, Color((CLASH_A if side < 0 else CLASH_B).lightened(0.35), 0.9 * fade * (1.0 - slide)), 3.0)
		draw_line(c - dir * ll, c + dir * ll, Color(1, 1, 1, 0.85 * fade * (1.0 - slide)), 2.0)
		# 맞부딪친 곳 —— 불꽃
		if bt >= 1.0:
			var r3 := RandomNumberGenerator.new()
			r3.seed = int(t * 40.0) + 7
			var pulse := 1.0 + 0.25 * sin(t * 50.0) + 0.6 * bump
			for i in 3:
				draw_circle(k, (60.0 - i * 18.0) * pulse, Color(1, 0.95 - i * 0.05, 0.75 + i * 0.1, (0.25 + i * 0.3) * fade))
			for i in 26:
				var a := r3.randf() * TAU
				var l0 := r3.randf_range(20.0, 40.0) * pulse
				var l1 := l0 + r3.randf_range(30.0, 110.0) * pulse
				var sc: Color = [CLASH_A, CLASH_B, Color("#fff2b0")][i % 3]
				draw_line(k + Vector2.from_angle(a) * l0, k + Vector2.from_angle(a) * l1, Color(sc.lightened(0.3), 0.85 * fade), r3.randf_range(1.5, 4.0))
		# 초상 —— 큰 장수 하나 + 곁의 작은 초상 (아래쪽에 겹쳐 선다)
		var a_first: bool = cut.get("a_first", true)
		for sd in [["A", ra, CLASH_A, true], ["B", rb, CLASH_B, false]]:
			var arr: Array = cut[sd[0]]
			var pr: Rect2 = sd[1]
			var col: Color = sd[2]
			var left: bool = sd[3]
			var main: Dictionary = arr[0]
			var sh := ph * 0.6
			var sw := sh * 0.78
			var extra: Array = arr.slice(1, 4)      # 11/26 4명 연쇄까지 —— 곁 초상 셋 (셋이면 더 촘촘히 겹친다)
			var stp := 0.82 if extra.size() <= 2 else 0.66
			for jj in extra.size():
				var j := extra.size() - 1 - jj
				# 11/26 사용자: "좀 겹쳐서 놔도 돼 —— 초상화를 너무 띄웠네" → 주 초상 뒤로 30% 쯤 겹쳐 선다 (곁 초상끼리도 조금씩 겹친다 · 주 초상이 맨 앞)
				var sx := pr.end.x - sw * 0.3 + j * sw * stp if left else pr.position.x + sw * 0.3 - sw - j * sw * stp
				var srr := Rect2(sx, pr.end.y - sh if left else pr.position.y, sw, sh)
				draw_rect(srr.grow(4), Color(col, 0.5 * fade))
				draw_rect(srr.grow(1), Color(0, 0, 0, 0.9 * fade))
				Art.draw_portrait(self, srr, str(extra[j].k), t, "ult")
				draw_rect(srr, Color(DB.tier_color(str(extra[j].k)), fade), false, 2.0)
			if arr.size() > 4:
				var ex := pr.end.x - sw * 0.3 + 3 * sw * stp + 6.0 if left else pr.position.x + sw * 0.3 - 3 * sw * stp - 50.0
				_text(DB.font_bold, Vector2(ex, (pr.end.y - 6.0) if left else (pr.position.y + 18.0)), "+%d" % (arr.size() - 4),
					HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT, 44.0, 16, Color(1, 1, 1, fade))
			draw_rect(pr.grow(8), Color(col, 0.45 * fade))
			draw_rect(pr.grow(3), Color(0, 0, 0, 0.9 * fade))
			Art.draw_portrait(self, pr, str(main.k), t, "ult")
			if fade < 1.0:
				draw_rect(pr, Color(0, 0, 0, (1.0 - fade) * 0.7))
			draw_rect(pr, Color(DB.tier_color(str(main.k)), fade), false, 3.0)
			var ckq: Dictionary = main.get("kit", {})
			if not ckq.is_empty():      # 11/27 키트 R —— 큰 초상 왼쪽 위 모서리에 R 딱지 (강화된 칸이면 옆에 ◆)
				var kc := pr.position + Vector2(17.0, 17.0)
				KitFx.draw_chip(self, kc, 26.0, str(ckq.slot), fade)
				if bool(ckq.get("up", false)):
					KitFx.draw_up(self, kc + Vector2(25.0, 0.0), 17.0, str(ckq.slot), fade, true)
			# 이름 · 기술명 —— 아군은 초상 아래(왼쪽 맞춤) · 적은 초상 위(오른쪽 맞춤)
			var nt := clampf((t - 0.18 - (0.0 if left == a_first else 0.08)) / 0.16, 0, 1)
			if nt <= 0.0:
				continue
			var fd := DB.font_display
			var tw := sz.x * (0.80 if tall else 0.42)
			var title := "『%s』" % str(main.name)
			var tfs := 52 if tall else 44
			while tfs > 26 and fd.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > tw:
				tfs -= 2
			var who := str(main.who)
			if extra.size() > 0:
				who += " 외 %d" % (arr.size() - 1)
			var tag := "받아치기" if left != a_first else ""
			var yn := str((cut.get("yeon", {}) as Dictionary).get(sd[0], ""))      # 11/26 연쇄로 받아친다 —— 인연 이름
			if yn != "":
				tag = ("받아치기 · " if tag != "" else "") + "인연 『%s』" % yn
			var wsz := DB.font_body.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
			var tx := pr.position.x if left else pr.end.x - tw
			var al := HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT
			var wy := pr.end.y + 10.0 if left else pr.position.y - 36.0
			var ty := wy + 26.0 + tfs * 0.95 if left else wy - 10.0
			var wb := Rect2(Vector2(pr.position.x if left else pr.end.x - wsz.x - 20.0, wy), Vector2(wsz.x + 20.0, 26.0))
			draw_rect(wb, Color(col.darkened(0.25), 0.9 * fade))
			draw_string(DB.font_body, wb.position + Vector2(10, 19), who, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1, 1, 1, fade))
			if tag != "":
				var gw := 240.0
				var gx := wb.end.x + 8.0 if left else wb.position.x - 8.0 - gw
				_text(DB.font_bold, Vector2(gx, wy + 19.0), tag, HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT, gw, 16, Color("#ffd257", fade * nt))
			var scl := lerpf(1.8, 1.0, ease(nt, 0.35))
			var anchor := Vector2(tx + (0.0 if left else tw), ty)
			draw_set_transform(shake + anchor, 0.0, Vector2.ONE * scl)
			draw_string_outline(fd, Vector2(-tw if not left else 0.0, 0), title, al, tw, tfs, 12, Color(0, 0, 0, fade))
			draw_string(fd, Vector2(-tw if not left else 0.0, 0), title, al, tw, tfs, Color(col.lightened(0.45), fade * nt))
			draw_set_transform(shake)
			# 11/26 대사 —— 아군은 기술명 아래, 적은 초상 아래. 먼저 쓴 쪽이 먼저, 받아치는 쪽이 조금 늦게
			var say := str(main.get("say", ""))
			var st := clampf((t - 0.5 - (0.0 if left == a_first else 0.22)) / 0.25, 0, 1)
			if say != "" and st > 0.0:
				var sfs := 18
				var sw2 := sz.x * (0.86 if tall else 0.42) if left else pw + 40.0
				var line := "“%s”" % say
				while sfs > 13 and DB.font_body.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > sw2:
					sfs -= 1
				var sp := Vector2(pr.position.x, ty + 30.0) if left else Vector2(pr.end.x - sw2, pr.end.y + 28.0)
				draw_string_outline(DB.font_body, sp, line, al, sw2, sfs, 6, Color(0, 0, 0, 0.85 * fade * st))
				draw_string(DB.font_body, sp, line, al, sw2, sfs, Color(0.96, 0.93, 0.86, fade * st))
		draw_set_transform(Vector2.ZERO)

	## 11/26 사용자: "좀 작게 해서 전투화면 덮지 않는 선으로" —— 화면 전체를 덮던 사선 컷인을 위쪽 띠 하나로 줄였다 (위 띠 자리 + 전장 위 빈 여백).
	## 띠 안에서 사선(11시 → 5시)으로 갈라 아군은 왼쪽 아래 · 적은 오른쪽 위. 흔들림 · 깜빡임 없음, 색은 한 톤 낮게, 대사 한 줄
	func clash_band() -> Rect2:
		var tall := size.x < size.y
		var bw := size.x if tall else minf(size.x, 920.0)
		var bh := clampf(size.y * (0.2 if tall else 0.3), 118.0, 190.0)
		return Rect2((size.x - bw) / 2.0, 0.0, bw, bh)

	func _draw_clash_band() -> void:
		var t: float = cut.t
		var ln: float = cut.get("len", CLASH_T)
		var fade := clampf(t / 0.15, 0, 1) * clampf((ln - t) / 0.3, 0, 1)
		if fade <= 0.01:
			return
		var band := clash_band()
		var bw := band.size.x
		var bh := band.size.y
		var x0 := band.position.x
		var cx := x0 + bw / 2.0
		var sl := bh * 0.32      # 사선 기울기 —— 위는 왼쪽 · 아래는 오른쪽 (11시 → 5시)
		var CA := CLASH_A.lerp(Color("#3a4a66"), 0.58)
		var CB := CLASH_B.lerp(Color("#663a3a"), 0.58)
		var slide := 1.0 - ease(clampf(t / 0.3, 0, 1), 0.45)
		# 두 쪽 판 —— 좌우에서 미끄러져 들어온다
		var offa := Vector2(-bw * 0.5 * slide, 0)
		var offb := Vector2(bw * 0.5 * slide, 0)
		draw_colored_polygon(PackedVector2Array([Vector2(x0, 0) + offa, Vector2(cx - sl, 0) + offa, Vector2(cx + sl, bh) + offa, Vector2(x0, bh) + offa]), Color(0.05, 0.08, 0.16, 0.9 * fade))
		draw_colored_polygon(PackedVector2Array([Vector2(cx - sl, 0) + offb, Vector2(x0 + bw, 0) + offb, Vector2(x0 + bw, bh) + offb, Vector2(cx + sl, bh) + offb]), Color(0.16, 0.06, 0.06, 0.9 * fade))
		draw_line(Vector2(x0, bh), Vector2(x0 + bw, bh), Color(0.85, 0.8, 0.7, 0.3 * fade), 1.0)
		var on := 1.0 - slide
		# 사선 —— 양쪽 기운이 맞붙은 옅은 띠와 선 하나, 가운데 은은한 빛
		for sd in [[-1.0, CA], [1.0, CB]]:
			var o := Vector2(float(sd[0]) * 5.0, 0)
			draw_line(Vector2(cx - sl, 0) + o, Vector2(cx + sl, bh) + o, Color(sd[1], 0.3 * fade * on), 7.0)
		draw_line(Vector2(cx - sl, 0), Vector2(cx + sl, bh), Color(0.9, 0.87, 0.8, 0.3 * fade * on), 1.5)
		var bt := ease(clampf((t - 0.3) / 0.3, 0, 1), 0.6)
		if bt > 0.0:
			var kf := 0.5 + 0.06 * sin(t * 2.2)
			var k := Vector2(cx - sl, 0).lerp(Vector2(cx + sl, bh), kf)
			for i in 3:
				draw_circle(k, (26.0 - i * 8.0) * (1.0 + 0.05 * sin(t * 2.5)), Color(0.92, 0.84 - i * 0.04, 0.64 + i * 0.05, (0.07 + i * 0.08) * fade * bt))
		# 초상 —— 아군 왼쪽 아래 · 적 오른쪽 위
		var ph := bh * 0.7
		var pw := ph * 0.78
		var ra := Rect2(x0 + 10.0, bh - ph - 6.0, pw, ph)
		var rb := Rect2(x0 + bw - 10.0 - pw, 6.0, pw, ph)
		ra.position += offa
		rb.position += offb
		var a_first: bool = cut.get("a_first", true)
		for sd in [["A", ra, CA, true], ["B", rb, CB, false]]:
			var arr: Array = cut[sd[0]]
			var pr: Rect2 = sd[1]
			var col: Color = sd[2]
			var left: bool = sd[3]
			var main: Dictionary = arr[0]
			draw_rect(pr.grow(3), Color(0, 0, 0, 0.9 * fade))
			Art.draw_portrait(self, pr, str(main.k), t, "ult")
			if fade < 1.0:
				draw_rect(pr, Color(0, 0, 0, (1.0 - fade) * 0.7))
			draw_rect(pr, Color(DB.tier_color(str(main.k)), fade), false, 2.0)
			# 글 —— 초상 옆, 사선을 넘지 않는 폭. 이름(· 받아치기) → 기술명 → 대사
			# 사선은 위가 왼쪽 · 아래가 오른쪽 —— 아군 글(아래쪽)은 사선의 가운데 왼쪽까지, 적 글(위쪽)은 가운데 오른쪽부터
			var tx0 := pr.end.x + 8.0 if left else cx + sl * 0.15 + 6.0
			var tx1 := cx - sl * 0.15 - 6.0 if left else pr.position.x - 8.0
			var tw := maxf(40.0, tx1 - tx0)
			var al := HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT
			var nt := clampf((t - 0.22 - (0.0 if left == a_first else 0.1)) / 0.25, 0, 1)
			if nt <= 0.0:
				continue
			var y0 := pr.position.y + (bh * 0.06 if left else 0.0)
			var who := str(main.who)
			if arr.size() > 1:
				who += " 외 %d" % (arr.size() - 1)
			var tag := "받아치기 · " if left != a_first else ""
			if DB.font_body.get_string_size(tag + who, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x > tw:      # 좁으면 칭호를 떼고 이름만
				who = str(DB.person(str(main.k))) + (" 외 %d" % (arr.size() - 1) if arr.size() > 1 else "")
			_text(DB.font_body, Vector2(tx0, y0 + 13.0), tag + who, al, tw, 12, Color(col.lightened(0.6), fade * nt))
			var fd := DB.font_display
			var title := "『%s』" % str(main.name)
			var tfs := 26
			while tfs > 15 and fd.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x > tw:
				tfs -= 1
			draw_string_outline(fd, Vector2(tx0, y0 + 20.0 + tfs), title, al, tw, tfs, 8, Color(0, 0, 0, fade * nt))
			draw_string(fd, Vector2(tx0, y0 + 20.0 + tfs), title, al, tw, tfs, Color(col.lightened(0.6), fade * nt))
			# 대사 —— 먼저 쓴 쪽이 먼저, 받아치는 쪽이 조금 늦게
			var say := str(main.get("say", ""))
			var st := clampf((t - 0.5 - (0.0 if left == a_first else 0.22)) / 0.25, 0, 1)
			if say != "" and st > 0.0:
				var line := "“%s”" % say
				var sfs := 14
				while sfs > 11 and DB.font_body.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > tw:
					sfs -= 1
				_text(DB.font_body, Vector2(tx0, y0 + 26.0 + tfs + sfs + 4.0), line, al, tw, sfs, Color(0.96, 0.93, 0.86, fade * st))

	## 진영 사기 게이지 —— r 안에 m(0~100)만큼 채운다. from_left 면 왼쪽에서 오른쪽으로(아군), 아니면 오른쪽에서(적).
	## 색: 60↑ 옥색 → 45 황색 → 30 주황 → 30 미만 적색. 30 자리에 가는 눈금. 위험(평균 35 미만이거나 동요 부대 3 이상)이면 테두리 · 빛이 깜빡인다.
	## 숫자 "N" 은 안쪽 바깥 끝에(머리말 「사기」 는 게이지 밖 · 11/20), 동요 부대가 있으면 "동요 N" 이 반대쪽 끝에
	## 11/19 사용자: 전군 사기 상한은 200 (12/2 → 150, Battle.MORALE_MAX). 막대는 100 까지 한 칸을 채우고, 100 을 넘는 몫은 같은 칸 위에 다른 색(금색)으로 덧채운다. 글은 "사기 100 (+20)"
	const ARMY_MORALE_MAX := Battle.MORALE_MAX
	const MORALE_OVER_COL := Color("#ffd76e")
	var _sagi_w := -1.0      # 「사기」 머리말 폭 (한 번만 잰다)

	func _morale_gauge(r: Rect2, m: float, shaky_n: int, alive_n: int, from_left: bool) -> void:
		var fb: Font = DB.font_bold
		var danger: bool = alive_n > 0 and (m < ARMY_WARN or shaky_n >= SHAKY_MANY)
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.0075)
		draw_rect(Rect2(r.position - Vector2(1, 1), r.size + Vector2(2, 2)), Color(0, 0, 0, 0.6))
		draw_rect(r, Color(0.05, 0.06, 0.09, 0.85))
		var col: Color = morale_color(m) if alive_n > 0 else Color("#555")
		if danger:
			col = col.lerp(Color.WHITE, 0.22 * pulse)
		var fw := r.size.x * clampf(m / 100.0, 0.0, 1.0)
		if from_left:
			draw_rect(Rect2(r.position, Vector2(fw, r.size.y)), col)
		else:
			draw_rect(Rect2(r.position + Vector2(r.size.x - fw, 0), Vector2(fw, r.size.y)), col)
		var over := clampf(m - 100.0, 0.0, ARMY_MORALE_MAX - 100.0)
		if over > 0.0 and alive_n > 0:
			var ow := r.size.x * over / (ARMY_MORALE_MAX - 100.0)
			var oh := r.size.y * 0.5      # 넘는 몫은 칸 위쪽 절반에 —— 아래로 본래 색이 보여 '가득 + 덤' 으로 읽힌다
			if from_left:
				draw_rect(Rect2(r.position, Vector2(ow, oh)), MORALE_OVER_COL)
			else:
				draw_rect(Rect2(r.position + Vector2(r.size.x - ow, 0), Vector2(ow, oh)), MORALE_OVER_COL)
		var tx := r.position.x + (r.size.x * SHAKY_MORALE / 100.0 if from_left else r.size.x * (1.0 - SHAKY_MORALE / 100.0))
		draw_rect(Rect2(tx - 0.5, r.position.y, 1.0, r.size.y), Color(1, 1, 1, 0.55))
		if danger:
			draw_rect(Rect2(r.position - Vector2(1, 1), r.size + Vector2(2, 2)), Color(1.0, 0.25, 0.18, 0.35 + 0.65 * pulse), false, 2.0)
		var lbl := "-"      # 11/20 머리말 「사기」 는 게이지 밖에 (_draw_all) —— 안에는 숫자만, 폭을 매 프레임 재지 않는다
		if alive_n > 0:
			lbl = str(roundi(m)) if roundi(m) <= 100 else "100 (+%d)" % (roundi(m) - 100)
		var al := HORIZONTAL_ALIGNMENT_LEFT if from_left else HORIZONTAL_ALIGNMENT_RIGHT
		var ty := r.position.y + r.size.y - 2.5
		draw_string_outline(fb, Vector2(r.position.x + 4, ty), lbl, al, r.size.x - 8, 11, 4, Color(0, 0, 0, 0.85))
		draw_string(fb, Vector2(r.position.x + 4, ty), lbl, al, r.size.x - 8, 11, Color(1, 1, 1, 0.97))
		if shaky_n > 0:
			var sl := "동요 %d" % shaky_n
			var al2 := HORIZONTAL_ALIGNMENT_RIGHT if from_left else HORIZONTAL_ALIGNMENT_LEFT
			var sc := Color("#ffb070") if not danger else Color(1.0, 0.55 + 0.25 * pulse, 0.4)
			if r.size.x >= 110.0:
				draw_string_outline(fb, Vector2(r.position.x + 4, ty), sl, al2, r.size.x - 8, 11, 4, Color(0, 0, 0, 0.85))
				draw_string(fb, Vector2(r.position.x + 4, ty), sl, al2, r.size.x - 8, 11, sc)
			else:      # 11/20 2차: 세로 화면(게이지 폭 110 미만)에서는 안 보였다 —— 게이지 밖, 「사기」 머리말 바깥쪽에 같은 글씨 · 같은 깜빡임으로
				if _sagi_w < 0.0:
					_sagi_w = DB.font_body.get_string_size("사기", HORIZONTAL_ALIGNMENT_LEFT, -1, UI.FS_CAP).x
				var sp := Vector2(r.position.x - 12.0 - _sagi_w - 64.0, ty) if from_left else Vector2(r.end.x + 12.0 + _sagi_w, ty)
				draw_string_outline(fb, sp, sl, al2, 64, 11, 4, Color(0, 0, 0, 0.85))
				draw_string(fb, sp, sl, al2, 64, 11, sc)

	var _dec_sb: StyleBoxFlat = null
	var _plate_sb: StyleBoxFlat = null

	## 11/20 2차: 알림 글(선봉 격돌! · 사기 붕괴 …) 뒤의 옅은 먹 받침 —— 모서리 UI.R, 하나를 고쳐 쓴다
	func _plate(r: Rect2, a: float) -> void:
		if _plate_sb == null:
			_plate_sb = StyleBoxFlat.new()
			_plate_sb.set_corner_radius_all(UI.R)
		_plate_sb.bg_color = Color(0.03, 0.03, 0.05, 0.6 * a)
		draw_style_box(_plate_sb, r)

	## 결전 띠 —— 45초가 지나 양군의 사기 회복이 멎고 깎이기 시작한 뒤 전투가 끝날 때까지. 처음 1.4초는 번쩍인다
	func _draw_decisive(cx: float, y: float) -> void:
		var f: Font = DB.title_font(12)
		var txt := "결전 — 사기가 깎이는 중"
		var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 24.0
		var r := Rect2(cx - w * 0.5, y, w, 15.0)
		var fl := clampf(1.0 - decisive_age / 1.4, 0.0, 1.0)      # 처음의 주의 끌기
		var blink := 0.5 + 0.5 * sin(decisive_age * 16.0) if fl > 0.0 else 0.0
		if _dec_sb == null:      # 매 프레임 새로 만들지 않고 하나를 고쳐 쓴다
			_dec_sb = StyleBoxFlat.new()
			_dec_sb.set_border_width_all(1)
			_dec_sb.set_corner_radius_all(UI.R)      # 11/20 폴리싱: 알약(7) → 모서리 규칙 R
		var sb := _dec_sb
		sb.bg_color = Color(0.32, 0.07, 0.04, 0.88).lerp(Color(0.85, 0.22, 0.1, 0.96), fl * blink)
		sb.border_color = Color("#ff8a4a").lerp(Color.WHITE, fl * blink)
		sb.shadow_color = Color(1.0, 0.45, 0.2, 0.5 * fl)
		sb.shadow_size = 6 if fl > 0.0 else 0
		draw_style_box(sb, r)
		draw_string(f, Vector2(r.position.x, r.position.y + 12.0), txt, HORIZONTAL_ALIGNMENT_CENTER, w, 12, Color("#ffe2c0").lerp(Color.WHITE, fl * blink))

	## 사기 붕괴 글 —— 사기가 바닥나 무너진 부대. 하나면 "사기 붕괴 — 이름 패주", 연이어면 "사기 붕괴 ×N" + 첫 부대 이름
	func _draw_morale_rout() -> void:
		var m: Dictionary = mrout
		var age: float = m.age
		var a := clampf(age / 0.1, 0.0, 1.0) * clampf((MROUT_LIFE - float(m.t)) / 0.3, 0.0, 1.0)
		if a <= 0.0:
			return
		var col: Color = {"A": Color("#ff6a57"), "B": Color("#ffd257")}.get(m.camp, Color("#ff9a4a"))
		var fd := DB.font_display
		var n: int = m.n
		var title := "사기 붕괴" if n <= 1 else "사기 붕괴 ×%d" % mini(n, 99)
		var sub := "%s 패주" % m.name if n <= 1 else "%s 외 %d부대 패주" % [m.name, n - 1]
		var sf := DB.title_font(17)
		var lay = m.get("lay")      # [부대 수, 제목 크기, 아랫줄 크기, 넓은 쪽 폭] —— 11/20 2차: 부대 수가 바뀔 때만 다시 잰다 (예전엔 프레임마다)
		if lay == null or int(lay[0]) != n:
			var fs0 := 34
			var tw0: float = fd.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs0).x
			while fs0 > 18 and tw0 > size.x - 56:
				fs0 -= 2
				tw0 = fd.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs0).x
			var sfs0 := 17
			var sw0: float = sf.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs0).x
			while sfs0 > 11 and sw0 > size.x - 56:
				sfs0 -= 1
				sw0 = sf.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs0).x
			lay = [n, fs0, sfs0, maxf(tw0, sw0)]
			m["lay"] = lay
		var fs: int = lay[1]
		var sfs: int = lay[2]
		var sc := lerpf(1.35, 1.0, ease(clampf(age / 0.18, 0.0, 1.0), 0.4))
		var c := Vector2(size.x * 0.5, size.y * 0.32)
		draw_set_transform(c, 0.0, Vector2.ONE * sc)
		var pw: float = float(lay[3]) + 28.0      # 11/20 2차: 옅은 먹 받침 (제목 + 아랫줄을 한 장에)
		_plate(Rect2(-pw * 0.5, -fs - 1.0, pw, fs + 36.0), a)
		var ca := Color(col, a)
		draw_string_outline(fd, Vector2(-size.x * 0.5, 0), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, 10, Color(0.1, 0.02, 0.0, 0.85 * a))
		draw_string(fd, Vector2(-size.x * 0.5, 0), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, fs, ca)
		draw_string_outline(sf, Vector2(-size.x * 0.5, 26), sub, HORIZONTAL_ALIGNMENT_CENTER, size.x, sfs, 6, Color(0, 0, 0, 0.85 * a))
		draw_string(sf, Vector2(-size.x * 0.5, 26), sub, HORIZONTAL_ALIGNMENT_CENTER, size.x, sfs, Color(1.0, 0.93, 0.85, a))
		draw_set_transform(Vector2.ZERO)

	func _text(f: Font, p: Vector2, s: String, al: int, w: float, fs: int, col: Color) -> void:
		draw_string_outline(f, p, s, al, w, fs, 5, Color(0, 0, 0, 0.8 * col.a))
		draw_string(f, p, s, al, w, fs, col)


## 아래 띠의 아군 부대 카드 —— 누르면 그 부대로 카메라가 간다
class MiniCard extends Control:
	var sq: Squad
	var view: BattleView

	## 11/7 카드 높이 —— 막대 세 줄에 글자(병 · 사 · 기)를 붙이느라 58 → 64 (넓은 카드는 병종 줄이 있어 70). 아래 독 두 줄이면 12px 자란다
	const H_SMALL := 72.0      # 11/14 감사 #10: 막대 글자(병 · 사 · 기) 8 → FS_TINY, 줄 간격 8 → 10.5 —— 8 늘었다
	const H_WIDE := 78.0
	const BAR_PITCH := 10.5
	## 막대 색 —— 병력 파랑(위 세력 띠와 같은 진영색) · 사기 옥색 · 고유기 금색(전투장수창 『고유기』 #ffd76e 계열).
	## 11/7 사용자: 사기 · 고유기가 둘 다 금색이라 어느 막대가 무엇인지 안 보였다
	const MORALE_COL := Color("#6fd6a6")
	const ULT_COL := DB.PAL.gold
	const ULT_FULL := Color("#ffd76e")

	func _ready() -> void:
		custom_minimum_size = Vector2(64, H_SMALL)
		mouse_filter = Control.MOUSE_FILTER_STOP
		tooltip_text = sq.row.name

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:      # 폭이 정해진 뒤 그 칸 모양(좁은 · 넓은)에 맞는 높이로 —— 격자가 한 번 더 자리를 잡는다
			var want := H_WIDE if size.x >= 90 else H_SMALL
			if custom_minimum_size.y != want:
				custom_minimum_size.y = want

	var _last := []

	func _troops_text() -> String:
		if not sq.alive:
			return "궤멸" if sq.troops <= 0 else "패주"
		if view.hud.highlight_k(sq.key) > 0.0 or sq == view.field.follow:
			return Battle.num(sq.troops)
		return BattleView.Hud.troops_k(sq.troops)

	func _process_card() -> void:
		var lv := view.unit_live(sq.key)
		var ready := view.ult_ready(sq.key)
		var selected := view.hud.highlight_k(sq.key) > 0.0 or sq == view.field.follow
		var now := [int(sq.troops / sq.max * 200), int(sq.morale), sq.glow > 0.05, sq.hurt > 0.05, sq.alive, sq.troops <= 0, lv[0], lv[1], lv[2], ready, selected, roundi(sq.troops) if selected else -1]
		# 11/15 성능: 값이 바뀌면 바로, 깜빡이는 칸(위태 · 「준비」 · 직접 지휘의 고유기 금테)은 BLINK_MS 마다 다시 그린다 —— 예전엔 매 프레임이라
		# 후반(대부분 위태 · 준비)에는 칸 18개를 프레임마다 통째로 다시 그렸다. 고유기가 찼을 뿐(직접 지휘 아님)이면 그림이 같아 다시 그리지 않는다
		var ms := Time.get_ticks_msec()
		if now != _last or (((ready and view.direct) or _waiting(lv) or lv[2] or _danger()) and ms - _drawn_ms >= BLINK_MS):
			_last = now
			_drawn_ms = ms
			queue_redraw()

	const BLINK_MS := 50
	var _drawn_ms := 0

	## 병력 30% 아래 (11/6 #16 위험 신호) —— 11/14 UI 4단계: 맵 오른쪽 위 「○○ 위태롭다」 칸 대신 이 칸의 붉은 테두리가 깜빡인다
	func _danger() -> bool:
		return sq.alive and sq.troops > 0 and sq.troops / sq.max < 0.3

	func _danger_col() -> Color:
		return Color(DB.PAL.danger, 0.45 + 0.55 * absf(sin(Time.get_ticks_msec() / 1000.0 * 5.0)))

	## 11/6 #14 게이지는 찼는데 차례(대기 · 간격 · 조건)를 기다리는 중 —— 「준비」 가 깜빡인다
	func _waiting(lv: Array) -> bool:
		return DB.has_ult(sq.cid) and lv[1] > 0 and lv[0] >= 100.0 and not view.direct and sq.alive and not lv[2]      # 모으는 중은 「준비」 아님

	var _pr := Press.new()      # 11/20 조작: 누름 판정은 Press 한 벌 —— 예전엔 이동 · 범위 판정이 없어 카드 밖에서 떼어도 강조(직접 지휘면 고유기)가 나갔고, 움직여도 꾹 누름이 취소되지 않았다

	## 11/6 #11: 한 번 누르면 전장의 그 부대를 강조(카메라는 움직이지 않음), 길게 누르면 디테일창
	func _gui_input(e: InputEvent) -> void:
		match _pr.feed(self, e):
			Press.DOWN:
				if view._result_up():      # 결과표가 떠 있으면 표 뒤의 칸은 받지 않는다
					_pr.reset()
			Press.TAP:
				if view.direct and view.ult_ready(sq.key):
					UI.buzz(20)
					view.request_ult(sq.key)
				else:
					UI.buzz()
					view.hud.highlight(sq.key)
					if view.field.flat == null:
						view.focus(sq)

	func _process(_dt: float) -> void:
		if _pr.long_due(Press.LONG_PRESS):
			if DB.C.has(sq.cid):
				UI.buzz(30)
				view.unit_requested.emit(sq.key)
		var t0 := Time.get_ticks_usec()
		_process_card()
		view.field.pt("아래카드·검사", t0)

	func _draw() -> void:
		var t0 := Time.get_ticks_usec()
		_draw_card()
		if view.hud.highlight_k(sq.key) > 0.0:
			draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2.0), Color("#d8f2ff"), false, 2.0)
		view.field.pt("아래카드", t0)

	## 넓은 카드 (폭 90 이상 —— 가로 · PC 창) —— 초상 · 이름 · 병종 · 병력, 아래에 글자 붙은 막대 세 줄
	func _draw_card() -> void:
		if size.x < 90:
			_draw_small()
			return
		var tc := DB.tier_color(sq.cid)
		var sb := StyleBoxFlat.new()
		sb.bg_color = DB.PAL.ink2
		sb.set_corner_radius_all(6)
		var danger: bool = sq.alive and sq.troops > 0 and sq.troops / sq.max < 0.3      # 11/6 #16 위험 신호
		sb.set_border_width_all(3 if sq.glow > 0.05 or sq.hurt > 0.05 or danger else 2)      # 11/6 사용자: 프로필 테두리를 더 구별되게 (등급색 2px)
		sb.border_color = DB.PAL.gold if sq.glow > 0.05 else (DB.PAL.danger if sq.hurt > 0.05 else (_danger_col() if danger else tc))
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		Art.draw_portrait(self, Rect2(4, 4, 34, 38), sq.cid, 0.0, "ult" if view.direct and view.ult_ready(sq.key) else "face")
		if BattleView.Hud.shaky(sq):      # 11/11 사기 30 아래 —— 초상 아래에 「동요」 딱지
			BattleView.Hud.draw_shaky_tag(self, Rect2(4, 30, 34, 12))
		var fb := DB.font_body
		var nm: String = DB.person(sq.cid) if sq.tier > 2 else sq.row.name
		draw_string(DB.title_font(UI.FS_CAP), Vector2(41, 17), UI.ellipsize(DB.title_font(UI.FS_CAP), nm, UI.FS_CAP, size.x - 45), HORIZONTAL_ALIGNMENT_LEFT, size.x - 45, UI.FS_CAP, tc.lightened(0.2))      # 11/10 작은 이름은 굵은 고딕
		draw_string(fb, Vector2(41, 29), sq.tag, HORIZONTAL_ALIGNMENT_LEFT, size.x - 45, UI.FS_TINY, DB.PAL.text_dim)
		var state := _troops_text()
		draw_string(fb, Vector2(41, 41), state, HORIZONTAL_ALIGNMENT_LEFT, size.x - 45, UI.FS_TINY, DB.PAL.bamboo if sq.alive else DB.PAL.danger)
		_bar_rows(4.0, 44.0, size.x - 8.0, BAR_PITCH, UI.FS_TINY)
		if view.direct and view.ult_ready(sq.key):       # 직접 지휘일 때만 '눌러라' 금테
			var pulse := 0.5 + 0.5 * sin(view.clock * 9.0)
			var rb := StyleBoxFlat.new()
			rb.draw_center = false
			rb.border_color = Color("#ffd257").lerp(Color.WHITE, pulse * 0.5)
			rb.set_border_width_all(3)
			rb.set_corner_radius_all(6)
			rb.shadow_color = Color("#ffd257", 0.5 * pulse)
			rb.shadow_size = 6
			draw_style_box(rb, Rect2(Vector2.ZERO, size))
			_glow_text("고유기!")
		if not sq.alive:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))

	## 작은 카드 (휴대폰 세로 —— 폭 약 73) —— 초상 · 이름 · 병력, 아래에 글자 붙은 막대 세 줄.
	## 11/7 사용자: 고유기 남은 횟수 구슬이 이름 옆(위 오른쪽)에 떠서 세 글자 이름과 겹쳤다 → 기 막대 끝으로 (이름 줄과 다른 줄이라 어떤 길이에도 안 겹친다)
	func _draw_small() -> void:
		# 11/19 그리기 호출: 글씨 · 막대 · 초상을 번갈아 그려 카드마다 묶음이 20번쯤 끊겼다(카드 9장 ≈ 200회) ——
		# 면(바탕 · 막대 · 구슬) → 초상 → 글씨 순서로 모아 그린다. 모양 · 자리는 그대로
		var tc := DB.tier_color(sq.cid)
		var w := size.x
		var ready := view.direct and view.ult_ready(sq.key)
		var sb := StyleBoxFlat.new()
		sb.bg_color = DB.PAL.ink2
		sb.set_corner_radius_all(6)
		var danger: bool = sq.alive and sq.troops > 0 and sq.troops / sq.max < 0.3      # 11/6 #16 위험 신호
		sb.set_border_width_all(2 if sq.glow > 0.05 or sq.hurt > 0.05 or danger else 1)
		sb.border_color = DB.PAL.gold if sq.glow > 0.05 else (DB.PAL.danger if sq.hurt > 0.05 else (_danger_col() if danger else tc))
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		var bar_y := 39.0
		_bar_rows(3.0, bar_y, w - 6.0, BAR_PITCH, UI.FS_TINY, 0)
		var pr := Rect2(3, 3, minf(26, w * 0.36), bar_y - 5)
		Art.draw_portrait(self, pr, sq.cid, 0.0, "ult" if ready else "face")
		if BattleView.Hud.shaky(sq):      # 11/11 사기 30 아래 —— 초상 아래에 「동요」 딱지
			BattleView.Hud.draw_shaky_tag(self, Rect2(pr.position.x, pr.end.y - 12.0, pr.size.x, 12.0))
		var x := pr.end.x + 3
		var tw := w - x - 2
		var nm: String = DB.person(sq.cid) if sq.tier > 2 else sq.row.name
		var nmf := DB.title_font(UI.FS_CAP)      # 11/10 작은 이름은 굵은 고딕 (폭 계산도 같은 글꼴로)
		var fs := UI.fit_fs(nmf, nm, UI.FS_CAP, UI.FS_TINY, tw)      # 11/14 감사 #10: FS_TINY 아래로는 줄이지 않고 … 으로
		nm = UI.ellipsize(nmf, nm, fs, tw)
		draw_string(nmf, Vector2(x, 16), nm, HORIZONTAL_ALIGNMENT_LEFT, tw, fs, tc.lightened(0.2))
		var state := _troops_text()
		var state_fs := mini(9, UI.FS_TINY) if state.contains(",") else UI.FS_TINY
		draw_string(DB.font_body, Vector2(x, 30), state, HORIZONTAL_ALIGNMENT_LEFT, tw, state_fs, DB.PAL.bamboo if sq.alive else DB.PAL.danger)
		_bar_rows(3.0, bar_y, w - 6.0, BAR_PITCH, UI.FS_TINY, 1)
		if ready:
			var pulse := 0.5 + 0.5 * sin(view.clock * 9.0)
			var rb := StyleBoxFlat.new()
			rb.draw_center = true
			rb.bg_color = Color("#ffd257", 0.10 + 0.08 * pulse)
			rb.border_color = Color("#ffd257").lerp(Color.WHITE, pulse * 0.5)
			rb.set_border_width_all(3)
			rb.set_corner_radius_all(6)
			draw_style_box(rb, Rect2(Vector2.ZERO, size))
			draw_string_outline(DB.title_font(13), Vector2(0, 50), "고유기", HORIZONTAL_ALIGNMENT_CENTER, w, 13, 4, Color(0, 0, 0, 0.9))
			draw_string(DB.title_font(13), Vector2(0, 50), "고유기", HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color("#ffd257"))
		if not sq.alive:
			draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))

	## 막대 세 줄 (11/7 사용자: 막대 뜻을 한눈에) —— 줄마다 왼쪽에 글자(병 · 사 · 기), 굵기 병력 5 · 사기 2 · 고유기 3, 색은 파랑 · 옥색 · 금색.
	## 고유기 줄 끝에 남은 횟수 구슬(최대 3, 11/7 재사용) —— 차례를 기다리는 중이면 막대 자리에 「준비」 가 깜빡인다 (11/6 #14).
	## x0 · y0 왼쪽 위, bw 전체 폭, pitch 줄 간격, lfs 글자 크기. layer —— -1 모두 · 0 면(막대 · 구슬)만 · 1 글씨만 (11/19 묶어 그리기)
	func _bar_rows(x0: float, y0: float, bw: float, pitch: float, lfs: int, layer := -1) -> void:
		var shapes := layer != 1
		var text := layer != 0
		var fb := DB.font_bold
		var bx := x0 + lfs + 3.0
		var bw2 := bw - (lfs + 3.0)
		var y := y0
		# 병력 —— 굵게 · 진영 파랑
		if text:
			draw_string(fb, Vector2(x0, y + pitch - 2.0), "병", HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, Color("#9cc4ff"))
		if shapes:
			draw_rect(Rect2(bx, y + 2.0, bw2, 5), DB.PAL.ink)
			draw_rect(Rect2(bx, y + 2.0, bw2 * clampf(sq.troops / sq.max, 0, 1), 5), War3D.TEAM.A)
		# 사기 —— 가늘게 · 옥색. 100 이 가득 (예전 /200 이라 평소에 반만 차 보였다), 넘치면 밝게, 30 아래면 붉게 (11/4)
		y += pitch
		var mc: Color = Color("#ff6b57") if sq.morale < 30 else (Color("#c2f7df") if sq.morale > 100 else MORALE_COL)
		if text:
			draw_string(fb, Vector2(x0, y + pitch - 2.0), "사", HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, MORALE_COL)
		if shapes:
			draw_rect(Rect2(bx, y + 3.0, bw2, 2), DB.PAL.ink)
			draw_rect(Rect2(bx, y + 3.0, bw2 * clampf(sq.morale / 100.0, 0, 1), 2), mc)
			if sq.morale > 100.0:      # 11/19 100 을 넘는 몫은 금색으로 덧채운다 (상한 Battle.MORALE_MAX)
				draw_rect(Rect2(bx, y + 3.0, bw2 * clampf((sq.morale - 100.0) / (Battle.MORALE_MAX - 100.0), 0, 1), 2), BattleView.Hud.MORALE_OVER_COL)
		# 고유기 —— 금색 · 끝에 남은 횟수 구슬 (6급 이상 · 기인만. 횟수가 다 떨어지면 회색)
		y += pitch
		if DB.has_ult(sq.cid):
			var lv := view.unit_live(sq.key)
			var n: int = lv[1]
			if text:
				draw_string(fb, Vector2(x0, y + pitch - 2.0), "기", HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, ULT_FULL if n > 0 else Color("#777"))
			var gw := bw2 - (n * 7.0 + 3.0 if n > 0 else 0.0)
			if _waiting(lv):
				if shapes:
					var pb := StyleBoxFlat.new()
					pb.bg_color = Color(DB.PAL.gold, 0.75 + 0.2 * sin(view.clock * 6.0))      # 11/20 폴리싱: 0.3 까지 꺼지면 어두운 「준비」 글씨가 바탕에 묻혔다 —— 0.55 ~ 0.95 로 깜빡인다
					pb.set_corner_radius_all(3)
					draw_style_box(pb, Rect2(bx, y, gw, pitch))
				if text:
					draw_string(fb, Vector2(bx, y + pitch - 1.5), "준비", HORIZONTAL_ALIGNMENT_CENTER, gw, lfs, Color("#1A1508"))
			elif shapes:
				draw_rect(Rect2(bx, y + 2.5, gw, 3), DB.PAL.ink)
				var gc: Color = (ULT_FULL if lv[0] >= 100.0 else ULT_COL) if n > 0 else Color("#555")
				draw_rect(Rect2(bx, y + 2.5, gw * clampf(lv[0] / 100.0, 0, 1), 3), gc)
				if lv[2]:      # 기 모으는 중 —— 가득 찬 막대 위로 빛이 흐른다
					var sx := fposmod(view.clock * 1.6, 1.0) * gw
					draw_rect(Rect2(bx + maxf(0.0, sx - 8.0), y + 2.5, minf(16.0, gw - maxf(0.0, sx - 8.0)), 3), Color(1, 1, 1, 0.75))
			if shapes:
				for i in n:
					var c := Vector2(bx + gw + 6.0 + i * 7.0, y + 4.0)
					draw_circle(c, 3.2, Color(0, 0, 0, 0.7))
					draw_circle(c, 2.4, Color("#ffd257"))

	func _glow_text(t: String) -> void:
		draw_string_outline(DB.title_font(13), Vector2(0, -4), t, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, 4, Color(0, 0, 0, 0.9))
		draw_string(DB.title_font(13), Vector2(0, -4), t, HORIZONTAL_ALIGNMENT_CENTER, size.x, 13, Color("#ffd257"))
