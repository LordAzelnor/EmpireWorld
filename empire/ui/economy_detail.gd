extends RefCounted

const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const D := S.D
const POSITIVE := Color("#6fe1d0")
const NEGATIVE := Color("#ff9a87")

static func compact() -> bool:
	return UiTheme.window_size().y < 520

static func text(value: String, mobile: int, desktop: int, ink := M.TEXT, font := M.POPPINS) -> Label:
	var label := S.label(value, mobile if compact() else desktop, ink, font)
	# Une étiquette numérique ou de rang garde sa largeur naturelle.
	# Les colonnes de texte flexibles optent explicitement pour le rognage.
	label.tooltip_text = value
	return label

static func clipped(label: Label) -> Label:
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label

static func stretch(node: Control) -> void:
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL

static func choice(label: String, selected: bool, action: Callable) -> Button:
	var b := S.button(label, action, "tab")
	b.custom_minimum_size.y = (36 if compact() else 31) * D
	for key in ["normal","pressed","hover","hover_pressed"]:
		var style := S.box(M.CARD, Color.TRANSPARENT, 0, 4)
		style.border_width_bottom = 2 * D if selected else 0
		style.border_color = M.GOLD
		if key == "hover":
			style.bg_color = M.RAISED
		b.add_theme_stylebox_override(key, style)
	if selected:
		for state in ["font_color","font_pressed_color","font_hover_pressed_color","font_focus_color"]:
			b.add_theme_color_override(state, M.GOLD)
	return b

static func split(parent: Control) -> Dictionary:
	var cols := S.row(12 if compact() else 19)
	stretch(cols)
	parent.add_child(cols)
	var left := S.scroll()
	left.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	S.expand(left, 0.88 if compact() else 0.947)
	cols.add_child(left)
	var list := S.col(4 if compact() else 8)
	S.expand(list)
	left.add_child(list)
	var card := S.panel(Color("#253446"), Color("#40536a"), 7, 11 if compact() else 16, 7 if compact() else 15)
	S.expand(card)
	cols.add_child(card)
	var right := S.col(5 if compact() else 10)
	card.add_child(right)
	return {"scroll":left,"list":list,"right":right}

static func item(parent: Control, selected: bool, height: int, action: Callable) -> Array:
	var b := S.button("", action)
	b.custom_minimum_size.y = height * D
	b.size_flags_vertical = Control.SIZE_FILL
	for key in ["normal","hover","pressed","hover_pressed"]:
		var box := S.box(Color("#2e3e52") if selected else Color("#202e3d"), M.GOLD_EDGE if selected else Color("#3d4c61"), 7)
		box.border_width_left = D * 3 if selected else D
		b.add_theme_stylebox_override(key, box)
	parent.add_child(b)
	var row := S.row(7 if compact() else 12)
	b.add_child(row)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT,Control.PRESET_MODE_MINSIZE, (7 if compact() else 12) * D)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return [b,row]

static func stats(parent: Control, pairs: Array) -> void:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",12 * D)
	grid.add_theme_constant_override("v_separation",(1 if compact() else 10) * D)
	S.expand(grid)
	parent.add_child(grid)
	for pair: Array in pairs:
		var col := S.col(0)
		S.expand(col)
		grid.add_child(col)
		col.add_child(text(str(pair[0]),11,13,M.SOFT))
		col.add_child(clipped(text(str(pair[1]),12,14,M.TEXT,M.POPPINS_SEMI)))

static func action(parent: Control, label: String, cb: Callable, gold := false) -> Button:
	var b := S.button(label, cb, "gold" if gold else "action")
	b.custom_minimum_size.y = (36 if compact() else 39) * D
	S.expand(b,1.32 if gold else 1.0)
	parent.add_child(b)
	return b

static func rule(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = M.LINE
	line.custom_minimum_size.y = D
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)
