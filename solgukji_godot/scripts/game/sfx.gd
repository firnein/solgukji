extends Node
## 소리 (autoload Sfx) —— 효과음 · 배경 음악. 소리 파일은 tools/scripts/make_sfx.py 로 합성했다 (assets/sfx, assets/bgm).
## 효과음: Sfx.play("hit") —— 같은 소리가 너무 잦으면(gap 초 안) 건너뛰고, 높이를 조금씩 흔들어 단조롭지 않게.
## 배경 음악: Sfx.music("battle") 처럼 장면 이름으로 —— 바뀔 때 0.6초 동안 엇갈려 넘어간다.
## 버스 Music · SFX 를 만들어 Settings.bgm_vol · sfx_vol 로 크기를 맞춘다.

const SFX_NAMES := ["tap", "open", "draw", "gain", "forge", "deny", "hit", "crit", "magic", "skill", "ult", "rout",
	"burn", "splash", "confuse", "heal", "debuff", "horn", "drums", "win", "lose", "clash", "arrow", "swing",
	"alert_beep", "alert_war", "alert_wise"]      # 11/5 shout(함성) 삭제 —— 불쾌하다
## 소리마다 기본 크기(dB)와 최소 간격(초)
## 11/21 사운드 폴리싱 —— tools/scripts/polish_sfx.py 로 변형끼리 크기를 맞추고(피크 -1 dBFS) 잰 값에서 거꾸로 정했다.
## 실효 크기(짧은 구간 최대 RMS + 이 값) 목표: UI -32~-23 · 잦은 전투음 -27~-20 · 상태 효과 -28 · 큰 순간(고유기 · 뿔나팔 · 북 · 승패) -20~-15
const TUNE := {"tap": [-14.5, 0.05], "open": [-13.8, 0.1], "draw": [-9.9, 0.06], "deny": [-16.2, 0.2], "gain": [-3.0, 0.12],
	"forge": [-6.9, 0.2], "hit": [-10.5, 0.09], "crit": [-7.1, 0.12], "magic": [-11.2, 0.1], "skill": [-7.6, 0.15],
	"ult": [-5.2, 0.3], "clash": [-4.7, 0.11], "arrow": [-10.0, 0.35], "swing": [-10.3, 0.1], "rout": [-8.2, 0.2], "horn": [-7.5, 0.8], "drums": [-6.0, 1.0], "win": [-5.0, 1.0],
	"lose": [-10.6, 1.0], "burn": [-4.6, 0.25], "splash": [-13.8, 0.25], "confuse": [-16.3, 0.25], "heal": [-16.0, 0.25], "debuff": [-16.1, 0.25],
	"alert_beep": [-9.0, 0.3], "alert_war": [-5.0, 1.0], "alert_wise": [-5.0, 1.0]}      # 11/10 5초 비프 · 긴급 등용 함성 (무장 · 지장)
const POOL := 12
const ENABLED := true      # 10/31 사용자: 유치하지 않은 소리로 바꿔 다시 켠다 (CC0 녹음 —— assets/sfx/_licenses/출처.txt)

var _s := {}
var _pool: Array[AudioStreamPlayer] = []
var _last := {}
var _bgm_a: AudioStreamPlayer
var _bgm_b: AudioStreamPlayer
var _bgm_name := ""
var _bgm_last := ""      # 바로 전에 튼 곡 경로
var _resume := ""        # win · lose 가 끝나면 돌아갈 장면
var _bgm_rng := RandomNumberGenerator.new()      # 곡 고르기 전용 —— 전투 판정 RNG 가 아니다


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	# 이름마다 변형 여럿 —— <이름>.wav|ogg, <이름>_2 … 또는 <이름>_1 … (칼 부딪침 10종 등). 없으면 그 소리는 나지 않는다
	for n in SFX_NAMES:
		var vs := []
		for suf in [""] + range(1, 11).map(func(i): return "_%d" % i):
			for ext in ["wav", "ogg"]:
				var path := "res://assets/sfx/%s%s.%s" % [n, suf, ext]
				if ResourceLoader.exists(path):
					vs.append(load(path))
		if not vs.is_empty():
			_s[n] = vs
	for i in POOL:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	_bgm_a = AudioStreamPlayer.new()
	_bgm_b = AudioStreamPlayer.new()
	for p in [_bgm_a, _bgm_b]:
		p.bus = "Music"
		add_child(p)
	_bgm_rng.randomize()
	set_process(false)      # 덕킹할 때만 돈다
	Settings.load_cfg()
	apply_volume()


## 설정의 크기를 버스에 건다 (0 이면 끈다)
func apply_volume() -> void:
	for pair in [["Music", Settings.bgm_vol], ["SFX", Settings.sfx_vol]]:
		var i := AudioServer.get_bus_index(pair[0])
		if i < 0:
			continue
		var v: float = pair[1]
		AudioServer.set_bus_mute(i, v <= 0.001)
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)) + (_duck if pair[0] == "Music" else 0.0))


## 11/21 덕킹 —— 큰 순간의 소리(고유기 · 뿔나팔 · 긴급 등용)가 날 때 배경 음악을 잠깐 낮춰 소리가 묻히지 않게.
## [낮출 dB, 유지 초]. 승패 마무리는 곡 자체가 바뀌니 넣지 않는다
const DUCK := {"ult": [-7.0, 1.6], "horn": [-4.0, 1.0], "alert_war": [-6.0, 1.4], "alert_wise": [-6.0, 1.4]}
const DUCK_ATTACK := 0.08      # 낮추는 데 걸리는 초
const DUCK_RELEASE := 0.6      # 되돌아오는 데 걸리는 초
var _duck := 0.0               # 지금 낮춘 양 (dB, 0 이하)
var _duck_depth := 0.0
var _duck_until := 0.0


func _duck_start(n: String, now: float) -> void:
	var d: Array = DUCK[n]
	_duck_depth = minf(_duck_depth if now < _duck_until else 0.0, float(d[0]))
	_duck_until = maxf(_duck_until, now + float(d[1]))
	set_process(true)


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var goal := _duck_depth if now < _duck_until else 0.0
	var rate := absf(_duck_depth) / (DUCK_ATTACK if goal < _duck else DUCK_RELEASE)
	_duck = move_toward(_duck, goal, maxf(rate, 1.0) * delta)
	var i := AudioServer.get_bus_index("Music")
	if i >= 0 and Settings.bgm_vol > 0.001:
		AudioServer.set_bus_volume_db(i, linear_to_db(Settings.bgm_vol) + _duck)
	if goal == 0.0 and _duck == 0.0:
		set_process(false)


func play(n: String, vol_db := 0.0, pitch_var := 0.06) -> void:
	if not ENABLED or not _s.has(n):
		return
	var tune: Array = TUNE.get(n, [-6.0, 0.05])
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_last.get(n, -9.0)) < float(tune[1]):
		return
	_last[n] = now
	if DUCK.has(n) and vol_db > -6.0:      # 작게 부른 것(개성 말풍선의 뿔나팔 등)은 음악을 누르지 않는다
		_duck_start(n, now)
	var best: AudioStreamPlayer = null
	for p in _pool:
		if not p.playing:
			best = p
			break
	if best == null:
		best = _pool[0]
		_pool.erase(best)
		_pool.append(best)
	best.stream = _s[n][randi() % _s[n].size()]
	best.volume_db = float(tune[0]) + vol_db
	best.pitch_scale = 1.0 + randf_range(-pitch_var, pitch_var)
	best.play()


## 배경 음악 —— 장면 이름으로 부른다: "title"(제목 · 온라인 대기실) · "prep"(준비) · "battle"(토벌 · 대전) · "final"(토너먼트 결승) · "" 끄기.
## assets/bgm/<장면>_<번호>.ogg 중 하나를 고른다 (바로 전에 튼 곡은 피한다). 이미 그 장면이면 그대로. "menu" 는 "prep" 로 본다.
## "win" · "lose" 는 짧은 마무리 —— 한 번 틀고 끝나면 부르기 전 장면의 곡으로 돌아간다. 고르기는 소리 전용 RNG (전투 판정 RNG 와 무관).
func music(n: String) -> void:
	if not ENABLED:
		return
	if n == "menu":
		n = "prep"
	if n == _bgm_name:
		return
	if n == "win" or n == "lose":
		if _bgm_name != "win" and _bgm_name != "lose":
			_resume = _bgm_name
		_play_bgm(n, _bgm_path(n), false)
		return
	_resume = ""
	if n == "":
		_play_bgm("", "", true)
		return
	var tracks := bgm_tracks(n)
	if tracks.is_empty():
		_play_bgm(n, "", true)
		return
	var pool := tracks.filter(func(t): return t != _bgm_last)
	if pool.is_empty():
		pool = tracks
	_play_bgm(n, pool[_bgm_rng.randi() % pool.size()], true)


## 그 장면의 곡 경로들 (assets/bgm/<장면>_<번호>.ogg)
func bgm_tracks(scene: String) -> Array:
	var out := []
	for i in range(1, 10):
		var path := "res://assets/bgm/%s_%d.ogg" % [scene, i]
		if ResourceLoader.exists(path):
			out.append(path)
	return out


func _bgm_path(n: String) -> String:
	var path := "res://assets/bgm/%s.ogg" % n
	return path if ResourceLoader.exists(path) else ""


## 12/2 전투 막판 긴장 —— 배경 음악을 조금 빠르게 (k 0~1 → 재생 속도 1.0~1.06). 0 이면 제 빠르기
func tension(k: float) -> void:
	if not ENABLED or _bgm_a == null:
		return
	for p in [_bgm_a, _bgm_b]:
		p.pitch_scale = 1.0 + 0.06 * clampf(k, 0.0, 1.0)


func _play_bgm(n: String, path: String, loop: bool) -> void:
	_bgm_name = n
	var old := _bgm_a if _bgm_a.playing else _bgm_b
	var nw := _bgm_b if old == _bgm_a else _bgm_a
	if old.playing:
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -40.0, 0.6)
		tw.tween_callback(old.stop)
	if path == "":
		return
	var st = load(path)
	if st == null:
		return
	if st is AudioStreamOggVorbis:
		st.loop = loop
	if loop:
		_bgm_last = path
	for p in [_bgm_a, _bgm_b]:
		if p.finished.is_connected(_on_jingle_done):
			p.finished.disconnect(_on_jingle_done)
	nw.stream = st
	nw.volume_db = -40.0
	nw.play()
	if not loop:
		nw.finished.connect(_on_jingle_done, CONNECT_ONE_SHOT)
	var tw2 := create_tween()
	tw2.tween_property(nw, "volume_db", -13.0, 0.6)      # 10/31 오케스트라 곡은 효과음 밑에 깔리게


func _on_jingle_done() -> void:
	if _bgm_name == "win" or _bgm_name == "lose":
		var back := _resume
		_resume = ""
		_bgm_name = "~"      # 같은 이름 건너뛰기 방지
		music(back)


## 11/21 장수 개성(sig_rt) 말풍선에 붙는 작은 소리 —— 글에 든 낱말로 종류를 고른다. 한 판에 수십 번 뜨니 종류마다 SIG_GAP 초에 한 번, 작게
## [낱말들, 소리, 크기 보정 dB]. 위에서부터 처음 맞는 것. 아무것도 안 맞으면 소리 없음 (숫자만 바뀌는 개성까지 울리면 시끄럽다)
const SIG_CUES := [
	[["도발", "일갈", "위압", "호령", "격문", "함진"], "horn", -9.0],
	[["버팀", "불사", "버틴", "물러서지", "이를 악", "다잡", "붙들"], "drums", -10.0],
	[["치료", "일으", "군량", "회복", "씻", "풀어", "추슬"], "heal", 0.0],
	[["독", "피를", "약화", "꺾", "늦", "묶", "기를 뺐", "홀렸", "칼을 거두"], "debuff", -2.0],
	[["화공", "연영", "불길", "불타", "불을"], "burn", -2.0],
	[["비가", "물살", "물에"], "splash", -2.0],
	[["사격", "저격", "겨눈", "쏜다", "화살", "연사", "맞혔", "던졌"], "arrow", -6.0],
	[["막아", "피했", "줄인", "지켜", "어깨", "막았"], "clash", -6.0],
	[["반격", "되받아", "관통", "꿰뚫", "돌격", "돌파", "밀어", "삼첨", "연격", "베", "벤", "친다", "쳤", "덤벼", "몰아", "달려", "돌아", "노린", "노림", "무너뜨", "매섭", "거세", "첫 칼", "짓밟", "덮쳤", "다음 적", "말을 몰"], "swing", -4.0],
	[["기세", "사기", "의기", "북돋", "힘을 얻", "빨라", "위세", "받쳐", "발톱", "보태"], "drums", -12.0],
]
const SIG_GAP := 1.2
var _sig_last := {}


func sig_cue(text: String) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for c in SIG_CUES:
		for w in c[0]:
			if text.contains(w):
				var snd: String = c[1]
				if now - float(_sig_last.get(snd, -9.0)) < SIG_GAP:
					return
				_sig_last[snd] = now
				play(snd, float(c[2]), 0.08)
				return
