extends SceneTree
## Comparaison reproductible : utiliser -- --bench pour ne jouer que le glissé, aussi sur la version précédente.
var failures := 0
var draws := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _run() -> void:
	var map := WorldMapView.new()
	root.add_child(map)
	var rs: Ruleset = root.get_node("DataRegistry").ruleset
	map.set_world(WorldGenerator.generate(rs, 2026, 4200), rs)
	map.draw.connect(func() -> void: draws += 1)
	for viewport_size in [Vector2(1920,1080), Vector2(844,390)]:
		map.size = viewport_size
		map.fit_to_world()
		var rect := map._map_rect
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(24, 0)
		motion.velocity = motion.relative * 60
		map._dragging = true
		map._pressed = true
		map._zoom = 15.0
		map._camera = Vector2(rect.position.x + map.size.x / (2 * map._zoom), 0)
		await process_frame
		await process_frame
		draws = 0
		for i in 120:
			map._gui_input(motion)
			await process_frame
		print("Bord ouest · ", viewport_size, " · 120 déplacements · ", draws, " redessins")
		if OS.get_cmdline_user_args().has("--bench"):
			continue
		check(draws == 0, "glisser en butée ne doit rien redessiner")
		for z: float in [10.0, 42.0, 130.0]:
			map._zoom = z
			var half := map.size.x / (2*z)
			for side: int in [-1, 1]:
				var edge := rect.position.x + half if side < 0 else rect.end.x - half
				map._camera.x = edge
				var y := map._camera.y
				map._pressed = false
				map._fling = Vector2(-450 * side, 350)
				map._process(0.02)
				check(is_equal_approx(map._camera.x, edge) and is_zero_approx(map._fling.x), "butée horizontale")
				check(map._camera.y < y and map._fling.y > 0, "lancer diagonal")
				map._pressed = true
				map._dragging = true
				motion.relative = Vector2(24 * side, 0)
				map._gui_input(motion)
				check((map._camera.x - edge)*side < 0.0, "repartir de la butée")
		map.fit_to_world()
		motion.relative = Vector2(-1500, -8)
		map._gui_input(motion)
		check(is_equal_approx(map._camera.x, rect.get_center().x), "marges symétriques")
		var east := 0
		for i in map._index.parcels.size():
			if float(map._index.parcels[i].x) > float(map._index.parcels[east].x):
				east = i
		map.focus_parcel(east)
		var p: Dictionary = map._index.parcels[east]
		var point := map._world_to_screen(Vector2(p.x, p.y))
		check(Rect2(Vector2.ZERO, map.size).has_point(point) and map._parcel_at_screen(point) == east, "parcelle de bord sélectionnable")
		map.size.x *= 1.5
		check(map._screen_to_world(Vector2(map.size.x,0)).x <= rect.end.x + 0.001, "redimensionnement")
		map.open_region(int(p.region))
		for i in 180:
			map._process(1.0/60.0)
		check(not map._anim and map._screen_to_world(map.size).x <= rect.end.x + 0.001, "animation région")
	map.queue_free()
	await process_frame
	print("MAP_BOUNDS : ", failures, " échec(s)")
	quit(1 if failures else 0)
