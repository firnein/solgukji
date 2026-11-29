extends Node
## 11/29 사용자 "창병 전반적으로 속도가 너무 느린데?" · "기병, 도적쪽 속도가 거의 두배 차이" —— 병종별 속도 측정
##   godot --headless --path . res://tests/spd_probe.tscn -- --in=bu5a.json [--seeds=2]
## 출력: ① 카드 spd 평균 (병종 × 등급, 화면 값 = 원본 × class_base) ② 온라인 기록 덱 판에서 병종별
##   첫 맞닿음(초) · 걷는 동안 평균 이동 속도(px/초) · 맞닿은 뒤 초당 행동 · 키트 기술 사용 간격(초) ③ 판 길이 · A 승률

class PRt extends RtBattle:
	var m := {}      # Unit -> {touch, mv_t, mv_d, acts, sk, alive_t, contact_t}
	var sk_prev := {}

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
				wa += 0.5 if r.get("draw", false) else (1.0 if bool(r.win) == (not flip) else 0.0)
				for u in bt.m:
					var x: Dictionary = bt.m[u]
					var tg: String = u.c.tag
					if not agg.has(tg):
						agg[tg] = {"n": 0, "touch": 0.0, "tn": 0, "mv_t": 0.0, "mv_d": 0.0, "acts": 0, "contact_t": 0.0, "sk": 0, "kit_t": 0.0, "spd": 0.0}
					var g: Dictionary = agg[tg]
					g.n += 1
					g.spd += float(u.c.spd)
					if x.touch >= 0.0:
						g.touch += x.touch
						g.tn += 1
					g.mv_t += x.mv_t
					g.mv_d += x.mv_d
					g.acts += x.acts
					g.contact_t += x.contact_t
					if u.kit != null:
						g.sk += x.sk
						g.kit_t += x.alive_t
				bt.units.clear()
	print("② 온라인 기록 덱 %d판 · 판 길이 %.1f초 · 기록 쪽 승률 %.0f%%" % [n, len_s / maxf(1, n), 100.0 * wa / maxf(1, n)])
	print("  병종 | 부대 | 카드 spd | 첫 맞닿음 초 | 걷는 속도 px/초 | 맞닿은 뒤 초당 행동 | 키트 기술 간격 초")
	for tg in TAGS:
		if not agg.has(tg): continue
		var g: Dictionary = agg[tg]
		print("  %s | %d | %.0f | %.1f | %.0f | %.2f | %s" % [tg, g.n, g.spd / g.n, g.touch / maxf(1, g.tn), g.mv_d / maxf(0.01, g.mv_t),
			g.acts / maxf(0.01, g.contact_t), ("%.1f" % (g.kit_t / g.sk)) if g.sk > 0 else "-"])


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
