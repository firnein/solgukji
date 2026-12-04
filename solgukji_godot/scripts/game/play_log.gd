class_name PlayLog
## 플레이 기록 (11/5 사용자: PC 로 몇 판 해 볼 테니 게임이 어디서 쉬워지는지 판단할 수 있게 로그를 남겨라)
## 판마다 user://playlog/<시작 시각>_<시드>.jsonl 에 한 줄씩 쌓는다 (이어 하기도 같은 파일에 덧붙인다).
## 분석: python tools/scripts/analyze_playlog.py  → docs/플레이_분석.html
## 한 줄 = {"ts": 유닉스 초, "ev": 종류, "day", "phase", ...}
##   start / resume   판 시작 · 이어 하기
##   act              행동 (Run.COMMANDS —— 징집 · 선택 · 조합 · 편성 …) 과 그 결과
##   page             탭 이동 (어디서 시간을 쓰는지)
##   battle_start     전투 시작 —— 내 편성 · 적 편성 · 전력 비
##   battle_end       전투 결과 —— 승패 · 잔존 병력 비 · 부대별 기록 · 개입(고유기 · 군령) · 배속
##                    11/22 부대별 기록에 카드 번호(id) · 장비(items) · 피해 종류(kind) · 도트(dot) · 막힌 피해(blk) · 넘친 피해(over) · 깎기 기여(gain) ·
##                    고유기 횟수 · 시각(ult · ult_tm) · 기술 횟수(sk) · 개성 발동(sig) · 무너진 시각(out_tm, 버티면 −1). battle_start 에 tk(내 군략 · 연구) · foe_plan
##   phase_end        페이즈 끝 —— 걸린 시간 · 보유 패 · 덱 · 선택권 · 봇 전력
##   over             판 끝

static var enabled := true
static var dir := "user://playlog"      # 봇 기준선은 user://playlog_bot (tests/play_log_bot)
static var _f: FileAccess
static var _seed := ""
static var _phase_t0 := 0.0
static var _page := ""
static var _page_t0 := 0.0
static var page_time := {}       # 이 페이즈에서 탭마다 머문 초


static func _now() -> float:
	return Time.get_unix_time_from_system()


## 판이 바뀌었으면 그 판의 파일을 연다
static func ensure(run, kind := "resume") -> bool:
	if not enabled or run == null:
		return false
	var sd := str(run.rng.seed)
	if _f != null and sd == _seed:
		return true
	DirAccess.make_dir_recursive_absolute(dir)
	var path := ""
	for fn in DirAccess.get_files_at(dir):
		if fn.ends_with("_%s.jsonl" % sd):
			path = dir + "/" + fn
	if path == "":
		var st := Time.get_datetime_dict_from_system()
		path = dir + "/%04d%02d%02d_%02d%02d%02d_%s.jsonl" % [st.year, st.month, st.day, st.hour, st.minute, st.second, sd]
	_f = FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if _f == null:
		return false
	_f.seek_end()
	_seed = sd
	_phase_t0 = _now()
	page_time = {}
	_put(run, kind, {"seed": sd, "os": OS.get_name(), "ver": Changelog.version()})      # 11/9 첫 유저 기록의 ver 가 비어 있었다 (project.godot 에 version 없음) —— changelog 맨 앞 버전
	return true


static func _put(run, ev: String, data: Dictionary) -> void:
	if _f == null:
		return
	var d := {"ts": snappedf(_now(), 0.01), "ev": ev, "day": run.day, "phase": run.phase}
	d.merge(data)
	_f.store_line(JSON.stringify(d))
	_f.flush()


static func note(run, ev: String, data := {}) -> void:
	if ensure(run):
		_put(run, ev, data)


## 카드 한 장 —— [이름, 등급, 병종]
static func card(k) -> Array:
	if k == null or not DB.C.has(k):
		return []
	var c: Dictionary = DB.C[k]
	return [c.name, int(c.tier), c.tag]


static func side(cards: Array) -> Dictionary:
	var out := []
	var tr := 0
	var pv := 0
	for k in cards:
		if k == null or not DB.C.has(k):
			continue
		out.append(card(k))
		tr += int(DB.C[k].tr)
		pv += int(DB.C[k].pv)
	return {"cards": out, "tr": tr, "pv": pv}


static func new_game(run) -> void:
	_f = null
	_seed = ""
	ensure(run, "start")


## auto —— 누르지 않고 저절로 된 것 (11/25 자동 징집): 줄에 "auto": true
static func act(run, m: String, a: Array, r, auto := false) -> void:
	if not ensure(run):
		return
	var d := act_data(m, a, r, run)
	if auto:
		d["auto"] = true
	_put(run, "act", d)


## act 한 줄의 내용 —— 온라인 방 기록(RoomLog)도 같은 형식을 쓴다 (11/10)
static func act_data(m: String, a: Array, r, run_ = null) -> Dictionary:
	var d := {"m": m, "a": a}
	match m:
		"do_draw", "random_grant":
			d["got"] = (r if r is Array else []).map(func(k): return card(k))
		"pick", "forge", "pick_unique":
			d["card"] = card(str(a[0])) if not a.is_empty() else []
			d["ok"] = bool(r)
			if m == "forge" and bool(r) and not a.is_empty():
				d["got"] = [card(str(a[0]))]      # 조합 결과 카드
		"place":
			d["card"] = card(str(a[1])) if a.size() > 1 else []
		"sell":      # 11/13 유닛 판매 —— 판 장수 · 받은 군량
			d["card"] = card(str(a[0])) if not a.is_empty() else []
			d["ok"] = bool(r)
			if bool(r) and not a.is_empty():
				d["grain_gain"] = Run.sell_price(str(a[0]))
		"buy":       # 11/13 군량 상점 —— 산 등급 · 낸 군량 · 받은 장수
			if not a.is_empty() and (a[0] is int or a[0] is float):
				d["cost"] = Run.shop_price(int(a[0]))
			d["ok"] = r != null
			if r is String:
				d["got"] = [card(r)]
		"kit_up":    # 11/27 장수 키트 강화 —— 장수 · 칸 · 강화 이름 · 낸 전공 · 그 장수의 강화한 칸(명령 뒤)
			d["card"] = card(str(a[0])) if not a.is_empty() else []
			d["ok"] = r is bool and r
			if d.ok and a.size() >= 2 and run_ != null:
				var ups: Array = Kit.ups_of(run_.kit, str(a[0]))
				d["slot"] = str(a[1])
				d["up"] = str(Kit.cell(str(a[0]), str(a[1])).get("up", {}).get("n", ""))
				d["ups"] = ups
				d["cost"] = int(Kit.up_costs(str(a[0]))[clampi(ups.size() - 1, 0, Kit.MAX_UP - 1)])      # 12/4 등급마다 값
	if run_ != null and run_.get("grain") != null:
		d["grain"] = int(run_.grain)      # 명령 뒤 남은 군량
	if m == "kit_up" and run_ != null and run_.get("merit") != null:
		d["merit"] = int(run_.merit)      # 명령 뒤 남은 전공
	return d


static func page(run, pg: String) -> void:
	if not enabled or _f == null or run == null or str(run.rng.seed) != _seed:      # 판을 열기 전(타이틀) 탭 이동은 적지 않는다
		return
	var t := _now()
	if _page != "":
		page_time[_page] = snappedf(float(page_time.get(_page, 0.0)) + t - _page_t0, 0.1)
	_page = pg
	_page_t0 = t
	_put(run, "page", {"to": pg})


static func battle_start(run, bt: Dictionary) -> void:
	if not ensure(run):
		return
	var a := battle_start_data(bt)
	a["tk"] = tac_state(run)
	_put(run, "battle_start", a)


## 11/22 사용자 "전투 지표 넣어" —— 이 전투에 든 내 군략 · 연구 상태 (단계 계획 · 늘 켜짐 · 영구 효과 이름 · 고른 연구 횟수)
const Tac := preload("res://scripts/tactics.gd")      # class_name 없이 (Run 과 같은 방식)
const Kit := preload("res://scripts/kit.gd")          # 11/27 장수 키트 강화 (전공 · 강화 상태 기록)
static func tac_state(run) -> Dictionary:
	if run == null:
		return {}
	if not Run.tac_on:      # 11/27 군략이 꺼졌다 —— 연구 상태만 (영구 효과 이름 · 고른 연구 횟수)
		return {"perm": (run.tk_perm.get("notes", []) as Array).duplicate(), "rs": (run.rs_done as Dictionary).duplicate()}
	return {"plan": (run.tk_plan as Array).duplicate(), "own": Tac.own_of(run.tk_hand), "perm": (run.tk_perm.get("notes", []) as Array).duplicate(),
		"rs": (run.rs_done as Dictionary).duplicate()}


static func battle_start_data(bt: Dictionary) -> Dictionary:
	var a := side(bt.a.cards)
	var b := side(bt.b.cards)
	var d := {"kind": bt.kind, "title": bt.title, "seed": bt.seed,
		"me": a, "foe": b, "form": bt.a.form, "foe_form": bt.b.form, "tac": bt.a.get("tac", ""), "foe_tac": bt.b.get("tac", ""),
		"morale": bt.a.morale, "foe_morale": bt.b.morale, "equip": bt.a.equip.filter(func(x): return x != null).size(),
		"foe_equip": (bt.b.equip if bt.b.equip else []).filter(func(x): return x != null).size(),
		"tr_ratio": snappedf(float(a.tr) / maxf(1.0, float(b.tr)), 0.001),
		"foe_plan": ((bt.b.get("plan", {}) as Dictionary).get("p", []) as Array).duplicate()}      # 11/22 상대의 이번 단계 군략 계획
	# 11/27 이 전투에 든 키트 강화 {카드 id: {칸: [강화 …]}} —— 있을 때만 (강화 없는 판의 줄은 예전 그대로)
	for pair in [["kit", bt.a.get("kit")], ["foe_kit", bt.b.get("kit")]]:
		if pair[1] is Dictionary and not (pair[1] as Dictionary).is_empty():
			d[pair[0]] = (pair[1] as Dictionary).duplicate(true)
	return d


static func battle_end(run, bt, res: Dictionary, view_len: float, inputs: Array, speeds: Dictionary) -> void:
	if not ensure(run):
		return
	_put(run, "battle_end", battle_end_data(bt, res, view_len, inputs, speeds))


static func battle_end_data(bt, res: Dictionary, view_len: float, inputs: Array, speeds: Dictionary) -> Dictionary:
	var units := []
	var left := {"A": 0, "B": 0}
	var mx := {"A": 0, "B": 0}
	var per := unit_events(res)
	for u in res.get("roster", []):
		left[u.camp] += maxi(0, int(u.left))
		mx[u.camp] += int(u.max)
		var row := {"camp": u.camp, "name": u.name, "tier": int(u.tier), "tag": u.tag, "line": u.line,
			"dmg": int(u.dmg), "taken": int(u.get("taken", 0)), "heal": int(u.heal), "kills": int(u.kills),
			"mdmg": float(u.mdmg), "left": maxi(0, int(u.left)), "max": int(u.max), "alive": bool(u.alive)}
		# 11/22 사용자 "전투 지표 넣어" —— 카드 번호 · 장비 · 피해 종류 · 도트 · 막힌 피해 · 넘친 피해 · 깎기 기여 · 고유기 · 기술 · 개성 횟수 · 무너진 시각
		row["id"] = str(u.get("id", ""))
		var its := []
		for it in [u.get("item"), u.get("item2")]:
			if it != null and DB.IT.has(it):
				its.append(str(DB.IT[it].name))
		row["items"] = its
		row["kind"] = DB.dmg_kind(str(u.tag))
		for k in ["dot", "blk", "over", "gain"]:
			row[k] = int(u.get(k, 0))
		var pe: Dictionary = per.get(str(u.get("key", "")), {})
		row["ult"] = int(pe.get("ult", 0))
		row["ult_tm"] = pe.get("ult_tm", [])
		row["sk"] = int(pe.get("sk", 0))
		row["sig"] = int(pe.get("sig", 0))
		row["out_tm"] = pe.get("out_tm", -1.0)      # 무너진(패주 · 전멸) 시각 초, 끝까지 버텼으면 −1
		units.append(row)
	var ult := 0
	var cmd := 0
	for x in inputs:
		if x is Array and x.size() > 2:
			if str(x[2]) == "ult": ult += 1
			else: cmd += 1
	# 11/17 실제로 터진 고유기 · 군령 수 (A = 나) —— 온라인은 서버가 입력 없이 돌려 ult_inputs 가 늘 0 이라, 판도는 이것으로 본다
	var fired := {"ult": {"A": 0, "B": 0}, "cmd": {"A": 0, "B": 0}}
	for e in res.get("ev", []):
		var fx = e.get("fx")
		if fx == "ult":
			var k := str(e.get("a", ""))
			if k.begins_with("A") or k.begins_with("B"):
				fired.ult[k[0]] += 1
		elif fx == "cmd":
			var cp := str(e.get("camp", ""))
			if cp == "A" or cp == "B":
				fired.cmd[cp] += 1
	return {"ult_fired": fired.ult.A, "foe_ult_fired": fired.ult.B, "cmd_fired": fired.cmd.A, "foe_cmd_fired": fired.cmd.B,
		"kind": bt.kind if bt else "", "win": bool(res.win), "draw": bool(res.draw),
		"alive": int(res.left), "foe_alive": int(res.eLeft), "troops": left.A, "foe_troops": left.B,
		"troops_max": mx.A, "foe_troops_max": mx.B,
		"left_ratio": snappedf(float(left.A) / maxf(1.0, float(mx.A)), 0.001),
		"foe_left_ratio": snappedf(float(left.B) / maxf(1.0, float(mx.B)), 0.001),
		"perf_r": snappedf(Run.my_left_ratio(res), 0.001),      # 11/10 토벌 성과 보너스가 쓰는 내 잔존 병력 비 (left_ratio 와 같다 · 분석용)
		"turns": res.get("turns", 0), "view_sec": snappedf(view_len, 0.1),
		"mvp": res.mvp.name if res.get("mvp") else "", "ult_inputs": ult, "cmd_inputs": cmd, "speeds": speeds,
		"chains": res.get("chains", {}), "units": units}


## 11/22 전투 사건(res.ev)에서 부대(key)마다 —— 고유기 횟수 · 시각, 기술(장수 기술 · 병종 기술) 횟수, 개성 발동 횟수, 무너진 시각.
## 개성 사건의 주인은 전투 장수창(BattleUnitCard._sig_who)과 같은 규칙
static func unit_events(res: Dictionary) -> Dictionary:
	var per := {}
	var get_p := func(k: String) -> Dictionary:
		if not per.has(k):
			per[k] = {"ult": 0, "ult_tm": [], "sk": 0, "sig": 0, "out_tm": -1.0}
		return per[k]
	for e in res.get("ev", []):
		var tm := snappedf(float(e.get("tm", 0.0)), 0.1)
		match str(e.get("fx", "")):
			"ult":
				var p: Dictionary = get_p.call(str(e.get("a", "")))
				p.ult += 1
				(p.ult_tm as Array).append(tm)
			"skill":
				var ps: Dictionary = get_p.call(str(e.get("a", "")))
				ps.sk += 1
			"rout":
				var p: Dictionary = get_p.call(str(e.get("f", "")))
				if float(p.out_tm) < 0.0:
					p.out_tm = tm
		if e.get("sig", false):
			var who := str(e.healer) if e.has("healer") else (str(e.get("a", e.get("f", ""))) if str(e.get("fx", "")) == "debuff" else str(e.get("f", "")))
			var pg: Dictionary = get_p.call(who)
			pg.sig += 1
	per.erase("")
	return per


static func after_battle(run) -> void:
	if not ensure(run):
		return
	## 11/9 민심(hp) 기록 —— reward · phase_end · over
	_put(run, "reward", reward_data(run))
	if run.over != null:
		over(run)


static func reward_data(run) -> Dictionary:
	var d := {"strikes": run.strikes, "hp": run.hp, "hp_loss": run.last_hp_loss, "w": run.my_w, "l": run.my_l, "tickets": run.tickets.duplicate(),
		"spoil": run.last_spoil, "inv_n": _inv_n(run)}
	# 11/27 전공 —— 가진 것(merit) · 이 전투로 번 것(merit_gain) · 아침 지급을 기다리는 것(merit_held, 온라인)
	d["merit"] = int(run.merit)
	d["merit_gain"] = int((run.last_spoil as Dictionary).get("merit", 0)) if run.last_spoil is Dictionary else 0
	if int((run.held as Dictionary).get("merit", 0)) > 0:
		d["merit_held"] = int(run.held.merit)
	if run.last_spoil is Dictionary and (run.last_spoil as Dictionary).has("perf_r"):      # 11/10 토벌 성과 보너스 (분석용 추가 필드)
		d["bonus_base"] = int(run.last_spoil.get("bonus", 0))
		d["bonus_ticket"] = int(run.last_spoil.get("bonus_ticket", 0))
		d["perf_r"] = float(run.last_spoil.perf_r)
	return d


static func _inv_n(run) -> int:
	var n := 0
	for k in run.inv:
		n += int(run.inv[k])
	return n


static func phase_end(run) -> void:
	if not ensure(run):
		return
	if _page != "":
		page_time[_page] = snappedf(float(page_time.get(_page, 0.0)) + _now() - _page_t0, 0.1)      # 지금 탭에 머문 시간까지 더한다
		_page_t0 = _now()
	var d := {"sec": snappedf(_now() - _phase_t0, 0.1), "page_sec": page_time.duplicate()}
	d.merge(phase_end_data(run))
	_put(run, "phase_end", d)
	_phase_t0 = _now()
	page_time = {}


## 강화에 쓴 전공 합 —— 장수마다 1 · 2번째 강화 값(Kit.UP_COST)
static func kit_spent(kit) -> int:
	var n := 0
	if kit is Dictionary:
		for k in kit:
			for i in Kit.ups_of(kit, k).size():
				n += int(Kit.up_costs(k)[mini(i, Kit.MAX_UP - 1)])      # 12/4 등급마다 값
	return n


## 페이즈 끝 스냅샷 (걸린 시간 · 탭 시간 빼고) —— 온라인 방 기록(RoomLog)도 같은 형식
static func phase_end_data(run) -> Dictionary:
	var tiers := {}
	for k in run.inv:
		var t := str(DB.C[k].tier) if DB.C.has(k) else "?"
		tiers[t] = int(tiers.get(t, 0)) + int(run.inv[k])
	var bots := []
	for b in run.bots:
		bots.append(int(b.pv))
	return {"deck": side(run.board), "form": run.form, "tac": run.tac, "my_pv": run.my_pv(), "inv_n": _inv_n(run), "inv_tiers": tiers,
		"bag_n": run.bag.values().reduce(func(s, x): return s + int(x), 0), "equip": run.equipped_count(),
		"tickets": run.tickets.duplicate(), "strikes": run.strikes, "hp": run.hp, "w": run.my_w, "l": run.my_l, "rank": run.rank(),
		"bot_pv": bots, "myth": run.myth_made,
		"merit": int(run.merit), "kit": (run.kit as Dictionary).duplicate(true), "kit_spent": kit_spent(run.kit)}      # 11/27 전공 · 키트 강화 상태 · 강화에 쓴 전공 합


static func over(run) -> void:
	if not ensure(run) or run.over == null:
		return
	_put(run, "over", over_data(run))


static func over_data(run) -> Dictionary:
	return {"win": bool(run.over.win), "msg": str(run.over.msg), "hp": run.hp, "w": run.my_w, "l": run.my_l,
		"rank": run.rank(), "my_pv": run.my_pv(), "deck": side(run.board),
		"of": int(run.over.get("of", 0)), "day_end": run.day + 1}      # 11/12 최후 1인 —— 옛 "tour"(토너먼트 순위) 대신 최종 순위(rank) · 처음 세력 수 · 끝난 일차
