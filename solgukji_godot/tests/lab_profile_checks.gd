extends Node
## 전투 실험실 우클릭 장수 프로필 카드 점검 (headless)
##   godot --headless --path solgukji_godot res://tests/lab_profile_checks.tscn [-- --shot=경로.png]
## 고르기 목록 · 덱 줄 우클릭 → 카드가 뜬다(공방속 · 키트), 다시 우클릭 · Esc · 바깥 클릭 → 닫힘, 좌클릭 동작(고르기 · 덱)은 그대로, 화면 안
const LabScene := "res://scenes/battle_lab.tscn"
const Kit := preload("res://scripts/kit.gd")
var fails := 0
var lab


func _ok(c: bool, what: String) -> void:
	print(("PASS " if c else "FAIL ") + what)
	if not c:
		fails += 1


func _click(pos: Vector2, btn := MOUSE_BUTTON_RIGHT) -> void:
	for down in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = btn
		ev.pressed = down
		ev.position = pos
		ev.global_position = pos
		get_viewport().push_input(ev, true)
		await get_tree().process_frame
	await get_tree().process_frame


func _key(kc: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = kc
	ev.pressed = true
	get_viewport().push_input(ev, true)
	await get_tree().process_frame


func _in_screen() -> bool:
	var sc: Control = lab._prof.get_child(0)
	var r := Rect2(sc.global_position, sc.size)
	return Rect2(Vector2.ZERO, lab.get_viewport_rect().size).encloses(r)


func _ready() -> void:
	get_tree().create_timer(90.0).timeout.connect(func(): print("FAIL timeout"); get_tree().quit(1))
	PlayLog.enabled = false
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
	lab = load(LabScene).instantiate()
	add_child(lab)
	for i in 8:
		await get_tree().process_frame
	# 덱에 키트 장수 (신화) 하나를 A 첫 줄로, 강화 한 칸
	var myth := ""
	for k in DB.C:
		if Kit.on(k) and Kit.can_up(k) and not DB.is_foe(k) and DB.C[k].kind != "retired":
			myth = k
			break
	_ok(myth != "", "키트 신화 장수 찾음 %s" % myth)
	lab.side.A.deck[0] = myth
	lab.side.A.kit = {myth: ["r"]}
	lab._opened["A:" + myth] = true
	lab._fill_deck("A")
	await get_tree().process_frame
	await get_tree().process_frame
	var deck0: Array = lab.side.A.deck.duplicate()
	# 1. 고르기 목록 우클릭
	var list: ItemList = lab._pk.A.list
	var r0 := list.get_item_rect(0)
	var lp := list.get_global_transform_with_canvas() * (r0.position + r0.size * 0.5)
	var want := str(list.get_item_metadata(0))
	await _click(lp)
	_ok(lab._prof.visible and lab._prof_k == want, "목록 우클릭 → 카드 (%s)" % lab._prof_k)
	_ok(lab._prof.find_child("ProfileStats", true, false) != null, "카드에 병력 · 공격 · 방어 · 속도 · 사거리 칸")
	_ok(_in_screen(), "카드가 화면 안")
	_ok(list.get_selected_items().is_empty() and lab.side.A.deck == deck0, "우클릭은 고르기 · 덱을 바꾸지 않는다")
	await _click(lp)
	_ok(not lab._prof.visible, "다시 우클릭 → 닫힘")
	# 좌클릭은 그대로 (고르기)
	await _click(lp, MOUSE_BUTTON_LEFT)
	_ok(not lab._prof.visible and list.is_selected(0), "좌클릭은 그대로 고르기")
	# 2. 덱 줄 우클릭 (이름 단추)
	var row: Control = lab.side.A.deck_list.get_child(0)
	var nb: Button = null
	for b in row.find_children("*", "Button", true, false):
		if (b as Button).toggle_mode and (b as Button).text.contains(DB.C[myth].name):
			nb = b
			break
	_ok(nb != null, "덱 첫 줄 이름 단추")
	var np := nb.get_global_transform_with_canvas() * (nb.size * 0.5)
	await _click(np)
	_ok(lab._prof.visible and lab._prof_k == myth, "덱 줄 우클릭 → 카드 (%s)" % lab._prof_k)
	var srcl := ""
	for l in lab._prof.find_children("*", "Label", true, false):
		if (l as Label).text.begins_with("전투 시작 값"):
			srcl = (l as Label).text
	_ok(srcl != "", "덱 줄은 전투 시작 실제 값 (%s)" % srcl)
	var kit_lines := 0
	var up_line := false
	for l in lab._prof.find_children("*", "Label", true, false):
		var t: String = (l as Label).text
		for sl in ["Q  ", "W  ", "E  ", "R  ", "P  "]:
			if t.begins_with(sl):
				kit_lines += 1
		if t.begins_with("◆ 강화"):
			up_line = true
	_ok(kit_lines >= 4 and up_line, "키트 Q~P 줄 %d · 강화한 R 표시" % kit_lines)
	_ok(_in_screen(), "덱 카드도 화면 안")
	_ok(lab.side.A.sel == -1 and lab.side.A.deck == deck0, "덱 우클릭은 줄 고르기 · 덱을 바꾸지 않는다")
	if shot != "":
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		DirAccess.make_dir_recursive_absolute(shot.get_base_dir())
		img.save_png(shot)
		print("shot ", shot)
	await _key(KEY_ESCAPE)
	_ok(not lab._prof.visible, "Esc → 닫힘")
	# 3. 바깥 좌클릭으로 닫힘
	await _click(np)
	_ok(lab._prof.visible, "다시 열림")
	await _click(Vector2(4, 1070), MOUSE_BUTTON_LEFT)
	_ok(not lab._prof.visible, "바깥 클릭 → 닫힘")
	# 4. 좌클릭 덱 줄 고르기는 그대로
	await _click(np, MOUSE_BUTTON_LEFT)
	await get_tree().process_frame
	_ok(lab.side.A.sel == 0, "덱 줄 좌클릭은 그대로 줄 고르기")
	# 5. 전장 부대 (꾹 누르기와 같은 함수) —— 관전 재료가 없으면 건너뛴다
	lab._watch(true)
	for i in 400:
		await get_tree().process_frame
		if lab.view.running and lab.view.field != null and not lab.view.field.squads.is_empty():
			break
	if lab.view.field != null and not lab.view.field.squads.is_empty():
		var key: String = lab.view.field.squads.keys()[0]
		lab._profile_squad(key, Vector2(1500, 300))
		_ok(lab._prof.visible and lab._prof_k == str(lab.view.field.squads[key].cid), "전장 부대 카드 (%s)" % key)
		_ok(_in_screen(), "전장 카드 화면 안")
		lab._close_profile()
		var hit := 0
		var gr: Rect2 = lab.view.stage.get_global_rect()
		for yy in range(6):
			for xx in range(6):
				var gp := gr.position + gr.size * Vector2((xx + 0.5) / 6.0, (yy + 0.5) / 6.0)
				if lab._squad_at(gp) != null:
					hit += 1
					if not lab._prof.visible:
						await _click(gp)
						_ok(lab._prof.visible, "전장 우클릭 → 카드 (%s)" % lab._prof_k)
						lab._close_profile()
		print("전장 격자 36칸 중 부대 %d칸" % hit)
		var pm: Dictionary = lab.view.hud._painted_medals if "_painted_medals" in lab.view.hud else {}
		print("flat=%s painting=%s medals=%d stage=%s" % [lab.view.field.flat != null, Type2View.painting_on(), pm.size(), gr])
		if not pm.is_empty():
			var mk: Dictionary = pm.values()[0]
			var gp2: Vector2 = lab.view.stage.get_global_transform_with_canvas() * Vector2(mk.at)
			await _click(gp2)
			_ok(lab._prof.visible, "전장 메달 우클릭 → 카드 (%s)" % lab._prof_k)
			lab._close_profile()
	else:
		print("SKIP 전장 부대 (전장 없음)")
	print("FAIL %d" % fails if fails > 0 else "ALL PASS lab profile")
	get_tree().quit(1 if fails > 0 else 0)
