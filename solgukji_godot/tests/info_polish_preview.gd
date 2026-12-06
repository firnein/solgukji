extends Control
## 세 정보창을 실제 GameScreen 경로로 확인한다. -- --gnew=71 --kind=detail|forge|battle --tag=before --focus
func _ready() -> void:
	get_tree().create_timer(60.0).timeout.connect(func(): get_tree().quit(1))
	PlayLog.enabled = false
	DB.warm_enabled = false
	var args := {}
	for value in OS.get_cmdline_user_args():
		var pair := value.trim_prefix("--").split("=", true, 1)
		args[pair[0]] = pair[1] if pair.size() > 1 else "1"
	var gs := GameScreen.new()
	gs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gs)
	for i in 4:
		await get_tree().process_frame
	if gs.run == null:
		gs.run = Run.new()
		gs.run.new_game(5100)
	var candidates := DB.C.keys().filter(func(k): return DB.RECOF.has(k) and not DB.is_foe(k) and DB.C[k].get("sks", []).size() >= 2)
	candidates.sort_custom(func(a, b): return DB.C[a].tier > DB.C[b].tier if DB.C[a].tier != DB.C[b].tier else a < b)
	var cid: String = candidates[0]
	for k in candidates:
		if DB.person(k) == str(args.get("who", "주유")):
			cid = k
			break
	gs._open["card_skills"] = true
	match str(args.get("kind", "detail")):
		"title":
			gs._dev_title = {"save": false, "live": args.has("live")}
			gs._build_title()
		"recruit":
			gs.run.auto_draw()
			gs._title.hide()
			gs.run.give(DB.by_tier(4)[0], 3)
			gs.run.give(DB.by_tier(3)[0], 2)
			gs.go("draw")
			if args.has("receipt"):
				gs._draw_reveal(gs.run.last_draw)
				await get_tree().create_timer(0.22).timeout
		"forge": gs.recipe_sheet(cid)
		"peers":
			gs.online = Online.new()
			gs.online.gs = gs
			gs.add_child(gs.online)
			gs.online.dev_max = 4
			gs.online.dev_fake_room("morning+rank")
			gs.online.room.seats[1].name = "이름이아주긴군웅입니다"
			gs.online.room.seats[1].st = "busy"
			gs.go("rank")
		"supply":
			var iid := str(args.get("item", "i81"))
			gs.run.uniq_offer = [iid]
			gs._unique_sheet()
			gs._confirm_unique(iid)
		"battle":
			var helper = preload("res://tests/formation_preview.gd").new()
			var a: Array = DB.auto_place(helper._cards(["주유", "육손", "제갈량", "방통", "감녕", "황개", "정보", "조운", "관우"]), "eorin")
			var b: Array = DB.auto_place(helper._cards(["조조", "하후연", "사마의", "마초", "허저", "곽가", "손권", "여포", "화타"]), "hagik")
			helper.free()
			if not a.has(cid):
				a[0] = cid
			var result := RtBattle.new(5100).run(a, "eorin", 100, null, b, "hagik", 100, null, "", "", [], {"A": "auto", "B": "auto"})
			gs._battle.visible = true
			gs._battle.play_res(result, "pvp")
			var key := ""
			for unit in gs._battle.field.order:
				if unit.camp == "A" and unit.cid == cid:
					key = unit.key
			if args.has("escape"):
				var exits: Array = result.ev.filter(func(e): return e.has("escape") and str(e.f).begins_with("A"))
				assert(not exits.is_empty(), "The real replay must contain escape events")
				var matching: Array = exits.filter(func(e): return str(e.f) == key)
				var event: Dictionary = matching[0] if not matching.is_empty() else exits[0]
				key = event.f
				cid = gs._battle.field.squads[key].cid
				var index: int = result.ev.find(event)
				while gs._battle.live_i < index or gs._battle.clock < float(event.tm) + BattleView.OPEN_RT + float(args.get("escape_delay", "0.2")):
					await get_tree().process_frame
				print("ACTUAL_ESCAPE ", event.escape, " clock=", gs._battle.clock, " source_tm=", event.tm)
			gs._battle.speed = 0.0
			gs.battle_unit_sheet(key)
		_: gs.card_info(cid)
	for i in 8:
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	if args.has("focus"):
		for label in gs._sheet.find_children("*", "Label", true, false):
			if label.is_visible_in_tree() and (label.text.begins_with("기술") or label.text == "일반 기술"):
				gs._sheet_scroll.scroll_vertical += int(label.global_position.y - gs._sheet_scroll.global_position.y - 8)
				break
		for i in 3:
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
	var drag_ok := true
	if args.has("drag"):
		var bar := gs._sheet_scroll.get_v_scroll_bar()
		var start := bar.get_global_rect().position + Vector2(bar.size.x * 0.5, minf(12.0, bar.size.y * 0.05))
		var press := InputEventMouseButton.new()
		press.button_index = MOUSE_BUTTON_LEFT
		press.pressed = true
		press.position = start
		get_viewport().push_input(press, true)
		var move := InputEventMouseMotion.new()
		move.button_mask = MOUSE_BUTTON_MASK_LEFT
		move.position = start + Vector2(0.0, 80.0)
		move.relative = Vector2(0.0, 80.0)
		get_viewport().push_input(move, true)
		press = press.duplicate()
		press.pressed = false
		press.position = move.position
		get_viewport().push_input(press, true)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		drag_ok = gs._sheet_scroll.scroll_vertical > 0
		print("SHEET_SCROLLBAR_DRAG|%s|%d" % ["PASS" if drag_ok else "FAIL", gs._sheet_scroll.scroll_vertical])
	var output := str(args.get("out", "user://"))
	var path := output.path_join("info_%s_%s%s.png" % [args.get("tag", "after"), args.get("kind", "detail"), "_skills" if args.has("focus") else ""])
	var save_error := get_viewport().get_texture().get_image().save_png(path)
	var view_width := get_viewport_rect().size.x
	var sheet_bounds := gs._sheet.get_global_rect()
	var fits := not gs._sheet.visible or (sheet_bounds.position.x >= -0.5 and sheet_bounds.end.x <= view_width + 0.5)
	if args.get("kind", "") == "peers":
		var headers := gs.find_children("PeerHeader", "HBoxContainer", true, false)
		fits = not headers.is_empty()
		for header in headers:
			fits = fits and header.get_global_rect().end.x <= view_width + 0.5
	if args.get("kind", "") == "recruit":
		var headings := gs._hand_scroll.find_children("*", "Label", true, false)
		fits = headings.any(func(node): return node.text == "희귀 · 3장")
		fits = fits and headings.any(func(node): return node.text == "고급 · 2장")
		if args.has("receipt"):
			var receipt := gs.get_node_or_null("DrawReceipt") as Control
			fits = fits and receipt != null and receipt.get_global_rect().position.y > gs._base_row.get_global_rect().end.y
	print("INFO_SHEET_WIDTH|%s|sheet=%.1f|viewport=%.1f" % ["PASS" if fits else "FAIL", sheet_bounds.size.x, view_width])
	print("INFO_PREVIEW ", path, " card=", cid, " ", DB.C[cid].name)
	if gs._battle.field != null:
		gs._battle.field.ult.clear()
	gs._battle.type2.painting.reset()
	gs.close_sheet()
	for i in 3:
		await get_tree().process_frame
	gs.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	Sfx.music("")
	await get_tree().create_timer(0.7).timeout
	get_tree().quit(0 if save_error == OK and fits and drag_ok else 1)
