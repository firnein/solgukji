extends Control
## 전투 실험실 (11/5 사용자: 전투 테스트용 툴) —— PC 에서 양쪽 덱을 골라 관전하거나 여러 판을 돌려 본다.
## 실행: tools/전투실험실.bat  (또는 godot --path solgukji_godot res://scenes/battle_lab.tscn)
## 11/28 사용자: 다른 PC 에서도 —— 배포판(EXE · APK) 제목 화면 아래 줄 「전투 실험실」로 들어오고 「← 제목으로」로 나간다.
##   tests/ 는 내보내기에서 빠지므로 scripts/lab · scenes/battle_lab.tscn · data/battle_lab_online.json 으로 옮겼다.
##   나갈 때 창 크기 · 늘이기 · 화면 방향과 엔진 수치(KNOBS · 켜고 끄기) · 키트 스위치를 들어올 때 값으로 되돌린다 —— 게임에 새지 않게.
##   공유 글(scripts/lab/lab_share.gd): 「공유 글 복사」 · 「불러오기」 —— 양쪽 덱 · 진형 · 사기 · 장비 · 키트 강화 · 키트 스위치 · 시드 · 엔진 수치
## 11/28 사용자: "1920×1080 기본 · 신화 스킬 강화도 테스트 · 너무 테스트하기 어려움" —— 화면을 새로 짰다
##   논리 화면 1920×1080 (늘이기 canvas_items). PC 창은 1920×1080, 작업 영역이 작으면 게임처럼 92% 안으로 16:9 를 지켜 줄인다
##   ① 장수 고르기 (왼쪽): 등급 · 병종 · 키트 장수 거르기, 이름 찾기 (Enter = 맨 위 장수를 넣을 쪽에), 여러 명 골라 한 번에 넣기, 최근 쓴 장수,
##      빠른 구성(1:1 · 1:3 … 덱 앞에서부터 남김 · 거울전), 편성 도구 접기(온라인 기록 · 혼합 예시 · 등급별 인원 · 무작위)
##   ② 덱 (A 위 · B 아래): 줄마다 Q W E R P 강화 칸(장수당 최대 2칸, 신화만 —— 「불멸 · 초월 · 기인 키트 켜기」를 켜면 그 등급도), ▲ 순서 · ✕ 빼기,
##      이름을 누르면 선택 → 「선택 칸 교체」. 진형 · 사기 · 장비
##   ③ 돌리기 · 결과: 판 수 바로 고르기 · 시뮬(멈춤) · 관전 · 같은 시드로 다시 · A↔B · 기준 고정(A/B 비교) · 결과표(강화 · 남은 병력 · 막힘 · 패주) · 표 복사(탭 구분)
##   ④ 오른쪽 = 실제 게임 전투 화면 (BattleView)
## 11/29 사용자 "강화시 효과도 적어줘 · 마우스 안 올려도 그냥 보여줘" —— 키트 장수 줄 아래에 Q~P 강화 효과를 늘 적는다 (강화한 칸 ◆ 강조 · 줄을 누르면 그 칸을 강화/풀기),
##   이름을 눌러 고른 줄은 기술 · 하는 일 · 강화 효과를 다 펼친다. 줄 머리 ▾/▸ 로 장수마다, 덱 머리 「모두 접기 / 모두 펼치기」로 한 번에 접는다 (기본 펼침 · 장수별 기억). 결과표 강화 칸도 「◆Q 연참 · R 수엄칠군」(글에 마우스 = 효과)
## 11/29 사용자 "작전은 없으니 삭제" —— 작전 고르기 · 「덱에 맞는 작전」 · 결과표 작전 표시를 뺐다. 전투에는 게임과 같은 「균형」(Share.TAC)
## 11/29 사용자 배치 개편 —— 위 [A 고르기 | A 덱 | B 덱 | B 고르기] (고르기 칸은 쪽마다 따로 · 「적 전용」 기본 끔), 아래 [돌리기 묶음 | 결과], 오른쪽 전장(「전장」 단추 · G 로 접기).
##   덱 줄 강화 효과는 기본 접힘(▸ —— 편 장수는 기억). 단축키는 _input · _help_box (입력 칸에 글쇠가 있으면 가로채지 않는다)
## 11/29 사용자 "편성도구 훨씬 다양한 프리셋" —— 「편성 도구 · 프리셋」 창(분류 탭): 병종 몰빵 · 등급 대결 · 세력 · 인연 · 역할 · 상성 · 온라인 기록(최근 실제 덱) · 혼합 · 저장
##   (scripts/lab/battle_lab_presets.gd). 넣을 곳 A / B / 양쪽을 고른다. 저장은 user://battle_lab_presets.json (이 PC 실험실 전용)
##   강화는 전투 정책 policy["kit"] = {"A": {카드: [칸 …]}, "B": …} 로 들어간다 (Share.side_dict 가 쪽 사전에 "kit" 를 싣고 Run.policy_for 가 옮긴다)

const FORMS := ["eorin", "hagik", "bongsi", "anwol", "bangwon", "anhaeng", "chuhaeng", "jangsa"]
const Decks := preload("res://scripts/lab/battle_lab_decks.gd")
const Share := preload("res://scripts/lab/lab_share.gd")
const Kit := preload("res://scripts/kit.gd")      # 장수 키트 (class_name 없이)
const Presets := preload("res://scripts/lab/battle_lab_presets.gd")
const Profile := preload("res://scripts/lab/lab_profile.gd")      # 11/29 우클릭 장수 프로필 카드
const SAVE_FILE := "user://battle_lab_presets.json"
const BASE := Vector2i(1920, 1080)
const RECENT_FILE := "user://battle_lab_recent.json"
const RECENT_MAX := 16
const TOGGLES := [["병종 역할", "tag_roles"], ["고유기", "ults_enabled"], ["인연 합동", "inyeon_enabled"], ["특기", "passives_enabled"], ["위세", "aura_enabled"]]
const KNOBS := [      # [이름, 객체, 속성, 최소, 최대, 칸]
	["책략 배율 int_mul", "RtBattle", "int_mul", 0.1, 3.0, 0.05],
	["근접 배율 near_mul", "RtBattle", "near_mul", 0.5, 3.0, 0.05],
	["원거리 배율 far_mul", "RtBattle", "far_mul", 0.3, 2.0, 0.05],
	["기병 돌격 cav_charge", "RtBattle", "cav_charge", 0.5, 3.0, 0.05],
	["궁병 사거리 bow_range", "RtBattle", "bow_range", 80.0, 500.0, 5.0],
	["책략 사거리 cast_range", "RtBattle", "cast_range", 80.0, 500.0, 5.0],
	["신화 능력치 myth_power", "Battle", "myth_power", 0.8, 2.0, 0.05],
	["책략 병력 피해 int_troop", "Battle", "int_troop", 0.5, 3.0, 0.05],
	["인연 합동 상한 배수", "Battle", "inyeon_cap_mul", 0.5, 5.0, 0.1],
]
const QUICK := [[1, 1], [1, 2], [1, 3], [1, 5], [3, 3]]
const GAMES := [1, 10, 20, 50, 100]
const COL_A := Color("#d8b56a")
const COL_B := Color("#e07a6a")
const COL_DIM := Color("#8b93a6")
const COL_OK := Color("#a4d9c4")
const COL_WARN := Color("#e9bb7a")

var side := {}           # "A" / "B" -> {deck, kit: {카드: [칸]}, form, morale, equip, sel, list(= 공용 후보 목록), deck_list(줄 상자), …}
var view: BattleView
var _style_btn: OptionButton
var out: RichTextLabel
var seed_box: SpinBox
var seed_rand: CheckBox
var games_box: SpinBox
var _busy := false
var _cancel := false
var _knob_def := {}
var _online := {}
var _online_folder := Decks.ONLINE_DIR
var _online_pick: OptionButton
var _preset_pick: OptionButton
var _online_status: Label
var _pair_status: Label
var _knob_box := {}      # 수치 이름 -> SpinBox / CheckBox (공유 글을 불러오면 칸도 맞춘다)
var _win0 := {}          # 들어올 때 창 상태 —— 나갈 때 되돌린다
var _kit0 := {}          # 들어올 때 키트 점검용 static —— 나갈 때 되돌린다
var _kit_all := false    # 「불멸 · 초월 · 기인 키트 켜기」
var _kit_all_box: CheckBox
var _paste: LineEdit
var _expect := {}        # 불러온 공유 글의 결과 —— 같은 설정으로 관전하면 맞춰 본다
var _expect_sig := ""
var _watch_sig := ""
var _last := {}          # 마지막 관전 결과 {sig, r}
# 장수 고르기 (양쪽이 같이 쓴다)
var _pk := {}            # 11/29 사용자 "장수 고르기 목록을 두 개" —— "A" / "B" -> {flt: {tier, tag, foe}, search: LineEdit, list: ItemList}
var _target := "A"       # 두 번 누르기 · Enter · 최근 장수를 넣을 쪽
var _target_lbl: Label
var _recent: Array = []
var _recent_box: HFlowContainer
var _sim_btn: Button
var _again_btn: Button
var _last_action := ""   # "sim" / "watch" —— 「같은 시드로 다시」
var _last_seed := 1
var _cur := {}           # 지금 결과 요약 {title, wr, turns, la, lb, n}
var _base := {}          # 기준으로 고정한 결과 요약 —— 다음 결과와 견준다
var _base_lbl: Label
var _plain := ""         # 결과표 (탭 구분 글) —— 「결과 복사」
var _opened := {}        # 11/29 사용자 "접기 펼치기는 해줘라" → (같은 날) "기본으로 모두 접힘" —— 강화 효과를 편 장수 {"A:카드": true}. 덱을 다시 그려도 실험실 안에서는 남는다
var _view_box: Control   # 오른쪽 전장 (위 줄 「전장」 단추로 접는다)
var _view_btn: Button
var _help: Control       # 단축키 안내 (? 키)
var _esc_at := -10000    # Esc 두 번 = 제목으로
# 편성 도구 · 프리셋 창
var _tools: Control
var _tools_tabs: TabContainer
var _tools_msg: RichTextLabel
var _tools_sum: Label
var _ptarget := "A"      # 프리셋 넣을 곳 "A" / "B" / "AB"
var _ptarget_btn := {}
var _prng := RandomNumberGenerator.new()
var _p_grade: OptionButton      # 병종 몰빵 등급
var _p_count: OptionButton      # 병종 몰빵 인원
var _p_tag_a: OptionButton
var _p_tag_b: OptionButton
var _p_cap: OptionButton        # 세력 · 인연 등급 상한
var _p_iy: OptionButton
var _p_rcap: OptionButton       # 역할 등급 상한
var _p_ctr: OptionButton
var _p_ctr_n: OptionButton
var _p_ctr_down: OptionButton
var _p_ctr_up: CheckBox
var _counters: Array = []
var _recent_list: ItemList
var _recent_rows: Array = []
var _recent_status: Label
var _save_name: LineEdit
var _save_list: ItemList
var _saved := {}
var _prof: Control       # 우클릭 장수 프로필 카드 덮개 (바깥 클릭 · Esc · 다시 우클릭으로 닫힘)
var _prof_k := ""        # 지금 띄운 장수 (점검용)


func _ready() -> void:
	_fit_window()
	_kit0 = {"immortal": Kit.immortal, "trans": Kit.trans, "kiin": Kit.kiin, "up_any": Kit.up_any}
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0d111b")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var top := VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	top.offset_left = 8
	top.offset_top = 6
	top.offset_right = -8
	top.offset_bottom = -8
	top.add_theme_constant_override("separation", 6)
	add_child(top)
	for cp in ["A", "B"]:
		side[cp] = {"deck": [], "kit": {}, "form": "eorin", "morale": 100, "equip": true, "sel": -1}
	_prng.randomize()
	top.add_child(_top_bar())
	_tools = _tools_overlay()      # 편성 도구 창 —— 덱 줄이 혼합 칸을 읽으므로 먼저 만들고, 맨 위에 그리게 아래에서 붙인다
	# 11/29 배치 —— 왼쪽 큰 칸 [A 고르기 | A 덱 | B 덱 | B 고르기] 위, [돌리기 · 결과] 아래 / 오른쪽 전장 (접을 수 있다)
	var root := HBoxContainer.new()
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 8)
	top.add_child(root)
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 8)
	root.add_child(main)
	var up := HBoxContainer.new()
	up.size_flags_vertical = Control.SIZE_EXPAND_FILL
	up.size_flags_stretch_ratio = 1.4
	up.add_theme_constant_override("separation", 8)
	main.add_child(up)
	up.add_child(_picker_col("A"))
	up.add_child(_deck_scroll("A"))
	up.add_child(_deck_scroll("B"))
	up.add_child(_picker_col("B"))
	var low := _run_col()
	low.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(low)
	for cp in ["A", "B"]:
		side[cp].list = _pk[cp].list
	_set_target("A")
	var vp := PanelContainer.new()
	vp.custom_minimum_size = Vector2(440, 0)
	_view_box = vp
	root.add_child(vp)
	view = BattleView.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vp.add_child(view)
	view.ended.connect(func(res, _inp): _report([res], "관전 결과 · 시드 %d" % _last_seed); _watched(res))
	view.unit_requested.connect(func(key): _profile_squad(str(key), get_viewport().get_mouse_position()))      # 전장 메달 꾹 누르기도 같은 카드
	add_child(_tools)
	_help = _help_box()
	add_child(_help)
	_prof = Control.new()
	_prof.name = "ProfileLayer"
	_prof.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_prof.mouse_filter = Control.MOUSE_FILTER_STOP
	_prof.visible = false
	_prof.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed: _close_profile(); accept_event())
	add_child(_prof)
	_load_saved()
	_load_recent()
	await get_tree().process_frame
	Settings.load_cfg()      # 11/6 사용자: 실험실에서 전투 설정(화풍 · 품질)을 바꿀 수 없다 —— 게임 설정을 읽고 위 줄에서 바꾼다
	# 11/11 사용자: 실험실도 기본 타입2 —— 저장된 설정이 무엇이든 시작은 타입2 (저장하지 않는다. 위 줄에서 바꾸면 그때 저장)
	Settings.type2 = true
	Settings.war_painting = true
	Settings.sumuk = false
	Settings.dots = false
	if _style_btn != null:
		_style_btn.selected = 2
	view.apply_style()
	Settings.apply()
	Settings.apply_port(view.port)
	_reload_online()
	_apply_preset()
	if side.A.deck.is_empty() or side.B.deck.is_empty():
		_preset_pick.select(1)
		_apply_preset()
	_say("양쪽 「장수 고르기」에서 장수를 넣고(두 번 누르기 · Enter), 키트 줄의 Q W E R P 로 강화 칸을 찍은 뒤 「시뮬」(Space) · 「관전」(Enter). 단축키는 ? 키.")
	_dev_args()


## 논리 화면 1920×1080. PC 창은 1920×1080 —— 작업 영역이 작으면 게임(game_screen._fit_pc_window)처럼 92% 안으로 16:9 를 지켜 줄이고 가운데에
func _fit_window() -> void:
	var win := get_window()
	_win0 = {"mode": win.content_scale_mode, "size": win.size, "pos": win.position, "cs": win.content_scale_size,
		"aspect": win.content_scale_aspect, "wmode": win.mode, "orient": DisplayServer.screen_get_orientation()}
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_size = BASE
	if OS.has_feature("mobile"):      # 휴대폰 —— 가로로 돌리고 넓은 논리 화면을 줄여 담는다
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)
		return
	if win.mode != Window.MODE_WINDOWED:
		return
	var area := DisplayServer.screen_get_usable_rect(win.current_screen)
	var sz := BASE
	if area.size.x > 0 and (area.size.x < BASE.x or area.size.y < BASE.y):
		var k := minf(area.size.x * 0.92 / BASE.x, area.size.y * 0.92 / BASE.y)
		sz = Vector2i(roundi(BASE.x * k), roundi(BASE.y * k))
	win.size = sz
	if area.size.x > 0:
		win.position = area.position + (area.size - sz) / 2


## 제목 화면으로 —— 창 · 엔진 수치 · 키트 스위치는 _exit_tree 가 되돌린다
func _to_title() -> void:
	get_tree().change_scene_to_file.call_deferred(ProjectSettings.get_setting("application/run/main_scene", "res://scenes/game.tscn"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:      # Android 뒤로
		_to_title()


func _exit_tree() -> void:
	_cancel = true
	for k in _knob_def:
		_kset(k, _knob_def[k])
	if not _kit0.is_empty():
		Kit.immortal = _kit0.immortal
		Kit.trans = _kit0.trans
		Kit.kiin = _kit0.kiin
		Kit.up_any = _kit0.up_any
	if _win0.is_empty():
		return
	var win := get_window()
	win.content_scale_mode = _win0.mode
	win.content_scale_size = _win0.cs
	win.content_scale_aspect = _win0.aspect
	if OS.has_feature("mobile"):
		DisplayServer.screen_set_orientation(_win0.orient)
	elif win.mode == Window.MODE_WINDOWED and _win0.wmode == Window.MODE_WINDOWED:
		win.size = _win0.size
		win.position = _win0.pos


## 점검용 —— --gauto=watch|sim --preset=0(온라인)|1~5(혼합) --games=판 --gshare=공유 글 --gshot=경로 --after=초 --gpos=x,y
##   --gdeck=A:카드,카드;B:카드 --gtools=탭 번호(편성 도구 창을 그 탭으로 연다) --ghelp(단축키 안내) --gview=0(전장 접기) --gfold=A1,B0(그 줄 강화 효과 펴기 —— 기본 접힘) --gsel=A0(그 줄을 고른다 —— 키트 상세) --gkitall(불멸 · 초월 · 기인 강화 칸 열기) --gup=A0:qr(그 줄 강화)
func _dev_args() -> void:
	var a := {}
	for x in OS.get_cmdline_user_args():
		var kv := x.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if a.has("games"): games_box.value = int(a.games)
	if a.has("gpos"):
		var coordinates := str(a.gpos).split(",")
		if coordinates.size() == 2:
			get_window().position = Vector2i(int(coordinates[0]), int(coordinates[1]))
	if a.has("preset"):
		_preset_pick.select(clampi(int(a.preset), 0, _preset_pick.item_count - 1))
		_apply_preset()
	if a.has("gshare"):
		_share_load(str(a.gshare))
	if a.has("gdeck"):      # A:c177,c178;B:L02 —— 그 카드들로
		for part in str(a.gdeck).split(";"):
			var pp := part.split(":")
			if pp.size() == 2 and side.has(pp[0]):
				_put_deck(pp[0], Array(pp[1].split(",")).filter(func(k): return DB.C.has(k)))
	if a.has("gkitall"):
		_set_kit_all(true)
	if a.has("gup"):
		var gp := str(a.gup).split(":")
		var gcp := gp[0].left(1)
		var gi := int(gp[0].substr(1))
		if side.has(gcp) and gi < side[gcp].deck.size() and gp.size() == 2:
			for ch in gp[1]:
				_toggle_kit(gcp, side[gcp].deck[gi], ch, true)
	if a.has("gfold"):      # A1,B0 —— 그 줄 강화 효과 펴기 (기본 접힘)
		for f in str(a.gfold).split(","):
			if side.has(f.left(1)) and int(f.substr(1)) < side[f.left(1)].deck.size():
				_toggle_fold(f.left(1), side[f.left(1)].deck[int(f.substr(1))])
	if a.has("gsel"):
		var gs := str(a.gsel)
		if side.has(gs.left(1)):
			_select_slot.call_deferred(gs.left(1), int(gs.substr(1)))
	if a.has("ghelp"):
		_help.visible = true
	if a.has("gview") and a.gview == "0":
		_toggle_view()
	if a.has("gtools"):
		_open_tools(int(a.gtools))
	match a.get("gauto", ""):
		"watch": _watch()
		"sim": _sim()
	if a.has("gshot"):
		await get_tree().create_timer(float(a.get("after", "3"))).timeout
		get_viewport().get_texture().get_image().save_png(a.gshot)
		get_tree().quit()


# ───────── 작은 도움 ─────────

func _btn(text: String, cb: Callable, fs := 14, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", fs)
	if tip != "":
		b.tooltip_text = tip
	b.pressed.connect(cb)
	return b


func _lbl(text: String, fs := 13, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	if col != Color.WHITE:
		l.add_theme_color_override("font_color", col)
	return l


func _panel(child: Control, border := Color(0, 0, 0, 0)) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.flat(Color("#151b28"), border, 1 if border.a > 0 else 0, 4, 8))
	p.add_child(child)
	return p


## 접는 칸 —— 머리 단추를 누르면 몸을 보이고 숨긴다
func _fold(title: String, body: Control, open := false) -> VBoxContainer:
	var v := VBoxContainer.new()
	var b := Button.new()
	b.toggle_mode = true
	b.button_pressed = open
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", 13)
	b.text = ("▾ " if open else "▸ ") + title
	body.visible = open
	b.toggled.connect(func(on): body.visible = on; b.text = ("▾ " if on else "▸ ") + title)
	v.add_child(b)
	v.add_child(body)
	return v


func _side_name(cp: String) -> String:
	return "아군 A" if cp == "A" else "적군 B"


# ───────── 위 줄 ─────────

func _top_bar() -> Control:
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 6)
	hr.add_child(_btn("← 제목으로", _to_title, 14))
	var h := _lbl("  전투 실험실  ", 20, COL_A)
	hr.add_child(h)
	hr.add_child(_btn("공유 글 복사", _share_copy, 14, "양쪽 덱 · 진형 · 사기 · 장비 · 키트 강화 · 키트 스위치 · 시드 · 엔진 수치를 한 줄 글로 복사한다. 받은 사람이 「불러오기」하면 같은 전투"))
	hr.add_child(_btn("불러오기", func(): _share_load(_paste.text if _paste.text.strip_edges() != "" else DisplayServer.clipboard_get()), 14, "옆 칸에 붙인 글을, 칸이 비었으면 클립보드의 글을 읽는다"))
	_paste = LineEdit.new()
	_paste.placeholder_text = "받은 공유 글 붙여넣기 (비우면 클립보드)"
	_paste.clear_button_enabled = true
	_paste.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hr.add_child(_paste)
	# 전장 화풍 · 품질 (게임 설정과 같은 파일에 저장 —— 3D ↔ 2D 는 다음 관전부터)
	hr.add_child(_lbl("화풍", 13, COL_DIM))
	var style := OptionButton.new()
	_style_btn = style
	for nm in ["기본 3D", "수묵", "타입2 (전쟁삽화)", "점묘 (2D)"]:
		style.add_item(nm)
	style.selected = 2 if Settings.type2 else (1 if Settings.sumuk else (3 if Settings.dots else 0))
	style.tooltip_text = "3D ↔ 2D 는 다음 관전부터"
	style.item_selected.connect(func(i):
		Settings.sumuk = i == 1
		Settings.type2 = i == 2
		Settings.dots = i == 3
		Settings.save_cfg()
		view.apply_style())
	hr.add_child(style)
	hr.add_child(_lbl("품질", 13, COL_DIM))
	var qual := OptionButton.new()
	for nm in Settings.QUALITY_N:
		qual.add_item(nm)
	qual.selected = clampi(Settings.quality, 0, 2)
	qual.item_selected.connect(func(i):
		Settings.quality = i
		Settings.apply()
		Settings.apply_port(view.port)
		Settings.save_cfg())
	hr.add_child(qual)
	_view_btn = _btn("전장 ▸", _toggle_view, 13, "오른쪽 전장 미리보기를 접고 편다 (G)")
	hr.add_child(_view_btn)
	hr.add_child(_btn("단축키 ?", _toggle_help, 13, "단축키 안내 (? 키)"))
	return hr


# ───────── ① 장수 고르기 ─────────

## 장수 고르기 —— 쪽마다 하나 (각자 등급 · 병종 거르기 · 찾기 · 넣기). 두 번 누르기 · Enter = 그 쪽 덱에
func _picker_col(cp: String) -> Control:
	var col := COL_A if cp == "A" else COL_B
	var pk := {"flt": {"tier": 0, "tag": "", "foe": false}}      # 11/29 사용자: 「적 전용」 기본 끔
	_pk[cp] = pk
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.add_child(_lbl("%s 장수 고르기" % _side_name(cp), 16, col))
	var fr := HBoxContainer.new()
	var tier := OptionButton.new()
	tier.add_item("모든 등급", 0)
	tier.add_item("키트 장수", 98)      # 키트(Q~P) 칸이 있는 장수만 —— 스위치를 켜면 불멸 · 초월 · 기인도
	tier.add_item("기인", 99)      # 11/11 사용자: 실험실에 기인이 안 보인다 —— 기인은 등급이 전설로 같아 목록에 섞여 있었다. 따로 거르기
	for t in range(8, 0, -1):
		if DB.TIER.has(t):
			tier.add_item(DB.TIER[t].n, t)
	tier.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tier.item_selected.connect(func(i): pk.flt.tier = tier.get_item_id(i); _fill_picker(cp))
	fr.add_child(tier)
	var tag := OptionButton.new()
	tag.add_item("모든 병종")
	for tg in DB.D.TAGORDER:
		tag.add_item(tg)
	tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tag.item_selected.connect(func(i): pk.flt.tag = "" if i == 0 else tag.get_item_text(i); _fill_picker(cp))
	fr.add_child(tag)
	v.add_child(fr)
	var sr := HBoxContainer.new()
	var search := LineEdit.new()
	search.placeholder_text = "이름 찾기 (F)"
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_changed.connect(func(_t): _fill_picker(cp))
	search.text_submitted.connect(func(_t): _add_picked(cp, true))
	pk["search"] = search
	sr.add_child(search)
	var foe := CheckBox.new()
	foe.text = "적 전용"
	foe.button_pressed = false
	foe.add_theme_font_size_override("font_size", 12)
	foe.tooltip_text = "토벌 적 전용 카드도 목록에"
	foe.toggled.connect(func(on): pk.flt.foe = on; _fill_picker(cp))
	sr.add_child(foe)
	v.add_child(sr)
	var list := ItemList.new()
	list.select_mode = ItemList.SELECT_MULTI
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.custom_minimum_size.y = 120
	list.add_theme_font_size_override("font_size", 13)
	list.tooltip_text = "두 번 누르면 %s 덱에 · Ctrl/Shift 로 여러 명 골라 아래 단추로 한 번에" % _side_name(cp)
	list.item_activated.connect(func(i): _add(cp, str(list.get_item_metadata(i))))
	list.gui_input.connect(func(ev):      # 우클릭 = 그 장수 프로필 카드 (좌클릭 고르기 · 두 번 누르기는 그대로)
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			var at := list.get_item_at_position(ev.position, true)
			if at >= 0:
				open_profile(str(list.get_item_metadata(at)), "", -1, list.get_global_transform_with_canvas() * ev.position)
				list.accept_event())
	pk["list"] = list
	v.add_child(list)
	var add_row := HBoxContainer.new()
	var ba := _btn(("◀ A 덱에 넣기" if cp == "A" else "B 덱에 넣기 ▶"), func(): _add_picked(cp), 14, "고른 장수(여럿 가능)를 %s 덱에" % _side_name(cp))
	ba.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ba.add_theme_color_override("font_color", col)
	add_row.add_child(ba)
	add_row.add_child(_btn("교체", func(): _replace_selected(cp), 13, "덱에서 이름을 눌러 고른 줄을 이 목록에서 고른 장수로"))
	v.add_child(add_row)
	var p := _panel(v, Color(col, 0.25))
	p.custom_minimum_size.x = 250
	_fill_picker.call_deferred(cp)
	return p


## 혼합 · 무작위 탭 (예전 「편성 도구」 접힘의 아래 칸)
func _mix_tab() -> Control:
	var v := VBoxContainer.new()
	for cp in ["A", "B"]:
		v.add_child(_lbl(_side_name(cp), 13, COL_A if cp == "A" else COL_B))
		v.add_child(_mix_controls(cp))
		var r3 := HFlowContainer.new()
		for t in [8, 7, 6, 5, 4, 3]:
			r3.add_child(_btn("무작위 " + DB.TIER[t].n, func(): _random(cp, t), 11))
		r3.add_child(_btn("무작위 기인", func(): _random_kiin(cp), 11))
		v.add_child(r3)
	return v


func _set_target(cp: String) -> void:
	_target = cp
	if _target_lbl != null:
		_target_lbl.text = "넣을 쪽 %s (Tab)" % _side_name(cp)
		_target_lbl.add_theme_color_override("font_color", COL_A if cp == "A" else COL_B)
	for c in ["A", "B"]:
		if side.has(c) and side[c].has("target_btn"):
			side[c].target_btn.set_pressed_no_signal(c == cp)


func _cards(cp := "A") -> Array:
	var pk: Dictionary = _pk.get(cp, {})
	var flt: Dictionary = pk.get("flt", {"tier": 0, "tag": "", "foe": false})
	var q: String = pk.search.text.strip_edges() if pk.has("search") else ""
	var ks := DB.C.keys().filter(func(k):
		var c: Dictionary = DB.C[k]
		if c.kind == "retired": return false
		if DB.is_foe(k) and not flt.foe: return false
		if flt.tier == 99:
			if c.kind != "kiin": return false
		elif flt.tier == 98:
			if not Kit.on(k): return false
		elif flt.tier > 0 and (c.tier != flt.tier or c.kind == "kiin"): return false
		if flt.tag != "" and c.tag != flt.tag: return false
		if q != "" and not c.name.contains(q): return false
		return true)
	ks.sort_custom(func(a, b):
		var ka: bool = DB.C[a].kind == "kiin"
		var kb: bool = DB.C[b].kind == "kiin"
		if ka != kb: return ka      # 기인은 맨 위
		if DB.C[a].tier != DB.C[b].tier: return DB.C[a].tier > DB.C[b].tier
		return DB.C[a].name < DB.C[b].name)
	return ks


func _label(k: String) -> String:
	var c: Dictionary = DB.C[k]
	return "[%s] %s · %s%s%s" % [DB.tier_name(k), c.name, c.tag, "  ◆키트" if Kit.on(k) else "", "  (적)" if DB.is_foe(k) else ""]


## 후보 목록 (양쪽이 같이 쓴다 —— 예전 이름 _fill(cp) 도 남긴다)
func _fill(cp := "") -> void:
	_fill_picker(cp)


## 후보 목록 —— cp 가 비면 양쪽
func _fill_picker(cp := "") -> void:
	for c in (["A", "B"] if cp == "" else [cp]):
		if not _pk.has(c) or not _pk[c].has("list"):
			continue
		var list: ItemList = _pk[c].list
		list.clear()
		for k in _cards(c):
			var i := list.add_item(_label(k))
			list.set_item_metadata(i, k)
			list.set_item_custom_fg_color(i, DB.tier_color(k))


## 후보에서 고른 장수들을 그 쪽 덱에 (고른 것이 없고 first 면 목록 맨 위 한 명)
func _add_picked(cp: String, first := false) -> void:
	var list: ItemList = _pk[cp].list
	var sel: PackedInt32Array = list.get_selected_items()
	if sel.is_empty() and first and list.item_count > 0:
		sel = PackedInt32Array([0])
	if sel.is_empty():
		_say("%s 후보 목록에서 장수를 골라 주세요 (Ctrl · Shift 로 여러 명)." % _side_name(cp))
		return
	for i in sel:
		if side[cp].deck.size() >= 9:
			_say("덱은 9장까지")
			break
		_add(cp, str(list.get_item_metadata(i)))


func _add(cp: String, k: String) -> void:
	var s: Dictionary = side[cp]
	if s.deck.size() >= 9:
		_say("덱은 9장까지")
		return
	s.deck.append(k)
	_remember(k)
	_fill_deck(cp)


func _quick(na: int, nb: int) -> void:
	for cp in ["A", "B"]:
		var n := na if cp == "A" else nb
		var s: Dictionary = side[cp]
		if s.deck.size() > n:
			s.deck = s.deck.slice(0, n)
		s.sel = -1
		_fill_deck(cp)
	_say("빠른 구성 %d : %d —— 모자라면 후보에서 더 넣으세요." % [na, nb])


func _mirror() -> void:
	for key in ["deck", "form", "morale", "equip"]:
		side.B[key] = side.A[key].duplicate() if side.A[key] is Array else side.A[key]
	side.B.kit = {}
	_sync_side_controls("B")
	_fill_deck("B")
	_say("거울전 —— 적군을 아군과 같은 편성으로 (강화 없음). 한쪽만 강화 칸을 찍어 견주세요.")


# 최근 쓴 장수 (이 PC 에만 —— 못 읽어도 빈 목록)
func _load_recent() -> void:
	var f := FileAccess.open(RECENT_FILE, FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Array:
			_recent = d.filter(func(k): return DB.C.has(str(k))).map(func(k): return str(k)).slice(0, RECENT_MAX)
	_fill_recent()


func _remember(k: String) -> void:
	_recent.erase(k)
	_recent.push_front(k)
	_recent = _recent.slice(0, RECENT_MAX)
	_fill_recent()
	var f := FileAccess.open(RECENT_FILE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_recent))


func _fill_recent() -> void:
	if _recent_box == null:
		return
	for c in _recent_box.get_children():
		_recent_box.remove_child(c)
		c.queue_free()
	for k in _recent:
		var nm: String = str(DB.C[k].name).split(" ")[-1]
		var b := _btn(nm, func(): _add(_target, k), 12, _label(k))
		b.add_theme_color_override("font_color", DB.tier_color(k))
		_recent_box.add_child(b)


func _mix_controls(cp: String) -> Control:
	var box := VBoxContainer.new()
	box.add_child(_lbl("혼합 등급 · 인원 수를 바꾸고 다시 뽑기", 12))
	var grid := GridContainer.new()
	grid.columns = 6
	side[cp]["mix"] = []
	for grade in Decks.GRADES:
		grid.add_child(_lbl("기인" if grade == 99 else DB.TIER[grade].n, 11))
		var count := SpinBox.new()
		count.max_value = 9
		count.custom_minimum_size.x = 48
		count.get_line_edit().add_theme_font_size_override("font_size", 12)
		count.value_changed.connect(func(_x): _mix_changed(cp))
		side[cp].mix.append(count)
		grid.add_child(count)
	box.add_child(grid)
	var row := HBoxContainer.new()
	var generate := _btn("이 구성으로 다시 뽑기", func(): _random_mix(cp), 12)
	side[cp]["mix_button"] = generate
	row.add_child(generate)
	var total := _lbl("", 12)
	side[cp]["mix_total"] = total
	row.add_child(total)
	box.add_child(row)
	return box


func _mix_counts(cp: String) -> Array:
	return (side[cp].mix as Array).map(func(box): return int(box.value))


func _mix_changed(cp: String) -> void:
	var total := 0
	for count in _mix_counts(cp):
		total += count
	side[cp].mix_total.text = "%d / 9장" % total
	side[cp].mix_total.modulate = Color("#ff8878") if total > 9 else Color.WHITE
	side[cp].mix_button.disabled = total < 1 or total > 9


func _random_mix(cp: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var target := Decks.pv(side.A.deck) if cp == "B" and not side.A.deck.is_empty() else -1
	var deck := Decks.make_mix(_mix_counts(cp), rng, target)
	if deck.is_empty():
		_say("혼합 인원은 1~9장이어야 하며 등급별 후보 수를 넘을 수 없습니다.")
		return
	side[cp].deck = deck
	_fill_deck(cp)


func _replace_selected(cp: String) -> void:
	var s: Dictionary = side[cp]
	var list: ItemList = s.list
	var candidate: PackedInt32Array = list.get_selected_items()
	if s.sel < 0 or s.sel >= s.deck.size() or candidate.is_empty():
		_say("덱에서 바꿀 장수(이름 누르기)와 후보 목록의 장수를 각각 골라 주세요.")
		return
	var k := str(list.get_item_metadata(candidate[0]))
	s.deck[s.sel] = k
	_remember(k)
	_fill_deck(cp)


## 덱 줄 고르기 (교체할 칸) —— 같은 줄을 다시 누르면 풀린다
func _select_slot(cp: String, i: int) -> void:
	side[cp].sel = -1 if side[cp].sel == i else i
	_fill_deck(cp)


## 11/11 기인 9장 무작위 (기인 카드가 9장보다 적으면 그만큼)
func _random_kiin(cp: String) -> void:
	var s: Dictionary = side[cp]
	var pool := DB.C.keys().filter(func(k): return DB.is_kiin(k))
	pool.shuffle()
	s.deck = pool.slice(0, 9)
	_fill_deck(cp)


func _random(cp: String, t: int) -> void:
	var s: Dictionary = side[cp]
	var pool := DB.by_tier(t).filter(func(k): return not DB.is_kiin(k) and DB.C[k].kind != "retired")
	pool.shuffle()
	s.deck = pool.slice(0, 9)
	_fill_deck(cp)


# ───────── ② 덱 (A 위 · B 아래) ─────────

func _deck_scroll(cp: String) -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.x = 400
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var b := _side_box(cp)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(b)
	return scroll


func _side_box(cp: String) -> Control:
	var s: Dictionary = side[cp]
	var col := COL_A if cp == "A" else COL_B
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var hr := HBoxContainer.new()
	hr.add_child(_lbl("아군 (A)" if cp == "A" else "적군 (B)", 17, col))
	var sum := _lbl("", 12, COL_DIM)
	sum.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum.clip_text = true
	s["sum"] = sum
	hr.add_child(sum)
	var tb := Button.new()
	tb.toggle_mode = true
	tb.text = "넣을 쪽"
	tb.add_theme_font_size_override("font_size", 12)
	tb.tooltip_text = "최근 쓴 장수 · 편성 단축키(Tab 으로 바꾼다)가 이 덱에 넣는다"
	tb.pressed.connect(func(): _set_target(cp))
	hr.add_child(_btn("접기 ▸", func(): _fold_all(cp, true), 12, "모두 접기 —— 이 덱 키트 장수의 Q~P 강화 효과를 모두 접는다 (줄 머리 ▸ 로 하나씩 편다)"))
	hr.add_child(_btn("펼치기 ▾", func(): _fold_all(cp, false), 12, "모두 펼치기 —— 이 덱 키트 장수의 Q~P 강화 효과를 모두 편다"))
	s["target_btn"] = tb
	hr.add_child(tb)
	v.add_child(hr)
	var sub := _lbl("", 11, COL_DIM)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s["sub"] = sub
	v.add_child(sub)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 2)
	s["deck_list"] = rows
	v.add_child(rows)
	var br := HBoxContainer.new()
	br.add_child(_btn("선택 칸 교체", func(): _replace_selected(cp), 12, "덱에서 이름을 눌러 고른 줄을 후보 목록에서 고른 장수로"))
	br.add_child(_btn("1장만", func(): side[cp].deck = side[cp].deck.slice(0, 1); side[cp].sel = -1; _fill_deck(cp), 12, "맨 앞 장수만 남긴다"))
	br.add_child(_btn("비우기", func(): side[cp].deck.clear(); side[cp].sel = -1; _fill_deck(cp), 12))
	br.add_child(_btn("강화 지우기", func(): side[cp].kit = {}; _fill_deck(cp), 12))
	v.add_child(br)
	# 진형 · 사기 · 장비
	var r1 := HBoxContainer.new()
	var fo := OptionButton.new()
	for f in FORMS:
		fo.add_item(DB.FORM[f].n if DB.FORM.has(f) else f)
	fo.item_selected.connect(func(i): s.form = FORMS[i])
	s["form_btn"] = fo
	r1.add_child(fo)
	r1.add_child(_lbl(" 사기", 13))
	var mo := SpinBox.new()
	mo.min_value = 10
	mo.max_value = 150
	mo.value = 100
	mo.value_changed.connect(func(x): s.morale = int(x))
	s["morale_box"] = mo
	r1.add_child(mo)
	var eq := CheckBox.new()
	eq.text = "장비"
	eq.button_pressed = true
	eq.toggled.connect(func(on): s.equip = on)
	s["equip_box"] = eq
	r1.add_child(eq)
	v.add_child(r1)
	return _panel(v, Color(col, 0.35))


func _ups(cp: String, k: String) -> Array:
	var v = side[cp].kit.get(k, [])
	return v if v is Array else []


func _toggle_kit(cp: String, k: String, slot: String, on: bool) -> void:
	var kit: Dictionary = side[cp].kit
	var have: Array = _ups(cp, k).duplicate()
	if on and (not Kit.can_up(k) or Kit.cell(k, slot).is_empty()):      # 강화할 수 없는 장수 · 없는 칸 (단추는 이미 꺼져 있다)
		_fill_deck.call_deferred(cp)
		return
	if on and not have.has(slot) and have.size() < Kit.MAX_UP:
		have.append(slot)
	elif not on:
		have.erase(slot)
	if have.is_empty():
		kit.erase(k)
	else:
		kit[k] = have
	_fill_deck.call_deferred(cp)


## 그 칸 설명 (단추 풍선 도움말)
func _slot_tip(k: String, slot: String) -> String:
	var cl := Kit.cell(k, slot)
	var df := Kit.slot_def(k, slot)
	var t := "%s %s · %s" % [Kit.SLOT_N[slot], str(cl.get("n", df.get("name", ""))), Kit.SLOT_KIND[slot]]
	var tx := UI.kit_text(k, slot)      # 11/29 수치 줄이 붙은 글 (정보창과 같다)
	if str(tx.get("d", "")) != "":
		t += "\n" + str(tx.d)
	if str(tx.get("up_n", "")) != "":
		t += "\n강화 「%s」 —— %s" % [str(tx.up_n), str(tx.up_d)]
	return t


func _fill_deck(cp: String) -> void:
	var s: Dictionary = side[cp]
	for key in s.kit.keys():      # 덱에서 빠졌거나 지금 강화할 수 없는 장수의 강화는 버린다
		if not s.deck.has(key) or not Kit.can_up(key):
			s.kit.erase(key)
	if s.sel >= s.deck.size():
		s.sel = -1
	var rows: VBoxContainer = s.deck_list
	for c in rows.get_children():
		rows.remove_child(c)
		c.queue_free()
	var tr := 0
	var pv := 0
	var ups_n := 0
	for i in s.deck.size():
		var k: String = s.deck[i]
		tr += int(DB.C[k].tr)
		pv += int(DB.C[k].pv)
		rows.add_child(_deck_row(cp, i, k))
		ups_n += _ups(cp, k).size()
	if s.deck.is_empty():
		rows.add_child(_lbl("  (비었다 —— 왼쪽 후보에서 넣으세요)", 13, COL_DIM))
	s.sum.text = "  %d장 · PV %d · 강화 %d칸" % [s.deck.size(), pv, ups_n]
	s.sub.text = "병력 %s · %s · %s" % [_num(tr), Decks.summary(s.deck), Presets.roles_text(s.deck)]
	var counts := Decks.counts_of(s.deck)
	for i in counts.size():
		s.mix[i].set_value_no_signal(counts[i])
	_mix_changed(cp)
	_update_pair_status()
	_update_tools_sum()


func _deck_row(cp: String, i: int, k: String) -> Control:
	var s: Dictionary = side[cp]
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var nb := Button.new()
	nb.toggle_mode = true
	nb.button_pressed = i == s.sel
	nb.alignment = HORIZONTAL_ALIGNMENT_LEFT
	nb.clip_text = true
	nb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nb.custom_minimum_size = Vector2(120, 30)
	var c: Dictionary = DB.C[k]
	nb.text = "%d  [%s] %s" % [i + 1, DB.tier_name(k), c.name]
	nb.tooltip_text = _label(k) + ("\n특기: " + _gen_traits(k) if _gen_traits(k) != "" else "") + "\n누르면 이 줄을 고른다 (「선택 칸 교체」 · 키트 장수는 기술 · 하는 일 · 강화 효과를 다 펼친다)"
	nb.add_theme_font_size_override("font_size", 13)
	for st in ["font_color", "font_pressed_color", "font_hover_color", "font_hover_pressed_color", "font_focus_color"]:
		nb.add_theme_color_override(st, DB.tier_color(k))
	nb.pressed.connect(func(): _select_slot.call_deferred(cp, i))
	_rclick_profile(nb, cp, i, k)
	_rclick_profile(row, cp, i, k)
	var folded := _is_folded(cp, k)
	if Kit.on(k):      # 줄 머리 ▾ / ▸ —— 이 장수의 강화 효과 묶음 접기 · 펴기
		var fb := _btn("▸" if folded else "▾", func(): _toggle_fold.call_deferred(cp, k), 12, "이 장수의 Q~P 강화 효과를 %s" % ("편다" if folded else "접는다"))
		fb.custom_minimum_size = Vector2(24, 30)
		fb.flat = true
		fb.add_theme_font_size_override("font_size", 16)
		fb.add_theme_color_override("font_color", COL_A)
		row.add_child(fb)
	else:
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(24, 30)
		row.add_child(gap)
	row.add_child(nb)
	row.add_child(_lbl(str(c.tag), 11, COL_DIM))
	if Kit.on(k):
		var have := _ups(cp, k)
		var can := Kit.can_up(k)
		for slot in Kit.SLOTS:
			var b := Button.new()
			b.toggle_mode = true
			b.text = Kit.SLOT_N[slot]
			b.custom_minimum_size = Vector2(30, 30)
			b.add_theme_font_size_override("font_size", 13)
			var on: bool = have.has(slot)
			b.button_pressed = on
			var has_cell := not Kit.cell(k, slot).is_empty()
			b.disabled = not can or not has_cell or (not on and have.size() >= Kit.MAX_UP)
			var sc := Color(Kit.SLOT_COL[slot])
			if on:
				b.add_theme_color_override("font_pressed_color", Color.BLACK)
				b.add_theme_color_override("font_hover_pressed_color", Color.BLACK)
				b.add_theme_stylebox_override("pressed", UI.flat(sc, sc.lightened(0.4), 1, 4, 4))
				b.add_theme_stylebox_override("hover_pressed", UI.flat(sc.lightened(0.15), sc.lightened(0.4), 1, 4, 4))
			else:
				b.add_theme_color_override("font_color", sc)
			b.tooltip_text = _slot_tip(k, slot) if has_cell else "%s —— 칸 자료가 없다" % Kit.SLOT_N[slot]
			if not can:
				b.tooltip_text += "\n(강화는 신화만 —— 「불멸 · 초월 · 기인도 강화 칸 열기」를 켜면 이 등급도)"
			elif not on and have.size() >= Kit.MAX_UP:
				b.tooltip_text += "\n(장수당 %d칸까지 —— 다른 칸을 풀면 고를 수 있다)" % Kit.MAX_UP
			b.toggled.connect(func(x): _toggle_kit(cp, k, slot, x))
			row.add_child(b)
	else:
		var nk := _lbl("키트 없음", 11, Color("#5b6275"))
		nk.custom_minimum_size.x = 158
		nk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(nk)
	var up := _btn("▲", func(): _move_up.call_deferred(cp, i), 12, "앞으로 (자리 배치 순서)")
	up.custom_minimum_size = Vector2(28, 30)
	up.disabled = i == 0
	row.add_child(up)
	var x := _btn("✕", func(): _remove_at.call_deferred(cp, i), 12, "덱에서 뺀다")
	x.custom_minimum_size = Vector2(28, 30)
	row.add_child(x)
	if not Kit.on(k) or folded:
		return row
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 1)
	wrap.add_child(row)
	wrap.add_child(_kit_block(cp, i, k))
	_rclick_profile(wrap, cp, i, k)
	return wrap


## 덱 줄 아래 강화 효과 (11/29 사용자 "마우스 안 올려도 그냥 보여줘") —— 칸마다 한 줄: 강화한 칸 「◆Q 연참 — 효과」(칸 색 바탕), 안 한 칸 「Q 강화: 연참 — 효과」(흐리게, 길면 말줄임).
## 고른 줄(이름을 누른 줄)은 기술 이름 · 대기 · 하는 일 · 강화 효과를 줄바꿈으로 다 적는다. 줄을 누르면 그 칸을 강화 / 풀기 (칸 단추와 같다)
func _kit_block(cp: String, i: int, k: String) -> Control:
	var have := _ups(cp, k)
	var can := Kit.can_up(k)
	var detail: bool = side[cp].sel == i
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 4)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	m.add_child(box)
	for slot in Kit.SLOTS:
		var tx := UI.kit_text(k, slot)
		if tx.is_empty():
			continue
		var on: bool = have.has(slot)
		var col := Color(Kit.SLOT_COL[slot])
		var dead := not on and (not can or have.size() >= Kit.MAX_UP)
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", UI.flat(Color(col, 0.16) if on else Color(0, 0, 0, 0), Color(col, 0.8) if on else Color(0, 0, 0, 0), 1 if on else 0, 3, 2))
		pc.tooltip_text = _slot_tip(k, slot) + ("" if not can else ("\n누르면 강화 풀기" if on else ("\n누르면 이 칸 강화" if not dead else "\n(장수당 %d칸까지)" % Kit.MAX_UP)))
		pc.mouse_filter = Control.MOUSE_FILTER_STOP
		_rclick_profile(pc, cp, i, k)
		if can and (on or not dead):
			pc.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			pc.gui_input.connect(func(ev):
				if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
					_toggle_kit(cp, k, slot, not on))
		var no_up: bool = str(tx.up_n) == ""      # 11/29 강화 칸이 없는 칸 (낮은 등급 자동 키트) —— 강화 글 대신 기술 이름 · 대기 · 하는 일
		var head := ("◆%s %s" % [Kit.SLOT_N[slot], tx.up_n]) if on else ("%s 강화: %s" % [Kit.SLOT_N[slot], tx.up_n])
		if no_up:
			head = ("%s %s  %s" % [Kit.SLOT_N[slot], tx.name, tx.when]).strip_edges()
		if detail:
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 0)
			v.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var h1 := _lbl("%s %s   %s" % [Kit.SLOT_N[slot], tx.name, tx.when], 12, col)
			v.add_child(h1)
			var dl := _lbl(str(tx.d), 11, Color("#c9cfdb"))
			dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(dl)
			var ul := _lbl("%s — %s" % [("◆ 강화 " + str(tx.up_n)) if on else ("강화: " + str(tx.up_n)), tx.up_d], 11, col.lightened(0.35) if on else Color(COL_DIM, 0.55 if dead else 1.0))
			ul.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			v.add_child(ul)
			ul.visible = not no_up
			for c in v.get_children():
				c.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pc.add_child(v)
		else:
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", 4)
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var hl := _lbl(head, 11, col.lightened(0.3) if on else Color(col, 0.8 if no_up else (0.45 if dead else 0.8)))
			hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(hl)
			var dl := _lbl("— " + str(tx.d if no_up else tx.up_d), 11, Color("#e8ecf4") if on else Color(COL_DIM, 0.55 if dead else 0.95))
			dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			dl.clip_text = true
			dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(dl)
			pc.add_child(h)
		box.add_child(pc)
	var gt := _gen_traits(k)      # 11/29 저녁 키트 장수도 일반 특기 (Kit.KIT_GENERAL)
	if gt != "":
		var tl := _lbl("특기  " + gt, 11, Color("#c9b98a"))
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(tl)
	return m


## 일반 특기 한 줄 「용맹3 · 선봉2 …」 (고유 특기 P 는 키트 줄에 —— 뺀다). 없으면 ""
func _gen_traits(k: String) -> String:
	var out := PackedStringArray()
	for t in DB.trait_list(k):
		if not t.unique:
			out.append("%s%d" % [t.name, int(t.lv)])
	return " · ".join(out)


func _is_folded(cp: String, k: String) -> bool:
	return not _opened.has(cp + ":" + k)


func _toggle_fold(cp: String, k: String) -> void:
	if _opened.has(cp + ":" + k):
		_opened.erase(cp + ":" + k)
	else:
		_opened[cp + ":" + k] = true
	_fill_deck(cp)


## 그 덱 키트 장수 모두 접기 / 펴기
func _fold_all(cp: String, fold: bool) -> void:
	for k in side[cp].deck:
		if not Kit.on(k):
			continue
		if fold:
			_opened.erase(cp + ":" + k)
		else:
			_opened[cp + ":" + k] = true
	_fill_deck(cp)


## 결과표 강화 칸 —— ["q", "r"] → 「◆Q 연참 · R 수엄칠군」 (칸마다 [hint] = 기술 · 강화 효과). 돌려주는 값 [bbcode, 글]
func _kit_cell(id: String, slots: Array) -> Array:
	if slots.is_empty():
		return ["-", "-"]
	var bb := PackedStringArray()
	var plain := PackedStringArray()
	for j in slots.size():
		var slot := str(slots[j])
		var tx := UI.kit_text(id, slot) if DB.C.has(id) else {}
		var nm := ("%s %s" % [Kit.SLOT_N.get(slot, slot), tx.up_n]) if not tx.is_empty() else str(Kit.SLOT_N.get(slot, slot))
		if j == 0:
			nm = "◆" + nm
		plain.append(nm)
		if tx.is_empty():
			bb.append(nm)
		else:
			var hint := ("%s %s · 강화 「%s」 — %s" % [Kit.SLOT_N[slot], tx.name, tx.up_n, tx.up_d]).replace("[", "(").replace("]", ")").replace("\"", "'")
			bb.append("[hint=\"%s\"]%s[/hint]" % [hint, nm])
	return ["[color=#ffd257]%s[/color]" % " · ".join(bb), " · ".join(plain)]


func _move_up(cp: String, i: int) -> void:
	var d: Array = side[cp].deck
	if i <= 0 or i >= d.size():
		return
	var t = d[i - 1]
	d[i - 1] = d[i]
	d[i] = t
	side[cp].sel = i - 1 if side[cp].sel == i else side[cp].sel
	_fill_deck(cp)


func _remove_at(cp: String, i: int) -> void:
	var d: Array = side[cp].deck
	if i < 0 or i >= d.size():
		return
	d.remove_at(i)
	side[cp].sel = -1
	_fill_deck(cp)


## 「불멸 · 초월 · 기인 키트 켜기」 —— 실험실 안에서만 Kit 점검용 static 을 켠다 (나갈 때 _exit_tree 가 되돌린다)
func _set_kit_all(on: bool) -> void:
	_kit_all = on
	Kit.immortal = on or bool(_kit0.get("immortal", false))
	Kit.trans = on or bool(_kit0.get("trans", false))
	Kit.kiin = on or bool(_kit0.get("kiin", false))
	Kit.up_any = on or bool(_kit0.get("up_any", false))
	if _kit_all_box != null:
		_kit_all_box.set_pressed_no_signal(on)
	_fill_picker()
	for cp in ["A", "B"]:
		_fill_deck(cp)


# ───────── 편성 도구 (온라인 기록 · 혼합 예시) ─────────

func _preset_controls() -> Control:
	var box := VBoxContainer.new()
	_preset_pick = OptionButton.new()
	_preset_pick.add_item("온라인 기록 · PV가 비슷한 두 편성")
	for preset in Decks.PRESETS:
		_preset_pick.add_item(preset.name)
	_preset_pick.item_selected.connect(func(i): _online_pick.disabled = i != 0)
	box.add_child(_preset_pick)
	var row := HFlowContainer.new()
	row.add_child(_btn("양쪽 배치 / 장수 다시 뽑기", _apply_preset, 12))
	row.add_child(_btn("기록 새로 읽기", func(): _reload_online(_online_folder), 12))
	var folder := _btn("기록 폴더", _choose_online_folder, 12)
	folder.visible = not OS.has_feature("mobile")      # 휴대폰은 파일 고르기 창이 없다 —— 동봉 표본만
	row.add_child(folder)
	box.add_child(row)
	_online_pick = OptionButton.new()
	_online_pick.tooltip_text = "아군으로 쓸 실제 온라인 편성입니다. 양쪽 배치를 누르면 PV 차이 10% 이내의 다른 기록 편성을 적군으로 고릅니다."
	_online_pick.clip_text = true
	_online_pick.custom_minimum_size.x = 100
	box.add_child(_online_pick)
	_online_status = _lbl("", 11, COL_DIM)
	_online_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_online_status)
	return box


func _reload_online(folder := Decks.ONLINE_DIR) -> void:
	_online_folder = folder
	_online = Decks.load_online(folder, folder == Decks.ONLINE_DIR)
	_online_pick.clear()
	for i in _online.records.size():
		var record: Dictionary = _online.records[i]
		if record.deck.size() == 9:
			_online_pick.add_item("PV %d · %s" % [Decks.pv(record.deck), Decks.summary(record.deck)], i)
	var source := "동봉 온라인 표본" if _online.archived else "로컬 온라인 %d파일" % _online.files
	var highest := 0
	for record in _online.records:
		for k in record.deck:
			highest = maxi(highest, int(DB.C[k].tier))
	_online_status.text = "%s · %d종 편성 · 관측 최고 %s\n고티어 혼합은 예시 프리셋 선택 · 기록 장비는 자동 장착으로 근사" % [source, _online.records.size(), DB.TIER[highest].n if highest > 0 else "없음"]
	_online_status.tooltip_text = "%s\n읽지 못한 편성/줄: %d. 실제 카드·진형·사기를 복원하며 승패 재생은 새 시드로 계산합니다." % [ProjectSettings.globalize_path(folder), _online.skipped]


func _choose_online_folder() -> void:
	var dialog := FileDialog.new()
	dialog.title = "서버의 playlog_online 폴더 선택"
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.current_dir = ProjectSettings.globalize_path(_online_folder)
	dialog.dir_selected.connect(func(path): _reload_online(path); dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(800, 600))


func _apply_preset() -> void:
	_online_pick.disabled = _preset_pick.selected != 0
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if _preset_pick.selected == 0:
		if _online_pick.item_count == 0:
			_preset_pick.select(1)
			_apply_preset()
			_say("읽을 수 있는 온라인 편성이 없어 혼합 예시를 배치했습니다.")
			return
		var pair := Decks.match_online(_online.records, rng, _online_pick.get_selected_id())
		if pair.is_empty():
			_say("선택한 편성과 PV 차이 10% 이내인 다른 9장 기록이 없습니다. 다른 기록이나 혼합 예시를 선택해 주세요.")
			return
		for i in 2:
			var cp := "A" if i == 0 else "B"
			var record: Dictionary = _online.records[pair[i]]
			for key in ["deck", "form", "morale", "equip"]:
				side[cp][key] = record[key].duplicate() if record[key] is Array else record[key]
			side[cp].kit = {}
			side[cp].sel = -1
			_sync_side_controls(cp)
			_fill_deck(cp)
		_say("실제 온라인 편성 두 개를 PV 차이 10% 이내로 배치했습니다. 장비는 기록의 장착 여부를 바탕으로 자동 생성합니다.")
	else:
		var counts: Array = Decks.PRESETS[_preset_pick.selected - 1].counts
		var a := Decks.make_mix(counts, rng)
		var b := Decks.make_mix(counts, rng, Decks.pv(a))
		if a.is_empty() or b.is_empty():
			_say("혼합 편성을 만들 후보가 부족합니다.")
			return
		for cp in ["A", "B"]:
			side[cp].deck = a if cp == "A" else b
			side[cp].sel = -1
			_fill_deck(cp)
		_say("혼합 예시를 양쪽에 배치했습니다. 등급별 인원을 고치거나 선택 칸만 교체할 수 있습니다.")


func _sync_side_controls(cp: String) -> void:
	var s: Dictionary = side[cp]
	s.form_btn.select(FORMS.find(s.form))
	s.morale_box.value = s.morale
	s.equip_box.button_pressed = s.equip


func _update_pair_status() -> void:
	if _pair_status == null:
		return
	var a := Decks.pv(side.A.deck)
	var b := Decks.pv(side.B.deck)
	var gap := 100.0 * absf(a - b) / maxf(1.0, maxf(a, b))
	_pair_status.text = "전력 PV  A %d : B %d · 차이 %.1f%%" % [a, b, gap]
	_pair_status.modulate = COL_WARN if gap > 10.0 else COL_OK


# ───────── ③ 돌리기 · 결과 ─────────

## 아래 칸 —— 왼쪽 돌리기 묶음(스크롤) · 오른쪽 결과
func _run_col() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.custom_minimum_size.x = 560
	# 판 수
	var r1 := HBoxContainer.new()
	r1.add_child(_lbl("판 수", 14))
	games_box = SpinBox.new()
	games_box.min_value = 1
	games_box.max_value = 1000
	games_box.value = 20
	r1.add_child(games_box)
	for g in GAMES:
		var b := _btn(str(g), func(): games_box.value = g, 13, "%d판" % g)
		b.custom_minimum_size.x = 40
		r1.add_child(b)
	v.add_child(r1)
	# 큰 단추
	var r2 := HBoxContainer.new()
	_sim_btn = _btn("시뮬 ▶▶", _sim_or_stop, 17, "판 수만큼 돌려 승률 · 장수별 결과를 본다 (시드 칸부터 1씩 늘린다). 도는 중에 누르면 멈춘다 (Space)")
	_sim_btn.custom_minimum_size = Vector2(130, 40)
	_sim_btn.add_theme_color_override("font_color", COL_A)
	r2.add_child(_sim_btn)
	var w := _btn("관전 ▶", _watch, 17, "한 판을 오른쪽 전투 화면으로 본다 (Enter · R)")
	w.custom_minimum_size = Vector2(100, 40)
	r2.add_child(w)
	_again_btn = _btn("같은 시드로 다시", _again, 14, "마지막 시뮬 · 관전을 같은 시드로 다시 —— 한 가지만 바꾸고 누르면 같은 판끼리 견준다 (Ctrl+Enter)")
	_again_btn.custom_minimum_size.y = 40
	_again_btn.disabled = true
	r2.add_child(_again_btn)
	var sw := _btn("A ↔ B", _swap, 14, "양쪽 덱 · 강화 · 진형 · 사기 · 장비를 바꾼다 (X)")
	sw.custom_minimum_size.y = 40
	r2.add_child(sw)
	v.add_child(r2)
	# 시드
	var r3 := HBoxContainer.new()
	r3.add_child(_lbl("시드", 13, COL_DIM))
	seed_box = SpinBox.new()
	seed_box.max_value = 999999
	seed_box.value = 1
	r3.add_child(seed_box)
	seed_rand = CheckBox.new()
	seed_rand.text = "관전마다 새 시드"
	seed_rand.button_pressed = true
	seed_rand.add_theme_font_size_override("font_size", 13)
	r3.add_child(seed_rand)
	_pair_status = _lbl("", 13)
	r3.add_child(_pair_status)
	v.add_child(r3)
	# 키트 스위치
	_kit_all_box = CheckBox.new()
	_kit_all_box.text = "불멸 · 초월 · 기인도 강화 칸 열기 (실험실 안에서만)"
	_kit_all_box.add_theme_font_size_override("font_size", 13)
	_kit_all_box.tooltip_text = "게임에서는 꺼져 있는 불멸 · 초월 · 기인 키트(Q~P)와 강화를 이 창에서만 켠다. 나가면 원래대로"
	_kit_all_box.toggled.connect(_set_kit_all)
	v.add_child(_kit_all_box)
	# 기준 (A/B 비교)
	var r4 := HBoxContainer.new()
	r4.add_child(_btn("이 결과를 기준으로", _pin_base, 13, "지금 결과를 기준으로 고정 —— 다음 결과마다 승률 · 길이 · 잔존 병력 차이를 보인다"))
	r4.add_child(_btn("기준 지우기", func(): _base = {}; _base_lbl.text = "기준 없음", 13))
	_base_lbl = _lbl("기준 없음", 12, COL_DIM)
	_base_lbl.clip_text = true
	_base_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r4.add_child(_base_lbl)
	v.add_child(r4)
	# 넣을 쪽 · 최근 장수 · 빠른 구성 · 편성 도구 (예전 고르기 칸 아래에 있던 것)
	var r6 := HBoxContainer.new()
	_target_lbl = _lbl("", 13)
	r6.add_child(_target_lbl)
	r6.add_child(_lbl("  최근 쓴 장수 —— 누르면 넣을 쪽에", 12, COL_DIM))
	v.add_child(r6)
	_recent_box = HFlowContainer.new()
	_recent_box.custom_minimum_size.y = 28
	v.add_child(_recent_box)
	var qr := HFlowContainer.new()
	qr.add_child(_lbl("빠른 구성 ", 12, COL_DIM))
	for q in QUICK:
		qr.add_child(_btn("%d : %d" % q, func(): _quick(q[0], q[1]), 13, "아군 앞 %d명 · 적군 앞 %d명만 남긴다" % q))
	qr.add_child(_btn("거울전 A→B", _mirror, 13, "아군 덱 · 진형 · 사기 · 장비를 적군에 그대로 (강화는 빼고) —— 강화 하나만 다른 같은 편성끼리 (M)"))
	v.add_child(qr)
	var tb := _btn("편성 도구 · 프리셋 ▸  (T)", func(): _open_tools(), 15, "병종 몰빵 · 등급 대결 · 세력 · 인연 · 역할 · 상성 · 온라인 실제 덱 · 혼합 · 저장한 편성")
	tb.custom_minimum_size.y = 34
	tb.add_theme_color_override("font_color", COL_A)
	v.add_child(tb)
	v.add_child(_fold("엔진 수치 (이 창에서만 —— 게임에는 그대로)", _knobs_box()))
	var left := ScrollContainer.new()
	left.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.custom_minimum_size.x = 580
	left.add_child(v)
	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 6)
	# 결과
	out = RichTextLabel.new()
	out.bbcode_enabled = true
	out.selection_enabled = true
	out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	out.add_theme_font_size_override("normal_font_size", 13)
	out.add_theme_font_size_override("bold_font_size", 13)
	rv.add_child(_panel(out))
	out.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	var r5 := HBoxContainer.new()
	r5.add_child(_btn("결과 복사 (표)", _copy_result, 13, "결과표를 탭으로 나눈 글로 복사 —— 시트 · 메신저에 붙인다 (Ctrl+C)"))
	r5.add_child(_btn("결과 지우기", func(): out.text = "", 13))
	var hk := _lbl("Space 시뮬 · Enter 관전 · ? 단축키", 12, COL_DIM)
	hk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hk.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	r5.add_child(hk)
	rv.add_child(r5)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.add_child(left)
	h.add_child(rv)
	var p := _panel(h)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


func _knobs_box() -> Control:
	var kp := VBoxContainer.new()
	var grid := GridContainer.new()
	grid.columns = 4
	for kn in KNOBS:
		var cur := float(_kget(kn[2]))
		_knob_def[kn[2]] = cur
		grid.add_child(_lbl(kn[0], 12))
		var sb := SpinBox.new()
		sb.min_value = kn[3]
		sb.max_value = kn[4]
		sb.step = kn[5]
		sb.value = cur
		sb.value_changed.connect(func(x): _kset(kn[2], float(String.num(x, 6))))      # 칸 걸음이 남기는 끝자리(1.5000000000000002)를 떼어 공유 글과 같은 값
		_knob_box[kn[2]] = sb
		grid.add_child(sb)
	kp.add_child(grid)
	var tg := HFlowContainer.new()
	for t in TOGGLES:
		var c := CheckBox.new()
		c.text = t[0]
		c.button_pressed = bool(_kget(t[1]))
		_knob_def[t[1]] = bool(_kget(t[1]))
		_knob_box[t[1]] = c
		c.add_theme_font_size_override("font_size", 12)
		c.toggled.connect(func(on): _kset(t[1], on))
		tg.add_child(c)
	kp.add_child(tg)
	return kp


## 엔진 static 수치 읽기 · 쓰기 (클래스의 get/set 은 못 부른다)
func _kget(k: String):
	match k:
		"int_mul": return RtBattle.int_mul
		"near_mul": return RtBattle.near_mul
		"far_mul": return RtBattle.far_mul
		"cav_charge": return RtBattle.cav_charge
		"bow_range": return RtBattle.bow_range
		"cast_range": return RtBattle.cast_range
		"myth_power": return Battle.myth_power
		"int_troop": return Battle.int_troop
		"inyeon_cap_mul": return Battle.inyeon_cap_mul
		"tag_roles": return Battle.tag_roles
		"ults_enabled": return Battle.ults_enabled
		"inyeon_enabled": return Battle.inyeon_enabled
		"passives_enabled": return Battle.passives_enabled
		"aura_enabled": return Battle.aura_enabled
	return 0.0


func _kset(k: String, v) -> void:
	match k:
		"int_mul": RtBattle.int_mul = v
		"near_mul": RtBattle.near_mul = v
		"far_mul": RtBattle.far_mul = v
		"cav_charge": RtBattle.cav_charge = v
		"bow_range": RtBattle.bow_range = v
		"cast_range": RtBattle.cast_range = v
		"myth_power": Battle.myth_power = v
		"int_troop": Battle.int_troop = v
		"inyeon_cap_mul": Battle.inyeon_cap_mul = v
		"tag_roles": Battle.tag_roles = v
		"ults_enabled": Battle.ults_enabled = v
		"inyeon_enabled": Battle.inyeon_enabled = v
		"passives_enabled": Battle.passives_enabled = v
		"aura_enabled": Battle.aura_enabled = v


func _say(t: String) -> void:
	out.append_text("\n[color=#8b93a6]%s[/color]" % t)
	if _tools_msg != null and _tools != null and _tools.visible:      # 편성 도구 창이 열려 있으면 창 아래 알림에도
		_tools_msg.append_text("\n" + t)


func _num(n) -> String:
	var s := str(int(n))
	var o := ""
	while s.length() > 3:
		o = "," + s.substr(s.length() - 3) + o
		s = s.substr(0, s.length() - 3)
	return s + o


## 지금 설정 (공유 글 · 전투 만들기가 같이 쓴다) —— 장비 · 자리는 시드와 덱에서 다시 만든다
func _state(sd: int) -> Dictionary:
	var st := {"seed": sd, "knobs": {}, "kit_all": _kit_all}
	for k in _knob_def:
		st.knobs[k] = _kget(k)
	for cp in ["A", "B"]:
		var s: Dictionary = side[cp]
		st[cp] = {"deck": s.deck.duplicate(), "form": s.form, "morale": int(s.morale), "equip": bool(s.equip), "kit": s.kit.duplicate(true)}
	return st


func _bt(sd: int) -> Dictionary:
	return Share.battle(_state(sd), sd)


# ───────── 공유 글 ─────────

func _share_text() -> String:
	var st := _state(int(seed_box.value))
	if not _last.is_empty() and _last.sig == _sig(st):
		st["result"] = _last.r
	return Share.encode(st)


func _share_copy() -> void:
	if not _ok(): return
	var t := _share_text()
	DisplayServer.clipboard_set(t)
	var with_r: bool = not _last.is_empty() and _last.sig == _sig(_state(int(seed_box.value)))
	_say("공유 글을 복사했다 (%d자 · 시드 %d%s) —— 메신저에 붙여 보내면 된다" % [t.length(), int(seed_box.value), " · 관전 결과 포함" if with_r else ""])


## 공유 글 → 실험실 설정. 돌려주는 값: 성공 여부
func _share_load(text: String) -> bool:
	var d := Share.decode(text)
	if not d.ok:
		_say("[color=#ff8878]불러오기 실패 —— %s[/color]" % d.err)
		return false
	var st: Dictionary = d.state
	_set_kit_all(bool(st.get("kit_all", false)))      # 강화 칸을 거르기 전에 스위치부터
	for cp in ["A", "B"]:
		for key in ["deck", "form", "morale", "equip", "kit"]:
			side[cp][key] = st[cp].get(key, {}) if key == "kit" else st[cp][key]
		side[cp].sel = -1
		_sync_side_controls(cp)
		_fill_deck(cp)
	for k in st.knobs:
		if _knob_def.has(k):
			var x = st.knobs[k]
			x = bool(x) if _knob_def[k] is bool else float(x)
			_kset(k, x)
			if _knob_box[k] is CheckBox: _knob_box[k].set_pressed_no_signal(x)
			else: _knob_box[k].set_value_no_signal(x)
	seed_rand.button_pressed = false      # 받은 시드 그대로 —— 관전하면 같은 전투
	seed_box.value = st.seed
	_expect = st.get("result", {})
	_expect_sig = _sig(_state(int(st.seed)))
	var msg := "공유 글을 불러왔다 —— 시드 %d · 「관전 ▶」으로 같은 전투" % st.seed
	if _kit_all:
		msg += " · 불멸 · 초월 · 기인 키트 켬"
	if not _expect.is_empty():
		msg += "\n보낸 사람 결과: " + Share.result_text(_expect)
	for w in d.warn:
		msg += "\n[color=#e9bb7a]주의: %s[/color]" % w
	if not d.missing.is_empty():
		msg += "\n[color=#e9bb7a]이 버전에 없는 장수 %d명은 건너뛰었다: %s[/color]" % [d.missing.size(), ", ".join(d.missing)]
	_say(msg)
	return true


func _sig(st: Dictionary) -> String:
	return JSON.stringify(st)


func _watched(res: Dictionary) -> void:
	var r := Share.result_of(res)
	_last = {"sig": _watch_sig, "r": r}
	if not _expect.is_empty() and _watch_sig == _expect_sig:
		_say(("[color=#a4d9c4]보낸 사람과 같은 결과[/color]" if Share.same_result(r, _expect) else "[color=#e9bb7a]보낸 사람과 결과가 다르다 (버전 · 데이터 차이)[/color] —— 보낸 쪽 " + Share.result_text(_expect)))


func _ok() -> bool:
	if side.A.deck.is_empty() or side.B.deck.is_empty():
		_say("양쪽 덱에 한 장 이상 넣어야 한다")
		return false
	return true


func _watch(same_seed := false) -> void:
	if not _ok(): return
	if seed_rand.button_pressed and not same_seed:
		seed_box.value = randi() % 1000000
	_last_action = "watch"
	_last_seed = int(seed_box.value)
	_again_btn.disabled = false
	var bt := _bt(_last_seed)
	_watch_sig = _sig(_state(_last_seed))
	_say("관전 중 —— 시드 %d (끝나면 결과표가 바뀐다)" % _last_seed)
	view.play(bt, false)


func _sim_or_stop() -> void:
	if _busy:
		_cancel = true
	else:
		_sim()


func _again() -> void:
	match _last_action:
		"watch":
			seed_box.value = _last_seed
			_watch(true)
		"sim":
			seed_box.value = _last_seed
			_sim()


func _sim() -> void:
	if _busy or not _ok(): return
	_busy = true
	_cancel = false
	_sim_btn.text = "멈춤 ■"
	_last_action = "sim"
	_again_btn.disabled = false
	var n := int(games_box.value)
	var s0 := int(seed_box.value)
	_last_seed = s0
	var res := []
	var t0 := Time.get_ticks_msec()
	for i in n:
		if _cancel:
			break
		var bt := _bt(s0 + i)
		res.append(Run.simulate(bt, [], Run.policy_for(bt)))
		if i % 5 == 4:
			out.text = "시뮬 %d / %d …  (「멈춤 ■」으로 그만)" % [i + 1, n]
			await get_tree().process_frame
	if not is_inside_tree():
		return
	_sim_btn.text = "시뮬 ▶▶"
	_busy = false
	if res.is_empty():
		out.text = "시뮬을 멈췄다"
		return
	_report(res, "시뮬 %d판%s (시드 %d~%d, %.1f초)" % [res.size(), " · 멈춤" if res.size() < n else "", s0, s0 + res.size() - 1, (Time.get_ticks_msec() - t0) / 1000.0])


func _swap() -> void:
	var a: Dictionary = side.A
	var b: Dictionary = side.B
	for key in ["deck", "form", "morale", "equip", "kit"]:
		var x = a[key]
		a[key] = b[key]
		b[key] = x
	for cp in ["A", "B"]:
		side[cp].sel = -1
		_fill_deck(cp)
		_sync_side_controls(cp)


func _pin_base() -> void:
	if _cur.is_empty():
		_say("기준으로 삼을 결과가 아직 없다 —— 먼저 시뮬 · 관전")
		return
	_base = _cur.duplicate()
	_base_lbl.text = "기준: %s · 승률 %d%% · %.1f턴" % [_base.title, roundi(_base.wr), _base.turns]
	_say("이 결과를 기준으로 고정했다 —— 한 가지를 바꾸고 「같은 시드로 다시」를 누르면 차이가 보인다")


func _copy_result() -> void:
	DisplayServer.clipboard_set(_plain if _plain != "" else out.get_parsed_text())
	_say("결과표를 복사했다 (탭 구분)")


## 강화 칸 글 —— ["q","w"] → "QW"
func _ups_text(v) -> String:
	var t := ""
	if v is Array:
		for s in v:
			t += str(Kit.SLOT_N.get(str(s), str(s)))
	return t


func _setup_text(cp: String) -> String:
	var s: Dictionary = side[cp]
	return "%s · 사기 %d%s" % [DB.FORM[s.form].n if DB.FORM.has(s.form) else s.form, int(s.morale), " · 장비" if s.equip else ""]


func _report(rs: Array, title: String) -> void:
	var n := rs.size()
	var w := 0
	var d := 0
	var turns := 0.0
	var left := {"A": 0.0, "B": 0.0}
	var units := {}        # 키 "A3" -> 모음
	for r in rs:
		if r.win: w += 1
		elif r.draw: d += 1
		turns += float(r.turns)
		var tot := {"A": [0.0, 0.0], "B": [0.0, 0.0]}
		for u in r.roster:
			tot[u.camp][0] += maxf(0.0, float(u.left))
			tot[u.camp][1] += float(u.max)
			var e: Dictionary = units.get(u.key, {"id": str(u.id), "name": u.name, "tier": u.tier, "tag": u.tag, "camp": u.camp, "line": u.line, "max": float(u.max),
				"kit": _ups_text(u.get("kit", [])), "slots": (u.get("kit", []) as Array).duplicate() if u.get("kit") is Array else [], "dmg": 0.0, "taken": 0.0, "heal": 0.0, "kills": 0.0, "mdmg": 0.0, "alive": 0.0, "left": 0.0, "blk": 0.0, "rout": 0.0})
			e.dmg += u.dmg; e.taken += u.get("taken", 0); e.heal += u.heal; e.kills += u.kills; e.mdmg += u.mdmg
			e.left += maxf(0.0, float(u.left)); e.blk += float(u.get("blk", 0))
			e.alive += 1.0 if u.alive else 0.0
			e.rout += 1.0 if (not u.alive and float(u.left) > 0.0) else 0.0      # 병력이 남은 채 쓰러짐 = 패주
			units[u.key] = e
		for cp in ["A", "B"]:
			left[cp] += tot[cp][0] / maxf(1.0, tot[cp][1])
	var wr := 100.0 * w / n
	_cur = {"title": title.split(" (")[0], "wr": wr, "turns": turns / n, "la": 100.0 * left.A / n, "lb": 100.0 * left.B / n, "n": n}
	var wc := COL_OK if wr >= 55 else (COL_B if wr <= 45 else COL_WARN)
	var t := "[b]%s[/b]\n" % title
	t += "[font_size=22][color=#%s]아군 승률 %d%%[/color][/font_size]  (%d승 %d무 %d패) · 평균 %.1f턴 · 잔존 병력 아군 %d%% : 적군 %d%%\n" % [
		wc.to_html(false), roundi(wr), w, d, n - w - d, turns / n, roundi(_cur.la), roundi(_cur.lb)]
	_plain = "%s\n아군 승률\t%d%%\t%d승 %d무 %d패\t평균 %.1f턴\t잔존 아군 %d%%\t적군 %d%%\n" % [title, roundi(wr), w, d, n - w - d, turns / n, roundi(_cur.la), roundi(_cur.lb)]
	if not _base.is_empty():
		var dw: float = wr - _base.wr
		t += "[color=#%s]기준(%s) 대비 —— 승률 %+d%%p · 길이 %+.1f턴 · 잔존 아군 %+d%%p · 적군 %+d%%p[/color]\n" % [
			(COL_OK if dw > 0 else (COL_B if dw < 0 else COL_DIM)).to_html(false), _base.title, roundi(dw), _cur.turns - _base.turns, roundi(_cur.la - _base.la), roundi(_cur.lb - _base.lb)]
		_plain += "기준 대비\t승률 %+d%%p\t길이 %+.1f턴\n" % [roundi(dw), _cur.turns - _base.turns]
	t += "\n"
	var heads := ["장수", "강화", "자리", "준피해", "몫", "받은피해", "막힘", "격파", "남은병력", "생존", "패주"]
	for cp in ["A", "B"]:
		var ks := units.keys().filter(func(k): return units[k].camp == cp)
		var sum_dmg := 0.0
		for k in ks: sum_dmg += units[k].dmg
		ks.sort_custom(func(a, b): return units[a].dmg > units[b].dmg)
		t += "[color=#%s][b]%s[/b][/color]  [color=#8b93a6]%s[/color]\n" % [(COL_A if cp == "A" else COL_B).to_html(false), "아군" if cp == "A" else "적군", _setup_text(cp)]
		t += "[table=%d]" % heads.size()
		for hd in heads:
			t += "[cell][color=#8b93a6]%s[/color]  [/cell]" % hd
		_plain += "%s\t%s\n%s\n" % ["아군" if cp == "A" else "적군", _setup_text(cp), "\t".join(heads)]
		for k in ks:
			var e: Dictionary = units[k]
			var tname: String = DB.tier_name(e.id) if DB.C.has(e.id) else DB.TIER[int(e.tier)].n
			var col: Color = DB.tier_color(e.id) if DB.C.has(e.id) else DB.TIER[int(e.tier)].c
			var lp := roundi(100.0 * e.left / maxf(1.0, e.max * n))
			var kc := _kit_cell(e.id, e.slots)
			var cells := ["[color=#%s]%s[/color]" % [col.to_html(false), e.name],      # 등급은 글자색
				kc[0],
				"%s %s" % [e.tag, e.line], _num(e.dmg / n), "%d%%" % roundi(100 * e.dmg / maxf(1, sum_dmg)),
				_num(e.taken / n), _num(e.blk / n) if e.blk > 0 else "-", "%.1f" % (e.kills / n),
				"%d%%" % lp, "%d%%" % roundi(100 * e.alive / n),
				("[color=#e9bb7a]%d%%[/color]" % roundi(100 * e.rout / n)) if e.rout > 0 else "-"]
			for c in cells:
				t += "[cell]%s  [/cell]" % c
			_plain += "%s %s\t%s\t%s·%s\t%d\t%d%%\t%d\t%d\t%.1f\t%d\t%d%%\t%d%%\n" % [tname, e.name, kc[1], e.tag, e.line,
				roundi(e.dmg / n), roundi(100 * e.dmg / maxf(1, sum_dmg)), roundi(e.taken / n), roundi(e.blk / n), e.kills / n,
				roundi(e.left / n), roundi(100 * e.alive / n), roundi(100 * e.rout / n)]
		t += "[/table]\n\n"
	t += "[color=#8b93a6]강화 ◆ = 강화한 칸과 강화 이름 (글에 마우스 = 효과) · 막힘 = 내 피해 중 적 갑옷 · 결계에 막힌 몫(근사) · 남은 병력 = 판 평균 (최대 대비) · 패주 = 병력이 남은 채 무너진 판[/color]"
	out.text = t


# ───────── 편성 도구 · 프리셋 창 (11/29) ─────────
## 화면 가운데 큰 창 —— 위 줄 넣을 곳(A · B · 양쪽) · 닫기, 가운데 분류 탭, 아래 알림과 양쪽 덱 요약.
## 한쪽 덱 프리셋은 넣을 곳에 (양쪽이면 각각 새로 뽑는다), 두 덱 프리셋(X : Y)은 앞을 넣을 곳에 · 뒤를 반대쪽에 (양쪽이면 앞 = A)

const TAB_NAMES := ["병종 몰빵", "등급 대결", "세력 · 인연", "역할 · 상성", "온라인 기록", "혼합 · 무작위", "저장한 편성"]
const TAG_MIX := [["창병", "궁병"], ["기병", "궁병"], ["기병", "도적"], ["창병", "유생"], ["책사", "모사"], ["창병", "책사"], ["기병", "유생"]]
const FAC_PAIRS := [["촉", "위"], ["촉", "오"], ["위", "오"], ["촉", "군"], ["위", "군"], ["오", "군"]]
const CAPS := [["등급 제한 없음", 0], ["불멸 이하", 7], ["초월 이하", 6], ["전설 이하", 5], ["희귀 이하", 4]]


func _tools_overlay() -> Control:
	var ov := Control.new()
	ov.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ov.mouse_filter = Control.MOUSE_FILTER_STOP
	ov.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev): if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT: ov.visible = false)
	ov.add_child(dim)
	var pn := PanelContainer.new()
	pn.add_theme_stylebox_override("panel", UI.flat(Color("#131926"), Color(COL_A, 0.5), 1, 6, 12))
	pn.anchor_left = 0.5
	pn.anchor_right = 0.5
	pn.anchor_top = 0.5
	pn.anchor_bottom = 0.5
	pn.offset_left = -600
	pn.offset_right = 600
	pn.offset_top = -420
	pn.offset_bottom = 420
	ov.add_child(pn)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pn.add_child(v)
	var hr := HBoxContainer.new()
	hr.add_theme_constant_override("separation", 6)
	hr.add_child(_lbl("편성 도구 · 프리셋", 20, COL_A))
	var sp := Control.new()
	sp.custom_minimum_size.x = 24
	hr.add_child(sp)
	hr.add_child(_lbl("넣을 곳", 14, COL_DIM))
	var grp := ButtonGroup.new()
	for t in [["A", "아군 A", COL_A], ["B", "적군 B", COL_B], ["AB", "양쪽", Color.WHITE]]:
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = grp
		b.text = t[1]
		b.custom_minimum_size = Vector2(84, 32)
		b.add_theme_font_size_override("font_size", 14)
		b.add_theme_color_override("font_color", t[2])
		b.button_pressed = t[0] == _ptarget
		b.pressed.connect(func(): _ptarget = t[0])
		_ptarget_btn[t[0]] = b
		hr.add_child(b)
	var hint := _lbl("한쪽 덱 = 넣을 곳에 (양쪽이면 따로 뽑기) · X : Y = X 를 넣을 곳에, Y 를 반대쪽에", 12, COL_DIM)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.clip_text = true
	hr.add_child(hint)
	var close := _btn("닫기 ✕", func(): ov.visible = false, 15)
	close.custom_minimum_size = Vector2(90, 32)
	hr.add_child(close)
	v.add_child(hr)
	_tools_tabs = TabContainer.new()
	_tools_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tools_tabs.add_theme_font_size_override("font_size", 15)
	v.add_child(_tools_tabs)
	var bodies := [_tab_tag(), _tab_grade(), _tab_fac(), _tab_role(), _tab_online(), _mix_tab(), _tab_saved()]
	for j in bodies.size():
		var sc := ScrollContainer.new()
		sc.name = TAB_NAMES[j]
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var mg := MarginContainer.new()
		mg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for side_ in ["left", "right", "top"]:
			mg.add_theme_constant_override("margin_" + side_, 10)
		mg.add_child(bodies[j])
		sc.add_child(mg)
		_tools_tabs.add_child(sc)
	_tools_tabs.tab_changed.connect(_tab_changed)
	_tools_sum = _lbl("", 13)
	_tools_sum.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_tools_sum)
	_tools_msg = RichTextLabel.new()
	_tools_msg.bbcode_enabled = true
	_tools_msg.custom_minimum_size.y = 44
	_tools_msg.scroll_following = true
	_tools_msg.add_theme_font_size_override("normal_font_size", 13)
	v.add_child(_tools_msg)
	return ov


func _open_tools(tab := -1) -> void:
	_tools.visible = true
	if tab >= 0 and tab < _tools_tabs.get_tab_count():
		_tools_tabs.current_tab = tab
	if _tools_tabs.current_tab == 4 and _recent_rows.is_empty():
		_reload_recent()
	_update_tools_sum()


func _update_tools_sum() -> void:
	if _tools_sum == null or side.is_empty():
		return
	var t := ""
	for cp in ["A", "B"]:
		var d: Array = side[cp].deck
		t += "%s  %d장 · PV %d · %s · %s\n" % [_side_name(cp), d.size(), Decks.pv(d), Decks.summary(d) if not d.is_empty() else "비었다", Presets.roles_text(d)]
	_tools_sum.text = t.strip_edges()


## 그룹 제목
func _hd(v: Control, text: String, sub := "") -> void:
	var h := _lbl(text, 15, COL_A)
	v.add_child(h)
	if sub != "":
		var l := _lbl(sub, 12, COL_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(l)


func _grid(cols: int) -> GridContainer:
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	return g


func _pbtn(text: String, cb: Callable, tip := "") -> Button:
	var b := _btn(text, cb, 14, tip)
	b.custom_minimum_size = Vector2(176, 34)
	return b


func _opt(items: Array, sel := 0) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.select(sel)
	o.add_theme_font_size_override("font_size", 14)
	return o


func _cap_of(o: OptionButton) -> int:
	return int(CAPS[maxi(0, o.selected)][1])


## 한쪽 덱 넣기 —— kit · 진형 · 사기 · 장비는 주면 그대로
func _put_deck(cp: String, deck: Array, extra := {}) -> void:
	var s: Dictionary = side[cp]
	s.deck = deck.duplicate()
	s.kit = (extra.get("kit", {}) as Dictionary).duplicate(true) if extra.get("kit") is Dictionary else {}
	s["src"] = (extra.get("src", {}) as Dictionary).duplicate() if extra.get("src") is Dictionary else {}      # 출처(유저 · 버전) —— 온라인 기록 · 저장 편성에서 넣었을 때만
	for key in ["form", "morale", "equip"]:
		if extra.has(key):
			s[key] = extra[key]
	s.sel = -1
	_sync_side_controls(cp)
	_fill_deck(cp)


## 한쪽 덱 프리셋 —— make 는 새로 뽑을 때마다 부른다
func _put_one(make: Callable, what: String) -> void:
	var cps: Array = ["A", "B"] if _ptarget == "AB" else [_ptarget]
	var lines := PackedStringArray()
	for cp in cps:
		var d: Array = make.call()
		if d.is_empty():
			_say("[color=#ff8878]%s —— 뽑을 장수가 없다[/color]" % what)
			return
		_put_deck(cp, d)
		lines.append("%s %d장 (%s)" % [_side_name(cp), d.size(), Decks.summary(d)])
	_say("%s → %s" % [what, " · ".join(lines)])


## 두 덱 프리셋 {a, b, msg} —— 앞(a)을 넣을 곳에, 뒤(b)를 반대쪽에
func _put_pair(r: Dictionary) -> void:
	if r.a.is_empty() or r.b.is_empty():
		_say("[color=#ff8878]%s —— 뽑을 장수가 모자란다[/color]" % r.get("msg", ""))
		return
	var first := "B" if _ptarget == "B" else "A"
	var second := "A" if first == "B" else "B"
	_put_deck(first, r.a)
	_put_deck(second, r.b)
	_say("%s → %s %s · %s %s · PV %d : %d" % [r.msg, _side_name(first), Decks.summary(r.a), _side_name(second), Decks.summary(r.b), Decks.pv(side.A.deck), Decks.pv(side.B.deck)])


# ── 탭 1 병종 몰빵 ──
func _tab_tag() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_hd(v, "병종 몰빵", "한 병종으로만 —— 등급을 고르면 그 등급에서, 모자라면 아래 등급으로 채운다. 같은 인물은 한 장")
	var r := HBoxContainer.new()
	r.add_child(_lbl("등급", 14))
	_p_grade = _opt(["높은 등급부터", "신화", "불멸", "초월", "기인", "전설", "희귀"], 0)
	r.add_child(_p_grade)
	r.add_child(_lbl("   인원", 14))
	_p_count = _opt(["9명", "6명", "3명", "1명"], 0)
	r.add_child(_p_count)
	v.add_child(r)
	var g := _grid(4)
	for tg in DB.D.TAGORDER:
		g.add_child(_pbtn(str(tg) + " 몰빵", func(): _put_one(func(): return Presets.tag_deck(tg, _p_grade_val(), _p_count_val(), _prng), "%s 몰빵 (%s · %d명)" % [tg, _p_grade.get_item_text(_p_grade.selected), _p_count_val()])))
	g.add_child(_pbtn("병종 무작위 몰빵", _tag_rand))
	v.add_child(g)
	_hd(v, "두 병종 섞기", "고른 인원을 반씩 (홀수면 앞 병종이 한 명 더)")
	var g2 := _grid(4)
	for pair in TAG_MIX:
		g2.add_child(_pbtn("%s + %s" % pair, func(): _put_one(func(): return _two_tags(pair), "%s + %s" % pair)))
	v.add_child(g2)
	_hd(v, "병종 대결 (두 덱)", "왼쪽 병종을 넣을 곳에, 오른쪽 병종을 반대쪽에 —— 같은 등급 · 같은 인원")
	var r3 := HBoxContainer.new()
	_p_tag_a = _opt(DB.D.TAGORDER, 0)
	_p_tag_b = _opt(DB.D.TAGORDER, 1)
	r3.add_child(_p_tag_a)
	r3.add_child(_lbl("  :  ", 14))
	r3.add_child(_p_tag_b)
	r3.add_child(_pbtn("병종 대결 넣기", _tag_pair))
	v.add_child(r3)
	return v


func _two_tags(pair: Array) -> Array:
	var n := _p_count_val()
	var have := Presets.tag_deck(pair[0], _p_grade_val(), n - n / 2, _prng)
	for k in Presets.tag_deck(pair[1], _p_grade_val(), n, _prng):
		if have.size() >= n:
			break
		if not have.any(func(x): return DB.person(x) == DB.person(k)):
			have.append(k)
	return have


func _tag_rand() -> void:
	var tg: String = DB.D.TAGORDER[_prng.randi_range(0, DB.D.TAGORDER.size() - 1)]
	_put_one(func(): return Presets.tag_deck(tg, _p_grade_val(), _p_count_val(), _prng), "%s 몰빵 (무작위 병종)" % tg)


func _tag_pair() -> void:
	var ta := _p_tag_a.get_item_text(_p_tag_a.selected)
	var tb := _p_tag_b.get_item_text(_p_tag_b.selected)
	_put_pair({"a": Presets.tag_deck(ta, _p_grade_val(), _p_count_val(), _prng), "b": Presets.tag_deck(tb, _p_grade_val(), _p_count_val(), _prng), "msg": "병종 대결 %s : %s" % [ta, tb]})


func _iy_pick() -> void:
	if _p_iy.item_count == 0:
		return
	var nm := str(_p_iy.get_item_metadata(_p_iy.selected))
	_put_one(func(): return Presets.inyeon_deck(_cap_of(_p_cap), _prng, nm), "인연 「%s」 덱" % nm)


func _iy_vs_none() -> void:
	var cap := _cap_of(_p_cap)
	var a := Presets.inyeon_deck(cap, _prng)
	var cands := Presets.pool(cap).filter(func(k): return not DB.INYEON_OF.has(DB.person(k)))
	_put_pair({"a": a, "b": Presets.top(cands, 9, _prng), "msg": "인연 덱(인연 %d개) : 인연 없는 덱" % Presets.inyeon_on(a).size()})


func _iy_most() -> void:
	_put_one(func(): return Presets.inyeon_deck(_cap_of(_p_cap), _prng), "인연 최다 덱")
	for cp in (["A", "B"] if _ptarget == "AB" else [_ptarget]):
		var on := Presets.inyeon_on(side[cp].deck)
		_say("%s 켜지는 인연 %d개: %s" % [_side_name(cp), on.size(), " · ".join(on)])


func _tab_changed(t: int) -> void:
	if t == 4 and _recent_rows.is_empty():
		_reload_recent()


func _p_grade_val() -> int:
	return [0, 8, 7, 6, 99, 5, 4][maxi(0, _p_grade.selected)]


func _p_count_val() -> int:
	return [9, 6, 3, 1][maxi(0, _p_count.selected)]


# ── 탭 2 등급 대결 ──
func _tab_grade() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_hd(v, "등급 대결 (두 덱)", "높은 등급 소수 대 낮은 등급 다수 —— 앞을 넣을 곳에. 같은 등급 안에서는 무작위, 모자라면 아래 등급으로")
	var g := _grid(5)
	for j in Presets.VERSUS.size():
		g.add_child(_pbtn(Presets.VERSUS[j][0], func(): _put_pair(Presets.build_versus(j, _prng))))
	v.add_child(g)
	_hd(v, "같은 등급 무작위 9 : 9", "양쪽 모두 같은 등급에서 9명씩 따로 뽑는다")
	var g2 := _grid(5)
	for gr in Presets.SAME:
		g2.add_child(_pbtn("%s 9 : 9" % Presets.grade_name(gr), func(): _put_pair(Presets.build_same(gr, _prng))))
	v.add_child(g2)
	_hd(v, "같은 등급 무작위 한쪽", "넣을 곳에만 9명")
	var g3 := _grid(5)
	for gr in Presets.SAME:
		g3.add_child(_pbtn("%s 9명" % Presets.grade_name(gr), func(): _put_one(func(): return Presets.of_grade(gr, 9, _prng), "%s 무작위 9명" % Presets.grade_name(gr))))
	v.add_child(g3)
	return v


# ── 탭 3 세력 · 인연 ──
func _tab_fac() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var r := HBoxContainer.new()
	r.add_child(_lbl("등급 상한", 14))
	_p_cap = _opt(CAPS.map(func(c): return c[0]), 0)
	r.add_child(_p_cap)
	v.add_child(r)
	_hd(v, "세력 대표 덱", "그 세력의 높은 등급부터 9명 (상한 아래에서, 같은 등급 안에서는 무작위)")
	var g := _grid(4)
	for f in Presets.FACS:
		g.add_child(_pbtn("%s 대표" % DB.D.FAC[f].full, func(): _put_one(func(): return Presets.fac_deck(f, _cap_of(_p_cap), _prng), "%s 대표 덱" % DB.D.FAC[f].full)))
	v.add_child(g)
	var g2 := _grid(6)
	for pair in FAC_PAIRS:
		g2.add_child(_pbtn("%s : %s" % pair, func(): _put_pair({"a": Presets.fac_deck(pair[0], _cap_of(_p_cap), _prng), "b": Presets.fac_deck(pair[1], _cap_of(_p_cap), _prng), "msg": "세력 대결 %s : %s" % pair})))
	v.add_child(g2)
	_hd(v, "인연 덱", "고유기가 있는 인연 인물을 모아 2명 이상 모인 인연(합동 고유기)이 많이 켜지게. 인연을 고르면 그 인물부터")
	var r2 := HBoxContainer.new()
	r2.add_child(_pbtn("인연 최다 덱", _iy_most, "욕심쟁이로 9명 —— 켜지는 인연 수를 알림에 적는다"))
	_p_iy = OptionButton.new()
	_p_iy.add_theme_font_size_override("font_size", 14)
	_p_iy.custom_minimum_size.x = 420
	_p_iy.clip_text = true
	for nm in DB.INYEON:
		_p_iy.add_item("%s —— %s" % [nm, " · ".join(DB.INYEON[nm])])
		_p_iy.set_item_metadata(_p_iy.item_count - 1, nm)
	r2.add_child(_p_iy)
	r2.add_child(_pbtn("이 인연으로", _iy_pick))
	v.add_child(r2)
	v.add_child(_pbtn("인연 덱 : 인연 없는 덱", _iy_vs_none, "같은 등급 상한에서 인연 인물이 없는 높은 등급 9명과"))
	return v


# ── 탭 4 역할 · 상성 ──
func _tab_role() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	var r := HBoxContainer.new()
	r.add_child(_lbl("등급 상한", 14))
	_p_rcap = _opt(CAPS.map(func(c): return c[0]), 0)
	r.add_child(_p_rcap)
	v.add_child(r)
	_hd(v, "역할 조합", "역할 = 장수 표지 갈래 (전열 방어 = 탱 · 병력 회복 · 버프 = 지원 · 나머지 = 딜). 높은 등급부터")
	var g := _grid(3)
	for j in Presets.ROLE_MIX.size():
		g.add_child(_pbtn(Presets.ROLE_MIX[j][0], func(): _put_one(func(): return Presets.role_deck(j, _cap_of(_p_rcap), _prng), "역할 " + Presets.ROLE_MIX[j][0])))
	v.add_child(g)
	var g2 := _grid(5)
	for j in Presets.ROLE_PAIRS.size():
		g2.add_child(_pbtn(Presets.ROLE_PAIRS[j][0], func(): _put_pair(Presets.build_roles(j, _cap_of(_p_rcap), _prng))))
	v.add_child(g2)
	_hd(v, "상성 시험", "상성 기술(kit.json vs —— 그 병종에게 피해 +몫)을 가진 장수 한 명을 넣을 곳에, 그 대상 병종을 반대쪽에. 「대조군」은 대상이 아닌 병종")
	_counters = Presets.counters()
	_p_ctr = OptionButton.new()
	_p_ctr.add_theme_font_size_override("font_size", 14)
	_p_ctr.clip_text = true
	_p_ctr.custom_minimum_size.x = 560
	for c in _counters:
		_p_ctr.add_item(c.label)
	v.add_child(_p_ctr)
	var r2 := HBoxContainer.new()
	r2.add_child(_lbl("상대", 14))
	_p_ctr_n = _opt(["3명", "1명", "5명"], 0)
	r2.add_child(_p_ctr_n)
	_p_ctr_down = _opt(["한 등급 아래", "같은 등급"], 0)
	r2.add_child(_p_ctr_down)
	_p_ctr_up = CheckBox.new()
	_p_ctr_up.text = "상성 칸 강화"
	_p_ctr_up.tooltip_text = "강화할 수 있는 장수면 그 상성 칸을 강화해 넣는다"
	r2.add_child(_p_ctr_up)
	r2.add_child(_pbtn("상성 대상과", func(): _put_counter(false)))
	r2.add_child(_pbtn("대조군 (대상 아님)", func(): _put_counter(true)))
	v.add_child(r2)
	return v


func _put_counter(control: bool) -> void:
	if _counters.is_empty() or _p_ctr.selected < 0:
		_say("상성 기술을 가진 장수가 없다")
		return
	var c: Dictionary = _counters[_p_ctr.selected]
	var r := Presets.build_counter(c, [3, 1, 5][maxi(0, _p_ctr_n.selected)], _p_ctr_down.selected == 0, control, _prng)
	_put_pair(r)
	if _p_ctr_up.button_pressed:
		var cp := "B" if _ptarget == "B" else "A"
		_toggle_kit(cp, c.k, c.slot, true)


# ── 탭 5 온라인 기록 ──
func _tab_online() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_hd(v, "최근 온라인 실제 덱", "서버 기록(playlog_online)의 온라인 대전 · 대회 편성을 새것부터 —— 진형 · 사기 · 장비 · 키트 강화까지. 두 줄을 고르고 「양쪽」이면 위 줄 = A, 아래 줄 = B")
	var r := HBoxContainer.new()
	r.add_child(_pbtn("넣을 곳에 넣기", _put_recent))
	r.add_child(_pbtn("새로 읽기", _reload_recent))
	_recent_status = _lbl("", 12, COL_DIM)
	_recent_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_recent_status.clip_text = true
	r.add_child(_recent_status)
	v.add_child(r)
	_recent_list = ItemList.new()
	_recent_list.select_mode = ItemList.SELECT_MULTI
	_recent_list.custom_minimum_size.y = 300
	_recent_list.add_theme_font_size_override("font_size", 13)
	_recent_list.item_activated.connect(func(_i): _put_recent())
	v.add_child(_recent_list)
	_hd(v, "온라인 기록 · 혼합 예시 (PV 맞춤 두 덱)", "기록에서 PV 차이 10% 안의 두 편성, 또는 등급별 인원 예시로 양쪽을 뽑는다")
	v.add_child(_preset_controls())
	return v


func _reload_recent() -> void:
	var folders: Array = []
	if _online_folder != Decks.ONLINE_DIR:
		folders.append(_online_folder)
	folders.append_array(Decks.recent_folders())
	_recent_rows = []
	var used := ""
	for f in folders:
		_recent_rows = Decks.load_recent(f)
		if not _recent_rows.is_empty():
			used = f
			break
	_recent_list.clear()
	for rec in _recent_rows:
		var when := Time.get_datetime_string_from_unix_time(int(rec.ts) + int(Time.get_time_zone_from_system().get("bias", 0)) * 60, true).substr(5, 11) if rec.ts > 0 else "?"
		var ups := 0
		for k in rec.kit:
			ups += (rec.kit[k] as Array).size()
		var i := _recent_list.add_item("%s · v%s · %s · %s · %s · %d일차 · PV %d · %s%s" % [when, rec.ver, rec.room, _who(rec), "대회" if rec.kind == "tour" else "대전", int(rec.day),
			Decks.pv(rec.deck), Decks.summary(rec.deck), (" · 강화 %d칸" % ups) if ups > 0 else ""])
		_recent_list.set_item_tooltip(i, ", ".join(rec.deck.map(func(k): return DB.C[k].name)))
	_recent_status.text = ("%s · %d편성" % [ProjectSettings.globalize_path(used), _recent_rows.size()]) if used != "" else "기록 없음 —— 「기록 폴더」로 서버의 playlog_online 을 고르세요"


func _put_recent() -> void:
	var sel: PackedInt32Array = _recent_list.get_selected_items()
	if sel.is_empty():
		_say("최근 덱 목록에서 한 줄(양쪽이면 두 줄)을 고르세요")
		return
	var cps: Array = ["A", "B"] if _ptarget == "AB" else [_ptarget]
	for j in cps.size():
		var rec: Dictionary = _recent_rows[sel[mini(j, sel.size() - 1)]]
		_put_deck(cps[j], rec.deck, {"kit": rec.kit, "form": rec.form, "morale": rec.morale, "equip": rec.equip, "src": {"who": _who(rec), "ver": rec.ver}})
	_say("최근 온라인 덱 → %s" % " · ".join(cps.map(func(cp): return "%s %s" % [_side_name(cp), Decks.summary(side[cp].deck)])))


## 최근 덱 한 줄의 유저 이름 (봇이면 「봇」)
func _who(rec: Dictionary) -> String:
	var w := str(rec.get("who", ""))
	return w if w != "" else ("사람" if rec.get("human", false) else "봇")


## 저장한 편성 한쪽의 출처 글 —— 「정지훈 · v1.2t」 (없으면 빈 글)
func _src_text(s) -> String:
	if not (s is Dictionary) or not (s.get("src") is Dictionary) or (s.src as Dictionary).is_empty():
		return ""
	return " (%s · v%s)" % [str(s.src.get("who", "?")), str(s.src.get("ver", "?"))]


# ── 탭 7 저장한 편성 ──
func _tab_saved() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_hd(v, "지금 양쪽 덱 저장 · 불러오기", "덱 · 진형 · 사기 · 장비 · 키트 강화 · 키트 스위치를 이름 붙여 이 PC 에 (실험실 전용). 불러올 때 넣을 곳이 A 면 저장한 A 만, B 면 B 만, 양쪽이면 둘 다")
	var r := HBoxContainer.new()
	_save_name = LineEdit.new()
	_save_name.placeholder_text = "이름 (비우면 날짜 · 시각)"
	_save_name.custom_minimum_size.x = 360
	_save_name.text_submitted.connect(func(_t): _save_now())
	r.add_child(_save_name)
	r.add_child(_pbtn("지금 양쪽 저장", _save_now))
	v.add_child(r)
	_save_list = ItemList.new()
	_save_list.custom_minimum_size.y = 320
	_save_list.add_theme_font_size_override("font_size", 13)
	_save_list.item_activated.connect(func(_i): _load_pick())
	v.add_child(_save_list)
	var r2 := HBoxContainer.new()
	r2.add_child(_pbtn("불러오기 (넣을 곳)", _load_pick))
	r2.add_child(_pbtn("지우기", _delete_pick))
	v.add_child(r2)
	return v


func _load_saved() -> void:
	_saved = {}
	var f := FileAccess.open(SAVE_FILE, FileAccess.READ)
	if f != null:
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			_saved = d
	_fill_saved()


func _write_saved() -> void:
	var f := FileAccess.open(SAVE_FILE, FileAccess.WRITE)
	if f == null:
		_say("[color=#ff8878]저장 실패 —— %s 에 쓸 수 없다[/color]" % SAVE_FILE)
		return
	f.store_string(JSON.stringify(_saved, "\t"))


func _fill_saved() -> void:
	if _save_list == null:
		return
	_save_list.clear()
	var names := _saved.keys()
	names.sort_custom(func(a, b): return str(_saved[a].get("t", "")) > str(_saved[b].get("t", "")))
	for nm in names:
		var e: Dictionary = _saved[nm]
		var da: Array = (e.get("A", {}) as Dictionary).get("deck", [])
		var db: Array = (e.get("B", {}) as Dictionary).get("deck", [])
		var i := _save_list.add_item("%s   ·  v%s  ·  A %d장%s : B %d장%s  ·  %s" % [nm, str(e.get("ver", "?")), da.size(), _src_text(e.get("A")), db.size(), _src_text(e.get("B")), str(e.get("t", ""))])
		_save_list.set_item_metadata(i, nm)


func _save_now() -> void:
	if not _ok(): return
	var nm := _save_name.text.strip_edges()
	if nm == "":
		nm = Time.get_datetime_string_from_system(false, true)
	var st := _state(0)
	for cp in ["A", "B"]:      # 11/30 사용자: 저장한 편성에 버전 · 유저 이름 (온라인 기록에서 넣은 덱이면 그 유저 · 그 판 버전)
		if side[cp].get("src") is Dictionary and not (side[cp].src as Dictionary).is_empty():
			st[cp]["src"] = (side[cp].src as Dictionary).duplicate()
	_saved[nm] = {"A": st.A, "B": st.B, "kit_all": _kit_all, "ver": Changelog.version(), "t": Time.get_datetime_string_from_system(false, true)}
	_write_saved()
	_fill_saved()
	_save_name.text = ""
	_say("편성 「%s」 저장 (%s)" % [nm, ProjectSettings.globalize_path(SAVE_FILE)])


func _load_pick() -> void:
	var sel := _save_list.get_selected_items()
	if sel.is_empty():
		_say("저장한 편성 목록에서 하나를 고르세요")
		return
	var nm := str(_save_list.get_item_metadata(sel[0]))
	var e: Dictionary = _saved.get(nm, {})
	if bool(e.get("kit_all", false)) and not _kit_all:
		_set_kit_all(true)      # 강화 칸을 거르기 전에 스위치부터
	var cps: Array = ["A", "B"] if _ptarget == "AB" else [_ptarget]
	for cp in cps:
		var s = e.get(cp)
		if not (s is Dictionary):
			continue
		var deck: Array = (s.get("deck", []) as Array).filter(func(k): return DB.C.has(str(k)) and DB.C[str(k)].kind != "retired").map(func(k): return str(k)).slice(0, 9)
		var form := str(s.get("form", "eorin"))
		_put_deck(cp, deck, {"kit": Share.clean_kit(s.get("kit", {}), deck), "form": form if FORMS.has(form) else "eorin",
			"morale": clampi(int(s.get("morale", 100)), 10, 150), "equip": bool(s.get("equip", true)), "src": s.get("src", {})})
	_say("편성 「%s」 불러옴 → %s" % [nm, " · ".join(cps.map(func(cp): return _side_name(cp)))])


func _delete_pick() -> void:
	var sel := _save_list.get_selected_items()
	if sel.is_empty():
		return
	var nm := str(_save_list.get_item_metadata(sel[0]))
	_saved.erase(nm)
	_write_saved()
	_fill_saved()
	_say("편성 「%s」 지움" % nm)


# ───────── 단축키 · 전장 접기 (11/29) ─────────
const HELP := [["Space", "시뮬 (도는 중이면 멈춤)"], ["Enter · R", "관전"], ["Ctrl+Enter", "같은 시드로 다시"], ["1 2 3 4 5", "판 수 1 · 10 · 20 · 50 · 100"],
	["Tab", "넣을 쪽 A ↔ B"], ["F · Ctrl+F", "넣을 쪽 이름 찾기 칸"], ["Delete", "덱에서 고른 줄 빼기"], ["X", "A ↔ B 바꾸기"], ["M", "거울전 A→B"],
	["T", "편성 도구 · 프리셋"], ["G", "전장 미리보기 접기 · 펴기"], ["Ctrl+S", "지금 양쪽 편성 저장"], ["Ctrl+C", "결과표 복사"], ["Ctrl+Shift+C", "공유 글 복사"],
	["Ctrl+V", "클립보드 공유 글 불러오기"], ["Esc", "창 닫기 · 관전 멈춤 · 두 번 = 제목으로"], ["?  · F1", "이 안내"]]


func _help_box() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UI.flat(Color("#101624"), Color(COL_A, 0.6), 1, 6, 12))
	p.anchor_left = 1.0
	p.anchor_right = 1.0
	p.anchor_top = 1.0
	p.anchor_bottom = 1.0
	p.offset_left = -470
	p.offset_right = -16
	p.offset_top = -560
	p.offset_bottom = -16
	p.visible = false
	var v := VBoxContainer.new()
	v.add_child(_lbl("단축키  (입력 칸에 글쇠가 있을 때는 그 칸이 먼저 —— Esc 로 빠져나온다)", 13, COL_A))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 14)
	for h in HELP:
		g.add_child(_lbl(h[0], 14, COL_WARN))
		g.add_child(_lbl(h[1], 14))
	v.add_child(g)
	p.add_child(v)
	return p


func _toggle_help() -> void:
	_help.visible = not _help.visible


func _toggle_view() -> void:
	_view_box.visible = not _view_box.visible
	_view_btn.text = "전장 ▸" if _view_box.visible else "전장 ◂"


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if _prof != null and _prof.visible:      # 카드가 떠 있으면 어디를 우클릭하든 닫기만
			_close_profile()
			get_viewport().set_input_as_handled()
		elif _view_box != null and _view_box.visible and view != null and view.stage != null and view.stage.get_global_rect().has_point(event.position):
			var sq = _squad_at(event.position)
			if sq != null:
				_profile_squad(str(sq.key), event.position)
				get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var ev := event as InputEventKey
	var kc := ev.keycode
	var ctrl := ev.ctrl_pressed or ev.meta_pressed
	var fo := get_viewport().gui_get_focus_owner()
	var typing := fo is LineEdit or fo is TextEdit
	if typing:
		if kc == KEY_ESCAPE:      # 입력 칸에서 빠져나오기
			fo.release_focus()
			get_viewport().set_input_as_handled()
		return
	if kc == KEY_F1 or ev.unicode == 63:      # ?
		_toggle_help()
		get_viewport().set_input_as_handled()
		return
	if kc == KEY_ESCAPE:
		_on_escape()
		get_viewport().set_input_as_handled()
		return
	if _tools != null and _tools.visible:      # 편성 도구 창 —— 그 창의 칸이 먼저
		return
	var done := true
	match kc:
		KEY_SPACE:
			_sim_or_stop()
		KEY_ENTER, KEY_KP_ENTER:
			if fo is ItemList and not ctrl:      # 후보 목록의 Enter 는 목록이 쓴다 (넣기)
				return
			if ctrl: _again()
			else: _watch()
		KEY_R:
			if ctrl: done = false
			else: _watch()
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_KP_1, KEY_KP_2, KEY_KP_3, KEY_KP_4, KEY_KP_5:
			if ctrl:
				done = false
			else:
				var n := (kc - KEY_KP_1) if kc >= KEY_KP_1 and kc <= KEY_KP_5 else (kc - KEY_1)
				games_box.value = GAMES[n]
				_say("판 수 %d" % GAMES[n])
		KEY_TAB:
			_set_target("B" if _target == "A" else "A")
		KEY_F:
			_pk[_target].search.grab_focus()
		KEY_DELETE:
			_delete_selected()
		KEY_X:
			if ctrl: done = false
			else: _swap()
		KEY_M:
			_mirror()
		KEY_T:
			_open_tools()
		KEY_G:
			_toggle_view()
		KEY_S:
			if ctrl: _save_now()
			else: done = false
		KEY_C:
			if ctrl and ev.shift_pressed:
				_share_copy()
			elif ctrl:
				if fo is RichTextLabel and (fo as RichTextLabel).get_selected_text() != "":
					return      # 고른 글 복사는 글 칸이
				_copy_result()
			else:
				done = false
		KEY_V:
			if ctrl: _share_load(DisplayServer.clipboard_get())
			else: done = false
		_:
			done = false
	if done:
		get_viewport().set_input_as_handled()


func _on_escape() -> void:
	if _prof != null and _prof.visible:
		_close_profile()
	elif _help.visible:
		_help.visible = false
	elif _tools != null and _tools.visible:
		_tools.visible = false
	elif _busy:
		_cancel = true
	elif view != null and view.running:
		view._set_speed(view._run_speed if view.speed == 0.0 else 0.0)
		_say("관전 %s (Esc)" % ("멈춤" if view.speed == 0.0 else "다시"))
	elif Time.get_ticks_msec() - _esc_at < 2000:
		_to_title()
	else:
		_esc_at = Time.get_ticks_msec()
		_say("[color=#e9bb7a]Esc 를 한 번 더 누르면 제목으로 나간다 (2초 안)[/color]")


## Delete —— 넣을 쪽에서 고른 줄을 먼저, 없으면 다른 쪽
func _delete_selected() -> void:
	for cp in [_target, "B" if _target == "A" else "A"]:
		var i: int = side[cp].sel
		if i >= 0 and i < side[cp].deck.size():
			var nm: String = DB.C[side[cp].deck[i]].name
			_remove_at(cp, i)
			_say("%s 덱에서 %s 뺌 (Delete)" % [_side_name(cp), nm])
			return
	_say("덱에서 뺄 줄을 먼저 고르세요 (이름 누르기)")

# ───────── 우클릭 장수 프로필 카드 (11/29 사용자 "우클릭으로 하면 해당 장수의 프로필 카드 띄워줘, 공방속 포함된") ─────────
# 장수 고르기 목록 · A/B 덱 줄(강화 효과 줄 포함) · 전장 부대(메달 · 삽화)를 우클릭하면 연다. 카드는 scripts/lab/lab_profile.gd 가 만든다.
# 수치: 덱 줄 = 지금 설정(진형 · 사기 · 장비(시드 칸의 시드) · 강화 · 엔진 수치)으로 엔진을 '준비'만 시켜 잰 전투 시작 값 (BattleView.start_stats 와 같은 길),
#       전장 부대 = 그 전투의 시작 값 (view.start_stats), 고르기 목록 = 카드 값(신화 배율만).

func _rclick_profile(ctrl: Control, cp: String, i: int, k: String) -> void:
	ctrl.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
			open_profile(k, cp, i, ctrl.get_global_transform_with_canvas() * ev.position)
			ctrl.accept_event())


## cp = "" 이면 고르기 목록 (덱 밖), "A" / "B" 면 그 덱의 i 번째 줄
func open_profile(k: String, cp := "", i := -1, at := Vector2(-1, -1)) -> void:
	if not DB.C.has(k):
		return
	var info := {"st": Profile.base_stats(k), "ups": [], "src": "카드 값 —— 덱에 넣으면 진형 · 사기 · 장비 · 강화를 반영한 전투 시작 값"}
	if cp != "":
		info = _deck_info(cp, i, k)
	_show_profile(k, info, at)


func _show_profile(k: String, info: Dictionary, at: Vector2) -> void:
	for c in _prof.get_children():
		_prof.remove_child(c)
		c.queue_free()
	var card := Profile.build(k, info)
	var sc := ScrollContainer.new()      # 키트 설명이 길면 화면 안에서 굴린다
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.mouse_filter = Control.MOUSE_FILTER_STOP
	sc.add_child(card)
	_prof.add_child(sc)
	_prof_k = k
	_prof.visible = true
	var vs := get_viewport_rect().size
	var h := minf(card.get_combined_minimum_size().y, vs.y - 24.0)
	sc.size = Vector2(Profile.W + 8.0, h)
	if at.x < 0:
		at = get_viewport().get_mouse_position()
	var pos := at + Vector2(16, -40)
	if pos.x + sc.size.x > vs.x - 8.0:      # 오른쪽으로 넘치면 마우스 왼쪽에
		pos.x = at.x - sc.size.x - 16.0
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vs.x - sc.size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vs.y - sc.size.y - 8.0))
	sc.position = pos
	await get_tree().process_frame      # 글 줄바꿈이 정해진 뒤 높이를 다시 맞춘다
	if not is_instance_valid(sc) or not is_instance_valid(card):
		return
	h = minf(card.get_combined_minimum_size().y, vs.y - 16.0)
	sc.size.y = h
	sc.position.y = clampf(sc.position.y, 8.0, maxf(8.0, vs.y - h - 8.0))


func _close_profile() -> void:
	if _prof == null:
		return
	_prof.visible = false
	_prof_k = ""
	for c in _prof.get_children():
		_prof.remove_child(c)
		c.queue_free()


## 덱 줄 —— 지금 설정으로 엔진을 준비시켜 그 장수의 시작 수치를 잰다 (재생 · 시뮬에는 손대지 않는다)
func _deck_info(cp: String, i: int, k: String) -> Dictionary:
	var s: Dictionary = side[cp]
	var info := {"st": Profile.base_stats(k), "ups": _ups(cp, k), "src": "카드 값 (양쪽 덱이 차야 전투 시작 값을 잰다)"}
	if s.deck.is_empty() or side.A.deck.is_empty() or side.B.deck.is_empty() or (view != null and view._loading):
		return info
	var sd := int(seed_box.value) if seed_box != null else 1
	var bt := _bt(sd)
	var tm := Battle.turn_mul
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	var b: Battle = RtBattle.make(sd)
	b._setup(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
	Battle.turn_mul = tm
	var nth: int = s.deck.slice(0, maxi(0, i)).count(k)
	for u in b.units:
		if u.camp != cp or str(u.c.id) != k:
			continue
		if nth > 0:
			nth -= 1
			continue
		info.st = _unit_st(b, u)
		info.src = "전투 시작 값 · %s 덱 · %s · %s줄 · 사기 %d · 시드 %d" % [_side_name(cp), DB.FORM[s.form].n if DB.FORM.has(s.form) else s.form, str(u.line), int(s.morale), sd]
		info.gear = _gear_text(u.item, u.item2, bool(s.equip))
		break
	return info


func _unit_st(b: Battle, u) -> Dictionary:
	var st := Profile.base_stats(str(u.c.id))
	for x in ["atk", "def", "spd"]:
		st[x] = [float(u.c[x]), b.eff(u, x)]
	st.tr = [float(u.c.tr), float(u.max)]
	return st


func _gear_text(i1, i2, on := true) -> String:
	var names := []
	for iid in [i1, i2]:
		if iid != null and DB.IT.has(iid):
			names.append(str(DB.IT[iid].name))
	if names.is_empty():
		return "장비 없음" if on else "장비 끔"
	return "장비 " + " · ".join(names)


## 전장 화면 위치 → 부대 (꾹 누르기와 같은 고르기 —— 2D 메달 · 삽화, 3D 부대)
func _squad_at(gpos: Vector2):
	if view.field == null:
		return null
	var pp: Vector2 = view.stage.get_global_transform_with_canvas().affine_inverse() * gpos
	if view.field.flat != null:
		var mq = view.hud.medal_at(pp) if view.hud != null else null
		if mq == null and Type2View.painting_on() and view.type2 != null and view.type2.painting != null:
			mq = view.type2.painting.squad_at(pp)
		return mq
	return view.field.squad_at(pp)


func _profile_squad(key: String, at: Vector2) -> void:
	if view == null or view.field == null or not view.field.squads.has(key):
		return
	var sq = view.field.squads[key]
	var k := str(sq.cid)
	if not DB.C.has(k):
		return
	var camp := key.left(1)
	var info := {"st": Profile.base_stats(k), "ups": [], "src": "전장 부대 · 카드 값 (시작 값을 잴 재료가 없다)"}
	var kt = view._p.get("policy", {}).get("kit") if view._p.get("policy") is Dictionary else null
	if kt is Dictionary and kt.get(camp) is Dictionary:
		info.ups = Array(kt[camp].get(k, []))
	var ss: Dictionary = view.start_stats(key)
	if not ss.is_empty():
		for x in ["atk", "def", "spd"]:
			info.st[x] = [float(ss[x][0]), float(ss[x][1])]
		info.st.tr = [float(DB.C[k].tr), float(ss.get("tr", DB.C[k].tr))]
		info.src = "전장 부대 %s · %s · %s줄 · 전투 시작 값 (시드 %s)" % [key, _side_name(camp) if camp in ["A", "B"] else camp, str(ss.get("line", "")), str(view._p.get("seed", ""))]
		info.gear = _gear_text(ss.get("item"), ss.get("item2"))
	_show_profile(k, info, at)
