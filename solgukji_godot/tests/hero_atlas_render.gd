extends Control

const Painting = preload("res://scripts/field/war_painting.gd")
const COLUMNS := 8
const BG := Color("#221c19")

func _ready() -> void:
	RenderingServer.set_default_clear_color(BG)
	var painting := Painting.new()
	add_child(painting)
	painting.batch.show()
	var slots := []
	for map in [painting._hero_cells, painting._immortal_hero_cells, painting._transcendent_hero_cells]:
		slots.append_array(map.values())
	var viewport_size := get_viewport_rect().size
	var rows := ceili(float(slots.size()) / COLUMNS)
	var cell := viewport_size / Vector2(COLUMNS, rows)
	var h := minf(cell.x, cell.y) * 0.87
	var verified := 0
	var args := OS.get_cmdline_user_args()
	for pose in 4:
		var keys := PackedInt64Array()
		var figures := PackedFloat32Array()
		for i in slots.size():
			var idx: int = slots[i]
			var p := (Vector2(i % COLUMNS + 0.5, i / COLUMNS + 0.91)) * cell
			var style := 12.0 if idx >= painting.IMMORTAL_HERO_OFFSET else 13.0
			if (pose + i) % 2 != 0:
				style += 16.0
			figures.append_array(PackedFloat32Array([p.x, p.y, h, painting.HERO_CELL + idx + pose,
				1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.35 if i % 2 == 0 else 0.0, style]))
			keys.append(i)
		painting.batch.update_packed(figures, keys, painting.FIG_W, Color.WHITE, Color.WHITE)
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		var image_cell := Vector2(image.get_size()) / Vector2(COLUMNS, rows)
		for i in slots.size():
			var origin := Vector2(i % COLUMNS, i / COLUMNS) * image_cell
			var changed := 0
			# Include low recoil poses. Stop just above the feet so a ground marker
			# cannot satisfy the sprite check by itself.
			for y in range(int(origin.y + image_cell.y * 0.22), int(origin.y + image_cell.y * 0.90), 2):
				for x in range(int(origin.x + image_cell.x * 0.08), int(origin.x + image_cell.x * 0.92), 2):
					var c := image.get_pixel(x, y)
					changed += int(absf(c.r - BG.r) + absf(c.g - BG.g) + absf(c.b - BG.b) > 0.12)
			if changed >= 15:
				verified += 1
			else:
				printerr("Missing hero render: cell=", slots[i], " pose=", pose, " ink=", changed)
		if not args.is_empty():
			image.save_png(args[0].path_join("hero_atlas_pose_%d.png" % pose))
	print("HERO_ATLAS_GPU|%d/%d" % [verified, slots.size() * 4])
	var expected := DB.C.keys().filter(func(k): return DB.C[k].tier == 6 and not DB.is_foe(k))
	var actual := painting._transcendent_hero_cells.keys()
	expected.sort()
	actual.sort()
	var guan_ping := Squad.new({"id": "E03", "key": "audit:E03", "tag": DB.C.E03.tag,
		"tier": DB.C.E03.tier, "slot": 0, "camp": "A", "max": DB.C.E03.tr},
		Vector2.ZERO, RandomNumberGenerator.new())
	var shared_cell := int(painting._transcendent_hero_cells.get("N01", -1))
	var alias_visible := painting._shows_hero(guan_ping) and painting._hero_index(guan_ping) == shared_cell
	if alias_visible:
		for pose in 5:
			var base := painting.figure_count * painting.FIG_W
			painting._append_hero(guan_ping, shared_cell, pose, Vector2.ZERO, 40.0, 1.0, 0.0, 0.0, 0.0, false, 0.0)
			alias_visible = alias_visible and int(painting._figs[base + 3]) == painting.HERO_CELL + shared_cell + maxi(0, pose - 1)
	print("GUAN_PING_HERO_ALIAS|%s" % ("PASS" if alias_visible else "FAIL"))
	get_tree().quit(0 if verified == slots.size() * 4 and actual == expected and alias_visible else 1)
