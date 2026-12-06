extends Node
## 전투 실험실 공유 글 · 배포판 실험실 점검 (headless)
##   godot --headless --path solgukji_godot res://tests/lab_share.tscn
const Decks := preload("res://scripts/lab/battle_lab_decks.gd")
const Share := preload("res://scripts/lab/lab_share.gd")
const Kit := preload("res://scripts/kit.gd")      # 장수 키트 (class_name 없이)
const LabScene := "res://scenes/battle_lab.tscn"


func _ready() -> void:
	get_tree().create_timer(90.0).timeout.connect(func(): print("FAIL timeout"); get_tree().quit(1))
	PlayLog.enabled = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var a := Decks.make_mix(Decks.PRESETS[1].counts, rng)
	var b := Decks.make_mix(Decks.PRESETS[1].counts, rng, Decks.pv(a))
	var st := {"seed": 4242, "knobs": {"int_mul": 1.25, "ults_enabled": true},
		"A": {"deck": a, "form": "hagik", "morale": 120, "equip": true},
		"B": {"deck": b, "form": "bongsi", "morale": 90, "equip": false}}
	# 1. 왕복
	var text := Share.encode(st)
	_ok(text.begins_with(Share.PREFIX) and not text.contains("\n") and text.length() < 600, "글 모양 (%d자)" % text.length())
	var d := Share.decode("받아라 " + text.insert(Share.PREFIX.length() + 20, "\n") + "  ")      # 앞말 · 줄바꿈 · 뒤 공백이 붙어도
	_ok(d.ok and d.warn.is_empty() and d.missing.is_empty(), "다시 읽기 성공")
	for cp in ["A", "B"]:
		for key in st[cp]:
			_ok(d.state[cp][key] == st[cp][key], "왕복 %s.%s" % [cp, key])
	_ok(int(d.state.seed) == 4242 and float(d.state.knobs.int_mul) == 1.25, "왕복 시드 · 엔진 수치")
	# 2. 같은 씨앗 → 같은 결과
	var r1 := _run(st)
	var r2 := _run(d.state)
	_ok(Share.same_result(Share.result_of(r1), Share.result_of(r2)) and _roster(r1) == _roster(r2), "같은 글 같은 결과: " + Share.result_text(Share.result_of(r1)))
	var st3: Dictionary = st.duplicate(true)
	st3.seed = 4243
	_ok(_roster(_run(st3)) != _roster(r1), "다른 시드는 다른 전투")
	# 결과를 실은 글
	st["result"] = Share.result_of(r1)
	var dr := Share.decode(Share.encode(st))
	_ok(dr.ok and Share.same_result(dr.state.result, Share.result_of(r2)), "결과 실은 글")
	st.erase("result")
	# 3. 망가진 글
	for bad in ["", "아무 글", Share.PREFIX, Share.PREFIX + "zzzz", text.substr(0, text.length() / 2), text.replace(text.substr(Share.PREFIX.length() + 10, 6), "AAAAAA")]:
		var x := Share.decode(bad)
		_ok(not x.ok and x.err != "", "망가진 글 거절: " + bad.left(24))
	# 4. 옛 버전 · 없는 장수
	var raw := {"v": 1, "ver": "0.0z", "seed": 5, "a": {"d": [a[0], "없는장수_xyz"], "f": "이상한진형", "t": "?", "m": 999, "e": 1}, "b": {"d": [b[0]], "f": "eorin", "t": "균형", "m": 100, "e": 0}}
	var old := Share.PREFIX + Marshalls.raw_to_base64(JSON.stringify(raw).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)).replace("+", "-").replace("/", "_").replace("=", "")
	var od := Share.decode(old)
	_ok(od.ok and od.missing == ["없는장수_xyz"] and od.state.A.deck == [a[0]], "없는 장수 건너뜀")
	_ok(od.warn.size() == 1 and str(od.warn[0]).contains("0.0z"), "버전 다름 경고")
	_ok(od.state.A.form == "eorin" and od.state.A.morale == 150 and not od.state.A.has("tac"), "이상한 값은 기본값으로 · 옛 글의 작전은 버림")
	# 5. 실험실 장면 (배포판과 같은 경로) —— 공유 글 복사 → 다른 설정 → 불러오기 → 같은 설정 · 나가면 엔진 수치 되돌림
	_ok(ResourceLoader.exists(LabScene), "실험실 장면이 scenes/ 에 있다")
	var int0 := RtBattle.int_mul
	var lab = load(LabScene).instantiate()
	add_child(lab)
	for i in 3:
		await get_tree().process_frame
	_ok(lab.side.A.deck.size() == 9, "실험실 열림 (동봉 온라인 표본)")
	lab.side.A.morale = 77
	lab._knob_box.int_mul.value = 1.5
	lab.seed_box.value = 31337
	var lt: String = lab._share_text()
	var want: Dictionary = lab._state(31337)
	lab._swap()
	lab._knob_box.int_mul.value = 1.0
	lab.seed_box.value = 1
	lab.seed_rand.button_pressed = true
	_ok(lab._share_load(lt), "실험실 불러오기")
	_ok(lab._state(31337) == want and lab.seed_box.value == 31337 and not lab.seed_rand.button_pressed, "실험실 설정 그대로")
	_ok(is_equal_approx(RtBattle.int_mul, 1.5) and is_equal_approx(lab._knob_box.int_mul.value, 1.5) and lab.side.A.morale_box.value == 77, "엔진 수치 · 칸 맞춤")
	_ok(not lab._share_load("솔국지실험:망가짐"), "실험실 망가진 글 거절")
	# 6. 키트 강화 (11/28) —— 신화 줄 Q~P 를 찍으면 공유 글 · 전투 정책 kit · 결과표에 · 불멸/초월/기인 스위치는 실험실 안에서만
	var low0 := Kit.up_low
	Kit.up_low = false      # 12/4 UP_LOW_ON —— 실험실 스위치 길만 본다 (예전 「신화만」)
	var myth := ""
	var imm := ""
	for k in DB.C:
		if myth == "" and Kit.can_up(k): myth = k
		if imm == "" and int(DB.C[k].tier) == Kit.IMMORTAL_TIER and DB.has_ult(k) and not DB.is_foe(k) and DB.C[k].kind != "retired" and Kit.data().has(k): imm = k
	_ok(myth != "" and imm != "", "신화 · 불멸 키트 장수가 있다")
	var kit0 := [Kit.immortal, Kit.trans, Kit.kiin, Kit.up_any]
	lab.side.A.deck = [myth]
	lab.side.B.deck = [imm]
	lab._fill_deck("A")
	lab._fill_deck("B")
	lab._toggle_kit("A", myth, "q", true)
	lab._toggle_kit("A", myth, "r", true)
	lab._toggle_kit("A", myth, "w", true)      # 3칸째는 막힌다
	_ok(lab.side.A.kit == {myth: ["q", "r"]}, "강화는 장수당 2칸")
	lab._toggle_kit("B", imm, "q", true)
	_ok(lab.side.B.kit.is_empty(), "스위치가 꺼졌으면 불멸 강화 못 함")
	lab._set_kit_all(true)
	_ok(Kit.immortal and Kit.up_any and Kit.can_up(imm), "스위치 켜면 불멸 강화 가능")
	lab._toggle_kit("B", imm, "p", true)
	lab._fill_deck("B")
	_ok(lab.side.B.kit == {imm: ["p"]}, "불멸 강화 칸")
	var bt: Dictionary = lab._bt(77)
	var pol := Run.policy_for(bt)
	_ok(pol.has("kit") and pol.kit.A == {myth: ["q", "r"]} and pol.kit.B == {imm: ["p"]}, "강화가 전투 정책 kit 로")
	var kr := Run.simulate(bt, [], pol)
	var ka = kr.roster.filter(func(u): return u.camp == "A")[0].get("kit")
	var kb = kr.roster.filter(func(u): return u.camp == "B")[0].get("kit")
	_ok(ka == ["q", "r"] and kb == ["p"], "결과 명단에 강화 칸 (%s · %s)" % [str(ka), str(kb)])
	lab._report([kr], "점검")
	_ok(lab.out.get_parsed_text().contains("◆Q ") and lab.out.get_parsed_text().contains("◆P "), "결과표에 강화 칸 · 강화 이름")
	var kt: String = lab._share_text()
	var kd := Share.decode(kt)
	_ok(kd.ok and kd.state.kit_all and kd.state.A.kit == {myth: ["q", "r"]} and kd.state.B.kit == {imm: ["p"]}, "공유 글에 강화 · 스위치")
	var kwant: Dictionary = lab._state(int(lab.seed_box.value))
	lab._set_kit_all(false)
	_ok(lab.side.B.kit.is_empty() and not Kit.up_any, "스위치 끄면 불멸 강화 버림")
	_ok(lab._share_load(kt) and lab._state(int(lab.seed_box.value)) == kwant and Kit.up_any, "강화 실은 글 불러오기")
	lab._swap()
	Kit.up_low = low0
	_ok(lab.side.B.kit == {myth: ["q", "r"]}, "A ↔ B 는 강화도 바꾼다")
	lab.queue_free()
	await get_tree().process_frame
	_ok(RtBattle.int_mul == int0, "나가면 엔진 수치 되돌림")
	_ok([Kit.immortal, Kit.trans, Kit.kiin, Kit.up_any] == kit0, "나가면 키트 스위치 되돌림")
	Sfx.music("")
	await get_tree().create_timer(0.5).timeout
	print("PASS lab share: round trip / same seed same result / broken text rejected / missing card skipped / version warning / lab scene load-share-restore" if _fail == 0 else "FAIL %d" % _fail)
	get_tree().quit(0 if _fail == 0 else 1)


var _fail := 0


func _ok(c: bool, what: String) -> void:
	if not c:
		_fail += 1
		print("FAIL ", what)


func _run(st: Dictionary) -> Dictionary:
	var bt := Share.battle(st, int(st.seed))
	return Run.simulate(bt, [], Run.policy_for(bt))


func _roster(r: Dictionary) -> Array:
	return r.roster.map(func(u): return [u.key, int(u.left), int(u.dmg)])
