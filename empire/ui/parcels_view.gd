class_name ParcelsView
extends Node
## Onglet « Parcelles » : une rangée par parcelle, avec son bâtiment, ce qui tourne, ce qui attend et ses chantiers. Toucher une ligne
## de production ou un rayon l'ouvre ; le reste de la rangée mène à la parcelle. Affichage pur : chaque geste part par `asked`.

signal asked(kind: String, args: Array)

const Visuals := preload("res://empire/ui/parcel_visuals.gd")
const FLAT := 12                  # au-delà, la liste se range par continent et par activité
const OPEN_UP_TO := 40            # au-delà, ces groupes sont repliés à l'ouverture

var only_pending := false
var active := false
var _w: NightWindow
var _info := {}
var _folded := {}                 # groupe → replié ou non, au choix du joueur
var _key := []
var _resume := 0
var _memory := {}
var _live := {}                   # « bâtiment:ligne » → pastille à tenir à jour
var _works := []                  # [pastille, chantier] ; son temps restant est relu à chaque état du jeu
var _read_at := 0.0
var _clock := 0.0


func _init(window: NightWindow) -> void:
	_w = window


## `y` : position de lecture à retrouver.
func activate(on: bool, y: int = 0) -> void:
	active = on
	_key = []
	_resume = y


## `info` : {plots, pending, company}. Une parcelle : {id, name, region, continent, family, level, units, rows, works, sale, regen,
## warehouse_slot, warehouse_level}.
func refresh(info: Dictionary) -> void:
	_info = info
	_read_at = _now()
	if not active:
		return
	var key := [_w.k, _w.small, only_pending, _folded.duplicate(), info.company, info.pending, (info.plots as Array).map(_shape)]
	if key != _key:
		_key = key
		_build()
	_update()


func context() -> Dictionary:
	return {"pending": only_pending, "folded": _folded.duplicate(), "scroll": _w._left_scroll.scroll_vertical}


func restore(saved: Dictionary) -> void:
	only_pending = bool(saved.get("pending", false))
	_folded = saved.get("folded", {}).duplicate()
	refresh(_info)
	_scroll_back(int(saved.get("scroll", 0)))


func focus_plot(pid: int) -> void:
	await get_tree().process_frame
	var row := _w.left.find_child("Plot%d" % pid, true, false) as Control
	if active and row != null:
		_w._left_scroll.ensure_control_visible(row)


func _process(delta: float) -> void:
	_clock += delta
	if _clock < 1.0 or not active or _info.is_empty() or not _w.is_visible_in_tree():
		return
	_clock = 0.0
	_update()


static func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Ce qui change la liste ; les temps et les jauges avancent sur place.
static func _shape(plot: Dictionary) -> Array:
	return [plot.id, plot.name, plot.region, plot.get("skin",""), plot.get("biome_key",""), plot.level, plot.sale, plot.regen, plot.warehouse_slot, plot.warehouse_level, plot.units,
		(plot.rows as Array).map(func(row: Dictionary) -> Array: return [row.building_id, row.line, row.kind, row.get("product", ""), row.left < 0.0 and not row.endless]),
		(plot.works as Array).map(func(job: Dictionary) -> Array: return [job.name, job.action])]


func _set_filter(id: String) -> void:
	only_pending = id == "pending"
	_w.scroll_to_top()
	refresh(_info)
	var pill := _w.left.find_child("AttentionFilter" if only_pending else "AllFilter", true, false) as Button
	if pill != null:
		pill.grab_focus.call_deferred(true)


func _build() -> void:
	var k := _w.k
	var kept := maxi(_w._left_scroll.scroll_vertical, _resume)
	_resume = 0
	var path := NodePath()
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus != null and _w.left.is_ancestor_of(focus):
		path = _w.left.get_path_to(focus)
	NightWindow.clear_box(_w.left)
	_live = {}
	_works = []
	var plots: Array = _info.plots
	if plots.is_empty():
		_w.left.add_child(NightKit.empty(k, "pin", "Aucune parcelle", "Tu ne possèdes pas encore de parcelle. La première te donne un terrain où construire.",
			UiNight.button("Trouver ma première parcelle", "gold", k, asked.emit.bind("first", []))))
		return
	var pending: Dictionary = _info.pending
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(NightKit.px(14.0, 8.0) * k))
	_w.left.add_child(bar)
	var pills := NightKit.pills(k, [["all", "Toutes", plots.size()], ["pending", "À traiter", pending.size()]], "pending" if only_pending else "all", _set_filter)
	pills.get_child(0).name = "AllFilter"
	pills.get_child(1).name = "AttentionFilter"
	bar.add_child(pills)
	var looks := NightKit.link(k,"Skins",asked.emit.bind("appearance",[plots[0].id]))
	looks.name = "PlotSkins"
	bar.add_child(looks)
	if not _w.small:
		var company := NightKit.line(str(_info.company), 15.0 * k, UiNight.SOFT)
		company.name = "Company"
		company.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		bar.add_child(company)
	_w.left.add_child(NightKit.gap(NightKit.px(10.0, 2.0) * k))
	if only_pending:
		plots = plots.filter(func(plot: Dictionary) -> bool: return pending.has(int(plot.id)))
		if plots.is_empty():
			_w.left.add_child(NightKit.empty(k, "checks", "Rien à traiter", "Toutes tes lignes et tous tes rayons tournent.", UiNight.button("Voir toutes mes parcelles", "neutral", k, _set_filter.bind("all"))))
			return
	var busy := plots.filter(func(plot: Dictionary) -> bool: return not (plot.works as Array).is_empty())
	var calm := plots.filter(func(plot: Dictionary) -> bool: return (plot.works as Array).is_empty())
	if plots.size() <= FLAT:
		_add_rows(busy + calm)
	else:
		_add_groups(busy, calm, plots.size() <= OPEN_UP_TO)
	_scroll_back(kept)
	if not path.is_empty():
		var again := _w.left.get_node_or_null(path) as Control
		if again != null:
			again.grab_focus.call_deferred(true)


func _scroll_back(y: int) -> void:
	await get_tree().process_frame
	if active:
		_w._left_scroll.scroll_vertical = y


func _add_groups(busy: Array, calm: Array, open: bool) -> void:
	var groups := {}
	if not busy.is_empty():
		groups["En travaux"] = busy
	calm.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		for part: String in ["continent", "family", "name"]:
			var order := str(a[part]).naturalnocasecmp_to(str(b[part]))
			if order != 0:
				return order < 0
		return int(a.id) < int(b.id))
	for plot: Dictionary in calm:
		groups.get_or_add("%s, %s" % [plot.continent, str(plot.family).to_lower()], []).append(plot)
	for title: String in groups:
		var folded: bool = _folded.get(title, not open and groups.size() > 1 and title != "En travaux")
		var head := NightKit.small_button(_w.k, "%s  %d" % [title, groups[title].size()], "right" if folded else "down", func() -> void:
			_folded[title] = not folded
			refresh(_info))
		head.set_meta("group", title)
		head.accessibility_name = "%s, %s, %s" % [title, ActivityFeed.unit(groups[title].size(), "parcelle", "parcelles"), "replié" if folded else "déplié"]
		_w.left.add_child(head)
		_w.left.add_child(NightKit.gap(NightKit.px(8.0, 4.0) * _w.k))
		if not folded:
			_add_rows(groups[title])
			_w.left.add_child(NightKit.gap(NightKit.px(14.0, 8.0) * _w.k))


func _add_rows(plots: Array) -> void:
	var list := NightKit.Rows.new(_w.k)
	_w.left.add_child(list)
	for plot: Dictionary in plots:
		list.add_child(_plot_row(plot))


func _plot_row(plot: Dictionary) -> Control:
	var k := _w.k
	var pid := int(plot.id)
	var place := str(plot.name).get_slice(" · ", 0)
	var row := PanelContainer.new()
	row.name = "Plot%d" % pid
	row.custom_minimum_size.y = NightKit.px(104.0, 68.0) * k
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	var open := Button.new()
	open.name = "Terrain"
	open.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	open.tooltip_text = "%s, n° %d" % [plot.name, pid]
	open.accessibility_name = "Aller à %s, n° %d, niveau %d" % [plot.name, pid, plot.level]
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		open.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state == "normal" else UiNight.TONE, 14.0 * k))
	open.add_theme_stylebox_override("focus", UiNight.focus(k, 12.0 * k))
	open.set_meta("parcel_id", pid)
	open.pressed.connect(asked.emit.bind("parcel", [pid]))
	row.add_child(open)
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: Array in [["margin_left", 12.0, 6.0], ["margin_right", 12.0, 2.0], ["margin_top", 10.0, 6.0], ["margin_bottom", 10.0, 6.0]]:
		pad.add_theme_constant_override(side[0], roundi(NightKit.px(side[1], side[2]) * k))
	row.add_child(pad)
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", roundi(NightKit.px(22.0, 11.0) * k))
	pad.add_child(line)
	var slots: Array = plot.units.keys()
	slots.sort()
	var picture: Texture2D = null
	if not slots.is_empty():
		var path := Visuals.picture_path(str(plot.units[slots[0]].type), int(plot.units[slots[0]].level))
		if ResourceLoader.exists(path):
			picture = load(path)
	var art := NightKit.Vignette.new(k, Vector2(NightKit.px(128.0, 74.0), NightKit.px(84.0, 54.0)), picture, "plus")
	if plot.has("biome_key") and (plot.get("skin","") != "" or int(plot.level) > 1):
		art.landscape = Visuals.thumbnail(plot.biome_key,plot.get("skin",""),int(plot.level))
	line.add_child(art)
	var words := NightKit.column()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.size_flags_horizontal = Control.SIZE_FILL
	words.custom_minimum_size.x = NightKit.px(240.0, 158.0) * k
	line.add_child(words)
	words.add_child(NightKit.line(place, NightKit.px(21.0, 17.0) * k, UiNight.TEXT, UiNight.PLAYFAIR))
	var area := str(plot.name).get_slice(" · ", 1) if str(plot.name).contains(" · ") else str(plot.region)
	words.add_child(NightKit.line("%s, %s" % [area, plot.continent] if area != str(plot.continent) and not area.is_empty() else str(plot.continent), NightKit.px(14.0, 12.0) * k, UiNight.SOFT))
	words.add_child(NightKit.line("Niveau %d, n° %d" % [plot.level, pid], NightKit.px(14.0, 12.0) * k, UiNight.SOFT))
	var chips := HFlowContainer.new()
	chips.name = "Chips"
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chips.add_theme_constant_override("h_separation", roundi(NightKit.px(16.0, 6.0) * k))
	chips.add_theme_constant_override("v_separation", roundi(NightKit.px(6.0, 0.0) * k))
	line.add_child(chips)
	_fill_chips(chips, plot, slots)
	if int(plot.regen) > 0 and not only_pending:
		var energy := HBoxContainer.new()
		energy.mouse_filter = Control.MOUSE_FILTER_IGNORE
		energy.add_theme_constant_override("separation", roundi(3.0 * k))
		energy.add_child(UiNight.icon("bolt", NightKit.px(17.0, 14.0) * k, UiNight.GOLD))
		energy.add_child(UiNight.label("+%s/h" % ("%.1f" % (int(plot.regen) / 1000.0)).replace(".0", "").replace(".", ","), NightKit.px(14.0, 12.0) * k, UiNight.SOFT))
		energy.name = "Energy"
		line.add_child(energy)
	line.add_child(UiNight.icon("right", NightKit.px(22.0, 18.0) * k, UiNight.SOFT))
	return row


func _fill_chips(box: HFlowContainer, plot: Dictionary, slots: Array) -> void:
	var pid := int(plot.id)
	var waiting := {}
	for target: Dictionary in _info.pending.get(pid, []):
		waiting["%d:%d" % [target.id, target.lines.keys()[0]]] = target
	if plot.sale:
		_chip(box, "Auction", "market", "Aux enchères", "Voir la vente", UiNight.GOLD, "auction", [pid])
	elif not only_pending:
		for job: Dictionary in plot.works:
			var chip := _chip(box, "Work", "pick", "Travaux", "%s, %s" % [job.name, str(job.action).to_lower()], UiNight.GOLD, "parcel", [pid])
			if int(job.left) >= 0:
				_works.append([chip, "%d:%s:%s" % [pid, job.name, job.action]])
	for slot: int in slots:
		var unit: Dictionary = plot.units[slot]
		var rows := (plot.rows as Array).filter(func(row: Dictionary) -> bool: return int(row.slot) == slot)
		if rows.is_empty() and not plot.sale and not unit.works and not only_pending:   # site fermé, ou bâtiment sans ligne ouverte
			_chip(box, "Activity%d" % slot, "lock", "Site fermé", "%s niv. %d" % [unit.name, unit.level], UiNight.SOFT, "slot", [pid, slot])
		var free := rows.filter(func(row: Dictionary) -> bool: return row.kind == "free")
		for row: Dictionary in rows:
			var id := "%d:%d" % [row.building_id, row.line]
			if only_pending and not waiting.has(id) or not only_pending and row.kind == "free" and row != free[0]:
				continue   # les lignes libres d'un bâtiment tiennent en une pastille ; « À traiter » les montre une par une
			var chip := _line_chip(box, plot, unit, row, str(waiting[id].lines.values()[0]) if waiting.has(id) else "")
			if only_pending:
				chip.sub.text = "%s, %s %d" % [unit.name, "rayon" if row.shop else "ligne", int(row.line) + 1]
			elif row.kind == "free" and free.size() > 1:
				chip.sub.text = "%s, %d %s" % [unit.name, free.size(), "rayons" if row.shop else "lignes"]
			chip.speak()
			if waiting.has(id):
				chip.button.set_meta("idle_line", waiting[id])
	if slots.is_empty() and not plot.sale and (plot.works as Array).is_empty():
		_chip(box, "Build", "", "Construire", "Terrain nu", UiNight.GOLD, "parcel", [pid])
	if int(plot.warehouse_slot) >= 0 and int(plot.warehouse_level) > 0 and not only_pending:
		_chip(box, "Warehouse", "stocks", "Entrepôt", "niveau %d" % int(plot.warehouse_level), UiNight.TEXT, "warehouse", [pid, int(plot.warehouse_slot)])


func _line_chip(box: HFlowContainer, plot: Dictionary, unit: Dictionary, row: Dictionary, cause: String) -> NightKit.Chip:
	var k := _w.k
	var medal := NightMedallion.make(NightKit.px(46.0, 36.0) * k, NightKit.px(3.5, 2.5) * k, k)
	var free: bool = row.kind == "free"
	var word := ("Vendre" if row.shop else "Produire") if free else ""
	var chip := NightKit.Chip.new(k, medal, word, "%s niv. %d" % [unit.name, unit.level] if free else str(row.name), UiNight.GOLD if free else UiNight.TEXT)
	chip.name = "Line%d_%d" % [int(row.slot), int(row.line)]
	chip.button.tooltip_text = "%s niv. %d, %s %d%s" % [unit.name, unit.level, "rayon" if row.shop else "ligne", int(row.line) + 1, "" if cause.is_empty() else " : " + cause.to_lower()]
	if free:
		medal.show_free()
	else:
		var paused := cause if row.left < 0.0 and not row.endless or cause == "Entrepôt plein" else ""
		if not paused.is_empty():
			chip.sub.text = paused
		_live["%d:%d" % [row.building_id, row.line]] = [chip, medal, paused]
	chip.pressed.connect(asked.emit.bind("line", [int(plot.id), int(row.slot), int(row.line)]))
	box.add_child(chip)
	return chip


func _chip(box: HFlowContainer, id: String, icon: String, title: String, detail: String, color: Color, kind: String, args: Array) -> NightKit.Chip:
	var k := _w.k
	var side := NightKit.px(46.0, 36.0) * k
	var medal: Control
	if icon.is_empty():
		medal = NightMedallion.make(side, NightKit.px(3.5, 2.5) * k, k)
		(medal as NightMedallion).show_free()
	else:
		medal = NightKit.disc(k, icon, side)
	var chip := NightKit.Chip.new(k, medal, title, detail, color)
	chip.name = id
	chip.pressed.connect(asked.emit.bind(kind, args))
	box.add_child(chip)
	return chip


## Même temps restant que la barre du bas : entre deux états du jeu, il suit l'horloge.
func _update() -> void:
	var rows := []
	for plot: Dictionary in _info.plots:
		rows.append_array(plot.rows)
	for row: Dictionary in ActivityFeed.at(rows, _memory, _now()):
		var shown: Array = _live.get("%d:%d" % [row.building_id, row.line], [])
		if shown.is_empty() or row.kind == "free":
			continue
		var paused := not str(shown[2]).is_empty()
		(shown[1] as NightMedallion).show_lot(ParcelArtCatalog.texture(str(row.product)), float(row.ratio), UiNight.PALE if paused else (UiNight.SELL if row.kind == "sale" else UiNight.MAKE))
		(shown[0] as NightKit.Chip).show_title("En pause" if paused else ActivityFeed.time(row), UiNight.ALERT if paused else UiNight.TEXT)
	var left := {}
	for plot: Dictionary in _info.plots:
		for job: Dictionary in plot.works:
			left["%d:%s:%s" % [plot.id, job.name, job.action]] = float(job.get("left_ms", int(job.left) * GameTime.HOUR_MS)) / 1000.0
	for work: Array in _works:
		(work[0] as NightKit.Chip).show_title(ActivityFeed.short(maxf(float(left.get(work[1], 0.0)) - (_now() - _read_at), 1.0)), UiNight.GOLD)
