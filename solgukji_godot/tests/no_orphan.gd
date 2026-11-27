extends Node
## 11/28 사용자 "길평은 최종 유닛이라고 나오던데?" —— 술사 병종을 없애며(11/27) 재료로 쓰이지 않게 된 옛 술사 하위 장수 7장을 은퇴(적 전용)로 뺐다.
## 실행: godot --headless --path . res://tests/no_orphan.tscn
## ① 플레이어 카드 중 3~5성(기인 제외)은 모두 어딘가의 조합 재료로 쓰인다 (Run.used_in 이 비지 않는다 —— 「최종 단계」로 나오지 않게)
## ② 뺀 7장은 은퇴 —— 등급 풀 · 선택권 · 조합법 어디에도 없다
## ③ 조합법의 재료 · 결과가 모두 있고, 재료에 적 전용 · 은퇴 카드가 없다
## ④ 옛 저장에 뺀 카드가 있어도 불러오기가 터지지 않고 손패 · 편성에서 사라진다

var fails := 0
const GONE := ["H30", "R13", "H10", "H31", "c35", "G11", "c34"]


func ok(cond: bool, what: String) -> void:
	if not cond:
		fails += 1
	print("%s · %s" % ["통과" if cond else "실패", what])


func _ready() -> void:
	PlayLog.enabled = false
	Run.dev_nosave = true
	var orphan := []
	for k: String in DB.C:
		var t := int(DB.C[k].tier)
		if t < 3 or t > 5 or DB.is_foe(k) or DB.is_kiin(k):
			continue
		if Run.used_in(k).is_empty():
			orphan.append("%s%d(%s)" % [DB.C[k].name, t, k])
	ok(orphan.is_empty(), "플레이어 3~5성(기인 제외)은 모두 재료로 쓰인다 —— 쓰이지 않는 카드 %s" % str(orphan))
	for k in GONE:
		ok(DB.C.has(k) and str(DB.C[k].kind) == "retired" and DB.is_foe(k), "%s(%s) 은퇴" % [DB.C[k].name, k])
		ok(not DB.RECOF.has(k) and Run.used_in(k).is_empty(), "%s 조합법 · 재료에 없음" % k)
		var t := int(DB.C[k].tier)
		ok(not DB.by_tier(t).has(k) and not Run.pickable(t).has(k), "%s 등급 풀 · 선택권에 없음" % k)
	var bad := []
	for r in DB.D.RECDEF:
		if not DB.C.has(r[0]):
			bad.append(r[0])
		for q in r[1]:
			if not DB.C.has(q) or DB.is_foe(q):
				bad.append("%s<-%s" % [r[0], q])
	ok(bad.is_empty(), "조합법 재료 · 결과가 모두 있고 적 전용 · 은퇴 재료 없음 %s" % str(bad))
	_old_save()
	print("쓰이지 않는 카드 점검 —— 실패 %d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _old_save() -> void:
	var r := Run.new()
	r.new_game(21)
	r.inv["H30"] = 1
	r.inv["c35"] = 2
	r.board[0] = "H31"
	r.board[1] = "G11"
	var had := FileAccess.file_exists(Run.SAVE_PATH)
	var keep := FileAccess.get_file_as_string(Run.SAVE_PATH) if had else ""
	var f := FileAccess.open(Run.SAVE_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(r.to_dict()))
	f.close()
	var b := Run.load_saved()
	if had:
		var w := FileAccess.open(Run.SAVE_PATH, FileAccess.WRITE)
		w.store_string(keep)
		w.close()
	else:
		DirAccess.remove_absolute(Run.SAVE_PATH)
	ok(b != null, "옛 저장(뺀 카드 든) 불러오기")
	if b == null:
		return
	var left := []
	for k in GONE:
		if b.inv.has(k) or b.board.has(k):
			left.append(k)
	ok(left.is_empty(), "손패 · 편성에서 뺀 카드가 사라짐 %s" % str(left))
