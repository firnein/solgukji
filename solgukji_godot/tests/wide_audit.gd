extends Node
## 11/28 가로 화면 전수 점검 —— 모든 화면 · 시트를 차례로 한 장씩 찍고, 화면마다 배치 이상을 글로 찍는다 (창이 있어야 한다):
##   godot --path . --resolution 1280x720 res://tests/wide_audit.tscn -- --out=폴더 [--seed=3] [--play=9] [--only=war,deploy] [--noshot=1]
## [--resize=1280x720] 켠 뒤 창 크기를 바꾼 다음 돈다.
## 이상 = 화면 밖으로 나감 · 스크롤 칸 가로 넘침(잘림) · 비정상으로 긴 버튼(가로 화면 700 넘게) · 너무 좁은 줄바꿈 글.
## --only 는 이름 앞머리로 거른다 (거른 화면도 상태는 똑같이 만든다 —— 찍기 · 점검만 건너뛴다). 끝에 「이상 N」.

const Kit := preload("res://scripts/kit.gd")

var out := "user://"
var only: PackedStringArray = []
var noshot := false
var issues := 0
var gs: GameScreen


func _ready() -> void:
	var args := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	out = str(args.get("out", "user://"))
	only = str(args.get("only", "")).split(",", false)
	noshot = args.has("noshot")
	PlayLog.enabled = false
	Run.dev_immortal = true
	Run.dev_nosave = true
	gs = load("res://scenes/game.tscn").instantiate()
	add_child(gs)
	await _wait(1.6)
	if args.has("resize"):      # --resize=1280x720 —— 세로 창으로 켠 뒤 실행 중에 창 크기를 바꾼다 (창을 늘리는 사용자)
		var wh := str(args.resize).split("x")
		get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		await _wait(1.0)
	print("창 %s · 논리 %s · 가로 %s" % [str(get_window().size), str(gs.size), str(gs.is_wide())])
	await _snap("01_title")
	gs._settings_sheet()
	await _wait(0.7)
	await _snap("02_settings")
	gs._update_sheet()
	await _wait(0.7)
	await _snap("03_update")
	gs.close_sheet()
	await _wait(0.4)
	# 새 판 —— 띠 · 안내 말풍선
	gs._new_game()
	await _wait(0.35)
	await _snap("04_newgame_band")
	await _wait(2.5)
	await _snap("05_coach")
	gs._coach_finish()

	# 중반 판 —— 키트 장수 하나를 편성에 (강화 확인 시트용)
	var card := "c177"
	var r := Run.new()
	r.new_game(int(args.get("seed", "3")))
	for i in int(args.get("play", "9")):
		r.dev_autoplay()
	var slots := []
	for i in 9:
		if r.board[i] != null:
			slots.append(i)
	if not slots.is_empty() and DB.C.has(card):
		r.board[slots[0]] = card
	r.merit = 7
	r.grain = maxi(r.grain, 40)
	r.auto_draw()
	gs.run = r
	gs.forge_tree.clear()
	for pg in ["draw", "forge", "deploy", "war", "rank", "line", "update"]:
		gs.go(pg)
		await _wait(0.7)
		_clean()
		await _wait(0.3)
		await _snap("10_page_" + pg)
		if pg == "draw" or pg == "forge":      # 아래로 넘긴 모습
			gs._scroll.scroll_vertical = 600
			await _wait(0.3)
			await _snap("10_page_%s_down" % pg)
	for sg in ["hand", "item"]:
		gs.deploy.seg = sg
		gs.go("deploy")
		await _wait(0.7)
		_clean()
		await _wait(0.3)
		await _snap("11_deploy_" + sg)
	# 시트
	var k7 := ""
	for k in DB.by_tier(7):
		if DB.inyeon_card(k):
			k7 = k
			break
	if k7 == "":
		k7 = DB.by_tier(7)[0]
	r.give(k7)
	var sheets := [
		["20_card_info", func(): gs.card_info(card)],
		["21_card_t7", func(): gs.card_info(k7)],
		["22_recipe", func(): gs.recipe_sheet(k7)],
		["23_recipes_all", func(): gs.recipes_sheet()],
		["24_order", func(): gs.forge_tree.order_sheet()],
		["25_unique", func():
			var ids: Array = DB.MYTH_ITEMS.keys().slice(0, Run.UNIQ_DECK_N)
			r.uniq_deck = ids
			r.uniq_offer = [ids[0]]
			r.uniq_seen = [ids[0]]
			r.uniq_rerolls = Run.UNIQ_REROLLS
			gs._unique_sheet()],
		["26_kit_confirm", func(): gs.kit_confirm(card, "q", true)],
		["27_tac_res", func():
			r.tk_new_offer()
			TacUI_res()],
		["28_picker", func():
			r.tickets["5"] = maxi(2, int(r.tickets.get("5", 0)))
			gs.picker(5)],
		["29_shop", func(): gs._shop_sheet()],
		["30_news", func(): gs._news_sheet()],
		["31_menu", func(): gs._menu()],
		["32_slot", func(): gs.deploy.slot_sheet(slots[0] if not slots.is_empty() else 0)],
		["33_inyeon", func(): gs.deploy.inyeon_sheet()],
		["34_sell", func(): gs._sell_sheet(card)],
		["35_confirm_new", func(): gs._confirm_new()],
	]
	for s in sheets:
		gs.go("deploy")
		await _wait(0.3)
		_clean()
		(s[1] as Callable).call()
		await _wait(0.9)
		await _snap(str(s[0]))
		if gs._sheet_scroll.get_v_scroll_bar().max_value > gs._sheet_scroll.size.y + 40:
			gs._sheet_scroll.scroll_vertical = 99999
			await _wait(0.3)
			await _snap(str(s[0]) + "_end")
	gs.close_sheet()
	await _wait(0.4)
	# 알림 · 긴급 띠
	gs.go("war")
	await _wait(0.4)
	_clean()
	gs.toast("알림 점검 —— 한 줄이 길면 어떻게 줄을 바꾸는지 보려고 길게 쓴 글입니다. 보급이 도착했다.")
	gs.urgent("이한솔국지", "", "고대 환두대도", "item")
	await _wait(0.6)
	await _snap("40_toast_urgent")
	await _wait(3.0)
	# 전투
	_clean()
	gs._start("quest")
	await _wait(5.0)
	await _snap("50_battle")
	gs._battle.toggle_menu()
	await _wait(0.5)
	await _snap("51_battle_menu")
	gs._battle.toggle_menu()
	var uk := ""
	for q in gs._battle.field.order:
		if q.camp == "A" and q.alive:
			uk = q.key
			break
	if uk != "":
		gs.battle_unit_sheet(uk)
		await _wait(0.8)
		await _snap("52_battle_unit")
		gs.close_sheet()
	gs._battle._set_speed(8.0)
	await gs._battle.ended
	await _wait(2.6)
	await _snap("53_report")
	gs._hide_report()
	gs.hide_battle()
	await _wait(0.4)
	# 엔딩
	r.over = {"win": false, "msg": "세력이 무너졌습니다", "rank": 5}
	gs.show_ending(gs.ending_info())
	await _wait(4.6)
	await _snap("60_ending")
	gs._ending_close()
	r.over = null
	await _wait(0.4)
	# 온라인 —— 서버 없이
	gs._title.visible = true
	gs._go_online()
	await _wait(0.9)
	await _snap("70_online_connect")
	gs.close_sheet()
	await _wait(0.3)
	var on := Online.new()
	on.gs = gs
	gs.add_child(on)
	gs.online = on
	on.dev_max = 8
	on.dev_fake_room("lobby")
	await _wait(0.7)
	await _snap("71_lobby")
	on._hide_lobby()
	on.dev_fake_room("evening_prep")
	await _wait(0.5)
	for pg in ["war", "rank", "draw", "deploy"]:
		gs.go(pg)
		await _wait(0.6)
		_clean()
		await _wait(0.3)
		await _snap("72_on_" + pg)
	on.quick_sheet()
	await _wait(0.7)
	await _snap("73_quick")
	gs.close_sheet()
	print("이상 %d" % issues)
	get_tree().quit()


func TacUI_res() -> void:
	preload("res://scripts/ui/tac_ui.gd").res_sheet(gs, "")


func _clean() -> void:
	gs.close_sheet()
	gs._bands.clear()
	gs._hide_band()
	for c in gs._toast_box.get_children():
		c.queue_free()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _want(name: String) -> bool:
	if only.is_empty():
		return true
	for o in only:
		if name.begins_with(o) or o in name:
			return true
	return false


func _snap(name: String) -> void:
	if not _want(name):
		return
	await RenderingServer.frame_post_draw
	if not noshot:
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
	var found := []
	_walk(gs, Rect2(Vector2.ZERO, gs.size), false, found)
	print("== %s  (이상 %d)" % [name, found.size()])
	for f in found.slice(0, 14):
		print("   ", f)
	issues += found.size()


func _txt(n: Node) -> String:
	var t := ""
	if n is Label or n is Button:
		t = n.text
	elif n is RichTextLabel:
		t = (n as RichTextLabel).get_parsed_text()
	return t.replace("\n", "⏎").substr(0, 28)


## clip —— 가장 가까운 잘라 내는 조상의 칸, vscroll —— 그 조상이 세로 스크롤(세로 넘침은 정상)
func _walk(n: Node, clip: Rect2, vscroll: bool, found: Array) -> void:
	if n is CanvasItem and not (n as CanvasItem).visible:
		return
	if n is CanvasLayer or n is SubViewport:      # 따로 그리는 칸 (전장) —— 좌표계가 다르다
		return
	if n is Control:
		var c := n as Control
		var r := c.get_global_rect()
		if r.size.x > 1 and r.size.y > 1 and c.modulate.a > 0.05:
			var why := ""
			var tol := 2.0
			if r.position.x < clip.position.x - tol or r.end.x > clip.end.x + tol:
				why = "가로 넘침"
			elif not vscroll and (r.position.y < clip.position.y - tol or r.end.y > clip.end.y + tol):
				why = "세로 넘침"
			elif gs.is_wide() and c is Button and r.size.x > 700:
				why = "긴 버튼"
			elif (c is Label and (c as Label).autowrap_mode != TextServer.AUTOWRAP_OFF) and r.size.x < 48 and (c as Label).text.length() > 4:
				why = "좁은 글"
			if why != "":
				found.append("%s %s '%s' %s (칸 %s)" % [why, c.get_class(), _txt(c), str(r).replace("[P: ", "").replace("]", ""), str(clip.size)])
				return
			if c.clip_contents or c is ScrollContainer:
				var nc := r.intersection(clip) if not vscroll else Rect2(r.position.x, r.position.y, r.size.x, r.size.y)
				if c is ScrollContainer:
					vscroll = (c as ScrollContainer).vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED
					var hs := (c as ScrollContainer).horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED      # 가로로 넘기는 띠 —— 가로 넘침은 정상
					clip = Rect2(-1e6 if hs else r.position.x, -1e6 if vscroll else r.position.y, 2e6 if hs else r.size.x, 2e6 if vscroll else r.size.y)
				else:
					clip = nc
	for ch in n.get_children():
		_walk(ch, clip, vscroll, found)
