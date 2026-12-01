extends Node
const Share := preload("res://scripts/lab/lab_share.gd")
const Kit := preload("res://scripts/kit.gd")
## 11/30 「이게 저런식으로 쳐발릴 정도야?」 —— 실험실 관전(시드 428929) 두 덱을 실험실과 같은 길(Share.battle → RtBattle.run · Run.policy_for)로 여러 시드 (측정 전용)
##   godot --headless --path . res://tests/lab_repro.tscn -- [--seeds=200] [--s0=1] [--one=428929] [--who=여포] [--bord=여포,마초,장료] [--pairs=1 --pn=24]
##   --bord: B 앞 세 기병의 덱 줄 순서(= 선봉 열 1 · 2 · 3) · --pairs: who 가 준 · 받은 피해를 상대별(측면 · 후방 따로) · 표적별 시간 · 첫 맞닿음
## A = 안월진 (감녕 · 여몽 · 주유 · 동탁(강화 W · P) · 손권 · 조조 · 순욱 · 장로 · 전위), B = 봉시진 (여포 · 마초 · 장료 · 화웅 · 황충 · 곽가 · 진궁 · 장비 · 우길). 양쪽 장비 · 사기 100
## 지표: A 승률 · 판 길이(턴) · 남은 병력 % · 장수별 준 피해 몫 · 받은 피해 · 격파 · 여포(--who) 준 피해 내역 (평타 · Q · W · E · 고유기 · 특기 · 반격 · 지속)

## 덱 순서 = 실험실 덱 줄 순서 (같은 등급 · 앞줄 선호끼리는 순서가 자리 열 · 장비를 바꾼다) —— 시드 428929 관전 결과(여포 준 128997 · 받은 13392 · 격파 7 · 13턴)와 ce7e4cd 에서 똑같이 맞는 순서
const DECK_A := [["여몽", 7, "도적"], ["감녕", 7, "도적"], ["주유", 7, "책사"], ["순욱", 7, "유생"], ["장로", 7, "유생"], ["동탁", 8, "기병"], ["손권", 7, "궁병"], ["조조", 7, "모사"], ["전위", 99, "창병"]]
const DECK_B := [["장료", 7, "기병"], ["여포", 7, "기병"], ["마초", 7, "기병"], ["화웅", 6, "기병"], ["황충", 7, "궁병"], ["곽가", 99, "책사"], ["진궁", 8, "모사"], ["장비", 7, "창병"], ["우길", 6, "책사"]]
## --alt=A · B · AB —— 사용자가 적어 준 결과표 순서 (같은 묶음 안 순서만 다르다 → 자리 열 · 장비가 바뀐다)
const ALT_A := [["감녕", 7, "도적"], ["여몽", 7, "도적"], ["주유", 7, "책사"], ["동탁", 8, "기병"], ["손권", 7, "궁병"], ["조조", 7, "모사"], ["순욱", 7, "유생"], ["장로", 7, "유생"], ["전위", 99, "창병"]]
const ALT_B := [["여포", 7, "기병"], ["마초", 7, "기병"], ["장료", 7, "기병"], ["화웅", 6, "기병"], ["황충", 7, "궁병"], ["곽가", 99, "책사"], ["진궁", 8, "모사"], ["장비", 7, "창병"], ["우길", 6, "책사"]]


class RLab extends RtBattle:
	var src := {}           # 장수 key -> {원인: 피해}
	var slot_of := {}       # 장수 key -> 지금 쓰는 기술 칸
	var minor_on := false

	func _init(s: int) -> void:
		super(s)

	func _sk_cast(u: Unit, j: int, sk: Dictionary, foes: Array, allies: Array, extra := {}) -> Array:
		slot_of[u.key] = str(sk.get("slot", ""))      # 키트 resolve 가 _sk_cast 뒤에 타격하므로 되돌리지 않는다 (_sk_on · in_skill 일 때만 읽는다)
		return super._sk_cast(u, j, sk, foes, allies, extra)

	func _do_minor(u: Unit, t: Unit, m: Dictionary, mk: String, foes: Array, allies: Array) -> void:
		var prev := minor_on
		minor_on = true
		super._do_minor(u, t, m, mk, foes, allies)
		minor_on = prev

	func _why(a: Unit) -> String:
		if _in_ult:
			return "고유기" if _ult_by == a else "고유기(남)"
		if a.countering:
			return "반격"
		if minor_on:
			return "특기"
		if (_sk_on or a.in_skill) and str(slot_of.get(a.key, "")) != "":
			return str(slot_of[a.key]).to_upper()
		if _sk_on or a.in_skill:
			return "기술"
		return "평타"

	func _book(a: Unit, before: float) -> void:
		var d: float = a.dmg - before
		if d == 0.0:
			return
		if not src.has(a.key):
			src[a.key] = {}
		var k := _why(a)
		src[a.key][k] = float(src[a.key].get(k, 0.0)) + d

	var who := ""
	var tl := {}            # who 의 표적별 시간 (맞닿음 / 아님)
	var first := ""
	func _record() -> void:
		super._record()
		for u in units:
			if u.alive and DB.person(u.c.id) == who and u.tgt != null and u.tgt.alive:
				var tc := _gap(u, u.tgt) <= TOUCH + 3.0
				var k := "%s%s" % [DB.person(u.tgt.c.id), "(붙음)" if tc else ""]
				tl[k] = float(tl.get(k, 0.0)) + TRACK_EVERY
				if tc and first == "":
					first = "%s@%.1f" % [DB.person(u.tgt.c.id), _tm]
	var pair := {}          # "공격자>맞은 쪽" -> 피해
	var dirn := {}          # "공격자>맞은 쪽" 방향 -> 피해 (측면 · 후방)
	func _pair(a: Unit, d: Unit, before: float, dr := "") -> void:
		var x: float = a.dmg - before
		if x == 0.0:
			return
		var k := "%s>%s" % [DB.person(a.c.id), DB.person(d.c.id)]
		pair[k] = float(pair.get(k, 0.0)) + x
		if dr != "":
			dirn[k + dr] = float(dirn.get(k + dr, 0.0)) + x

	func phys_hit(a: Unit, d: Unit, mult: float, no_counter := false, pierce := 0.0) -> void:
		var b0: float = a.dmg
		var dr := ""
		var v := (a.pos - d.pos)
		if v.length() > 0.1 and not _in_ult:
			var ang := absf(d.fwd.angle_to(v))
			dr = "(후방)" if ang > PI * 2.0 / 3.0 else ("(측면)" if ang > PI / 3.0 else "")
		super.phys_hit(a, d, mult, no_counter, pierce)
		_book(a, b0)
		_pair(a, d, b0, dr)

	func int_hit(a: Unit, d: Unit, mult: float, spread: int) -> void:
		var b0: float = a.dmg
		super.int_hit(a, d, mult, spread)
		_book(a, b0)
		_pair(a, d, b0)


var args := {}


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("kitall"):      # 실험실 「불멸 · 초월 · 기인도 강화 칸 열기」
		Kit.immortal = true
		Kit.trans = true
		Kit.kiin = true
		Kit.up_any = true
	var spa: Array = (DECK_A if str(args.get("alt", "")).find("A") < 0 else ALT_A).duplicate(true)
	var spb: Array = (DECK_B if str(args.get("alt", "")).find("B") < 0 else ALT_B).duplicate(true)
	if args.has("bord"):      # --bord=여포,마초,장료 —— B 앞 세 기병(같은 묶음)의 덱 줄 순서만 바꾼다 (자리 열)
		var nm: PackedStringArray = str(args.bord).split(",")
		var head := []
		for x in nm:
			for e in spb:
				if e[0] == x:
					head.append(e)
		for e in head:
			spb.erase(e)
		spb = head + spb
	if args.has("ctl"):      # 12/1 대조 덱 —— B 기병 넷을 같은 등급 근접 다른 병종으로 (같은 자리 · 진형 · 장비) : '기병이어서 생기는 차'
		var ctl := [["관우", 7, "창병"], ["위연", 7, "도적"], ["허저", 7, "창병"], ["능통", 6, "도적"]]
		var ci := 0
		for i in spb.size():
			if spb[i][2] == "기병" and ci < ctl.size():
				spb[i] = ctl[ci]
				ci += 1
	var da := _ids(spa)
	var db := _ids(spb)
	if da.is_empty() or db.is_empty():
		get_tree().quit(1)
		return
	var dz := ""
	for k in da:
		if DB.person(k) == "동탁":
			dz = k
	var st := {"seed": 0, "knobs": {}, "kit_all": args.has("kitall"),
		"A": {"deck": da, "form": "anwol", "morale": 100, "equip": true, "kit": {dz: ["w", "p"]}},
		"B": {"deck": db, "form": "bongsi", "morale": 100, "equip": true, "kit": {}}}
	if args.has("perm"):      # 덱 순서(같은 등급 · 병종끼리)가 자리 · 장비를 바꾼다 —— 한 시드로 순서를 모두 돌려 본다
		_perm(st, da, db, int(args.get("one", "428929")))
		get_tree().quit(0)
		return
	var who := str(args.get("who", "여포"))
	var seeds := []
	if args.has("one"):
		seeds = [int(args.one)]
	else:
		var s0 := int(args.get("s0", "1"))
		for i in int(args.get("seeds", "200")):
			seeds.append(s0 + i)
	var acc := {"n": 0, "w": 0.0, "turns": 0.0, "la": 0.0, "lb": 0.0, "dmg": {}, "taken": {}, "kills": {}, "src": {}, "side_dmg": {"A": 0.0, "B": 0.0}}
	var name_of := {}
	var lens := []
	for sd in seeds:
		var bt: Dictionary = Share.battle(st, sd)
		Battle.tr_mul = {"A": 1.0, "B": 1.0}
		Battle.side_trait = {"A": {}, "B": {}}
		var b := RLab.new(bt.seed)
		b.who = str(args.get("who", "여포"))
		var res: Dictionary = b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
		acc.n += 1
		if not acc.has("pair"):
			acc["pair"] = {}
		for k in b.tl:
			acc.pair["시간 " + k] = float(acc.pair.get("시간 " + k, 0.0)) + b.tl[k]
		acc.pair["첫 " + b.first.split("@")[0]] = float(acc.pair.get("첫 " + b.first.split("@")[0], 0.0)) + 1.0
		for k in b.pair:
			acc.pair[k] = float(acc.pair.get(k, 0.0)) + b.pair[k]
		for k in b.dirn:
			acc.pair[k] = float(acc.pair.get(k, 0.0)) + b.dirn[k]
		acc.w += 0.5 if bool(res.get("draw", false)) else (1.0 if bool(res.win) else 0.0)
		acc.turns += float(res.get("turns", 0))
		lens.append(float(res.get("turns", 0)))
		var mx := {"A": 0.0, "B": 0.0}
		var lf := {"A": 0.0, "B": 0.0}
		for u in res.get("roster", []):
			mx[u.camp] += float(u.max)
			lf[u.camp] += maxf(0.0, float(u.left))
		acc.la += lf.A / maxf(1.0, mx.A)
		acc.lb += lf.B / maxf(1.0, mx.B)
		for u in b.units:
			var key := "%s:%s" % [u.camp, DB.C[u.c.id].name]
			name_of[key] = "%s %s(%s)" % [u.camp, DB.person(u.c.id), u.c.tag]
			acc.dmg[key] = float(acc.dmg.get(key, 0.0)) + u.dmg
			acc.taken[key] = float(acc.taken.get(key, 0.0)) + u.taken
			acc.kills[key] = float(acc.kills.get(key, 0.0)) + float(u.kills)
			acc.side_dmg[u.camp] += u.dmg
			if DB.person(u.c.id) == who:
				var s: Dictionary = b.src.get(u.key, {}).duplicate()
				s["지속"] = float(s.get("지속", 0.0)) + u.dot
				for k in s:
					acc.src[k] = float(acc.src.get(k, 0.0)) + float(s[k])
		if args.has("one"):
			for u in res.get("roster", []):
				print("    ", u.camp, " ", u.name, " ", u.tag, " ", u.line, " 칸 ", u.get("slot", "?"), " 장비 ", u.get("item", ""), "/", u.get("item2", ""), " 준 ", roundi(u.dmg), " 받은 ", roundi(u.get("taken", 0)), " 격파 ", u.kills)
			print("시드 %d · %s · %.2f턴 · 남은 %.0f%% : %.0f%%" % [sd, "A 승" if res.win else ("무" if res.get("draw", false) else "B 승"), float(res.get("turns", 0)), 100.0 * lf.A / mx.A, 100.0 * lf.B / mx.B])
		b.units.clear()
	var n := maxf(1.0, acc.n)
	lens.sort()
	print("== 판 %d · A(안월) 승률 %.1f%% · 길이 평균 %.2f턴 (중앙 %.2f) · 남은 병력 A %.0f%% · B %.0f%% · 준 피해 A %.0f · B %.0f (판당)" % [acc.n, 100.0 * acc.w / n, acc.turns / n, lens[lens.size() / 2],
		100.0 * acc.la / n, 100.0 * acc.lb / n, acc.side_dmg.A / n, acc.side_dmg.B / n])
	var keys: Array = acc.dmg.keys()
	keys.sort_custom(func(x, y): return acc.dmg[x] > acc.dmg[y])
	for key in keys:
		var cp := str(key).substr(0, 1)
		print("  %-14s 준 %7.0f (%4.1f%%) · 받은 %7.0f · 격파 %.2f" % [name_of[key], acc.dmg[key] / n, 100.0 * acc.dmg[key] / maxf(1.0, acc.side_dmg[cp]), acc.taken[key] / n, acc.kills[key] / n])
	var tot := 0.0
	for k in acc.src:
		tot += float(acc.src[k])
	var sk: Array = acc.src.keys()
	sk.sort_custom(func(x, y): return acc.src[x] > acc.src[y])
	var parts := []
	for k in sk:
		parts.append("%s %.0f%%" % [k, 100.0 * acc.src[k] / maxf(1.0, tot)])
	print("  %s 준 피해 내역: %s" % [who, " · ".join(parts)])
	if args.has("pairs"):
		var pk: Array = acc.get("pair", {}).keys().filter(func(k): return str(k).find(who) >= 0 or str(k).begins_with("시간") or str(k).begins_with("첫") or str(args.pairs) == "all")
		pk.sort_custom(func(x, y): return acc.pair[x] > acc.pair[y])
		for k in pk.slice(0, int(args.get("pn", "24"))):
			print("    %s %.2f" % [k, acc.pair[k] / n])
	get_tree().quit(0)


func _ids(spec: Array) -> Array:
	var out := []
	for e in spec:
		var hit := []
		for k in DB.C:
			var c: Dictionary = DB.C[k]
			if c.kind == "retired" or DB.person(k) != e[0]:
				continue
			var ok: bool = DB.is_kiin(k) if int(e[1]) == 99 else (int(c.tier) == int(e[1]) and not DB.is_kiin(k))
			if ok and c.tag == e[2] and not DB.is_foe(k):
				hit.append(k)
		if hit.size() != 1:
			print("카드를 못 찾음 / 여럿: ", e, " ", hit)
			return []
		out.append(hit[0])
		if args.has("list"):
			print(hit[0], "\t", DB.C[hit[0]].name, "\t", DB.C[hit[0]].tag, "\t", DB.C[hit[0]].tier)
	return out


func _perms(a: Array) -> Array:
	if a.size() <= 1:
		return [a.duplicate()]
	var out := []
	for i in a.size():
		var rest := a.duplicate()
		var x = rest.pop_at(i)
		for p in _perms(rest):
			out.append([x] + p)
	return out


## 자동 배치는 (등급, 앞줄 선호)로 줄 세운다 —— 같은 묶음 안의 덱 순서만 결과를 바꾼다. 묶음마다 순열의 곱
func _orders(deck: Array) -> Array:
	var groups := {}
	for k in deck:
		var g := "%d:%s" % [int(DB.C[k].tier), str(DB.D.FRONT_WANT[DB.C[k].tag])]
		if not groups.has(g):
			groups[g] = []
		groups[g].append(k)
	var out := [[]]
	for g in groups:
		var nxt := []
		for pre in out:
			for p in _perms(groups[g]):
				nxt.append(pre + p)
		out = nxt
	return out


func _perm(st: Dictionary, da: Array, db: Array, sd: int) -> void:
	var oa := _orders(da)
	var ob := _orders(db)
	print("순서 A %d · B %d" % [oa.size(), ob.size()])
	var seen := {}
	for x in oa:
		for y in ob:
			st.A.deck = x
			st.B.deck = y
			var bt: Dictionary = Share.battle(st, sd)
			var sig := str(bt.a.cards) + str(bt.a.equip) + str(bt.b.cards) + str(bt.b.equip)
			if seen.has(sig):
				continue
			seen[sig] = true
			var res: Dictionary = Run.simulate(bt, [], Run.policy_for(bt))
			var ly := 0
			var lt := 0
			var lk := 0
			for u in res.roster:
				if str(u.name).ends_with("여포"):
					ly = roundi(u.dmg)
					lt = roundi(u.get("taken", 0))
					lk = int(u.kills)
			print("배치 %d · %.0f턴 · %s · 여포 준 %d 받은 %d 격파 %d · A %s · B %s" % [seen.size(), float(res.turns), "A 승" if res.win else "B 승", ly, lt, lk, str(x), str(y)])
