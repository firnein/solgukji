extends Node
const Share := preload("res://scripts/lab/lab_share.gd")
## 11/28 사기 처리 1 · 2 · 3 + 전반 피해 상향 4 —— 단계별 측정 (docs/사기_피해_조정_1128.md)
##   godot --headless --path . res://tests/morale_dmg.tscn -- --mode=duel --a=c181 --b=L02 [--seeds=20] [--stages=0,1,12,123,1234] [--dmg=1.28 (없으면 지금 Battle.atk_up / 1.25)] [--cap=8]
##   --mode=pair  : --tiers=8,7 --n=15 —— 같은 등급 1:1 무작위 n 쌍 × 자리 2
##   --mode=probe : 초월 지휘(소교 · 원술) 특기 사본에 mshield_aura 가 붙었나
##   --mode=real  : --in=bu5a.json --seeds=2 —— 온라인 기록 덱 그대로 (tools/scripts/real_battles.py 출력 · 양쪽 뒤집기)
## 단계: 0 = 작업 전 (직접 감소 옛 길 · 상한 없음 · 지휘 없음 · 피해 그대로) / 1 = 일원화 / 12 = + 초당 상한 / 123 = + 지휘 오라 / 1234 = + 피해 ×dmg
## 지표: A 승률 · 길이 · 쓰러진 부대 중 사기 패주(morale · mixed) 몫 · 「병력 50% 넘게 남긴 채 쓰러짐」 몫 · 진 쪽 남은 병력 · 이긴 쪽 남은 병력(= 진 쪽이 받는 적 남은 비 → 민심 피해 0.35 + 비)

class RRt extends RtBattle:
	var routs := []      # [cause, 병력비]

	func _init(s: int) -> void:
		super(s)

	func rout(u, why: String, cause := "effect") -> void:
		var al: bool = u.alive
		var r: float = clampf(u.troops / maxf(1.0, u.max), 0.0, 1.0)
		super.rout(u, why, cause)
		if al and not u.alive:
			routs.append([cause, r, _tm])


var args := {}
var idx := {}
var atk0 := 1.6
const OLD_ATK := 1.25      # 4 이전 Battle.atk_up (11/28 1.25 → 1.6)


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	atk0 = Battle.atk_up
	if args.has("gtr"):      # 11/29 저녁 일반 특기 방식 비교 —— now = 일반 특기 끔(11/29 낮) · A = 전설 이하만 + 상성 특기(11/29 아침) · B = 키트 장수도, 상성 특기 없음 (지금 상수)
		var gm := str(args.gtr)
		DB.general_traits_on = gm != "now"
		preload("res://scripts/kit.gd").kit_general = gm == "B"
		DB.counter_traits_on = gm == "A"
		print("(일반 특기 방식 %s)" % gm)
	if args.has("keep"):      # 11/28 패주 문턱 (Battle.rout_keep) —— 1.0 이면 문턱 없음
		Battle.rout_keep = float(args.keep)
	if str(args.get("mode", "")) == "probe":      # 지휘 오라가 붙었나 —— 카드 특기 사본의 mshield_aura
		for k in ["c145", "c151"]:
			print(k, " ", DB.C[k].name, " ", str(DB.passives_of(k)))
		get_tree().quit(0)
		return
	var stages: Array = str(args.get("stages", "0,1,12,123,1234")).split(",")
	for sg in stages:
		_stage(str(sg))
		var r := {}
		match str(args.get("mode", "duel")):
			"duel": r = _duel()
			"pair": r = _pair()
			"real": r = _real()
		_print(str(sg), r)
	Battle.atk_up = atk0
	Battle.morale_one = true
	Battle.morale_cap_sec = 8.0
	Battle.cmd_aura_on = true
	get_tree().quit(0)


func _stage(sg: String) -> void:
	Battle.morale_one = sg.contains("1")
	Battle.morale_cap_sec = float(args.get("cap", "8")) if sg.contains("2") else 0.0
	Battle.cmd_aura_on = sg.contains("3")
	Battle.atk_up = (OLD_ATK * float(args.get("dmg")) if args.has("dmg") else atk0) if sg.contains("4") else OLD_ATK


func _new_acc() -> Dictionary:
	return {"n": 0, "w": 0.0, "len": 0.0, "fall": 0, "mor": 0, "half": 0, "half_late": 0, "lose_left": 0.0, "win_left": 0.0, "dec": 0}


func _add(acc: Dictionary, b: RRt, res: Dictionary, a_is_me := true) -> void:
	acc.n += 1
	var won: bool = bool(res.win) == a_is_me
	var draw: bool = res.get("draw", false)
	acc.w += 0.5 if draw else (1.0 if won else 0.0)
	acc.len += float(res.get("len", 0))
	var mx := {"A": 0.0, "B": 0.0}
	var lf := {"A": 0.0, "B": 0.0}
	for u in res.roster:
		mx[u.camp] += float(u.max)
		lf[u.camp] += maxf(0.0, float(u.left))
	for r in b.routs:
		acc.fall += 1
		if str(r[0]) in ["morale", "mixed"]: acc.mor += 1
		if float(r[1]) >= 0.5:
			acc.half += 1
			if float(r[2]) > Battle.DECISIVE_T: acc.half_late += 1
	if not draw:
		acc.dec += 1
		var wc := "A" if bool(res.win) else "B"
		var lc := "B" if wc == "A" else "A"
		acc.win_left += lf[wc] / maxf(1.0, mx[wc])
		acc.lose_left += lf[lc] / maxf(1.0, mx[lc])


func _run(bt: Dictionary) -> Array:
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	var b := RRt.new(bt.seed)
	var res := b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
	return [b, res]


func _st(a_deck: Array, b_deck: Array) -> Dictionary:
	return {"seed": 0, "knobs": {},
		"A": {"deck": a_deck, "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
		"B": {"deck": b_deck, "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}


func _duel() -> Dictionary:
	var acc := _new_acc()
	var st := _st(Array(str(args.get("a", "c181")).split(",")), Array(str(args.get("b", "L02")).split(",")))
	for i in int(args.get("seeds", "20")):
		var x := _run(Share.battle(st, 1000 + i))
		_add(acc, x[0], x[1])
		x[0].units.clear()
	return acc


func _pair() -> Dictionary:
	var acc := _new_acc()
	var n := int(args.get("n", "15"))
	for ts in str(args.get("tiers", "8,7")).split(","):
		var t := int(ts)
		var pool := []
		for k in DB.C:
			var c = DB.C[k]
			if int(c.tier) == t and not DB.is_foe(k) and c.kind != "retired" and not DB.is_kiin(k):
				pool.append(k)
		pool.sort()
		var r := RandomNumberGenerator.new()
		r.seed = 4242 + t
		for i in n:
			var ka: String = pool[r.randi() % pool.size()]
			var kb: String = pool[r.randi() % pool.size()]
			for flip in [false, true]:
				var st := _st([kb] if flip else [ka], [ka] if flip else [kb])
				var x := _run(Share.battle(st, 2000 + i * 3 + (1 if flip else 0)))
				_add(acc, x[0], x[1])
				x[0].units.clear()
	return acc


func _real() -> Dictionary:
	var acc := _new_acc()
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
				var bt := RRt.new(sd)
				var A: Dictionary = foe if flip else me
				var B: Dictionary = me if flip else foe
				var pol := {"A": Run.side_pol({"tac": A.tac}), "B": Run.side_pol({"tac": B.tac})}
				if not plan.is_empty():
					pol["plan"] = {"A": plan.B, "B": plan.A} if flip else plan
				var r := bt.run(A.cards, A.form, A.morale, A.equip, B.cards, B.form, B.morale, B.equip, "", "", [], pol)
				_add(acc, bt, r, not flip)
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


func _print(sg: String, a: Dictionary) -> void:
	var n := maxf(1, a.n)
	var d := maxf(1, a.dec)
	var wl: float = a.win_left / d
	print("[단계 %s · 피해 ×%.2f · 상한 %s] 판 %d · A 승 %.0f%% · 길이 %.1f초 · 쓰러진 부대 %d 중 사기 패주 %.0f%% · 병력 50%%+ 남기고 %.0f%% (그중 결전 45초 뒤 %d/%d) · 진 쪽 남은 %.0f%% · 이긴 쪽 남은 %.0f%% (민심 배율 0.35 + 0.9 × 이긴 쪽 남은 = %.3f)" % [
		sg, Battle.atk_up / OLD_ATK, str(Battle.morale_cap_sec), a.n, 100.0 * a.w / n, a.len / n, a.fall,
		100.0 * a.mor / maxf(1, a.fall), 100.0 * a.half / maxf(1, a.fall), a.half_late, a.half, 100.0 * a.lose_left / d, 100.0 * wl, 0.35 + Run.HP_FOE_MUL * wl])
