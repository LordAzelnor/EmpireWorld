class_name MissionsDock
extends Control
## Onglet « Missions » flottant sur le bord droit de l'écran : une languette qui ouvre un panneau coulissant.
## Aucun état de jeu ici : main.gd fournit les sections (même format que InfoPanel) et reçoit les actions.

signal action_pressed(id: String)

const PANEL_W: float = 470.0
const TAB_W: float = 84.0
const TAB_TOP: float = 114.0

var _tab: Button
var _badge: Label
var _panel: PanelContainer
var _box: VBoxContainer
var _open: bool = false
var _last: String = ""
var _icon: UiIcon
var _placed_top: float = -1.0
var _placed_side: float = -1.0


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", UiTheme.panel(UiTheme.NAVY, 26))
	_panel.visible = false
	_anchor_top_right(_panel, PANEL_W, 560.0, -12.0, TAB_TOP + TAB_W + 8.0)
	add_child(_panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	_panel.add_child(outer)
	var head := HBoxContainer.new()
	outer.add_child(head)
	var t: Label = UiTheme.label("Missions", 32, UiTheme.GOLD, 7)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var close := Button.new()
	close.custom_minimum_size = Vector2(52, 52)
	UiTheme.style_button(close, UiTheme.RED, 16)
	var x: UiIcon = UiIcon.make(UiIcon.Kind.CLOSE, 28)
	x.position = Vector2(12, 10)
	close.add_child(x)
	close.pressed.connect(close_panel)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.custom_minimum_size = Vector2(0, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_box)
	# petite languette carrée en haut à droite, sous la roue crantée
	_tab = Button.new()
	UiTheme.style_button(_tab, UiTheme.ORANGE, 20)
	_anchor_top_right(_tab, TAB_W, TAB_W, -16.0, TAB_TOP)
	_tab.pressed.connect(toggle)
	_tab.set_meta("tut", "missions_tab")   # cible du tutoriel
	add_child(_tab)
	_icon = UiIcon.make(UiIcon.Kind.STAR, 48)
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 18)
	_tab.add_child(_icon)
	_badge = UiTheme.label("!", 20, Color.WHITE, 4)
	_badge.position = Vector2(TAB_W - 24, -8)
	_badge.visible = false
	_tab.add_child(_badge)


## Place la languette sous la barre du haut (hauteur réelle, variable selon l'appareil et l'orientation) et à la taille d'une cible tactile.
## `top` : bas de la barre du haut, en pixels de ce contrôle.
func place(top: float) -> void:
	var side: float = maxf(UiTheme.fs(int(TAB_W), 48), UiTheme.tap())
	var y: float = top + UiTheme.sp(8)
	if is_equal_approx(y, _placed_top) and is_equal_approx(side, _placed_side):
		return
	_placed_top = y
	_placed_side = side
	var margin: float = maxf(16.0, UiTheme.sp(8))
	_anchor_top_right(_tab, side, side, -margin, y)
	var inner: int = int(side * 0.22)
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, inner)
	_badge.position = Vector2(side - _badge.size.x - 4.0, 2.0)
	_anchor_top_right(_panel, minf(PANEL_W, size.x - 2.0 * margin), 560.0, -margin, y + side + 8.0)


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


func toggle() -> void:
	if _open:
		close_panel()
	else:
		open_panel()


func open_panel() -> void:
	_open = true
	_panel.visible = true
	_panel.modulate.a = 0.0
	_panel.position.x += 40.0
	var tw: Tween = create_tween()
	tw.set_parallel(true)
	tw.tween_property(_panel, "modulate:a", 1.0, 0.18)
	tw.tween_property(_panel, "position:x", _panel.position.x - 40.0, 0.18)


func set_shown(v: bool) -> void:
	_tab.visible = v
	if not v:
		close_panel()


func close_panel() -> void:
	_open = false
	_panel.visible = false


func is_open() -> bool:
	return _open


## sections = [{title, rows: [[libellé, valeur], …], buttons: [[id, texte, couleur, désactivé?], …]}] ; pending = nombre de récompenses à récupérer.
func refresh(sections: Array, pending: int) -> void:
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
		p.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.NAVY_DARK, 20, 5, UiTheme.OUTLINE, false))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_box.add_child(p)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 6)
		p.add_child(v)
		v.add_child(UiTheme.label(str(sd.get("title", "")), 22, UiTheme.GOLD, 5))
		for r in sd.get("rows", []):
			var row := HBoxContainer.new()
			v.add_child(row)
			var l: Label = UiTheme.label(str(r[0]), 18, UiTheme.TEXT_SOFT, 3)
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(l)
			row.add_child(UiTheme.label(str(r[1]), 18, UiTheme.TEXT, 4))
		for bt in sd.get("buttons", []):
			var btn := Button.new()
			btn.custom_minimum_size = Vector2(0, 54)
			UiTheme.style_button(btn, bt[2] if bt.size() > 2 else UiTheme.GREEN, 16)
			btn.text = str(bt[1])
			btn.disabled = bt.size() > 3 and bool(bt[3])
			var bid: String = str(bt[0])
			btn.pressed.connect(func() -> void: action_pressed.emit(bid))
			if bid.begins_with("claim:"):
				btn.set_meta("tut", "claim_mission")
			v.add_child(btn)
