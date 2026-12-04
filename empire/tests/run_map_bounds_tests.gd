extends SceneTree
## Comparaison reproductible : utiliser -- --bench pour ne jouer que le glissé, aussi sur la version précédente.
var failures := 0
var draws := 0
var land_draws := 0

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
	map.set_world(ParcelAtlas.world(2026), rs)
	if OS.get_cmdline_user_args().has("--zoom-bench"):
		map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await _zoom_bench(map)
		quit(0)
		return
	map.draw.connect(func() -> void: draws += 1)
	for viewport_size in [Vector2(1920,1080), Vector2(844,390), Vector2(390,844)]:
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
		map._zoom = 15.0
		for side: int in [-1, 1]:
			var half_height := map.size.y / (2 * map._zoom)
			map._camera.y = rect.position.y + half_height if side < 0 else rect.end.y - half_height
			motion.relative = Vector2(0, -24 * side)
			map._pressed = true
			map._dragging = true
			map._gui_input(motion)
			await process_frame
			await process_frame
			draws = 0
			for i in 120:
				map._gui_input(motion)
				await process_frame
			check(draws == 0, "aucun redessin en butée verticale")
			print("Bord ", "nord" if side < 0 else "sud", " · ", viewport_size, " · 120 déplacements · ", draws, " redessins")
		for z: float in [10.0, 42.0, 130.0, WorldMapView.MAX_ZOOM]:
			map._zoom = z
			for axis in [Vector2.AXIS_X, Vector2.AXIS_Y]:
				var other: int = 1 - axis
				var half: float = map.size[axis] / (2*z)
				for side: int in [-1, 1]:
					var edge: float = rect.position[axis] + half if side < 0 else rect.end[axis] - half
					map._camera = rect.get_center()
					map._camera[axis] = edge
					map._pressed = false
					map._fling[axis] = -450 * side
					map._fling[other] = 350
					map._process(0.02)
					check(is_equal_approx(map._camera[axis], edge) and is_zero_approx(map._fling[axis]), "butée par axe")
					check(map._camera[other] < rect.get_center()[other] and map._fling[other] > 0, "lancer diagonal")
					map._pressed = true
					map._dragging = true
					motion.relative = Vector2.ZERO
					motion.relative[axis] = 24 * side
					map._gui_input(motion)
					check((map._camera[axis] - edge)*side < 0.0, "repartir de la butée")
		map.fit_to_world()
		motion.relative = Vector2(-1500, -1500)
		map._gui_input(motion)
		check(map._camera.is_equal_approx(rect.get_center()), "marges symétriques sur les deux axes")
		var parcels := map._index.parcels
		var east := 0
		var north := 0
		var south := 0
		for i in parcels.size():
			if parcels[i].x > parcels[east].x:
				east = i
			if parcels[i].y < parcels[north].y:
				north = i
			if parcels[i].y > parcels[south].y:
				south = i
		for id: int in [east, north, south]:
			map.focus_parcel(id)
			var point := map._world_to_screen(Vector2(parcels[id].x, parcels[id].y))
			check(Rect2(Vector2.ZERO, map.size).has_point(point) and map._parcel_at_screen(point) == id, "parcelle de bord sélectionnable")
		map.focus_parcel_by_id(570)
		var center := map.size * 0.5
		for finger in 2:
			var touch := InputEventScreenTouch.new()
			touch.index = finger
			touch.position = center + Vector2(6 * finger, 0)
			touch.pressed = true
			map._gui_input(touch)
		var spread := InputEventScreenDrag.new()
		spread.index = 1
		spread.position = center + Vector2(140, 0)
		map._gui_input(spread)
		check(is_equal_approx(map._zoom, WorldMapView.MAX_ZOOM), "pincement à deux doigts jusqu'au zoom maximal")
		for finger in 2:
			var lift := InputEventScreenTouch.new()
			lift.index = finger
			lift.pressed = false
			map._gui_input(lift)
		check(not map._pinching and map._touches.is_empty(), "fin du geste multitouch")
		map.size *= 1.5
		check(_inside_vertical_bounds(map), "redimensionnement")
		map.open_region(int(parcels[north].region))
		for i in 180:
			map._process(1.0/60.0)
			check(_inside_vertical_bounds(map), "animation région")
		check(not map._anim, "animation région terminée")
	if not OS.get_cmdline_user_args().has("--bench"):
		map.focus_parcel_by_id(570)
		map._land_layer.draw.connect(func() -> void: land_draws += 1)
		await process_frame
		await process_frame
		check(land_draws > 0, "cadastre dessiné à l’entrée")
		land_draws = 0
		var anchor := map.size * 0.5
		var point := map._screen_to_world(anchor)
		var marker: Node2D = map._markers[map._selected]
		for i in 12:
			map.zoom_by(1.005, anchor)
			await process_frame
		check(land_draws < 4, "le zoom réutilise le dessin du terrain")
		check(map._markers[map._selected] == marker and marker.position.distance_to(anchor) < 0.1, "repère réutilisé sous le pointeur")
		check(map._land_layer.to_global(point).distance_to(map.get_global_transform() * anchor) < 0.1, "cadastre aligné pendant le zoom")
		await create_timer(0.25).timeout
		check(is_equal_approx(map._land_zoom, map._zoom), "épaisseur des traits ajustée après le geste")
	map.queue_free()
	await process_frame
	print("MAP_BOUNDS : ", failures, " échec(s)")
	quit(1 if failures else 0)


func _inside_vertical_bounds(map: WorldMapView) -> bool:
	var rect := map._map_rect
	if map.size.y / map._zoom >= rect.size.y:
		return is_equal_approx(map._camera.y, rect.get_center().y)
	var top := map._screen_to_world(Vector2.ZERO).y
	var bottom := map._screen_to_world(map.size).y
	return top >= rect.position.y - 0.001 and bottom <= rect.end.y + 0.001


func _zoom_bench(map: WorldMapView) -> void:
	for i in 8:
		await process_frame
	var plot := ParcelAtlas.historical_plot(int(ParcelAtlas.retire_free({})[0]))
	var point := Vector2(plot.x, plot.y)
	var started := Time.get_ticks_usec()
	map._region_at_focus(Vector2(-1000, -1000), point)
	print("Premier repérage cadastral · %.1f ms" % ((Time.get_ticks_usec() - started) / 1000.0))
	for label: String in ["Monde", "Région"]:
		map.fit_to_world()
		var first := map._fit_zoom
		var last := 13.9
		if label == "Région":
			map.open_region(plot.region, false)
			first = maxf(map._zoom, 14.1)
			last = maxf(first * 2.0, 100.0)
			map._zoom = first
			map._camera = point
		var anchor := map._world_to_screen(point)
		var samples := PackedFloat64Array()
		for i in 96:
			started = Time.get_ticks_usec()
			map.zoom_by(pow(last / first, (1.0 if i < 48 else -1.0) / 48.0), anchor)
			await process_frame
			samples.append((Time.get_ticks_usec() - started) / 1000.0)
		samples.sort()
		print("%s · médiane %.1f ms · 95e centile %.1f ms · max %.1f ms" % [label, samples[48], samples[91], samples[95]])
