extends SceneTree
## Carte du continent (EW-068) : cadrage, butées, élan, clavier et dessin réutilisé pendant un déplacement.
var failures := 0
var map := WorldMapView.new()

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _drag(from: Vector2, by: Vector2) -> void:
	for part in 3:
		var event: InputEvent
		if part == 1:
			event = InputEventMouseMotion.new()
			event.relative = by
		else:
			event = InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.pressed = part == 0
		event.position = from if part == 0 else from + by
		map._gui_input(event)

func _run() -> void:
	root.add_child(map)
	var ink := AtlasInk.new()
	while ink.chunks_to_load() > 0:
		if not ink.load_next_chunk():
			break
	map.set_world(ParcelAtlas.world(2026), ink)
	map.set_filter({})
	var expected := {"Afrique": 72.8263, "Amérique du Nord": 73.1984, "Amérique du Sud": 82.9614, "Asie": 83.6040, "Europe": 90.0, "Océanie": 79.4024}
	for name: String in map.continents.names:
		var scale := map.continents.frames[name].scale.y / MapContinents.FLATTEN
		check(absf(scale - expected[name]) < 0.001, "échelle de la maquette · %s · %.4f" % [name, scale])
	check(map.continents.names == expected.keys(), "continents dans l’ordre alphabétique")
	for window: Vector2i in [Vector2i(740, 360), Vector2i(844, 390), Vector2i(1366, 768), Vector2i(1920, 1080)]:
		root.size = window
		await process_frame
		map.size = root.get_visible_rect().size
		map.fit_between(222, map.size.y - 90, map.size.x)
		check(is_zero_approx(map._mini.position.x) and is_equal_approx(map._mini.get_rect().end.y, map.size.y - 90), "mini-carte au bord au-dessus de la navigation")
		check(not map._mini.get_rect().intersects(map._legend.get_rect()), "légende dégagée")
		for name: String in map.continents.names:
			_edges(name)
	map.show_continent("Europe")
	var frame := map._frame
	map._entry = 1.0
	map._view = frame.clamp_view(frame.middle, map._limits)
	await process_frame
	await process_frame
	# Un déplacement court fait glisser le dessin déjà prêt ; un grand déplacement le refait une fois.
	var paints := [0]
	map._plots.draw.connect(func() -> void: paints[0] += 1)
	map._pan(Vector2(60, 30))
	await process_frame
	await process_frame
	check(paints[0] == 0, "repères réutilisés pendant un petit déplacement")
	map._pan(Vector2(400, 0))
	await process_frame
	await process_frame
	check(paints[0] == 1, "repères redessinés une seule fois après un grand déplacement")
	# L'élan s'arrête seul et parcourt la somme des pas de la maquette (×0,9 à chaque image).
	var start := map._view
	map._velocity = Vector2(20, 0)
	for i in 240:
		map._process(1.0 / 60.0)
	check(map._velocity == Vector2.ZERO, "élan terminé")
	check(absf((start.x - map._view.x) * map._scale().x - 200.0) < 4.0, "distance de l’élan")
	# La molette et deux doigts ne changent pas l'échelle.
	var scale := map._scale()
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	map._gui_input(wheel)
	for finger in 2:
		var touch := InputEventScreenTouch.new()
		touch.index = finger
		touch.pressed = true
		map._gui_input(touch)
	check(map._scale() == scale, "échelle fixe")
	map._touches.clear()
	var key := InputEventKey.new()
	key.keycode = KEY_RIGHT
	key.pressed = true
	var before := map._view
	map._unhandled_key_input(key)
	check(absf((map._view.x - before.x) * scale.x - WorldMapView.KEY_STEP) < 0.1, "flèche du clavier")
	map.keys_allowed = func() -> bool: return false
	before = map._view
	map._unhandled_key_input(key)
	check(map._view == before, "clavier ignoré sous une fenêtre")
	# Mini-carte : toucher recentre la vue.
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = map._mini.size * 0.5
	map._mini_input(tap)
	check(map._view.is_equal_approx(frame.clamp_view(frame.middle, map._limits)), "mini-carte vers le centre")
	map.queue_free()
	await process_frame
	print("MAP_BOUNDS : ", failures, " échec(s)")
	quit(1 if failures else 0)

## Butées des quatre côtés, puis parcelles des bords atteignables et sélectionnables.
func _edges(name: String) -> void:
	map.show_continent(name)
	var frame := map._frame
	check(map._scale().is_equal_approx(frame.scale * map._unit * WorldMapView.ENTRY_SCALE), "entrée depuis une vue plus large · " + name)
	map._entry = 1.0
	if name != "Asie" and not UiTheme.compact_mode():
		check(map._limits.is_equal_approx(frame.limits), "limites de la maquette · " + name)
	for side: Vector2 in [Vector2(1500, 0), Vector2(-1500, 0), Vector2(0, 900), Vector2(0, -900)]:
		for i in 16:
			_drag(map.size * 0.5, side)
		var at := Vector2(map._view.x - frame.center.x, map._view.y)
		var edge := map._limits.position if side.x + side.y > 0 else map._limits.end
		check(absf(at.x - edge.x if side.x else at.y - edge.y) < 0.001, "butée %s · %s · %s au lieu de %s" % [side, name, at, edge])
		map._velocity = Vector2.ZERO
	# Toute parcelle peut être amenée à l'écran, hors des barres et du sélecteur, puis touchée.
	var clear := Rect2(Vector2.ZERO, map.size).grow_individual(-20, -222, -20, -90)
	for i in frame.members:
		map.show_continent(name, i)
		map._entry = 1.0
		var at := map._world_to_screen(map._points[i])
		check(clear.has_point(at), "parcelle atteignable · %s n° %d à %s" % [name, map._index.parcels[i].id, at])
		if map._view.is_equal_approx(map._points[i]):
			continue
		map._lay_out()
		check(map._parcel_at_screen(at) == i, "parcelle de bord sélectionnable · %s n° %d à %s" % [name, map._index.parcels[i].id, at])
