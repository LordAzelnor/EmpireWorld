extends SceneTree
## Capture d'écran de la scène principale (nécessite un rendu, pas --headless).
##   godot --path . --rendering-method gl_compatibility --script res://tools/screenshot.gd -- --out cap.png
##        [--scale F] [--select PID] [--back] [--open N] [--focus N] [--zoom 3] [--click] [--reset] [--found Nom:famille] [--buy id,id] [--build id:bâtiment,…] [--advance heures] [--sell produit] [--panel] [--train] [--tuto welcome|N] [--energy] [--order pid:ligne:recette:qté[:remplace]] [--search texte [--search-modal groupe]]

func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out: String = "capture.png"
	var i: int = args.find("--out")
	if i >= 0 and i + 1 < args.size():
		out = args[i + 1]
	var zi: int = args.find("--size")
	if zi >= 0:
		var wh: PackedStringArray = args[zi + 1].split("x")
		root.size = Vector2i(int(wh[0]), int(wh[1]))
	else:
		root.size = Vector2i(1280, 720)
	# X11 applique la taille initiale après _initialize ; attendre avant de construire le HUD.
	var target := Vector2i(int(args[zi+1].get_slice("x", 0)), int(args[zi+1].get_slice("x", 1))) if zi >= 0 else Vector2i(1280,720)
	await process_frame
	root.size = target
	await process_frame
	var sc: int = args.find("--scale")
	if sc >= 0:
		await process_frame
		root.get_node("GameSettings").values["ui_scale"] = float(args[sc + 1])
	root.get_node("Authority").set("online_default", false)   # ces outils jouent en solo (le jeu, lui, démarre en ligne)
	UiTheme.preview_phone = args.has("--phone")   # --phone : mise en page téléphone (aperçu sur PC)
	var scene: Node = load("res://main.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	var waited: int = 0
	while not bool(scene.get("is_ready")) and waited < 900:
		await process_frame
		waited += 1
	var authority: Node = root.get_node("Authority")
	if args.has("--notuto"):
		root.get_node("GameSettings").set_value("show_tutorial", false)
	if args.has("--reset") or args.has("--found"):
		authority.submit(GameCommand.make("ResetGame"))
	var fi: int = args.find("--found")
	if fi >= 0:
		var parts: PackedStringArray = args[fi + 1].split(":")
		authority.submit(GameCommand.make("FoundSociety", {"name": parts[0], "family": parts[1]}))
	var bi: int = args.find("--buy")
	if bi >= 0:
		for pid in args[bi + 1].split(","):
			authority.submit(GameCommand.make("AcquireParcel", {"parcel_id": int(pid), "price_cents": authority.current._rs.purchase_price(authority.current._parcels[int(pid)], authority.current.state.owned_count())}))
	var ui: int = args.find("--build")
	if ui >= 0:
		for spec in args[ui + 1].split(","):
			var bp: PackedStringArray = spec.split(":")
			authority.submit(GameCommand.make("BuildBuilding", {"parcel_id": int(bp[0]), "building_id": bp[1]}))
	var pl: int = args.find("--plevel")
	if pl >= 0:
		authority.current.state.society["level"] = int(args[pl + 1])
		authority.current.state.society["cash"] = 900000000
	var au: int = args.find("--auto")
	if au >= 0:
		var ap2: PackedStringArray = args[au + 1].split(":")
		var wd: Dictionary = scene.get("_world")
		for p in wd["parcels"]:
			if ["E", "F", "G", "H"].has(str(p["rarity"])) and str(p["family"]) == ap2[0] and str(p["family2"]) == "":
				authority.submit(GameCommand.make("AcquireParcel", {"parcel_id": int(p["id"]), "price_cents": authority.current._rs.purchase_price(p, authority.current.state.owned_count())}))
				authority.submit(GameCommand.make("BuildBuilding", {"parcel_id": int(p["id"]), "building_id": ap2[1]}))
				var bid: int = int(authority.current.state.building_on(int(p["id"]))["id"])
				authority.submit(GameCommand.make("AssignEmployee", {"employee_id": 1000000, "building_id": bid}))
				print("AUTO parcel ", p["id"], " index ", int(p["id"]) - 1)
				if args.has("--auto-view"):
					authority.current.state.building_on(int(p["id"]))["level"] = int(args[args.find("--auto-view") + 1])
					var wl: int = root.get_node("DataRegistry").ruleset.building_lines(int(args[args.find("--auto-view") + 1]))
					var bl2: Dictionary = authority.current.state.building_on(int(p["id"]))
					while (bl2["lines"] as Array).size() < wl:
						(bl2["lines"] as Array).append({"queue": [], "acc": 0, "running": false})
					scene.call("_open_parcel_view", int(p["id"]))
					await process_frame
					await process_frame
				break
	var hqi: int = args.find("--hq")
	if hqi >= 0:
		for spec2 in args[hqi + 1].split(","):
			var hp: PackedStringArray = spec2.split(":")
			var eid2: int = int(authority.current.state.owners.get(int(hp[1]), -1))
			print("HQ ", spec2, " -> ", authority.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid2, "kind": hp[0], "parcel_id": int(hp[1]), "slot": int(hp[2])})).reason_code)
	var ai: int = args.find("--advance")
	if ai >= 0:
		authority.current.advance(int(args[ai + 1]))
	var lvl: int = args.find("--level")
	if lvl >= 0:
		authority.current.state.building_on(5)["level"] = int(args[lvl + 1])
		var bl: Dictionary = authority.current.state.building_on(5)
		var want: int = root.get_node("DataRegistry").ruleset.building_lines(int(args[lvl + 1]))
		while (bl["lines"] as Array).size() < want:
			(bl["lines"] as Array).append({"queue": [], "acc": 0, "running": false})
		var ql: int = args.find("--queue")
		if ql >= 0:
			authority.submit(GameCommand.make("StartProduction", {"parcel_id": 5, "line": 0, "recipe": 1, "count": 3}))
	if args.has("--upgrade"):
		authority.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": 5}))
	var staff := args.find("--assign-starter")
	if staff >= 0:
		var b: Dictionary = authority.current.state.building_on(int(args[staff + 1]))
		if not b.is_empty():
			authority.submit(GameCommand.make("AssignEmployee", {"employee_id": LocalAuthority.STARTER_ID, "building_id": b.id}))
	var ord: int = args.find("--order")   # --order pid:ligne:recette:quantité[:remplace] : commande en quantité (remplace = retire d'abord l'ordre en cours)
	if ord >= 0:
		var op: PackedStringArray = args[ord + 1].split(":")
		if op.size() > 4:
			authority.submit(GameCommand.make("RemoveOrder", {"parcel_id": int(op[0]), "line": int(op[1]), "index": 0}))
		authority.submit(GameCommand.make("StartProduction", {"parcel_id": int(op[0]), "line": int(op[1]), "recipe": int(op[2]), "count": int(op[3])}))
	var adv2: int = args.find("--advance-after")   # heures de jeu écoulées APRÈS --order (barres d'avancement visibles)
	if adv2 >= 0:
		authority.current.advance(int(args[adv2 + 1]))
	var stk0: int = args.find("--stock0")
	if stk0 >= 0:
		for spec0 in args[stk0 + 1].split(","):
			var sp0: PackedStringArray = spec0.split(":")
			StockRules.give(authority.current._rs, authority.current.state, sp0[0], int(sp0[1]))
	var lst: int = args.find("--list")
	if lst >= 0:
		var lp: PackedStringArray = args[lst + 1].split(":")
		var ref: int = MarketRules.price_cents(root.get_node("DataRegistry").ruleset, authority.current.state, 2026, lp[0])
		authority.submit(GameCommand.make("ListProduct", {"product": lp[0], "qty": int(lp[1]), "unit_cents": ref * int(lp[2]) / 100}))
	var sell: int = args.find("--sell")
	if sell >= 0:
		authority.submit(GameCommand.make("SellProduct", {"product": args[sell + 1]}))
	await process_frame
	await process_frame
	if args.has("--panel"):
		scene.call("_open_panel")
		await process_frame
		await process_frame
	var hi: int = args.find("--hire")
	if hi >= 0:
		var emp_n: int = int(args[hi + 1])
		for l in authority.current.state.listings:
			if str((l as Dictionary)["kind"]) == "employee" and emp_n <= 0:
				authority.submit(GameCommand.make("BuyListing", {"listing_id": int((l as Dictionary)["id"])}))
				break
			elif str((l as Dictionary)["kind"]) == "employee":
				emp_n -= 1
	var asg: int = args.find("--assign")
	if asg >= 0:
		var ap: PackedStringArray = args[asg + 1].split(":")
		authority.submit(GameCommand.make("AssignEmployee", {"employee_id": int(ap[0]), "building_id": int(ap[1])}))
	var af: int = args.find("--assign-first")
	if af >= 0 and not authority.current.state.employees.is_empty():
		authority.submit(GameCommand.make("AssignEmployee", {"employee_id": int((authority.current.state.employees[0] as Dictionary)["id"]), "building_id": int(args[af + 1])}))
	if args.has("--ranking"):
		scene.call("_open_ranking", "level")
		await process_frame
	if args.has("--notif-demo"):   # --notif-demo [panel] : quelques notifications fictives (pastilles du HUD) ; « panel » ouvre aussi la liste
		var nc: NotificationCenter = scene.get("_notifications")
		nc.push("event", "Niveau 4 atteint", "Ta société progresse.")
		nc.push("contract", "Livraison de contrat", "40 Blé livrés · 128 €", {"type": "menu", "id": "market"})
		nc.push("sale", "Vente terminée", "312 € encaissés", {"type": "menu", "id": "market"})
		nc.push("training", "Formation terminée", "Un employé a fini sa formation.", {"type": "menu", "id": "employees"})
		nc.push("works", "Travaux terminés", "Champ de blé · niveau 2", {})
		nc.push("production", "Production terminée", "Champ de blé · 12 × Blé", {})
		nc.set_messages([{"peer": 7, "username": "Anna", "body": "Salut, tu vends du blé ?", "unread": 2}])
		for it: Dictionary in nc.items:
			if str(it["kind"]) in ["contract", "event"]:
				it["read"] = true
		nc.changed.emit()
		var demo_mode: String = args[args.find("--notif-demo") + 1]
		if demo_mode == "empty":   # seuls les messages privés : la liste de la cloche reste vide
			for k in range(nc.items.size() - 1, -1, -1):
				if str((nc.items[k] as Dictionary)["kind"]) != "message":
					nc.items.remove_at(k)
			nc.changed.emit()
		else:   # les trois plus anciennes passent à la veille (groupes par jour)
			var older := 0
			for m in range(nc.items.size() - 1, -1, -1):
				if str((nc.items[m] as Dictionary)["kind"]) != "message" and older < 3:
					(nc.items[m] as Dictionary)["time"] = float((nc.items[m] as Dictionary)["time"]) - 86400.0 - 600.0 * older
					older += 1
			nc.changed.emit()
		if demo_mode in ["panel", "empty", "unread"]:
			scene.call("_open_notifications")
			if demo_mode == "unread":
				await process_frame
				(scene.get("_notif_panel") as NotificationsPanel).call("_choose", true)
		await process_frame
	if args.has("--legend"):
		scene.get("_hud").call("toggle_legend")
		await process_frame
	var stk: int = args.find("--stock")
	if stk >= 0:
		for spec in args[stk + 1].split(","):
			var sp: PackedStringArray = spec.split(":")
			StockRules.give(authority.current._rs, authority.current.state, sp[0], int(sp[1]))
	var sl: int = args.find("--sale")
	if sl >= 0:
		var sa: PackedStringArray = args[sl + 1].split(":")
		for b in authority.current.state.buildings:
			if root.get_node("DataRegistry").ruleset.is_sales(root.get_node("DataRegistry").ruleset.building(str(b["type"]))):
				authority.submit(GameCommand.make("StartSale", {"parcel_id": int(b["parcel_id"]), "line": int(sa[3]) if sa.size() > 3 else 0, "product": sa[0], "qty": int(sa[1]), "unit_cents": int(sa[2])}))
	if args.has("--sales-view"):
		for b in authority.current.state.buildings:
			if root.get_node("DataRegistry").ruleset.is_sales(root.get_node("DataRegistry").ruleset.building(str(b["type"]))):
				scene.call("_open_parcel_view", int(b["parcel_id"]))
				await process_frame
				await process_frame
	var dl: int = args.find("--deal")
	if dl >= 0:
		var dp: PackedStringArray = args[dl + 1].split(":")
		print("DEAL ", authority.submit(GameCommand.make("ProposeDeal", {"role": dp[0], "product": dp[1], "qty": int(dp[2]), "unit_cents": int(dp[3]), "partner": "Maison Lambert"})).reason_code)
	if args.has("--contracts"):
		scene.call("_open_contracts")
		await process_frame
		await process_frame
	if args.has("--missions"):
		scene.call("_open_missions")
		await process_frame
		await process_frame
	if args.has("--profile"):
		scene.call("_open_profile")
		await process_frame
	var sti: int = args.find("--settings")   # --settings [compte|confirm] : fenêtre Paramètres (onglet Compte, ou confirmation « Nouvelle partie »)
	if sti >= 0:
		scene.call("_open_settings")
		await process_frame
		await process_frame
		var which: String = args[sti + 1] if sti + 1 < args.size() and not args[sti + 1].begins_with("--") else ""
		if which in ["compte", "confirm"]:
			(scene.get("_info_panel") as SettingsPanel).select_page("account")
		if which == "confirm":
			(scene.get("_info_panel") as SettingsPanel).call("_open_confirmation")
		await process_frame
		await process_frame
	var shi: int = args.find("--shop")   # --shop [onglet] : ouvre la boutique premium (Packs, Employés, Ducats, Skins ou Jetons)
	if shi >= 0:
		scene.call("_open_shop")
		await process_frame
		if shi + 1 < args.size() and not args[shi + 1].begins_with("--"):
			scene._info_panel.call("_show_tab", args[shi + 1])
		await process_frame
		await process_frame
	if args.has("--employees"):
		scene.call("_open_employees")
		await process_frame
		await process_frame
	var pv: int = args.find("--parcel-view")
	if pv >= 0:
		scene.call("_open_parcel_view", int(args[pv + 1]))
		await process_frame
		await process_frame
		var sec: int = args.find("--section")
		if sec >= 0:
			scene.call("_on_nav_pressed", "p:" + args[sec + 1])
			await process_frame
			await process_frame
	var idn: int = args.find("--identity")   # --identity pseudo[:avatar] : pseudo du HUD, avec l'avatar n° 1 à 100 si « :n »
	if idn >= 0:
		var ip: PackedStringArray = args[idn + 1].split(":")
		await process_frame
		if ip.size() > 1:
			authority.submit(GameCommand.make("SetAvatar", {"avatar": int(ip[1])}))
		scene.get("_hud").call("set_identity", ip[0], int(ip[1]) if ip.size() > 1 else 0)
		await process_frame
	if args.has("--profile") or args.has("--avatar-picker"):   # ouvre l'onglet profil, et en plus le sélecteur d'avatar
		scene.call("_open_profile")
		await process_frame
		if args.has("--avatar-picker"):
			scene.call("_open_avatar_picker")
			await process_frame
	var cd: int = args.find("--chat-demo")   # --chat-demo general|private|thread : tchat avec des messages et des profils fictifs (hors ligne)
	if cd >= 0:
		await _chat_demo(scene, args[cd + 1])
	var pvs: int = args.find("--pvset")
	var scroll_to: int = -1
	if pvs >= 0 and scene.get("_parcel_view") != null:
		for kv in args[pvs + 1].split(";"):
			var pair: PackedStringArray = kv.split("=")
			var val: Variant = pair[1]
			if pair[0] == "qty_text":
				val = str(pair[1])
			elif pair[1] == "true" or pair[1] == "false":
				val = pair[1] == "true"
			elif pair[1].is_valid_int():
				val = int(pair[1])
			if pair[0].begins_with("draft_"):
				(scene.get("_parcel_view").call("_sale_draft", str(scene.get("_parcel_view").get("_prod"))) as Dictionary)[pair[0].substr(6)] = val
			elif pair[0] == "flow_prod":
				(scene.get("_parcel_view").get("_flow_sel") as Dictionary)["prod"] = str(val)
			elif pair[0] == "lock":
				scene.get("_parcel_view").set("_lock", {"parcel_id": int(scene.get("_parcel_view_id")), "line": int(val)})
			elif pair[0] == "scroll":
				scroll_to = int(val)
			else:
				scene.get("_parcel_view").set("_" + pair[0], val)
		scene.get("_parcel_view").call("_render")
		await process_frame
		await process_frame
		if scroll_to >= 0:   # après la mise en page, sinon le conteneur n'a pas encore de hauteur à défiler
			scene.get("_parcel_view").get("_scroll").set("scroll_vertical", scroll_to)
			await process_frame
			await process_frame
	var hv: int = args.find("--hq-view")
	if hv >= 0:
		scene.get("_parcel_view").call("_on_spot", "hq:" + args[hv + 1])
		await process_frame
		await process_frame
	var sel: int = args.find("--select")
	if sel >= 0:
		var pd: Dictionary = scene.get("_parcels_by_id")[int(args[sel + 1])]
		scene.call("_on_parcel_selected", pd)
		await process_frame
	var dlg_i: int = args.find("--dialog")   # --dialog [quantité] : appuie sur « Démarrer » (production ou vente) de la vue parcelle
	if dlg_i >= 0:
		var starter: Button = _find_tut(scene, "add_order")
		if starter != null:
			starter.pressed.emit()
			await process_frame
			await process_frame
			var od: Node = _find_dialog(root)
			if od != null and dlg_i + 1 < args.size() and args[dlg_i + 1].is_valid_int():
				var qe: LineEdit = _find_tut(od, "order_qty") as LineEdit
				if qe != null:
					qe.text = args[dlg_i + 1]
					qe.text_changed.emit(qe.text)
					await process_frame
					await process_frame
	if args.has("--back"):
		scene.call("_on_nav_pressed", "p:back")
		await process_frame
		await process_frame
	if args.has("--market"):
		scene.call("_open_market")
		if args.has("--emp-tab"):
			scene.get("_market_panel").call("set_tab", "employees")
		var flt: int = args.find("--filter")
		if flt >= 0:
			scene.get("_market_panel").set("filter", args[flt + 1])
			scene.get("_market_panel").call("_render")
		await process_frame
		await process_frame
	var ovl: int = args.find("--overlay")
	if ovl >= 0:
		scene.call("_open_sale_overlay", args[ovl + 1])
		await process_frame
		await process_frame
	if args.has("--price"):
		scene.call("_ask_price_product", "wheat")
		await process_frame
		await process_frame
	if args.has("--tuto"):
		# --tuto welcome | <n° d'étape à partir de 1> : active le tutoriel (écran de bienvenue ou étape donnée)
		var tv: String = args[args.find("--tuto") + 1]
		root.get_node("GameSettings").set_value("show_tutorial", true)
		root.get_node("GameSettings").set_value("tutorial_step", 0 if tv == "welcome" else int(tv) - 1)
		if tv == "welcome":
			scene.call("_tut_offer", scene.call("_state"))
		else:
			scene.set("_tut_welcome", false)
			(scene.get("_guide") as TutorialGuide).close_welcome()
		scene.call("_refresh_tutorial", scene.call("_state"))
		for k in 12:
			await process_frame
	if args.has("--train"):
		scene.call("_open_employees")
		await process_frame
		await process_frame
		var tp: Control = scene.get("_emp_panel")
		tp.call("show_training", scene.call("_training_info", scene.call("_state"), 1000000))
		await process_frame
		await process_frame
	if args.has("--energy"):
		scene.call("_show_energy_detail")
		await process_frame
		await process_frame
	var sq: int = args.find("--search")
	if sq >= 0:
		var sb: Node = scene.get("_search")
		sb.call("field").grab_focus()
		sb.call("set_text", args[sq + 1])
		sb.call("run_now")
		await process_frame
		await process_frame
		var smi: int = args.find("--search-modal")
		if smi >= 0:
			sb.call("open_modal", args[smi + 1])
			await process_frame
			await process_frame
	var view: WorldMapView = _find_view(scene)
	var z: int = args.find("--zoom")
	if view != null and z >= 0:
		for k in int(args[z + 1]):
			view.zoom_by(1.5, view.size / 2.0)
	var o: int = args.find("--open")
	if view != null and o >= 0:
		view.open_region(int(args[o + 1]), false)
	var f: int = args.find("--focus")   # --focus index[:zoom]
	if view != null and f >= 0:
		var fz: PackedStringArray = args[f + 1].split(":")
		if fz.size() > 1:
			view.focus_parcel(int(fz[0]), float(fz[1]))
		else:
			view.focus_parcel(int(fz[0]))
	if view != null and args.has("--autozoom"):
		view.zoom_by(3.0)
		for k in 4:
			await process_frame
	if view != null and args.has("--click"):
		view.get_viewport().push_input(_click(view.global_position + view.size / 2.0))
		view.get_viewport().push_input(_click(view.global_position + view.size / 2.0, false))
	var pf: int = args.find("--filter")   # --filter "state=locked,auction;family=commerce;rarity=G,H[;open=type]" : éléments masqués du filtre de parcelles
	if pf >= 0:
		var filt: ParcelFilter = scene.get("_hud").parcel_filter()
		var hide_spec: Dictionary = {}
		var open_tab: String = ""
		for part in args[pf + 1].split(";"):
			var kv: PackedStringArray = part.split("=")
			if kv.size() < 2:
				continue
			if kv[0] == "open":
				open_tab = kv[1]
			else:
				hide_spec[kv[0]] = Array(kv[1].split(","))
		filt.set_hidden(hide_spec)
		if open_tab != "":
			filt.open_tab(open_tab)
			filt.toggle()
		await process_frame
	for k in 5:
		await process_frame
	var img: Image = root.get_texture().get_image()
	img.save_png(out)
	print("Capture : ", out, " ", img.get_size())
	quit(0)


func _click(pos: Vector2, pressed: bool = true) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = pos
	e.global_position = pos
	return e


func _find_view(n: Node) -> WorldMapView:
	if n is WorldMapView:
		return n
	for c in n.get_children():
		var r: WorldMapView = _find_view(c)
		if r != null:
			return r
	return null


func _find_tut(n: Node, tag: String) -> Control:
	if n is Control and n.has_meta("tut") and str(n.get_meta("tut")) == tag and (n as Control).is_visible_in_tree():
		return n as Control
	for c in n.get_children():
		var r: Control = _find_tut(c, tag)
		if r != null:
			return r
	return null


func _find_dialog(n: Node) -> Node:
	if n is OrderDialog:
		return n
	for c in n.get_children():
		var r: Node = _find_dialog(c)
		if r != null:
			return r
	return null


## Tiroir du tchat rempli de données fictives (aucun serveur) pour les captures.
func _chat_demo(scene: Node, page: String) -> void:
	var rem := RemoteAuthority.new(scene, "http://127.0.0.1:1")
	rem.username = "Benoit"
	rem.holding_id = 1
	rem.account = {"avatar": 12}
	rem.profiles = {1: {"avatar": 12, "username": "Benoit"}, 2: {"avatar": 37, "username": "Éloïse"}, 3: {"avatar": 64, "username": "Marc"}, 4: {"avatar": 0, "username": "Zoé"}}
	var dock := ChatDock.new()
	var layer := CanvasLayer.new()
	layer.layer = 40
	scene.add_child(layer)
	layer.add_child(dock)
	dock.setup(rem)
	await process_frame
	dock._toggle(true)
	await create_timer(0.3).timeout
	var now_ms: float = Time.get_unix_time_from_system() * 1000.0
	var msgs: Array = []
	var talk: Array = [[2, "Éloïse", "Salut tout le monde, qui veut échanger du blé contre du bois ?"], [3, "Marc", "Moi ! J'ai 200 planches en stock."], [1, "Benoit", "Je te prends ça, on se met d'accord sur le prix en privé ?"], [4, "Zoé", "@Benoit bienvenue dans le monde, bonne chance !"]]
	for i in talk.size():
		msgs.append({"id": i + 1, "author_id": talk[i][0], "recipient_id": null, "author_username": talk[i][1], "author_name": talk[i][1], "body": talk[i][2], "time_ms": now_ms - (talk.size() - i) * 90000.0, "read_at": null, "is_own": talk[i][0] == 1})
	dock._global._merge(msgs, false)
	dock._global._notice.hide()
	dock._threads = [{"peer": 2, "username": "Éloïse", "name": "Éloïse", "body": "Parfait, on dit 12 $ la planche ?", "unread": 2, "id": 9}, {"peer": 3, "username": "Marc", "name": "Marc", "body": "Merci pour la livraison !", "unread": 0, "id": 8}, {"peer": 4, "username": "Zoé", "name": "Zoé", "body": "À bientôt", "unread": 0, "id": 7}]
	dock._unread_total = 2
	if page == "private" or page == "thread":
		dock._show_page("private")
		dock._unread_total = 2
		dock._style_tabs()
		if page == "thread":
			dock.open_thread(2, "Éloïse")
			await process_frame
			var pm: Array = [{"id": 10, "author_id": 2, "recipient_id": 1, "author_username": "Éloïse", "author_name": "Éloïse", "body": "Parfait, on dit 12 $ la planche ?", "time_ms": now_ms - 120000.0, "read_at": null, "is_own": false}, {"id": 11, "author_id": 1, "recipient_id": 2, "author_username": "Benoit", "author_name": "Benoit", "body": "Marché conclu, j'envoie le virement.", "time_ms": now_ms - 60000.0, "read_at": null, "is_own": true}]
			dock._thread._merge(pm, false)
			dock._thread._notice.hide()
		else:
			dock._render_list()
	for k in 6:
		await process_frame
