extends Node
## 12/2 온라인 기록 한 판 재현 —— battle_start(pvp) 의 양쪽 덱 · 진형 · 사기 · 장비 · 키트를 그대로, 시드만 바꿔 여러 판
##   godot --headless --path . res://tests/match_probe.tscn -- --log=<jsonl> --day=5 --phase=0 [--seeds=200] [--ctl=me|foe]
## --ctl: 그쪽 기병을 같은 등급 다른 병종(창병 · 도적)으로 바꾼 대조 덱 —— '기병이어서 생기는 차'
## 출력: me 승률 · 길이 · 남은 병력 · 장수별 준 피해 몫
const Decks := preload("res://scripts/lab/battle_lab_decks.gd")
const Kit := preload("res://scripts/kit.gd")
const Share := preload("res://scripts/lab/lab_share.gd")
const CTL := {7: [["허저", 7, "창병"], ["위연", 7, "도적"], ["전위", 7, "창병"]], 8: [["관우", 8, "창병"]], 5: [["위연", 5, "도적"], ["허저", 5, "창병"], ["서황", 5, "창병"]]}


func _ready() -> void:
	PlayLog.enabled = false
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var ev := {}
	var f := FileAccess.open(str(args.get("log", "")), FileAccess.READ)
	while f != null and not f.eof_reached():
		var e = JSON.parse_string(f.get_line())
		if e is Dictionary and e.get("ev") == "battle_start" and e.get("kind") in ["pvp", "tour"] \
				and int(e.get("day", -1)) == int(args.get("day", 0)) and int(e.get("phase", -1)) == int(args.get("phase", 0)):
			ev = e
	if ev.is_empty():
		print("battle_start 를 못 찾음")
		get_tree().quit(1)
		return
	var index := Decks._card_index()
	var st := {"seed": 0, "knobs": {}, "kit_all": false}
	for side in ["me", "foe"]:
		var pre := "foe_" if side == "foe" else ""
		var cards: Array = (ev[side] as Dictionary).cards.duplicate(true)
		if str(args.get("ctl", "")) == side:
			var used := {}
			for i in cards.size():
				if str(cards[i][2]) == "기병":
					var pool: Array = CTL.get(int(cards[i][1]), [])
					var n := int(used.get(int(cards[i][1]), 0))
					if n < pool.size():
						cards[i] = _swap(pool[n], index)
						used[int(cards[i][1])] = n + 1
		var deck := []
		var drop := str(args.get("drop_" + side, ""))      # --drop_me=관우 —— 그쪽 덱에서 이름에 이 글자가 든 장수 빼기
		if drop != "":
			cards = cards.filter(func(r): return str(r[0]).find(drop) < 0)
		for row in cards:
			var key := JSON.stringify([str(row[0]), int(row[1]), str(row[2])])
			if not index.has(key):
				print("카드 없음: ", row)
				get_tree().quit(1)
				return
			deck.append(index[key])
		var kit := {}
		var raw = ev.get(pre + "kit", {})
		if raw is Dictionary:
			for k in raw:
				if deck.has(str(k)):
					kit[str(k)] = Kit.ups_of(raw, str(k))
		st["A" if side == "me" else "B"] = {"deck": deck, "form": str(ev.get(pre + "form", "eorin")), "morale": int(ev.get(pre + "morale", 100)),
			"equip": int(ev.get(pre + "equip", 0)) > 0, "kit": kit}
		var names := PackedStringArray()
		for k in deck:
			names.append("%s(%s)" % [DB.person(k), DB.C[k].tag])
		print("%s %s 사기 %d 키트 %s | %s" % [side, st["A" if side == "me" else "B"].form, int(ev.get(pre + "morale", 100)), kit, " ".join(names)])
	if args.has("mw"):      # --mw=0.2 —— 사기가 능력치에 곱하는 세기 (기본 0.4: 사기 0 → 0.6배 · 200 → 1.4배)
		Battle.morale_w = float(args.mw)
	var close := 0
	var mor := {"A": 0.0, "B": 0.0}
	var n := int(args.get("seeds", "200"))
	var w := 0.0
	var turns := 0.0
	var la := 0.0
	var lb := 0.0
	var dmg := {}
	var side_dmg := {"A": 0.0, "B": 0.0}
	var seeds := range(1, n + 1)
	if args.has("one"):      # --one=156132 —— 실험실 시드 한 판 (장수별 준 · 받은 피해)
		seeds = [int(args.one)]
		n = 1
	for sd in seeds:
		var bt: Dictionary = Share.battle(st, sd)
		Battle.tr_mul = {"A": 1.0, "B": 1.0}
		Battle.side_trait = {"A": {}, "B": {}}
		var b := RtBattle.new(bt.seed)
		var res: Dictionary = b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
		w += 0.5 if bool(res.get("draw", false)) else (1.0 if bool(res.win) else 0.0)
		turns += float(res.get("turns", 0))
		var mx := {"A": 0.0, "B": 0.0}
		var lf := {"A": 0.0, "B": 0.0}
		for u in res.get("roster", []):
			mx[u.camp] += float(u.max)
			lf[u.camp] += maxf(0.0, float(u.left))
		la += lf.A / maxf(1.0, mx.A)
		lb += lf.B / maxf(1.0, mx.B)
		if absf(lf.A / maxf(1.0, mx.A) - lf.B / maxf(1.0, mx.B)) < 0.15:
			close += 1
		var mc := {"A": 0, "B": 0}
		var ms := {"A": 0.0, "B": 0.0}
		for u in b.units:
			mc[u.camp] += 1
			ms[u.camp] += u.morale
		for cp in ["A", "B"]:
			mor[cp] += ms[cp] / maxf(1.0, mc[cp])
		if args.has("one"):
			for u in b.units:
				print("    %s %s 준 %d 받은 %d 사기 %.0f" % [u.camp, DB.person(u.c.id), roundi(u.dmg), roundi(u.taken), u.morale])
		for u in b.units:
			var key := "%s %s(%s)" % [u.camp, DB.person(u.c.id), u.c.tag]
			dmg[key] = float(dmg.get(key, 0.0)) + u.dmg
			side_dmg[u.camp] += u.dmg
		b.units.clear()
	print("== %d판 · me(A) 승률 %.1f%% · 길이 %.2f턴 · 남은 병력 me %.0f%% · foe %.0f%%" % [n, 100.0 * w / n, turns / n, 100.0 * la / n, 100.0 * lb / n])
	print("   박빙(남은 병력 차 15%%p 미만) %.0f%% · 끝날 때 평균 사기 me %.0f · foe %.0f" % [100.0 * close / n, mor.A / n, mor.B / n])
	var keys: Array = dmg.keys()
	keys.sort_custom(func(x, y): return dmg[x] > dmg[y])
	for key in keys:
		print("  %-16s 준 피해 몫 %4.1f%%" % [key, 100.0 * dmg[key] / maxf(1.0, side_dmg[str(key).substr(0, 1)])])
	get_tree().quit(0)


func _swap(spec: Array, index: Dictionary) -> Array:
	## 대조 카드 —— 이름(사람) · 등급 · 병종으로 실제 카드 이름 찾기
	for key in index:
		var row = JSON.parse_string(key)
		if DB.person(index[key]) == spec[0] and int(row[1]) == int(spec[1]) and str(row[2]) == spec[2]:
			return row
	return spec
