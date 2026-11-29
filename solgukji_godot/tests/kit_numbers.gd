extends Node
## 11/29 키트 칸 설명의 수치 (scripts/kit_num.gd · UI.kit_text) —— 화면 글의 수치가 엔진이 실제로 쓰는 한 번 타격 배율과 같은가
## 실행: godot --headless --path . res://tests/kit_numbers.tscn [-- --dump (신화 21명 Q~P 글을 모두 찍는다)]
##  1) 글 —— 키트 장수 모든 칸의 수치 줄이 만들어진다(스크립트 오류 없이) · 피해가 있는 q · w · e · r 칸은 「공격력의 N%」 · 사람 글(d0)은 그대로 앞에
##  2) 기술 —— 고른 칸을 실제 전투(RtBattle)에서 쓰게 해 장수의 첫 타격 배율(phys_hit · int_hit 에 넘긴 값)을 잡아 화면 값과 비교 (책략 범위 ×aoe 도)
##  3) 고유기 —— 첫 타격 배율 × 판의 turn_mul = 화면 값 (등급 보정 · 한 방 상한)
##  4) 강화 —— fx 피해 배율(연환 돌격 chain_hit)을 엔진이 그대로 쓴다 · 상성 vs 몫
const Kit := preload("res://scripts/kit.gd")
const KitNum := preload("res://scripts/kit_num.gd")

var fails := 0


class Probe extends RtBattle:
	var who = null
	var rec := []
	var _nest := false

	func phys_hit(a: Unit, d: Unit, mult: float, no_counter := false, pierce := 0.0) -> void:
		if a == who and not _nest:
			rec.append({"k": "phys", "m": mult, "n": 1, "ult": _in_ult, "tm": turn_mul})
		super(a, d, mult, no_counter, pierce)

	func int_hit(a: Unit, d: Unit, mult: float, spread: int) -> void:
		var top: bool = a == who and not _nest
		if top:
			rec.append({"k": "int", "m": mult, "n": spread, "ult": _in_ult, "tm": turn_mul})
			_nest = true
		super(a, d, mult, spread)
		if top:
			_nest = false


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	print("%s · %s" % ["통과" if cond else "실패", what])


func _ready() -> void:
	PlayLog.enabled = false
	get_tree().create_timer(600.0).timeout.connect(func(): get_tree().quit(1))
	var dump := OS.get_cmdline_user_args().has("--dump")
	var myths: Array = DB.C.keys().filter(func(k): return Kit.on(k) and int(DB.C[k].tier) >= 8)
	myths.sort()
	_check_text(myths, dump)
	for kc in [["c177", "q"], ["c177", "w"], ["c177", "e"], ["c187", "q"], ["c187", "w"], ["c187", "e"], ["c190", "e"], ["c182", "q"], ["L51", "e"], ["c183", "q"]]:
		_check_skill(myths, kc[0], kc[1])
	for k in ["c177", "c187", "c182"]:
		_check_ult(myths, k)
	_check_up(myths)
	print("키트 수치 점검 —— 실패 %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


# ───────── 1) 글 ─────────

func _check_text(myths: Array, dump: bool) -> void:
	var all: Array = DB.C.keys().filter(func(k): return Kit.on(k))
	all.sort()
	var bad := []
	var n := 0
	for k in all:
		for slot in Kit.SLOTS:
			var tx := UI.kit_text(k, slot)
			if tx.is_empty():
				continue
			n += 1
			if not str(tx.d).begins_with(KitNum.strip_vs(str(tx.d0))):
				bad.append("%s.%s 사람 글이 앞에 없다" % [k, slot])
			var hits: bool = (slot in ["q", "w", "e"] and KitNum.sk_mult(k, slot) > 0.0) or (slot == "r" and KitNum.ult_mult(k) > 0.0)
			if hits and not str(tx.num).contains("공격력의 "):
				bad.append("%s.%s 피해인데 「공격력의」 없음: %s" % [k, slot, tx.num])
			if dump and myths.has(k):
				print("%s %s %s [%s] %s\n    강화 %s —— %s" % [DB.C[k].name, k, Kit.SLOT_N[slot], tx.name, tx.d, tx.up_n, tx.up_d])
	ok(n > 400 and bad.is_empty(), "키트 칸 %d개 —— 수치 줄 · 피해 칸은 공격력의 N%% · 사람 글이 앞 %s" % [n, str(bad.slice(0, 6))])
	var g := UI.kit_text("c177", "w")
	ok(str(g.num).begins_with("공격력의 ") and str(g.d).begins_with("3부대를 크게 휩쓴다" + KitNum.SEP), "관우 W —— 「3부대를 크게 휩쓴다 —— 공격력의 N%% 피해 …」 (대상은 설명에 있어 뺀다) (%s)" % g.d)
	ok(str(g.up_d).contains("둔화 −30%"), "관우 W 강화 —— fx 둔화 몫이 글에 (%s)" % g.up_d)
	var p := UI.kit_text("c177", "p")
	ok(str(p.num) != "", "관우 P —— 고유 특기 수치 (%s)" % p.num)
	var v := UI.kit_text("c182", "q")
	ok(str(v.num).contains("궁병에게 +60%") and not str(v.d).contains("궁병에게 피해 +60%"), "상성 —— 「궁병에게 +60%%」 한 번만 (%s)" % v.d)
	var r := UI.kit_text("c177", "r")
	ok(str(r.num).contains("부대당 최대 %s" % KitNum.pct(KitNum.ult_cap("c177"))), "관우 R —— 한 방 상한 (%s)" % r.num)


# ───────── 전투 ─────────

func _battle(myths: Array, k: String) -> Probe:
	var a := [k]
	var seen := {DB.person(k): true}
	for x in myths:
		if a.size() >= 9:
			break
		if not seen.has(DB.person(x)):
			seen[DB.person(x)] = true
			a.append(x)
	var b := []
	var seen_b := {}
	for i in range(myths.size() - 1, -1, -1):
		var x: String = myths[i]
		if b.size() >= 9:
			break
		if not seen_b.has(DB.person(x)):
			seen_b[DB.person(x)] = true
			b.append(x)
	var bt := Probe.new(11)
	bt._setup(DB.auto_place(a, "eorin"), "eorin", 100, null, DB.auto_place(b, "eorin"), "eorin", 100, null, "", "", [], {"A": "smart", "B": "smart"})
	for ii in bt.units.size():      # run() 이 _setup 뒤에 하는 준비 (키트 실행부)
		bt._idx[bt.units[ii]] = ii
	bt._kt = load("res://scripts/kit_rt.gd").make(bt)
	if bt._kt != null:
		bt._kt.setup()
	for u in bt.units:
		if u.camp == "A" and str(u.c.id) == k:
			bt.who = u
	# 적을 모두 장수 바로 앞에 —— 근접 · 붙은 적 · 범위 기술이 모두 닿게
	var i := 0
	for o in bt.units:
		if o.camp == "B":
			o.pos = bt.who.pos + Vector2(20.0 + 6.0 * i, 3.0 * (i % 3 - 1))
			i += 1
	return bt


func _sides(bt: Probe) -> Array:
	var u = bt.who
	return [bt.units.filter(func(o): return o.camp != u.camp), bt.units.filter(func(o): return o.camp == u.camp)]


func _check_skill(myths: Array, k: String, slot: String) -> void:
	var nm := "%s %s" % [DB.C[k].name, Kit.SLOT_N[slot]]
	var j: int = ["q", "w", "e"].find(slot)
	var shown := KitNum.sk_mult(k, slot)
	var tx := UI.kit_text(k, slot)
	var bt := _battle(myths, k)
	if bt.who == null:
		ok(false, "%s —— 판에 장수가 없다" % nm)
		return
	var sd := _sides(bt)
	bt._kt.fire(bt.who, j, sd[0], sd[1])
	var sk: Dictionary = bt.who.c.sks[j]
	if shown <= 0.0:
		ok(bt.rec.is_empty() or str(sk.eff.get("act", "")) == "discord", "%s —— 피해 없는 기술 · 엔진도 장수가 치지 않는다 (%s)" % [nm, tx.num])
		bt.units.clear()
		return
	if bt.rec.is_empty():
		ok(false, "%s —— 엔진 타격을 잡지 못했다 (적이 닿지 않음?)" % nm)
		bt.units.clear()
		return
	var h: Dictionary = bt.rec[0]
	var want_int := KitNum.sk_is_int(k, sk)
	var same := is_equal_approx(float(h.m), shown) and (str(h.k) == "int") == want_int
	var text_ok := str(tx.num).contains("공격력의 %s" % KitNum.pct(shown))
	if str(h.k) == "int" and int(h.n) >= 3:      # 책략 범위 —— 엔진은 ×aoe, 화면은 「3부대 이상 맞으면 각 N%」
		text_ok = text_ok and str(tx.num).contains("각 %s" % KitNum.pct(shown * float(DB.K.aoe)))
	ok(same and text_ok, "%s —— 화면 %s %s · 엔진 %s %s (맞은 %d) · 글 「%s」" % [nm, KitNum.pct(shown), "책략" if want_int else "물리", KitNum.pct(float(h.m)), h.k, int(h.n), tx.num])
	bt.units.clear()


func _check_ult(myths: Array, k: String) -> void:
	var nm := "%s R" % DB.C[k].name
	var bt := _battle(myths, k)
	var sd := _sides(bt)
	var u = bt.who
	bt._do_ult(u, sd[0], sd[1])
	var shown := KitNum.ult_mult(k)
	var cap := Battle.ult_cap_for(int(u.c.tier), bool(u.ult.get("mini", false)), float(u.ult.get("cap_bonus", 0.0)))
	if bt.rec.is_empty():
		ok(shown <= 0.0, "%s —— 타격 없는 고유기 (화면 %s)" % [nm, KitNum.pct(shown)])
		bt.units.clear()
		return
	var h: Dictionary = bt.rec[0]
	var eng := float(h.m) * float(h.tm)      # 고유기 타격은 × 판의 turn_mul (Battle._one)
	ok(bool(h.ult) and absf(eng - shown) < 0.005 and is_equal_approx(cap, KitNum.ult_cap(k)) and str(UI.kit_text(k, "r").num).contains("공격력의 %s" % KitNum.pct(shown)),
		"%s —— 화면 공격력의 %s · 엔진 %.3f × turn_mul %.2f = %s · 상한 %s/%s" % [nm, KitNum.pct(shown), float(h.m), float(h.tm), KitNum.pct(eng), KitNum.pct(cap), KitNum.pct(KitNum.ult_cap(k))])
	bt.units.clear()


func _check_up(myths: Array) -> void:
	var k := "c182"
	var fx: Dictionary = Kit.cell(k, "q").fx
	var bt := _battle(myths, k)
	var sd := _sides(bt)
	var foes: Array = sd[0]
	bt._kt._up_chain_hit(bt.who, 0, bt.who.c.sks[0], fx, [foes[0]], foes, sd[1])
	var want := float(fx.get("mult", KitNum.UP_MULT.chain_hit))
	var tx := UI.kit_text(k, "q")
	ok(not bt.rec.is_empty() and is_equal_approx(float(bt.rec[0].m), want) and str(tx.up_num).contains("공격력의 %s" % KitNum.pct(want)),
		"%s Q 강화 「%s」 —— 엔진 %s · 글 「%s」" % [DB.C[k].name, tx.up_n, KitNum.pct(float(bt.rec[0].m)) if not bt.rec.is_empty() else "-", tx.up_d])
	ok(is_equal_approx(Kit.vs_of(bt.who.c.sks[0], "궁병"), 0.6), "%s Q 상성 —— 엔진 기술 사본의 vs 궁병 0.6 = 화면 +60%%" % DB.C[k].name)
	bt.units.clear()
