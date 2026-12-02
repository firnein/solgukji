extends Node
## 11/29 사용자 "창병 전반적으로 속도가 너무 느린데?" · "기병, 도적쪽 속도가 거의 두배 차이" —— 병종별 속도 측정
##   godot --headless --path . res://tests/spd_probe.tscn -- --in=bu5a.json [--seeds=2]
## 출력: ① 카드 spd 평균 (병종 × 등급, 화면 값 = 원본 × class_base) ② 온라인 기록 덱 판에서 병종별
##   첫 맞닿음(초) · 걷는 동안 평균 이동 속도(px/초) · 맞닿은 뒤 초당 행동 · 키트 기술 사용 간격(초) ③ 판 길이 · A 승률

class PRt extends RtBattle:
	var m := {}      # Unit -> {touch, mv_t, mv_d, acts, sk, alive_t, contact_t}
	var sk_prev := {}
	var trace := false

	func _init(s: int) -> void:
		super(s)

	func _row(u) -> Dictionary:
		if not m.has(u):
			m[u] = {"touch": -1.0, "mv_t": 0.0, "mv_d": 0.0, "acts": 0, "sk": 0, "alive_t": 0.0, "contact_t": 0.0}
		return m[u]

	func _move() -> void:
		super._move()
		for u in units:
			if not u.alive:
				if m.has(u) and not m[u].has("dead_t"):
					m[u]["dead_t"] = _tm
					m[u]["killer"] = u.last_hit.c.tag if u.last_hit != null else "-"
				continue
			var r := _row(u)
			r.alive_t += TICK
			var sp: float = u.vel.length()
			if sp > 5.0:
				r.mv_t += TICK
				r.mv_d += sp * TICK
			if r.touch < 0.0 and _touching_foe(u):
				r.touch = _tm
			if r.touch >= 0.0:
				r.contact_t += TICK
			if not r.has("d0") and u.tgt != null:      # 11/30 도적 길 —— 처음 노린 적까지 곧은 거리 · 걸은 길 · 첫 피해 시각
				r["d0"] = u.pos.distance_to(u.tgt.pos)
			if r.touch < 0.0:
				r["path"] = float(r.get("path", 0.0)) + sp * TICK
			if trace and u.c.tag == "도적" and not r.has("back_t") and fmod(_tm + 0.001, 0.5) < TICK:      # --trace : 판마다 도적 길 (0.5초마다)
				print("   band(%.0f,%.0f) fa%.2f t%.1f %s%d pos(%.0f,%.0f) v%.0f tgt=%s(%.0f,%.0f) gap%.0f touch=%s" % [forest.x, forest.y, forest_amt(u.pos.y, u.hw, forest), _tm, u.camp, u.slot, u.pos.x, u.pos.y, sp,
					u.tgt.c.tag if u.tgt != null else "-", u.tgt.pos.x if u.tgt != null else 0.0, u.tgt.pos.y if u.tgt != null else 0.0, _gap(u, u.tgt) if u.tgt != null else -1.0, r.touch >= 0.0])
			if u.c.tag == "도적" and not r.has("back_t") and sp > 5.0:      # 12/1 숲 띠 안 · 밖 걷는 속도 (후열 도착 전)
				var fk := "fin" if forest_amt(u.pos.y, u.hw, forest) > 0.5 else "fout"
				r[fk + "_t"] = float(r.get(fk + "_t", 0.0)) + TICK
				r[fk + "_d"] = float(r.get(fk + "_d", 0.0)) + sp * TICK
			if u.c.tag == "도적" and not r.has("back_t"):      # 12/1 도적 후열 도착 —— 노리는 원거리 · 책략 부대에 처음 닿은 시각 · 그 전까지 앞줄에 닿은 채 보낸 시간 · 그중 멈춰 선 시간
				if u.tgt != null and u.tgt.alive and _ranged(u.tgt) and _gap(u, u.tgt) <= _reach(u) + 2.0:
					r["back_t"] = _tm
				elif r.touch >= 0.0:
					r["pre_t"] = float(r.get("pre_t", 0.0)) + TICK
					if sp <= 5.0:
						r["stall_t"] = float(r.get("stall_t", 0.0)) + TICK
			if not r.has("hit_t") and u.dmg > 0.0:
				r["hit_t"] = _tm
			var nx: Array = u.sk_next
			var pv: Array = sk_prev.get(u, [])
			for j in nx.size():
				if j < pv.size() and float(nx[j]) > float(pv[j]) + 0.01:
					r.sk += 1
			sk_prev[u] = nx.duplicate()

	func _act_one(u) -> void:
		_row(u).acts += 1
		super._act_one(u)


var args := {}
var idx := {}
const TAGS := ["창병", "기병", "도적", "궁병", "책사", "모사", "유생"]


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("flank"):      # 우회 속도 배율 비교 (RtBattle.flank_spd)
		RtBattle.flank_spd = float(args.flank)
	if args.has("hidden"):      # 11/30 숨은 병종 효과(도적 회피 등) 켜고 비교
		Battle.hidden_class_on = true
	if args.has("rt0"):      # 11/30 도적이 후열만 고르는 규칙(rogue_touch) 끄고 비교
		RtBattle.rogue_touch = false
	if args.has("oldlane"):      # 12/1 예전 우회 길 · 후열 표적 바꾸기 (rogue_lane 끔) —— 비교용
		RtBattle.rogue_lane = false
	if args.has("noforest"):      # 12/1 숲 띠 가속 · 숲 길 끔 —— 비교용
		RtBattle.forest_on = false
	if args.has("fmul"):      # 12/1 숲 띠 안 도적 속도 배율
		RtBattle.rogue_forest_mul = float(args.fmul)
	if args.has("fdepth"):
		RtBattle.forest_depth = float(args.fdepth)
	if args.has("amb"):      # 12/2 숲으로 매복하러 가는 동안 도적 속도 배율
		RtBattle.rogue_ambush_mul = float(args.amb)
	if args.has("rspd"):
		RtBattle.rogue_spd = float(args.rspd)
	if args.has("fexit"):
		RtBattle.forest_exit = float(args.fexit)
	if args.has("fslant"):
		RtBattle.forest_slant = float(args.fslant)
	if args.has("fblock"):
		RtBattle.forest_block = float(args.fblock)
	if args.has("noflank"):      # 11/30 도적 우회 끔 (곧장 간다) —— 비교용
		RtBattle.probe_rogue_flank = false
	_cards()
	if args.has("in"):
		_real()
	if args.has("deck"):
		_deck()
	get_tree().quit(0)


func _cards() -> void:
	print("① 카드 spd 평균 (병종 × 등급 4 희귀 · 5 전설 · 7 불멸 · 8 신화)")
	for tg in TAGS:
		var line := "  %s" % tg
		for t in [4, 5, 7, 8]:
			var s := 0.0
			var n := 0
			for k in DB.C:
				var c: Dictionary = DB.C[k]
				if DB.is_foe(k) or c.kind == "retired" or DB.is_kiin(k) or c.tag != tg or int(c.tier) != t:
					continue
				s += float(c.spd)
				n += 1
			line += " | %d: %s" % [t, ("%.0f (%d)" % [s / n, n]) if n > 0 else "-"]
		print(line)


func _real() -> void:
	for k in DB.C:
		if DB.is_foe(k): continue
		var c: Dictionary = DB.C[k]
		var key := JSON.stringify([c.name, int(c.tier), c.tag])
		if not idx.has(key) or DB.C[idx[key]].kind == "retired":
			idx[key] = k
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(str(args.get("in", ""))))
	var ns := int(args.get("seeds", "2"))
	var agg := {}
	var n := 0
	var len_s := 0.0
	var wa := 0.0
	var dmg_all := 0.0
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
				bt.trace = args.has("trace") and n < int(args.trace)
				if bt.trace:
					print("  -- 판 %d" % n)
				var A: Dictionary = foe if flip else me
				var B: Dictionary = me if flip else foe
				var pol := {"A": Run.side_pol({"tac": A.tac}), "B": Run.side_pol({"tac": B.tac})}
				if not plan.is_empty():
					pol["plan"] = {"A": plan.B, "B": plan.A} if flip else plan
				var r := bt.run(A.cards, A.form, A.morale, A.equip, B.cards, B.form, B.morale, B.equip, "", "", [], pol)
				n += 1
				len_s += float(r.get("len", 0))
				wa += 0.5 if r.get("draw", false) else (1.0 if bool(r.win) == (not flip) else 0.0)
				for u in bt.m:
					var x: Dictionary = bt.m[u]
					var tg: String = u.c.tag
					if not agg.has(tg):
						agg[tg] = {"n": 0, "touch": 0.0, "tn": 0, "mv_t": 0.0, "mv_d": 0.0, "acts": 0, "contact_t": 0.0, "sk": 0, "kit_t": 0.0, "spd": 0.0}
					var g: Dictionary = agg[tg]
					g.n += 1
					g.spd += float(u.c.spd)
					g["dmg"] = float(g.get("dmg", 0.0)) + float(u.dmg)
					dmg_all += float(u.dmg)
					if int(u.c.tier) >= 3 and int(u.c.tier) <= 6:      # 11/30 3~6등급 중 준 피해 0 인 부대 몫
						g["mid"] = int(g.get("mid", 0)) + 1
						if float(u.dmg) <= 0.0:
							g["zero"] = int(g.get("zero", 0)) + 1
					if x.touch >= 0.0:
						g.touch += x.touch
						g.tn += 1
					g.mv_t += x.mv_t
					g["d0"] = float(g.get("d0", 0.0)) + float(x.get("d0", 0.0))
					g["path"] = float(g.get("path", 0.0)) + float(x.get("path", 0.0))
					if x.has("hit_t"):
						g["hit_s"] = float(g.get("hit_s", 0.0)) + float(x.hit_t)
						g["hit_n"] = int(g.get("hit_n", 0)) + 1
					if not u.alive and not x.has("hit_t"):
						g["die0"] = int(g.get("die0", 0)) + 1
						g["die0_t"] = float(g.get("die0_t", 0.0)) + float(x.get("dead_t", 0.0))
						var kk: Dictionary = g.get("kill", {})
						kk[x.get("killer", "-")] = int(kk.get(x.get("killer", "-"), 0)) + 1
						g["kill"] = kk
					if u.alive and not x.has("hit_t"):
						g["live0"] = int(g.get("live0", 0)) + 1
					if tg == "도적":
						for fk in ["fin_t", "fin_d", "fout_t", "fout_d"]:
							g[fk] = float(g.get(fk, 0.0)) + float(x.get(fk, 0.0))
						if x.has("back_t"):
							g["back_s"] = float(g.get("back_s", 0.0)) + float(x.back_t)
							g["back_n"] = int(g.get("back_n", 0)) + 1
							g["backs"] = g.get("backs", []) + [float(x.back_t)]
						g["pre_s"] = float(g.get("pre_s", 0.0)) + float(x.get("pre_t", 0.0))
						g["stall_s"] = float(g.get("stall_s", 0.0)) + float(x.get("stall_t", 0.0))
					g.mv_d += x.mv_d
					g.acts += x.acts
					g.contact_t += x.contact_t
					if u.kit != null:
						g.sk += x.sk
						g.kit_t += x.alive_t
				bt.units.clear()
	print("② 온라인 기록 덱 %d판 · 판 길이 %.1f초 · 기록 쪽 승률 %.0f%%" % [n, len_s / maxf(1, n), 100.0 * wa / maxf(1, n)])
	print("  병종 | 부대 | 카드 spd | 첫 맞닿음 초 | 걷는 속도 px/초 | 맞닿은 뒤 초당 행동 | 키트 기술 간격 초 | 3~6등급 피해 0")
	for tg in TAGS:
		if not agg.has(tg): continue
		var g: Dictionary = agg[tg]
		print("  %s | %d | %.0f | %.1f | %.0f | %.2f | %s | %s" % [tg, g.n, g.spd / g.n, g.touch / maxf(1, g.tn), g.mv_d / maxf(0.01, g.mv_t),
			g.acts / maxf(0.01, g.contact_t), ("%.1f" % (g.kit_t / g.sk)) if g.sk > 0 else "-",
			("%.0f%% (%d)" % [100.0 * g.get("zero", 0) / g.mid, g.mid]) if g.get("mid", 0) > 0 else "-"])
		print("    피해 몫 %.1f%%" % (100.0 * float(g.get("dmg", 0.0)) / maxf(1.0, dmg_all)))
		if tg == "도적":
			var bs: Array = g.get("backs", [])
			bs.sort()
			print("    후열 도착 평균 %.1f초 · 중앙값 %.1f초 (%d/%d 부대) · 첫 맞닿음 뒤 도착 전 앞줄 시간 %.2f초 · 그중 멈춰 선 %.2f초" % [g.get("back_s", 0.0) / maxf(1, g.get("back_n", 0)),
				float(bs[bs.size() / 2]) if not bs.is_empty() else -1.0, g.get("back_n", 0), g.n, g.get("pre_s", 0.0) / g.n, g.get("stall_s", 0.0) / g.n])
		if tg == "도적":
			print("    걷는 속도 숲 안 %.0f px/초 (부대당 %.2f초) · 숲 밖 %.0f px/초 (부대당 %.2f초) —— 후열 도착 전" % [g.get("fin_d", 0.0) / maxf(0.01, g.get("fin_t", 0.0)), g.get("fin_t", 0.0) / g.n,
				g.get("fout_d", 0.0) / maxf(0.01, g.get("fout_t", 0.0)), g.get("fout_t", 0.0) / g.n])
		if args.has("path"):
			print("    곧은 거리 %.0f · 맞닿기까지 걸은 길 %.0f · 첫 피해 %.1f초 (%d/%d) · 피해 없이 무너짐 %d" % [g.d0 / g.n, g.path / g.n,
				g.get("hit_s", 0.0) / maxf(1, g.get("hit_n", 0)), g.get("hit_n", 0), g.n, g.get("die0", 0)])
			print("    피해 없이 무너진 시각 %.1f초 · 누가 %s · 피해 없이 살아 끝남 %d" % [g.get("die0_t", 0.0) / maxf(1, g.get("die0", 0)), str(g.get("kill", {})), g.get("live0", 0)])


## 창병 위주 9장(창병 5 + 나머지 4) 대 무작위 9장 —— 같은 등급, --deck=5,7 --n=12 쌍 × 자리 2
func _deck() -> void:
	const Share := preload("res://scripts/lab/lab_share.gd")
	for ts in str(args.deck).split(","):
		var t := int(ts)
		var sp := []
		var rest := []
		for k in DB.C:
			var c = DB.C[k]
			if int(c.tier) != t or DB.is_foe(k) or c.kind == "retired" or DB.is_kiin(k): continue
			(sp if c.tag == "창병" else rest).append(k)
		sp.sort()
		rest.sort()
		var r := RandomNumberGenerator.new()
		r.seed = 777 + t
		var n := int(args.get("n", "12"))
		var w := 0.0
		var ln := 0.0
		var cnt := 0
		for i in n:
			var a := []
			var pool_a := sp.duplicate()
			for j in 5:
				a.append(pool_a.pop_at(r.randi() % pool_a.size()) if not pool_a.is_empty() else sp[r.randi() % sp.size()])
			var pool_r := rest.duplicate()
			for j in 4:
				a.append(pool_r.pop_at(r.randi() % pool_r.size()))
			var b := []
			var pool_b := rest.duplicate()
			for j in 9:
				b.append(pool_b.pop_at(r.randi() % pool_b.size()))
			for flip in [false, true]:
				var st := {"seed": 0, "knobs": {},
					"A": {"deck": b if flip else a, "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
					"B": {"deck": a if flip else b, "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}
				var bt: Dictionary = Share.battle(st, 3000 + i * 3 + (1 if flip else 0))
				Battle.tr_mul = {"A": 1.0, "B": 1.0}
				Battle.side_trait = {"A": {}, "B": {}}
				var rb := RtBattle.new(bt.seed)
				var res := rb.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
				rb.units.clear()
				cnt += 1
				ln += float(res.get("len", 0))
				w += 0.5 if res.get("draw", false) else (1.0 if bool(res.win) == (not flip) else 0.0)
		print("③ 등급 %d 창병 5 + 4 대 무작위 9 : %d판 · 창병 쪽 승률 %.0f%% · 길이 %.1f초" % [t, cnt, 100.0 * w / maxf(1, cnt), ln / maxf(1, cnt)])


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
