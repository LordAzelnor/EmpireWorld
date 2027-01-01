extends "res://empire/tests/gameplay_ui_test.gd"
## EW-066 · profil APPDATA isolé. Les actions passent par la vraie interface.
const Example := preload("res://empire/tests/run_material_tests.gd")
var game: Node
var a: LocalAuthority


func _initialize() -> void:
	run.call_deferred()


func find_button(prefix: String) -> Button:
	if is_instance_valid(game._info_panel):
		for b: Button in game._info_panel.find_children("*", "Button", true, false):
			if b.is_visible_in_tree() and b.text.begins_with(prefix):
				return b
	return null


## Le tutoriel doit désigner ce bouton, sinon il ne laisse que la croix du devis.
func guided(button: Button) -> bool:
	return is_instance_valid(button) and button.get_meta("tut", "") == "work_ok"


func run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(844, 390)
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
		DirAccess.make_dir_recursive_absolute(output)
	UiTheme.preview_phone = root.size.y <= 500
	var auth := root.get_node("Authority")
	auth.online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	a = auth.current
	a.save_path = ""
	a.submit(GameCommand.make("ResetGame",{}))
	a.submit(GameCommand.make("FoundSociety",{"name":"Atelier de la rive","family":"agriculture"}))
	var st := a.state
	st.society.level = 30
	st.society.cash = 3000000
	st.owners[570] = st.company_id()
	var parcel := GameState.Land.fresh()
	parcel.level = 7
	parcel.epoch = 570
	st.parcel_development["570"] = parcel
	for product in Example.STOCK:
		StockRules.deposit(st, st.company_id(), product, Example.STOCK[product], 570)
	a._rs.work_materials["bakery:1"] = Example.NEEDS
	st.listings = [
		{"id":20,"seller":"npc","kind":"product","product":"bricks","qty":60,"unit_cents":20},
		{"id":21,"seller":"npc","kind":"product","product":"windows","qty":6,"unit_cents":50}]
	game._refresh_all()
	await settle()
	game._open_parcel_view(570, 0)
	await settle()
	game._parcel_view.build_pressed.emit("bakery")
	await settle()
	var cash := st.cash()
	await snap("01-chantier")
	check(guided(find_button("Acheter les matériaux")), "Devis désigné par le tutoriel")
	for step: Dictionary in TutorialRules.steps():
		if step.id in ["build", "grow"]:
			check(step.targets[0] == "work_ok", "Étape « %s » : le devis passe avant la croix" % step.title)
	await press(find_button("Acheter les matériaux"))
	check(cash == st.cash() and st.stock("bricks") == 100, "Aucun achat lors du devis")
	await snap("02-achat")
	var buy := find_button("Acheter pour")
	check(is_instance_valid(buy) and root.get_visible_rect().encloses(buy.get_global_rect()), "Action d’achat visible")
	check(guided(buy), "Achat désigné par le tutoriel")
	if is_instance_valid(buy):
		var point := root.get_final_transform() * buy.get_global_rect().get_center()
		for down in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_LEFT
			event.position = point
			event.global_position = point
			event.double_click = down
			event.pressed = down
			root.push_input(event)
		await settle()
		check(cash == st.cash(), "Un double clic sur le devis n’est pas une confirmation")
	await press(buy)
	check(st.stock("bricks") == 150 and st.stock("windows") == 6 and cash > st.cash(), "Achat des seuls manques")
	await snap("03-achats-en-stock")
	await press(find_button("Annuler"))
	check(st.stock("bricks") == 150 and st.building_on(570).is_empty(), "Stock conservé sans construction")
	game._parcel_view.build_pressed.emit("bakery")
	await settle()
	check(guided(find_button("Construire")), "Chantier désigné par le tutoriel")
	await press(find_button("Construire"))
	check(st.stock("bricks") == 0 and not st.building_on(570).is_empty(), "Chantier après confirmation")
	game._close_parcel_view()
	await settle()
	if not errors:
		await calendar()
	print("EW-066 · devis et calendrier · ", root.size, " · ", errors, " échec(s)")
	quit(1 if errors else 0)


func calendar() -> void:
	var st := a.state
	var person := {"rank":"B","name":"Léa Dufour","trait":"economical","family":"extraction","job":"energy","wage":5500,"portrait":2,"pair":0}
	var items := [{"kind":"resource","product":"wheat","qty":10},{"kind":"person","model":person},
		{"kind":"pack","allowed":["D","C","B"],"qty":3},{"kind":"xp","qty":17},{"kind":"energy","qty":5}]
	var date: String = game._reward_date()
	WorldContent.apply(a._rs, [{"item":"7","value":{"items":items},"category":"daily","version":1}])
	st.society.streak = 6
	st.society.last_checkin = Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string(date+"T00:00:00")-86400)
	st.society.last_claim = st.society.last_checkin
	a.submit(GameCommand.make("CheckIn", {"date":date}))
	st.energy_pool = 1000
	game._refresh_all()
	await settle()
	game._on_mission_action("daily")
	await settle()
	var dialog: Node = game._popup()   # EW-069 : petite fenêtre, une case par jour
	var day: Dictionary = dialog._model.days[6]
	check(day.line == "5 cadeaux" and day.groups.size() == 5, "Résumé et groupes du jour")
	check(day.groups.Packs == ["3 recrues · tirage parmi les rangs D, C, B"], "Pack fidèle, aucun tirage anticipé")
	var initial := st.employees.size()
	var wheat := st.stock("wheat")
	var detail := dialog.body.get_node("Detail") as Control
	var shown := " ".join(detail.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text))
	check(day.groups.keys().all(func(group: String) -> bool: return shown.contains(group)), "Tous les groupes visibles")
	await snap("04-cadeaux")
	await press(dialog.body.get_node("Days/Day6"))
	check(dialog.selected == 5 and st.employees.size() == initial, "Explorer le calendrier sans attribuer le lot")
	await snap("05-jour-replie")
	await press(dialog.body.get_node("Days/Day7"))
	check(dialog.foot.is_ancestor_of(dialog.claim), "Réclamer reste accessible en pied de fenêtre")
	await settle()
	var claim: Button = dialog.claim
	check(is_instance_valid(claim) and not claim.disabled and root.get_visible_rect().encloses(claim.get_global_rect()), "Action accessible")
	await press(claim)
	game._on_mission_action("claim")
	check(st.employees.size() == initial + 4 and st.stock("wheat") == wheat + 10 and st.energy_pool == 6000, "Réclamation unique du lot")
	check(is_instance_valid(game._reward_view) and game._reward_view.employees.size() == 4, "Animation des quatre recrues")
	if is_instance_valid(game._reward_view):
		game._reward_view.show_results()
		await settle()
		await snap("06-revelation")
