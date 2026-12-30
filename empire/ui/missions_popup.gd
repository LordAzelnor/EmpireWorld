class_name MissionsPopup
extends NightPopup
## Petite fenêtre « Missions », ancrée à son raccourci : bonus en cours, puis missions avec leur avancement et leur récompense.

signal action_pressed(id: String)

var _sections: Array = []


func _init(sections: Array, anchor: Control, hud: Hud) -> void:
	super("Missions", 440.0, anchor, hud)
	beside = true
	_sections = sections


func refresh(sections: Array) -> void:
	_sections = sections
	if not is_instance_valid(body):
		return
	var at := _scroll.scroll_vertical
	NightWindow.clear_box(body)
	_fill(_k)
	_scroll.set_deferred("scroll_vertical", at)


func _fill(k: float) -> void:
	var rows := NightKit.Rows.new(k)
	rows.name = "List"
	body.add_child(rows)
	for section: Dictionary in _sections:
		var actions: Array = section.get("buttons", [])
		var block := NightKit.column(NightKit.px(8.0, 5.0) * k)
		rows.add_child(block)
		block.add_child(NightKit.gap(NightKit.px(6.0, 2.0) * k))
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", roundi(NightKit.px(13.0, 10.0) * k))
		block.add_child(head)
		head.add_child(NightKit.disc(k, "bolt" if actions.is_empty() else "trophy", NightKit.px(44.0, 38.0) * k, UiNight.GOLD_LIGHT))
		var words := NightKit.column()
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(words)
		words.add_child(NightKit.paragraph(str(section.get("title", "")), NightKit.px(16.0, 14.0) * k, UiNight.TEXT, UiNight.SEMI))
		for pair: Array in section.get("rows", []):
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", roundi(10.0 * k))
			words.add_child(line)
			line.add_child(NightKit.paragraph(str(pair[0]), NightKit.px(14.0, 12.0) * k))
			if not str(pair[1]).is_empty():
				var value := UiNight.label(str(pair[1]), NightKit.px(14.0, 12.0) * k, UiNight.GOLD_LIGHT, UiNight.SEMI)
				value.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				line.add_child(value)
		for action: Array in actions:
			var id := str(action[0])
			var idle: bool = action.size() > 3 and bool(action[3])
			var made := UiNight.button(str(action[1]), "neutral" if idle else "gold", k, func() -> void: action_pressed.emit(id))
			made.name = "Action"
			made.disabled = idle
			made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if id.begins_with("claim:"):
				made.set_meta("tut", "claim_mission")
			block.add_child(made)
		block.add_child(NightKit.gap(NightKit.px(6.0, 2.0) * k))
