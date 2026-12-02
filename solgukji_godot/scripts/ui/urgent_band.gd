extends Control
## 긴급 등용 띠 (11/10 사용자) —— 다른 사람이 기인 이상(기인 · 초월 · 불멸 · 신화)을 등용하면 화면 위쪽 1/3 에 만화 같은 띠.
## 띠가 좌우에서 쾅 들어오고(0.2초, 조금 흔들림) · 띠 뒤로 장수 얼굴에서 퍼지는 집중선(몇 프레임마다 살짝 떨림) · 띠 안에 장수 얼굴이 크게 튀어나오고 ·
## 「[긴급!]」(붉은 큰 글씨) + 「유저가 장수를 등용」(유저 금색 · 장수 등급색, 길면 줄여 맞춘다) —— 약 2.5초 머문 뒤 위로 빠진다.
## 입력은 막지 않는다(mouse_filter IGNORE). 함성은 병종으로: 책략계(DB.INT_TAGS) = 지장(alert_wise), 물리계 = 무장(alert_war).
## class_name 은 만들지 않는다(낡은 .godot 캐시에서 'not declared') —— GameScreen 이 preload 로 쓴다.

signal done

const IN := 0.2           # 띠가 정착하는 시간
const HOLD := 2.7         # 이 시각까지 머문다 (IN 포함)
const OUT := 0.35         # 위로 빠지는 시간
const RED: Color = DB.PAL.alarm
## 12/2 사용자 의견 "온라인에서 상대가 뭔가 만들면 뜨는 알림이 화면을 너무 가린다" —— 위 상태 줄 바로 아래 얇은 띠 한 줄 (집중선 · 흔들림 없이, 짧게)
const COMPACT := true
const C_TOP := 8.0        # 띠 위 끝 (화면 px) —— 12/2 사용자: 조작 단추를 가리지 않게 맨 위 상태 줄(1일차 오전 · 시간 · 민심) 위에 덮는다
const C_H := 40.0         # 띠 높이 (화면 400 기준)
const C_HOLD := 1.9
const C_OUT := 0.25
var more := 0             # 12/2 몰려 온 다른 등용 수 —— 「… 외 N건」
const LINES := 54         # 집중선 수

var who := ""
var tail := ""            # 11/12 유저전 수훈 연속 —— 있으면 「유저의 장수가 <tail>」 (없으면 「유저가 장수를 등용」)
var unit := ""
var kind := ""           # 11/12 "fall" = 멸망 띠 —— 장수 대신 '亡' 인장, 「[멸망]」 + 「유저의 나라가 무너졌습니다 / 남은 군주 N명」(tail)
var t := 0.0
var _u := 1.0             # 화면 너비 / 400 —— 모든 길이가 이 배율을 따른다
var _fx_back: Control     # 띠 뒤 집중선 (띠 위아래로만 보이게 잘라 그린다)
var _fx_in: Control       # 띠 안의 옅은 집중선 (띠 바탕 위, 얼굴 · 글 아래)
var _top: Control         # 얼굴 · 글 (집중선 위에 그려야 해서 따로 —— 자식은 부모의 _draw 뒤에 그려진다)
var _cy := 200.0
var _x0 := 0.0            # 11/28 가로 화면 —— 얼굴 · 글 묶음의 왼쪽 끝 (묶음 폭은 CONTENT_MAX 까지, 가운데로). 띠 · 집중선은 화면 폭 그대로
const CONTENT_MAX := 600.0
var _off := Vector2.ZERO
var _tex: Texture2D = null
var _src := Rect2()
var _col := Color.WHITE
var _wise := false


static func play(host: Control, who_: String, unit_: String, tail_ := "", kind_ := "") -> Control:
	var b = load("res://scripts/ui/urgent_band.gd").new()
	b.kind = kind_
	b.who = who_
	b.tail = tail_
	b.unit = unit_
	host.add_child(b)
	return b


## 한글 받침이 있나 (한글이 아니면 없는 것으로)
static func batchim(s: String) -> bool:
	if s == "":
		return false
	var c := s.unicode_at(s.length() - 1)
	return c >= 0xAC00 and c <= 0xD7A3 and (c - 0xAC00) % 28 != 0


## 병종이 책략계면 지장, 아니면 무장
static func is_wise(k: String) -> bool:
	return DB.C.has(k) and DB.INT_TAGS.has(DB.C[k].tag)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 45
	_col = DB.tier_color(unit) if DB.C.has(unit) else (RED if kind == "fall" else (Color(DB.D.IGRADE["고대"]) if kind == "item" else DB.PAL.gold))
	_wise = is_wise(unit)
	_tex = DB.portrait(unit) if DB.C.has(unit) else null
	if _tex != null:
		_src = _crop(unit, _tex)
	for n in ["_fx_back", "_fx_in", "_top"]:      # 그리는 차례: _fx_back(뒤) → 부모의 띠 바탕 → _fx_in → _top
		var c := Control.new()
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.clip_contents = n != "_top"
		add_child(c)
		set(n, c)
	_fx_back.show_behind_parent = true
	if not COMPACT:
		_fx_back.draw.connect(_draw_back)
		_fx_in.draw.connect(_draw_in)
	_top.draw.connect(_draw_c_top if COMPACT else _draw_top)
	_top.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS      # 큰 그림을 줄여 그릴 때 선명하게 (Art._mip 와 같다)
	_layout()
	Sfx.play("alert_wise" if _wise else "alert_war", -6.0 if COMPACT else 0.0, 0.03)
	if Settings.haptics and OS.has_feature("mobile"):
		Input.vibrate_handheld(50)


## 얼굴(정사각형)을 1.8배로 넓혀 어깨까지, 그림 밖은 잘라 낸다
static func _crop(k: String, tex: Texture2D) -> Rect2:
	var face := DB.portrait_face(k)
	var ts := tex.get_size()
	if not face.has_area():
		return Rect2(Vector2.ZERO, ts)
	var side := face.size.x * 1.8
	var c := face.get_center() + Vector2(0, face.size.y * 0.16)
	var r := Rect2(c - Vector2(side, side) / 2.0, Vector2(side, side))
	r.position.x = clampf(r.position.x, 0.0, maxf(0.0, ts.x - side))
	r.position.y = clampf(r.position.y, 0.0, maxf(0.0, ts.y - side))
	return r.intersection(Rect2(Vector2.ZERO, ts))


func _layout() -> void:
	global_position = Vector2.ZERO          # 부모(GameScreen)가 크기를 갖지 않아 앵커가 듣지 않는다 —— 화면 전체로 직접 (ForgeFanfare 와 같다)
	size = get_viewport_rect().size
	var cw := minf(size.x, CONTENT_MAX)      # 11/28 가로 PC 창(논리 폭 1500 넘게)에서 배율이 4 가까이 커져 얼굴 · 글이 화면 반을 덮었다
	_x0 = (size.x - cw) / 2.0
	_u = cw / 400.0
	_cy = size.y * 0.235


func _process(dt: float) -> void:
	t += dt
	_layout()
	if COMPACT:
		if t >= C_HOLD + C_OUT:
			done.emit()
			queue_free()
			return
		_off = Vector2.ZERO
		if t > C_HOLD:
			var qc := (t - C_HOLD) / C_OUT
			_off.y = -qc * 20.0 * _u
			modulate.a = 1.0 - qc
		_top.position = Vector2.ZERO
		_top.size = size
		_top.queue_redraw()
		queue_redraw()
		return
	if t >= HOLD + OUT:
		done.emit()
		queue_free()
		return
	# 흔들림 —— 정착한 직후 0.3초
	var sh := clampf(1.0 - (t - IN) / 0.3, 0.0, 1.0) if t >= IN else 0.0
	_off = Vector2(sin(t * 95.0), cos(t * 71.0)) * 5.0 * _u * sh
	if t > HOLD:
		var q := (t - HOLD) / OUT
		_off.y -= q * q * 150.0 * _u
		modulate.a = 1.0 - q
	var h := 104.0 * _u
	var rh := h + 190.0 * _u            # 집중선이 보이는 높이 (띠 위아래로 95 씩)
	_fx_back.position = Vector2(0, _cy - rh / 2.0) + _off
	_fx_back.size = Vector2(size.x, rh)
	_fx_in.position = Vector2(0, _cy - h / 2.0) + _off
	_fx_in.size = Vector2(size.x, h)
	_top.position = Vector2.ZERO
	_top.size = size
	_top.queue_redraw()
	queue_redraw()
	_fx_back.queue_redraw()
	_fx_in.queue_redraw()


func _ease_out(x: float) -> float:
	x = clampf(x, 0, 1)
	return 1.0 - pow(1.0 - x, 3)


func _back_out(x: float) -> float:
	x = clampf(x, 0, 1)
	var c1 := 1.9
	return 1.0 + (c1 + 1.0) * pow(x - 1.0, 3) + c1 * pow(x - 1.0, 2)


func _hash(a: int, b: int) -> float:
	var v := sin(float(a) * 12.9898 + float(b) * 78.233) * 43758.5453
	return v - floor(v)


## 집중선 —— 얼굴 자리(c)에서 퍼진다. 끝이 뾰족한 가는 쐐기를 바깥으로. 3프레임쯤마다(약 14번/초) 각도 · 안쪽 반지름이 살짝 떤다
func _lines(ci: Control, c: Vector2, col: Color, a_in: float, a_out: float, reach: float) -> void:
	var limit_y := minf(c.y, ci.size.y - c.y)      # 얼굴 자리에서 위/아래 가장자리까지의 짧은 쪽
	var fr := int(t * 14.0)
	for i in LINES:
		var ang := TAU * (float(i) + _hash(i, 7) * 0.8) / LINES + (_hash(i, fr) - 0.5) * 0.03
		var hw := (0.010 + _hash(i, 3) * 0.030) * (1.0 if i % 3 != 0 else 1.6)
		var r0 := (62.0 + _hash(i, 5) * 70.0 + (_hash(i, fr + 50) - 0.5) * 26.0) * _u
		var dl := Vector2.from_angle(ang - hw)
		var dr := Vector2.from_angle(ang + hw)
		var dm := Vector2.from_angle(ang)
		var rr := reach * (0.75 + _hash(i, 9) * 0.25)
		var sy := absf(sin(ang))
		if sy > 0.001:
			rr = minf(rr, (limit_y - 4.0 * _u) / sy)      # 잘리는 가장자리에 닿기 전에 끝난다 (딱딱한 가로 절단선이 안 보이게)
		ci.draw_polygon(PackedVector2Array([c + dm * r0, c + dl * rr, c + dr * rr]),
			PackedColorArray([Color(col, a_in), Color(col, a_out), Color(col, a_out)]))


func _face_c() -> Vector2:
	return Vector2(_x0 + 12.0 * _u + 59.0 * _u, _cy)


func _draw_back() -> void:
	var a := _ease_out(t / 0.12)
	var w := size.x
	var rh := _fx_back.size.y
	# 바탕 —— 가운데는 어둡게, 위아래 가장자리로 갈수록 투명
	var d := Color(0, 0, 0, 0.42 * a)
	var z := Color(0, 0, 0, 0.0)
	_fx_back.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, rh / 2), Vector2(0, rh / 2)]), PackedColorArray([z, z, d, d]))
	_fx_back.draw_polygon(PackedVector2Array([Vector2(0, rh / 2), Vector2(w, rh / 2), Vector2(w, rh), Vector2(0, rh)]), PackedColorArray([d, d, z, z]))
	var c := _face_c() - _fx_back.position + _off
	_lines(_fx_back, c, Color(1.0, 0.93, 0.85), 0.42 * a, 0.05 * a, 520.0 * _u)


func _draw_in() -> void:
	var a := _ease_out(t / 0.15)
	var c := _face_c() - _fx_in.position + _off
	_lines(_fx_in, c, Color(1.0, 0.55, 0.45), 0.34 * a, 0.12 * a, 460.0 * _u)


func _draw() -> void:
	if COMPACT:
		_draw_c_band()
		return
	var w := size.x
	var u := _u
	var h := 104.0 * u
	var e := _ease_out(t / IN)
	var top := _cy - h / 2.0
	draw_set_transform(_off, 0.0, Vector2.ONE)
	# ① 띠 —— 왼쪽 반은 왼쪽에서, 오른쪽 반은 오른쪽에서 들어와 가운데서 만난다
	var half := w / 2.0 + 2.0
	var bg_t := Color("#3b0c0f")
	var bg_b := Color("#16050a")
	for side in 2:
		var x0 := (-w / 2.0) * (1.0 - e) if side == 0 else w / 2.0 + (w / 2.0) * (1.0 - e)
		draw_polygon(PackedVector2Array([Vector2(x0, top), Vector2(x0 + half, top), Vector2(x0 + half, top + h), Vector2(x0, top + h)]),
			PackedColorArray([bg_t, bg_t, bg_b, bg_b]))
		draw_rect(Rect2(x0, top, half, 3.0 * u), RED)
		draw_rect(Rect2(x0, top + h - 3.0 * u, half, 3.0 * u), RED)
		draw_rect(Rect2(x0, top + 5.0 * u, half, 1.0 * u), Color(DB.PAL.gold, 0.55))
		draw_rect(Rect2(x0, top + h - 6.0 * u, half, 1.0 * u), Color(DB.PAL.gold, 0.55))

## 얼굴 · 글 · 쾅 번쩍임 —— 집중선보다 위
func _draw_top() -> void:
	var c := _top
	var w := size.x
	var u := _u
	var h := 104.0 * u
	var top := _cy - h / 2.0
	c.draw_set_transform(_off, 0.0, Vector2.ONE)
	# 쾅 —— 만나는 순간 흰 번쩍임
	if t >= IN * 0.9 and t < IN + 0.14:
		var f := 1.0 - (t - IN * 0.9) / (0.14 + IN * 0.1)
		c.draw_rect(Rect2(0, top, w, h), Color(1, 1, 1, 0.55 * clampf(f, 0.0, 1.0)))
	if t < 0.06:
		return
	# ② 장수 얼굴 —— 크게(2.4배)에서 1배로 쾅, 조금 기운 액자
	var pa := _back_out((t - 0.1) / 0.3)
	var ps := lerpf(2.4, 1.0, pa)
	var pal := clampf((t - 0.1) / 0.08, 0.0, 1.0)
	var P := 118.0 * u
	var pc := _face_c()
	c.draw_set_transform(_off + pc, deg_to_rad(-3.0), Vector2(ps, ps))
	var box := Rect2(-P / 2.0, -P / 2.0, P, P)
	c.draw_rect(Rect2(box.position + Vector2(4, 5) * u, box.size), Color(0, 0, 0, 0.5 * pal))
	c.draw_rect(box.grow(3.0 * u), Color(_col, pal))
	if _tex != null:
		c.draw_texture_rect_region(_tex, box, _src, Color(1, 1, 1, pal))
	else:
		c.draw_rect(box, Color(DB.PAL.ink3, pal))
		var ch := (DB.person(unit) if DB.C.has(unit) else ("亡" if kind == "fall" else ("古" if kind == "item" else "?"))).substr(0, 1)
		c.draw_string(DB.font_display, Vector2(box.position.x, box.position.y + P * 0.72), ch, HORIZONTAL_ALIGNMENT_CENTER, P, int(P * 0.62), Color(_col, pal))
	c.draw_rect(box.grow(3.0 * u), Color(0, 0, 0, 0.7 * pal), false, 1.0)
	c.draw_set_transform(_off, 0.0, Vector2.ONE)
	# ③ 글 —— 「[긴급!]」 붉은 큰 글씨 + 윤곽, 아래 한 줄
	var ta := _ease_out((t - 0.18) / 0.22)
	if ta <= 0.0:
		return
	var tx := _x0 + 12.0 * u + P + 14.0 * u + (1.0 - ta) * 36.0 * u
	var avail := (w - _x0 * 2.0) - (12.0 * u + P + 14.0 * u) - 10.0 * u      # 슬라이드 중에도 같은 너비로 맞춘다 (줄 바꿈이 깜빡이지 않게)
	var lay := _fit(avail)
	var stack: bool = lay.stack
	var fs1 := int((26.0 if stack else 34.0) * u)
	var f1 := DB.title_font(fs1)
	var y1 := _cy + (-16.0 if stack else -4.0) * u
	var pulse := 0.5 + 0.5 * sin(t * 16.0)
	var rc := RED.lerp(Color("#ff8a70"), pulse * 0.35)
	var sc1 := 1.0 + 0.04 * pulse
	c.draw_set_transform(_off + Vector2(tx, y1), 0.0, Vector2(sc1, sc1))
	var head := "[멸망]" if kind == "fall" else ("[속보]" if kind == "item" else "[긴급!]")
	c.draw_string_outline(f1, Vector2.ZERO, head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs1, int(7.0 * u), Color(0, 0, 0, 0.9 * ta))
	c.draw_string(f1, Vector2.ZERO, head, HORIZONTAL_ALIGNMENT_LEFT, -1, fs1, Color(rc, ta))
	c.draw_set_transform(_off, 0.0, Vector2.ONE)
	var rows: Array = lay.rows
	for ri in rows.size():
		_draw_row(c, Vector2(tx, _cy + (float(lay.ys[ri])) * u), rows[ri], int(lay.fs[ri]), ta)


# ───────── 12/2 얇은 띠 ─────────

func _c_rect() -> Rect2:
	var h := C_H * _u
	return Rect2(_x0, C_TOP, size.x - _x0 * 2.0, h)


## 띠 바탕 —— 왼쪽에서 미끄러져 들어온다 (0.18초)
func _draw_c_band() -> void:
	var r := _c_rect()
	var e := _ease_out(t / 0.18)
	draw_set_transform(_off + Vector2(-(1.0 - e) * r.size.x, 0.0), 0.0, Vector2.ONE)
	draw_rect(Rect2(r.position + Vector2(0, 3), r.size), Color(0, 0, 0, 0.35))
	draw_polygon(PackedVector2Array([r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)]),
		PackedColorArray([Color("#3b0c0f", 0.94), Color("#3b0c0f", 0.94), Color("#16050a", 0.94), Color("#16050a", 0.94)]))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 2.0 * _u)), RED)
	draw_rect(Rect2(r.position + Vector2(0, r.size.y - 2.0 * _u), Vector2(r.size.x, 2.0 * _u)), RED)
	draw_set_transform(Vector2.ZERO)


## 얼굴 · [긴급!] · 한 줄 글
func _draw_c_top() -> void:
	var c := _top
	var u := _u
	var r := _c_rect()
	var e := _ease_out(t / 0.18)
	var a := clampf((t - 0.08) / 0.15, 0.0, 1.0)
	c.draw_set_transform(_off + Vector2(-(1.0 - e) * r.size.x, 0.0), 0.0, Vector2.ONE)
	var P := r.size.y + 6.0 * u
	var pop := lerpf(1.25, 1.0, _back_out((t - 0.1) / 0.25))
	var pc := Vector2(r.position.x + 8.0 * u + P / 2.0, r.get_center().y)
	var box := Rect2(pc - Vector2(P, P) * pop / 2.0, Vector2(P, P) * pop)
	c.draw_rect(box.grow(2.0 * u), Color(_col, a))
	if _tex != null:
		c.draw_texture_rect_region(_tex, box, _src, Color(1, 1, 1, a))
	else:
		c.draw_rect(box, Color(DB.PAL.ink3, a))
		var ch := (DB.person(unit) if DB.C.has(unit) else ("亡" if kind == "fall" else ("古" if kind == "item" else "?"))).substr(0, 1)
		c.draw_string(DB.font_display, Vector2(box.position.x, box.position.y + box.size.y * 0.74), ch, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, int(box.size.y * 0.62), Color(_col, a))
	var head := "[멸망]" if kind == "fall" else ("[속보]" if kind == "item" else "[긴급!]")
	var hf := int(17.0 * u)
	var f1 := DB.title_font(hf)
	var x := r.position.x + 8.0 * u + P + 10.0 * u
	var by := r.get_center().y + hf * 0.36
	c.draw_string_outline(f1, Vector2(x, by), head, HORIZONTAL_ALIGNMENT_LEFT, -1, hf, int(5.0 * u), Color(0, 0, 0, 0.9 * a))
	c.draw_string(f1, Vector2(x, by), head, HORIZONTAL_ALIGNMENT_LEFT, -1, hf, Color(RED.lerp(Color("#ff8a70"), 0.3), a))
	x += f1.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, hf).x + 8.0 * u
	var avail := r.end.x - 8.0 * u - x
	var fit := _c_fit(avail)
	_draw_row(c, Vector2(x, r.get_center().y + int(fit.fs) * 0.36), fit.row, int(fit.fs), a)
	c.draw_set_transform(Vector2.ZERO)


## 한 줄 글 —— 폭에 맞춰 글자를 줄이고(15 → 11), 그래도 길면 유저 이름을 …로
func _c_fit(avail: float) -> Dictionary:
	var u := _u
	var gold: Color = DB.PAL.gold.lightened(0.15)
	var nm: String = DB.C[unit].name if DB.C.has(unit) else unit
	var nc: Color = _col.lightened(0.28)
	var shown := who
	var fs := int(15.0 * u)
	var fmin := int(11.0 * u)
	var row := []
	while true:
		if kind == "item":
			row = [[shown, gold], [("이" if batchim(shown) else "가") + " 고대 아이템 ", DB.PAL.paper], ["「%s」" % tail, nc]]
		elif kind == "fall":
			row = [[shown, gold], ["의 나라가 무너졌다 · ", DB.PAL.paper], [tail, Color("#ff8a70")]]
		elif tail != "":
			row = [[shown, gold], ["의 ", DB.PAL.paper], [nm, nc], [("이" if batchim(nm) else "가") + " " + tail, DB.PAL.paper]]
		else:
			row = [[shown, gold], [("이" if batchim(shown) else "가") + " ", DB.PAL.paper], [nm, nc], [("을" if batchim(nm) else "를") + " 등용", DB.PAL.paper]]
		if more > 0:
			row.append([" 외 %d건" % more, Color(DB.PAL.paper, 0.75)])
		fs = int(15.0 * u)
		while fs > fmin and _row_w(row, fs) > avail:
			fs -= 1
		if _row_w(row, fs) <= avail or shown.length() <= 2:
			break
		shown = shown.substr(0, shown.length() - 2) + "…"
	return {"row": row, "fs": fs}


## 둘째 줄 글을 조각(유저 · 조사 · 장수 · 조사)으로 —— 유저 금색 · 장수 등급색 · 나머지 종이색. 한 줄에 너비를 맞춰 글자를 줄이고,
## 16(화면 400 기준) 밑으로 내려가야 하면 두 줄(유저가 / 장수를 등용)로 쪼갠다 [긴급!] 도 작게 위로. 두 줄로도 길면 유저 이름을 …로 줄인다
func _fit(avail: float) -> Dictionary:
	var nm: String = DB.C[unit].name if DB.C.has(unit) else unit
	var u := _u
	var gold: Color = DB.PAL.gold.lightened(0.15)
	var nc: Color = _col.lightened(0.28)
	if kind == "item":      # 11/13 고대 아이템 속보 —— 늘 두 줄: 「유저가 고대 아이템 획득」 / 「아이템 이름」(tail)
		var shown_i := who
		var fia := int(19.0 * u)
		var fib := int(19.0 * u)
		var fim := int(13.0 * u)
		var ria := []
		while true:
			ria = [[shown_i, gold], [("이" if batchim(shown_i) else "가") + " 고대 아이템 획득", DB.PAL.paper]]
			while fia > fim and _row_w(ria, fia) > avail:
				fia -= 1
			if _row_w(ria, fia) <= avail or shown_i.length() <= 2:
				break
			shown_i = shown_i.substr(0, shown_i.length() - 2) + "…"
		var rib := [["「%s」" % tail, nc]]
		while fib > fim and _row_w(rib, fib) > avail:
			fib -= 1
		return {"stack": true, "rows": [ria, rib], "fs": [fia, fib], "ys": [10.0, 34.0]}
	if kind == "fall":      # 멸망 —— 늘 두 줄: 「유저의 나라가 무너졌습니다」 / 「남은 군주 N명」
		var shown := who
		var fa := int(19.0 * u)
		var fb := int(17.0 * u)
		var fm := int(13.0 * u)
		var ra := []
		while true:
			ra = [[shown, gold], ["의 나라가 무너졌습니다", DB.PAL.paper]]
			while fa > fm and _row_w(ra, fa) > avail:
				fa -= 1
			if _row_w(ra, fa) <= avail or shown.length() <= 2:
				break
			shown = shown.substr(0, shown.length() - 2) + "…"
		var rb := [[tail, Color("#ff8a70")]]
		while fb > fm and _row_w(rb, fb) > avail:
			fb -= 1
		return {"stack": true, "rows": [ra, rb], "fs": [fa, fb], "ys": [10.0, 34.0]}
	var j1 := "이" if batchim(who) else "가"
	var j2 := ("을" if batchim(nm) else "를") + " 등용"
	if tail != "":
		j1 = "의"
		j2 = ("이" if batchim(nm) else "가") + " " + tail
	# 한 줄
	var one := [[who, gold], [j1 + " ", DB.PAL.paper], [nm, nc], [j2, DB.PAL.paper]]
	var fs := int(22.0 * u)
	var fmin := int(16.0 * u)
	while fs > fmin and _row_w(one, fs) > avail:
		fs -= 1
	if _row_w(one, fs) <= avail:
		return {"stack": false, "rows": [one], "fs": [fs], "ys": [30.0]}
	# 두 줄
	var shown := who
	var r1 := []
	var r2 := [[nm, nc], [j2, DB.PAL.paper]]
	var f1 := int(19.0 * u)
	var f2 := int(19.0 * u)
	var f3 := int(13.0 * u)
	while true:
		r1 = [[shown, gold], [("의" if tail != "" else ("이" if batchim(shown) else "가")), DB.PAL.paper]]
		while f1 > f3 and _row_w(r1, f1) > avail:
			f1 -= 1
		if _row_w(r1, f1) <= avail or shown.length() <= 2:
			break
		shown = shown.substr(0, shown.length() - 2) + "…"
	while f2 > f3 and _row_w(r2, f2) > avail:
		f2 -= 1
	return {"stack": true, "rows": [r1, r2], "fs": [f1, f2], "ys": [10.0, 34.0]}


func _row_w(pieces: Array, fs: int) -> float:
	var f := DB.title_font(fs)
	var w := 0.0
	for p in pieces:
		w += f.get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	return w


func _draw_row(c: Control, pos: Vector2, pieces: Array, fs: int, a: float) -> void:
	var u := _u
	var f := DB.title_font(fs)
	var x := pos.x
	for p in pieces:
		c.draw_string_outline(f, Vector2(x, pos.y), p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(5.0 * u), Color(0, 0, 0, 0.85 * a))
		c.draw_string(f, Vector2(x, pos.y), p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(p[1], a))
		x += f.get_string_size(p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
