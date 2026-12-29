extends Node
## Scénario de recette EW-037, lancé par le runner de test ou par une APK de recette isolée.
class DelayedAuthority extends RemoteAuthority:
	var count := 0
	var reply: Callable

	func submit_async(_command: GameCommand, on_done: Callable) -> void:
		count += 1
		reply = on_done


var game: Node
var a: LocalAuthority
var plot := -1
var failures := 0
var output := ""
var physical_touch := false


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr("EW037 FAIL ", label)


func settle() -> void:
	for frame in 5:
		await get_tree().process_frame


## Retrouvé par son texte, ou par son nom parlé pour une ligne de liste (EW-069 : le texte est posé par-dessus le bouton).
func button(node: Node, prefix: String) -> Button:
	for b: Button in node.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.is_queued_for_deletion() and (b.text.begins_with(prefix) or b.text == "" and b.accessibility_name.begins_with(prefix)):
			return b
	return null


func hit(b: Button) -> void:
	if not is_instance_valid(b):
		check(false, "Bouton absent")
		return
	var p := b.get_parent()
	while p != null and not p is ScrollContainer:
		p = p.get_parent()
	if p:
		p.ensure_control_visible(b)
		await settle()
	var rect := b.get_global_rect()
	if p:
		rect = rect.intersection(p.get_global_rect())
	check(rect.has_area(), "Cible visible · " + b.text)
	var at := get_viewport().get_final_transform() * rect.get_center()
	for down in [true, false]:
		if OS.has_feature("mobile"):
			var touch := InputEventScreenTouch.new()
			touch.position = at
			touch.pressed = down
			Input.parse_input_event(touch)
		else:
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = down
			mouse.global_position = at
			mouse.position = at
			get_viewport().push_input(mouse)
		await get_tree().process_frame
	await settle()


func snap(label: String) -> void:
	if output != "":
		await get_tree().create_timer(0.35).timeout
		await RenderingServer.frame_post_draw
		check(get_viewport().get_texture().get_image().save_png(output.path_join(label + ".png")) == OK, label)


func bounds(m: Control) -> void:
	var expected := UiTheme.modal_rect(m.size)
	var actual: Rect2
	if m is NightWindow:   # EW-069 : entre les deux barres sur PC, tout l'écran utile sur téléphone
		actual = m._panel.get_rect()
		var safe := UiTheme.available_rect(m.size)
		if m.small:
			expected = safe.grow_individual(-8 * m.k, -6 * m.k, -8 * m.k, -6 * m.k)
		else:
			var hud: Node = game._hud
			check(actual.position.y >= hud.status_bottom() and actual.end.y <= hud.nav_top(), "Fenêtre entre les deux barres")
			check(safe.encloses(actual) and absf(actual.get_center().x - m.size.x * 0.5) < 3, "Fenêtre centrée dans la zone sûre")
			return
	elif m is ScreenModal:
		actual = m._panel.get_rect()
	else:
		actual = Rect2(m.frame.position,m.frame.size * m.frame.scale)
		if UiTheme.narrow_layout() or UiTheme.phone_layout():
			var unit := m.size / UiTheme.window_size()
			var safe := UiTheme.available_rect(m.size)
			var low := safe.position.max(Vector2(8,7)*unit)
			var high := safe.end.min(m.size-Vector2(8,7)*unit)
			expected = Rect2(low,high-low)
	print("EW037 RECT ", get_tree().root.size, " ", actual, " attendu ", expected)
	check(actual.position.distance_to(expected.position) < 3 and actual.size.distance_to(expected.size) < 3, "Dimensions de la modale")


func command(id: String, data: Dictionary) -> void:
	var result := a.submit(GameCommand.make(id, data))
	check(result.accepted, id + " " + result.reason_code)


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	if DisplayServer.get_name() == "headless":
		get_tree().root.size = Vector2i(844, 390)
	UiTheme.preview_phone = get_tree().root.size.y <= 500
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir") + 1]
	if OS.has_feature("android"):
		output = "user://captures"
		physical_touch = true
	if output != "":
		DirAccess.make_dir_recursive_absolute(output)
	var auth := get_node("/root/Authority")
	auth.online_default = false
	get_node("/root/GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	add_child(game)
	while not game.is_ready:
		await get_tree().process_frame
	a = auth.current
	a.save_path = ""
	command("ResetGame", {})
	command("FoundSociety", {"name":"des Rives", "family":"agriculture"})
	a.state.society.level = 8
	a.state.society.cash = 30000000
	for candidate: Dictionary in a.world().parcels:
		if candidate.family == "agriculture" and candidate.rarity == "H":
			var q := AcquisitionRules.check(a._rs, a.state, candidate)
			if q.ok:
				plot = candidate.id
				command("AcquireParcel", {"parcel_id":plot, "rank":1, "price_cents":q.price})
				break
	command("BuildBuilding", {"parcel_id":plot,"building_id":"field_wheat"})
	StockRules.deposit(a.state, int(a.state.owners[plot]), "wheat", 80)
	a.state.society.deals = []
	var seller := a._new_deal("seller", "Coopérative des Rives", "wheat", 2, 70, "proposed","sim")
	var buyer := a._new_deal("buyer", "Comptoir du Nord", "wheat", 3, 54, "proposed","sim","weekly")
	# Figer le bon lot de test même si le contrôle automatique du jour
	# intervient pendant la capture graphique des contrats.
	var date: String = game._reward_date()
	a.state.society.streak = 2
	a.state.society.last_checkin = Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string(date + "T00:00:00") - 86400)
	a.state.society.last_claim = a.state.society.last_checkin
	command("CheckIn", {"date":date})
	game._refresh_all()
	game._open_contracts()
	await settle()
	# EW-069 : les contrats sont un onglet de la fenêtre Marché.
	var market: MarketPanel = game._market_panel
	var contracts := market.contracts
	await snap("contrats")
	bounds(market.window)
	check(is_instance_valid(button(market,"Proposer un contrat")), "Choisir un partenaire")
	await hit((market.window.left.find_child("Deal%d" % seller.id, true, false) as NightKit.Row).button)
	await hit(button(market.window.foot,"Refuser"))
	check(is_instance_valid(contracts._dialog), "Confirmation avant le refus")
	await hit(button(contracts._dialog,"Annuler"))
	check(a._deal(seller.id).status == "proposed","Annuler le refus conserve la proposition")
	game._on_contract_action("ans:999999:1")
	await settle()
	check(game._deal_error != "", "Erreur de l’autorité affichée")
	game._on_contract_action("ans:%d:0" % seller.id)
	game._on_contract_action("ans:%d:1" % buyer.id)
	await settle()
	await hit(market.window.left.find_child("active", true, false))
	check(contracts.tab == "active" and a._deal(buyer.id).status == "active" and a._deal(seller.id).is_empty(), "Acceptation, refus et onglet actifs")
	await hit(button(market.window.foot,"Résilier le contrat"))
	check(is_instance_valid(button(contracts._dialog,"Résilier")), "Confirmation de résiliation")
	await hit(button(contracts._dialog,"Garder"))
	game._on_contract_action("cancel:%d" % buyer.id)
	await settle()
	check(market.window.left.find_child("ended", true, false) != null, "Historique")
	game._go_back()
	game._on_mission_action("daily")
	await settle()
	# EW-069 : le calendrier est une petite fenêtre à côté de son raccourci ; mêmes cases, mêmes états, même remise.
	var dialog: Node = game._popup()
	check(dialog != null and get_viewport().get_visible_rect().encloses(dialog.panel.get_global_rect()), "Calendrier dans l'écran")
	await snap("recompenses")
	check(dialog._model.days.size() == a._rs.daily_days() and dialog._model.days[0].state == 0 and dialog._model.days[2].state == 1 and dialog._model.days[3].state == 2, "Cycle et états")
	await hit(dialog.body.find_child("Day%d" % a._rs.daily_days(), true, false))
	check(dialog.selected == a._rs.daily_days() - 1 and dialog.claim.disabled and dialog.claim.text == "Disponible plus tard", "Dernier jour accessible et verrouillé")
	await hit(dialog.body.find_child("Day3", true, false))
	var before := a.state.cash()
	var gain := a._rs.daily_cash_cents(2,a.state.level())
	await hit(dialog.claim)
	game._on_mission_action("claim")
	await settle()
	check(a.state.cash() == before + gain and dialog.claim.disabled and dialog.claim.text == "Déjà reçu", "Une seule récompense")
	game._go_back()
	await settle()
	game._open_parcel_view(plot, 0)
	var parcel: ParcelView = game._parcel_view
	parcel.focus_line(0)
	parcel._pick_view("sale")
	await settle()
	await hit(button(parcel, "Blé"))
	var sh: ProductSheet = parcel._sheet
	if not sh:
		check(false, "Navigation vers le produit")
		finish()
		return
	bounds(parcel._screen)
	await snap("vente")
	if physical_touch:
		parcel._screen._side_scroll.ensure_control_visible(sh._unit_edit)
		await settle()
		print("EW037 FIELD ", get_viewport().get_final_transform() * sh._unit_edit.get_global_rect().get_center())
		# La recette Android envoie un vrai toucher ADB et vérifie le clavier système.
		var deadline := Time.get_ticks_msec() + 65000
		while DisplayServer.virtual_keyboard_get_height() <= 0 and Time.get_ticks_msec() < deadline:
			await get_tree().process_frame
		check(DisplayServer.virtual_keyboard_get_height() > 0, "Clavier Android")
		await get_tree().create_timer(1.0).timeout
		print("EW037 IME ", DisplayServer.virtual_keyboard_get_height(), " · zone ", parcel._screen._side_scroll.get_global_rect(), " · prix ", sh._unit_edit.get_global_rect())
		var usable := UiTheme.available_rect(parcel._screen.size).grow(3)
		check(usable.encloses(sh._go.get_global_rect()), "Action accessible avec clavier")
		check(parcel._screen._side_scroll.get_global_rect().grow(3).encloses(sh._unit_edit.get_global_rect()), "Champ prix visible avec clavier")
		await snap("clavier")
		print("EW037 KEYBOARD READY")
		await get_tree().create_timer(4.0).timeout
		DisplayServer.virtual_keyboard_hide()
		await get_tree().create_timer(0.5).timeout
	check(sh._unit_edit.virtual_keyboard_type == LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL, "Clavier décimal")
	sh._draft.qty = "0"
	check(not sh.validate().ok, "Quantité invalide")
	sh._draft.qty = "3"
	sh._draft.unit = "0,65"
	sh._update()
	check(sh.validate().ok and sh.validate().unit == 65, "Prix français")
	before = a.state.cash()
	var stock := a.state.stock("wheat")
	await hit(sh._go)
	check(a.state.cash() == before and a.state.stock("wheat") == stock - 3 and a.state.player_listing_count() == 1, "Réservation au succès et paiement différé")
	# EW-069 : la fiche du produit reste ouverte, l'annonce rejoint la liste « En vente » à gauche et s'ouvre au toucher.
	await hit(parcel._screen.left.find_child("Item_l_*", true, false).button)
	check(is_instance_valid(button(parcel._screen, "Retirer l’annonce")), "Suivi de l'annonce")
	await hit(button(parcel._screen.left, "Blé"))
	if not OS.has_feature("mobile"):
		await delayed_responses(parcel)
	# La liste des produits et la fiche sont côte à côte : plus de retour à faire pour en choisir un autre.
	check(is_instance_valid(button(parcel._screen.left, "Blé")) and is_instance_valid(parcel._sheet) and parcel._prod == "wheat", "Liste des produits à côté de la fiche")
	if not OS.has_feature("mobile"):
		await commerce_route()
	if not UiTheme.phone_layout() and DisplayServer.get_name() != "headless":
		game._open_contracts()
		for desktop_size: Vector2i in [Vector2i(1420, 800), Vector2i(960, 540)]:
			get_tree().root.size = desktop_size
			await settle()
			bounds(game._market_panel.window)
	finish()


func commerce_route() -> void:
	game._close_parcel_view()
	a.state.society.level = 30
	a.state.society.cash = 900000000
	var shop := -1
	for site: Dictionary in a.world().parcels:
		if site.family == "commerce" and site.rarity == "H":
			var q := AcquisitionRules.check(a._rs, a.state, site)
			if q.ok:
				shop = site.id
				command("AcquireParcel", {"parcel_id":shop, "rank":a.state.owned_count() + 1, "price_cents":q.price})
				break
	check(shop > 0, "Parcelle de commerce")
	command("BuildBuilding", {"parcel_id":shop, "building_id":"supermarket"})
	# EW-069 : la vente d'un produit se fait dans l'onglet Vendre du marché (même fiche que Stocks et Production).
	StockRules.give(a._rs, a.state, "bread", 300)
	game._open_market("sell")
	await settle()
	var overlay: MarketPanel = game._market_panel
	await hit((overlay.window.left.find_child("Item_bread", true, false) as NightKit.Row).button)
	StockRules.take(a.state, "bread", 300)
	overlay.desk.sheet.refresh(game._product_sale_info(a._rs, a.state, "bread"))
	check(not overlay.desk.sheet.validate().ok, "Stock nul")
	StockRules.give(a._rs, a.state, "bread", 300)
	game._refresh_panels(a.state)
	await settle()
	await hit((overlay.window.left.find_child("Item_bread", true, false) as NightKit.Row).button)
	await hit(button(overlay, "En rayon"))
	var sh := overlay.desk.sheet
	await hit(button(sh, "Max"))
	await hit(button(sh, "Au cours"))
	check(int(sh._draft.qty) == 300 and ProductSheet.parse_cents(sh._draft.unit) == int(sh._info.ref_cents), "Raccourcis stock et cours")
	sh._draft.qty = "100"
	sh._draft.unit = "0,95"
	sh._update()
	check(sh.validate().ok and sh._go.text == "Mettre 100 de pain en rayon", "Commerce éligible et rayon libre")
	var cash := a.state.cash()
	await hit(sh._go)
	check(a.state.stock("bread") == 200 and a.state.cash() == cash, "Mise en rayon et réservation sans crédit immédiat")
	a.advance(1)
	game._refresh_panels(a.state)
	await settle()
	var sales: Array = overlay.desk.sheet._info.sales
	check(not sales.is_empty() and sales[0].sold > 0 and sales[0].left > 0, "Suivi de la vente partielle")
	await hit(overlay.window.left.find_child("Item_s_*", true, false).button)
	check(button(overlay, "Voir le rayon") != null and button(overlay, "Retirer du rayon") != null, "Actions du rayon")
	game._close_market()
	await settle()


func delayed_responses(parcel: ParcelView) -> void:
	var auth := get_node("/root/Authority")
	var stub := DelayedAuthority.new(self, "")
	stub._snapshot = a.snapshot()
	stub._calc = a
	auth.current = stub
	var sheet: ProductSheet = parcel._sheet
	sheet._draft.qty = "2"
	sheet._draft.unit = "0,66"
	sheet._update()
	var before := a.state.cash()
	parcel.publish_pressed.emit("wheat", 2, 66)
	parcel.publish_pressed.emit("wheat", 2, 66)
	check(stub.count == 1 and parcel._sheet._go.disabled, "Publication unique pendant la requête")
	stub.reply.call(CommandResult.rejected("stock_short", "Stock modifié par le serveur"))
	check(parcel._sheet._draft.qty == "2" and parcel._sheet._draft.unit == "0,66" and parcel._sheet._err.text == "Stock modifié par le serveur", "Refus affiché, saisies conservées")
	check(a.state.cash() == before, "Aucun crédit sur refus")
	stub._snapshot.society.last_claim = ""
	game._on_mission_action("daily")
	game._on_mission_action("claim")
	game._on_mission_action("claim")
	check(stub.count == 2 and game._daily_wait, "Récupération unique pendant la requête")
	stub.reply.call(CommandResult.rejected("already_claimed", "Récompense déjà attribuée"))
	check(game._daily_error == "Récompense déjà attribuée" and not game._daily_wait, "Erreur de récupération")
	game._go_back()
	game._open_contracts()
	game._on_contract_action("ans:177:1")
	game._on_contract_action("ans:177:0")
	check(stub.count == 3, "Une seule réponse au même contrat")
	game._go_back()
	stub.reply.call(CommandResult.rejected("unknown_deal"))
	check(game._info_panel == null and not is_instance_valid(game._market_panel), "Une réponse tardive respecte la fermeture")
	auth.current = a
	await settle()


func finish() -> void:
	print("EW037 DONE ", failures)
	get_tree().quit(1 if failures else 0)
