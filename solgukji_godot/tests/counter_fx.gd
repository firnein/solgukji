extends Control
## 11/28 받아치기 연출 점검 (사용자: "받아치기에 연출 이펙트가 빠진듯") —— 받아치기(ult_clash)가 나오는 판을 찾아 BattleView(삽화)로 제 속도 재생하며
## 받아치기 사건마다 ① 사선 컷인(hud.cut.clash)이 떴나 ② 그동안 느려졌나(slow_t) ③ 묶음 고유기(ult.clash)마다 이름 알림 · 삽화 고유기 이펙트(WarPainting.ults)가 들어갔나를 센다.
## 실행 (화면 없이): godot --headless --fixed-fps 60 --path . res://tests/counter_fx.tscn -- [--n=3] [--seed=1] [--shot=저장.png --at=0.6]
## --shot 은 창을 띄워 첫 받아치기 컷인을 --at 초에 저장한다 (headless 아님) · --seq=폴더 는 묶음 고유기가 맞은 뒤 0.3 · 0.8 전장초 화면 · --v 는 사건 · 컷인 시각 · --fx=고유기 연출 설정(기본 1)
## 「컷인에 덮인 이펙트」: 묶음 고유기가 맞은 뒤 0.5 전장초 안에 컷인이 화면을 덮은 수 —— 11/28 고치기 전 8판 54개 중 14 → 0 (BattleView._clash_cut_waits)

var _args := {}
var _seq_n := 0


func _ready() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	get_tree().create_timer(900.0).timeout.connect(func(): get_tree().quit(1))
	PlayLog.enabled = false
	Settings.type2 = true
	Settings.war_painting = true
	Settings.ult_fx = int(_args.get("fx", "1"))
	theme = UI.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pool := []
	for k in DB.C:
		var c: Dictionary = DB.C[k]
		if DB.is_foe(k) or str(c.get("kind", "")) == "retired" or int(c.tier) < 6 or not DB.has_ult(k):
			continue
		pool.append(k)
	pool.sort()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(_args.get("seed", "1"))
	var want := int(_args.get("n", "3"))
	var tot := {"clash": 0, "cut": 0, "slow": 0, "ults": 0, "notice": 0, "fx": 0, "kit": 0, "kc": 0, "kl": 0, "cov": 0, "hf": 0, "hl": 0}
	var done := 0
	for tries in 200:
		if done >= want:
			break
		var a := []
		var b := []
		var p := pool.duplicate()
		for i in 14:
			var j := rng.randi() % p.size()
			(a if i % 2 == 0 else b).append(p[j])
			p.remove_at(j)
		var sd := rng.randi() % 100000
		var res = RtBattle.make(sd).run(DB.auto_place(a, "eorin"), "eorin", 100.0, null, DB.auto_place(b, "eorin"), "eorin", 100.0, null, "", "", [], {"A": "smart", "B": "smart"})
		if not (res is Dictionary) or not res.ev.any(func(e): return e.get("fx") == "ult_clash"):
			continue
		done += 1
		var r: Dictionary = await _one(res)
		print("CF 판 %d (seed %d) | 받아치기 %d · 컷인 %d · 느려짐 %d | 묶음 고유기 %d · 이름 알림 %d · 삽화 이펙트 %d · 키트 장수 %d · 키트 R 발동 %d(맨 앞 하나만 그리면 %d) · 컷인에 덮인 이펙트 %d" % [done, sd, r.clash, r.cut, r.slow, r.ults, r.notice, r.fx, r.kit, r.kc, r.kl, r.cov])
		for k in tot:
			tot[k] += int(r[k])
		if _args.has("shot"):
			break
	print("CFSUM | 받아치기 %d · 컷인 %d · 느려짐 %d | 묶음 고유기 %d · 이름 알림 %d · 삽화 이펙트 %d · 키트 장수 %d · 키트 R 발동 %d(맨 앞 하나만 그리면 %d) · 컷인에 덮인 이펙트 %d · R 맞은 뒤 맨 앞 프레임 %d/%d" % [tot.clash, tot.cut, tot.slow, tot.ults, tot.notice, tot.fx, tot.kit, tot.kc, tot.kl, tot.cov, tot.hl, tot.hf])
	get_tree().quit(0)


func _one(res: Dictionary) -> Dictionary:
	var view := BattleView.new()
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(view)
	await get_tree().process_frame
	view.play_res(res, "pvp")
	var out := {"clash": 0, "cut": 0, "slow": 0, "ults": 0, "notice": 0, "fx": 0, "kit": 0, "kc": 0, "kl": 0, "cov": 0, "hf": 0, "hl": 0}
	var cgs := []      # 받아치기 사건이 든 묶음 번호
	var ugs := []      # 묶음 고유기 묶음 번호
	for i in view.groups.size():
		var g: Dictionary = view.groups[i]
		for k in g.ev:
			if str(res.ev[k].get("fx", "")) == "ult_clash":
				cgs.append(i)
				out.clash += 1
		if g.ult != null and bool(g.ult.get("clash", false)):
			ugs.append(i)
			out.ults += 1
			if str(g.ult.get("slot", "")) == "r":
				out.kit += 1
	if _args.has("v"):
		for i in res.ev.size():
			var e: Dictionary = res.ev[i]
			if e.get("fx") != "ult_clash":
				continue
			var parts := []
			for m in [str(e.a)] + Array(e.get("by", [])):
				var how := "?"
				for j in range(i + 1, res.ev.size()):
					var f: Dictionary = res.ev[j]
					if str(f.get("fx", "")) == "ult" and str(f.a) == m:
						how = "ult@%.2f%s" % [float(f.t), " clash" if f.get("clash", false) else ""]
						break
					if str(f.get("fx", "")) in ["ult_cut", "rout"] and str(f.get("f", "")) == m:
						how = "%s@%.2f" % [f.fx, float(f.t)]
						break
				parts.append("%s %s" % [m, how])
			print("  엔진 받아치기 @%.2f : %s" % [float(e.t), " / ".join(parts)])
	var seen_cut := false
	var seen_slow := false
	var u_done := {}
	var shot := str(_args.get("shot", ""))
	var frames := 0
	while not view.finished and frames < 60 * 400:
		await get_tree().process_frame
		frames += 1
		var cut = view.hud.cut
		var in_clash: bool = cut != null and cut.has("clash")
		if in_clash and not seen_cut:
			out.cut += 1
			if _args.has("v"):
				print("  [%.2f] 받아치기 컷인 %s ↔ %s" % [view.clock, ",".join(cut.A.map(func(x): return "%s『%s』" % [x.who, x.name])), ",".join(cut.B.map(func(x): return "%s『%s』" % [x.who, x.name]))])
		if in_clash and view.slow_t > 0 and not seen_slow:
			out.slow += 1
			seen_slow = true
		if not in_clash:
			seen_slow = false
		seen_cut = in_clash
		if in_clash and shot != "" and float(cut.t) >= float(_args.get("at", "0.6")):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(shot)
			print("캡처 %s (cut.t=%.2f)" % [shot, float(cut.t)])
			shot = ""
		var pt = view.type2.painting if view.type2 != null else null
		for i in ugs:
			var g: Dictionary = view.groups[i]
			if not g.has("lite"):      # 아직 _start_ult 전
				continue
			var who := str(g.who)
			if not u_done.has(i):
				u_done[i] = {"t": view.clock, "n": false, "f": false}
				if _args.has("v"):
					print("  [%.2f] 묶음 고유기 시작 %s『%s』 vfx=%s (엔진 %.2f) · 컷인 %s" % [view.clock, who, str(g.ult.get("name", "")), str(g.ult.get("vfx", "")), float(g.t), "없음" if view.hud.cut == null else ("받아치기" if view.hud.cut.has("clash") else "고유기")])
			var st: Dictionary = u_done[i]
			if view.clock - float(st.t) > 4.0:
				continue
			var seq := str(_args.get("seq", ""))      # --seq=폴더 : 묶음 고유기가 맞은 뒤 0.3 · 0.8 전장초에 한 장씩 (창 모드)
			for dt_ in [0.3, 0.8]:
				var tagk := "s%.1f" % dt_
				if seq != "" and st.has("imp") and not st.has(tagk) and view.clock - float(st.imp) >= dt_ and _seq_n < 12:
					st[tagk] = true
					_seq_n += 1
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("%s/ctr_%02d_%s_%s.png" % [seq, _seq_n, who, tagk])
			if not st.n and (view.hud.ult_notices.A + view.hud.ult_notices.B).any(func(n): return str(n.key) == who):
				st.n = true
				out.notice += 1
			if not st.f and pt != null and pt.ults.any(func(e): return str(e.a) == who and str(e.phase) == "impact"):
				st.f = true
				out.fx += 1
				st["imp"] = view.clock
			# 맞는 순간부터 0.5 전장초 안에 컷인이 화면을 덮었다 —— 이펙트가 컷인 밑에 묻힌다
			if st.has("imp") and not st.has("cov") and view.clock - float(st.imp) < 0.5 and view.hud.cut != null:
				st["cov"] = true
				out.cov += 1
				print("  덮임: %s 『%s』 맞은 뒤 %.2f · 컷인 %s t=%.2f" % [who, str(g.ult.get("name", "")), view.clock - float(st.imp), "받아치기" if view.hud.cut.has("clash") else "고유기", float(view.hud.cut.t)])
			# 키트 R 발동(칸 고리 · 맞은 표식 · vfx 띠)이 그려지는가 —— 맨 앞 발동 하나만 그리는 규칙(focus_cast, main 미커밋)이면 몇 개가 살아남나
			if pt != null and pt.kit != null:
				var lc := float(pt.last_clock)
				var mine = null
				var lead := {}
				for c: Dictionary in pt.kit.casts:
					if lc < float(c.start) or lc > float(c.hit) + (0.65 if c.slot == "r" else 0.42) or c.slot == "p":
						continue
					if str(c.key) == who and c.slot == "r":
						mine = c
					if lead.is_empty() or (c.slot == "r" and lead.slot != "r"):
						lead = c
				if mine != null:
					if not st.has("kc"):
						st["kc"] = true
						out.kc += 1
					if is_same(lead, mine) and not st.has("kl"):
						st["kl"] = true
						out.kl += 1
					if lc >= float(mine.hit):      # 맞는 순간 뒤 (R 띠 · 맞은 표식이 그려지는 구간) —— 맨 앞 발동으로 뽑힌 프레임 비율
						out.hf += 1
						out.hl += 1 if is_same(lead, mine) else 0
	view.queue_free()
	await get_tree().process_frame
	return out
