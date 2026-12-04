extends RefCounted
## 전투 실험실 장수 프로필 카드 (11/29 사용자 "전투실험실에서 우클릭으로 하면 해당 장수의 프로필 카드 띄워줘, 공방속 포함된")
## 장수 고르기 목록 · A/B 덱 줄 · 전장 부대를 우클릭하면 battle_lab.gd 가 이 카드를 띄운다 (바깥 클릭 · Esc · 다시 우클릭으로 닫힘).
## 게임 정보창(GameScreen.card_info)은 Run · 시트에 묶여 있어 실험실에서 부를 수 없다 —— 같은 글 자료(UI.kit_text · DB.trait_list ·
## Battle.minor_def · SkillPanel.escape_spec · UI.ult_desc)와 장수창 공통 부품(CardView · SheetStyle.meta_row)으로 작게 다시 만든다.
## info = {st: {tr, atk, def, spd, rng: [기본, 실제]}, ups: [강화 칸], src: 수치 출처 한 줄, gear: 장비 한 줄}

const Kit := preload("res://scripts/kit.gd")
const SkillPanel := preload("res://scripts/ui/skill_panel.gd")
const W := 520.0
const C_DIM := Color("#8b93a6")
const C_TEXT := Color("#e8ecf4")
const C_UP := Color("#a4d9c4")
const C_DOWN := Color("#e0806f")


## 카드 기본 수치 (덱 밖 장수 —— 진형 · 장비 · 사기 없이). 신화는 능력치 배율 · 병력 배율을 엔진처럼 곱한다
static func base_stats(k: String) -> Dictionary:
	var c: Dictionary = DB.C[k]
	var st := {}
	for s in ["atk", "def", "spd"]:
		var v := float(c[s])
		var real := v * (Battle.myth_power if int(c.tier) >= 8 and s != "spd" else 1.0)
		st[s] = [v, real]
	var tr := float(c.tr)
	st["tr"] = [tr, roundf(tr * (Battle.myth_troop if int(c.tier) >= 8 else 1.0))]
	st["rng"] = [range_of(c), range_of(c)]
	return st


## 사거리 (발자국 가장자리 사이 틈 —— RtBattle._reach 에서 언덕 · 군략을 뺀 값)
static func range_of(c: Dictionary) -> float:
	if str(c.tag) == "궁병":
		return RtBattle.bow_range * Battle.class_tune("range", c.tag, int(c.tier))
	if Battle.is_caster(c):
		return RtBattle.cast_range * Battle.class_tune("range", c.tag, int(c.tier))
	return RtBattle.melee_gap


static func _num(n: float) -> String:
	var s := str(int(roundf(n)))
	var o := ""
	while s.length() > 3:
		o = "," + s.substr(s.length() - 3) + o
		s = s.substr(0, s.length() - 3)
	return s + o


static func _lbl(text: String, fs: int, col: Color, wrap := false) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 10
	return l


## 능력치 한 칸 —— 이름(작게) / 실제 값(크게) / 카드 대비 ±
static func _cell(name: String, base: float, real: float, col: Color, fmt := "") -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hl := _lbl(name, 12, C_DIM)
	hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hl)
	var vl := _lbl(_num(real) if fmt == "" else fmt % real, 20, col)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(vl)
	var d := roundi(real) - roundi(base)
	var dl := _lbl(("카드 %s" % _num(base)) if d == 0 else ("카드 %s  %s%s" % [_num(base), "+" if d > 0 else "−", _num(absi(d))]), 11, C_DIM if d == 0 else (C_UP if d > 0 else C_DOWN))
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(dl)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UI.flat(Color(1, 1, 1, 0.04), Color(1, 1, 1, 0.08), 1, 4, 4))
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(v)
	return pc


static func _section(box: VBoxContainer, title: String, right := "") -> void:
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(_lbl("◆ " + title, 14, SheetStyle.GOLD))
	if right != "":
		var r := _lbl(right, 11, C_DIM)
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(r)
	box.add_child(h)


## 기술 한 줄 —— [칸] 이름 · 주기 / 하는 일 / (강화) 효과
static func _skill(box: VBoxContainer, badge: String, col: Color, name: String, when: String, desc: String, up_n := "", up_d := "", up_on := false) -> void:
	var pc := PanelContainer.new()
	var sb := UI.flat(Color(col, 0.10) if up_on else Color(1, 1, 1, 0.03), Color(col, 0.75) if up_on else Color(col, 0.35), 1, 4, 5)
	sb.border_width_left = 3
	pc.add_theme_stylebox_override("panel", sb)
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_lbl(("%s  %s" % [badge, name]) + ("   · " + when if when != "" else ""), 14, col.lightened(0.2)))
	if desc != "":
		v.add_child(_lbl(desc, 12, C_TEXT, true))
	if up_n != "":
		v.add_child(_lbl("%s %s — %s" % ["◆ 강화" if up_on else "강화:", up_n, up_d], 12, col.lightened(0.4) if up_on else C_DIM, true))
	pc.add_child(v)
	box.add_child(pc)


static func build(k: String, info: Dictionary) -> PanelContainer:
	var c: Dictionary = DB.C[k]
	var tcol := DB.tier_color(k)
	var card := PanelContainer.new()
	card.name = "LabProfile"
	card.add_theme_stylebox_override("panel", UI.flat(Color("#121826"), Color(tcol, 0.8), 2, 8, 12))
	card.custom_minimum_size.x = W
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	# 머리 —— 초상 | 이름 · 등급 · 세력 · 병종 · 출처
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	var cv := CardView.new().setup(k, Vector2(84, 120))
	cv.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(cv)
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 4)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm := _lbl(str(c.name), 24, tcol.lightened(0.2))
	nm.name = "ProfileName"
	hv.add_child(nm)
	hv.add_child(SheetStyle.meta_row(k))
	var kind := "%s · %s%s" % [DB.tier_name(k), str(c.tag), "  · ◆키트" if Kit.on(k) else ""]
	hv.add_child(_lbl(kind, 13, C_DIM))
	if str(info.get("src", "")) != "":
		hv.add_child(_lbl(str(info.src), 11, Color("#c9b98a"), true))
	if str(info.get("gear", "")) != "":
		hv.add_child(_lbl(str(info.gear), 11, C_DIM, true))
	top.add_child(hv)
	box.add_child(top)
	# 능력치 —— 병력 · 공격 · 방어 · 속도 · 사거리
	var st: Dictionary = info.get("st", base_stats(k))
	var g := GridContainer.new()
	g.name = "ProfileStats"
	g.columns = 5
	g.add_theme_constant_override("h_separation", 4)
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var acol := SheetStyle.ATK_INT if DB.INT_TAGS.has(c.tag) else SheetStyle.ATK
	g.add_child(_cell("병력", st.tr[0], st.tr[1], C_TEXT))
	g.add_child(_cell("공격" + (" (책략)" if DB.INT_TAGS.has(c.tag) else ""), st.atk[0], st.atk[1], acol))
	g.add_child(_cell("방어", st["def"][0], st["def"][1], C_TEXT))
	g.add_child(_cell("속도", st.spd[0], st.spd[1], C_TEXT))
	g.add_child(_cell("사거리", st.rng[0], st.rng[1], C_TEXT))
	box.add_child(g)
	# 특기
	var tl := DB.trait_list(k)
	var gen := tl.filter(func(t): return not t.unique)
	if not gen.is_empty():
		_section(box, "특기", "%d개" % gen.size())
		var parts := PackedStringArray()
		for t in gen:
			parts.append("%s%d" % [t.name, int(t.lv)])
		box.add_child(_lbl(" · ".join(parts), 13, Color("#e4d3a0"), true))
	var ups: Array = info.get("ups", [])
	if Kit.on(k):
		_section(box, "장수 키트", ("강화 " + " · ".join(ups.map(func(x): return Kit.SLOT_N[x]))) if not ups.is_empty() else ("강화 없음" if Kit.can_up(k) else "강화할 수 없음"))
		for slot in Kit.SLOTS:
			var tx := UI.kit_text(k, slot)
			if tx.is_empty():
				continue
			_skill(box, Kit.SLOT_N[slot], UI.kit_col(slot), str(tx.name), str(tx.when), str(tx.d), str(tx.up_n), str(tx.up_d), ups.has(slot))
	else:
		var sks: Array = c.get("sks", [])
		var uq := tl.filter(func(t): return t.unique)
		if not sks.is_empty() or DB.has_ult(k) or not uq.is_empty():
			_section(box, "기술")
		for sk in sks:
			_skill(box, "기술", Color("#9fb4d8"), str(sk.n), DB.sk_when(sk, c), DB.skill_desc(c, sk))
		if DB.has_ult(k):
			var u = DB.ult_of(k)
			if u != null:
				_skill(box, "고유기", Color("#ffd257"), str(u.name), "", UI.ult_desc(u, int(c.tier)))
		for t in uq:
			_skill(box, "고유 특기", Color("#d9a64b"), str(t.name), "", str(t.d))
	# 잔기술 · 이탈기
	var mk := Battle.minor_kind(k)
	var esc := SkillPanel.escape_spec(k)
	if mk != "" or not esc.is_empty():
		_section(box, "잔기술")
		if mk != "":
			var m: Dictionary = Battle.minor_def(mk)
			_skill(box, "연", Color("#8a8f9c"), str(m.get("n", "")), GameScreen.minor_when(k).replace("\n", " "), GameScreen.minor_desc(k, false))
		if not esc.is_empty():
			_skill(box, "이탈", Color("#8a8f9c"), str(esc.name), "붙잡히면 · 재사용 %s" % DB.sec_str(esc.cd), str(esc.effect))
	box.add_child(_lbl("우클릭 · Esc · 바깥 클릭으로 닫기", 10, Color(C_DIM, 0.7)))
	return card
