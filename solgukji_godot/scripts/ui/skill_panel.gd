extends PanelContainer
## 세 장수 정보창이 공유하는 기술 목록. 이름·주기 / 효과 / 조건의 순서로 읽는다.
const SS := preload("res://scripts/ui/sheet_style.gd")
const Kit := preload("res://scripts/kit.gd")
const MINOR_COL := Color("#8a8f9c")      # 잔기술 「평」 · 이탈기 「회」 딱지 색 (칸 Q · W · E · R · P 색과 겹치지 않는 먹빛)


## 11/29 사용자 —— 잔기술(평타 대신 나가는 작은 기술) 딱지 「평」, 이탈기(붙잡히면 떼어 내는 기술 · 회피) 딱지 「회」
static func minor_badge(e: Dictionary) -> String:
	return "회" if str(e.get("kind", "")) == "escape" else "평"
var entries := []
var rows := {}


## 11/29 잔기술 줄의 짧은 발동 조건 —— 「연계」 대신 실제 조건을 짧게 (이탈기는 「이탈」). e = 정보창 기술 항목 (condition · kind)
##   "공격 3번에 한 번" → "3번째 공격" · "돌격 적중 뒤 공격" → "돌격 적중 뒤" · "공격 시 발동" → "공격할 때"
static func minor_tag(e: Dictionary) -> String:
	if str(e.get("kind", "")) == "escape":
		return "이탈"
	var s := str(e.get("condition", "")).strip_edges()
	var re := RegEx.create_from_string("^공격 (\\d+)번에 한 번$")
	var m := re.search(s)
	if m != null:
		return "%s번째 공격" % m.get_string(1)
	if s == "공격 시 발동" or s == "":
		return "공격할 때"
	for tail in [" 공격"]:
		if s.ends_with(tail) and s.length() > tail.length() + 1:
			s = s.substr(0, s.length() - tail.length())
	return s

class RuntimeRow extends MarginContainer:
	var pulse := 0.0
	func set_pulse(value: float) -> void:
		if is_equal_approx(pulse, value):
			return
		pulse = value
		queue_redraw()
	func _draw() -> void:
		if pulse <= 0.0:
			return
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.56, 0.83, 0.76, pulse * 0.09))
		draw_line(Vector2(1, 3), Vector2(1, size.y - 3), Color(0.56, 0.83, 0.76, pulse * 0.8), 2.0)

static func escape_spec(k: String) -> Dictionary:
	var ps = DB.passives_of(k)
	var blink: bool = ps != null and ps.traits.any(func(t): return float(t.m.get("blink", 0.0)) > 0.0)
	if blink:
		return {"name": "선술", "cd": preload("res://scripts/sig_rt.gd").BLINK_CD, "effect": "홀연히 뒤로 이동해 붙잡은 적에게서 벗어남"}
	var info: Dictionary = RtBattle.ESCAPE.get(DB.C[k].tag, {})
	if info.is_empty():
		return {}
	var effect := "뒤로 이동해 붙잡은 적에게서 벗어남"
	if info.has("push"):
		effect = "붙은 적을 밀쳐냄 · 적 행동 %s 지연" % DB.sec_str(float(info.delay))
	elif info.has("confuse"):
		effect = "붙잡은 근접 적에게 혼란"
	elif info.has("wide"):
		effect = "뒤로 이동 · %s 동안 아군 구원 범위 확대" % DB.sec_str(float(info.wide))
	return {"name": info.n, "cd": RtBattle.ESCAPE_CD, "effect": effect}

static func escape_event(event: Dictionary, key: String, spec: Dictionary) -> Dictionary:
	if str(event.get("f", "")) != key:
		return {}
	if event.has("escape"):
		return {"name": str(event.escape), "cd": float(event.get("escape_cd", spec.get("cd", RtBattle.ESCAPE_CD))), "approx": false}
	# 과거 기록은 이름만 있었으므로 정확한 발동 문장만 받아 현재 규칙으로 대기 시간을 추정한다.
	if not spec.is_empty() and event.get("sig", false) and event.get("fx") == "buff":
		if str(event.get("t", "")).get_slice(" —— ", 0).ends_with("의 " + str(spec.name)):
			return {"name": spec.name, "cd": spec.cd, "approx": true}
	return {}

func enable_runtime() -> void:
	for entry in entries:
		if entry.kind != "escape":
			continue
		var row: Dictionary = rows[entry.id]
		row.live.visible = true
		row.status.text = "조건 대기"
		row.count.text = "0회 발동"
		row.progress.visible = true
		row.progress.value = 1.0

func setup(items: Array, compact := false) -> Control:
	name = "CombatSkills"
	entries = items.duplicate(true)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_stylebox_override("panel", UI.flat(SS.WELL, SS.LINE, 1, 6, 0))
	var stack := UI.vbox(0)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stack)
	for i in entries.size():
		if i > 0:
			var line := MarginContainer.new()
			line.add_theme_constant_override("margin_left", 10)
			line.add_theme_constant_override("margin_right", 10)
			line.add_child(UI.hair())
			stack.add_child(line)
		var entry: Dictionary = entries[i]
		var margin := RuntimeRow.new()
		for edge in ["left", "right"]:
			margin.add_theme_constant_override("margin_" + edge, 10)
		for edge in ["top", "bottom"]:
			margin.add_theme_constant_override("margin_" + edge, 5)
		margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_child(margin)
		var body := UI.vbox(2)
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		margin.add_child(body)
		var header := UI.hbox(6)
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var color: Color = SS.ATK if entry.damage == "phys" else (SS.ATK_INT if entry.damage == "int" else SS.VAL)
		var symbol_name := "blade" if entry.damage == "phys" else ("news" if entry.damage == "int" else ("heart" if entry.damage == "heal" else ("boot" if entry.kind == "escape" else "banner")))
		var slot := str(entry.get("slot", ""))      # 11/27 키트 장수의 일반기술 —— 이름 앞에 칸 딱지 Q · W · E (칸 색, scripts/kit.gd)
		if Kit.SLOT_N.has(slot):
			var badge := SS.slot_badge(str(Kit.SLOT_N[slot]), Color(str(Kit.SLOT_COL[slot])), 18.0)
			badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			header.add_child(badge)
		elif entry.kind == "minor" or entry.kind == "escape":      # 11/29 잔기술 「평」 · 이탈기 「회」 먹빛 딱지 (정보창 키트 묶음의 잔기술 줄과 같다)
			var mb := SS.slot_badge(minor_badge(entry), MINOR_COL, 18.0)
			mb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			header.add_child(mb)
		var symbol := Icons.View.new(symbol_name, color, 15)
		symbol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(symbol)
		var title := UI.lbl(entry.name, 14, SS.TEXT, true)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		header.add_child(title)
		var period := SS.chip(entry.period, color, "well")
		period.visible = entry.period != ""
		var markers := UI.hbox(4)
		markers.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var damage_label := "물리 피해" if entry.damage == "phys" else ("책략 피해" if entry.damage == "int" else ("회복" if entry.damage == "heal" else ""))
		if damage_label != "":
			markers.add_child(SS.chip(damage_label, color, "soft", symbol_name))
		var effect_text := str(entry.effect)
		for status in [["화상", "flame", Color("#E98A58")], ["중독", "flame", Color("#9FC46A")], ["혼란", "swirl", Color("#BE9BE1")], ["기절", "burst", Color("#E5BD68")], ["둔화", "hourglass", Color("#82AED5")]]:
			if effect_text.contains(status[0]) and not effect_text.contains(str(status[0]) + " 상태인"):
				markers.add_child(SS.chip(str(status[0]), status[2], "soft", str(status[1])))
		if markers.get_child_count() > 0:
			header.add_child(markers)
		else:
			markers.free()
		header.add_child(period)
		body.add_child(header)
		if compact:
			var effect := UI.lbl(entry.effect, 12, SS.DIM)
			effect.clip_text = true
			effect.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			body.add_child(effect)
		else:
			var effect := UI.rich(entry.effect_bb, 13)
			effect.add_theme_color_override("default_color", SS.TEXT)
			effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			body.add_child(effect)
		if str(entry.get("up_n", "")) != "" and Kit.SLOT_COL.has(slot):      # 11/27 키트 장수 —— 이 전투에서 강화한 칸: 「강화 · 이름」 효과
			var ucol := Color(str(Kit.SLOT_COL[slot]))
			var up := UI.rich("[color=#%s][b]강화 · %s[/b][/color]  %s" % [ucol.lightened(0.35).to_html(false), str(entry.up_n), str(entry.get("up_d", ""))], 11 if compact else 12)
			up.add_theme_color_override("default_color", SS.TEXT)
			up.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			up.mouse_filter = Control.MOUSE_FILTER_IGNORE
			body.add_child(up)
		var footer := UI.hbox(5)
		footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var category := UI.lbl("이탈기" if entry.kind == "escape" else ("잔기술" if entry.kind == "minor" else "발동"), 10, color)      # 11/29 「연계」는 뜻이 흐렸다 —— 잔기술(평타 대신 조건이 맞으면 나가는 작은 기술) · 이탈기
		category.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		footer.add_child(category)
		var condition := UI.lbl(entry.condition, 11 if compact else 12, SS.DIM)
		condition.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.wrap_text(condition)
		footer.add_child(condition)
		footer.visible = entry.condition != "" and not compact
		body.add_child(footer)
		var live := UI.hbox(5)
		live.visible = false
		var status := UI.lbl("", 11, SS.VAL, true)
		live.add_child(status)
		var count := UI.lbl("", 10, SS.DIM)
		count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		live.add_child(count)
		body.add_child(live)
		var progress := ProgressBar.new()
		progress.show_percentage = false
		progress.max_value = 1.0
		progress.custom_minimum_size.y = 2
		progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
		progress.add_theme_stylebox_override("background", UI.flat(Color(color, 0.10), Color.TRANSPARENT, 0, 1, 0))
		progress.add_theme_stylebox_override("fill", UI.flat(color, Color.TRANSPARENT, 0, 1, 0))
		progress.visible = false
		body.add_child(progress)
		rows[entry.id] = {"root": margin, "live": live, "status": status, "count": count, "progress": progress, "period": period, "key": ""}
	return self

func update_runtime(states: Dictionary, now: float, alive: bool, done: bool) -> void:
	for entry in entries:
		var row: Dictionary = rows[entry.id]
		var state: Dictionary = states.get(entry.id, {})
		if state.is_empty():
			if entry.kind == "escape":
				row.status.text = "전투 종료" if done else ("전투 불가" if not alive else "조건 대기")
				row.progress.visible = alive and not done
			continue
		var used := int(state.get("n", 0))
		var age := maxf(0.0, now - float(state.tm))
		var cooldown := float(state.get("cd", 0.0))
		var left := maxf(0.0, cooldown - age)
		var remaining := ("약 " if state.get("approx", false) else "") + "%.1f초" % left
		var text := "방금 발동" if age < 1.2 else ("재사용 " + remaining if left > 0.0 else "조건 대기")
		if done or not alive:
			text = "전투 종료" if done else "전투 불가"
		elif entry.kind != "escape" and age >= 1.2:
			text = "최근 발동"
		var key := "%s|%d" % [text, used]
		if row.key != key:
			row.key = key
			row.live.visible = true
			row.status.text = text
			row.count.text = "%d회 발동" % used
			row.status.modulate = SS.VAL if age < 1.2 or left <= 0.0 else SS.DIM
		row.progress.visible = entry.kind == "escape" and not done and alive and cooldown > 0.0
		if row.progress.visible:
			row.progress.value = clampf(age / cooldown, 0.0, 1.0)
		row.root.set_pulse(0.0 if done or not alive else clampf(1.0 - age / 1.2, 0.0, 1.0))
