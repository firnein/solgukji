extends Control
## 전투 실험실 (11/5 사용자: 전투 테스트용 툴) —— PC 에서 양쪽 덱을 골라 관전하거나 여러 판을 돌려 본다.
## 실행: tools/전투실험실.bat  (또는 godot --path solgukji_godot res://scenes/battle_lab.tscn)
## 11/28 사용자: 다른 PC 에서도 —— 배포판(EXE · APK) 제목 화면 아래 줄 「전투 실험실」로 들어오고 「← 제목으로」로 나간다.
##   tests/ 는 내보내기에서 빠지므로 scripts/lab · scenes/battle_lab.tscn · data/battle_lab_online.json 으로 옮겼다.
##   나갈 때 창 크기 · 늘이기 · 화면 방향과 엔진 수치(KNOBS · 켜고 끄기)를 들어올 때 값으로 되돌린다 —— 게임에 새지 않게.
##   공유 글(scripts/lab/lab_share.gd): 「공유 글 복사」 · 「불러오기」 —— 양쪽 덱 · 진형 · 작전 · 사기 · 장비 · 시드 · 엔진 수치
##   왼쪽 두 열 = 아군(A) · 적군(B) 덱 —— 카드 목록을 두 번 누르면 덱에 넣고, 덱에서 두 번 누르면 뺀다 (9장까지)
##   진형 · 작전 · 사기 · 장비(봇처럼 끼우기) 를 고른다. '무작위' 는 그 등급 9장
##   기본은 온라인 기록의 비슷한 PV 편성. 혼합 예시와 등급별 인원 입력, 선택 칸 교체로 변형한다.
##   가운데 = 시드 · 판 수 · 관전 / 시뮬 / 양쪽 바꾸기 · 엔진 수치(점검용 static) · 결과
##   오른쪽 = 실제 게임 전투 화면 (BattleView) —— 직접 지휘 버튼으로 고유기 · 군령도 써 볼 수 있다

const FORMS := ["eorin", "hagik", "bongsi", "anwol", "bangwon", "anhaeng", "chuhaeng", "jangsa"]
const Decks := preload("res://scripts/lab/battle_lab_decks.gd")
const Share := preload("res://scripts/lab/lab_share.gd")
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

var side := {}           # "A" / "B" -> {deck: Array, list: ItemList, deck_list: ItemList, form, tac, morale, equip, tier, tag, foe}
var view: BattleView
var _style_btn: OptionButton
var out: RichTextLabel
var seed_box: SpinBox
var seed_rand: CheckBox
var games_box: SpinBox
var _busy := false
var _knob_def := {}
var _online := {}
var _online_folder := Decks.ONLINE_DIR
var _online_pick: OptionButton
var _preset_pick: OptionButton
var _online_status: Label
var _pair_status: Label
var _knob_box := {}      # 수치 이름 -> SpinBox / CheckBox (공유 글을 불러오면 칸도 맞춘다)
var _win0 := {}          # 들어올 때 창 상태 —— 나갈 때 되돌린다
var _paste: LineEdit
var _expect := {}        # 불러온 공유 글의 결과 —— 같은 설정으로 관전하면 맞춰 본다
var _expect_sig := ""
var _watch_sig := ""
var _last := {}          # 마지막 관전 결과 {sig, r}


func _ready() -> void:
	var win := get_window()
	_win0 = {"mode": win.content_scale_mode, "size": win.size, "pos": win.position, "cs": win.content_scale_size,
		"aspect": win.content_scale_aspect, "wmode": win.mode, "orient": DisplayServer.screen_get_orientation()}
	if OS.has_feature("mobile"):      # 휴대폰 —— 가로로 돌리고 넓은 논리 화면을 줄여 담는다
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
		win.content_scale_size = Vector2i(1700, 1000)
	else:
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		if win.mode == Window.MODE_WINDOWED:
			var scr := DisplayServer.screen_get_usable_rect(win.current_screen).size
			win.size = Vector2i(mini(1700, scr.x - 20), mini(1000, scr.y - 60)) if scr.x > 800 else Vector2i(1700, 1000)
			win.move_to_center()
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("#0d111b")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := HBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 8
	root.offset_top = 8
	root.offset_right = -8
	root.offset_bottom = -8
	root.add_theme_constant_override("separation", 8)
	add_child(root)
	root.add_child(_side_col("A", "아군 (A)"))
	root.add_child(_side_col("B", "적군 (B)"))
	root.add_child(_mid_col())
	var vp := PanelContainer.new()
	vp.custom_minimum_size = Vector2(430, 0)
	root.add_child(vp)
	view = BattleView.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vp.add_child(view)
	view.ended.connect(func(res, _inp): _report([res], "관전 결과"); _watched(res))
	await get_tree().process_frame
	Settings.load_cfg()      # 11/6 사용자: 실험실에서 전투 설정(화풍 · 품질)을 바꿀 수 없다 —— 게임 설정을 읽고 가운데 열에서 바꾼다
	# 11/11 사용자: 실험실도 기본 타입2 —— 저장된 설정이 무엇이든 시작은 타입2 (저장하지 않는다. 가운데 열에서 바꾸면 그때 저장)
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
	_dev_args()


## 제목 화면으로 —— 창 · 엔진 수치는 _exit_tree 가 되돌린다
func _to_title() -> void:
	get_tree().change_scene_to_file.call_deferred(ProjectSettings.get_setting("application/run/main_scene", "res://scenes/game.tscn"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:      # Android 뒤로
		_to_title()


func _exit_tree() -> void:
	for k in _knob_def:
		_kset(k, _knob_def[k])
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


## 점검용 —— --gauto=watch|sim --preset=0(온라인)|1~5(혼합) --gshot=경로 --after=초 --gpos=x,y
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
	match a.get("gauto", ""):
		"watch": _watch()
		"sim": _sim()
	if a.has("gshot"):
		await get_tree().create_timer(float(a.get("after", "3"))).timeout
		get_viewport().get_texture().get_image().save_png(a.gshot)
		get_tree().quit()


# ───────── 덱 열 ─────────

func _side_col(cp: String, title: String) -> Control:
	var s := {"deck": [], "form": "eorin", "tac": "균형", "morale": 100, "equip": true, "tier": 0, "tag": "", "foe": cp == "B"}
	side[cp] = s
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(290, 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 4)
	var h := Label.new()
	h.text = title
	h.add_theme_color_override("font_color", Color("#d8b56a") if cp == "A" else Color("#e07a6a"))
	h.add_theme_font_size_override("font_size", 18)
	v.add_child(h)
	# 거르기
	var fr := HBoxContainer.new()
	var tier := OptionButton.new()
	tier.add_item("모든 등급", 0)
	tier.add_item("기인", 99)      # 11/11 사용자: 실험실에 기인이 안 보인다 —— 기인은 등급이 전설로 같아 목록에 섞여 있었다. 따로 거르기
	for t in range(8, 0, -1):
		if DB.TIER.has(t):
			tier.add_item(DB.TIER[t].n, t)
	tier.item_selected.connect(func(i): s.tier = tier.get_item_id(i); _fill(cp))
	fr.add_child(tier)
	var tag := OptionButton.new()
	tag.add_item("모든 병종")
	for tg in DB.D.TAGORDER:
		tag.add_item(tg)
	tag.item_selected.connect(func(i): s.tag = "" if i == 0 else tag.get_item_text(i); _fill(cp))
	fr.add_child(tag)
	var foe := CheckBox.new()
	foe.text = "적 전용"
	foe.button_pressed = s.foe
	foe.toggled.connect(func(on): s.foe = on; _fill(cp))
	fr.add_child(foe)
	v.add_child(fr)
	var search := LineEdit.new()
	search.placeholder_text = "이름 찾기"
	search.text_changed.connect(func(_t): _fill(cp))
	s["search"] = search
	v.add_child(search)
	var list := ItemList.new()
	list.custom_minimum_size.y = 120
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.item_activated.connect(func(i): _add(cp, str(list.get_item_metadata(i))))
	s["list"] = list
	v.add_child(list)
	var dl := Label.new()
	dl.text = "덱 · 선택 후 후보로 교체 / 두 번 눌러 삭제"
	dl.add_theme_font_size_override("font_size", 11)
	v.add_child(dl)
	var deck := ItemList.new()
	deck.custom_minimum_size = Vector2(0, 180)
	deck.item_activated.connect(func(i): s.deck.remove_at(i); _fill_deck(cp))
	s["deck_list"] = deck
	v.add_child(deck)
	var replace_row := HBoxContainer.new()
	var replace_button := Button.new()
	replace_button.text = "후보로 선택 칸 교체"
	replace_button.add_theme_font_size_override("font_size", 12)
	replace_button.pressed.connect(func(): _replace_selected(cp))
	replace_row.add_child(replace_button)
	v.add_child(replace_row)
	var sum := Label.new()
	sum.add_theme_font_size_override("font_size", 11)
	sum.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sum.custom_minimum_size.y = 48
	s["sum"] = sum
	v.add_child(sum)
	# 진형 · 작전 · 사기 · 장비
	var r1 := HBoxContainer.new()
	var fo := OptionButton.new()
	for f in FORMS:
		fo.add_item(DB.FORM[f].n if DB.FORM.has(f) else f)
	fo.item_selected.connect(func(i): s.form = FORMS[i])
	s["form_btn"] = fo
	r1.add_child(fo)
	var ta := OptionButton.new()
	for t in Run.TACS:
		ta.add_item(t)
	ta.item_selected.connect(func(i): s.tac = ta.get_item_text(i))
	s["tac_btn"] = ta
	r1.add_child(ta)
	v.add_child(r1)
	var r2 := HBoxContainer.new()
	var ml := Label.new()
	ml.text = "사기"
	r2.add_child(ml)
	var mo := SpinBox.new()
	mo.min_value = 10
	mo.max_value = 150
	mo.value = 100
	mo.value_changed.connect(func(x): s.morale = int(x))
	s["morale_box"] = mo
	r2.add_child(mo)
	var eq := CheckBox.new()
	eq.text = "장비"
	eq.button_pressed = true
	eq.toggled.connect(func(on): s.equip = on)
	s["equip_box"] = eq
	r2.add_child(eq)
	v.add_child(r2)
	v.add_child(_mix_controls(cp))
	var r3 := HFlowContainer.new()
	for t in [8, 7, 6, 5, 4, 3]:
		var b := Button.new()
		b.text = "무작위 " + DB.TIER[t].n
		b.add_theme_font_size_override("font_size", 11)
		b.pressed.connect(func(): _random(cp, t))
		r3.add_child(b)
	var bk := Button.new()
	bk.text = "무작위 기인"
	bk.add_theme_font_size_override("font_size", 11)
	bk.pressed.connect(func(): _random_kiin(cp))
	r3.add_child(bk)
	v.add_child(r3)
	var r4 := HBoxContainer.new()
	var rec := Button.new()
	rec.text = "덱에 맞는 작전"
	rec.pressed.connect(func(): _set_tac(cp, Run.recommend_tac(s.deck)[0]))
	r4.add_child(rec)
	var clr := Button.new()
	clr.text = "비우기"
	clr.pressed.connect(func(): s.deck.clear(); _fill_deck(cp))
	r4.add_child(clr)
	v.add_child(r4)
	_fill.call_deferred(cp)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 290
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	return scroll


func _mix_controls(cp: String) -> Control:
	var box := VBoxContainer.new()
	var title := Label.new()
	title.text = "혼합 등급 · 인원 수를 바꾸고 다시 뽑기"
	title.add_theme_font_size_override("font_size", 12)
	box.add_child(title)
	var grid := GridContainer.new()
	grid.columns = 6
	side[cp]["mix"] = []
	for grade in Decks.GRADES:
		var label := Label.new()
		label.text = "기인" if grade == 99 else DB.TIER[grade].n
		label.add_theme_font_size_override("font_size", 11)
		grid.add_child(label)
		var count := SpinBox.new()
		count.max_value = 9
		count.custom_minimum_size.x = 48
		count.get_line_edit().add_theme_font_size_override("font_size", 12)
		count.value_changed.connect(func(_x): _mix_changed(cp))
		side[cp].mix.append(count)
		grid.add_child(count)
	box.add_child(grid)
	var row := HBoxContainer.new()
	var generate := Button.new()
	generate.text = "이 구성으로 다시 뽑기"
	generate.add_theme_font_size_override("font_size", 12)
	generate.pressed.connect(func(): _random_mix(cp))
	side[cp]["mix_button"] = generate
	row.add_child(generate)
	var total := Label.new()
	total.add_theme_font_size_override("font_size", 12)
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
	_set_tac(cp, Run.recommend_tac(deck)[0])


func _replace_selected(cp: String) -> void:
	var s: Dictionary = side[cp]
	var slot: PackedInt32Array = s.deck_list.get_selected_items()
	var candidate: PackedInt32Array = s.list.get_selected_items()
	if slot.is_empty() or candidate.is_empty():
		_say("덱에서 바꿀 장수와 위 목록의 후보를 각각 선택해 주세요.")
		return
	s.deck[slot[0]] = str(s.list.get_item_metadata(candidate[0]))
	_fill_deck(cp)
	s.deck_list.select(slot[0])


func _cards(cp: String) -> Array:
	var s: Dictionary = side[cp]
	var q: String = s.search.text.strip_edges()
	var ks := DB.C.keys().filter(func(k):
		var c: Dictionary = DB.C[k]
		if c.kind == "retired": return false
		if DB.is_foe(k) and not s.foe: return false
		if s.tier == 99:
			if c.kind != "kiin": return false
		elif s.tier > 0 and (c.tier != s.tier or c.kind == "kiin"): return false
		if s.tag != "" and c.tag != s.tag: return false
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
	return "[%s] %s · %s%s" % [DB.tier_name(k), c.name, c.tag, "  (적)" if DB.is_foe(k) else ""]


func _fill(cp: String) -> void:
	var list: ItemList = side[cp].list
	list.clear()
	for k in _cards(cp):
		var i := list.add_item(_label(k))
		list.set_item_metadata(i, k)
		list.set_item_custom_fg_color(i, DB.tier_color(k))


func _fill_deck(cp: String) -> void:
	var s: Dictionary = side[cp]
	var dl: ItemList = s.deck_list
	dl.clear()
	var tr := 0
	var pv := 0
	for k in s.deck:
		var i := dl.add_item(_label(k))
		dl.set_item_custom_fg_color(i, DB.tier_color(k))
		tr += int(DB.C[k].tr)
		pv += int(DB.C[k].pv)
	s.sum.text = "%d장 · 병력 %s · PV %d · 추천 %s\n%s" % [s.deck.size(), _num(tr), pv, Run.recommend_tac(s.deck)[0], Decks.summary(s.deck)]
	var counts := Decks.counts_of(s.deck)
	for i in counts.size():
		s.mix[i].set_value_no_signal(counts[i])
	_mix_changed(cp)
	_update_pair_status()


func _add(cp: String, k: String) -> void:
	var s: Dictionary = side[cp]
	if s.deck.size() >= 9:
		_say("덱은 9장까지")
		return
	s.deck.append(k)
	_fill_deck(cp)


## 11/11 기인 9장 무작위 (기인 카드가 9장보다 적으면 그만큼)
func _random_kiin(cp: String) -> void:
	var s: Dictionary = side[cp]
	var pool := DB.C.keys().filter(func(k): return DB.is_kiin(k))
	pool.shuffle()
	s.deck = pool.slice(0, 9)
	_fill_deck(cp)
	_set_tac(cp, Run.recommend_tac(s.deck)[0])


func _random(cp: String, t: int) -> void:
	var s: Dictionary = side[cp]
	var pool := DB.by_tier(t).filter(func(k): return not DB.is_kiin(k) and DB.C[k].kind != "retired")
	pool.shuffle()
	s.deck = pool.slice(0, 9)
	_fill_deck(cp)
	_set_tac(cp, Run.recommend_tac(s.deck)[0])


func _set_tac(cp: String, t: String) -> void:
	side[cp].tac = t
	var b: OptionButton = side[cp].tac_btn
	for i in b.item_count:
		if b.get_item_text(i) == t:
			b.select(i)


# ───────── 가운데 ─────────

func _preset_controls() -> Control:
	var box := VBoxContainer.new()
	_preset_pick = OptionButton.new()
	_preset_pick.add_item("온라인 기록 · PV가 비슷한 두 편성")
	for preset in Decks.PRESETS:
		_preset_pick.add_item(preset.name)
	_preset_pick.item_selected.connect(func(i): _online_pick.disabled = i != 0)
	box.add_child(_preset_pick)
	var row := HBoxContainer.new()
	var apply := Button.new()
	apply.text = "양쪽 배치 / 장수 다시 뽑기"
	apply.add_theme_font_size_override("font_size", 12)
	apply.pressed.connect(_apply_preset)
	row.add_child(apply)
	var refresh := Button.new()
	refresh.text = "기록 새로 읽기"
	refresh.add_theme_font_size_override("font_size", 12)
	refresh.pressed.connect(func(): _reload_online(_online_folder))
	row.add_child(refresh)
	var folder := Button.new()
	folder.text = "기록 폴더"
	folder.add_theme_font_size_override("font_size", 12)
	folder.pressed.connect(_choose_online_folder)
	folder.visible = not OS.has_feature("mobile")      # 휴대폰은 파일 고르기 창이 없다 —— 동봉 표본만
	row.add_child(folder)
	box.add_child(row)
	_online_pick = OptionButton.new()
	_online_pick.tooltip_text = "아군으로 쓸 실제 온라인 편성입니다. 양쪽 배치를 누르면 PV 차이 10% 이내의 다른 기록 편성을 적군으로 고릅니다."
	box.add_child(_online_pick)
	_online_status = Label.new()
	_online_status.add_theme_font_size_override("font_size", 11)
	_online_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_online_status.custom_minimum_size.y = 34
	box.add_child(_online_status)
	_pair_status = Label.new()
	_pair_status.add_theme_font_size_override("font_size", 12)
	box.add_child(_pair_status)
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
	_online_status.tooltip_text = "%s\n읽지 못한 편성/줄: %d. 실제 카드·진형·작전·사기를 복원하며 승패 재생은 새 시드로 계산합니다." % [ProjectSettings.globalize_path(folder), _online.skipped]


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
			for key in ["deck", "form", "tac", "morale", "equip"]:
				side[cp][key] = record[key].duplicate() if record[key] is Array else record[key]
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
			_fill_deck(cp)
			_set_tac(cp, Run.recommend_tac(side[cp].deck)[0])
		_say("혼합 예시를 양쪽에 배치했습니다. 등급별 인원을 고치거나 선택 칸만 교체할 수 있습니다.")


func _sync_side_controls(cp: String) -> void:
	var s: Dictionary = side[cp]
	s.form_btn.select(FORMS.find(s.form))
	_set_tac(cp, s.tac)
	s.morale_box.value = s.morale
	s.equip_box.button_pressed = s.equip


func _update_pair_status() -> void:
	if _pair_status == null:
		return
	var a := Decks.pv(side.A.deck)
	var b := Decks.pv(side.B.deck)
	var gap := 100.0 * absf(a - b) / maxf(1.0, maxf(a, b))
	_pair_status.text = "현재 전력 PV  A %d : B %d · 차이 %.1f%%" % [a, b, gap]
	_pair_status.modulate = Color("#e9bb7a") if gap > 10.0 else Color("#a4d9c4")


func _mid_col() -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(420, 0)
	v.add_theme_constant_override("separation", 6)
	var hr := HBoxContainer.new()
	var back := Button.new()
	back.text = "← 제목으로"
	back.pressed.connect(_to_title)
	hr.add_child(back)
	var h := Label.new()
	h.text = "  전투 실험실"
	h.add_theme_color_override("font_color", Color("#d8b56a"))
	h.add_theme_font_size_override("font_size", 20)
	hr.add_child(h)
	v.add_child(hr)
	v.add_child(_share_controls())
	v.add_child(_preset_controls())
	var r := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "시드"
	r.add_child(sl)
	seed_box = SpinBox.new()
	seed_box.max_value = 999999
	seed_box.value = 1
	r.add_child(seed_box)
	seed_rand = CheckBox.new()
	seed_rand.text = "관전마다 새 시드"
	seed_rand.button_pressed = true
	r.add_child(seed_rand)
	v.add_child(r)
	# 전장 화풍 · 품질 (게임 설정과 같은 파일에 저장 —— 3D ↔ 2D 는 다음 관전부터)
	var rs := HBoxContainer.new()
	var stl := Label.new()
	stl.text = "화풍"
	rs.add_child(stl)
	var style := OptionButton.new()
	_style_btn = style
	for nm in ["기본 3D", "수묵", "타입2 (전쟁삽화)", "점묘 (2D)"]:
		style.add_item(nm)
	style.selected = 2 if Settings.type2 else (1 if Settings.sumuk else (3 if Settings.dots else 0))
	style.item_selected.connect(func(i):
		Settings.sumuk = i == 1
		Settings.type2 = i == 2
		Settings.dots = i == 3
		Settings.save_cfg()
		view.apply_style())
	rs.add_child(style)
	var ql := Label.new()
	ql.text = "  품질"
	rs.add_child(ql)
	var qual := OptionButton.new()
	for nm in Settings.QUALITY_N:
		qual.add_item(nm)
	qual.selected = clampi(Settings.quality, 0, 2)
	qual.item_selected.connect(func(i):
		Settings.quality = i
		Settings.apply()
		Settings.apply_port(view.port)
		Settings.save_cfg())
	rs.add_child(qual)
	var hint := Label.new()
	hint.text = "  (3D↔2D 는 다음 관전부터)"
	hint.add_theme_color_override("font_color", Color("#8a8f9a"))
	rs.add_child(hint)
	v.add_child(rs)
	var r2 := HBoxContainer.new()
	var watch := Button.new()
	watch.text = "관전 ▶"
	watch.pressed.connect(_watch)
	r2.add_child(watch)
	var gl := Label.new()
	gl.text = "  판 수"
	r2.add_child(gl)
	games_box = SpinBox.new()
	games_box.min_value = 1
	games_box.max_value = 1000
	games_box.value = 50
	r2.add_child(games_box)
	var sim := Button.new()
	sim.text = "시뮬 돌리기"
	sim.pressed.connect(_sim)
	r2.add_child(sim)
	var sw := Button.new()
	sw.text = "A ↔ B"
	sw.pressed.connect(_swap)
	r2.add_child(sw)
	v.add_child(r2)
	# 엔진 수치
	var kp := VBoxContainer.new()
	var kl := Label.new()
	kl.text = "엔진 수치 (이 창에서만 —— 게임에는 그대로)"
	kl.add_theme_font_size_override("font_size", 12)
	kl.add_theme_color_override("font_color", Color("#8b93a6"))
	kp.add_child(kl)
	var grid := GridContainer.new()
	grid.columns = 2
	for kn in KNOBS:
		var cur := float(_kget(kn[2]))
		_knob_def[kn[2]] = cur
		var l := Label.new()
		l.text = kn[0]
		l.add_theme_font_size_override("font_size", 12)
		grid.add_child(l)
		var sb := SpinBox.new()
		sb.min_value = kn[3]
		sb.max_value = kn[4]
		sb.step = kn[5]
		sb.value = cur
		sb.value_changed.connect(func(x): _kset(kn[2], float(String.num(x, 6))))      # 칸 걸음이 남기는 끝자리(1.5000000000000002)를 떼어 공유 글과 같은 값
		_knob_box[kn[2]] = sb
		grid.add_child(sb)
	kp.add_child(grid)
	var tg := HBoxContainer.new()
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
	v.add_child(kp)
	out = RichTextLabel.new()
	out.bbcode_enabled = true
	out.selection_enabled = true
	out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	out.add_theme_font_size_override("normal_font_size", 13)
	out.add_theme_font_size_override("bold_font_size", 13)
	v.add_child(out)
	var cp := Button.new()
	cp.text = "결과 복사"
	cp.pressed.connect(func(): DisplayServer.clipboard_set(out.get_parsed_text()); _say("복사했다"))
	v.add_child(cp)
	return v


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


func _num(n) -> String:
	var s := str(int(n))
	var o := ""
	while s.length() > 3:
		o = "," + s.substr(s.length() - 3) + o
		s = s.substr(0, s.length() - 3)
	return s + o


## 지금 설정 (공유 글 · 전투 만들기가 같이 쓴다) —— 장비 · 자리는 시드와 덱에서 다시 만든다
func _state(sd: int) -> Dictionary:
	var st := {"seed": sd, "knobs": {}}
	for k in _knob_def:
		st.knobs[k] = _kget(k)
	for cp in ["A", "B"]:
		var s: Dictionary = side[cp]
		st[cp] = {"deck": s.deck.duplicate(), "form": s.form, "tac": s.tac, "morale": int(s.morale), "equip": bool(s.equip)}
	return st


func _bt(sd: int) -> Dictionary:
	return Share.battle(_state(sd), sd)


# ───────── 공유 글 ─────────

func _share_controls() -> Control:
	var box := VBoxContainer.new()
	var row := HBoxContainer.new()
	var cp := Button.new()
	cp.text = "공유 글 복사"
	cp.tooltip_text = "양쪽 덱 · 진형 · 작전 · 사기 · 장비 · 시드 · 엔진 수치를 한 줄 글로 복사한다. 받은 사람이 「불러오기」하면 같은 전투"
	cp.pressed.connect(_share_copy)
	row.add_child(cp)
	var ld := Button.new()
	ld.text = "불러오기"
	ld.tooltip_text = "아래 칸에 붙인 글을, 칸이 비었으면 클립보드의 글을 읽는다"
	ld.pressed.connect(func(): _share_load(_paste.text if _paste.text.strip_edges() != "" else DisplayServer.clipboard_get()))
	row.add_child(ld)
	box.add_child(row)
	_paste = LineEdit.new()
	_paste.placeholder_text = "받은 공유 글 붙여넣기 (비우면 클립보드)"
	_paste.clear_button_enabled = true
	box.add_child(_paste)
	return box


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
	for cp in ["A", "B"]:
		for key in ["deck", "form", "tac", "morale", "equip"]:
			side[cp][key] = st[cp][key]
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


func _watch() -> void:
	if not _ok(): return
	if seed_rand.button_pressed:
		seed_box.value = randi() % 1000000
	var bt := _bt(int(seed_box.value))
	_watch_sig = _sig(_state(int(seed_box.value)))
	out.text = "관전 중 —— 시드 %d" % int(seed_box.value)
	view.play(bt, false)


func _sim() -> void:
	if _busy or not _ok(): return
	_busy = true
	var n := int(games_box.value)
	var s0 := int(seed_box.value)
	var res := []
	var t0 := Time.get_ticks_msec()
	for i in n:
		var bt := _bt(s0 + i)
		res.append(Run.simulate(bt, [], Run.policy_for(bt)))
		if i % 5 == 4:
			out.text = "시뮬 %d / %d …" % [i + 1, n]
			await get_tree().process_frame
	_report(res, "시뮬 %d판 (시드 %d~%d, %.1f초)" % [n, s0, s0 + n - 1, (Time.get_ticks_msec() - t0) / 1000.0])
	_busy = false


func _swap() -> void:
	var a: Dictionary = side.A
	var b: Dictionary = side.B
	for key in ["deck", "form", "tac", "morale", "equip"]:
		var x = a[key]
		a[key] = b[key]
		b[key] = x
	for cp in ["A", "B"]:
		_fill_deck(cp)
		_sync_side_controls(cp)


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
			var e: Dictionary = units.get(u.key, {"name": u.name, "tier": u.tier, "tag": u.tag, "camp": u.camp, "line": u.line,
				"dmg": 0.0, "taken": 0.0, "heal": 0.0, "kills": 0.0, "mdmg": 0.0, "alive": 0.0})
			e.dmg += u.dmg; e.taken += u.get("taken", 0); e.heal += u.heal; e.kills += u.kills; e.mdmg += u.mdmg
			e.alive += 1.0 if u.alive else 0.0
			units[u.key] = e
		for cp in ["A", "B"]:
			left[cp] += tot[cp][0] / maxf(1.0, tot[cp][1])
	var t := "[b]%s[/b]\n" % title
	t += "아군 승률 [b]%d%%[/b] (%d승 %d무 %d패) · 평균 길이 %.1f턴\n" % [roundi(100.0 * w / n), w, d, n - w - d, turns / n]
	t += "평균 잔존 병력 —— 아군 %d%% · 적군 %d%%\n\n" % [roundi(100 * left.A / n), roundi(100 * left.B / n)]
	for cp in ["A", "B"]:
		var ks := units.keys().filter(func(k): return units[k].camp == cp)
		var sum_dmg := 0.0
		for k in ks: sum_dmg += units[k].dmg
		ks.sort_custom(func(a, b): return units[a].dmg > units[b].dmg)
		t += "[color=%s][b]%s[/b][/color]\n" % ["#d8b56a" if cp == "A" else "#e07a6a", "아군" if cp == "A" else "적군"]
		t += "[table=8][cell][b]장수[/b][/cell][cell][b]병종[/b][/cell][cell][b]자리[/b][/cell][cell][b]준 피해[/b][/cell][cell][b]몫[/b][/cell][cell][b]받은 피해[/b][/cell][cell][b]격파[/b][/cell][cell][b]생존[/b][/cell]"
		for k in ks:
			var e: Dictionary = units[k]
			t += "[cell][color=#%s]%s[/color]  [/cell][cell]%s  [/cell][cell]%s  [/cell][cell]%s  [/cell][cell]%d%%  [/cell][cell]%s  [/cell][cell]%.1f  [/cell][cell]%d%%[/cell]" % [
				DB.TIER[int(e.tier)].c.to_html(false), e.name, e.tag, e.line, _num(e.dmg / n), roundi(100 * e.dmg / maxf(1, sum_dmg)),
				_num(e.taken / n), e.kills / n, roundi(100 * e.alive / n)]
		t += "[/table]\n\n"
	out.text = t
