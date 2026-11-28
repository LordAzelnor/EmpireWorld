extends SceneTree
## Parcours automatique du tutoriel (outil de contrôle) : clique chaque cible désignée et journalise l'étape et la cible.
##   godot --path . --script res://tools/tut_tour.gd -- WxH
var _log: PackedStringArray = PackedStringArray()


func _click(pos: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		root.push_input(ev)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var sz: PackedStringArray = (args[0] if args.size() > 0 else "1920x1080").split("x")
	var want := Vector2i(int(sz[0]), int(sz[1]))
	root.size = want
	await process_frame
	if root.size != want:
		root.size = want
		await process_frame
	var gs: Node = root.get_node("GameSettings")
	gs.set_value("show_tutorial", true)
	gs.set_value("tutorial_step", 0)
	root.get_node("Authority").set("online_default", false)   # ces outils jouent en solo (le jeu, lui, démarre en ligne)
	var scene: Node = load("res://main.tscn").instantiate()
	root.add_child(scene)
	var waited: int = 0
	await process_frame
	while not bool(scene.get("is_ready")) and waited < 900:
		await process_frame
		waited += 1
	var auth: Node = root.get_node("Authority")
	auth.submit(GameCommand.make("ResetGame"))
	await _frames(2)
	auth.submit(GameCommand.make("FoundSociety", {"name": "Test", "family": "agriculture"}))
	await _frames(4)
	var guide: TutorialGuide = scene.get("_guide")
	await _frames(4)
	var start: Button = _find(guide, "TutorialStart")
	_click(root.get_final_transform() * (start.get_global_rect().get_center()))
	await _frames(6)
	var parcels: Dictionary = scene.get("_parcels_by_id")
	var last: String = ""
	var stuck: int = 0
	for it in 80:
		await _frames(5)
		var idx: int = int(gs.get_value("tutorial_step"))
		if not bool(gs.get_value("show_tutorial")) or idx >= 15:
			break
		var step: Dictionary = TutorialRules.steps()[idx]
		var sid: String = str(step["id"])
		var line: String = "%s | cible=%s | verrou=%s" % [sid, guide.target_name(), str(guide.is_locked_now())]
		if line == last:
			stuck += 1
		else:
			stuck = 0
			last = line
			print(line)
		if stuck > 6:
			print("  (bloqué sur ", sid, ")")
			var acc: Dictionary = {"tut": {}, "stops": [], "order": 0}
			guide._scan(scene, 0, Rect2(-100000, -100000, 200000, 200000), acc)
			print("  repères visibles : ", (acc["tut"] as Dictionary).keys())
			var tops: Array = []
			for sd in acc["stops"]:
				if int(sd["layer"]) >= 0 and (sd["rect"] as Rect2).size.x > 1000:
					tops.append("%s(l%d)" % [str((sd["c"] as Node).name), int(sd["layer"])])
			print("  grandes zones : ", tops)
			# aide au parcours : action de jeu équivalente à ce que ferait le joueur hors du scénario
			if sid == "select":
				scene.call("_on_parcel_selected", parcels[5])
			elif sid == "launch" or sid == "sell":
				auth.current.advance(30)
				var stt: GameState = auth.current.state
				print("  stock=", StockRules.totals(stt), " lignes=", (stt.buildings[0] as Dictionary)["lines"] if not stt.buildings.is_empty() else [], " énergie=", stt.energy_pool, " employés=", stt.employees.size())
			else:
				gs.set_value("tutorial_step", idx + 1)
				scene.call("_refresh_tutorial", scene.call("_state"))
			stuck = 0
			continue
		if sid == "map":
			print("DBG card=", guide.card(), " welcome=", guide.is_welcome_open())
			_click(root.get_final_transform() * _find(guide, "TutorialNext").get_global_rect().get_center())
		elif sid == "select":
			scene.call("_on_parcel_selected", parcels[5])
		elif guide.has_target():
			var r: Rect2 = guide._target["rect"]
			_click(root.get_final_transform() * r.get_center())
	print("FIN étape=", gs.get_value("tutorial_step"))
	quit(0)


func _find(n: Node, nm: String) -> Button:
	if n is Button and n.name == nm:
		return n as Button
	for c in n.get_children():
		var r: Button = _find(c, nm)
		if r != null:
			return r
	return null
