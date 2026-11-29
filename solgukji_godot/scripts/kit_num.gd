extends RefCounted
## 11/29 사용자 "qwerp 에 왜 배율값이 없냐? 공격력의 n% 이런 식으로 가야 되지 않아?" —— 키트 칸 설명에 엔진이 실제로 쓰는 수치를 붙인다.
##   사람이 쓴 설명(data/kit.json d)은 그대로 두고 「 —— 」 뒤에 수치 줄을 붙인다 (UI.kit_text 가 부른다 —— 정보창 · 강화 확인 창 · 보급 창 · 실험실 · 툴팁이 모두 같은 글)
##   q · w · e  Kit.skills_of 의 그 칸 (전투가 쓰는 사본) —— 피해는 「적 3부대에 공격력의 150% 피해」(책략계 기술이면 「책략 피해」), 상태 · 지속 · 지원 · 덧붙임(봉인 · 고유기 지연 …)
##              고유 동작 기술(eff.act)은 kit_rt._act_* 가 읽는 키와 그 기본값(ACT_DEF —— 코드의 e.get(키, 기본값)과 같게)으로 적는다
##   r          Kit.ult_of (등급 배율 tier7/6_scale · 신화 ULT_POWER · 일반기술 하한 보정이 든 사본) —— 타격은 × 그 등급 turn_mul (UI.ult_desc 와 같은 셈), 한 방 상한(+ Kit.ult_cap_bonus)
##   p          DB.trait_list 의 고유 특기 수치(mods_list)
##   vs         상성 몫 「기병에게 +60%」 (설명 d 의 같은 글은 빼고 수치 줄에)
##   강화(up)   fx 의 피해 배율 · 둔화 · 상태 지속 · 표식 몫 —— 설명 up.d 에 없는 것만
## 이미 설명 d 에 같은 숫자가 다 들어 있는 조각(「병력 15% 이하 즉시 이탈」)은 되풀이하지 않는다 (피해 조각은 늘 적는다)
## class_name 없이 preload 로 쓴다 (kit.gd 와 같다)

const Kit := preload("res://scripts/kit.gd")

const SEP := " —— "

## 고유 동작 기술이 eff 에 없을 때 쓰는 기본값 —— kit_rt.gd _act_* 의 e.get(키, 기본값) 그대로 (바꾸면 같이 바꾼다 · tests/kit_numbers 가 본다)
const ACT_DEF := {
	"dash_through": {}, "charge_to": {}, "snipe": {}, "shadow": {}, "throw": {}, "smite": {}, "ambush_gen": {}, "pull": {}, "lance_shot": {}, "rescue_shot": {}, "prey": {},
	"dive": {"sec": 5.0, "atk": 0.3},
	"protect": {"sec": 4.0, "dr": 0.35},
	"haste": {"sec": 2.0},
	"decoy": {"n": 3, "sec": 4.0, "dr": 0.3},
	"fireship": {"blast": 0.8, "status": {"k": "burn", "val": 0.2, "dur": 4}},
	"ult_haste": {"sec": 3.0},
	"sweep_off": {},
	"cheer_low": {"n": 2, "sec": 3.0, "morale": 15.0},
	"bridge": {"n": 3, "sec": 4.0, "dr": 0.35},
	"duel": {"sec": 5.0, "atk": 0.3, "mult": 1.2},
	"cow": {"morale": 10.0, "atk": -0.15, "sec": 4},
	"low_shot": {"n": 2, "x": 1.5, "below": 0.5},
	"strike_back": {"n": 2},
	"hold_ground": {"sec": 4.0, "dr": 0.3, "counter": 0.5},
	"cross_river": {"hide": 2.0},
	"fire_chain": {"n": 4, "burn": {"val": 0.14, "dur": 3}},
	"scorn": {"sec": 4.0, "vuln": 0.15, "udelay_top": 3.0},
	"recommend": {"n": 2, "sec": 3.0},
	"fragrance": {"sec": 4.0, "morale": 12.0, "dr": 0.15},
	"rice": {"heal": 0.06, "cleanse": 1},
	"unleash": {"sec": 5.0, "atk": 0.3},
	"discord": {"mult": 0.8},
}

## 동작 기술의 타격 —— [누구에게, 피해 길(phys: phys_hit 직접 · hit: kit_rt._hit —— 책략계면 책략 · 맞은 수만큼 범위)]. 없으면 피해 없는 기술
const ACT_HIT := {
	"dash_through": ["지나는 길의 적 모두", "phys"], "charge_to": ["병력이 가장 많은 적 장수 1부대", "phys"], "snipe": ["가장 먼 적 1부대", "phys"],
	"shadow": ["적 후열 1부대(등 뒤에서)", "phys"], "throw": ["가장 먼 원거리 적 1부대", "phys"], "smite": ["가장 강한 적 장수 1부대", "hit1"],
	"ambush_gen": ["가장 강한 적 장수 1부대(등 뒤에서)", "phys"], "pull": ["가장 먼 근접 적 1부대(끌어와서)", "hit1"], "lance_shot": ["가장 먼 적까지 길 위의 적 모두", "phys"],
	"rescue_shot": ["위태로운 아군에게 붙은 적", "phys"], "prey": ["병력이 가장 꺾인 적 1부대", "phys"], "sweep_off": ["붙은 적 모두", "hit"],
	"fireship": ["가장 밀집한 적 무리", "hit"], "duel": ["가장 강한 근접 적 장수", "phys"], "low_shot": ["가장 먼 적 %d부대", "phys"],
	"strike_back": ["가까운 적 %d부대", "phys"], "cross_river": ["적 후열 둘레의 적", "hit"], "fire_chain": ["이어 붙은 적 %d부대", "hit"],
}

## 기술 대상 —— 짧게 (DB.TGT_RT 는 판정 설명이라 길다)
const TGT := {"front1": "맞붙은 1부대", "back1": "맨 뒤 1부대", "back2": "맨 뒤 2부대", "front3": "적 3부대", "all": "둘레 적 전체",
	"denseLine": "밀집한 적 무리", "line:후군": "적 후군", "line:선봉+전군": "적 앞줄"}
## 책략 범위 배율(DB.K.aoe)이 걸리는 대상 —— 3부대 이상을 노리는 범위
const MULTI := ["front3", "all", "denseLine", "line:후군", "line:선봉+전군"]

## 강화 효과의 피해 배율 기본값 —— kit_rt._up_* 의 up.get("mult", 기본값). pierce_line 은 기술 배율에 곱한다
const UP_MULT := {"chain_hit": 1.3, "splash": 0.8, "bounce": 0.9, "burst_burn": 0.6, "incite": 0.8, "turncoat": 1.0, "pierce_line": 0.5}
## 남의 손으로 치는 강화 (혼란한 적이 제 편을) —— 「그 적 공격력의」
const UP_FOE_HAND := ["incite", "turncoat"]


static func pct(v: float) -> String:
	return "%d%%" % roundi(v * 100.0)


static func spct(v: float) -> String:
	return ("+%d%%" % roundi(v * 100.0)) if v >= 0.0 else ("−%d%%" % roundi(-v * 100.0))


static func sec(v: float) -> String:
	return DB.sec_str(float(v))


static func _st_name(k: String) -> String:
	return str(DB.D.STATUS.get(k, {}).get("n", k))


static func _tier(k) -> int:
	return int(DB.C[str(k)].tier) if DB.C.has(str(k)) else 8


# ───────── 칸 하나 ─────────

## 그 칸의 수치 줄 (없으면 "") —— 설명 d 에 이미 다 든 조각은 뺀다
## full = 설명 d 없이 홀로 읽히는 글 (대상을 빼지 않고 · 설명과 겹치는 조각도 적는다) —— 정보창 키트 줄은 이것을 본문으로, 설명 d 는 누르면 펼친다
static func cell_num(k, slot: String, full := false) -> String:
	var parts := _parts(str(k), slot)
	if full:
		return " · ".join(parts.map(func(p): return str(p.t)))
	var d0 := str(Kit.cell(k, slot).get("d", ""))
	if not parts.is_empty():
		parts[0] = {"t": short_who(str(parts[0].t), d0), "keep": bool(parts[0].get("keep", false))}
	return " · ".join(_dedupe(parts, strip_vs(d0)))


## 「적 3부대에 공격력의 …」 —— 설명 d 가 이미 대상(「3부대」 · 「1부대」 · 「전체」)을 말하면 대상을 빼고 「공격력의 …」만 (정보창 줄이 길어지지 않게)
static func short_who(t: String, d0: String) -> String:
	var i := t.find("에 공격력의 ")
	if i <= 0:
		return t
	var who := t.substr(0, i)
	var re := RegEx.create_from_string("\\d+부대|전체|무리")
	var m := re.search(who)
	if m != null and d0.contains(m.get_string()):
		return t.substr(i + 2)
	return t


## 강화 효과의 수치 줄 (없으면 "")
static func up_num(k, slot: String) -> String:
	var cl := Kit.cell(k, slot)
	var fx: Dictionary = cl.get("fx", {}) if cl.get("fx") is Dictionary else {}
	var up: Dictionary = cl.get("up", {}) if cl.get("up") is Dictionary else {}
	var ud := str(up.get("d", ""))
	var parts := []
	var kk := str(fx.get("k", ""))
	if UP_MULT.has(kk) or fx.has("mult"):
		var m := float(fx.get("mult", UP_MULT.get(kk, 1.0)))
		if kk == "pierce_line":
			m *= sk_mult(str(k), slot)
		parts.append({"t": ("그 적 공격력의 %s 피해" if UP_FOE_HAND.has(kk) else "공격력의 %s 피해") % pct(m), "keep": true})
	if fx.get("slow") is Array and (fx.slow as Array).size() >= 2:
		parts.append({"t": "%s 둔화 %s" % [sec(float(fx.slow[1])), spct(float(fx.slow[0]))]})
	if kk == "vuln" and fx.has("amt"):
		parts.append({"t": "받는 피해 %s" % spct(float(fx.amt))})
	if fx.has("st") and fx.has("dur"):
		parts.append({"t": "『%s』 %s" % [_st_name(str(fx.st)), sec(float(fx.dur))]})
	elif kk in ["bleed", "taunt_burn", "inflict"] and fx.has("dur"):
		parts.append({"t": "『%s』 %s" % [_st_name({"bleed": "bleed", "taunt_burn": "burn"}.get(kk, str(fx.get("st", "burn")))), sec(float(fx.dur))]})
	if fx.has("sec") and not ud.contains(sec(float(fx.sec))):
		parts.append({"t": "지속 %s" % sec(float(fx.sec))})
	# (피해 ×1.4) 처럼 배율만 적은 옛 글은 수치 줄이 대신한다
	return " · ".join(_dedupe(parts, ud))


## 설명 d 에서 상성 글(「 · 기병에게 피해 +60%」)을 뺀다 —— 수치 줄이 「기병에게 +60%」로 적는다
static func strip_vs(d: String) -> String:
	var re := RegEx.create_from_string("\\s*·\\s*\\S+에게 피해 \\+\\d+%")
	return re.sub(d, "", true)


## 강화 설명에서 「(피해 ×1.4)」 를 뺀다 —— 수치 줄이 「공격력의 140% 피해」로 적는다
static func strip_mult(d: String) -> String:
	var re := RegEx.create_from_string("\\s*\\(피해 ×\\d+(?:\\.\\d+)?\\)")
	return re.sub(d, "", true)


## 조각 [{t, keep?}] —— keep 이 아니고 그 조각의 숫자가 모두 설명에 있으면 뺀다
static func _dedupe(parts: Array, d: String) -> Array:
	var re := RegEx.create_from_string("\\d+(?:\\.\\d+)?(?:%|초)?")
	var out := []
	for p in parts:
		var t := str(p.t)
		if not bool(p.get("keep", false)):
			var toks := re.search_all(t).map(func(m): return m.get_string())
			if not toks.is_empty() and toks.all(func(s): return d.contains(s)):
				continue
		out.append(t)
	return out


static func _parts(k: String, slot: String) -> Array:
	match slot:
		"q", "w", "e":
			var sk := _sk(k, slot)
			return [] if sk.is_empty() else sk_parts(k, sk)
		"r":
			return ult_parts(k)
		"p":
			return p_parts(k)
	return []


## 전투가 쓰는 그 칸 기술 (Kit.skills_of 사본) —— 없으면 빈 사전
static func _sk(k: String, slot: String) -> Dictionary:
	var i: int = ["q", "w", "e"].find(slot)
	var sks := Kit.skills_of(k)
	return sks[i] if i >= 0 and i < sks.size() else {}


# ───────── 한 번 타격 배율 (화면 수치 = 엔진 값 —— tests/kit_numbers) ─────────

## 그 칸 기술의 한 대 배율 (공격력의 몫 —— 범위 · 조건 배율 전). 피해가 없으면 0
static func sk_mult(k: String, slot: String) -> float:
	var sk := _sk(k, slot)
	if sk.is_empty():
		return 0.0
	var e: Dictionary = sk.eff
	if e.has("act"):
		var a := str(e.act)
		if not ACT_HIT.has(a) and a != "discord":
			return 0.0
		return float(e.get("mult", ACT_DEF.get(a, {}).get("mult", 0.0)))
	return float(e.get("mult", 0.0))


## 이 기술의 타격이 책략인가 —— 카드식은 eff.kind, 동작 기술은 kit_rt._hit (책략계 병종이면 책략) 길만
static func sk_is_int(k: String, sk: Dictionary) -> bool:
	var e: Dictionary = sk.eff
	if e.has("act"):
		var h = ACT_HIT.get(str(e.act))
		return h != null and str(h[1]).begins_with("hit") and Battle.is_caster(DB.C[k])
	return str(e.get("kind", "")) == "int"


## 고유기 첫 타격의 한 대 배율 (× 그 등급 turn_mul —— 공격력의 몫). 타격이 없으면 0
static func ult_mult(k: String) -> float:
	var u = Kit.ult_of(k)
	if u == null:
		return 0.0
	for comp in u.eff:
		if str(comp.get("t", "")) == "hit":
			return float(comp.mult) * Battle.turn_mul_for(_tier(k))
	return 0.0


## 고유기 한 방 상한 (최대 병력의 몫) —— 전투가 키트 장수에게 더하는 Kit.ult_cap_bonus 까지
static func ult_cap(k: String) -> float:
	var u = Kit.ult_of(k)
	if u == null:
		return 0.0
	return Battle.ult_cap_for(_tier(k), bool(u.get("mini", false)), float(u.get("cap_bonus", 0.0)) + Kit.ult_cap_bonus)


# ───────── q · w · e ─────────

static func _dmg(who: String, m: float, is_int: bool, multi: bool) -> String:
	var s := "%s에 공격력의 %s %s" % [who, pct(m), "책략 피해" if is_int else "피해"]
	if is_int and multi:
		s += " (셋 이상 맞으면 각 %s)" % pct(m * float(DB.K.get("aoe", 1.0)))
	return s


static func sk_parts(k: String, sk: Dictionary) -> Array:
	var e: Dictionary = sk.eff
	var tier := _tier(k)
	var pc := Battle.pace_for(tier)
	var out := []
	var is_int := sk_is_int(k, sk)
	if e.has("act"):
		out.append_array(_act_parts(k, str(e.act), e, is_int))
	else:
		var m := float(e.get("mult", 0.0))
		var tg := str(e.get("tgt", ""))
		if m > 0.0:
			out.append({"t": _dmg(TGT.get(tg, DB.tgt_name(tg)), m, is_int, MULTI.has(tg)), "keep": true})
		if not is_int:
			if e.has("pierce"):
				out.append({"t": "방어 %s 무시" % pct(float(e.pierce))})
			if e.has("exec"):
				out.append({"t": "병력 %s 이하 이탈" % pct(float(e.exec))})
		if e.has("morale") and float(e.morale) * pc >= 1.0:      # 1 이 안 되는 사기 타격(실시간 pace 로 줄어든 값)은 적지 않는다
			out.append({"t": "사기 −%s" % _n1(float(e.morale) * pc)})
		if e.has("defDown"):
			out.append({"t": "방어 −%s" % pct(absf(float(e.defDown.amt)))})
		if e.has("tHeal"):
			out.append({"t": "아군 병력 %s%% 회복" % _n1(float(e.tHeal) * pc * 100.0)})
		if e.has("heal"):
			out.append({"t": "아군 사기 +%d" % roundi(float(e.heal) * (1.0 if bool(e.get("rally", false)) else pc))})
		if e.has("cleanse"):
			out.append({"t": "아군 상태이상 %d개 해제" % int(e.cleanse)})
		if e.has("selfBuff"):
			out.append({"t": _buf("자신", e.selfBuff)})
		if e.has("allyBuff"):
			out.append({"t": _buf(DB.tgt_name(str(e.allyBuff.tgt)), e.allyBuff)})
		if e.has("stance"):
			out.append({"t": "%s 반격 %s" % [sec(float(e.stance.dur)), spct(float(e.stance.amt))]})
		if e.has("foeSpd"):
			out.append({"t": "%s 둔화 %s" % [sec(float(e.foeSpd.dur)), spct(float(e.foeSpd.amt))]})
	if e.has("spd"):
		out.append({"t": "%s 둔화 %s" % [sec(float(e.spd.dur)), spct(float(e.spd.amt))]} if float(e.spd.amt) < 0.0 else {"t": "%s 속도 %s" % [sec(float(e.spd.dur)), spct(float(e.spd.amt))]})
	if e.has("status") and str(e.get("act", "")) != "fireship":
		out.append({"t": "『%s』 %s" % [_st_name(str(e.status.k)), sec(float(e.status.dur))]})
	if e.has("confuse"):
		out.append({"t": "『혼란』 %s" % sec(float(e.confuse))})
	if e.has("seal"):
		out.append({"t": "봉인 %s" % sec(float(e.seal))})
	if e.has("udelay"):
		out.append({"t": "고유기 %s 늦춤" % sec(float(e.udelay))})
	if e.has("noheal"):
		out.append({"t": "%s 치료 불가" % sec(float(e.noheal))})
	if e.has("nomor"):
		out.append({"t": "%s 사기 회복 불가" % sec(float(e.nomor))})
	if e.has("root"):
		out.append({"t": "%s 묶임" % sec(float(e.root))})
	if e.has("msteal"):
		out.append({"t": "사기 %d 빼앗기" % roundi(float(e.msteal))})
	if sk.get("vs") is Dictionary:
		out.append_array(vs_parts(sk.vs))
	return out


static func vs_parts(vs: Dictionary) -> Array:
	var out := []
	for tag in vs:
		out.append({"t": "%s에게 %s" % [str(tag), spct(float(vs[tag]))], "keep": true})
	return out


static func _buf(who: String, b: Dictionary) -> String:
	var dur := float(b.get("dur", 0.0))
	return "%s %s %s%s" % [who, str(DB.D.STATNM.get(str(b.stat), str(b.stat))), spct(float(b.amt)), (" (%s)" % sec(dur)) if dur > 0.0 else ""]


static func _n1(v: float) -> String:
	var s := snappedf(v, 0.1)
	return str(roundi(s)) if is_equal_approx(s, roundf(s)) else "%.1f" % s


## eff 의 값 (없으면 ACT_DEF 기본값)
static func _g(e: Dictionary, df: Dictionary, key: String, dflt: Variant = 0.0) -> Variant:
	return e.get(key, df.get(key, dflt))


## 고유 동작 기술 —— kit_rt._act_* 가 실제로 하는 일과 수치 (eff 에 없으면 ACT_DEF)
static func _act_parts(k: String, a: String, e: Dictionary, is_int: bool) -> Array:
	var df: Dictionary = ACT_DEF.get(a, {})
	var out := []
	if ACT_HIT.has(a):
		var h: Array = ACT_HIT[a]
		var who := str(h[0])
		if who.contains("%d"):
			who = who % int(_g(e, df, "n", 2))
		var multi: bool = str(h[1]) == "hit"
		out.append({"t": _dmg(who, float(_g(e, df, "mult")), is_int, multi), "keep": true})
	match a:
		"dive":
			out.append({"t": "적 후열 1부대를 노려 %s 공격 %s" % [sec(_g(e, df, "sec")), spct(float(_g(e, df, "atk")))]})
		"protect":
			out.append({"t": "가장 위태로운 아군 1부대 %s 받는 피해 −%s · 상태이상 해제" % [sec(_g(e, df, "sec")), pct(float(_g(e, df, "dr")))]})
		"haste":
			out.append({"t": "아군 전체 기술 대기 %s 당김" % sec(_g(e, df, "sec"))})
		"decoy":
			out.append({"t": "가장 튼튼한 아군이 적 %d부대 도발 %s · 받는 피해 −%s" % [int(_g(e, df, "n")), sec(_g(e, df, "sec")), pct(float(_g(e, df, "dr")))]})
		"fireship":
			var st: Dictionary = _g(e, df, "status", {})
			out.append({"t": "『%s』 %s" % [_st_name(str(st.get("k", "burn"))), sec(float(st.get("dur", 4)))]})
			out.append({"t": "타던 적은 터져 둘레에 공격력의 %s" % pct(float(_g(e, df, "blast"))), "keep": true})
		"ult_haste":
			out.append({"t": "아군 고유기 %s 당김" % sec(_g(e, df, "sec"))})
		"sweep_off":
			out.append({"t": "밀쳐냄"})
		"cheer_low":
			out.append({"t": "사기가 가장 낮은 아군 %d부대 사기 +%d · %s 패주 없음" % [int(_g(e, df, "n")), roundi(float(_g(e, df, "morale"))), sec(_g(e, df, "sec"))]})
		"bridge":
			out.append({"t": "적 %d부대 도발 %s · 받는 피해 −%s" % [int(_g(e, df, "n")), sec(_g(e, df, "sec")), pct(float(_g(e, df, "dr")))]})
		"duel":
			out.append({"t": "%s 서로만 노림 · 공격 %s" % [sec(_g(e, df, "sec")), spct(float(_g(e, df, "atk")))]})
		"cow":
			out.append({"t": "적 전체 사기 −%s · %s 공격 %s" % [_n1(float(_g(e, df, "morale")) * Battle.pace_for(_tier(k))), sec(_g(e, df, "sec")), spct(float(_g(e, df, "atk")))]})
		"low_shot":
			out.append({"t": "자신 병력 %s 아래면 ×%s (공격력의 %s)" % [pct(float(_g(e, df, "below"))), _n1(float(_g(e, df, "x"))), pct(float(_g(e, df, "mult")) * float(_g(e, df, "x")))], "keep": true})
		"strike_back":
			out.append({"t": "치고 물러남"})
		"hold_ground":
			out.append({"t": "%s 받는 피해 −%s · 반격 %s · 제자리" % [sec(_g(e, df, "sec")), pct(float(_g(e, df, "dr"))), spct(float(_g(e, df, "counter")))]})
		"cross_river":
			out.append({"t": "%s 은신" % sec(_g(e, df, "hide"))})
		"fire_chain":
			var bn: Dictionary = _g(e, df, "burn", {})
			out.append({"t": "『화상』 %s" % sec(float(bn.get("dur", 3)))})
		"scorn":
			out.append({"t": "적 전체 %s 받는 피해 %s · 가장 강한 적 장수 고유기 %s 늦춤" % [sec(_g(e, df, "sec")), spct(float(_g(e, df, "vuln"))), sec(_g(e, df, "udelay_top"))]})
		"recommend":
			out.append({"t": "기술 대기가 가장 긴 아군 %d부대 기술 %s 당김" % [int(_g(e, df, "n")), sec(_g(e, df, "sec"))]})
		"fragrance":
			out.append({"t": "아군 전체 사기 +%d · %s 받는 피해 −%s" % [roundi(float(_g(e, df, "morale"))), sec(_g(e, df, "sec")), pct(float(_g(e, df, "dr")))]})
		"rice":
			out.append({"t": "아군 전체 병력 %s%% 회복 · 상태이상 %d개 해제" % [_n1(float(_g(e, df, "heal")) * Battle.pace_for(_tier(k)) * 100.0), int(_g(e, df, "cleanse"))]})
		"unleash":
			out.append({"t": "가장 강한 아군 근접 장수를 적 후열로 · %s 공격 %s" % [sec(_g(e, df, "sec")), spct(float(_g(e, df, "atk")))]})
		"discord":
			out.append({"t": "가장 강한 적 장수 둘이 서로 제 공격력의 %s 피해" % pct(float(_g(e, df, "mult"))), "keep": true})
		"prey":
			if float(e.get("exec", 0.0)) > 0.0:
				out.append({"t": "병력 %s 이하 이탈" % pct(float(e.exec))})
	return out


# ───────── r ─────────

static func ult_parts(k: String) -> Array:
	var u = Kit.ult_of(k)
	if u == null:
		return []
	var tier := _tier(k)
	var tm := Battle.turn_mul_for(tier)
	var bu := Battle.burst()
	var caster := Battle.is_caster(DB.C[k])
	var out := []
	var hit := false
	for comp in u.eff:
		var t := str(comp.get("t", ""))
		var tg0 := str(comp.get("tgt", ""))
		var tg := "둘레 적 전체" if tg0 == "all" and t != "ally" else DB.tgt_name(tg0)
		match t:
			"hit":
				hit = true
				out.append({"t": _dmg(TGT.get(tg0, tg) if tg0 != "all" else tg, float(comp.mult) * tm, str(comp.get("kind", "")) == "int", MULTI.has(tg0)), "keep": true})
				if comp.has("exec"):
					out.append({"t": "병력 %s 이하 즉사" % pct(float(comp.exec))})
				if comp.has("morale"):
					out.append({"t": "사기 −%d" % roundi(float(comp.morale) * bu)})
				if comp.has("status"):
					out.append({"t": "『%s』 %s" % [_st_name(str(comp.status.k)), sec(float(comp.status.dur))]})
			"ally":
				var s := []
				if comp.has("heal"):
					s.append("병력 %s%% 회복" % _n1(float(comp.heal) * bu * 100.0))
				if comp.has("morale"):
					s.append("사기 +%d" % roundi(float(comp.morale) * bu))
				if comp.has("buff"):
					s.append(_buf("", comp.buff).strip_edges())
				if comp.has("cleanse"):
					s.append("상태 해제")
				if not s.is_empty():
					out.append({"t": "%s %s" % [tg, " · ".join(s)]})
			"foe":
				var s := []
				if comp.has("morale"):
					s.append("사기 −%d" % roundi(float(comp.morale) * bu))
				if comp.has("buff"):
					s.append(_buf("", comp.buff).strip_edges())
				if comp.has("status"):
					s.append("『%s』 %s" % [_st_name(str(comp.status.k)), sec(float(comp.status.dur))])
				if not s.is_empty():
					out.append({"t": "%s %s" % [tg, " · ".join(s)]})
	var cl := Kit.cell(k, "r")
	if cl.get("vs") is Dictionary:
		out.append_array(vs_parts(cl.vs))
	var cap := ult_cap(k)
	if hit and cap > 0.0:
		out.append({"t": "부대당 최대 %s" % pct(cap), "keep": true})
	return out


# ───────── p ─────────

static func p_parts(k: String) -> Array:
	var pn := Kit.p_name(k)
	var out := []
	if pn != "":
		for t in DB.trait_list(k):
			if str(t.name) == pn and str(t.get("mt", "")) != "":
				for e in t.ml:
					out.append({"t": DB.mod_str(e)})
				break
	var cl := Kit.cell(k, "p")
	if cl.get("vs") is Dictionary:
		out.append_array(vs_parts(cl.vs))
	return out
