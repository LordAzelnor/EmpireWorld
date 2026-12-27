class_name SettingsPanel
extends InfoPanel
## Fenêtre « Paramètres » (roue dentée du HUD, EW-043) : onglets Général et Compte, soldes réels, raccourcis à droite.
## Le contenu vient de GameSettings.SCHEMA et des valeurs effectives ; main.gd fournit l'identité, les soldes et les actions
## de _settings_buttons(). Ce panneau n'écrit rien lui-même : il émet `setting_changed(clé, valeur)` (une seule fois par
## changement de l'utilisateur) et `action_pressed(id)` (profile, account, switch_account, reset = remise à zéro confirmée).
## InfoPanel n'est utilisé que pour ses signaux : les autres fenêtres génériques ne sont pas touchées.
## Mesures de la maquette HTML EW-043 : 1 px de maquette = 1 pixel réel de fenêtre (facteur D de management_style).

const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
const ICONS := "res://empire/atlas/pictogrammes/%s.svg"
const WORLD := preload("res://empire/atlas/monde.webp")

const PANEL_FILL := Color("#1e2a38")
const PANEL_EDGE := Color("#837354")
const BAR_FILL := Color("#263547")
const BAR_EDGE := Color("#405064")
const TILE_FILL := Color("#303e4d")
const TILE_EDGE := Color("#786c55")
const LINE := Color("#394a5d")
const GOLD := Color("#e4c78c")
const GOLD_DEEP := Color("#dbbf83")
const TEXT := Color("#e8eff7")
const MUTED := Color("#a3b3c5")
const PILL_FILL := Color("#1f2c3b")
const TABS_FILL := Color("#172431")
const TAB_ON := Color("#304155")
const TAB_INK := Color("#b5c3d2")
const BUTTON_FILL := Color("#202e3e")
const BUTTON_EDGE := Color("#495a6e")
const BUTTON_HOVER := Color("#35485d")
const BUTTON_HOVER_EDGE := Color("#938567")
const CHOICE_FILL := Color("#162331")
const CHOICE_INK := Color("#bfcedd")
const CHOICE_ON_A := Color("#ebd099")
const CHOICE_ON_B := Color("#d7b87d")
const CHOICE_ON_INK := Color("#1d2b37")
const SWITCH_OFF := Color("#415164")
const SWITCH_KNOB := Color("#c9d6e0")
const ROW_HOVER := Color(0.192, 0.271, 0.349, 0.33)
const ICON_INK := Color("#a7bacd")
const FUTURE_INK := Color("#9daec0")
const FUTURE_ICON := Color("#8da1b7")
const HEADING_INK := Color("#a8b8cb")
const ASIDE_FILL := Color("#233243")
const ASIDE_EDGE := Color("#415267")
const HINT_INK := Color("#d4deea")
const KBD_FILL := Color("#1a2938")
const KBD_EDGE := Color("#46596f")
const KBD_INK := Color("#d7e3ef")
const DANGER_INK := Color("#ffaf9e")
const CARD_EDGE := Color("#526275")
const COVER := Color(0.035, 0.071, 0.118, 0.74)
const DIALOG_FILL := Color("#253446")
const DIALOG_EDGE := Color("#817355")
const CONFIRM_FILL := Color("#9e4b45")
const CONFIRM_EDGE := Color("#c57f71")

## clé du schéma → [pictogramme, libellé de la maquette]. Une clé inconnue garde son libellé du schéma et un cadenas.
const LOOK: Dictionary = {
	"ui_scale": ["resize", ""], "reduced_motion": ["motion", ""], "show_tutorial": ["book", ""],
	"music": ["music", "Musique"], "sound": ["sound", "Effets sonores"], "notifications": ["bell", "Notifications"], "language": ["map", "Langue"],
}
const SUBTITLE: Dictionary = {
	"ui_scale": {"0": "Adaptée à ton écran", "1": "Taille standard", "0.85": "Affichage compact"},
}
const DETAIL: Dictionary = {
	"reduced_motion": "Limite les effets de mouvement.", "show_tutorial": "Affiche les conseils du tutoriel.",
}

static var _textures: Dictionary = {}

var shell: Control
var _layer := CanvasLayer.new()
var _dim: ModalBackdrop
var _window: PanelContainer
var _cover: Control
var _schema: Array = []
var _values: Dictionary = {}
var _actions: Array = []
var _identity: Dictionary = {}
var _cash_text := ""
var _tokens_text := ""
var _version_text: String
var _page := "general"
var _m: Dictionary = {}
var _tier_key := ""
var _last_rect := Rect2()
var _last_unit := 0.0
var _page_scroll: ScrollContainer
var _wrap: MarginContainer
var _tab_general: Button
var _tab_account: Button
var _close: Button
var _page_general: Control
var _page_account: Control
var _cash_label: Label
var _tokens_label: Label
var _choice_buttons: Dictionary = {}
var _switches: Dictionary = {}
var _subtitles: Dictionary = {}
var _account_rows: Dictionary = {}
var _identity_name: Label
var _identity_level: Label
var _identity_company: Label
var _identity_face: Control
var _confirming := false
var _focus_after := ""
var _instant := true
var _schema_key := ""


func _init(server_version: String = "", server_build: String = "") -> void:
	super("", false)
	_version_text = AppVersion.label(server_version, server_build)
	_setup()


func _setup() -> void:
	_layer.layer = 38   # comme le profil : au-dessus de la loupe (30) et du tchat (32)
	add_child(_layer)
	shell = Control.new()
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shell.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(shell)
	_dim = ModalBackdrop.new()
	_dim.blueprint_border = false
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.dismissed.connect(_dismiss)
	shell.add_child(_dim)
	_window = PanelContainer.new()
	_window.clip_contents = true
	_dim.panel = _window
	shell.add_child(_window)
	shell.resized.connect(_layout)
	_layout.call_deferred()


func _process(_delta: float) -> void:
	if shell != null and shell.is_visible_in_tree():
		_layout()


# --- Données fournies par main.gd ------------------------------------------------------------------------------------------

## Même signature qu'InfoPanel.show_settings : appelée à chaque changement, met la fenêtre à jour sur place
## (onglet actif, défilement et focus conservés).
func show_settings(schema: Array, values: Dictionary, extra_buttons: Array = []) -> void:
	var changed_schema := JSON.stringify(schema) != _schema_key
	_schema = schema.duplicate(true)
	_values = values.duplicate()
	_actions = extra_buttons.duplicate(true)
	if _window.get_child_count() == 0:
		_layout()
	elif changed_schema:
		_rebuild()   # le schéma a évolué : les lignes sont recréées
	else:
		_sync_state()


## info : username, company, avatar (1 à 100, 0 = aucun), level.
func set_identity(info: Dictionary) -> void:
	_identity = info.duplicate()
	_sync_identity()


func set_wallet(cash: String, tokens: String) -> void:
	_cash_text = cash
	_tokens_text = tokens
	_sync_wallet()


func title_text() -> String:
	return "Paramètres"


func select_page(page: String) -> void:
	_page = page if page in ["general", "account"] else "general"
	_sync_pages()
	if _page_scroll != null:
		_page_scroll.scroll_vertical = 0


func page() -> String:
	return _page


func confirming() -> bool:
	return _confirming


## Retour système / Échap : referme d'abord la confirmation. Vrai si une confirmation a été fermée.
func cancel_confirmation() -> bool:
	if not _confirming:
		return false
	_close_confirmation()
	return true


func _dismiss() -> void:
	if not cancel_confirmation():
		closed.emit()


func _input(event: InputEvent) -> void:
	if shell == null or not shell.is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_dismiss()
	elif _confirming and event.keycode == KEY_TAB:
		get_viewport().set_input_as_handled()
		var cancel := _cover.find_child("ResetCancel", true, false) as Button
		var confirm := _cover.find_child("ResetConfirm", true, false) as Button
		var owner := get_viewport().gui_get_focus_owner()
		(confirm if owner == cancel and not event.shift_pressed else cancel).grab_focus()


# --- Mesures ---------------------------------------------------------------------------------------------------------------

static func metrics(w: Vector2) -> Dictionary:
	var t5 := w.x <= 690.0
	var t4 := w.y <= 367.0 or w.x <= 790.0
	var t3 := w.x <= 1020.0 or w.y <= 620.0
	var t2 := w.x <= 1190.0
	var t1 := w.x <= 1270.0 or w.y <= 820.0
	var tier := 5 if t5 else (4 if t4 else (3 if t3 else (2 if t2 else (1 if t1 else 0))))
	var cqw := w.x / 100.0
	var cqh := w.y / 100.0
	var big := tier == 0
	var compact := tier >= 3
	var m: Dictionary = {"tier": tier, "compact": compact}
	m["radius"] = 9 if compact else 12
	m["bar_x"] = 10 if tier >= 4 else (12 if compact else (14 if t1 else 19))
	m["bar_y"] = 3 if tier >= 4 else (5 if compact else (9 if t1 else 12))
	m["bar_gap"] = 6 if compact else 13
	m["title"] = 18 if t5 else (19 if t4 else (21 if t3 else (24 if t1 else 28)))
	m["tile"] = 32 if compact else 36
	m["tile_icon"] = 19 if compact else 22
	m["tile_shown"] = not t5
	m["tab_font"] = 12 if t5 else (13 if t1 else 14)
	m["tab_x"] = 10 if t5 else (14 if compact else (15 if t1 else 22))
	m["tab_y"] = 4 if t5 else (5 if compact else (7 if t1 else 9))
	m["tab_h"] = 40 if compact else 34
	m["tabs_pad"] = 2 if compact else 3
	m["close"] = 44 if compact else 37
	m["funds_shown"] = not t4
	m["fund_font"] = 11 if compact else (12 if t2 else 13)
	m["fund_h"] = 32 if compact else 36
	m["fund_icon"] = 17 if compact else 21
	m["fund_x"] = 6 if t2 and not compact else 10
	m["fund_gap"] = 4 if compact else 7
	m["bar_funds_gap"] = 5 if t2 else 8
	var f: float = 12.0 if t4 else (13.0 if t3 else (13.0 if t2 else (14.0 if t1 else clampf(1.05 * cqw, 14.0, 18.0))))
	m["f"] = f
	m["gap"] = 12.0 if t4 else (16.0 if t3 or t2 else (20.0 if t1 else clampf(2.1 * cqw, 20.0, 42.0)))
	m["pad_x"] = 12.0 if t4 else (16.0 if t3 or t2 else (20.0 if t1 else clampf(2.0 * cqw, 20.0, 38.0)))
	m["pad_y"] = 9.0 if t4 else (12.0 if t3 else (16.0 if t2 else (20.0 if t1 else clampf(2.8 * cqh, 18.0, 36.0))))
	m["ratio"] = 1.55 if t5 else (1.62 if t3 else 1.58)
	m["row_min"] = 45.0 if t4 else (maxf(49.0, 13.0 * cqh) if t3 else (clampf(10.0 * cqh, 60.0, 84.0) if t1 else clampf(10.6 * cqh, 67.0, 122.0)))
	m["row_pad"] = 5.0 if compact else 9.0
	m["label_gap"] = 9.0 if (t1 or t3) else 13.0
	m["label_icons"] = not (t2 and not t3) and not t4
	m["row_icon"] = f * 1.25
	m["h2"] = 14.0 if compact else f * 1.16
	m["h2_gap"] = 8.0 if compact else 10.0
	m["h2_bottom"] = 3.0 if compact else 6.0
	m["small"] = 11.0 if compact else f * 0.85
	m["small_shown"] = not t5
	m["choice_pad"] = 2.0 if compact else 3.0
	m["choice_font"] = 11.0 if t5 else f * 0.9
	m["choice_x"] = 6.0 if t5 else (7.0 if t4 else (9.0 if t3 else (7.0 if t2 else (10.0 if t1 else clampf(1.05 * cqw, 10.0, 20.0)))))
	m["choice_y"] = 3.0 if t4 else (4.0 if t3 else (7.0 if t1 else 8.0))
	m["choice_h"] = 38.0 if compact else 0.0
	m["switch_scale"] = 0.92 if compact else 1.0
	m["soon_top"] = 6.0 if t4 else (8.0 if t3 else f * 1.2)
	m["soon_gap"] = 5.0 if t4 else (7.0 if t3 else (f * 0.95 if t1 else f))
	m["h3"] = f * 0.8
	m["future"] = 11.0 if t4 else (12.0 if t3 else f * 0.94)
	m["future_gx"] = 12.0 if t3 else (16.0 if t1 else 20.0)
	m["future_gy"] = 4.0 if t4 else (6.0 if t3 else f * (0.9 if t1 else 1.1))
	m["lang_shown"] = not t5
	m["aside_x"] = 10.0 if t4 else (13.0 if t3 else (16.0 if t1 else f * 1.4))
	m["aside_y"] = 9.0 if t4 else (11.0 if t3 else (16.0 if t1 else f * 1.3))
	m["hint_h"] = 32.0 if t4 else (f * 3.1 if t3 else (f * 3.65 if t1 else f * 3.85))
	m["hint_font"] = 11.0 if t5 else (11.5 if t4 else (12.0 if t2 else f * 0.94))
	m["kbd_x"] = 7.0 if compact else 10.0
	m["kbd_y"] = 3.0 if compact else 4.0
	m["kbd_font"] = m["hint_font"] if compact else f * 0.9
	m["map_min"] = 41.0 if t4 else (56.0 if t3 else 75.0)
	m["card_pad"] = 14.0 if compact else f * 1.65
	m["card_gap"] = 20.0
	m["card_margin"] = 8.0 if compact else f
	m["avatar"] = 54.0 if compact else f * 5.7
	m["name"] = 22.0 if compact else f * 2.0
	m["manage_row"] = 46.0 if compact else f * 4.7
	m["manage_font"] = 12.0 if t4 else f * 0.94
	m["danger_row"] = 40.0 if compact else f * 3.6
	m["danger_bottom"] = 12.0 if compact else f * 1.4
	m["touch"] = UiTheme.phone_layout()
	m["margin_x"] = 8.0 if t4 else 14.0
	m["margin_y"] = 5.0 if t4 else 9.0
	if w.y < 346.0:
		# Conserver la ligne de version sans réduire la hauteur des cibles tactiles.
		m["margin_y"] = 0.0
		m["pad_y"] = 4.0
		m["soon_top"] = 3.0
		m["soon_gap"] = 2.0
		m["future_gy"] = 2.0
	return m


func _layout() -> void:
	if shell == null or _window == null or not shell.size.x > 1.0:
		return
	var area := UiTheme.modal_rect(shell.size)
	if not area.has_area():
		return
	var win := UiTheme.layout_size()
	var unit := shell.size.x / maxf(win.x, 1.0)
	var m := metrics(win)
	if not UiTheme.phone_layout() and not m.compact:
		m.merge({"title":UiTheme.PC.title,"tile_icon":UiTheme.PC.icon,"tab_font":UiTheme.PC.text,"tab_h":UiTheme.PC.tab,"close":UiTheme.PC.button}, true)
	if UiTheme.phone_layout() or m["compact"]:
		var inset := Vector2(float(m["margin_x"]) * 2.0, float(m["margin_y"]) * 2.0) * unit
		area = Rect2(area.position + inset * 0.5, (area.size - inset).max(Vector2.ONE))
	var key := JSON.stringify(m) + str(UiTheme.phone_layout())
	if key != _tier_key or _window.get_child_count() == 0:
		_tier_key = key
		_m = m
		_rebuild()
	if area == _last_rect and is_equal_approx(unit, _last_unit):
		return
	_last_rect = area
	_last_unit = unit
	_window.scale = Vector2.ONE * unit / D
	_window.size = area.size / _window.scale
	_window.position = area.position
	_fit_page.call_deferred()


func _fit_page() -> void:
	if _page_scroll != null and _wrap != null and is_instance_valid(_page_scroll):
		_wrap.custom_minimum_size.y = _page_scroll.size.y


# --- Construction ----------------------------------------------------------------------------------------------------------

func _rebuild() -> void:
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	var focus_name := String(focus.name) if focus != null and _window.is_ancestor_of(focus) else _focus_after
	var scroll_at: int = _page_scroll.scroll_vertical if _page_scroll != null and is_instance_valid(_page_scroll) else 0
	var reopen := _confirming
	_schema_key = JSON.stringify(_schema)
	S.clear(_window)
	_choice_buttons.clear()
	_switches.clear()
	_subtitles.clear()
	_account_rows.clear()
	_cover = null
	_confirming = false
	_window.add_theme_stylebox_override("panel", S.box(PANEL_FILL, PANEL_EDGE, _m["radius"]))
	var column := S.col(0)
	_window.add_child(column)
	column.add_child(_header())
	_page_scroll = S.scroll()
	_page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_page_scroll)
	_wrap = MarginContainer.new()
	_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wrap.add_theme_constant_override("margin_left", roundi(_m["pad_x"] * D))
	_wrap.add_theme_constant_override("margin_right", roundi(_m["pad_x"] * D))
	_wrap.add_theme_constant_override("margin_top", roundi(_m["pad_y"] * D))
	_wrap.add_theme_constant_override("margin_bottom", roundi(_m["pad_y"] * D))
	_page_scroll.add_child(_wrap)
	# La page visible transmet sa hauteur minimale au défilement sur les petits écrans.
	_page_general = _general_page()
	_page_account = _account_page()
	_wrap.add_child(_page_general)
	_wrap.add_child(_page_account)
	_page_scroll.resized.connect(_fit_page)
	_instant = true
	_sync_state()
	_sync_identity()
	_sync_wallet()
	_sync_pages()
	_set_animated.call_deferred()
	_page_scroll.scroll_vertical = scroll_at
	_page_scroll.set_deferred("scroll_vertical", scroll_at)
	if reopen:
		_open_confirmation()
	elif focus_name != "":
		_restore_focus.call_deferred(focus_name)
	_fit_page.call_deferred()


func _set_animated() -> void:
	_instant = false


func _restore_focus(focus_name: String) -> void:
	var target := _window.find_child(focus_name, true, false) as Control
	if target != null and target.is_visible_in_tree():
		target.grab_focus()


func _header() -> Control:
	var bar := PanelContainer.new()
	var face := S.box(BAR_FILL, BAR_EDGE, 0, _m["bar_x"], _m["bar_y"])
	face.set_border_width_all(0)
	face.border_width_bottom = D
	face.corner_radius_top_left = 9 * D
	face.corner_radius_top_right = 9 * D
	bar.add_theme_stylebox_override("panel", face)
	var row := S.row(_m["bar_gap"])
	bar.add_child(row)
	var left := S.row(7 if _m["tier"] >= 2 else 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	row.add_child(left)
	if _m["tile_shown"]:
		var tile := S.panel(TILE_FILL, TILE_EDGE, 7, 0, 0)
		tile.custom_minimum_size = Vector2.ONE * _m["tile"] * D
		tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var gear := _icon("gear", _m["tile_icon"], GOLD)
		gear.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tile.add_child(gear)
		left.add_child(tile)
	var heading := _text("Paramètres", _m["title"], Color("#f3f5f8"), M.PLAYFAIR)
	left.add_child(heading)
	var tabs_frame := S.panel(TABS_FILL, LINE, 7, _m["tabs_pad"], _m["tabs_pad"])
	tabs_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(tabs_frame)
	var tabs := S.row(3)
	tabs_frame.add_child(tabs)
	_tab_general = _tab(tabs, "Général", "TabGeneral")
	_tab_account = _tab(tabs, "Compte", "TabAccount")
	_tab_general.pressed.connect(select_page.bind("general"))
	_tab_account.pressed.connect(select_page.bind("account"))
	var right := S.row(_m["bar_funds_gap"])
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(right)
	if _m["funds_shown"]:
		_cash_label = _fund(right, M.DUCAT, "Ducats", "Funds_ducats")
		_tokens_label = _fund(right, M.TOKEN, "Jetons d’Empire", "Funds_tokens")
	else:
		_cash_label = null
		_tokens_label = null
	_close = UiTheme.close_button(closed.emit, D, _m["close"])
	_close.accessibility_name = "Fermer les paramètres"
	_close.set_meta("tut", "modal_close")
	right.add_child(_close)
	return bar


func _tab(parent: Control, caption: String, id: String) -> Button:
	var face := PanelContainer.new()
	face.custom_minimum_size.y = _m["tab_h"] * D
	parent.add_child(face)
	var label := _text(caption, _m["tab_font"], TAB_INK, M.POPPINS)
	label.name = "Caption"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	face.add_child(label)
	var hit := _hit(face)
	hit.name = id
	hit.accessibility_name = caption
	return hit


func _style_tabs() -> void:
	for pair: Array in [[_tab_general, _page == "general"], [_tab_account, _page == "account"]]:
		var hit: Button = pair[0]
		var on: bool = pair[1]
		var face := hit.get_parent() as PanelContainer
		var look := S.box(TAB_ON if on else Color.TRANSPARENT, Color.TRANSPARENT, 5, _m["tab_x"], _m["tab_y"])
		if on:
			look.border_color = GOLD_DEEP
			look.border_width_bottom = 2 * D
		face.add_theme_stylebox_override("panel", look)
		(face.find_child("Caption", true, false) as Label).add_theme_color_override("font_color", GOLD if on else TAB_INK)


func _fund(parent: Control, texture: Texture2D, caption: String, id: String) -> Label:
	var pill := S.panel(PILL_FILL, LINE, 6, _m["fund_x"], 0)
	pill.custom_minimum_size.y = _m["fund_h"] * D
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.name = id
	parent.add_child(pill)
	var inner := S.row(_m["fund_gap"])
	pill.add_child(inner)
	var icon := S.picture(texture, roundi(_m["fund_icon"]))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(icon)
	var label := _text("", _m["fund_font"], TEXT, M.POPPINS_SEMI)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.set_meta("caption", caption)
	inner.add_child(label)
	return label


func _glyph_button(icon_name: String, label: String) -> Button:
	var b := Button.new()
	b.icon = _texture(icon_name)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 18 * D)
	b.accessibility_name = label
	b.tooltip_text = label
	b.custom_minimum_size = Vector2.ONE * _m["close"] * D
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_skin_button(b, 0)
	return b


func _skin_button(b: Button, pad_x: int, fill := BUTTON_FILL, edge := BUTTON_EDGE, hover := BUTTON_HOVER, hover_edge := BUTTON_HOVER_EDGE) -> void:
	var states := {"normal": [fill, edge], "hover": [hover, hover_edge], "pressed": [hover, hover_edge], "hover_pressed": [hover, hover_edge], "disabled": [fill, edge]}
	for state: String in states:
		b.add_theme_stylebox_override(state, S.box(states[state][0], states[state][1], 6, pad_x, 0))
	b.add_theme_stylebox_override("focus", S.box(Color.TRANSPARENT, GOLD, 6, pad_x, 0))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(key, Color("#e2ebf5"))
	for key: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(key, Color("#e2ebf5"))


## Bouton transparent qui couvre tout son panneau parent (la ligne entière est la cible tactile).
func _hit(face: Container) -> Button:
	var hit := Button.new()
	hit.flat = true
	hit.focus_mode = Control.FOCUS_ALL
	hit.mouse_filter = Control.MOUSE_FILTER_STOP
	var clear := StyleBoxEmpty.new()
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		hit.add_theme_stylebox_override(state, clear)
	hit.add_theme_stylebox_override("focus", S.box(Color.TRANSPARENT, GOLD, 5))
	face.add_child(hit)
	return hit


# --- Page Général ----------------------------------------------------------------------------------------------------------

func _split(left: Control, right: Control) -> HBoxContainer:
	var split := S.row(roundi(_m["gap"]))
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = _m["ratio"]
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	split.add_child(left)
	split.add_child(right)
	return split


func _general_page() -> Control:
	var left := S.col(0)
	left.add_child(_heading("monitor", "Affichage et confort"))
	for entry: Variant in _schema:
		var spec: Array = entry
		if bool(spec[4]):
			left.add_child(_setting_row(spec))
	left.add_child(_soon_block())
	var page_box := S.col(4 if _m["compact"] else 10)
	page_box.add_child(_split(left, _shortcuts()))
	var version := _text(_version_text, _m["small"], MUTED, M.POPPINS)
	version.name = "Version"
	version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	version.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_box.add_child(version)
	return page_box


func _heading(icon_name: String, caption: String) -> Control:
	var row := S.row(roundi(_m["h2_gap"]))
	row.add_theme_constant_override("separation", roundi(_m["h2_gap"] * D))
	row.add_child(_icon(icon_name, _m["h2"] * 1.26, GOLD))
	var label := _text(caption, _m["h2"], GOLD, M.POPPINS_SEMI)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var box := MarginContainer.new()
	box.add_theme_constant_override("margin_bottom", roundi(_m["h2_bottom"] * D))
	box.add_child(row)
	return box


## Ligne de réglage : libellé à gauche, commande à droite, filet fin dessous.
func _row_face(min_height: float, hover := true) -> PanelContainer:
	var face := PanelContainer.new()
	face.custom_minimum_size.y = min_height * D
	_row_look(face, false)
	face.set_meta("hover", hover)
	return face


func _row_look(face: PanelContainer, hot: bool) -> void:
	var look := S.box(ROW_HOVER if hot else Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, roundi(_m["row_pad"]))
	look.border_color = LINE
	look.border_width_bottom = D
	face.add_theme_stylebox_override("panel", look)


func _label_block(icon_name: String, caption: String, detail: String, name_key: String, ink := TEXT) -> HBoxContainer:
	var row := S.row(roundi(_m["label_gap"]))
	row.add_theme_constant_override("separation", roundi(_m["label_gap"] * D))
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _m["label_icons"] and icon_name != "":
		var icon := _icon(icon_name, _m["row_icon"], ICON_INK)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.name = "RowIcon"
		row.add_child(icon)
	var text := S.col(0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(text)
	var title := _text(caption, _m["f"], ink, M.POPPINS_MEDIUM)
	title.name = "Caption"
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(title)
	if _m["small_shown"] and detail != "":
		var small := _text(detail, _m["small"], MUTED, M.POPPINS)
		small.name = "Detail"
		small.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.add_child(small)
		if name_key != "":
			_subtitles[name_key] = small
	return row


func _setting_row(spec: Array) -> Control:
	var key := str(spec[0])
	var look: Array = LOOK.get(key, ["lock", ""])
	var face := _row_face(_m["row_min"])
	face.name = "Setting_" + key
	if str(spec[2]) == "bool":
		var inner := S.row(roundi(_m["gap"] * 0.5))
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.add_child(inner)
		inner.add_child(_label_block(look[0], str(spec[1]), str(DETAIL.get(key, "")), "", TEXT))
		var knob := Switch.new()
		knob.scale_factor = _m["switch_scale"]
		knob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(knob)
		var hit := _hit(face)
		hit.name = "Switch_" + key
		hit.accessibility_name = str(spec[1])
		hit.toggle_mode = false
		hit.pressed.connect(func() -> void: _toggle(key))
		hit.mouse_entered.connect(_row_look.bind(face, true))
		hit.mouse_exited.connect(_row_look.bind(face, false))
		_switches[key] = {"hit": hit, "knob": knob}
	else:
		var inner := S.row(roundi(_m["gap"] * 0.5))
		inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
		face.add_child(inner)
		inner.add_child(_label_block(look[0], str(spec[1]), "x", key, TEXT))
		var frame := S.panel(CHOICE_FILL, LINE, 8, roundi(_m["choice_pad"]), roundi(_m["choice_pad"]))
		frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		inner.add_child(frame)
		var group := S.row(3)
		frame.add_child(group)
		var list: Array = []
		var index := 0
		for opt: Variant in spec[3]:
			var b := Button.new()
			b.name = "Choice_%s_%d" % [key, index]
			b.text = str((opt as Array)[1])
			b.focus_mode = Control.FOCUS_ALL
			b.custom_minimum_size.y = _m["choice_h"] * D
			b.add_theme_font_override("font", M.POPPINS)
			b.add_theme_font_size_override("font_size", roundi(_m["choice_font"] * D))
			var value: Variant = (opt as Array)[0]
			b.pressed.connect(func() -> void: _choose(key, value))
			group.add_child(b)
			list.append([b, value])
			index += 1
		_choice_buttons[key] = list
	return face


func _soon_block() -> Control:
	var box := S.col(0)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var holder := MarginContainer.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.add_theme_constant_override("margin_top", roundi(_m["soon_top"] * D))
	holder.add_child(box)
	var inner := S.col(roundi(_m["soon_gap"]))
	inner.add_theme_constant_override("separation", roundi(_m["soon_gap"] * D))
	inner.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var spacer_top := Control.new()
	spacer_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var spacer_bottom := Control.new()
	spacer_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer_top)
	box.add_child(inner)
	box.add_child(spacer_bottom)
	var title := S.row(8)
	title.add_theme_constant_override("separation", 8 * D)
	title.add_child(_icon("lock", 16, HEADING_INK))
	var caption := _text("BIENTÔT", _m["h3"], HEADING_INK, M.POPPINS_SEMI)
	caption.add_theme_constant_override("outline_size", 0)
	var spacing := FontVariation.new()
	spacing.base_font = M.POPPINS_SEMI
	spacing.spacing_glyph = roundi(1.6 * D)
	caption.add_theme_font_override("font", spacing)
	title.add_child(caption)
	inner.add_child(title)
	var grid := GridContainer.new()
	grid.name = "Future"
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override("h_separation", roundi(_m["future_gx"] * D))
	grid.add_theme_constant_override("v_separation", roundi(_m["future_gy"] * D))
	inner.add_child(grid)
	for entry: Variant in _schema:
		var spec: Array = entry
		if bool(spec[4]):
			continue
		var key := str(spec[0])
		var look: Array = LOOK.get(key, ["lock", ""])
		var item := S.row(11)
		item.add_theme_constant_override("separation", roundi(_m["label_gap"] * D * 0.85))
		item.name = "Soon_" + key
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(_icon(look[0], _m["future"] * 1.25, FUTURE_ICON))
		var caption_text: String = look[1] if look[1] != "" else str(spec[1])
		var label := _text(caption_text, _m["future"], FUTURE_INK, M.POPPINS)
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item.add_child(label)
		if str(spec[2]) == "choice" and _m["lang_shown"] and not (spec[3] as Array).is_empty():
			var shown := _text(str((spec[3] as Array)[0][1]), _m["future"] * 0.86, Color("#a2b3c5"), M.POPPINS)
			shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			item.add_child(shown)
		item.modulate = Color(1, 1, 1, 0.82)
		grid.add_child(item)
	return holder


func _shortcuts() -> Control:
	var aside := _aside()
	var box: VBoxContainer = aside.get_meta("box")
	var touch: bool = _m["touch"]
	var head := MarginContainer.new()
	head.add_theme_constant_override("margin_left", roundi(_m["aside_x"] * D))
	head.add_theme_constant_override("margin_right", roundi(_m["aside_x"] * D))
	head.add_theme_constant_override("margin_top", roundi(_m["aside_y"] * D))
	var rows := S.col(0)
	head.add_child(rows)
	box.add_child(head)
	rows.add_child(_heading("touch" if touch else "keyboard", "Commandes tactiles" if touch else "Raccourcis"))
	var hints: Array = [
		["Fermer la fenêtre", "icon:x" if touch else "Échap"],
		["Rechercher", "icon:search"],
		["Zoomer", "Deux doigts" if touch else "Molette"],
		["Déplacer la carte", "Glisser" if touch else "Clic glissé"],
	]
	for i in hints.size():
		rows.add_child(_hint(str(hints[i][0]), str(hints[i][1]), i == hints.size() - 1))
	var scenery := Scenery.new()
	scenery.mode = "route"
	scenery.fade = ASIDE_FILL
	scenery.name = "Scenery"
	scenery.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scenery.custom_minimum_size.y = _m["map_min"] * D
	scenery.scale_factor = float(D)
	box.add_child(scenery)
	return aside


func _aside() -> PanelContainer:
	var aside := S.panel(ASIDE_FILL, ASIDE_EDGE, 9, 0, 0)
	aside.clip_contents = true
	var box := S.col(0)
	aside.add_child(box)
	aside.set_meta("box", box)
	return aside


func _hint(caption: String, key: String, last: bool) -> Control:
	var face := PanelContainer.new()
	face.custom_minimum_size.y = _m["hint_h"] * D
	var look := S.box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 0)
	look.border_color = LINE
	look.border_width_bottom = 0 if last else D
	face.add_theme_stylebox_override("panel", look)
	var row := S.row(10)
	row.add_theme_constant_override("separation", 10 * D)
	face.add_child(row)
	var label := _text(caption, _m["hint_font"], HINT_INK, M.POPPINS)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	var cap := PanelContainer.new()
	var kb := S.box(KBD_FILL, KBD_EDGE, 6, roundi(_m["kbd_x"]), roundi(_m["kbd_y"]))
	kb.border_width_bottom = 2 * D
	cap.add_theme_stylebox_override("panel", kb)
	cap.custom_minimum_size = Vector2(34, _m["kbd_font"] * 2.2) * D
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(cap)
	if key.begins_with("icon:"):
		var glyph := _icon(key.substr(5), 16, KBD_INK)
		glyph.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cap.add_child(glyph)
	else:
		var text := _text(key, _m["kbd_font"], KBD_INK, M.POPPINS_MEDIUM)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.add_child(text)
	return face


# --- Page Compte -----------------------------------------------------------------------------------------------------------

func _account_page() -> Control:
	var left := S.col(0)
	left.add_child(_heading("people", "Profil du joueur"))
	var card := Scenery.new()
	card.mode = "plate"
	card.name = "IdentityCard"
	card.scale_factor = float(D)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", roundi(_m["card_pad"] * D))
	margin.add_theme_constant_override("margin_right", roundi(_m["card_pad"] * D))
	margin.add_theme_constant_override("margin_top", roundi(_m["card_pad"] * D))
	margin.add_theme_constant_override("margin_bottom", roundi(_m["card_pad"] * D))
	var holder := MarginContainer.new()
	holder.add_theme_constant_override("margin_top", roundi(_m["card_margin"] * D))
	holder.add_theme_constant_override("margin_bottom", roundi(_m["card_margin"] * 0.4 * D))
	holder.add_child(card)
	left.add_child(holder)
	var inner := S.row(roundi(_m["card_gap"]))
	inner.add_theme_constant_override("separation", roundi(_m["card_gap"] * D))
	var side: float = _m["avatar"]
	var ring := S.panel(Color("#172433"), Color.TRANSPARENT, int(side), 4, 4)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_identity_face = Control.new()
	_identity_face.custom_minimum_size = Vector2.ONE * side * D
	_identity_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.add_child(_identity_face)
	inner.add_child(ring)
	var names := S.col(0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	inner.add_child(names)
	_identity_name = _text("", _m["name"], TEXT, M.PLAYFAIR)
	_identity_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_identity_name.name = "IdentityName"
	names.add_child(_identity_name)
	_identity_level = _text("", _m["f"], GOLD, M.POPPINS)
	_identity_level.name = "IdentityLevel"
	names.add_child(_identity_level)
	margin.add_child(inner)
	card.add_child(margin)
	var company := _row_face(_m["manage_row"] if _m["compact"] else _m["row_min"] * 0.9, false)
	company.name = "CompanyRow"
	var line := S.row(8)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	company.add_child(line)
	var tag := S.row(roundi(_m["label_gap"]))
	tag.add_theme_constant_override("separation", roundi(_m["label_gap"] * D))
	if _m["label_icons"]:
		tag.add_child(_icon("building", _m["row_icon"], ICON_INK))
	tag.add_child(_text("Compagnie", _m["f"], TEXT, M.POPPINS_MEDIUM))
	line.add_child(tag)
	_identity_company = _text("", _m["f"], TEXT, M.POPPINS_SEMI)
	_identity_company.name = "CompanyName"
	_identity_company.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_identity_company.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_identity_company.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(_identity_company)
	left.add_child(company)
	left.add_child(_link_row("profile", "people", "Modifier mon profil", _m["manage_row"] if _m["compact"] else _m["row_min"] * 0.9, TEXT))
	var aside := _aside()
	var box: VBoxContainer = aside.get_meta("box")
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", roundi(_m["aside_x"] * D))
	pad.add_theme_constant_override("margin_right", roundi(_m["aside_x"] * D))
	pad.add_theme_constant_override("margin_top", roundi(_m["aside_y"] * D))
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(pad)
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var manage := S.col(0)
	manage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_child(manage)
	manage.add_child(_heading("shield", "Gestion du compte"))
	manage.add_child(_link_row("account", "lock", "Compte et confidentialité", _m["manage_row"], TEXT))
	manage.add_child(_link_row("switch_account", "logout", "Changer de compte", _m["manage_row"], TEXT))
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	manage.add_child(gap)
	var danger := MarginContainer.new()
	danger.add_theme_constant_override("margin_bottom", roundi(_m["danger_bottom"] * D))
	danger.name = "Danger"
	manage.add_child(danger)
	var danger_box := S.col(0)
	danger.add_child(danger_box)
	danger_box.add_child(_link_row("reset", "reset", "Nouvelle partie", _m["danger_row"], DANGER_INK, false))
	var warning := _text("Recommencer efface ta société et tes parcelles.", _m["small"], MUTED, M.POPPINS)
	warning.name = "Warning"
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	danger_box.add_child(warning)
	return _split(left, aside)


## Ligne cliquable avec chevron : toute la ligne est la cible tactile.
func _link_row(id: String, icon_name: String, caption: String, min_height: float, ink: Color, border := true) -> Control:
	var face := _row_face(min_height)
	face.name = "Row_" + id
	if not border:
		var look := S.box(Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 0)
		face.add_theme_stylebox_override("panel", look)
	var row := S.row(8)
	row.add_theme_constant_override("separation", 10 * D)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(row)
	var label_row := S.row(9)
	label_row.add_theme_constant_override("separation", roundi((6.0 if _m["tier"] >= 4 else 9.0) * D))
	label_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label_row)
	if _m["tier"] < 4:
		label_row.add_child(_icon(icon_name, _m["manage_font"] * 1.25, ink if ink != TEXT else ICON_INK))
	var label := _text(caption, _m["manage_font"], ink, M.POPPINS_MEDIUM)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label_row.add_child(label)
	row.add_child(_icon("right", 16, MUTED))
	var hit := _hit(face)
	hit.name = "Action_" + id
	hit.accessibility_name = caption
	hit.pressed.connect(_on_action.bind(id))
	hit.mouse_entered.connect(_row_look_link.bind(face, true, border))
	hit.mouse_exited.connect(_row_look_link.bind(face, false, border))
	_account_rows[id] = face
	return face


func _row_look_link(face: PanelContainer, hot: bool, border: bool) -> void:
	if border:
		_row_look(face, hot)
	else:
		face.add_theme_stylebox_override("panel", S.box(ROW_HOVER if hot else Color.TRANSPARENT, Color.TRANSPARENT, 0, 0, 0))


func _on_action(id: String) -> void:
	if id == "reset":
		_open_confirmation()
	else:
		action_pressed.emit(id)


# --- Confirmation « Nouvelle partie » ---------------------------------------------------------------------------------------

func _open_confirmation() -> void:
	if _confirming or _window == null:
		return
	_confirming = true
	_cover = Control.new()
	_cover.name = "ResetDialog"
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = COVER
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(dim)
	_cover.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not _card_rect().has_point(event.position):
			_close_confirmation())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cover.add_child(center)
	var card := S.panel(DIALOG_FILL, DIALOG_EDGE, 10, 22, 22)
	card.name = "ResetCard"
	var width := minf(410.0, (_window.size.x / D) * 0.9)
	card.custom_minimum_size.x = width * D
	center.add_child(card)
	var col := S.col(0)
	card.add_child(col)
	col.add_child(_text("Nouvelle partie", 16.0 if _m["compact"] else 18.0, GOLD, M.POPPINS_SEMI))
	var gap := Control.new()
	gap.custom_minimum_size.y = 12 * D
	col.add_child(gap)
	var body := _text("Recommencer une partie efface ta société et tes parcelles.", 13.0, Color("#c6d3e2"), M.POPPINS)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(body)
	var gap2 := Control.new()
	gap2.custom_minimum_size.y = (14 if _m["compact"] else 20) * D
	col.add_child(gap2)
	var buttons := S.row(10)
	buttons.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(buttons)
	var cancel := _dialog_button("Annuler", "ResetCancel", false)
	cancel.pressed.connect(_close_confirmation)
	buttons.add_child(cancel)
	var confirm := _dialog_button("Effacer et recommencer", "ResetConfirm", true)
	confirm.pressed.connect(_confirm_reset)
	buttons.add_child(confirm)
	_window.add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_set_content_inert(true)
	cancel.grab_focus.call_deferred()


func _card_rect() -> Rect2:
	var card := _cover.find_child("ResetCard", true, false) as Control if _cover != null else null
	return Rect2(card.position, card.size) if card != null else Rect2()


func _dialog_button(caption: String, id: String, danger: bool) -> Button:
	var b := Button.new()
	b.name = id
	b.text = caption
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(0, (44 if _m["compact"] else 38) * D)
	b.add_theme_font_override("font", M.POPPINS)
	b.add_theme_font_size_override("font_size", 13 * D)
	if danger:
		_skin_button(b, 14, CONFIRM_FILL, CONFIRM_EDGE, CONFIRM_FILL.lightened(0.1), CONFIRM_EDGE)
	else:
		_skin_button(b, 14, Color.TRANSPARENT, Color("#506274"), Color("#344356"), Color("#506274"))
	return b


func _set_content_inert(inert: bool) -> void:
	for child: Node in _window.get_children():
		if child != _cover:
			child.process_mode = Node.PROCESS_MODE_DISABLED if inert else Node.PROCESS_MODE_INHERIT


func _close_confirmation() -> void:
	if not _confirming:
		return
	_confirming = false
	_set_content_inert(false)
	if is_instance_valid(_cover):
		_cover.queue_free()
	_cover = null
	var opener := _window.find_child("Action_reset", true, false) as Control
	if opener != null:
		opener.grab_focus.call_deferred()


func _confirm_reset() -> void:
	_close_confirmation()
	action_pressed.emit("reset")


# --- Actions de l'utilisateur ------------------------------------------------------------------------------------------------

func _toggle(key: String) -> void:
	setting_changed.emit(key, not bool(_values.get(key, false)))


func _choose(key: String, value: Variant) -> void:
	if str(_values.get(key)) == str(value):
		return
	setting_changed.emit(key, value)


# --- Synchronisation de l'affichage ---------------------------------------------------------------------------------------

func _sync_state() -> void:
	for key: String in _switches:
		var on := bool(_values.get(key, false))
		var knob: Switch = _switches[key]["knob"]
		knob.set_on(on, not _instant and not bool(_values.get("reduced_motion", false)) and knob.is_inside_tree())
		(_switches[key]["hit"] as Button).set_meta("on", on)
	for key: String in _choice_buttons:
		for pair: Array in _choice_buttons[key]:
			var b: Button = pair[0]
			var on := str(_values.get(key)) == str(pair[1])
			b.set_meta("on", on)
			_skin_choice(b, on)
		var detail: Label = _subtitles.get(key)
		if detail != null:
			var table: Dictionary = SUBTITLE.get(key, {})
			var cur := str(_values.get(key))
			detail.text = ""
			for entry_key: String in table:
				if cur.is_valid_float() and is_equal_approx(float(entry_key), float(cur)):
					detail.text = str(table[entry_key])
	_sync_actions()
	_sync_wallet()


func _skin_choice(b: Button, on: bool) -> void:
	var pad_x: int = roundi(_m["choice_x"] * D)
	var pad_y: int = roundi(_m["choice_y"] * D)
	var states := ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled"]
	for state: String in states:
		var look := StyleBoxFlat.new()
		look.set_corner_radius_all(5 * D)
		look.content_margin_left = pad_x
		look.content_margin_right = pad_x
		look.content_margin_top = pad_y
		look.content_margin_bottom = pad_y
		if on:
			look.bg_color = CHOICE_ON_A.lerp(CHOICE_ON_B, 0.5)
		elif state in ["hover", "hover_pressed", "pressed"]:
			look.bg_color = Color("#344356")
		else:
			look.bg_color = Color.TRANSPARENT
		if state == "focus":
			look.bg_color = Color.TRANSPARENT
			look.set_border_width_all(2 * D)
			look.border_color = GOLD
			look.draw_center = false
		b.add_theme_stylebox_override(state, look)
	var ink := CHOICE_ON_INK if on else CHOICE_INK
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color", "font_disabled_color"]:
		b.add_theme_color_override(key, ink)
	b.add_theme_font_override("font", M.POPPINS_SEMI if on else M.POPPINS)


func _sync_actions() -> void:
	var ids: Array = []
	for entry: Variant in _actions:
		ids.append(str((entry as Array)[0]))
	for id: String in _account_rows:
		if id == "profile":
			continue
		(_account_rows[id] as Control).visible = ids.has(id)


func _sync_identity() -> void:
	if _identity_name == null or not is_instance_valid(_identity_name):
		return
	var pseudo := str(_identity.get("username", ""))
	_identity_name.text = pseudo if pseudo != "" else "Joueur"
	_identity_name.tooltip_text = _identity_name.text
	_identity_level.text = "Niveau %d" % int(_identity.get("level", 1))
	var company := str(_identity.get("company", ""))
	_identity_company.text = company
	_identity_company.tooltip_text = company
	S.clear(_identity_face)
	var face := AvatarAtlas.badge(int(_identity.get("avatar", 0)), _identity_name.text, float(_m["avatar"]) * D)
	var ring := face.get_child(0) as Panel
	ring.add_theme_stylebox_override("panel", S.box(Color("#1a2a3a"), Color("#dfc28b"), int(_m["avatar"] * D), 0))
	(ring.get_theme_stylebox("panel") as StyleBoxFlat).set_border_width_all(2 * D)
	_identity_face.add_child(face)


func _sync_wallet() -> void:
	for pair: Array in [[_cash_label, _cash_text], [_tokens_label, _tokens_text]]:
		var label: Label = pair[0]
		if label == null or not is_instance_valid(label):
			continue
		label.text = pair[1]
		var font := label.get_theme_font("font")
		var width := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x
		var cap := (112.0 if not _m["compact"] else 84.0) * D
		label.custom_minimum_size.x = minf(ceilf(width), cap)
		label.tooltip_text = "%s · %s" % [label.get_meta("caption"), label.text]


func _sync_pages() -> void:
	if _page_general == null or not is_instance_valid(_page_general):
		return
	_page_general.visible = _page == "general"
	_page_account.visible = _page == "account"
	_style_tabs()


# --- Petits composants ----------------------------------------------------------------------------------------------------

static func _texture(icon_name: String) -> Texture2D:
	if not _textures.has(icon_name):
		_textures[icon_name] = load(ICONS % icon_name)
	return _textures[icon_name]


func _icon(icon_name: String, px: float, tint: Color) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = _texture(icon_name)
	rect.custom_minimum_size = Vector2.ONE * px * D
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.modulate = tint
	return rect


func _text(value: String, px: float, color: Color, font: Font) -> Label:
	var label := Label.new()
	label.text = value
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", roundi(px * D))
	label.add_theme_constant_override("line_spacing", 0)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Interrupteur 45 × 24 de la maquette : piste (or si activé), bouton rond, coche à gauche quand c'est activé.
class Switch extends Control:
	var scale_factor := 1.0
	var on := false
	var _t := 0.0

	func _init() -> void:
		custom_minimum_size = Vector2(45, 24) * float(SettingsPanel.D)

	func set_on(value: bool, animate: bool) -> void:
		var changed := value != on
		on = value
		var target := 1.0 if on else 0.0
		if changed and animate and is_inside_tree():
			create_tween().tween_method(_set_t, _t, target, 0.16)
		else:
			_set_t(target)

	func _set_t(value: float) -> void:
		_t = value
		queue_redraw()

	func _draw() -> void:
		var k := float(SettingsPanel.D) * scale_factor
		var w := 45.0 * k
		var h := 24.0 * k
		var origin := (size - Vector2(w, h)) * 0.5
		var track := StyleBoxFlat.new()
		track.set_corner_radius_all(int(16 * k))
		track.bg_color = SettingsPanel.SWITCH_OFF.lerp(SettingsPanel.GOLD, _t)
		track.set_border_width_all(maxi(1, int(k)))
		track.border_color = Color(0.47, 0.53, 0.6, 0.4 * (1.0 - _t))
		draw_style_box(track, Rect2(origin, Vector2(w, h)))
		var knob_x := lerpf(4.0, 24.0, _t) * k + 8.5 * k
		draw_circle(origin + Vector2(knob_x, h * 0.5), 8.5 * k, SettingsPanel.SWITCH_KNOB.lerp(Color("#263445"), _t))
		if _t > 0.02:
			var ink := Color(0.16, 0.22, 0.29, _t)
			var p := origin + Vector2(11.0 * k, h * 0.5)
			draw_polyline(PackedVector2Array([p + Vector2(-3, 0) * k, p + Vector2(-0.8, 2.4) * k, p + Vector2(3.4, -2.6) * k]), ink, 1.9 * k, true)


## Décor de la maquette, dessiné avec une texture du jeu (aucune seconde carte interactive) :
## « route » = détail de carte, trajet pointillé et repère doré (encadré de raccourcis) ; « plate » = fond de la carte d'identité.
class Scenery extends PanelContainer:
	var mode := "route"
	var fade := Color.TRANSPARENT
	var scale_factor := 3.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		resized.connect(queue_redraw)

	func _region(zoom: float, at: Vector2) -> Rect2:
		var tex_size := SettingsPanel.WORLD.get_size()
		var width := tex_size.x / zoom
		var height := minf(width * size.y / maxf(size.x, 1.0), tex_size.y)
		return Rect2((tex_size.x - width) * at.x, (tex_size.y - height) * at.y, width, height)

	func _draw() -> void:
		if size.x < 2.0 or size.y < 2.0:
			return
		if mode == "plate":
			_draw_plate()
		else:
			_draw_route()

	func _draw_plate() -> void:
		var radius := int(9 * scale_factor)
		var base := StyleBoxFlat.new()
		base.set_corner_radius_all(radius)
		base.bg_color = Color("#1d2c3c")
		base.border_color = SettingsPanel.CARD_EDGE
		base.set_border_width_all(int(scale_factor))
		draw_style_box(base, Rect2(Vector2.ZERO, size))
		var inset := Rect2(Vector2.ONE * scale_factor, size - Vector2.ONE * scale_factor * 2.0)
		draw_texture_rect_region(SettingsPanel.WORLD, inset, _region(1.7, Vector2(0.6, 0.41)), Color(1, 1, 1, 0.5))
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		var stops := [[0.0, Color(0.16, 0.23, 0.31, 1.0)], [0.12, Color(0.16, 0.23, 0.31, 1.0)], [0.43, Color(0.125, 0.19, 0.27, 0.94)], [1.0, Color(0.1, 0.165, 0.227, 0.33)]]
		for i in stops.size() - 1:
			var x0: float = inset.position.x + inset.size.x * float(stops[i][0])
			var x1: float = inset.position.x + inset.size.x * float(stops[i + 1][0])
			var quad := PackedVector2Array([Vector2(x0, inset.position.y), Vector2(x1, inset.position.y), Vector2(x1, inset.end.y), Vector2(x0, inset.end.y)])
			draw_polygon(quad, PackedColorArray([stops[i][1], stops[i + 1][1], stops[i + 1][1], stops[i][1]]))
		var frame := StyleBoxFlat.new()
		frame.set_corner_radius_all(radius)
		frame.draw_center = false
		frame.border_color = SettingsPanel.CARD_EDGE
		frame.set_border_width_all(int(scale_factor))
		draw_style_box(frame, Rect2(Vector2.ZERO, size))

	func _view(point: Vector2, k: float, origin: Vector2) -> Vector2:
		return origin + point * k

	func _draw_route() -> void:
		draw_texture_rect_region(SettingsPanel.WORLD, Rect2(Vector2.ZERO, size), _region(2.5, Vector2(0.54, 0.36)), Color(1, 1, 1, 0.62))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.137, 0.196, 0.263, 0.5))
		var step := 24.0 * scale_factor
		var grid := Color(0.8, 0.84, 0.71, 0.07)
		var x := 0.0
		while x < size.x:
			draw_line(Vector2(x, 0), Vector2(x, size.y), grid, 1.0)
			x += step
		var y := 0.0
		while y < size.y:
			draw_line(Vector2(0, y), Vector2(size.x, y), grid, 1.0)
			y += step
		var k := maxf(size.x / 360.0, size.y / 138.0)
		var origin := (size - Vector2(360, 138) * k) * 0.5
		var curve := PackedVector2Array()
		var segments: Array = [[Vector2(-9, 110), Vector2(40, 70), Vector2(88, 87)], [Vector2(88, 87), Vector2(136, 104), Vector2(178, 74)],
			[Vector2(178, 74), Vector2(225, 22), Vector2(300, 67)], [Vector2(300, 67), Vector2(375, 112), Vector2(371, 64)]]
		for seg: Array in segments:
			for i in 25:
				var t := float(i) / 24.0
				var p: Vector2 = (seg[0] as Vector2).lerp(seg[1], t).lerp((seg[1] as Vector2).lerp(seg[2], t), t)
				curve.append(_view(p, k, origin))
		var width := 1.7 * k
		var dash := 4.0 * k
		var gap := 6.0 * k
		var carried := 0.0
		var drawing := true
		var ink := Color("#ffe0a2")
		for i in curve.size() - 1:
			var a := curve[i]
			var b := curve[i + 1]
			var length := a.distance_to(b)
			var walked := 0.0
			while walked < length:
				var span := (dash if drawing else gap) - carried
				var use := minf(span, length - walked)
				if drawing:
					draw_line(a.lerp(b, walked / maxf(length, 0.001)), a.lerp(b, (walked + use) / maxf(length, 0.001)), ink, width, true)
				walked += use
				carried += use
				if carried >= (dash if drawing else gap) - 0.001:
					carried = 0.0
					drawing = not drawing
		for dot: Vector2 in [Vector2(88, 87), Vector2(286, 60)]:
			draw_circle(_view(dot, k, origin), 4.0 * k, Color("#e1c38a"))
			draw_arc(_view(dot, k, origin), 4.0 * k, 0.0, TAU, 20, Color("#ffedc3"), maxf(1.0, k * 0.8), true)
		var tip := _view(Vector2(178, 74), k, origin)
		draw_set_transform(tip, 0.0, Vector2(k, k))
		var shadow := PackedVector2Array()
		for i in 24:
			var a := TAU * float(i) / 24.0
			shadow.append(Vector2(cos(a) * 15.0, sin(a) * 5.0))
		draw_colored_polygon(shadow, Color(0.07, 0.12, 0.17, 0.73))
		var pin := PackedVector2Array()
		for i in 13:
			var t := float(i) / 12.0
			var p0 := Vector2(0, -3)
			var p1 := Vector2(-6, -12)
			var p2 := Vector2(-16, -18)
			var p3 := Vector2(-16, -29)
			pin.append(p0.bezier_interpolate(p1, p2, p3, t))
		for i in 25:
			var a := PI + PI * float(i) / 24.0
			pin.append(Vector2(0, -29) + Vector2(cos(a), sin(a)) * 16.0)
		for i in 13:
			var t := float(i) / 12.0
			pin.append(Vector2(16, -29).bezier_interpolate(Vector2(16, -18), Vector2(6, -12), Vector2(0, -3), t))
		draw_colored_polygon(pin, Color("#e5c688"))
		draw_polyline(pin, Color("#ffdf94"), 1.0, true)
		draw_circle(Vector2(0, -29), 6.0, Color("#213141"))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# fondu du haut : le décor sort du fond de l'encadré (masque « transparent → opaque à 40 % »)
		var cut := size.y * 0.4
		draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(size.x, 0), Vector2(size.x, cut), Vector2(0, cut)]),
			PackedColorArray([fade, fade, Color(fade, 0.0), Color(fade, 0.0)]))
