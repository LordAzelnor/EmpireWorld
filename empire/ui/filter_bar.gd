class_name FilterBar
extends RefCounted
## Barre de filtre par catégorie (famille d'activité) : « TOUTES » + une puce par famille.
## entries : [{id, name, color}] ; current : id sélectionné ("" = toutes) ; on_pick : Callable(id).


static func build(entries: Array, current: String, on_pick: Callable) -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", UiTheme.fs(8, 5))
	flow.add_theme_constant_override("v_separation", UiTheme.fs(8, 5))
	flow.add_child(_chip("Toutes", UiTheme.GOLD, current == "", func() -> void: on_pick.call("")))
	for e in entries:
		var d: Dictionary = e
		var id: String = str(d["id"])
		flow.add_child(_chip(str(d["name"]), d["color"], current == id, func() -> void: on_pick.call(id)))
	return flow


static func _chip(text: String, color: Color, selected: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, UiTheme.fs(44, 36))
	UiTheme.style_button(b, UiTheme.NAVY_LIGHT, 14)
	for state: String in ["normal", "hover", "pressed"]:
		var face := UiTheme.a_box(Color("#324156") if selected or state != "normal" else Color("#27354a"), UiTheme.A_BORDER, 0, 6, UiTheme.fs(14, 9))
		if selected:
			face.border_color = color
			face.border_width_bottom = maxi(3, UiTheme.sp(2))
		b.add_theme_stylebox_override(state, face)
	if selected:
		b.add_theme_color_override("font_color", UiTheme.GOLD)
	b.text = text
	b.add_theme_font_size_override("font_size", UiTheme.fs(18, 12))
	b.pressed.connect(cb)
	return b
