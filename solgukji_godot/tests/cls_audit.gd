extends Node
const Share := preload("res://scripts/lab/lab_share.gd")
const Kit := preload("res://scripts/kit.gd")
## 11/28 병종 상성 제거 점검 (docs/상성_제거_1128.md) —— 측정 전용
##   godot --headless --path . res://tests/cls_audit.tscn -- --mode=dump|duel|real|pair [--old]
##   --mode=dump  : 등급 5 이상 카드 (id · 이름 · 등급 · 병종 · 원본 공 · 방 · 책 · 책방)
##   --mode=duel  : --a=id,id --b=id,id --seeds=20 —— 실험실과 같은 길(Share.battle)로 A 승률 · 길이 · 양쪽 준 피해
##   --mode=lab   : 실험실 3대결 (장비 대 조운 · 신화 황충 대 전위+조인 · 노장 황충 대 전위+조인)
##   --mode=real  : --in=real_battles.json --seeds=4 —— 기록 덱 그대로(양쪽 뒤집어) 기록 쪽 승률 · 길이 · 피해 비
##   --mode=pair  : --tiers=5,7 --n=6 —— 같은 등급 1:1 병종 쌍마다 무작위 카드 n 쌍 × 자리 2 · 피해 비 5배 넘는 판 수
##   --old        : 작업 전 규칙 흉내 (병종 상성표 켬 · 맞붙음 옛 값 · 합성 배율 상한 끔 · 상성 특기 끔)
##   --probe      : 타격마다 「상대 병종 · 자리 배율」 합성값 분포 (Battle.mu_probe)
##   --mode=fold  : --n=12 --groups=3,4,5,6,7,8,kiin —— 같은 등급 무작위 9장 덱끼리, 병종 배율을 끈 판에서 옛 배율 몫을 센다 (병종:등급 r · x · 공격 배율 k)
##   --fold       : 다른 mode 에서도 같은 몫을 센다 (예: --mode=real --fold)
##   --mode=kitvs : 키트 기술의 상성 필드(vs) —— 카드 · 칸 · 대상 · 값 · 설명
##   (11/28 병종 배율 제거 뒤 작업 전 규칙은 --old --ratio —— --ratio 는 DB 가 읽을 때 병종 배율 · 옛 stat_adjust 를 켠다)
var args := {}
var idx := {}


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("old"):
		_old_rules()
	if args.has("gtr"):      # 11/29 저녁 일반 특기 방식 비교 —— now = 일반 특기 끔(11/29 낮) · A = 전설 이하만 + 상성 특기(11/29 아침) · B = 키트 장수도, 상성 특기 없음 (지금 상수)
		var gm := str(args.gtr)
		DB.general_traits_on = gm != "now"
		preload("res://scripts/kit.gd").kit_general = gm == "B"
		DB.counter_traits_on = gm == "A"
		print("(일반 특기 방식 %s)" % gm)
	if args.has("probe"):
		Battle.mu_probe_on = true
	if args.has("fold") or str(args.get("mode", "")) == "fold":
		Battle.ratio_probe_on = true
	match str(args.get("mode", "lab")):
		"dump": _dump()
		"duel": _duel(Array(str(args.get("a", "")).split(",")), Array(str(args.get("b", "")).split(",")), int(args.get("seeds", "20")), "")
		"lab": _lab()
		"real": _real()
		"pair": _pair()
		"traits": _traits()
		"fold": _fold()
		"kitvs": _kitvs()
	if args.has("probe"):
		_probe_print()
	if Battle.ratio_probe_on:
		_fold_print()
	get_tree().quit(0)


func _old_rules() -> void:
	if not DB.class_ratio_on:
		push_warning("--old 는 명령줄 --ratio 와 함께 줘야 병종 배율 · 옛 능력치 보정(stat_adjust)까지 켠다 (DB 가 읽을 때 정한다)")
	DB.class_counter_on = true
	Battle.tune_over["engage"] = {"pin_atk": 0.6, "pin_taken": 1.4, "rogue_front": 2.5, "rogue_free": 1.3, "horse_bow": 1.4, "horse_low": 1.25, "brace": 0.3, "spear_impact": 2.0, "spear_mirror": 2.0}
	Battle.mu_clamp_on = false
	Battle.engage_on = true
	Battle.counter_trait_on = false
	print("(작업 전 규칙 흉내)")


func _dump() -> void:
	var ks: Array = DB.C.keys()
	ks.sort()
	for k in ks:
		var c = DB.C[k]
		if int(c.tier) < 5 or DB.is_foe(k) or c.kind == "retired":
			continue
		var b: Dictionary = DB._BASE[k]
		print("%s\t%s\t%s\t%d\t%s\t%d/%d/%d/%d\t-> %d/%d" % [k, c.name, c.kind, int(c.tier), c.tag, b.atk, b["def"], b["int"], b.res, c.atk, c["def"]])


## 상성 특기가 붙은 카드 —— 카드 id · 등급 · 병종 · 특기 수치 (DB.passives_of)
func _traits() -> void:
	var ks: Array = DB.C.keys()
	ks.sort()
	for k in ks:
		if DB.is_foe(k) or DB.C[k].kind == "retired": continue
		var ps = DB.passives_of(k)
		if ps == null: continue
		for t in ps.traits:
			if DB.PSV.traits[t.name].get("counter", false):
				var tl := DB.trait_list(k).filter(func(x): return x.name == t.name)
				print("%s	%s	%d	%s	%s	%s	%s" % [k, DB.C[k].name, int(DB.C[k].tier), DB.C[k].tag, t.name, str(t.m), tl[0].mt if not tl.is_empty() else "(목록에 없음)"])


func _find(name_: String, tier: int, tag := "") -> String:
	for k in DB.C:
		var c = DB.C[k]
		if str(c.name) == name_ and int(c.tier) == tier and (tag == "" or c.tag == tag) and c.kind != "retired":
			return k
	push_error("카드 없음 %s %d" % [name_, tier])
	return ""


func _lab() -> void:
	var n := int(args.get("seeds", "20"))
	var jangbi := _find("당양교 장비", 7)
	var zhao := _find("단기구주 조운", 7)
	var hz8 := ""
	var hz7 := ""
	var dw := ""
	var ci := ""
	for k in DB.C:
		var c = DB.C[k]
		if c.kind == "retired" or DB.is_foe(k): continue
		if DB.person(k) == "황충" and int(c.tier) == 8: hz8 = k
		if DB.person(k) == "황충" and int(c.tier) == 7: hz7 = k
		if DB.person(k) == "전위" and DB.is_kiin(k): dw = k
		if DB.person(k) == "조인" and DB.is_kiin(k): ci = k
	_duel([jangbi], [zhao], n, "장비 대 조운")
	_duel([hz8], [dw, ci], n, "신화 황충 대 전위+조인")
	_duel([hz7], [dw, ci], n, "불멸 황충 대 전위+조인")


func _duel(a_deck: Array, b_deck: Array, n: int, title: String) -> Dictionary:
	var st := {"seed": 0, "knobs": {},
		"A": {"deck": a_deck, "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
		"B": {"deck": b_deck, "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}
	var w := 0.0
	var ln := 0.0
	var da := 0.0
	var dbb := 0.0
	for i in n:
		var bt: Dictionary = Share.battle(st, 1000 + i)
		Battle.tr_mul = {"A": 1.0, "B": 1.0}
		Battle.side_trait = {"A": {}, "B": {}}
		var b := RtBattle.new(bt.seed)
		var res := b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
		b.units.clear()
		w += 0.5 if res.get("draw", false) else (1.0 if res.win else 0.0)
		ln += float(res.get("len", 0))
		for u in res.roster:
			var d := float(u.dmg) - float(u.over)
			if u.camp == "A": da += d
			else: dbb += d
	var nm := func(dk): return ", ".join(dk.map(func(k): return "%s(%s %d)" % [DB.C[k].name, DB.C[k].tag, DB.C[k].tier]))
	print("[%s] %s 대 %s —— A 승 %.0f%% · 길이 %.1f초 · 준 피해 A %d / B %d (비 %.2f)" % [title, nm.call(a_deck), nm.call(b_deck), 100.0 * w / n, ln / n, da / n, dbb / n, da / maxf(1.0, dbb)])
	return {"w": w / n, "len": ln / n, "da": da / n, "db": dbb / n}


## 같은 등급 1:1 —— 병종 쌍마다 무작위 카드 n 쌍 (자리 바꿔 두 번). 피해 비 = 행 병종이 준 피해 / 받은 피해
const TAGS := ["창병", "기병", "궁병", "도적", "책사", "모사", "유생"]
func _pair() -> void:
	var n := int(args.get("n", "6"))
	for ts in str(args.get("tiers", "5,7")).split(","):
		var t := int(ts)
		var pool := {}
		for k in DB.C:
			var c = DB.C[k]
			if int(c.tier) != t or DB.is_foe(k) or c.kind == "retired" or DB.is_kiin(k): continue
			if not pool.has(c.tag): pool[c.tag] = []
			pool[c.tag].append(k)
		for tg in pool: pool[tg].sort()
		var r := RandomNumberGenerator.new()
		r.seed = 4242 + t
		print("\n── 등급 %d 1:1 (행 병종 승률%% · 피해 비) —— 카드 수 %s" % [t, str(TAGS.map(func(x): return pool.get(x, []).size()))])
		print("        " + "  ".join(TAGS.map(func(x): return "%-10s" % x)))
		var extreme := 0
		var total := 0
		var worst := []
		var lens := {"창병 낀 쌍": [0.0, 0], "창병 없는 쌍": [0.0, 0]}      # 11/28 창병 손보기 —— 1:1 전투 길이 (창병 낀 쌍 대 나머지)
		for ra in TAGS:
			var row := "%-6s" % ra
			for cb in TAGS:
				if not pool.has(ra) or not pool.has(cb):
					row += "  %-10s" % "-"
					continue
				var w := 0.0
				var da := 0.0
				var dd := 0.0
				var m := 0
				for i in n:
					var ka: String = pool[ra][r.randi() % pool[ra].size()]
					var kb: String = pool[cb][r.randi() % pool[cb].size()]
					for flip in [false, true]:
						var st := {"seed": 0, "knobs": {},
							"A": {"deck": [kb] if flip else [ka], "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
							"B": {"deck": [ka] if flip else [kb], "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}
						var bt: Dictionary = Share.battle(st, 2000 + i * 3 + (1 if flip else 0))
						Battle.tr_mul = {"A": 1.0, "B": 1.0}
						Battle.side_trait = {"A": {}, "B": {}}
						var b := RtBattle.new(bt.seed)
						var res := b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
						b.units.clear()
						var me := "B" if flip else "A"
						var x := 0.0
						var y := 0.0
						for u in res.roster:
							var d := float(u.dmg) - float(u.over)
							if u.camp == me: x += d
							else: y += d
						var won: bool = bool(res.win) != flip and not res.get("draw", false)
						w += 0.5 if res.get("draw", false) else (1.0 if won else 0.0)
						da += x
						dd += y
						m += 1
						var lk := "창병 낀 쌍" if ra == "창병" or cb == "창병" else "창병 없는 쌍"
						lens[lk][0] += float(res.get("len", 0))
						lens[lk][1] += 1
						if ra != cb or not flip:
							total += 1
							var ratio := maxf(x, y) / maxf(1.0, minf(x, y))
							if ratio > 5.0:
								extreme += 1
								worst.append("%s(%s) %d : %s(%s) %d" % [DB.C[ka].name, ra, x, DB.C[kb].name, cb, y])
				row += "  %3.0f%% %5.2f" % [100.0 * w / m, da / maxf(1.0, dd)]
			print(row)
		print("피해 5배 넘는 판 %d / %d" % [extreme, total])
		print("평균 길이 —— " + " · ".join(lens.keys().map(func(x): return "%s %.1f초 (%d판)" % [x, lens[x][0] / maxf(1, lens[x][1]), lens[x][1]])))
		for s in worst.slice(0, 8): print("   " + s)


## 실제 대전 기록 (tools/scripts/real_battles.py 출력) —— 덱 · 진형 · 장비 · 군략 그대로, 씨앗 여러 개 × 양쪽 뒤집기
func _real() -> void:
	for k in DB.C:
		if DB.is_foe(k): continue
		var c: Dictionary = DB.C[k]
		var key := JSON.stringify([c.name, int(c.tier), c.tag])
		if not idx.has(key) or DB.C[idx[key]].kind == "retired":
			idx[key] = k
	var rows: Array = JSON.parse_string(FileAccess.get_file_as_string(str(args.get("in", ""))))
	var ns := int(args.get("seeds", "4"))
	var w := 0.0
	var ln := 0.0
	var n := 0
	var ext := 0
	var line := ""
	var agree := 0
	var agree_n := 0
	for bi in rows.size():
		var b: Dictionary = rows[bi]
		var me := _side(b.me)
		var foe := _side(b.foe)
		if me.is_empty() or foe.is_empty(): continue
		var plan := {}
		if not (b.me_plan as Array).is_empty() or not (b.foe_plan as Array).is_empty():
			plan = {"A": {"p": b.me_plan, "own": b.me_own, "perm": []}, "B": {"p": b.foe_plan, "own": [], "perm": []}}
		var bw := 0.0
		var bn := 0
		for si in ns:
			for flip in [false, true]:
				var sd := int(b.seed) + si * 7919
				var bt := RtBattle.new(sd)
				var A: Dictionary = foe if flip else me
				var B: Dictionary = me if flip else foe
				var pol := {"A": Run.side_pol({"tac": A.tac}), "B": Run.side_pol({"tac": B.tac})}
				if not plan.is_empty():
					pol["plan"] = {"A": plan.B, "B": plan.A} if flip else plan
				var r := bt.run(A.cards, A.form, A.morale, A.equip, B.cards, B.form, B.morale, B.equip, "", "", [], pol)
				bt.units.clear()
				var mine := "B" if flip else "A"
				var x := 0.0
				var y := 0.0
				for u in r.roster:
					var d := float(u.dmg) - float(u.over)
					if u.camp == mine: x += d
					else: y += d
				var won: float = 0.5 if r.get("draw", false) else (1.0 if bool(r.win) != flip else 0.0)
				bw += won
				bn += 1
				ln += float(r.get("len", 0))
				if maxf(x, y) / maxf(1.0, minf(x, y)) > 5.0: ext += 1
		w += bw
		n += bn
		line += "%d" % roundi(9.0 * bw / bn)
		agree_n += 1
		if (bw / bn > 0.5) == bool(b.win): agree += 1
	print("[실제 대전 %d판 × 씨앗 %d × 뒤집기 2] 기록 쪽 승률 %.1f%% · 길이 %.1f초 · 피해 5배 넘는 판 %d/%d · 기록 승패와 같은 판 %d/%d" % [agree_n, ns, 100.0 * w / maxf(1, n), ln / maxf(1, n), ext, n, agree, agree_n])
	print("   판마다 기록 쪽 승률(0~9): " + line)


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


## 11/28 병종 배율 녹이기 (docs/병종배율_제거_1128.md) —— 같은 등급 무작위 9장 덱끼리 (--n=판 수, 자리 바꿔 두 번). 기인은 기인 + 전설 섞음
##   배율을 끈 판에서 Battle.ratio_probe 가 「켜져 있었다면 곱해졌을 옛 배율」을 피해 무게로 센다 → _fold_print
func _fold() -> void:
	var n := int(args.get("n", "12"))
	for g in str(args.get("groups", "3,4,5,6,7,8,kiin")).split(","):
		var pool := []
		for k in DB.C:
			var c = DB.C[k]
			if DB.is_foe(k) or c.kind == "retired": continue
			if g == "kiin":
				if DB.is_kiin(k): pool.append(k)
			elif int(c.tier) == int(g) and not DB.is_kiin(k):
				pool.append(k)
		pool.sort()
		if pool.size() < 4: continue
		var r := RandomNumberGenerator.new()
		r.seed = 777 + (99 if g == "kiin" else int(g))
		for i in n:
			var da := []
			var dbk := []
			for j in 9:
				da.append(pool[r.randi() % pool.size()])
				dbk.append(pool[r.randi() % pool.size()])
			for flip in [false, true]:
				var st := {"seed": 0, "knobs": {},
					"A": {"deck": dbk if flip else da, "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
					"B": {"deck": da if flip else dbk, "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}
				var bt: Dictionary = Share.battle(st, 3000 + i * 2 + (1 if flip else 0))
				Battle.tr_mul = {"A": 1.0, "B": 1.0}
				Battle.side_trait = {"A": {}, "B": {}}
				var b := RtBattle.new(bt.seed)
				b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
				b.units.clear()


## 옛 배율 r (피해 무게 평균) · 상대 방어/내 공격 x · 같은 실효 피해가 되는 공격 배율 k (피해 A·A/(A+D) 에서 k²(1+x) = r(k+x))
func _fold_print() -> void:
	var p: Dictionary = Battle.ratio_probe
	var ks := p.keys()
	ks.sort()
	print("\n── 병종 배율 녹이기 (병종:등급 · 피해 몫 · 옛 배율 r · 방어/공격 x · 공격 배율 k)")
	for key in ks:
		var v: Array = p[key]
		if float(v[0]) <= 0.0: continue
		var rr := float(v[1]) / float(v[0])
		var x := float(v[2]) / float(v[0])
		var k := (rr + sqrt(rr * rr + 4.0 * (1.0 + x) * rr * x)) / (2.0 * (1.0 + x))
		print("FOLD\t%s\t%d\t%.4f\t%.4f\t%.4f" % [key, int(v[0]), rr, x, k])


## 11/28 상성 기술 (kit.json 칸의 vs) —— 키트 장수의 칸 · 대상 · 값 · 설명이 실제 skills_of 사본에 들어갔는지
func _kitvs() -> void:
	var ks: Array = DB.C.keys()
	ks.sort()
	for k in ks:
		if not Kit.on(k): continue
		for sk in Kit.skills_of(k):
			if sk.has("vs"):
				print("VS\t%s\t%s\t%d\t%s\t%s\t%s\t%s" % [k, DB.C[k].name, int(DB.C[k].tier), DB.C[k].tag, sk.slot, JSON.stringify(sk.vs), str(Kit.cell(k, sk.slot).get("d", ""))])
		for sl in ["r", "p"]:      # 11/29 저녁 R · P 칸의 vs (kit_rt.hit_mul —— 고유기 타격 · 그 장수의 모든 타격)
			var cl: Dictionary = Kit.cell(k, sl)
			if cl.get("vs") is Dictionary:
				print("VS\t%s\t%s\t%d\t%s\t%s\t%s\t%s" % [k, DB.C[k].name, int(DB.C[k].tier), DB.C[k].tag, sl, JSON.stringify(cl.vs), str(cl.get("d", ""))])


func _probe_print() -> void:
	var p: Dictionary = Battle.mu_probe
	var tot := 0
	for k in p: tot += int(p[k])
	var ks := p.keys()
	ks.sort()
	print("\n── 타격마다 상대 병종 · 자리 합성 배율 분포 (타격 %d)" % tot)
	for k in ks:
		print("   %s  %5.1f%%" % [str(k), 100.0 * int(p[k]) / maxf(1, tot)])
