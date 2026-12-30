extends "res://empire/tests/line_team_scenario.gd"

const RecruitReveal := preload("res://empire/ui/recruit_reveal.gd")

class ReportRemote extends RemoteAuthority:
	var reports := []
	func report_player(holding: int, reason: String, message: int = 0) -> Dictionary:
		reports.append([holding,reason,message])
		return {"id":"1"}


## Utiliser un profil APPDATA isolé. Ne jamais charger un compte distant.
func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--capture-dir"):
		output=args[args.find("--capture-dir")+1]
		DirAccess.make_dir_recursive_absolute(output)
	var size := get_window().size
	var format := "%dx%d" % [size.x,size.y]
	UiTheme.preview_phone=size.y<=500
	var auth := get_node("/root/Authority")
	auth.online_default=false
	get_node("/root/GameSettings").values.show_tutorial=false
	game=load("res://main.tscn").instantiate()
	add_child(game)
	while not game.is_ready:
		await get_tree().process_frame
	a=auth.current
	a.save_path=""
	command("ResetGame",{})
	command("FoundSociety",{"name":"Atelier des Rives","family":"agriculture"})
	a.state.society.level=15
	a.state.society.cash=100000000
	for candidate: Dictionary in a.world().parcels:
		if candidate.family=="agriculture" and candidate.rarity=="H":
			var q := AcquisitionRules.check(a._rs,a.state,candidate)
			if q.ok:
				plot=candidate.id
				command("AcquireParcel",{"parcel_id":plot,"price_cents":q.price})
				break
	command("BuildBuilding",{"parcel_id":plot,"building_id":"bakery"})
	var b := a.state.building_on(plot)
	var worker := a.state.employee(LocalAuthority.STARTER_ID)
	command("AssignEmployee",{"employee_id":worker.id,"building_id":b.id,"line":0})
	StockRules.give(a._rs,a.state,"flour",180)
	game._refresh_all()
	await settle()
	game._open_parcel_view(plot)
	var view: ParcelView=game._parcel_view
	view.focus_line(0)
	await settle()
	await open_order(view)
	var dlg: OrderDialog = view._desk.form   # EW-069 : le formulaire vit dans la fenêtre du bâtiment
	if not is_instance_valid(dlg):
		finish()
		return
	dlg._set_qty(120)
	await settle()
	var energy := a.state.energy_pool
	# EW-069 : le détail de la marge est écrit sous l'équipe, sans seconde fenêtre.
	var margin := dlg.find_child("MaterialMargin",true,false) as Label
	check(margin != null and dlg._margin.detail.size()==2 and dlg._detail.get_child(0).get_child_count()>=6,"EW066 détail de marge accessible")
	view._screen._side_scroll.ensure_control_visible(margin)
	await snap("ew066-marge-"+format)
	var entry := {"item":"bakery:bread","category":"production","version":1,
		"value":{"inputs":[{"product":"flour","qty":90}],"qty":120,"hours":4}}
	WorldContent.apply(a._rs,[entry],true)
	await settle()
	await snap("ew066-revision-"+format)
	check(dlg._go.text == "Vérifier les changements" and dlg._revision_note.contains("80") and dlg._revision_note.contains("90") and dlg.parsed_qty() == 120,"EW066 écarts et quantité avant reconnaissance")
	await hit(dlg._go)
	check(b.lines[0].queue.is_empty() and a.state.stock("flour")==180 and a.state.energy_pool==energy,"Préparation périmée sans débit")
	check(is_instance_valid(dlg) and dlg._item().raw.inputs[0].qty==90,"Nouveaux besoins visibles")
	check(not dlg._revision_changed and dlg._revision_note.is_empty() and dlg._go.text.contains("Lancer"),"EW066 acquittement sans double action")
	await snap("ew056-confirmation-"+format)
	dlg._set_qty(121)
	await settle()
	var sim := WorldContent.simulation(a._rs,"bakery:bread",{"units":121,"building_id":b.id},a.tick_milliseconds,a.state)
	check(sim.inputs[0].qty==91 and dlg.validate().mh==sim.duration and OrderDialog.energy_milli(dlg._item(),121)==sim.energy,"Aperçu rigoureusement conforme à la simulation")
	check(not dlg._go.disabled,"Confirmation disponible")
	await snap("ew056-production-"+format)
	await hit(dlg._go)
	check(b.lines[0].queue.size()==1 and int(b.lines[0].queue[0].recipe_revision)==1,"Lancement unique de la nouvelle version")
	check(a.state.stock("flour")==179 and energy-a.state.energy_pool==ProductionRules.ceil_share(sim.cycle,120,1),"Prélèvement de la première unité")
	await snap("ew056-lancement-"+format)
	game._close_parcel_view()
	await settle()
	await day_seven(format)
	game._close_info()
	await settle()
	await report(format)
	print("EW-056 ",format," · ",checks," vérifications · ",failures," échecs")
	get_tree().quit(1 if failures>0 else 0)


func day_seven(format: String) -> void:
	var model := {"rank":"B","name":"Léa Dufour","trait":"economical","family":"extraction","job":"energy","wage":5500,"portrait":2,"pair":0}
	var items := [{"kind":"resource","product":"wheat","qty":10},{"kind":"person","model":model},
		{"kind":"pack","allowed":["D","C","B"],"qty":3},{"kind":"xp","qty":17},{"kind":"full"}]
	var day := {"item":"7","value":{"items":items},"category":"daily","version":1}
	WorldContent.apply(a._rs,[day])
	var date := str(game._reward_date())
	a.state.society.streak=6
	a.state.society.last_checkin=Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string(date+"T00:00:00")-86400)
	command("CheckIn",{"date":date})
	game._refresh_all()
	await settle()
	await hit(game._missions_dock._tab)
	check(game._popup()._model.days[6].summary.contains("Léa Dufour"),"Calendrier personnalisé du jour 7")
	await snap("ew056-calendrier-"+format)
	await hit(game._popup().claim)
	var reward := game._reward_view as RecruitReveal
	check(is_instance_valid(reward) and reward.employees.size()==4 and reward.best_rank=="B","Animation du meilleur rang du lot")
	if is_instance_valid(reward):
		reward.show_results()
		await settle()
		await snap("ew056-cadeau-"+format)
		await hit(reward.primary)
		check(a.state.society.get("unseen_recruits",{}).is_empty(),"Accusé de réception")


func report(format: String) -> void:
	var remote := ReportRemote.new(self,"")
	preload("res://empire/ui/report_dialog.gd").open(self,remote,2,"Atelier de test",123)
	await settle()
	var prompt := get_child(-1).get_child(0) as NightDialog   # EW-069 : boîte commune, le bouton dit ce qui manque
	var send := button(prompt,"Envoyer")
	check(send.disabled,"Signalement vide refusé")
	var field := prompt.find_child("Reason",true,false) as TextEdit
	field.text="Message indésirable"
	field.text_changed.emit()
	await settle()
	await snap("ew056-signalement-"+format)
	await hit(send)
	check(remote.reports==[[2,"Message indésirable",123]],"Signalement lié à un seul message")
	await hit(button(prompt,"Fermer"))
	remote.dispose()
