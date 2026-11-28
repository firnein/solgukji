extends RefCounted
## 전투 실험실 프리셋 (11/29 사용자: "편성도구 훨씬 다양한 프리셋 제공")
##   병종 몰빵 · 등급 대결 · 같은 등급 9:9 · 세력 대표 · 인연 덱 · 역할 조합 · 상성 시험 —— 모두 실제 카드에서 뽑는다 (적 전용 · 은퇴 카드는 빼고, 같은 인물은 한 장만)
##   한쪽 덱을 돌려주는 것은 Array, 두 덱(앞 = 시험하는 쪽, 뒤 = 상대)은 build_* 가 {a, b, msg}
##   등급 번호는 실험실 편성 도구와 같다 —— 99 = 기인 (DB.TIER 로는 전설과 같은 등급이라 따로)
const Kit := preload("res://scripts/kit.gd")      # 장수 키트 (class_name 없이)
const Decks := preload("res://scripts/lab/battle_lab_decks.gd")
const DOWN := [8, 7, 6, 5, 4, 3, 2]      # 모자라면 이 차례로 아래 등급에서 채운다
const FACS := ["촉", "위", "오", "군"]
## 등급 대결 [이름, A 등급, A 수, B 등급, B 수]
const VERSUS := [
	["신화 1 : 불멸 2", 8, 1, 7, 2], ["신화 1 : 불멸 3", 8, 1, 7, 3], ["신화 1 : 초월 3", 8, 1, 6, 3], ["신화 1 : 기인 2", 8, 1, 99, 2],
	["신화 3 : 불멸 5", 8, 3, 7, 5], ["신화 3 : 불멸 6", 8, 3, 7, 6], ["불멸 1 : 초월 2", 7, 1, 6, 2], ["불멸 1 : 초월 3", 7, 1, 6, 3],
	["불멸 1 : 기인 1", 7, 1, 99, 1], ["불멸 3 : 기인 3", 7, 3, 99, 3], ["불멸 3 : 초월 5", 7, 3, 6, 5], ["초월 1 : 전설 2", 6, 1, 5, 2],
	["초월 1 : 전설 3", 6, 1, 5, 3], ["기인 1 : 초월 1", 99, 1, 6, 1], ["기인 3 : 초월 4", 99, 3, 6, 4], ["전설 1 : 희귀 3", 5, 1, 4, 3],
	["신화 1 : 신화 1", 8, 1, 8, 1], ["신화 9 : 불멸 9", 8, 9, 7, 9], ["불멸 9 : 초월 9", 7, 9, 6, 9], ["초월 9 : 기인 9", 6, 9, 99, 9],
]
const SAME := [8, 7, 6, 99, 5, 4, 3]      # 같은 등급 무작위 9 : 9
## 역할 조합 [이름, 탱, 딜, 지원] —— 역할은 장수 표지(DB.role_chip)의 갈래: guard = 탱 · heal / buff = 지원 · 나머지 = 딜
const ROLE_MIX := [["균형 (탱 3 · 딜 4 · 지원 2)", 3, 4, 2], ["딜만 9", 0, 9, 0], ["탱 몰빵 (탱 6 · 딜 3)", 6, 3, 0], ["지원 많이 (탱 2 · 딜 3 · 지원 4)", 2, 3, 4],
	["탱 없음 (딜 6 · 지원 3)", 0, 6, 3], ["탱 2 · 딜 7", 2, 7, 0]]
const ROLE_PAIRS := [["균형 : 딜만", 0, 1], ["탱 몰빵 : 딜만", 2, 1], ["지원 많이 : 딜만", 3, 1], ["균형 : 탱 없음", 0, 4], ["탱 2 · 딜 7 : 균형", 5, 0]]


static func grade_name(g: int) -> String:
	return "기인" if g == 99 else str(DB.TIER[g].n)


## 쓸 수 있는 카드 (적 전용 · 은퇴 빼고). cap > 0 이면 그 등급 이하만 (기인은 cap 이 전설(5) 이상일 때)
static func pool(cap := 0) -> Array:
	return DB.C.keys().filter(func(k):
		var c: Dictionary = DB.C[k]
		if c.kind == "retired" or DB.is_foe(k) or int(c.tier) < 3:
			return false
		return cap <= 0 or Decks.grade(k) <= cap or (Decks.grade(k) == 99 and cap >= 5 and cap != 99))


static func _shuffled(a: Array, rng: RandomNumberGenerator) -> Array:
	var b := a.duplicate()
	for i in range(b.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = b[i]
		b[i] = b[j]
		b[j] = t
	return b


## 후보에서 n 장 —— 같은 인물은 한 장, have 에 든 인물도 빼고
static func take(cands: Array, n: int, rng: RandomNumberGenerator, have := []) -> Array:
	var persons := {}
	for k in have:
		persons[DB.person(k)] = true
	var out := []
	for k in _shuffled(cands, rng):
		if out.size() >= n:
			break
		var p := DB.person(k)
		if persons.has(p):
			continue
		persons[p] = true
		out.append(k)
	return out


## 그 등급에서 n 장. 모자라면 아래 등급에서 채운다 (기인은 초월 → 전설로). tag 가 있으면 그 병종만
static func of_grade(g: int, n: int, rng: RandomNumberGenerator, tag := "", have := []) -> Array:
	var all := pool().filter(func(k): return tag == "" or DB.C[k].tag == tag)
	var out := take(all.filter(func(k): return Decks.grade(k) == g), n, rng, have)
	var order: Array = [6, 5, 4, 3] if g == 99 else DOWN.filter(func(t): return t < g)
	for t in order:
		if out.size() >= n:
			break
		out.append_array(take(all.filter(func(k): return Decks.grade(k) == t), n - out.size(), rng, have + out))
	return out


## 높은 등급부터 (같은 등급 안에서는 무작위) n 장
static func top(cands: Array, n: int, rng: RandomNumberGenerator, have := []) -> Array:
	var order := _shuffled(cands, rng)
	order.sort_custom(func(a, b): return _rank(a) > _rank(b))
	var persons := {}
	for k in have:
		persons[DB.person(k)] = true
	var out := []
	for k in order:
		if out.size() >= n:
			break
		if persons.has(DB.person(k)):
			continue
		persons[DB.person(k)] = true
		out.append(k)
	return out


## 정렬용 세기 —— 기인은 초월과 전설 사이
static func _rank(k: String) -> float:
	var g := Decks.grade(k)
	return 5.5 if g == 99 else float(g)


# ───────── 병종 몰빵 ─────────

## g = 0 이면 높은 등급부터
static func tag_deck(tag: String, g: int, n: int, rng: RandomNumberGenerator) -> Array:
	if g == 0:
		return top(pool().filter(func(k): return DB.C[k].tag == tag), n, rng)
	return of_grade(g, n, rng, tag)


# ───────── 세력 ─────────

static func fac_deck(fac: String, cap: int, rng: RandomNumberGenerator, n := 9) -> Array:
	return top(pool(cap).filter(func(k): return str(DB.C[k].get("fac", "")) == fac), n, rng)


# ───────── 인연 ─────────

## 덱에서 2명 이상 모인 인연 이름들
static func inyeon_on(deck: Array) -> Array:
	var ps := {}
	for k in deck:
		if DB.has_ult(k):
			ps[DB.person(k)] = true
	var out := []
	for nm in DB.INYEON:
		var m := 0
		for p in DB.INYEON[nm]:
			if ps.has(p):
				m += 1
		if m >= 2:
			out.append(nm)
	return out


static func _iy_score(deck: Array) -> float:
	var ps := {}
	for k in deck:
		if DB.has_ult(k):
			ps[DB.person(k)] = true
	var s := 0.0
	for nm in DB.INYEON:
		var m := 0
		for p in DB.INYEON[nm]:
			if ps.has(p):
				m += 1
		s += [0.0, 0.3, 2.0, 3.0, 3.4, 3.6][mini(m, 5)]
	return s


## 인연이 많이 켜지게 9장 (욕심쟁이 고르기). seed_name 이 있으면 그 인연 인물부터
static func inyeon_deck(cap: int, rng: RandomNumberGenerator, seed_name := "") -> Array:
	var cands := pool(cap).filter(func(k): return DB.has_ult(k) and DB.INYEON_OF.has(DB.person(k)))
	cands = top(cands, 999, rng)      # 인물마다 가장 높은 카드 한 장 (같은 등급은 무작위)
	var deck := []
	if seed_name != "" and DB.INYEON.has(seed_name):
		for k in cands:
			if deck.size() < 9 and DB.person(k) in DB.INYEON[seed_name]:
				deck.append(k)
	while deck.size() < 9:
		var base := _iy_score(deck)
		var best := ""
		var best_v := -INF
		for k in cands:
			if deck.has(k):
				continue
			var v := (_iy_score(deck + [k]) - base) * 10.0 + _rank(k) + rng.randf() * 0.5
			if v > best_v:
				best_v = v
				best = k
		if best == "":
			break
		deck.append(best)
	if deck.size() < 9:
		deck.append_array(top(pool(cap), 9 - deck.size(), rng, deck))
	return deck


# ───────── 역할 ─────────

static func role_of(k: String) -> String:
	var cat := str(DB.role_chip(k).get("cat", ""))
	if cat == "guard":
		return "탱"
	if cat in ["heal", "buff"]:
		return "지원"
	return "딜"


static func role_deck(i: int, cap: int, rng: RandomNumberGenerator) -> Array:
	var m: Array = ROLE_MIX[i]
	var all := pool(cap)
	var deck := []
	for pair in [["탱", m[1]], ["딜", m[2]], ["지원", m[3]]]:
		if int(pair[1]) > 0:
			deck.append_array(top(all.filter(func(k): return role_of(k) == pair[0]), int(pair[1]), rng, deck))
	return deck


# ───────── 상성 ─────────

## 상성 기술 목록 [{k, slot, vs: {병종: 몫}, label}] —— 지금 키트가 켜진 장수만
static func counters() -> Array:
	var out := []
	for k in Kit.data():
		if str(k).begins_with("_") or not DB.C.has(k) or DB.is_foe(k) or DB.C[k].kind == "retired" or not Kit.on(k):
			continue
		for slot in Kit.SLOTS:
			var cl := Kit.cell(k, slot)
			if cl.get("vs") is Dictionary and not (cl.vs as Dictionary).is_empty():
				var parts := PackedStringArray()
				for t in cl.vs:
					parts.append("%s +%d%%" % [t, roundi(float(cl.vs[t]) * 100.0)])
				out.append({"k": k, "slot": slot, "vs": cl.vs, "label": "[%s] %s %s %s → %s" % [DB.tier_name(k), DB.C[k].name, Kit.SLOT_N[slot], str(cl.get("n", "")), ", ".join(parts)]})
	out.sort_custom(func(a, b):
		if _rank(a.k) != _rank(b.k): return _rank(a.k) > _rank(b.k)
		return str(a.label) < str(b.label))
	return out


## 상성 대상 병종들 (「책략계」는 책사 · 유생 · 모사)
static func vs_tags(vs: Dictionary) -> Array:
	var out := []
	for t in vs:
		if str(t) == "책략계":
			out.append_array(DB.INT_TAGS)
		else:
			out.append(str(t))
	return out


## 상성 시험 —— A = 그 장수 한 명, B = 대상 병종 n 장 (down = 한 등급 아래). control 이면 대상이 아닌 병종으로 (대조군)
static func build_counter(c: Dictionary, n: int, down: bool, control: bool, rng: RandomNumberGenerator) -> Dictionary:
	var k: String = c.k
	var g := Decks.grade(k)
	var bg := g
	if down:
		bg = {8: 7, 7: 6, 6: 5, 99: 5, 5: 4, 4: 3}.get(g, g)
	var tags := vs_tags(c.vs)
	var others: Array = DB.D.TAGORDER.filter(func(t): return not tags.has(t))
	var use: Array = others if control else tags
	var b := []
	for t in _shuffled(use, rng):
		if b.size() >= n:
			break
		b.append_array(of_grade(bg, n - b.size(), rng, str(t), [k] + b))
	var got := PackedStringArray()
	for x in b:
		if not got.has(str(DB.C[x].tag)):
			got.append(str(DB.C[x].tag))
	return {"a": [k], "b": b, "msg": "상성 시험 —— %s 대 %s %s %d명 (%s)" % [DB.C[k].name, grade_name(bg), "/".join(got), b.size(), "대조군 · 상성 없음" if control else "상성 대상"]}


# ───────── 등급 대결 ─────────

static func build_versus(i: int, rng: RandomNumberGenerator) -> Dictionary:
	var v: Array = VERSUS[i]
	var a := of_grade(v[1], v[2], rng)
	var b := of_grade(v[3], v[4], rng, "", a)
	return {"a": a, "b": b, "msg": "등급 대결 %s" % v[0]}


static func build_same(g: int, rng: RandomNumberGenerator) -> Dictionary:
	var a := of_grade(g, 9, rng)
	var b := of_grade(g, 9, rng)
	return {"a": a, "b": b, "msg": "같은 등급 무작위 %s 9 : 9" % grade_name(g)}


static func build_roles(i: int, cap: int, rng: RandomNumberGenerator) -> Dictionary:
	var p: Array = ROLE_PAIRS[i]
	return {"a": role_deck(p[1], cap, rng), "b": role_deck(p[2], cap, rng), "msg": "역할 조합 %s" % p[0]}


## 역할 세기 글 —— "탱 3 · 딜 4 · 지원 2"
static func roles_text(deck: Array) -> String:
	var n := {"탱": 0, "딜": 0, "지원": 0}
	for k in deck:
		n[role_of(k)] += 1
	return "탱 %d · 딜 %d · 지원 %d" % [n["탱"], n["딜"], n["지원"]]
