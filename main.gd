extends Control
## Scène principale : la carte du monde en plein écran + le HUD par-dessus.
## Ce script relie la carte, le HUD et l'autorité : l'interface n'écrit jamais l'état, elle
## envoie des commandes (FoundSociety, AcquireParcel...) et se met à jour avec les événements.

var SEED: int = 2026   # en ligne : la graine du monde est celle du serveur
const SAVE_PATH: String = "user://empire_save.json"
const WORLD_LOADING := preload("res://empire/ui/loading/world_loading.tscn")
const WORLD_EVENTS := [
	"ParcelSalesChanged", "ParcelSalePublished", "ParcelAuctionNotice", "LandBidPlaced", "LandBidReleased", "LandAuctionsChanged", "ParcelCeded", "ParcelOwnerChanged",
	"SocietyFounded", "EnterpriseCreated", "ParcelAcquired", "CashChanged", "GameReset",
	"BuildingBuilt", "ProductionDone", "ProductSold", "XpGained", "LevelUp", "MarketTick",
	"EmployeeHired", "ListingCreated", "ListingCancelled", "ListingExpired", "ListingRelisted",
	"ListingBought", "ListingSold", "EmployeeAssigned", "ManagerAssigned", "BuildingUpgraded",
	"UpgradeStarted", "HqUpgradeStarted", "HqUpgraded", "CheckedIn", "DailyClaimed",
	"MissionClaimed", "RecruitRevealSeen", "SaleStarted", "SaleCancelled", "SaleDone", "DealUpdated", "DealDelivered",
	"DealEnded", "DealSkipped", "ProductionChanged", "ProductionQueued", "EmployeeDismissed", "ProductionOrderDone",
	"AdminNotice", "AdministrationChanged", "WagesPaid", "WagesUnpaid", "TrainingStarted", "TrainingDone", "RemoteSynced"
]

var is_ready: bool = false

var _world: Dictionary = {}
var _parcels_by_id: Dictionary = {}
var _plots_by_continent: Dictionary = {}   # nombre total de parcelles, pour les étiquettes du globe
var _map: WorldMapView
var _globe: GlobeView
var _last_continent := ""
var _veil: ColorRect   # fondu entre le globe, un continent et une parcelle
var _veil_tween: Tween
var _picker: ServerPicker
var _worlds: Array = []   # mondes connus, voir ServerPicker
static var _world_entered := false   # choix déjà proposé depuis le lancement
var _chat: ChatDock
var _hud: Hud
var _loading: WorldLoadingScreen
var _startup_ink: AtlasInk
var _graphics_jobs: Array[Callable] = []
var _common_graphics_count := 0
var _graphics_error := ""
var _selected_parcel: int = -1
var _bought_parcel := -1   # achat fait depuis la carte : sa fiche annonce la réussite
var _founding: FoundingDialog = null
const ParcelVisuals := preload("res://empire/ui/parcel_visuals.gd")
var _stocks: StockPanel
var _panel: CompaniesPanel = null
var _window_layer: CanvasLayer = null
var _market_panel: MarketPanel = null
var _parcel_view: ParcelView = null
var _parcel_view_id: int = -1
var _activity_slot := 0
var _return_to_properties: Dictionary = {}
var _parcel_nav_mode: int = -1
var _parcel_nav_section: String = ""
var _return_stack: Array = []
var _search: SearchBar = null
var _activity_popup: ActivityPopup = null    # petite fenêtre « Productions » ou « Ventes »
var _activity: Array = []                    # lignes de la société, calculées quand l'état du jeu change
var _activity_memory := {}                   # temps restants déjà vus, voir ActivityFeed
var _search_layer: CanvasLayer = null
var _search_parcel_index: Array = []   # index des données stables (types de parcelles), construit une fois
var _emp_panel: EmployeesPanel = null
const WorkOrder := preload("res://empire/ui/work_order.gd")
const DemolitionOrder := preload("res://empire/ui/demolition_order.gd")
var _demolitions_pending := {}   # un seul envoi par parcelle, catégorie et emplacement
const ParcelAuction := preload("res://empire/core/game/parcel_auction.gd")
const WorkMaterials := preload("res://empire/core/game/work_materials.gd")
var _info_panel: InfoPanel = null
var _boost_layer: CanvasLayer
var _boost_pending := false
var _store: StoreFront              # vente en euros, en ligne seulement
var _shop_pending := ""
const RecruitReveal := preload("res://empire/ui/recruit_reveal.gd")
const GIFT_MISSION := "first_employee"
const GIFT_RECEIPT := "mission:" + GIFT_MISSION
var _reward_view: RecruitReveal
var _reward_layer: CanvasLayer
var _gift_wait := false
var _offline_report: Dictionary = {}
var _missions_dock: MissionsDock = null
var _tut_flags: Dictionary = {}
var _last_checkin_sent: String = ""
var _clock_last: int = 0
var _relogin_open: bool = false
var _verification_open := false
var _email_reminder: Button
var _ranking_metric := "level"
var _ranking_player := -1


func _ready() -> void:
	UiTheme.install_symbol_font()
	_audio = GameAudio.of(get_tree())
	_notices = LocalNotices.new()
	_notices.clear()                  # celles de la dernière fois : le jeu est de nouveau ouvert
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	GameSettings.apply_ui_scale(get_window())
	var back := ColorRect.new()
	back.color = Color("#1b3a5c")
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(back)
	_open_loading()
	for frame in 2:
		await get_tree().process_frame
		if not is_inside_tree() or is_queued_for_deletion():
			return
	_queue_common_graphics()
	var server_url: String = _online_url()
	if server_url != "":
		await _enter_online(server_url)
		if not is_inside_tree() or is_queued_for_deletion():
			return
		if not await _check_entry(Authority.current as RemoteAuthority):
			return
	_start()


func _open_loading() -> void:
	if is_instance_valid(_loading):
		return
	_loading = WORLD_LOADING.instantiate()
	add_child(_loading)


## Garde le même écran, y compris le message et son temporisateur, depuis le démarrage.
func use_loading_screen(screen: WorldLoadingScreen) -> void:
	_loading = screen


func _close_loading() -> void:
	if is_instance_valid(_loading):
		_loading.stop()
		_loading.queue_free()
		_loading = null
	_audio.start_music()


# --- Monde en ligne ------------------------------------------------------------------------------

## Le jeu est un monde en ligne persistant : adresse = --server, EMPIRE_SERVER, réglage server_url ou `empire/data/online.json`.
## Vide seulement pour `--solo` (développement) et pour les outils de test, qui coupent `Authority.online_default`.
## Le serveur choisi sur cet appareil est retenu avec la session ; il ne vaut que pour la même adresse d'origine.
func _online_url() -> String:
	var home: String = Authority.online_url()
	var saved := _read_session()
	var picked := str(saved.get("server_url", ""))
	return picked if home != "" and str(saved.get("home", "")) == home and ServerPicker.trusted(picked) else home


const SESSION_PATH: String = "user://online_session.json"


func _load_session(url: String) -> Dictionary:
	var saved := _read_session()
	return saved if str(saved.get("server_url", "")) == url else {}


func _read_session() -> Dictionary:
	var f: FileAccess = FileAccess.open(SESSION_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


## Garde seulement le pseudo et le jeton de session de cet appareil (jamais le mot de passe) : le monde se rouvre sans reconnexion.
func _save_session(url: String, remote: RemoteAuthority) -> void:
	if remote.token == "":
		return
	var f: FileAccess = FileAccess.open(SESSION_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"server_url": url, "home": Authority.online_url(), "username": remote.username, "token": remote.token}))


func _clear_session() -> void:
	if FileAccess.file_exists(SESSION_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_PATH))


func _cmd_arg(name: String) -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = args.find(name)
	return args[i + 1] if i >= 0 and i + 1 < args.size() else ""


func _enter_online(url: String, known: Dictionary = {}) -> void:
	var remote: RemoteAuthority = Authority.use_remote(url)
	remote.update_required.connect(_show_update)
	var saved: Dictionary = known
	if saved.is_empty() and _cmd_arg("--user") == "":
		saved = _load_session(url)
	var prefill: String = str(saved.get("username", ""))
	var notice: String = ""
	if not saved.is_empty():
		var out: Dictionary = await remote.resume(prefill, str(saved.get("token", "")))
		if not is_inside_tree() or is_queued_for_deletion():
			return
		if bool(out["ok"]):
			return
		if str(out["error"]) == "server_unreachable" and url != Authority.online_url():
			await _enter_online(Authority.online_url(), saved)   # le serveur choisi ne répond pas : la même session ouvre celui d'origine
			return
		if str(out["error"]) == "server_unreachable":
			notice = LoginScreen.reason_text("server_unreachable")
		elif str(out["error"]) == "protocol_incompatible" or str(out["error"]) == "client_outdated":
			notice = LoginScreen.reason_text("protocol_incompatible")   # la session reste gardée pour la nouvelle version
		else:
			_clear_session()
	_close_loading()
	await _show_login(remote, prefill, notice)
	_save_session(url, remote)
	_open_loading()


## Version refusée par le serveur : un seul écran, par-dessus tout le reste.
func _show_update() -> void:
	if get_node_or_null("UpdateScreen") == null:
		var screen := UpdateScreen.new()
		screen.name = "UpdateScreen"
		add_child(screen)


func _show_login(remote: RemoteAuthority, prefill: String = "", notice: String = "") -> void:
	_close_panel()
	_return_to_properties = {}
	if _popup() != null:
		_popup().close()
	var login_layer := CanvasLayer.new()
	login_layer.layer = 100
	add_child(login_layer)
	var login := LoginScreen.new()
	login_layer.add_child(login)
	login.setup(remote, _cmd_arg("--user") if _cmd_arg("--user") != "" else prefill)
	if not is_ready:
		login.loading_changed.connect(func(active: bool) -> void:
			login_layer.visible = not active
			if active:
				_open_loading()
			else:
				_close_loading())
	if notice != "":
		login.set_notice(notice)
	if _cmd_arg("--user") != "" and _cmd_arg("--password") != "":
		login.auto_submit(_cmd_arg("--user"), _cmd_arg("--password"), OS.get_cmdline_user_args().has("--register"), {"email":_cmd_arg("--email"),"company_name":_cmd_arg("--company")})
	await login.entered
	login_layer.queue_free()


func _check_entry(remote: RemoteAuthority) -> bool:
	if not remote.account.get("blocked", false) and not remote.account.get("needs_email", false):
		return true
	while is_inside_tree():
		_close_loading()
		var answer := await remote.open_account_form("verify")
		if answer.get("logout", false):
			break
		if not is_ready:
			_open_loading()
		var details := await remote.refresh_account()
		while details.get("error") == "server_unreachable":
			await get_tree().create_timer(2.0).timeout
			details = await remote.refresh_account()
		if not details.get("ok", false):
			break
		if remote.account.get("blocked", false):
			continue
		if remote.account.get("needs_email", false) and not answer.get("done", false):
			continue
		var restored := await remote.resume(remote.username, remote.token)
		while restored.get("error") == "server_unreachable":
			await get_tree().create_timer(2.0).timeout
			restored = await remote.resume(remote.username, remote.token)
		if not restored.get("ok", false):
			break
		if not remote.account.get("blocked", false):
			return true
	_close_loading()
	_clear_session()
	get_tree().reload_current_scene.call_deferred()
	return false


func _on_verification_required() -> void:
	if _verification_open or _relogin_open:
		return
	_verification_open = true
	var remote := Authority.current as RemoteAuthority
	if remote._form_active:
		await remote.form_closed
	var fresh := await remote.refresh_account()
	if not fresh.get("ok", false):
		_verification_open = false
		_on_session_lost()
		return
	var allowed := await _check_entry(remote)
	_verification_open = false
	if allowed:
		remote.resume_live()
		_refresh_all()


func _settings_account() -> void:
	var remote := Authority.current as RemoteAuthority
	var result := await remote.open_account_form("settings")
	if result.get("error"):
		_hud.toast(str(result.error))
	else:
		await remote.refresh_account()
		_save_session(remote.base_url, remote)
		await remote.refresh_profiles()
		await remote._sync(-1, false)


func _refresh_reminder() -> void:
	if not is_instance_valid(_email_reminder):
		return
	var data := (Authority.current as RemoteAuthority).account
	var pending: bool = not data.is_empty() and not data.get("email")
	_email_reminder.visible = pending and not (is_instance_valid(_parcel_view) and _parcel_view.mobile_landscape())
	if pending:
		var seconds := int(float(data.due_ms) / 1000.0)
		var local: String
		if OS.has_feature("web"):
			local = str(JavaScriptBridge.eval("new Date(%d).toLocaleString('fr')" % int(data.due_ms),true))
		else:
			local = Time.get_datetime_string_from_unix_time(seconds + int(Time.get_time_zone_from_system().bias)*60,true)
		_email_reminder.text = "Confirme ton adresse e-mail avant le %s." % local
	else:
		_email_reminder.text = ""
	if is_instance_valid(_notif_panel):
		_notif_panel.set_account_reminder(_email_reminder.text)


func _on_session_lost() -> void:
	if not Authority.is_remote or _relogin_open or _verification_open:
		return
	_relogin_open = true
	_demolitions_pending.clear()
	if is_instance_valid(_info_panel) and _info_panel.has_meta("demolition_order"):
		_close_info()
	_notifications.reset_session()
	if is_instance_valid(_reward_view):
		_reward_view.hide()
		_reward_view.queue_free()
		_reward_view = null
	_chat.reset_session()
	_clear_session()
	_hud.toast("Session expirée : reconnecte-toi.")
	await _show_login(Authority.current as RemoteAuthority, (Authority.current as RemoteAuthority).username)
	_save_session((Authority.current as RemoteAuthority).base_url, Authority.current as RemoteAuthority)
	_relogin_open = false
	if not await _check_entry(Authority.current as RemoteAuthority):
		return
	_chat.show()
	(Authority.current as RemoteAuthority).resume_live()
	_refresh_all()


## Retour arrière universel (bouton Retour Android, touche Échap) : ferme la couche la plus haute.
## Retourne false si on est déjà au niveau le plus haut (carte du monde).
func _go_back() -> bool:
	if _chat and _chat.is_visible_in_tree() and _chat.close_top():
		return true
	var root := get_tree().root
	var detail := root.get_node_or_null("EmployeeDetailLayer/EmployeeDetails")
	if is_instance_valid(detail):
		detail.dismissed.emit()
		return true
	if is_instance_valid(_reward_view) and not _reward_view.is_queued_for_deletion():
		_reward_view.back()
		return true
	if _popup() != null:
		_popup().close()
		return true
	if is_instance_valid(_search) and _search.is_modal_open():
		return _search.close_top()
	if _relogin_open:
		return true
	if is_instance_valid(_picker) and _picker.visible:
		_fade(_show_picker.bind(false))
		return true
	if _info_panel is PersonalProfile:
		_info_panel.close_top()
		return true
	if _info_panel is PremiumShop:
		(_info_panel as PremiumShop).close_top()
		return true
	if _info_panel is SettingsPanel:   # d'abord la confirmation « Nouvelle partie » ou la page des crédits, ensuite la fenêtre
		if not (_info_panel as SettingsPanel).step_back():
			_close_info()
		return true
	if _hud != null and _hud.close_filter():
		return true
	if _search != null and is_instance_valid(_search) and _search.close_top():
		return true
	if _info_panel != null and is_instance_valid(_info_panel):
		_back_info()
		return true
	if _market_panel != null and is_instance_valid(_market_panel):
		if not _market_panel.back():
			_leave_market()
		return true
	if is_instance_valid(_emp_panel) and _emp_panel.active and _emp_panel.back():
		return true
	if is_instance_valid(_stocks):
		if not _stocks.back():
			_close_stocks()
		return true
	if _panel != null and is_instance_valid(_panel):
		_close_panel()
		return true
	if _parcel_view != null and is_instance_valid(_parcel_view):
		if _parcel_view.go_back():   # d'abord le contexte interne (ligne, produit, flux), puis le rayon d'origine
			return true
		if not _return_stack.is_empty():
			_return_from_shelf()
			return true
		_leave_parcel()
		return true
	if _hud != null and _hud.is_card_open():
		_hud.hide_card()
		return true
	if _map != null and _map.continent != "":
		_go_globe()
		return true
	return false


# Une rotation paysage inversée ou une découpe révélée après le démarrage
# peuvent changer de côté sans changer la taille du viewport.
var _safe_poll := 0.0
var _last_safe := Rect2()
var _last_cutouts: Array = []
var _last_density := 0.0


func _process(_dt: float) -> void:
	if Authority.current is LocalAuthority:
		(Authority.current as LocalAuthority).sync_wall(roundi(Time.get_unix_time_from_system() * 1000))
	if _missions_dock == null:
		if _world.is_empty() and not _graphics_jobs.is_empty():
			_load_graphics_batch()
		return
	if UiTheme.phone_layout() or OS.has_feature("web"):
		_safe_poll -= _dt
		if _safe_poll <= 0.0:
			_safe_poll = 0.25
			var density := UiTheme.refresh_density()
			var safe := UiTheme.safe_rect(get_viewport().get_visible_rect().size)
			var holes := UiTheme.window_cutouts()
			if safe != _last_safe or holes != _last_cutouts or density != _last_density:
				_last_density = density
				_last_safe = safe
				_last_cutouts = holes.duplicate()
				_chat._layout_tab()
				_chat._layout(UiTheme.available_rect(_chat.size))
				_hud._fit_parcel_safe_area()
				_missions_dock._layout_shortcuts()
				if is_instance_valid(_parcel_view):
					_parcel_view._layout()
	var world_view: bool = not is_instance_valid(_stocks) and not (_parcel_view != null and is_instance_valid(_parcel_view)) \
		and not (_panel != null and is_instance_valid(_panel)) and not (_info_panel != null and is_instance_valid(_info_panel)) \
		and not (_market_panel != null and is_instance_valid(_market_panel)) and not (_emp_panel != null and is_instance_valid(_emp_panel))
	# Les raccourcis de la carte se replient sous une fiche sur téléphone.
	_missions_dock.set_shown(world_view and not (UiTheme.compact_mode() and _hud.is_card_open()) and not is_instance_valid(_reward_view))
	_globe.covered = not world_view
	_search.visible = not _modal_over_search()
	_search_layer.layer = 39 if NightWindow.between_bars(get_tree()) else 30   # ses résultats passent devant la fenêtre ouverte
	_globe.fit_between(_hud.parcel_filter().button_bottom(), _hud.nav_top())
	_map.fit_between(_hud.parcel_filter().button_bottom(), _hud.nav_top(), _hud.map_right())


## La recherche s'efface sous une fenêtre qui prend l'écran ; elle reste au-dessus des grandes fenêtres de bureau, hors de leur cadre,
## et à côté d'une petite fenêtre, qui laisse les barres libres.
func _modal_over_search() -> bool:
	for scrim: Control in get_tree().get_nodes_in_group(&"modal_scrims"):
		if scrim.is_visible_in_tree():
			return true
	for dim: ModalBackdrop in get_tree().get_nodes_in_group(&"modal_backdrops"):
		if dim.get_parent() is NightPopup or (dim.get_parent() is NightWindow and not UiNight.phone()):
			continue
		if dim.is_visible_in_tree() and not _search.is_ancestor_of(dim) and is_instance_valid(dim.panel):
			return true
	return false


# --- Globe et continents ----------------------------------------------------------------------

## Retour au continent de la parcelle, centré sur les terrains du joueur comme à l'arrivée depuis le globe.
func _leave_parcel() -> void:
	_fade(_close_parcel_view.bind(true))


## « Monde » : la parcelle laisse la place au globe, qui recule au-dessus de son continent.
func _parcel_to_globe() -> void:
	var title := str(_parcels_by_id[_parcel_view_id].continent)
	_fade(func() -> void:
		_close_parcel_view()
		_last_continent = title
		if _globe.visible:
			_globe.return_from(title)
		else:
			_map.go_home())


## Le globe tient la place du monde entier ; la carte à plat n'est affichée que sur un continent.
func _show_world_level(continent: String) -> void:
	var on_globe := continent.is_empty()
	_map.visible = not on_globe
	if on_globe and not _globe.visible:
		_globe.show()
		_globe.return_from(_last_continent)
	elif not on_globe:
		_globe.hide()
		_last_continent = continent


func _open_continent(title: String) -> void:
	_fade(func() -> void:
		_update_map_plots(_state())   # les états décident de la parcelle au centre
		_map.show_continent(title))


func _go_globe() -> void:
	if _globe.visible:
		_map.go_home()
	else:
		_fade(_map.go_home)


# --- Choix du serveur --------------------------------------------------------------------------

func _build_picker() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ServerLayer"
	layer.layer = 33   # au-dessus de la recherche, sous le fondu et les fenêtres
	add_child(layer)
	_picker = ServerPicker.new()
	_picker.hide()
	_picker.chosen.connect(_on_world_chosen)
	layer.add_child(_picker)
	_hud.servers_pressed.connect(func() -> void: _fade(_show_picker.bind(true)))


## Le monde joué, avec ce que cet appareil en sait, tant que le serveur n'a pas donné sa liste (ou n'en a pas).
func _this_world() -> Dictionary:
	var st := _state()
	var taken := st.owners.duplicate()
	taken.merge(st.world_owners)
	var remote := Authority.current as RemoteAuthority
	return {"id": 1, "name": "Serveur 1", "url": "", "here": true, "speed": remote.speed() if remote else GameClock.time_scale,
		"opened": "", "players": -1, "plots": _world.parcels.size(), "free": _world.parcels.size() - taken.size(),
		"me": {"level": st.level(), "parcels": st.owners.size(), "cash_cents": st.cash()} if st.has_society() else null}


func _refresh_worlds() -> void:
	var list: Array = []
	if Authority.is_remote:
		list = await (Authority.current as RemoteAuthority).list_worlds()
		if not is_inside_tree() or is_queued_for_deletion():
			return
	var valid := func(entry: Variant) -> bool: return typeof(entry) == TYPE_DICTIONARY and (entry as Dictionary).has_all(["name", "speed", "plots", "free"])
	list = list.filter(valid)
	_worlds = list if not list.is_empty() else [_this_world()]
	for entry: Dictionary in _worlds:
		if entry.get("here", false):
			_hud.set_server(str(entry.name))
	if _picker.visible:
		_picker.show_worlds(_worlds)


func _show_picker(on: bool) -> void:
	if on:
		_hud.hide_card()
		_map.go_home()
		_worlds = _worlds if not _worlds.is_empty() else [_this_world()]
	_globe.bare = on
	_globe.restart()
	for part: CanvasItem in [_hud, _missions_dock]:
		part.visible = not on
	_search_layer.visible = not on
	_chat.get_canvas_layer_node().visible = not on
	_picker.visible = on
	if on:
		_picker.show_worlds(_worlds)
		_refresh_worlds()


func _on_world_chosen(world: Dictionary) -> void:
	if world.get("here", false):
		_fade(_show_picker.bind(false))
		return
	var url := str(world.get("url", ""))
	if not Authority.is_remote or not ServerPicker.trusted(url):
		_picker.wait(false, "Ce serveur ne peut pas être rejoint depuis cet appareil.")
		return
	_picker.wait(true, "Connexion à %s…" % world.name)
	var remote := Authority.current as RemoteAuthority
	if typeof(world.get("me")) != TYPE_DICTIONARY:
		var answer := await remote.join_world(url)
		if not is_inside_tree() or is_queued_for_deletion():
			return
		if not bool(answer.ok):
			_picker.wait(false, LoginScreen.reason_text(str(answer.error)))
			return
	_world_entered = true
	_save_session(url, remote)
	_notifications.reset_session()
	process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().reload_current_scene.call_deferred()   # nouvelle autorité : rien de l'ancien monde ne reste en attente


func _build_veil() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 34   # au-dessus de la recherche (30), sous les fenêtres
	add_child(layer)
	_veil = ColorRect.new()
	_veil.name = "Veil"
	_veil.color = Color("#050a10")
	_veil.modulate.a = 0.0
	_veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(_veil)


## Fondu au noir de 0,32 s, changement de vue, puis retour de l'image (transition « ease » de la maquette).
func _fade(change: Callable) -> void:
	if _veil_tween != null and _veil_tween.is_running():
		return
	if bool(GameSettings.get_value("reduced_motion")) or DisplayServer.get_name() == "headless":
		change.call()
		return
	_veil_tween = create_tween()
	_veil_tween.tween_method(_shade_veil.bind(true), 0.0, 1.0, 0.32)
	_veil_tween.tween_callback(change)
	_veil_tween.tween_method(_shade_veil.bind(false), 0.0, 1.0, 0.32)


func _shade_veil(progress: float, to_black: bool) -> void:
	# Courbe cubique (0,25 ; 0,1 ; 0,25 ; 1) : chercher u tel que x(u) = progress, puis lire y(u).
	var low := 0.0
	var high := 1.0
	for i in 12:
		var u := (low + high) * 0.5
		if bezier_interpolate(0.0, 0.25, 0.25, 1.0, u) < progress:
			low = u
		else:
			high = u
	var eased := bezier_interpolate(0.0, 0.1, 1.0, 1.0, low)
	_veil.modulate.a = eased if to_black else 1.0 - eased


## Vrai quand seule la carte est à l'écran (globe ou continent) : aucun onglet, fiche, fenêtre ni popup ouvert.
## Le clavier ne déplace jamais la carte derrière le tchat.
func _map_only_view(beside_sheet := false) -> bool:
	if is_instance_valid(_parcel_view) or (_chat != null and _chat._open):
		return false
	for node: Variant in [_reward_view, _stocks, _panel, _info_panel, _market_panel, _emp_panel, _notif_panel]:
		if is_instance_valid(node):   # variante : une fenêtre déjà libérée ne doit pas être typée en Node
			return false
	if _relogin_open or _verification_open or is_instance_valid(_founding) and _founding.visible or is_instance_valid(_picker) and _picker.visible:
		return false
	if _hud.is_card_open() and not beside_sheet or _hud.filter_open() or (_search != null and is_instance_valid(_search) and _search.is_open()):
		return false
	return not (is_instance_valid(_missions_dock) and _missions_dock.is_open())


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		if Authority != null and Authority.current != null and Authority.current.has_method("touch"):
			Authority.current.touch(Time.get_unix_time_from_system())
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_plan_notices()
	elif what == NOTIFICATION_APPLICATION_RESUMED and _notices != null:
		_notices.clear()
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_go_back()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _go_back():
		get_viewport().set_input_as_handled()


func _queue_common_graphics() -> void:
	_startup_ink = AtlasInk.new()
	if _startup_ink.chunks_to_load() == 0:
		_graphics_error = "Impossible de charger la géométrie de la carte."
		return
	_graphics_jobs.append(EmployeePortrait.atlas_texture)
	if DisplayServer.get_name() != "headless":
		_graphics_jobs.append(AvatarAtlas.prepare)
	for kind: int in UiIcon.ATLAS_ICONS:
		_graphics_jobs.append(UiIcon.atlas_texture.bind(kind))
	for id: String in ParcelArtCatalog.entries():
		_graphics_jobs.append(ParcelArtCatalog.texture.bind(id))
	for chunk in _startup_ink.chunks_to_load():
		_graphics_jobs.append(_startup_ink.load_next_chunk)
	_common_graphics_count = _graphics_jobs.size()


## Utilisé aussi pendant l'attente de la session en ligne. Chaque ressource rejoint le cache du jeu.
func _load_graphics_batch() -> void:
	var deadline := Time.get_ticks_usec() + 8000
	while not _graphics_jobs.is_empty():
		var job: Callable = _graphics_jobs.pop_front()
		if not job.call():
			_graphics_error = "Impossible de charger une ressource graphique du monde."
			_graphics_jobs.clear()
			return
		if Time.get_ticks_usec() >= deadline:
			return


func _start() -> void:
	var rs: Ruleset = DataRegistry.ruleset
	if Authority.is_remote:
		SEED = (Authority.current as RemoteAuthority).world_seed
	Authority.current.start(rs, SEED, SAVE_PATH)
	if Authority.current is LocalAuthority and not Authority.current.load_error.is_empty():
		_show_load_error(Authority.current.load_error)
		return
	if Authority.current.has_method("apply_offline"):
		var now := Time.get_unix_time_from_system()
		_offline_report = Authority.current.apply_offline(now)
		var local := Authority.current as LocalAuthority
		local.use_wall_clock(roundi(now * 1000))
		GameClock.use_local_clock()
		GameClock.world_epoch_unix = now - GameTime.elapsed(local.state) / 1000.0
		GameClock.tick = local.state.tick
	_world = Authority.current.world()
	for p in _world["parcels"]:
		var d: Dictionary = p
		_parcels_by_id[int(d["id"])] = d
		var continent := str(d.get("continent", ""))
		_plots_by_continent[continent] = int(_plots_by_continent.get(continent, 0)) + 1

	if not _graphics_error.is_empty():
		_show_load_error(_graphics_error)
		return
	var by_region := WorldIndex.from_world(_world).by_region
	for region: Dictionary in _world.regions:
		_graphics_jobs.append(_startup_ink.trace.bind(region, _world.parcels, by_region.get(int(region.index), PackedInt32Array())))

	# Les trois autres unités sont les données du monde, la construction de la vue et son premier rendu.
	var total := _common_graphics_count + int(_world.regions.size()) + 3
	while not _graphics_jobs.is_empty():
		_loading.set_progress(total - 2 - _graphics_jobs.size(), total)
		await get_tree().process_frame
		if not is_inside_tree() or is_queued_for_deletion():
			return
		_load_graphics_batch()
		if not _graphics_error.is_empty():
			_show_load_error(_graphics_error)
			return
	_loading.set_progress(total - 2, total)
	_map = WorldMapView.new()
	_map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map.hide()   # le monde s'ouvre sur le globe
	add_child(_map)
	_globe = GlobeView.new()
	_globe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_globe.keys_allowed = func() -> bool: return _map_only_view() and _popup() == null
	_globe.continent_chosen.connect(_open_continent)
	add_child(_globe)
	_hud = Hud.new()
	add_child(_hud)
	_build_veil()
	if Authority.is_remote:
		var remote: RemoteAuthority = Authority.current as RemoteAuthority
		remote.session_lost.connect(_on_session_lost)
		remote.verification_required.connect(_on_verification_required)
		remote.profiles_changed.connect(_refresh_public_sheet)
		remote.profiles_changed.connect(_refresh_open_profile)
		remote.account_changed.connect(_refresh_open_profile)
		remote.empire_tokens_changed.connect(_refresh_wallet)
		_store = StoreFront.new(remote)
		add_child(_store)
		_store.refresh()   # reprend aussi un achat Google Play interrompu
		_email_reminder = Button.new()
		_email_reminder.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		_email_reminder.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_email_reminder.offset_top = 90
		_email_reminder.pressed.connect(_settings_account)
		_hud.add_child(_email_reminder)
		remote.account_changed.connect(_refresh_reminder)
		_refresh_reminder()
		Authority.status_changed.connect(func(st_text: String) -> void:
			if is_instance_valid(_market_panel):
				_market_panel.refresh(_market_info(_state()))
			_hud.set_connection(st_text, remote.pending_count())
			if is_instance_valid(_reward_view):
				_reward_view.connection_status(st_text)
			if not _shop_pending.is_empty() and _info_panel is PremiumShop:
				_info_panel.pending_connection(st_text))
		Authority.pending_changed.connect(func(n: int) -> void: _hud.set_connection(remote.status, n))
	_search_layer = CanvasLayer.new()   # au-dessus des panneaux : la recherche reste accessible sur tous les écrans de jeu
	_search_layer.layer = 30
	add_child(_search_layer)
	_search = SearchBar.new()
	_search_layer.add_child(_search)
	_search.anchor = _hud.search_slot()
	_search.provider = Callable(self, "_search_provider")
	_search.mine = _my_plots
	_search.go_pressed.connect(_on_search_go)
	_search.field().focus_entered.connect(func() -> void: _tut_flag("search"))
	_search.bar_control().set_meta("tut", "hud_search")
	var chat_layer := CanvasLayer.new()
	chat_layer.layer = ChatDock.LAYER
	add_child(chat_layer)
	_chat = ChatDock.new()
	chat_layer.add_child(_chat)
	_chat.threads_changed.connect(_notifications.set_messages)
	_notifications.changed.connect(_on_notifications_changed)
	if Authority.is_remote:
		var friends_api := Authority.current as RemoteAuthority
		friends_api.friend_snapshot.connect(_sync_invites)
		friends_api.chat_connected.connect(_refresh_invites)
		friends_api.friends_changed.connect(_refresh_invites)
		friends_api.blocks_changed.connect(_on_blocks_changed)
		_refresh_invites()
	_chat.setup(Authority.current as RemoteAuthority)
	_setup_guide()
	_missions_dock = MissionsDock.new(_hud)
	add_child(_missions_dock)
	_hud.parcel_filter().shortcuts = _missions_dock.shortcuts
	_chat.link_filter(_hud.parcel_filter())
	_missions_dock.action_pressed.connect(_on_mission_action)

	_build_picker()
	_hud.parcel_filter().continent_step.connect(func(direction: int) -> void: _open_continent(_map.neighbour(direction)))
	_map.continent_changed.connect(func(title: String) -> void:
		_show_world_level(title)
		_refresh_continent_header(_state())
		_selected_parcel = -1
		_hud.hide_card()
		_update_map_plots(_state())
		_update_counts(_state())
		_hud.set_back_visible(not title.is_empty()))
	_map.parcel_selected.connect(_on_parcel_selected)
	_map.empty_tapped.connect(_hud.hide_card)
	_map.describe = _plot_tip
	_map.keys_allowed = func() -> bool: return _map_only_view(true) and _popup() == null
	_hud.energy_pressed.connect(_open_energy)
	_hud.properties_pressed.connect(_open_properties)
	_hud.activity_pressed.connect(_open_activity)
	var second := Timer.new()   # temps restants de la barre du bas et de sa petite fenêtre
	second.timeout.connect(_refresh_activity)
	add_child(second)
	second.start(1.0)
	_hud.parcel_filter_changed.connect(_on_parcel_filter_changed)
	var family_options: Array = []
	for fam in DataRegistry.ruleset.families:
		family_options.append([str((fam as Dictionary)["id"]), str((fam as Dictionary)["name"]), WorldMapView.FAMILY_COLORS.get(str((fam as Dictionary)["id"]), Color.GRAY)])
	_hud.parcel_filter().set_families(family_options)
	_hud.back_pressed.connect(_go_globe)
	_hud.nav_pressed.connect(_on_nav_pressed)
	_hud.action_pressed.connect(_on_action_pressed)
	_hud.modal_choice.connect(_on_modal_choice)
	_hud.card_changed.connect(func() -> void:
		if not _hud.is_card_open():
			_selected_parcel = -1
			_bought_parcel = -1
			_map.deselect()
		_refresh_tutorial(_state()))
	_globe.set_world(_world)
	_map.set_world(_world, _startup_ink)
	_startup_ink = null
	for event_type in WORLD_EVENTS:
		EventBus.subscribe(event_type, _on_game_event)
	_clock_last = GameClock.tick
	GameClock.tick_changed.connect(_on_clock_tick)
	_refresh_tick_energy(Authority.current.current_tick())
	_refresh_all()
	if not rs.errors.is_empty():
		_hud.toast("Données : %d erreur(s)" % rs.errors.size())
	if not _state().has_society():
		_show_founding()
	elif not OS.get_cmdline_user_args().has("--out"):
		_offline_summary(_offline_report)
	_loading.set_progress(total - 1, total)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if not is_inside_tree() or is_queued_for_deletion():
			return
	is_ready = true
	_close_loading()
	await _refresh_worlds()
	if not is_inside_tree() or is_queued_for_deletion():
		return
	# Plusieurs mondes : le choix ouvre la partie, une fois par lancement et jamais devant la fondation ou une fenêtre.
	if _worlds.size() > 1 and not _world_entered and _state().has_society() and _globe.visible and _map_only_view():
		_fade(_show_picker.bind(true))
	_world_entered = true


func _show_load_error(reason: String) -> void:
	_graphics_jobs.clear()
	_startup_ink = null
	_close_loading()
	var error_label := UiTheme.label(reason, 36, UiTheme.TEXT, 8)
	add_child(error_label)
	error_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _exit_tree() -> void:
	for event_type in WORLD_EVENTS:
		EventBus.unsubscribe(event_type, _on_game_event)


func _state() -> GameState:
	return GameState.from_dict(Authority.current.snapshot())


func _show_founding() -> void:
	if is_instance_valid(_founding):
		_founding.show()
		return
	var dialog := FoundingDialog.new()
	_founding = dialog
	var registered := ""
	if Authority.is_remote:
		registered = str((Authority.current as RemoteAuthority).account.get("company_name",""))
	dialog.setup(DataRegistry.ruleset, registered)
	add_child(dialog)
	dialog.founded.connect(func(society_name: String, family: String) -> void:
		Authority.send(GameCommand.make("FoundSociety", {"name": society_name, "family": family}), func(result: CommandResult) -> void:
			if result.accepted:
				_hud.toast("Bienvenue, Président !")
			else:
				_hud.toast(_reason_text(result.reason_code))))


## L'horloge réelle fait avancer le temps de jeu de l'autorité (qui simule la production).
func _on_clock_tick(t: int) -> void:
	var delta: int = t - _clock_last
	_clock_last = t
	if delta > 0 and _state().has_society() and Authority.is_remote:
		Authority.current.advance(delta)
	_refresh_tick_energy(Authority.current.current_tick())
	if Authority.current.has_method("touch"):
		Authority.current.touch(Time.get_unix_time_from_system())


var _energy_tick: int = -1


func _refresh_tick_energy(tick: int) -> void:
	if tick != _energy_tick:
		_energy_tick = tick   # la réserve d'énergie bouge à chaque heure de jeu : le HUD la suit
		var st: GameState = _state()
		if st.has_society():
			var rs: Ruleset = DataRegistry.ruleset
			_hud.set_energy_text("Énergie %d/%d" % [EnergyRules.now_milli(rs, st) / 1000, EnergyRules.total_cap_milli(rs, st) / 1000])


# --- Synchronisation interface <- autorité ----------------------------------------------

## Centre de notifications : fins de production, travaux, ventes, contrats, formations, finances (cloche + badges des menus).
var _notifications := NotificationCenter.new()
var _last_notice := 0
var _notices: LocalNotices        # notifications du téléphone, pour les fins connues d'avance
var _audio: GameAudio
var _notif_panel: NotificationsPanel = null
const NOTIF_MENUS: Array = ["companies", "market", "finance", "ranking"]


## Le jeu quitte l'écran : le téléphone préviendra lui-même des fins à venir.
func _plan_notices() -> void:
	if _notices == null or not is_ready:
		return
	if bool(GameSettings.get_value("notifications")) and _state().has_society():
		_notices.plan(Time.get_ticks_msec() / 1000.0)
	else:
		_notices.clear()


## Première production lancée sur ce téléphone : Android demande l'autorisation, une seule fois.
func _ask_notices() -> void:
	if _notices.available() and bool(GameSettings.get_value("notifications")) and not bool(GameSettings.get_value("notices_asked")):
		GameSettings.set_value("notices_asked", true)
		_notices.ask()


## Les réglages qui servent sur cet appareil : les notifications n'existent que dans l'application Android.
func _settings_schema() -> Array:
	return GameSettings.SCHEMA.filter(func(spec: Array) -> bool: return spec[0] != "notifications" or _notices.available())


func _building_label(building_id: int) -> String:
	for bv in _state().buildings:
		if int((bv as Dictionary)["id"]) == building_id:
			var bdef: Dictionary = DataRegistry.ruleset.building(str((bv as Dictionary)["type"]))
			return str(bdef.get("name", (bv as Dictionary)["type"]))
	return "Bâtiment"


## Transforme un événement de jeu en notification (le toast, lui, reste géré par _on_game_event).
func _admin_notice(p: Dictionary) -> void:
	if not _notifications.admin_notice(p):
		return
	match str(p.get("channel","")):
		"chat": _chat.admin_message(str(p.title),str(p.body))
		"announcement": _hud.toast(str(p.title))


func _notify_event(event: GameEvent) -> void:
	var p: Dictionary = event.payload
	var rs: Ruleset = DataRegistry.ruleset
	match event.type:
		"ParcelAuctionNotice":
			_notifications.auction_notice(p)
		"AdminNotice":
			_admin_notice(p)
		"ProductionOrderDone":
			var bdef: Dictionary = rs.building(str(p["type"]))
			var recipe: Dictionary = rs.recipe_at(bdef, int(p["recipe"]))
			var outs: Array = recipe.get("outputs", [])
			var what: String = rs.product_name(str((outs[0] as Dictionary)["product"])) if not outs.is_empty() else "production"
			_notifications.push("production", "Production terminée", "%s · %d × %s" % [_building_label(int(p["building_id"])), int(p["units"]), what], {"type": "building", "id": int(p["building_id"])})
		"BuildingUpgraded":
			_notifications.push("works", "Travaux terminés", "%s · niveau %d" % [_building_label(int(p["building_id"])), int(p["level"])], {"type": "building", "id": int(p["building_id"])})
		"HqUpgraded":
			_notifications.push("works", "Siège amélioré", "Ton siège passe au niveau supérieur.", {"type": "menu", "id": "companies", "enterprise_id": int(p.get("enterprise_id", -1))})
		"FirstSaleReceived":
			_notifications.push("sale", "Premier encaissement", "Consulte Finance → Transactions pour retrouver cette vente.", {"type":"transactions"})
		"SaleDone":
			_notifications.push("sale", "Vente terminée", "%s encaissés" % Money.format_short(int(p["earned"])), {"type": "menu", "id": "market"})
		"ListingSold":
			if not bool(p.get("quiet", false)):
				var what2: String = "un employé" if str(p["kind"]) == "employee" else "%d %s" % [int(p["qty"]), rs.product_name(str(p["product"]))]
				_notifications.push("sale", "Annonce vendue", "%s · +%s" % [what2, Money.format_short(int(p["revenue"]))], {"type": "menu", "id": "market"})
		"DealDelivered":
			var seller: bool = str(p["role"]) == "seller"
			var spent := " · %d énergie" % (int(p.energy_milli) / 1000) if seller and p.has("energy_milli") else ""
			_notifications.push("contract", "Livraison de contrat", "%d %s %s · %s%s" % [int(p["qty"]), rs.product_name(str(p["product"])), "livrés" if seller else "reçus", Money.format_short(int(p["total"])),spent], {"type": "menu", "id": "market"})
		"DealEnded":
			var done: bool = str(p["reason"]) == "done"
			_notifications.push("contract", "Contrat terminé" if done else "Contrat annulé", "%s%s" % [str(p["partner"]), "" if done else " · " + _reason_text(str(p["reason"]))], {"type": "menu", "id": "market"})
		"TrainingDone":
			_notifications.push("training", "Formation terminée", "Un employé a fini sa formation.", {"type": "menu", "id": "employees", "employee_id": int(p["employee_id"])})
		"WagesUnpaid":
			_notifications.push("finance", "Salaires impayés", "Des employés sont suspendus : approvisionne ta trésorerie.", {"type": "menu", "id": "finance"}, "wages")
		"LevelUp":
			_notifications.push("event", "Niveau %d atteint" % int(p["level"]), "Ta société progresse.")


## Les lignes sont celles de la simulation. Une unité terminée peut rester
## marquée running quand le dépôt en entrepôt est bloqué.
func _idle_reason(rs: Ruleset, st: GameState, b: Dictionary, li: int, sales: bool) -> String:
	var line: Dictionary = b.lines[li]
	if sales:
		var sale: Dictionary = line.get("sale", {})
		if sale.is_empty():
			return "Rayon vide"
		return "" if int(Authority.current.call("sale_rate_milli", b, sale, li)) > 0 else "Vente en pause"
	if line.queue.is_empty():
		return "Aucune commande"
	if ProductionRules.line_mult_permille(rs, st, b, li) <= 0:
		return "Aucun employé actif"
	if not line.running:
		return "Production en pause"
	if ProductionRules.unit_progress_permille(rs, b, li) >= 1000:
		return "Entrepôt plein"
	return ""


func _refresh_idle(st: GameState) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var snapshot := {}
	var present := {}
	if st.has_society():
		for b: Dictionary in st.buildings:
			present[int(b.id)] = true
			var pid := int(b.parcel_id)
			if st.for_sale(pid) or not _parcels_by_id.has(pid) or int(st.owners.get(pid, -1)) != int(b.enterprise_id):
				continue
			if int(b.level) <= 0 or int(b.upgrade_to) > 0 or int(b.slot) >= st.available_sites(pid):
				continue
			var def := rs.building(str(b.type))
			var sales := rs.is_sales(def)
			var inactive := {}
			for li in mini(b.lines.size(), rs.lines_for(def, int(b.level))):
				var reason := _idle_reason(rs, st, b, li, sales)
				if not reason.is_empty():
					inactive[li] = reason
			if not inactive.is_empty():
				snapshot[int(b.id)] = {"type": "idle", "id": int(b.id), "parcel": pid, "sales": sales,
					"name": def.name, "place": str(_parcels_by_id[pid].name).get_slice(" · ", 0), "lines": inactive}
	_notifications.sync_idle(snapshot)
	_notifications.sync_building_links(present)
	# Un chemin « Retour » est lié au bâtiment d'origine, jamais à son éventuel remplaçant.
	for i in range(_return_stack.size() - 1, -1, -1):
		if not present.has(_return_stack[i].building):
			_return_stack.remove_at(i)
			if is_instance_valid(_parcel_view):
				_parcel_view.set_can_return(not _return_stack.is_empty())


func _sync_invites(relations: Array) -> void:
	if Authority.is_remote and not _relogin_open:
		_notifications.sync_invites(relations, (Authority.current as RemoteAuthority).profiles)


func _refresh_invites() -> void:
	# La fenêtre ouverte interroge déjà cette route et publie le même instantané.
	if not Authority.is_remote or _relogin_open:
		return
	if is_instance_valid(_info_panel) and _info_panel.ranking != null:
		return
	(Authority.current as RemoteAuthority).friend_request()


func _on_blocks_changed() -> void:
	_refresh_open_settings()
	if is_instance_valid(_info_panel) and _info_panel.ranking != null:
		_info_panel.ranking.refresh_blocks()


func _on_notifications_changed() -> void:
	if is_ready and _notifications.latest() > _last_notice:   # à l'ouverture du monde, l'arriéré reste silencieux
		_audio.play("message")
	_last_notice = _notifications.latest()
	_hud.set_unread(_notifications.alert_unread_total())   # la cloche ne compte pas les messages privés (badge Social)
	_hud.set_company_idle(_notifications.has_idle())
	for m in NOTIF_MENUS:
		var count := _notifications.unread_for_menu(m)
		if m == "companies":
			count += _notifications.unread_for_menu("employees")
		_hud.set_nav_badge(m, count)


func _open_notifications() -> void:
	if _notif_panel != null and is_instance_valid(_notif_panel):
		return
	_notif_panel = NotificationsPanel.new(_notifications, _hud.find_child("NotificationsButton", true, false), _hud)
	_notif_panel.activated.connect(_on_notification_activated)
	if is_instance_valid(_email_reminder):
		_notif_panel.set_account_reminder(_email_reminder.text)
		_notif_panel.account_requested.connect(_settings_account)
	add_child(_notif_panel)


## Ouvre la parcelle d'un bâtiment sur une de ses lignes, ou sur un de ses rayons.
func _open_line(b: Dictionary, li: int, sales: bool) -> void:
	_close_all_screens()
	_open_parcel_view(int(b.parcel_id), int(b.slot))
	if sales:
		_parcel_view.focus_rack(li)
	else:
		_parcel_view.focus_line(li)


## Lignes de production (ou rayons) de la société à cet instant, en cours puis libres.
func _activity_rows(sales: bool) -> Array:
	return ActivityFeed.at(_activity, _activity_memory, Time.get_ticks_msec() / 1000.0).filter(func(row: Dictionary) -> bool: return row.shop == sales)


func _sale_rate(b: Dictionary, sale: Dictionary, li: int) -> int:
	return int(Authority.current.call("sale_rate_milli", b, sale, li))


## Chaque seconde : les temps restants avancent, dans la barre du bas et dans sa petite fenêtre.
func _refresh_activity() -> void:
	var made := _activity_rows(false)
	var sold := _activity_rows(true)
	_hud.set_activity(made, sold)
	if is_instance_valid(_activity_popup):
		_activity_popup.refresh(sold if _activity_popup.sales else made)


## Petite fenêtre « Productions » ou « Ventes », ouverte depuis la barre du bas.
func _open_activity(sales: bool) -> void:
	var places := {}
	for pid: int in _state().owners:
		if _parcels_by_id.has(pid):
			places[pid] = str(_parcels_by_id[pid].name).get_slice(" · ", 0)
	_activity_popup = ActivityPopup.new(sales, _activity_rows(sales), places, _hud.activity_dock(sales), _hud)
	_activity_popup.closed.connect(func() -> void: _activity_popup = null)
	_activity_popup.parcels_requested.connect(func() -> void:
		_activity_popup.close()
		_open_properties())
	_activity_popup.chosen.connect(func(row: Dictionary) -> void:
		_activity_popup.close()
		var b := _state().building_by_id(int(row.building_id))
		if b.is_empty() or int(b.parcel_id) != int(row.parcel) or not _parcels_by_id.has(int(row.parcel)):
			return
		_open_line(b, int(row.line), sales))
	add_child(_activity_popup)


func _on_notification_activated(item: Dictionary) -> void:
	var t: Dictionary = item.get("target", {})
	match str(t.get("type", "")):
		"transactions":
			_close_all_screens()
			_open_panel("transactions")
		"auction":
			_close_all_screens()
			_open_market("auctions")
			_market_panel.auctions.focus_sale(str(t.id))
		"admin_chat":
			_chat.open_inbox()
		"admin_notice":
			preload("res://empire/ui/report_dialog.gd").read_notice(self,item)
		"friend":
			_close_all_screens()
			_open_ranking("level")
			if is_instance_valid(_info_panel) and _info_panel.ranking != null:
				_info_panel.ranking.open_received(int(t.peer))
		"chat":
			_chat.open_thread(int(t["peer"]), str(t.get("name", "")))
		"idle":
			var current := _state()
			var b := current.building_by_id(int(t.id))
			if b.is_empty() or int(b.parcel_id) != int(t.parcel) or int(b.upgrade_to) > 0 or not _parcels_by_id.has(int(t.parcel)):
				return
			for li: int in t.lines:
				if li >= b.lines.size() or _idle_reason(DataRegistry.ruleset, current, b, li, t.sales).is_empty():
					continue
				_open_line(b, li, t.sales)
				return
		"building":
			for bv in _state().buildings:
				if int((bv as Dictionary)["id"]) == int(t["id"]):
					_open_parcel_view(int(bv.parcel_id), int(bv.slot))
					return
		"menu":
			_on_nav_pressed(str(t["id"]))
			if t.has("employee_id") and is_instance_valid(_emp_panel):
				_emp_panel.focus_employee(int(t.employee_id))
			if t.has("enterprise_id") and is_instance_valid(_panel) and _panel.tab == "companies":
				_panel.focus_company(int(t.enterprise_id))


func _on_game_event(event: GameEvent) -> void:
	_notify_event(event)
	if event.type == "LandBidReleased":
		_hud.toast("Mise libérée · %s" % Money.format(int(event.payload.refund)))
	elif event.type == "WagesPaid":
		_hud.toast("Salaires payés : −%s" % Money.format_short(int(event.payload["total"])))
	elif event.type == "WagesUnpaid":
		_hud.toast("Salaires impayés : employés suspendus !")
	elif event.type == "SaleDone":
		_hud.toast("Vente terminée : %s encaissés" % Money.format_short(int(event.payload["earned"])))
	elif event.type == "DealDelivered":
		var seller: bool = str(event.payload["role"]) == "seller"
		_hud.toast("Contrat : %d %s %s (%s%s)" % [int(event.payload["qty"]), DataRegistry.ruleset.product_name(str(event.payload["product"])), "livrés" if seller else "reçus", "+" if seller else "−", Money.format_short(int(event.payload["total"]))])
	elif event.type == "DealEnded":
		if str(event.payload["reason"]) == "done":
			_hud.toast("Contrat avec %s terminé" % str(event.payload["partner"]))
		else:
			_hud.toast("Contrat avec %s annulé : %s" % [str(event.payload["partner"]), _reason_text(str(event.payload["reason"]))])
	elif event.type == "DealSkipped":
		_hud.toast("Livraison à %s reportée : %s" % [str(event.payload["partner"]), _reason_text(str(event.payload["reason"]))])
	elif event.type == "BuildingUpgraded":
		_hud.toast("Travaux terminés : bâtiment niveau %d !" % int(event.payload["level"]))
	elif event.type == "ListingSold" and not bool(event.payload.get("quiet", false)):   # flux régulier : toast seulement à la dernière unité
		var what: String = "un employé" if str(event.payload["kind"]) == "employee" else "%d %s" % [int(event.payload["qty"]), DataRegistry.ruleset.product_name(str(event.payload["product"]))]
		_hud.toast("Vendu : %s · +%s" % [what, Money.format_short(int(event.payload["revenue"]))])
	if event.type == "MarketTick":
		_refresh_panels(_state())
		return
	if event.type == "GameReset":
		GameSettings.set_value("tutorial_step", 0)
		_tut_welcome = false
		if _guide != null:
			_guide.close_welcome()
			_guide.clear_step()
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
		_tut_offer(_state())   # nouvelle société : écran de bienvenue (Commencer / Passer le tutoriel)
	if event.type == "LevelUp":
		var lines: PackedStringArray = PackedStringArray()
		for u in event.payload["unlocks"]:
			lines.append("• " + str(u))
		_hud.show_modal("Niveau %d !" % int(event.payload["level"]), "Ta société progresse.\n" + "\n".join(lines),
			[["close", "Super !", UiTheme.GREEN]])
	if event.type == "EnterpriseCreated":
		_hud.toast("Nouvelle entreprise : %s" % str((event.payload["enterprise"] as Dictionary)["name"]))
	_refresh_all()


func _daily_check_in() -> void:
	var day: String = _reward_date()
	if day != _last_checkin_sent and _state().has_society():
		_last_checkin_sent = day
		Authority.send(GameCommand.make("CheckIn", {"date": day}))


func _refresh_wallet(tokens: int, state: GameState = null) -> void:
	_hud.set_empire_tokens(tokens)
	if is_instance_valid(_panel) and _panel.finance:
		_panel.update_wallet((state if state != null else _state()).cash(), tokens)
	if _info_panel is SettingsPanel:
		(_info_panel as SettingsPanel).set_wallet(Money.amount((state if state != null else _state()).cash()), Money.grouped(tokens))
	if _info_panel is PremiumShop:
		if state == null:
			state = _state()
		(_info_panel as PremiumShop).refresh_catalog(state.society.get("premium_purchases",{}))
		(_info_panel as PremiumShop).update_skins(state.owned_skins, _shop_plots(state), state.skin_scope())
		(_info_panel as PremiumShop).update_wallet(state.cash(), tokens, DataRegistry.ruleset.max_employees(state.level()) - state.employees.size(), _shop_pending)


func _refresh_all() -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	_daily_check_in()
	_refresh_missions()
	_refresh_wallet(st.empire_tokens, st)
	if st.has_society():
		_hud.set_money(st.cash())
		_hud.set_energy_text("Énergie %d/%d" % [EnergyRules.now_milli(rs, st) / 1000, EnergyRules.total_cap_milli(rs, st) / 1000])
		_hud.set_level(st.level(), float(int(st.society.get("xp", 0))) / float(rs.xp_to_next(st.level())))
		if Authority.is_remote:
			var rem := Authority.current as RemoteAuthority
			for notice: Dictionary in rem.auction_notices:
				_notifications.auction_notice(notice)
			for notice: Dictionary in rem.admin_notices():
				_admin_notice(notice)
			_hud.set_identity(rem.username, _avatar_index())
		else:
			_hud.set_identity(str(st.society.get("name", "")), _avatar_index())
		_hud.set_parcels_text(str(st.owned_count()))
	else:
		_hud.set_no_money()
		_hud.set_energy_text("Énergie —")
		_hud.set_level(1, 0.0)
		_hud.set_parcels_text("0")
	_update_counts(st)
	_refresh_continent_header(st)
	_update_map_plots(st)
	_refresh_panels(st)
	_refresh_tutorial(st)
	_refresh_plot_sheet()
	_activity = ActivityFeed.all(rs, st, _sale_rate) if st.has_society() else []
	_refresh_activity()
	if _notices.available():
		_notices.track(_activity + LocalNotices.other_rows(rs, st, GameClock.tick_real_seconds() / GameTime.HOUR_MS) if st.has_society() else [], Time.get_ticks_msec() / 1000.0)


# --- Textes --------------------------------------------------------------------------------

func _reason_text(code: String) -> String:
	match code:
		"recipe_changed": return "La recette a changé. Vérifie les nouveaux besoins avant de confirmer."
		"task_gone": return "Cette tâche est terminée ou a changé."
		"missing_inputs": return "Matières premières insuffisantes pour la prochaine unité."
		"production_blocked": return "Production bloquée. Vérifie le stock, les intrants et l’énergie."
		"continuous_order": return "Cette commande est en continu."
		"no_time_gain": return "Aucun temps à gagner."
		"quote_changed": return "Les conditions ont changé. Vérifie le nouveau devis."
		"invalid_pool": return "Le recrutement est indisponible."
		"skin_owned": return "Ce skin est déjà dans ta collection."
		"skin_scope_changed": return "Tes parcelles ont changé. Vérifie le périmètre et confirme à nouveau."
		"skin_rights_pending": return "Collection en attente. Reconnecte-toi avant de modifier tes apparences."
		"skin_missing": return "Ce skin n’est pas dans ta collection."
		"insufficient_tokens": return "Solde de jetons insuffisant."
		"offer_unavailable": return "Cette offre est indisponible."
		"offer_changed": return "Le prix a changé. Rouvre la boutique."
		"save_failed": return "La sauvegarde a échoué. Réessaie l’achat."
		"no_society": return "Fonde d'abord ta société."
		"bad_role": return "Rôle de contrat invalide."
		"bad_qty": return "Quantité invalide."
		"bad_price": return "Prix invalide (trop haut ou trop bas)."
		"deal_refused": return "La société refuse : le prix proposé ne lui convient pas."
		"too_many_deals": return "Une limite de contrats ou de propositions est atteinte. Vérifie les deux listes ou change de partenaire."
		"peer_active_limit": return "Ce partenaire a atteint sa limite de contrats actifs. Choisis une autre entreprise."
		"peer_proposal_limit": return "Ce partenaire a atteint sa limite de propositions. Réessaie plus tard."
		"deal_rules_unavailable": return "Limites de contrats indisponibles. Reconnecte-toi puis réessaie."
		"deal_review": return "Les deux copies du contrat divergent. Contacte l’assistance."
		"peer_not_enough_stock": return "Le vendeur manque de stock. Réessaie après son réapprovisionnement."
		"peer_no_energy": return "Le vendeur manque d’énergie. Réessaie après la recharge."
		"peer_storage_full": return "Le stock de l’acheteur est plein. Attends qu’il libère de la place."
		"peer_insufficient_funds": return "L’acheteur manque de ducats. Réessaie plus tard."
		"withdrawn": return "proposition retirée"
		"expired": return "échéance dépassée"
		"unknown_partner": return "Cette société est indisponible."
		"unknown_deal": return "Contrat introuvable."
		"not_sales_building": return "Il faut un bâtiment de vente."
		"line_busy": return "Cette ligne est déjà occupée."
		"not_sellable_here": return "Ce bâtiment ne vend pas ce produit aux PNJ."
		"storage_full": return "Stockage plein : monte le bâtiment ou l'entrepôt de niveau."
		"resigned": return "résilié"
		"account_removed": return "ce joueur a quitté le jeu"
		"done": return "livraison unique effectuée"
		"bad_recurrence": return "Récurrence invalide."
		"no_sale": return "Aucune vente en cours ici."
		"bad_line": return "Emplacement inconnu."
		"already_claimed": return "Récompense déjà récupérée."
		"unknown_mission": return "Mission inconnue."
		"mission_not_done": return "La mission n'est pas encore accomplie."
		"not_enough_stock": return "Stock insuffisant."
		"society_exists": return "Ta société existe déjà."
		"invalid_name": return "Le nom doit faire entre 2 et 24 caractères."
		"invalid_family": return "Métier inconnu."
		"parcel_taken": return "Cette parcelle est déjà prise."
		"bid_changed": return "Une nouvelle mise a été déposée. Rouvre le devis pour enchérir."
		"auction_only": return "Cette parcelle se vend aux enchères."
		"level_too_low": return "Ton niveau est trop bas pour cette parcelle."
		"land_price_changed": return "Le prix a changé. Vérifie le nouveau montant avant de confirmer."
		"slot_locked": return "Cet emplacement d’activité est encore verrouillé."
		"no_matching_enterprise": return "Ton entreprise sans parcelle doit d'abord recevoir une parcelle de son métier."
		"insufficient_funds": return "Fonds insuffisants."
		"unknown_parcel": return "Parcelle inconnue."
		"candidate_unavailable": return "Ce candidat n'est plus disponible."
		"employee_cap_reached": return "Plafond d'employés atteint pour ton niveau."
		"unknown_employee": return "Employé inconnu."
		"warehouse_full": return "Entrepôt de l'entreprise plein : vends du stock ou améliore l'entrepôt."
		"training_busy": return "Cet employé est en formation : il ne peut pas être mis en vente."
		"already_training": return "Cet employé est déjà en formation."
		"skill_max": return "Cette compétence est déjà au maximum."
		"unknown_skill": return "Compétence inconnue."
		"manager_locked": return "Les managers se débloquent au niveau %d de société." % DataRegistry.ruleset.manager_min_level()
		"manager_not_worker": return "Un manager dirige une entreprise : il ne travaille pas sur une ligne."
		"not_a_manager": return "Cet employé n'est pas un manager."
		"manager_taken": return "Cette entreprise a déjà un manager."
		"unknown_enterprise": return "Entreprise inconnue."
		"team_changed": return "L’équipe a changé depuis ton choix. Vérifie les postes avant de relancer."
		"employee_busy": return "Déjà affecté à une autre ligne. Libère cet employé pour le déplacer."
		"employee_unavailable": return "Cet employé est indisponible pour la ligne."
		"team_full": return "Tous les postes de ce bâtiment sont occupés (améliore-le pour en avoir plus)."
		"unknown_line": return "Cette ligne de production n'existe pas."
		"queue_full": return "La file de production est pleine."
		"no_staff": return "Affecte d'abord un employé à cette ligne."
		"too_long": return "Durée trop longue : réduis la quantité."
		"no_buyers": return "À ce prix, personne n'achète : baisse-le."
		"invalid_count": return "Quantité invalide."
		"upgrading": return "Travaux en cours : le bâtiment ne produit pas."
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
		# --- monde en ligne ---
		"listing_gone": return "Cette annonce n'est plus disponible : un autre joueur a été plus rapide."
		"quantity_unavailable": return "Il ne reste plus assez d'unités à ce prix."
		"price_changed": return "Le prix de l'annonce a changé : rouvre le marché."
		"own_listing": return "C'est ta propre annonce."
		"command_conflict": return "Cette action a déjà été enregistrée avec un autre contenu : recommence."
		"rate_limited": return "Trop d'actions à la suite : patiente un instant."
		"unsupported_online": return "Indisponible dans un monde en ligne."
		"world_unavailable": return "Le monde redémarre : réessaie dans un instant."
		"unauthorized": return "Session expirée : reconnecte-toi."
		"unreachable": return "Serveur injoignable."
	return "Action impossible (%s)." % code


func _blocked_text(code: String, required_level: int) -> String:
	match code:
		"level_too_low": return "Niveau %d requis" % required_level
		"insufficient_funds": return "Fonds insuffisants"
		"no_matching_enterprise": return "Métier non compatible"
		"family_locked": return "Catégorie verrouillée"
		"no_society": return "Fonde ta société"
		"parcel_taken": return "Déjà prise"
	return "Indisponible"


func _family_color(id: String) -> Color:
	return WorldMapView.FAMILY_COLORS.get(id, UiTheme.GREY)


## Filtre de parcelles du HUD (états / types / raretés masqués) : la carte cache les parcelles et les compteurs suivent.
var _parcel_filters: Dictionary = {}


func _on_parcel_filter_changed(filters: Dictionary) -> void:
	_parcel_filters = filters
	_map.set_filter(filters)
	_update_counts(_state())


## Parcelles libres et possédées par continent (étiquettes du globe). Avec un filtre, seules celles qui le passent comptent.
func _update_counts(st: GameState) -> void:
	var free := _plots_by_continent.duplicate()
	var mine := {}
	for pid in st.owners:
		var owned_in := str(_parcels_by_id.get(int(pid), {}).get("continent", ""))
		mine[owned_in] = int(mine.get(owned_in, 0)) + 1
	var filtered := _parcel_filters.values().any(func(group: Dictionary) -> bool: return not group.is_empty())
	if filtered:
		free = {}
		var known := {}
		for d: Dictionary in _world.parcels:
			if st.owners.has(int(d.id)) or st.world_owners.has(int(d.id)):
				continue
			if not ParcelFilter.hides(_parcel_filters, _acquisition_state(st, d, known), str(d.rarity), str(d.family), str(d.family2)):
				free[d.get("continent", "")] = int(free.get(d.get("continent", ""), 0)) + 1
	else:
		var taken := st.owners.duplicate()
		taken.merge(st.world_owners)   # monde en ligne : les parcelles des autres sociétés ne sont plus libres
		for pid in taken:
			var taken_in := str(_parcels_by_id[int(pid)].get("continent", ""))
			free[taken_in] = int(free.get(taken_in, 0)) - 1
	_globe.set_counts(free, mine)
	var hidden: Dictionary = _parcel_filters.get("state", {})
	var buyable_only := hidden.has_all(["owned", "auction", "locked"]) and not hidden.has("buyable")
	var found: bool = not free.is_empty() if _map.continent.is_empty() else free.has(_map.continent)
	_hud.parcel_filter().show_empty_results(buyable_only and not found)


## État d'une parcelle libre pour ce joueur, comme dans la maquette : « locked » si son niveau ne suffit pas, sinon
## « auction » ou « buyable », même sans les ducats (la fiche le dit). `known` évite de refaire 4 200 fois le même contrôle.
func _acquisition_state(st: GameState, d: Dictionary, known: Dictionary) -> String:
	var kind := "%s %s %s" % [d.rarity, d.family, d.family2]
	if not known.has(kind):
		var rs: Ruleset = DataRegistry.ruleset
		if not AcquisitionRules.eligible(rs, st, d).ok:
			known[kind] = "locked"
		else:
			known[kind] = "auction" if rs.acquisition_mode(str(d.rarity)) == "system_auction" else "buyable"
	return known[kind]


func _refresh_continent_header(st: GameState) -> void:
	var name := _map.continent
	var count := 0
	var companies := {}
	if not name.is_empty():
		for pid in st.owners:
			var plot: Dictionary = _parcels_by_id.get(int(pid), {})
			if plot.get("continent", "") == name:
				count += 1
				companies[int(st.owners[pid])] = true
	_hud.parcel_filter().set_continent(name, count, companies.size())


## Ce que la carte du continent dessine : l'état de chaque parcelle, puis le bâtiment et le drapeau des possédées.
func _update_map_plots(st: GameState) -> void:
	var states := {}
	var known := {}
	for d: Dictionary in _world.parcels:
		states[int(d.id)] = _acquisition_state(st, d, known)
	var lands := {}
	for pid in st.world_owners:
		states[int(pid)] = "taken"
		lands[int(pid)] = {"art": _first_building(st.world_owners[pid].get("display", {})), "flag": _society_color(int(st.world_owners[pid].holding))}
	for sale: Dictionary in st.world_sales.values():
		if sale.status == "open":
			states[int(sale.pid)] = "player_auction"
	var mine := st.public_plots()
	for pid in st.owners:
		states[int(pid)] = "owned"
		lands[int(pid)] = {"art": _first_building(mine.get(int(pid), {}))}
	_map.set_plots(states, lands)


## Image du bâtiment du premier emplacement construit, ou "" pour un terrain nu.
func _first_building(land: Dictionary) -> String:
	var sites: Array = land.get("sites", []).duplicate()
	sites.sort_custom(func(a: Array, b: Array) -> bool: return int(a[1]) < int(b[1]))
	return ParcelVisuals.picture_path(str(sites[0][0]), int(sites[0][2])) if not sites.is_empty() else ""


## Une couleur stable par société, tirée comme dans la maquette (saturation 70 %, luminosité 55 %).
func _society_color(holding: int) -> Color:
	var x := sin(holding * 12.9898 + 5 * 78.233) * 43758.5453
	# Teinte, saturation 70 %, luminosité 55 % → teinte, saturation, valeur.
	return Color.from_hsv(floorf((x - floorf(x)) * 360.0) / 360.0, 0.63 / 0.865, 0.865)


# --- Carte -> HUD -----------------------------------------------------------------------

## Coordonnées lisibles : x = longitude, y = −latitude.
func _coords_text(parcel: Dictionary) -> String:
	var lon: float = float(parcel["x"])
	var lat: float = -float(parcel["y"])
	return "%.1f° %s · %.1f° %s" % [absf(lat), "N" if lat >= 0.0 else "S", absf(lon), "E" if lon >= 0.0 else "O"]


func _land_price_text(price: int) -> String:
	return Money.format_short(price) if price >= 0 else "Hors capacité de paiement"


## Lignes « Détails du terrain » de la vue parcelle : [icône, libellé, valeur].
func _parcel_sheet_rows(rs: Ruleset, st: GameState, parcel: Dictionary) -> Array:
	var pid: int = int(parcel["id"])
	var regions: Array = _world["regions"]
	var rarity: String = str(parcel["rarity"])
	var owned: bool = st.owners.has(pid)
	var rows: Array = []
	if st.taken_by_other(pid):
		rows.append([UiIcon.Kind.PERSON, "Propriétaire", str((st.world_owners[pid] as Dictionary)["name"])])
		rows.append([UiIcon.Kind.PIN, "Emplacement", _coords_text(parcel)])
		rows.append([UiIcon.Kind.MAP, "Région", str((regions[int(parcel["region"])] as Dictionary)["name"])])
		rows.append([UiIcon.Kind.LOCK, "Statut", "Aux enchères" if st.sale_on(pid) != "" else "Occupée par une autre société"])
		return rows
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
			status = "Libre · " + _parcel_blocked_text(rs, parcel, str(check.reason)).to_lower()
	if st.for_sale(pid):
		status = "Aux enchères"
	rows.append([UiIcon.Kind.LOCK if status.contains("niveau") else UiIcon.Kind.STAR, "Statut", status])
	if owned:
		rows.append([UiIcon.Kind.FACTORY, "Entreprise", str(st.enterprise(int(st.owners[pid])).get("name", "?"))])
		var activities := PackedStringArray()
		for building: Dictionary in st.buildings:
			if int(building.parcel_id) == pid:
				activities.append(_activity_label(rs, building))
		rows.append([UiIcon.Kind.HAMMER, "Développement", " · ".join(activities) if not activities.is_empty() else "Terrain nu"])
		rows.append([UiIcon.Kind.COINS, "Valeur", Money.format_short(rs.parcel_price_cents(rarity))])
	else:
		rows.append([UiIcon.Kind.FACTORY, "Entreprise", "Aucune"])
		rows.append([UiIcon.Kind.STAR, "Niveau requis", str(rs.min_level_for_rarity(rarity))])
		rows.append([UiIcon.Kind.COINS, "Prix", _land_price_text(rs.purchase_price(parcel, st.owned_count()))])
	return rows


## Action d'acquisition possible sur une parcelle libre : {"action": acquire|bid|blocked, "blocked_text"}.
func _acquire_action(rs: Ruleset, st: GameState, parcel: Dictionary) -> Dictionary:
	var rarity: String = str(parcel["rarity"])
	var check: Dictionary = AcquisitionRules.check(rs, st, parcel)
	if bool(check["ok"]):
		return {"action": "acquire", "blocked_text": ""}
	if str(check["reason"]) == "auction_only" and st.has_society() and rs.can_acquire_rarity(st.level(), rarity):
		return {"action": "bid", "blocked_text": ""}
	return {"action": "blocked", "blocked_text": _parcel_blocked_text(rs, parcel, str(check.reason))}


func _parcel_blocked_text(rs: Ruleset, parcel: Dictionary, reason: String) -> String:
	if reason == "family_locked":
		var first := str(parcel.family)
		var second := str(parcel.get("family2", ""))
		if second != "" and rs.family_unlock_level(second) < rs.family_unlock_level(first):
			first = second
		return "%s · niveau %d requis" % [rs.family_name(first), rs.family_unlock_level(first)]
	return _blocked_text(reason, rs.min_level_for_rarity(parcel.rarity))


## Ce que produit un bâtiment, toutes recettes confondues.
func _building_products(rs: Ruleset, def: Dictionary) -> String:
	if def.id == EnergyRules.PLANT:
		return "+%s énergie solaire/h · +%d de capacité" % [EnergyRules.exact_amount(def.solar_milli_hour), def.capacity]
	var names := PackedStringArray()
	for recipe: Dictionary in rs.recipes_of(def):
		for output: Dictionary in recipe.outputs:
			var name := rs.product_name(str(output.product))
			if not name in names:
				names.append(name)
	return "Vend tes produits finis aux clients PNJ" if names.is_empty() else ", ".join(names)


## Matières et durée d'un cycle de la première recette.
func _building_recipe(rs: Ruleset, def: Dictionary) -> String:
	if def.id == EnergyRules.PLANT:
		return "Automatique · sans employé · une par parcelle"
	if def.get("recipe") == null:
		return rs.family_name(str(def.family))
	var inputs := PackedStringArray()
	for input: Dictionary in def.recipe.inputs:
		inputs.append("%d %s" % [input.qty, rs.product_name(str(input.product))])
	return "%s · %s" % ["Sans matière première" if inputs.is_empty() else ", ".join(inputs), GameTime.duration(ProductionRules.cycle_ms(def.recipe))]


func _parcel_construction_info(rs: Ruleset, st: GameState, parcel: Dictionary) -> Dictionary:
	var catalogue := rs.parcel_catalogue(parcel, st.level())
	var recommendation: Dictionary = catalogue.recommended
	var caption := ""
	if not recommendation.is_empty():
		var required := rs.building_required_level(recommendation)
		caption = "%s · accessible" % recommendation.name if required <= st.level() else "%s · dès le niveau %d" % [recommendation.name, required]
	var info := {"recommendation": caption}
	for group: String in ["adapted", "others"]:
		var rows := []
		for def: Dictionary in catalogue[group]:
			var required := rs.building_required_level(def)
			var bonus := "" if def.id == EnergyRules.PLANT else " · ".join(rs.site_bonus_text(parcel, def.family).split(" · ").slice(2)).to_lower()   # sans le rang ni la spécialité
			rows.append({"id": def.id, "name": def.name, "level": required,
				"level_ok": st.level() >= required, "affordable": st.cash() >= int(def.cost_cents),
				"price_text": Money.grouped(roundi(int(def.cost_cents) / 100.0)) + " d",
				"products": _building_products(rs, def), "detail": _building_recipe(rs, def) + ("" if bonus == "" else " · " + bonus)})
		info[group] = rows
	return info


func _parcel_bonuses(rs: Ruleset, parcel: Dictionary) -> PackedStringArray:
	var bonuses := PackedStringArray()
	for family: String in [parcel.family, parcel.get("family2", "")]:
		var description := rs.site_bonus_text(parcel, family)
		if not description.is_empty():
			bonuses.append(description)
	return bonuses


func _on_parcel_selected(parcel: Dictionary) -> void:
	_bought_parcel = -1
	_selected_parcel = int(parcel.id)
	_show_plot_sheet(parcel)


## Fiche ouverte : ses montants et ses boutons suivent l'état de la partie.
func _refresh_plot_sheet() -> void:
	if _selected_parcel >= 0 and _parcels_by_id.has(_selected_parcel) and _hud.is_card_open():
		_show_plot_sheet(_parcels_by_id[_selected_parcel])


func _show_plot_sheet(parcel: Dictionary) -> void:
	var st := _state()
	var pid := int(parcel.id)
	var title := str(parcel.get("name", ParcelAtlas.title(parcel)))
	var blocks := _plot_sheet(st, parcel)
	if _bought_parcel == pid and st.owners.has(pid):
		title = "C’est ta première parcelle" if st.owned_count() == 1 else "Parcelle achetée"
		blocks = [["text", "%s est à toi. Il te reste %s ducats." % [parcel.get("name", title), Money.amount(st.cash())]],
			["button", "Voir la parcelle", "open", "gold"], ["button", "Rester sur la carte", "stay", "dark"]]
	_hud.show_parcel(pid, title, blocks, _hud.card_side(pid, _map.is_left(pid, _hud.card_divider())))


## Prix affiché en ducats entiers, comme dans la maquette.
func _ducats(cents: int) -> String:
	return Money.grouped(roundi(cents / 100.0)) + " ducats"


## Mise à battre sur une parcelle vendue par un joueur, sinon mise de départ ; {} sans vente.
func _open_sale(st: GameState, pid: int) -> Dictionary:
	var id := st.sale_on(pid)
	if id.is_empty():
		return {}
	var sale: Dictionary = st.world_sales[id]
	return {"price": int(sale.bid if sale.count else sale.start), "started": bool(sale.count)}


## Première mise possible aux enchères du jeu : la réserve, puis la mise en cours ; le droit d'expansion s'ajoute.
func _land_auction(st: GameState, parcel: Dictionary) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var key := str(parcel.id)
	var active: Dictionary = st.world_bids.get(key, st.society.get("land_bids", {}).get(key, {}))
	var reserve := rs.parcel_price_cents(str(parcel.rarity))
	var full := rs.purchase_price(parcel, st.owned_count())
	return {"price": int(active.get("bid", 0)) if int(active.get("bid", 0)) > 0 else reserve, "started": int(active.get("bid", 0)) > 0,
		"duty": maxi(0, full - reserve), "affordable": full >= 0}


## Plus petit niveau qui ouvre cette parcelle : sa rareté et au moins un de ses types.
func _required_level(parcel: Dictionary) -> int:
	var rs: Ruleset = DataRegistry.ruleset
	var family := rs.family_unlock_level(str(parcel.family))
	if str(parcel.get("family2", "")) != "":
		family = mini(family, rs.family_unlock_level(str(parcel.family2)))
	return maxi(rs.min_level_for_rarity(str(parcel.rarity)), family)


func _plot_sheet(st: GameState, parcel: Dictionary) -> Array:
	var rs: Ruleset = DataRegistry.ruleset
	var pid := int(parcel.id)
	var owned := st.owners.has(pid)
	var kinds := rs.family_name(str(parcel.family))
	if str(parcel.family2) != "":
		kinds += " + " + rs.family_name(str(parcel.family2))
	var owner_text := "Toi" if owned else (str(st.world_owners[pid].name) if st.taken_by_other(pid) else "Aucun")
	var blocks: Array = [["rows", [["Région", str(_world.regions[int(parcel.region)].name)], ["Terrain", rs.biome_name(int(parcel.biome))],
		["Type", kinds], ["Rang", str(parcel.rarity)], ["Propriétaire", owner_text]]]]
	var visit := ["button", "Voir la parcelle", "view", "dark"]
	var sale := _open_sale(st, pid)
	if owned:
		if not sale.is_empty():
			blocks.append_array([["price", _ducats(sale.price)], ["text", _bid_note(sale)]])
		blocks.append(["button", "Voir la parcelle", "open", "gold"])
		if not sale.is_empty():
			blocks.append(["button", "Voir la vente", "auction", "dark"])
	elif not sale.is_empty():
		blocks.append_array([["price", _ducats(sale.price)], ["text", _bid_note(sale)], ["button", "Enchérir", "auction", "gold"], visit])
	elif st.taken_by_other(pid):
		blocks.append_array([["text", "Cette parcelle appartient déjà à un joueur du serveur."], ["button", "Voir la parcelle", "view", "gold"]])
	else:
		match _acquisition_state(st, parcel, {}):
			"locked":
				if st.has_society():
					blocks.append_array([["button", "Niveau %d requis" % _required_level(parcel), "", "gold"], ["text", "Tu es niveau %d." % st.level()]])
				else:
					blocks.append(["button", "Fonde ta société", "", "gold"])
			"auction":
				var auction := _land_auction(st, parcel)
				blocks.append(["price", _ducats(auction.price)])
				blocks.append(["text", _bid_note(auction) + ("" if auction.duty == 0 else " Droit d’expansion en plus : %s." % _ducats(auction.duty))])
				blocks.append(["button", "Enchérir", "bid" if auction.affordable else "", "gold"])
			"buyable":
				var price := rs.purchase_price(parcel, st.owned_count())
				blocks.append(["price", _ducats(price) if price >= 0 else "Hors capacité de paiement"])
				if price < 0 or st.cash() < price:
					blocks.append_array([["button", "Ducats insuffisants", "", "gold"], ["text", "Tu as %s ducats." % Money.amount(st.cash())]])
				else:
					blocks.append(["button", "Choisir cette parcelle" if st.owned_count() == 0 else "Acheter", "acquire", "gold"])
		blocks.append(visit)
	return blocks


func _bid_note(auction: Dictionary) -> String:
	return "Vente aux enchères : ce montant est la mise %s." % ("en cours" if auction.started else "de départ")


## Deuxième ligne de l'infobulle de la carte, sous le nom de la parcelle.
func _plot_tip(parcel: Dictionary) -> String:
	var st := _state()
	var pid := int(parcel.id)
	var sale := _open_sale(st, pid)
	if st.owners.has(pid):
		return "À toi"
	if not sale.is_empty():
		return "Enchère dès " + _ducats(sale.price)
	if st.taken_by_other(pid):
		return str(st.world_owners[pid].name)
	match _acquisition_state(st, parcel, {}):
		"locked":
			return "Libre · niveau %d requis" % _required_level(parcel)
		"auction":
			return "Enchère dès " + _ducats(_land_auction(st, parcel).price)
	return "Libre · " + _ducats(DataRegistry.ruleset.purchase_price(parcel, st.owned_count()))


# --- HUD -> commandes -------------------------------------------------------------------

## Fiche de détail de l'énergie commune : solde, plafond, régénération par heure et contribution de chaque entreprise.
## Réserve d'énergie de la société, en millièmes.
func _energy_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	return {"now": EnergyRules.now_milli(rs, st), "cap": EnergyRules.total_cap_milli(rs, st), "regen": EnergyRules.total_regen_milli(rs, st),
		"solar":EnergyRules.solar_rate(rs, st), "green":st.solar_pool}


## Compteur de parcelles de la barre du haut : la fenêtre Parcelles, à la place où elle était si `saved` le dit.
func _open_properties(saved: Dictionary = {}) -> void:
	_close_all_screens(true)
	_show_panel("companies")
	if not saved.is_empty():
		_panel.parcels.restore(saved)


func _open_energy() -> void:
	var popup := EnergyPopup.new(_energy_info(_state()), _hud.find_child("EnergyPill", true, false), _hud)
	popup.navigate.connect(_energy_link)
	add_child(popup)
	_tut_flag("energy")


func _energy_link(action: String) -> void:
	if action == "solar":
		_solar_sites()
		return
	_close_all_screens()
	_open_market(action)
	if not is_instance_valid(_market_panel):
		return
	if action == "buy":
		_market_panel._choose(-1)
	elif is_instance_valid(_market_panel.desk):
		_market_panel.desk._choose("energy", "")


func _solar_sites() -> void:
	var st := _state()
	var def := DataRegistry.ruleset.building(EnergyRules.PLANT)
	_open_form(def.name, "%s · +%d de capacité · +%s/h" % [_ducats(def.cost_cents), def.capacity, EnergyRules.exact_amount(def.solar_milli_hour)], func(dialog: NightDialog) -> void:
		var order := st.owners.keys()
		if _parcel_view_id in order:
			order.erase(_parcel_view_id)
			order.push_front(_parcel_view_id)
		if order.is_empty():
			dialog.body.add_child(NightKit.paragraph("Achète une parcelle pour installer une centrale.", 15*dialog.k))
		for pid: int in order:
			var title := ParcelAtlas.title(_parcels_by_id[pid])
			var plant := EnergyRules.plant(st, pid)
			var free := -1
			for i in st.available_sites(pid):
				if st.building_on(pid, i).is_empty():
					free = i
					break
			if not plant.is_empty():
				_solar_choice(dialog, title + " · Voir la centrale", pid, plant.slot, "find")
			elif st.for_sale(pid):
				dialog.body.add_child(NightKit.paragraph(title + " · Aux enchères", 14*dialog.k))
			elif free >= 0:
				_solar_choice(dialog, title + " · Construire", pid, free, "build")
			else:
				dialog.body.add_child(NightKit.paragraph(title + " · Choisis le bâtiment à remplacer", 14*dialog.k))
				for i in st.available_sites(pid):
					var b := st.building_on(pid, i)
					_solar_choice(dialog, "Activité %d · %s" % [i+1, DataRegistry.ruleset.building(b.type).name], pid, i, "replace")
		dialog.add_action("Fermer","neutral",_close_info))


func _solar_choice(dialog: NightDialog, text: String, pid: int, slot: int, mode: String) -> void:
	var button := UiNight.button(text, "dark", dialog.k, func() -> void:
		_close_info()
		var st := _state()
		if not st.owners.has(pid):
			return
		if mode == "replace":
			_replace_activity(pid, slot, EnergyRules.PLANT)
			return
		_close_all_screens()
		_open_parcel_view(pid, slot)
		if mode == "build" and st.building_on(pid,slot).is_empty():
			_parcel_view.build_pressed.emit(EnergyRules.PLANT))
	button.custom_minimum_size.y = 44*dialog.k
	button.clip_text = true
	dialog.body.add_child(button)


## Petite fenêtre ouverte, ou null : une seule à la fois.
func _popup() -> NightPopup:
	return get_tree().get_first_node_in_group(NightPopup.GROUP) as NightPopup


## Gestes de l'onglet Parcelles. En quittant une parcelle ouverte d'ici, on retrouve la liste à la même place.
func _on_parcel_asked(kind: String, args: Array) -> void:
	if kind == "appearance":
		_open_appearance(int(args[0]))
		return
	if kind == "first":
		_close_all_screens()
		_map.go_home()
		_hud.parcel_filter().only_buyable()
		if not _state().has_society():
			_show_founding()
		return
	var pid := int(args[0])
	var st := _state()
	if not st.owners.has(pid):
		_refresh_management(st)
		return
	if kind == "auction" or st.for_sale(pid):
		_on_action_pressed("auction", pid)
		return
	var restore: Dictionary = _panel.parcels.context()
	match kind:
		"parcel":
			_fade(func() -> void:
				_close_all_screens()
				_open_parcel_view(pid)
				_return_to_properties = restore)
			return
		"line":
			var b := st.building_on(pid, int(args[1]))
			if b.is_empty():
				return
			_open_line(b, int(args[2]), DataRegistry.ruleset.is_sales(DataRegistry.ruleset.building(str(b.type))))
		"slot":
			_close_all_screens()
			_open_parcel_view(pid, int(args[1]))
			_parcel_view.set_section("upgrade" if int(args[1]) >= st.available_sites(pid) else "building_card")
		"warehouse":
			_close_all_screens()
			_open_parcel_view(pid)
			_parcel_view.open_service_pad(int(args[1]))
	_return_to_properties = restore


## Un chantier est soit une amélioration d'activité, soit le chantier localisé d'un siège.
## Une durée de construction nulle ne crée pas de chantier.
func _parcel_works(st: GameState) -> Dictionary:
	var sites := {}
	var rs := DataRegistry.ruleset
	for building: Dictionary in st.buildings:
		var pid := int(building.parcel_id)
		var to := int(building.get("upgrade_to", 0))
		if to > 0 and st.owners.has(pid):
			if not sites.has(pid):
				sites[pid] = []
			sites[pid].append({"name": rs.building(str(building.type)).name, "action": "Construction" if to == 1 else "Amélioration niv. %d" % to,
				"left_ms": GameTime.work_left(building), "left": int(building.get("upgrade_left", -1))})
	for key in st.parcel_development:
		var pid := int(key)
		var land := st.plot_state(pid)
		var tasks: Dictionary = land.services.duplicate()
		tasks["parcel"] = land
		for kind in tasks:
			var task: Dictionary = tasks[kind]
			var to := int(task.upgrade_to)
			if to == 0:
				continue
			if not sites.has(pid):
				sites[pid] = []
			sites[pid].append({"name": "Parcelle" if kind == "parcel" else rs.hq_kind(kind).name,
				"action": "Construction" if to == 1 else "Amélioration niv. %d" % to, "left_ms": GameTime.work_left(task), "left": int(task.upgrade_left)})
	for jobs: Array in sites.values():
		jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if a.left_ms == b.left_ms:
				return str(a.name) < str(b.name)
			return a.left_ms < b.left_ms)
	return sites


# --- Recherche du HUD ---------------------------------------------------------------------------------

func _search_provider(query: String) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	if _search_parcel_index.is_empty() and not _world.is_empty():
		_search_parcel_index = SearchRules.build_parcel_index(rs, _world)   # données stables : indexées une seule fois
	return SearchRules.run(rs, st, _search_parcel_index, _all_rank_entries(st), query)


## Parcelles du joueur, proposées avant la saisie.
func _my_plots() -> Array:
	var out: Array = []
	for pid: int in _state().owners:
		if _parcels_by_id.has(pid):
			var plot: Dictionary = _parcels_by_id[pid]
			out.append({"id": pid, "title": ParcelAtlas.title(plot), "sub": str((_world.regions[int(plot.region)] as Dictionary).name)})
	return out


## Ferme les écrans ouverts (fiches, marché, employés, entreprises, vente) avant une destination de recherche.
func _close_all_screens(keep_parcel_view: bool = false) -> void:
	if _popup() != null:
		_popup().close()
	_close_info()
	_close_market()
	_close_employees()
	_close_stocks()
	_close_panel()
	if not keep_parcel_view:
		_close_parcel_view(false)


func _on_search_go(group: String, data: Dictionary) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st: GameState = _state()
	match group:
		"parcels":
			var pid: int = int(data["id"])
			if not _parcels_by_id.has(pid):
				_search.refresh_modal("Cette parcelle n'existe plus : liste actualisée.")
				return
			_search.close_all()
			_close_all_screens()
			_hud.set_back_visible(true)
			_map.focus_parcel_by_id(pid)   # ouvre la bonne région, centre la parcelle et affiche sa fiche habituelle
		"players":
			var found: bool = false
			for e in _all_rank_entries(st):
				if int((e as Dictionary)["id"]) == int(data["id"]):
					found = true
			if not found:
				_search.refresh_modal("Ce joueur n'est plus dans le classement : liste actualisée.")
				return
			_search.close_all()
			_close_all_screens()
			_open_ranking("level")
			_show_player_sheet(int(data["id"]), "level")
		"lines":
			var b := st.building_by_id(int(data["building_id"]))
			var li: int = int(data["line"])
			var alive: bool = not b.is_empty() and li < (b["lines"] as Array).size() and bool(((b["lines"] as Array)[li] as Dictionary).get("running", false)) \
				and not (((b["lines"] as Array)[li] as Dictionary)["queue"] as Array).is_empty()
			if not alive:
				_search.refresh_modal("La production de cette ligne est terminée : liste actualisée.")
				return
			_search.close_all()
			_close_all_screens()
			_open_parcel_view(int(data["parcel_id"]), int(b.slot))
			_parcel_view.focus_line(li)
		"stock":
			var eid: int = int(data["enterprise_id"])
			var pid2: String = str(data["product_id"])
			if StockRules.total(st, pid2) <= 0:
				_search.refresh_modal("Ce stock a changé : liste actualisée.")
				return
			_search.close_all()
			_close_all_screens()
			_open_inventory(eid, pid2)


func _on_nav_pressed(id: String) -> void:
	# Une seule grande fenêtre à la fois : celle d'un bâtiment se ferme quand la barre en ouvre une autre.
	if is_instance_valid(_parcel_view) and _parcel_view.screen_visible() and not id in ["notifications", "p:production", "p:team"]:
		_parcel_view.set_section("")
	if id in ["map","companies","stocks","market","finance","ranking"] and not is_instance_valid(_parcel_view):
		if is_instance_valid(_stocks) or is_instance_valid(_market_panel) or is_instance_valid(_panel) or is_instance_valid(_info_panel):
			_close_all_screens(true)
	if id.begins_with("p:"):
		var sec: String = id.substr(2)
		if sec == "back":
			_parcel_to_globe()
		elif sec == "parcels":
			_open_panel("companies")
		elif sec == "market":
			_open_market()
		elif sec == "team" and _parcel_view != null and _parcel_mode(_state(), _parcel_view_id) == 1:
			_open_employees()
		elif _parcel_view != null and is_instance_valid(_parcel_view):
			_parcel_view.set_section(sec)
			_update_parcel_nav(_state())
		return
	match id:
		"map":
			_hud.hide_card()
			_go_globe()
		"my_parcels":
			_open_properties()
		"my_stocks", "stocks":
			_open_inventory()
		"companies":
			_open_panel("companies")
		"market":
			_notifications.mark_menu_read(id)
			_open_market()
		"employees":
			_notifications.mark_menu_read(id)
			_open_employees()
		"finance":
			_notifications.mark_menu_read(id)
			_open_panel("evolution")
		"shop":
			_open_shop()
		"settings":
			_open_settings()
		"profile":
			_open_profile()
		"notifications":
			_open_notifications()
		"ranking":
			_open_ranking("level")
		_:
			_hud.toast("Bientôt disponible")


func _back_info() -> void:
	if _info_panel.ranking != null and _info_panel.ranking.leave_land():
		return
	if _info_panel.ranking != null and _ranking_player >= 0:
		_close_info()
	elif _info_panel.has_meta("rank_return"):
		var state: Dictionary = _info_panel.get_meta("rank_return")
		_open_ranking(state.metric)
		if is_instance_valid(_info_panel) and _info_panel.ranking != null:
			_info_panel.ranking.restore(state)
	else:
		_close_info()


func _close_info() -> void:
	if _info_panel != null and is_instance_valid(_info_panel):
		if _info_panel.ranking != null or _info_panel.has_meta("rank_return"):
			_hud.highlight_nav()
		if _info_panel.get_meta("restore_search", false):
			_search_layer.show()
		_info_panel.hide()
		_info_panel.queue_free()
	_info_panel = null


## Tutoriel pas à pas (TutorialGuide) : halo + flèche sur l'élément à toucher, écran verrouillé pendant l'étape, carte
## d'instruction avec « Passer l'étape » et « Quitter le tutoriel ». Les étapes sont dans empire/data/tutorial.json.
var _guide: TutorialGuide = null
var _tut_welcome: bool = false     # Le tutoriel attend un choix explicite, même si la bienvenue est refermée.
var _tut_block_toast: float = -10.0


func _setup_guide() -> void:
	_guide = TutorialGuide.new()
	_guide.name = "TutorialGuide"
	_guide.host = self
	_guide.avoid_provider = func() -> Rect2:
		var nr: Control = _hud.get("_nav_row") as Control
		return nr.get_global_rect() if nr != null and nr.is_visible_in_tree() else Rect2()
	add_child(_guide)
	_guide.next_pressed.connect(_tut_advance)
	_guide.skip_pressed.connect(_tut_advance)
	_guide.quit_pressed.connect(func() -> void:
		GameSettings.set_value("show_tutorial", false)
		_hud.toast("Tutoriel quitté. Tu peux le reprendre dans Paramètres › Aide de jeu.")
		_refresh_tutorial(_state()))
	_guide.welcome_chosen.connect(func(start: bool) -> void:
		_tut_welcome = false
		if not start:
			GameSettings.set_value("show_tutorial", false)
			_hud.toast("Tutoriel passé. Tu peux le lancer dans Paramètres › Aide de jeu.")
		_refresh_tutorial(_state()))
	_guide.blocked_pressed.connect(func() -> void:
		var now: float = Time.get_ticks_msec() / 1000.0
		if now - _tut_block_toast > 2.5:
			_tut_block_toast = now
			_hud.toast("Touche l'élément entouré, ou passe l'étape."))


func _tut_advance() -> void:
	GameSettings.set_value("tutorial_step", int(GameSettings.get_value("tutorial_step")) + 1)
	_refresh_tutorial(_state())


## Écran de bienvenue au lancement d'une nouvelle société : Commencer / Passer le tutoriel.
func _tut_offer(st: GameState) -> void:
	if _guide == null or not bool(GameSettings.get_value("show_tutorial")) or int(GameSettings.get_value("tutorial_step")) != 0 or not st.has_society():
		return
	_tut_welcome = true
	_guide.show_welcome("Bienvenue, Président !", "Ta société est fondée. Je te guide pas à pas : acheter une parcelle, construire, recruter, produire, suivre ton énergie et tes entrepôts, puis vendre. À chaque étape, l'élément à toucher est entouré. Tu peux quitter le tutoriel à tout moment.")


func _refresh_tutorial(st: GameState) -> void:
	if _guide == null:
		return
	var steps: Array = TutorialRules.steps()
	var idx: int = int(GameSettings.get_value("tutorial_step"))
	while idx < steps.size() and str((steps[idx] as Dictionary)["check"]) != "manual" and TutorialRules.is_done(str((steps[idx] as Dictionary)["check"]), st, _tut_flags, _selected_parcel):
		idx += 1
		GameSettings.set_value("tutorial_step", idx)
	var show: bool = bool(GameSettings.get_value("show_tutorial")) and idx < steps.size() and st.has_society() and not _tut_welcome
	if not show:
		_guide.clear_step()
		return
	var step: Dictionary = steps[idx]
	var waiting: bool = step.has("wait") and TutorialRules.is_waiting(str(step["wait"]), st)
	_guide.set_step(idx, steps.size(), step, waiting)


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
	if Authority.is_remote:
		all.append_array(st.world_players.duplicate(true))
		var remote := Authority.current as RemoteAuthority
		for row: Dictionary in all:
			var id := remote.holding_id if row.is_player else int(row.id)
			var profile: Dictionary = remote.profiles.get(id,{})
			row["company_name"] = profile.get("company_name",row.name)
			row["name"] = profile.get("username",remote.username if row.is_player else row.name)
			row["avatar_texture"] = AvatarAtlas.texture(AvatarAtlas.index_in(profile) if not profile.is_empty() or not row.is_player else _avatar_index())
	else:
		all[0]["avatar_texture"] = AvatarAtlas.texture(AvatarAtlas.index_in(st.society))
		all.append_array(RankingRules.rival_entries(SEED, st.tick))
	return all


func _open_ranking(metric: String) -> void:
	var st: GameState = _state()
	if not st.has_society():
		_show_founding()
		return
	_close_info()
	_hud.highlight_nav("ranking")
	_info_panel = InfoPanel.new("Classement")
	_window_host().add_child(_info_panel)
	_info_panel.closed.connect(_close_info)
	_info_panel.action_pressed.connect(func(id: String) -> void:
		if id.begins_with("metric:"):
			_show_ranking(id.substr(7))
		elif id.begins_with("auction:"):
			_close_all_screens()
			_open_market("auctions")
			_market_panel.auctions.focus_sale(id.substr(8))
		elif id.begins_with("player:"):
			_show_player_sheet(int(id.substr(7)), _ranking_metric)
		elif id == "profile":
			_open_profile()
		elif id.begins_with("message:"):
			for entry: Dictionary in _state().world_players:
				if int(entry.id) == int(id.substr(8)):
					_chat.open_thread(int(entry.id), str((Authority.current as RemoteAuthority).profiles.get(int(entry.id),entry).get("username",entry.name)))
					break
		elif id == "ranking_back":
			_back_info()
		elif id.begins_with("contract:"):
			for entry: Dictionary in _all_rank_entries(_state()):
				if not entry.is_player and int(entry.id) == int(id.substr(9)):
					_open_contracts(entry)
					break)
	_show_ranking(metric)


func _refresh_public_sheet() -> void:
	if not is_instance_valid(_info_panel) or _info_panel.ranking == null:
		return
	_show_ranking(_ranking_metric,_ranking_player)


## Le raccourci est uniquement visuel. La fiche, l’infobulle et le tri conservent les centimes.
func _ranking_amount(cents: int) -> String:
	if absi(cents) < 1000000:
		return Money.amount(cents, true)
	for unit: Array in [[100000000000000, "T"], [100000000000, "Md"], [100000000, "M"], [100000, "k"]]:
		if absi(cents) >= int(unit[0]):
			@warning_ignore("integer_division")
			var short_cents := cents / (int(unit[0]) / 100)
			return Money.amount(short_cents, true) + " " + str(unit[1])
	return Money.amount(cents, true)


func _show_ranking(metric: String, preferred_id: int = -1) -> void:
	_ranking_metric = metric
	_ranking_player = -1
	var st: GameState = _state()
	var label: String = metric
	for m in RankingRules.METRICS:
		if str(m[0]) == metric:
			label = str(m[1])
	var rows: Array = []
	for e in RankingRules.ranked(_all_rank_entries(st), metric):
		var ed: Dictionary = e
		var val: String = str(ed[metric]) if metric == "level" else Money.format_short(int(ed[metric]))
		rows.append({"rank": int(ed["rank"]), "id": int(ed["id"]), "is_player": bool(ed["is_player"]), "name": str(ed["name"]),
			"compact": str(ed[metric]) if metric == "level" else _ranking_amount(int(ed[metric])),
			"amount": str(ed[metric]) if metric == "level" else Money.amount(int(ed[metric]), true),
			"level": int(ed["level"]), "points_text": ed.get("points_text", "—"), "avatar_texture": ed.get("avatar_texture"),
			"metric_label": label, "company_name":ed.get("company_name",ed.name),
			"value_text": ("niv. " + val) if metric == "level" else val, "sub_text": "Niveau %d · %d entreprise(s) · %d parcelle(s)" % [int(ed["level"]), int(ed["enterprises"]), int(ed["parcels"])]})
	_info_panel.show_ranking(RankingRules.METRICS, metric, rows)
	if not rows.is_empty():
		var index := rows.find_custom(func(row: Dictionary) -> bool: return int(row.id) == preferred_id)
		_show_player_sheet(int(rows[maxi(0,index)].id),metric)


func _profile_land(row: Dictionary) -> Array:
	var result := []
	if row.get("simulated", false):
		return result
	var st := _state()
	var mine := bool(row.is_player)
	var source := st.public_plots() if mine else st.world_owners
	var ids := source.keys()
	ids.sort()
	for id in ids:
		if not mine and int(source[id].holding) != int(row.id):
			continue
		if not _parcels_by_id.has(id):
			continue
		var p: Dictionary = _parcels_by_id[id]
		var region := str(_world.regions[int(p.region)].name)
		var data: Dictionary = source[id] if mine else source[id].get("display", {})
		result.append(preload("res://empire/ui/social_parcels.gd").describe(DataRegistry.ruleset, p, region, _coords_text(p), data))
		if st.sale_on(int(id)) != "":
			result.back().region += ", aux enchères"
			result.back().sale_id = st.sale_on(int(id))
	return result


## Fiche publique d'une société : uniquement des informations déjà visibles de tous.
func _show_player_sheet(pid: int, back_metric: String) -> void:
	_ranking_player = pid
	_ranking_metric = back_metric
	for e in _all_rank_entries(_state()):
		var ed: Dictionary = e
		if int(ed["id"]) == pid:
			var actions: Array = []
			if not bool(ed.is_player):
				if Authority.is_remote and not bool(ed.simulated):
					actions.append(["message:" + str(pid), "Message", UiTheme.GREEN])
				actions.append(["contract:" + str(pid), "Proposer un contrat", UiTheme.GOLD])
			else:
				actions.append(["profile", "Voir mon profil"])
			_info_panel.show_profile({"id":pid, "title": str(ed["name"]),
				"land":_profile_land(ed),
				"can_friend":Authority.is_remote and not bool(ed.simulated) and not bool(ed.is_player),
				"logo":ed.get("avatar_texture"), "company_name":ed.get("company_name",ed.name),
				"rows": [["Compagnie", str(ed.get("company_name",ed.name))], ["Niveau", str(ed["level"])], ["Entreprises", str(ed["enterprises"])], ["Parcelles", str(ed["parcels"])],
					["Valeur des entreprises", Money.amount(int(ed["enterprise_value"]), true), true], ["Chiffre d'affaires", Money.amount(int(ed["sales_total"]), true), true],
					["Fortune", Money.amount(int(ed["wealth"]), true), true]],
				"buttons": actions})
			return
	_info_panel.ranking.close_profile()
	_show_ranking(back_metric)


func _open_shop() -> void:
	_close_info()
	var shop := PremiumShop.new(DataRegistry.ruleset)
	_info_panel = shop
	_window_host().add_child(shop)
	shop.closed.connect(_close_info)
	shop.purchase_requested.connect(_buy_shop_offer)
	shop.skin_picked.connect(_choose_skin)
	if Authority.is_remote:
		shop.use_store(_store)
		_store.refresh()
	_refresh_wallet(_state().empire_tokens)
	_resume_shop_receipt()


func _resume_shop_receipt() -> void:
	var pending: Dictionary = _state().society.get("unseen_recruits", {})
	for key: String in pending:
		if key.begins_with("pack:") and not pending[key].is_empty():
			_show_recruit_result(key, pending[key], true)
			return


func _buy_shop_offer(quote: Dictionary) -> void:
	if not _shop_pending.is_empty():
		return
	_shop_pending = str(quote.offer_id)
	_refresh_wallet(_state().empire_tokens)
	var command := GameCommand.make("BuyPremiumOffer", quote)
	var source := Authority.current
	Authority.send(command, func(result: CommandResult) -> void:
		_shop_pending = ""
		if Authority.current != source:
			return
		_refresh_all()
		var message := "Achat confirmé" if result.accepted else _reason_text(result.reason_code)
		if _info_panel is PremiumShop:
			if result.accepted:
				for event: GameEvent in result.events:
					if event.type == "PremiumOfferBought" and not event.payload.get("recruits", []).is_empty():
						_info_panel.cancel_confirmation()
						_show_recruit_result(str(event.payload.get("receipt_id", "")), event.payload.recruits, true)
						return
			_info_panel.purchase_result(message, result.accepted, result.reason_code in ["offer_changed", "insufficient_tokens", "employee_cap_reached"])
		else:
			_hud.toast(message))


func _shop_plots(st: GameState) -> Dictionary:
	var plots := {}
	for plot: Dictionary in _profile_land({"is_player":true}):
		var pid := int(plot.id)
		plot.epoch = int(st.plot_state(pid).get("epoch",0))
		plots[pid] = plot
	return plots


func _open_appearance(pid: int) -> void:
	if not _state().owners.has(pid):
		return
	_open_shop()
	(_info_panel as PremiumShop).preview_skin(_state().parcel_skin(pid), pid, true)


func _choose_skin(payload: Dictionary) -> void:
	var source := Authority.current
	var shop := _info_panel as PremiumShop
	Authority.send(GameCommand.make("ChooseSkin", payload), func(result: CommandResult) -> void:
		if Authority.current != source:
			return
		_refresh_all()
		if is_instance_valid(shop) and _info_panel == shop:
			shop.wardrobe.result("" if result.accepted else _reason_text(result.reason_code))
			if result.accepted:
				shop.close_top()
		if result.accepted:
			_hud.toast("Apparence appliquée à tes parcelles." if payload.get("scope") == "all" else "Apparence de la parcelle mise à jour."))


## Les confirmations disposent de leur propre couche au-dessus des fenêtres et du tchat replié.
func _info_host() -> Node:
	if not is_instance_valid(_boost_layer):
		_boost_layer = CanvasLayer.new()
		_boost_layer.layer = 39
		add_child(_boost_layer)
	return _boost_layer


## Petite fenêtre de devis ou de confirmation, à côté de la fiche d'où part l'action. `fill` pose son contenu ; il est rappelé quand la
## taille des textes change.
func _open_form(title: String, subtitle: String, fill: Callable, centered_width := 0.0) -> void:
	var near := Rect2()
	var host := _info_host()
	if centered_width == 0.0 and not get_tree().get_nodes_in_group(NightWindow.GROUP).any(func(window: Control) -> bool: return window.is_visible_in_tree()):   # la fiche de la carte ou du bourg reste visible
		for card: Control in [_hud._card, _parcel_view._plot_sheet if is_instance_valid(_parcel_view) else null]:
			if card != null and card.is_visible_in_tree():
				near = card.get_global_rect()
	_close_info()
	_info_panel = InfoPanel.new(title)
	var dialog := _info_panel.dialog
	if centered_width > 0.0:
		dialog._wide = centered_width
	dialog.set_heading(title, subtitle)
	dialog.near = near
	if near.has_area():
		dialog.bars = Vector2(_hud.status_bottom(), _hud.nav_top())
	dialog.fill = fill
	_info_panel.closed.connect(_close_info)
	host.add_child(_info_panel)


func _form_text(dialog: NightDialog, text: String, color := UiNight.SOFT) -> Label:
	var label := NightKit.paragraph(text, NightKit.px(14.0, 13.0) * dialog.k, color)
	dialog.body.add_child(label)
	return label


func _form_facts(dialog: NightDialog) -> NightKit.Facts:
	var facts := NightKit.Facts.new(dialog.k)
	dialog.body.add_child(facts)
	return facts


## Les deux boutons d'une confirmation : renoncer, puis l'action en doré, qui dit ce qu'elle fait.
func _form_actions(dialog: NightDialog, title: String, action: Callable) -> Button:
	dialog.add_action("Annuler", "neutral", _close_info)
	var go := dialog.add_action(title, "gold", action)
	go.size_flags_stretch_ratio = 2.0
	return go


func _open_boost(target: Dictionary, mode: String = "", notice: String = "") -> void:
	_open_form("Accélérer", "Commande de production" if target.kind == "production" else "Chantier", _fill_boost.bind(target, mode, notice))


## Devis d'une accélération : gagner un quart d'heure ou terminer, avec le gain et le prix en jetons.
func _fill_boost(dialog: NightDialog, target: Dictionary, mode: String, notice: String) -> void:
	if notice != "":
		_form_text(dialog, notice, UiNight.SELL)
	var st := _state()
	var tick_ms := roundi(GameClock.tick_real_seconds() * 1000)
	var phase_ms := GameClock.tick_phase_ms(st.tick)
	var window := int(DataRegistry.ruleset.acceleration.get("short_seconds", 900))
	var choices := []
	for option: String in ["short", "finish"]:
		var sim := LocalAuthority.boost_simulator(DataRegistry.ruleset, st, tick_ms)
		var q := sim.project_boost(target, option, phase_ms, [])
		if q.has("error"):
			if option == "short" and q.error != "no_time_gain":
				_form_text(dialog, _reason_text(q.error), UiNight.ALERT)
				return
			continue
		if option == "short" and q.finished:
			continue
		if option == "finish" and not choices.is_empty() and choices[0].gain_ms == q.gain_ms:
			continue
		choices.append(q)
	if choices.is_empty():
		_form_text(dialog, "Aucun temps à gagner pour l’instant.")
		return
	var chosen: Dictionary = choices[0]
	for q: Dictionary in choices:
		if q.mode == mode:
			chosen = q
	if mode != "" and chosen.mode != mode:
		_form_text(dialog, "Le devis a changé.", UiNight.SELL)
	var entries := []
	for q: Dictionary in choices:
		var caption := "Terminer" if q.mode == "finish" else "Gagner %d min" % (window / 60)
		if q.limited or (q.mode == "short" and q.gain_ms != window * 1000):
			caption = "Gagner " + ActivityFeed.short(q.gain_ms / 1000.0)
		entries.append([q.mode, caption])
	if entries.size() > 1:
		dialog.body.add_child(NightKit.pills(dialog.k, entries, chosen.mode, func(picked: String) -> void:
			dialog.fill = _fill_boost.bind(target, picked, "")
			dialog.rebuild()))
	var facts := _form_facts(dialog)
	facts.add("Temps restant", ActivityFeed.short(chosen.remaining_ms / 1000.0) if chosen.remaining_ms >= 0 else "En continu")
	facts.add("Temps gagné", ActivityFeed.short(chosen.gain_ms / 1000.0), UiNight.MAKE)
	var due := "tout de suite"
	if chosen.after_ms < 0:
		due = "en continu"
	elif chosen.after_ms > 0:
		due = ActivityFeed.ends(chosen.after_ms / 1000.0).trim_prefix("fini ")
	facts.add("Fini", due, UiNight.TEXT, null, "hors pauses" if chosen.limited else "")
	if target.kind == "production":
		facts.add("À livrer", ActivityFeed.unit(int(chosen.units), "unité", "unités"))
	facts.add("Prix", Money.grouped(chosen.price), UiNight.GOLD_LIGHT, NightKit.TOKEN, StoreFront.euro_value(DataRegistry.ruleset, int(chosen.price)))
	if chosen.after_tokens >= 0:
		facts.add("Il te restera", Money.grouped(chosen.after_tokens), UiNight.TEXT, NightKit.TOKEN)
	if chosen.limited:
		_form_text(dialog, _reason_text(chosen.blocked_by))
	if chosen.after_tokens < 0:
		_form_text(dialog, "Il te manque %s." % ActivityFeed.unit(-int(chosen.after_tokens), "jeton", "jetons"), UiNight.ALERT)
	var panel := _info_panel
	var go := _form_actions(dialog, "%s pour %s" % ["Terminer" if chosen.mode == "finish" and not chosen.limited else "Accélérer", ActivityFeed.unit(int(chosen.price), "jeton", "jetons")], func() -> void:
		if _boost_pending or _info_panel != panel:
			return
		_boost_pending = true
		Authority.send(GameCommand.make("AccelerateTask", chosen), func(res: CommandResult) -> void:
			_boost_pending = false
			if _info_panel == panel:
				if res.accepted:
					_close_info()
				else:
					_open_boost(target, "", _reason_text(res.reason_code))
			_refresh_all()
			_hud.toast("Accélération confirmée" if res.accepted else _reason_text(res.reason_code))))
	go.disabled = chosen.after_tokens < 0 or _boost_pending


func _open_settings() -> void:
	_close_info()
	var remote := Authority.current as RemoteAuthority
	var panel := SettingsPanel.new(remote.server_version, remote.server_build) if remote != null else SettingsPanel.new()
	panel.server = remote.base_url if remote != null else Authority.online_url()
	_info_panel = panel
	_window_host().add_child(panel)
	panel.closed.connect(_close_info)
	panel.setting_changed.connect(func(key: String, value: Variant) -> void:
		GameSettings.set_value(key, value)
		if key == "show_tutorial":
			_tut_welcome = false
		_refresh_tutorial(_state())
		GameSettings.apply_ui_scale(get_window())
		if key == "notifications" and value:
			_notices.ask()
		panel.show_settings(_settings_schema(), GameSettings.values, _settings_buttons()))
	panel.action_pressed.connect(func(id: String) -> void:
		if id == "profile":
			_open_profile()
		elif id == "account":
			_settings_account()
		elif id == "switch_account":
			_switch_account()
		elif id.begins_with("unblock:"):
			var gone := await remote.block_request({"peer": int(id.get_slice(":", 1)), "block": false})
			if gone.has("error"):
				_hud.toast(str(gone.error))
		elif id == "reset":   # le panneau a déjà demandé la confirmation « Nouvelle partie »
			_close_info()
			_on_modal_choice("reset"))
	panel.show_settings(_settings_schema(), GameSettings.values, _settings_buttons())
	_refresh_open_settings()


## Identité et soldes réels de la fenêtre Paramètres ; rappelée quand l'avatar, le profil ou un solde change.
func _refresh_open_settings() -> void:
	if not _info_panel is SettingsPanel:
		return
	var st := _state()
	var panel := _info_panel as SettingsPanel
	panel.set_identity({"username": _hud_pseudo() if st.has_society() else "", "company": str(st.society.get("name", "")),
		"avatar": _avatar_index() if st.has_society() else 0, "level": st.level() if st.has_society() else 1,
		"deletion_ms": (Authority.current as RemoteAuthority).account.get("deletion_ms") if Authority.is_remote else null})
	panel.set_wallet(Money.amount(st.cash()), Money.grouped(st.empire_tokens))
	if Authority.is_remote:
		var remote := Authority.current as RemoteAuthority
		panel.set_blocked(remote.blocked.values().map(func(player: Dictionary) -> Dictionary:
			return player.merged({"avatar": AvatarAtlas.index_in(remote.profiles.get(int(player.id), {}))})))


func _settings_buttons() -> Array:
	var buttons := []
	if Authority.is_remote:
		buttons.append(["account", "Compte et confidentialité", UiTheme.BLUE])
	if Authority.is_remote and _cmd_arg("--user") == "":
		buttons.append(["switch_account", "Changer de compte", UiTheme.BLUE])
	buttons.append(["reset", "Nouvelle partie", UiTheme.RED])
	return buttons


func _switch_account() -> void:
	if _relogin_open:
		return
	_relogin_open = true
	_notifications.reset_session()
	_clear_session()
	_close_info()
	_hud.toast("Déconnexion…")
	process_mode = Node.PROCESS_MODE_DISABLED
	await (Authority.current as RemoteAuthority).logout()
	# Un nouvel écran et une nouvelle autorité isolent aussi les brouillons et commandes en attente.
	get_tree().reload_current_scene()


const PersonalProfile := preload("res://empire/ui/personal_profile.gd")
var _avatar_pending := false


func _open_profile() -> void:
	_tut_flag("profile")
	var st := _state()
	if not st.has_society():
		_show_founding()
		return
	_close_info()
	var profile := PersonalProfile.new()
	_info_panel = profile
	_window_host().add_child(profile)
	profile.closed.connect(_close_info)
	profile.avatar_requested.connect(_open_avatar_picker)
	profile.update_view(_profile_info(st))


func _refresh_open_profile() -> void:
	if _info_panel is PersonalProfile:
		_info_panel.update_view(_profile_info(_state()))
	_refresh_open_settings()


func _profile_info(st: GameState) -> Dictionary:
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
	var level := st.level()
	var company := str(st.society.get("name", ""))
	var username := company
	if Authority.is_remote:
		var remote := Authority.current as RemoteAuthority
		username = str(remote.profiles.get(remote.holding_id, {}).get("username", remote.username))
	var steps: Array = [{"level": 1, "items": ["Départ de ta société"], "state": "done"}]
	var current := 0
	for lv in range(2, rs.max_level() + 1):
		var items: Array = []
		for entry in rs.unlocks_at(lv):
			if not str(entry).begins_with("Ventes +"):
				items.append(str(entry))
		if items.is_empty():
			continue
		if lv <= level:
			current = steps.size()
		steps.append({"level": lv, "items": items, "state": "done" if lv <= level else "todo"})
	steps[current].state = "current"
	return {
		"identity": {"username": username, "company": company, "avatar": _avatar_index(), "level": level,
			"max_level": rs.max_level(), "xp": int(st.society.get("xp", 0)), "need": rs.xp_to_next(level),
			"bonus": ("+%.1f %%" % (float(rs.sales_bonus_permille(level)) / 10.0)).replace(".", ",")},
		"empire": {"companies": st.enterprises.size(), "parcels": st.owned_count(), "buildings": st.buildings.size(),
			"value": RankingRules.enterprise_value(rs, st), "levels": lv_sum, "employees": st.employees.size(), "capacity": rs.max_employees(level), "managers": mgrs},
		"economy": {"cash": st.cash(), "stock": stock_value, "fortune": st.cash() + st.auction_reserve() + stock_value, "wages": wages, "cycles": cycles},
		"steps": steps}


## Avatar du joueur (1 à 100, 0 = aucun) : celui du compte en ligne, celui de la société en solo.
func _avatar_index() -> int:
	if Authority.is_remote:
		return AvatarAtlas.index_in((Authority.current as RemoteAuthority).account)
	return AvatarAtlas.index_in(_state().society)


func _open_avatar_picker() -> void:
	if not _info_panel is PersonalProfile or _avatar_pending or is_instance_valid(_info_panel.picker):
		return
	var picker: AvatarPicker = _info_panel.show_picker(_avatar_index(), Authority.is_remote, _hud_pseudo())
	picker.chosen.connect(_choose_avatar.bind(picker))


func _choose_avatar(index: int, picker: AvatarPicker) -> void:
	if _avatar_pending:
		return
	_avatar_pending = true
	var source: GameAuthority = Authority.current
	var ok: bool
	if source is RemoteAuthority:
		var result: Dictionary = await source.set_avatar(index)
		ok = bool(result.get("ok", false))
	else:
		ok = source.submit(GameCommand.make("SetAvatar", {"avatar": index})).accepted
	_avatar_pending = false
	if source != Authority.current:
		return
	var message := "Avatar non modifié. Réessaie dans un instant." if Authority.is_remote else "Avatar non modifié."
	if ok:
		_hud.set_identity(_hud_pseudo(), _avatar_index())
		if _info_panel is PersonalProfile:
			_info_panel.update_view(_profile_info(_state()))
	else:
		_hud.toast(message)
	if is_instance_valid(picker):
		picker.finish_choice(ok, message)


func _hud_pseudo() -> String:
	if Authority.is_remote:
		return (Authority.current as RemoteAuthority).username
	return str(_state().society.get("name", ""))


## « Pendant ton absence » : résumé de ce que l'empire a produit hors ligne.
func _offline_summary(rep: Dictionary) -> void:
	if rep.is_empty():
		_maybe_daily_prompt()
		return
	var rs: Ruleset = DataRegistry.ruleset
	var hrs: int = int(rep["real_seconds"] / 3600.0)
	var mins: int = int(rep["real_seconds"] / 60.0) % 60
	var lines: Array = ["Durée : %s" % ("%d h %02d" % [hrs, mins] if hrs > 0 else "%d min" % mins)]
	var gain: int = int(rep["cash_delta"])
	lines.append("Ducats : %s%s" % ["+" if gain >= 0 else "", Money.amount(gain, true)])
	var shown: int = 0
	for k in (rep["stock"] as Dictionary):
		var q: int = int((rep["stock"] as Dictionary)[k])
		if shown < 5 and q != 0:
			lines.append("%s : %s%s" % [rs.product_name(str(k)), "+" if q > 0 else "", Money.grouped(q)])
			shown += 1
	if int(rep["level_ups"]) > 0:
		lines.append("Niveaux : +%d" % int(rep["level_ups"]))
	_hud.show_modal("Pendant ton absence", "\n".join(lines), [["daily", "Continuer", UiTheme.GREEN]])


func _reward_date() -> String:
	if Authority.current is RemoteAuthority:
		return Time.get_date_string_from_unix_time(int((Authority.current as RemoteAuthority).server_time_seconds()))
	return Time.get_date_string_from_system()


func _maybe_daily_prompt() -> void:
	var st: GameState = _state()
	if st.has_society() and str(st.society.get("last_claim", "")) != _reward_date():
		_hud.toast("Ta récompense du jour est disponible. Touche Récompenses quotidiennes sur la carte.")


## Calendrier et missions à récompense unique dans l’onglet flottant Missions.
func _refresh_missions() -> void:
	if _missions_dock == null:
		return
	var st: GameState = _state()
	if not st.has_society():
		_missions_dock.visible = false
		return
	_missions_dock.visible = true
	var rs: Ruleset = DataRegistry.ruleset
	var claimed: bool = str(st.society.get("last_claim", "")) == _reward_date()
	var streak: int = maxi(int(st.society.get("streak", 1)), 1)
	var cur: int = (streak - 1) % rs.daily_days()
	var daily := _popup() as DailyPopup
	if daily != null:
		var days := []
		for i in rs.daily_days():
			var state := 0 if i < cur or (i == cur and claimed) else (1 if i == cur else 2)
			var lot := WorldRewards.daily(rs,"",i+1)
			if i==cur and st.society.get("daily_entitlement",{}).get("day","")==_reward_date():
				lot=st.society.daily_entitlement
			var gifts := WorldRewards.daily_items(lot, st.level(), rs) if lot.has("items") else []
			var amount := rs.daily_amount(int(lot.get("base",0)),st.level(),int(lot.get("bonus",0)))
			days.append({"cash": Money.amount(amount, true), "short": UiNight.short_number(amount / 100), "xp": int(lot.get("xp",0)),
				"energy": lot.get("full",false), "state": state
			}.merged(DailyPopup.describe(rs, gifts)))
		for lot: Dictionary in st.society.get("pending_daily",{}).values():
			days.append({"cash":"","xp":0,"energy":false,"state":1,"day":lot.day
			}.merged(DailyPopup.describe(rs, WorldRewards.daily_items(lot, st.level(), rs))))
		daily.update_view({"days": days,
			"current": cur, "streak": streak, "error": _daily_error, "pending": _daily_wait})
	var sections: Array = []
	var gift_available := false
	var done_ids: Array = st.society.get("missions_done", [])
	var receipts: Dictionary = st.society.get("unseen_recruits", {})
	var boost: Dictionary = st.society.get("gift_boost",{})
	if not GameTime.due(st, boost, "end"):
		sections.append({"title":"Bonus de production","rows":[["Cadence +%d %%" % int(boost.percent),GameTime.remaining(st, boost, "end")]],"buttons":[]})
	for effect: Dictionary in rs.live_effects:
		var scope := "Toutes les activités" if effect.family=="all" else rs.family_name(effect.family)
		sections.append({"title":str(effect.name),"rows":[[scope,"%+d %%" % int(effect.percent)]],"buttons":[]})
	for md: Dictionary in WorldRewards.missions(rs,st):
		var mid := str(md.id)
		var is_done := done_ids.has(mid)
		var ready := not is_done and WorldRewards.ready(md,st)
		if mid == GIFT_MISSION and md.get("reward", {}).has("employee"):
			gift_available = ready or not receipts.get(GIFT_RECEIPT, []).is_empty()
			continue
		var label := "Déjà récupérée" if is_done else ("Récupérer" if ready else "À accomplir")
		var rows := [[str(md.get("text", "")), "✓" if is_done else ""]]
		if md.has("objective"):
			var n := int(st.society.get("mission_progress",{}).get(mid,{}).get("count",0))
			var target := "Niveau %d requis" % int(md.level) if st.level()<int(md.level) else "%d / %d" % [n,int(md.qty)]
			rows.append([WorldRewards.summary(rs,md.items),target])
		sections.append({"title": str(md.get("title", mid)), "rows": rows,
			"buttons": [["claim:" + mid, label, UiTheme.GREEN if ready else UiTheme.GREY, not ready]]})
	_missions_dock.refresh(sections, st.society.get("pending_daily",{}).size() + (0 if claimed else 1), gift_available or receipts.keys().any(func(k): return str(k).begins_with("gift:")))


func _new_reward(caption: String, compact := false) -> RecruitReveal:
	if is_instance_valid(_reward_view):
		_reward_view.hide()
		_reward_view.queue_free()
	if not is_instance_valid(_reward_layer):
		_reward_layer = CanvasLayer.new()
		_reward_layer.layer = 42
		add_child(_reward_layer)
	_reward_view = RecruitReveal.new(caption, compact, _missions_dock.shortcut("gift") if compact else null)
	_reward_view.revealed.connect(_audio.play.bind("recrutement"))
	if compact:
		_reward_view.bars = Vector2(_hud.status_bottom(), _hud.nav_top())
	_reward_layer.add_child(_reward_view)
	return _reward_view


func _open_gift() -> void:
	var st := _state()
	for key in st.society.get("unseen_recruits",{}):
		if str(key).begins_with("gift:"):
			_show_recruit_result(key,st.society.unseen_recruits[key],false)
			return
	var pending: Array = st.society.get("unseen_recruits", {}).get(GIFT_RECEIPT, [])
	if not pending.is_empty():
		_show_recruit_result(GIFT_RECEIPT, pending, false)
		return
	var mission := DataRegistry.ruleset.mission(GIFT_MISSION)
	if mission.is_empty() or st.society.get("missions_done", []).has(GIFT_MISSION) or not TutorialRules.is_done(mission.condition, st, {}, -1):
		return
	var dialog := _new_reward(mission.title, true)
	dialog.offer(mission)
	dialog.open_gift.connect(_claim_gift)
	if _gift_wait:
		dialog.wait_for_reply(true)


func _claim_gift() -> void:
	if _gift_wait:
		return
	var society := _state().society
	if society.get("missions_done", []).has(GIFT_MISSION):
		var pending: Array = society.get("unseen_recruits", {}).get(GIFT_RECEIPT, [])
		if pending.is_empty():
			_reward_view.closed_offer()
		else:
			_show_recruit_result(GIFT_RECEIPT, pending, false)
		return
	_gift_wait = true
	var source := Authority.current
	Authority.send(GameCommand.make("ClaimMission", {"mission_id": GIFT_MISSION}), func(res: CommandResult) -> void:
		_gift_wait = false
		if source != Authority.current:
			return
		_refresh_missions()
		if not is_instance_valid(_reward_view) or _reward_view.is_queued_for_deletion() or _reward_view.phase != "offer":
			return
		if not res.accepted:
			_reward_view.wait_for_reply(false, res.detail if not res.detail.is_empty() else _reason_text(res.reason_code))
			return
		var recruits := []
		var key := ""
		for event: GameEvent in res.events:
			if event.type == "EmployeeHired" and event.payload.has("employee"):
				recruits.append(event.payload.employee)
			if event.type == "MissionClaimed":
				key = str(event.payload.get("receipt_id", ""))
		if recruits.is_empty():
			recruits = _state().society.get("unseen_recruits", {}).get(GIFT_RECEIPT, [])
			key = GIFT_RECEIPT
		if recruits.is_empty():
			_reward_view.closed_offer()
		else:
			_show_recruit_result(key, recruits, false))


func _show_recruit_result(key: String, employees: Array, shop: bool) -> void:
	if not key.is_empty() and is_instance_valid(_reward_view) and not _reward_view.is_queued_for_deletion() and _reward_view.receipt_id == key:
		return
	var dialog := _new_reward("Ta nouvelle recrue" if employees.size() == 1 else "Tes nouvelles recrues")
	dialog.reveal(DataRegistry.ruleset, key, employees, shop)
	dialog.consulted.connect(func(roster: bool) -> void:
		dialog.wait_for_reply(true)
		# Une ancienne autorité peut retourner les employés sans identifiant de reçu persistant.
		if key.is_empty():
			_finish_reveal(dialog, roster, shop)
			return
		Authority.send(GameCommand.make("RecruitRevealSeen", {"receipt_id": key}), func(res: CommandResult) -> void:
			if not is_instance_valid(dialog) or dialog != _reward_view:
				return
			if res.accepted:
				_finish_reveal(dialog, roster, shop)
			else:
				dialog.wait_for_reply(false, res.detail if not res.detail.is_empty() else _reason_text(res.reason_code))))


func _finish_reveal(dialog: RecruitReveal, roster: bool, shop: bool) -> void:
	dialog.hide()
	dialog.queue_free()
	_reward_view = null
	_refresh_missions()
	if roster:
		_close_info()
		_open_employees()
	elif shop and _info_panel is PremiumShop:
		_resume_shop_receipt()


## Ouvre l'onglet Contrats du marché, avec une proposition prête si `target` (un joueur du classement) est donné.
func _open_contracts(target: Dictionary = {}) -> void:
	if not _state().has_society():
		return
	var back := {}
	if is_instance_valid(_info_panel) and _info_panel.ranking != null:
		back = _info_panel.ranking.context()
	_deal_error = ""
	if not is_instance_valid(_market_panel) or _market_panel.mode != "contracts":
		_close_info()
		_open_market("contracts")
	if not back.is_empty():
		_market_panel.set_meta("rank_return", back)
	if not target.is_empty():
		_market_panel.contracts.address(target)


const DealRules := preload("res://empire/core/game/deal_rules.gd")


func _deal_quota(st: GameState) -> Dictionary:
	return DealRules.totals(st, st.society.get("deal_limits", DealRules.limits(DataRegistry.ruleset)))


func _deal_energy(product: String, qty: int) -> int:
	return int(Authority.current.call("deal_energy_cost", {"product":product, "qty":qty}))


func _deal_reason(res: CommandResult) -> String:
	if res.accepted:
		return ""
	var q := res.deal_quota if not res.deal_quota.is_empty() else _deal_quota(_state())
	match res.reason_code:
		"deal_active_limit":
			if int(q.max_active) == 0:
				return "Les nouvelles activations de contrats sont fermées dans ce monde."
			var title := "contrat actif" if int(q.active) == 1 else "contrats actifs"
			return "Tu as %d %s sur %d. Consulte tes contrats." % [q.active,title,q.max_active]
		"deal_proposal_limit":
			if int(q.max_proposals) == 0:
				return "Les nouvelles propositions sont fermées. Tu peux toujours répondre aux demandes reçues."
			var title := "proposition" if int(q.proposed) == 1 else "propositions"
			return "Tu as %d %s en attente sur %d. Retire une demande ou attends une réponse." % [q.proposed,title,q.max_proposals]
		"not_enough_stock": return "Stock insuffisant. Produis ou achète les unités manquantes."
		"storage_full": return "Plus assez de place. Libère du stock avant d’accepter."
		"insufficient_funds": return "Solde insuffisant. Obtiens davantage de ducats ou réduis le montant."
		"no_energy": return "Énergie insuffisante. Attends la recharge ou achète de l’énergie."
		"unknown_partner": return "Cette entreprise est indisponible. Choisis un autre partenaire."
		"unknown_deal": return "Contrat indisponible. Consulte la liste actualisée."
	return res.detail if not res.detail.is_empty() else _reason_text(res.reason_code)


func _contracts_info(st: GameState) -> Dictionary:
	var rs := DataRegistry.ruleset
	var deals: Array = []
	for original: Dictionary in DealRules.visible(st):
		var d := original.duplicate()
		var seller: bool = d.role == "seller"
		var pid := str(d.product)
		var ref := MarketRules.price_cents(rs,st,SEED,pid)
		var delta := Money.div_round((int(d.unit_cents) - ref) * 100, maxi(ref,1))
		var amount := int(d.qty) * int(d.unit_cents)
		var stat: Array = [["Par livraison","%d unités" % d.qty],["Fréquence",{"once":"Ponctuelle","daily":"Tous les jours","weekly":"Chaque semaine"}.get(d.get("recurrence","daily"),"Tous les jours")],["Prix unitaire",Money.amount(int(d.unit_cents)) + " ducats"],["Marché","Au cours" if delta == 0 else "%+d %% du cours" % delta]]
		var badge := "Envoyée" if d.has("peer_id") and d.proposer == "player" else "Reçue"
		var hint := "En attente de la décision du partenaire." if badge == "Envoyée" else "Première livraison dès l’acceptation."
		if d.status == "proposed":
			if seller:
				stat.append_array([["Stock disponible",Money.grouped(st.stock(pid))],["Énergie requise","%d / %d" % [int(Authority.current.call("deal_energy_cost",d)),EnergyRules.now_milli(rs,st) / 1000]]])
			else:
				stat.append_array([["Places libres",Money.grouped(StockRules.room(rs,st,st.company_id(),pid))],["Solde disponible",Money.amount(st.cash())+" ducats"]])
		else:
			stat.append_array([["Quantité livrée","%d unités" % d.delivered],["Bilan cumulé",("+" if int(d.balance) > 0 else "") + Money.amount(int(d.balance)) + " ducats"]])
			if seller and d.has("last_energy_milli"):
				stat.append(["Dernier débit d’énergie",str(int(d.last_energy_milli) / 1000)])
			if d.status == "active":
				badge = "Actif"
				hint = "Prochaine livraison dans " + GameTime.remaining(st, d, "next")
				if int(d.get("fails",0)) > 0:
					hint += ", %d fois reportée" % d.fails
			else:
				badge = {"done":"Terminé","refused":"Refusé","resigned":"Résilié","withdrawn":"Retirée","expired":"Expiré"}.get(str(d.get("end_reason","")),"Annulé")
				hint = "Contrat " + badge.to_lower()
		d.merge({"stats":stat,"amount":("+" if seller else "−") + Money.amount(amount),"seller":seller,"product_name":rs.product_name(pid),"badge":badge,"hint":hint})
		deals.append(d)
	var products: Array = []
	for p: Dictionary in rs.products:
		if p.id == "energy":
			continue
		products.append({"id":p.id,"name":p.name,"stock":st.stock(str(p.id)),"price":MarketRules.price_cents(rs,st,SEED,str(p.id))})
	return {"deals":deals,"products":products,"quota":_deal_quota(st),"energy_cost":_deal_energy,"pending":_deal_wait.duplicate(),"error":_deal_error}


func _refresh_contracts() -> void:
	if is_instance_valid(_market_panel) and _market_panel.mode == "contracts":
		_market_panel.refresh(_market_info(_state()))


func _submit_proposal(payload: Dictionary) -> void:
	if _deal_wait.has(-1):
		return
	_deal_wait[-1] = true
	var origin: WeakRef = weakref(_market_panel)
	Authority.send(GameCommand.make("ProposeDeal",payload),func(res: CommandResult) -> void:
		_deal_wait.erase(-1)
		_deal_error = _deal_reason(res)
		var opened: bool = origin.get_ref() == _market_panel and is_instance_valid(_market_panel) and _market_panel.mode == "contracts"
		if res.accepted or not opened or not _market_panel.contracts.proposing:
			_hud.toast(("Proposition envoyée" if payload.has("partner_id") else "Première livraison effectuée") if res.accepted else _deal_error)
		if opened:
			# Le formulaire conserve le refus. Ne pas le superposer aux actions
			# de pied de fiche ni à une autre proposition pendant le retrait.
			_market_panel.contracts.proposal_completed(res.accepted, _deal_error)
			_deal_error = ""
		_refresh_contracts())


func _on_contract_action(id: String) -> void:
	if id == "choose_partner":
		_close_market()
		_open_ranking(_ranking_metric)
		return
	var cmd: GameCommand = null
	var ok_text: String = ""
	if id.begins_with("ans:"):
		var parts: PackedStringArray = id.split(":")
		cmd = GameCommand.make("AnswerDeal", {"id": int(parts[1]), "accept": parts[2] == "1"})
		ok_text = "Contrat accepté : première livraison effectuée" if parts[2] == "1" else "Proposition refusée"
	elif id.begins_with("cancel:") or id.begins_with("withdraw:"):
		cmd = GameCommand.make("CancelDeal", {"id": int(id.split(":")[1]), "withdraw":id.begins_with("withdraw:")})
		ok_text = "Proposition retirée" if id.begins_with("withdraw:") else "Contrat résilié"
	if cmd == null:
		return
	var deal_id := int(id.split(":")[1])
	if _deal_wait.has(deal_id):
		return
	_deal_wait[deal_id] = true
	_deal_error = ""
	_refresh_contracts()
	Authority.send(cmd, func(res: CommandResult) -> void:
		_deal_wait.erase(deal_id)
		_deal_error = _deal_reason(res)
		if res.accepted or not is_instance_valid(_market_panel) or _market_panel.mode != "contracts":
			_hud.toast(ok_text if res.accepted else _deal_error)
		_refresh_contracts())


func _on_mission_action(id: String) -> void:
	if id == "gift":
		_open_gift()
		return
	if id == "daily":
		_daily_error = ""
		var calendar := DailyPopup.new(_missions_dock.shortcut("daily"), _hud)
		calendar.action_pressed.connect(_on_mission_action)
		add_child(calendar)
		_refresh_missions()
		return
	if id.begins_with("claim:"):
		Authority.send(GameCommand.make("ClaimMission", {"mission_id": id.substr(6)}), func(res: CommandResult) -> void:
			_hud.toast("Récompense récupérée !" if res.accepted else (res.detail if not res.detail.is_empty() else _reason_text(res.reason_code)))
			_refresh_missions()
			if res.accepted:
				_reveal_grant("gift:mission:"+id.substr(6)))
		return
	var retry := id.begins_with("daily_retry:")
	var day := id.trim_prefix("daily_retry:") if retry else _reward_date()
	if (not retry and id != "claim") or _daily_wait or str(_state().society.get("last_claim", "")) == day:
		_refresh_missions()
		return
	_daily_wait = true
	_daily_error = ""
	_refresh_missions()
	Authority.send(GameCommand.make("ClaimDaily", {"date": _reward_date(), "entitlement_day":day}), func(res: CommandResult) -> void:
		_daily_wait = false
		_daily_error = "" if res.accepted else (res.detail if not res.detail.is_empty() else _reason_text(res.reason_code))
		_hud.toast("Récompense récupérée !" if res.accepted else _daily_error)
		_refresh_missions()
		if res.accepted:
			_reveal_grant("gift:daily:"+day))


func _reveal_grant(key: String) -> void:
	var employees: Array = _state().society.get("unseen_recruits",{}).get(key,[])
	if not employees.is_empty():
		_show_recruit_result(key,employees,false)


var _daily_wait := false
var _daily_error := ""
var _deal_wait := {}
var _deal_error := ""
var _sale_wait := {}
var _sale_errors := {}


func _on_modal_choice(id: String) -> void:
	if id == "reset":
		Authority.send(GameCommand.make("ResetGame"), func(res: CommandResult) -> void:
			if not res.accepted:
				_hud.toast((res.detail if not res.detail.is_empty() else _reason_text(res.reason_code))))
	elif id == "daily":
		_maybe_daily_prompt()


func _on_action_pressed(kind: String, parcel_id: int) -> void:
	if kind == "appearance":
		_open_appearance(parcel_id)
		return
	if kind == "auction":
		var id := _state().sale_on(parcel_id)
		_close_all_screens()
		_open_market("auctions")
		if id != "":
			_market_panel.auctions.focus_sale(id)
		else:
			_market_panel.auctions.choose("sell","p%d" % parcel_id)
		return
	if kind == "quote":
		var preview := _parcel_view._preview if _parcel_view != null and _parcel_view_id == parcel_id else ""
		_open_land_project(parcel_id, preview)
		return
	if kind == "cede":
		_offer_cession(parcel_id)
		return
	if kind == "bid":
		_open_land_bid(parcel_id)
		return
	if kind == "acquire":
		var st := _state()
		_buy_parcel(parcel_id, DataRegistry.ruleset.purchase_price(_parcels_by_id[parcel_id], st.owned_count()), st.owned_count() + 1)
		return
	if kind == "view" or kind == "open":
		_fade(_open_parcel_view.bind(parcel_id))


## Confirmation qui porte sur un terrain : son nom sous le titre.
func _land_form(title: String, pid: int, fill: Callable) -> void:
	_open_form(title, ParcelAtlas.title(_parcels_by_id[pid]), fill)


func _offer_cession(pid: int) -> void:
	var price: int = DataRegistry.ruleset.parcel_price_cents(str(_parcels_by_id[pid].rarity))
	_land_form("Céder ce terrain nu", pid, func(dialog: NightDialog) -> void:
		var facts := _form_facts(dialog)
		facts.add("Tu reçois", Money.amount(price, true), UiNight.GOLD_LIGHT, NightKit.DUCAT)
		facts.add("Solde après", Money.amount(_state().cash() + price, true), UiNight.TEXT, NightKit.DUCAT)
		_form_actions(dialog, "Céder le terrain", func() -> void:
			_close_info()
			_send("CedeParcel", {"parcel_id":pid,"price_cents":price}, "Terrain cédé")))


func _open_land_bid(pid: int) -> void:
	var draft := {"text": ""}
	_land_form("Enchère foncière", pid, _fill_land_bid.bind(pid, draft))


func _fill_land_bid(dialog: NightDialog, pid: int, draft: Dictionary) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st := _state()
	var plot: Dictionary = _parcels_by_id[pid]
	var reference := rs.purchase_price(plot, st.owned_count())
	var reserve := rs.parcel_price_cents(str(plot.rarity))
	var active: Dictionary = st.world_bids.get(str(pid), st.society.get("land_bids",{}).get(str(pid),{}))
	if reference < 0:
		_form_text(dialog, "Ce terrain dépasse ta capacité de paiement.", UiNight.ALERT)
		dialog.add_action("Fermer", "neutral", _close_info)
		return
	var rank := st.owned_count()+1
	var duty := maxi(0,reference-reserve)
	var current := int(active.get("bid", 0))
	var own_escrow := int(st.society.get("land_bids", {}).get(str(pid), {}).get("total", 0))
	var facts := _form_facts(dialog)
	if current > 0:
		facts.add("Mise en cours", Money.amount(current), UiNight.TEXT, NightKit.DUCAT)
	else:
		facts.add("Mise en cours", "aucune, tu ouvres", UiNight.SOFT)
	facts.add("Prix de réserve", Money.amount(reserve, true), UiNight.TEXT, NightKit.DUCAT)
	facts.add("Droit d’expansion, %de terrain" % rank if rank > 1 else "Droit d’expansion, 1er terrain", Money.amount(duty, true), UiNight.TEXT, NightKit.DUCAT)
	if not active.is_empty():
		var remaining := maxi(0, ceili(float(int(active.end_ms) - _auction_time()) / 60000))
		facts.add("Fin de la vente", "dans %s" % ("%d h %02d" % [remaining / 60, remaining % 60] if remaining >= 60 else "%d min" % remaining))
	var least: int = rs.minimum_bid(plot, current)
	var most := Ruleset.MAX_SAFE_CENTS - duty
	if draft.text == "":
		draft.text = ProductSheet.cents_text(least)
	var step := NightKit.Stepper.new(dialog.k, "Ta mise", NightKit.px(30.0, 22.0), false)
	step.name = "LandBid"
	step.field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	step.field.max_length = 17
	step.field.text_submitted.connect(func(_said: String) -> void: step.field.release_focus())
	step.note("au moins %s" % Money.amount(least, true))
	dialog.body.add_child(step)
	var sums := _form_facts(dialog)
	var total := sums.add("Total réservé", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT)
	var left := sums.add("Il te restera", "–", UiNight.TEXT, NightKit.DUCAT)
	_form_text(dialog, "Une surenchère, ou un changement de rang à la fin, te rend tes ducats.")
	var warning := _form_text(dialog, "", UiNight.ALERT)
	var go := _form_actions(dialog, "", func() -> void:
		var bid := ParcelAuction.amount(draft.text)
		_close_info()
		_send("PlaceLandBid",{"parcel_id":pid,"price_cents":reference,"rank":rank,"bid_cents":bid,"last_bid_cents":current},"Mise réservée"))
	var show := func(text: String) -> void:
		draft.text = text
		step.show_text(text)
		var bid := ParcelAuction.amount(text)
		var valid := bid > 0 and bid <= most
		var after := st.cash() + own_escrow - bid - duty
		total.text = Money.amount(bid + duty) if valid else "–"
		left.text = Money.amount(after) if valid else "–"
		left.add_theme_color_override("font_color", UiNight.TEXT if after >= 0 else UiNight.ALERT)
		warning.text = "Écris un montant en ducats, avec 2 décimales au plus." if not valid else ("Il faut au moins %s ducats." % Money.amount(least) if bid < least else "")
		warning.visible = warning.text != ""
		go.disabled = warning.visible
		go.text = "Miser %s" % Money.amount(bid, true) if not go.disabled else "Change ta mise"
	step.edited.connect(show)
	step.stepped.connect(func(way: int) -> void:
		show.call(ProductSheet.cents_text(clampi(ParcelAuction.amount(draft.text) + way * maxi(100, roundi(least / 10000.0) * 100), least, most))))
	show.call(draft.text)


func _open_land_project(pid: int, preview: String = "") -> void:
	var plot: Dictionary = _parcels_by_id[pid]
	var st := _state()
	var catalogue := DataRegistry.ruleset.parcel_catalogue(plot, st.level())
	var groups := [catalogue.adapted, catalogue.others, DataRegistry.ruleset.hq_kinds()]
	var built := st.building_on(pid, _activity_slot if pid == _parcel_view_id else 0)
	var kind := preview if not preview.is_empty() else str(built.get("type",""))
	if kind.is_empty():
		kind = str(catalogue.recommended.get("id", ""))
	var draft := {"group": 0, "kind": kind, "level": 1}
	for gi in groups.size():
		if groups[gi].any(func(def: Dictionary) -> bool: return def.id == kind):
			draft.group = gi
			break
	_land_form("Devis de travaux", pid, _fill_land_project.bind(pid, built, groups, draft))


## Simulation d'un projet : le bâtiment, le niveau visé, puis le détail de ce que cela coûterait. Rien n'est lancé d'ici.
func _fill_land_project(dialog: NightDialog, pid: int, built: Dictionary, groups: Array, draft: Dictionary) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st := _state()
	var plot: Dictionary = _parcels_by_id[pid]
	var eid := int(st.owners.get(pid,-1))
	var discount := mini(500,EmployeeRules.manager_bonus_permille(rs,st.manager_of(eid),"upgrade_cost"))
	var land_cost := 0 if eid >= 0 else rs.purchase_price(plot,st.owned_count())
	var titles := ["Bâtiments adaptés", "Autres activités autorisées", "Gestion, emplacements réservés"]
	var sections := []
	for gi in groups.size():
		sections.append([str(gi), titles[gi]])
	dialog.body.add_child(NightKit.options(dialog.k, sections, str(draft.group), func(id: String) -> void:
		draft.group = int(id)
		var first: Array = groups[draft.group]
		draft.kind = "" if first.is_empty() else str(first[0].id)
		dialog.rebuild()))
	if groups[draft.group].is_empty():
		_form_text(dialog, "Aucun bâtiment dans cette catégorie.")
		return
	var kinds := []
	for def: Dictionary in groups[draft.group]:
		kinds.append([def.id, str(def.name) + (", niveau %d" % rs.building_required_level(def) if draft.group < 2 else "")])
	var choice := NightKit.options(dialog.k, kinds, draft.kind, func(id: String) -> void:
		draft.kind = id
		dialog.rebuild())
	choice.name = "ProjectBuilding"
	for i in kinds.size():
		choice.set_item_metadata(i, kinds[i][0])
	dialog.body.add_child(choice)
	var def := rs.building(draft.kind)
	var management := def.is_empty()
	var current := int(built.get("level",0)) if built.get("type","") == draft.kind else 0
	if management and eid >= 0:
		current = st.service_level(pid, draft.kind)
	var top: int = rs.hq_max_level() if management else rs.building_max_level()
	var low := maxi(1,current)
	draft.level = clampi(draft.level, low, top)
	var step := NightKit.Stepper.new(dialog.k, "Niveau visé", NightKit.px(26.0, 20.0), false)
	step.name = "ProjectLevel"
	step.field.max_length = 2
	step.note("%d au plus" % top)
	dialog.body.add_child(step)
	var detail := NightKit.column()
	dialog.body.add_child(detail)
	var show := func(text: String) -> void:
		var asked := clampi(int(text) if text.is_valid_int() else low, low, top)
		draft.level = asked
		step.show_text(text)
		step.less.disabled = asked <= low
		step.more.disabled = asked >= top
		NightWindow.clear_box(detail)
		var facts := NightKit.Facts.new(dialog.k)
		detail.add_child(facts)
		var amount := func(caption: String, cents: int, color := UiNight.TEXT) -> void:
			facts.add(caption, Money.amount(cents, true) if cents >= 0 else _land_price_text(cents), color, NightKit.DUCAT if cents >= 0 else null)
		var quote := rs.works_quote(draft.kind,current,asked,discount)
		amount.call("Terrain", land_cost)
		for row: Dictionary in quote.steps:
			amount.call("Niveau %d" % row.level, int(row.amount), UiNight.SOFT)
		amount.call("Travaux", int(quote.total))
		amount.call("Total du projet", land_cost+int(quote.total) if land_cost >= 0 and land_cost <= Ruleset.MAX_SAFE_CENTS-int(quote.total) else -1, UiNight.GOLD_LIGHT)
		if not management:
			facts.add("Gain au niveau 1, par heure", "+" + Money.amount(roundi(rs.project_gain(plot,def)), true), UiNight.MAKE, NightKit.DUCAT)
			var bonus := rs.site_bonus_text(plot, str(def.family))
			if not bonus.is_empty():
				detail.add_child(NightKit.paragraph(bonus, NightKit.px(14.0, 13.0) * dialog.k, UiNight.MAKE))
	step.edited.connect(show)
	step.stepped.connect(func(way: int) -> void: show.call(str(clampi(draft.level + way, low, top))))
	show.call(str(draft.level))


func _buy_parcel(parcel_id: int, quote: int, rank: int) -> void:
	Authority.send(GameCommand.make("AcquireParcel", {"parcel_id": parcel_id, "price_cents": quote, "rank": rank}), func(result: CommandResult) -> void:
		if result.accepted:
			if _parcel_view_id < 0 and _selected_parcel == parcel_id and _hud.is_card_open():
				_bought_parcel = parcel_id
				_refresh_plot_sheet()
			else:
				_hud.toast("Parcelle acquise !")
		else:
			_hud.toast(_reason_text(result.reason_code))
			if result.reason_code in ["land_price_changed", "parcel_taken"] :
				_update_counts(_state())
				_update_map_plots(_state())
				if _parcel_view_id == parcel_id:
					_refresh_panels(_state())
				elif _selected_parcel == parcel_id:
					_refresh_plot_sheet())


func _confirm_parcel_purchase(pid: int, price: int, rank: int) -> void:
	if not _parcel_view.mobile_landscape():
		_buy_parcel(pid, price, rank)
		return
	_land_form("Acheter la parcelle", pid, func(dialog: NightDialog) -> void:
		var facts := _form_facts(dialog)
		facts.add("Prix du terrain", Money.amount(price, true), UiNight.GOLD_LIGHT, NightKit.DUCAT)
		facts.add("Ton solde", Money.amount(_state().cash(), true), UiNight.TEXT, NightKit.DUCAT)
		facts.add("Il te restera", Money.amount(_state().cash() - price, true), UiNight.TEXT, NightKit.DUCAT)
		_form_actions(dialog, "Confirmer l’achat", func() -> void:
			_close_info()
			_buy_parcel(pid, price, rank)))


# --- Entreprises, production, vente ----------------------------------------------------------

func _building_info(rs: Ruleset, st: GameState, b: Dictionary) -> Dictionary:
	var def: Dictionary = rs.building(str(b["type"]))
	var recipe: Dictionary = {"cycle_hours": 1, "inputs": [], "outputs": []} if rs.is_sales(def) or b.type == EnergyRules.PLANT else rs.recipe_for(b)
	var cycle := GameTime.duration(ProductionRules.cycle_ms(recipe))
	var recipe_suffix := "en %s (lot de référence, fabriqué unité par unité)" % cycle
	var status: String
	var team: Array = st.team_of(int(b["id"]))
	var family: String = str(def["family"])
	var yield_pm: int = EmployeeRules.team_yield_permille(rs, team, family)
	var working: bool = int(b.get("upgrade_to", 0)) == 0
	var n_run: int = 0
	var n_queued: int = 0
	var ratio: float = 0.0
	for li_b in (b["lines"] as Array).size():
		var ld: Dictionary = (b["lines"] as Array)[li_b]
		if not (ld["queue"] as Array).is_empty():
			n_queued += 1
		if bool(ld["running"]):
			n_run += 1
			if ratio == 0.0:
				ratio = float(ProductionRules.unit_progress_permille(rs, b, li_b)) / 1000.0
	var lines_n: int = (b["lines"] as Array).size()
	if b.type == EnergyRules.PLANT and working:
		status = "Production solaire automatique"
	elif not working:
		status = "En travaux · niveau %d · %s" % [int(b["upgrade_to"]), GameTime.duration(GameTime.work_left(b))]
	elif team.is_empty():
		status = "En pause · aucun employé"
	elif n_queued == 0:
		status = "Aucune production"
	elif n_run > 0:
		status = "En production · %d/%d ligne%s" % [n_run, lines_n, "s" if lines_n > 1 else ""]
	else:
		status = "À l'arrêt · intrants manquants ou stock plein"
	if not team.is_empty():
		recipe_suffix += " · rendement %d %%" % (yield_pm / 10)
	var posts: Array = []
	for e in st.employees:
		var ed: Dictionary = e
		if int(ed["assigned"]) != int(b["id"]):
			continue
		var ytxt: String = "Suspendu" if bool(ed["suspended"]) else "rendement %d %%" % (EmployeeRules.team_yield_permille(rs, [ed], family) / 10)
		posts.append({"id": int(ed["id"]), "name": str(ed["name"]), "yield_text": ytxt})
	var slots: int = rs.staff_slots(int(b["level"]))
	while posts.size() < slots:
		posts.append({})
	return {"level": int(b["level"]), "building_id": int(b["id"]), "posts": posts, "team_text": "%d/%d postes" % [team.size(), slots],
		"name": str(def["name"]), "status": status, "ratio": ratio if working else 0.0,
		"recipe": {} if rs.is_sales(def) else recipe, "recipe_suffix": recipe_suffix, "recipe_text": "Vend tes produits finis aux clients PNJ" if rs.is_sales(def) else "", "running": n_run > 0 and working}


## Énergie (millièmes) en texte : « 0,2 », « 12 ».
func _energy_text(milli: int) -> String:
	return str(snappedf(float(milli) / 1000.0, 0.1)).replace(".", ",")


const HQ_SHORT: Dictionary = {"management": "Gestion", "warehouse": "Entrepôt", "logistics": "Logistique"}


func _bps_text(bps: int) -> String:
	return String.num(float(bps) / 100.0, 2).replace(".", ",") + " %"


func _hq_bonus_text(rs: Ruleset, kind: String, lvl: int, plot_level: int) -> String:
	match kind:
		"management":
			return "+%s de production" % _bps_text(GameState.Land.bonus(rs, plot_level, kind, "production_permille_per_level", lvl))
		"warehouse":
			return "+%d places dans le stock commun" % (GameState.Land.capacity(rs, plot_level, lvl) - rs.warehouse_capacity(0))
	return "+%s de recharge · −%s d’énergie de vente" % [
		_bps_text(GameState.Land.bonus(rs, plot_level, kind, "energy_regen_permille_per_level", lvl)),
		_bps_text(mini(GameState.Land.bonus(rs, plot_level, kind, "sale_energy_cut_permille_per_level", lvl), 6000))]


func _hq_info(rs: Ruleset, st: GameState, pid: int) -> Array:
	var out: Array = []
	var land_level := st.plot_level(pid)
	for kd: Dictionary in rs.hq_kinds():
		var kind := str(kd.id)
		var task := st.service(pid, kind)
		var lvl := int(task.get("level", 0))
		var to := lvl + 1
		var maxed := lvl >= rs.hq_max_level()
		var busy := int(task.get("upgrade_to", 0)) > 0
		var cost := 0 if maxed else rs.hq_cost_cents(kind, to)
		var required := int(GameState.Land.rules.service_levels[kind])
		var note := ""
		if maxed:
			note = "Niveau maximum"
		elif busy:
			note = "Travaux · %s restantes" % GameTime.duration(GameTime.work_left(task))
		elif land_level < required:
			note = "Parcelle de niveau %d requise" % required
		elif st.level() < rs.hq_min_player_level(to):
			note = "Société de niveau %d requise" % rs.hq_min_player_level(to)
		elif st.cash() < cost:
			note = "Fonds insuffisants"
		var levels: Array = []
		for l in range(1, rs.hq_max_level() + 1):
			levels.append({"lv": l, "text": _hq_bonus_text(rs, kind, l, land_level), "reached": l <= lvl, "next": l == to})
		out.append({"enterprise_id": st.company_id(), "upgrade_to": task.get("upgrade_to", 0), "kind": kind, "name": kd.name, "short": HQ_SHORT[kind], "level": lvl, "max": rs.hq_max_level(),
			"desc": "Service local · %s · n° %d" % [_parcels_by_id[pid].name, pid], "placed": not task.is_empty(), "parcel_id": pid, "slot": task.get("slot", -1),
			"bonus_now": _hq_bonus_text(rs, kind, lvl, land_level), "bonus_next": "" if maxed else _hq_bonus_text(rs, kind, to, land_level), "levels": levels,
			"price_text": "" if maxed else _ducats(cost), "short_price": Money.grouped(roundi(cost / 100.0)) + " d", "hours_text": "" if maxed else GameTime.duration(rs.work_minutes(kind, to) * GameTime.MINUTE_MS),
			"open": land_level >= required or not task.is_empty(), "short_of": "" if note == "Fonds insuffisants" else note, "required": required, "can": note.is_empty(), "note": note, "building": busy,
			"ratio": GameTime.work_ratio(task, rs.work_minutes(kind, int(task.upgrade_to))) if busy else 0.0, "label": "Construire" if task.is_empty() else "Améliorer"})
		var entry: Dictionary = out.back()
		if kind == "management":
			var rates := PackedStringArray()
			for building: Dictionary in st.buildings:
				if int(building.parcel_id) != pid or rs.is_sales(rs.building(building.type)):
					continue
				for li in building.lines.size():
					var line: Dictionary = building.lines[li]
					var title := "%s · ligne %d" % [rs.building(building.type).name, li + 1]
					if line.queue.is_empty():
						rates.append(title + " · aucune commande")
						continue
					var recipe := ProductionRules.order_recipe(rs,building,line.queue[0])
					var team := st.team_of_line(int(building.id), li)
					var values := PackedStringArray()
					for office in [lvl, mini(to, rs.hq_max_level())]:
						var mult := ProductionRules.team_mult_permille(rs, st, building, team, office)
						values.append(String.num(ProductionRules.units_per_hour_milli(recipe, mult) / 1000.0, 2))
					rates.append(title + " · " + " → ".join(values) + " unités/h avec l’équipe")
			entry.rates = rates if not rates.is_empty() else PackedStringArray(["Aucune ligne de production"])
		elif kind == "logistics":
			var regen := 0
			for building: Dictionary in st.buildings:
				if int(building.parcel_id) == pid:
					regen += EnergyRules.regen_milli(rs, st, building)
			entry.regen = _energy_text(regen)
			entry.estimate = func(qty: int) -> String:
				return _energy_text(EnergyRules.sale_cost(rs, st, [{"parcel": pid, "qty": qty}], qty))
	return out


## Lignes d'un bâtiment pour l'écran Entreprises : produit en cours et avancement, ou ligne verrouillée (niveau requis).
func _holders_text(st: GameState, pid: String) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var hs: Array = StockRules.holders(st, pid)
	if hs.size() < 2:
		return ""
	for h in hs:
		parts.append("%s %d" % [str(st.enterprise(int((h as Dictionary)["eid"])).get("name", "Sans entreprise")), int((h as Dictionary)["qty"])])
	return " · ".join(parts)


## Toutes les parcelles du joueur : bâtiments, ce qui tourne, chantiers, énergie et entrepôt.
func _companies_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var works := _parcel_works(st)
	var units := {}
	var rows := {}
	var regen := {}
	for building: Dictionary in st.buildings:
		var pid := int(building.parcel_id)
		var def := rs.building(str(building.type))
		units.get_or_add(pid, {})[int(building.get("slot", 0))] = {"name": def.name, "type": building.type, "level": building.level, "works": int(building.upgrade_to) > 0}
		rows.get_or_add(pid, []).append_array(ActivityFeed.lines(rs, st, building, _sale_rate))
		regen[pid] = int(regen.get(pid, 0)) + EnergyRules.regen_milli(rs, st, building)
	var plots := []
	var families := {}
	var company := PackedStringArray()
	for ed: Dictionary in st.enterprises:
		company.append(str(ed.name))
		families[str(ed.family)] = true
		for pid: int in st.parcels_of(int(ed.id)):
			if not _parcels_by_id.has(pid):
				continue
			var parcel: Dictionary = _parcels_by_id[pid]
			families[parcel.family] = true
			var warehouse := st.service(pid, "warehouse")
			plots.append({"id": pid, "enterprise": int(ed.id), "name": parcel.name, "region": _world.regions[int(parcel.region)].name, "continent": parcel.continent,
				"family": rs.family_name(parcel.family), "skin":st.parcel_skin(pid), "biome_key":parcel.get("biome_key","temperate"), "level": st.plot_level(pid), "sale": st.for_sale(pid), "units": units.get(pid, {}), "rows": rows.get(pid, []),
				"works": works.get(pid, []), "regen": int(regen.get(pid, 0)), "warehouse_slot": int(warehouse.get("slot", -1)), "warehouse_level": int(warehouse.get("level", 0))})
	return {"plots": plots, "pending": _notifications.pending_plots(), "company": "Entreprise %s%s" % [", ".join(company), ", multi-activités" if families.size() > 1 else ", " + rs.family_name(str(families.keys()[0])).to_lower() if not families.is_empty() else ""]}


func _stock_info(st: GameState) -> Dictionary:
	var rs := DataRegistry.ruleset
	var products := []
	var value := 0
	var totals := StockRules.totals(st)
	var sale := _stock_sale(rs, st)
	var committed := {}
	for row: Dictionary in sale.products:
		committed[row.id] = int(row.reserved)
	for item: Dictionary in rs.products:
		var qty := int(totals.get(item.id, 0))
		if qty <= 0 and not committed.has(item.id):
			continue
		var price := MarketRules.price_cents(rs, st, SEED, item.id)
		products.append({"id":item.id, "name":item.name, "category":item.category, "qty":qty, "price":price, "value":qty * price})
		value += qty * price
	var plots := []
	var depots := 0
	for id: int in st.owners:
		var level := st.plot_level(id)
		var warehouse := st.service_level(id, "warehouse")
		depots += int(warehouse > 0)
		plots.append({"id":id, "name":_parcels_by_id.get(id, {}).get("name", "Parcelle n° %d" % id),
			"level":level, "warehouse":warehouse, "bonus":GameState.Land.factor(level) - 10000,
			"added":StockRules.contribution(rs, st, id)})
	plots.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return a.added > b.added if a.added != b.added else a.id < b.id)
	return {"cash":st.cash(), "tokens":st.empire_tokens, "products":products, "plots":plots,
		"value":value, "used":StockRules.used(st), "base":rs.warehouse_capacity(0),
		"capacity":StockRules.capacity(rs, st), "step":rs.warehouse_capacity(1) - rs.warehouse_capacity(0),
		"depots":depots, "opens":int(GameState.Land.rules.service_levels.warehouse), "sale":sale}


## Comptoir de vente du stock commun : chaque produit en stock ou en vente, sa fiche et le suivi des ventes.
func _stock_sale(rs: Ruleset, st: GameState) -> Dictionary:
	var rows := []
	var sheets := {}
	var tracking := {"listings": [], "sales": []}
	for item: Dictionary in rs.products:
		var sheet := _product_sale_info(rs, st, str(item.id))
		var reserved := int(sheet.reserved_market) + int(sheet.reserved_shelf)
		if int(sheet.stock) <= 0 and reserved <= 0:
			continue
		sheets[sheet.id] = sheet
		rows.append({"id": sheet.id, "name": sheet.name, "stock": sheet.stock, "reserved": reserved, "sellable_here": true})
		tracking.listings.append_array(sheet.listings)
		tracking.sales.append_array(sheet.sales)
	return {"products": rows, "sheets": sheets, "tracking": tracking}


func _open_inventory(_eid: int = -1, product: String = "") -> void:
	var st := _state()
	if not st.has_society():
		_show_founding()
		return
	if not is_instance_valid(_stocks):
		_close_all_screens(true)
		_stocks = StockPanel.new()
		_window_host().add_child(_stocks)
		_stocks.closed.connect(_close_stocks)
		_wire_sale(_stocks)
		_stocks.market_pressed.connect(func() -> void:
			_close_all_screens(true)
			_open_market())
		_stocks.parcel_pressed.connect(func(pid: int) -> void: _fade(func() -> void:
			_close_all_screens()
			_open_parcel_view(pid)))
	_stocks.refresh(_stock_info(st))
	_stocks.focus_product(product)
	_hud.highlight_nav("stocks")
	_tut_flag("stock")


func _close_stocks() -> void:
	if not is_instance_valid(_stocks):
		return
	_stocks.hide()
	_stocks.queue_free()
	_stocks = null
	_hud.highlight_nav()


## Couche des grandes fenêtres, sous le guide, les petites fenêtres et le tchat.
func _window_host() -> CanvasLayer:
	if not is_instance_valid(_window_layer):
		_window_layer = CanvasLayer.new()
		_window_layer.layer = 38
		add_child(_window_layer)
	return _window_layer


func _open_panel(tab: String = "companies") -> void:
	if tab == "stocks":
		_open_inventory()
		return
	if not _state().has_society():
		_show_founding()
		return
	_show_panel(tab)


func _show_panel(tab: String) -> void:
	_close_stocks()
	var finance := tab in ["evolution", "transactions"]
	if not is_instance_valid(_panel) or _panel.finance != finance:
		_close_panel()
		_panel = CompaniesPanel.new(finance)
		_window_host().add_child(_panel)
		_panel.parcel_asked.connect(_on_parcel_asked)
		_panel.closed.connect(_close_panel)
		_panel.tab_requested.connect(_open_panel)
	if tab == "employees":
		_notifications.mark_menu_read("employees")
		if _emp_panel == null:
			_attach_employees()
	if tab == "companies":
		_notifications.mark_menu_read("companies")
	var destination := "p:parcels" if is_instance_valid(_parcel_view) else "companies"
	_hud.highlight_nav("finance" if finance else destination)
	_panel.select_tab(tab)
	_refresh_management(_state())

func _close_panel() -> void:
	if is_instance_valid(_panel):
		_hud.highlight_nav()
		_panel.hide()
		_panel.queue_free()
	_panel = null
	_emp_panel = null

func _refresh_management(st: GameState) -> void:
	if not is_instance_valid(_panel):
		return
	_panel.update_wallet(st.cash(), st.empire_tokens)
	match _panel.tab:
		"evolution":
			_panel.report.refresh(Authority.current as RemoteAuthority, st.cash(), st)
		"transactions":
			_panel.journal.refresh(st, Authority.current as RemoteAuthority)
		"companies":
			_panel.refresh(_companies_info(st))
		"employees":
			_emp_panel.refresh(_employees_info(st))

func _refresh_panels(st: GameState) -> void:
	_refresh_idle(st)
	if _info_panel is PersonalProfile:
		if st.has_society():
			_info_panel.update_view(_profile_info(st))
		else:
			_close_info()
	if _popup() is EnergyPopup:
		(_popup() as EnergyPopup).refresh(_energy_info(st))
	if is_instance_valid(_stocks):
		_stocks.refresh(_stock_info(st))
	_refresh_management(st)
	_refresh_public_sheet()
	if _market_panel != null and is_instance_valid(_market_panel):
		_market_panel.refresh(_market_info(st))
	if is_instance_valid(_emp_panel) and _emp_panel.active:
		if _emp_panel.is_training_open():
			var tinfo: Dictionary = _training_info(st, _emp_panel.person)
			if tinfo.is_empty():
				_emp_panel.hide_training()
			else:
				_emp_panel.show_training(tinfo)
		elif _emp_panel.is_picking():
			_emp_panel.update_picker(_assign_choices(st, _emp_panel.person))
	if _parcel_view != null and is_instance_valid(_parcel_view):
		_parcel_view.refresh(_parcel_view_info(st, _parcel_view_id, _activity_slot))
		if _parcel_view._info.read_only and is_instance_valid(_info_panel) and _info_panel.has_meta("demolition_order"):
			_close_info()
			_hud.toast("Démolition indisponible. Retire l’annonce ou attends la fin de la vente." if st.owners.has(_parcel_view_id) else "Cette parcelle ne t’appartient plus.")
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


func _market_sale_status(st: GameState, employee: Dictionary) -> String:
	# Les employés simplement affectés restent vendables. Une commande commencée
	# et une formation sont les deux blocages individuels de ListEmployee.
	if EmployeeRules.is_training(employee):
		return "En formation"
	var building := st.building_by_id(int(employee.get("assigned", 0)))
	var lines: Array = building.get("lines", [])
	var slot := int(employee.get("line", 0))
	if slot >= 0 and slot < lines.size():
		var line: Dictionary = lines[slot]
		if not line.queue.is_empty() and (line.running or int(line.queue[0].get("made", 0)) > 0):
			return "Production en cours"
	return ""


func _market_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var payroll := EmployeeRules.payroll(rs, st)
	var offers_p: Array = []
	var offers_e: Array = []
	var mine: Array = []
	for l in st.listings + st.foreign_listings:   # + annonces publiques des autres joueurs (monde en ligne)
		var ld: Dictionary = l
		var kind: String = str(ld["kind"])
		var total: int = ListingRules.total_cents(ld)
		if str(ld["seller"]) != "player":
			if kind == "product":
				var ref: int = int(_product_cours(rs, st, str(ld["product"]))["price"])
				var lot_price := TradeRules.settlement(rs, total)
				offers_p.append({"product": ld.product, "listing_id": int(ld["id"]), "family": rs.product_family(str(ld["product"]), true), "price_cents": int(ld["unit_cents"]), "name": rs.product_name(str(ld["product"])), "seller": str(ld["seller_name"]), "qty": int(ld["qty"]),
					"remaining": GameTime.duration((24 - st.tick % 24) * GameTime.HOUR_MS - st.phase_ms) if str(ld.seller) == "npc" else GameTime.remaining(st, ld, "expires"), "total_cents": lot_price.debit,
					"unit_text": Money.format_short(int(ld["unit_cents"])),
					"delta_pct": (float(ld["unit_cents"]) / float(maxi(ref, 1)) - 1.0) * 100.0, "affordable": st.cash() >= int(lot_price.debit), "left_text": _npc_left_text(st) if str(ld["seller"]) == "npc" else "Expire dans %s" % GameTime.remaining(st, ld, "expires")})
			else:
				var emp: Dictionary = ld["employee"]
				var card: Dictionary = _employee_card(rs, st, emp)
				card.wage_delta = EmployeeRules.hiring_delta(rs, payroll, emp)
				var val: int = EmployeeRules.value_cents(rs, emp)
				card["listing_id"] = int(ld["id"])
				card["price_cents"] = total
				card["seller"] = str(ld["seller_name"])
				card["left_text"] = _npc_left_text(st) if str(ld["seller"]) == "npc" else "Expire dans %s" % GameTime.remaining(st, ld, "expires")
				card["price_text"] = Money.format_short(total)
				card["delta_pct"] = (float(total) / float(maxi(val, 1)) - 1.0) * 100.0
				var blocked := EmployeeRules.hire_blocked(rs, st, emp, total)
				card["affordable"] = blocked.is_empty()
				card["blocked_text"] = _reason_text(blocked) if not blocked.is_empty() else ""
				if EmployeeRules.is_manager(emp) and st.level() < rs.manager_min_level():
					card["required_level"] = rs.manager_min_level()
					card["blocked_text"] = "Société niv. %d requis" % rs.manager_min_level()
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
			var own := {"price_cents": int(ld.unit_cents), "qty": int(ld.qty), "total_cents": total, "name": rs.product_name(str(ld.product)) if kind == "product" else title, "product": ld.get("product", ""), "listing_id": int(ld["id"]), "kind": kind, "title": title, "detail": detail, "price_text": Money.format_short(total),
				"hours_left": maxi(int(ld.get("expires", st.tick)) - st.tick, 0), "left_text": "Expire dans %s" % GameTime.remaining(st, ld, "expires")}
			if kind == "employee":
				own.merge(_employee_card(rs, st, ld.employee))
			else:
				own.family = rs.product_family(str(ld.product), true)
			mine.append(own)
	var stock: Array = []
	for p in rs.products:
		var pd: Dictionary = p
		var qty: int = st.stock(str(pd["id"]))
		if qty > 0:
			var c: Dictionary = _product_cours(rs, st, str(pd["id"]))
			stock.append({"total_cents": qty * int(c.price), "family_name": rs.family_name(rs.product_family(str(pd.id), true)), "family": rs.product_family(str(pd["id"]), true), "price_cents": int(c["price"]), "id": str(pd["id"]), "name": str(pd["name"]), "qty": qty, "detail": _holders_text(st, str(pd["id"])), "price_text": Money.format_short(int(c["price"])) + " / u.",
				"change_pct": float(c["change"]), "hist": c["hist"]})
	var team: Array = []
	for e in st.employees:
		var card := _employee_card(rs, st, e)
		card.sale_status = _market_sale_status(st, e)
		team.append(card)
	var quote := TradeRules.energy_quote(rs,st,SEED,true,1)
	var energy := {"state":st, "rs":rs, "seed_value":SEED, "action":_trade_energy, "ref_cents":quote.price}
	offers_p.append({"listing_id":-1, "product":"energy", "family":"energy", "name":"Énergie", "seller":"Marché",
		"price_cents":quote.price, "qty":quote.volume, "total_cents":TradeRules.settlement(rs,quote.volume*quote.price).debit,
		"delta_pct":0.0, "left_text":"Volume horaire", "remaining":"", "unit_text":Money.amount(quote.price), "affordable":quote.most>0})
	stock.append({"id":"energy","name":"Énergie solaire","qty":st.solar_pool/1000,"family":"energy",
		"price_cents":quote.price,"total_cents":st.solar_pool/1000*quote.price})
	var extra := {"energy":energy}   # ce qui coûte cher n'est calculé que pour l'onglet ouvert
	if _market_panel.mode == "contracts":
		extra.contracts = _contracts_info(st)
	elif _market_panel.mode == "sell" and _market_panel.tab == "products":
		extra.sale = _stock_sale(rs, st)
		extra.sale.sheets.energy = energy
		extra.sale.products.append({"id":"energy","name":"Énergie solaire","stock":st.solar_pool/1000,"reserved":0,"sellable_here":true})
	return extra.merged({"used": StockRules.used(st), "capacity": StockRules.capacity(rs, st), "cash": st.cash(), "tokens": st.empire_tokens, "offers_products": offers_p, "offers_employees": offers_e, "stock": stock, "team": team,
		"auction_data":{"state":st,"rs":rs,"parcels":_parcels_by_id,"regions":_world.regions,
			"status":(Authority.current as RemoteAuthority).status if Authority.is_remote else "solo",
			"clock":_auction_time},
		"my_listings": mine, "filters": _family_filters(), "count_text": "%d/%d" % [st.employees.size(), rs.max_employees(st.level())]})


func _sale_status(st: GameState, pid: int, info: Dictionary) -> void:
	info.sale_id = st.sale_on(pid)
	if info.sale_id == "":
		return
	var sale: Dictionary = st.world_sales[info.sale_id]
	info.sale_price = Money.format(int(sale.bid if sale.count else sale.start))
	info.mode = "player_auction"


func _auction_time() -> int:
	return int(GameClock.tick * GameClock.tick_real_seconds() * 1000) + GameClock.tick_phase_ms()


func _auction_request(kind: String, payload: Dictionary) -> void:
	var panel := _market_panel
	Authority.send(GameCommand.make(kind,payload), func(result: CommandResult) -> void:
		if is_instance_valid(panel):
			panel.refresh(_market_info(_state()))
			panel.auctions.finished(kind,payload,result))


func _trade_energy(request: Dictionary, form: Control) -> void:
	var panel := _market_panel
	Authority.send(GameCommand.make("TradeEnergy", request), func(result: CommandResult) -> void:
		if is_instance_valid(panel) and panel == _market_panel:
			panel.refresh(_market_info(_state()))
			if is_instance_valid(form) and form.is_inside_tree():
				form.finish(result.accepted)
		_hud.toast(("Achat effectué" if request.side == "buy" else "Énergie solaire vendue") if result.accepted else (result.detail if not result.detail.is_empty() else _reason_text(result.reason_code))))


func _open_market(mode: String = "buy") -> void:
	var st: GameState = _state()
	if not st.has_society():
		_show_founding()
		return
	_close_market()
	_hud.highlight_nav("market")
	_market_panel = MarketPanel.new()
	_window_host().add_child(_market_panel)
	_market_panel.closed.connect(_leave_market)
	_market_panel.view_changed.connect(func() -> void: _market_panel.refresh(_market_info(_state())))
	_market_panel.auction_requested.connect(_auction_request)
	_market_panel.map_pressed.connect(func(pid: int) -> void:
		_close_all_screens()
		_map.focus_parcel_by_id(pid))
	_market_panel.contracts.action_pressed.connect(_on_contract_action)
	_market_panel.contracts.proposal_requested.connect(_submit_proposal)
	_market_panel.buy_pressed.connect(func(lid: int, qty: int) -> void:
		var panel := _market_panel
		var payload := {"listing_id": lid, "qty": qty, "expected_unit_cents": panel.confirmed_unit}
		if panel.tab == "products":
			payload.expected_debit = panel.confirmed_debit
		Authority.send(GameCommand.make("BuyListing", payload), func(res: CommandResult) -> void:
			if is_instance_valid(panel):
				panel.purchase_finished()
			_hud.toast("Achat effectué !" if res.accepted else (res.detail if not res.detail.is_empty() else _reason_text(res.reason_code)))))
	_wire_sale(_market_panel)
	_market_panel.market_pressed.connect(func() -> void: _market_panel.set_mode("buy"))
	_market_panel.sell_employee_pressed.connect(_ask_price_employee)
	_market_panel.set_mode(mode)
	if mode == "buy":
		_tut_flag("market")


func _close_market() -> void:
	if is_instance_valid(_market_panel):
		_hud.highlight_nav()
		_market_panel.hide()
		_market_panel.queue_free()
	_market_panel = null


## Croix et Retour : arrivé du classement pour proposer un contrat, on y retourne.
func _leave_market() -> void:
	var back: Dictionary = _market_panel.get_meta("rank_return", {})
	_close_market()
	if not back.is_empty():
		_open_ranking(back.metric)
		if is_instance_valid(_info_panel) and _info_panel.ranking != null:
			_info_panel.ranking.restore(back)


## Les offres PNJ sont renouvelées chaque jour de jeu (à minuit).
func _npc_left_text(st: GameState) -> String:
	return "Renouvelée dans %s" % GameTime.duration((24 - st.tick % 24) * GameTime.HOUR_MS - st.phase_ms)


func _ask_relist(listing_id: int) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st := _state()
	var l: Dictionary = st.listing(listing_id)
	if l.is_empty():
		return
	var staff: bool = str(l.kind) == "employee"
	var ref: int = EmployeeRules.value_cents(rs, l.employee) if staff else MarketRules.price_cents(rs, st, SEED, str(l.product))
	_ask_price({"card": _employee_card(rs, st, l.employee) if staff else {}, "product": str(l.get("product", "")), "name": str(l.employee.name) if staff else rs.product_name(str(l.product)),
		"subtitle": "Nouveau prix", "confirm": "Changer le prix", "current_cents": int(l.unit_cents), "ref_cents": ref, "ref_label": "À la valeur estimée" if staff else "Au cours", "market_goods": not staff, "fixed_qty": int(l.qty)},
		func(unit: int) -> GameCommand: return GameCommand.make("RelistListing", {"listing_id": listing_id, "price_cents": unit}), "Annonce remise en vente !")


func _ask_price_employee(employee_id: int) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var st := _state()
	var e: Dictionary = st.employee(employee_id)
	if e.is_empty():
		return
	var worth := EmployeeRules.value_cents(rs, e)
	_ask_price({"card": _employee_card(rs, st, e), "name": str(e.name), "full": st.player_listing_count() >= ListingRules.MAX_PLAYER_LISTINGS, "subtitle": "Rang %s, estimé %s" % [str(e.rarity), Money.amount(worth)],
		"ref_cents": worth, "ref_label": "À la valeur estimée", "confirm": "Mettre en vente"}, func(unit: int) -> GameCommand:
			return GameCommand.make("ListEmployee", {"employee_id": employee_id, "price_cents": unit}), "Employé mis en vente !")


## Prix à fixer dans la fiche de droite de la fenêtre ouverte (Employés ou Marché). En cas de refus, la saisie reste.
func _ask_price(cfg: Dictionary, command: Callable, done: String) -> void:
	var form: PriceForm
	if is_instance_valid(_emp_panel) and _emp_panel.active:
		form = _emp_panel.show_price(cfg)
	elif is_instance_valid(_market_panel):
		form = _market_panel.show_price(cfg)
	elif is_instance_valid(_stocks):
		form = _stocks.show_price(cfg)
	elif is_instance_valid(_parcel_view):
		form = _parcel_view.show_price(cfg)
	if form == null:
		return
	form.confirmed.connect(func(unit: int, _qty: int) -> void:
		Authority.send(command.call(unit), func(result: CommandResult) -> void:
			_hud.toast(done if result.accepted else (result.detail if not result.detail.is_empty() else _reason_text(result.reason_code)))
			if is_instance_valid(form):
				if result.accepted:
					form.cancelled.emit()
				else:
					form.release()))


# --- Vue de la parcelle --------------------------------------------------------------------------

## État visuel des trois sites. Les bâtiments voisins suivent leur propre ligne active.
func _activity_sites(rs: Ruleset, st: GameState, pid: int) -> Array:
	var sites := []
	for slot in GameState.ACTIVITY_SLOTS:
		var b := st.building_on(pid, slot)
		var open := not b.is_empty() or slot < st.available_sites(pid)
		var site := {"open": open, "requirement": "" if open else st.site_requirement(rs, pid, slot)}
		if not b.is_empty():
			site.merge({"idle": _notifications.idle_detail(int(b.id)), "id": b.id, "type": b.type, "family": rs.building(str(b.type)).family, "name": rs.building(str(b.type)).name, "level": b.level,
				"bonus_text": rs.site_bonus_text(_parcels_by_id[pid], str(rs.building(str(b.type)).family)), "favored": b.get("favored", false), "active": false, "workers": 0})
			var def := rs.building(str(b.type))
			if b.type == EnergyRules.PLANT:
				site.idle = ""
				site.bonus_text = ""
			var target_level := int(b.upgrade_to)
			if target_level > 0:
				site["work_ratio"] = GameTime.work_ratio(b, rs.work_minutes(str(b.type), target_level))
			site.status = "Travaux" if int(b.upgrade_to) > 0 else "Disponible"
			for li in b.lines.size():
				var line: Dictionary = b.lines[li]
				var sale: Dictionary = line.get("sale", {})
				var selling := not sale.is_empty() and int(Authority.current.call("sale_rate_milli", b, sale, li)) > 0
				if int(b.upgrade_to) == 0 and (not line.queue.is_empty() or not sale.is_empty()):
					site.status = "En pause"
				if int(b.upgrade_to) == 0 and (selling or (line.running and not rs.is_sales(def) and _idle_reason(rs, st, b, li, false).is_empty())):
					site.active = true
					site.status = "En vente" if selling else "En production"
					site.workers = st.team_of_line(int(b.id), li).size()
					if not line.queue.is_empty():
						var order: Dictionary = line.queue[0]
						var recipe := ProductionRules.order_recipe(rs,b,order)
						site.crop = recipe.outputs[0].product
						var fraction := ProductionRules.unit_progress_permille(rs, b, li) / 1000.0
						site.ratio = (float(order.made) + fraction) / maxi(1, int(order.qty0))
					break
		sites.append(site)
	return sites


func _production_card(rs: Ruleset, st: GameState, def: Dictionary, r: Dictionary, ridx: int) -> Dictionary:
	var ins: Array = []
	for i2 in (r as Dictionary)["inputs"]:
		var pid2: String = str((i2 as Dictionary)["product"])
		ins.append({"id": pid2, "name": rs.product_name(pid2), "need": int((i2 as Dictionary)["qty"]), "have": st.stock(pid2)})
	var outs: Array = []
	var names: PackedStringArray = PackedStringArray()
	var lot: PackedStringArray = PackedStringArray()
	for o in (r as Dictionary)["outputs"]:
		var q: int = int((o as Dictionary)["qty"])   # lot de référence : le niveau et les bonus accélèrent, ils ne changent pas la quantité par unité
		outs.append({"name": rs.product_name(str((o as Dictionary)["product"])), "qty": q, "id": str((o as Dictionary)["product"])})
		names.append(rs.product_name(str((o as Dictionary)["product"])))
		lot.append("%d %s" % [q, rs.product_name(str((o as Dictionary)["product"]))])
	return {"idx": ridx, "title": "lot de %s en %s · ⚡%d" % [", ".join(lot), GameTime.duration(ProductionRules.cycle_ms(r)), rs.energy_cycle_cost(str(def["family"]), r)], "short": ", ".join(names),
		"inputs": ins, "outputs": outs, "cycle_hours": int((r as Dictionary)["cycle_hours"]), "raw": r, "energy_cycle": rs.energy_cycle_cost(str(def["family"]), r), "batch": ProductionRules.batch_units(r)}


func _parcel_view_info(st: GameState, pid: int, slot: int = 0) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var parcel: Dictionary = _parcels_by_id[pid]
	var regions: Array = _world["regions"]
	var rarity: String = str(parcel["rarity"])
	var eid: int = int(st.owners.get(pid, -1))
	var owner_family: String = str(st.enterprise(eid).get("family", ""))
	var info: Dictionary = {
		"tick_s": GameClock.tick_real_seconds(), "max_hours": rs.max_order_hours(), "cash_text": Money.amount(st.cash()),
		"id": pid, "title": ParcelAtlas.title(parcel), "place_name": parcel.get("name", ParcelAtlas.title(parcel)),
		"coords": _coords_text(parcel), "region": str((regions[int(parcel["region"])] as Dictionary)["name"]),
		"enterprise_family": rs.family_name(owner_family) if eid >= 0 else "",
		"biome": rs.biome_name(int(parcel["biome"])),
		"family": rs.family_name(str(parcel["family"])),
		"family2": rs.family_name(str(parcel["family2"])) if str(parcel["family2"]) != "" else "",
		"rarity": rarity, "rarity_color": WorldMapView.RARITY_COLORS.get(rarity, UiTheme.GREY),
		"owner_text": str(st.enterprise(eid).get("name", "?")), "filters": _family_filters(), "built": false, "bonuses": _parcel_bonuses(rs, parcel), "pool": [],
		"can_auction":Authority.is_remote and (not st.building_on(pid).is_empty() or not st.plot_state(pid).services.is_empty()), "owned": eid >= 0, "foreign_owner": st.taken_by_other(pid), "has_activity": not st.building_on(pid).is_empty(), "rows": _parcel_sheet_rows(rs, st, parcel), "rank":st.owned_count()+1, "price": rs.purchase_price(parcel, st.owned_count()), "price_text": _land_price_text(rs.purchase_price(parcel, st.owned_count())),
		"action": "owned", "blocked_text": "", "biome_key": parcel.get("biome_key", "temperate"), "skin": st.parcel_skin(pid) if eid >= 0 else "",
	}
	if eid < 0:
		var act: Dictionary = _acquire_action(rs, st, parcel)
		info["action"] = act["action"]
		info["blocked_text"] = act["blocked_text"]
	_sale_status(st, pid, info)
	info["read_only"] = eid < 0 or st.for_sale(pid) or info.sale_id != "" or st.society.get("land_bids", {}).has(str(pid))
	info["activity_slot"] = slot

	info["continent"] = str(parcel.continent)
	info["longitude"] = float(parcel.x)
	info["latitude"] = -float(parcel.y)
	info["neighbours"] = eid >= 0 and st.owners.size() > 1
	info["sites"] = _activity_sites(rs, st, pid)
	if eid < 0:
		# La fiche de la carte, sans « Voir la parcelle ».
		info["offer"] = _plot_sheet(st, parcel).filter(func(block: Array) -> bool: return block.slice(2, 3) != ["view"])
	if info.foreign_owner:
		info.merge(preload("res://empire/ui/social_parcels.gd").layout(rs, st.world_owners[pid].get("display", {})), true)
	var hq_list := _hq_info(rs, st, pid) if eid >= 0 else []
	info["hq_list"] = hq_list
	info["card_lines"] = []
	if eid >= 0:
		var plot := st.plot_state(pid)
		var land_level := int(plot.level)
		var maxed := land_level >= int(GameState.Land.rules.max_level)
		var target := land_level + 1
		var busy := int(plot.upgrade_to) > 0
		var cost := 0 if maxed else GameState.Land.cost(target)
		info["plot_epoch"] = int(plot.get("epoch", 0))
		info["plot_level"] = land_level
		info["plot_bonus"] = "+" + _bps_text(GameState.Land.factor(land_level) - 10000)
		var note := "Niveau maximum"
		if busy:
			note = "Chantier vers le niveau %d · %s restantes" % [plot.upgrade_to, GameTime.duration(GameTime.work_left(plot))]
		elif not maxed:
			note = "Niveau %d · +%s de productivité · %s" % [target, _bps_text(GameState.Land.factor(target) - 10000), GameTime.duration(rs.work_minutes("plot", target) * GameTime.MINUTE_MS)]
			if target in GameState.Land.rules.activity_levels:
				note += " · Activité %d débloquée" % GameState.Land.sites(target)
			for kind in HQ_SHORT:
				if int(GameState.Land.rules.service_levels[kind]) == target:
					note += " · " + str(HQ_SHORT[kind])
			if st.cash() < cost:
				note += " · Fonds insuffisants"
		var unlocks: Array[String] = []
		for activity in GameState.Land.rules.activity_levels.size():
			var required := int(GameState.Land.rules.activity_levels[activity])
			if required > land_level:
				unlocks.append("Activité %d · niv. %d" % [activity + 1, required])
		for kind in HQ_SHORT:
			var required := int(GameState.Land.rules.service_levels[kind])
			if required > land_level:
				unlocks.append("%s · niv. %d" % [HQ_SHORT[kind], required])
		info["plot_work"] = {"next_bonus": "" if maxed else "+" + _bps_text(GameState.Land.factor(target) - 10000), "unlocks": unlocks,
			"max": GameState.Land.rules.max_level, "busy": busy, "target": target, "can": not maxed and not busy and st.cash() >= cost, "note": note,
			"price_text": _ducats(cost), "hours_text": "" if maxed else GameTime.duration(rs.work_minutes("plot", target) * GameTime.MINUTE_MS)}
		if busy:
			info.plot_work["ratio"] = GameTime.work_ratio(plot, rs.work_minutes("plot", int(plot.upgrade_to)))
		var pads: Array = [{}, {}, {}]
		for hd: Dictionary in hq_list:
			if hd.placed:
				pads[int(hd.slot)] = {"kind": hd.kind, "name": hd.short, "level": hd.level, "building": hd.building, "ratio": hd.ratio}
		info["hq_pads"] = pads
		var stock_rows: Array = []
		var amounts := StockRules.totals(st)
		for product in amounts:
			if int(amounts[product]) > 0:
				stock_rows.append({"id": product, "name": rs.product_name(product), "qty": amounts[product]})
		info["warehouse"] = {"capacity":StockRules.capacity(rs, st), "used":StockRules.used(st), "stock":stock_rows}
	var built := st.building_on(pid, slot)
	if built.is_empty():
		info.merge(_parcel_construction_info(rs, st, parcel))
		info["stats"] = _stats_sections(rs, st, eid, pid, {}, "") if eid >= 0 else []
		return info
	info["built"] = true
	var def: Dictionary = rs.building(str(built["type"]))
	var family: String = str(def["family"])
	if built.type == EnergyRules.PLANT:
		info.building = {"building_id":built.id, "type":built.type, "name":def.name, "level":built.level, "max_level":1,
			"status":"Automatique", "upgrade":{}, "lines":[], "recipes":[], "posts":[], "team_text":"Sans employé",
			"upgrading":int(built.upgrade_to)>0, "running":false, "ratio":0.0,
			"capacity":def.capacity,"rate":def.solar_milli_hour, "natural":EnergyRules.regen_milli(rs,st,built), "energy":_energy_info(st)}
		info.stats = _stats_sections(rs, st, eid, pid, {}, "")
		return info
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
		up_ratio = GameTime.work_ratio(built, rs.work_minutes(str(built.type), up_to))
	var slots: int = rs.staff_slots(level)
	var n_assigned: int = 0
	for e0 in st.employees:
		if int((e0 as Dictionary)["assigned"]) == int(built["id"]):
			n_assigned += 1
	var recipes: Array = []
	for recipe_index in rs.recipes_of(def).size():
		var r := ProductionRules.recipe_at(rs,built,recipe_index)
		recipes.append(_production_card(rs,st,def,r,recipe_index))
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
					"yield_text": "Suspendu" if bool(e1d["suspended"]) else "%d %%" % (EmployeeRules.team_yield_permille(rs, [e1d], family) / 10)})
		var team_l: Array = st.team_of_line(int(built["id"]), li)
		var y_l: int = EmployeeRules.team_yield_permille(rs, team_l, family)
		var mult_l: int = ProductionRules.line_mult_permille(rs, st, built, li)   # rendement équipe × manager × siège × niveau, en ‰ (0 sans équipe)
		var queue_out: Array = []
		var oi: int = 0
		for od in ld["queue"]:
			var odd: Dictionary = od
			var rec: Dictionary = _production_card(rs,st,def,ProductionRules.order_recipe(rs,built,odd),int(odd.recipe))
			var cont: bool = int(odd["left"]) < 0
			var made_o: int = int(odd.get("made", 0))
			var total_o: int = 0 if cont else made_o + int(odd["left"])
			queue_out.append({"task_id": str(odd.get("task_id", "legacy-%d" % oi)), "index": oi, "recipe": int(odd["recipe"]), "left": int(odd["left"]), "made": made_o, "total": total_o, "title": str(rec["short"]),
				"product_id": str(rec["outputs"][0]["id"]), "product": str(((rec["outputs"] as Array)[0] as Dictionary)["name"]), "inputs": rec["inputs"],
				"count_text": "en continu" if cont and oi == (ld["queue"] as Array).size() - 1 else ("en continu, puis la suite" if cont else "%d unité%s" % [total_o, "s" if total_o > 1 else ""]), "current": oi == 0})
			oi += 1
		var status_l: String
		var ratio_l: float = 0.0
		var order_ratio: float = -1.0   # avancement de la commande en cours (−1 : en continu)
		var running_l: bool = bool(ld["running"])
		var cur_out: String = ""
		var state_l: String = "running" if running_l else "empty"
		var miss_name: String = ""
		var miss_id: String = ""
		var miss_qty: int = 0
		var amount_n: int = 0
		var amount_name: String = ""
		var unit_pm: int = ProductionRules.unit_progress_permille(rs, built, li)
		var rate_milli: int = 0
		var unit_secs: float = 0.0
		if queue_out.is_empty():
			status_l = "File vide : ajoute une production"
		else:
			var head: Dictionary = queue_out[0]
			var cur_rec: Dictionary = _production_card(rs,st,def,ProductionRules.order_recipe(rs,built,head),int(head.recipe))
			var raw_rec: Dictionary = cur_rec["raw"]
			var q_u: int = int(cur_rec["batch"])
			var made_h: int = int(head["made"])
			ratio_l = float(unit_pm) / 1000.0 if running_l else 0.0
			if int(head["total"]) > 0:
				order_ratio = clampf((float(made_h) + ratio_l) / float(int(head["total"])), 0.0, 1.0)
			if team_l.is_empty():
				state_l = "no_staff"
				status_l = "En pause · aucun employé sur cette ligne"
			elif running_l and ProductionRules.progress(ld) >= ProductionRules.work_for(raw_rec, 1, made_h):
				state_l = "storage_full"   # unité terminée, l'entrepôt de l'entreprise n'a pas la place : rien n'est perdu
				status_l = "Unité terminée · entrepôt plein, production en attente"
				blockers.append("Ligne %d : entrepôt plein, la production attend de la place" % (li + 1))
			elif running_l:
				state_l = "running"
				status_l = "En production · %d %%" % (unit_pm / 10)
			else:
				status_l = "À l'arrêt · intrants manquants"
				var miss_inputs: bool = false
				state_l = "storage_full"
				for need0 in ProductionRules.inputs_for(raw_rec, 1, made_h):   # intrants de la PROCHAINE unité
					var have0: int = st.stock(str((need0 as Dictionary)["product"]))
					if have0 < int((need0 as Dictionary)["qty"]):
						if not miss_inputs:
							miss_name = rs.product_name(str((need0 as Dictionary)["product"]))
							miss_id = str((need0 as Dictionary)["product"])
							miss_qty = int((need0 as Dictionary)["qty"]) - have0
						miss_inputs = true
				if miss_inputs:
					state_l = "missing_input"
				if not miss_inputs:
					# Seule une commande lancée avant le débit au lancement paie encore son énergie unité par unité.
					var e_need: int = 0 if ld.queue[0].has("energy_paid") else ProductionRules.ceil_share(int(ld.queue[0].get("cycle_energy_milli", int(cur_rec["energy_cycle"]) * 1000)), q_u, made_h + 1)
					if EnergyRules.now_milli(rs, st) < e_need:
						state_l = "energy"
						status_l = "En attente d'énergie commune (%s requis)" % _energy_text(e_need)
						blockers.append("Ligne %d : énergie commune insuffisante (%s/%s), elle se recharge toute seule" % [li + 1, _energy_text(EnergyRules.now_milli(rs, st)), _energy_text(e_need)])
					else:
						status_l = "Entrepôt plein : vends ou agrandis l'entrepôt"
						blockers.append("Ligne %d : entrepôt plein, vends du stock ou améliore l'entrepôt" % (li + 1))
			if not team_l.is_empty():
				var first_o: Dictionary = (cur_rec["outputs"] as Array)[0]
				rate_milli = ProductionRules.units_per_hour_milli(raw_rec, mult_l)
				unit_secs = float(ProductionRules.work_for(raw_rec, 1, made_h)) * float(ld.queue[0].get("legacy_tick_ms", GameClock.tick_real_seconds() * 1000.0)) / (1000.0 * ProductionRules.effective_budget(raw_rec, mult_l))
				amount_name = str(first_o["name"])
				amount_n = rate_milli / 1000
				cur_out = "≈ %s %s par heure" % [str(snappedf(float(rate_milli) / 1000.0, 0.1)).replace(".", ","), amount_name]
				per_day[amount_name] = int(per_day.get(amount_name, 0)) + int(round(float(rate_milli) * 24.0 / 1000.0))
				for need in ProductionRules.inputs_for(raw_rec, 1, made_h):
					var have_n: int = st.stock(str((need as Dictionary)["product"]))
					if have_n < int((need as Dictionary)["qty"]) and not running_l:
						blockers.append("Ligne %d : manque %s (%d/%d)" % [li + 1, rs.product_name(str((need as Dictionary)["product"])), have_n, int((need as Dictionary)["qty"])])
			else:
				blockers.append("Ligne %d : aucun employé" % (li + 1))
		if running_l and not any_running:
			any_running = true
			main_ratio = ratio_l
		var can_add: bool = queue_out.size() < LocalAuthority.MAX_QUEUE
		lines_out.append({"index": li, "staff": staff, "queue": queue_out, "status": status_l, "running": running_l, "ratio": ratio_l, "order_ratio": order_ratio, "output_text": cur_out,
			"can_add": can_add, "state": state_l, "missing_name": miss_name, "missing_id": miss_id, "max_queue": LocalAuthority.MAX_QUEUE, "missing_qty": miss_qty, "amount": amount_n, "amount_name": amount_name,
			"mult": mult_l, "rate_milli": rate_milli, "unit_secs": unit_secs, "yield_pct": y_l / 10, "mult_pct": mult_l / 10, "energy_back": EnergyRules.refund_room(rs, st, EnergyRules.line_refund(ld))})
		li += 1
	var yield_text: String = "Niveau %d : vitesse de production ×%.2f · %d ligne%s · %d poste%s" % [level, float(mult) / 1000.0, lines_out.size(), "s" if lines_out.size() > 1 else "", slots, "s" if slots > 1 else ""]
	var up: Dictionary = {}
	if level < rs.building_max_level() and not upgrading:
		var to: int = level + 1
		var cost: int = _upgrade_cost(rs, st, built, to)
		var lvl_ok: bool = st.level() >= rs.upgrade_min_player_level(to)
		var cash_ok: bool = st.cash() >= cost
		var blocked := ""
		if not lvl_ok:
			blocked = "Niveau de société %d requis (tu es niveau %d)." % [rs.upgrade_min_player_level(to), st.level()]
		elif not cash_ok:
			blocked = "Fonds insuffisants : tu as %s ducats." % Money.amount(st.cash())
		up = {"to_level": to, "price_text": _ducats(cost), "hours_text": GameTime.duration(rs.work_minutes(str(built.type), to) * GameTime.MINUTE_MS),
			"min_level": rs.upgrade_min_player_level(to), "ok": lvl_ok and cash_ok, "blocked": blocked}
	var levels: Array = []
	for lv in range(1, rs.building_max_level() + 1):
		var lok: bool = st.level() >= rs.upgrade_min_player_level(lv)
		var lcost: int = _upgrade_cost(rs, st, built, lv)
		var is_next: bool = lv == level + 1 and not upgrading
		levels.append({"level": lv, "slots": rs.staff_slots(lv), "lines": rs.lines_for(def, lv), "mult_text": "%.2f" % (float(rs.building_output_permille(lv)) / 1000.0), "min_level": rs.upgrade_min_player_level(lv),
			"hours_text": GameTime.duration(rs.work_minutes(str(built.type), lv) * GameTime.MINUTE_MS),
			"current": lv == level, "reached": lv < level, "next": is_next, "building": upgrading and lv == up_to,
			"cost_text": Money.format_short(lcost) if lv > 1 else "—", "ok": is_next and lok and st.cash() >= lcost})
	var posts: Array = []
	for e in st.employees:
		var ed: Dictionary = e
		if int(ed["assigned"]) != int(built["id"]):
			continue
		posts.append({"id": int(ed["id"]), "name": str(ed["name"]), "rarity": str(ed["rarity"]), "portrait": EmployeeRules.portrait_index(rs, ed), "rarity_color": WorldMapView.RARITY_COLORS.get(str(ed["rarity"]), UiTheme.GREY),
			"spec_name": rs.family_name(str(ed["spec"])), "spec_color": _family_color(str(ed["spec"])), "suspended": bool(ed["suspended"]), "line": int(ed.get("line", 0)),
			"skills_text": _skills_text(rs, ed),
			"yield_text": "Suspendu (salaire impayé)" if bool(ed["suspended"]) else "rendement %d %%" % (EmployeeRules.team_yield_permille(rs, [ed], family) / 10),
			"wage_text": "%s / jour" % Money.format_short(EmployeeRules.wage_cents_per_day(rs, ed))})
	while posts.size() < slots:
		posts.append({})
	var rows: Array = []
	var free_count: int = 0
	for e in st.employees:
		var ed2: Dictionary = e
		if EmployeeRules.is_manager(ed2) or int(ed2["assigned"]) == int(built["id"]):
			continue
		var where: String = "libre"
		if int(ed2["assigned"]) != 0:
			where = "déplacé depuis un autre bâtiment"
			for b in st.buildings:
				if int((b as Dictionary)["id"]) == int(ed2["assigned"]):
					where = "à déplacer depuis : %s (parcelle n° %d)" % [str(rs.building(str((b as Dictionary)["type"]))["name"]), int((b as Dictionary)["parcel_id"])]
		var unavailable := ""
		if EmployeeRules.is_training(ed2):
			unavailable = "En formation · attends la fin de la formation."
		elif bool(ed2.suspended):
			unavailable = "Suspendu · salaire impayé."
		else:
			var current := st.building_by_id(int(ed2.assigned))
			var origin_line := int(ed2.get("line", 0))
			if not current.is_empty() and origin_line >= 0 and origin_line < current.lines.size():
				var order: Dictionary = current.lines[origin_line]
				if not order.queue.is_empty() and (order.running or int(order.queue[0].get("made", 0)) > 0):
					unavailable = "Production en cours · termine ou arrête la commande avant un transfert."
		if not unavailable.is_empty():
			where = unavailable
		elif int(ed2.assigned) == 0:
			free_count += 1
		rows.append({"unavailable": unavailable, "id": int(ed2["id"]), "name": str(ed2["name"]), "rarity": str(ed2["rarity"]), "portrait": EmployeeRules.portrait_index(rs, ed2), "rarity_color": WorldMapView.RARITY_COLORS.get(str(ed2["rarity"]), UiTheme.GREY),
			"spec_name": rs.family_name(str(ed2["spec"])), "spec_color": _family_color(str(ed2["spec"])), "family": str(ed2["spec"]), "star": str(ed2["spec"]) == family, "from_building": int(ed2["assigned"]),
			"yield_pct": EmployeeRules.team_yield_permille(rs, [ed2], family) / 10, "where": where,
			"wage_text": "%s / jour" % Money.format_short(EmployeeRules.wage_cents_per_day(rs, ed2))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (a.unavailable == "") != (b.unavailable == ""):
			return a.unavailable == ""
		if (a.from_building == 0) != (b.from_building == 0):
			return a.from_building == 0
		return int(a.yield_pct) > int(b.yield_pct))
	var roster := _line_roster(int(built.id))
	for card: Dictionary in roster:
		for group: Array in [posts, rows]:
			for row: Dictionary in group:
				if row.get("id", -1) == card.id:
					row.merge(card, false)
	info["pool"] = rows
	info["energy_now_milli"] = EnergyRules.now_milli(rs, st)
	info["energy_cap_milli"] = EnergyRules.total_cap_milli(rs, st)
	info["building"] = {"building_id": int(built["id"]), "type": str(built["type"]), "name": str(def["name"]), "level": level, "max_level": rs.building_max_level(), "status": str(base["status"]),
		"ratio": main_ratio, "running": any_running, "yield_text": yield_text, "upgrade": up, "levels": levels, "free_slots": slots - n_assigned, "posts": posts, "free_count": free_count,
		"roster": roster, "refresh_roster": _line_roster.bind(int(built.id)), "project_team": _project_line_team.bind(int(built.id)), "launch_team": _launch_line_team.bind(pid, int(built.id),rs.recipe_revision), "recipe_revision": rs.recipe_revision,
		"team_text": "%d/%d postes" % [n_assigned, slots], "recipes": recipes, "lines": lines_out, "slots": slots,
		"upgrading": upgrading, "upgrade_to": up_to, "up_ratio": up_ratio, "upgrade_left_text": "reste %s" % GameTime.duration(GameTime.work_left(built))}
	var stock_rows: Array = []
	var in_ids: Array = []
	var out_ids: Array = []
	for ln2 in built["lines"]:
		for od2 in (ln2 as Dictionary)["queue"]:
			var rec2: Dictionary = ProductionRules.order_recipe(rs,built,od2)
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
		blockers.append("Travaux en cours : production arrêtée (%s)" % GameTime.duration(GameTime.work_left(built)))
	for post in posts:
		if not (post as Dictionary).is_empty() and bool((post as Dictionary)["suspended"]):
			blockers.append("Un employé est suspendu (salaire impayé)")
			break
	info["blockers"] = blockers
	info["contract_truck"] = _has_active_deal(rs, st, def)
	var day_parts: PackedStringArray = PackedStringArray()
	for k in per_day:
		day_parts.append("≈ %d %s / jour" % [int(per_day[k]), str(k)])
	info["stats"] = _stats_sections(rs, st, eid, pid, built, ", ".join(day_parts) if not day_parts.is_empty() else "aucune")
	if rs.is_sales(def):
		_sales_info(info, rs, st, built)
		for shelf: Dictionary in info.sales_lines:
			info.card_lines.append({"product_id":shelf.get("product_id", ""), "title": "Rayon %d · %s" % [shelf.index + 1, shelf.get("product", "Disponible")],
				"detail": "%d/%d vendus · %s" % [shelf.sold, shelf.qty, shelf.speed_text] if shelf.busy else "Aucune vente en cours", "ratio": shelf.get("ratio", -1.0)})
	else:
		var choices := PackedStringArray()
		for recipe: Dictionary in recipes:
			choices.append(recipe.short)
		for line: Dictionary in lines_out:
			var order: Dictionary = {} if line.queue.is_empty() else line.queue[0]
			info.card_lines.append({"product_id":order.get("product_id", ""), "title": "Ligne %d · %s" % [line.index + 1, order.get("product", "Disponible")],
				"detail": "Recettes · " + ", ".join(choices) if order.is_empty() else "%s · %s · %s" % [line.status, order.count_text, line.output_text],
				"ratio": line.order_ratio if not order.is_empty() else -1.0})
	info["sale"] = _sale_overview(rs, st, built, def)
	info["activity"] = ActivityFeed.lines(rs, st, built, _sale_rate)
	info["parcel_label"] = ParcelAtlas.title(_parcels_by_id[pid])
	return info


# --- Stock et ventes : fiche produit, canaux, flux --------------------------------------------------

## Fiche « Stock et ventes » d'un produit : stock disponible, cours, canaux (autorisés ou non, avec la raison),
## annonces du Marché et rayons du Commerce en cours. Tout vient du catalogue, des bâtiments possédés, de leurs
## emplacements et de leur capacité ; rien n'est recalculé côté interface.
func _product_sale_info(rs: Ruleset, st: GameState, pid: String) -> Dictionary:
	var cours: int = MarketRules.price_cents(rs, st, SEED, pid)
	var pname: String = rs.product_name(pid)
	var listings: Array = []
	var m_reserved: int = 0
	for l in st.listings:
		var ld: Dictionary = l
		if str(ld["seller"]) != "player" or str(ld["kind"]) != "product" or str(ld["product"]) != pid:
			continue
		m_reserved += int(ld["qty"])
		listings.append({"product_id": pid, "id": int(ld["id"]), "name": pname, "qty": int(ld["qty"]), "qty0": maxi(int(ld.get("qty0", ld["qty"])), int(ld["qty"])), "sold": int(ld.get("sold", 0)),
			"earned_text": Money.amount(int(ld.get("earned", 0))), "unit_text": Money.amount(int(ld["unit_cents"])),
			"left_text": "expire dans %s" % GameTime.remaining(st, ld, "expires"),
			"rate_milli": int(Authority.current.call("market_flow_rate_milli", ld))})
	var m_ok: bool = true
	var m_reason: String = ""
	if st.player_listing_count() >= ListingRules.MAX_PLAYER_LISTINGS:
		m_ok = false
		m_reason = "%d annonces déjà publiées : retire-en une pour en publier une autre." % ListingRules.MAX_PLAYER_LISTINGS
	var seller_names: PackedStringArray = PackedStringArray()
	for bd in rs.buildings:
		if rs.building_sells(bd, pid):
			seller_names.append(str((bd as Dictionary)["name"]))
	var targets: Array = []
	var sales: Array = []
	var s_reserved: int = 0
	var free_n: int = 0
	var cap_n: int = 0
	for bv in st.buildings:
		var b: Dictionary = bv
		var bdef: Dictionary = rs.building(str(b["type"]))
		if not rs.is_sales(bdef):
			continue
		var compat: bool = rs.building_sells(bdef, pid)
		var cap: int = rs.sales_storage(bdef, int(b["level"]))
		var reserved: int = 0
		for ln0 in b["lines"]:
			reserved += int(((ln0 as Dictionary).get("sale", {}) as Dictionary).get("left", 0))
		var li: int = 0
		for ln in b["lines"]:
			var sale: Dictionary = (ln as Dictionary).get("sale", {})
			var label: String = "%s · parcelle %d · activité %d · rayon %d" % [str(bdef.name), int(b.parcel_id), int(b.slot) + 1, li + 1]
			var mine: int = 0
			if not sale.is_empty() and str(sale["product"]) == pid:
				mine = int(sale["left"])
				s_reserved += mine
				var rate: int = int(Authority.current.call("sale_rate_milli", b, sale, li))
				sales.append({"product_id": pid, "parcel_id": int(b["parcel_id"]), "building_id": int(b.id), "line": li, "label": label, "name": pname, "qty0": int(sale["qty"]), "left": int(sale["left"]), "sold": int(sale["qty"]) - int(sale["left"]),
					"unit_text": Money.amount(int(sale["unit_cents"])), "earned_text": Money.amount(int(sale["earned"])), "rate_milli": rate})
			if compat:
				var free: bool = sale.is_empty()
				var capf: int = maxi(cap - reserved, 0)
				var eid_t: int = int(b["enterprise_id"])
				targets.append({"parcel_id": int(b["parcel_id"]), "building_id": int(b.id), "line": li, "label": label, "free": free, "capacity_free": capf, "qty": mine,
					"base_rate_milli": rs.product_sale_speed_milli(pid) * rs.sales_level_curve_permille(int(b["level"])) / 1000 * ProductionRules.shelf_quality(rs, st, b, li) / 1000,
					"tol_ref_cents": maxi(cours * rs.sales_tolerance_permille(bdef) / 1000, 1), "revenue_permille": ProductionRules.sales_revenue_permille(rs, st, eid_t),
					"tariff": EnergyRules.sale_tariff(rs, st, pid, eid_t, int(b.parcel_id))})
				if free:
					free_n += 1
					if capf > 0:
						cap_n += 1
			li += 1
	var compatible: bool = not seller_names.is_empty()
	var s_reason: String = ""
	if not compatible:
		s_reason = "Ce produit ne se vend pas en rayon : seul le marché l’accepte."
	elif targets.is_empty():
		s_reason = "Aucun bâtiment compatible possédé : construis un %s." % " ou un ".join(seller_names)
	elif free_n == 0:
		s_reason = "Tous les emplacements compatibles sont occupés : retire un rayon ou monte le bâtiment de niveau."
	elif cap_n == 0:
		s_reason = "Le stockage des commerces compatibles est plein : monte-les de niveau."
	var m_ch: Dictionary = {"id": "market", "name": "Marché", "ok": m_ok, "compatible": true, "reason": m_reason,
		"help": "« Publier l'annonce » réserve la quantité (retirée du stock). Tu es payé à chaque achat effectif ; l'annonce reste valable %s." % GameTime.duration(DataRegistry.ruleset.listing_hours() * GameTime.HOUR_MS)}
	var s_ch: Dictionary = {"id": "shelf", "name": "Commerce", "ok": compatible and s_reason == "", "compatible": compatible, "reason": s_reason, "targets": targets,
		"help": "« Mettre en rayon » réserve la quantité dans un emplacement libre et prend toute l’énergie de la vente. Les clients achètent au fil des heures ; l'argent rentre à chaque vente."}
	var eid_m: int = StockRules.default_enterprise(rs, st, pid)
	return {"id": pid, "name": pname, "stock": st.stock(pid), "energy_milli": EnergyRules.now_milli(rs, st), "ref_cents": cours, "tick_s": GameClock.tick_real_seconds(), "max_hours": rs.max_order_hours(), "speed_steps": rs.sales.get("price_speed_permille", []), "market_flow_milli": rs.market_flow_milli(pid), "market_quality": ProductionRules.sales_quality(rs, st, eid_m),
		"max_unit": cours * ListingRules.MAX_PRICE_FACTOR,
		"pending": _sale_wait.has(pid), "error": _sale_errors.get(pid, ""), "cash": Money.amount(st.cash()), "tokens": Money.grouped(st.empire_tokens),
		"holders_text": _holders_text(st, pid), "channels": [m_ch, s_ch], "listings": listings, "sales": sales, "reserved_market": m_reserved, "reserved_shelf": s_reserved,
		"channels_text": "Marché" + (" · Commerce" if compatible else "")}


## Vues « Stock et ventes » et « Vue des flux » d'un bâtiment : produits utiles, fiches, suivi global et parcours de chaque produit.
func _sale_overview(rs: Ruleset, st: GameState, built: Dictionary, def: Dictionary) -> Dictionary:
	var producible: Array = []
	if not rs.is_sales(def):
		for r in rs.recipes_of(def):
			for o in (r as Dictionary)["outputs"]:
				if not producible.has(str((o as Dictionary)["product"])):
					producible.append(str((o as Dictionary)["product"]))
	var rows: Array = []
	var sheets: Dictionary = {}
	var fprods: Array = []
	var fviews: Dictionary = {}
	var trk_l: Array = []
	var trk_s: Array = []
	for pr in rs.products:
		var pid: String = str((pr as Dictionary)["id"])
		var sh: Dictionary = _product_sale_info(rs, st, pid)
		var reserved: int = int(sh["reserved_market"]) + int(sh["reserved_shelf"])
		var relevant: bool = int(sh["stock"]) > 0 or reserved > 0
		if not relevant and not producible.has(pid):
			continue
		sheets[pid] = sh
		if relevant:
			rows.append({"id": pid, "name": str(sh["name"]), "stock": int(sh["stock"]), "reserved": reserved, "channels_text": str(sh["channels_text"]),
				"sellable_here": rs.building_sells(def, pid)})
			trk_l.append_array(sh["listings"])
			trk_s.append_array(sh["sales"])
		fprods.append({"id": pid, "name": str(sh["name"])})
		var lines_f: Array = []
		var rec_idx: int = -1
		if producible.has(pid):
			var ridx: int = 0
			for r2 in rs.recipes_of(def):
				for o2 in (r2 as Dictionary)["outputs"]:
					if str((o2 as Dictionary)["product"]) == pid and rec_idx < 0:
						rec_idx = ridx
				ridx += 1
			var li: int = 0
			for ln in built["lines"]:
				var q: Array = (ln as Dictionary)["queue"]
				var head_makes: bool = false
				var queued: bool = false
				for oi in q.size():
					var rr: Dictionary = ProductionRules.order_recipe(rs,built,q[oi])
					for o3 in rr["outputs"]:
						if str((o3 as Dictionary)["product"]) == pid:
							queued = true
							if oi == 0:
								head_makes = true
				var stt: String = "ne produit pas ce produit pour l'instant"
				if head_makes:
					stt = "produit maintenant" if bool((ln as Dictionary)["running"]) else "en pause"
				elif queued:
					stt = "en file d'attente"
				lines_f.append({"index": li, "label": "Ligne %d" % (li + 1), "state_text": stt, "recipe": rec_idx})
				li += 1
		var shelf_ch: Dictionary = (sh["channels"] as Array)[1]
		var stock_text: String = "%s en stock" % Money.grouped(int(sh["stock"]))
		if reserved > 0:
			stock_text += ", %s en vente" % Money.grouped(reserved)
		fviews[pid] = {"id": pid, "name": str(sh["name"]), "stock_text": stock_text, "lines": lines_f, "recipe": rec_idx,
			"market": {"qty": int(sh["reserved_market"]), "text": "%d en annonce" % int(sh["reserved_market"]) if int(sh["reserved_market"]) > 0 else "Aucune annonce"},
			"shelf": {"compatible": bool(shelf_ch["compatible"]), "qty": int(sh["reserved_shelf"]), "reason": str(shelf_ch["reason"]), "targets": shelf_ch["targets"],
				"text": "%d en rayon" % int(sh["reserved_shelf"]) if int(sh["reserved_shelf"]) > 0 else "Aucune vente en rayon"}}
	return {"products": rows, "sheets": sheets, "tracking": {"listings": trk_l, "sales": trk_s}, "flow": {"products": fprods, "views": fviews}}


## Message d'un refus de vente : explique ce qui a changé (stock, capacité, emplacement) sans effacer la saisie.
func _sale_refusal_text(code: String, pid: String) -> String:
	var st: GameState = _state()
	match code:
		"nothing_to_sell", "not_enough_stock":
			return "Le stock a changé : %d disponible%s. Ajuste la quantité." % [st.stock(pid), "s" if st.stock(pid) > 1 else ""]
		"invalid_price", "bad_price":
			return "Prix refusé : il doit rester entre 1 centime et %s." % Money.format_short(MarketRules.price_cents(DataRegistry.ruleset, st, SEED, pid) * ListingRules.MAX_PRICE_FACTOR)
		"too_many_listings":
			return "Trop d'annonces en cours (%d max) : retires-en une." % ListingRules.MAX_PLAYER_LISTINGS
		"line_busy":
			return "Cet emplacement vient d'être occupé : choisis-en un autre."
		"too_long":
			return "Durée trop longue (%s au plus) : réduis la quantité." % GameTime.duration(DataRegistry.ruleset.max_order_hours() * GameTime.HOUR_MS)
		"storage_full":
			return "Le stockage de ce commerce est plein : réduis la quantité ou monte-le de niveau."
		"not_sellable_here":
			return "Ce commerce n'accepte pas ce produit."
	return _reason_text(code)


func _paid_energy(result: CommandResult) -> String:
	for event: GameEvent in result.events:
		if event.type in ["ProductionQueued","SaleStarted"] and event.payload.has("energy"):
			return " · Énergie débitée " + EnergyRules.exact_amount(int(event.payload.energy))
	return ""


func _submit_product(obj: Object, pid: String, cmd: GameCommand, success: String) -> void:
	if _sale_wait.has(pid):
		return
	_sale_wait[pid] = true
	_sale_errors.erase(pid)
	_refresh_panels(_state())
	Authority.send(cmd, func(res: CommandResult) -> void:
		_sale_wait.erase(pid)
		if res.accepted:
			if is_instance_valid(obj):
				obj.call("reset_qty", pid)
			_hud.toast(success + _paid_energy(res))
		else:
			_sale_errors[pid] = res.detail if not res.detail.is_empty() else _sale_refusal_text(res.reason_code, pid)
			_hud.toast(_sale_errors[pid])
		_refresh_panels(_state()))


## Branche un écran qui émet les signaux de vente (bâtiment, stocks, marché) aux commandes de l'autorité.
func _wire_sale(obj: Object) -> void:
	obj.connect("publish_pressed", func(pid: String, qty: int, unit: int) -> void:
		_submit_product(obj, pid, GameCommand.make("ListProduct", {"product": pid, "qty": qty, "unit_cents": unit}), "Annonce publiée · paiement à chaque achat"))
	obj.connect("shelve_pressed", func(pid: String, parcel_id: int, building_id: int, line: int, qty: int, unit: int) -> void:
		_submit_product(obj, pid, GameCommand.make("StartSale", {"parcel_id": parcel_id, "building_id": building_id, "line": line, "product": pid, "qty": qty, "unit_cents": unit}), "Produit mis en rayon"))
	obj.connect("cancel_listing_pressed", func(lid: int) -> void: _send("CancelListing", {"listing_id": lid}, "Annonce retirée : le reliquat est revenu en stock"))
	obj.connect("relist_pressed", _ask_relist)
	obj.connect("cancel_sale_pressed", func(parcel_id: int, building_id: int, line: int) -> void:
		_send("CancelSale", {"parcel_id": parcel_id, "building_id": building_id, "line": line}, "Retiré du rayon : les invendus sont revenus en stock"))
	obj.connect("open_shelf_pressed", _open_shelf)


## « Voir le rayon » : ouvre la parcelle du commerce ; « Retour » retrouve la vue d'origine.
func _open_shelf(parcel_id: int, building_id: int, line: int) -> void:
	var target := _state().building_by_id(building_id)
	if target.is_empty() or int(target.parcel_id) != parcel_id:
		return
	if _parcel_view != null and is_instance_valid(_parcel_view) and _parcel_view_id == parcel_id and _activity_slot == int(target.slot):
		_parcel_view.focus_rack(line)
		return
	if _parcel_view != null and is_instance_valid(_parcel_view):
		_return_stack.append({"parcel": _parcel_view_id, "slot": _activity_slot, "building": _selected_building_id(), "ctx": _parcel_view.context()})
	var keep: Array = _return_stack.duplicate()
	_open_parcel_view(parcel_id, int(target.slot))
	_return_stack = keep
	_parcel_view.focus_rack(line)
	_parcel_view.set_can_return(not _return_stack.is_empty())


func _return_from_shelf() -> void:
	if _return_stack.is_empty():
		return
	var e: Dictionary = _return_stack.pop_back()
	var keep: Array = _return_stack.duplicate()
	_open_parcel_view(int(e["parcel"]), int(e.slot))
	_return_stack = keep
	_parcel_view.restore(e["ctx"])
	_parcel_view.set_can_return(not _return_stack.is_empty())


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
			var rate: int = int(Authority.current.call("sale_rate_milli", built, sale, li))
			total_left += int(sale["left"])
			total_qty += int(sale["qty"])
			e["product"] = rs.product_name(pid)
			e["rate_milli"] = rate
			e["product_id"] = pid
			e["sold"] = int(sale["qty"]) - int(sale["left"])
			e["qty"] = int(sale["qty"])
			e["left"] = int(sale["left"])
			e["ratio"] = float(int(sale["qty"]) - int(sale["left"])) / float(maxi(int(sale["qty"]), 1))
			e["price_text"] = Money.amount(int(sale["unit_cents"]))
			e["price_gap"] = (ratio - 1000) / 10
			e["earned_text"] = Money.amount(int(sale["earned"]))
			e["energy_back"] = EnergyRules.refund_room(rs, st, EnergyRules.sale_refund(sale))
			if rate <= 0:
				e["speed_text"] = "Plus personne n'achète à ce prix : baisse-le"
				e["speed_ok"] = false
			else:
				var sale_ms := (int(sale.left) * 1000 - int(sale.acc)) * GameTime.HOUR_MS / rate
				e["speed_text"] = "≈ %s unités / h · fin dans ≈ %s" % [str(snappedf(float(rate) / 1000.0, 0.1)), GameTime.duration(sale_ms)]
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


## L'établissement local est calculé avec l'identifiant de la parcelle, même sur terrain nu.
## Les comptes communs restent identifiés séparément dans le volet Entreprise.
func _stats_sections(rs: Ruleset, st: GameState, eid: int, pid: int, built: Dictionary, per_day_text: String) -> Array:
	var ent := st.enterprise(eid)
	var local := {"sites":0, "levels":0, "cycles":0, "staff":0, "wages":0}
	var total := local.duplicate()
	var locations := {}
	for b: Dictionary in st.buildings:
		if int(b.enterprise_id) != eid:
			continue
		var here := int(b.parcel_id) == pid
		locations[int(b.id)] = here
		for group: Dictionary in [local, total] if here else [total]:
			group.sites += 1
			group.levels += int(b.level)
			group.cycles += int(b.get("cycles", 0))
	for person: Dictionary in st.employees:
		var bid := int(person.assigned)
		if not locations.has(bid):
			continue
		var wage := EmployeeRules.wage_cents_per_day(rs, person)
		total.staff += 1
		total.wages += wage
		if locations[bid]:
			local.staff += 1
			local.wages += wage
	var level := st.plot_level(pid)
	var services := []
	for kind: String in HQ_SHORT:
		var service := st.service(pid, kind)
		var status := "Non construit"
		if not service.is_empty():
			status = "Niv. %d" % int(service.level) if int(service.level) > 0 else "En construction"
			if int(service.level) > 0 and int(service.get("upgrade_to", 0)) > 0:
				status += " · en travaux"
		services.append([HQ_SHORT[kind], status])
	var out := [
		{"title": "Cette parcelle", "rows": [
			["Niveau", str(level)], ["Productivité", "+" + _bps_text(GameState.Land.factor(level) - 10000)],
			["Bâtiments d’activité", "%d / %d" % [local.sites, st.available_sites(pid)]],
			["Niveaux cumulés", str(local.levels)], ["Employés affectés", str(local.staff)],
			["Salaires", "%s / jour" % Money.format_short(local.wages)], ["Cycles terminés", str(local.cycles)],
			["Places apportées au stock commun", Money.grouped(StockRules.contribution(rs, st, pid))]]},
	]
	if not built.is_empty():
		var def := rs.building(str(built.type))
		var rows := [["Type", str(def.name)], ["Niveau", "%d / %d" % [int(built.level), rs.building_max_level()]]]
		if rs.is_sales(def):
			var occupied := 0
			for line: Dictionary in built.lines:
				if not line.get("sale", {}).is_empty():
					occupied += 1
			rows.append(["Rayons occupés", "%d / %d" % [occupied, built.lines.size()]])
		else:
			rows.append(["Cycles terminés", str(int(built.get("cycles", 0)))])
			rows.append(["Production estimée", per_day_text])
		out.append({"title": "Ce bâtiment", "rows": rows})
	out.append({"title": "Services de la parcelle", "rows": services})
	out.append({"title": "Toute l’entreprise", "rows": [["Nom", str(ent.get("name", "?"))], ["Activité", rs.family_name(str(ent.get("family", "")))],
		["Parcelles", str(st.parcels_of(eid).size())], ["Bâtiments", str(total.sites)], ["Niveaux cumulés", str(total.levels)],
		["Employés affectés", str(total.staff)], ["Salaires", "%s / jour" % Money.format_short(total.wages)], ["Cycles de production terminés", str(total.cycles)]]})
	out.append({"title": "Société", "rows": [["Nom", str(st.society.get("name", ""))], ["Niveau", str(st.level())], ["Trésorerie", Money.format_short(st.cash())]]})
	return out


func _activity_label(rs: Ruleset, building: Dictionary) -> String:
	return "%s · niv. %d" % [rs.building(str(building.type)).name, int(building.level)]


## Liste du raccourci « Mes parcelles » dans le bandeau des ressources.
func _owned_parcels_list(st: GameState, rs: Ruleset, current: int) -> Array:
	var ids: Array = st.owners.keys()
	ids.sort()
	var out: Array = []
	var activities := {}
	for building: Dictionary in st.buildings:
		var pid := int(building.parcel_id)
		if not activities.has(pid):
			activities[pid] = []
		activities[pid].append(_activity_label(rs, building))
	for pid in ids:
		if not _parcels_by_id.has(pid):
			continue
		var parcel: Dictionary = _parcels_by_id[pid]
		var summary := " · ".join(activities[pid]) if activities.has(pid) else "Terrain nu"
		if st.for_sale(int(pid)):
			summary = "Aux enchères · " + summary
		var rar: String = str(parcel["rarity"])
		out.append({"id": int(pid), "name": parcel.name, "continent": parcel.continent, "family": rs.family_name(parcel.family),
			"title": ParcelAtlas.title(parcel), "region": str((_world["regions"][int(parcel["region"])] as Dictionary)["name"]),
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
	var world: Array = ["p:back", "Monde", UiIcon.Kind.GLOBE, "#ff4757"]
	var parcels: Array = ["p:parcels", "Parcelles", UiIcon.Kind.PIN, "#3d9bff"]
	if mode == 0:
		return [world, parcels, ["p:zone", "Terrain", UiIcon.Kind.HAMMER, "#4cd137"]]
	return [world, parcels, ["p:production", "Production", UiIcon.Kind.FACTORY, "#ff9f1c"], ["p:team", "Employés", UiIcon.Kind.PERSON, "#1dd1a1"],
		["p:upgrade", "Améliorer", UiIcon.Kind.PICKAXE, "#ffd32a"], ["p:stats", "Entreprise", UiIcon.Kind.CHART, "#a55eea"]]


func _parcel_mode(st: GameState, pid: int) -> int:
	if not st.owners.has(pid):
		return 0
	return 2 if not st.building_on(pid, _activity_slot).is_empty() else 1


func _update_parcel_nav(st: GameState) -> void:
	if _parcel_view == null or not is_instance_valid(_parcel_view):
		return
	var mode: int = _parcel_mode(st, _parcel_view_id)
	if mode != _parcel_nav_mode or _parcel_nav_section != _parcel_view.nav_section():
		_parcel_nav_mode = mode
		_parcel_nav_section = _parcel_view.nav_section()
		_hud.set_nav(_parcel_nav(mode), "p:" + _parcel_nav_section)


## Ouvre la vue détaillée de n'importe quelle parcelle (possédée : interactive ; libre : consultation + acquisition).
func _selected_building_id() -> int:
	return int(_state().building_on(_parcel_view_id, _activity_slot).get("id", 0))


func _replace_activity(pid: int, slot: int, kind: String) -> void:
	if _demolitions_pending.has([pid, slot, false]) or _state().building_on(pid, slot).is_empty():
		return
	_close_all_screens()
	_open_parcel_view(pid, slot)
	if is_instance_valid(_parcel_view) and _parcel_view._can_demolish():
		DemolitionOrder.new().open(self, pid, slot, false, kind)


func _open_parcel_view(pid: int, slot: int = -1) -> void:
	var st: GameState = _state()
	if not _parcels_by_id.has(pid):
		return
	var restore := _return_to_properties if _parcel_view_id == pid else {}
	_close_parcel_view()
	_return_to_properties = restore
	_parcel_view_id = pid
	_activity_slot = slot if slot >= 0 else int(st.building_on(pid).get("slot", 0))
	_parcel_view = ParcelView.new()
	_parcel_view.band = func() -> Vector2: return Vector2(_hud.status_bottom(), _hud.nav_top())
	if slot >= 0:
		_parcel_view.section = "build" if st.building_on(pid, slot).is_empty() else "building_card"
	add_child(_parcel_view)
	move_child(_parcel_view, _hud.get_index())   # sous le HUD : barre du haut et menu restent visibles
	_parcel_view.activity_selected.connect(func(next_slot: int) -> void:
		_activity_slot = next_slot
		_parcel_view.refresh(_parcel_view_info(_state(), pid, next_slot))
		_update_parcel_nav(_state()))
	_parcel_view.neighbour_pressed.connect(_step_parcel)
	_parcel_view.continent_pressed.connect(_leave_parcel)
	_parcel_view.build_pressed.connect(func(bid: String) -> void:
		WorkOrder.new().open(self, {"action":"BuildBuilding", "parcel_id":pid, "slot":_activity_slot, "building_id":bid}))
	_parcel_view.solar_market.connect(_energy_link)
	_parcel_view.upgrade_pressed.connect(func() -> void: _confirm_parcel_work(pid, "UpgradeBuilding"))
	_parcel_view.demolish_pressed.connect(func(slot_index: int, service: bool) -> void:
		if not is_instance_valid(_info_panel) and not _demolitions_pending.has([pid, slot_index, service]):
			DemolitionOrder.new().open(self, pid, slot_index, service))
	_parcel_view.parcel_upgrade_pressed.connect(func() -> void: _confirm_parcel_work(pid, "UpgradeParcel"))
	_parcel_view.assign_pressed.connect(func(eid: int, line: int) -> void:
		var b: Dictionary = _state().building_on(_parcel_view_id, _activity_slot)
		_send("AssignEmployee", {"employee_id": eid, "building_id": int(b.get("id", 0)), "line": line}, "Employé affecté !"))
	_parcel_view.unassign_pressed.connect(func(eid: int) -> void: _send("AssignEmployee", {"employee_id": eid, "building_id": 0}, "Employé libéré"))
	_parcel_view.hq_build_pressed.connect(func(pad: int, kind: String) -> void: _confirm_parcel_work(pid, "UpgradeHq", kind, pad))
	_parcel_view.hq_upgrade_pressed.connect(func(kind: String) -> void: _confirm_parcel_work(pid, "UpgradeHq", kind, _parcel_view.hq_slot))
	_parcel_view.inventory_requested.connect(func(product: String) -> void: _open_inventory(int(_state().owners.get(pid, -1)), product))
	_wire_sale(_parcel_view)
	_parcel_view.return_pressed.connect(_return_from_shelf)
	_parcel_view.boost_requested.connect(_open_boost)
	_parcel_view.remove_order_pressed.connect(func(line: int, index: int) -> void:
		_send("RemoveOrder", {"parcel_id": _parcel_view_id, "building_id": _selected_building_id(), "line": line, "index": index}, "Production arrêtée"))
	_parcel_view.purchase_requested.connect(_confirm_parcel_purchase)
	_parcel_view.action_pressed.connect(func(kind: String) -> void: _on_action_pressed(kind, _parcel_view_id))
	_parcel_view.section_changed.connect(func() -> void: _update_parcel_nav(_state()))
	_parcel_view.market_pressed.connect(func(tab: String) -> void:
		_parcel_view.set_section("")
		_open_market()
		_market_panel.set_tab(tab))
	_hud.set_parcel_mode(true)
	_parcel_nav_mode = _parcel_mode(st, pid)
	_parcel_view.refresh(_parcel_view_info(st, pid, _activity_slot))
	_parcel_nav_section = _parcel_view.nav_section()
	_hud.set_nav(_parcel_nav(_parcel_nav_mode), "p:" + _parcel_nav_section)
	_parcel_view.resized.connect(_sync_parcel_chrome)
	_sync_parcel_chrome()
	_refresh_tutorial(st)


## Flèches du titre : parcelle suivante ou précédente du joueur, en boucle.
func _step_parcel(direction: int) -> void:
	var mine := _state().owners.keys()
	mine.sort()
	_fade(_open_parcel_view.bind(mine[posmod(mine.find(_parcel_view_id) + direction, mine.size())]))


func _confirm_parcel_work(pid: int, type: String, kind := "", pad := -1) -> void:
	var st := _state()
	var plot := st.plot_state(pid)
	var rs: Ruleset = DataRegistry.ruleset
	var view := _parcel_view
	var slot := _activity_slot
	var args := {"parcel_id": pid, "epoch": int(plot.get("epoch", 0))}
	if type == "UpgradeBuilding":
		WorkOrder.new().open(self, {"action":type, "parcel_id":pid, "building_id":_selected_building_id()})
		return
	if type == "UpgradeHq":
		WorkOrder.new().open(self, {"action":type, "parcel_id":pid, "enterprise_id":st.company_id(), "kind":kind, "slot":pad})
		return
	args.target = int(plot.level) + 1
	if type != "UpgradeParcel" or int(args.target) > int(GameState.Land.rules.max_level):
		return
	args.cost = GameState.Land.cost(args.target)
	var minutes := rs.work_minutes("plot", args.target)
	_open_form("Améliorer la parcelle", "Du niveau %d au niveau %d" % [int(args.target) - 1, args.target], func(dialog: NightDialog) -> void:
		var facts := _form_facts(dialog)
		facts.add("Prix", Money.amount(int(args.cost), true), UiNight.GOLD_LIGHT, NightKit.DUCAT)
		facts.add("Durée", GameTime.duration(minutes * GameTime.MINUTE_MS))
		facts.add("Il te restera", Money.amount(st.cash() - int(args.cost), true), UiNight.TEXT, NightKit.DUCAT)
		_form_actions(dialog, "Améliorer", func() -> void:
			_close_info()
			if not is_instance_valid(view) or view != _parcel_view or _parcel_view_id != pid or _activity_slot != slot:
				return
			Authority.send(GameCommand.make(type, args), func(result: CommandResult) -> void:
				_hud.toast("Chantier lancé" if result.accepted else _reason_text(result.reason_code))
				if result.accepted and is_instance_valid(view) and view == _parcel_view:
					view.refresh(_parcel_view_info(_state(), pid, _activity_slot)))))


## Quitte la vue détaillée. `to_map` : la carte montre le continent de la parcelle, centrée sur les terrains du joueur,
## ou sur la fiche d'une parcelle qui n'est pas à lui. La liste « Mes parcelles » se rouvre si elle avait servi.
func _close_parcel_view(to_map: bool = false) -> void:
	if is_instance_valid(_info_panel) and _info_panel.has_meta("demolition_order"):
		_close_info()
	var property_context := _return_to_properties
	_return_to_properties = {}
	var pid: int = _parcel_view_id
	if _parcel_view != null and is_instance_valid(_parcel_view):
		_parcel_view.queue_free()
		_hud.set_parcel_mode(false)
		_hud.set_nav(Hud.NAV)
	_parcel_view = null
	_sync_parcel_chrome()
	_parcel_view_id = -1
	_return_stack.clear()
	_refresh_tutorial(_state())
	if not to_map or not _parcels_by_id.has(pid):
		return
	if _state().owners.has(pid):
		_update_map_plots(_state())
		_map.show_continent(str(_parcels_by_id[pid].continent))
	else:
		_map.focus_parcel_by_id(pid)
	if not property_context.is_empty():
		_open_properties(property_context)


func _sync_parcel_chrome() -> void:
	_refresh_reminder()


# --- Employés ---------------------------------------------------------------------------------

## Coût d'amélioration affiché : réduit par le manager de l'entreprise (même règle que l'autorité).
func _upgrade_cost(rs: Ruleset, st: GameState, built: Dictionary, to_level: int) -> int:
	return WorkMaterials.upgrade_cost(rs, st, built, to_level)


func _employee_card(rs: Ruleset, st: GameState, e: Dictionary) -> Dictionary:
	var spec: String = str(e["spec"])
	var skills: Dictionary = e["skills"]
	var names: PackedStringArray = PackedStringArray()
	var fams: Array = EmployeeRules.FAMILIES.duplicate()
	fams.sort_custom(func(a: String, b: String) -> bool: return int(skills[a]) > int(skills[b]))
	for f in fams.slice(0, 3):
		names.append("%s %d" % [rs.family_name(str(f)), int(skills[f])])
	var context_family := ""
	var assignment: String = "Libre : à affecter à un bâtiment"
	var assigned: bool = false
	if int(e["assigned"]) != 0:
		for b in st.buildings:
			if int((b as Dictionary)["id"]) == int(e["assigned"]):
				context_family = str(rs.building(str(b.type)).family)
				assignment = "Parcelle n° %d → %s → Ligne %d" % [int(b.parcel_id), str(rs.building(str(b.type)).name), int(e.get("line", 0)) + 1]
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
		assignment = "Suspendu (salaire impayé)" + (" · " + assignment if assigned else "")
	var trn: Dictionary = e.get("training", {})
	if not trn.is_empty():
		assignment = "En formation : %s %d → %d · fin prévue %s (dans %s)" % [rs.family_name(str(trn["skill"])), int(trn["from"]), int(trn["to"]), _game_date_ms(GameTime.deadline(trn, "end")), GameTime.remaining(st, trn, "end")]
		assigned = true
	return {
		"person": e, "context_family": context_family, "training": not trn.is_empty(), "train_level": int(e.get("train_level", 1)),
		"manager_level": mlevel, "bonus_text": bonus_text,
		"id": int(e["id"]), "name": str(e["name"]), "rarity": str(e["rarity"]), "portrait": EmployeeRules.portrait_index(rs, e),
		"rarity_color": WorldMapView.RARITY_COLORS.get(str(e["rarity"]), UiTheme.GREY),
		"family": spec, "value_cents": EmployeeRules.value_cents(rs, e), "age": int(e["age"]), "spec_name": rs.family_name(spec), "spec_color": _family_color(spec),
		"skills_text": " · ".join(names), "assignment": assignment, "assigned": assigned,
		"wage_text": "%s / jour" % Money.format_short(EmployeeRules.wage_cents_per_day(rs, e)), "seller": "",
		"value_text": Money.format_short(EmployeeRules.value_cents(rs, e)),
		"price_text": Money.format_short(EmployeeRules.pool_price_cents(rs, e)),
		"affordable": st.cash() >= EmployeeRules.pool_price_cents(rs, e) and st.employees.size() < rs.max_employees(st.level()) and (mlevel == 0 or st.level() >= rs.manager_min_level()),
	}


## Date de jeu d'un instant (heures écoulées) : « An 1 · Jour 2 · 04 h ».
func _line_roster(bid: int) -> Array:
	var st := _state()
	var rs: Ruleset = DataRegistry.ruleset
	var b := st.building_by_id(bid)
	var roster := []
	if not b.is_empty():
		for e: Dictionary in st.employees:
			var card := _employee_card(rs, st, e)
			card.context_family = str(rs.building(str(b.type)).family)
			roster.append(card)
	return roster


func _project_line_team(ids: Array, li: int, recipe_idx: int, bid: int) -> Dictionary:
	var st := _state()
	var b := st.building_by_id(bid)
	if b.is_empty() or li >= b.lines.size():
		return {"error": "Bâtiment ou ligne indisponible."}
	var rs: Ruleset = DataRegistry.ruleset
	var draft := ProductionRules.draft_team(rs, st, b, li, ids)
	if draft.has("error"):
		return {"error": _reason_text(draft.error)}
	var recipe := ProductionRules.recipe_at(rs, b, recipe_idx)
	var have := {}
	if recipe.is_empty():
		return {"error":"Recette indisponible. Choisis un autre produit."}
	var prices := {}
	for product: Dictionary in recipe.inputs + recipe.outputs:
		var id := str(product.product)
		if rs.product_price_cents(id) > 0:
			prices[id] = MarketRules.price_cents(rs,st,SEED,id)
	var names := {}
	for item: Dictionary in recipe.inputs:
		have[str(item.product)] = st.stock(str(item.product))
		names[str(item.product)] = rs.product_name(item.product)
	for item: Dictionary in recipe.outputs:
		names[str(item.product)]=rs.product_name(item.product)
	var mult := ProductionRules.team_mult_permille(rs, st, b, draft.team)
	return {"unit_mh": ProductionRules.unit_milli_hours(recipe,mult), "raw":recipe, "prices":prices, "names":names, "mult":mult,
		"recipe_revision":rs.recipe_revision, "launch_team":_launch_line_team.bind(int(b.parcel_id),bid,rs.recipe_revision),
		"e_cycle_milli": ProductionRules.crew_cycle_energy(rs, st, b, recipe, draft.team), "have": have, "energy": EnergyRules.now_milli(rs, st)}


func _launch_line_team(ids: Array, expected: Array, li: int, recipe: int, count: int, request_id: String, reply: Callable, pid: int, bid: int, revision: int = 0) -> void:
	var cmd := GameCommand.make("StartProduction", {"recipe_revision":revision,"parcel_id": pid, "building_id": bid, "line": li, "recipe": recipe, "count": count, "team": ids.duplicate(), "expected_team": expected.duplicate()})
	cmd.command_id = request_id
	Authority.send(cmd, func(res: CommandResult) -> void:
		if res.accepted:
			_hud.toast("Production lancée" + _paid_energy(res))
			_ask_notices()
		if reply.is_valid():
			reply.call(res.accepted, res.detail if not res.detail.is_empty() else _reason_text(res.reason_code), res.reason_code))


func _game_date_ms(stamp: int) -> String:
	return _game_time_text(stamp / GameTime.HOUR_MS) + " %02d" % ((stamp / GameTime.MINUTE_MS) % 60)


func _game_time_text(tick: int) -> String:
	var d: Dictionary = GameTime.describe(tick)
	return "An %d · Jour %d · %02d h" % [int(d["year"]) + 1, int(d["day_of_year"]) + 1, int(d["hour"])]


## Données de la fiche « Former » : une ligne par compétence de l'employé, avec progression, effet sur le poste et fin prévue.
func _training_info(st: GameState, employee_id: int) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var e: Dictionary = st.employee(employee_id)
	if e.is_empty():
		return {}
	var skills: Array = []
	var fams: Array = EmployeeRules.FAMILIES.duplicate()
	fams.sort_custom(func(a: String, b: String) -> bool: return int((e["skills"] as Dictionary)[a]) > int((e["skills"] as Dictionary)[b]))
	for f in fams:
		var pv: Dictionary = EmployeeRules.training_preview(rs, st, e, str(f))
		var effect: String
		if EmployeeRules.is_manager(e):
			effect = "Manager : ses bonus sont suspendus pendant la formation, puis il reprend sa place."
		elif int(pv.get("building_id", 0)) == 0:
			effect = "Aucun poste occupé : la compétence gagnera simplement +1."
		else:
			effect = "Poste occupé (ligne %d) : l'employé le quitte pendant la formation ; au retour, rendement de la ligne %d %% → %d %% (équipe de la ligne)." % [int(pv["line"]) + 1, int(pv["yield_before"]) / 10, int(pv["yield_after"]) / 10]
		skills.append({"id": str(f), "name": rs.family_name(str(f)), "from": int(pv["from"]), "to": int(pv["to"]), "block": EmployeeRules.training_block(rs, e, str(f)),
			"effect": effect, "end_text": _game_date_ms(GameTime.elapsed(st) + rs.training_minutes() * GameTime.MINUTE_MS)})
	return {"employee_id": employee_id, "name": str(e["name"]), "level": int(e.get("train_level", 1)), "cost_cents": EmployeeRules.training_cost_cents(rs, e),
		"hours_text": GameTime.duration(rs.training_minutes() * GameTime.MINUTE_MS), "skills": skills}


func _employees_info(st: GameState) -> Dictionary:
	var rs: Ruleset = DataRegistry.ruleset
	var team: Array = []
	var rows := {}
	for e: Dictionary in st.employees:
		var card := _employee_card(rs, st, e)
		card.merge({"suspended": e.suspended, "place": "Libre", "town": "", "job": "", "shop": false, "post": {}, "row": {}})
		var b := st.building_by_id(int(e.assigned)) if int(e.assigned) != 0 else {}
		if not b.is_empty():
			var pid := int(b.parcel_id)
			var li := int(e.get("line", 0))
			var def := rs.building(str(b.type))
			card.shop = rs.is_sales(def)
			card.town = str(_parcels_by_id[pid].name).get_slice(" · ", 0) if _parcels_by_id.has(pid) else "Parcelle"
			card.place = "%s, %s" % [def.name, card.town]
			card.job = "%s%s" % [def.name, ", %s %d" % ["rayon" if card.shop else "ligne", li + 1] if b.lines.size() > 1 else ""]
			card.post = {"building_id": int(b.id), "line": li, "parcel": pid, "slot": int(b.slot)}
			if not rows.has(int(b.id)):
				rows[int(b.id)] = ActivityFeed.lines(rs, st, b, _sale_rate)
			for row: Dictionary in rows[int(b.id)]:
				if int(row.line) == li:
					card.row = row
		elif int(card.manager_level) > 0 and int(e.get("enterprise", 0)) != 0:
			card.place = "Entreprise %s" % str(st.enterprise(int(e.enterprise)).get("name", "?"))
			card.job = card.place
		if card.training:
			var lesson: Dictionary = e.training
			card.place = "%s %d → %d, encore %s" % [rs.family_name(str(lesson.skill)), int(lesson.from), int(lesson.to), GameTime.remaining(st, lesson, "end")]
		team.append(card)
	return {"count": st.employees.size(), "cap": rs.max_employees(st.level()), "team": team, "filters": _family_filters()}


func _open_employees() -> void:
	_open_panel("employees")

func _attach_employees() -> void:
	_emp_panel = EmployeesPanel.new(_panel.window)
	_panel.attach_employees(_emp_panel)
	_emp_panel.market_pressed.connect(func() -> void:
		_close_employees()
		_open_market()
		_market_panel.set_tab("employees"))
	_emp_panel.sell_pressed.connect(_ask_price_employee)
	_emp_panel.dismiss_pressed.connect(_ask_dismiss)
	_emp_panel.assign_pressed.connect(_on_assign_request)
	_emp_panel.line_pressed.connect(func(pid: int, slot: int, line: int) -> void: _on_parcel_asked("line", [pid, slot, line]))
	_emp_panel.unassign_pressed.connect(func(id: int) -> void:
		if EmployeeRules.is_manager(_state().employee(id)):
			_send("AssignManager", {"employee_id": id, "enterprise_id": 0}, "Manager libéré")
		else:
			_send("AssignEmployee", {"employee_id": id, "building_id": 0}, "Employé libéré"))
	_emp_panel.picker_chosen.connect(_on_picker_chosen)
	_emp_panel.train_pressed.connect(func(id: int) -> void:
		_emp_panel.show_training(_training_info(_state(), id)))
	_emp_panel.train_confirmed.connect(func(id: int, skill: String) -> void:
		Authority.send(GameCommand.make("TrainEmployee", {"employee_id": id, "skill": skill}), func(res: CommandResult) -> void:
			var panel_open: bool = is_instance_valid(_emp_panel) and _emp_panel.active and _emp_panel.is_training_open() and _emp_panel.person == id
			if res.accepted:
				if panel_open:
					_emp_panel.hide_training()
				_hud.toast("Formation lancée : fin prévue %s" % _game_date_ms(GameTime.deadline((res.events[0] as GameEvent).payload, "end")))
			else:
				_hud.toast((res.detail if not res.detail.is_empty() else _reason_text(res.reason_code)))   # la fiche reste ouverte : on explique ce qui a changé
				if panel_open:
					var fresh: Dictionary = _training_info(_state(), id)
					if fresh.is_empty():
						_emp_panel.hide_training()
					else:
						_emp_panel.show_training(fresh)))


## Licencier ne rapporte rien et ne se reprend pas : une confirmation dit où va l'employé et ce qui est perdu.
func _ask_dismiss(id: int) -> void:
	var e := _state().employee(id)
	if e.is_empty():
		return
	if _market_sale_status(_state(), e) == "Production en cours":
		_hud.toast("Production en cours. Termine ou arrête la commande pour libérer cet employé.")
		return
	_open_form("Licencier %s ?" % str(e.name), "", func(dialog: NightDialog) -> void:
		_form_text(dialog, "Départ immédiat, sans contrepartie. " + ("Les autres joueurs pourront l’engager au bureau de recrutement, avec son niveau et ses talents." if Authority.is_remote else "Tu ne pourras pas annuler."), UiNight.TEXT)
		if EmployeeRules.is_training(e):
			_form_text(dialog, "Sa formation en cours sera perdue.", UiNight.ALERT)
		dialog.add_action("Annuler", "neutral", _close_info).name = "DismissCancel"
		dialog.add_action("Licencier", "sure", func() -> void:
			_close_info()
			_send("DismissEmployee", {"employee_id": id}, "%s a quitté ta compagnie" % str(e.name))).name = "DismissConfirm")


func _close_employees() -> void:
	if is_instance_valid(_emp_panel):
		_close_panel()


func _send(type: String, payload: Dictionary, ok_text: String) -> void:
	Authority.send(GameCommand.make(type, payload), func(result: CommandResult) -> void:
		_hud.toast(ok_text + _energy_back_text(result) if result.accepted else (result.detail if not result.detail.is_empty() else _reason_text(result.reason_code))))


## Énergie qu'une annulation vient de rendre, à la suite du message.
func _energy_back_text(result: CommandResult) -> String:
	for event: GameEvent in result.events:
		if int(event.payload.get("energy_back", 0)) > 0:
			return ". Énergie rendue : %s." % OrderDialog.energy_text(int(event.payload.energy_back))
	return ""


func _on_assign_request(employee_id: int) -> void:
	var st: GameState = _state()
	var choices := _assign_choices(st, employee_id)
	if choices.is_empty():
		_hud.toast("Fonde d'abord une entreprise." if EmployeeRules.is_manager(st.employee(employee_id)) else "Construis d'abord un bâtiment.")
		return
	_emp_panel.show_picker(choices)


## Où un employé peut aller : chaque ligne de chaque bâtiment ; pour un manager, chaque entreprise.
func _assign_choices(st: GameState, employee_id: int) -> Array:
	var rs: Ruleset = DataRegistry.ruleset
	var e := st.employee(employee_id)
	var choices := []
	if e.is_empty():
		return choices
	if EmployeeRules.is_manager(e):
		for firm: Dictionary in st.enterprises:
			choices.append({"id": "m:%d:%d" % [employee_id, int(firm.id)], "title": str(firm.name), "detail": rs.family_name(str(firm.family)), "value": "", "closed": false,
				"here": int(e.get("enterprise", 0)) == int(firm.id), "product": ""})
		return choices
	for b: Dictionary in st.buildings:
		var pid := int(b.parcel_id)
		var def := rs.building(str(b.type))
		var slots := rs.staff_slots(int(b.level))
		var used := st.team_of(int(b.id)).size()
		var place := str(_parcels_by_id[pid].name).get_slice(" · ", 0) if _parcels_by_id.has(pid) else "Parcelle"
		for li in b.lines.size():
			var here: bool = int(e.assigned) == int(b.id) and int(e.get("line", 0)) == li
			var full: bool = used >= slots and int(e.assigned) != int(b.id)
			var crew := st.team_of_line(int(b.id), li).size()
			var making: Dictionary = b.lines[li].get("sale", {})
			var product := str(making.get("product", ""))
			if product.is_empty() and not (b.lines[li].queue as Array).is_empty():
				product = str(ProductionRules.order_recipe(rs, b, b.lines[li].queue[0]).outputs[0].product)
			choices.append({"id": "%d:%d:%d" % [employee_id, int(b.id), li], "title": "%s%s" % [def.name, ", %s %d" % ["rayon" if rs.is_sales(def) else "ligne", li + 1] if b.lines.size() > 1 else ""],
				"detail": "%s, n° %d, %s" % [place, pid, "tous les postes sont pris" if full else "%d sur %d postes pris" % [used, slots]],
				"value": "Personne" if crew == 0 else ActivityFeed.unit(crew, "personne", "personnes"), "closed": full, "here": here, "product": product})
	return choices


func _on_picker_chosen(choice_id: String) -> void:
	var parts: PackedStringArray = choice_id.split(":")
	if parts[0] == "m":
		_send("AssignManager", {"employee_id": int(parts[1]), "enterprise_id": int(parts[2])}, "Manager affecté")
		return
	_send("AssignEmployee", {"employee_id": int(parts[0]), "building_id": int(parts[1]), "line": int(parts[2])}, "Employé affecté")
