extends RefCounted
## 전투 실험실 공유 글 (11/28 사용자: 실험실을 다른 PC 에서도 · 만든 대결을 주고받게)
## 형식: "솔국지실험:" + base64url(gzip(JSON)) —— 메신저에 붙여도 한 줄
## JSON = {v: 형식 번호, ver: 게임 버전, seed, a/b: {d: [카드 id], f: 진형, m: 사기, e: 장비 0/1, u: {카드 id: [강화 칸]}(있으면)}, k: {엔진 수치}, ka: 1(불멸 · 초월 · 기인 키트 켬), r: 결과(있으면)}
## 11/28 키트 강화(u) · 키트 스위치(ka) —— 없으면 강화 없음 · 끔 (옛 글도 그대로 읽힌다). 강화는 전투 정책 policy["kit"] 로 들어간다 (side_dict → Run.policy_for)
## 11/29 사용자 "작전은 없으니 삭제" —— 글에 작전(t)을 싣지 않고, 옛 글의 t 는 읽지 않는다. 전투에는 게임과 같은 값 TAC 를 넘긴다
##   (게임: 사람의 Run.tac 은 기본값 「균형」 그대로 —— 고르는 화면 · 명령이 없다. 온라인 대전 양쪽이 사람이라 「균형」)
## 장비 · 자리는 시드와 덱에서 다시 만든다 (Run.bot_equip · DB.auto_place) —— 같은 버전 · 같은 글이면 같은 전투

const Kit := preload("res://scripts/kit.gd")      # 장수 키트 (class_name 없이)
const PREFIX := "솔국지실험:"
const FORMAT := 1
const B64 := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
const TAC := "균형"      # 11/29 작전 없앰 —— 게임의 사람 쪽 기본값 (Run.tac)
const FORMS := ["eorin", "hagik", "bongsi", "anwol", "bangwon", "anhaeng", "chuhaeng", "jangsa"]


## st = {seed, A: {deck, form, morale, equip, kit: {카드: [칸]} (없어도 된다)}, B: …, knobs: {}, kit_all: bool (없어도 된다), result: {} (없어도 된다)}
static func encode(st: Dictionary) -> String:
	var j := {"v": FORMAT, "ver": Changelog.version(), "seed": int(st.seed), "k": st.get("knobs", {})}
	for cp in ["A", "B"]:
		var s: Dictionary = st[cp]
		j[cp.to_lower()] = {"d": s.deck.duplicate(), "f": s.form, "m": int(s.morale), "e": 1 if s.equip else 0}
		var u := clean_kit(s.get("kit", {}), s.deck)
		if not u.is_empty():
			j[cp.to_lower()]["u"] = u
	if bool(st.get("kit_all", false)):
		j["ka"] = 1
	var r: Dictionary = st.get("result", {})
	if not r.is_empty():
		j["r"] = r
	var raw := JSON.stringify(j).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
	return PREFIX + Marshalls.raw_to_base64(raw).replace("+", "-").replace("/", "_").replace("=", "")


## 돌려주는 값: {ok, err, state, warn: [글], missing: [카드 id]}
static func decode(text: String) -> Dictionary:
	var out := {"ok": false, "err": "", "state": {}, "warn": [], "missing": []}
	var t := text.strip_edges()
	var at := t.find(PREFIX)
	if at < 0:
		out.err = "실험실 공유 글이 아니다 (「%s」로 시작해야 한다)" % PREFIX
		return out
	var body := ""
	for ch in t.substr(at + PREFIX.length()):      # 메신저가 넣은 줄바꿈 · 공백은 건너뛰고, 글자 밖은 거기서 끝
		if ch in " \t\r\n":
			continue
		if ch == "=":
			continue
		if B64.find(ch) < 0:
			break
		body += ch
	body = body.replace("-", "+").replace("_", "/")
	while body.length() % 4 != 0:
		body += "="
	var raw := Marshalls.base64_to_raw(body) if body.length() >= 8 else PackedByteArray()
	var plain := raw.decompress_dynamic(1 << 20, FileAccess.COMPRESSION_GZIP) if raw.size() > 0 else PackedByteArray()
	var j = JSON.parse_string(plain.get_string_from_utf8()) if plain.size() > 0 else null
	if not (j is Dictionary) or not (j.get("a") is Dictionary) or not (j.get("b") is Dictionary):
		out.err = "공유 글이 망가졌다 (잘렸거나 글자가 바뀌었다)"
		return out
	if int(j.get("v", 0)) > FORMAT:
		out.warn.append("더 새 게임에서 만든 글 —— 일부 설정을 못 읽을 수 있다")
	var ver := str(j.get("ver", "?"))
	if ver != Changelog.version():
		out.warn.append("만든 버전 v%s · 지금 v%s —— 결과가 다를 수 있다" % [ver, Changelog.version()])
	var st := {"seed": clampi(int(j.get("seed", 1)), 0, 999999), "knobs": j.get("k", {}) if j.get("k") is Dictionary else {}, "kit_all": int(j.get("ka", 0)) != 0}
	for cp in ["A", "B"]:
		var s: Dictionary = j[cp.to_lower()]
		var deck := []
		for k in (s.get("d", []) if s.get("d") is Array else []):
			if DB.C.has(str(k)) and DB.C[str(k)].kind != "retired":
				if deck.size() < 9:
					deck.append(str(k))
			else:
				out.missing.append(str(k))
		var form := str(s.get("f", "eorin"))
		st[cp] = {"deck": deck, "form": form if form in FORMS else "eorin",      # 옛 글의 작전(t)은 버린다
			"morale": clampi(int(s.get("m", 100)), 10, 150), "equip": int(s.get("e", 1)) != 0, "kit": clean_kit(s.get("u", {}), deck)}
	if j.get("r") is Dictionary:
		st["result"] = j.r
	out.state = st
	out.ok = true
	return out


## 실험실과 같은 길로 전투 사전을 만든다 —— 실험실 _bt 가 이것을 부른다 (공유 받은 쪽도 같은 전투)
static func battle(st: Dictionary, sd: int) -> Dictionary:
	var r := RandomNumberGenerator.new()
	r.seed = hash(str(sd) + "장비")      # 11/29 장비 난수는 전투 난수(같은 시드)와 따로 —— 같은 씨앗이면 A 장비 등급 굴림이 전투 첫 굴림(A 부대 개전 행동 준비)과 같은 수였다
	return {"kind": "pvp", "a": side_dict(st.A, r), "b": side_dict(st.B, r), "seed": sd,
		"title": "실험 · 시드 %d" % sd, "foe": "적군", "inputs": []}


static func side_dict(s: Dictionary, r: RandomNumberGenerator) -> Dictionary:
	var cards := DB.auto_place(s.deck, s.form)
	return {"cards": cards, "form": s.form, "morale": s.morale, "tac": TAC,
		"equip": Run.bot_equip(cards, p_idx(s.deck), r) if s.equip else [], "kit": clean_kit(s.get("kit", {}), s.deck)}


## 강화 상태 모양만 거른다 —— 덱에 있는 카드 · 알려진 칸(q w e r p) · 장수당 Kit.MAX_UP 칸. 강화할 수 있는 장수인지는 전투(Battle._setup → Kit.norm)가 그때 스위치로 가린다
static func clean_kit(kit, deck: Array) -> Dictionary:
	var out := {}
	if not (kit is Dictionary):
		return out
	for k in kit:
		if not deck.has(str(k)) or not (kit[k] is Array):
			continue
		var have := []
		for x in kit[k]:
			if Kit.SLOTS.has(str(x)) and not have.has(str(x)) and have.size() < Kit.MAX_UP:
				have.append(str(x))
		if not have.is_empty():
			out[str(k)] = have
	return out


## 장비 등급 —— 덱의 가장 높은 등급에 맞는 시점(페이즈 번호)의 보급표로 끼운다
static func p_idx(deck: Array) -> int:
	var t := 1
	for k in deck: t = maxi(t, int(DB.C[k].tier))
	return {8: 18, 7: 17, 6: 14, 5: 10, 4: 6, 3: 3}.get(t, 1)


## 결과 요약 (공유 글에 싣고, 받은 쪽에서 맞춰 본다)
static func result_of(res: Dictionary) -> Dictionary:
	var left := {"A": 0, "B": 0}
	for u in res.get("roster", []):
		left[u.camp] += maxi(0, int(u.left))
	return {"w": 1 if res.get("win", false) else (0 if res.get("draw", false) else -1), "t": snappedf(float(res.get("turns", 0)), 0.01), "la": left.A, "lb": left.B}


static func same_result(x: Dictionary, y: Dictionary) -> bool:
	return int(x.get("w", 9)) == int(y.get("w", 8)) and int(x.get("la", -1)) == int(y.get("la", -2)) and int(x.get("lb", -1)) == int(y.get("lb", -2)) \
		and absf(float(x.get("t", 0)) - float(y.get("t", 1))) < 0.02


static func result_text(r: Dictionary) -> String:
	var w := int(r.get("w", 0))
	return "%s · %s턴 · 남은 병력 %d : %d" % ["아군 승" if w > 0 else ("무승부" if w == 0 else "적군 승"), str(r.get("t", "?")), int(r.get("la", 0)), int(r.get("lb", 0))]
