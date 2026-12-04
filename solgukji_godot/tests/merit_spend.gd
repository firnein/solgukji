extends Node
## 12/4 사용자 "공적 쓸 곳 만들어줘" —— 키트 강화를 불멸 · 초월 · 기인으로 연다 (Kit.UP_LOW_ON) · 등급마다 값 (Kit.UP_COST_T) · 봇도 전공을 쓴다 (Run.bot_kit_spend)
##   godot --headless --path . res://tests/merit_spend.tscn
## ① 규칙 —— 신화 · 불멸 · 초월 · 기인 강화 가능, 낮은 등급 자동 키트는 아님. 값 신화 4 → 6 · 불멸 3 → 5 · 초월 · 기인 2 → 4
## ② 강화 효과를 지운 칸(원소 c159 · 장소 s11 의 P —— 12/3 사기 하한 삭제)은 강화할 수 없고 norm 도 버린다 (되살리지 않는다)
## ③ Run 명령 —— 불멸 kit_up 두 번(3 · 5) · 세 번째 거절 · 저장 왕복 · 쓴 전공 합(Kit.spent · PlayLog.kit_spent)
## ④ 전투 —— 정책의 불멸 강화가 유닛에 그대로 (Kit.norm 이 버리지 않는다)
## ⑤ 봇 —— bot_kit_spend 는 등급 높은 장수부터 · 모자라면 모은다 · 강화 효과 없는 칸은 건너뛴다. 유저봇 장부는 단계마다 전공 +3 을 벌어 쓰고 대전 편성에 강화를 싣는다

const Kit := preload("res://scripts/kit.gd")

var fails := 0


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	print("%s · %s" % ["통과" if cond else "실패", what])


func _ready() -> void:
	PlayLog.enabled = false
	var myth := "c177"
	var imm := _first(func(k): return int(DB.C[k].tier) == 7 and not DB.is_kiin(k))
	var tr := _first(func(k): return int(DB.C[k].tier) == 6 and not DB.is_kiin(k))
	var ki := _first(func(k): return DB.is_kiin(k))
	var low := ""
	for k in DB.by_tier(5):
		if Kit.on(k) and Kit.is_low(k):
			low = k
			break
	print("신화 %s · 불멸 %s(%s) · 초월 %s(%s) · 기인 %s(%s) · 전설 %s" % [myth, imm, DB.C[imm].name, tr, DB.C[tr].name, ki, DB.C[ki].name, low])

	# ── ① 규칙
	ok(Kit.UP_LOW_ON and Kit.up_low, "스위치 UP_LOW_ON 켜짐")
	ok(Kit.can_up(myth) and Kit.can_up(imm) and Kit.can_up(tr) and Kit.can_up(ki), "신화 · 불멸 · 초월 · 기인 강화 가능")
	ok(low != "" and not Kit.can_up(low), "낮은 등급 자동 키트(%s)는 강화 없음" % low)
	ok(Kit.up_cost({}, myth) == 4 and Kit.up_cost({myth: ["q"]}, myth) == 6, "신화 값 4 → 6")
	ok(Kit.up_cost({}, imm) == 3 and Kit.up_cost({imm: ["q"]}, imm) == 5 and Kit.up_cost({imm: ["q", "w"]}, imm) == -1, "불멸 값 3 → 5 · 두 칸 뒤 −1")
	ok(Kit.up_cost({}, tr) == 2 and Kit.up_cost({tr: ["q"]}, tr) == 4, "초월 값 2 → 4")
	ok(Kit.up_cost({}, ki) == 2 and Kit.up_cost({ki: ["q"]}, ki) == 4, "기인 값 2 → 4")

	# ── ② 효과를 지운 칸
	for k in ["c159", "s11"]:
		if not DB.C.has(k):
			ok(false, "%s 카드가 없다" % k)
			continue
		ok(Kit.can_up(k) and not Kit.cell(k, "p").is_empty() and not Kit.has_up(k, "p"), "%s(%s) P —— 칸은 있고 강화 효과는 없다" % [k, DB.C[k].name])
		ok(Kit.up_block({}, k, "p") != "" and Kit.up_block({}, k, "q") == "", "%s P 강화 거절 「%s」 · Q 는 된다" % [k, Kit.up_block({}, k, "p")])
		ok(Kit.norm({k: ["p", "q"]}) == {k: ["q"]}, "%s norm —— P 는 버리고 Q 만 %s" % [k, str(Kit.norm({k: ["p", "q"]}))])
	var no_up := []
	for k in DB.C:
		if Kit.can_up(k):
			for s in Kit.SLOTS:
				if not Kit.cell(k, s).is_empty() and not Kit.has_up(k, s):
					no_up.append("%s.%s" % [k, s])
	ok(no_up.size() <= 2, "강화할 수 있는 장수의 칸은 모두 강화 효과가 있다 (예외 %s)" % str(no_up))

	# ── ③ Run 명령
	var r := Run.new()
	r.new_game(7)
	r.give(imm)
	r.give(myth)
	r.merit = 10
	ok(r.command("kit_up", [imm, "q"]) == true and r.merit == 7, "불멸 Q 강화 —— 전공 10 → %d" % r.merit)
	ok(r.command("kit_up", [imm, "r"]) == true and r.merit == 2, "불멸 R 강화 —— 전공 → %d" % r.merit)
	ok(r.command("kit_up", [imm, "w"]) == false and r.kit_block(imm, "w").contains("모두"), "세 번째 거절 「%s」" % r.kit_block(imm, "w"))
	ok(r.command("kit_up", [myth, "q"]) == false and r.kit_block(myth, "q").contains("부족"), "전공 부족 「%s」" % r.kit_block(myth, "q"))
	var wire := Run.new()
	wire.from_dict(JSON.parse_string(JSON.stringify(r.to_dict())))
	ok(wire.kit == {imm: ["q", "r"]} and wire.merit == 2, "저장 왕복 —— 불멸 강화 · 전공 그대로 %s" % str(wire.kit))
	var mix := {myth: ["q", "r"], imm: ["q"], tr: ["w", "e"]}
	ok(Kit.spent(mix) == 10 + 3 + 6 and PlayLog.kit_spent(mix) == 19, "쓴 전공 합 —— 신화 10 + 불멸 3 + 초월 6 = %d (기록 %d)" % [Kit.spent(mix), PlayLog.kit_spent(mix)])

	# ── ④ 전투
	var a := DB.auto_place([imm, tr] + _fill([imm, tr], 7), "eorin")
	var b := DB.auto_place(_fill([], 9), "eorin")
	var bt := RtBattle.new(7)
	bt._setup(a, "eorin", 100, null, b, "eorin", 100, null, "", "", [], {"A": "smart", "B": "smart", "kit": {"A": {imm: ["q"], tr: ["r"]}, "B": {}}})
	var ui_ = _unit(bt, "A", imm)
	var ut = _unit(bt, "A", tr)
	ok(ui_ != null and ui_.kit == ["q"] and ut != null and ut.kit == ["r"], "전투 유닛 —— 불멸 Q · 초월 R 강화 그대로")
	bt.units.clear()

	# ── ⑤ 봇
	var s := Run.new()
	s.new_game(9)
	for i in 9:
		s.board[i] = null
	s.board[0] = tr
	s.board[1] = imm
	s.board[2] = myth
	s.kit = {}
	s.merit = 7
	s.bot_kit_spend()
	ok(s.kit == {myth: ["r"]} and s.merit == 3, "봇 —— 신화부터 R (전공 7 → %d) · 다음 신화 값 6 이 모자라 모은다 %s" % [s.merit, str(s.kit)])
	s.merit = 40
	s.bot_kit_spend()
	ok(Kit.ups_of(s.kit, myth).size() == 2 and Kit.ups_of(s.kit, imm).size() == 2 and Kit.ups_of(s.kit, tr).size() == 2 and s.merit == 40 - 6 - 8 - 6, "봇 —— 전공 40 으로 신화 · 불멸 · 초월을 채운다 (남은 %d) %s" % [s.merit, str(s.kit)])
	if DB.C.has("c159"):
		var s2 := Run.new()
		s2.new_game(9)
		for i in 9:
			s2.board[i] = null
		s2.board[0] = "c159"
		s2.kit = {"c159": ["r", "q"]}
		s2.merit = 50
		ok(s2.bot_kit_spend() == 0 and s2.merit == 50, "봇 —— 다 채운 장수는 건너뛴다")
		s2.kit = {}
		s2.bot_kit_spend()
		ok(not Kit.ups_of(s2.kit, "c159").has("p"), "봇 —— 강화 효과 없는 P 는 고르지 않는다 %s" % str(s2.kit))
	var spent_any := 0
	var kit_any := 0
	for sample in 6:
		var bb := {"name": "bot", "style": "균형", "material": true, "pv": 0.0}
		var side := {}
		for phase in 18:
			side = Run.bot_side_of(bb, 5100 + sample, phase)
		var st := Run.new()
		st.from_dict(bb.forge_state)
		spent_any += Kit.spent(st.kit)
		if not (side.get("kit", {}) as Dictionary).is_empty():
			kit_any += 1
		print("  유저봇 %d —— 남은 전공 %d · 쓴 전공 %d · 편성 강화 %s" % [sample, st.merit, Kit.spent(st.kit), str(side.get("kit"))])
	ok(spent_any > 0 and kit_any >= 3, "유저봇 장부 —— 전공을 벌어 강화하고 대전 편성에 싣는다 (6판 중 %d · 쓴 합 %d)" % [kit_any, spent_any])

	print("실패 %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


## 그 조건의 첫 키트 장수 (다섯 칸 모두 자료 · 강화 효과가 있는 것)
func _first(pred: Callable) -> String:
	var ks: Array = DB.C.keys().filter(func(k): return pred.call(k) and Kit.on(k) and not DB.is_foe(k))
	ks.sort()
	for k in ks:
		if Kit.SLOTS.all(func(sl): return Kit.has_up(k, sl)):
			return k
	return ""


## 전설 이하 카드 n장 (같은 인물 빼고)
func _fill(skip: Array, n: int) -> Array:
	var seen := {}
	for k in skip:
		seen[DB.person(k)] = true
	var pool: Array = DB.by_tier(5).filter(func(k): return not DB.is_foe(k) and not DB.is_kiin(k) and DB.C[k].kind != "retired")
	pool.sort()
	var out := []
	for k in pool:
		if out.size() >= n:
			break
		if seen.has(DB.person(k)):
			continue
		seen[DB.person(k)] = true
		out.append(k)
	return out


func _unit(bt, camp: String, cid: String):
	for u in bt.units:
		if u.camp == camp and u.c.id == cid:
			return u
	return null
