extends Control
## Scène principale : la carte du monde en plein écran + le HUD par-dessus.
## Ce script relie la carte, le HUD et l'autorité : l'interface n'écrit jamais l'état, elle
## envoie des commandes (FoundSociety, AcquireParcel...) et se met à jour avec les événements.

const SEED: int = 2026
const SAVE_PATH: String = "user://empire_save.json"

var is_ready: bool = false

var _world: Dictionary = {}
var _parcels_by_id: Dictionary = {}
var _map: WorldMapView
var _hud: Hud
var _loading: Label
var _selected_parcel: int = -1
var _founding: FoundingDialog = null
var _open_region_index: int = -1
var _panel: CompaniesPanel = null
var _market_panel: MarketPanel = null
var _parcel_view: ParcelView = null
var _parcel_view_id: int = -1
var _parcel_nav_mode: int = -1
var _parcel_nav_section: String = ""
var _price_dialog: Control = null
var _emp_panel: EmployeesPanel = null
var _info_panel: InfoPanel = null
var _offline_report: Dictionary = {}
var _tut_bar: PanelContainer = null
var _tut_flags: Dictionary = {}
var _tut_idx_shown: int = -1
var _last_checkin_sent: String = ""
var _clock_last: int = 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameSettings.apply_ui_scale(get_window())
	var back := ColorRect.new()
	back.color = Color("#1b3a5c")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_loading = UiTheme.label("Chargement du monde…", 36, UiTheme.TEXT, 8)
	_loading.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(_loading)
	await get_tree().process_frame
	await get_tree().process_frame
	_start()


## Retour arrière universel (bouton Retour Android, touche Échap) : ferme la couche la plus haute.
## Retourne false si on est déjà au niveau le plus haut (carte du monde).
func _go_back() -> bool:
	if _price_dialog != null and is_instance_valid(_price_dialog):
		_price_dialog.queue_free()
		_price_dialog = null
		return true
	if _info_panel != null and is_instance_valid(_info_panel):
		_close_info()
		return true
	if _market_panel != null and is_instance_valid(_market_panel):
		_close_market()
		return true
	if _emp_panel != null and is_instance_valid(_emp_panel):
		_close_employees()
		return true
	if _panel != null and is_instance_valid(_panel):
		_close_panel()
		return true
	if _parcel_view != null and is_instance_valid(_parcel_view):
		_close_parcel_view(true)
		return true
	if _hud != null and _hud.is_card_open():
		_hud.hide_card()
		return true
	if _open_region_index >= 0:
		_map.go_home()
		return true
	return false


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		if Authority != null and Authority.current != null and Authority.current.has_method("touch"):
			Authority.current.touch(Time.get_unix_time_from_system())
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _go_back():
		get_viewport().set_input_as_handled()


func _start() -> void:
	var rs: Ruleset = DataRegistry.ruleset
	Authority.current.start(rs, SEED, SAVE_PATH)
	if Authority.current.has_method("apply_offline"):
		_offline_report = Authority.current.apply_offline(Time.get_unix_time_from_system())
	_world = Authority.current.world()
	for p in _world["parcels"]:
		var d: Dictionary = p
		_parcels_by_id[int(d["id"])] = d

	_map = WorldMapView.new()
	_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_map)
	_hud = Hud.new()
	add_child(_hud)
	_loading.queue_free()

	_map.region_opened.connect(_on_region_opened)
	_map.region_closed.connect(_on_region_closed)
	_map.parcel_selected.connect(_on_parcel_selected)
	_map.parcel_zoomed.connect(func(parcel: Dictionary) -> void:
		if _parcel_view == null or not is_instance_valid(_parcel_view):
			_open_parcel_view(int(parcel["id"])))
	_hud.zoom_pressed.connect(func(f: float) -> void: _map.zoom_by(f))
	_hud.home_pressed.connect(_map.go_home)
	_hud.back_pressed.connect(_map.go_home)
	_hud.nav_pressed.connect(_on_nav_pressed)
	_hud.action_pressed.connect(_on_action_pressed)
	_hud.modal_choice.connect(_on_modal_choice)
	_map.set_world(_world, rs)

	for event_type in ["SocietyFounded", "EnterpriseCreated", "ParcelAcquired", "CashChanged", "GameReset", "BuildingBuilt", "ProductionDone", "ProductSold", "XpGained", "LevelUp", "MarketTick", "EmployeeHired", "ListingCreated", "ListingCancelled", "ListingExpired", "ListingRelisted", "ListingBought", "ListingSold", "EmployeeAssigned", "ManagerAssigned", "BuildingUpgraded", "UpgradeStarted", "HqUpgradeStarted", "HqUpgraded", "CheckedIn", "DailyClaimed", "SaleStarted", "SaleCancelled", "SaleDone", "DealUpdated", "DealDelivered", "DealEnded", "ProductionChanged", "EmployeeDismissed", "WagesPaid", "WagesUnpaid"]:
		EventBus.subscribe(event_type, _on_game_event)
	_clock_last = GameClock.tick
	GameClock.tick_changed.connect(_on_clock_tick)
	_update_time(Authority.current.current_tick())
	_refresh_all()
	if not rs.errors.is_empty():
		_hud.toast("Données : %d erreur(s)" % rs.errors.size())
	if not _state().has_society():
		_show_founding()
	elif not OS.get_cmdline_user_args().has("--out"):
		_offline_summary(_offline_report)
	is_ready = true


func _state() -> GameState:
	return GameState.from_dict(Authority.current.snapshot())


func _show_founding() -> void:
	if _founding != null and is_instance_valid(_founding):
		return
	var dialog := FoundingDialog.new()
	_founding = dialog
	dialog.setup(DataRegistry.ruleset)
	add_child(dialog)
	dialog.founded.connect(func(society_name: String, family: String) -> void:
		var result: CommandResult = Authority.submit(GameCommand.make("FoundSociety", {"name": society_name, "family": family}))
		if result.accepted:
			_hud.toast("Bienvenue, Président !")
		else:
			_hud.toast(_reason_text(result.reason_code)))


## L'horloge réelle fait avancer le temps de jeu de l'autorité (qui simule la production).
func _on_clock_tick(t: int) -> void:
	var delta: int = t - _clock_last
	_clock_last = t
	if delta > 0 and _state().has_society():
		Authority.current.advance(delta)
	_update_time(Authority.current.current_tick())
	if Authority.current.has_method("touch"):
		Authority.current.touch(Time.get_unix_time_from_system())


func _update_time(tick: int) -> void:
	var d: Dictionary = GameTime.describe(tick)
	_hud.set_time_text("An %d · Jour %d · %02d h" % [int(d["year"]) + 1, int(d["day_of_year"]) + 1, int(d["hour"])])


# --- Synchronisation interface <- autorité ----------------------------------------------

func _on_game_event(event: GameEvent) -> void:
	if event.type == "WagesPaid":
		_hud.toast("Salaires payés : −%s" % Money.format_short(int(event.payload["total"])))
	elif event.type == "WagesUnpaid":
		_hud.toast("Salaires impayés : employés suspendus !")
	elif event.type == "SaleDone":
		_hud.toast("Vente terminée : %s encaissés" % Money.format_short(int(event.payload["earned"])))
	elif event.type == "DealDelivered":
		var seller: bool = str(event.payload["role"]) == "seller"
		_hud.toast("Contrat : %d %s %s (%s%s)" % [int(event.payload["qty"]), DataRegistry.ruleset.product_name(str(event.payload["product"])), "livrés" if seller else "reçus", "+" if seller else "−", Money.format_short(int(event.payload["total"]))])
	elif event.type == "DealEnded":
		_hud.toast("Contrat avec %s annulé : %s" % [str(event.payload["partner"]), _reason_text(str(event.payload["reason"]))])
	elif event.type == "BuildingUpgraded":
		_hud.toast("Travaux terminés : bâtiment niveau %d !" % int(event.payload["level"]))
	elif event.type == "ListingSold":
		var what: String = "un employé" if str(event.payload["kind"]) == "employee" else "%d %s" % [int(event.payload["qty"]), DataRegistry.ruleset.product_name(str(event.payload["product"]))]
		_hud.toast("Vendu : %s · +%s" % [what, Money.format_short(int(event.payload["revenue"]))])
	if event.type == "MarketTick":
		_refresh_panels(_state())
		return
	if event.type == "GameReset":
		GameSettings.set_value("tutorial_step", 0)
		_tut_flags.clear()
		_selected_parcel = -1
		_close_panel()
		_close_market()
		_close_employees()
		_close_parcel_view()
		_hud.hide_card()
		_map.go_home()
		_refresh_all()
		_show_founding()
		return
	if event.type == "SocietyFounded" and _founding != null and is_instance_valid(_founding):
		_founding.queue_free()
		_founding = null
	if event.type == "LevelUp":
		var lines: PackedStringArray = PackedStringArray()
		for u in event.payload["unlocks"]:
			lines.append("• " + str(u))
		_hud.show_modal("NIVEAU %d !" % int(event.payload["level"]), "Ta société progresse.\n" + "\n".join(lines),
			[["close", "SUPER !", UiTheme.GREEN]])
	if event.type == "EnterpriseCreated":
		_hud.toast("Nouvelle entreprise : %s" % str((event.payload["enterprise"] as Dictionary)["name"]))
	_refresh_all()


func _daily_check_in() -> void:
	var day: String = Time.get_date_string_from_system()
	if day != _last_checkin_sent and _state().has_society():
		_last_checkin_sent = day
		Authority.submit(GameCommand.make("CheckIn", {"date": day}))


func _refresh_all() -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	_daily_check_in()
	if st.has_society():
		_hud.set_money_text(Money.format_short(st.cash()))
		_hud.set_level(st.level(), float(int(st.society.get("xp", 0))) / float(rs.xp_to_next(st.level())))
		_hud.set_parcels_text("%d/%d" % [st.owned_count(), rs.max_parcels(st.level())])
	else:
		_hud.set_money_text("—")
		_hud.set_level(1, 0.0)
		_hud.set_parcels_text("0/%d" % rs.max_parcels(1))
	var taken_by_region: Dictionary = {}
	for pid in st.owners:
		var region_index: int = int((_parcels_by_id[int(pid)] as Dictionary)["region"])
		taken_by_region[region_index] = int(taken_by_region.get(region_index, 0)) + 1
	for r in _world["regions"]:
		var region: Dictionary = r
		region["available_count"] = int(region["parcel_count"]) - int(taken_by_region.get(int(region["index"]), 0))
	_map.set_owned(st.owners)
	_update_map_status(st)
	_refresh_panels(st)
	_refresh_tutorial(st)
	if _selected_parcel >= 0 and _parcels_by_id.has(_selected_parcel) and _hud.is_card_open():
		_on_parcel_selected(_parcels_by_id[_selected_parcel])


# --- Textes --------------------------------------------------------------------------------

func _reason_text(code: String) -> String:
	match code:
		"no_society": return "Fonde d'abord ta société."
		"bad_role": return "Rôle de contrat invalide."
		"bad_qty": return "Quantité invalide."
		"bad_price": return "Prix invalide (trop haut ou trop bas)."
		"deal_refused": return "La société refuse : le prix proposé ne lui convient pas."
		"too_many_deals": return "Tu as déjà trop de contrats actifs."
		"unknown_deal": return "Contrat introuvable."
		"not_sales_building": return "Il faut un bâtiment de vente."
		"line_busy": return "Cet emplacement vend déjà quelque chose."
		"not_sellable_here": return "Ce bâtiment ne vend pas ce produit aux PNJ."
		"storage_full": return "Stockage du bâtiment plein : monte-le de niveau."
		"resigned": return "résilié"
		"no_sale": return "Aucune vente en cours ici."
		"bad_line": return "Emplacement inconnu."
		"already_claimed": return "Récompense déjà récupérée aujourd'hui."
		"not_enough_stock": return "Stock insuffisant."
		"society_exists": return "Ta société existe déjà."
		"invalid_name": return "Le nom doit faire entre 2 et 24 caractères."
		"invalid_family": return "Métier inconnu."
		"parcel_taken": return "Cette parcelle est déjà prise."
		"auction_only": return "Cette parcelle se vend aux enchères."
		"level_too_low": return "Ton niveau est trop bas pour cette parcelle."
		"parcel_cap_reached": return "Plafond de parcelles atteint pour ton niveau."
		"no_matching_enterprise": return "Ton entreprise sans parcelle doit d'abord recevoir une parcelle de son métier."
		"insufficient_funds": return "Fonds insuffisants."
		"unknown_parcel": return "Parcelle inconnue."
		"candidate_unavailable": return "Ce candidat n'est plus disponible."
		"employee_cap_reached": return "Plafond d'employés atteint pour ton niveau."
		"unknown_employee": return "Employé inconnu."
		"manager_locked": return "Les managers se débloquent au niveau %d de société." % DataRegistry.ruleset.manager_min_level()
		"manager_not_worker": return "Un manager dirige une entreprise : il ne travaille pas sur une ligne."
		"not_a_manager": return "Cet employé n'est pas un manager."
		"manager_taken": return "Cette entreprise a déjà un manager."
		"unknown_enterprise": return "Entreprise inconnue."
		"team_full": return "Tous les postes de ce bâtiment sont occupés (améliore-le pour en avoir plus)."
		"unknown_line": return "Cette ligne de production n'existe pas."
		"queue_full": return "La file de production est pleine."
		"unknown_order": return "Commande introuvable."
		"parcel_not_owned": return "Cette parcelle n'est pas à toi."
		"parcel_built": return "Cette parcelle a déjà un bâtiment."
		"unknown_building": return "Bâtiment inconnu."
		"no_building": return "Aucun bâtiment sur cette parcelle."
		"family_locked": return "Cette catégorie n'est pas encore débloquée : elle arrive avec ton niveau."
		"no_energy": return "Pas assez d'énergie : elle se recharge toute seule."
		"hq_busy": return "Un chantier est déjà en cours dans cette entreprise."
		"hq_needs_spot": return "Choisis un emplacement de construction sur la parcelle."
		"bad_spot": return "Cet emplacement n'est pas utilisable."
		"spot_taken": return "Cet emplacement est déjà occupé."
		"unknown_hq": return "Bâtiment d'entreprise inconnu."
		"max_level": return "Niveau maximum atteint."
		"upgrading": return "Des travaux sont déjà en cours sur ce bâtiment."
		"unknown_recipe": return "Production inconnue."
		"max_building_level": return "Ce bâtiment est déjà au niveau maximum."
		"building_unavailable": return "Ce bâtiment n'est pas encore disponible."
		"wrong_family": return "Ce bâtiment ne correspond pas au métier de l'entreprise."
		"nothing_to_sell": return "Rien à vendre."
		"unknown_listing": return "Cette annonce n'existe plus."
		"invalid_price": return "Prix invalide (trop bas ou démesuré)."
		"too_many_listings": return "Trop d'annonces en cours (12 max)."
	return "Action impossible (%s)." % code


func _blocked_text(code: String, required_level: int) -> String:
	match code:
		"level_too_low": return "NIVEAU %d REQUIS" % required_level
		"parcel_cap_reached": return "PLAFOND ATTEINT"
		"insufficient_funds": return "FONDS INSUFFISANTS"
		"no_matching_enterprise": return "MÉTIER NON COMPATIBLE"
		"family_locked": return "CATÉGORIE VERROUILLÉE"
		"no_society": return "FONDE TA SOCIÉTÉ"
		"parcel_taken": return "DÉJÀ PRISE"
	return "INDISPONIBLE"


func _biome_color(index: int) -> Color:
	var palette: PackedColorArray = DataRegistry.ruleset.biome_palette()
	var c: Color = palette[index] if index >= 0 and index < palette.size() else UiTheme.GREY
	return c.darkened(0.15)


func _family_color(id: String) -> Color:
	return WorldMapView.FAMILY_COLORS.get(id, UiTheme.GREY)


## Pour la région ouverte : quelles parcelles le joueur peut acheter, enchérir, ou pas encore.
func _update_map_status(st: GameState) -> void:
	var status: Dictionary = {}
	if _open_region_index >= 0 and st.has_society():
		var rs: Ruleset = DataRegistry.ruleset
		for p in _world["parcels"]:
			var d: Dictionary = p
			if int(d["region"]) != _open_region_index or st.owners.has(int(d["id"])):
				continue
			var check: Dictionary = AcquisitionRules.check(rs, st, d)
			if bool(check["ok"]):
				status[int(d["id"])] = "buyable"
			elif str(check["reason"]) == "auction_only" and rs.can_acquire_rarity(st.level(), str(d["rarity"])):
				status[int(d["id"])] = "auction"
			else:
				status[int(d["id"])] = "locked"
	_map.set_status(status)


# --- Carte -> HUD -----------------------------------------------------------------------

func _on_region_opened(region: Dictionary) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var counts: Dictionary = {}
	for p in _world["parcels"]:
		var d: Dictionary = p
		if int(d["region"]) == int(region["index"]):
			counts[int(d["biome"])] = int(counts.get(int(d["biome"]), 0)) + 1
	var keys: Array = counts.keys()
	keys.sort_custom(func(a: int, b: int) -> bool: return int(counts[a]) > int(counts[b]))
	var top: Array = []
	for k in keys.slice(0, 3):
		top.append([rs.biome_name(int(k)), _biome_color(int(k))])
	_selected_parcel = -1
	_open_region_index = int(region["index"])
	_update_map_status(_state())
	_hud.set_back_visible(true)
	_hud.show_region(str(region["name"]), int(region["available_count"]), top)


func _on_region_closed() -> void:
	_open_region_index = -1
	_map.set_status({})
	_selected_parcel = -1
	_hud.set_back_visible(false)
	_hud.hide_card()


## Coordonnées lisibles : x = longitude, y = −latitude.
func _coords_text(parcel: Dictionary) -> String:
	var lon: float = float(parcel["x"])
	var lat: float = -float(parcel["y"])
	return "%.1f° %s · %.1f° %s" % [absf(lat), "N" if lat >= 0.0 else "S", absf(lon), "E" if lon >= 0.0 else "O"]


## Lignes de la fiche d'information (première vue) : uniquement des données déjà existantes.
func _parcel_sheet_rows(rs: Ruleset, st: GameState, parcel: Dictionary) -> Array:
	var pid: int = int(parcel["id"])
	var regions: Array = _world["regions"]
	var rarity: String = str(parcel["rarity"])
	var owned: bool = st.owners.has(pid)
	var rows: Array = []
	if owned:
		rows.append([UiIcon.Kind.PERSON, "Propriétaire", "Toi · %s" % str(st.society.get("name", ""))])
	else:
		rows.append([UiIcon.Kind.PERSON, "Propriétaire", "Aucun (libre)"])
	rows.append([UiIcon.Kind.PIN, "Emplacement", _coords_text(parcel)])
	rows.append([UiIcon.Kind.MAP, "Région", str((regions[int(parcel["region"])] as Dictionary)["name"])])
	var status: String
	if owned:
		status = "À toi"
	else:
		var check: Dictionary = AcquisitionRules.check(rs, st, parcel)
		if bool(check["ok"]):
			status = "Libre · achetable"
		elif str(check["reason"]) == "auction_only":
			status = "Libre · enchère système"
		else:
			status = "Libre · " + _blocked_text(str(check["reason"]), rs.min_level_for_rarity(rarity)).to_lower()
	rows.append([UiIcon.Kind.LOCK if status.contains("niveau") else UiIcon.Kind.STAR, "Statut", status])
	var built: Dictionary = st.building_on(pid)
	if owned:
		rows.append([UiIcon.Kind.FACTORY, "Entreprise", str(st.enterprise(int(st.owners[pid])).get("name", "?"))])
		if built.is_empty():
			rows.append([UiIcon.Kind.HAMMER, "Développement", "Terrain nu"])
		else:
			rows.append([UiIcon.Kind.HAMMER, "Développement", "%s · niveau %d" % [str(rs.building(str(built["type"]))["name"]), int(built["level"])]])
		rows.append([UiIcon.Kind.COINS, "Valeur", Money.format_short(rs.parcel_price_cents(rarity))])
	else:
		rows.append([UiIcon.Kind.FACTORY, "Entreprise", "Aucune"])
		rows.append([UiIcon.Kind.STAR, "Niveau requis", str(rs.min_level_for_rarity(rarity))])
		rows.append([UiIcon.Kind.COINS, "Prix", Money.format_short(rs.parcel_price_cents(rarity))])
	return rows


## Action d'acquisition possible sur une parcelle libre : {"action": acquire|bid|blocked, "blocked_text"}.
func _acquire_action(rs: Ruleset, st: GameState, parcel: Dictionary) -> Dictionary:
	var rarity: String = str(parcel["rarity"])
	var check: Dictionary = AcquisitionRules.check(rs, st, parcel)
	if bool(check["ok"]):
		return {"action": "acquire", "blocked_text": ""}
	if str(check["reason"]) == "auction_only" and st.has_society() and rs.can_acquire_rarity(st.level(), rarity):
		return {"action": "bid", "blocked_text": ""}
	return {"action": "blocked", "blocked_text": _blocked_text(str(check["reason"]), rs.min_level_for_rarity(rarity))}


func _on_parcel_selected(parcel: Dictionary) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	var regions: Array = _world["regions"]
	var rarity: String = str(parcel["rarity"])
	var pid: int = int(parcel["id"])
	_selected_parcel = pid
	_refresh_tutorial(st)
	var info: Dictionary = {
		"id": pid,
		"title": "Parcelle n° %d" % pid,
		"region": str((regions[int(parcel["region"])] as Dictionary)["name"]),
		"biome": rs.biome_name(int(parcel["biome"])),
		"biome_color": _biome_color(int(parcel["biome"])),
		"family": rs.family_name(str(parcel["family"])),
		"family_color": _family_color(str(parcel["family"])),
		"family2": rs.family_name(str(parcel["family2"])) if str(parcel["family2"]) != "" else "",
		"family2_color": _family_color(str(parcel["family2"])),
		"rarity": rarity,
		"rarity_color": WorldMapView.RARITY_COLORS.get(rarity, UiTheme.GREY),
		"mode": "system_auction" if rs.acquisition_mode(rarity) == "system_auction" else "purchase",
		"required_level": rs.min_level_for_rarity(rarity),
		"price_text": Money.format_short(rs.parcel_price_cents(rarity)),
		"owned": false, "owner_text": "", "action": "blocked", "blocked_text": "",
	}
	var level: int = st.level() if st.has_society() else 1
	info["rows"] = _parcel_sheet_rows(rs, st, parcel)
	var buildings: Array = []
	var owner_family: String = ""
	if st.owners.has(pid):
		owner_family = str(st.enterprise(int(st.owners[pid])).get("family", ""))
	for fam in [str(parcel["family"]), str(parcel["family2"])]:
		if fam == "" or (owner_family != "" and fam != owner_family):
			continue
		for bdef in rs.buildings_for(fam):
			var cost: int = int(bdef["cost_cents"])
			buildings.append({
				"id": str(bdef["id"]), "name": str(bdef["name"]), "level": int(bdef["unlock_level"]),
				"color": _family_color(fam), "ok": int(bdef["unlock_level"]) <= level,
				"available": bdef["recipe"] != null or rs.is_sales(bdef), "cost_text": Money.format_short(cost),
				"affordable": st.cash() >= cost,
			})
	info["buildings"] = buildings
	var built: Dictionary = st.building_on(pid)
	if not built.is_empty():
		info["building"] = _building_info(rs, st, built)
	if st.owners.has(pid):
		info["owned"] = true
		info["action"] = "owned"
		info["owner_text"] = str(st.enterprise(int(st.owners[pid])).get("name", "?"))
	else:
		var act: Dictionary = _acquire_action(rs, st, parcel)
		info["action"] = act["action"]
		info["blocked_text"] = act["blocked_text"]
	_hud.show_parcel(info)


# --- HUD -> commandes -------------------------------------------------------------------

func _on_nav_pressed(id: String) -> void:
	if id.begins_with("p:"):
		var sec: String = id.substr(2)
		if sec == "back":
			_close_parcel_view(true)
		elif sec == "market":
			_open_market()
		elif _parcel_view != null and is_instance_valid(_parcel_view):
			_parcel_view.set_section(sec)
			_update_parcel_nav(_state())
		return
	match id:
		"map":
			_map.go_home()
		"companies":
			_open_panel()
		"market":
			_open_market()
		"employees":
			_open_employees()
		"settings":
			_open_settings()
		"profile":
			_open_profile()
		"ranking":
			_open_ranking("level")
		"messages":
			_open_missions()
		_:
			_hud.toast("Bientôt disponible")


func _close_info() -> void:
	if _info_panel != null and is_instance_valid(_info_panel):
		_info_panel.queue_free()
	_info_panel = null


## Aide progressive : une carte en bas à droite avance toute seule quand l'étape est réussie.
func _refresh_tutorial(st: GameState) -> void:
	var steps: Array = TutorialRules.steps()
	var idx: int = int(GameSettings.get_value("tutorial_step"))
	while idx < steps.size() and str((steps[idx] as Dictionary)["check"]) != "manual" and TutorialRules.is_done(str((steps[idx] as Dictionary)["check"]), st, _tut_flags, _selected_parcel):
		idx += 1
		GameSettings.set_value("tutorial_step", idx)
	var show: bool = bool(GameSettings.get_value("show_tutorial")) and idx < steps.size() and st.has_society()
	if show and _tut_bar != null and is_instance_valid(_tut_bar) and _tut_idx_shown == idx:
		return   # même étape déjà affichée : on ne reconstruit pas la carte
	if _tut_bar != null and is_instance_valid(_tut_bar):
		_tut_bar.queue_free()
	_tut_bar = null
	if not show:
		return
	_tut_idx_shown = idx
	var step: Dictionary = steps[idx]
	_tut_bar = PanelContainer.new()
	_tut_bar.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY_DARK, 22))
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(400, 0)
	v.add_theme_constant_override("separation", 6)
	_tut_bar.add_child(v)
	v.add_child(UiTheme.label("AIDE %d/%d · %s" % [idx + 1, steps.size(), str(step["title"])], 22, UiTheme.GOLD, 5))
	var txt: Label = UiTheme.label(str(step["text"]), 18, UiTheme.TEXT, 3)
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.custom_minimum_size = Vector2(400, 0)
	v.add_child(txt)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	v.add_child(row)
	var ok := Button.new()
	ok.custom_minimum_size = Vector2(0, 52)
	ok.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_button(ok, UiTheme.GREEN, 14)
	ok.text = "OK" if str(step["check"]) == "manual" else "PASSER"
	ok.add_theme_font_size_override("font_size", 19)
	ok.pressed.connect(func() -> void:
		GameSettings.set_value("tutorial_step", idx + 1)
		_refresh_tutorial(_state()))
	row.add_child(ok)
	var off := Button.new()
	off.custom_minimum_size = Vector2(0, 52)
	off.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.style_button(off, UiTheme.GREY, 14)
	off.text = "MASQUER L'AIDE"
	off.add_theme_font_size_override("font_size", 17)
	off.pressed.connect(func() -> void:
		GameSettings.set_value("show_tutorial", false)
		_refresh_tutorial(_state()))
	row.add_child(off)
	add_child(_tut_bar)
	_tut_bar.anchor_left = 1.0
	_tut_bar.anchor_right = 1.0
	_tut_bar.anchor_top = 1.0
	_tut_bar.anchor_bottom = 1.0
	_tut_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_tut_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_tut_bar.offset_left = -20.0
	_tut_bar.offset_right = -20.0
	_tut_bar.offset_top = -20.0
	_tut_bar.offset_bottom = -20.0


func _tut_flag(name: String) -> void:
	if not bool(_tut_flags.get(name, false)):
		_tut_flags[name] = true
		_refresh_tutorial(_state())


func _all_rank_entries(st: GameState) -> Array:
	var rs: Ruleset = DataRegistry.ruleset
	var stock_value: int = 0
	for p in rs.products:
		var q: int = st.stock(str((p as Dictionary)["id"]))
		if q > 0:
			stock_value += MarketRules.sale_cents(rs, st, SEED, str((p as Dictionary)["id"]), q)
	var all: Array = [RankingRules.player_entry(rs, st, stock_value)]
	all.append_array(RankingRules.rival_entries(SEED, st.tick))
	return all


func _open_ranking(metric: String) -> void:
	var st: GameState = _state()
	if not st.has_society():
		_hud.toast("Fonde d'abord ta société.")
		return
	_close_info()
	_info_panel = InfoPanel.new("CLASSEMENT")
	add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.action_pressed.connect(func(id: String) -> void:
		if id.begins_with("metric:"):
			_show_ranking(id.substr(7))
		elif id.begins_with("player:"):
			_show_player_sheet(int(id.substr(7)), metric)
		elif id == "contracts":
			_open_contracts()
		elif id.begins_with("propose:"):
			_propose_to(id.substr(8)))
	_show_ranking(metric)


func _show_ranking(metric: String) -> void:
	var st: GameState = _state()
	var label: String = metric
	for m in RankingRules.METRICS:
		if str(m[0]) == metric:
			label = str(m[1])
	var rows: Array = []
	for e in RankingRules.ranked(_all_rank_entries(st), metric):
		var ed: Dictionary = e
		var val: String = str(ed[metric]) if metric == "level" else Money.format_short(int(ed[metric]))
		rows.append({"rank": int(ed["rank"]), "id": int(ed["id"]), "is_player": bool(ed["is_player"]), "name": str(ed["name"]) + ("  (toi)" if bool(ed["is_player"]) else ""),
			"value_text": ("niv. " + val) if metric == "level" else val, "sub_text": "Niveau %d · %d entreprise(s) · %d parcelle(s)" % [int(ed["level"]), int(ed["enterprises"]), int(ed["parcels"])]})
	_info_panel.show_ranking(RankingRules.METRICS, metric, rows)


## Fiche publique d'une société : uniquement des informations déjà visibles de tous.
func _show_player_sheet(pid: int, back_metric: String) -> void:
	for e in _all_rank_entries(_state()):
		var ed: Dictionary = e
		if int(ed["id"]) == pid:
			_info_panel.show_sections([{"title": str(ed["name"]) + (" · société simulée" if bool(ed["simulated"]) else ""),
				"rows": [["Niveau", str(ed["level"])], ["Entreprises", str(ed["enterprises"])], ["Parcelles", str(ed["parcels"])],
					["Valeur des entreprises", Money.format_short(int(ed["enterprise_value"]))], ["Chiffre d'affaires", Money.format_short(int(ed["sales_total"]))],
					["Fortune", Money.format_short(int(ed["wealth"]))]],
				"buttons": [] if bool(ed["is_player"]) else [["propose:" + str(ed["name"]), "PROPOSER UN CONTRAT", UiTheme.BLUE]]}])
			return


func _open_settings() -> void:
	_close_info()
	_info_panel = InfoPanel.new("PARAMÈTRES")
	add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.setting_changed.connect(func(key: String, value: Variant) -> void:
		GameSettings.set_value(key, value)
		_tut_idx_shown = -1
		_refresh_tutorial(_state())
		GameSettings.apply_ui_scale(get_window())
		_info_panel.show_settings(GameSettings.SCHEMA, GameSettings.values, _settings_buttons()))
	_info_panel.action_pressed.connect(func(id: String) -> void:
		if id == "reset":
			_close_info()
			_hud.show_modal("NOUVELLE PARTIE", "Recommencer une partie efface ta société et tes parcelles.",
				[["reset", "EFFACER ET RECOMMENCER", UiTheme.RED], ["close", "ANNULER", UiTheme.BLUE]]))
	_info_panel.show_settings(GameSettings.SCHEMA, GameSettings.values, _settings_buttons())


func _settings_buttons() -> Array:
	return [["reset", "NOUVELLE PARTIE", UiTheme.RED]]


## Profil du joueur : identité, progression et performances économiques (extensible par sections).
func _open_profile() -> void:
	_tut_flag("profile")
	var st: GameState = _state()
	if not st.has_society():
		_hud.toast("Fonde d'abord ta société.")
		return
	var rs: Ruleset = DataRegistry.ruleset
	var cycles: int = 0
	var lv_sum: int = 0
	for b in st.buildings:
		cycles += int((b as Dictionary).get("cycles", 0))
		lv_sum += int((b as Dictionary)["level"])
	var mgrs: int = 0
	var wages: int = 0
	for e in st.employees:
		if EmployeeRules.is_manager(e):
			mgrs += 1
		wages += EmployeeRules.wage_cents_per_day(rs, e)
	var stock_value: int = 0
	for p in rs.products:
		var q: int = st.stock(str((p as Dictionary)["id"]))
		if q > 0:
			stock_value += MarketRules.sale_cents(rs, st, SEED, str((p as Dictionary)["id"]), q)
	var xp: int = int(st.society.get("xp", 0))
	var need: int = rs.xp_to_next(st.level())
	_close_info()
	_info_panel = InfoPanel.new("PROFIL")
	add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.show_sections([
		{"title": str(st.society.get("name", "")), "bar": float(xp) / float(maxi(need, 1)),
			"rows": [["Niveau", "%d / %d" % [st.level(), rs.levels.get("max_level", 50)]], ["Expérience", "%d / %d" % [xp, need]],
				["Bonus de vente", "+%.1f %%" % (float(rs.sales_bonus_permille(st.level())) / 10.0)]]},
		{"title": "Empire", "rows": [["Entreprises", str(st.enterprises.size())], ["Parcelles", "%d / %d" % [st.owned_count(), rs.max_parcels(st.level())]],
			["Bâtiments", str(st.buildings.size())], ["Niveaux cumulés", str(lv_sum)], ["Employés", "%d / %d" % [st.employees.size(), rs.max_employees(st.level())]], ["Managers", str(mgrs)]]},
		{"title": "Performance économique", "rows": [["Trésorerie", Money.format_short(st.cash())], ["Valeur du stock", Money.format_short(stock_value)],
			["Fortune estimée", Money.format_short(st.cash() + stock_value)], ["Salaires", "%s / jour" % Money.format_short(wages)], ["Cycles de production", str(cycles)]]},
	])


## « Pendant ton absence » : résumé de ce que l'empire a produit hors ligne.
func _offline_summary(rep: Dictionary) -> void:
	if rep.is_empty():
		_maybe_daily_prompt()
		return
	var rs: Ruleset = DataRegistry.ruleset
	var hrs: int = int(rep["real_seconds"] / 3600.0)
	var mins: int = int(rep["real_seconds"] / 60.0) % 60
	var lines: Array = ["Absence : %s" % ("%d h %02d" % [hrs, mins] if hrs > 0 else "%d min" % mins)]
	var gain: int = int(rep["cash_delta"])
	lines.append("Trésorerie : %s%s" % ["+" if gain >= 0 else "", Money.format_short(gain)])
	var shown: int = 0
	for k in (rep["stock"] as Dictionary):
		var q: int = int((rep["stock"] as Dictionary)[k])
		if shown < 5 and q != 0:
			lines.append("%s %d %s" % ["+" if q > 0 else "", q, rs.product_name(str(k))])
			shown += 1
	if int(rep["level_ups"]) > 0:
		lines.append("Niveau +%d" % int(rep["level_ups"]))
	_hud.show_modal("PENDANT TON ABSENCE", "\n".join(lines), [["daily", "CONTINUER", UiTheme.GREEN]])


func _maybe_daily_prompt() -> void:
	var st: GameState = _state()
	if st.has_society() and str(st.society.get("last_claim", "")) != Time.get_date_string_from_system():
		_hud.toast("Récompense du jour disponible : ouvre Missions !")


## Missions : calendrier de récompenses quotidiennes et commandes de PNJ.
func _open_missions() -> void:
	var st: GameState = _state()
	if not st.has_society():
		_hud.toast("Fonde d'abord ta société.")
		return
	var rs: Ruleset = DataRegistry.ruleset
	var today: String = Time.get_date_string_from_system()
	var claimed: bool = str(st.society.get("last_claim", "")) == today
	var streak: int = maxi(int(st.society.get("streak", 1)), 1)
	var cur: int = (streak - 1) % rs.daily_days()
	var rows: Array = []
	for i in rs.daily_days():
		var t: String = "+%s · +%d XP%s" % [Money.format_short(rs.daily_cash_cents(i, st.level())), rs.daily_xp(i), " · énergie pleine" if rs.daily_refills_energy(i + 1) else ""]
		var mark: String = ""
		if i < cur or (i == cur and claimed):
			mark = "✓ "
		elif i == cur:
			mark = "► "
		rows.append([mark + "Jour %d" % (i + 1), t])
	var sections: Array = [{"title": "Récompense du jour (série : %d)" % streak, "rows": rows,
		"buttons": [["claim", "DÉJÀ RÉCUPÉRÉE" if claimed else "RÉCUPÉRER", UiTheme.GREY if claimed else UiTheme.GREEN, claimed]]}]
	if _info_panel == null or not is_instance_valid(_info_panel) or _info_panel.title_text() != "MISSIONS":
		_close_info()
		_info_panel = InfoPanel.new("MISSIONS")
		add_child(_info_panel)
		_info_panel.closed.connect(_close_info)
		_info_panel.action_pressed.connect(_on_mission_action)
	_info_panel.show_sections(sections)


func _deal_count(st: GameState, status: String) -> int:
	var n: int = 0
	for d in st.society.get("deals", []):
		if str((d as Dictionary)["status"]) == status:
			n += 1
	return n


## Espace de gestion des contrats (Social → Mes contrats) : propositions reçues, contrats actifs, historique.
func _open_contracts() -> void:
	var st: GameState = _state()
	if not st.has_society():
		return
	var rs: Ruleset = DataRegistry.ruleset
	var sections: Array = [{"title": "Contrats (%d actif%s · %d proposition%s en attente)" % [_deal_count(st, "active"), "s" if _deal_count(st, "active") > 1 else "", _deal_count(st, "proposed"), "s" if _deal_count(st, "proposed") > 1 else ""],
		"rows": [["Livraison", "à l'acceptation, puis toutes les 24 h"], ["Manquement", "le contrat est annulé, sans pénalité"], ["Pour proposer", "Social → Fiche d'une société → Proposer un contrat"]]}]
	for status in ["proposed", "active", "ended"]:
		for dv in st.society.get("deals", []):
			var dd: Dictionary = dv
			if str(dd["status"]) != status:
				continue
			var pid: String = str(dd["product"])
			var seller: bool = str(dd["role"]) == "seller"
			var ref: int = MarketRules.price_cents(rs, st, SEED, pid)
			var ratio: int = int(dd["unit_cents"]) * 1000 / maxi(ref, 1)
			var rows2: Array = [["Tu", "vends" if seller else "achètes"], ["Marchandise / 24 h", "%d × %s" % [int(dd["qty"]), rs.product_name(pid)]],
				["Prix", "%s / u. (%s%d %% du cours)" % [Money.format_short(int(dd["unit_cents"])), "+" if ratio >= 1000 else "−", absi(ratio - 1000) / 10]],
				["Argent / 24 h", "%s%s" % ["+" if seller else "−", Money.format_short(int(dd["qty"]) * int(dd["unit_cents"]))]]]
			if seller:
				rows2.append(["Énergie / livraison", "⚡ %d" % int(Authority.current.call("deal_energy_cost", dd))])
			if status == "proposed":
				sections.append({"title": "Proposition de %s" % str(dd["partner"]), "rows": rows2,
					"buttons": [["ans:%d:1" % int(dd["id"]), "ACCEPTER", UiTheme.GREEN], ["ans:%d:0" % int(dd["id"]), "REFUSER", UiTheme.RED]]})
			elif status == "active":
				rows2.append(["Livré jusqu'ici", str(int(dd["delivered"]))])
				rows2.append(["Bilan cumulé", Money.format_short(int(dd["balance"]))])
				rows2.append(["Prochaine livraison", "dans %s" % _hours_text(maxi(int(dd.get("next", 0)) - st.tick, 0))])
				sections.append({"title": "Contrat · %s" % str(dd["partner"]), "rows": rows2, "buttons": [["cancel:%d" % int(dd["id"]), "RÉSILIER", UiTheme.GREY]]})
			else:
				rows2.append(["Statut", "Annulé · %s" % _reason_text(str(dd.get("end_reason", "")))])
				rows2.append(["Livré au total", str(int(dd["delivered"]))])
				sections.append({"title": "Contrat terminé · %s" % str(dd["partner"]), "rows": rows2})
	if _info_panel == null or not is_instance_valid(_info_panel) or _info_panel.title_text() != "CONTRATS":
		_close_info()
		_info_panel = InfoPanel.new("CONTRATS")
		add_child(_info_panel)
		_info_panel.closed.connect(_close_info)
		_info_panel.action_pressed.connect(_on_contract_action)
	_info_panel.show_sections(sections)


func _on_contract_action(id: String) -> void:
	var res: CommandResult
	if id.begins_with("ans:"):
		var parts: PackedStringArray = id.split(":")
		res = Authority.submit(GameCommand.make("AnswerDeal", {"id": int(parts[1]), "accept": parts[2] == "1"}))
		if res.accepted:
			_hud.toast("Contrat accepté : première livraison effectuée" if parts[2] == "1" else "Proposition refusée")
	elif id.begins_with("cancel:"):
		res = Authority.submit(GameCommand.make("CancelDeal", {"id": int(id.substr(7))}))
		if res.accepted:
			_hud.toast("Contrat résilié")
	if res != null and not res.accepted:
		_hud.toast(_reason_text(res.reason_code))
	_open_contracts()


## Social → fiche d'une société → Proposer un contrat : d'abord vendre ou acheter, puis la marchandise.
func _propose_to(partner: String) -> void:
	_close_info()
	_info_panel = InfoPanel.new("CONTRAT AVEC %s" % partner.to_upper())
	add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.action_pressed.connect(func(id: String) -> void: _pick_deal_product(id, partner))
	_info_panel.show_sections([{"title": "Que veux-tu faire ?", "rows": [["Livraison", "à l'acceptation, puis toutes les 24 h"]],
		"buttons": [["seller", "JE LUI VENDS UNE MARCHANDISE", UiTheme.BLUE], ["buyer", "JE LUI ACHÈTE UNE MARCHANDISE", UiTheme.BLUE]]}])


## Nouveau contrat : choix de la marchandise, puis quantité par livraison et prix.
func _pick_deal_product(role: String, partner: String) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	var sections: Array = []
	for pr in rs.products:
		var pid: String = str((pr as Dictionary)["id"])
		if role == "seller" and st.stock(pid) <= 0:
			continue
		sections.append({"title": str((pr as Dictionary)["name"]), "rows": [["Cours", Money.format_short(MarketRules.price_cents(rs, st, SEED, pid)) + " / u."], ["En stock", str(st.stock(pid))]],
			"buttons": [["pick:" + pid, "CHOISIR", UiTheme.GREEN]]})
	if sections.is_empty():
		_hud.toast("Aucune marchandise en stock à vendre.")
		return
	_close_info()
	_info_panel = InfoPanel.new("JE VENDS · QUOI ?" if role == "seller" else "J'ACHÈTE · QUOI ?")
	add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.action_pressed.connect(func(id: String) -> void:
		var pid2: String = id.substr(5)
		_close_info()
		_show_price_dialog({"title": "CONTRAT · %s" % rs.product_name(pid2), "subtitle": "Quantité livrée toutes les 24 h et prix à l'unité. %s" % ("Tu dépenses de l'énergie à chaque livraison." if role == "seller" else "Tu paies à chaque livraison."),
			"ref_cents": MarketRules.price_cents(rs, _state(), SEED, pid2), "qty_max": 1000}, func(unit: int, qty: int) -> void:
				var res: CommandResult = Authority.submit(GameCommand.make("ProposeDeal", {"role": role, "partner": partner, "product": pid2, "qty": qty, "unit_cents": unit}))
				_hud.toast("Contrat accepté : première livraison effectuée !" if res.accepted else _reason_text(res.reason_code))
				_open_contracts()))
	_info_panel.show_sections(sections)


func _on_mission_action(id: String) -> void:
	var res: CommandResult
	if id == "claim":
		res = Authority.submit(GameCommand.make("ClaimDaily", {"date": Time.get_date_string_from_system()}))
		if res.accepted:
			_hud.toast("Récompense récupérée !")
	if res != null and not res.accepted:
		_hud.toast(_reason_text(res.reason_code))
	_open_missions()


func _on_modal_choice(id: String) -> void:
	if id == "reset":
		Authority.submit(GameCommand.make("ResetGame"))
	elif id == "daily":
		_maybe_daily_prompt()


func _on_action_pressed(kind: String, parcel_id: int) -> void:
	if kind == "bid":
		_hud.toast("Les enchères arrivent bientôt")
		return
	if kind == "view":
		_open_parcel_view(parcel_id)
		return
	if kind.begins_with("build:"):
		var built: CommandResult = Authority.submit(GameCommand.make("BuildBuilding", {"parcel_id": parcel_id, "building_id": kind.substr(6)}))
		_hud.toast("Bâtiment construit !" if built.accepted else _reason_text(built.reason_code))
		return
	var result: CommandResult = Authority.submit(GameCommand.make("AcquireParcel", {"parcel_id": parcel_id}))
	if result.accepted:
		_hud.toast("Parcelle acquise !")
	else:
		_hud.toast(_reason_text(result.reason_code))


# --- Entreprises, production, vente ----------------------------------------------------------

func _building_info(rs: Ruleset, st: GameState, b: Dictionary) -> Dictionary:
	var def: Dictionary = rs.building(str(b["type"]))
	var recipe: Dictionary = {"cycle_hours": 1, "inputs": [], "outputs": []} if rs.is_sales(def) else rs.recipe_for(b)
	var cycle: int = int(recipe["cycle_hours"])
	var ins: PackedStringArray = PackedStringArray()
	for i in recipe["inputs"]:
		ins.append("%d %s" % [int((i as Dictionary)["qty"]), rs.product_name(str((i as Dictionary)["product"]))])
	var outs: PackedStringArray = PackedStringArray()
	for o in recipe["outputs"]:
		outs.append("%d %s" % [int((o as Dictionary)["qty"]), rs.product_name(str((o as Dictionary)["product"]))])
	var recipe_text: String = "%s → %s toutes les %d h" % [", ".join(ins) if not ins.is_empty() else "Rien", ", ".join(outs), cycle]
	var status: String
	var team: Array = st.team_of(int(b["id"]))
	var family: String = str(def["family"])
	var yield_pm: int = EmployeeRules.team_yield_permille(rs, team, family)
	var working: bool = int(b.get("upgrade_to", 0)) == 0
	var n_run: int = 0
	var n_queued: int = 0
	var ratio: float = 0.0
	for ln in b["lines"]:
		var ld: Dictionary = ln
		if not (ld["queue"] as Array).is_empty():
			n_queued += 1
		if bool(ld["running"]):
			n_run += 1
			if ratio == 0.0:
				var rc: Dictionary = rs.recipe_at(def, int(((ld["queue"] as Array)[0] as Dictionary)["recipe"]))
				ratio = float(int(ld["progress"])) / float(int(rc["cycle_hours"]))
	var lines_n: int = (b["lines"] as Array).size()
	if not working:
		status = "En travaux · niveau %d · %s" % [int(b["upgrade_to"]), _hours_text(int(b["upgrade_left"]))]
	elif team.is_empty():
		status = "En pause · aucun employé"
	elif n_queued == 0:
		status = "Aucune production en file"
	elif n_run > 0:
		status = "En production · %d/%d ligne%s" % [n_run, lines_n, "s" if lines_n > 1 else ""]
	else:
		status = "À l'arrêt · intrants ou énergie manquants"
	if rs.is_sales(def):
		recipe_text = "Vend tes produits finis aux clients PNJ"
	elif not team.is_empty():
		recipe_text += " · rendement %d %%" % (yield_pm / 10)
	var posts: Array = []
	for e in st.employees:
		var ed: Dictionary = e
		if int(ed["assigned"]) != int(b["id"]):
			continue
		var ytxt: String = "SUSPENDU" if bool(ed["suspended"]) else "rendement %d %%" % (EmployeeRules.team_yield_permille(rs, [ed], family) / 10)
		posts.append({"id": int(ed["id"]), "name": str(ed["name"]), "yield_text": ytxt})
	var slots: int = rs.staff_slots(int(b["level"]))
	while posts.size() < slots:
		posts.append({})
	return {"level": int(b["level"]), "building_id": int(b["id"]), "posts": posts, "team_text": "%d/%d postes" % [team.size(), slots],
		"name": str(def["name"]), "status": status, "ratio": ratio if working else 0.0,
		"recipe_text": recipe_text, "running": n_run > 0 and working}


func _hours_text(h: int) -> String:
	if h >= 24:
		return "%d j %d h" % [h / 24, h % 24] if h % 24 != 0 else "%d j" % (h / 24)
	return "%d h" % h


const HQ_SHORT: Dictionary = {"management": "Gestion", "warehouse": "Entrepôt", "logistics": "Logistique"}


func _pct_text(pm: int) -> String:
	return "%d" % (pm / 10) if pm % 10 == 0 else "%d,%d" % [pm / 10, pm % 10]


## Effet d'un bâtiment d'entreprise à un niveau donné.
func _hq_bonus_text(rs: Ruleset, kind: String, lvl: int) -> String:
	match kind:
		"management":
			return "+%s %% de production" % _pct_text(rs.hq_bonus("management", "production_permille_per_level", lvl))
		"warehouse":
			return "Capacité de stockage %d par produit" % rs.warehouse_capacity(lvl)
	return "+%s %% recharge d'énergie · −%s %% énergie de vente" % [_pct_text(rs.hq_bonus("logistics", "energy_regen_permille_per_level", lvl)),
		_pct_text(mini(rs.hq_bonus("logistics", "sale_energy_cut_permille_per_level", lvl), 600))]


## Bâtiments d'entreprise (gestion, entrepôt, logistique) : emplacement, niveau, bonus actuel/suivant, coût et état du chantier.
func _hq_info(rs: Ruleset, st: GameState, ent: Dictionary) -> Array:
	var out: Array = []
	var hq: Dictionary = ent["hq"]
	var busy: bool = int(hq["upgrade_to"]) > 0
	for k in rs.hq_kinds():
		var kd: Dictionary = k
		var kind: String = str(kd["id"])
		var lvl: int = int(hq[kind])
		var to: int = lvl + 1
		var maxed: bool = lvl >= rs.hq_max_level()
		var building: bool = busy and str(hq["upgrade_kind"]) == kind
		var cost: int = 0 if maxed else rs.hq_cost_cents(kind, to)
		var need_lvl: int = 0 if maxed else rs.hq_min_player_level(to)
		var note: String = ""
		if maxed:
			note = "Niveau maximum"
		elif building:
			note = "Travaux · %s" % _hours_text(int(hq["upgrade_left"]))
		elif st.level() < need_lvl:
			note = "Niveau de société %d requis" % need_lvl
		elif busy:
			note = "Un chantier est déjà en cours"
		var place: Dictionary = (hq["place"] as Dictionary).get(kind, {})
		var levels: Array = []
		for l in range(1, rs.hq_max_level() + 1):
			levels.append({"lv": l, "text": _hq_bonus_text(rs, kind, l), "reached": l <= lvl, "next": l == to and not maxed})
		out.append({"kind": kind, "name": str(kd["name"]), "short": str(HQ_SHORT.get(kind, kind)), "level": lvl, "max": rs.hq_max_level(), "desc": str(kd["desc"]),
			"placed": not place.is_empty(), "parcel_id": int(place.get("parcel", 0)), "slot": int(place.get("slot", 0)),
			"bonus_now": _hq_bonus_text(rs, kind, lvl) if lvl > 0 else "Pas encore construit", "bonus_next": "" if maxed else _hq_bonus_text(rs, kind, to), "levels": levels,
			"cost_text": "" if maxed else Money.format_short(cost), "hours_text": "" if maxed else _hours_text(rs.hq_hours(to)),
			"can": not maxed and not busy and st.level() >= need_lvl and st.cash() >= cost, "note": note, "building": building,
			"ratio": 1.0 - float(int(hq["upgrade_left"])) / float(maxi(rs.hq_hours(int(hq["upgrade_to"])), 1)) if building else 0.0,
			"label": "CONSTRUIRE" if lvl == 0 and place.is_empty() else "AMÉLIORER"})
	return out


## Lignes d'un bâtiment pour l'écran Entreprises : produit en cours et avancement, ou ligne verrouillée (niveau requis).
func _company_lines(rs: Ruleset, b: Dictionary) -> Array:
	var def: Dictionary = rs.building(str(b["type"]))
	var out: Array = []
	var max_lines: int = rs.lines_for(def, rs.building_max_level())
	var have: Array = b["lines"]
	for li in max_lines:
		if li >= have.size():
			var need: int = 1
			while need < rs.building_max_level() and rs.lines_for(def, need) <= li:
				need += 1
			out.append({"index": li, "locked": true, "unlock_level": need})
			continue
		var ld: Dictionary = have[li]
		if rs.is_sales(def):
			var sale: Dictionary = ld.get("sale", {})
			if sale.is_empty():
				out.append({"index": li, "locked": false, "product": "Aucune vente", "status": "Libre", "ratio": 0.0, "running": false})
			else:
				out.append({"index": li, "locked": false, "product": rs.product_name(str(sale["product"])), "status": "En vente · %d/%d vendus" % [int(sale["qty"]) - int(sale["left"]), int(sale["qty"])],
					"ratio": float(int(sale["qty"]) - int(sale["left"])) / float(maxi(int(sale["qty"]), 1)), "running": true})
			continue
		var q: Array = ld["queue"]
		var product: String = "Aucune commande"
		var status: String = "Inactive"
		var ratio: float = 0.0
		if not q.is_empty():
			var rc: Dictionary = rs.recipe_at(def, int((q[0] as Dictionary)["recipe"]))
			var names: PackedStringArray = PackedStringArray()
			for o in rc["outputs"]:
				names.append(rs.product_name(str((o as Dictionary)["product"])))
			product = ", ".join(names)
			if bool(ld["running"]):
				ratio = float(int(ld["progress"])) / float(maxi(int(rc["cycle_hours"]), 1))
				status = "En production · %d/%d h" % [int(ld["progress"]), int(rc["cycle_hours"])]
			else:
				status = "En pause"
		out.append({"index": li, "locked": false, "product": product, "status": status, "ratio": ratio, "running": bool(ld["running"])})
	return out


func _companies_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var ents: Array = []
	for e in st.enterprises:
		var ed: Dictionary = e
		var blds: Array = []
		for b in st.buildings:
			var bd: Dictionary = b
			if int(bd["enterprise_id"]) != int(ed["id"]):
				continue
			var info: Dictionary = _building_info(rs, st, bd)
			info["parcel_id"] = int(bd["parcel_id"])
			info["level"] = int(bd["level"])
			info["lines"] = _company_lines(rs, bd)
			blds.append(info)
		var bare: Array = []
		for pid in st.parcels_of(int(ed["id"])):
			if st.building_on(int(pid)).is_empty() and _parcels_by_id.has(pid):
				var pc: Dictionary = _parcels_by_id[pid]
				bare.append({"parcel_id": int(pid), "name": "Parcelle n° %d · %s" % [int(pid), str((_world["regions"][int(pc["region"])] as Dictionary)["name"])]})
		ents.append({"id": int(ed["id"]), "name": str(ed["name"]), "family_id": str(ed["family"]), "color": _family_color(str(ed["family"])),
			"parcel_count": st.parcels_of(int(ed["id"])).size(), "buildings": blds, "bare": bare})
	var stock: Array = []
	for p in rs.products:
		var pd: Dictionary = p
		var qty: int = st.stock(str(pd["id"]))
		if qty > 0:
			stock.append({"id": str(pd["id"]), "name": str(pd["name"]), "qty": qty,
				"price_text": Money.format_short(MarketRules.price_cents(rs, st, SEED, str(pd["id"]))),
				"value_text": Money.format_short(MarketRules.sale_cents(rs, st, SEED, str(pd["id"]), qty))})
	return {"cash_text": Money.format_short(st.cash()), "enterprises": ents, "stock": stock}


func _open_panel() -> void:
	var st: GameState = _state()
	if not st.has_society():
		_hud.toast("Fonde d'abord ta société.")
		return
	_close_panel()
	_panel = CompaniesPanel.new()
	add_child(_panel)
	_panel.closed.connect(_close_panel)
	_panel.sell_pressed.connect(_on_sell_pressed)
	_panel.locate_pressed.connect(func(pid: int) -> void:
		_close_panel()
		_open_parcel_view(pid))
	_panel.refresh(_companies_info(st))


func _close_panel() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


func _refresh_panels(st: GameState) -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.refresh(_companies_info(st))
	if _market_panel != null and is_instance_valid(_market_panel):
		_market_panel.refresh(_market_info(st))
	if _emp_panel != null and is_instance_valid(_emp_panel):
		_emp_panel.refresh(_employees_info(st))
	if _parcel_view != null and is_instance_valid(_parcel_view):
		_parcel_view.refresh(_parcel_view_info(st, _parcel_view_id))
		_update_parcel_nav(st)


func _product_cours(rs: Ruleset, st: GameState, id: String) -> Dictionary:
	var price: int = MarketRules.price_cents(rs, st, SEED, id)
	var hist := PackedFloat32Array()
	for v in (st.market.get(id, {}) as Dictionary).get("hist", []):
		hist.append(float(v))
	hist.append(float(price))
	var change: float = 0.0
	if hist.size() >= 2 and hist[0] > 0.0:
		change = (float(price) / hist[0] - 1.0) * 100.0
	return {"price": price, "hist": hist, "change": change}


func _family_filters() -> Array:
	var out: Array = []
	for f in EmployeeRules.FAMILIES:
		out.append({"id": f, "name": DataRegistry.ruleset.family_name(f), "color": _family_color(f)})
	return out


func _market_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var offers_p: Array = []
	var offers_e: Array = []
	var mine: Array = []
	for l in st.listings:
		var ld: Dictionary = l
		var kind: String = str(ld["kind"])
		var total: int = ListingRules.total_cents(ld)
		if str(ld["seller"]) == "npc":
			if kind == "product":
				var ref: int = int(_product_cours(rs, st, str(ld["product"]))["price"])
				var small: int = mini(10, int(ld["qty"])) * int(ld["unit_cents"])
				offers_p.append({"listing_id": int(ld["id"]), "family": rs.product_family(str(ld["product"])), "price_cents": int(ld["unit_cents"]), "name": rs.product_name(str(ld["product"])), "seller": str(ld["seller_name"]), "qty": int(ld["qty"]),
					"unit_text": Money.format_short(int(ld["unit_cents"])), "total_text": Money.format_short(total),
					"delta_pct": (float(ld["unit_cents"]) / float(maxi(ref, 1)) - 1.0) * 100.0, "affordable": st.cash() >= total, "left_text": _npc_left_text(st),
					"small_text": Money.format_short(small), "small_affordable": st.cash() >= small})
			else:
				var emp: Dictionary = ld["employee"]
				var card: Dictionary = _employee_card(rs, st, emp)
				var val: int = EmployeeRules.value_cents(rs, emp)
				card["listing_id"] = int(ld["id"])
				card["price_cents"] = total
				card["seller"] = str(ld["seller_name"])
				card["left_text"] = _npc_left_text(st)
				card["price_text"] = Money.format_short(total)
				card["delta_pct"] = (float(total) / float(maxi(val, 1)) - 1.0) * 100.0
				card["affordable"] = st.cash() >= total and st.employees.size() < rs.max_employees(st.level()) and (int(card.get("manager_level", 0)) == 0 or st.level() >= rs.manager_min_level())
				offers_e.append(card)
		else:
			var title: String
			var detail: String
			if kind == "product":
				title = "%d × %s" % [int(ld["qty"]), rs.product_name(str(ld["product"]))]
				detail = "%s / u." % Money.format_short(int(ld["unit_cents"]))
			else:
				title = str((ld["employee"] as Dictionary)["name"])
				detail = "carte employé"
			mine.append({"family": rs.product_family(str(ld["product"])) if kind == "product" else str((ld["employee"] as Dictionary)["spec"]), "listing_id": int(ld["id"]), "kind": kind, "title": title, "detail": detail, "price_text": Money.format_short(total),
				"hours_left": maxi(int(ld.get("expires", st.tick)) - st.tick, 0), "left_text": "Expire dans %s" % _hours_text(maxi(int(ld.get("expires", st.tick)) - st.tick, 0))})
	var stock: Array = []
	for p in rs.products:
		var pd: Dictionary = p
		var qty: int = st.stock(str(pd["id"]))
		if qty > 0:
			var c: Dictionary = _product_cours(rs, st, str(pd["id"]))
			stock.append({"family": rs.product_family(str(pd["id"])), "price_cents": int(c["price"]), "id": str(pd["id"]), "name": str(pd["name"]), "qty": qty, "price_text": Money.format_short(int(c["price"])) + " / u.",
				"change_pct": float(c["change"]), "hist": c["hist"]})
	var team: Array = []
	for e in st.employees:
		team.append(_employee_card(rs, st, e))
	return {"cash_text": Money.format_short(st.cash()), "offers_products": offers_p, "offers_employees": offers_e, "stock": stock, "team": team,
		"my_listings": mine, "filters": _family_filters(), "count_text": "%d/%d" % [st.employees.size(), rs.max_employees(st.level())]}


func _open_market() -> void:
	_tut_flag("market")
	var st: GameState = _state()
	if not st.has_society():
		_hud.toast("Fonde d'abord ta société.")
		return
	_close_market()
	_market_panel = MarketPanel.new()
	add_child(_market_panel)
	_market_panel.closed.connect(_close_market)
	_market_panel.buy_pressed.connect(func(lid: int, qty: int) -> void:
		var res: CommandResult = Authority.submit(GameCommand.make("BuyListing", {"listing_id": lid, "qty": qty}))
		_hud.toast("Achat effectué !" if res.accepted else _reason_text(res.reason_code)))
	_market_panel.cancel_pressed.connect(func(lid: int) -> void: _send("CancelListing", {"listing_id": lid}, "Annonce retirée"))
	_market_panel.relist_pressed.connect(_ask_relist)
	_market_panel.sell_product_pressed.connect(_ask_price_product)
	_market_panel.sell_employee_pressed.connect(_ask_price_employee)
	_market_panel.refresh(_market_info(st))


func _close_market() -> void:
	if _market_panel != null and is_instance_valid(_market_panel):
		_market_panel.queue_free()
	_market_panel = null


## Les offres PNJ sont renouvelées chaque jour de jeu (à minuit).
func _npc_left_text(st: GameState) -> String:
	return "Renouvelée dans %s" % _hours_text(24 - st.tick % 24)


func _ask_relist(listing_id: int) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var l: Dictionary = _state().listing(listing_id)
	if l.is_empty():
		return
	var is_emp: bool = str(l["kind"]) == "employee"
	var ref: int = EmployeeRules.value_cents(rs, l["employee"]) if is_emp else int(_product_cours(rs, _state(), str(l["product"]))["price"])
	_show_price_dialog({"title": "NOUVEAU PRIX", "subtitle": "Remise en vente pour %d h avec le prix choisi." % ListingRules.LISTING_HOURS,
		"ref_cents": ref, "qty_max": 0, "ref_label": "AU COURS" if not is_emp else "À LA VALEUR ESTIMÉE"}, func(unit: int, _q: int) -> void:
			_send("RelistListing", {"listing_id": listing_id, "price_cents": unit}, "Annonce remise en vente !"))


## Fenêtre de prix pour une matière première puis commande ListProduct.
func _ask_price_product(product_id: String) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	var qty: int = st.stock(product_id)
	if qty <= 0:
		return
	_show_price_dialog({"title": "VENDRE · %s" % rs.product_name(product_id), "subtitle": "Tu as %d en stock. Fixe ton prix : les acheteurs comparent au cours." % qty,
		"ref_cents": MarketRules.price_cents(rs, st, SEED, product_id), "qty_max": qty}, func(unit: int, q: int) -> void:
			_send("ListProduct", {"product": product_id, "qty": q, "unit_cents": unit}, "Annonce publiée !"))


func _ask_price_employee(employee_id: int) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var e: Dictionary = _state().employee(employee_id)
	if e.is_empty():
		return
	_show_price_dialog({"title": "VENDRE · %s" % str(e["name"]), "subtitle": "Carte %s · valeur estimée %s. Fixe ton prix." % [str(e["rarity"]), Money.format_short(EmployeeRules.value_cents(rs, e))],
		"ref_cents": EmployeeRules.value_cents(rs, e), "qty_max": 0, "ref_label": "À LA VALEUR ESTIMÉE"}, func(unit: int, _q: int) -> void:
			_send("ListEmployee", {"employee_id": employee_id, "price_cents": unit}, "Carte mise en vente !"))


func _show_price_dialog(cfg: Dictionary, on_ok: Callable) -> void:
	if _price_dialog != null and is_instance_valid(_price_dialog):
		_price_dialog.queue_free()
	var d := PriceDialog.new()
	_price_dialog = d
	add_child(d)
	d.setup(cfg)
	d.cancelled.connect(func() -> void: d.queue_free())
	d.confirmed.connect(func(unit: int, q: int) -> void:
		d.queue_free()
		on_ok.call(unit, q))


## Choix du produit fini à mettre en vente sur un emplacement, puis du prix et de la quantité.
func _pick_sale_product(line: int) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	var sections: Array = []
	var sdef: Dictionary = rs.building(str(st.building_on(_parcel_view_id).get("type", "")))
	for pr in rs.products:
		var pid: String = str((pr as Dictionary)["id"])
		if rs.building_sells(sdef, pid) and st.stock(pid) > 0:
			sections.append({"title": str((pr as Dictionary)["name"]), "rows": [["En stock", str(st.stock(pid))], ["Cours", Money.format_short(MarketRules.price_cents(rs, st, SEED, pid)) + " / u."]],
				"buttons": [["pick:" + pid, "CHOISIR", UiTheme.GREEN]]})
	if sections.is_empty():
		_hud.toast("Aucun produit fini en stock.")
		return
	_close_info()
	_info_panel = InfoPanel.new("QUE VENDRE ?")
	add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.action_pressed.connect(func(id: String) -> void:
		var pid2: String = id.substr(5)
		_close_info()
		var q: int = _state().stock(pid2)
		_show_price_dialog({"title": "VENDRE · %s" % rs.product_name(pid2), "subtitle": "Aux clients PNJ de ce bâtiment : le prix et la qualité fixent la vitesse d'écoulement.",
			"ref_cents": MarketRules.price_cents(rs, _state(), SEED, pid2), "qty_max": q}, func(unit: int, qty: int) -> void:
				_send("StartSale", {"parcel_id": _parcel_view_id, "line": line, "product": pid2, "qty": qty, "unit_cents": unit}, "Vente lancée !")))
	_info_panel.show_sections(sections)


func _on_sell_pressed(product_id: String) -> void:
	_ask_price_product(product_id)


# --- Vue de la parcelle --------------------------------------------------------------------------

func _recipe_text(rs: Ruleset, def: Dictionary) -> String:
	if rs.is_sales(def):
		return "Vend tes produits finis aux clients PNJ"
	var recipe: Dictionary = def["recipe"]
	var ins: PackedStringArray = PackedStringArray()
	for i in recipe["inputs"]:
		ins.append("%d %s" % [int((i as Dictionary)["qty"]), rs.product_name(str((i as Dictionary)["product"]))])
	var outs: PackedStringArray = PackedStringArray()
	for o in recipe["outputs"]:
		outs.append("%d %s" % [int((o as Dictionary)["qty"]), rs.product_name(str((o as Dictionary)["product"]))])
	return "%s → %s · %d h" % [", ".join(ins) if not ins.is_empty() else "Rien", ", ".join(outs), int(recipe["cycle_hours"])]


func _parcel_view_info(st: GameState, pid: int) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var parcel: Dictionary = _parcels_by_id[pid]
	var regions: Array = _world["regions"]
	var rarity: String = str(parcel["rarity"])
	var eid: int = int(st.owners.get(pid, -1))
	var owner_family: String = str(st.enterprise(eid).get("family", ""))
	var info: Dictionary = {
		"id": pid, "title": "Parcelle n° %d" % pid, "region": str((regions[int(parcel["region"])] as Dictionary)["name"]),
		"biome": rs.biome_name(int(parcel["biome"])), "biome_color": _biome_color(int(parcel["biome"])),
		"family": rs.family_name(str(parcel["family"])), "family_color": _family_color(str(parcel["family"])),
		"family2": rs.family_name(str(parcel["family2"])) if str(parcel["family2"]) != "" else "", "family2_color": _family_color(str(parcel["family2"])),
		"rarity": rarity, "rarity_color": WorldMapView.RARITY_COLORS.get(rarity, UiTheme.GREY),
		"owner_text": str(st.enterprise(eid).get("name", "?")), "filters": _family_filters(), "built": false, "buildable": [], "pool": [],
		"owned": eid >= 0, "rows": _parcel_sheet_rows(rs, st, parcel), "price_text": Money.format_short(rs.parcel_price_cents(rarity)),
		"action": "owned", "blocked_text": "", "family_id": str(parcel["family"]) if eid < 0 else owner_family,
		"parcels": _owned_parcels_list(st, rs, pid),
	}
	if eid < 0:
		var act: Dictionary = _acquire_action(rs, st, parcel)
		info["action"] = act["action"]
		info["blocked_text"] = act["blocked_text"]
	var built: Dictionary = st.building_on(pid)
	if built.is_empty():
		var buildable: Array = []
		for fam in [str(parcel["family"]), str(parcel["family2"])]:
			if fam == "" or (eid >= 0 and fam != owner_family):
				continue
			for bdef in rs.buildings_for(fam):
				buildable.append({"id": str(bdef["id"]), "name": str(bdef["name"]), "level": int(bdef["unlock_level"]), "level_ok": int(bdef["unlock_level"]) <= st.level(),
					"available": bdef["recipe"] != null or rs.is_sales(bdef), "cost_text": Money.format_short(int(bdef["cost_cents"])), "affordable": st.cash() >= int(bdef["cost_cents"]),
					"recipe_text": _recipe_text(rs, bdef) if bdef["recipe"] != null or rs.is_sales(bdef) else "Bientôt disponible"})
		info["buildable"] = buildable
		info["stats"] = _stats_sections(rs, st, eid, {}, "") if eid >= 0 else []
		return info
	info["built"] = true
	var def: Dictionary = rs.building(str(built["type"]))
	var family: String = str(def["family"])
	var base: Dictionary = _building_info(rs, st, built)
	var level: int = int(built["level"])
	var mult: int = rs.building_output_permille(level)
	var team: Array = st.team_of(int(built["id"]))
	var yield_pm: int = EmployeeRules.team_yield_permille(rs, team, family)
	var upgrading: bool = int(built.get("upgrade_to", 0)) > 0
	var up_to: int = int(built.get("upgrade_to", 0))
	var left: int = int(built.get("upgrade_left", 0))
	var up_ratio: float = 0.0
	if upgrading:
		up_ratio = 1.0 - float(left) / float(maxi(rs.upgrade_hours(up_to), 1))
	var slots: int = rs.staff_slots(level)
	var n_assigned: int = 0
	for e0 in st.employees:
		if int((e0 as Dictionary)["assigned"]) == int(built["id"]):
			n_assigned += 1
	var recipes: Array = []
	var ridx: int = 0
	for r in rs.recipes_of(def):
		var ins: Array = []
		var in_names: PackedStringArray = PackedStringArray()
		for i2 in (r as Dictionary)["inputs"]:
			var pid2: String = str((i2 as Dictionary)["product"])
			ins.append({"name": rs.product_name(pid2), "need": int((i2 as Dictionary)["qty"]), "have": st.stock(pid2)})
		var outs: Array = []
		var names: PackedStringArray = PackedStringArray()
		for o in (r as Dictionary)["outputs"]:
			var q: int = int(round(float((o as Dictionary)["qty"]) * float(mult) / 1000.0))
			outs.append({"name": rs.product_name(str((o as Dictionary)["product"])), "qty": q, "id": str((o as Dictionary)["product"])})
			names.append("%d %s" % [q, rs.product_name(str((o as Dictionary)["product"]))])
		recipes.append({"idx": ridx, "title": "%s · %d h · ⚡%d" % [", ".join(names), int((r as Dictionary)["cycle_hours"]), rs.energy_cycle_cost(str(def["family"]), r)], "short": ", ".join(names),
			"inputs": ins, "outputs": outs, "cycle_hours": int((r as Dictionary)["cycle_hours"])})
		ridx += 1
	# lignes de production : employés, file de commandes, avancement
	var lines_out: Array = []
	var blockers: Array = []
	var per_day: Dictionary = {}
	var main_ratio: float = 0.0
	var any_running: bool = false
	var li: int = 0
	for ln in built["lines"]:
		var ld: Dictionary = ln
		var staff: Array = []
		for e1 in st.employees:
			var e1d: Dictionary = e1
			if int(e1d["assigned"]) == int(built["id"]) and int(e1d.get("line", 0)) == li:
				staff.append({"id": int(e1d["id"]), "name": str(e1d["name"]), "suspended": bool(e1d["suspended"]), "rarity_color": WorldMapView.RARITY_COLORS.get(str(e1d["rarity"]), UiTheme.GREY),
					"yield_text": "SUSPENDU" if bool(e1d["suspended"]) else "%d %%" % (EmployeeRules.team_yield_permille(rs, [e1d], family) / 10)})
		var team_l: Array = st.team_of_line(int(built["id"]), li)
		var y_l: int = EmployeeRules.team_yield_permille(rs, team_l, family)
		var queue_out: Array = []
		var oi: int = 0
		for od in ld["queue"]:
			var odd: Dictionary = od
			var rec: Dictionary = recipes[clampi(int(odd["recipe"]), 0, recipes.size() - 1)]
			queue_out.append({"index": oi, "recipe": int(odd["recipe"]), "title": str(rec["short"]), "inputs": rec["inputs"], "cycle_hours": int(rec["cycle_hours"]),
				"count_text": "en continu" if int(odd["left"]) < 0 and oi == (ld["queue"] as Array).size() - 1 else ("en continu, puis la suite" if int(odd["left"]) < 0 else "%d cycle%s" % [int(odd["left"]), "s" if int(odd["left"]) > 1 else ""]), "current": oi == 0})
			oi += 1
		var status_l: String
		var ratio_l: float = 0.0
		var running_l: bool = bool(ld["running"])
		var cur_out: String = ""
		if queue_out.is_empty():
			status_l = "File vide : ajoute une production"
		else:
			var cur_rec: Dictionary = recipes[int((queue_out[0] as Dictionary)["recipe"])]
			ratio_l = float(int(ld["progress"])) / float(int(cur_rec["cycle_hours"])) if running_l else 0.0
			if team_l.is_empty():
				status_l = "En pause · aucun employé sur cette ligne"
			elif running_l:
				status_l = "En production · %d/%d h" % [int(ld["progress"]), int(cur_rec["cycle_hours"])]
			else:
				status_l = "À l'arrêt · intrants manquants"
				var miss_inputs: bool = false
				for need0 in cur_rec["inputs"]:
					if int((need0 as Dictionary)["have"]) < int((need0 as Dictionary)["need"]):
						miss_inputs = true
				if not miss_inputs:
					var fam_l: String = str(def["family"])
					var raw_rec: Dictionary = rs.recipe_at(def, int((queue_out[0] as Dictionary)["recipe"]))
					var e_need: int = rs.energy_cycle_cost(fam_l, raw_rec)
					if EnergyRules.now_milli(rs, st, built) < e_need * 1000:
						status_l = "En attente d'énergie (%d requis)" % e_need
						blockers.append("Ligne %d : énergie insuffisante (%d/%d), elle se recharge toute seule" % [li + 1, EnergyRules.now_milli(rs, st, built) / 1000, e_need])
					else:
						status_l = "Entrepôt plein : vends ou agrandis l'entrepôt"
						blockers.append("Ligne %d : entrepôt plein, vends du stock ou améliore l'entrepôt" % (li + 1))
			if not team_l.is_empty():
				var first_o: Dictionary = (cur_rec["outputs"] as Array)[0]
				var amount: int = int(round(float(int(first_o["qty"])) * float(y_l) / 1000.0))
				cur_out = "≈ %d %s par cycle · rendement %d %%" % [amount, str(first_o["name"]), y_l / 10]
				per_day[str(first_o["name"])] = int(per_day.get(str(first_o["name"]), 0)) + int(round(float(amount) * 24.0 / float(maxi(int(cur_rec["cycle_hours"]), 1))))
				for need in cur_rec["inputs"]:
					if int((need as Dictionary)["have"]) < int((need as Dictionary)["need"]) and not running_l:
						blockers.append("Ligne %d : manque %s (%d/%d)" % [li + 1, str((need as Dictionary)["name"]), int((need as Dictionary)["have"]), int((need as Dictionary)["need"])])
			else:
				blockers.append("Ligne %d : aucun employé" % (li + 1))
		if running_l and not any_running:
			any_running = true
			main_ratio = ratio_l
		var can_add: bool = queue_out.size() < LocalAuthority.MAX_QUEUE
		lines_out.append({"index": li, "staff": staff, "queue": queue_out, "status": status_l, "running": running_l, "ratio": ratio_l, "output_text": cur_out,
			"can_add": can_add})
		li += 1
	var yield_text: String = "Niveau %d : production ×%.2f · %d ligne%s · %d poste%s" % [level, float(mult) / 1000.0, lines_out.size(), "s" if lines_out.size() > 1 else "", slots, "s" if slots > 1 else ""]
	var up: Dictionary = {}
	if level < rs.building_max_level() and not upgrading:
		var to: int = level + 1
		var cost: int = _upgrade_cost(rs, st, built, to)
		var lvl_ok: bool = st.level() >= rs.upgrade_min_player_level(to)
		var cash_ok: bool = st.cash() >= cost
		var note: String = "Production ×%.2f → ×%.2f · travaux %s" % [float(mult) / 1000.0, float(rs.building_output_permille(to)) / 1000.0, _hours_text(rs.upgrade_hours(to))]
		if not lvl_ok:
			note = "Niveau de société %d requis (tu es niveau %d)" % [rs.upgrade_min_player_level(to), st.level()]
		elif not cash_ok:
			note += " · fonds insuffisants"
		up = {"to_level": to, "cost_text": Money.format_short(cost), "ok": lvl_ok and cash_ok, "note": note}
	var looks: Array = ["Petit atelier.", "Atelier agrandi, cour plus large.", "Dépendance à gauche et plus de terrain exploité.", "Deuxième cheminée, clôture autour de la cour.", "Dépendance à droite et grand silo.",
		"Drapeau d'entreprise, bâtiment plus haut.", "Panneaux solaires sur le toit, terrain entièrement exploité.", "Troisième cheminée, deuxième silo, camion d'expédition.", "Antenne et balise radio.", "Siège d'entreprise : tour de verre, héliport."]
	var levels: Array = []
	for lv in range(1, rs.building_max_level() + 1):
		var lok: bool = st.level() >= rs.upgrade_min_player_level(lv)
		var lcost: int = _upgrade_cost(rs, st, built, lv)
		var is_next: bool = lv == level + 1 and not upgrading
		levels.append({"level": lv, "mult_text": "%.2f" % (float(rs.building_output_permille(lv)) / 1000.0), "min_level": rs.upgrade_min_player_level(lv),
			"hours_text": _hours_text(rs.upgrade_hours(lv)), "look": looks[mini(lv - 1, looks.size() - 1)],
			"current": lv == level, "reached": lv < level, "next": is_next, "building": upgrading and lv == up_to,
			"cost_text": Money.format_short(lcost) if lv > 1 else "—", "ok": is_next and lok and st.cash() >= lcost})
	var posts: Array = []
	for e in st.employees:
		var ed: Dictionary = e
		if int(ed["assigned"]) != int(built["id"]):
			continue
		posts.append({"id": int(ed["id"]), "name": str(ed["name"]), "rarity": str(ed["rarity"]), "rarity_color": WorldMapView.RARITY_COLORS.get(str(ed["rarity"]), UiTheme.GREY),
			"spec_name": rs.family_name(str(ed["spec"])), "spec_color": _family_color(str(ed["spec"])), "suspended": bool(ed["suspended"]), "line": int(ed.get("line", 0)),
			"skills_text": _skills_text(rs, ed),
			"yield_text": "SUSPENDU (salaire impayé)" if bool(ed["suspended"]) else "rendement %d %%" % (EmployeeRules.team_yield_permille(rs, [ed], family) / 10),
			"wage_text": "%s / jour" % Money.format_short(EmployeeRules.wage_cents_per_day(rs, ed))})
	while posts.size() < slots:
		posts.append({})
	var rows: Array = []
	var free_count: int = 0
	for e in st.employees:
		var ed2: Dictionary = e
		if EmployeeRules.is_manager(ed2) or int(ed2["assigned"]) == int(built["id"]):
			continue
		if int(ed2["assigned"]) == 0:
			free_count += 1
		var where: String = "libre"
		if int(ed2["assigned"]) != 0:
			where = "déplacé depuis un autre bâtiment"
			for b in st.buildings:
				if int((b as Dictionary)["id"]) == int(ed2["assigned"]):
					where = "à déplacer depuis : %s (parcelle n° %d)" % [str(rs.building(str((b as Dictionary)["type"]))["name"]), int((b as Dictionary)["parcel_id"])]
		rows.append({"id": int(ed2["id"]), "name": str(ed2["name"]), "rarity": str(ed2["rarity"]), "rarity_color": WorldMapView.RARITY_COLORS.get(str(ed2["rarity"]), UiTheme.GREY),
			"spec_name": rs.family_name(str(ed2["spec"])), "spec_color": _family_color(str(ed2["spec"])), "family": str(ed2["spec"]), "star": str(ed2["spec"]) == family, "from_building": int(ed2["assigned"]),
			"yield_pct": EmployeeRules.team_yield_permille(rs, [ed2], family) / 10, "where": where,
			"wage_text": "%s / jour" % Money.format_short(EmployeeRules.wage_cents_per_day(rs, ed2))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["yield_pct"]) > int(b["yield_pct"]))
	info["pool"] = rows
	info["energy_text"] = "Énergie %s" % EnergyRules.text(rs, st, built)
	info["energy_ratio"] = float(EnergyRules.now_milli(rs, st, built)) / float(maxi(EnergyRules.cap_milli(rs, built), 1))
	var hq_list: Array = _hq_info(rs, st, st.enterprise(int(st.owners.get(pid, -1))))
	var pads: Array = [{}, {}, {}]
	for hh in hq_list:
		var hd: Dictionary = hh
		if bool(hd["placed"]) and int(hd["parcel_id"]) == int(built["parcel_id"]):
			pads[int(hd["slot"])] = {"kind": hd["kind"], "name": hd["short"], "level": hd["level"], "working": any_running, "building": hd["building"], "ratio": hd["ratio"]}
	info["hq_pads"] = pads
	info["hq_list"] = hq_list
	info["building"] = {"building_id": int(built["id"]), "name": str(def["name"]), "level": level, "max_level": rs.building_max_level(), "status": str(base["status"]),
		"ratio": main_ratio, "running": any_running, "yield_text": yield_text, "upgrade": up, "levels": levels, "free_slots": slots - n_assigned, "posts": posts, "free_count": free_count,
		"team_text": "%d/%d postes" % [n_assigned, slots], "recipes": recipes, "lines": lines_out, "slots": slots,
		"upgrading": upgrading, "upgrade_to": up_to, "up_ratio": up_ratio, "upgrade_left_text": "reste %s" % _hours_text(left)}
	var stock_rows: Array = []
	var in_ids: Array = []
	var out_ids: Array = []
	for ln2 in built["lines"]:
		for od2 in (ln2 as Dictionary)["queue"]:
			var rec2: Dictionary = rs.recipe_at(def, int((od2 as Dictionary)["recipe"]))
			for i2 in rec2["inputs"]:
				in_ids.append(str((i2 as Dictionary)["product"]))
			for o2 in rec2["outputs"]:
				out_ids.append(str((o2 as Dictionary)["product"]))
	for pr in rs.products:
		var prid: String = str((pr as Dictionary)["id"])
		var q2: int = st.stock(prid)
		if q2 <= 0 and not in_ids.has(prid) and not out_ids.has(prid):
			continue
		stock_rows.append({"id": prid, "name": str((pr as Dictionary)["name"]), "qty": q2, "price_text": Money.format_short(MarketRules.price_cents(rs, st, SEED, prid)) + " / u.",
			"relation": "Produit ici" if out_ids.has(prid) else ("Consommé ici" if in_ids.has(prid) else ""), "rank": 0 if out_ids.has(prid) else (1 if in_ids.has(prid) else 2)})
	stock_rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["rank"]) < int(b["rank"]))
	info["stock"] = stock_rows
	var stock_total: int = 0
	for sr in stock_rows:
		stock_total += int((sr as Dictionary)["qty"])
	info["stock_total"] = stock_total
	if upgrading:
		blockers.clear()
		blockers.append("Travaux en cours : production arrêtée (%s)" % _hours_text(left))
	for post in posts:
		if not (post as Dictionary).is_empty() and bool((post as Dictionary)["suspended"]):
			blockers.append("Un employé est suspendu (salaire impayé)")
			break
	info["blockers"] = blockers
	info["contract_truck"] = _has_active_deal(rs, st, def)
	var day_parts: PackedStringArray = PackedStringArray()
	for k in per_day:
		day_parts.append("≈ %d %s / jour" % [int(per_day[k]), str(k)])
	info["stats"] = _stats_sections(rs, st, eid, built, ", ".join(day_parts) if not day_parts.is_empty() else "aucune")
	if rs.is_sales(def):
		_sales_info(info, rs, st, built)
	return info


## Un contrat actif concerne-t-il un produit fabriqué, consommé ou vendu par ce bâtiment ? (camion décoratif)
func _has_active_deal(rs: Ruleset, st: GameState, def: Dictionary) -> bool:
	for dv in st.society.get("deals", []):
		var d: Dictionary = dv
		if str(d["status"]) != "active":
			continue
		var pid: String = str(d["product"])
		if (rs.product(pid).get("sold_by", []) as Array).has(str(def["id"])):
			return true
		for r in rs.recipes_of(def):
			for io in (r as Dictionary)["outputs"] if str(d["role"]) == "seller" else (r as Dictionary)["inputs"]:
				if str((io as Dictionary)["product"]) == pid:
					return true
	return false


## Vue parcelle d'un bâtiment de vente : un emplacement par ligne, chacun vend un lot aux PNJ.
func _sales_info(info: Dictionary, rs: Ruleset, st: GameState, built: Dictionary) -> void:
	var def: Dictionary = rs.building(str(built["type"]))
	var lines_out: Array = []
	var busy: int = 0
	var total_left: int = 0
	var total_qty: int = 0
	var li: int = 0
	for ln in built["lines"]:
		var sale: Dictionary = (ln as Dictionary).get("sale", {})
		var e: Dictionary = {"index": li, "busy": not sale.is_empty()}
		if not sale.is_empty():
			busy += 1
			var pid: String = str(sale["product"])
			var ref: int = MarketRules.price_cents(rs, st, SEED, pid)
			var ratio: int = int(sale["unit_cents"]) * 1000 / maxi(ref, 1)
			var rate: int = int(Authority.current.call("sale_rate_milli", built, sale))
			total_left += int(sale["left"])
			total_qty += int(sale["qty"])
			e["product"] = rs.product_name(pid)
			e["qty"] = int(sale["qty"])
			e["left"] = int(sale["left"])
			e["ratio"] = float(int(sale["qty"]) - int(sale["left"])) / float(maxi(int(sale["qty"]), 1))
			e["price_text"] = "%s / unité (%s%d %% du cours)" % [Money.format_short(int(sale["unit_cents"])), "+" if ratio >= 1000 else "−", absi(ratio - 1000) / 10]
			e["earned_text"] = Money.format_short(int(sale["earned"]))
			if rate <= 0:
				e["speed_text"] = "Plus personne n'achète à ce prix : baisse-le"
				e["speed_ok"] = false
			else:
				var hours: int = int(ceil(float(sale["left"]) * 1000.0 / float(rate)))
				e["speed_text"] = "≈ %s unités / h · fin dans ≈ %s" % [str(snappedf(float(rate) / 1000.0, 0.1)), _hours_text(hours)]
				e["speed_ok"] = true
		lines_out.append(e)
		li += 1
	info["sales_lines"] = lines_out
	var sellable: Array = []
	for pr in rs.products:
		var prid: String = str((pr as Dictionary)["id"])
		if rs.building_sells(def, prid) and st.stock(prid) > 0:
			sellable.append({"id": prid, "name": str((pr as Dictionary)["name"]), "qty": st.stock(prid), "price_text": Money.format_short(MarketRules.price_cents(rs, st, SEED, prid)) + " / u."})
	info["sellable"] = sellable
	var b: Dictionary = info["building"]
	b["running"] = busy > 0
	b["status"] = "%d vente%s en cours" % [busy, "s" if busy > 1 else ""] if busy > 0 else "Aucune vente en cours"
	b["ratio"] = 1.0 - float(total_left) / float(maxi(total_qty, 1)) if total_qty > 0 else 0.0
	b["yield_text"] = "Niveau %d : vitesse de vente ×%.1f · %d emplacement%s · stockage %d (réservé : %d)" % [int(built["level"]), float(rs.sales_level_curve_permille(int(built["level"]))) / 1000.0, lines_out.size(), "s" if lines_out.size() > 1 else "", rs.sales_storage(def, int(built["level"])), total_left]
	info["blockers"] = []


## Fiches de statistiques de l'entreprise propriétaire d'une parcelle (données déjà existantes uniquement).
func _stats_sections(rs: Ruleset, st: GameState, eid: int, built: Dictionary, per_day_text: String) -> Array:
	var ent: Dictionary = st.enterprise(eid)
	var n_build: int = 0
	var levels_sum: int = 0
	var cycles: int = 0
	var staff: int = 0
	var wages: int = 0
	var bids: Array = []
	for b in st.buildings:
		var bd: Dictionary = b
		if int(bd["enterprise_id"]) != eid:
			continue
		n_build += 1
		levels_sum += int(bd["level"])
		cycles += int(bd.get("cycles", 0))
		bids.append(int(bd["id"]))
	for e in st.employees:
		if bids.has(int((e as Dictionary)["assigned"])):
			staff += 1
			wages += EmployeeRules.wage_cents_per_day(rs, e)
	var out: Array = [
		{"title": "Société", "rows": [["Nom", str(st.society.get("name", ""))], ["Niveau", str(st.level())], ["Trésorerie", Money.format_short(st.cash())]]},
		{"title": "Entreprise", "rows": [["Nom", str(ent.get("name", "?"))], ["Activité", rs.family_name(str(ent.get("family", "")))],
			["Parcelles", str(st.parcels_of(eid).size())], ["Bâtiments", str(n_build)], ["Niveaux cumulés", str(levels_sum)],
			["Employés affectés", str(staff)], ["Salaires", "%s / jour" % Money.format_short(wages)], ["Cycles de production terminés", str(cycles)]]},
	]
	if not built.is_empty():
		var def: Dictionary = rs.building(str(built["type"]))
		out.append({"title": "Ce bâtiment", "rows": [["Type", str(def["name"])], ["Niveau", "%d / %d" % [int(built["level"]), rs.building_max_level()]],
			["Cycles terminés", str(int(built.get("cycles", 0)))], ["Production estimée", per_day_text]]})
	return out


## Liste des parcelles de la société (menu « Parcelles » de la vue parcelle).
func _owned_parcels_list(st: GameState, rs: Ruleset, current: int) -> Array:
	var ids: Array = st.owners.keys()
	ids.sort()
	var out: Array = []
	for pid in ids:
		if not _parcels_by_id.has(pid):
			continue
		var parcel: Dictionary = _parcels_by_id[pid]
		var b: Dictionary = st.building_on(int(pid))
		var summary: String = "Terrain nu"
		if not b.is_empty():
			var upg: bool = int(b.get("upgrade_to", 0)) > 0
			summary = "%s · niveau %d · %s" % [str(rs.building(str(b["type"]))["name"]), int(b["level"]), "travaux" if upg else ("en production" if bool(b["running"]) and not st.team_of(int(b["id"])).is_empty() else "à l'arrêt")]
		var rar: String = str(parcel["rarity"])
		out.append({"id": int(pid), "title": "Parcelle n° %d" % int(pid), "region": str((_world["regions"][int(parcel["region"])] as Dictionary)["name"]),
			"rarity": rar, "rarity_color": WorldMapView.RARITY_COLORS.get(rar, UiTheme.GREY), "summary": summary, "current": int(pid) == current})
	return out


func _skills_text(rs: Ruleset, e: Dictionary) -> String:
	var skills: Dictionary = e["skills"]
	var fams: Array = EmployeeRules.FAMILIES.duplicate()
	fams.sort_custom(func(a: String, b: String) -> bool: return int(skills[a]) > int(skills[b]))
	var names: PackedStringArray = PackedStringArray()
	for f in fams.slice(0, 3):
		names.append("%s %d" % [rs.family_name(str(f)), int(skills[f])])
	return " · ".join(names)


func _parcel_nav(mode: int) -> Array:
	var world: Array = ["p:back", "Monde", UiIcon.Kind.MAP, "#ff4757"]
	var parcels: Array = ["p:parcels", "Parcelles", UiIcon.Kind.PIN, "#3d9bff"]
	if mode == 0:
		return [world, parcels, ["p:zone", "Terrain", UiIcon.Kind.HAMMER, "#4cd137"]]
	if mode == 1:
		return [world, parcels, ["p:build", "Construire", UiIcon.Kind.HAMMER, "#4cd137"], ["p:stats", "Entreprise", UiIcon.Kind.CHART, "#a55eea"]]
	return [world, parcels, ["p:production", "Production", UiIcon.Kind.FACTORY, "#ff9f1c"], ["p:team", "Employés", UiIcon.Kind.PERSON, "#1dd1a1"],
		["p:upgrade", "Améliorer", UiIcon.Kind.STAR, "#ffd32a"], ["p:stats", "Entreprise", UiIcon.Kind.CHART, "#a55eea"]]


func _parcel_mode(st: GameState, pid: int) -> int:
	if not st.owners.has(pid):
		return 0
	return 2 if not st.building_on(pid).is_empty() else 1


func _update_parcel_nav(st: GameState) -> void:
	if _parcel_view == null or not is_instance_valid(_parcel_view):
		return
	var mode: int = _parcel_mode(st, _parcel_view_id)
	if mode != _parcel_nav_mode or _parcel_nav_section != _parcel_view.section:
		_parcel_nav_mode = mode
		_parcel_nav_section = _parcel_view.section
		_hud.set_nav(_parcel_nav(mode), "p:" + _parcel_view.section)


## Ouvre la vue détaillée de n'importe quelle parcelle (possédée : interactive ; libre : consultation + acquisition).
func _open_parcel_view(pid: int) -> void:
	var st: GameState = _state()
	if not _parcels_by_id.has(pid):
		return
	_close_parcel_view()
	_parcel_view_id = pid
	_parcel_view = ParcelView.new()
	add_child(_parcel_view)
	move_child(_parcel_view, _hud.get_index())   # sous le HUD : barre du haut et menu restent visibles
	_parcel_view.build_pressed.connect(func(bid: String) -> void:
		var res: CommandResult = Authority.submit(GameCommand.make("BuildBuilding", {"parcel_id": _parcel_view_id, "building_id": bid}))
		_hud.toast("Bâtiment construit !" if res.accepted else _reason_text(res.reason_code)))
	_parcel_view.upgrade_pressed.connect(func() -> void:
		var res: CommandResult = Authority.submit(GameCommand.make("UpgradeBuilding", {"parcel_id": _parcel_view_id}))
		_hud.toast("Travaux lancés !" if res.accepted else _reason_text(res.reason_code)))
	_parcel_view.assign_pressed.connect(func(eid: int, line: int) -> void:
		var b: Dictionary = _state().building_on(_parcel_view_id)
		_send("AssignEmployee", {"employee_id": eid, "building_id": int(b.get("id", 0)), "line": line}, "Employé affecté !"))
	_parcel_view.unassign_pressed.connect(func(eid: int) -> void: _send("AssignEmployee", {"employee_id": eid, "building_id": 0}, "Employé libéré"))
	_parcel_view.hq_build_pressed.connect(func(slot: int, kind: String) -> void:
		var eid3: int = int(_state().owners.get(_parcel_view_id, -1))
		var res3: CommandResult = Authority.submit(GameCommand.make("UpgradeHq", {"enterprise_id": eid3, "kind": kind, "parcel_id": _parcel_view_id, "slot": slot}))
		_hud.toast("Chantier lancé !" if res3.accepted else _reason_text(res3.reason_code))
		if res3.accepted:
			_parcel_view.refresh(_parcel_view_info(_state(), _parcel_view_id))
			_parcel_view.set_section("hq"))
	_parcel_view.hq_upgrade_pressed.connect(func(kind: String) -> void:
		var eid4: int = int(_state().owners.get(_parcel_view_id, -1))
		_send("UpgradeHq", {"enterprise_id": eid4, "kind": kind}, "Travaux lancés !"))
	_parcel_view.sell_pressed.connect(_ask_price_product)
	_parcel_view.sale_start_pressed.connect(_pick_sale_product)
	_parcel_view.sale_cancel_pressed.connect(func(line: int) -> void:
		_send("CancelSale", {"parcel_id": _parcel_view_id, "line": line}, "Vente arrêtée : les invendus sont revenus en stock"))
	_parcel_view.queue_pressed.connect(func(line: int, recipe: int, count: int) -> void:
		_send("QueueProduction", {"parcel_id": _parcel_view_id, "line": line, "recipe": recipe, "count": count}, "Ajouté à la file"))
	_parcel_view.remove_order_pressed.connect(func(line: int, index: int) -> void:
		_send("RemoveOrder", {"parcel_id": _parcel_view_id, "line": line, "index": index}, "Commande retirée"))
	_parcel_view.parcel_picked.connect(func(pid2: int) -> void: _open_parcel_view(pid2))
	_parcel_view.action_pressed.connect(func(kind: String) -> void: _on_action_pressed(kind, _parcel_view_id))
	_parcel_view.section_changed.connect(func() -> void: _update_parcel_nav(_state()))
	_parcel_view.market_pressed.connect(func() -> void:
		_open_market()
		_market_panel.set_tab("employees"))
	_hud.set_parcel_mode(true)
	_parcel_nav_mode = _parcel_mode(st, pid)
	_parcel_view.refresh(_parcel_view_info(st, pid))
	_parcel_nav_section = _parcel_view.section
	_hud.set_nav(_parcel_nav(_parcel_nav_mode), "p:" + _parcel_view.section)


## Quitte la vue détaillée. `back_to_sheet` : retour à la carte avec la fiche de la parcelle rouverte
## (la carte n'a jamais été modifiée : zoom, région et sélection sont conservés).
func _close_parcel_view(back_to_sheet: bool = false) -> void:
	var pid: int = _parcel_view_id
	if _parcel_view != null and is_instance_valid(_parcel_view):
		_parcel_view.queue_free()
		_hud.set_parcel_mode(false)
		_hud.set_nav(Hud.NAV)
	_parcel_view = null
	_parcel_view_id = -1
	if back_to_sheet and pid >= 0 and _parcels_by_id.has(pid):
		_hud.set_back_visible(_open_region_index >= 0)
		_selected_parcel = pid
		_on_parcel_selected(_parcels_by_id[pid])


# --- Employés ---------------------------------------------------------------------------------

## Coût d'amélioration affiché : réduit par le manager de l'entreprise (même règle que l'autorité).
func _upgrade_cost(rs: Ruleset, st: GameState, built: Dictionary, to_level: int) -> int:
	var c: int = rs.upgrade_cost_cents(rs.building(str(built["type"])), to_level)
	var cut: int = EmployeeRules.manager_bonus_permille(rs, st.manager_of(int(built["enterprise_id"])), "upgrade_cost")
	return c * (1000 - mini(cut, 500)) / 1000


func _employee_card(rs: Ruleset, st: GameState, e: Dictionary) -> Dictionary:
	var spec: String = str(e["spec"])
	var skills: Dictionary = e["skills"]
	var names: PackedStringArray = PackedStringArray()
	var fams: Array = EmployeeRules.FAMILIES.duplicate()
	fams.sort_custom(func(a: String, b: String) -> bool: return int(skills[a]) > int(skills[b]))
	for f in fams.slice(0, 3):
		names.append("%s %d" % [rs.family_name(str(f)), int(skills[f])])
	var assignment: String = "Libre : à affecter à un bâtiment"
	var assigned: bool = false
	if int(e["assigned"]) != 0:
		for b in st.buildings:
			if int((b as Dictionary)["id"]) == int(e["assigned"]):
				assignment = "%s · parcelle n° %d" % [str(rs.building(str((b as Dictionary)["type"]))["name"]), int((b as Dictionary)["parcel_id"])]
				assigned = true
	var mlevel: int = EmployeeRules.manager_level(rs, e)
	var bonus_text: String = ""
	if mlevel > 0:
		assignment = "Manager libre : à affecter à une entreprise"
		assigned = false
		if int(e.get("enterprise", 0)) != 0:
			assignment = "Manager de : %s" % str(st.enterprise(int(e["enterprise"])).get("name", "?"))
			assigned = true
		var bp: Dictionary = rs.employees["manager"]["bonus_permille_per_level"]
		bonus_text = "Production +%d %% · Ventes +%d %% · Coûts −%d %%" % [mlevel * int(bp["production"]) / 10, mlevel * int(bp["sales"]) / 10, mlevel * int(bp["upgrade_cost"]) / 10]
	if bool(e["suspended"]):
		assignment = "SUSPENDU (salaire impayé)"
	return {
		"manager_level": mlevel, "bonus_text": bonus_text,
		"id": int(e["id"]), "name": str(e["name"]), "rarity": str(e["rarity"]),
		"rarity_color": WorldMapView.RARITY_COLORS.get(str(e["rarity"]), UiTheme.GREY),
		"family": spec, "value_cents": EmployeeRules.value_cents(rs, e), "age": int(e["age"]), "spec_name": rs.family_name(spec), "spec_color": _family_color(spec),
		"skills_text": " · ".join(names), "assignment": assignment, "assigned": assigned,
		"wage_text": "%s / jour" % Money.format_short(EmployeeRules.wage_cents_per_day(rs, e)), "seller": "",
		"value_text": Money.format_short(EmployeeRules.value_cents(rs, e)),
		"price_text": Money.format_short(EmployeeRules.pool_price_cents(rs, e)),
		"affordable": st.cash() >= EmployeeRules.pool_price_cents(rs, e) and st.employees.size() < rs.max_employees(st.level()) and (mlevel == 0 or st.level() >= rs.manager_min_level()),
	}


func _employees_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var team: Array = []
	for e in st.employees:
		team.append(_employee_card(rs, st, e))
	return {"count_text": "%d/%d employés" % [st.employees.size(), rs.max_employees(st.level())], "team": team, "filters": _family_filters()}


func _open_employees() -> void:
	var st: GameState = _state()
	if not st.has_society():
		_hud.toast("Fonde d'abord ta société.")
		return
	_close_employees()
	_emp_panel = EmployeesPanel.new()
	add_child(_emp_panel)
	_emp_panel.closed.connect(_close_employees)
	_emp_panel.market_pressed.connect(func() -> void:
		_close_employees()
		_open_market()
		_market_panel.set_tab("employees"))
	_emp_panel.sell_pressed.connect(_ask_price_employee)
	_emp_panel.assign_pressed.connect(_on_assign_request)
	_emp_panel.unassign_pressed.connect(func(id: int) -> void:
		if EmployeeRules.is_manager(_state().employee(id)):
			_send("AssignManager", {"employee_id": id, "enterprise_id": 0}, "Manager libéré")
		else:
			_send("AssignEmployee", {"employee_id": id, "building_id": 0}, "Employé libéré"))
	_emp_panel.picker_chosen.connect(_on_picker_chosen)
	_emp_panel.refresh(_employees_info(st))


func _close_employees() -> void:
	if _emp_panel != null and is_instance_valid(_emp_panel):
		_emp_panel.queue_free()
	_emp_panel = null


func _send(type: String, payload: Dictionary, ok_text: String) -> void:
	var result: CommandResult = Authority.submit(GameCommand.make(type, payload))
	_hud.toast(ok_text if result.accepted else _reason_text(result.reason_code))


func _on_assign_request(employee_id: int) -> void:
	var st: GameState = _state()
	var rs: Ruleset = DataRegistry.ruleset
	var choices: Array = []
	if EmployeeRules.is_manager(st.employee(employee_id)):
		for en in st.enterprises:
			var end: Dictionary = en
			choices.append(["m:%d:%d" % [employee_id, int(end["id"])], "%s (%s)" % [str(end["name"]), rs.family_name(str(end["family"]))]])
		if choices.is_empty():
			_hud.toast("Fonde d'abord une entreprise.")
			return
		_emp_panel.show_picker("Manager de…", choices)
		return
	for b in st.buildings:
		var bd: Dictionary = b
		choices.append(["%d:%d" % [employee_id, int(bd["id"])], "%s · parcelle n° %d (%d/%d)" % [str(rs.building(str(bd["type"]))["name"]), int(bd["parcel_id"]), st.team_of(int(bd["id"])).size(), rs.staff_slots(int(bd["level"]))]])
	if choices.is_empty():
		_hud.toast("Construis d'abord un bâtiment.")
		return
	_emp_panel.show_picker("Affecter à…", choices)


func _on_picker_chosen(choice_id: String) -> void:
	var parts: PackedStringArray = choice_id.split(":")
	if parts[0] == "m":
		_send("AssignManager", {"employee_id": int(parts[1]), "enterprise_id": int(parts[2])}, "Manager affecté")
		return
	_send("AssignEmployee", {"employee_id": int(parts[0]), "building_id": int(parts[1])}, "Employé affecté")
