extends Node
const Share := preload("res://scripts/lab/lab_share.gd")
## 11/28 사기 조사 (사용자: "몇몇 유닛은 사기를 크게 꺾고, 대처할 수단이 없음") —— 측정만, 게임 수치는 바꾸지 않는다.
##   godot --headless --path . res://tests/morale_audit.tscn -- --mode=duel [--seeds=20] [--a=c182] [--b=K01,K02,K03] [--up=r]
##   --mode=dump  : 기인 · 신화 목록 (id · 이름 · 등급 · 병종)
##   --mode=duel  : A 덱 대 B 덱을 씨앗 N 개 —— 기준 + 제안 설정(아래 CFGS)마다 승률 · 패주 까닭 · 패주 시각 · 사기 피해 원천
## 사기 피해 원천은 엔진을 고치지 않고 RtBattle 을 이어받은 MRt 가 잰다:
##   L()(기록 한 줄) · morale_hit · rout · _settle · _act_one · _paeup_tick · _tick_units 마다 부대 사기 차이를 끊어 그때의 이름표에 붙인다.
##   이름표 = 맥락(행동한 장수 · 틱 · 정산) + 그 기록 줄(fx · 기술 이름). 같은 구간의 회복과 깎임은 부대마다 순(net)으로 본다.
## 제안 설정(점검용 —— 엔진 수치는 그대로, MRt 안에서만):
##   cap_ev   적이 일으킨 사기 감소 한 구간(기록 한 줄) 상한
##   cap_sec  적이 일으킨 사기 감소 초당 상한 (1초 창)
##   res_mul  적이 일으킨 사기 감소 배율 (side 한쪽 · 「지휘」 사기 저항 흉내)
##   tier_res 높은 등급 장수의 사기 공격이 낮은 등급에 들어갈 때 등급 차 1마다 × 이 값 (morale_guard 의 반대 방향)
##   thr      사기 패주 문턱 (기본 30) —— 정산 동안만 사기를 (30 − thr) 올려 굴림을 흉내 내고 되돌린다
##   regen_x  자연 회복 배율 (K.regen)

class MRt extends RtBattle:
	var cfg := {}
	var base := {}          # Unit -> 마지막으로 끊은 사기
	var ctx := "개전"
	var ctx_enemy: Battle.Unit = null      # 지금 맥락의 행동 장수 (적이 일으킨 감소인가 · 등급 저항)
	var cast := ""
	var loss := {}          # 이름표 -> {"A": 합, "B": 합}
	var gain := {}
	var win_t := {}         # Unit -> [창 시작, 그 창의 감소]
	var routs := []         # [시각, camp, 이름, cause, 사기, 병력비]
	var mh := []            # morale_hit 한 번마다 [src 이름, 기술, 대상 등급, 감소]
	var in_settle := false
	var shift := 0.0

	func _init(s: int) -> void:
		super(s)

	func _lbl(cls: String, text: String, extra: Dictionary) -> String:
		var fx := str(extra.get("fx", cls))
		var nm_ := ""
		if extra.has("name"): nm_ = str(extra.name)
		elif text.begins_with("『") and text.find("』") > 0: nm_ = text.substr(1, text.find("』") - 1)
		elif extra.has("cause"): nm_ = str(extra.cause)
		elif extra.has("st"): nm_ = str(extra.st)
		else: nm_ = text.substr(0, 10)
		return fx + ":" + nm_

	func _flush(label: String) -> void:
		for u in units:
			var b0 = base.get(u, null)
			if b0 == null:
				base[u] = u.morale
				continue
			var d: float = u.morale - float(b0)
			if absf(d) < 0.0001:
				continue
			if d < 0.0 and not in_settle and not cfg.is_empty() and (ctx_enemy == null or ctx_enemy.camp != u.camp):      # 틱 · 개전 맥락(행동 장수 없음)도 적이 일으킨 것으로 본다
				d = _adjust(u, d, label)
			var tb: Dictionary = loss if d < 0.0 else gain
			var e: Dictionary = tb.get(label, {"A": 0.0, "B": 0.0})
			e[u.camp] += absf(d)
			tb[label] = e
			base[u] = u.morale

	## 제안 설정 —— 적이 일으킨 감소 d(<0)를 줄이고, 줄인 만큼 사기를 돌려준다
	func _adjust(u, d: float, label: String) -> float:
		var a := -d
		var m := 1.0
		var lm: Dictionary = cfg.get("lbl", {})
		for k in lm:
			if label.contains(k): m *= float(lm[k])
		if cfg.has("res_mul") and u.camp == str(cfg.get("res_side", "B")):
			m *= float(cfg.res_mul)
		if cfg.has("tier_res"):
			var gap: int = (int(ctx_enemy.c.tier) if ctx_enemy != null else _foe_tier(u)) - int(u.c.tier)
			if gap > 0: m *= pow(float(cfg.tier_res), gap)
		a *= m
		if cfg.has("cap_ev"): a = minf(a, float(cfg.cap_ev))
		if cfg.has("cap_sec"):
			var w: Array = win_t.get(u, [-9.0, 0.0])
			if _tm - float(w[0]) >= 1.0: w = [_tm, 0.0]
			var room := maxf(0.0, float(cfg.cap_sec) - float(w[1]))
			a = minf(a, room)
			w[1] = float(w[1]) + a
			win_t[u] = w
		u.morale += -d - a
		return -a

	## 행동 장수가 없는 맥락(틱 · 개전)의 공격 등급 —— 상대 진영 살아 있는 가장 높은 등급
	func _foe_tier(u) -> int:
		var t := 0
		for o in units:
			if o.alive and o.camp != u.camp: t = maxi(t, int(o.c.tier))
		return t

	func L(cls: String, text: String, extra: Dictionary = {}) -> void:
		var fx := str(extra.get("fx", ""))
		if fx in ["skill", "ult", "passive", "kup", "ult_join"]:
			cast = str(extra.get("name", extra.get("kup", "")))
		_flush(ctx + " | " + _lbl(cls, text, extra))
		super.L(cls, text, extra)

	func morale_hit(d, amt: float, who: String, spread: int, src) -> void:
		_flush(ctx + " | 앞")
		var b0: float = d.morale
		super.morale_hit(d, amt, who, spread, src)
		mh.append([src.c.name if src else "-", who, int(d.c.tier), b0 - d.morale])

	func rout(u, why: String, cause := "effect") -> void:
		var al: bool = u.alive
		_flush(ctx + " | 패주 앞")
		super.rout(u, why, cause)
		if al and not u.alive:
			routs.append([snappedf(_tm, 0.1), u.camp, u.c.name, cause, roundi(u.morale + shift), snappedf(clampf(u.troops / u.max, 0.0, 1.0), 0.01)])
		_flush("패주 충격(" + str(cause) + ")")

	func _act_one(u) -> void:
		_flush(ctx + " | 행동 앞")
		var c0 := ctx
		var e0 = ctx_enemy
		ctx = "행동:" + str(u.c.name) + "(" + u.camp + ")"
		ctx_enemy = u
		cast = ""
		super._act_one(u)
		_flush(ctx + " | 끝(" + cast + ")")
		ctx = c0
		ctx_enemy = e0

	func _paeup_tick(dt: float) -> void:
		_flush("틱:이동 · 돌진 · 잡기술")
		var c0 := ctx
		ctx = "틱:위세 · 패업"
		ctx_enemy = null
		super._paeup_tick(dt)
		_flush("틱:위세 · 패업(위진소요진 둘레 −2/초 등)")
		ctx = "틱:지대 · 개성 · 키트"
		ctx_enemy = null

	func _tick_units() -> Array:
		_flush("틱:지대 · 개성 · 키트")
		ctx = "틱:행동 사이"
		ctx_enemy = null
		return super._tick_units()

	func _settle(frac: float, final: bool) -> String:
		_flush(ctx + " | 정산 앞")
		var c0 := ctx
		ctx = "정산"
		in_settle = true
		var t := float(cfg.get("thr", 30.0))
		shift = 30.0 - t
		var r := super._settle(frac, final) if shift == 0.0 else _settle_shift(frac, final)
		_flush("정산(반파 · 결전 · 역병 · 회복 순)")
		in_settle = false
		shift = 0.0
		ctx = c0
		return r

	## 패주 문턱 흉내 —— 정산 동안만 모두의 사기를 shift 만큼 올리고(30 이하 굴림이 thr 이하 굴림이 된다) 끝나면 같은 만큼 내린다
	func _settle_shift(frac: float, final: bool) -> String:
		_flush("정산 앞")
		for u in units:
			u.morale += shift
			base[u] = u.morale
		var r := super._settle(frac, final)
		_flush("정산(반파 · 결전 · 역병 · 회복 순)")
		for u in units:
			u.morale -= shift
			base[u] = u.morale
		return r


var args := {}


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.find("=") > 0:
			args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
		elif a.begins_with("--"):
			args[a.substr(2)] = "1"
	var mode := str(args.get("mode", "duel"))
	if mode == "dump":
		_dump()
	else:
		_duel()
	get_tree().quit(0)


func _dump() -> void:
	var ks: Array = DB.C.keys()
	ks.sort()
	for k in ks:
		var c = DB.C[k]
		if c.kind == "kiin" or int(c.tier) >= 8:
			print("%s\t%s\t%s\t%d\t%s\t병력 %s" % [k, c.name, c.kind, int(c.tier), c.tag, str(c.get("troops", c.get("tr", "?")))])


const CFGS := [
	["기준", {}],
	["사건 상한 8", {"cap_ev": 8.0}],
	["초당 상한 8", {"cap_sec": 8.0}],
	["초당 상한 6", {"cap_sec": 6.0}],
	["등급 저항 0.9/급", {"tier_res": 0.9}],
	["등급 저항 0.85/급", {"tier_res": 0.85}],
	["등급 저항 0.75/급", {"tier_res": 0.75}],
	["B 사기 저항 15%", {"res_mul": 0.85, "res_side": "B"}],
	["B 사기 저항 30%", {"res_mul": 0.7, "res_side": "B"}],
	["패주 문턱 20", {"thr": 20.0}],
	["자연 회복 ×2", {"regen_x": 2.0}],
	["틱(오라 · 위세) 절반", {"lbl": {"위세 · 패업": 0.5}}],
	["개성 말풍선 사기(돌파 · 일갈) 절반", {"lbl": {"| buff:": 0.5}}],
	["개전 사기 절반", {"lbl": {"개전": 0.5}}],
	["오라 · 돌파 · 개전 모두 절반", {"lbl": {"위세 · 패업": 0.5, "| buff:": 0.5, "개전": 0.5}}],
]


func _duel() -> void:
	var n := int(args.get("seeds", "20"))
	var a_deck: Array = str(args.get("a", "c182")).split(",")
	var b_deck: Array = str(args.get("b", "")).split(",")
	var only := str(args.get("cfg", ""))
	var up := str(args.get("up", ""))
	var st := {"seed": 0, "knobs": {},
		"A": {"deck": a_deck, "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
		"B": {"deck": b_deck, "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}
	print("A = %s  /  B = %s  · 씨앗 %d · 강화 %s" % [", ".join(a_deck.map(func(k): return DB.C[k].name)), ", ".join(b_deck.map(func(k): return DB.C[k].name)), n, up if up != "" else "없음"])
	var regen0 := float(DB.K.regen)
	for cf in CFGS:
		if only != "" and not str(cf[0]).contains(only): continue
		var cfg: Dictionary = cf[1]
		DB.K["regen"] = regen0 * float(cfg.get("regen_x", 1.0))
		var w := 0
		var causes := {}
		var rt_sum := 0.0
		var rt_n := 0
		var tr_at := 0.0
		var lossB := {}
		var tot_lossB := 0.0
		var leftB := 0.0
		var leftA := 0.0
		var lenS := 0.0
		var mhB := {}
		for i in n:
			var bt: Dictionary = Share.battle(st, 1000 + i)
			if up != "":
				bt.a["kit"] = {a_deck[0]: up.split(",")}
			Battle.tr_mul = {"A": 1.0, "B": 1.0}
			Battle.side_trait = {"A": {}, "B": {}}
			var m := MRt.new(bt.seed)
			m.cfg = cfg
			var res := m.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
			if res.win: w += 1
			lenS += float(res.get("len", 0))
			var mx := {"A": 0.0, "B": 0.0}
			var lf := {"A": 0.0, "B": 0.0}
			for u in res.roster:
				mx[u.camp] += float(u.max)
				lf[u.camp] += maxf(0.0, float(u.left))
			leftA += lf.A / maxf(1, mx.A)
			leftB += lf.B / maxf(1, mx.B)
			for r in m.routs:
				if r[1] != "B": continue
				causes[r[3]] = int(causes.get(r[3], 0)) + 1
				rt_sum += float(r[0]); rt_n += 1
				tr_at += float(r[5])
			for k in m.loss:
				var v: float = m.loss[k].B
				if v <= 0: continue
				var kk := _norm(k)
				lossB[kk] = float(lossB.get(kk, 0.0)) + v
				tot_lossB += v
			for h in m.mh:
				var hk := "%s · %s" % [h[0], h[1]]
				mhB[hk] = float(mhB.get(hk, 0.0)) + float(h[3])
			if args.has("verbose") and i < 2:
				print("  씨앗 %d 패주: %s" % [bt.seed, str(m.routs)])
		var nb := b_deck.size() * n
		var cs := []
		for c in causes: cs.append("%s %d" % [c, causes[c]])
		print("\n[%s] A 승 %d/%d · 길이 %.1f초 · 잔존 A %d%% B %d%% · B 패주 %d/%d (%s) · 평균 패주 시각 %.1f초 · 패주 때 병력 %d%% · B 사기 손실/판 %.0f" % [
			cf[0], w, n, lenS / n, roundi(100 * leftA / n), roundi(100 * leftB / n), rt_n, nb, ", ".join(cs),
			rt_sum / maxf(1, rt_n), roundi(100 * tr_at / maxf(1, rt_n)), tot_lossB / n])
		if cf[0] == "기준" or args.has("all"):
			var ks := lossB.keys()
			ks.sort_custom(func(x, y): return lossB[x] > lossB[y])
			for k in ks.slice(0, 18):
				print("   %5.1f%%  %6.1f/판  %s" % [100.0 * lossB[k] / maxf(1, tot_lossB), lossB[k] / n, k])
			var hs := mhB.keys()
			hs.sort_custom(func(x, y): return mhB[x] > mhB[y])
			print("   (morale_hit 경로만) " + " / ".join(hs.slice(0, 8).map(func(k): return "%s %.1f" % [k, mhB[k] / n])))
	DB.K["regen"] = regen0


## 이름표 묶기 —— 「행동:장료(A) | morale:요래요래」 → 「장료 · morale:요래요래」
func _norm(k: String) -> String:
	var s := k
	var re := RegEx.create_from_string("\\((A|B)\\)")
	s = re.sub(s, "", true)
	s = s.replace("행동:", "")
	return s
