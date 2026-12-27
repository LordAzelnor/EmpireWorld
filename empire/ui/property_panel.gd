class_name PropertyPanel
extends InfoPanel
## Liste privée des titres du joueur. Chaque raccourci du HUD ouvre sa propre destination.
signal parcel_chosen(id: int)
signal first_requested()
signal attention_chosen(target: Dictionary)
var pending := {}
var _only_pending := false
var _attention_filter: Button

var owners: Dictionary = {}
var works: Dictionary = {}
var _work_plots: Array = []
var _work_rows: Dictionary = {}
var _groups: Dictionary = {}
var _expanded: Dictionary = {}
var energy_only: bool
var _energy_text := ""
var _energy_label: Label
var _revision := 0


func _init(energy: bool = false) -> void:
	super("Énergie" if energy else "Mes parcelles")
	energy_only = energy
	if not energy_only:
		var header := _title.get_parent()
		_attention_filter = _button("À traiter", "secondary")
		_attention_filter.name = "AttentionFilter"
		_attention_filter.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_attention_filter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_attention_filter.custom_minimum_size.x = UiTheme.sp(130) if UiTheme.compact_mode() else 200
		_attention_filter.pressed.connect(func() -> void:
			_only_pending = not _only_pending
			_render())
		header.add_child(_attention_filter)
		header.move_child(_attention_filter, header.get_child_count() - 2)
		body_width = 720
		min_body = 0 if UiTheme.compact_mode() else 300   # la liste garde sa hauteur quand un groupe s'ouvre
	else:
		body_width = 420
	_render()


func _button(caption: String, role: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.accessibility_name = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = caption
	UiTheme.atlas_button(button, role, UiTheme.tap(), UiTheme.fs(19, 12))
	return button


func context() -> Dictionary:
	return {"pending": _only_pending, "expanded": _expanded.duplicate(), "scroll": _scroll.scroll_vertical}


func restore(saved: Dictionary) -> void:
	_only_pending = saved.get("pending",false)
	_expanded = saved.get("expanded", {}).duplicate()
	_render(int(saved.get("scroll", 0)))


func set_properties(rows: Array, titles: Dictionary, jobs: Dictionary) -> void:
	owners = titles.duplicate()
	works = jobs
	_work_plots.clear()
	_groups.clear()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var cmp := str(a.name).naturalnocasecmp_to(str(b.name))
		return a.id < b.id if cmp == 0 else cmp < 0)
	for plot: Dictionary in rows:
		if works.has(plot.id):
			_work_plots.append(plot)
			continue
		var continent: String = plot.continent
		var family: String = plot.family
		if not _groups.has(continent):
			_groups[continent] = {"total": 0, "families": {}}
		var group: Dictionary = _groups[continent]
		if not group.families.has(family):
			group.families[family] = []
		group.families[family].append(plot)
		group.total += 1
	if not energy_only:
		_render(_scroll.scroll_vertical)


func update_works(jobs: Dictionary) -> void:
	if works == jobs:
		return
	works = jobs
	for pid: int in _work_rows:
		var row: Button = _work_rows[pid]
		_set_work_text(row, str(row.get_meta("plot_title")), works[pid])


func _set_work_text(row: Button, title: String, jobs: Array) -> void:
	var job: Dictionary = jobs[0]
	var detail := "%s · %s" % [job.name, job.action]
	if int(job.left) >= 0:
		detail += " · reste %s" % GameTime.duration(int(job.get("left_ms", int(job.left) * GameTime.HOUR_MS)))
	var other := jobs.size() - 1
	if other > 0:
		detail += " · +%d autre%s chantier%s" % [other, "s" if other > 1 else "", "s" if other > 1 else ""]
	row.text = title + "\n" + detail
	row.tooltip_text = row.text
	row.accessibility_name = row.text


func set_energy(detail: String) -> void:
	_energy_text = detail
	if is_instance_valid(_energy_label):
		_energy_label.text = detail


func _group_row(label: String, key: String, count: int, initially_open: bool = false) -> void:
	var open := bool(_expanded.get(key, initially_open))
	var button := _button("%s %s (%d)" % ["▾" if open else "▸", label, count], "secondary")
	button.set_meta("group", key)
	button.pressed.connect(func() -> void:
		_expanded[key] = not open
		_render(_scroll.scroll_vertical))
	_box.add_child(button)


func show_pending(entries: Dictionary) -> void:
	if pending == entries:
		return
	pending = entries
	if not energy_only:
		_render(_scroll.scroll_vertical)


func _attention() -> void:
	_attention_filter.text = "Tout afficher" if _only_pending else "À traiter (%d)" % pending.size()
	_attention_filter.accessibility_name = _attention_filter.text
	_attention_filter.tooltip_text = _attention_filter.text
	UiTheme.idle_dot(_attention_filter, "À traiter" if not pending.is_empty() else "")
	if not _only_pending:
		return
	if pending.is_empty():
		_box.add_child(UiTheme.a_label("Aucune ligne à traiter", UiTheme.fs(19, 13)))
	for pid in pending:
		for target: Dictionary in pending[pid]:
			var button := _button("%s · n° %d\n%s" % [target.place,pid,target.caption], "secondary")
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.set_meta("idle_line",target)
			button.pressed.connect(attention_chosen.emit.bind(target))
			_box.add_child(button)


func _render(y: int = 0) -> void:
	_revision += 1
	_work_rows.clear()
	for child in _box.get_children():
		_box.remove_child(child)
		child.queue_free()
	_energy_label = null
	if is_instance_valid(_attention_filter):
		_attention_filter.visible = not owners.is_empty()
	if energy_only:
		_energy_label = UiTheme.a_label(_energy_text, UiTheme.fs(19, 13))
		_energy_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_box.add_child(_energy_label)
	elif owners.is_empty():
		var empty := UiTheme.a_label("Tu ne possèdes pas encore de parcelle", UiTheme.fs(19, 13))
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_box.add_child(empty)
		var find_first := _button("Trouver ma première parcelle", "primary")
		find_first.alignment = HORIZONTAL_ALIGNMENT_CENTER
		find_first.pressed.connect(first_requested.emit)
		_box.add_child(find_first)
	else:
		_attention()
		if _only_pending:
			if is_inside_tree():
				_restore_scroll.call_deferred(y,_revision)
			return
		if not _work_plots.is_empty():
			_group_row("En travaux", "works", _work_plots.size(), true)
			if _expanded.get("works", true):
				for plot: Dictionary in _work_plots:
					var row := _parcel_row(plot)
					row.set_meta("plot_title", row.text)
					_set_work_text(row, row.text, works[plot.id])
					_work_rows[plot.id] = row
		var continents := _groups.keys()
		continents.sort()
		for continent: String in continents:
			var group: Dictionary = _groups[continent]
			if not _expanded.has(continent):   # un seul groupe : ouvert d'office
				_expanded[continent] = continents.size() == 1
			_group_row(continent, continent, group.total)
			if not _expanded[continent]:
				continue
			var families: Array = group.families.keys()
			families.sort()
			for family: String in families:
				var key := continent + "/" + family
				var plots: Array = group.families[family]
				if not _expanded.has(key):
					_expanded[key] = families.size() == 1
				_group_row("   " + family, key, plots.size())
				if _expanded[key]:
					for plot: Dictionary in plots:
						_parcel_row(plot)
	if is_inside_tree():
		_restore_scroll.call_deferred(y, _revision)


func _parcel_row(plot: Dictionary) -> Button:
	var row := _button("%s, n° %d" % [plot.name, plot.id], "secondary")
	row.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.set_meta("parcel_id", plot.id)
	row.pressed.connect(parcel_chosen.emit.bind(int(plot.id)))
	_box.add_child(row)
	return row


func _restore_scroll(y: int, revision: int) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if is_inside_tree() and revision == _revision:
		_scroll.scroll_vertical = y
