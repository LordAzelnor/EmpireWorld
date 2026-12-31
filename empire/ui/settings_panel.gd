class_name SettingsPanel
extends InfoPanel
## Fenêtre « Paramètres » (roue dentée) : réglages et raccourcis dans Général, identité et gestion dans Compte ; « Crédits et
## licences » s'ouvre depuis Général, et Échap ou Retour y ramène.
## Le contenu vient de GameSettings.SCHEMA et des valeurs effectives ; main.gd fournit l'identité, les soldes et les actions.
## Ce panneau n'écrit rien lui-même : il émet `setting_changed(clé, valeur)`, une fois par changement de l'utilisateur,
## et `action_pressed(id)` (profile, account, switch_account, reset = remise à zéro confirmée).

const PAGES := [["general", "Général"], ["account", "Compte"]]
const Credits := preload("res://empire/ui/credits_page.gd")

## Clé du schéma → pictogramme et libellé. Une clé inconnue garde son libellé du schéma et un cadenas.
const LOOK: Dictionary = {
	"ui_scale": ["resize", ""], "reduced_motion": ["motion", ""], "show_tutorial": ["book", ""],
	"music": ["music", "Musique"], "sound": ["sound", "Effets sonores"], "notifications": ["bell", "Notifications"],
}
const SUBTITLE: Dictionary = {
	"ui_scale": {"0": "Adaptée à ton écran", "1": "Taille standard", "0.85": "Affichage compact"},
}
const DETAIL: Dictionary = {
	"reduced_motion": "Limite les effets de mouvement", "show_tutorial": "Affiche les conseils du tutoriel",
	"music": "Trois morceaux calmes", "sound": "Boutons, achats, ventes et messages",
}
const RESET_TEXT := "Recommencer une partie efface ta société et tes parcelles."

var window := NightWindow.new()
var _dialog: NightDialog            # confirmation « Nouvelle partie »
var _schema: Array = []
var _schema_key := ""
var _values: Dictionary = {}
var _actions: Array = []
var _identity: Dictionary = {}
var _cash_text := ""
var _tokens_text := ""
var server := ""                  # adresse du monde en ligne : elle sert aussi les textes légaux
var _version_text: String
var _page := "general"
var _segments: Dictionary = {}      # clé → choix
var _switches: Dictionary = {}      # clé → interrupteur
var _subtitles: Dictionary = {}     # clé → texte d'aide
var _account_rows: Dictionary = {}  # action → ligne
var _identity_box: VBoxContainer
var _reset: Button
var _credits := Credits.new(window)
var _blocked: Variant = null


func _init(server_version: String = "", server_build: String = "") -> void:
	super("", false)
	_version_text = AppVersion.label(server_version, server_build)
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(select_page)
	window.refit.connect(_build)
	window.split(true)


# --- Données fournies par main.gd ------------------------------------------------------------------------------------------

## Appelée à chaque changement : met la fenêtre à jour sur place (onglet, défilement et focus conservés).
func show_settings(schema: Array, values: Dictionary, extra_buttons: Array = []) -> void:
	var key := JSON.stringify(schema)
	_schema = schema.duplicate(true)
	_values = values.duplicate()
	_actions = extra_buttons.duplicate(true)
	if key != _schema_key:
		_schema_key = key
		_build()
	else:
		_sync_state()


## info : username, company, avatar (1 à 100, 0 = aucun), level.
func set_identity(info: Dictionary) -> void:
	_identity = info.duplicate()
	_sync_identity()


func set_wallet(cash: String, tokens: String) -> void:
	if cash == _cash_text and tokens == _tokens_text:
		return
	_cash_text = cash
	_tokens_text = tokens
	_sync_identity()


func title_text() -> String:
	return "Paramètres"


## Joueurs bloqués : [{ id, username, name, avatar }]. `null` : pas de compte en ligne.
func set_blocked(players: Variant) -> void:
	if players == _blocked:
		return
	_blocked = players
	if _page == "blocked":
		_build()
	else:
		_sync_state()


func select_page(page_id: String) -> void:
	_page = page_id if page_id in ["general", "account", "credits", "blocked"] else "general"
	_build()
	window.scroll_to_top()
	window.scroll_to_top(true)


func page() -> String:
	return _page


func confirming() -> bool:
	return is_instance_valid(_dialog)


## Retour système / Échap : referme d'abord la confirmation, puis la page des crédits. Faux s'il ne reste qu'à fermer la fenêtre.
func step_back() -> bool:
	if confirming():
		_close_confirmation()
		return true
	if _page in ["credits", "blocked"]:
		select_page("general" if _page == "credits" else "account")
		return true
	return false


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_action_pressed("ui_cancel") and window.is_visible_in_tree():
		get_viewport().set_input_as_handled()
		if not step_back():
			closed.emit()


# --- Construction ----------------------------------------------------------------------------------------------------------

func _build() -> void:
	if _schema.is_empty():
		return
	window.setup("Paramètres", "", PAGES, _page)
	window.clear()
	for known: Dictionary in [_segments, _switches, _subtitles, _account_rows]:
		known.clear()
	_identity_box = null
	_reset = null
	match _page:
		"general": _general()
		"credits": _credits.draw()
		"blocked": _blocked_page()
		_: _account()
	_sync_state()


func _general() -> void:
	var k := window.k
	for spec: Array in _schema:
		if bool(spec[4]):
			window.left.add_child(_setting(spec))
	var soon := _schema.filter(func(spec: Array) -> bool: return not bool(spec[4]))
	if not soon.is_empty():
		window.left.add_child(NightKit.gap(NightKit.px(14.0, 2.0) * k))
		var head := NightKit.heading(k, "Bientôt")
		window.left.add_child(head)
		var grid := NightKit.grid(k, 2)
		grid.name = "Future"
		window.left.add_child(grid)
		for spec: Array in soon:
			grid.add_child(_soon(spec))
	var touch := UiTheme.phone_layout()
	window.side.add_child(NightKit.heading(k, "Commandes tactiles" if touch else "Raccourcis"))
	var hints := NightKit.Facts.new(k)
	hints.name = "Hints"
	window.side.add_child(hints)
	hints.add_control("Fermer la fenêtre", _key("", "x") if touch else _key("Échap"))
	hints.add_control("Rechercher", _key("", "search"))
	hints.add_control("Zoomer", _key("Deux doigts" if touch else "Molette"))
	hints.add_control("Déplacer la carte", _key("Glisser" if touch else "Clic glissé"))
	window.side.add_child(NightKit.gap(NightKit.px(14.0, 6.0) * k))
	var more := NightKit.Rows.new(k)
	window.side.add_child(more)
	_link(more, "credits", "book", "Crédits et licences", "", select_page.bind("credits"))
	if not server.is_empty():
		for text: Array in [["cgu", "Conditions d’utilisation"], ["confidentialite", "Confidentialité"], ["cgv", "Conditions de vente"], ["mentions", "Mentions légales"]]:
			_link(more, text[0], "contract", text[1], "", func() -> void: StoreFront.open_legal(server, text[0]))
	var version := NightKit.paragraph(_version_text, NightKit.px(13.0, 12.0) * k, UiNight.PALE)
	version.name = "Version"
	window.foot.add_child(version)


## Un réglage : son nom et son aide à gauche, sa commande à droite.
func _setting(spec: Array) -> Control:
	var k := window.k
	var key := str(spec[0])
	var face := Line.new(k, not window.left.get_children().is_empty())
	face.name = "Setting_" + key
	var words := NightKit.column()
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_child(NightKit.line(str(spec[1]).replace("'", "’"), NightKit.px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI))
	var detail := NightKit.line(str(DETAIL.get(key, "")), NightKit.px(14.0, 12.0) * k, UiNight.SOFT)
	detail.name = "Detail"
	words.add_child(detail)
	_subtitles[key] = detail
	face.row.add_child(words)
	if str(spec[2]) == "bool":
		var toggle := NightKit.Toggle.new(k, str(spec[1]), func(on: bool) -> void: setting_changed.emit(key, on))
		toggle.name = "Switch_" + key
		face.row.add_child(toggle)
		_switches[key] = toggle
	else:
		var choice := NightKit.Segments.new(k, spec[3], func(value: Variant) -> void: setting_changed.emit(key, value))
		choice.name = "Choice_" + key
		face.row.add_child(choice)
		_segments[key] = choice
	return face


func _soon(spec: Array) -> Control:
	var k := window.k
	var look: Array = LOOK.get(str(spec[0]), ["lock", ""])
	var item := HBoxContainer.new()
	item.name = "Soon_" + str(spec[0])
	item.custom_minimum_size.y = NightKit.px(34.0, 26.0) * k
	item.size_flags_horizontal = SIZE_EXPAND_FILL
	item.add_theme_constant_override("separation", roundi(NightKit.px(10.0, 8.0) * k))
	var sign := UiNight.icon(look[0], NightKit.px(20.0, 17.0) * k, UiNight.PALE)
	sign.size_flags_vertical = SIZE_SHRINK_CENTER
	item.add_child(sign)
	item.add_child(NightKit.line(str(look[1]) if str(look[1]) != "" else str(spec[1]), NightKit.px(15.0, 13.0) * k, UiNight.PALE))
	if str(spec[2]) == "choice" and not (spec[3] as Array).is_empty():
		item.add_child(UiNight.label(str(spec[3][0][1]), NightKit.px(14.0, 12.0) * k, UiNight.PALE))
	return item


## Une touche ou un geste, dessiné comme une touche de clavier.
func _key(text: String, icon := "") -> Control:
	var k := window.k
	var cap := PanelContainer.new()
	cap.mouse_filter = MOUSE_FILTER_IGNORE
	cap.size_flags_vertical = SIZE_SHRINK_CENTER
	cap.custom_minimum_size = Vector2(34.0, NightKit.px(28.0, 24.0)) * k
	cap.add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE_UP, 7.0 * k, 10.0 * k))
	if icon.is_empty():
		var words := UiNight.label(text, NightKit.px(14.0, 12.0) * k, UiNight.TEXT, UiNight.MEDIUM)
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_child(words)
	else:
		var sign := UiNight.icon(icon, 15.0 * k, UiNight.TEXT)
		sign.size_flags_horizontal = SIZE_SHRINK_CENTER
		cap.add_child(sign)
	return cap


func _account() -> void:
	var k := window.k
	_identity_box = NightKit.column()
	window.left.add_child(_identity_box)
	_sync_identity()
	var rows := NightKit.Rows.new(k)
	window.left.add_child(NightKit.gap(NightKit.px(14.0, 4.0) * k))
	window.left.add_child(rows)
	_link(rows, "profile", "people", "Modifier mon profil", "Avatar, empire et déblocages")
	window.side.add_child(NightKit.heading(k, "Gestion du compte"))
	var manage := NightKit.Rows.new(k)
	window.side.add_child(manage)
	_link(manage, "account", "shield", "Compte et confidentialité", "")
	_link(manage, "blocked", "lock", "Joueurs bloqués", "", select_page.bind("blocked"))
	_link(manage, "switch_account", "logout", "Changer de compte", "")
	var alone := NightKit.paragraph("Tu joues sur cet appareil, sans compte en ligne.", NightKit.px(15.0, 13.0) * k)
	alone.name = "Alone"
	window.side.add_child(alone)
	var warning := NightKit.paragraph("Recommencer efface ta société et tes parcelles.", NightKit.px(14.0, 12.0) * k)
	warning.name = "Warning"
	window.foot.add_child(warning)
	_reset = UiNight.button("Nouvelle partie", "danger", k, _open_confirmation)
	_reset.name = "Action_reset"
	window.foot.add_child(_reset)


func _blocked_page() -> void:
	var k := window.k
	window.left.add_child(NightKit.heading(k, "Joueurs bloqués"))
	var players: Array = _blocked if _blocked is Array else []
	if players.is_empty():
		window.left.add_child(NightKit.paragraph("Aucun joueur bloqué.", NightKit.px(15.0, 13.0) * k))
	var rows := NightKit.Rows.new(k)
	window.left.add_child(rows)
	for player: Dictionary in players:
		var side := NightKit.px(44.0, 38.0) * k
		var pseudo := str(player.username)
		var face := Control.new()
		face.custom_minimum_size = Vector2(side, side)
		face.size_flags_vertical = SIZE_SHRINK_CENTER
		face.add_child(AvatarAtlas.badge(int(player.get("avatar", 0)), pseudo, side))
		var row := NightKit.Row.new(k, face, pseudo, "" if str(player.name) == pseudo else str(player.name))
		row.name = "Blocked_%d" % int(player.id)
		var undo := NightKit.small_button(k, "Débloquer", "", func() -> void: action_pressed.emit("unblock:%d" % int(player.id)))
		undo.name = "Unblock_%d" % int(player.id)
		undo.size_flags_vertical = SIZE_SHRINK_CENTER
		row.line_box.add_child(undo)
		rows.add_child(row)
	window.side.add_child(NightKit.heading(k, "Effet du blocage"))
	for text: String in ["Tu ne vois plus ses messages. Il ne peut plus t’écrire, te demander en ami ni te proposer de contrat.", "Il n’est pas prévenu. Les contrats en cours, le marché et les enchères ne changent pas."]:
		window.side.add_child(NightKit.paragraph(text, NightKit.px(15.0, 13.0) * k))


## `here` : la ligne ouvre une page de cette fenêtre ; sinon elle demande une action à main.gd, qui dit aussi si elle existe.
func _link(rows: NightKit.Rows, id: String, icon: String, caption: String, detail: String, here := Callable()) -> void:
	var k := window.k
	var row := NightKit.Row.new(k, NightKit.disc(k, icon, NightKit.px(44.0, 38.0) * k), caption, detail)
	row.name = "Row_" + id
	row.button.name = "Action_" + id
	var go := UiNight.icon("right", 18.0 * k, UiNight.PALE)
	go.size_flags_vertical = SIZE_SHRINK_CENTER
	row.line_box.add_child(go)
	rows.add_child(row)
	if here.is_valid():
		row.pressed.connect(here)
		if id == "blocked":
			_account_rows[id] = row
		return
	row.pressed.connect(func() -> void: action_pressed.emit(id))
	_account_rows[id] = row


# --- Confirmation « Nouvelle partie » ---------------------------------------------------------------------------------------

func _open_confirmation() -> void:
	if confirming():
		return
	_dialog = NightDialog.new("Nouvelle partie", "", 460.0, func(dialog: NightDialog) -> void:
		dialog.body.add_child(NightKit.paragraph(RESET_TEXT, NightKit.px(16.0, 14.0) * dialog.k, UiNight.TEXT))
		dialog.add_action("Annuler", "neutral", _close_confirmation).name = "ResetCancel"
		var sure := dialog.add_action("Tout effacer", "sure", _confirm_reset)
		sure.name = "ResetConfirm")
	_dialog.name = "ResetDialog"
	add_child(_dialog)
	_dialog.dismissed.connect(_close_confirmation)
	(_dialog.find_child("ResetCancel", true, false) as Button).grab_focus.call_deferred(true)


func _close_confirmation() -> void:
	if not confirming():
		return
	_dialog.hide()
	_dialog.queue_free()
	_dialog = null
	if is_instance_valid(_reset):
		_reset.grab_focus.call_deferred(true)


func _confirm_reset() -> void:
	_close_confirmation()
	action_pressed.emit("reset")


# --- Synchronisation de l'affichage ---------------------------------------------------------------------------------------

func _sync_state() -> void:
	for key: String in _switches:
		_switches[key].show_state(bool(_values.get(key, false)))
	for key: String in _segments:
		_segments[key].show_value(_values.get(key))
	for key: String in _subtitles:
		if SUBTITLE.has(key):
			var current := str(_values.get(key))
			_subtitles[key].text = ""
			for step: String in SUBTITLE[key]:
				if current.is_valid_float() and is_equal_approx(float(step), float(current)):
					_subtitles[key].text = SUBTITLE[key][step]
	var ids := _actions.map(func(entry: Array) -> String: return str(entry[0]))
	for id: String in _account_rows:
		_account_rows[id].visible = _blocked is Array if id == "blocked" else id == "profile" or ids.has(id)
	if is_instance_valid(_reset):
		_reset.visible = ids.has("reset")
		window.foot.get_node("Warning").visible = _reset.visible
		window.side.get_node("Alone").visible = not ids.has("account")


func _sync_identity() -> void:
	if not is_instance_valid(_identity_box):
		return
	var k := window.k
	NightWindow.clear_box(_identity_box)
	var pseudo := str(_identity.get("username", ""))
	pseudo = pseudo if pseudo != "" else "Joueur"
	var seal := NightKit.Seal.person(NightKit.px(76.0, 56.0) * k, AvatarAtlas.texture(int(_identity.get("avatar", 0))), pseudo)
	var hero := NightKit.hero(k, seal, pseudo, "Niveau %d" % int(_identity.get("level", 1)))
	hero.name = "Identity"
	_identity_box.add_child(hero)
	var facts := NightKit.Facts.new(k)
	facts.name = "Facts"
	_identity_box.add_child(facts)
	if str(_identity.get("company", "")) != "":
		var company := facts.add("Compagnie", str(_identity.company))
		company.name = "CompanyName"
		company.size_flags_horizontal = SIZE_EXPAND_FILL
		company.size_flags_stretch_ratio = 3.0
		company.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		company.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _identity.get("deletion_ms") != null:
		facts.add("Compte supprimé le", _day(float(_identity.deletion_ms)), UiNight.GOLD).name = "Deletion"
	facts.add("Ducats", _cash_text, UiNight.TEXT, NightKit.DUCAT).name = "Cash"
	facts.add("Jetons d’Empire", _tokens_text, UiNight.TEXT, NightKit.TOKEN).name = "Tokens"


static func _day(ms: float) -> String:
	var d := Time.get_date_dict_from_unix_time(int(ms / 1000.0) + int(Time.get_time_zone_from_system().bias) * 60)
	return "%02d/%02d/%d" % [d.day, d.month, d.year]


## Ligne de réglage avec son filet.
class Line extends PanelContainer:
	var row := HBoxContainer.new()

	func _init(k: float, ruled: bool) -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		custom_minimum_size.y = NightKit.px(74.0, 54.0) * k
		var face := UiNight.box(Color.TRANSPARENT, 0.0)
		if ruled:
			face.border_width_top = maxi(1, roundi(k))
			face.border_color = Color(1, 1, 1, 0.06)
		add_theme_stylebox_override("panel", face)
		row.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", roundi(NightKit.px(20.0, 12.0) * k))
		add_child(row)
