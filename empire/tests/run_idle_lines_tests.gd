extends "res://empire/tests/gameplay_ui_test.gd"

var a: LocalAuthority
var game: Node
var rs: Ruleset
var plot_a := 570
var plot_b := 46

func _initialize() -> void:
	run.call_deferred()

func cmd(kind: String, payload: Dictionary) -> CommandResult:
	var result := a.submit(GameCommand.make(kind, payload))
	check(result.accepted, kind + " · " + result.reason_code)
	return result

func buy(pid: int) -> void:
	cmd("AcquireParcel", {"parcel_id":pid, "rank":a.state.owned_count()+1, "price_cents":rs.purchase_price(a._parcels[pid],a.state.owned_count())})

## Lignes à traiter affichées dans la fenêtre Parcelles.
func idle_chips() -> Array:
	return game._panel._box.find_children("*", "Button", true, false).filter(func(n: Node) -> bool: return n.has_meta("idle_line") and not n.is_queued_for_deletion())


func dotted(control: Control) -> bool:
	if not is_instance_valid(control):
		return false
	var dot := control.get_node_or_null("IdleDot") as Panel
	if dot == null or not dot.is_visible_in_tree():
		return false
	check(dot.mouse_filter == Control.MOUSE_FILTER_IGNORE, "pastille transparente aux gestes")
	check(control.get_global_rect().grow(1).encloses(dot.get_global_rect()) and dot.size.x >= 8, "pastille à l’intérieur de sa cible")
	var screen_rect := root.get_final_transform() * dot.get_global_rect()
	check(screen_rect.size.x / UiTheme.pixel_ratio() >= 8.0, "pastille lisible à l’échelle affichée")
	return true


func idle_row(bid: int) -> Dictionary:
	for item: Dictionary in game._notifications.alerts():
		if item.kind == "idle" and item.target.id == bid:
			return item
	return {}


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if args.has("--viewport"):
		var dims := args[args.find("--viewport")+1].split("x")
		root.borderless = true
		root.size = Vector2i(int(dims[0]),int(dims[1]))
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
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
	rs = a._rs
	cmd("ResetGame", {})
	cmd("FoundSociety", {"name":"Recette des parcelles","family":"agriculture"})
	a.state.society.level = 30
	a.state.society.cash = 300000000
	var id := a.state.company_id()
	buy(plot_a)
	a.state.plot_state(plot_a).level = 7
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"field_wheat","slot":0})
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"orchard","slot":1})
	var field := a.state.building_on(plot_a, 0)
	var orchard := a.state.building_on(plot_a, 1)
	cmd("AssignEmployee", {"employee_id":LocalAuthority.STARTER_ID,"building_id":orchard.id})
	cmd("StartProduction", {"parcel_id":plot_a,"building_id":orchard.id,"line":0,"recipe":0,"count":20})
	var center: NotificationCenter = game._notifications
	center.clear_all()
	game._refresh_all()
	await settle()
	var first := idle_row(field.id)
	check(not first.is_empty() and idle_row(orchard.id).is_empty(), "seul le champ sans commande est signalé")
	if first.is_empty():
		quit(1)
		return
	check(first.body.contains("570") and first.body.contains("Ligne 1") and first.title.contains("Champ de blé"), "libellé précis")
	check(center.alert_unread_total() == 1 and game._hud._unread_badge.visible, "cloche")
	var nav: Button = game._hud._nav_buttons["companies"]
	check(dotted(nav), "pastille Parcelles sur la carte")
	await press(nav)
	check(is_instance_valid(game._panel), "ouverture Parcelles")
	if not is_instance_valid(game._panel):
		quit(1)
		return
	await press(game._panel._box.find_child("AttentionFilter", true, false))
	var entries := idle_chips()
	check(entries.size() == 1 and entries[0].accessibility_name.contains("ligne 1") and entries[0].get_meta("idle_line").id == field.id,"Filtre à traiter depuis le monde, sans emplacement vide ou actif")
	await press(game._panel._box.find_child("AllFilter", true, false))
	var row: Node = game._panel.find_child("Plot570", true, false)
	# EW-069 : une ligne libre est un médaillon pointillé « Produire » à la place de la pastille rouge.
	check(row.find_child("Line0_0", true, false).title.text == "Produire" and row.find_child("Line0_0", true, false).button.has_meta("idle_line"), "champ signalé dans Parcelles")
	check(not row.find_child("Line1_0", true, false).button.has_meta("idle_line"), "verger en marche sans signal")
	await press(row.find_child("Line0_0", true, false).button)
	var view: ParcelView = game._parcel_view
	check(is_instance_valid(view) and game._activity_slot == 0, "navigation depuis le bâtiment")
	if not is_instance_valid(view):
		quit(1)
		return
	view.set_section("")
	await settle()
	check(dotted(game._hud._nav_buttons["p:parcels"]), "rappel Parcelles depuis la parcelle")
	check(not dotted(game._hud._nav_buttons["p:stats"]), "aucune pastille globale sur les statistiques locales")
	var buttons := range(3).map(func(i: int) -> Button: return view._town.banner("activity:%d" % i))
	check(dotted(buttons[0]) and not dotted(buttons[1]) and not dotted(buttons[2]), "bâtiment, voisin et terrain vide")
	center.mark_all_read()
	for i in 3:
		game._refresh_panels(a.state)
	check(idle_row(field.id).id == first.id and center.alert_unread_total() == 0 and dotted(buttons[0]), "lu sans rappel ni perte de pastille")
	field.upgrade_to = 2
	field.upgrade_left = 1
	game._refresh_all()
	await settle()
	check(not center.has_idle() and not dotted(buttons[0]) and not dotted(game._hud._nav_buttons["p:parcels"]), "travaux sans fausse alerte")
	orchard.lines.append(field.lines[0].duplicate(true))
	game._refresh_all()
	check(idle_row(orchard.id).is_empty(), "ligne verrouillée ignorée")
	orchard.level = 4
	game._refresh_all()
	await settle()
	var second := idle_row(orchard.id)
	check(not second.is_empty() and second.body.contains("Ligne 2") and not second.body.contains("Ligne 1"), "deuxième ligne libre, première active")
	if second.is_empty():
		quit(1)
		return
	check(dotted(buttons[1]), "verger partiellement actif")
	game._open_notifications()
	await settle()
	var card: Node = game._notif_panel.find_child("Row%d" % second.id, true, false)
	check(card != null, "alerte présente dans la cloche")
	if card != null:
		await press(card.find_child("Open", true, false))
	await settle()
	check(game._parcel_view_id == plot_a and game._activity_slot == 1 and game._parcel_view.selected_line() == 1 and game._parcel_view.section == "production", "accès direct à la ligne 2 du verger")
	check(idle_row(orchard.id).read, "lecture individuelle")
	orchard.lines[0].running = false
	game._refresh_all()
	var both := idle_row(orchard.id)
	check(not both.read and both.target.lines.size() == 2 and center.alerts().size() == 1, "nouvel arrêt regroupé")
	center.mark_all_read()
	orchard.lines[0].running = true
	game._refresh_all()
	check(idle_row(orchard.id).read and idle_row(orchard.id).target.lines.size() == 1, "reprise partielle sans relance")
	if UiTheme.preview_phone:
		game._parcel_view.go_back()
	else:
		# Sur ordinateur, la fenêtre d'activité couvre le menu : la fermer avec sa croix.
		await press(game._parcel_view._screen.close_button)
	await settle()
	await press(game._hud._nav_buttons["p:parcels"])
	await settle()
	await press(game._panel._box.find_child("AttentionFilter", true, false))
	entries = idle_chips()
	check(entries.size() == 1 and entries[0].accessibility_name.contains("ligne 2"),"Parcelles depuis le terrain, ligne restante")
	await snap("a-traiter")
	if not entries.is_empty():
		await press(entries[0])
		check(game._activity_slot == 1 and game._parcel_view.selected_line() == 1, "Filtre vers ligne 2")
	orchard.level = 1
	orchard.lines.pop_back()
	game._close_parcel_view()
	game._refresh_all()
	await settle()
	check(not center.has_idle() and not dotted(game._hud._nav_buttons["companies"]), "disparition du dernier arrêt")
	var saved_acc := int(orchard.lines[0].acc)
	orchard.lines[0].acc = ProductionRules.unit_work(ProductionRules.recipe_at(rs, orchard, 0))
	game._refresh_panels(a.state)
	check(center.idle_detail(orchard.id).contains("Entrepôt plein"), "unité sans place malgré running")
	orchard.lines[0].acc = saved_acc
	game._refresh_all()
	cmd("BuildBuilding", {"parcel_id":plot_a,"building_id":"supermarket","slot":2})
	game._refresh_all()
	var shop := a.state.building_on(plot_a, 2)
	check(center.idle_detail(shop.id).contains("Rayon 1"), "rayon vide")
	var shelf := idle_row(shop.id)
	if not shelf.is_empty():
		game._on_notification_activated(shelf)
		await settle()
		check(game._activity_slot == 2 and game._parcel_view._focus_rack == 0, "accès au rayon")
		game._close_parcel_view()
	StockRules.deposit(a.state, id, "vegetables", 10, plot_a)
	cmd("StartSale", {"building_id":shop.id, "parcel_id":plot_a, "line":0, "product":"vegetables", "qty":10, "unit_cents":a._ref_price("vegetables")})
	game._refresh_all()
	check(not center.has_idle(), "rayon en vente")
	cmd("CancelSale", {"building_id":shop.id, "parcel_id":plot_a, "line":0})
	game._refresh_all()
	check(not idle_row(shop.id).read, "récidive après reprise")
	center.push("works", "Travaux terminés")
	await settle()
	var company: Button = game._hud._nav_buttons["companies"]
	var count := company.get_node("NavBadge") as Label
	var dot := company.get_node("IdleDot") as Panel
	check(count.visible and dot.visible and not count.get_global_rect().intersects(dot.get_global_rect()), "coexistence avec un compteur historique")
	center.mark_all_read()
	check(dotted(company) and not count.visible, "lecture distincte de l’état")
	var roll := EmployeeRules.payroll(rs,a.state)
	a.record_cash(roll.total - 1 - a.state.cash(),"Achat de recette","Test")
	await press(game._hud._nav_buttons.finance)
	var report: FinanceReport = game._panel.report
	check(report._payroll.visible and report._payroll.text.contains("suspendue") and report._payroll.text.contains("0,01"), "paie sous-financée à un centime")
	await snap("prochaine-paie")
	game._close_panel()
	game._on_game_event(GameEvent.make("FirstSaleReceived",{},a.state.tick))
	game._on_notification_activated({"target":{"type":"transactions"}})
	await settle()
	check(game._panel.tab=="transactions","premier encaissement vers Transactions")
	game._close_panel()
	cmd("ResetGame", {})
	game._refresh_all()
	check(not center.has_idle(), "aucune pastille orpheline")
	print("EW-049 ", root.size, " · ", errors, " échec(s)")
	quit(0 if errors == 0 else 1)
