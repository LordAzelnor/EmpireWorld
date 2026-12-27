class_name NotificationsPanel
extends Control
## Fenêtre « Notifications » (cloche du HUD, EW-042 V2) : une seule liste, des plus récentes aux plus anciennes, regroupée par jour.
## En-tête fixe (cloche, titre, Toutes / Non lues, Tout marquer comme lu, croix) ; seule la liste défile. Pas de colonne ni de filtre
## par catégorie. Les messages privés ne figurent jamais ici : NotificationCenter.alerts() les écarte (ils restent dans Social).
## Un appui sur une ligne la marque lue (mark_read) et émet `activated(item)` : main.gd ouvre la cible (bâtiment, menu).
## Mesures de la maquette HTML : 1 px de maquette = 1 pixel réel de fenêtre (facteur D de management_style).

signal activated(item: Dictionary)
signal closed()
signal account_requested()

const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
const ICONS := "res://empire/atlas/pictogrammes/%s.svg"
## kind → [pictogramme, couleur d'accent de la maquette].
const LOOK: Dictionary = {
	"idle": ["building", Color("#ef5252")],
	"production": ["leaf", Color("#e1bf80")],
	"sale": ["market", Color("#8fd3ac")],
	"contract": ["contract", Color("#8ad3cc")],
	"works": ["building", Color("#e6ac84")],
	"training": ["training", Color("#c3aae5")],
	"finance": ["chart", Color("#d4c591")],
	"event": ["trophy", Color("#e2c481")],
}
const ROW_UNREAD := Color("#263749")
const ROW_HOVER := Color("#2c4054")
const ROW_PRESSED := Color("#35475a")
const ROW_HOVER_EDGE := Color("#536678")
const ROW_SEPARATOR := Color("#364656")
const GROUP_INK := Color("#9aaec3")
const GROUP_RULE := Color("#394858")
const SUBJECT_READ := Color("#c0ccda")
const SUBJECT_UNREAD := Color("#f0f4fb")
const BODY_INK := Color("#a5b7c9")
const AGO_INK := Color("#a3b3c5")
const CHEVRON_INK := Color("#8da2b8")
const BEAD := Color("#e5c688")
const BUTTON_FILL := Color("#202e3e")
const BUTTON_EDGE := Color("#495a6e")
const BUTTON_HOVER := Color("#35485d")
const BUTTON_HOVER_EDGE := Color("#938567")
const TAB_INK := Color("#b5c3d2")
const TAB_HOVER_INK := Color("#f3dfb2")
const BACK_FILL := Color("#2c3946")
const BACK_EDGE := Color("#786c55")

static var _textures: Dictionary = {}

var _center: NotificationCenter
var _only_unread := false
var _tier := -1
var _dim: ModalBackdrop
var _panel: PanelContainer
var _overlay: Control
var _column: VBoxContainer
var _scroll: ScrollContainer
var _feed: VBoxContainer
var _empty: Control
var _account: PanelContainer
var _account_text := ""
var _tab_all: Button
var _tab_unread: Button
var _unread_count: PanelContainer
var _unread_label: Label
var _tabs_frame: Control
var _mark: Button
var _close: Button
var _toast: PanelContainer
var _toast_label: Label
var _toast_timer: SceneTreeTimer
var _last_rect := Rect2()
var _last_unit := 0.0
var _m: Dictionary = {}


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(center: NotificationCenter) -> void:
	_center = center
	_dim = ModalBackdrop.new()
	_dim.blueprint_border = false
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.dismissed.connect(close_dialog)
	add_child(_dim)
	_panel = PanelContainer.new()
	_panel.clip_contents = true
	_dim.panel = _panel
	add_child(_panel)
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_center.changed.connect(_render)
	resized.connect(_layout)
	_layout()


func set_account_reminder(message: String) -> void:
	_account_text = message
	if _account != null and is_instance_valid(_account):
		_account.visible = not message.is_empty()
		_set_account_label()


func close_dialog() -> void:
	if is_instance_valid(_center) and _center.changed.is_connected(_render):
		_center.changed.disconnect(_render)
	closed.emit()
	queue_free()


func _exit_tree() -> void:
	if is_instance_valid(_center) and _center.changed.is_connected(_render):
		_center.changed.disconnect(_render)


func _input(event: InputEvent) -> void:
	if is_visible_in_tree() and event is InputEventKey and event.pressed and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_dialog()


func _process(_delta: float) -> void:
	if is_visible_in_tree():
		_layout()


# --- Mesures ---------------------------------------------------------------------------------------------------------------

## 0 grand écran · 1 fenêtre moyenne · 2 compact (téléphone en paysage, petite fenêtre) · 3 compact étroit (≤ 765 px).
static func tier_for(window: Vector2) -> int:
	if window.x <= 1020.0 or window.y <= 620.0:
		return 3 if window.x <= 765.0 else 2
	if window.x <= 1250.0 or window.y <= 820.0:
		return 1
	return 0


static func metrics(tier: int) -> Dictionary:
	var compact := tier >= 2
	var mid := tier == 1
	return {
		"title": 20 if tier == 3 else (22 if compact else (24 if mid else 28)),
		"tile": 30 if compact else 36, "tile_icon": 18 if compact else 22,
		"bar_x": 12 if compact else (14 if mid else 19), "bar_y": 5 if compact else (9 if mid else 12),
		"bar_gap": 7 if tier == 3 else (10 if compact or mid else 12),
		"tab_x": 9 if tier == 3 else (11 if compact else (12 if mid else 15)),
		"tab_y": 5 if compact else (6 if mid else 7), "tab_h": 38 if compact else 34,
		"tab_font": 11 if tier == 3 else 12,
		"button_h": 44 if compact else 37, "icon_only": tier == 3,
		"feed_x": 12 if compact else (14 if mid else 18), "feed_top": 0 if compact else (3 if mid else 5),
		"feed_bottom": 9 if compact else (12 if mid else 14),
		"row_x": 11 if compact else (12 if mid else 14), "row_y": 8 if compact else (10 if mid else 12),
		"row_gap": 11 if compact else 14, "row_min": 60 if compact else 0,
		"pic": 37 if compact else (40 if mid else 42), "pic_radius": 7 if compact else 9,
		"subject": 13 if compact else 14, "body": 11.5 if compact or mid else 12.0, "ago": 11 if compact else 12,
		"group_y": 7 if compact else (8 if mid else 11), "group_x": 5 if compact else 6,
		"medal": 76 if compact else 116, "medal_icon": 34 if compact else 51,
		"empty_title": 22 if compact else 26, "empty_text": 12 if compact else 13, "empty_width": 410 if compact else 405,
		"account_x": 15 if compact else 20, "account_y": 7 if compact else 9,
		"radius": 9 if compact else 12,
	}


func _layout() -> void:
	if _panel == null:
		return
	var area := UiTheme.modal_rect(size)
	if not area.has_area():
		return
	var unit := UiTheme.panel_unit(size)
	var tier := tier_for(UiTheme.layout_size())
	if tier != _tier:
		_tier = tier
		_m = metrics(tier)
		if not UiTheme.phone_layout() and tier < 2:
			_m.merge({"title":UiTheme.PC.title,"tile_icon":UiTheme.PC.icon,"tab_font":UiTheme.PC.text,"tab_h":UiTheme.PC.tab,"button_h":UiTheme.PC.button,"body":UiTheme.PC.text},true)
		_build()
	if area == _last_rect and is_equal_approx(unit, _last_unit):
		return
	_last_rect = area
	_last_unit = unit
	_panel.scale = Vector2.ONE * unit / D
	_panel.size = area.size / _panel.scale
	_panel.position = area.position
	_overlay.scale = _panel.scale
	_overlay.size = _panel.size
	_overlay.position = _panel.position


# --- Construction ----------------------------------------------------------------------------------------------------------

func _build() -> void:
	S.clear(_panel)
	S.clear(_overlay)
	_toast = null
	_panel.add_theme_stylebox_override("panel", S.box(M.BODY, M.GOLD_EDGE, _m["radius"]))
	_column = S.col(0)
	_panel.add_child(_column)
	_column.add_child(_header())
	_account = _account_banner()
	_column.add_child(_account)
	_scroll = S.scroll()
	_scroll.follow_focus = true
	_column.add_child(_scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", _m["feed_x"] * D)
	margin.add_theme_constant_override("margin_right", _m["feed_x"] * D)
	margin.add_theme_constant_override("margin_top", _m["feed_top"] * D)
	margin.add_theme_constant_override("margin_bottom", _m["feed_bottom"] * D)
	_scroll.add_child(margin)
	_feed = S.col(0)
	_feed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(_feed)
	_empty = Control.new()
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_column.add_child(_empty)
	_render()


func _header() -> Control:
	var bar := PanelContainer.new()
	var face := S.box(M.BAR, M.LINE, 0, _m["bar_x"], _m["bar_y"])
	face.set_border_width_all(0)
	face.border_width_bottom = D
	face.corner_radius_top_left = _m["radius"] * D
	face.corner_radius_top_right = _m["radius"] * D
	bar.add_theme_stylebox_override("panel", face)
	var row := S.row(_m["bar_gap"])
	bar.add_child(row)
	var tile := S.panel(Color("#303e4d"), BACK_EDGE, 7, 0, 0)
	tile.custom_minimum_size = Vector2.ONE * _m["tile"] * D
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bell := _icon("bell", _m["tile_icon"], M.GOLD)
	bell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.add_child(bell)
	row.add_child(tile)
	var heading := _text("Notifications", _m["title"], Color("#f3f5f8"), M.PLAYFAIR)
	row.add_child(heading)
	row.add_child(_spacer())
	_tabs_frame = S.panel(M.CARD, M.LINE, 7, 3, 3)
	_tabs_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_tabs_frame)
	var tabs := S.row(3)
	_tabs_frame.add_child(tabs)
	_tab_all = _tab(tabs, "Toutes", "TabAll", false)
	_tab_unread = _tab(tabs, "Non lues", "TabUnread", true)
	_tab_all.pressed.connect(_choose.bind(false))
	_tab_unread.pressed.connect(_choose.bind(true))
	row.add_child(_spacer())
	_mark = _mark_button()
	row.add_child(_mark)
	_close = UiTheme.close_button(close_dialog, D, _m["button_h"])
	_close.accessibility_name = "Fermer les notifications"
	_close.set_meta("tut", "modal_close")
	row.add_child(_close)
	return bar


func _spacer() -> Control:
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


## Onglet « Toutes » / « Non lues » : un panneau (face + compteur) recouvert d'un vrai bouton transparent.
func _tab(parent: Control, caption: String, id: String, counted: bool) -> Button:
	var face := PanelContainer.new()
	face.custom_minimum_size.y = _m["tab_h"] * D
	parent.add_child(face)
	var row := S.row(9)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(row)
	var label := _text(caption, _m["tab_font"], TAB_INK, M.POPPINS)
	label.name = "Caption"
	row.add_child(label)
	if counted:
		_unread_count = S.panel(M.GOLD, Color.TRANSPARENT, 5, 5, 1)
		_unread_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_unread_count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_unread_count.custom_minimum_size.x = 19 * D
		_unread_label = _text("0", 11, Color("#1b2a3a"), M.POPPINS_SEMI)
		_unread_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_unread_count.add_child(_unread_label)
		row.add_child(_unread_count)
	var hit := _hit(face)
	hit.name = id
	hit.accessibility_name = caption
	return hit


func _style_tabs() -> void:
	for pair: Array in [[_tab_all, not _only_unread], [_tab_unread, _only_unread]]:
		var hit: Button = pair[0]
		var on: bool = pair[1]
		var face := hit.get_parent() as PanelContainer
		var look := S.box(M.RAISED if on else Color.TRANSPARENT, Color.TRANSPARENT, 5, _m["tab_x"], _m["tab_y"])
		if on:
			look.border_color = M.GOLD
			look.border_width_bottom = 2 * D
		face.add_theme_stylebox_override("panel", look)
		(face.find_child("Caption", true, false) as Label).add_theme_color_override("font_color", M.GOLD if on else TAB_INK)


func _mark_button() -> Button:
	var b := Button.new()
	b.name = "MarkAllRead"
	b.text = "" if _m["icon_only"] else "Tout marquer comme lu"
	b.accessibility_name = "Tout marquer comme lu"
	b.tooltip_text = "Tout marquer comme lu"
	b.icon = _texture("checks")
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if not _m["icon_only"] else HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", (21 if _m["icon_only"] else 18) * D)
	b.add_theme_constant_override("h_separation", (6 if _tier >= 2 else 8) * D)
	b.add_theme_font_override("font", M.POPPINS)
	b.add_theme_font_size_override("font_size", 12 * D)
	b.custom_minimum_size = Vector2(44 * D if _m["icon_only"] else 0, _m["button_h"] * D)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_skin_button(b, 14 if not _m["icon_only"] else 0)
	for key: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color", "icon_disabled_color"]:
		b.add_theme_color_override(key, M.GOLD)
	b.pressed.connect(_mark_all)
	return b


func _glyph_button(icon_name: String, label: String) -> Button:
	var b := Button.new()
	b.icon = _texture(icon_name)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_constant_override("icon_max_width", 18 * D)
	b.accessibility_name = label
	b.tooltip_text = label
	b.custom_minimum_size = Vector2.ONE * _m["button_h"] * D
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_skin_button(b, 0)
	return b


func _skin_button(b: Button, pad_x: int) -> void:
	var states := {"normal": [BUTTON_FILL, BUTTON_EDGE], "hover": [BUTTON_HOVER, BUTTON_HOVER_EDGE], "pressed": [BUTTON_HOVER, BUTTON_HOVER_EDGE],
		"hover_pressed": [BUTTON_HOVER, BUTTON_HOVER_EDGE], "disabled": [BUTTON_FILL, BUTTON_EDGE]}
	for state: String in states:
		b.add_theme_stylebox_override(state, S.box(states[state][0], states[state][1], 6, pad_x, 0))
	b.add_theme_stylebox_override("focus", S.box(Color.TRANSPARENT, M.GOLD, 6, pad_x, 0))
	for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, Color("#e2ebf5"))
	b.add_theme_color_override("font_disabled_color", Color("#e2ebf5"))
	for key: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color"]:
		b.add_theme_color_override(key, Color("#e2ebf5"))


## Bouton transparent qui couvre tout son panneau parent (cible tactile = la ligne entière).
func _hit(face: PanelContainer) -> Button:
	var hit := Button.new()
	hit.flat = true
	hit.focus_mode = Control.FOCUS_ALL
	hit.mouse_filter = Control.MOUSE_FILTER_STOP
	var clear := StyleBoxEmpty.new()
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		hit.add_theme_stylebox_override(state, clear)
	hit.add_theme_stylebox_override("focus", S.box(Color.TRANSPARENT, M.GOLD, 5))
	face.add_child(hit)
	return hit


func _account_banner() -> PanelContainer:
	var face := PanelContainer.new()
	var look := S.box(Color("#373b40"), Color("#72664e"), 0, _m["account_x"], _m["account_y"])
	look.set_border_width_all(0)
	look.border_width_bottom = D
	face.add_theme_stylebox_override("panel", look)
	var row := S.row(10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(row)
	row.add_child(_icon("mail", 17, Color("#ecd1a3")))
	var label := _text(_account_text, 12, Color("#ecd1a3"), M.POPPINS)
	label.name = "Message"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	S.expand(label)
	row.add_child(label)
	row.add_child(_icon("right", 15, Color("#ecd1a3")))
	var hit := _hit(face)
	hit.name = "Account"
	hit.accessibility_name = "Confirmer l’adresse e-mail"
	hit.pressed.connect(func() -> void:
		close_dialog()
		account_requested.emit())
	face.visible = not _account_text.is_empty()
	return face


func _set_account_label() -> void:
	var label := _account.find_child("Message", true, false) as Label
	if label != null:
		label.text = _account_text


# --- Contenu ---------------------------------------------------------------------------------------------------------------

func _choose(only_unread: bool) -> void:
	_only_unread = only_unread
	_render()
	_scroll.scroll_vertical = 0


func _mark_all() -> void:
	if _center.alert_unread_total() == 0:
		return
	_center.mark_all_read()
	_toast_message("Toutes les notifications sont marquées comme lues.")


func _render() -> void:
	if _feed == null or not is_instance_valid(_center):
		return
	var keep := _scroll.scroll_vertical
	var alerts: Array = _center.alerts()
	var unread: int = _center.alert_unread_total()
	var blank := alerts.is_empty()
	_tabs_frame.visible = not blank
	_mark.visible = not blank
	_mark.disabled = unread == 0
	_mark.modulate.a = 0.42 if unread == 0 else 1.0
	_unread_count.visible = unread > 0
	_unread_label.text = str(unread)
	_style_tabs()
	_tab_unread.accessibility_name = "Non lues, %d" % unread if unread > 0 else "Non lues"
	S.clear(_feed)
	S.clear(_empty)
	var shown: Array = _center.alerts(_only_unread)
	_scroll.visible = not shown.is_empty()
	_empty.visible = shown.is_empty()
	if shown.is_empty():
		_build_empty(blank)
		return
	var now := Time.get_unix_time_from_system()
	var day := ""
	var first := true
	for it: Dictionary in shown:
		var label := NotificationCenter.day_label(float(it["time"]), now)
		if label != day:
			day = label
			_feed.add_child(_group(label))
			first = true
		_feed.add_child(_row(it, now, first))
		first = false
	_restore_scroll.call_deferred(keep)


func _restore_scroll(value: int) -> void:
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = value


func _group(label: String) -> Control:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", _m["group_x"] * D)
	margin.add_theme_constant_override("margin_right", _m["group_x"] * D)
	margin.add_theme_constant_override("margin_top", _m["group_y"] * D)
	margin.add_theme_constant_override("margin_bottom", _m["group_y"] * D)
	var row := S.row(15)
	margin.add_child(row)
	var caption := _text(label.to_upper(), 10, GROUP_INK, M.POPPINS_SEMI)
	caption.name = "Day"
	row.add_child(caption)
	var rule := ColorRect.new()
	rule.color = GROUP_RULE
	rule.custom_minimum_size.y = D
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rule)
	return margin


func _row_look(unread: bool, state: String, first: bool) -> StyleBoxFlat:
	var fill := ROW_UNREAD if unread else Color.TRANSPARENT
	var edge := Color.TRANSPARENT
	match state:
		"hover":
			fill = ROW_HOVER
			edge = ROW_HOVER_EDGE
		"pressed":
			fill = ROW_PRESSED
			edge = ROW_HOVER_EDGE
	var look := S.box(fill, edge, 6, _m["row_x"], _m["row_y"])
	look.set_border_width_all(D if edge.a > 0.0 else 0)
	if edge.a == 0.0 and not first:
		look.border_color = ROW_SEPARATOR
		look.border_width_top = D
	return look


func _row(it: Dictionary, now: float, first: bool) -> Control:
	var kind := str(it["kind"])
	var look: Array = LOOK.get(kind, ["bell", Color("#e2c481")])
	var accent: Color = look[1]
	var unread := not bool(it["read"])
	var target: Dictionary = it.get("target", {})
	var face := PanelContainer.new()
	face.name = "Row%d" % int(it["id"])
	face.custom_minimum_size.y = _m["row_min"] * D
	face.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	face.add_theme_stylebox_override("panel", _row_look(unread, "normal", first))
	var line := S.row(_m["row_gap"])
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.add_child(line)
	line.add_child(_bead(unread))
	line.add_child(_pic(str(look[0]), accent))
	var copy := S.col(2)
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	S.expand(copy)
	line.add_child(copy)
	var subject := _text(str(it["title"]), _m["subject"], SUBJECT_UNREAD if unread else SUBJECT_READ, M.POPPINS_SEMI if unread else M.POPPINS)
	subject.name = "Subject"
	subject.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	S.expand(subject)
	copy.add_child(subject)
	if str(it["body"]) != "":
		var detail := _text(str(it["body"]), _m["body"], BODY_INK, M.POPPINS)
		detail.name = "Detail"
		detail.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		S.expand(detail)
		copy.add_child(detail)
	var timing := _text(NotificationCenter.when_text(float(it["time"]), now), _m["ago"], AGO_INK, M.POPPINS)
	timing.name = "When"
	timing.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	timing.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(timing)
	var chevron: TextureRect = null
	if not target.is_empty():   # le chevron n'existe que pour les destinations disponibles
		chevron = _icon("right", 15, CHEVRON_INK)
		chevron.name = "Chevron"
		chevron.custom_minimum_size.x = 16 * D
		line.add_child(chevron)
	var hit := _hit(face)
	hit.name = "Open"
	hit.accessibility_name = "%s : %s, %s" % [NotificationCenter.KINDS[kind]["label"], it["title"], "non lue" if unread else "lue"]
	hit.pressed.connect(_activate.bind(it))
	var restyle := func(state: String) -> void:
		face.add_theme_stylebox_override("panel", _row_look(unread, state, first))
		if chevron != null:
			chevron.modulate = M.GOLD if state != "normal" else CHEVRON_INK
	hit.mouse_entered.connect(restyle.bind("hover"))
	hit.mouse_exited.connect(restyle.bind("normal"))
	hit.focus_entered.connect(restyle.bind("hover"))
	hit.focus_exited.connect(restyle.bind("normal"))
	hit.button_down.connect(restyle.bind("pressed"))
	hit.button_up.connect(restyle.bind("hover"))
	return face


func _activate(it: Dictionary) -> void:
	var target: Dictionary = it.get("target", {})
	_center.mark_read(int(it["id"]))
	if target.is_empty():
		return   # rien à ouvrir : la ligne est lue et la liste reste affichée
	activated.emit(it)
	close_dialog()


func _bead(unread: bool) -> Control:
	var bead := Control.new()
	bead.custom_minimum_size = Vector2.ONE * 7 * D
	bead.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if unread:
		bead.draw.connect(func() -> void:
			var c := bead.size * 0.5
			bead.draw_circle(c, 7.0 * D, Color(0.957, 0.796, 0.408, 0.12))
			bead.draw_circle(c, 5.0 * D, Color(0.957, 0.796, 0.408, 0.16))
			bead.draw_circle(c, 3.5 * D, BEAD))
		bead.clip_contents = false
	return bead


func _pic(icon_name: String, accent: Color) -> Control:
	var side: int = _m["pic"]
	var face := S.panel(Color("#1d2b38").lerp(accent, 0.09), Color("#273645").lerp(accent, 0.32), _m["pic_radius"])
	face.custom_minimum_size = Vector2.ONE * side * D
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon := _icon(icon_name, 23, accent)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.add_child(icon)
	return face


# --- États vides -----------------------------------------------------------------------------------------------------------

func _build_empty(blank: bool) -> void:
	var glow := TextureRect.new()
	var fade := Gradient.new()
	fade.colors = PackedColorArray([Color(0.165, 0.227, 0.294, 0.44), Color(0.165, 0.227, 0.294, 0.0)])
	fade.offsets = PackedFloat32Array([0.0, 0.65])
	var texture := GradientTexture2D.new()
	texture.gradient = fade
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	texture.width = 256
	texture.height = 256
	glow.texture = texture
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.visible = blank
	_empty.add_child(glow)
	var middle := CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.add_child(middle)
	var stack := S.col(11 if _m["medal"] == 116 else 6)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_child(stack)
	var medal := Medal.new()
	medal.name = "Medal"
	medal.custom_minimum_size = Vector2.ONE * _m["medal"] * D
	medal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var picture := _icon("bell" if blank else "checks", _m["medal_icon"], M.GOLD)
	picture.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	picture.grow_horizontal = Control.GROW_DIRECTION_BOTH
	picture.grow_vertical = Control.GROW_DIRECTION_BOTH
	medal.add_child(picture)
	stack.add_child(medal)
	var heading := _text("Aucune notification" if blank else "Tout est lu", _m["empty_title"], M.TEXT, M.PLAYFAIR)
	heading.name = "EmptyTitle"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(heading)
	var note := _text("Les prochaines nouvelles de ton empire apparaîtront ici." if blank else "Tu n’as plus de notification à lire.",
		_m["empty_text"], Color("#a9bacb"), M.POPPINS)
	note.name = "EmptyText"
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = minf(float(_m["empty_width"]), maxf(UiTheme.window_size().x * 0.6, 160.0)) * D
	stack.add_child(note)
	if not blank:
		var back := Button.new()
		back.name = "SeeAll"
		back.text = "Voir toutes les notifications"
		back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		back.add_theme_font_override("font", M.POPPINS)
		back.add_theme_font_size_override("font_size", 13 * D)
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var fill := BACK_FILL if state != "hover" else BUTTON_HOVER
			back.add_theme_stylebox_override(state, S.box(fill, BACK_EDGE if state != "hover" else BUTTON_HOVER_EDGE, 6, 14, 9))
		for key: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
			back.add_theme_color_override(key, M.GOLD)
		back.custom_minimum_size.y = maxf(36.0, float(_m["button_h"]) - 4.0) * D
		back.pressed.connect(func() -> void:
			_choose(false)
			_tab_all.grab_focus())
		stack.add_child(back)


## Illustration des états vides : médaille dorée (halo, losange arrondi, anneau pointillé, deux étincelles).
class Medal extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		for i in 14:
			draw_circle(c, r * (1.0 - float(i) / 14.0), Color(0.835, 0.714, 0.435, 0.014))
		var inner := r * 2.0 - 26.0 * (size.x / 116.0 if size.x > 0 else 1.0)
		var look := StyleBoxFlat.new()
		look.draw_center = false
		look.border_color = Color(0.588, 0.502, 0.361, 0.53)
		look.set_border_width_all(maxi(1, roundi(size.x / 116.0)))
		look.set_corner_radius_all(roundi(inner * 0.32))
		draw_set_transform(c, PI / 4.0, Vector2.ONE)
		draw_style_box(look, Rect2(-Vector2.ONE * inner * 0.5, Vector2.ONE * inner))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var ring := r - 3.0 * (size.x / 116.0)
		for k in 24:
			var a0 := TAU * float(k) / 24.0
			draw_arc(c, ring, a0, a0 + TAU / 48.0, 6, Color(0.788, 0.671, 0.404, 0.3), maxf(1.0, size.x / 116.0))
		var unit := size.x / 116.0
		_sparkle(Vector2(size.x - 3.0 * unit - 8.0 * unit, 10.0 * unit + 8.0 * unit), 9.0 * unit)
		_sparkle(Vector2(4.0 * unit + 6.0 * unit, size.y - 18.0 * unit - 6.0 * unit), 6.0 * unit)

	func _sparkle(at: Vector2, arm: float) -> void:
		var tip := Color("#edcf9f")
		var halo := Color(0.929, 0.812, 0.624, 0.18)
		draw_circle(at, arm * 1.2, halo)
		var points := PackedVector2Array()
		for i in 8:
			var a := TAU * float(i) / 8.0 - PI / 2.0
			points.append(at + Vector2(cos(a), sin(a)) * (arm if i % 2 == 0 else arm * 0.28))
		draw_colored_polygon(points, tip)


# --- Retour d'action -------------------------------------------------------------------------------------------------------

func _toast_message(message: String) -> void:
	if _toast == null or not is_instance_valid(_toast):
		_toast = S.panel(Color("#344c49"), Color("#68887c"), 6, 14, 9)
		_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast.name = "Feedback"
		_toast_label = _text(message, 12, Color("#e1f4ec"), M.POPPINS)
		_toast.add_child(_toast_label)
		_overlay.add_child(_toast)
	_toast_label.text = message
	_toast.show()
	_toast.reset_size()
	_place_toast.call_deferred()
	_toast_timer = get_tree().create_timer(2.2)
	var mine := _toast_timer
	mine.timeout.connect(func() -> void:
		if _toast_timer == mine and is_instance_valid(_toast):
			_toast.hide())


func _place_toast() -> void:
	if _toast != null and is_instance_valid(_toast):
		_toast.reset_size()
		_toast.position = Vector2((_overlay.size.x - _toast.size.x) * 0.5, _overlay.size.y * 0.94 - _toast.size.y)


# --- Petits composants -----------------------------------------------------------------------------------------------------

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
