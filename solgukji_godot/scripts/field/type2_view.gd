class_name Type2View
extends DotView
## 타입2 전장 (11/3 사용자: 삼국지11 스타일 그래픽을 더 디벨롭 —— '타입2' 로 부른다).
## 삼국지11 전투 지도처럼: 비스듬히 내려다본 채색 지도판 + 옅은 육각 격자, 부대는 작은 병사 인형 무리(진영색) +
## 뒤에 큰 깃발(성씨 한 글자, 등급색 테두리) + 아래 이름판(이름 · 병력 막대). 상태는 발밑 육각 칸으로(수몰 파랑 · 화상 주황 · 파갑 금 간 방패).
## 판정 · 움직임은 그대로(Squad · RtBattle), 그리기만 바꾼다 —— DotView 를 물려받아 War3D.flat 자리에 들어간다
## (이름표 · 피해 숫자 · 기술 범위는 DotView 처럼 map() 을 따라온다).

const TILT := 1.25             # 세로 배율 —— 11/6 사용자 "더 넓게": 세로 화면을 다 쓰도록 앞뒤 거리를 늘린다 (0.62 눌림 → 1.25 늘림)
const FIG := 17.0              # 병사 인형 크기 (px, 화면 —— 배율 1 기준) —— 11/6 보는 맛: 15 → 17
const FIG_MIN := 0.5           # 인형 크기 배율 하한 (배율 × 1.15 를 이 아래로 내리지 않는다) —— 11/7 대군을 멀리서 볼 때 0.6 → 0.5: 겹침을 줄인다 (간격은 2.6px 인데 인형이 10px 였다)
const T2_SPREAD := 1.0         # 11/7 군집 강체: 병사는 엔진 발자국을 그대로 채운다 (넓혀 그리던 1.35 는 RtBattle.FP_SPREAD 로 발자국에 들어갔다)
static var scatter := 1.0      # 11/7 흐트러짐 세기 (셰이더 scatter —— 점검용 tests/perf_probe --gscatter=0 이면 흐트러뜨리기 전 배치)
static var formation_preview := false # Opt-in visual study; no simulation changes.
var painting: Control
const PAINT_TILT := 0.72 # Ground seen obliquely, while figures stay upright.
const PAINT_PERSPECTIVE := 0.00048
## 전장 확대 · 따라가는 카메라 (Settings.zoom_cam, 사용자 "유닛이 작아 답답하다") —— 삽화 화면만. 전장 변환(_scale · _center · 투영)을 바꿔서 병사 · 장수 인형 ·
## 이펙트 · 이름표 위치가 모두 함께 움직인다 (스프라이트만 따로 키우지 않는다). 엔진 좌표 · 판정은 그대로.
##   시작: 빈 여백(옛 맞춤은 전장 폭 + 70 · 가장자리 20px)을 줄여 처음부터 더 크게. 이후: 살아 있는 부대(도망 · 사라진 부대 제외)의 범위에 맞춰 천천히 당긴다.
const ZOOM_PAD_DEPTH := 20.0   # 부대 앞뒤로 더 담는 전장 px (옛 25)
const ZOOM_PAD_WIDE := 8.0     # 부대 좌우로 더 담는 전장 px (옛 25 + 숲 띠 45 = 70 → 24 → 11/27 아래 독을 빼며 8) —— 이름표는 화면 안으로 당겨진다 (Hud._flat_token_pos)
const ZOOM_SIDE := 2.0         # 화면 좌우 여백 (화면 px, 옛 20 → 8 → 11/27 2)
const ZOOM_TOP := 80.0         # 11/27 위 병력 · 사기 막대 몫 (화면 px, 옛 90 —— 66 이면 맨 위 적 부대 그림 머리가 사기 막대 뒤로 들어갔다). 가로 화면은 높이가 배율을 정한다
const ZOOM_BOTTOM := 24.0      # 맨 아래 부대 이름표 몫 (옛 30)
const ZOOM_IN_MAX := 1.5       # 시작 화면 대비 당기는 한도 (후반에 부대가 줄어도 이 배율을 넘지 않는다 —— 이름표 · 병력 글씨가 서로 겹치지 않게)
const ZOOM_OUT_MAX := 1.12     # 시작 범위보다 넓게 벌어졌을 때 물러서는 한도 (옛 화면은 아예 안 물러났다)
const ZOOM_IN_RATE := 0.35     # 당길 때 따라가는 속도 (1/초 —— 시정수 약 3초: 멀미 없이 천천히)
const ZOOM_OUT_RATE := 2.0     # 부대가 범위 밖으로 나가려 할 때 물러서는 속도 (잘리기 전에 따라붙는다)
const ZOOM_PAN_RATE := 0.8     # 가운데 따라가는 속도
const ZOOM_FOLLOW := false     # 11/25 사용자: "카메라 안 움직이게" —— 시작 화면(여백을 줄여 키운 배율)에서 고정. true 면 살아 있는 부대 범위를 따라 당기고 물러선다 (1.2n)
## 11/28 사용자: "근접끼리 저기서 싸우는데 맞어?" —— 남는 세로 공간을 앞뒤 간격으로 늘려(세로 늘림 2.35배) 맞붙은 근접 부대가 화면에서 멀리 떨어져 보였다.
## 앞뒤로 늘리는 배율의 상한 —— 넘는 공간은 위아래 여백으로 남긴다
const STRETCH_MAX := 1.35
const ZOOM_COMMIT_PX := 0.5    # 화면에서 이만큼(px) 달라져야 새 시점으로 확정한다 (바닥 그림을 매 프레임 다시 그리지 않으려고 —— 눈에는 안 보이는 크기)
var _cam_ready := false
var _cam_base_sc := 1.0        # 시작 맞춤 배율 (당기기 · 물러서기 한도의 기준)
var _cam_size := Vector2.ZERO
var side_pad := 0.0            # 11/27 가로 화면 왼쪽 장수 카드 열 몫 (BattleView._place_cards) —— 양옆을 같은 폭만큼 비워 전장은 가운데 그대로
var _cam_pad := 0.0
var _cam_cur := []             # 지금 시점 [배율, 늘림, 원점, 가운데] (보간 중인 값)
var _cam_pose := []            # 마지막으로 확정한 [배율, 늘림, 원점, 가운데] —— 달라진 만큼만 갱신
var _painting_bounds := Rect2()
var _painting_points := PackedVector2Array()
var _painting_origin := Vector2(0.5, 0.5)
var _painting_stretch := 1.0 # Portrait framing independent of soldier scale.

static func painting_on() -> bool:
	return Settings.type2 and Settings.war_painting and not formation_preview
const HEX := 34.0              # 육각 한 칸 (전장 px)
const CLONES := 1              # 11/6 3차(목표: 휴대폰에서도 품질 그대로 대군): 묶음(단순한 인형 열둘) 하나 = 병사 하나 —— 화면 병사 수 4배, 그리는 칸은 1/3
const CLONES_SMALL := 2        # 병사가 SMALL_SQ 명보다 적은 부대(1일차 등)
const PACK := 12               # 묶음 그림 하나에 든 인형 수 (4 × 3)
const STRIDE := 16             # 멀티메시 버퍼 한 칸 —— 변환 8 + 색 4 + 사용자 4 (x: 아틀라스 왼쪽 0 = 장수 한 명, 0.5 = 묶음)
const SMALL_SQ := 12
const SIDE_PAD := 28.0         # 11/7 전장 가로 여백 (화면 px) —— 메달 반지름 26 + 2
const SCALE_MIN := 0.3         # 11/7 대군 20칸(폭 약 1020)이 논리 폭 400 에 들어오려면 0.34 쯤 —— 예전 하한 0.35 에 걸려 잘렸다
const CLONE_OFF := [Vector2(0, 0), Vector2(0.62, 0.42), Vector2(-0.58, 0.5), Vector2(0.1, 0.85), Vector2(-0.3, -0.45)]     # 인형 크기 대비 자리 (예전)
const CLONE_GRID := [Vector2(0, 0), Vector2(0.5, 0.5), Vector2(-0.5, 0.5), Vector2(0.5, -0.5), Vector2(-0.5, -0.5)]   # 대열 반 칸 단위 (오른쪽, 앞) —— 명세 1단계
## 1단계-3: 병종별 대열 모양 —— 가로 간격 배율. 창병 밀집, 궁병 산개, 책략계 호위 간격 (병사 수 · 판정은 그대로)
const FORM_SHAPE := {"창병": 0.9, "기병": 1.05, "궁병": 1.25, "도적": 1.1, "책사": 1.15, "유생": 1.15, "모사": 1.15}
const TEAM_A := Color("#4a8ae8")      # 11/6 묶음 인형은 작아서 색이 탁해진다 —— 밝게
const TEAM_B := Color("#ec4f3c")
const DRAB_COL := Color(0.46, 0.41, 0.34)      # 11/15 잡병의 바랜 옷 (진영색에 섞는다 —— 셰이더 type2_gpu 의 drab 과 같은 빛)

const BasicFx := preload("res://scripts/field/basic_fx.gd")
static var basic_fx := true    # 11/11 기본 행동 연출 (scripts/field/basic_fx.gd) —— 끄면 예전 화살 · 부적 점만 (점검 · 전후 비교용)
var bfx = BasicFx.new(self)    # 병종별 평타 · 돌격 · 사격 · 시전 연출 (등급 배율 표 BasicFx.TIER)
var _fig_tex: Texture2D
var _ground: ColorRect          # 바닥 —— 셰이더 지도 (shaders/type2_ground.gdshader, 11/6)
## 11/19 프레임(휴대폰 GPU): 바닥 셰이더는 화면 전체 픽셀마다 잡음(fbm)을 4~6번 돈다 —— 삽화 화면은 카메라가 고정이라 매 프레임 같은 그림이었다.
## 바닥을 작은 뷰포트(_ground_port)에 한 번만 그려 두고 화면에는 그 그림(_ground_view) 한 장을 깐다. 값(가운데 · 배율 · 크기 · 무늬)이 바뀔 때만 다시 그린다
var _ground_port: SubViewport
var _ground_view: TextureRect
var _ground_sig := []           # 지난번에 그린 값 —— 같으면 다시 그리지 않는다
var _ground_again := 0          # 11/24 값이 바뀐 뒤 바닥을 몇 프레임 더 그린다 (첫 전투 지형 빠짐)
var _ground_rev := 0            # 무늬(_roll_ground · detail)가 바뀌면 올린다
const GROUND_MAX_PX := 2048     # 바닥 그림 긴 변 상한 (화면 px)
var _under: Under               # 병사 아래 층 —— 부대 바닥 · 흙먼지 · 상태 칸 · 기술 범위
var _mid_y := 0.0


func _ready() -> void:
	super._ready()
	_fig_tex = _make_atlas()
	_mm.texture = _fig_tex
	_mm.multimesh.instance_count = 0
	_mm.multimesh.use_custom_data = true
	var fm := ShaderMaterial.new()
	fm.shader = Shader.new()
	fm.shader.code = FIG_SHADER
	_mm.material = fm
	_ground = ColorRect.new()
	_ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ground.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/type2_ground.gdshader")
	_ground.material = mat
	_ground_port = SubViewport.new()
	_ground_port.disable_3d = true
	_ground_port.transparent_bg = false
	_ground_port.gui_disable_input = true
	_ground_port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_ground_port.size = Vector2i(8, 8)
	add_child(_ground_port)
	_ground_port.add_child(_ground)
	_ground_view = TextureRect.new()
	_ground_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ground_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ground_view.stretch_mode = TextureRect.STRETCH_SCALE
	_ground_view.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_ground_view.texture = _ground_port.get_texture()
	_ground_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_ground_view)
	move_child(_ground_view, 0)
	_scenery = BattlefieldScenery.new()
	_scenery.view = self
	_scenery.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scenery.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scenery.clip_contents = true
	add_child(_scenery)
	move_child(_scenery, 1)
	_under = Under.new()
	_under.v = self
	_under.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_under.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_under)
	move_child(_under, 2)
	painting = preload("res://scripts/field/war_painting.gd").new()
	painting.v = self
	painting.visible = painting_on()
	add_child(painting)
	mat.set_shader_parameter("painting_ground", load("res://assets/war_painting/ground_01.png"))
	if formation_preview:
		var preview := FormationPreview.new()
		preview.v = self
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(preview)


func setup() -> void:
	_paint = painting_on()
	_areas.clear()      # 11/19 지난 전투의 범위 표시를 걷는다 —— 시계가 0 으로 돌아가 끝나지 않은 채 보이지 않게 계속 그려져, 전투를 볼수록 쌓였다 (24전투 뒤 프레임 2.7배)
	_painting_bounds = Rect2()
	_painting_points.clear()
	_cam_ready = false
	_cam_pose = []
	if painting != null:
		painting.reset()
		painting.visible = painting_on()
	_mm.visible = not painting_on() and not formation_preview
	_camp_cache.clear()
	super.setup()
	_grade.clear()
	for sq: Squad in field.order:
		_grade[sq.key] = grade_of(sq)
		var base := TEAM_A if sq.camp == "A" else TEAM_B
		_col[sq.key] = base.lightened(0.06 * (int(sq.row.slot) % 3)) if sq.tier < 6 else base.lerp(DB.TIER[sq.tier].c, 0.25)
		var drab := float(GRADE[_g(sq)][G_DRAB]) if grade_on else 0.0      # 11/15 낮은 단계 —— 날아가는 병사도 바랜 옷 (셰이더와 같은 빛)
		if drab > 0.0:
			_col[sq.key] = _col[sq.key].lerp(DRAB_COL, 0.55 * drab)
	# 11/22 매복 지형 —— 진형 바깥 좌우(전장 y)를 숲 · 바위 띠로. 진형 자리(시작 위치)의 바깥 끝에서부터
	# 12/1 엔진과 한 곳에서 계산 (RtBattle.forest_band —— 도적은 이 숲 띠 안에서 빠르게 달린다)
	var band := RtBattle.forest_band(field.order)
	_mid_y = band.x
	cover_ext = band.y if band.y != INF else 0.0
	var men := 0
	for sq: Squad in field.order:
		men += sq.soldiers.size()
	_set_budget()
	_lv_floor = _floor_for(men)      # 바닥 단계는 전투 병사 수 그대로 (먼지 · 바닥 · 30Hz 같은 부수 비용은 병사 수를 따른다)
	load_lv = _lv_floor      # 지난 전투의 단계를 이어 쓰지 않는다 (작은 전투가 큰 전투 단계로 시작했다)
	if _paint:
		# 11/19 삽화 전용 —— 옛 군집 병사 수(만 명대)로 바닥 단계를 4 로 잡던 것을 없앤다 (삽화는 300명 안팎). 바닥은 0.
		# 휴대폰은 2단계(삽화 · HUD 갱신 30Hz, 화면은 60Hz)에서 시작해 프레임이 남으면 내려간다 —— 무거운 채 시작해 몇 초 버벅인 뒤에야 올라가지 않게
		_lv_floor = 0
		load_lv = 2 if _mobile() else 0
	_ft = 1.0 / 60.0
	_lv_hold = 2.0           # 처음 2초는 셰이더 · 노드 준비로 튀므로 보지 않는다
	_down_hold = 4.0
	_roll_ground()
	var gm0: ShaderMaterial = _ground.material
	_ground_rev += 1
	gm0.set_shader_parameter("detail", 0.0 if _lv_floor >= 3 else 1.0)
	gm0.set_shader_parameter("cover_y", cover_ext + 8.0 if _paint else 9999.0)
	if _paint:
		var xs := Vector2(INF, -INF)
		for sq: Squad in field.order:
			xs = Vector2(minf(xs.x, sq.pos.x - sq.hd0), maxf(xs.y, sq.pos.x + sq.hd0))
		_scenery.add_cover(hash(str(_ground_rev) + str(cover_ext)), _mid_y, cover_ext, xs)      # 대군이면 바닥 잡음을 2옥타브로 (전투 내내 같아 깜빡이지 않는다)
	_reset_feel()
	_setup_tac()
	_build_gpu()


## 전장 px → 화면 px —— DotView 처럼 아군 아래 · 적 위, 세로를 TILT 만큼 눌러 비스듬히
## 11/19 프레임: map · depth_scale 은 한 프레임에 수천 번 불린다 —— 화풍 확인(정적 함수 · 설정 읽기)을 _process 가 한 번 정한 값으로
var _paint := true
var _scenery: BattlefieldScenery
## 11/22 매복 · 우회 표현 —— 진형 바깥 좌우 띠(숲 · 바위)를 지나는 부대의 그늘 정도 (0~1). 화면 전용, 보이는 자리만 읽는다
var cover_ext := INF           # 가운데(_mid_y)에서 진형 바깥 끝까지 (전장 y)
const COVER_PAD := 45.0        # 삽화 맞춤에서 좌우로 더 담는 띠 (전장 px) —— 숲 가장자리가 화면에 보이게
func cover_target(sq: Squad) -> float:
	if not _paint or cover_ext == INF:
		return 0.0
	return RtBattle.forest_amt(sq.pos.y, sq.hw, Vector2(_mid_y, cover_ext))      # 12/1 엔진 숲 띠와 같은 식
func map(p: Vector2) -> Vector2:
	var d := p - _center - _jit
	if _paint:
		return size * _painting_origin + Vector2(d.y, -d.x * PAINT_TILT * _painting_stretch) * (_scale / maxf(0.35, 1.0 + d.x * PAINT_PERSPECTIVE))
	return size * 0.5 + Vector2(d.y, -d.x * TILT) * _scale


func depth_scale(p: Vector2) -> float:
	if not _paint:
		return 1.0
	return 1.0 / maxf(0.35, 1.0 + (p.x - _center.x - _jit.x) * PAINT_PERSPECTIVE)


func unmap(screen: Vector2) -> Vector2:
	if not painting_on():
		var local := (screen - size * 0.5) / _scale
		return _center + _jit + Vector2(-local.y / TILT, local.x)
	var local := (screen - size * _painting_origin) / _scale
	local.y /= _painting_stretch
	var x := -local.y / maxf(0.12, PAINT_TILT + PAINT_PERSPECTIVE * local.y)
	return _center + _jit + Vector2(x, local.x * (1.0 + x * PAINT_PERSPECTIVE))


## 살아 있는 부대 범위에 맞춘 카메라 한 걸음 (now = 보간 없이 바로) —— _feel_step 이 매 프레임 부르고, 크기 · 방향이 바뀌면 처음 맞춤도 이걸 쓴다
func _cam_extent(sq: Squad) -> Vector2:
	return Vector2(sq.hd0 + ZOOM_PAD_DEPTH, sq.hw + ZOOM_PAD_WIDE)


## 살아 있는 부대 모두를 담는 시점(배율 · 늘림 · 원점 · 가운데)을 구한다 —— 부대마다 꼭짓점 넷을 옛 _fit_painting 과 같은 식으로 투영해 잰다 (범위 사각형 꼭짓점으로 재면 투영 때문에 크게 잡힌다)
## only_alive: false 면 전 부대 (시작 맞춤)
func _cam_goal(only_alive: bool, base_sc := 0.0) -> Array:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sq: Squad in field.order:
		if only_alive and (not sq.alive or sq.state == "gone" or sq.state == "flee"):
			continue
		var e := _cam_extent(sq)
		lo = lo.min(sq.pos - e)
		hi = hi.max(sq.pos + e)
	if lo.x == INF:
		return []
	var cen := (lo + hi) * 0.5
	var plo := Vector2(INF, INF)
	var phi := Vector2(-INF, -INF)
	for sq: Squad in field.order:
		if only_alive and (not sq.alive or sq.state == "gone" or sq.state == "flee"):
			continue
		var e := _cam_extent(sq)
		for side in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
			var d: Vector2 = sq.pos + e * side - cen
			var pr := Vector2(d.y, -d.x * PAINT_TILT) / (1.0 + d.x * PAINT_PERSPECTIVE)
			plo = plo.min(pr)
			phi = phi.max(pr)
	var span := phi - plo
	var top := ZOOM_TOP      # 위 상태줄 · 병력 막대 몫
	var bottom := ZOOM_BOTTOM
	var avail := Vector2(maxf(1.0, size.x - (ZOOM_SIDE + side_pad) * 2.0), maxf(1.0, size.y - top - bottom))
	var sc := minf(avail.x / maxf(span.x, 1.0), avail.y / maxf(span.y, 1.0))
	if base_sc > 0.0:
		sc = clampf(sc, base_sc / ZOOM_OUT_MAX, base_sc * ZOOM_IN_MAX)
	var stretch := clampf(avail.y / maxf(span.y * sc, 1.0), 1.0, STRETCH_MAX)
	var org := (Vector2(ZOOM_SIDE + side_pad, top) + (avail - Vector2(span.x, span.y * stretch) * sc) * 0.5 - Vector2(plo.x, plo.y * stretch) * sc) / size.max(Vector2.ONE)
	return [sc, stretch, org, cen]


## 지금 시점에서 살아 있는 부대 발 자리가 화면(좌우 · 위 띠 아래)을 벗어나는가
func _cam_clips(sc: float, stretch: float, org: Vector2, cen: Vector2) -> bool:
	var po := size * org
	for sq: Squad in field.order:
		if not sq.alive or sq.state == "gone" or sq.state == "flee":
			continue
		var d := sq.pos - cen
		var q := po + Vector2(d.y, -d.x * PAINT_TILT * stretch) * (sc / maxf(0.35, 1.0 + d.x * PAINT_PERSPECTIVE))
		var k := sc / maxf(0.35, 1.0 + d.x * PAINT_PERSPECTIVE)
		if q.x - sq.hw * k < 2.0 + side_pad or q.x + sq.hw * k > size.x - 2.0 - side_pad or q.y < 70.0 or q.y > size.y - 6.0:
			return true
	return false


func _cam_fit(dt: float, now := false) -> void:
	if field == null or field.order.is_empty():
		return
	if _cam_ready and (size != _cam_size or side_pad != _cam_pad):      # 창 크기 · 방향 · 옆 카드 열이 바뀌면 시작 맞춤을 다시 잡는다 (한도 기준이 낡지 않게)
		_cam_ready = false
	if not _cam_ready:
		_cam_size = size
		_cam_pad = side_pad
		var g0 := _cam_goal(false)
		if g0.is_empty():
			return
		_cam_base_sc = g0[0]
		_cam_cur = g0
		_cam_ready = true
		_cam_pose = []
		now = true
	var goal: Array = _cam_goal(true, _cam_base_sc) if ZOOM_FOLLOW else _cam_cur      # 고정이면 시작 맞춤 그대로 (창 크기가 바뀌면 위에서 다시 잡는다)
	if goal.is_empty():
		goal = _cam_cur
	if now:
		_cam_cur = goal
	elif dt > 0.0:
		# 지금 시점이 부대를 자르려 하면 빠르게 물러서고 (잘리기 전에), 아니면 느리게 당긴다
		var fast: bool = _cam_clips(_cam_cur[0], _cam_cur[1], _cam_cur[2], _cam_cur[3])
		var zooming_out: bool = float(goal[0]) < float(_cam_cur[0])
		var k := 1.0 - exp(-dt * (ZOOM_OUT_RATE if (fast or zooming_out) else ZOOM_IN_RATE))
		var kp := 1.0 - exp(-dt * (ZOOM_OUT_RATE if fast else ZOOM_PAN_RATE))
		_cam_cur = [lerpf(_cam_cur[0], goal[0], k), lerpf(_cam_cur[1], goal[1], k), Vector2(_cam_cur[2]).lerp(goal[2], k), Vector2(_cam_cur[3]).lerp(goal[3], kp)]
	var sc: float = _cam_cur[0]
	var stretch: float = _cam_cur[1]
	var org: Vector2 = _cam_cur[2]
	var cen: Vector2 = _cam_cur[3]
	if not now and not _cam_pose.is_empty():
		var old: Array = _cam_pose
		var px := maxf(absf(sc / float(old[0]) - 1.0) * size.x, absf(stretch / float(old[1]) - 1.0) * size.y)
		px = maxf(px, ((org - Vector2(old[2])) * size).length())
		px = maxf(px, (cen - Vector2(old[3])).length() * sc)
		if px < ZOOM_COMMIT_PX:
			return
	_cam_pose = [sc, stretch, org, cen]
	_scale = sc
	_want_scale = sc
	_base_scale = sc
	_painting_stretch = stretch
	_painting_origin = org
	_center = cen
	_want_center = cen
	_jit = Vector2.ZERO


func _fit_painting() -> void:
	if Settings.zoom_cam:
		_cam_fit(0.0, true)
		return
	# Fit the initial battlefield once, not the shrinking set of survivors.
	# A retreat or routed front must leave visible empty ground instead of zooming in.
	if not _painting_bounds.has_area():
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for sq: Squad in field.order:
			var extent := Vector2(sq.hd0 + 25.0, sq.hw + 25.0 + COVER_PAD)
			lo = lo.min(sq.pos - extent)
			hi = hi.max(sq.pos + extent)
			for side in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
				_painting_points.append(sq.pos + extent * side)
		if lo.x == INF:
			return
		_painting_bounds = Rect2(lo, hi - lo)
	_center = _painting_bounds.get_center()
	_want_center = _center
	_jit = Vector2.ZERO
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for corner in _painting_points:
		var d: Vector2 = corner - _center
		var projected := Vector2(d.y, -d.x * PAINT_TILT) / (1.0 + d.x * PAINT_PERSPECTIVE)
		lo = lo.min(projected)
		hi = hi.max(projected)
	var span := hi - lo
	var top := 90.0 # Room for strength and morale; avoid wasting portrait depth.
	var bottom := 30.0
	var available := Vector2(maxf(1.0, size.x - 40.0 - side_pad * 2.0), maxf(1.0, size.y - top - bottom))
	_scale = minf(available.x / maxf(span.x, 1.0), available.y / maxf(span.y, 1.0))
	_want_scale = _scale
	_base_scale = _scale
	# Keep figure size and horizontal fit, but use the available vertical stage.
	# This is presentation framing, not a change to deployment or battle distances.
	_painting_stretch = clampf(available.y / maxf(span.y * _scale, 1.0), 1.0, STRETCH_MAX)
	lo.y *= _painting_stretch
	span.y *= _painting_stretch
	_painting_origin = (Vector2(20.0 + side_pad, top) + (available - span * _scale) * 0.5 - lo * _scale) / size.max(Vector2.ONE)


func _fit(now := false) -> void:
	if painting_on():
		_fit_painting()
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for sq: Squad in field.order:
		if not sq.alive or sq.state == "gone" or sq.state == "flee":
			continue
		var r := maxf(sq.depth(), sq.hw * 2.0) * 0.3 * T2_SPREAD      # 11/6 사용자: 더 넓게 —— 부대 한가운데만 담고 화면을 꽉 채운다 (앞뒤)
		# 11/7 대군(4행 5열 · 열 간격 210 → 폭 840): 좌우(화면 가로 = 전장 y)는 부대 몸통 전체(hw)를 담는다 —— 논리 폭 400 휴대폰에서 양 끝 부대가 화면 밖으로 나갔다.
		# 판정 · 자리는 그대로, 배율만 줄어든다 (3열 진형은 전과 거의 같다)
		var rw := sq.hw * T2_SPREAD
		lo = lo.min(sq.pos - Vector2(r, rw))
		hi = hi.max(sq.pos + Vector2(r, rw))
	if lo.x == INF:
		return
	var span := hi - lo
	# 가로 여백 28 = 메달 반지름 26 + 2 (끝 부대의 메달까지 안에) —— 세로 여백 75 는 위 상태줄 · 아래 카드 줄 몫
	var s := minf((size.x - SIDE_PAD * 2) / maxf(span.y, 1.0), (size.y - 75.0 * 2) / maxf(span.x * TILT, 1.0))
	_want_scale = clampf(s, SCALE_MIN, 3.0)
	_want_center = (lo + hi) * 0.5
	_base_scale = _want_scale
	if _focus_on():
		_want_scale = clampf(_base_scale * float(_focus.mul), 0.35, 4.0)
		_want_center = _focus.c
	if now:
		_scale = _want_scale
		_center = _want_center


## 부하 조절 (11/6 목표 · 11/7 병사 수 기준 추가) —— 실제 프레임 시간을 지켜보다 무거우면 단계를 올리고, 병사가 많은 전투는 처음부터
## 올린 단계로 시작한다(바닥 단계). 계산 · 판정 병사 수는 줄이지 않는다 (settings.gd 11/6 원칙) —— 그리는 인스턴스 · 부수 연출만 줄인다.
## 0 그대로 · 1 전선 먼지 · 이동 먼지 · 불티를 줄이고 바닥 층을 3프레임마다 · 2 + 2D 연출 상한 낮춤 · HUD 를 30Hz 로(battle_view) · 화살 · 부적 연출 끔
## 3 + 겹쳐 보이는 부대(화면 병사 간격 < LOD_PX)의 안쪽 병사를 2명당 1명만 그린다(셰이더 lod 1) · GPU 병사 동작 30Hz(War3D._gpu_sync 를
##     두 프레임에 한 번) · 군기 하나씩 · 바닥 층 4프레임마다 · 연출 층 30Hz
## 4 + 모든 부대의 안쪽 병사 2명당 1명(lod 2)
## 바닥 단계 (병사 수, LOD_MEN): PC 8,000 → 3 · 12,000 → 4, 휴대폰은 더 일찍 6,000 → 3 · 9,000 → 4. 프레임 시간이 무거우면 그 위로 더 올라간다.
## 바닥 단계 3 이상이면 바닥 잡음도 2옥타브 (setup), 3D 전장이면 병사 그림자를 끈다 (War3D._gpu_build)
const LOD_MEN := [[8000, 12000], [6000, 9000]]     # [PC, 휴대폰] × [3단계, 4단계] 문턱 (전투의 병사 수)
const LOD_PX := 4.0                                 # 화면에서 병사 간격이 이 px 보다 좁으면 '겹친 부대'
const LV_MAX := 4
const LV_UP := [1.0 / 40.0, 1.0 / 52.0]            # [PC, 휴대폰] 프레임 시간이 이보다 길면 한 단계 올린다 (휴대폰은 60fps 를 지키려 일찍)
const LV_DOWN := 1.0 / 57.0                         # 이보다 짧으면 한 단계 내린다 (바닥 단계까지)
var load_lv := 0
var _gate := {}                # 11/19 격프레임 갱신을 실제 경과 시간으로 (gate)
var _lv_floor := 0             # 이 전투의 바닥 단계 (병사 수로 setup 이 정한다)
var _ft := 1.0 / 60.0
var _lv_hold := 0.0
var _down_hold := 4.0          # 내린 뒤 곧 다시 올리면(오르내림 반복) 다음 내리기를 두 배씩 늦춘다 (최대 30초)
var _down_at := -99.0
var drawn_figs := 0            # 지난 프레임에 그린 인형 수 (묶음 × PACK) —— 성능 표시용
var gpu_shown := 0             # 지난 프레임에 그린 GPU 병사 인스턴스 수 (LOD 로 줄인 뒤) —— 성능 표시 · 점검용
static var force_lv := -1      # 점검용 (tests/perf_probe --lv=N) —— 부하 조절 단계를 고정한다 (-1 이면 자동)
static var lod_on := true      # 점검용 (--lod=0) —— 병사 수 LOD 끔 (전후 비교)
static var budget_on := true   # 점검용 (--budget=0) —— 병사 표시 예산 끔 (전후 비교)
var draw_keep := 1.0           # 예산 때문에 그리는 병사 비율 (1 = 다 그림) —— 전투마다 setup 이 정한다
var draw_grow := 1.0           # 줄인 비율에 따른 인형 배율 (1~1.35)
var draw_dark := 0.0           # 줄인 비율에 따른 진영색 짙기 (0~1)
static var mobile_test := false     # 점검용 (--mobile=1) —— PC 에서 휴대폰 문턱으로
## 11/12 후반 프레임 · 고급 병사 (사용자 "후반 전투 프레임이 떨어진다 · 병사 수를 줄이고 고급 병종처럼") —— 화면만:
##   등급이 높을수록 부대당 그리는 인형을 줄이고(TIER_KEEP, 예산 keep 에 곱한다) 남은 인형을 크게(TIER_GROW) · 장식한다(_deco).
##   안 그리는 병사는 GPU 인스턴스에서 아예 뺀다(_build_gpu) —— 정점 셰이더도 돌지 않는다. 계산 병사 · 병력 · 판정은 그대로
##   11/15 등급별 비율 · 배율(TIER_KEEP · TIER_GROW)은 병사 단계 표 GRADE 의 G_KEEP · G_GROW 칸으로 옮겼다 (값은 그대로, 잡병만 0.88 배로 작게)
const GROW_CAP := 1.75         # 예산 grow × 등급 배율의 상한
const DECO_ACCENT := {6: Color("#45c8f5"), 7: Color("#ff8a1c"), 8: Color("#e8323c")}     # 투구 깃털 · 등 깃발 천 (신화는 붉은 기에 금테)
const DECO_GLOW := {6: Color("#45c8f5"), 7: Color("#ff9a2c"), 8: Color("#ffd23a")}       # 발밑 · 둘레 기운 (불멸 · 신화만)
static var tier_fig := true    # 점검용 (--tierfig=0) —— 등급별 인형 줄이기 · 장식 끔 (전후 비교)

## 11/15 병사 단계 (사용자 "병력이 n명 이상이거나 등급이 특정 등급 이상일 때 병종을 더 강하게 보이도록 —— 약한 등급의 병사들이 펑펑 날아가는 게 납득되도록")
## 화면만 바꾼다 (판정 · 병력 · 난수와 무관). 문턱과 표현을 이 표 하나에 모았다 —— 숫자만 고치면 된다.
##   단계 = 등급으로 정한 단계와 병력(전투 시작 병력 Squad.max)으로 정한 단계 중 높은 쪽. 다만 병력만으로는 등급 단계보다 한 단계까지만 오른다. 기인은 근위부터.
##   문턱 근거(11/15 자동 진행 실측): 고급 900 · 희귀 2,100~2,950 · 전설 8,300~9,300 · 초월 26,500~43,800 · 불멸 37,000~53,000 · 신화 60,000 이상
##   칸: 이름 · 등급 문턱 · 병력 문턱 · 그리는 비율(예전 TIER_KEEP) · 인형 배율(예전 TIER_GROW) · 장식 단계(0 없음 · 1 금 투구 · 띠 · 깃털 · 2 + 금테 · 등 깃발 · 둘레 빛)
##       · 흐트러짐(1 보통 · 클수록 대열이 헝클어지고 작을수록 줄이 반듯) · 바랜 옷(0~1 누더기 빛) · 쇠 빛(은빛 투구 + 훑고 지나가는 번쩍임 0~1)
##       · 군기 단계(0 낡은 삼각기 하나 · 1 삼각기 · 2 삼각기 둘 · 3 + 금테 대장기 · 4 + 긴 대장기와 꼬리 · 5 + 금 창끝과 꼬리 둘) · 발밑 기운(0~1)
##       · 평타 무게(평타에도 적 병사가 튕겨 나가는 세기, 예전 불멸 0.5 · 신화 0.8)
## 낮은 품질(Settings.quality 0)은 값싼 것만: 옷 빛 · 인형 크기 · 대열 흐트러짐 · 장식. 번쩍임 · 대장기 · 발밑 기운 · 단계 차 날리기는 뺀다 (_rich)
const G_NAME := 0
const G_TIER := 1
const G_TROOPS := 2
const G_KEEP := 3
const G_GROW := 4
const G_DECO := 5
const G_LOOSE := 6
const G_DRAB := 7
const G_SHEEN := 8
const G_FLAG := 9
const G_AURA := 10
const G_HIT := 11
const GRADE := [
	["잡병", 0, 0.0,     1.0,  0.88, 0, 1.6,  0.6, 0.0, 0, 0.0,  0.0],
	["정병", 4, 2000.0,  1.0,  1.0,  0, 1.15, 0.2, 0.0, 1, 0.0,  0.0],
	["정예", 5, 8000.0,  0.8,  1.08, 0, 0.75, 0.0, 0.7, 2, 0.0,  0.0],
	["근위", 6, 25000.0, 0.6,  1.2,  1, 0.5,  0.0, 0.85, 3, 0.35, 0.0],
	["철위", 7, 45000.0, 0.45, 1.32, 2, 0.35, 0.0, 1.0, 4, 0.7,  0.5],
	["신병", 8, 60000.0, 0.38, 1.4,  2, 0.25, 0.0, 1.0, 5, 1.0,  0.8],
]
const KIIN_GRADE := 3          # 기인은 등급 · 병력과 상관없이 이 단계부터
const HIT_PER_GRADE := 0.2     # 평타 날리기 —— 친 쪽이 한 단계 높을 때마다 더하는 세기
const HIT_MIN := 0.4           # 이 세기부터 평타에도 병사가 튕겨 나간다 (단계 차 2 부터)
const HIT_SKILL_MUL := 0.15    # 기술 · 고유기 날리기 —— 단계 차 하나마다 배율 (0.7~1.6 안에서)
static var grade_on := true    # 점검용 (tests/grade_shot --grade=0) —— 끄면 11/12 표현(등급만 · 흐트러짐 · 바랜 옷 · 쇠 빛 · 대장기 · 기운 · 단계 차 날리기 없음)


## 부대의 병사 단계 (GRADE 의 줄 번호) —— 등급 · 시작 병력으로. 전투 내내 같다
static func grade_of(sq) -> int:
	var gt := 0
	var gn := 0
	for i in GRADE.size():
		if sq.tier >= int(GRADE[i][G_TIER]):
			gt = i
		if grade_on and float(sq.max) >= float(GRADE[i][G_TROOPS]):
			gn = i
	var g := maxi(gt, mini(gn, gt + 1))
	if DB.C.has(sq.cid) and DB.is_kiin(sq.cid):
		g = maxi(g, KIIN_GRADE)
	return g


## 값비싼 단계 표현(번쩍임 · 대장기 · 발밑 기운 · 단계 차 날리기)을 쓸까 —— 낮은 품질에서는 뺀다
static func _rich() -> bool:
	return grade_on and Settings.quality >= 1


## 평타 날리기 세기 —— 친 부대의 평타 무게 + 단계 차. HIT_MIN 아래면 날리지 않는다(0)
static func hit_power(a, d) -> float:
	var ga := grade_of(a)
	var p := float(GRADE[ga][G_HIT])
	if _rich():
		p += HIT_PER_GRADE * float(maxi(0, ga - grade_of(d)))
	return p if p >= HIT_MIN else 0.0


## 기술 · 고유기 날리기 배율 —— 높은 단계가 낮은 단계를 치면 더 멀리, 반대면 덜
static func hit_skill_mul(a, d) -> float:
	if not _rich():
		return 1.0
	return clampf(1.0 + HIT_SKILL_MUL * float(grade_of(a) - grade_of(d)), 0.7, 1.6)


## 이 전투의 부대별 단계 (setup 이 한 번 정한다 —— 매 프레임 표를 훑지 않는다)
var _grade := {}
func _g(sq: Squad) -> int:
	return _grade.get(sq.key, 0)


## 이 부대에서 그리는 병사 비율 (예산 × 단계)
func _keep_of(sq: Squad) -> float:
	return draw_keep * (float(GRADE[_g(sq)][G_KEEP]) if tier_fig else 1.0)


## 장식 단계 —— 0 평범(정예 이하) · 1 근위 · 기인(금 투구 · 금 띠 · 짧은 깃털) · 2 철위 · 신병(+ 금 테두리 · 긴 깃털 · 등 깃발 · 둘레 발광)
func _deco(sq: Squad) -> int:
	if not tier_fig:
		return 0
	return int(GRADE[_g(sq)][G_DECO])


## 장식 색(깃털 · 깃발 천) · 기운 색 —— 불멸 · 신화 · 초월은 정해 둔 색, 기인은 기인색, 병력으로 올라온 부대는 제 등급색
func _accent_of(sq: Squad) -> Color:
	if DECO_ACCENT.has(sq.tier):
		return DECO_ACCENT[sq.tier]
	return DB.KIIN_COL if DB.is_kiin(sq.cid) else DB.TIER.get(sq.tier, {}).get("c", Color.WHITE)


func _glow_of(sq: Squad) -> Color:
	return DECO_GLOW.get(sq.tier, _accent_of(sq))


static func _mobile() -> bool:
	return mobile_test or OS.has_feature("mobile")


## 11/9 병사 표시 예산 (setup) —— 그릴 병사(장수 뺀 전체)가 상한을 넘으면 모든 부대에서 같은 비율만 그린다 (부대 몫 = 원래 그릴 수 × 비율).
## 줄인 비율 r = 1 - keep 이 클수록 인형 최대 1.35배 · 진영색 짙게 (r 0.7 에서 최대, 부드럽게). 부하 조절 단계는 이 뒤 남은 병사 기준으로 (_shown_of)
func _set_budget() -> void:
	var drawn := 0
	for sq: Squad in field.order:
		drawn += maxi(0, sq.soldiers.size() - (1 if sq.general != null else 0))
	var cap := int(Settings.DRAW_BUDGET[1 if _mobile() else 0])
	draw_keep = 1.0
	if budget_on and drawn > cap:
		draw_keep = float(cap) / float(drawn)
	var k := smoothstep(0.0, 0.7, 1.0 - draw_keep)
	draw_grow = 1.0 + (Settings.DRAW_GROW_MAX - 1.0) * k
	draw_dark = k


## 병사 수로 바닥 단계를 정한다 (setup)
func _floor_for(men: int) -> int:
	var th: Array = LOD_MEN[1 if _mobile() else 0]
	if men >= int(th[1]):
		return 4
	if men >= int(th[0]):
		return 3
	return 0


func _load_step(dt: float) -> void:
	var real := Performance.get_monitor(Performance.TIME_PROCESS)
	_ft = lerpf(_ft, minf(maxf(dt, real), 1.0 / 15.0), 0.05)      # 한 프레임 튐(셰이더 준비 · 고유기 컷인)이 단계를 끌어올리지 않게 상한
	if force_lv >= 0:
		load_lv = force_lv
		return
	_lv_hold -= dt
	if _lv_hold > 0.0:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if _ft > float(LV_UP[1 if _mobile() else 0]) and load_lv < LV_MAX:
		load_lv += 1
		_lv_hold = 2.0
		if now - _down_at < 6.0:      # 방금 내렸다가 다시 올린다 —— 다음 내리기를 늦춘다 (먼지 · HUD 가 몇 초마다 켜졌다 꺼지지 않게)
			_down_hold = minf(_down_hold * 2.0, 30.0)
	elif _ft < LV_DOWN and load_lv > _lv_floor:
		load_lv -= 1
		_lv_hold = _down_hold
		_down_at = now


## 11/19 부하 단계의 '몇 프레임에 한 번' 을 실제 경과 시간으로 —— 갱신 주기 period(초)가 지났으면 true.
## 프레임 홀짝으로 건너뛰면 호출이 120Hz 인 기기는 60Hz, 20Hz 로 버벅이는 기기는 10Hz 로 또 반이 된다.
## 이제는 호출이 목표보다 느리면 매번 갱신한다. 4ms 여유는 60Hz 호출의 흔들림(16.4 + 16.6ms)이 한 번 더 건너뛰지 않게.
func gate(slot: String, dt: float, period: float) -> bool:
	var acc: float = float(_gate.get(slot, 1e9)) + dt
	if acc + 0.004 < period:
		_gate[slot] = acc
		return false
	_gate[slot] = 0.0
	return true


## 셰이더 LOD 단계 (0 · 1 · 2) —— 부하 단계 3 → 1, 4 → 2
func _lod() -> int:
	if not lod_on:
		return 0
	if draw_keep < 1.0 and load_lv <= _lv_floor:      # 예산이 이미 병사를 솎았다 —— 바닥 단계의 LOD 는 겹치지 않게 쉰다 (프레임이 더 무거워 바닥을 넘을 때만 그 위에)
		return 0
	return 2 if load_lv >= 4 else (1 if load_lv >= 3 else 0)


## 이 부대가 LOD 로 솎아지는가 (셰이더와 같은 기준)
func _thinned(sq: Squad) -> bool:
	var l := _lod()
	return l >= 2 or (l >= 1 and sq.sp * _scale < LOD_PX)


## 이 부대에서 그려지는 GPU 병사 수 (성능 표시 '보이는' —— 셰이더처럼 앞 두 줄 · 맨 뒷줄 · 양 끝 열을 뺀 안쪽의 반을 뺀다, 근사)
func _shown_of(sq: Squad) -> int:
	var alive := int(sq._alive * _keep_of(sq))      # 예산 · 등급이 먼저 —— LOD 는 남은 병사에서 (바닥 단계에서는 쉰다, _lod)
	if not _thinned(sq):
		return alive
	var rows := sq.ranks()
	var inner := float(maxi(0, sq.cols - 2) * maxi(0, rows - 3)) / maxf(1.0, float(sq.cols * rows))
	return alive - int(alive * inner * 0.5)


func _process(dt: float) -> void:
	var t0 := Time.get_ticks_usec()
	_paint = painting_on()
	_load_step(dt)
	super._process(dt)
	if not visible or field == null:
		return
	field.pt("타입2 병사", t0)
	_feel_step(dt)
	bfx.prune()
	if _gmm != null:
		var gm: ShaderMaterial = _gmm.material
		gm.set_shader_parameter("center", _center + _jit)
		gm.set_shader_parameter("scl", _scale)
		gm.set_shader_parameter("vsize", size)
		gm.set_shader_parameter("fig", FIG * clampf(_scale * 1.15, FIG_MIN, 1.8) * GPU_FIG)
		gm.set_shader_parameter("lod", float(_lod()))
		gm.set_shader_parameter("lod_px", LOD_PX)
		gm.set_shader_parameter("keep", draw_keep)
		gm.set_shader_parameter("grow", draw_grow)
		gm.set_shader_parameter("dark", draw_dark)
		gm.set_shader_parameter("scatter", scatter)
	_ground_step()
	if gate("under", dt, 1.0 / (30.0 if load_lv == 0 else (20.0 if load_lv < 3 else 15.0))):
		_under.queue_redraw()      # 부대 바닥이 부대를 따라가야 한다 (무거우면 3 · 4프레임마다)
	if _fx_layer and (gate("fx", dt, 0.0 if (not _fx.is_empty() or bfx.live()) and load_lv < 3 else 1.0 / 30.0)):      # 깃발이 부대를 따라간다 (3단계부터 연출도 30Hz)
		_fx_layer.queue_redraw()
		if _fx_add:
			_fx_add.queue_redraw()
	if _label_layer and field.clock - _intro_t0 < INTRO_T + 0.5:
		_label_layer.queue_redraw()
	elif _label_layer and _label_layer.visible:
		_label_layer.visible = false      # 다 보여 줬다 —— 다음 전투에서 다시 켠다


## 바닥 그림 —— 값이 지난번과 같으면 아무것도 하지 않는다 (삽화 화면은 전투 내내 한 번). 바뀌면 셰이더 값을 넘기고 한 번 다시 그린다
func _ground_step() -> void:
	var px_k: float = get_viewport().get_final_transform().get_scale().x if is_inside_tree() else 1.0
	var want := size * maxf(px_k, 0.5)
	var longest := maxf(want.x, want.y)
	if longest > GROUND_MAX_PX:
		want *= GROUND_MAX_PX / longest
	var psz := Vector2i(maxi(8, roundi(want.x)), maxi(8, roundi(want.y)))
	var sig := [_center + _jit, _scale, size, _paint, _painting_origin, _painting_stretch, _mid_y, _camp_x("A"), _camp_x("B"), _ground_rev, psz]
	if sig == _ground_sig:
		# 11/24 사용자: 첫 전투에서 지형이 통째로 빠지고 바닥색만 (특히 휴대폰) —— 바뀐 프레임에 한 번만 그리면 뷰포트 크기 바꾸기 · 그림 첫 적재와
		# 같은 프레임에 겹쳐 빈 그림이 남을 때가 있다. 바뀐 뒤 몇 프레임 더 그려 둔다 (그 뒤로는 그대로 —— 값이 안 바뀌면 비용 없음)
		if _ground_again > 0:
			_ground_again -= 1
			_ground_port.render_target_update_mode = SubViewport.UPDATE_ONCE
		return
	_ground_sig = sig
	_ground_again = 6 if (not Settings.zoom_cam or field == null or field.clock < 2.0) else 2      # 카메라가 움직이는 중에는 바뀔 때마다 다시 그리므로 덧그리기는 줄인다
	var mat: ShaderMaterial = _ground.material
	mat.set_shader_parameter("center", _center + _jit)
	mat.set_shader_parameter("scl", _scale)
	mat.set_shader_parameter("tilt", PAINT_TILT if _paint else TILT)
	mat.set_shader_parameter("projection_origin", _painting_origin if _paint else Vector2(0.5, 0.5))
	mat.set_shader_parameter("perspective", PAINT_PERSPECTIVE if _paint else 0.0)
	mat.set_shader_parameter("depth_stretch", _painting_stretch if _paint else 1.0)
	mat.set_shader_parameter("vsize", size)
	mat.set_shader_parameter("mid_y", _mid_y)
	mat.set_shader_parameter("hex", HEX)
	mat.set_shader_parameter("camp_a", _camp_x("A"))
	mat.set_shader_parameter("camp_b", _camp_x("B"))
	if _ground_port.size != psz:
		_ground_port.size = psz
	_ground.position = Vector2.ZERO
	_ground.size = Vector2(psz)
	_ground_port.render_target_update_mode = SubViewport.UPDATE_ONCE
	_scenery.visible = _paint
	if _paint:
		_scenery.queue_redraw()


## 진영 시작선 (전장 x) —— 바닥에 옅은 진지선을 긋는다 (11/6 사용자: 바닥 타일링 의미 불분명 → 의미 있는 선만)
var _camp_cache := {}
func _camp_x(cp: String) -> float:
	if _camp_cache.has(cp):
		return _camp_cache[cp]
	var s := 0.0
	var n := 0
	for sq: Squad in field.order:
		if sq.camp == cp:
			s += sq.pos.x
			n += 1
	if n == 0:
		return 0.0
	_camp_cache[cp] = s / n
	return _camp_cache[cp]


func _area_spread() -> float:
	return T2_SPREAD


func _area_alpha() -> float:
	return 0.7


func _clones(sq: Squad) -> int:
	return CLONES_SMALL if sq.soldiers.size() < SMALL_SQ else CLONES


## 병사 인형 —— 진영색, 맞으면 흰빛, 쓰러지면 눕고 바랜다. 위에 있을수록(멀수록) 먼저 그려 겹침 순서를 맞춘다
var _buf := PackedFloat32Array()
static var UNIT_C := _unit_circle(16)
## 발자국 판 꼭짓점 (앞 x · 오른쪽 y, 반폭 단위) —— 앞끝 두 점이 먼저 (앞끝 선을 긋는다), 모서리는 깎았다
const FOOT_C := [Vector2(1, -0.8), Vector2(1, 0.8), Vector2(0.8, 1), Vector2(-0.8, 1), Vector2(-1, 0.8), Vector2(-1, -0.8), Vector2(-0.8, -1), Vector2(0.8, -1)]


static func _unit_circle(n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for k in n:
		out.append(Vector2(cos(TAU * k / n), sin(TAU * k / n)))
	return out


func _draw_dots() -> void:
	if painting_on():
		_mm.visible = false
		if _gmm != null:
			_gmm.visible = false
		return
	if formation_preview:
		_mm.visible = false
		if _gmm != null:
			_gmm.visible = false
		return
	var mm := _mm.multimesh
	# 11/6 병사 1,000명 넘게 매번 정렬하던 것을 부대 단위 정렬로 (후반 fps 68 → ?) —— 부대끼리 겹침 순서만 맞으면 충분하다
	var sqs: Array = field.order.duplicate()
	sqs.sort_custom(func(a, b): return map(a.pos).y < map(b.pos).y)
	var gpu_on0: bool = _gmm != null
	var nfig := 0
	var sparks := 0
	var clock0 := field.clock
	for sq: Squad in sqs:
		if gpu_on0:      # GPU 전투 —— CPU 는 장수 · 쓰러지는 병사만 (병사 4천 명을 매 프레임 훑지 않는다)
			var dl: Array = _dying.get(sq.key, [])
			if not dl.is_empty() and Engine.get_process_frames() % 30 == 0:
				_dying[sq.key] = dl.filter(func(x): return x.die_t >= 0 and clock0 - x.die_t <= 2.0 and not x.alive)
			nfig += 1 + _dying.get(sq.key, []).size()
		else:
			nfig += sq.soldiers.size()
		if sq.alive and sq.contact and sq.engaged != null:
			sparks += 8 if load_lv == 0 else 3
	var total := nfig * (1 if gpu_on0 else CLONES_SMALL) + sparks
	if mm.instance_count < total or mm.instance_count > total * 2 + 256:      # 버퍼를 꼭 필요한 만큼만 (매 프레임 통째로 올린다)
		mm.instance_count = total + 64
	if _buf.size() != mm.instance_count * STRIDE:
		_buf.resize(mm.instance_count * STRIDE)
	var clock := field.clock
	var gpu_on: bool = _gmm != null
	# 11/6 인스턴스마다 set_instance_* 를 부르던 것을 버퍼 한 번에 (2D 변환 8 + 색 4). 남는 칸은 visible_instance_count 로 감춘다
	var i := 0
	var sz := FIG * clampf(_scale * 1.15, FIG_MIN, 1.8)
	for sq: Squad in sqs:
		if sq.state == "gone":
			continue
		var base_c: Color = _col.get(sq.key, Color.WHITE)
		var flip := -1.0 if (sq.camp == "B") else 1.0
		var ncl := _clones(sq)
		var lean := -0.35 if sq.camp == "A" else 0.35
		var back_s := (map(sq.pos - sq.fwd * 10.0) - map(sq.pos)) / 10.0      # 화면에서 '뒤로' 1px 당
		# 1단계(명세): 복제 인형은 랜덤 오프셋이 아니라 대열 격자의 빈 칸(병사 사이 중간점)에 —— 대열이 촘촘한 직사각형으로 보인다
		var hs: float = sq.sp * T2_SPREAD * 0.5
		var dr: Vector2 = map(sq.pos + sq.right() * hs) - map(sq.pos)
		var df: Vector2 = map(sq.pos + sq.fwd * hs) - map(sq.pos)
		var shape: float = FORM_SHAPE.get(sq.tag, 1.0)
		dr *= shape
		var figs_cpu: Array = sq.soldiers
		if gpu_on:
			figs_cpu = ([sq.general] if sq.general else []) + _dying.get(sq.key, [])
		for s in figs_cpu:
			if gpu_on and (s.alive or s.gdie) and s != sq.general:
				continue      # GPU 병사 —— 셰이더가 그린다 (11/7 쓰러지는 병사도. 날아가는 병사만 여기서)
			var rot := 0.0
			var c := base_c
			if not s.alive:
				if s.die_t < 0:
					continue
				var dt: float = clock - s.die_t
				if dt > 2.0:
					continue
				rot = s.fall * minf(1.0, dt / 0.35) * PI * (0.5 if s == sq.general or gpu_on else 0.18)
				c = c.darkened(0.45)
				c.a = clampf(1.0 - (dt - 1.2) / 0.8, 0, 1)
			elif sq.state == "flee":
				c.a = sq.fade
			if sq.armor_broken and s.alive:
				c = c.lerp(Color("#7a4a2a"), 0.35)      # 파갑 —— 갑옷이 녹슨 빛
			if clock - s.hit_t < 0.15 and clock >= s.hit_t:
				c = c.lerp(Color(1, 1, 1), 0.3)      # 맞은 빛은 옅고 짧게 —— 무리 전체가 번쩍거렸다
			var p := map(sq.pos + (s.pos - sq.pos) * T2_SPREAD + s.jit * 1.2)
			if not s.alive:      # 맞아 쓰러지며 뒤로 밀려난다
				p += back_s * 9.0 * ease(minf(1.0, (clock - s.die_t) / 0.3), 0.4)
			elif clock - s.hit_t < 0.18 and clock >= s.hit_t:      # 맞으면 움찔 뒤로
				p += back_s * 3.0 * sin(PI * (clock - s.hit_t) / 0.18)
			if s.air > 0.0:
				p.y -= s.air * 6.0 * _scale
				rot = s.spin
			var bob := 0.0
			if s.alive:      # 걸음 —— 위아래로 살짝, 공격 —— 앞으로 기운다
				bob = s.walk * 0.9
				p.y -= absf(sin(bob)) * 1.4
				var a: float = (clock - s.atk_t0) / Squad.ATTACK_TIME
				if a >= 0 and a <= 1:
					rot = lean * sin(PI * a)
			var gen: bool = s == sq.general
			var dep: float = 0.82 + 0.18 * clampf(p.y / maxf(size.y, 1.0), 0.0, 1.0)      # 1단계-2: 화면 위(먼) 부대는 작게
			var h: float = sz * (1.25 if gen else 1.0) * s.size * dep
			var cr := cos(rot)
			var sr := sin(rot)
			var one: bool = gen or gpu_on      # GPU 전투의 쓰러지는 병사는 한 명짜리 인형
			if gpu_on and not gen:
				h *= GPU_FIG
			for ci in (1 if one else ncl):
				var hc := h * (1.0 if ci == 0 else 0.94) * (1.0 if one else PACK_H)
				var o: Vector2 = (dr * CLONE_GRID[ci].x + df * CLONE_GRID[ci].y) + Vector2(0, -hc * 0.5)
				if ci > 0 and s.alive:
					o.y -= absf(sin(bob + ci * 0.9)) * 1.4 - absf(sin(bob)) * 1.4      # 복제마다 걸음 위상을 어긋나게
				var cc := c if ci == 0 else c.darkened(0.06 * ci)
				var b := i * STRIDE
				var sx := hc * flip * (1.0 if one else PACK_W)
				_buf[b] = cr * sx
				_buf[b + 1] = -sr * hc
				_buf[b + 2] = 0.0
				_buf[b + 3] = p.x + o.x
				_buf[b + 4] = sr * sx
				_buf[b + 5] = cr * hc
				_buf[b + 6] = 0.0
				_buf[b + 7] = p.y + o.y
				_buf[b + 8] = cc.r
				_buf[b + 9] = cc.g
				_buf[b + 10] = cc.b
				_buf[b + 11] = cc.a
				_buf[b + 12] = _cell(sq.tag) if one else 8.0 / ATLAS_N
				i += 1
	# 전선 불꽃
	for sq: Squad in field.order:
		if not (sq.alive and sq.contact and sq.engaged != null):
			continue
		var en: Squad = sq.engaged
		var mid: Vector2 = en.pos + sq.axis * en.edge(sq.axis)      # 맞닿은 가장자리
		var perp := Vector2(-sq.axis.y, sq.axis.x)
		for j in (8 if load_lv == 0 else 3):
			var ph := fposmod(_t * 3.0 + j * 0.41 + float(sq.row.slot) * 0.13, 1.0)
			var at: Vector2 = mid + perp * (fposmod(j * 37.3 + floor(_t * 3.0 + j * 0.41) * 11.0, 1.0) - 0.5) * sq.hw * 2.0
			var sp := 4.5 * (1.0 - ph) * clampf(_scale, 0.7, 1.6)
			var q := map(at) + Vector2(0, -ph * 10.0 - 6.0)
			var r := ph * 3.0
			var b := i * STRIDE
			_buf[b] = cos(r) * sp
			_buf[b + 1] = -sin(r) * sp
			_buf[b + 2] = 0.0
			_buf[b + 3] = q.x
			_buf[b + 4] = sin(r) * sp
			_buf[b + 5] = cos(r) * sp
			_buf[b + 6] = 0.0
			_buf[b + 7] = q.y
			_buf[b + 8] = 1.0
			_buf[b + 9] = 0.9
			_buf[b + 10] = 0.65
			_buf[b + 11] = 0.85 * (1.0 - ph)
			_buf[b + 12] = 0.0
			i += 1
	mm.buffer = _buf
	mm.visible_instance_count = i
	drawn_figs = i
	if gpu_on:      # 보이는 GPU 병사 수 (LOD 로 솎은 부대는 그만큼 뺀다) —— 성능 표시 '보이는' 은 battle_view 가 gpu_count 를 읽는다
		var shown := 0
		for sq: Squad in field.order:
			if sq.state != "gone":
				shown += _shown_of(sq)
		gpu_shown = shown
		gpu_count = maxi(1, shown)


## 바닥은 셰이더(_ground), 부대 바닥 · 상태는 Under 층이 그린다 (11/6 깃발 뺌 —— 사용자: 깃발 같은 건 빼고 넓게) —— 이 노드는 아무것도 그리지 않는다
func _draw() -> void:
	pass


class FormationPreview extends Control:
	var v: Type2View
	func _process(_dt: float) -> void:
		queue_redraw()
	func _draw() -> void:
		if v != null and v.field != null:
			v._draw_formation_preview(self)


func _draw_formation_preview(ci: CanvasItem) -> void:
	var sqs: Array = field.order.duplicate()
	sqs.sort_custom(func(a, b): return map(a.pos).y < map(b.pos).y)
	for sq: Squad in sqs:
		if sq.state == "gone" or sq.fade < 0.05:
			continue
		var team := TEAM_A if sq.camp == "A" else TEAM_B
		# Fixed representative ranks: troop losses open gaps, never spawn a cloud.
		var ratio := clampf(sq.troops / maxf(1.0, sq.max), 0.0, 1.0)
		var cavalry := sq.tag == "기병"
		var ranged := sq.tag in ["궁병", "책사", "유생", "모사"]
		var cols := 5 if cavalry else (6 if ranged else 7)
		var ranks := 4
		var count := roundi(cols * ranks * ratio)
		var width := minf(sq.hw * 1.75, 145.0)
		var depth := minf(sq.hd() * 1.5, 105.0)
		var h := clampf(24.0 * _scale, 10.0, 22.0)
		var corners := PackedVector2Array()
		for offset in [Vector2(-0.6, -0.65), Vector2(0.6, -0.65), Vector2(0.6, 0.65), Vector2(-0.6, 0.65)]:
			corners.append(map(sq.pos + sq.right() * offset.x * width + sq.fwd * offset.y * depth))
		ci.draw_colored_polygon(corners, Color(team, 0.07 * sq.fade))
		corners.append(corners[0])
		ci.draw_polyline(corners, Color(team, 0.25 * sq.fade), 1.0, true)
		for row in ranks:
			var row_cols := mini(cols, 1 + row * 2) if cavalry else cols
			for col in row_cols:
				var index := row * cols + col
				if index >= count:
					continue
				var lateral := (float(col) - float(row_cols - 1) * 0.5) * width / float(cols - 1)
				var forward := (1.5 - float(row)) * depth / 3.0
				var at := sq.pos + sq.right() * lateral + sq.fwd * forward
				var p := map(at)
				if sq.state == "flee":
					p += Vector2(sin(float(index) * 2.7), cos(float(index) * 1.9)) * 7.0
				var step := absf(sin(field.clock * 5.0 + float(row) * 0.7 + float(col))) * 0.65 if sq.state == "move" else 0.0
				p.y -= step
				ci.draw_circle(p + Vector2(0, -1), h * 0.18, Color(0, 0, 0, 0.18 * sq.fade))
				var rect := Rect2(p - Vector2(h * 0.5, h), Vector2(h, h))
				if sq.camp == "B":
					rect.position.x += h
					rect.size.x = -h
				ci.draw_texture_rect_region(_fig_tex, rect, Rect2(_cell(sq.tag) * 48.0 * ATLAS_N, 0, 48, 48), Color(team.lightened(0.1 if row == 0 else 0.0), sq.fade))


class BattlefieldScenery extends Control:
	const PINES := preload("res://assets/trees/fir_sapling.png")
	const TREE_FRAMES := [Rect2(8, 270, 164, 242), Rect2(198, 324, 151, 188), Rect2(386, 367, 126, 145)]
	var view: Type2View
	var objects := []
	var reference_scale := 0.0

	func setup(seed_value: int) -> void:
		objects.clear()
		reference_scale = 0.0
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var side := 1.0 if rng.randf() > 0.5 else -1.0
		objects.append({"type": "fort", "uv": Vector2(0.5 + side * 0.33, 0.20), "size": 0.76})
		for i in 3:
			objects.append({"type": "house", "uv": Vector2(0.5 - side * (0.32 + 0.055 * (i % 2)), 0.31 + 0.047 * i), "size": rng.randf_range(0.65, 0.90)})
		for edge in [-1.0, 1.0]:
			for y in [0.24, 0.47, 0.77]:
				for i in rng.randi_range(3, 6):
					var uv := Vector2(0.5 + edge * rng.randf_range(0.391, 0.50), y + rng.randf_range(-0.035, 0.047))
					objects.append({"type": "tree", "uv": uv, "size": rng.randf_range(0.62, 1.27), "frame": rng.randi_range(0, 2)})
			for i in 3:
				var uv := Vector2(0.5 + edge * rng.randf_range(0.38, 0.49), rng.randf_range(0.55, 0.93))
				objects.append({"type": "rock", "uv": uv, "size": rng.randf_range(0.60, 1.25)})
		objects.sort_custom(func(a, b): return a.uv.y < b.uv.y)

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0 or view._scale <= 0.0 or objects.is_empty():
			return
		if reference_scale <= 0.0:
			reference_scale = view._scale
			for obj in objects:
				if obj.has("fixed"):
					obj["uv"] = view.map(obj.world) / size
				else:
					obj["world"] = view.unmap(obj.uv * size)
			objects.sort_custom(func(a, b): return a.uv.y < b.uv.y)
		var zoom := view._scale / reference_scale
		for obj in objects:
			var p := view.map(obj.world)
			var depth := lerpf(0.65, 1.15, obj.uv.y)
			var scale := depth * zoom * float(obj.size)
			var margin := 76.0 * scale
			if not Rect2(Vector2.ZERO, size).grow(margin).has_point(p):
				continue
			draw_set_transform(p, 0.0, Vector2.ONE * scale)
			match obj.type:
				"tree":
					_shadow(18.0)
					var frame: Rect2 = TREE_FRAMES[obj.frame]
					var height := 42.0
					var width := height * frame.size.x / frame.size.y
					draw_texture_rect_region(PINES, Rect2(-width / 2.0, -height, width, height), frame, Color("#8e9068") if obj.has("fixed") else Color("#c1b791"))
				"house":
					_shadow(28.0)
					_building(Vector2.ZERO, 30.0, 15.0)
				"fort":
					_fort()
				"crag":
					_crag(obj.flip)
				"rock":
					_shadow(12.0)
					_shape([Vector2(-10, 0), Vector2(-6, -8), Vector2(4, -11), Vector2(11, -5), Vector2(9, 1)], Color("#6d6756"))
					_shape([Vector2(-6, -8), Vector2(4, -11), Vector2(11, -5), Vector2(-1, -4)], Color("#948775"))
					_shape([Vector2(-10, 0), Vector2(-6, -3), Vector2(-2, -2), Vector2(2, 1)], Color("#626749"))
		draw_set_transform(Vector2.ZERO)

	## 11/22 매복 지형 —— 진형 바깥 좌우 띠(전장 자리 고정)에 빽빽한 나무 · 바위 · 바위산. 가까울수록(띠 안쪽) 덤불, 멀수록 바위산
	func add_cover(seed_value: int, mid: float, ext: float, xs: Vector2) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		reference_scale = 0.0
		var x0 := xs.x - 160.0
		var x1 := xs.y + 160.0
		for edge in [-1.0, 1.0]:
			for i in 18:
				var at := Vector2(lerpf(x0, x1, (i + rng.randf()) / 18.0), mid + edge * (ext + rng.randf_range(25.0, 230.0)))
				objects.append({"type": "tree", "fixed": true, "world": at, "uv": Vector2.ZERO, "size": rng.randf_range(0.95, 1.55), "frame": rng.randi_range(0, 2)})
			for i in 7:
				var at := Vector2(lerpf(x0, x1, (i + rng.randf()) / 7.0), mid + edge * (ext + rng.randf_range(10.0, 120.0)))
				objects.append({"type": "rock", "fixed": true, "world": at, "uv": Vector2.ZERO, "size": rng.randf_range(0.9, 1.7)})
			for i in 4:
				var at := Vector2(lerpf(x0, x1, (i + rng.randf()) / 4.0), mid + edge * (ext + rng.randf_range(150.0, 260.0)))
				objects.append({"type": "crag", "fixed": true, "world": at, "uv": Vector2.ZERO, "size": rng.randf_range(1.6, 2.4), "flip": rng.randf() < 0.5})

	func _crag(flip: bool) -> void:
		var k := -1.0 if flip else 1.0
		_shadow(40.0)
		_shape([Vector2(-22 * k, 0), Vector2(-14 * k, -20), Vector2(-5 * k, -31), Vector2(6 * k, -24), Vector2(15 * k, -12), Vector2(22 * k, 0)], Color("#5e5a4b"))
		_shape([Vector2(-5 * k, -31), Vector2(6 * k, -24), Vector2(15 * k, -12), Vector2(22 * k, 0), Vector2(4 * k, 0), Vector2(0, -16)], Color("#4a483c"))
		_shape([Vector2(-14 * k, -20), Vector2(-5 * k, -31), Vector2(-3 * k, -22), Vector2(-10 * k, -14)], Color("#857d68"))
		_shape([Vector2(-22 * k, 0), Vector2(-17 * k, -7), Vector2(-9 * k, -4), Vector2(-4 * k, 0)], Color("#4f5838"))
		draw_polyline(PackedVector2Array([Vector2(-7 * k, -22), Vector2(-3 * k, -15), Vector2(-8 * k, -10), Vector2(-7 * k, -4)]),
			Color("#3c3a30"), 1.0, true)

	func _shape(points: Array[Vector2], tint: Color) -> void:
		draw_colored_polygon(PackedVector2Array(points), tint)

	func _shadow(width: float) -> void:
		_shape([Vector2(-width * 0.5, -2), Vector2(width * 0.35, -5), Vector2(width * 0.85, 5),
			Vector2(width * 0.48, 9), Vector2(-width * 0.45, 5)], Color("#29271d44"))

	func _building(p: Vector2, width: float, height: float) -> void:
		var w := width * 0.5
		draw_rect(Rect2(p + Vector2(-w, -height), Vector2(width, height)), Color("#9d8564"))
		_shape([p + Vector2(w, -height), p + Vector2(w + 7, -height - 6), p + Vector2(w + 7, -5), p + Vector2(w, 0)], Color("#655945"))
		draw_rect(Rect2(p + Vector2(-3, -8), Vector2(6, 8)), Color("#423b31"))
		draw_rect(Rect2(p + Vector2(-w, -height + 1), Vector2(width, 2)), Color("#766247"))
		draw_rect(Rect2(p + Vector2(w - 7, -height + 6), Vector2(3, 3)), Color("#4e4034"))
		var top := p - Vector2(0, height)
		_shape([top + Vector2(-w - 5, 0), top + Vector2(-w + 4, -9), top + Vector2(w + 2, -9),
			top + Vector2(w + 9, -4), top + Vector2(w + 4, 1)], Color("#4d5247"))
		draw_line(top + Vector2(-w + 4, -9), top + Vector2(w + 2, -9), Color("#77796a"), 1.4)
		for x in range(0, int(width) - 4, 5):
			draw_line(top + Vector2(-w + 4 + x, -8), top + Vector2(-w - 1 + x, -1), Color("#3e453b"), 0.8)
		draw_line(top + Vector2(-w - 4, 0), top + Vector2(w + 4, 1), Color("#35392f"), 1.8)

	func _fort() -> void:
		_shadow(88.0)
		draw_rect(Rect2(-42, -19, 84, 19), Color("#757366"))
		draw_rect(Rect2(-42, -19, 84, 3), Color("#9c9381"))
		for i in range(-38, 42, 10):
			draw_rect(Rect2(i, -23, 5, 5), Color("#8e8775"))
		for row in 2:
			draw_line(Vector2(-41, -7 - row * 5), Vector2(41, -7 - row * 5), Color("#605d52"), 1)
			for x in range(-36 + row * 5, 41, 10):
				draw_line(Vector2(x, -7 - row * 5), Vector2(x, -2 - row * 5), Color("#605d52"), 0.8)
		draw_rect(Rect2(-8, -13, 16, 13), Color("#49463f"))
		draw_arc(Vector2(0, -5), 8.0, PI, TAU, 12, Color("#aaa086"), 1.5, true)
		_building(Vector2(-34, -13), 18.0, 15.0)
		_building(Vector2(28, -13), 18.0, 15.0)
		_building(Vector2(-1, -14), 28.0, 19.0)


class Under extends Control:
	var v: Type2View
	func _draw() -> void:
		if v != null and v.field != null:
			v._draw_under(self)


## 병사 아래 —— 부대 바닥(진영색 타원, 아군 · 적 덩어리가 한눈에) · 걷는 부대 뒤 흙먼지 · 상태 칸 · 기술 범위
func _draw_under(ci: CanvasItem) -> void:
	var t0 := Time.get_ticks_usec()
	_draw_under_inner(ci)
	field.pt("타입2 바닥", t0)


func _draw_under_inner(ci: CanvasItem) -> void:
	if painting_on():
		_draw_areas(ci)
		return
	var aura_on := _rich() and tier_fig
	for sq: Squad in field.order:
		if not sq.alive or sq.state == "gone":
			continue
		var fade: float = sq.fade if sq.state == "flee" else 1.0
		var team := TEAM_A if sq.camp == "A" else TEAM_B
		# 11/7 군집 강체 —— 부대 발자국(엔진이 겹치지 않게 놓는 직사각형)을 모서리를 깎은 판으로. 앞끝은 밝은 선 (어디를 보는지)
		var hd := sq.hd() + 4.0
		var hw := sq.hw + 4.0
		var c := sq.pos
		var rt := sq.right()
		var mc := map(c)      # 지도는 1차 변환 —— 축 둘만 옮기고 꼭짓점은 조합한다 (map 을 점마다 부르지 않게)
		var ex := map(c + sq.fwd * hd) - mc
		var ey := map(c + rt * hw) - mc
		var pts := PackedVector2Array()
		pts.resize(FOOT_C.size())
		for k in FOOT_C.size():
			pts[k] = mc + ex * FOOT_C[k].x + ey * FOOT_C[k].y
		var hl: float = view.hud.highlight_k(sq.key) if view != null and view.hud != null else 0.0      # 11/6 #11 아래 프로필을 누른 부대
		# 11/7 사용자: 장수(부대)를 감싸는 판 · 테두리 선은 뺀다 —— 아래 프로필을 눌러 강조할 때만 잠깐 보인다
		if hl > 0.01:
			ci.draw_colored_polygon(pts, Color(team.lightened(hl * 0.5), 0.35 * hl * fade))
			pts.append(pts[0])
			ci.draw_polyline(pts, Color(team.lightened(0.85), hl * fade), 1.6 + 2.4 * hl)
		# 11/15 병사 단계 —— 근위부터 발밑에 등급색 기운이 번진다 (테두리 없는 부드러운 빛 · 느리게 숨쉰다). 낮은 품질에서는 뺀다
		if aura_on:
			var au := float(GRADE[_g(sq)][G_AURA])
			if au > 0.0:
				var rad := maxf(ex.length(), ey.length()) * (3.2 + 0.6 * au)      # 병사 무리 밖으로 번져야 보인다
				var breathe := 0.85 + 0.15 * sin(_t * 1.6 + float(sq.row.slot))
				_spr_at(ci, "light_02", mc, rad, Color(_glow_of(sq), (0.14 + 0.26 * au) * breathe * fade))
		# 전선 먼지 —— 맞붙은 자리에 흙먼지가 계속 인다 (11/6 보는 맛)
		if load_lv == 0 and sq.contact and sq.engaged != null and is_instance_valid(sq.engaged):
			var mid: Vector2 = sq.engaged.pos + sq.axis * sq.engaged.edge(sq.axis)
			var perp := Vector2(-sq.axis.y, sq.axis.x)
			for j in 4:
				var ph := fposmod(_t * 0.9 + j * 0.25 + sq.row.slot * 0.17, 1.0)
				var at: Vector2 = mid + perp * (fposmod(j * 0.29 + sq.row.slot * 0.11, 1.0) - 0.5) * sq.hw * 2.0 * T2_SPREAD
				ci.draw_circle(map(at), (5.0 + ph * 12.0) * clampf(_scale, 0.6, 1.8), Color(0.74, 0.66, 0.5, 0.26 * sin(PI * ph)))
		# 흙먼지 —— 움직이는 부대 뒤로 뭉게뭉게
		if load_lv == 0 and sq.moving and sq.state != "flee":
			for j in 5:
				var ph := fposmod(_t * 1.4 + j * 0.2, 1.0)
				var at: Vector2 = c - sq.fwd * (hd + 4.0 + ph * 22.0) + rt * (fposmod(j * 0.37, 1.0) - 0.5) * hw * 1.4
				ci.draw_circle(map(at), (3.0 + ph * 7.0) * clampf(_scale, 0.6, 1.6), Color(0.72, 0.64, 0.48, 0.32 * (1.0 - ph)))
	_draw_tac_under(ci)
	_draw_status_hex(ci)
	_draw_areas(ci)


## 부대 발밑 상태 칸 —— 삼국지11 처럼 칸에 불 · 물을 칠한다
func _hex_at(ci: CanvasItem, p: Vector2, col: Color, fill_a: float) -> void:
	var pts := PackedVector2Array()
	for k in 6:
		var a := PI / 3.0 * k
		pts.append(map(p + Vector2(cos(a), sin(a)) * HEX * 1.4))
	ci.draw_colored_polygon(pts, Color(col, fill_a * 0.6))
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(col, minf(0.5, fill_a * 2.0)), 1.2)      # 11/6 옅게 —— 화상 칸이 화면을 덮었다


func _draw_status_hex(ci: CanvasItem) -> void:
	for sq: Squad in field.order:
		if not sq.alive or sq.state == "gone":
			continue
		var c := sq.pos
		if sq.statuses.has("burn"):
			_hex_at(ci, c, Color("#ff7a2a"), 0.22 + 0.08 * sin(_t * 8.0 + sq.row.slot))
		if sq.statuses.has("flood"):
			_hex_at(ci, c, Color("#3d8fe0"), 0.24 + 0.06 * sin(_t * 3.0))       # 이감 —— 물에 발이 묶였다
		if sq.statuses.has("confuse"):
			_hex_at(ci, c, Color("#b57edc"), 0.18)


## 병사 인형 그림 —— 흰색(진영색을 곱한다): 머리 · 투구 술 · 몸 · 창. 오른쪽을 본다
const PACK_W := 1.7            # 묶음 칸 가로 배율 (인형 크기 대비)
const PACK_H := 1.35
const FIG_SHADER := """
shader_type canvas_item;
varying float atlas_x;
varying vec4 tint;
void vertex() {
	VERTEX.y = -VERTEX.y;      // 11/12 QuadMesh 는 2D 에서 위아래가 뒤집혀 그려졌다 (인형이 물구나무) —— 바로 세운다
	atlas_x = INSTANCE_CUSTOM.x;
	tint = COLOR;
}
void fragment() {
	vec4 t = texture(TEXTURE, vec2(UV.x / 9.0 + atlas_x, UV.y));
	COLOR = t * tint;
}
"""
const ATLAS_N := 9             # 11/7 사용자 '병종별 모델링 차이' —— 0~7 병종 인형(DB.D.TAGORDER 순), 8 묶음


func _cell(tag: String) -> float:
	var i: int = DB.D.TAGORDER.find(tag)
	return float(maxi(i, 0)) / ATLAS_N


## 아틀라스 64 × 32 —— 왼쪽 32: 장수 한 명(예전 인형), 오른쪽 32: 단순한 인형 여섯 묶음(뒤 줄 셋 · 앞 줄 셋, 머리 · 몸 · 창 한 줄)
func _make_atlas() -> Texture2D:
	var n := 48
	var img := Image.create(n * ATLAS_N, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for ti in DB.D.TAGORDER.size():
		img.blit_rect(_make_tag_fig(str(DB.D.TAGORDER[ti]), n), Rect2i(0, 0, n, n), Vector2i(n * ti, 0))
	var pack := Image.create(n, n, false, Image.FORMAT_RGBA8)
	pack.fill(Color(0, 0, 0, 0))
	var body := Color(1, 1, 1, 1)
	var dark := Color(0.32, 0.3, 0.27, 1)
	var skin := Color(0.96, 0.84, 0.7, 1)
	var spear := Color(0.6, 0.47, 0.3, 1)
	# [가운데 x, 발 y, 키] —— 뒤 줄은 위로 · 조금 작게, 앞 줄은 반 칸 비켜서
	var men := [[5.5, 15.0, 11.0], [17.5, 14.0, 11.0], [29.5, 15.0, 11.0], [41.5, 14.5, 11.0],
		[11.0, 30.5, 12.0], [23.0, 31.0, 12.0], [35.0, 30.0, 12.0], [44.5, 31.0, 12.0],
		[5.5, 46.5, 13.0], [17.5, 47.0, 13.0], [29.5, 46.0, 13.0], [41.5, 47.0, 13.0]]
	for m in men:
		var cx: float = m[0]
		var fy: float = m[1]
		var h: float = m[2]
		var hy := fy - h      # 머리 꼭대기
		for y in range(int(hy) - 3, int(fy) + 1):
			for x in range(int(cx) - 5, int(cx) + 6):
				if x < 0 or y < 0 or x >= n or y >= n:
					continue
				var px := x + 0.5
				var py := y + 0.5
				var col := Color(0, 0, 0, 0)
				# 창 —— 오른쪽으로 비스듬히 위로
				if absf((px - (cx + 3.2)) + (py - (hy + h * 0.4)) * 0.18) < 0.6 and py > hy - 3 and py < fy - 1:
					col = spear
				# 몸 (사다리꼴)
				var t := (py - (hy + h * 0.32)) / (h * 0.5)
				if t >= 0.0 and t <= 1.0 and absf(px - cx) < 1.6 + t * 1.3:
					col = body
				# 다리
				if py > hy + h * 0.82 and py <= fy and (absf(px - (cx - 1.0)) < 0.7 or absf(px - (cx + 1.0)) < 0.7):
					col = dark
				# 머리
				if Vector2(px - cx, py - (hy + h * 0.2)).length() < h * 0.17:
					col = skin
				if Vector2(px - cx, py - (hy + h * 0.13)).length() < h * 0.18 and py < hy + h * 0.15:
					col = dark      # 투구
				if col.a > 0.0:
					pack.set_pixel(x, y, col)
	# 윤곽
	var out := pack.duplicate()
	for y in n:
		for x in n:
			if pack.get_pixel(x, y).a > 0.5:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n and pack.get_pixel(q.x, q.y).a > 0.5:
					out.set_pixel(x, y, Color(0.06, 0.05, 0.04, 0.8))
					break
	img.blit_rect(out, Rect2i(0, 0, n, n), Vector2i(n * 8, 0))
	return ImageTexture.create_from_image(img)


## 병종 인형 (11/7 사용자: 병종별로 약간의 모델링 차이) —— 흰 칸은 진영색이 곱해지고, 어두운 칸 · 살 · 무기는 그대로 남는다.
## 실루엣으로 읽히게: 창병 긴 창 + 둥근 방패 · 기병 말 위 · 궁병 활 · 도적 두건 + 쌍단검(낮은 자세) · 책사 도포 + 깃털 부채 ·
## 유생 각진 관 + 두루마리 · 모사 높은 관 + 넓은 소매 + 책
func _make_tag_fig(tag: String, n: int) -> Image:
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var W := Color(1, 1, 1, 1)                     # 옷 (진영색)
	var D := Color(0.30, 0.28, 0.25, 1)            # 투구 · 다리 · 띠
	var S := Color(0.97, 0.85, 0.71, 1)            # 살
	var WD := Color(0.58, 0.44, 0.29, 1)           # 나무 (창대 · 활 · 지팡이)
	var MT := Color(0.86, 0.87, 0.92, 1)           # 쇠 (날)
	var PA := Color(0.95, 0.92, 0.80, 1)           # 종이 · 깃털
	var HR := Color(0.62, 0.46, 0.33, 1)           # 말
	var robe := tag in ["책사", "유생", "모사"]
	var cav := tag == "기병"
	var low := tag == "도적"
	# 몸의 기준 —— 기병은 말 위라 위로 작게, 도적은 낮게
	var hx := 0.46
	var hy := 0.13 if cav else (0.30 if low else 0.22)
	var hr := 0.075 if cav else 0.085
	var b0 := hy + hr + 0.01                         # 몸 시작
	var b1 := (0.48 if cav else (0.74 if low else 0.70))
	if robe:
		b1 = 0.90
	for y in n:
		for x in n:
			var fx := (x + 0.5) / n
			var fy := (y + 0.5) / n
			var c := Color(0, 0, 0, 0)
			# ── 뒤쪽 소품 (몸보다 먼저)
			if tag == "창병" and absf((fx - 0.70) - (0.55 - fy) * 0.12) < 0.018 and fy > 0.02 and fy < 0.93:
				c = WD                                   # 창대
			if tag == "궁병" and absf(Vector2(fx - 0.50, fy - 0.42).length() - 0.26) < 0.02 and fx > 0.62:
				c = WD                                   # 활
			if tag == "궁병" and absf(fx - 0.70) < 0.008 and fy > 0.22 and fy < 0.62:
				c = PA                                   # 시위
			if tag == "궁병" and absf((fx - 0.33) - (fy - 0.30) * 0.25) < 0.035 and fy > 0.28 and fy < 0.55:
				c = D                                    # 화살통
			if cav:
				# 말 —— 몸통 · 목 · 머리 · 다리 · 꼬리 (오른쪽을 본다)
				if Vector2((fx - 0.48) / 0.34, (fy - 0.62) / 0.12).length() < 1.0:
					c = HR
				if absf((fx - 0.78) - (0.60 - fy) * 0.55) < 0.05 and fy > 0.40 and fy < 0.62:
					c = HR
				if Vector2((fx - 0.88) / 0.08, (fy - 0.40) / 0.05).length() < 1.0:
					c = HR
				for lx in [0.24, 0.34, 0.62, 0.72]:
					if absf(fx - lx) < 0.025 and fy > 0.66 and fy < 0.95:
						c = D
				if absf((fx - 0.12) + (fy - 0.62) * 0.6) < 0.025 and fy > 0.58 and fy < 0.80:
					c = D                                # 꼬리
				if Vector2((fx - 0.48) / 0.14, (fy - 0.53) / 0.05).length() < 1.0:
					c = W                                # 안장 천 (진영색)
			# ── 몸
			var t := (fy - b0) / maxf(b1 - b0, 0.01)
			var half := (0.10 + t * (0.10 if robe else 0.07)) * (1.15 if tag == "모사" else 1.0) * (1.15 if low else 1.0)
			if t >= 0.0 and t <= 1.0 and absf(fx - hx) < half:
				c = W
			if tag == "모사" and t > 0.15 and t < 0.6 and absf(fx - hx) < half + 0.07:
				c = W                                    # 넓은 소매
			# 띠
			if t > 0.38 and t < 0.46 and absf(fx - hx) < half and not robe:
				c = D
			# 다리 (도포는 발만)
			if not cav:
				var l0 := b1
				var l1 := 0.96
				if robe:
					l0 = 0.90
				var spread := 0.09 if low else 0.06
				if fy >= l0 and fy < l1 and (absf(fx - (hx - spread)) < 0.035 or absf(fx - (hx + spread)) < 0.035):
					c = D
			# ── 머리 · 머리쓰개
			if Vector2(fx - hx, fy - hy).length() < hr:
				c = S
			match tag:
				"창병", "기병":
					if Vector2(fx - hx, fy - (hy - 0.025)).length() < hr * 1.08 and fy < hy - 0.005:
						c = D                            # 투구
					if absf(fx - hx) < 0.012 and fy > hy - hr - 0.07 and fy < hy - hr + 0.01:
						c = Color(0.85, 0.2, 0.15, 1)    # 술
				"궁병":
					if absf(fy - (hy - 0.035)) < 0.025 and absf(fx - hx) < hr * 1.05:
						c = D                            # 머리띠
				"도적":
					if Vector2(fx - hx, fy - (hy - 0.01)).length() < hr * 1.3 and Vector2(fx - (hx + 0.03), fy - (hy + 0.02)).length() > hr * 0.75:
						c = D                            # 두건 (얼굴만 드러남)
				"책사":
					if absf(fy - (hy - hr - 0.01)) < 0.025 and absf(fx - hx) < hr * 0.8:
						c = D                            # 작은 관
				"유생":
					if fy > hy - hr - 0.07 and fy < hy - hr * 0.5 and absf(fx - hx) < hr * 0.9:
						c = D                            # 각진 관
				"모사":
					if fy > hy - hr - 0.11 and fy < hy - hr * 0.4 and absf(fx - hx) < hr * (0.7 + 0.5 * (fy - (hy - hr - 0.11)) / 0.11):
						c = D                            # 높은 관
			# ── 앞쪽 소품 (몸 위)
			if cav:
				if absf((fx - (0.50 + (0.30 - fy) * 1.6))) < 0.015 and fy > 0.12 and fy < 0.42:
					c = WD                               # 기병창 (앞으로 비스듬히)
				if Vector2(fx - 0.86, fy - 0.10).length() < 0.03:
					c = MT
			match tag:
				"창병":
					if absf((fx - 0.75) - (0.55 - 0.03) * 0.12) < 0.04 and fy > 0.0 and fy < 0.07:
						c = MT                           # 창날
					var sh := Vector2((fx - 0.31) / 0.12, (fy - 0.50) / 0.15).length()
					if sh < 1.0:
						c = D if sh > 0.75 else W        # 둥근 방패 (테 + 진영색)
				"도적":
					for dx in [-0.21, 0.21]:
						if absf((fx - (hx + dx)) - (fy - 0.60) * (0.7 if dx > 0 else -0.7)) < 0.025 and fy > 0.44 and fy < 0.70:
							c = D if fy > 0.64 else MT   # 쌍단검 (자루 + 날)
				"책사":
					if Vector2((fx - 0.72) / 0.11, (fy - 0.42) / 0.13).length() < 1.0 and fx > 0.64:
						c = PA                           # 깃털 부채
					if absf(fx - 0.66) < 0.012 and fy > 0.48 and fy < 0.60:
						c = WD
				"유생":
					if absf(fy - 0.52) < 0.04 and fx > 0.50 and fx < 0.78:
						c = PA                           # 두루마리
					if absf(fy - 0.52) < 0.04 and (absf(fx - 0.50) < 0.015 or absf(fx - 0.78) < 0.015):
						c = WD
				"모사":
					if fx > 0.20 and fx < 0.34 and fy > 0.46 and fy < 0.60:
						c = D if absf(fx - 0.27) < 0.012 else PA      # 책
			if c.a > 0.0:
				img.set_pixel(x, y, c)
	# 윤곽 —— 작게 그려도 형체가 읽히게
	var out := img.duplicate()
	for y in n:
		for x in n:
			if img.get_pixel(x, y).a > 0.5:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n and img.get_pixel(q.x, q.y).a > 0.5:
					out.set_pixel(x, y, Color(0.06, 0.05, 0.04, 0.85))
					break
	return out


func _make_fig() -> Texture2D:
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var put := func(x: int, y: int, c: Color):
		if x >= 0 and y >= 0 and x < n and y < n:
			img.set_pixel(x, y, c)
	var body := Color(1, 1, 1, 1)
	var dark := Color(0.35, 0.33, 0.3, 1)
	var skin := Color(0.98, 0.86, 0.72, 1)
	for y in n:
		for x in n:
			var fx := (x + 0.5) / n
			var fy := (y + 0.5) / n
			# 머리
			if Vector2(fx - 0.46, fy - 0.2).length() < 0.1:
				put.call(x, y, skin)
			# 투구
			if Vector2(fx - 0.46, fy - 0.16).length() < 0.11 and fy < 0.17:
				put.call(x, y, dark)
			# 몸통 (아래로 넓어지는 갑옷)
			var hw := 0.12 + (fy - 0.3) * 0.25
			if fy > 0.3 and fy < 0.72 and absf(fx - 0.46) < hw:
				put.call(x, y, body)
			# 다리
			if fy >= 0.72 and fy < 0.95 and (absf(fx - 0.40) < 0.045 or absf(fx - 0.53) < 0.045):
				put.call(x, y, dark)
			# 창 (오른손, 비스듬히)
			if absf((fx - 0.72) - (0.55 - fy) * 0.25) < 0.022 and fy > 0.04 and fy < 0.85:
				put.call(x, y, Color(0.55, 0.42, 0.28, 1))
			if absf((fx - 0.78) - (0.55 - fy) * 0.25) < 0.04 and fy > 0.02 and fy < 0.1:
				put.call(x, y, Color(0.85, 0.85, 0.9, 1))
	# 윤곽 —— 투명 칸 옆의 불투명 칸을 어둡게 (작게 그려도 형체가 읽히게)
	var out := img.duplicate()
	for y in n:
		for x in n:
			if img.get_pixel(x, y).a > 0.5:
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = Vector2i(x, y) + d
				if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n and img.get_pixel(q.x, q.y).a > 0.5:
					out.set_pixel(x, y, Color(0.06, 0.05, 0.04, 0.85))
					break
	return ImageTexture.create_from_image(out)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAW and _under and (load_lv < 3 or gate("under_n", get_process_delta_time(), 1.0 / 30.0)):
		_under.queue_redraw()      # 기술 범위가 떠 있으면 DotView 가 매 프레임 다시 그린다 (3단계부터 두 프레임에 한 번)


# ───────── 2D 연출 (11/6 사용자: 타입2 면 번쩍이는 것들과 기존 연출을 손봐야) ─────────
# 3D 연출(입자 · 점광 · 법진)은 타입2 에서 보이지 않고 부하만 냈다 —— War3D.minor_fx · UltFx.play · fire_patch 가
# 타입2 면 여기로 넘긴다. 번쩍임 없이: 화면 섬광 대신 퍼지는 고리 · 짧은 번개 · 땅에 남는 불 · 옅은 안개.

class FxLayer extends Control:
	var v: Type2View
	var add := false
	func _draw() -> void:
		if v != null and v.field != null:
			var t0 := Time.get_ticks_usec()
			if add:
				v._draw_fx_add(self)
			else:
				v._draw_fx(self)
			v.field.pt("타입2 효과", t0)


var _fx := []                  # {k, p, q, col, t0, life, r, s}
var _fx_layer: FxLayer
var _frng := RandomNumberGenerator.new()


class LabelLayer extends Control:
	var v: Type2View
	func _draw() -> void:
		if v != null and v.field != null:
			v._draw_tac_top(self)


var _label_layer: LabelLayer
var _fx_add: FxLayer
var _sprs := {}


func _spr(nm: String) -> Texture2D:
	if not _sprs.has(nm):
		_sprs[nm] = load("res://assets/fx/kenney/%s.png" % nm) if ResourceLoader.exists("res://assets/fx/kenney/%s.png" % nm) else null
	return _sprs[nm]


## 스프라이트 하나 —— 가운데 c, 크기 sz(px), 회전 rot
func _spr_at(ci: CanvasItem, nm: String, c: Vector2, sz: float, col: Color, rot := 0.0, stretch := Vector2.ONE) -> void:
	var t := _spr(nm)
	if t == null or sz < 1.0:
		return
	ci.draw_set_transform(c, rot, stretch)
	ci.draw_texture_rect(t, Rect2(Vector2(-sz, -sz) * 0.5, Vector2(sz, sz)), false, col)
	ci.draw_set_transform(Vector2.ZERO)


## 더하기 층 —— 빛나는 것만 (불꽃 · 불벽 · 불덩이 · 불기둥 · 검기 · 충격파 · 튀는 불티 · 번개 빛 · 소용돌이 · 회복 빛)
func _draw_fx_add(ci: CanvasItem) -> void:
	if painting_on():
		return # Formation fire and volleys are drawn by the painting layer.
	bfx.draw(ci, true)
	var now := field.clock
	var zs := clampf(_scale, 0.6, 1.8)
	var fl := ["flame_02", "flame_03", "flame_04"]
	for e in _fx:
		var u: float = (now - e.t0) / e.life
		if u < 0.0 or u >= 1.0:
			continue
		var col: Color = e.col
		var p: Vector2 = e.p
		var sp := map(p)
		match e.k:
			"fire":
				var al := clampf(u * 8.0, 0, 1) * clampf((1.0 - u) * 5.0, 0, 1)
				for j in 3:
					var ph: float = _t * (6.0 + j) + e.s + j * 2.1
					var base := sp + Vector2((j - 1) * e.r * 0.5 * zs, 0)
					var h: float = e.r * zs * (2.0 + 0.4 * sin(ph))
					_spr_at(ci, fl[(int(_t * 10.0 + j + e.s)) % 3], base + Vector2(0, -h * 0.4), h, Color(1.0, 0.5, 0.15, 0.8 * al), sin(ph) * 0.12, Vector2(0.7, 1.0))
				_spr_at(ci, "light_02", sp, e.r * zs * 3.0, Color(1.0, 0.45, 0.1, 0.35 * al))
			"firewall":
				var dir: Vector2 = (p - e.q).normalized() if e.q != p else Vector2.RIGHT
				var perp := Vector2(-dir.y, dir.x)
				var front: Vector2 = p - dir * e.r + dir * e.r * 2.0 * ease(u, 0.6)
				var al := clampf(u * 6.0, 0, 1) * clampf((1.0 - u) * 3.0, 0, 1)
				for j in 11:
					var f := (j / 10.0 - 0.5) * 2.0
					var bp := map(front + perp * f * e.r * 1.1)
					var ph: float = _t * 9.0 + j * 1.7 + e.s
					var h: float = e.r * zs * (0.75 + 0.2 * sin(ph)) * (1.0 - absf(f) * 0.35)
					_spr_at(ci, fl[(j + int(_t * 12.0)) % 3], bp + Vector2(0, -h * 0.4), h, Color(1.0, 0.45, 0.12, 0.9 * al), sin(ph) * 0.15, Vector2(0.75, 1.0))
				_spr_at(ci, "light_02", map(front), e.r * zs * 3.2, Color(1.0, 0.4, 0.1, 0.4 * al))
			"fireball":
				var from := map(e.q)
				for j in 5:
					var bu := maxf(0.0, u - j * 0.04)
					var bp := from.lerp(sp, bu) + Vector2(0, -sin(PI * bu) * 90.0 * zs)
					_spr_at(ci, "fire_01" if j == 0 else "smoke_04", bp, e.r * zs * (2.4 - j * 0.3), Color(1.0, 0.55, 0.15, 0.9 - j * 0.16), _t * 4.0 + j)
				if u > 0.9:
					_spr_at(ci, "muzzle_02", sp, e.r * zs * 5.0, Color(1.0, 0.6, 0.2, (1.0 - u) * 9.0), e.s)
			"pillar":
				var al := sin(PI * u)
				var h: float = e.r * zs * 2.0 * ease(clampf(u * 1.6, 0, 1), 0.4)
				_spr_at(ci, "flame_03", sp + Vector2(0, -h * 0.45), h, Color(1.0, 0.5, 0.15, 0.9 * al), 0.0, Vector2(0.45, 1.0))
				_spr_at(ci, "light_02", sp, e.r * zs * 2.6, Color(1.0, 0.5, 0.15, 0.5 * al))
			"pillar_c":
				var al := sin(PI * u)
				_spr_at(ci, "light_02", sp + Vector2(0, -e.r * zs * 0.8), e.r * zs * 2.4, Color(col, 0.6 * al), 0.0, Vector2(0.35, 1.0))
				_spr_at(ci, "magic_03", sp, e.r * zs * 1.6, Color(col, 0.7 * al), _t * 1.5)
			"slash":
				var dir: Vector2 = (sp - map(e.q)).normalized() if e.q != Vector2.ZERO else Vector2.RIGHT
				var al := 1.0 - u
				_spr_at(ci, ["slash_01", "slash_02", "slash_03"][int(e.s) % 3], sp, e.r * zs * (1.6 + 0.6 * u), Color(col, 0.95 * al), dir.angle() + PI * 0.5)
			"shock":
				_spr_at(ci, "circle_05", sp, e.r * zs * 2.2 * ease(u, 0.3), Color(col, 0.7 * (1.0 - u)), 0.0, Vector2(1.0, 1.0 / TILT * 0.8))
			"burst":
				_spr_at(ci, ["spark_01", "spark_04"][int(e.s) % 2], sp, e.r * zs * (1.2 + 1.2 * u), Color(col, 1.0 - u), e.s)
			"bigbolt", "bolt":
				var al := 1.0 - u
				_spr_at(ci, "light_02", sp, (60.0 if e.k == "bigbolt" else 26.0) * zs, Color(col.lightened(0.3), 0.8 * al))
				_spr_at(ci, "star_06", sp, (44.0 if e.k == "bigbolt" else 18.0) * zs, Color(1, 1, 1, al), e.s)
			"spiral":
				_spr_at(ci, "twirl_01", sp, e.r * zs * 2.2, Color(col, 0.75 * sin(PI * u)), -_t * 3.0, Vector2(1.0, 0.8))
			"heal":
				_spr_at(ci, "magic_05", sp + Vector2(0, -u * 30.0 * zs), e.r * zs * 1.4, Color(col, 0.8 * sin(PI * u)), _t)


func _ensure_fx_layer() -> void:
	if _label_layer == null:      # 진형 이름 —— 전투 HUD(이름표 메달)보다 위 (시작 몇 초만)
		_label_layer = LabelLayer.new()
		_label_layer.v = self
		_label_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_label_layer.z_index = 5
		add_child(_label_layer)
	if _fx_layer == null:
		_fx_layer = FxLayer.new()
		_fx_layer.v = self
		_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(_fx_layer)      # 병사(_mm) 위, 전투 HUD 아래
		# 11/7 빛나는 연출(불 · 검기 · 충격파 · 번개 빛)은 더하기(Add) 섞기 층에 Kenney CC0 스프라이트로 (assets/fx/kenney)
		_fx_add = FxLayer.new()
		_fx_add.v = self
		_fx_add.add = true
		_fx_add.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fx_add.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var am := CanvasItemMaterial.new()
		am.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		_fx_add.material = am
		add_child(_fx_add)


func fx(k: String, p: Vector2, col: Color, life: float, delay := 0.0, r := 30.0, q := Vector2.ZERO) -> void:
	_ensure_fx_layer()
	if painting_on():
		return
	if _fx.size() > (320 if load_lv < 2 else 120):      # 11/7 고유기 연출이 커져 칸을 늘렸다
		return
	_fx.append({"k": k, "p": p, "q": q, "col": col, "t0": field.clock + delay, "life": life, "r": r, "s": _frng.randf() * 100.0})


## 부대가 보이는 한가운데 (병사는 T2_SPREAD 만큼 넓혀 그린다) · 그 둘레 한 점
func vis_c(sq: Squad) -> Vector2:
	return sq.pos      # 11/7 강체: pos 가 발자국 한가운데


func vis_spot(sq: Squad) -> Vector2:
	var wd := maxf(10.0, sq.hw * 0.8)
	var dd := maxf(6.0, sq.hd() * 0.6)
	return vis_c(sq) + sq.right() * _frng.randf_range(-wd, wd) + sq.fwd * _frng.randf_range(-dd, dd)


func fx_minor(mk: String, a: Squad, d: Squad) -> void:
	if painting_on():      # 11/23 삽화 화면 —— 2D 연출(fx)이 꺼져 있어 잔기술이 글자만 떴다. 삽화 층이 그린다 (WarPainting.add_minor)
		if painting != null and painting.has_method("add_minor"):
			painting.add_minor(mk, a.key, d.key)
		return
	var ap := vis_c(a)
	var dp := vis_c(d)
	match mk:
		"fire":
			for i in 3:
				fx("proj", vis_spot(d), Color("#ff8a3c"), 0.45, i * 0.06, 0.0, ap)
			for i in 2:
				fx("fire", vis_spot(d), Color("#ff7a2a"), 4.0, 0.45, 9.0)
		"poison":
			fx("proj", dp, Color("#7fd06b"), 0.45, 0.0, 0.0, ap)
			for i in 2:
				fx("mist", vis_spot(d), Color("#7fd06b"), 2.2, 0.45, 22.0)
		"rumor":
			fx("spiral", dp, Color("#b07cff"), 1.2, 0.1, 26.0)
			d.stagger(field.clock, field.rng)
		"curse":
			for i in 3:
				fx("proj", vis_spot(d), Color("#a070d0"), 0.45, i * 0.07, 0.0, ap)
			fx("mist", dp, Color("#5a3a7a"), 1.6, 0.5, 24.0)
		"thunder":
			fx("bolt", vis_spot(d), Color("#a8d8ff"), 0.35, 0.15)
			fx("ring", dp, Color("#a8d8ff"), 0.5, 0.15, 22.0)
		"cheer":
			fx("heal", ap, Color("#8ff0c8"), 1.2, 0.0, 22.0)
		"guard":
			fx("ring", ap, Color("#9fc4e8"), 0.7, 0.0, 26.0)
		"lance":
			fx("ring", dp, Color("#ffd257"), 0.55, 0.0, 26.0)
			fx("dust", dp, Color("#b8a07a"), 0.9, 0.0, 18.0)
			d.stagger(field.clock, field.rng)
		"ambush":
			var sp := vis_spot(d)
			fx("mist", sp, Color("#1a1424"), 1.0, 0.0, 16.0)
			fx("slash", sp, Color("#c9b8ff"), 0.4, 0.1, 18.0, ap)
		"dagger":
			for i in 3:
				fx("proj", vis_spot(d), Color("#e8ecf2"), 0.4, i * 0.05, 0.0, ap)
			fx("burst", dp, Color("#ffffff"), 0.35, 0.45, 14.0)
		"thrust":
			var sp := vis_spot(d)
			fx("slash", sp, Color("#ffe6a0"), 0.35, 0.0, 16.0, ap)
			fx("burst", sp, Color("#fff2b0"), 0.3, 0.05, 12.0)
		"volley":
			for i in 6:
				fx("proj", vis_spot(d), Color("#e8dcc0"), 0.5, i * 0.04, 0.0, ap)


## 고유기 —— 기 모으기(술법은 빛고리, 무장은 흙먼지) 뒤 delay 에 종류별로 터진다
func fx_ult_charge(a: Squad, col: Color, magic: bool, foes: Array = [], vfx := "") -> void:
	bfx.hold(3.2)
	if painting_on() and painting != null and painting.has_method("add_ult"):      # 11/17 삽화 화면 —— 2D 연출(fx)은 꺼져 있어 삽화 층에 그린다
		painting.add_ult(vfx, a.key, foes, [], col, "charge")
	var ap := vis_c(a)
	if a.camp == "A" or a.tier >= 8 or Settings.cam_fx >= 2:      # 적게 모드: 아군 고유기 · 적 신화 고유기만
		# 11/7 맞는 순간에 카메라가 이미 그 자리에 있도록 —— 기 모으기부터 시전자와 맞을 적을 함께 담는다
		var pts := [ap]
		for k in foes:
			if field.squads.has(k):
				pts.append(vis_c(field.squads[k]))
		var cen := Vector2.ZERO
		for q in pts:
			cen += q
		cen /= pts.size()
		focus(cen.lerp(ap, 0.25) if pts.size() > 1 else ap, 1.5 if pts.size() > 2 else 1.8, 3.4, 4)
	# 명세 3단계 '예고': 화면 가장자리 비네트 + 시전자 둘레 고리가 조여든다
	fx("vignette", ap, col, 2.6, 0.0, 0.0)
	fx("inring", ap, col, 2.2, 0.0, 90.0)
	fx("inring", ap, col, 2.2, 0.6, 70.0)
	if magic:
		fx("ring", ap, col, 0.9, 0.0, 40.0)
		fx("ring", ap, col, 0.9, 0.25, 30.0)
	else:
		fx("dust", ap, Color("#b8a07a"), 0.9, 0.0, 26.0)
		fx("ring", ap, col, 0.5, 0.0, 22.0)


func fx_ult(vfx: String, a: Squad, foes: Array, allies: Array, col: Color) -> void:
	bfx.hold(2.6)
	if painting_on() and painting != null and painting.has_method("add_ult") and a != null:
		painting.add_ult(vfx, a.key, foes, allies, col, "impact")
	var ap := vis_c(a) if a else Vector2.ZERO
	var ds := []
	for k in foes:
		if field.squads.has(k):
			ds.append(field.squads[k])
	if not ds.is_empty():      # 맞는 쪽으로 카메라를 옮기고 흔든다
		var cen := Vector2.ZERO
		for d: Squad in ds:
			cen += vis_c(d)
		if a == null or a.camp == "A" or a.tier >= 8 or Settings.cam_fx >= 2:
			focus(cen / ds.size(), 1.7 if ds.size() > 2 else 2.0, 2.2, 4)      # 11/6 사용자: 고유기가 맞는 순간으로 카메라 (기 모으기보다 우선)
		shake((9.0 if vfx in ["roar", "charge", "thunder", "whirlwind", "firestorm"] else 6.0) * (1.0 if Settings.cam_fx >= 2 else 0.6))
	# 명세 3단계 '폭발': 한 프레임 강한 섬광, 연출은 화면 1/3 크기, 맞는 부대 전원이 앞줄부터 밀린다, 땅에 흔적 5초
	if not ds.is_empty() and view != null and view.hud != null:
		view.hud.flash(col, true)
	for d: Squad in ds:
		d.knock_wave(field.clock, field.rng)
	for i in ds.size():
		var d: Squad = ds[i]
		var dp := vis_c(d)
		fx("scar", dp, Color(0.1, 0.08, 0.06), 5.0, 0.3, 46.0)
		match vfx:
			"slash":
				for j in 5:
					fx("slash", vis_spot(d), col, 0.75, j * 0.1, 80.0, ap)
				fx("burst", dp, col, 0.5, 0.0, 90.0)
				fx("shock", dp, col, 0.6, 0.0, 110.0)
			"charge":
				for j in 10:
					fx("dust", ap.lerp(dp, (j + 1) / 11.0), Color("#b8a07a"), 1.1, j * 0.03, 28.0)
				fx("shock", dp, col, 0.7, 0.2, 130.0)
				fx("burst", dp, Color("#fff2b0"), 0.4, 0.2, 60.0)
			"firestorm":      # 11/7 사용자 '주유 적벽대화처럼 눈에 띄게' —— 불덩이가 날아가 꽂히고, 불벽이 적진을 휩쓸고, 불바다가 남는다
				for j in 4:
					fx("fireball", vis_spot(d), Color("#ff7a2a"), 0.7, j * 0.09, 26.0, ap + a.right() * _frng.randf_range(-40, 40) if a else ap)
				fx("firewall", dp, Color("#ff6a20"), 2.2, 0.55, 150.0, ap)
				for j in 10:
					fx("fire", vis_spot(d) + Vector2(_frng.randf_range(-30, 30), _frng.randf_range(-30, 30)), Color("#ff7a2a"), 7.0, 0.6 + j * 0.06, 26.0)
				fx("pillar", dp, Color("#ff8a3c"), 1.2, 0.6, 200.0)
				fx("shock", dp, Color("#ffb060"), 0.8, 0.6, 180.0)
				fx("scar", dp, Color(0.12, 0.05, 0.02), 8.0, 0.8, 90.0)
			"thunder":        # 하늘이 어두워지고 굵은 낙뢰가 잇달아 —— 맞은 자리마다 충격 고리
				for j in 6:
					fx("bigbolt", vis_spot(d), col, 0.85, j * 0.14, 0.0)
				for j in 8:
					fx("bolt", vis_spot(d), col, 0.4, 0.1 + j * 0.08)
				fx("shock", dp, col, 0.7, 0.0, 170.0)
				fx("scar", dp, Color(0.05, 0.08, 0.15), 6.0, 0.2, 80.0)
			"poison":         # 짙은 독안개가 적진을 덮고 오래 머문다
				for j in 10:
					fx("mist", vis_spot(d) + Vector2(_frng.randf_range(-40, 40), _frng.randf_range(-40, 40)), col, 4.0, j * 0.25, 55.0)
				fx("shock", dp, col, 0.8, 0.0, 150.0)
			"illusion":       # 보랏빛 소용돌이가 적진을 감고 적이 비틀거린다
				fx("spiral", dp, col, 2.4, 0.0, 120.0)
				fx("spiral", dp, col.lightened(0.3), 2.0, 0.3, 80.0)
				fx("shock", dp, col, 0.8, 0.0, 150.0)
				d.stagger(field.clock, field.rng)
			"shadow":         # 검은 연기가 터지고 사방에서 검기가 번뜩인다
				fx("mist", dp, Color("#1a1424"), 1.6, i * 0.14, 70.0)
				for j in 6:
					fx("slash", vis_spot(d), col if j % 2 == 0 else col.lightened(0.3), 0.45, i * 0.14 + j * 0.07, 70.0, dp + Vector2(cos(j * 1.05), sin(j * 1.05)) * 80.0)
			"arrowstorm":     # 하늘을 덮는 화살비
				for j in 26:
					fx("proj", vis_spot(d) + Vector2(_frng.randf_range(-30, 30), _frng.randf_range(-30, 30)), col, 0.6, j * 0.025, 0.0, ap + a.right() * _frng.randf_range(-60, 60) if a else ap)
				fx("burst", dp, col, 0.5, 0.6, 90.0)
				fx("shock", dp, col, 0.6, 0.6, 140.0)
			"roar", "whirlwind":      # 큰 충격파가 두 겹으로 퍼지고 흙먼지가 인다
				fx("shock", dp, col, 0.8, 0.0, 200.0)
				fx("shock", dp, col, 0.8, 0.2, 140.0)
				fx("burst", dp, col, 0.5, 0.0, 100.0)
				for j in 5:
					fx("dust", vis_spot(d), Color("#b8a07a"), 1.2, j * 0.05, 50.0)
			_:
				fx("shock", dp, col, 0.6, 0.0, 110.0)
				fx("burst", dp, col, 0.5, 0.0, 70.0)
	if vfx in ["aura", "heal"]:
		for k in allies:
			if field.squads.has(k):
				var q := vis_c(field.squads[k])
				fx("pillar_c", q, col, 1.4, 0.0, 120.0)
				fx("heal", q, col, 1.8, 0.0, 60.0)
				fx("shock", q, col, 0.9, 0.0, 110.0)
	# 화면 전체가 고유기 색으로 잠깐 물든다 (섬광이 아니라 천천히 물들었다 걷힌다)
	if vfx in ["firestorm", "thunder", "poison", "illusion", "shadow"]:
		fx("tint", Vector2.ZERO, {"firestorm": Color("#ff5a1a"), "thunder": Color("#1a2a55"), "poison": Color("#2f5a1a"), "illusion": Color("#4a2a6a"), "shadow": Color("#0a0610")}[vfx], 2.0, 0.0, 0.0)


## 화면 위 타원 (전장의 원을 지도 배율로)
func _ell(ci: CanvasItem, c: Vector2, rad: float, col: Color, width := 0.0) -> void:
	var pts := PackedVector2Array()
	for k in 24:
		var a := TAU * k / 24.0
		pts.append(map(c + Vector2(cos(a), sin(a)) * rad))
	if width <= 0.0:
		ci.draw_colored_polygon(pts, col)
	else:
		pts.append(pts[0])
		ci.draw_polyline(pts, col, width)


## 1단계-4: 군기 —— 부대 뒤 가운데에 세력색 깃발(전설 이상 둘). 바람에 흔들리는 사인 파형. 11/6에 뺀 성씨 깃발 대신 글자 없이 작게
func _draw_flags(ci: CanvasItem) -> void:
	var zs := clampf(_scale, 0.6, 1.8)
	var rich := _rich() and tier_fig
	for sq: Squad in field.order:
		if not sq.alive or sq.state == "gone" or sq.state == "flee" or sq.tier <= 2:
			continue
		var team := TEAM_A if sq.camp == "A" else TEAM_B
		var fac_c: Color = DB.fac_color(sq.row.fac) if "fac" in sq.row else team
		# 11/15 병사 단계 —— 군기도 단계를 따른다 (GRADE 의 G_FLAG): 잡병은 낡고 짧은 삼각기 하나, 정예부터 둘, 근위부터 금테 대장기
		var fg: int = int(GRADE[_g(sq)][G_FLAG]) if grade_on else (2 if sq.tier >= 5 else 1)
		var n := 2 if fg >= 2 and load_lv < 3 else 1      # 부하 3단계부터 군기 하나씩 (그리기 호출을 줄인다)
		var pcol: Color = fac_c.lerp(team, 0.45)
		if fg == 0:
			pcol = pcol.lerp(DRAB_COL, 0.55)
		for j in n:
			var at: Vector2 = sq.pos - sq.fwd * (sq.hd() + 6.0) + sq.right() * ((j - (n - 1) * 0.5) * (14.0 if fg < 3 else 22.0))
			var base := map(at)
			var h := (18.0 if fg == 0 else 26.0) * zs
			var top := base + Vector2(0, -h)
			ci.draw_line(base, top, Color(0.25, 0.2, 0.15, 0.9), 1.5 * zs)
			var w := (8.0 if fg == 0 else 11.0) * zs
			var wave := sin(_t * 4.0 + sq.row.slot * 0.7 + j) * 2.5 * zs
			var pts := PackedVector2Array([top, top + Vector2(w, 3.0 * zs + wave), top + Vector2(0, 9.0 * zs)])
			ci.draw_colored_polygon(pts, Color(pcol, 0.95))
			if load_lv < 3:
				ci.draw_polyline(pts + PackedVector2Array([top]), Color(0, 0, 0, 0.35), 1.0)
		if fg >= 3 and rich:
			_draw_standard(ci, sq, fg, zs)


## 11/15 대장기 —— 근위(3) · 철위(4) · 신병(5) 부대의 장수 곁(메달 왼쪽 —— 메달 · 병력 표에 가리지 않는 자리)에 선다.
## 세로로 긴 천(등급색) + 금테 + 단계 표시(금 네모 1 · 2 · 3개). 철위부터 더 크고 아래로 제비꼬리가 달리고, 신병은 금 창끝이 빛난다.
## 부하 3단계부터는 천과 금테만 (그리기 호출을 줄인다)
const STD_GOLD := Color("#ffd866")
const STD_SIDE := 25.0         # 메달 가운데에서 깃대까지 (화면 px —— 메달 반지름 + 틈)
func _draw_standard(ci: CanvasItem, sq: Squad, fg: int, zs0: float) -> void:
	var zs := maxf(zs0, 0.9)      # 멀리서 봐도 읽히게 (근위 8 × 14 · 철위 10 × 18 · 신병 13 × 22px 안팎 —— 고등급이 뭉쳐도 전장을 덮지 않게 근위 · 철위는 작게)
	var k := float(fg - 3)
	var base := map(sq.pos) + Vector2(-STD_SIDE, 14.0)
	var h := (36.0 + 7.0 * k) * zs
	var w := (9.0 + 2.5 * k) * zs
	var bh := (15.0 + 4.5 * k) * zs
	var top := base + Vector2(0, -h)
	var sway := sin(_t * 2.6 + float(sq.row.slot) * 1.3) * (1.6 + 0.5 * k) * zs
	var col: Color = _accent_of(sq)
	ci.draw_line(base, top, Color(0.2, 0.15, 0.1, 0.95), 2.0 * zs)
	# 천 —— 깃대 위쪽에서 바깥(왼쪽)으로 걸린 세로기. 아래 끝이 바람에 흔들린다.
	# 굵은 선으로 긋는다 (다각형은 그릴 때마다 삼각형으로 쪼개느라 비싸다 —— 부대마다 매번 그리는 것이라 선 · 사각형만 쓴다)
	var cx := top.x - 1.0 * zs - w * 0.5
	var a := Vector2(cx, top.y + 1.0 * zs)
	var d := Vector2(cx + sway, top.y + 1.0 * zs + bh)
	var e := 1.6 * zs
	ci.draw_line(a + Vector2(0, -e), d + Vector2(0, e), STD_GOLD, w + e * 2.0)
	ci.draw_line(a, d, col.darkened(0.12), w)
	if load_lv >= 3:
		return
	# 단계 표시 —— 금 네모 (근위 1 · 철위 2 · 신병 3)
	var pips := fg - 2
	var r := 1.7 * zs
	for i in pips:
		var pc := a.lerp(d, (float(i) + 1.0) / (float(pips) + 1.0))
		ci.draw_rect(Rect2(pc.x - r, pc.y - r, r * 2.0, r * 2.0), STD_GOLD)
	if fg >= 4:      # 제비꼬리 —— 천 아래 두 갈래
		var tl := (7.0 + 3.0 * k) * zs
		var sw2 := sway * 0.8
		ci.draw_line(d + Vector2(-w * 0.3, 0), d + Vector2(-w * 0.3 + sw2, tl), col, w * 0.34)
		ci.draw_line(d + Vector2(w * 0.3, 0), d + Vector2(w * 0.3 + sw2, tl), col, w * 0.34)
	if fg >= 5:      # 금 창끝 + 빛
		ci.draw_rect(Rect2(top.x - 2.2 * zs, top.y - 4.4 * zs, 4.4 * zs, 4.4 * zs), STD_GOLD)
		_spr_at(ci, "star_06", top + Vector2(0, -2.0 * zs), 16.0 * zs, Color(1.0, 0.9, 0.5, 0.55 + 0.25 * sin(_t * 3.0 + float(sq.row.slot))))


func _draw_fx(ci: CanvasItem) -> void:
	if painting_on():
		return
	_draw_flags(ci)
	bfx.draw(ci, false)
	var now := field.clock
	var keep := []
	var zs := clampf(_scale, 0.6, 1.8)
	for e in _fx:
		var u: float = (now - e.t0) / e.life
		if u >= 1.0:
			continue
		keep.append(e)
		if u < 0.0:
			continue
		var col: Color = e.col
		var p: Vector2 = e.p
		var sp := map(p)
		match e.k:
			"vignette":  # 고유기 예고 —— 화면 가장자리가 어두워지고 색이 물든다 (명세 3단계)
				var al := sin(PI * u) * 0.55
				var r := Rect2(Vector2.ZERO, size)
				var th := size.y * 0.22
				ci.draw_rect(Rect2(0, 0, size.x, th), Color(col.darkened(0.6), al), true)
				ci.draw_rect(Rect2(0, size.y - th, size.x, th), Color(col.darkened(0.6), al), true)
				ci.draw_rect(Rect2(0, 0, size.x * 0.12, size.y), Color(col.darkened(0.6), al * 0.8), true)
				ci.draw_rect(Rect2(size.x * 0.88, 0, size.x * 0.12, size.y), Color(col.darkened(0.6), al * 0.8), true)
			"inring":    # 조여드는 고리 (예고)
				_ell(ci, p, e.r * (1.0 - 0.85 * ease(u, 0.6)), Color(col, 0.9 * u), 2.0 + 2.0 * u)
			"shock":     # 충격파 —— 두 겹 고리가 크게 퍼진다 (폭발)
				_ell(ci, p, e.r * ease(u, 0.3), Color(col, 0.8 * (1.0 - u)), 5.0 * (1.0 - u) + 1.5)
				_ell(ci, p, e.r * 0.7 * ease(u, 0.3), Color(1, 1, 1, 0.6 * (1.0 - u)), 2.0)
			"fireball":  # 날아가 꽂히는 불덩이 —— 꼬리를 끌며 포물선
				var from := map(e.q)
				var at := from.lerp(sp, u) + Vector2(0, -sin(PI * u) * 90.0 * zs)
				for j in 6:
					var bu := maxf(0.0, u - j * 0.035)
					var bp := from.lerp(sp, bu) + Vector2(0, -sin(PI * bu) * 90.0 * zs)
					ci.draw_circle(bp, e.r * zs * 0.5 * (1.0 - j * 0.14), Color(1.0, 0.45 + j * 0.05, 0.1, 0.6 * (1.0 - j * 0.15)))
				ci.draw_circle(at, e.r * zs * 0.55, Color(1.0, 0.85, 0.4, 0.95))
			"firewall":  # 불벽 —— 시전자 쪽에서 적진을 넘어 휩쓸고 지나간다
				var dir: Vector2 = (p - e.q).normalized() if e.q != p else Vector2.RIGHT
				var perp := Vector2(-dir.y, dir.x)
				var front: Vector2 = p - dir * e.r + dir * e.r * 2.0 * ease(u, 0.6)
				var al := clampf(u * 6.0, 0, 1) * clampf((1.0 - u) * 3.0, 0, 1)
				pass      # 불벽 불꽃은 더하기 층 스프라이트로
			"bigbolt":   # 굵은 낙뢰 —— 하늘 끝에서 꺾이며 떨어지고, 맞은 자리에 빛 웅덩이
				var top := sp + Vector2(sin(e.s) * 40.0, -320.0 * zs)      # 맞는 자리 위 높은 곳에서 (화면 맨 위가 아니라 —— 위쪽 적에게 떨어지면 HUD 밑에 숨었다)
				var pts := PackedVector2Array([top])
				for j in range(1, 9):
					pts.append(top.lerp(sp, j / 9.0) + Vector2(sin(e.s * 2.3 + j * 1.9) * 22.0 * zs, 0))
				pts.append(sp)
				var al := 1.0 - u
				ci.draw_polyline(pts, Color(col, 0.3 * al), 16.0 * zs)
				ci.draw_polyline(pts, Color(col.lightened(0.4), 0.7 * al), 6.0 * zs)
				ci.draw_polyline(pts, Color(1, 1, 1, al), 2.5)
				_ell(ci, p, 30.0 * (1.0 + u), Color(col, 0.45 * al))
			"pillar_c":  # 빛기둥 (회복 · 위세) —— 땅에서 솟는 옅은 기둥
				var al := sin(PI * u)
				var w: float = e.r * zs * 0.3
				var h: float = e.r * zs * 2.2 * ease(clampf(u * 2.0, 0, 1), 0.4)
				ci.draw_rect(Rect2(sp + Vector2(-w, -h), Vector2(w * 2.0, h)), Color(col, 0.22 * al))
				ci.draw_rect(Rect2(sp + Vector2(-w * 0.35, -h), Vector2(w * 0.7, h)), Color(col.lightened(0.5), 0.35 * al))
			"tint":      # 화면 전체가 고유기 색으로 잠깐 물든다
				ci.draw_rect(Rect2(Vector2.ZERO, size), Color(col, 0.28 * sin(PI * minf(1.0, u * 1.3))))
			"pillar":    # 불기둥 (화염 고유기)
				var al := sin(PI * u)
				var w: float = e.r * zs * 0.35 * (0.6 + 0.4 * u)
				var h: float = e.r * zs * 1.6 * ease(clampf(u * 1.6, 0, 1), 0.4)
				pass      # 11/7 불꽃 그림은 더하기 층(_draw_fx_add) 스프라이트로
			"scar":      # 땅 흔적 —— 검흔 · 그을음, 천천히 바랜다 (여운)
				_spr_at(ci, "scorch_02", sp, e.r * zs * 2.2, Color(0, 0, 0, 0.5 * (1.0 - u)), e.s)
			"ring":      # 퍼지는 고리
				_ell(ci, p, e.r * (0.3 + 0.7 * ease(u, 0.4)), Color(col, 0.75 * (1.0 - u)), 2.5)
			"burst":     # 사방으로 튀는 획
				for j in 8:
					var a: float = TAU * j / 8.0 + e.s
					var d0 := Vector2(cos(a), sin(a) * 0.8)
					var l0: float = e.r * zs * (0.3 + 0.7 * u)
					ci.draw_line(sp + d0 * l0 * 0.5, sp + d0 * l0, Color(col, 1.0 - u), 2.0)
			"bolt":      # 하늘에서 내리꽂는 번개 —— 짧게, 화면 섬광 없이
				var top := sp + Vector2(sin(e.s) * 20.0, -170.0 * zs)
				var pts := PackedVector2Array([top])
				for j in range(1, 7):
					pts.append(top.lerp(sp, j / 7.0) + Vector2(sin(e.s * 3.1 + j * 2.3) * 9.0 * zs, 0))
				pts.append(sp)
				var al := 1.0 - u
				ci.draw_polyline(pts, Color(col, 0.35 * al), 6.0)
				ci.draw_polyline(pts, Color(1, 1, 1, 0.9 * al), 1.8)
				_ell(ci, p, 10.0 * (1.0 + u), Color(col, 0.35 * al))
			"fire":      # 땅에 붙은 불 —— 그을음 위에 너울대는 불꽃 셋
				var al := clampf(u * 8.0, 0, 1) * clampf((1.0 - u) * 5.0, 0, 1)
				_spr_at(ci, "scorch_01", sp, e.r * zs * 2.4, Color(0, 0, 0, 0.45 * al), e.s)      # 그을음 (불꽃은 더하기 층)
			"mist":      # 피어오르는 안개
				var al := sin(PI * u)
				for j in 3:
					var o: Vector2 = Vector2(cos(e.s + j * 1.7), sin(e.s + j * 1.7)) * e.r * 0.45
					_spr_at(ci, ["smoke_01", "smoke_04", "smoke_07"][j], map(p + o) + Vector2(u * 8.0, -u * 10.0), e.r * zs * (1.2 + 0.6 * u), Color(col, 0.42 * al), e.s + j + u * 0.6)
			"slash":     # 검기 —— 날아온 쪽에 수직으로 그어지는 호
				var dir: Vector2 = (sp - map(e.q)).normalized() if e.q != Vector2.ZERO else Vector2.RIGHT
				var rad: float = e.r * zs
				var a0 := dir.angle() - PI * 0.4
				var a1 := a0 + PI * 0.8 * ease(clampf(u * 2.5, 0, 1), 0.4)
				ci.draw_arc(sp - dir * rad * 0.6, rad, a0, a1, 16, Color(col, 0.9 * (1.0 - u)), 3.5)
				ci.draw_arc(sp - dir * rad * 0.6, rad, a0, a1, 16, Color(1, 1, 1, 0.7 * (1.0 - u)), 1.2)
			"proj":      # 날아가는 화살 · 부적 · 단도 —— 짧은 꼬리
				var from := map(e.q)
				var at := from.lerp(sp, u)
				var back := from.lerp(sp, maxf(0.0, u - 0.18))
				ci.draw_line(back, at, Color(col, 0.55), 2.0)
				ci.draw_circle(at, 2.6 * zs, col)
			"spiral":    # 소용돌이 (혼란)
				for j in 3:
					var a0: float = _t * 4.0 + j * TAU / 3.0
					ci.draw_arc(sp, e.r * zs * (0.4 + 0.25 * j) * (1.0 - u * 0.3), a0, a0 + 2.0, 12, Color(col, 0.7 * sin(PI * u)), 2.0)
			"dust":      # 흙먼지
				for j in 3:
					var o: Vector2 = Vector2(cos(e.s + j * 2.1), sin(e.s + j * 2.1)) * e.r * 0.4
					_ell(ci, p + o, e.r * (0.4 + 0.6 * u), Color(col, 0.3 * (1.0 - u)))
			"heal":      # 떠오르는 초록 십자
				for j in 4:
					var c := sp + Vector2(sin(e.s + j * 1.9) * e.r * zs * 0.8, -u * 30.0 * zs - j * 6.0)
					var hc := Color(col, sin(PI * u))
					ci.draw_line(c + Vector2(-4, 0), c + Vector2(4, 0), hc, 2.0)
					ci.draw_line(c + Vector2(0, -4), c + Vector2(0, 4), hc, 2.0)
	_fx = keep


# ───────── 전황 읽기 (11/6 탑뷰 강점: 진형 · 사거리 · 전술 화살표) ─────────
# 모두 그리기만 한다 —— 판정 · 결정성과 무관. 위치는 Squad(재생 결과), 진형은 res.aForm / bForm.

const FORM_COL := Color("#D8D2C0")      # 진형 윤곽 · 이름판 —— 11/9 진형 우대(금빛 BOON_COL) 삭제로 금빛을 걷고 옅은 종이색
const INTRO_T := 4.0            # 전투 시작 뒤 진형 윤곽 · 이름을 보여 주는 시간
var _form := {}                 # "A"/"B" -> 진형 키
var _intro_t0 := 0.0


func _setup_tac() -> void:
	_form.clear()
	var res: Dictionary = view.res if view != null and view.res is Dictionary else {}
	_form["A"] = str(res.get("aForm", ""))
	_form["B"] = str(res.get("bForm", ""))
	_intro_t0 = field.clock
	_ensure_fx_layer()
	_label_layer.visible = true


func _intro_alpha() -> float:
	var t := field.clock - _intro_t0
	return clampf(t / 0.35, 0, 1) * clampf((INTRO_T - t) / 0.9, 0, 1)


## 병사 아래 층 —— 진형 윤곽(시작), 사거리 부채꼴 · 책략 실(행동할 때), 전술 화살표(움직일 때)
func _draw_tac_under(ci: CanvasItem) -> void:
	var lv := tac_level()
	if lv <= 0:
		return
	# 1) 진형 윤곽 —— 같은 편 부대들을 감싸는 선 (시작 몇 초)
	var ia := _intro_alpha()
	if ia > 0.01:
		for camp in ["A", "B"]:
			var pts := PackedVector2Array()
			for sq: Squad in field.order:
				if sq.camp == camp and sq.alive:
					pts.append(map(vis_c(sq)))
			if pts.size() >= 3:
				var hull := Geometry2D.convex_hull(pts)
				var team := TEAM_A if camp == "A" else TEAM_B
				ci.draw_colored_polygon(hull, Color(team, 0.08 * ia))
				_dashed(ci, hull, Color(FORM_COL, 0.7 * ia), 2.0)
	var now := field.clock
	for sq: Squad in field.order:
		if not sq.alive or sq.state == "gone":
			continue
		var team := TEAM_A if sq.camp == "A" else TEAM_B
		var c := vis_c(sq)
		# 2) 사거리 · 책략 —— 쏘거나 시전한 직후 1.2초
		var since := now - sq.act_t
		if lv >= 1 and since < 1.2 and sq.act_tgt != null and is_instance_valid(sq.act_tgt) and sq.act_kind in ["shoot", "cast"]:
			var tp := vis_c(sq.act_tgt)
			var al := 1.0 - since / 1.2
			if sq.act_kind == "shoot":
				if lv >= 2:
					_fan(ci, c, tp, RtBattle.bow_range, Color(team.lightened(0.3), al))
			else:
				var cc := Color("#b48cff")
				if lv >= 2:
					_fan(ci, c, tp, RtBattle.cast_range, Color(cc, al * 0.8))
				# 책략 실 —— 시전자에서 대상까지 흐르는 보랏빛 점선
				var a := map(c)
				var b := map(tp)
				var n := int(a.distance_to(b) / 16.0)
				var dc := Color(cc, 0.85 * al)
				for j in n:
					var f := fposmod(j / float(maxi(1, n)) + now * 1.4, 1.0)
					ci.draw_rect(Rect2(a.lerp(b, f) - Vector2(1.5, 1.5), Vector2(3, 3)), dc)      # 원보다 싸다 (11/6 부하)
				_ell(ci, tp, 18.0, Color(cc, 0.6 * al), 1.5)
		# 3) 전술 화살표 —— 상대에게 다가가는 중 (맞닿기 전), 패주는 뒤로 회색
		if lv < 2:
			continue
		if sq.state == "flee":
			var back := c - sq.fwd * 70.0
			_arrow(ci, map(c), map(back), Color(0.75, 0.75, 0.75, 0.35 * sq.fade), 4.0)
		elif not sq.contact and _foe_of(sq) != null and (sq.moving or sq.state == "move"):
			var tp := vis_c(_foe_of(sq))
			var d := c.distance_to(tp)
			if d > 60.0:      # 방향만 —— 끝까지 그으면 화살표가 전장을 가로질러 얽혔다 (11/6 점검)
				var a := map(c + (tp - c).normalized() * 26.0)
				var b := map(c + (tp - c).normalized() * minf(d - 24.0, 95.0))
				_arrow(ci, a, b, Color(team.lightened(0.35), 0.42), 5.0)


## 다가가는 상대 —— 재생 부대(puppet)는 ptgt, 아니면 engaged
func _foe_of(sq: Squad) -> Squad:
	if sq.engaged != null and is_instance_valid(sq.engaged) and sq.engaged.alive:
		return sq.engaged
	if sq.puppet and sq.ptgt != null and is_instance_valid(sq.ptgt) and sq.ptgt.alive:
		return sq.ptgt
	return null


## 진형 이름 —— 각 편 무리 바깥(아군 아래 · 적 위)에 (시작 몇 초)
const FORM_LABEL_OFF := true
func _draw_tac_top(ci: CanvasItem) -> void:
	if FORM_LABEL_OFF:      # 11/19 사용자: 전투 처음에 나오는 진형 글씨는 필요 없다
		return
	if tac_level() <= 0:
		return
	var ia := _intro_alpha()
	if ia <= 0.01:
		return
	for camp in ["A", "B"]:
		var fk: String = _form.get(camp, "")
		if fk == "" or not DB.FORM.has(fk):
			continue
		var lo := INF
		var hi := -INF
		var sx := 0.0
		var n := 0
		for sq: Squad in field.order:
			if sq.camp == camp and sq.alive:
				var p := map(vis_c(sq))
				lo = minf(lo, p.y)
				hi = maxf(hi, p.y)
				sx += p.x
				n += 1
		if n == 0:
			continue
		var y := minf(hi + 44.0, size.y - 30.0) if camp == "A" else maxf(lo - 52.0, 120.0)      # 위쪽 시계 · 병력 막대와 겹치지 않게
		var x := sx / n
		var nm: String = DB.FORM[fk].n
		var fd := DB.font_display
		var w := 300.0
		var tc := Color("#a9c8f0") if camp == "A" else Color("#f0aaa2")
		# 받침 —— 부대 · 이름표 위에 겹쳐도 읽히게
		var bw: float = fd.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 28.0
		var plate := StyleBoxFlat.new()
		plate.bg_color = Color(0.04, 0.05, 0.08, 0.62 * ia)
		plate.border_color = Color(FORM_COL, 0.45 * ia)
		plate.set_border_width_all(1)
		plate.set_corner_radius_all(4)
		ci.draw_style_box(plate, Rect2(x - bw / 2, y - 24, bw, 30))
		ci.draw_string_outline(fd, Vector2(x - w / 2, y), nm, HORIZONTAL_ALIGNMENT_CENTER, w, 22, 6, Color(0, 0, 0, 0.75 * ia))
		ci.draw_string(fd, Vector2(x - w / 2, y), nm, HORIZONTAL_ALIGNMENT_CENTER, w, 22, Color(tc.lightened(0.3), ia))


func _dashed(ci: CanvasItem, poly: PackedVector2Array, col: Color, wd: float) -> void:
	for i in poly.size() - 1:
		var a := poly[i]
		var b := poly[i + 1]
		var l := a.distance_to(b)
		var k := 0.0
		while k < l:
			ci.draw_line(a.lerp(b, k / l), a.lerp(b, minf(l, k + 8.0) / l), col, wd)
			k += 14.0


## 사거리 부채꼴 —— 대상 쪽으로 ±22°, 안은 아주 옅게 · 끝 호만 조금 진하게
func _fan(ci: CanvasItem, c: Vector2, tp: Vector2, reach: float, col: Color) -> void:
	var dir := (tp - c).normalized()
	var a0 := dir.angle() - 0.38
	var mc := map(c)
	var ex := map(c + Vector2(reach, 0)) - mc
	var ey := map(c + Vector2(0, reach)) - mc
	var pts := PackedVector2Array([mc])
	var arc := PackedVector2Array()
	for k in 9:
		var a := a0 + 0.76 * k / 8.0
		var q := mc + ex * cos(a) + ey * sin(a)
		pts.append(q)
		arc.append(q)
	ci.draw_colored_polygon(pts, Color(col, 0.07 * col.a))
	ci.draw_polyline(arc, Color(col, 0.45 * col.a), 1.5)


## 전술 화살표 —— 굵은 몸통 + 삼각 머리
func _arrow(ci: CanvasItem, a: Vector2, b: Vector2, col: Color, wd: float) -> void:
	var d := b - a
	var l := d.length()
	if l < 8.0:
		return
	var u := d / l
	var nrm := Vector2(-u.y, u.x)
	var head := minf(14.0, l * 0.4)
	ci.draw_line(a, b - u * head, col, wd)
	ci.draw_colored_polygon(PackedVector2Array([b, b - u * head + nrm * head * 0.6, b - u * head - nrm * head * 0.6]), col)


# ───────── 보는 맛 (11/6 사용자: 탑뷰로 바꾸니 보는 맛이 다 사라졌다) ─────────
# 카메라가 사건으로 다가간다(첫 격돌 · 장수 격파 · 고유기), 부딪치면 흔들리고 흙먼지가 인다.
# 번쩍임(화면 섬광 · 흰빛)은 쓰지 않는다 —— 움직임 · 먼지 · 흔들림으로.

var _focus := {}               # {c: 전장 자리, mul: 배율, until, pri}
var _base_scale := 1.0
var _jit := Vector2.ZERO       # 흔들림 (전장 px)
var _shake := 0.0
var _was_contact := {}
var _was_alive := {}
var _clashed := false
var _focus_free := 0.0


func tac_level() -> int:
	if view != null and view.speed == 0.0:
		return 2      # 일시정지 —— 다 보여 준다
	return Settings.tac_info


func _focus_on() -> bool:
	return not _focus.is_empty() and field != null and field.clock < float(_focus.until)


## 그 자리로 다가간다 —— pri 가 높은 장면이 진행 중이면 끼어들지 않는다 (고유기 3 > 격돌 2 > 격파 1)
## 11/6 사용자 "불필요한 카메라 무빙 자제": Settings.cam_fx 0 이면 다가가지 않고, 1 이면 pri 3(고유기 · 격파 중 중요한 것)만, 어떤 장면이든 3초 안에 겹치면 한 번
func focus(c: Vector2, mul: float, dur: float, pri := 1) -> void:
	if Settings.cam_fx == 0 or (Settings.cam_fx == 1 and pri < 3):
		return
	if _focus_on() and int(_focus.pri) > pri:
		return
	if field.clock < _focus_free:      # 숨 돌릴 틈 —— 카메라가 계속 튀었다 (11/6 점검)
		return
	_focus_free = field.clock + dur + 3.0
	_focus = {"c": c, "mul": mul, "until": field.clock + dur, "pri": pri}
	_want_scale = clampf(_base_scale * mul, 0.35, 4.0)
	_want_center = c


func shake(amt: float) -> void:
	_shake = maxf(_shake, amt)


func _feel_step(dt: float) -> void:
	if painting_on():
		_jit = Vector2.ZERO
		if Settings.zoom_cam:
			_cam_fit(dt)      # 살아 있는 부대 범위를 천천히 따라간다 (충격 · 격파에는 여전히 흔들리지 않는다)
		return # The painting camera stays fixed through impacts and routes.
	# 다가가거나 돌아올 때는 빠르게 (DotView 의 느린 따라가기 위에 한 번 더)
	var fast := _focus_on() or absf(_scale - _want_scale) > _base_scale * 0.08
	if fast:
		var k := 1.0 - exp(-dt * 3.2)
		_scale = lerpf(_scale, _want_scale, k)
		_center = _center.lerp(_want_center, k)
	if not _focus.is_empty() and not _focus_on():
		_focus = {}
		_fit()
	# 흔들림
	_shake = maxf(0.0, _shake - dt * 22.0)
	_jit = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake / maxf(_scale, 0.3) if _shake > 0.05 else Vector2.ZERO
	# 부딪침 · 격파 감지
	var first := Vector2.INF
	for sq: Squad in field.order:
		var on := sq.contact and sq.alive and sq.engaged != null
		if on and not _was_contact.get(sq.key, false):
			var en: Squad = sq.engaged
			var mid: Vector2 = en.pos + sq.axis * en.edge(sq.axis)
			var cav: bool = sq.tag == "기병"
			fx("ring", mid, Color("#e8d3a0"), 0.5, 0.0, 34.0 if cav else 24.0)
			fx("dust", mid, Color("#b8a07a"), 1.1, 0.0, 30.0 if cav else 20.0)
			fx("burst", mid, Color("#ffe2a0"), 0.35, 0.0, 18.0)
			if basic_fx:
				bfx.contact(sq, en, mid)
			if Settings.cam_fx >= 2:
				shake(5.0 if cav else 2.5)
			if first == Vector2.INF:
				first = mid
		_was_contact[sq.key] = on
		if basic_fx and sq.tag == "기병" and sq.moving and sq.engaged != null and not sq.contact and sq.alive:
			bfx.charge_run(sq)      # 달려가는 기병 속도선
		if _was_alive.get(sq.key, true) and not sq.alive:
			var c := vis_c(sq)
			fx("ring", c, Color("#ffffff"), 0.6, 0.0, 40.0)
			fx("dust", c, Color("#8a7a62"), 1.4, 0.0, 34.0)
			shake((6.0 if sq.tier >= 4 else 3.0) * (1.0 if Settings.cam_fx >= 2 else 0.5))
			if sq.tier >= 6:      # 초월 이상 장수가 무너질 때만 다가간다 (적게 모드에서도 —— pri 3)
				focus(c, 1.6, 1.3, 3)
		_was_alive[sq.key] = sq.alive
	if first != Vector2.INF and not _clashed:
		_clashed = true
		focus(first, 1.7, 1.8, 2)      # 첫 격돌 —— 부딪치는 자리로 (보통 모드에서만)
		if Settings.cam_fx >= 2:
			shake(7.0)


func _reset_feel() -> void:
	_focus = {}
	_jit = Vector2.ZERO
	_shake = 0.0
	_was_contact.clear()
	_was_alive.clear()
	_clashed = false
	_focus_free = 0.0
	bfx.clear()


# ───────── GPU 병사 (11/6 목표: 휴대폰에서도 품질이 떨어지지 않는 대군) ─────────
# War3D 가 GPU 병사 모드면(타입2 도 기본), 살아 있는 병졸은 shaders/type2_gpu.gdshader 가 부대 데이터(squad_tex)로 자리를 계산해 그린다.
# CPU 는 병사마다 위치 계산 · 버퍼 쓰기를 하지 않는다 —— 쓰러지거나 자리를 옮긴 병사만 gpu_moved 로 그 인스턴스 값을 고친다.
const GPU_FIG := 1.0            # GPU 병사 인형 크기 (장수 인형 대비) —— 11/7 병종 모양이 읽히게 0.8 → 1.0
const TAG_SIZE := {"기병": 1.35, "도적": 0.92}      # 병종 인형 크기 (기병은 말이 있어 크게)
var _gmm: MultiMeshInstance2D = null
var _gi := {}                   # Soldier -> 인스턴스 번호
var gpu_count := 0              # 보이는 GPU 병사 수 (LOD 뒤, _draw_dots 가 센다) —— battle_view 성능 표시가 읽는다
var gpu_total := 0              # GPU 병사 인스턴스 수 (전투 전체)


func _build_gpu() -> void:
	if _gmm != null:
		_gmm.queue_free()
		_gmm = null
	_gi.clear()
	_dying.clear()
	gpu_count = 0
	if painting_on():
		return
	if not field._gpu or field._sq_tex == null:
		return
	var lst := []
	for row in field.order.size():
		var sq: Squad = field.order[row]
		var kp := _keep_of(sq)
		for sd in sq.soldiers:
			if sd != sq.general and sd.gseed <= kp:      # 11/12 예산 · 등급으로 안 그리는 병사는 인스턴스에서 뺀다 (셰이더 keep 과 같은 씨앗 기준)
				lst.append([row, sd])
	if lst.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = false
	mm.use_custom_data = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = lst.size()
	var buf := PackedFloat32Array()
	buf.resize(lst.size() * 12)
	for i in lst.size():
		var row: int = lst[i][0]
		var sd = lst[i][1]
		var b := i * 12
		buf[b] = 1.0
		buf[b + 5] = 1.0
		buf[b + 8] = float(row)
		buf[b + 9] = War3D._gslot(sd)
		buf[b + 10] = sd.gseed
		buf[b + 11] = sd.move_t
		_gi[sd] = i
	mm.buffer = buf
	_gmm = MultiMeshInstance2D.new()
	_gmm.multimesh = mm
	_gmm.texture = _fig_tex
	var gm := ShaderMaterial.new()
	gm.shader = load("res://shaders/type2_gpu.gdshader")
	gm.set_shader_parameter("squad_tex", field._sq_tex)
	gm.set_shader_parameter("tag_tex", _tag_tex())
	gm.set_shader_parameter("deco_tex", _deco_tex())
	gm.set_shader_parameter("tilt", TILT)
	gm.set_shader_parameter("spread", T2_SPREAD)
	gm.set_shader_parameter("team_a", TEAM_A)
	gm.set_shader_parameter("team_b", TEAM_B)
	_gmm.material = gm
	add_child(_gmm)
	move_child(_gmm, _mm.get_index())      # 바닥 위 · 장수(CPU 인형) 아래
	gpu_count = lst.size()
	gpu_total = gpu_count
	gpu_shown = gpu_count


## 부대 줄 -> 셰이더 표 (3칸): 0 = (인형 칸, 병종 크기, 등급 배율, 장식 단계) · 1 = 장식 색(깃털 · 깃발) · 2 = 발광 색
func _tag_tex() -> ImageTexture:
	var timg := Image.create(4, maxi(1, field.order.size()), false, Image.FORMAT_RGBAF)
	for row in field.order.size():
		var sq: Squad = field.order[row]
		var gr: Array = GRADE[_g(sq)]
		var tg := float(gr[G_GROW]) if tier_fig else 1.0
		if tg > 1.0:
			tg = minf(tg, maxf(1.0, GROW_CAP / draw_grow))
		var dc := _deco(sq)
		timg.set_pixel(0, row, Color(_cell(sq.tag), float(TAG_SIZE.get(sq.tag, 1.0)), tg, dc))
		var acc: Color = _accent_of(sq)
		timg.set_pixel(1, row, acc)
		timg.set_pixel(2, row, _glow_of(sq))
		# 11/15 칸 3 —— 병사 단계: 흐트러짐 · 바랜 옷 · 쇠 빛(은빛 투구) · 번쩍임(낮은 품질에서는 0)
		var on := grade_on and tier_fig
		timg.set_pixel(3, row, Color(float(gr[G_LOOSE]) if on else 1.0, float(gr[G_DRAB]) if on else 0.0,
			float(gr[G_SHEEN]) if on and dc == 0 else 0.0, float(gr[G_SHEEN]) if on and _rich() else 0.0))
	return ImageTexture.create_from_image(timg)


## 11/12 고급 병사 장식 아틀라스 —— 병사 아틀라스와 같은 칸(병종 9칸) × 2줄(장식 1 · 2단계). 색이 아니라 쓰임새를 담는다:
##   r = 금 (투구 · 띠 · 방패 테 · 옷 테두리 · 깃대), g = 장식 색 (깃털 · 깃발 천, 부대 줄의 등급색), b = 둘레 발광 (실루엣 밖, 거리로 옅어짐)
## 인형 그림(_make_tag_fig)과 같은 기준점(머리 · 몸)으로 그린다. 한 번 만들어 계속 쓴다
static var _deco_cache: ImageTexture = null
func _deco_tex() -> ImageTexture:
	if _deco_cache != null:
		return _deco_cache
	var n := 48
	var img := Image.create(n * ATLAS_N, n * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 1))
	for ti in DB.D.TAGORDER.size():
		var tag := str(DB.D.TAGORDER[ti])
		var fig := _make_tag_fig(tag, n)
		var cav := tag == "기병"
		var low := tag == "도적"
		var robe := tag in ["책사", "유생", "모사"]
		var hx := 0.46
		var hy := 0.13 if cav else (0.30 if low else 0.22)
		var hr := 0.075 if cav else 0.085
		var b0 := hy + hr + 0.01
		var b1 := 0.90 if robe else (0.48 if cav else (0.74 if low else 0.70))
		var solid := PackedByteArray()
		var cloth := PackedByteArray()
		solid.resize(n * n)
		cloth.resize(n * n)
		for y in n:
			for x in n:
				var c := fig.get_pixel(x, y)
				solid[y * n + x] = 1 if c.a > 0.5 else 0
				cloth[y * n + x] = 1 if c.a > 0.9 and c.r > 0.98 and c.g > 0.98 and c.b > 0.98 else 0
		# 실루엣 밖 거리 (4 칸까지, 네 방향 번짐을 거듭)
		var dist := PackedByteArray()
		dist.resize(n * n)
		for i in n * n:
			dist[i] = 0 if solid[i] == 1 else 9
		for it in 4:
			for y in n:
				for x in n:
					var i := y * n + x
					if dist[i] <= it:
						continue
					for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
						var q: Vector2i = Vector2i(x, y) + d
						if q.x >= 0 and q.y >= 0 and q.x < n and q.y < n and dist[q.y * n + q.x] == it:
							dist[i] = it + 1
							break
		for lv in [1, 2]:
			for y in n:
				for x in n:
					var fx := (x + 0.5) / n
					var fy := (y + 0.5) / n
					var i := y * n + x
					var c := fig.get_pixel(x, y)
					var gold := 0.0
					var acc := 0.0
					var glow := 0.0
					var dark: bool = solid[i] == 1 and c.a > 0.9 and c.r < 0.4 and c.r > 0.2 and absf(c.r - 0.30) < 0.08 and absf(c.b - 0.25) < 0.08
					if dark and fy < b0 + 0.01:
						gold = 1.0                                   # 금 투구 · 관
					elif dark and fy < b1 and absf(fx - hx) < 0.24:
						gold = 0.9                                   # 금 띠 · 방패 테 · 화살통
					# 투구 깃털 —— 1단계 짧게 · 2단계 길게 뒤로 휘어
					var top := hy - hr
					var plen := 0.09 if lv == 1 else 0.17
					var pk := (top - fy) / plen
					if pk >= 0.0 and pk <= 1.0 and absf(fx - (hx - pk * pk * 0.07 * float(lv))) < 0.026 + 0.016 * pk:
						acc = 1.0
					if lv == 2:
						# 옷 금테 —— 옷 칸 중 옷이 아닌 칸과 맞닿은 곳 (두 칸 폭)
						if cloth[i] == 1:
							for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]:
								var q: Vector2i = Vector2i(x, y) + d
								if q.x < 0 or q.y < 0 or q.x >= n or q.y >= n or cloth[q.y * n + q.x] == 0:
									gold = maxf(gold, 0.6)
									break
						# 등 깃발 (사시모노) —— 등 뒤 깃대 + 등급색 천 + 금테
						var px := hx - 0.16
						var py0 := 0.02
						var py1 := b0 + 0.18
						if solid[i] == 0 or fx < hx - 0.08:
							if absf(fx - px) < 0.016 and fy > py0 and fy < py1:
								gold = 1.0
							if fx > px - 0.21 and fx < px - 0.01 and fy > py0 + 0.01 and fy < py0 + 0.24:
								var edge := fx < px - 0.19 or fx > px - 0.035 or fy < py0 + 0.035 or fy > py0 + 0.215
								if edge:
									gold = 1.0
								else:
									acc = 1.0
						if solid[i] == 0 and gold == 0.0 and acc == 0.0 and dist[i] <= 3:
							glow = 1.0 - (float(dist[i]) - 1.0) / 3.0
					if acc > 0.0:
						gold = 0.0
					img.set_pixel(n * ti + x, n * (lv - 1) + y, Color(gold, acc, glow, 1.0))
	_deco_cache = ImageTexture.create_from_image(img)
	return _deco_cache


var _dying := {}                # 부대 key -> 쓰러지는 병사 (CPU 가 눕히며 그린다, 2초 뒤 빠진다)


func gpu_moved(sd, row: int, slot: float, seed: float, mt: float) -> void:
	# 11/7 쓰러지는 병사는 셰이더가 그 자리(sd.pos)에서 눕힌다 —— r = -(줄 + 1), g = (x+1500)·3000 + (y+1500), a = 쓰러지는 시각.
	# 고유기에 날아가는 병사(air · kb)는 CPU 가 그린다 (War3D.blast · launch 가 moved_figs 에 다시 넣는다)
	var gdie: bool = not sd.alive and sd.die_t >= 0.0 and sd.air <= 0.0 and sd.vy <= 0.0 and sd.kb == Vector2.ZERO
	if _gmm != null and _gi.has(sd):
		if gdie:
			var xi := clampf(floor(sd.pos.x + 1500.0), 0.0, 2999.0)
			var yi := clampf(floor(sd.pos.y + 1500.0), 0.0, 2999.0)
			_gmm.multimesh.set_instance_custom_data(_gi[sd], Color(-(row + 1.0), xi * 3000.0 + yi, seed, sd.die_t))
		else:
			_gmm.multimesh.set_instance_custom_data(_gi[sd], Color(row, slot, seed, mt))
	sd.gdie = gdie
	if _gmm != null and not _gi.has(sd):
		return      # 11/12 예산 · 등급으로 안 그리는 병사 —— 날아가도 CPU 가 그리지 않는다
	if not sd.alive and not gdie and row < field.order.size():
		var k: String = field.order[row].key
		if not _dying.has(k):
			_dying[k] = []
		if not _dying[k].has(sd):
			_dying[k].append(sd)


## 탑뷰 화살 · 부적 (War3D.volley · cast 가 넘긴다) —— 몇 발만, 병사를 고르지 않고 부대 둘레에서
func fx_volley(a: Squad, dkeys: Array, emph := false, light := false) -> void:
	if basic_fx:      # 11/11 등급 배율 · 꼬리 · 상한이 있는 화살 묶음 (BasicFx.volley)
		for dk in dkeys:
			var d1: Squad = field.squads.get(dk)
			if d1 != null:
				bfx.volley(a, d1, light, emph)
		return
	if load_lv >= 2 and not emph:
		return
	var ap := vis_c(a)
	for dk in dkeys:
		var d: Squad = field.squads.get(dk)
		if d == null:
			continue
		for i in (6 if emph else 3):
			fx("proj", vis_spot(d), Color("#e8dcc0"), 0.5, i * 0.05, 0.0, ap + a.right() * _frng.randf_range(-20, 20))


## 근접 타격 (War3D.clash) —— 병종별 기본 타격 연출. 등급이 높을수록 크고 화려하다
func fx_hit(a: Squad, d: Squad, emph := false) -> void:
	if basic_fx:
		bfx.melee_hit(a, d, emph)


## 고유기 기 모으기 · 폭발 구간 —— 이 동안 기본 행동 연출을 줄인다 (BasicFx.ULT_DUCK)
func ult_hold(dur: float) -> void:
	bfx.hold(dur)


func fx_cast(a: Squad, dkeys: Array, col: Color, light := false) -> void:
	if basic_fx:      # 11/11 시전 빛고리 + 구슬 (BasicFx.cast)
		for dk in dkeys:
			var d1: Squad = field.squads.get(dk)
			if d1 != null:
				bfx.cast(a, d1, col, light)
		return
	if load_lv >= 2:
		return
	var ap := vis_c(a)
	for dk in dkeys:
		var d: Squad = field.squads.get(dk)
		if d != null:
			fx("proj", vis_c(d), col, 0.55, 0.0, 0.0, ap)



## 11/7 사용자 '전투 지형에 약간의 랜덤성' —— 바닥 지도만 전투마다 다르게 (판정과 무관). 같은 전투(시드)는 같은 땅
## 11/9 사용자 '전투맵은 매판 다양하게' —— 땅빛 4 → 8 (초원 · 마른 들 · 늦가을 · 짙은 숲가 · 황토 벌판 · 습지 · 붉은 황야 · 눈밭),
##   지형 요소도 늘림: 가로지르는 강(여울) · 호수 · 밭이랑 · 숲 치우침 · 숲 양 폭 넓힘. 물은 강 · 개울 · 호수 가운데 하나만 (없을 수도)
const GROUNDS := [      # [풀 어두운, 풀 밝은, 흙 얼룩, 나무 어두운, 나무 밝은, 눈]
	[Color(0.36, 0.45, 0.27), Color(0.47, 0.55, 0.31), 0.0, Color(0.20, 0.30, 0.17), Color(0.32, 0.43, 0.22), 0.0],      # 초원
	[Color(0.45, 0.46, 0.30), Color(0.56, 0.54, 0.36), 0.6, Color(0.24, 0.31, 0.17), Color(0.38, 0.44, 0.22), 0.0],      # 마른 들
	[Color(0.44, 0.42, 0.26), Color(0.57, 0.50, 0.30), 0.35, Color(0.36, 0.26, 0.14), Color(0.56, 0.38, 0.18), 0.0],     # 늦가을 (단풍)
	[Color(0.29, 0.40, 0.25), Color(0.38, 0.49, 0.29), 0.1, Color(0.14, 0.24, 0.14), Color(0.24, 0.36, 0.19), 0.0],      # 짙은 숲가
	[Color(0.52, 0.46, 0.30), Color(0.63, 0.56, 0.36), 0.9, Color(0.30, 0.34, 0.18), Color(0.44, 0.46, 0.24), 0.0],      # 황토 벌판
	[Color(0.30, 0.40, 0.33), Color(0.40, 0.50, 0.37), 0.15, Color(0.17, 0.28, 0.20), Color(0.27, 0.40, 0.26), 0.0],     # 습지
	[Color(0.48, 0.38, 0.27), Color(0.60, 0.46, 0.30), 0.7, Color(0.28, 0.28, 0.16), Color(0.42, 0.40, 0.22), 0.0],      # 붉은 황야
	[Color(0.74, 0.76, 0.76), Color(0.86, 0.87, 0.86), 0.0, Color(0.22, 0.28, 0.26), Color(0.36, 0.42, 0.40), 1.0],      # 눈밭
]
func _roll_ground() -> void:
	_ground_rev += 1
	var r := RandomNumberGenerator.new()
	var sd = view._p.get("seed") if view != null and view.get("_p") is Dictionary else null
	r.seed = hash(str(sd) + "바닥") if sd != null else hash(str(field.order.map(func(q): return q.cid)))
	_scenery.setup(r.seed)
	var g: Array = GROUNDS[r.randi() % GROUNDS.size()]
	var m: ShaderMaterial = _ground.material
	m.set_shader_parameter("seed_off", Vector2(r.randf_range(-4000, 4000), r.randf_range(-4000, 4000)))
	m.set_shader_parameter("grass_lo", g[0])
	m.set_shader_parameter("grass_hi", g[1])
	m.set_shader_parameter("soil_amt", (float(g[2]) + r.randf_range(0.0, 0.3)) * (0.0 if g[5] > 0.5 else 1.0))
	m.set_shader_parameter("tree_lo", g[3])
	m.set_shader_parameter("tree_hi", g[4])
	m.set_shader_parameter("snow", g[5])
	m.set_shader_parameter("forest_amt", r.randf_range(0.34, 0.72))      # 숲 적게 ~ 많이 (예전 0.42 ~ 0.6)
	m.set_shader_parameter("forest_side", r.randf_range(180.0, 380.0))
	m.set_shader_parameter("forest_bias", r.randf_range(-1.0, 1.0) if r.randf() < 0.5 else 0.0)
	var side := 1.0 if r.randf() < 0.5 else -1.0
	# 물 —— 강(진영 사이를 가로지름) · 개울(옆으로) · 호수 가운데 하나만, 없을 수도
	var water := r.randf()
	m.set_shader_parameter("river_x", 9999.0)
	m.set_shader_parameter("creek_y", 9999.0)
	m.set_shader_parameter("lake", Vector2(9999.0, 9999.0))
	if water < 0.22:
		m.set_shader_parameter("river_x", r.randf_range(-70.0, 70.0))
		m.set_shader_parameter("river_w", r.randf_range(18.0, 34.0))
	elif water < 0.50:
		m.set_shader_parameter("creek_y", _mid_y - side * r.randf_range(300.0, 420.0))
	elif water < 0.68:
		m.set_shader_parameter("lake", Vector2(r.randf_range(-250.0, 250.0), _mid_y - side * r.randf_range(330.0, 460.0)))
		m.set_shader_parameter("lake_r", r.randf_range(90.0, 160.0))
	# 길 · 밭 —— 물과 반대쪽에
	m.set_shader_parameter("road_y", _mid_y + side * r.randf_range(260.0, 380.0) if r.randf() < 0.5 else 9999.0)
	var farm: bool = r.randf() < 0.35 and g[5] < 0.5
	m.set_shader_parameter("farm_amt", r.randf_range(0.6, 1.0) if farm else 0.0)
	m.set_shader_parameter("farm_side", side * r.randf_range(240.0, 330.0) if farm else 9999.0)
	m.set_shader_parameter("rock_amt", r.randf_range(0.0, 1.0) if r.randf() < 0.7 else 0.0)
	m.set_shader_parameter("painting", painting_on())
	if painting_on():
		m.set_shader_parameter("grass_lo", Color("#827750"))
		m.set_shader_parameter("grass_hi", Color("#b6a274"))
		m.set_shader_parameter("tree_lo", Color("#424a32"))
		m.set_shader_parameter("tree_hi", Color("#70734b"))
		m.set_shader_parameter("forest_side", 360.0)
		m.set_shader_parameter("forest_amt", 0.62)
		m.set_shader_parameter("snow", 0.0)
