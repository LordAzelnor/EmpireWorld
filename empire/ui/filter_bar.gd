class_name FilterBar
extends RefCounted
## Barre de filtre par catégorie (famille d'activité) : « TOUTES » + une puce par famille.
## entries : [{id, name, color}] ; current : id sélectionné ("" = toutes) ; on_pick : Callable(id).


static func build(entries: Array, current: String, on_pick: Callable) -> Control:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	flow.add_child(_chip("Toutes", UiTheme.GOLD, current == "", func() -> void: on_pick.call("")))
	for e in entries:
		var d: Dictionary = e
		var id: String = str(d["id"])
		flow.add_child(_chip(str(d["name"]), d["color"], current == id, func() -> void: on_pick.call(id)))
	return flow


static func _chip(text: String, color: Color, selected: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 44)
	UiTheme.style_button(b, color if selected else UiTheme.NAVY_LIGHT.darkened(0.2), 14)
	b.text = text
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	return b
