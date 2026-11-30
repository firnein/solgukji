extends Node
const Share := preload("res://scripts/lab/lab_share.gd")
const Kit := preload("res://scripts/kit.gd")
## 11/29 「여몽 신화 비정상 승률」 —— 백의도강 여몽(c198) 1:1 감사 (측정 전용)
##   godot --headless --path . res://tests/lumeng_audit.tscn -- [--me=c198] [--vs=myth|imm|c181,c182] [--seeds=20] [--abl=base,nojam,...] [--ups=q,w]
##   한 씨앗마다 자리 바꿔 2판 (A · B). 덱은 한 장씩 (1:1), 진형 eorin, 장비 실험실과 같은 보급표
## 지표: 승률 · 길이 · 여몽이 받은 피해(최대 병력 비) · 은신(표적 불가) 시간 비율 · 칸별 피해 몫(q w e r · 그 밖 = 평타 · 지속 · 반격)
##   · 상대 기술 · 고유기 발동 수 · 상대가 물에 잠긴(flood) · 묶인 시간 비율
## 끄기(abl) —— 그 몫을 뺐을 때 승률이 얼마나 떨어지나로 원인 순위를 매긴다 (메모리에서만 바꾸고 판마다 되돌린다):
##   base · nogen(일반 특기 끔 —— 양쪽) · nojam(P 교란) · nohide(E 은신) · nostealth(개전 6초 은신) · noq · now · noe(그 칸을 안 쓴다)
##   · noexec(R 즉사) · nopsv(괄목 tide · atk) · nowdef(W 방어 깎기)
##   · (11/29 일반화 —— --me=c182 장료 등) noaura(위세) · nopaeup(패업) · nosig(고유 특기 수치) · nor(고유기 피해 · 사기 0) · -특기이름(계단 특기 하나 빼기)

class RLm extends RtBattle:
	var me_id := "c198"
	var lm = null
	var cur := "etc"
	var dmg := {"q": 0.0, "w": 0.0, "e": 0.0, "r": 0.0, "etc": 0.0}
	var taken := 0.0
	var hid := 0.0
	var alive_t := 0.0
	var foe_t := 0.0
	var st_t := {}

	func _init(s: int) -> void:
		super(s)

	func _move() -> void:
		if lm == null:
			for u in units:
				if u.c.id == me_id:
					lm = u
		if lm != null and lm.alive:
			alive_t += TICK
			if _hidden(lm):
				hid += TICK
			for o in units:
				if o.alive and o.camp != lm.camp:
					foe_t += TICK
					var seen := {}
					for s in o.st:
						if not seen.has(s.k):
							seen[s.k] = true
							st_t[s.k] = float(st_t.get(s.k, 0.0)) + TICK
		super._move()

	func _sk_cast(u: Unit, j: int, sk: Dictionary, foes: Array, allies: Array, extra := {}) -> Array:
		if u == lm:
			cur = str(sk.get("slot", "etc"))
		return super._sk_cast(u, j, sk, foes, allies, extra)

	func _stat(d: Unit, loss: float) -> void:
		super._stat(d, loss)
		if lm == null:
			return
		if d == lm:
			taken += loss
		elif d.camp != lm.camp:
			var k := "r" if _in_ult else (cur if _sk_on else "etc")
			if not dmg.has(k):
				k = "etc"
			dmg[k] += loss


var args := {}
var keep := {}


func _ready() -> void:
	PlayLog.enabled = false
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var me := str(args.get("me", "c198"))
	var foes := _foes(str(args.get("vs", "myth")), me)
	if args.has("list"):
		for k in foes:
			print(k, "\t", DB.C[k].name, "\t", DB.C[k].tag, "\t", DB.C[k].tier)
		get_tree().quit(0)
		return
	print("%s 고유 · 일반 특기: " % DB.C[me].name, str(DB.passives_of(me)))
	_save(me)
	for ab in str(args.get("abl", "base")).split(","):
		_apply(me, str(ab))
		var tot := _acc()
		var per := {}
		for k in foes:
			var acc := _acc()
			for i in int(args.get("seeds", "20")):
				for flip in [false, true]:
					_one(acc, me, k, 1000 + i, flip)
			per[k] = acc
			for key in acc:
				if acc[key] is Dictionary:
					for kk in acc[key]:
						tot[key][kk] = float(tot[key].get(kk, 0.0)) + float(acc[key][kk])
				else:
					tot[key] += acc[key]
		if args.has("each"):
			for k in foes:
				_print("  %s %s" % [k, DB.C[k].name], per[k])
		_print("[%s] 합" % ab, tot)
		_restore(me)
	get_tree().quit(0)


func _foes(spec: String, me: String) -> Array:
	var out := []
	if spec == "myth" or spec == "imm":
		var t := 8 if spec == "myth" else 7
		for k in DB.C:
			var c: Dictionary = DB.C[k]
			if args.has("why") and int(c.tier) == t:
				print("  ", k, " ", c.name, " foe=", DB.is_foe(k), " kind=", c.kind, " kiin=", DB.is_kiin(k), " ult=", DB.has_ult(k))
			if int(c.tier) == t and k != me and not DB.is_foe(k) and c.kind != "retired" and not DB.is_kiin(k) and DB.has_ult(k):
				out.append(k)
		out.sort()
		if spec == "imm":      # 불멸은 병종마다 앞의 2명
			var by := {}
			var sel := []
			for k in out:
				var tg: String = DB.C[k].tag
				by[tg] = int(by.get(tg, 0)) + 1
				if by[tg] <= 2:
					sel.append(k)
			out = sel
	else:
		out = Array(spec.split(",", false))
	return out


func _acc() -> Dictionary:
	return {"n": 0, "w": 0.0, "len": 0.0, "taken": 0.0, "hid": 0.0, "alive": 0.0, "foe_t": 0.0, "fsk": 0, "fult": 0, "lsk": 0, "lult": 0,
		"dmg": {"q": 0.0, "w": 0.0, "e": 0.0, "r": 0.0, "etc": 0.0}, "st": {}}


func _one(acc: Dictionary, me: String, foe: String, sd: int, flip: bool) -> void:
	Battle.tr_mul = {"A": 1.0, "B": 1.0}
	Battle.side_trait = {"A": {}, "B": {}}
	var st := {"seed": 0, "knobs": {},
		"A": {"deck": [foe] if flip else [me], "form": "eorin", "tac": "균형", "morale": 100, "equip": true},
		"B": {"deck": [me] if flip else [foe], "form": "eorin", "tac": "균형", "morale": 100, "equip": true}}
	if args.has("ups"):
		st[("B" if flip else "A")]["kit"] = {me: Array(str(args.ups).split(",", false))}
	var bt := Share.battle(st, sd)
	var b := RLm.new(bt.seed)
	b.me_id = me
	var res: Dictionary = b.run(bt.a.cards, bt.a.form, bt.a.morale, bt.a.equip, bt.b.cards, bt.b.form, bt.b.morale, bt.b.equip, bt.title, bt.foe, [], Run.policy_for(bt))
	acc.n += 1
	var won: bool = bool(res.win) != flip
	acc.w += 0.5 if bool(res.get("draw", false)) else (1.0 if won else 0.0)
	acc.len += float(res.get("len", 0))
	if b.lm != null:
		acc.taken += b.taken / maxf(1.0, b.lm.max)
		acc.lsk += _cnt(b.lm)
		acc.lult += int(b.lm.ult_n)
	acc.hid += b.hid
	acc.alive += b.alive_t
	acc.foe_t += b.foe_t
	for k in b.dmg:
		acc.dmg[k] += b.dmg[k]
	for k in b.st_t:
		acc.st[k] = float(acc.st.get(k, 0.0)) + float(b.st_t[k])
	for u in b.units:
		if b.lm != null and u.camp != b.lm.camp:
			acc.fsk += _cnt(u)
			acc.fult += int(u.ult_n)
	b.units.clear()


func _cnt(u) -> int:
	var n := 0
	for j in u.sk_cnt:
		n += int(u.sk_cnt[j])
	return n


func _print(tag: String, a: Dictionary) -> void:
	var n := maxf(1, a.n)
	var dt := 0.0
	for k in a.dmg:
		dt += float(a.dmg[k])
	var sh := []
	for k in ["q", "w", "e", "r", "etc"]:
		sh.append("%s %.0f%%" % [k, 100.0 * float(a.dmg[k]) / maxf(1.0, dt)])
	var sts := []
	for k in ["flood", "root", "seal", "confuse", "slow"]:
		if a.st.has(k):
			sts.append("%s %.0f%%" % [k, 100.0 * float(a.st[k]) / maxf(1.0, a.foe_t)])
	print("%s 판 %d · 승 %.1f%% · 길이 %.1f초 · 받은 피해 %.0f%% · 은신 %.0f%% · 몫 [%s] · 여몽 기술 %.1f 고유기 %.2f · 상대 기술 %.1f 고유기 %.2f · 상대 상태 [%s]" % [
		tag, a.n, 100.0 * a.w / n, a.len / n, 100.0 * a.taken / n, 100.0 * a.hid / maxf(1.0, a.alive), ", ".join(sh),
		a.lsk / n, a.lult / n, a.fsk / n, a.fult / n, ", ".join(sts)])


# ───────── 끄기 (메모리에서만) ─────────

func _save(me: String) -> void:
	keep["kit"] = (Kit.data()[me] as Dictionary).duplicate(true)
	var p := DB.person(me)
	keep["ult"] = (DB.ULT.list[p] as Dictionary).duplicate(true)
	keep["sig"] = (DB.PSV.sig[p] as Array).duplicate(true) if DB.PSV.sig.has(p) else null
	keep["psv"] = (DB.PSV.traits["괄목"] as Dictionary).duplicate(true)
	keep["traits"] = (DB.PSV.traits as Dictionary).duplicate(true)
	keep["card"] = (DB.C[me] as Dictionary).duplicate(true)
	keep["aura"] = (DB.AURA[me] as Dictionary).duplicate(true) if DB.AURA.has(me) else null
	keep["ladder"] = (DB.PSV.ladder[p] as Array).duplicate(true) if DB.PSV.ladder.has(p) else null


func _restore(me: String) -> void:
	Kit.data()[me] = (keep.kit as Dictionary).duplicate(true)
	var p := DB.person(me)
	DB.ULT.list[p] = (keep.ult as Dictionary).duplicate(true)
	if keep.sig != null:
		DB.PSV.sig[p] = (keep.sig as Array).duplicate(true)
	DB.PSV.traits["괄목"] = (keep.psv as Dictionary).duplicate(true)
	for tn in keep.traits:
		DB.PSV.traits[tn] = (keep.traits[tn] as Dictionary).duplicate(true) if keep.traits[tn] is Dictionary else keep.traits[tn]
	DB.C[me] = (keep.card as Dictionary).duplicate(true)
	if keep.aura != null:
		DB.AURA[me] = (keep.aura as Dictionary).duplicate(true)
	if keep.ladder != null:
		DB.PSV.ladder[p] = (keep.ladder as Array).duplicate(true)
	Kit.kit_general = Kit.KIT_GENERAL
	_clear_cache()


func _clear_cache() -> void:
	DB._psv_cache.clear()
	Battle._stk_cache.clear()


func _apply(me: String, ab: String) -> void:
	var kd: Dictionary = Kit.data()[me]
	var p := DB.person(me)
	for one in ab.split("+"):
		match one:
			"nogen": Kit.kit_general = false
			"nojam": kd.p.m["jam"] = 0
			"nohide": kd.e.sk.eff["hide"] = 0
			"nostealth":
				if DB.PSV.sig.has(p):
					DB.PSV.sig[p][2]["stealth"] = 0
			"noq": kd.q["cd"] = 9999
			"now": kd.w["cd"] = 9999
			"noe":
				kd.e["cd"] = 9999
				kd.e.sk["start"] = 9999
			"nowdef": kd.w.sk.eff.erase("defDown")
			"noexec":
				for e in DB.ULT.list[p].eff:
					e.erase("exec")
			"nopsv":
				DB.PSV.traits["괄목"].m["tide"] = 0
				DB.PSV.traits["괄목"].m["atk"] = 0
			# 11/29 장료(c182) 등 다른 신화용 —— 위세 · 패업 · 고유 특기 · 계단 특기 · 고유기
			"noaura":
				DB.AURA[me].erase("foe")
				DB.AURA[me].erase("ally")
			"nopaeup": DB.AURA[me].erase("paeup")
			"nosig":
				if DB.PSV.sig.has(p):
					DB.PSV.sig[p][2] = {}
			"nor":
				for e in DB.ULT.list[p].eff:
					if e.has("mult"): e["mult"] = 0.0
					if e.has("morale"): e["morale"] = 0
			_:
				if one.begins_with("-"):      # -위진 · -선봉 —— 계단 특기 하나를 뺀다
					var tn := one.substr(1)
					DB.PSV.ladder[p] = (DB.PSV.ladder[p] as Array).filter(func(x): return str(x[0]) != tn)
					continue
				# 수치 시험: key=값 —— e.mult=1.0 · e.hide=1 · e.cd=12 · w.mult=1.3 · w.def=-0.3 · q.cd=6 · jam=2 · stealth=3 · exec=0.15
				if one.begins_with("t.") and one.contains("="):      # t.특기이름.키=값 —— 특기 수치 (메모리)
					var tk := one.substr(2).split("=")
					var nk := tk[0].split(".")
					DB.PSV.traits[nk[0]].m[nk[1]] = float(tk[1])
					continue
				if one.begins_with("c.") and one.contains("="):      # c.atk=0.9 —— 카드 능력치 배율 (메모리)
					var ck := one.substr(2).split("=")
					DB.C[me][ck[0]] = float(DB.C[me][ck[0]]) * float(ck[1])
					continue
				if one.contains("="):
					var kv := one.split("=")
					var v := float(kv[1])
					match kv[0]:
						"e.mult": kd.e.sk.eff["mult"] = v
						"e.hide": kd.e.sk.eff["hide"] = v
						"e.cd": kd.e["cd"] = v
						"e.start": kd.e.sk["start"] = v
						"e.r": kd.e.sk.eff["r"] = v
						"e.atk": kd.e.sk.eff["atk"] = v
						"e.sec": kd.e.sk.eff["sec"] = v
						"w.len": kd.w.sk.eff["len"] = v
						"w.mult": kd.w.sk.eff["mult"] = v
						"w.def": kd.w.sk.eff.defDown["amt"] = v
						"w.dur": kd.w.sk.eff.defDown["dur"] = v
						"w.cd": kd.w["cd"] = v
						"q.cd": kd.q["cd"] = v
						"jam": kd.p.m["jam"] = v
						"stealth": DB.PSV.sig[p][2]["stealth"] = v
						"exec":
							for e in DB.ULT.list[p].eff:
								e["exec"] = v
						"r.mult":
							for e in DB.ULT.list[p].eff:
								e["mult"] = v
	_clear_cache()
