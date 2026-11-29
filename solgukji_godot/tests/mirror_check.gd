extends Node
const Share := preload("res://scripts/lab/lab_share.gd")
## 11/29 거울전 점검 —— 같은 덱 · 같은 진형 · 같은 사기끼리 붙여 A(아군) 승률이 50% 에서 벗어나는지 본다 (진영 치우침)
##   godot --headless --path . res://tests/mirror_check.tscn -- [--n=100] [--s0=1] [--path=lab|eng|eqs] [--only=관우덱,조운9] [--deck=c1,c2,...] [--form=anwol] [--check=1]
##   path: lab = 실험실 _sim 과 같은 길 (Share.battle → Run.simulate, 장비는 시드로 양쪽 따로) · eng = RtBattle.run 직접 (장비 없음)
##         eqs = RtBattle.run 직접 · 양쪽에 똑같은 장비 (완전 거울)
##   --check=1 : 덱마다 |A 승률 − 50%| 가 99% 신뢰구간(±2.6σ) 밖이거나, 모든 덱을 합친 승률이 합친 판 수의 99% 구간 밖이면 MIRROR FAIL · 종료 코드 1
##   --pos=1 : 첫 판 배치(자리 · 좌표)를 찍어 A/B 대칭인지 본다
##   --fairdbg=1|2 : 처리 순서를 늘 A 먼저 / 늘 B 먼저 (원인 가르기) · --off=ults,passives,inyeon,counter,… 기능 끄기 · --eqab=1 A/B 장비 맞바꿈
## 11/29 측정 (eng, 7덱 × 300판 = 2100판씩): 고치기 전 52.6% (4900판) · 늘 A 먼저 63.6 · 늘 B 먼저 40.4 (가운데 52.0 —— 순서 말고 다른 치우침)
##   → 비켜 가기(_steer)의 바로 앞 적 동점 쪽이 진영 따라 반대였다(고친 뒤 50.0%, 4200판). 실험실 길 49.9% (2100판).
##   실험실에서 같은 덱이 33% 로 보이던 것: 씨앗 1~30 은 장비 운이 B 쪽(같은 씨앗 · A/B 장비만 맞바꾸면 50%) —— 작은 판 수 · 고정 씨앗의 운. 판 수를 100 이상으로

const DECKS := {
	# 실험실 사용자 덱 —— 신화 1 + 불멸 손책 · 조운 · 손권 · 조조 · 진궁 + 기인 전위 + 희귀 황권 · 전풍
	"관우덱": ["c177", "L08", "L05", "c163", "L17", "L49", "K02", "H27", "R14"],
	"감녕덱": ["c197", "L08", "L05", "c163", "L17", "L49", "K02", "H27", "R14"],
	"장비덱": ["c178", "L08", "L05", "c163", "L17", "L49", "K02", "H27", "R14"],
	"여포덱": ["c181", "L08", "L05", "c163", "L17", "L49", "K02", "H27", "R14"],
	"위연덱": ["c199", "L08", "L05", "c163", "L17", "L49", "K02", "H27", "R14"],
	"조운9": ["c83", "c83", "c83", "c83", "c83", "c83", "c83", "c83", "c83"],
	"손책9": ["L08", "L08", "L08", "L08", "L08", "L08", "L08", "L08", "L08"],
}

var args := {}


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	RtBattle.fair_debug = int(args.get("fairdbg", "0"))
	if args.has("fair"):
		RtBattle.fair_order = str(args.fair) != "0"
	for off in str(args.get("off", "")).split(",", false):
		match off:
			"ults": Battle.ults_enabled = false
			"passives": Battle.passives_enabled = false
			"aura": Battle.aura_enabled = false
			"inyeon": Battle.inyeon_enabled = false
			"paeup": Battle.paeup_enabled = false
			"counter": RtBattle.counter_on = false
			"sig": RtBattle.sig_enabled = false
			"minor": RtBattle.minor_trig = false
			_: push_error("모르는 스위치: " + off)
	var n := int(args.get("n", "100"))
	var s0 := int(args.get("s0", "1"))
	var path := str(args.get("path", "lab"))
	var form := str(args.get("form", "anwol"))
	var fail := 0
	var decks := {}
	if args.has("deck"):
		decks[str(args.get("name", "덱"))] = Array(str(args.deck).split(",", false))
	else:
		decks = DECKS.duplicate()
		if args.has("only"):
			var only: Array = Array(str(args.only).split(",", false))
			for k in decks.keys():
				if not only.has(k):
					decks.erase(k)
	var pool_w := 0.0
	var pool_n := 0
	for nm in decks:
		var deck: Array = decks[nm]
		var w := 0.0
		var dr := 0
		var lens := 0.0
		var sig := 0
		var first_a := 0
		var first_n := 0
		for i in n:
			var sd := s0 + i
			var res: Dictionary = _one(deck, form, sd, path, i == 0 and args.has("pos"))
			if bool(res.get("draw", false)):
				w += 0.5
				dr += 1
			elif bool(res.win):
				w += 1.0
			lens += float(res.get("len", 0))
			for e in res.get("ev", []):      # 첫 고유기(기 모으기)를 연 진영
				if e is Dictionary and str(e.get("fx", "")) == "ult_warn" and not e.get("mini", false):
					var fa := str(e.get("a", "")).begins_with("A")
					first_a += 1 if fa else 0
					first_n += 1
					break
			sig = hash([sig, res.win, res.get("len", 0)])
		var p := w / n
		var ci := 2.6 * 0.5 / sqrt(n)      # 99% 쯤 —— 판마다 승률 50% 일 때의 표준오차
		var bad := absf(p - 0.5) > ci
		if bad:
			fail += 1
		pool_w += w
		pool_n += n
		print("%s %s · %s · %d판 · A 승률 %.1f%% (±%.1f) · 무 %d · %.1f초 · 첫 고유기 A %d/%d · sig %d" % ["MIRROR FAIL" if bad else "MIRROR ok", nm, path, n, 100.0 * p, 100.0 * ci, dr, lens / n, first_a, first_n, sig])
	if decks.size() > 1:
		var pp := pool_w / maxf(1, pool_n)
		var pci := 2.6 * 0.5 / sqrt(maxf(1, pool_n))
		var pbad := absf(pp - 0.5) > pci
		if pbad:
			fail += 1
		print("%s 합계 · %s · %d판 · A 승률 %.1f%% (±%.1f)" % ["MIRROR FAIL" if pbad else "MIRROR ok", path, pool_n, 100.0 * pp, 100.0 * pci])
	get_tree().quit(1 if (fail > 0 and args.has("check")) else 0)


func _one(deck: Array, form: String, sd: int, path: String, dump: bool) -> Dictionary:
	if path == "lab":
		var st := {"seed": sd, "knobs": {}, "kit_all": false,
			"A": {"deck": deck, "form": form, "morale": 100, "equip": true, "kit": {}},
			"B": {"deck": deck, "form": form, "morale": 100, "equip": true, "kit": {}}}
		var bt: Dictionary = Share.battle(st, sd)
		if args.has("eqx"):      # 원인 가르기 —— 장비 난수를 전투 난수와 다른 씨앗으로
			var r := RandomNumberGenerator.new()
			r.seed = hash([sd, int(args.eqx)])
			bt.a = Share.side_dict(st.A, r)
			bt.b = Share.side_dict(st.B, r)
		if args.has("eqab"):      # 원인 가르기 —— A/B 장비를 맞바꾼다
			var t = bt.a.equip
			bt.a.equip = bt.b.equip
			bt.b.equip = t
		if dump:
			_dump(bt.a.cards, bt.b.cards, form, bt.a.equip, bt.b.equip, sd)
		return Run.simulate(bt, [], Run.policy_for(bt))
	var cards := DB.auto_place(deck, form)
	var eq = null
	if path == "eqs":
		var r := RandomNumberGenerator.new()
		r.seed = sd
		eq = Run.bot_equip(cards, Share.p_idx(deck), r)
	if dump:
		_dump(cards, cards, form, eq, eq, sd)
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	var pol := {"A": "smart", "B": "smart"}
	return RtBattle.make(sd).run(cards, form, 100, eq, cards, form, 100, eq.duplicate(true) if eq is Array else eq, "", "", [], pol)


func _dump(ac: Array, bc: Array, form: String, ae, be, sd: int) -> void:
	var b := RtBattle.new(sd)
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	b._setup(ac, form, 100, ae, bc, form, 100, be, "", "", [], {"A": "smart", "B": "smart"})
	for u in b.units:
		print("  %s slot %d %s line %s pos (%.0f, %.0f) tr %.0f atk %.1f def %.1f mor %.0f item %s/%s" % [u.camp, u.slot, u.c.name, str(u.line), u.pos.x, u.pos.y, float(u.troops), b.eff(u, "atk"), b.eff(u, "def"), float(u.morale), str(u.item.get("name", "") if u.item is Dictionary else u.item), str(u.item2.get("name", "") if u.item2 is Dictionary else u.item2)])
