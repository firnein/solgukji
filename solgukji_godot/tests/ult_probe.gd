extends Node
## 11/30 고유기 발동률 —— 온라인 기록 덱 판에서 7등급 이상 장수가 한 판에 고유기를 한 번 이상 쓴 비율 · 첫 발동 시각 · 기가 찬 시각 · 첫 맞닿음
##   godot --headless --path . res://tests/ult_probe.tscn -- --in=bu5a.json [--seeds=2]

class PRt extends RtBattle:
	var m := {}      # Unit -> {touch, full, fire, n}
	var first_touch := -1.0

	func _init(s: int) -> void:
		super(s)

	static var x_free := -1.0
	static var x_wait := 1.0
	static var x_wind := 0.0

	func _ult_free_now() -> bool:
		return _tm >= (x_free if x_free >= 0.0 else TEMPER_FREE)

	func mk_unit(cid: String, slot_info: Dictionary, camp: String, morale: float, slot: int, item, syn: Dictionary) -> Unit:
		var u := super.mk_unit(cid, slot_info, camp, morale, slot, item, syn)
		if u.ult != null and x_wait != 1.0:
			u.ult["wait"] = float(u.ult.get("wait", 14.0)) * x_wait
		return u

	func _move() -> void:
		super._move()
		for u in units:
			if not m.has(u):
				if u.ult != null and x_wind > 0.0:
					u.ult["wind"] = float(u.ult.get("wind", 2.5)) * x_wind
				m[u] = {"touch": -1.0, "full": -1.0, "fire": -1.0, "wait": (float(u.ult.get("wait", 14.0)) * _tw(u, "wait")) if u.ult != null else 0.0}
			var r: Dictionary = m[u]
			if _wind.has(u): r["wound"] = true
			if not u.alive and not r.has("dead"): r["dead"] = _tm
			if u.alive and u.ult != null and u.gauge >= 100.0 and r.full >= 0.0 and r.fire < 0.0 and not _wind.has(u):
				var why := "w_wait" if _tm < float(u.ult.get("wait", 14.0)) * _tw(u, "wait") + u.ult_shift or _tm < u.ult_hold else ("temper" if not _temper_ok(u) else "other")
				if why == "w_wait" and _tm >= float(u.ult.get("wait", 14.0)) * _tw(u, "wait"):
					why = "kit_hold"
				if why == "other":
					var wn := 0
					for w in _wind:
						if w.camp == u.camp: wn += 1
					if wn >= wind_max: why = "wind"
					elif _tm - _ult_t < ult_gap * _gap_tier(): why = "gap"
					elif _tm - _ult_side_t[u.camp] < ult_side_sec: why = "side"
					elif has_st(u, "seal"): why = "seal"
					elif act_n - _ult_last[u.camp] < ULT_SIDE_GAP * turn_mul: why = "act_gap"
					elif not _reult_ok(u): why = "reult"
					elif not _ult_worth(u): why = "worth"
					elif _dash.has(u): why = "dash"
				r[why] = r.get(why, 0.0) + TICK
			if u.alive and r.touch < 0.0 and _touching_foe(u):
				r.touch = _tm
				if first_touch < 0.0:
					first_touch = _tm
			if r.full < 0.0 and u.gauge >= 100.0:
				r.full = _tm
			if r.fire < 0.0 and u.ult_n > 0:
				r.fire = _tm


var args := {}
var idx := {}
func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("flank"):      # 우회 속도 배율 비교 (RtBattle.flank_spd)
		RtBattle.flank_spd = float(args.flank)
	if args.has("in"):
		_real()
	get_tree().quit(0)


func _real() -> void:
	for k in DB.C:
		if DB.is_foe(k): continue
		var c: Dictionary = DB.C[k]
		var key := JSON.stringify([c.name, int(c.tier), c.tag])
		if not idx.has(key) or DB.C[idx[key]].kind == "retired":
			idx[key] = k
	if args.has("x_free"): PRt.x_free = float(args.x_free)
	if args.has("x_wait"): PRt.x_wait = float(args.x_wait)
	if args.has("x_starve"): Battle.ult_starve = float(args.x_starve)
	if args.has("x_kg"): Battle.Kit.ult_gauge = float(args.x_kg)
	if args.has("x_wind"): PRt.x_wind = float(args.x_wind)
	if args.has("x_wmax"): RtBattle.wind_max = int(args.x_wmax)
	if args.has("x_gap"): RtBattle.ult_gap = float(args.x_gap)
	if args.has("x_side"): RtBattle.ult_side_sec = float(args.x_side)
	var blk := {}
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(str(args.get("in", ""))))
	var ns := int(args.get("seeds", "2"))
	var agg := {}
	var n := 0
	var len_s := 0.0
	var lens := []
	var ft_s := 0.0
	var wbk := {}
	var miss := {}
	var misst := {}
	var who := {}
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
				var bt := PRt.new(sd)
				var A: Dictionary = foe if flip else me
				var B: Dictionary = me if flip else foe
				var pol := {"A": Run.side_pol({"tac": A.tac}), "B": Run.side_pol({"tac": B.tac})}
				if not plan.is_empty():
					pol["plan"] = {"A": plan.B, "B": plan.A} if flip else plan
				var r := bt.run(A.cards, A.form, A.morale, A.equip, B.cards, B.form, B.morale, B.equip, "", "", [], pol)
				n += 1
				len_s += float(r.get("len", 0))
				lens.append(float(r.get("len", 0)))
				ft_s += bt.first_touch
				for sk in bt.stats:
					if str(sk).begins_with("ult_blk") or str(sk) == "ults":
						blk[sk] = blk.get(sk, 0) + int(bt.stats[sk])
				for u in bt.m:
					if u.ult == null or int(u.c.tier) < 7: continue
					var x: Dictionary = bt.m[u]
					var key := "%d%s" % [int(u.c.tier), " 키트" if u.kit != null else ""]
					for kk in [key, "7+"]:
						if not agg.has(kk):
							agg[kk] = {"n": 0, "fired": 0, "fire_t": 0.0, "full": 0, "full_t": 0.0, "early": 0, "multi": 0}
						var g: Dictionary = agg[kk]
						g.n += 1
						if x.full >= 0.0:
							g.full += 1
							g.full_t += x.full
						if x.fire >= 0.0:
							g.fired += 1
							g.fire_t += x.fire
							if x.fire < bt.first_touch or bt.first_touch < 0.0:
								g.early += 1
						if u.ult_n >= 2:
							g.multi += 1
					if x.fire < 0.0:
						var cat := "죽음" if x.has("dead") else ("끊김" if x.has("wound") else "끝까지 살아 못 씀")
						miss[cat] = miss.get(cat, 0) + 1
						if args.has("dbg"):
							print("    못씀 %s wait0 %.1f wait_now %.1f shift %.1f hold %.1f full %.1f dead %.1f len %.1f 막힘 %s" % [u.c.name, x.wait, float(u.ult.get("wait", 14.0)) * bt._tw(u, "wait"), u.ult_shift, u.ult_hold, x.full, float(x.get("dead", -1.0)), float(r.get("len", 0)), str(x)])
						if x.has("dead"):
							var db := "죽음 %02d초~ (대기 %.0f)" % [int(x.dead) / 3 * 3, x.wait]
							db = "죽음 %02d초~" % (int(x.dead) / 3 * 3)
							miss[db] = miss.get(db, 0) + 1
							miss["죽음-대기 합"] = miss.get("죽음-대기 합", 0.0) + float(x.dead) - x.wait
						for wk2 in ["w_wait", "kit_hold", "temper", "other", "wind", "gap", "side", "seal", "act_gap", "reult", "worth", "dash"]:
							misst[wk2] = misst.get(wk2, 0.0) + float(x.get(wk2, 0.0))
					var wb := "대기 %02d초~" % (int(x.wait) / 3 * 3)
					if not wbk.has(wb): wbk[wb] = [0, 0]
					wbk[wb][0] += 1
					wbk[wb][1] += 1 if x.fire >= 0.0 else 0
					var pn := "%s(%d)" % [u.c.name, int(u.c.tier)]
					if not who.has(pn): who[pn] = [0, 0, x.wait]
					who[pn][0] += 1
					who[pn][1] += 1 if x.fire >= 0.0 else 0
				bt.units.clear()
	lens.sort()
	print("온라인 기록 덱 %d판 · 판 길이 평균 %.1f초 · 중앙값 %.1f초 · 첫 맞닿음 평균 %.1f초" % [n, len_s / maxf(1, n), lens[lens.size() / 2] if not lens.is_empty() else 0.0, ft_s / maxf(1, n)])
	print("  구분 | 부대 | 1회 이상 발동 % | 첫 발동 초 | 기 찬 % | 기 찬 초 | 2회 이상 % | 첫 맞닿음 전 발동")
	var ks := agg.keys()
	ks.sort()
	for kk in ks:
		var g: Dictionary = agg[kk]
		print("  %s | %d | %.0f | %.1f | %.0f | %.1f | %.0f | %d" % [kk, g.n, 100.0 * g.fired / g.n, g.fire_t / maxf(1, g.fired), 100.0 * g.full / g.n, g.full_t / maxf(1, g.full), 100.0 * g.multi / g.n, g.early])
	print("  막힘(틱 합/판) ", blk.keys().map(func(k2): return "%s %.0f" % [k2, blk[k2] / float(maxi(1, n))]))
	print("  못 쓴 장수 ", miss, " 막힌 초 합 ", misst)
	var wk := wbk.keys()
	wk.sort()
	for w in wk:
		print("  %s | %d | %.0f%%" % [w, wbk[w][0], 100.0 * wbk[w][1] / wbk[w][0]])
	if args.has("who"):
		var pk := who.keys()
		pk.sort_custom(func(a, b): return who[a][2] > who[b][2])
		for pn in pk:
			print("    %s 대기 %.1f · %d/%d" % [pn, who[pn][2], who[pn][1], who[pn][0]])


func _side(s: Dictionary) -> Dictionary:
	var ids := []
	for c in s.cards:
		var key := JSON.stringify([str(c[0]), int(c[1]), str(c[2])])
		if not idx.has(key):
			return {}
		ids.append(idx[key])
	var form: String = str(s.form) if DB.FORM.has(str(s.form)) else "eorin"
	var slots: Array = DB.FORM[form].slots
	var items: Array = s.get("items", [])
	var lines: Array = s.get("lines", [])
	var cards := []
	cards.resize(slots.size())
	var equip := []
	equip.resize(slots.size())
	var ok := ids.size() == slots.size() or lines.size() == ids.size()
	if ids.size() == slots.size():
		for i in ids.size():
			cards[i] = ids[i]
			equip[i] = _items(items, i)
	elif lines.size() == ids.size():
		var at := -1
		for i in ids.size():
			var put := -1
			for j in range(at + 1, slots.size()):
				if slots[j].line == lines[i]:
					put = j
					break
			if put < 0:
				ok = false
				break
			cards[put] = ids[i]
			equip[put] = _items(items, i)
			at = put
	if not ok:
		cards = DB.auto_place(ids, form)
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
