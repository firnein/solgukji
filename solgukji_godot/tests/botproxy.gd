extends Node
const RoomLog := preload("res://scripts/net/room_log.gd")
## 12/6 봇 대행 점검 (기록 20261204_104404_JUS6) —— 가짜 서버로 Room 을 직접 돌린다. 실행: godot --headless --path . res://tests/botproxy.tscn
## ① 자리 비움(접속했지만 준비 단계 내내 아무것도 안 함): 봇이 대신한 뒤 이어지는 대전 · 다음 준비에서 기다리지 않는다 (저녁 준비 끝 빈 편성 채우기가 auto 를 풀지 않는다)
## ② 자리 비움이 아닌 접속자가 모두 준비면 바로 · 접속자가 모두 자리 비움이면 짧은 타이머(AWAY_SEC)만 —— 명령을 하나라도 보내면 다시 기다린다. 모두 끊긴 방은 시간을 채운다
## ③ bot_fill 기록은 한 사람 · 한 페이즈에 한 줄
## ④ 끊긴 채 하루(3페이즈)가 지나면 탈락(순위가 정해진다) —— 그 전에 돌아오면 셈이 처음부터
## ⑤ 끊긴 사람이 같은 페이즈에 민심도 바닥났으면(모두 함께 무너짐) '최후 1인 살리기'가 그 사람을 1위로 남기지 않는다 (net 점검: 끊긴 시험1 천하 통일)

const DIR := "user://playlog_online_botproxy"

class FakeSrv:
	func send(_peer: int, _msg: Dictionary) -> void:
		pass


var fails := []


func _fail(s: String) -> void:
	if fails.size() < 20:
		fails.append(s)


func _ready() -> void:
	RoomLog.dir = DIR
	DirAccess.make_dir_recursive_absolute(DIR)
	for fn in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + "/" + fn)
	var tac0 := Run.tac_on
	for tac in [false, true]:      # 대전 준비 단계 없음(군략 꺼짐, 지금 기본) · 있음 둘 다
		Run.tac_on = tac
		_afk_rules()
		_off_rules()
	Run.tac_on = tac0
	_off_revive()
	_fill_lines()
	print("FAIL: ", fails if not fails.is_empty() else "없음")
	get_tree().quit(1 if not fails.is_empty() else 0)


func _room(code: String) -> Room:
	var r := Room.new(FakeSrv.new(), code + ("T" if Run.tac_on else ""), "fast", 4, true, 0, true, 1.0, true)      # 기록의 방처럼 「토벌 없음」 (아침 → 저녁)
	r.rng.seed = 20261204
	r.add_human(1, "사람1", "tk0", true)
	r.add_human(2, "사람2", "tk1", true)
	r.start()
	return r


func _heal(r: Room) -> void:
	for h in r.humans():
		if not h.dead:
			h.run.hp = Run.HP_MAX


## 시간이 남은 채(100초) 한 번 돌려 단계가 넘어갔나
func _tick_early(r: Room) -> bool:
	var no := r.stage_no
	r.stage_end = Room.now() + 100.0
	r.tick()
	return r.stage_no != no


## 준비 단계(아침 · 저녁 준비)를 지나 대전(evening)까지 —— 사람1 만 누른다
func _to_evening(r: Room, p1_on: bool) -> void:
	var guard := 0
	while r.stage != "evening" and r.stage != "over" and guard < 6:
		guard += 1
		if p1_on:
			r.on_cmd(1, "auto_deploy", [])
			r.on_ready(1, true, r.stage_no)
		if not _tick_early(r):
			r.stage_end = 0.0
			r.tick()


func _afk_rules() -> void:
	var r := _room("AFK")
	_heal(r)
	# 첫 아침: 사람2 는 아무것도 안 한다 —— 아직 자리 비움을 모르니 기다린다
	r.on_cmd(1, "auto_deploy", [])
	r.on_ready(1, true, r.stage_no)
	if _tick_early(r):
		_fail("첫 아침에 아무것도 안 한 사람을 기다리지 않았다")
	r.stage_end = 0.0
	r.tick()      # 시간이 끝나 봇이 대신한다
	if not bool(r.seats[1].get("afk", false)):
		_fail("아침 내내 행동 없던 사람이 afk 가 아니다")
	_to_evening(r, true)
	if r.stage != "evening":
		_fail("대전 단계에 닿지 못했다 (%s)" % r.stage)
	if not bool(r.seats[1].get("auto", false)):
		_fail("저녁 준비 끝 채우기가 자리 비운 사람의 auto 를 풀었다 (대전 100초를 기다리던 버그)")
	r.on_ready(1, true, r.stage_no)
	if not _tick_early(r) or r.stage != "morning":
		_fail("자리 비운 사람 때문에 대전이 타이머를 기다린다 (%s)" % r.stage)
	# 다음 아침: 사람1 이 준비하면 자리 비운 사람2 를 기다리지 않는다
	_heal(r)
	r.on_cmd(1, "auto_deploy", [])
	r.on_ready(1, true, r.stage_no)
	if not _tick_early(r):
		_fail("자리 비운 사람 때문에 다음 아침이 타이머를 기다린다")
	_to_evening(r, true)
	r.on_ready(1, true, r.stage_no)
	r.stage_end = 0.0
	r.tick()
	# 사람1 이 끊겼다 —— 남은 것은 자리 비운 사람2 뿐: 바로 넘어간다
	_heal(r)
	r.remove_peer(1)
	# 12/6 접속한 사람이 모두 자리 비움이면 바로 넘기지 않고 짧은 타이머(AWAY_SEC)만
	var n := 0
	for k in 3:
		if r.stage == "over":
			break
		r.stage_t0 = Room.now()
		if _tick_early(r):
			_fail("자리 비운 사람만 남았는데 짧은 타이머도 없이 넘어갔다 (%s)" % r.stage)
			continue
		r.stage_t0 = Room.now() - Room.AWAY_SEC - 0.1
		if _tick_early(r):
			n += 1
		else:
			_fail("자리 비운 사람만 남았는데 AWAY_SEC 가 지나도 단계 시간을 기다린다 (%s)" % r.stage)
	if n < 2:
		_fail("자리 비움 짧은 타이머로 넘어간 단계 %d" % n)
	# 사람2 가 돌아와 명령을 하면 다시 기다린다
	if r.stage != "over":
		if r.stage != "morning":
			r.stage_end = 0.0
			r.tick()
		if r.stage == "morning":
			r.on_cmd(2, "auto_deploy", [])
			if _tick_early(r):
				_fail("명령을 보낸 사람을 기다리지 않았다")
	# 모두 끊긴 방은 시간을 채운다
	var r2 := _room("ALLOFF")
	r2.remove_peer(1)
	r2.remove_peer(2)
	if _tick_early(r2):
		_fail("모두 끊긴 방이 타이머를 기다리지 않는다")
	r.rlog = null
	r2.rlog = null
	print("자리 비움 · 봇 대행 점검 끝 —— 짧은 타이머로 넘어간 단계 %d" % n)


## 끊긴 사람: 하루(3페이즈) 지나면 탈락 · 그 전에 돌아오면 셈이 처음부터
func _off_rules() -> void:
	for back in [false, true]:
		var r := _room("OFF%d" % int(back))
		r.remove_peer(2)      # 1일차 아침에 끊김
		var out_at := -1
		var guard := 0
		while r.stage != "over" and r.day_no() <= 8 and guard < 60:
			guard += 1
			_heal(r)
			if back and r.day_no() == 3 and r.seats[1].peer < 0 and r.stage == "morning":
				r.reattach(9, "tk1")
				r.remove_peer(9)      # 잠깐 돌아왔다 다시 끊김 —— 여기서부터 다시 센다
			r.on_cmd(1, "auto_deploy", [])
			r.on_ready(1, true, r.stage_no)
			r.stage_end = 0.0
			r.tick()
			if out_at < 0 and r.seats[1].dead:
				out_at = r.day_no()
		var want := 6 if back else 4      # 끊긴 페이즈 번호 + 3 페이즈가 열릴 때 탈락
		if out_at != want:
			_fail("끊긴 사람 탈락 시점 %d (기대 %d, 다시 끊김 %s)" % [out_at, want, str(back)])
		var ov = r.seats[1].run.over
		if ov == null or bool(ov.win) or not bool(ov.get("off", false)) or int(ov.get("rank", 0)) <= 0:
			_fail("탈락한 사람의 over 가 이상하다: %s" % str(ov))
		if r.seats[0].dead:
			_fail("접속해 있는 사람이 같이 탈락했다")
		r.rlog = null
		print("끊김 탈락 점검 —— 다시 끊김 %s: %d번째 페이즈에 탈락 · 순위 %s" % [str(back), out_at, str(ov.get("rank") if ov != null else "-")])


## ⑤ 모두 함께 무너진 페이즈 —— 끊긴 지 하루가 지난 사람은 전투 직전 민심(hp0)이 가장 높아도 살아남지 않는다
func _off_revive() -> void:
	var r := _room("OFFREV")
	r.remove_peer(2)
	r.seats[1]["off_at"] = r.day_no() - Room.OFF_OUT_PHASES
	for i in r.seats.size():
		var o: Dictionary = r.seats[i]
		o["hp0"] = 50 if i == 1 else 10
		if o.human:
			o.run.over = {"win": false, "msg": "민심이 바닥났다"}
		else:
			o.bot.hp = 0
	r._off_out()
	r._reap()
	var alive := r.seats.filter(func(o): return not o.dead)
	if not r.seats[1].dead:
		_fail("끊긴 채 하루 지난 사람이 함께 무너진 페이즈에 살아남았다 (최후 1인 살리기)")
	elif not bool(r.seats[1].run.over.get("off", false)):
		_fail("함께 무너진 끊긴 사람의 over 에 off 가 없다: %s" % str(r.seats[1].run.over))
	if alive.size() != 1:
		_fail("함께 무너진 뒤 남은 자리 %d (기대 1)" % alive.size())
	r.rlog = null
	print("함께 무너짐 점검 —— 끊긴 사람 탈락 %s · 남은 자리 %s" % [str(r.seats[1].dead), str(alive.map(func(o): return o.name))])


## ③ bot_fill 은 한 사람 · 한 페이즈에 한 줄 (끊긴 자리 —— 아침 끝 채우기와 저녁 준비 끝 채우기가 겹치던 것)
func _fill_lines() -> void:
	var seen := {}
	var total := 0
	for fn in DirAccess.get_files_at(DIR):
		var f := FileAccess.open(DIR + "/" + fn, FileAccess.READ)
		while f != null and not f.eof_reached():
			var ln := f.get_line()
			if ln == "":
				continue
			var d = JSON.parse_string(ln)
			if d is Dictionary and str(d.get("ev", "")) == "bot_fill":
				total += 1
				var k := "%s/%d/%d" % [fn, int(d.day), int(d.phase)]
				seen[k] = int(seen.get(k, 0)) + 1
	for k in seen:
		if int(seen[k]) > 1:
			_fail("bot_fill 이 한 페이즈에 %d 줄 (%s)" % [int(seen[k]), k])
	if total == 0:
		_fail("bot_fill 기록이 하나도 없다 (기록 점검이 헛돈다)")
	print("bot_fill %d 줄 —— 한 페이즈에 한 줄" % total)
