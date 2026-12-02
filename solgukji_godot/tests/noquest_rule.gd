extends Node
## 12/3 방 옵션 「토벌 없음」 점검 —— 점심(토벌) 단계가 빠지고, 토벌이 끝나던 시점에 보통 토벌 승리와 같은 보상이 held 로 쌓이는가 (기본 꺼짐 · 옛 클라이언트 · 저장)


class FakeSrv:
	var sent := []
	func send(peer, msg) -> void:
		sent.append([peer, msg])
	func room_closed(_code) -> void:
		pass


var fails := 0


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	print("%s · %s" % ["통과" if cond else "실패", what])


func _sum(d: Dictionary) -> int:
	var n := 0
	for k in d:
		n += int(d[k])
	return n


func _ready() -> void:
	PlayLog.enabled = false
	var old := Room.new(FakeSrv.new(), "OLD", "test", 4)
	ok(old.quest_on, "옵션 없이 만든 방(옛 클라이언트)은 토벌 있음")
	ok(Room.new(FakeSrv.new(), "X", "test", 4, true, 0, true, 1.0, "1").quest_on, "이상한 값은 토벌 있음")
	# 토벌 있는 방 —— 1일차 아침 → 점심
	var on := Room.new(FakeSrv.new(), "ON", "test", 4, true, 0, true, 1.0, false)
	on.add_human(1, "가", "t1", false)
	on.start()
	ok(bool(on.info(0).noon) and not bool(on.info(0).noquest), "토벌 있는 방 —— 방 정보 noon 참 · noquest 거짓")
	on.stage_end = 0.0
	on.tick()
	ok(on.stage == "noon", "토벌 있는 방 —— 아침 다음은 점심 (%s)" % on.stage)
	# 토벌 없는 방
	var srv := FakeSrv.new()
	var r := Room.new(srv, "NQ", "test", 4, true, 0, true, 1.0, true)
	r.add_human(1, "가", "t1", false)
	r.add_human(2, "나", "t2", false)
	r.start()
	var run: Run = r.seats[0].run
	ok(not run.quest_on and not run.quest_open(), "Run.quest_on 거짓 · 험지 고르기 닫힘")
	ok(not bool(r.info(0).noon) and bool(r.info(0).noquest), "방 정보 noon 거짓 · noquest 참")
	ok(run.set_quest_hard(true) == false, "험지 명령 거절")
	var d0 := run.day
	r.stage_end = 0.0
	r.tick()
	ok(r.stage != "noon", "아침 다음이 점심이 아니다 (%s)" % r.stage)
	ok(run.quest_done, "토벌 처리됨 (quest_done)")
	var h: Dictionary = run.held
	var want_base := int(DB.D.QUEST_BASE[d0]) + int(Run.quest_bonus({}, d0, true).base)
	ok(_sum(h.get("inv", {})) >= want_base, "기본패 held %d ≥ 토벌 기본 + 보너스 %d" % [_sum(h.get("inv", {})), want_base])
	var want_tk := 0
	for p in Run.no_empty_tier(DB.D.QUEST_REWARD[d0]):
		want_tk += int(p.n)
	ok(_sum(h.get("tickets", {})) >= want_tk, "선택권 held %d ≥ 토벌 선택권 %d" % [_sum(h.get("tickets", {})), want_tk])
	ok(_sum(h.get("bag", {})) == 1, "전리품 장비 1점 held")
	ok(int(h.get("merit", 0)) >= Run.MERIT_QUEST_WIN + Run.MERIT_PVP, "전공 held %d (토벌 승리 + 대전)" % int(h.get("merit", 0)))
	# 점검 모드는 대전 준비가 없어 대전까지 한 번에 간다 —— 토벌 몫만 따로: 새 Run 에 quest_auto_win
	var u := Run.new()
	u.new_game(11)
	u.mp = true
	u.quest_on = false
	u.quest_auto_win()
	var uh: Dictionary = u.held
	ok(u.quest_done and int(uh.get("merit", 0)) == Run.MERIT_QUEST_WIN and _sum(uh.get("bag", {})) == 1, "quest_auto_win 단독 —— 전공 +1 · 장비 1점")
	ok(_sum(uh.get("inv", {})) >= int(DB.D.QUEST_BASE[0]) + int(Run.quest_bonus({}, 0, true).base) and _sum(uh.get("tickets", {})) >= want_tk, "quest_auto_win 단독 —— 기본패 %d · 선택권 %d" % [_sum(uh.get("inv", {})), _sum(uh.get("tickets", {}))])
	var hard_t := u.quest_hard_tier()
	var want_u := want_tk + 1
	ok(_sum(uh.get("tickets", {})) >= want_u and int(u.last_spoil.get("hard_tier", -1)) == hard_t, "험지 돌파 선택권(%d등급) 포함 —— 선택권 %d ≥ %d" % [hard_t, _sum(uh.get("tickets", {})), want_u])
	ok(u.last_spoil != null and bool(u.last_spoil.get("auto", false)) and bool(u.last_spoil.get("held", false)), "last_spoil.auto · held(아침 지급)")
	ok(u.hp == Run.HP_MAX and u.inv.is_empty() == u.inv.is_empty(), "민심 그대로")
	u.quest_auto_win()
	ok(int(u.held.get("merit", 0)) == Run.MERIT_QUEST_WIN, "두 번 불러도 한 번만")
	var back := Run.new()
	back.from_dict(JSON.parse_string(JSON.stringify(run.to_dict())))
	ok(not back.quest_on, "저장 · 전송 뒤에도 토벌 없음")
	var legacy := Run.new()
	var dd := run.to_dict()
	dd.erase("quest_on")
	legacy.from_dict(dd)
	ok(legacy.quest_on, "옛 저장(quest_on 없음)은 토벌 있음")
	# 여러 날 돌려 점심이 한 번도 없는가 · 아침마다 보상이 들어오는가
	var noon_n := 0
	var mornings := 0
	var guard := 0
	while r.stage != "over" and r.day < 4 and guard < 400:
		guard += 1
		if r.stage == "noon":
			noon_n += 1
		var st := r.stage
		r.stage_end = 0.0
		r.tick()
		if st != "morning" and r.stage == "morning":
			mornings += 1
			ok(run.quest_done == false or run.over != null, "%d일차 %d 아침 —— 새 페이즈 토벌 남음" % [r.day + 1, r.phase])
	ok(noon_n == 0, "여러 날 동안 점심 단계 0번 (아침 %d번 지남)" % mornings)
	ok(mornings >= 6, "진행이 멈추지 않음 (아침 %d번)" % mornings)
	var solo := Run.new()
	solo.new_game(7)
	ok(solo.quest_on and solo.quest_open(), "혼자 하기는 토벌 그대로")
	print("토벌 없음 점검 —— 실패 %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)
