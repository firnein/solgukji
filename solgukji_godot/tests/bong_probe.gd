extends Node
## 11/30 봉시진 기병 3부대 —— 첫 맞닿은 적 부대가 맞닿고 몇 초 버티나, 그 피해가 어디서 왔나
##   godot --headless --path . res://tests/bong_probe.tscn -- --in=a.json[,b.json] --form=bongsi|orig --cav=3 [--seeds=3]
##   --cav=3 : 기병 3장 이상 덱 (선봉 칸에 기병 먼저) · --cav=2 : 기병 정확히 2장
## 표적 = 기병 쪽이 처음 맞닿아 친(근접 · 고유기 밖) 적 부대. 피해 길 = 돌격 · 평타 · 반격 · 기술(키트 · 특기) · 고유기 · 원거리 · 지속

class PRt extends RtBattle:
	var me := "A"
	var tgt = null
	var t0 := -1.0
	var tdie := -1.0
	var hitters := {}       # 표적을 친 아군 키 -> true
	var by := {}            # 길 -> 피해
	var by3 := {}           # 맞닿고 3초 안 길 -> 피해
	var first_ult := -1.0   # 내 쪽 첫 고유기 타격 시각
	var ult_on_t := 0.0
	var tmax := 0.0
	var first_by := ""
	var charge_n := 0       # 표적이 받은 돌격 수
	var by_tag := {}        # 친 병종 -> 피해
	var hits := {}          # 길 -> 타격 수
	var ttag := ""
	var tl := []            # [시각, 친 장수, 길, 피해 %]
	var h3 := {}            # 3초 안 친 아군
	var dec := {}           # 3초 안 기병 평타 · 돌격 분해 합 (n · atkR · defR · side · rear · AD)

	func _init(s: int) -> void:
		super(s)

	func _cat(a, d) -> String:
		if _in_ult: return "고유기"
		if a.countering: return "반격"
		if a.in_skill: return "기술"
		for f in get_stack():
			var src := str(f.get("source", ""))
			if src.ends_with("kit_rt.gd") or src.ends_with("sig_rt.gd") or src.ends_with("tac_rt.gd"):
				return "기술"
		if _gap(a, d) > melee_gap + 6.0: return "원거리"
		if a.c.tag == "기병" and a.ran >= CHARGE_RUN * (1.0 - minf(0.7, mv(a, "charge_run"))):
			return "돌격"
		return "평타"

	func _rec(a, d, before: float, cat: String) -> void:
		var loss := maxf(0.0, minf(before, before - d.troops))
		if loss <= 0.0: return
		by[cat] = by.get(cat, 0.0) + loss
		if _tm - t0 <= 1.0:
			by3["~1초"] = by3.get("~1초", 0.0) + loss
		if _tm - t0 <= 3.0:
			by3[cat] = by3.get(cat, 0.0) + loss
		if cat == "돌격": charge_n += 1
		hits[cat] = hits.get(cat, 0) + 1
		tl.append("%.1f %s%s %s %.0f%%" % [_tm - t0, a.c.name if a != null else "-", ("(" + a.c.tag + ")") if a != null else "", cat, 100.0 * loss / maxf(1.0, d.max)])
		if a != null and _tm - t0 <= 3.0: h3[a.key] = true
		var tg: String = a.c.tag if a != null else "-"
		by_tag[tg] = by_tag.get(tg, 0.0) + loss
		if a != null: hitters[a.key] = true
		if cat == "고유기": ult_on_t += loss
		if tdie < 0.0 and (not d.alive or d.troops <= 0.0):
			tdie = _tm

	func phys_hit(a: Unit, d: Unit, mult: float, no_counter := false, pierce := 0.0) -> void:
		var mine: bool = a.camp == me and d.camp != me
		if mine and _in_ult and first_ult < 0.0: first_ult = _tm
		if mine and tgt == null and not _in_ult and _gap(a, d) <= melee_gap + 6.0:
			tgt = d
			t0 = _tm
			tmax = d.max
			first_by = a.c.tag
			ttag = "%s%d" % [d.c.tag, int(d.c.tier)]
		if mine and d == tgt and tdie < 0.0:
			var cat := _cat(a, d)
			if a.c.tag == "기병" and (cat == "평타" or cat == "돌격") and _tm - t0 <= 3.0:
				var A := eff(a, "atk")
				var Dv := eff(d, "def")
				var v: Vector2 = a.pos - d.pos
				var ang := absf(d.fwd.angle_to(v)) if v.length() > 0.1 else 0.0
				dec["n"] = dec.get("n", 0.0) + 1.0
				dec["atkR"] = dec.get("atkR", 0.0) + A / maxf(1.0, float(a.c.atk))
				dec["defR"] = dec.get("defR", 0.0) + Dv / maxf(1.0, float(d.c.def))
				dec["AD"] = dec.get("AD", 0.0) + A / (A + Dv)
				dec["rear"] = dec.get("rear", 0.0) + (1.0 if ang > PI * 2.0 / 3.0 else 0.0)
				dec["side"] = dec.get("side", 0.0) + (1.0 if ang > PI / 3.0 and ang <= PI * 2.0 / 3.0 else 0.0)
				dec["atb"] = dec.get("atb", 0.0) + a.atb
				dec["tierd"] = dec.get("tierd", 0.0) + float(a.c.tier - d.c.tier)
			var b0: float = d.troops
			super.phys_hit(a, d, mult, no_counter, pierce)
			_rec(a, d, b0, cat)
			return
		super.phys_hit(a, d, mult, no_counter, pierce)

	func int_hit(a: Unit, d: Unit, mult: float, spread: int) -> void:
		var mine: bool = a.camp == me and d.camp != me
		if mine and _in_ult and first_ult < 0.0: first_ult = _tm
		if mine and tgt != null and tdie < 0.0:
			var cat := "고유기" if _in_ult else "책략"
			var b0: float = tgt.troops
			super.int_hit(a, d, mult, spread)
			_rec(a, tgt, b0, cat)
			return
		super.int_hit(a, d, mult, spread)

	func _dot_hit(u: Unit, s: Dictionary, amt: float) -> void:
		if u == tgt and tdie < 0.0:
			var b0: float = u.troops
			super._dot_hit(u, s, amt)
			_rec(null, u, b0, "지속")
			return
		super._dot_hit(u, s, amt)

	func rout(u, why: String, cause := "effect") -> void:
		var al: bool = u.alive
		super.rout(u, why, cause)
		if al and not u.alive and u == tgt and tdie < 0.0:
			tdie = _tm


var args := {}
var idx := {}


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	for k in DB.C:
		if DB.is_foe(k): continue
		var c: Dictionary = DB.C[k]
		var key := JSON.stringify([c.name, int(c.tier), c.tag])
		if not idx.has(key) or DB.C[idx[key]].kind == "retired":
			idx[key] = k
	var rows := []
	for f in str(args.get("in", "")).split(","):
		rows.append_array(JSON.parse_string(FileAccess.get_file_as_string(f)))
	if args.has("bank"): RtBattle.melee_bank = float(args.bank)
	if args.has("stack"): RtBattle.charge_stack_t = float(args.stack)
	if args.has("cbank"): RtBattle.cav_bank = float(args.cbank)
	var ncav := int(args.get("cav", "3"))
	var ns := int(args.get("seeds", "3"))
	var form := str(args.get("form", "bongsi"))
	var surv := []
	var acc := {}
	var acc3 := {}
	var n := 0
	var w := 0.0
	var ult3 := 0
	var hitn := 0.0
	var chn := 0.0
	var tot := 0.0
	var first_cav := 0
	var dur := 0.0
	var atag := {}
	var h3n := 0.0
	var decs := {}
	var shown := 0
	var ahits := {}
	var ttags := {}
	for b in rows:
		for side in ["me", "foe"]:
			var s: Dictionary = b[side]
			var o: Dictionary = b["foe" if side == "me" else "me"]
			var nc := 0
			for c in s.cards:
				if str(c[2]) == "기병": nc += 1
			if (ncav >= 3 and nc < 3) or (ncav < 3 and nc != ncav): continue
			var A := _side(s, form)
			var B := _side(o, "orig")
			if A.is_empty() or B.is_empty(): continue
			for si in ns:
				for flip in [false, true]:
					var sd := int(b.seed) + si * 7919
					Battle.tr_mul = {"A": 1.0, "B": 1.0}
					Battle.side_trait = {"A": {}, "B": {}}
					var bt := PRt.new(sd)
					bt.me = "B" if flip else "A"
					var X: Dictionary = B if flip else A
					var Y: Dictionary = A if flip else B
					var pol := {"A": Run.side_pol({"tac": X.tac}), "B": Run.side_pol({"tac": Y.tac})}
					var r := bt.run(X.cards, X.form, X.morale, X.equip, Y.cards, Y.form, Y.morale, Y.equip, "", "", [], pol)
					n += 1
					if bool(r.win) != flip and not r.get("draw", false): w += 1.0
					elif r.get("draw", false): w += 0.5
					dur += bt._tm
					if bt.tgt == null:
						bt.units.clear()
						continue
					var td: float = (bt.tdie if bt.tdie >= 0.0 else bt._tm) - bt.t0
					surv.append(td)
					if bt.first_by == "기병": first_cav += 1
					for k in bt.by: acc[k] = acc.get(k, 0.0) + bt.by[k]
					for k in bt.by3: acc3[k] = acc3.get(k, 0.0) + bt.by3[k]
					for k in bt.by_tag: atag[k] = atag.get(k, 0.0) + bt.by_tag[k]
					for k in bt.hits: ahits[k] = ahits.get(k, 0) + bt.hits[k]
					ttags[bt.ttag] = ttags.get(bt.ttag, 0) + 1
					if bt.first_ult >= 0.0 and bt.first_ult - bt.t0 <= 3.0: ult3 += 1
					hitn += bt.hitters.size()
					h3n += bt.h3.size()
					for k in bt.dec: decs[k] = decs.get(k, 0.0) + bt.dec[k]
					if args.has("tl") and shown < int(args.tl):
						shown += 1
						print("-- 표적 %s 최대 %d  생존 %.1f초 :: %s" % [bt.ttag, int(bt.tmax), td, " | ".join(bt.tl.slice(0, 14))])
					chn += bt.charge_n
					tot += bt.tmax
					bt.units.clear()
	surv.sort()
	var m := surv.size()
	if m == 0:
		print("표본 없음")
		get_tree().quit(0)
		return
	var avg := 0.0
	var u2 := 0
	var u3 := 0
	for x in surv:
		avg += x
		if x < 2.0: u2 += 1
		if x < 3.0: u3 += 1
	avg /= m
	print("== form=%s cav=%s  판 %d  기병 쪽 승률 %.1f%%  평균 길이 %.1f초" % [form, ncav, n, 100.0 * w / n, dur / n])
	print("첫 표적 생존(맞닿고 쓰러질 때까지) 평균 %.2f  중앙 %.2f  하위25%% %.2f  2초 안 %.0f%%  3초 안 %.0f%%  (첫 맞닿음이 기병 %.0f%%)" % [avg, surv[m / 2], surv[m / 4], 100.0 * u2 / m, 100.0 * u3 / m, 100.0 * first_cav / m])
	print("표적을 친 아군 부대 평균 %.2f  표적이 받은 돌격 평균 %.2f  3초 안 아군 고유기 %.0f%%" % [hitn / m, chn / m, 100.0 * ult3 / m])
	var all := 0.0
	for k in acc: all += acc[k]
	var line := "피해 내역(쓰러질 때까지):"
	for k in acc: line += "  %s %.0f%%" % [k, 100.0 * acc[k] / maxf(1.0, all)]
	print(line)
	line = "친 병종:"
	for k in atag: line += "  %s %.0f%%" % [k, 100.0 * atag[k] / maxf(1.0, all)]
	print(line)
	line = "타격당 피해(표적 최대 병력 대비):"
	for k in acc: line += "  %s %.1f%%×%.1f회" % [k, 100.0 * acc[k] / maxf(1.0, ahits.get(k, 1)) / maxf(1.0, tot / m), float(ahits.get(k, 0)) / m]
	print(line)
	print("표적: ", ttags, "  3초 안 친 아군 평균 %.2f" % (h3n / m))
	var dn: float = maxf(1.0, decs.get("n", 0.0))
	var dl := "3초 안 기병 평타·돌격 %d회 평균:" % int(dn)
	for k in decs:
		if k != "n": dl += "  %s %.2f" % [k, decs[k] / dn]
	print(dl)
	var all3 := 0.0
	for k in acc3: all3 += acc3[k] if k != "~1초" else 0.0
	line = "맞닿고 3초 안 피해(표적 최대 병력 대비 %.0f%%):" % (100.0 * all3 / maxf(1.0, tot))
	for k in acc3: line += "  %s %.0f%%" % [k, 100.0 * acc3[k] / maxf(1.0, tot)]
	print(line)
	get_tree().quit(0)


func _side(s: Dictionary, form: String) -> Dictionary:
	var ids := []
	for c in s.cards:
		var key := JSON.stringify([str(c[0]), int(c[1]), str(c[2])])
		if not idx.has(key):
			return {}
		ids.append(idx[key])
	var items: Array = s.get("items", [])
	if form != "orig":
		var slots: Array = DB.FORM[form].slots
		var keep := []
		keep.resize(slots.size())
		var cav := ids.filter(func(k): return DB.C[k].tag == "기병")
		cav.sort_custom(func(a, b): return DB.C[a].tier > DB.C[b].tier)
		for i in slots.size():
			if slots[i].line == "선봉" and not cav.is_empty():
				keep[i] = cav.pop_front()
		var rest := ids.duplicate()
		for k in keep:
			if k != null: rest.erase(k)
		var cards := DB.auto_place(rest, form, keep)
		var equip := []
		equip.resize(cards.size())
		for i in cards.size():
			equip[i] = _items(items, ids.find(cards[i])) if cards[i] != null else null
		return {"cards": cards, "equip": equip, "form": form, "morale": float(s.morale), "tac": str(s.tac)}
	var f0: String = str(s.form) if DB.FORM.has(str(s.form)) else "eorin"
	var slots: Array = DB.FORM[f0].slots
	var lines: Array = s.get("lines", [])
	var cards := []
	cards.resize(slots.size())
	var equip := []
	equip.resize(slots.size())
	var ok := lines.size() == ids.size()
	if ok:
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
		cards = DB.auto_place(ids, f0)
		for i in cards.size():
			equip[i] = _items(items, ids.find(cards[i])) if cards[i] != null else null
	return {"cards": cards, "equip": equip, "form": f0, "morale": float(s.morale), "tac": str(s.tac)}


func _items(items: Array, i: int):
	if i < 0 or i >= items.size():
		return null
	var out := []
	for nm in items[i]:
		if DB.ITEM_BY_NAME.has(str(nm)):
			out.append(DB.ITEM_BY_NAME[str(nm)])
	return out if not out.is_empty() else null
