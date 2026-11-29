extends Node
## 11/29 낮은 등급 키트 (자동 키트 —— scripts/kit.gd LOW_ON · auto_cell) 점검 · 측정
##   godot --headless --path . res://tests/lowkit_check.tscn                                  (흐름 점검 —— 칸 배정 · 엔진 · 스위치)
##   godot --headless --path . res://tests/lowkit_check.tscn -- --mode=real --in=bu5a.json [--seeds=2]   (실제 대전 덱 —— 끔 / 켬 전투 길이 · 이긴 쪽 남은 비 · 낮은 등급 기술 횟수)
##   godot --headless --path . res://tests/lowkit_check.tscn -- --mode=league [--games=12] [--tiers=5,4]  (같은 등급 무작위 9장 덱 —— 끔 / 켬)
##   godot --path . --resolution 540x1200 res://tests/lowkit_check.tscn -- --mode=ui [--out=폴더]   (정보창 —— 전설 · 희귀 장수, 캡처 lowkit_legend.png · lowkit_rare.png)
##   --cdm=1.0 → Kit.low_cd_mul (충전 주기 → 재사용 대기 배율) 덮어쓰기
## ① 칸 배정: 기술 n 개 → Q(· W · E) 차례대로, 미니 고유기 → R, 고유 특기 → P, 강화 없음 · cd = 충전 주기 환산
## ② 엔진: 낮은 등급 장수가 u.kit(키트 장수) · 기술이 재사용 대기로 돈다(sk_ch 없음 · sk_next 있음) · 기술 사건에 slot · 잔기술은 그대로 나온다 · 특기는 끔/켬이 같다
## ③ 스위치 끔(Kit.low = false)이면 예전 그대로 (키트 장수 아님 · 칸 없음 · 충전 방식)
## ④ 토벌 적(적 전용 낮은 등급 카드)도 같은 규칙 · 신화 · 불멸은 그대로

const Kit := preload("res://scripts/kit.gd")

var fails := 0
var args := {}
var idx := {}


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	print("%s · %s" % ["통과" if cond else "실패", what])


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("cdm"):
		Kit.low_cd_mul = float(args.cdm)
	match str(args.get("mode", "check")):
		"real":
			for lo in [false, true]:
				Kit.low = lo
				_print("BU5A 실제 대전 · 낮은 등급 키트 %s" % ("켬" if lo else "끔"), _real())
		"league":
			for t in str(args.get("tiers", "5,4")).split(","):
				for lo in [false, true]:
					Kit.low = lo
					_print("%s 리그 · 낮은 등급 키트 %s" % [DB.TIER[int(t)].n, "켬" if lo else "끔"], _league(int(t)))
		"ui":
			await _ui()
			print("lowkit_check ui 실패 %d" % fails)
		_:
			_check()
			print("lowkit_check 실패 %d" % fails)
	Kit.low = Kit.LOW_ON
	get_tree().quit(1 if fails > 0 else 0)


func _first(f: Callable) -> String:
	var ks := DB.C.keys()
	ks.sort()
	for k in ks:
		if f.call(k):
			return k
	return ""


func _check() -> void:
	Kit.low = true
	var leg := _first(func(k): return int(DB.C[k].tier) == 5 and Kit.is_low(k) and not DB.is_foe(k) and DB.has_ult(k))
	var rare := _first(func(k): return int(DB.C[k].tier) == 4 and Kit.is_low(k) and not DB.is_foe(k))
	var t3 := _first(func(k): return int(DB.C[k].tier) == 3 and Kit.is_low(k) and not DB.is_foe(k))
	var t1 := _first(func(k): return int(DB.C[k].tier) == 1 and Kit.is_low(k) and not DB.is_foe(k))
	var foe := _first(func(k): return Kit.is_low(k) and DB.is_foe(k) and not (DB.C[k].get("sks", []) as Array).is_empty())
	print("전설 %s(%s) · 희귀 %s(%s) · 3성 %s · 1성 %s · 토벌 적 %s(%s)" % [leg, DB.C[leg].name, rare, DB.C[rare].name, t3, t1, foe, DB.C[foe].name])
	# ① 칸 배정
	for k in [leg, rare, t3, t1, foe]:
		var sks: Array = DB.C[k].get("sks", [])
		ok(Kit.on(k), "%s 키트 장수" % DB.C[k].name)
		ok(not Kit.can_up(k), "%s 강화 없음" % DB.C[k].name)
		for i in 3:
			var cl := Kit.cell(k, Kit.SLOTS[i])
			if i < sks.size():
				ok(str(cl.get("n", "")) == str(sks[i].n) and float(cl.get("cd", 0.0)) > 0.0 and not (cl.get("vfx", []) as Array).is_empty() and not cl.has("up"),
					"%s %s = 카드 기술 %d 「%s」 (cd %s · vfx %s)" % [DB.C[k].name, Kit.SLOT_N[Kit.SLOTS[i]], i, str(sks[i].n), str(cl.get("cd")), str(cl.get("vfx"))])
				var sec: float = DB.sk_every_sec(sks[i], DB.C[k])
				ok(absf(float(cl.cd) - maxf(1.0, snappedf(sec * Kit.low_cd_mul, 0.5))) < 0.01, "%s cd %s = 충전 주기 %.2f초 × %.2f" % [DB.C[k].name, str(cl.cd), sec, Kit.low_cd_mul])
			else:
				ok(cl.is_empty(), "%s %s 칸 없음 (기술 %d개)" % [DB.C[k].name, Kit.SLOT_N[Kit.SLOTS[i]], sks.size()])
		var has_r: bool = DB.has_ult(k) and (Battle.legend_minis_enabled or not DB.is_mini_ult(k))
		ok(Kit.cell(k, "r").is_empty() != has_r, "%s R %s" % [DB.C[k].name, "있음" if has_r else "없음"])
		ok(Kit.cell(k, "p").is_empty() == (Kit.p_name(k) == ""), "%s P = 고유 특기 「%s」" % [DB.C[k].name, Kit.p_name(k)])
	ok(Kit.skills_of(leg).size() == (DB.C[leg].sks as Array).size() and str(Kit.skills_of(leg)[0].slot) == "q", "전설 skills_of = 카드 기술 그대로 (칸 q)")
	ok(Kit.on("c177") and Kit.can_up("c177"), "신화 그대로 (키트 · 강화)")
	ok(not Kit.on("c192"), "적 전용 신화(장각)는 그대로 키트 아님")
	# 특기는 끔/켬이 같다 (낮은 등급은 특기를 거르지 않는다)
	var same := true
	for k in [leg, rare, t3, foe]:
		var a := str(DB.passives_of(k))
		Kit.low = false
		var b := str(DB.passives_of(k))
		Kit.low = true
		if a != b:
			same = false
			print("   특기 다름 %s\n   켬 %s\n   끔 %s" % [k, a, b])
	ok(same, "낮은 등급 특기 —— 스위치 끔 / 켬 같다 (일반 특기 · 고유 특기 그대로)")
	# ② 엔진 —— 전설 · 희귀 · 토벌 적 덱 한 판
	var deck := [leg, rare, foe, leg, rare, t3, t1, rare, leg]
	var r := _fight(deck, 7)
	var u_leg = r[0].units.filter(func(u): return u.c.id == leg)[0]
	ok(u_leg.kit != null and u_leg.sk_ch.is_empty() and not u_leg.sk_next.is_empty(), "전설 —— 키트 장수 · 충전 없음 · 재사용 대기 있음 (sk_next %s)" % str(u_leg.sk_next))
	var u_foe = r[0].units.filter(func(u): return u.c.id == foe)[0]
	ok(u_foe.kit != null and u_foe.sk_ch.is_empty(), "토벌 적(낮은 등급) —— 키트 장수 · 재사용 대기")
	var sk_slot := 0
	var sk_all := 0
	var minor := 0
	var ult_r := 0
	var psv_p := 0
	for e in r[1].ev:
		var x = e
		if str(x.get("fx", "")) == "skill" and not str(x.get("t", "")).contains("은신에서"):      # (은신 뒤 첫 공격 「기습」은 카드 기술이 아니다)
			sk_all += 1
			if str(x.get("slot", "")) in ["q", "w", "e"]:
				sk_slot += 1
			elif sk_all - sk_slot <= 3:
				print("   칸 없는 기술 사건: ", str(x.get("t", "")), " ", str(x.get("who", "")))
		if x.has("mn"):
			minor += 1
		if str(x.get("fx", "")) == "ult" and str(x.get("slot", "")) == "r":
			ult_r += 1
		if str(x.get("fx", "")) == "passive" and str(x.get("slot", "")) == "p":
			psv_p += 1
	print("   한 판: 기술 %d (칸 표시 %d) · 잔기술 %d · 고유기(칸 r) %d · 고유 특기 알림(칸 p) %d · 길이 %s초" % [sk_all, sk_slot, minor, ult_r, psv_p, str(r[1].get("len", "?"))])
	ok(sk_all > 0 and sk_slot == sk_all, "기술 사건 모두 칸(q) 표시")
	ok(minor > 0, "잔기술 그대로 나온다")
	ok(ult_r > 0, "전설 미니 고유기에 칸 r")
	ok(u_leg.ult == null or float(u_leg.ult.get("gauge_mul", 1.0)) == 1.0, "전설 미니 고유기 리듬 그대로 (gauge_mul 없음)")
	# ③ 스위치 끔 —— 예전 그대로
	Kit.low = false
	ok(not Kit.on(leg) and Kit.cell(leg, "q").is_empty() and not Kit.on(foe), "끔 —— 낮은 등급 키트 아님 · 칸 없음")
	var r0 := _fight(deck, 7)
	var u0 = r0[0].units.filter(func(u): return u.c.id == leg)[0]
	ok(u0.kit == null and u0.sk_next.is_empty() and not u0.sk_ch.is_empty(), "끔 —— 충전 방식 (sk_ch %s)" % str(u0.sk_ch))
	Kit.low = true
	_clear(r[0])
	_clear(r0[0])


func _fight(deck: Array, sd: int) -> Array:
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	var a := DB.auto_place(deck, "eorin")
	var bdeck := deck.duplicate()
	bdeck.reverse()
	var b := DB.auto_place(bdeck, "eorin")
	var bt := RtBattle.new(sd)
	var res := bt.run(a, "eorin", 100, null, b, "eorin", 100, null, "", "", [], {"A": Run.side_pol({"tac": "균형"}), "B": Run.side_pol({"tac": "균형"})})
	return [bt, res]


func _clear(bt) -> void:
	bt.units.clear()


# ───────── 측정 ─────────

func _new_acc() -> Dictionary:
	return {"n": 0, "len": 0.0, "dec": 0, "win_left": 0.0, "lose_left": 0.0, "casts": 0, "unit_sec": 0.0, "low_units": 0}


func _add(acc: Dictionary, b, res: Dictionary) -> void:
	acc.n += 1
	var ln := float(res.get("len", 0.0))
	acc.len += ln
	var mx := {"A": 0.0, "B": 0.0}
	var lf := {"A": 0.0, "B": 0.0}
	for u in res.roster:
		mx[u.camp] += float(u.max)
		lf[u.camp] += maxf(0.0, float(u.left))
	if not res.get("draw", false):
		acc.dec += 1
		var wc := "A" if bool(res.win) else "B"
		var lc := "B" if wc == "A" else "A"
		acc.win_left += lf[wc] / maxf(1.0, mx[wc])
		acc.lose_left += lf[lc] / maxf(1.0, mx[lc])
	for u in b.units:      # 낮은 등급 · 기술이 있는 장수의 기술 횟수 (전투 길이로 나눈다)
		if int(u.c.tier) <= Kit.LOW_TIER and str(u.c.get("kind", "")) != "kiin" and not (u.c.get("sks", []) as Array).is_empty():
			acc.low_units += 1
			acc.unit_sec += ln
			for j in u.sk_cnt:
				acc.casts += int(u.sk_cnt[j])


func _print(title: String, a: Dictionary) -> void:
	var n := maxf(1, a.n)
	var d := maxf(1, a.dec)
	print("[%s] 판 %d · 길이 %.1f초 · 이긴 쪽 남은 %.1f%% · 진 쪽 남은 %.1f%% · 낮은 등급 기술 %.2f회/부대·10초 (부대 %d)" % [title, a.n, a.len / n, a.win_left / d * 100.0, a.lose_left / d * 100.0, float(a.casts) / maxf(1.0, a.unit_sec) * 10.0, a.low_units])


func _real() -> Dictionary:
	var acc := _new_acc()
	idx.clear()
	for k in DB.C:
		if DB.is_foe(k): continue
		var c: Dictionary = DB.C[k]
		var key := JSON.stringify([c.name, int(c.tier), c.tag])
		if not idx.has(key) or DB.C[idx[key]].kind == "retired":
			idx[key] = k
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(str(args.get("in", ""))))
	var ns := int(args.get("seeds", "2"))
	for b in rows:
		var me := _side(b.me)
		var foe := _side(b.foe)
		if me.is_empty() or foe.is_empty(): continue
		var plan := {}
		if not (b.me_plan as Array).is_empty() or not (b.foe_plan as Array).is_empty():
			plan = {"A": {"p": b.me_plan, "own": b.me_own, "perm": []}, "B": {"p": b.foe_plan, "own": [], "perm": []}}
		for si in ns:
			for flip in [false, true]:
				var sd := int(b.seed) + si * 7919
				Battle.tr_mul = {"A": 1.0, "B": 1.0}
				Battle.side_trait = {"A": {}, "B": {}}
				var bt := RtBattle.new(sd)
				var A: Dictionary = foe if flip else me
				var B: Dictionary = me if flip else foe
				var pol := {"A": Run.side_pol({"tac": A.tac}), "B": Run.side_pol({"tac": B.tac})}
				if not plan.is_empty():
					pol["plan"] = {"A": plan.B, "B": plan.A} if flip else plan
				var r := bt.run(A.cards, A.form, A.morale, A.equip, B.cards, B.form, B.morale, B.equip, "", "", [], pol)
				_add(acc, bt, r)
				bt.units.clear()
	return acc


func _side(s: Dictionary) -> Dictionary:
	var ids := []
	for c in s.cards:
		var key := JSON.stringify([str(c[0]), int(c[1]), str(c[2])])
		if not idx.has(key):
			return {}
		ids.append(idx[key])
	var form: String = str(s.form) if DB.FORM.has(str(s.form)) else "eorin"
	var cards := DB.auto_place(ids, form)
	var items: Array = s.get("items", [])
	var equip := []
	equip.resize(cards.size())
	for i in cards.size():
		equip[i] = _items(items, ids.find(cards[i])) if cards[i] != null else null
	return {"cards": cards, "equip": equip, "form": form, "morale": float(s.morale), "tac": str(s.tac)}


func _items(items: Array, i: int):
	if i < 0 or i >= items.size():
		return null
	var out := []
	for nm in items[i]:
		if DB.ITEM_BY_NAME.has(str(nm)):
			out.append(DB.ITEM_BY_NAME[str(nm)])
	return out if not out.is_empty() else null


## 같은 등급 무작위 9장 덱끼리 (판마다 덱을 새로 뽑고 같은 시드로 자리를 바꿔 두 번) —— 시드가 같으면 끔 / 켬 덱이 같다
func _league(t: int) -> Dictionary:
	var acc := _new_acc()
	var pool := []
	for k in DB.C:
		var c: Dictionary = DB.C[k]
		if int(c.tier) == t and not DB.is_foe(k) and str(c.get("kind", "")) not in ["retired", "kiin"]:
			pool.append(k)
	pool.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + t
	for g in int(args.get("games", "12")):
		var da := []
		var db := []
		for i in 9:
			da.append(pool[rng.randi() % pool.size()])
			db.append(pool[rng.randi() % pool.size()])
		for flip in [false, true]:
			Battle.tr_mul = {"A": 1.0, "B": 1.0}
			Battle.side_trait = {"A": {}, "B": {}}
			var bt := RtBattle.new(5000 + g)
			var A := DB.auto_place(db if flip else da, "eorin")
			var B := DB.auto_place(da if flip else db, "eorin")
			var r := bt.run(A, "eorin", 100, null, B, "eorin", 100, null, "", "", [], {"A": Run.side_pol({"tac": "균형"}), "B": Run.side_pol({"tac": "균형"})})
			_add(acc, bt, r)
			bt.units.clear()
	return acc


# ───────── 정보창 (⑤) ─────────
## 전설 · 희귀 장수 정보창 —— 키트 묶음에 있는 칸만(전설 Q · R · P, 희귀 Q · P) · 잔기술 줄 딱지 「평」 + 짧은 발동 조건 · 옛 「일반 기술」 묶음 없음 · 강화 버튼 없음
func _ui() -> void:
	Kit.low = true
	Run.dev_nosave = true
	var leg := "c78"      # 관우 (전설 —— 기술 1 · 미니 고유기 · 고유 특기)
	var rare := _first(func(k): return int(DB.C[k].tier) == 4 and Kit.is_low(k) and not DB.is_foe(k) and DB.person(k) == DB.person(leg))
	if rare == "":
		rare = _first(func(k): return int(DB.C[k].tier) == 4 and Kit.is_low(k) and not DB.is_foe(k))
	var gs: GameScreen = load("res://scenes/game.tscn").instantiate()
	add_child(gs)
	await _wait(1.2)
	gs._new_game()
	await _wait(0.4)
	gs._coach_finish()
	gs.go("deploy")
	await _wait(0.6)
	gs.close_sheet()
	gs._bands.clear()
	gs._hide_band()
	for c in gs._toast_box.get_children():
		c.queue_free()
	for pair in [[leg, "lowkit_legend", ["q", "r", "p"]], [rare, "lowkit_rare", ["q", "p"]]]:
		var k: String = pair[0]
		gs.card_info(k)
		await _wait(0.9)
		var sec := _find(gs._sheet_body, "KitSection")
		var slots := _rows(sec).map(func(n): return str(n.get_meta("kit_slot")))
		var want: Array = Kit.SLOTS.filter(func(sl): return not Kit.cell(k, sl).is_empty())
		ok(sec != null and sec.visible and slots == want, "%s(%s) 정보창 —— 키트 줄 %s (있는 칸만)" % [DB.C[k].name, DB.tier_name(k), str(slots)])
		ok(slots.all(func(sl): return (pair[2] as Array).has(sl)), "%s —— 칸 %s 안" % [DB.C[k].name, str(pair[2])])
		var tx := _texts(sec)
		ok(not tx.contains("강화 · ") and not tx.contains("강화됨") and not tx.contains("모자람"), "%s —— 강화 글 · 버튼 없음" % DB.C[k].name)
		var mr := _find(sec, "KitMinorRow")
		ok(mr != null and preload("res://scripts/ui/skill_panel.gd").minor_badge({"kind": "minor"}) == "평" and _find(mr, "KitMinorTag") != null and not _texts(mr).contains("연계"), "%s —— 잔기술 줄 「평」 + 발동 조건 「%s」" % [DB.C[k].name, _texts(_find(mr, "KitMinorTag")).strip_edges() if mr != null else ""])
		ok(_find(gs._sheet_body, "SkillsSection") == null and not _texts(gs._sheet_body).contains("그 밖의 기술"), "%s —— 옛 「일반 기술」 · 「그 밖의 기술」 묶음 없음" % DB.C[k].name)
		var sc := _scroll_of(sec)
		if sc != null:
			sc.scroll_vertical = maxi(0, int(sec.global_position.y - sc.global_position.y) + sc.scroll_vertical - 260)
		await _wait(0.4)
		await _shot(str(pair[1]))
	Kit.low = false
	gs.card_info(leg)
	await _wait(0.9)
	ok(_find(gs._sheet_body, "KitSection") == null and _find(gs._sheet_body, "SkillsSection") != null, "스위치 끔 —— 전설 정보창 예전 그대로 (일반 기술 묶음)")
	Kit.low = true


func _scroll_of(n: Node) -> ScrollContainer:
	var p := n.get_parent() if n != null else null
	while p != null:
		if p is ScrollContainer:
			return p
		p = p.get_parent()
	return null


func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless" or not args.has("out"):
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [str(args.out), name])
	print("캡처 %s/%s.png" % [str(args.out), name])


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


func _rows(n: Node) -> Array:
	var o := []
	if n == null or n.is_queued_for_deletion():
		return o
	if n.has_meta("kit_slot"):
		o.append(n)
	for c in n.get_children():
		o.append_array(_rows(c))
	return o


func _texts(n: Node) -> String:
	if n == null or n.is_queued_for_deletion():
		return ""
	var s := ""
	if n is Label:
		s += (n as Label).text + "
"
	elif n is RichTextLabel:
		s += (n as RichTextLabel).get_parsed_text() + "
"
	for c in n.get_children():
		s += _texts(c)
	return s.replace(UI.WJ, "")
