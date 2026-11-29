extends Node
## 11/27 장수 키트 Q · W · E · R · P 화면 캡처 + 화면 흐름 점검 (새 방식 —— 칸마다 고유 강화 하나 · 장수당 2칸 · 되돌릴 수 없다)
## 창이 있어야 캡처가 된다 (화면 없이 돌리면 흐름만 점검하고 캡처는 건너뛴다):
##   godot --path . --resolution 540x1200 res://tests/kit_shots.tscn -- --out=폴더 [--seed=3] [--play=9] [--card=c177]
## ① 편성 화면 —— 강화 줄 없음 · 마우스로 바로 끌어 부대 옮기기 · 편성 칸 도움말   ② 정보창 [강화] → 확인 창 → 확인하면 강화
## ③ 장수 정보창 다섯 줄 (강화 효과가 늘 보인다 · 강화됨 · 강화 버튼 · 2칸을 채우면 나머지 흐리게)   ④ 상대 정보 · 군웅 줄의 강화 표시
## 화면 배치를 재는 점검(스크롤 없이 P 까지 · 눌러 펼치기)은 창이 있을 때만 (화면 없이는 배치가 실제와 다르다).
## 실패가 있으면 끝에 「실패 N」.

const Kit := preload("res://scripts/kit.gd")

var out := "user://"
var fails := 0
var headless := false
var args := {}


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	print("%s · %s" % ["통과" if cond else "실패", what])


func _ready() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	out = str(args.get("out", "user://"))
	Kit.low = false      # 11/29 낮은 등급 자동 키트(Kit.LOW_ON)를 끈다 —— 이 점검은 신화 강화 흐름과 「키트가 아닌 장수」 비교를 본다 (자동 키트는 tests/lowkit_check)
	headless = DisplayServer.get_name() == "headless"
	PlayLog.enabled = false
	Run.dev_immortal = true
	Run.dev_nosave = true
	var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
	add_child(gs)
	await _wait(1.2)
	gs._new_game()
	await _wait(0.4)
	gs._coach_finish()
	gs.forge_tree.clear()

	var card := str(args.get("card", "c177"))
	var card2 := ""      # 편성에 올릴 둘째 키트 장수 (2칸을 다 채운 장수)
	for k in DB.C:
		if Kit.can_up(k) and k != card:      # 11/28 키트를 다 켜서 —— 강화할 수 있는(신화) 장수로
			card2 = k
			break
	var r := Run.new()
	r.new_game(int(args.get("seed", "3")))
	for i in int(args.get("play", "9")):
		r.dev_autoplay()
	# 편성에 키트 장수 둘 —— card 는 Q 하나만 강화(둘째 값 6), card2 는 2칸을 다 채웠다. 전공 7
	var slots := []
	for i in 9:
		if r.board[i] != null:
			slots.append(i)
	slots.sort_custom(func(a, b): return int(DB.C[r.board[a]].tier) < int(DB.C[r.board[b]].tier))
	r.board[slots[0]] = card
	r.board[slots[1]] = card2
	r.kit = Kit.norm({card: ["q"], card2: ["w", "p"]})
	r.merit = 7
	r.grain = maxi(r.grain, 12)
	r.auto_draw()      # 기본패를 미리 받아 둔다 —— 화면에 징집 공개 연출이 겹치지 않게
	gs.run = r
	gs.deploy.seg = ""
	gs.go("deploy")
	await _wait(0.6)
	_clean(gs)
	await _wait(0.3)
	ok(gs._merit_box.visible and gs._merit_lbl.text == "7" and gs.kit_on(), "머리띠에 전공 7 (보임 %s · 글 %s)" % [str(gs._merit_box.visible), gs._merit_lbl.text])

	# ── ① 편성 화면 —— 11/27 사용자: "드래그는 유닛 편성만, 스킬 강화는 기존 시안대로" —— 강화 줄은 없고, PC 마우스로 누르고 바로 끌면 부대를 옮긴다
	var dp: DeployPage = gs.deploy
	ok(_find(gs, "KitRow") == null, "편성 화면에 강화 줄(칩 끌기)이 없다")
	var i1: int = r.board.find(card)
	var i2: int = r.board.find(card2)
	var i3 := -1      # 키트가 아닌 장수가 선 칸
	for i in 9:
		if r.board[i] != null and not Kit.on(r.board[i]):
			i3 = i
			break
	ok(dp.kit_slot_tip(i1).contains("강화됨") and dp.kit_slot_tip(i1).contains("장수 정보") and dp.kit_slot_tip(i2).contains("모두 강화") and dp.kit_slot_tip(i3) == "",
		"마우스 도움말 —— 편성 칸: 강화한 칸 / 강화할 수 있는 칸 (장수 정보에서)")
	await _shot("kit2_1_deploy")
	var k3 = r.board[i3]
	# 진짜 끌기 (마우스) —— 꾹 누르지 않고 바로 끌어 관우 칸에서 키트 아닌 장수의 칸으로: 자리를 바꾼다
	await _real_drag(gs, dp._boxes[i1], dp._boxes[i3], false)
	ok(_drag_seen.dragging and r.board[i3] == card and r.board[i1] == k3, "마우스로 바로 끌면 부대를 옮긴다 (끌기 %s · %s ↔ %s)" % [str(_drag_seen.dragging), DB.person(card), DB.person(str(k3))])
	# 진짜 끌기 (터치) —— 꾹 누르지 않고 쓸면 끌기가 아니다 (예전 그대로 —— 터치는 꾹 눌러서 끈다)
	var before := r.board.duplicate()
	await _real_drag(gs, dp._boxes[i1], dp._boxes[i2], true)
	ok(not _drag_seen.dragging and r.board == before, "터치로 바로 쓸면 끌지 않는다 (꾹 눌러서 끈다 —— 예전 그대로)")
	r.board[i1] = k3
	r.board[i3] = card
	gs.render()
	await _wait(0.4)

	# ── ③ 장수 정보창
	# 강화 0칸 —— 컴팩트 줄: 강화 안 한 칸은 강화 이름만, 줄을 누르면 효과가 펼쳐진다 (11/27 "스크롤 최대한 안나오게")
	r.kit = {}
	gs.card_info(card)
	await _wait(0.9)
	var sec0 := _find(gs._sheet_body, "KitSection")
	var w0: Control = _rows(sec0)[1]
	var wd := str(Kit.cell(card, "w").up.d).substr(0, 6)
	var before_tap := not _texts(w0).contains(wd)
	var bot0 := _bottom(sec0)
	await _real_tap(gs, _find(w0, "KitUpLine"))
	ok(headless or (before_tap and _texts(w0).contains(wd)), "강화 안 한 줄 —— 처음엔 강화 이름만, 누르면 효과가 펼쳐진다")
	ok(headless or (bot0 <= gs._sheet_scroll.get_global_rect().end.y + 0.5), "강화 0칸 —— 다섯 줄(P 까지)이 스크롤 없이 보인다 (끝 %.0f · 창 %.0f)" % [bot0, gs._sheet_scroll.get_global_rect().end.y])
	await _shot("kit2_3a_card_info_none")
	r.kit = Kit.norm({card: ["q"], card2: ["w", "p"]})
	gs.card_info(card)
	await _wait(0.9)
	var sec := _find(gs._sheet_body, "KitSection")
	ok(sec != null, "정보창에 「장수 키트」 묶음")
	ok(_rows(sec).reduce(func(a, rw): return a + _count(rw, func(n): return n is SheetStyle.SlotBadge), 0) == 5, "칸 딱지 다섯 (Q · W · E · R · P) —— 머리의 강화 칸 현황은 빼고 셈")
	var rows := _rows(sec)
	ok(rows.size() == 5 and rows.filter(func(n): return bool(n.get_meta("kit_up"))).map(func(n): return str(n.get_meta("kit_slot"))) == ["q"], "다섯 줄 · 강화됨은 Q 하나")
	var texts := _texts(sec)
	var all_up := Kit.SLOTS.all(func(sl): return texts.contains(str(Kit.cell(card, sl).up.n)) and texts.contains(str(Kit.cell(card, sl).n)))
	ok(all_up, "다섯 줄 모두 기술 이름 · 강화 이름이 보인다 (강화 전에도)")
	var btns := _buttons(sec)
	ok(btns.size() == 4 and btns.all(func(b): return not b.disabled), "강화 버튼 4 (안 한 칸마다) · 전공 7 ≥ 둘째 값 6 이라 모두 켜짐 —— %d" % btns.size())
	# 11/29 저녁 키트 장수도 일반 특기 (Kit.kit_general) —— 특기판이 보인다 (끄면 그리지 않는다)
	var has_gen: bool = Kit.kit_general and DB.trait_list(card).any(func(t): return not t.unique)
	var n_tb := _count(gs._sheet_body, func(n): return n is TraitBoard and n.visible)
	ok(_find(gs._sheet_body, "SkillsSection") == null and (n_tb > 0) == has_gen, "일반 기술 묶음은 그리지 않는다 · 특기판은 일반 특기가 있을 때만 (일반 특기 %s · 판 %d)" % [str(has_gen), n_tb])
	ok(_overflow(gs, sec) == "", "키트 묶음이 시트 폭 안에 있다 %s" % _overflow(gs, sec))
	ok(headless or (_bottom(sec) <= gs._sheet_scroll.get_global_rect().end.y + 0.5), "강화 1칸 —— 다섯 줄(P 까지)이 스크롤 없이 보인다 (끝 %.0f · 창 %.0f)" % [_bottom(sec), gs._sheet_scroll.get_global_rect().end.y])
	ok(btns.all(func(b): return b.size.y >= 40), "강화 버튼 높이 40 이상 (누르기 충분)")
	await _shot("kit2_3_card_info")

	# 정보창의 [강화] → 확인 창 → 「그대로 둔다」 는 정보창으로
	btns[0].pressed.emit()      # W
	await _wait(0.8)
	var yes := _find(gs._sheet_body, "KitYes") as Button
	ok(yes != null and not yes.disabled and _texts(gs._sheet_body).contains("되돌릴 수 없습니다") and _texts(gs._sheet_body).contains(str(Kit.cell(card, "w").up.n)), "정보창 [강화] → 확인 창 (강화 이름 · 되돌릴 수 없습니다)")
	ok(_overflow(gs, gs._sheet_body) == "", "확인 창이 시트 폭 안에 있다 %s" % _overflow(gs, gs._sheet_body))
	await _shot("kit2_2_confirm")
	yes.pressed.emit()
	await _wait(0.9)
	ok(r.kit[card] == ["q", "w"] and r.merit == 1, "확인 → W 강화 · 전공 7 → %d · %s" % [r.merit, str(r.kit[card])])
	sec = _find(gs._sheet_body, "KitSection")
	ok(sec != null and _buttons(sec).is_empty() and _texts(sec).contains("모두 강화했다"), "정보창으로 돌아온다 —— 2칸을 채워 버튼이 없고 「모두 강화했다」")
	ok(_rows(sec).filter(func(n): return bool(n.get_meta("kit_up"))).size() == 2, "강화됨 두 줄")
	ok(headless or (_bottom(sec) <= gs._sheet_scroll.get_global_rect().end.y + 0.5), "강화 2칸 —— 다섯 줄(P 까지)이 스크롤 없이 보인다 (끝 %.0f · 창 %.0f)" % [_bottom(sec), gs._sheet_scroll.get_global_rect().end.y])
	await _shot("kit2_3c_card_info_full")

	# 가지지 않은 키트 장수 —— 보기만
	var other := ""
	for k in DB.C:
		if Kit.can_up(k) and r.have(k) <= 0:
			other = k
			break
	gs.card_info(other)
	await _wait(0.9)
	sec = _find(gs._sheet_body, "KitSection")
	ok(sec != null and _buttons(sec).is_empty() and _rows(sec).size() == 5 and _find(sec, "KitRule") == null, "가지지 않은 %s —— 다섯 줄 · 강화 효과는 보이고 버튼은 없다" % DB.C[other].name)
	# 키트가 아닌 장수는 예전 그대로
	var plain := ""
	for k in DB.by_tier(5):      # 11/28 불멸 · 초월 · 기인 키트를 켜서 키트가 아닌 장수는 전설 이하
		if not Kit.on(k) and not DB.is_foe(k) and str(DB.C[k].get("kind", "")) != "retired":
			plain = k
			break
	gs.card_info(plain)
	await _wait(0.8)
	ok(_find(gs._sheet_body, "KitSection") == null and _find(gs._sheet_body, "SkillsSection") != null, "키트가 아닌 %s —— 예전 그대로 (일반 기술 묶음 · 키트 묶음 없음)" % DB.C[plain].name)
	gs.close_sheet()
	await _wait(0.4)
	# ── ⑤ 키트 장수의 기술 글이 나오는 다른 곳 —— 능력 항목 · 기술 목록 · 전투 장수창 (kit.json 글 + 칸 딱지 + 강화 표시)
	r.board[slots[0]] = card
	r.kit = Kit.norm({card: ["q", "p"]})
	var its: Array = gs._ability_items(card)
	var it_r: Array = its.filter(func(x): return str(x.get("slot", "")) == "r")
	var it_p: Array = its.filter(func(x): return str(x.get("slot", "")) == "p")
	ok(it_r.size() == 1 and str(it_r[0].name) == str(Kit.cell(card, "r").n) and str(it_r[0].effect) == str(UI.kit_text(card, "r").d) and it_p.size() == 1 and str(it_p[0].name) == str(Kit.cell(card, "p").n),
		"능력 항목(갈무리창 · 보급 팝업) —— 고유기 · 고유 특기는 kit.json 글 + 칸(R · P)")
	var ents: Array = gs._skill_entries(card, ["q"])
	var sk3: Array = ents.filter(func(x): return str(x.kind) == "skill")
	ok(sk3.size() == 3 and sk3.map(func(x): return str(x.name)) == ["q", "w", "e"].map(func(sl): return str(Kit.cell(card, sl).n)) and str(sk3[0].get("up_n", "")) == str(Kit.cell(card, "q").up.n) and not sk3[1].has("up_n"),
		"기술 목록 —— Q · W · E 는 kit.json 이름 · 강화한 칸(Q)에 강화 글")
	# 전투 장수창 —— 실제 전투 하나를 돌려 재생에 올리고 그 장수의 창을 연다 (전투 재료의 policy.kit 에서 이 전투의 강화를 읽는다)
	var side_b: Dictionary = r._bot_side_of(r.bots[0])
	var pol := {"A": "smart", "B": "smart", "kit": {"A": r.kit_side(), "B": {}}}
	var res := RtBattle.make(5100).run(r.board.duplicate(), r.form, 100, null, side_b.cards, side_b.form, 100, null, "점검", "점검", [], pol)
	gs._battle.visible = true
	gs._battle.play_res(res, "pvp", {"a": r.board.duplicate(), "fa": r.form, "ma": 100, "ea": null, "b": side_b.cards, "fb": side_b.form, "mb": 100, "eb": null,
		"seed": 5100, "title": "점검", "foe": "점검", "policy": pol, "tra": 1.0, "trb": 1.0, "tb": {}})
	await _wait(0.6)
	var ukey := ""
	for u in gs._battle.field.order:
		if u.camp == "A" and u.cid == card:
			ukey = u.key
	gs._battle.speed = 0.0
	gs.battle_unit_sheet(ukey)
	await _wait(0.9)
	var bt2 := _texts(gs._sheet_body)
	var names_ok := Kit.SLOTS.all(func(sl): return bt2.contains(str(Kit.cell(card, sl).n)))
	ok(ukey != "" and names_ok and _count(gs._sheet_body, func(n): return n is SheetStyle.SlotBadge and Kit.SLOT_N.values().has(n.letter)) == 5, "전투 장수창 —— 다섯 칸의 이름(kit.json) · 칸 딱지 다섯 (Q · W · E · R · P —— 잔기술 「평」 · 이탈기 「회」 딱지는 빼고 센다)")
	ok(bt2.contains("강화 · %s" % str(Kit.cell(card, "q").up.n)) and bt2.contains("강화 · %s" % str(Kit.cell(card, "p").up.n)) and not bt2.contains("강화 · %s" % str(Kit.cell(card, "w").up.n)),
		"전투 장수창 —— 이 전투에서 강화한 칸(Q · P)에만 강화 글")
	ok(_overflow(gs, gs._sheet_body) == "", "전투 장수창이 시트 폭 안에 있다 %s" % _overflow(gs, gs._sheet_body))
	if args.has("extra"):
		await _shot("kit2_x_battle_unit")
		gs._sheet_scroll.scroll_vertical = 420
		await _wait(0.4)
		await _shot("kit2_x_battle_unit_b")
	gs.close_sheet()
	gs._battle.field.ult.clear()
	gs._battle.type2.painting.reset()
	gs._battle.visible = false
	Sfx.music("")
	await _wait(0.5)

	# ── ④ 상대의 강화가 보인다 —— 서버 없이 가짜 방 (사람 상대가 준 것처럼 핵심 장수 key · 강화 kit 을 넣는다)
	r.board[slots[0]] = card
	r.kit = Kit.norm({card: ["q", "e"]})
	var on := Online.new()
	on.gs = gs
	gs.add_child(on)
	gs.online = on
	on.dev_max = 4
	on.dev_fake_room("evening_prep")
	await _wait(0.5)
	var plain7 := ""
	for k in DB.by_tier(5):
		if not Kit.on(k) and not DB.is_foe(k):
			plain7 = k
			break
	var foe_key := [card2, other, plain7]
	var foe_kit := {card2: ["w", "p"], other: ["r"], "no_such": ["q"]}
	on.room["foe"] = {"name": "장수214", "human": true, "online": true, "epi": "사람", "w": 5, "l": 2, "key": foe_key, "kit": foe_kit, "tac": []}
	on.room.seats[1]["key"] = foe_key
	on.room.seats[1]["kit"] = foe_kit
	on.room.seats[0]["foe"] = "장수214"
	gs.go("war")
	await _wait(0.8)
	_clean(gs)
	await _wait(0.3)
	var kf := _find(gs, "KitFoe")
	var kt := _texts(kf)
	ok(kf != null and kt.contains(str(Kit.cell(card2, "w").up.n)) and kt.contains(str(Kit.cell(card2, "p").up.n)) and kt.contains(str(Kit.cell(other, "r").up.n)) and kt.contains(str(Kit.cell(other, "r").up.d).substr(0, 6)),
		"오늘 저녁 상대 —— 핵심 장수의 강화 이름 · 효과 (%s W · P, %s R)" % [DB.person(card2), DB.person(other)])
	var ft := _all(gs._scroll, func(n): return n is MiniTile and (n as MiniTile).kit_ups is Array and not ((n as MiniTile).kit_ups as Array).is_empty())
	ok(ft.size() == 2 and ft.all(func(n): return not n.show_lock), "상대 핵심 장수 타일에 강화한 칸 글자 —— %s" % str(ft.map(func(n): return "%s %s" % [DB.person(n.k), "".join(n.kit_ups).to_upper()])))
	ok(_overflow_page(gs, kf) == "", "상대 강화 줄이 화면 폭 안에 있다 %s" % _overflow_page(gs, kf))
	await _shot("kit2_4_foe_info")
	gs.go("rank")
	await _wait(0.8)
	_clean(gs)
	await _wait(0.3)
	var pf := _all(gs._scroll, func(n): return n.name == "KitFoe" or str(n.name).begins_with("KitFoe"))
	var pt := "".join(pf.map(func(n): return _texts(n)))
	ok(pf.size() >= 2 and pt.contains(str(Kit.cell(card, "q").up.n)) and pt.contains(str(Kit.cell(card2, "w").up.n)), "군웅 현황 —— 내 줄 · 장수214 줄에 강화한 칸의 강화 이름")
	var pm := _all(gs._scroll, func(n): return n is MiniTile and (n as MiniTile).kit_ups is Array and not ((n as MiniTile).kit_ups as Array).is_empty())
	ok(pm.size() == 3, "군웅 현황 —— 핵심 유닛 타일의 강화 글자 %d개 (내 %s · 장수214 둘)" % [pm.size(), DB.person(card)])
	await _shot("kit2_4b_peers")
	print("실패 %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _find(n: Node, nm: String) -> Node:
	if n == null:
		return null
	if n.name == nm and not n.is_queued_for_deletion():
		return n
	for c in n.get_children():
		var f := _find(c, nm)
		if f != null:
			return f
	return null


func _count(n: Node, pred: Callable) -> int:
	if n == null or n.is_queued_for_deletion():
		return 0
	var s := 1 if pred.call(n) else 0
	for c in n.get_children():
		s += _count(c, pred)
	return s


## 묶음 안에서 조건에 맞는 노드들 (화면 차례대로)
func _all(n: Node, pred: Callable) -> Array:
	var o := []
	if n == null or n.is_queued_for_deletion():
		return o
	if pred.call(n):
		o.append(n)
	for c in n.get_children():
		o.append_array(_all(c, pred))
	return o


## 묶음 안 마지막 키트 줄의 아래 끝 (화면 좌표)
func _bottom(n: Node) -> float:
	var rs := _rows(n)
	return (rs[-1] as Control).get_global_rect().end.y if not rs.is_empty() else INF


## 묶음 안의 키트 줄 (kit_slot 메타가 붙은 판) —— 화면 차례대로
func _rows(n: Node) -> Array:
	var o := []
	if n == null or n.is_queued_for_deletion():
		return o
	if n.has_meta("kit_slot"):
		o.append(n)
	for c in n.get_children():
		o.append_array(_rows(c))
	return o


## 묶음 안의 글을 모두 이어 붙인다 (Label · RichTextLabel · 단어 잇기 문자는 뺀다)
func _texts(n: Node) -> String:
	if n == null or n.is_queued_for_deletion():
		return ""
	var s := ""
	if n is Label:
		s += (n as Label).text + "\n"
	elif n is RichTextLabel:
		s += (n as RichTextLabel).get_parsed_text() + "\n"
	for c in n.get_children():
		s += _texts(c)
	return s.replace(UI.WJ, "")


## 전공 기호가 든 버튼들 (강화 버튼)
func _buttons(n: Node) -> Array:
	var o := []
	if n == null or n.is_queued_for_deletion():
		return o
	if n is Button and _has_merit_icon(n):
		o.append(n)
	for c in n.get_children():
		o.append_array(_buttons(c))
	return o


func _has_merit_icon(n: Node) -> bool:
	if n is Icons.View and (n as Icons.View).icon == "merit":
		return true
	for c in n.get_children():
		if _has_merit_icon(c):
			return true
	return false


## 묶음 안에서 시트 오른쪽 끝을 넘는 것이 있으면 그 이름 · 넘친 폭
func _overflow(gs: GameScreen, n: Node) -> String:
	if n == null:
		return ""
	var lim: float = gs._sheet_body.get_global_rect().end.x + 0.5
	var todo := [n]
	while not todo.is_empty():
		var c: Node = todo.pop_back()
		if c is Control and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().end.x > lim:
			return "(%s +%.0f)" % [c.get_class(), (c as Control).get_global_rect().end.x - lim]
		todo.append_array(c.get_children())
	return ""


## 진짜 입력 사건으로 끈다 —— from 가운데를 누르고 to 가운데까지 움직인 뒤 뗀다. 끄는 도중(to 위)에 덧층 · 풍선 · 칸 표시가 켜졌는지도 본다
var _drag_seen := {}
func _real_drag(_gs: GameScreen, from: Control, to: Control, touch: bool) -> void:
	var xf := get_viewport().get_final_transform()      # 화면 좌표 → 창 좌표 (입력 사건은 창 좌표로 넣는다)
	var a: Vector2 = xf * from.get_global_rect().get_center()
	var b: Vector2 = xf * to.get_global_rect().get_center()
	_send(a, true, touch, Vector2.ZERO)
	await _wait(0.05)
	var prev := a
	for i in 9:
		var p := a.lerp(b, float(i + 1) / 9.0)
		_send(p, null, touch, p - prev)
		prev = p
		await _wait(0.03)
	await _wait(0.15)
	_drag_seen = {"dragging": get_viewport().gui_is_dragging()}
	_send(b, false, touch, Vector2.ZERO)
	await _wait(0.7)


func _real_tap(_gs: GameScreen, on: Control) -> void:
	var p: Vector2 = get_viewport().get_final_transform() * on.get_global_rect().get_center()
	_send(p, true, false, Vector2.ZERO)
	await _wait(0.08)
	_send(p, false, false, Vector2.ZERO)
	await _wait(0.7)


## 입력 사건 하나 —— pressed: true 누름 · false 뗌 · null 움직임. touch 면 화면 터치 사건 (마우스로 바뀌어 들어간다)
func _send(p: Vector2, pressed, touch: bool, rel: Vector2) -> void:
	if touch:
		if pressed == null:
			var d := InputEventScreenDrag.new()
			d.index = 0
			d.position = p
			d.relative = rel
			Input.parse_input_event(d)
		else:
			var t := InputEventScreenTouch.new()
			t.index = 0
			t.position = p
			t.pressed = pressed
			Input.parse_input_event(t)
		return
	if pressed == null:
		var m := InputEventMouseMotion.new()
		m.position = p
		m.global_position = p
		m.relative = rel
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(m)
	else:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = p
		e.global_position = p
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		Input.parse_input_event(e)


## 묶음 안에서 화면 오른쪽 끝을 넘는 것이 있으면 그 이름 · 넘친 폭 (페이지 —— 시트가 아닐 때)
func _overflow_page(gs: GameScreen, n: Node) -> String:
	if n == null:
		return ""
	var lim: float = gs._scroll.get_global_rect().end.x + 0.5
	var todo := [n]
	while not todo.is_empty():
		var c: Node = todo.pop_back()
		if c is Control and (c as Control).is_visible_in_tree() and (c as Control).get_global_rect().end.x > lim:
			return "(%s +%.0f)" % [c.get_class(), (c as Control).get_global_rect().end.x - lim]
		todo.append_array(c.get_children())
	return ""


func _clean(gs: GameScreen) -> void:
	gs.close_sheet()
	gs._bands.clear()
	gs._hide_band()
	for c in gs._toast_box.get_children():
		c.queue_free()


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	if headless:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, name])
