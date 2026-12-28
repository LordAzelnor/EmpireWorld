class_name MissionsDock
extends Control
## Accès indépendants de la carte. Le panneau ne contient que les autres missions du catalogue.
const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
signal action_pressed(id: String)

# Panneau des missions supplémentaires, sous le HUD.
var PANEL_W: float = float(UiTheme.sp(230)) if UiTheme.compact_mode() else 470.0
var TAB_W: float = float(UiTheme.fs(84, 38))
var TAB_TOP: float = float(UiTheme.sp(60)) if UiTheme.compact_mode() else 114.0

var _hud: Hud
var shortcuts := VBoxContainer.new()
var _gift: Button
var _other: Button
var _tab: Button
var _badge: Label
var _panel: PanelContainer
var _box: VBoxContainer
var _open: bool = false
var _last: String = ""


func _init(hud: Hud = null) -> void:
	_hud = hud
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var unit := UiTheme.panel_unit(UiTheme.view_size())
	_panel = PanelContainer.new()
	_panel.name = "MissionsPanel"
	var frame := UiTheme.window_frame(unit)
	frame.set_content_margin_all(maxi(1, roundi(unit)))
	_panel.add_theme_stylebox_override("panel", frame)
	_panel.visible = false
	_anchor_top_right(_panel, PANEL_W, 0.0, -12.0, TAB_TOP + TAB_W + 8.0)
	add_child(_panel)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 0)
	_panel.add_child(stack)
	stack.add_child(UiTheme.window_header("Missions", "trophy", unit, UiTheme.compact_mode(), close_panel))
	var outer := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, roundi(10 * unit))
	stack.add_child(outer)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.custom_minimum_size = Vector2(0, float(UiTheme.sp(115)) if UiTheme.compact_mode() else 470.0)   # téléphone : le panneau reste au-dessus de l'onglet Boutique
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_box)
	UiTheme.mobile_fit(_panel)   # téléphone : textes lisibles, boutons au format du doigt
	shortcuts.add_theme_constant_override("separation", 6 * D)
	add_child(shortcuts)
	_tab = _shortcut("Récompenses\nquotidiennes", preload("res://empire/ui/daily_calendar.svg"), "daily")
	_tab.set_meta("tut", "missions_tab")
	_gift = _shortcut("Employé offert", preload("res://empire/ui/employee_gift.svg"), "gift")
	_gift.set_meta("tut", "gift_shortcut")
	_other = _shortcut("Missions", UiIcon.atlas_texture(UiIcon.Kind.TROPHY), "other")
	_badge = S.label("1", 11, M.INK, M.POPPINS_SEMI)
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge.add_theme_stylebox_override("normal", S.box(M.GOLD, M.GOLD_EDGE, 8, 3))
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_badge.offset_left = -16 * D
	_tab.add_child(_badge)
	_gift.hide()
	_other.hide()
	resized.connect(_layout_shortcuts)


func _ready() -> void:
	if is_instance_valid(_hud):
		_hud.status_bar_changed.connect(_layout_shortcuts, CONNECT_DEFERRED)
	_layout_shortcuts()


func _layout_shortcuts() -> void:
	var unit := size.x / maxf(UiTheme.window_size().x, 1)
	if unit <= 0.0:
		return
	var safe := UiTheme.safe_rect(size)
	for button: Button in [_tab, _gift, _other]:
		button.text = ""
		button.tooltip_text = button.accessibility_name
		button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size = Vector2.ONE * 44 * D
	shortcuts.scale = Vector2.ONE * unit / D
	shortcuts.size.x = 44 * D
	var bottom := safe.position.y + (50 if UiTheme.narrow_layout() else 64) * unit
	if is_instance_valid(_hud):
		bottom = maxf(safe.position.y, _hud.status_bottom() - global_position.y)
	shortcuts.position = Vector2(safe.end.x - 56 * unit, bottom + 12 * unit)


func _shortcut(caption: String, icon: Texture2D, id: String) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.icon = icon
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.expand_icon = true
	btn.accessibility_name = caption.replace("\n", " ")
	btn.custom_minimum_size = Vector2(0, 49) * D
	btn.add_theme_constant_override("icon_max_width", 22 * D)
	btn.add_theme_constant_override("h_separation", 8 * D)
	btn.add_theme_font_override("font", M.POPPINS_MEDIUM)
	btn.add_theme_font_size_override("font_size", 12 * D)
	for key: String in ["normal","hover","pressed","focus"]:
		btn.add_theme_stylebox_override(key, S.box(M.RAISED if key != "normal" else M.BAR, M.GOLD_EDGE if id == "gift" or key == "focus" else M.LINE, 5, 9, 2))
	btn.add_theme_color_override("font_color", M.GOLD if id == "gift" else M.TEXT)
	btn.pressed.connect(func() -> void:
		if id == "other":
			open_panel()
		else:
			close_panel()
			action_pressed.emit(id))
	shortcuts.add_child(btn)
	return btn


func _anchor_top_right(c: Control, w: float, h: float, right_margin: float, top: float) -> void:
	c.anchor_left = 1.0
	c.anchor_right = 1.0
	c.anchor_top = 0.0
	c.anchor_bottom = 0.0
	c.offset_right = right_margin
	c.offset_left = right_margin - w
	c.offset_top = top
	c.offset_bottom = top + h
	c.grow_horizontal = Control.GROW_DIRECTION_BEGIN


func open_panel() -> void:
	_open = true
	shortcuts.hide()
	_panel.visible = true
	_panel.modulate.a = 0.0
	_panel.position.x += 40.0
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.18)
	tw.tween_property(_panel, "position:x", _panel.position.x - 40.0, 0.18)


func set_shown(v: bool) -> void:
	shortcuts.visible = v and not _open
	if not v:
		close_panel()


func close_panel() -> void:
	_open = false
	_panel.visible = false


func is_open() -> bool:
	return _open


## sections = [{title, rows: [[libellé, valeur], …], buttons: [[id, texte, couleur, désactivé?], …]}] ; pending = nombre de récompenses à récupérer.
func refresh(sections: Array, pending: int, gift_available: bool) -> void:
	_gift.visible = gift_available
	_other.visible = not sections.is_empty()
	_badge.visible = pending > 0
	_badge.text = str(pending)
	var sig: String = str(sections)
	if sig == _last:
		return
	_last = sig
	for c in _box.get_children():
		c.queue_free()
	for s in sections:
		var sd: Dictionary = s
		var p := PanelContainer.new()
		p.add_theme_stylebox_override("panel", UiTheme.a_box(Color("#263446"), UiTheme.A_BORDER, 0, UiTheme.sp(8), UiTheme.sp(9) if UiTheme.compact_mode() else 14))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_box.add_child(p)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		p.add_child(v)
		var title := UiTheme.label(str(sd.get("title", "")), UiTheme.fs(21, 14), UiTheme.GOLD, 0)
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(title)
		for r in sd.get("rows", []):
			var row := HBoxContainer.new()
			v.add_child(row)
			var l: Label = UiTheme.label(str(r[0]), UiTheme.fs(18, 12), UiTheme.TEXT_SOFT, 0)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.add_child(l)
			row.add_child(UiTheme.label(str(r[1]), UiTheme.fs(18, 12), UiTheme.TEXT, 0))
		for bt in sd.get("buttons", []):
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(0, UiTheme.fs(50, 36))
			UiTheme.style_button(btn, bt[2] if bt.size() > 2 else UiTheme.GREEN, 16)
			btn.add_theme_font_size_override("font_size", UiTheme.fs(18, 13))
			btn.text = str(bt[1])
			btn.disabled = bt.size() > 3 and bool(bt[3])
			var bid: String = str(bt[0])
			btn.pressed.connect(func() -> void: action_pressed.emit(bid))
			if bid.begins_with("claim:"):
				btn.set_meta("tut", "claim_mission")
			v.add_child(btn)
