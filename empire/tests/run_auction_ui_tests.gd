extends "res://empire/tests/gameplay_ui_test.gd"

const Fixture = preload("res://empire/tests/auction_fixture.gd")
var f: Fixture
var game: Node
var market: MarketPanel
var width: int
var actor := 2

func _initialize() -> void:
	run.call_deferred()

func _button(prefix: String) -> Button:
	for b: Button in market.find_children("*","Button",true,false):
		if (b.text==prefix or b.accessibility_name==prefix) and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null

func sync() -> void:
	var state := GameState.from_dict(f.host.view(actor))
	var info: Dictionary = game._market_info(state)
	info.auction_data.status = "online"
	info.auction_data.clock = func(): return f.now
	market.refresh(info)

func send(kind: String, data: Dictionary) -> void:
	var res := f.act(actor,kind,data)
	check(res.accepted,kind+" "+str(res.reason))
	sync()
	market.auctions.finished(kind,data,CommandResult.ok() if res.accepted else CommandResult.rejected(res.reason))

func capture(key: String) -> void:
	await settle()
	await snap("%d-%s" % [width,key])

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if DisplayServer.get_name() == "headless" and root.size.x <= 64:
		root.size = Vector2i(844, 390)   # sans écran, la fenêtre fait 64x64 : téléphone en paysage
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
	width = root.size.x
	var mobile := width < 1000
	UiTheme.preview_phone = mobile
	if args.has("--server"):
		await connected(args)
		return
	root.get_node("Authority").online_default = false
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	var local: LocalAuthority = root.get_node("Authority").current
	local.save_path = ""
	local.submit(GameCommand.make("ResetGame"))
	local.submit(GameCommand.make("FoundSociety",{"name":"Atlas","family":"agriculture"}))
	f = Fixture.new(local._rs,game._world)
	var ids := [570]
	for pid in [1,1576,207,358]:
		if game._parcels_by_id.has(pid):
			ids.append(pid)
	for pid in game._parcels_by_id:
		if ids.size() >= 5:
			break
		if not ids.has(pid):
			ids.append(pid)
	f.give(1,570,7,3,3)
	f.give(1,ids[1],4,2,1)
	f.give(1,ids[2],4,1,1)
	f.give(2,ids[3],5,2,2)
	f.give(2,ids[4],2)
	StockRules.set_total(f.rs,f.st(2),"wheat",820)
	f.st(2).society.cash = 2465035
	f.st(2).building_on(ids[4]).lines[0].queue = [{"recipe":0,"left":1,"qty0":1,"made":0}]
	check(f.publish(1,570,845000).accepted,"publication initiale")
	check(f.bid(3,570).accepted,"offre initiale")
	f.now = 8900000
	check(f.publish(1,ids[1],510000).accepted,"seconde publication")
	f.now = 38340000
	check(f.publish(1,ids[2],320000).accepted,"troisième publication")
	f.now = 76417000
	await settle()
	game._open_market()
	market = game._market_panel
	market.auction_requested.disconnect(game._auction_request)
	market.auction_requested.connect(send)
	sync()
	await settle()
	await press(market.window.tab_button("auctions"))
	sync()   # EW-069 : l'onglet se remplit à son ouverture, ici avec les ventes du jeu d'essai
	await settle()
	var pane := market.auctions
	check(pane.active and pane._catalog.is_visible_in_tree(),"onglet Marché → Enchères")
	await capture("liste")
	# EW-069 : liste et fiche côte à côte ; les bâtiments compris et leurs bonus sont écrits dans la fiche.
	await press((market.window.left.find_child("Lot_%s" % f.sale(570).id,true,false) as NightKit.Row).button)
	await capture("offre")
	var field := market.window.side.find_child("Effect_field_wheat",true,false) as Control
	check(field != null and says(market.window.side,"Bâtiments compris"),"bâtiments du lot dans la fiche")
	if field != null:
		var details := ""
		for l: Label in market.window.side.find_children("*","Label",true,false):
			details += l.text
		check(details.contains("+12 %") and details.contains("Cadence +10 %") and not details.contains("+22 %"), "Fonte Boa · niveau et spécialité distincts sur le champ")
		market.window._side_scroll.ensure_control_visible(field)
		await capture("bonus")
	await press(_button("Règles"))
	check(is_instance_valid(pane._dialog) and says(pane._dialog,"24 h réelles"),"règles des enchères")
	await press(pane._dialog.close_button)
	check(not is_instance_valid(pane._dialog),"fermeture des règles")
	var rect := market.window._panel.get_global_rect()
	var view := root.get_visible_rect()
	check(view.grow(2).encloses(rect),"cadre contenu")
	if not mobile:   # EW-069 : la fenêtre s'arrête aux deux barres au lieu de couvrir 80 % de l'écran
		var bars := market.window.bar_limits()
		check(rect.position.y >= bars.x - 1 and rect.end.y <= bars.y + 1 and absf(view.get_center().x-rect.get_center().x)<4,"fenêtre centrée entre les deux barres")
	check(is_instance_valid(pane._amount),"saisie disponible")
	if not is_instance_valid(pane._amount):
		quit(1)
		return
	check(market.window._panel.get_global_rect().encloses(pane._submit.get_global_rect()),"mise visible sans défilement")
	pane._amount.text_changed.emit("8534,501")
	check(pane._submit.disabled and pane._warning.visible,"centime indivisible")
	pane._amount.text = "8534,51"
	pane._amount.text_changed.emit("8534,51")
	f.now += 3000
	await settle()
	check(pane._amount.text=="8534,51","brouillon stable")
	check(pane._total.text == Money.amount(853451), "seule la mise est réservée")
	await press(pane._submit)
	await capture("confirmation")
	await press(_button("Confirmer mon offre"))
	check(f.sale(570).leader==actor,"prise de tête")
	check(f.bid(3,570).accepted,"surenchère")
	sync()
	await settle()
	check(f.st(actor).auction_reserve()==0,"remboursement")
	var second := f.sale(ids[1])
	pane.focus_sale(second.id)
	await settle()
	var draft: String = pane.draft
	await press(pane._submit)
	check(is_instance_valid(pane._dialog),"devis avant modification")
	check(f.bid(3,ids[1]).accepted,"mise concurrente")
	sync()
	await settle()
	check(not is_instance_valid(pane._dialog) and pane.draft==draft and pane._submit.disabled and (pane.message.contains("minimum") or pane.message.contains("montants")),"devis périmé sans relèvement automatique")
	await press(market.window.left.find_child("sell",true,false))
	await press((market.window.left.find_child("Lot_p%d" % ids[3],true,false) as NightKit.Row).button)
	await capture("vente")
	check(pane._q.capacity==1000 and pane._q.used==820,"devis de capacité")
	await press(pane._submit)
	await settle()
	await press(_button("Publier"))
	await settle()
	check(f.st(actor).for_sale(ids[3]),"vente depuis Marché")
	await press(_button("Retirer l’annonce"))
	await press(_button("Retirer"))
	await settle()
	check(not f.st(actor).for_sale(ids[3]),"retrait")
	if mobile:
		for side in [0,1]:
			var hole := Rect2(9 if side==1 else width-33,root.size.y/2-12,24,24)
			var safe_px := UiTheme.cutout_safe_area(Vector2(root.size),Rect2(Vector2.ZERO,Vector2(root.size)),[hole],4)
			UiTheme._preview_holes = [hole]
			UiTheme._preview_safe = Rect2(safe_px.position/Vector2(root.size),safe_px.size/Vector2(root.size))
			await settle()
			await settle()
			check(UiTheme.safe_rect(view.size).grow(3).encloses(market.window._panel.get_global_rect()),"poinçon "+str(side))
			pane._amount.grab_focus()
			UiTheme._preview_safe = Rect2(.065*side,0,.935,.57)
			await settle()
			await settle()
			var safe := UiTheme.safe_rect(view.size)
			check(safe.grow(3).encloses(market.window._panel.get_global_rect()),"zone sûre avec clavier simulé")
			UiTheme._preview_safe = Rect2(0,0,1,1)
			UiTheme._preview_holes = []
			pane._amount.release_focus()
	pane.focus_sale(f.sale(570).id)
	await settle()
	var disconnected: Dictionary = game._market_info(GameState.from_dict(f.host.view(actor)))
	disconnected.auction_data.status = "reconnecting"
	market.refresh(disconnected)
	await settle()
	check(not is_instance_valid(pane._submit),"pas de commande pendant la reconnexion")
	sync()
	await settle()
	check(pane.selected==f.sale(570).id and is_instance_valid(pane._amount),"reprise sur la même vente")
	var notices := NotificationCenter.new()
	var event := {"id":"1-1","version":2,"title":"Première offre","detail":"Parcelle"}
	notices.auction_notice(event)
	notices.mark_menu_read("market")
	notices.auction_notice(event)
	check(notices.items.size()==1 and notices.unread_for_menu("market")==0,"pastille lue et dédupliquée")
	var state := GameState.from_dict(f.host.view(1))
	var plot: Dictionary = game._parcels_by_id[570]
	var info: Dictionary = game._parcel_view_info(state,570)
	check(info.sale_id=="1-1" and state.for_sale(570),"Détails vers la vente")
	check(game._parcel_sheet_rows(f.rs,state,plot).any(func(row):return row[2]=="Aux enchères"),"statut sur la carte")
	check(game._owned_parcels_list(state,f.rs,570).any(func(row):return row.summary.begins_with("Aux enchères")),"statut Parcelles")
	game._refresh_idle(state)
	check(game._notifications.idle_detail(int(state.building_on(570).id))=="","alerte neutralisée")
	var visitor := GameState.from_dict(f.host.view(2))
	check(visitor.world_owners[570].display.sites.size()==3 and visitor.world_owners[570].display.pads.size()==3,"visite publique du lot")
	# Retrouver l’ancien résultat après une nouvelle vente du même terrain.
	check(f.publish(actor,ids[3]).accepted,"nouvelle vente")
	var previous: String = f.sale(ids[3]).id
	f.st(actor).building_on(ids[4]).lines[0].queue.clear()
	f.expire(ids[3])
	check(f.publish(actor,ids[3]).accepted,"remise en vente après expiration")
	sync()
	pane.focus_sale(previous)
	await settle()
	check(pane._sale.id==previous and pane._sale.status=="unsold" and not is_instance_valid(pane._amount),"notification vers la bonne clôture")
	check(MarketPanel.TABS.map(func(entry: Array) -> String: return entry[0])==["buy","sell","auctions","contracts"],"ordre des onglets")
	await press(market.window.tab_button("contracts"))
	check(market.mode=="contracts" and market.contracts.active and not pane.active,"contrats dans la même fenêtre")
	await press(market.window.tab_button("auctions"))
	check(game._market_panel==market and market.mode=="auctions" and pane.active,"retour aux enchères depuis contrats")
	print("EW058 UI ",width," erreurs ",errors)
	quit(1 if errors else 0)

# Appelé par le test Node avec le serveur temporaire et deux clients graphiques.
func connected(args: PackedStringArray) -> void:
	if not args[args.find("--server")+1].begins_with("http://127.0.0.1:") or not args.has("--plot"):
		quit(1)
		return
	var pid := int(args[args.find("--plot")+1])
	var selling := args.has("--publish")
	root.get_node("GameSettings").values.show_tutorial = false
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	while not game.is_ready:
		await process_frame
	await settle()
	var state: GameState = game._state()
	var info: Dictionary = game._parcel_view_info(state,pid)
	check(info.can_auction if selling else info.sale_id != "", "action depuis la parcelle distante")
	var entry: Button
	if selling:
		game._open_parcel_view(pid)
		await settle()
		game._parcel_view.set_section("details")
		await settle()
		for btn: Button in game._parcel_view.find_children("*","Button",true,false):
			if btn.text=="Vendre aux enchères" and btn.is_visible_in_tree():
				entry = btn
	else:
		game._on_parcel_selected(game._parcels_by_id[pid])
		await settle()
		for btn: Button in game._hud.find_children("*","Button",true,false):
			if btn.get_meta("atlas_action","")=="auction" and btn.is_visible_in_tree():
				entry = btn
	await press(entry)
	await settle()
	market = game._market_panel
	if not is_instance_valid(market):
		check(false, "accès depuis Détails ou la carte")
		quit(1)
		return
	var pane := market.auctions
	check(pane.status=="online" and int(pane._sale.get("pid",0))==pid,"bonne parcelle présélectionnée")
	if not is_instance_valid(pane._amount):
		check(false, "saisie en ligne indisponible · " + str(pane._q))
		quit(1)
		return
	if selling:
		pane._amount.text = "500,00"
		pane._amount.text_changed.emit("500,00")
	else:
		check(pane._q.minimum==50000,"mise de départ en ligne")
	await press(pane._submit)
	await press(_button("Publier" if selling else "Confirmer mon offre"))
	while pane.busy:
		await process_frame
	await settle()
	var live: GameState = game._state()
	check(live.sale_on(pid)!="", "vente en ligne · " + pane.message)
	if not selling:
		check(live.auction_reserve()>=50000 and pane._sale.get("lead",false),"séquestre et statut distant · " + pane.message)
	print("EW058 réseau ",width," erreurs ",errors)
	quit(1 if errors else 0)
