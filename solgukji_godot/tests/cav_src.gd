extends "res://tests/real_myth_swap.gd"
## 11/30 사용자 "다른 기병들도 딜이 많을텐데" —— 온라인 기록 덱 재현에서 장수마다 준 피해 원천 (측정 전용, 기록은 읽기만)
##   godot --headless --path . res://tests/cav_src.tscn -- --in=cdsb.json [--seeds=2] [--part=1 --parts=4] --out=x.jsonl
## 판마다 한 줄: 부대마다 [진영, 카드 id, 병종, 등급, 준 피해(넘친 몫 뺌), {원천: 피해}]
## 원천 = 평타 · 돌격 · Q · W · E · 기술(키트 밖 기술 · 전법) · 고유기 · 잔기술(인물 · 병종 잔기술) · P(고유 특기 sig_rt) · 휩쓸기(특기 cleave) · 반격 · 지속


class RSrc extends RtBattle:
	var src := {}
	var slot_of := {}
	var minor_on := false

	func _init(s: int) -> void:
		super(s)

	func _sk_cast(u: Unit, j: int, sk: Dictionary, foes: Array, allies: Array, extra := {}) -> Array:
		slot_of[u.key] = str(sk.get("slot", ""))
		return super._sk_cast(u, j, sk, foes, allies, extra)

	func _do_minor(u: Unit, t: Unit, m: Dictionary, mk: String, foes: Array, allies: Array) -> void:
		var prev := minor_on
		minor_on = true
		super._do_minor(u, t, m, mk, foes, allies)
		minor_on = prev

	func _why(a: Unit, d: Unit) -> String:
		if _in_ult:
			return "고유기" if _ult_by == a else "고유기(남)"
		if a.countering:
			return "반격"
		if minor_on:
			return "잔기술"
		if a.cleaving:
			return "휩쓸기"
		if (_sk_on or a.in_skill) and str(slot_of.get(a.key, "")) != "":
			return str(slot_of[a.key]).to_upper()
		if _sk_on or a.in_skill:
			return "기술"
		for f in get_stack():
			var s := str(f.get("source", ""))
			if s.ends_with("sig_rt.gd"):
				return "P"
			if s.ends_with("kit_rt.gd") or s.ends_with("tac_rt.gd"):
				return "기술"
		if a.c.tag == "기병" and a.ran >= CHARGE_RUN * (1.0 - minf(0.7, mv(a, "charge_run"))):
			return "돌격"
		return "평타"

	func _book(a: Unit, d: Unit, before: float) -> void:
		var x: float = a.dmg - before
		if x == 0.0:
			return
		if not src.has(a.key):
			src[a.key] = {}
		var k := _why(a, d)
		src[a.key][k] = float(src[a.key].get(k, 0.0)) + x

	func phys_hit(a: Unit, d: Unit, mult: float, no_counter := false, pierce := 0.0) -> void:
		var b0: float = a.dmg
		super.phys_hit(a, d, mult, no_counter, pierce)
		_book(a, d, b0)

	func int_hit(a: Unit, d: Unit, mult: float, spread: int) -> void:
		var b0: float = a.dmg
		super.int_hit(a, d, mult, spread)
		_book(a, d, b0)


func _ready() -> void:
	PlayLog.enabled = false
	var a := {}
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var part := int(a.get("part", "1"))
	var parts := int(a.get("parts", "1"))
	var nseed := int(a.get("seeds", "2"))
	for k in DB.C:
		if DB.is_foe(k):
			continue
		var c: Dictionary = DB.C[k]
		var key := JSON.stringify([c.name, int(c.tier), c.tag])
		if not idx.has(key) or DB.C[idx[key]].kind == "retired":
			idx[key] = k
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(str(a.get("in", ""))))
	var f := FileAccess.open(str(a.get("out", "user://cav_src.jsonl")), FileAccess.WRITE)
	for bi in rows.size():
		if bi % parts != part - 1:
			continue
		var b: Dictionary = rows[bi]
		var me := _side(b.me)
		var foe := _side(b.foe)
		if me.is_empty() or foe.is_empty():
			continue
		var plan := {}
		if not (b.me_plan as Array).is_empty() or not (b.foe_plan as Array).is_empty():
			plan = {"A": {"p": b.me_plan, "own": b.me_own, "perm": []}, "B": {"p": b.foe_plan, "own": [], "perm": []}}
		for rs in nseed:
			for flip in ([false, true] if bool(b.foe_human) else [false]):
				var bt := RSrc.new(int(b.seed) + rs * 7919)
				var r := _run_bt(bt, foe if flip else me, me if flip else foe, plan, flip)
				var units := []
				for u in bt.units:
					var s: Dictionary = bt.src.get(u.key, {}).duplicate()
					if u.dot > 0.0:
						s["지속"] = float(s.get("지속", 0.0)) + u.dot
					units.append([u.camp, u.c.id, u.c.tag, int(u.c.tier), u.dmg - u.over, s])
				f.store_line(JSON.stringify({"bi": bi, "flip": flip, "win": bool(r.win), "draw": bool(r.draw), "units": units}))
				bt.units.clear()
	f.close()
	print("ZGL_CAVSRC done part=%d/%d" % [part, parts])
	get_tree().quit(0)
