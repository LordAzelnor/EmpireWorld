extends "res://empire/tests/gameplay_ui_test.gd"
const View := preload("res://empire/ui/ranking_view.gd")
var view: View

class FriendsStub extends RemoteAuthority:
	var rel := {3:"received",4:"friends"}
	var called: Array = []
	func friend_request(data: Variant = null) -> Dictionary:
		if data != null:
			called.append(data)
			match data.action:
				"request": rel[data.peer] = "sent"
				"accept": rel[data.peer] = "friends"
				_: rel.erase(data.peer)
		var values := []
		for peer in rel:
			values.append({"peer":peer,"id":peer+100,"state":rel[peer]})
		return {"relations":values}

func _initialize() -> void:
	run.call_deferred()

func _btn(name: String) -> Button:
	for b: Button in view.find_children("*","Button",true,false):
		if b.text == name and b.is_visible_in_tree() and not b.is_queued_for_deletion():
			return b
	return null

const PublicLand := preload("res://empire/ui/social_parcels.gd")

func demo_land() -> Array:
	var result := []
	for row: Dictionary in [{"id":570,"region":"Amazonie","coords":"2.2° S · 66.2° O","draw":{"level":7,"sites":[["field_wheat",0,5],["orchard",1,4],["supermarket",2,3]],"pads":[["management",0,5],["warehouse",1,4],["logistics",2,2]]}},{"id":5,"region":"Amérique du Nord – Ouest","coords":"48.6° N · 124.4° O","draw":{"level":5,"sites":[["orchard",0,3],["field_wheat",1,2]],"pads":[["management",0,3],["warehouse",1,2],["logistics",2,1]]}},{"id":1,"region":"Amérique du Nord – Ouest","coords":"40.4° N · 122.7° O","draw":{"level":3,"sites":[["iron_mine",0,1]],"pads":[["management",0,1],["warehouse",1,1]]}},{"id":2398,"region":"Russie occidentale","coords":"51.1° N · 60.9° E","draw":{"level":2,"sites":[["corn_field",0,1]],"pads":[["management",0,1]]}},{"id":4738,"region":"Afrique australe","coords":"31.6° S · 22.1° E","draw":{"level":1,"sites":[["cattle",0,1]],"pads":[]}}]:
		var p := ParcelAtlas.historical_plot(int(row.id))
		result.append(PublicLand.describe(root.get_node("DataRegistry").ruleset,p,row.region,row.coords,row.draw))
	return result

func _show(key: String) -> void:
	if not key.begins_with("player:"):
		return
	var id := int(key.substr(7))
	var row: Dictionary = view.rows[id-1]
	view.show_profile({"land":demo_land() if id in [2,4] else [],"id":id,"logo":row.avatar_texture,"title":row.name,"company_name":row.company_name,
		"can_friend":id!=1,"rows":[["Compagnie",row.company_name],["Niveau",str(row.level)],["Entreprises","1"],["Parcelles","5"],["Valeur de l’entreprise","11 491,00 d."],["Chiffre d’affaires","22 461,23 d."],["Fortune","12 062,00 d."]],
		"buttons":[] if id==1 else [["message:"+str(id),"Message"],["contract:"+str(id),"Contrat"]]})

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output = args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	if DisplayServer.get_name()=="headless":
		root.size = Vector2i(1440,810) if args.has("--desktop") else (Vector2i(640,320) if args.has("--tiny") else Vector2i(844,390))
	await settle()
	UiTheme.preview_phone = root.size.y < 520
	var remote := FriendsStub.new(root,"")
	view = View.new()
	root.add_child(view)
	view._remote = remote
	view.action_pressed.connect(_show)
	var rows: Array = []
	for n in range(1,6):
		var player := ["Beubeu","Claudius64","Azelnor","SuperGénie","Azelcorp"][n-1] as String
		rows.append({"id":n,"rank":n,"is_player":n==1,"name":player,"company_name":["The business corp","Verger du Lac","Terres du Sud","Le Fournil","Ferme des Pins"][n-1],"level":9-n,"compact":str(9-n),"metric_label":"Niveau","value_text":"Niv. %d"%(9-n),"avatar_texture":AvatarAtlas.texture(n*7)})
	view.show_ranking(RankingRules.METRICS,"level",rows)
	view._refresh_friends()
	view.update_wallet(314449,0)
	_show("player:2")
	await settle()
	check(_btn("Contrat")!=null and _btn("Message")!=null,"actions du profil")
	check(view.shell.tabs.players.text == "Classement" and view.shell.tabs.friends.text == "Amis","libellés de Social")
	check(view.shell.tabs.friends.get_index() < view.shell.tabs.players.get_index(),"Amis avant Classement")
	var dot := view.shell.tabs.friends.get_node_or_null("IdleDot") as Panel
	check(is_instance_valid(dot) and dot.visible, "pastille Amis")
	var center := NotificationCenter.new()
	var snapshot: Array = (await remote.friend_request()).relations
	center.sync_invites(snapshot,{3:{"username":"Azelnor"}})
	check(center.alert_unread_total()==1 and center.unread_for_menu("ranking")==1,"cloche et Social")
	var notice: Dictionary = center.alerts()[0]
	check(notice.target.peer == 3 and notice.body.contains("Azelnor"),"expéditeur")
	center.mark_all_read()
	center.sync_invites(snapshot,{})
	check(center.alerts().size()==1 and center.alert_unread_total()==0 and center.unread_for_menu("ranking")==0,"pas de doublon après lecture")
	center.set_messages([{"peer":3,"unread":1,"username":"Azelnor","body":"Bonjour"}])
	center.sync_invites([], {})
	check(center.alerts().is_empty() and center.unread_for_menu("ranking") == 1, "annulation distante sans effacer le message privé")
	center.sync_invites(snapshot, {})
	center.mark_all_read()
	check(center.unread_for_menu("ranking") == 1 and center.alert_unread_total() == 0, "lecture des alertes indépendante des messages")
	await snap("Classement")
	var model := GameState.new()
	model.owners[570] = 1
	model.buildings.append({"id":99,"type":"orchard","parcel_id":570,"level":2,"slot":0,"lines":[{"secret":123}]})
	var plot := GameState.Land.fresh()
	plot.services.warehouse = {"level":0,"slot":1,"upgrade_to":1,"upgrade_left":3}
	plot.services.management = {"level":2,"slot":0,"upgrade_to":3,"upgrade_left":2}
	model.parcel_development["570"] = plot
	var display: Dictionary = model.public_plots()[570]
	check(display == {"level":1,"sites":[["orchard",0,2]],"pads":[["management",0,2]]}, "niveaux terminés uniquement, aucun chantier ni production")
	await press(_btn("Parcelles"))
	check(view._parcel_id == 570 and not view._visit,"liste des propriétés")
	await snap("Parcelles")
	await press(view.find_child("Parcel_5",true,false))
	check(view._parcel_id==5,"sélection d’une autre parcelle")
	await press(view.find_child("Parcel_570",true,false))
	await press(_btn("Visiter la parcelle"))
	check(view._visit and _btn("Améliorer")==null and _btn("Production")==null,"visite sans gestion")
	var terrain := view.find_children("*","ParcelScene",true,false)
	check(not terrain.is_empty() and terrain[0].size.x>0 and terrain[0].size.y>0, "terrain visible")
	await snap("Visite")
	await press(_btn("Parcelles"))
	await press(_btn("Profil"))
	check(view._origin==2 and _btn("Message")!=null,"retour au bon profil")
	await press(_btn("Ajouter en ami"))
	check(remote.called.size()==1 and remote.called[0].peer==2,"destinataire")
	await press(view.shell.tabs.friends)
	check(view.players.has(4) and not view.players.has(1),"amis uniquement")
	await snap("Amis")
	await press(_btn("Parcelles"))
	await press(_btn("Visiter la parcelle"))
	check(view.leave_land() and view.leave_land() and view._social=="friends" and view._origin==4,"retour profil d’un ami")
	await settle()
	await press(_btn("Envoyées"))
	await press(_btn("Annuler la demande"))
	check(not remote.rel.has(2),"annulation")
	await press(_btn("Reçues"))
	view.open_received(int(notice.target.peer))
	await settle()
	check(view._bucket == "received" and view._origin == 3,"destination de la notification")
	await snap("Recues")
	await press(_btn("Accepter"))
	check(view.players.has(3) and view._bucket=="friends","acceptation")
	center.sync_invites((await remote.friend_request()).relations,{})
	check(center.alerts().is_empty() and not dot.visible,"disparition après acceptation")
	await press(view.right.find_child("Friend_confirm",true,false))
	await press(_btn("Garder"))
	check(remote.rel.get(3) == "friends", "Garder préserve le lien")
	await press(view.right.find_child("Friend_confirm",true,false))
	await press(_btn("Retirer"))
	check(not remote.rel.has(3),"suppression confirmée")
	remote.rel[3] = "received"
	view._refresh_friends()
	await settle()
	await press(_btn("Reçues"))
	await press(_btn("Refuser"))
	check(not remote.rel.has(3) and view.players.is_empty(), "refus et liste vide")
	await press(view.shell.tabs.players)
	await press(view.players[1])
	check(_btn("Ajouter en ami")==null,"pas d’auto-invitation")
	check((root.get_final_transform()*view.shell.frame.get_global_rect()).size.x<=root.size.x+1,"largeur")
	await _check_small_layout()
	view.queue_free()
	remote.dispose()
	await settle()
	print("EW-053 ",root.size," · ",errors," échec(s)")
	quit(0 if errors==0 else 1)

func _check_small_layout() -> void:
	var player: Dictionary = view.rows[1]
	player.name = "ManufacturesDuNordOuest"
	player.company_name = "Coopérative agricole de la Côte d’Azur"
	player.compact = "98,76 Md"
	view.update_wallet(987654321, 7654321)
	_show("player:2")
	await settle()
	var size := Vector2(root.size)
	var unit := view.shell.size / size
	for side in [0, 1]:
		var hole := Rect2(side * (size.x - 39), size.y / 2 - 15, 39, 30)
		var safe := UiTheme.cutout_safe_area(size, Rect2(Vector2.ZERO,size), [hole], 4)
		var bounds := View.W.frame_rect(size, safe, Vector2.ONE, view.shell.phone)
		view.shell._target = Rect2(bounds.position * unit, bounds.size * unit)
		view.shell._fit_frame()
		await settle()
		var frame := root.get_final_transform() * view.shell.frame.get_global_rect()
		check(safe.grow(1).encloses(frame), "cadre dans la zone sûre")
		check(not view.shell._switch_box.get_global_rect().intersects(view.shell._wallet.get_global_rect()), "grands soldes et onglets séparés")
		for title in ["Ajouter en ami", "Parcelles", "Message", "Contrat"]:
			var b := _btn(title)
			check(b != null and view.right.get_global_rect().grow(1).encloses(b.get_global_rect()), "action accessible avec un nom long · " + title)
		check(view.players[2].tooltip_text.contains(player.name), "pseudo complet conservé")
	await press(_btn("Parcelles"))
	if UiTheme.preview_phone and DisplayServer.get_name() != "headless":
		await _swipe_list()
		check(view.scroll.scroll_vertical > 0 and view._parcel_id == 570, "défilement tactile sans changement de parcelle")
		view._refresh_friends()
		await settle()
		check(view.scroll.scroll_vertical > 0, "la mise à jour conserve le défilement de la liste")
	await press(_btn("Visiter la parcelle"))
	check(view._visit and _btn("Parcelles") != null, "visite accessible avec un poinçon")
	if UiTheme.preview_phone:
		view.scroll.scroll_vertical = 1000
		await settle()
		view._refresh_friends()
		await settle()
		check(view.scroll.scroll_vertical > 0, "la mise à jour conserve le défilement des bâtiments")
		await press(_btn("Parcelles"))
		if DisplayServer.get_name() != "headless":
			check(view.scroll.scroll_vertical > 0, "retour à la position de la liste")
	var active := ParcelAtlas.historical_plot(570)
	var legacy := PublicLand.describe(root.get_node("DataRegistry").ruleset,active,"Amazonie","",{})
	check(legacy.level == 0 and legacy.buildings.is_empty(), "ancien serveur sans données visuelles")


func _swipe_list() -> void:
	var area := root.get_final_transform() * view.scroll.get_global_rect()
	var start := area.position + area.size * Vector2(0.5, 0.8)
	var end := area.position + area.size * Vector2(0.5, 0.2)
	var touch := InputEventScreenTouch.new()
	touch.position = start
	touch.pressed = true
	Input.parse_input_event(touch)
	await process_frame
	for i in range(1, 13):
		var drag := InputEventScreenDrag.new()
		drag.position = start.lerp(end, i / 12.0)
		drag.relative = (end - start) / 12.0
		drag.screen_relative = drag.relative
		Input.parse_input_event(drag)
		await process_frame
	var release := InputEventScreenTouch.new()
	release.position = end
	Input.parse_input_event(release)
	await settle()
