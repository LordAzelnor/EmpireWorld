class_name PropertyPanel
extends InfoPanel
## Liste privée des titres du joueur. Les onglets restent accessibles pendant le défilement.
signal parcel_chosen(id: int)
signal first_requested()

var owners: Dictionary = {}
var _groups: Dictionary = {}
var _expanded: Dictionary = {}
var _energy_tab := false
var _energy_text := ""
var _energy_label: Label
var _list_y := 0
var _revision := 0
var _tabs: HBoxContainer


func _init() -> void:
	super("Mes parcelles")
	_tabs = HBoxContainer.new()
	var parent := _scroll.get_parent()
	parent.add_child(_tabs)
	parent.move_child(_tabs, _scroll.get_index())
	for caption: String in ["Mes parcelles", "Énergie"]:
		var button := _button(caption, "secondary")
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.toggle_mode = true
		button.set_pressed_no_signal(caption == "Mes parcelles")
		button.pressed.connect(_switch.bind(caption == "Énergie"))
		_tabs.add_child(button)
	resized.connect(_fit_layout.bind(parent))
	_fit_layout(parent)
	_render()


func _fit_layout(outer: Control) -> void:
	if UiTheme.compact_mode():
		var window := UiTheme.window_size()
		# En paysage, garder les rangées entièrement à droite de la languette du tchat.
		if window.x >= window.y:
			outer.custom_minimum_size.x = UiTheme.sp(clampf(window.x - 156, 210, 660))
		else:
			outer.custom_minimum_size.x = UiTheme.modal_w(900)
		_scroll.custom_minimum_size.y = UiTheme.sp(clampf(window.y - 190, 88, 215))
	else:
		outer.custom_minimum_size.x = 900
		_scroll.custom_minimum_size.y = UiTheme.modal_h(520, 215)


func _button(caption: String, role: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.accessibility_name = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = caption
	UiTheme.atlas_button(button, role, UiTheme.tap(), UiTheme.fs(22, 12))
	return button


func context() -> Dictionary:
	return {"expanded": _expanded.duplicate(), "scroll": _list_y if _energy_tab else _scroll.scroll_vertical}


func restore(saved: Dictionary) -> void:
	_expanded = saved.get("expanded", {}).duplicate()
	_render(int(saved.get("scroll", 0)))


func set_properties(rows: Array, titles: Dictionary) -> void:
	owners = titles.duplicate()
	_groups.clear()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var cmp := str(a.name).naturalnocasecmp_to(str(b.name))
		return a.id < b.id if cmp == 0 else cmp < 0)
	for plot: Dictionary in rows:
		var continent: String = plot.continent
		var family: String = plot.family
		if not _groups.has(continent):
			_groups[continent] = {"total": 0, "families": {}}
		var group: Dictionary = _groups[continent]
		if not group.families.has(family):
			group.families[family] = []
		group.families[family].append(plot)
		group.total += 1
	if not _energy_tab:
		_render(_scroll.scroll_vertical)


func set_energy(detail: String) -> void:
	_energy_text = detail
	if is_instance_valid(_energy_label):
		_energy_label.text = detail


func _switch(energy: bool) -> void:
	if not _energy_tab:
		_list_y = _scroll.scroll_vertical
	_energy_tab = energy
	for index in _tabs.get_child_count():
		(_tabs.get_child(index) as Button).set_pressed_no_signal(index == int(energy))
	_render(0 if energy else _list_y)


func _group_row(label: String, key: String, count: int) -> void:
	var open := bool(_expanded.get(key, false))
	var button := _button("%s %s (%d)" % ["▾" if open else "▸", label, count], "secondary")
	button.set_meta("group", key)
	button.pressed.connect(func() -> void:
		_expanded[key] = not open
		_render(_scroll.scroll_vertical))
	_box.add_child(button)


func _render(y: int = 0) -> void:
	_revision += 1
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_energy_label = null
	if _energy_tab:
		_energy_label = UiTheme.a_label(_energy_text, UiTheme.fs(24, 13))
		_energy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_box.add_child(_energy_label)
	elif _groups.is_empty():
		var empty := UiTheme.a_label("Tu ne possèdes pas encore de parcelle", UiTheme.fs(24, 13))
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_box.add_child(empty)
		var find_first := _button("Trouver ma première parcelle", "primary")
		find_first.pressed.connect(first_requested.emit)
		_box.add_child(find_first)
	else:
		var continents := _groups.keys()
		continents.sort()
		for continent: String in continents:
			var group: Dictionary = _groups[continent]
			_group_row(continent, continent, group.total)
			if not _expanded.get(continent, false):
				continue
			var families: Array = group.families.keys()
			families.sort()
			for family: String in families:
				var key := continent + "/" + family
				var plots: Array = group.families[family]
				_group_row("   " + family, key, plots.size())
				if _expanded.get(key, false):
					for plot: Dictionary in plots:
						var row := _button("      %s, n° %d" % [plot.name, plot.id], "secondary")
						row.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
						row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
						row.set_meta("parcel_id", plot.id)
						row.pressed.connect(parcel_chosen.emit.bind(int(plot.id)))
						_box.add_child(row)
	if is_inside_tree():
		_restore_scroll.call_deferred(y, _revision)


func _restore_scroll(y: int, revision: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if is_inside_tree() and revision == _revision:
		_scroll.scroll_vertical = y
