extends NightDialog
## Présentation du reçu fourni par l’autorité, avec fermeture en deux étapes : l'animation, puis le résultat.
signal open_gift
signal consulted(roster: bool)
signal revealed()                 # les recrues viennent d'apparaître

const WIDTHS := [430.0, 430.0, 640.0, 900.0, 1160.0]   # par nombre de recrues

var phase := "offer"
var receipt_id := ""
var best_rank := ""
var employees: Array = []
var primary: Button
var roster_button: Button
var notice: Label
var _compact := false
var _mission := {}
var _stage: Control
var _tween: Tween
var _busy := false
var _message := ""                # réponse de l'autorité, gardée si la fenêtre est refaite
var _settings: Node
var _origin_shop := false
var _rules: Ruleset


func _init(caption: String, small := false, from: Control = null) -> void:
	super(caption, "Cadeau unique, sans rien à payer" if small else "", 430.0, _fill)
	_compact = small
	anchor = from
	dismissed.connect(back)


func offer(mission: Dictionary) -> void:
	phase = "offer"
	_mission = mission
	rebuild()
	primary.grab_focus.call_deferred(true)


func _fill(_dialog: NightDialog) -> void:
	match phase:
		"offer":
			if not _mission.is_empty():
				_fill_offer()
		"opening":
			if is_instance_valid(_stage) and not _stage.is_queued_for_deletion() or _tween != null:
				show_results.call_deferred()   # la fenêtre change de taille pendant l'animation : on passe au résultat
				return
			_fill_opening()
		"result": _fill_results()


func _fill_offer() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(14.0 * k))
	body.add_child(row)
	row.add_child(NightKit.disc(k, "people", NightKit.px(64.0, 54.0) * k, UiNight.GOLD_LIGHT))
	var words := NightKit.column(2.0 * k)
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(words)
	words.add_child(NightKit.paragraph("Un employé rejoint ton empire", NightKit.px(17.0, 15.0) * k, UiNight.TEXT, UiNight.SEMI))
	words.add_child(NightKit.paragraph("Ton premier bâtiment est construit." if _mission.condition == "has_building" else str(_mission.text), NightKit.px(14.0, 13.0) * k))
	words.add_child(NightKit.paragraph("Rang %s" % " ou ".join(_mission.reward.employee.rarities), NightKit.px(14.0, 13.0) * k, UiNight.GOLD_LIGHT))
	notice = NightKit.paragraph(_message if not _message.is_empty() else "Tu découvres son nom et ses compétences à l’ouverture.", NightKit.px(14.0, 13.0) * k, UiNight.GOLD_LIGHT if not _message.is_empty() else UiNight.SOFT)
	body.add_child(notice)
	primary = add_action("Ouvrir mon cadeau", "gold", _request_gift)
	primary.disabled = _busy
	primary.set_meta("tut", "claim_mission")


func _request_gift() -> void:
	if not _busy:
		wait_for_reply(true)
		open_gift.emit()


func wait_for_reply(on: bool, error := "") -> void:
	_busy = on
	_message = ""
	primary.disabled = on
	if is_instance_valid(roster_button):
		roster_button.disabled = on
	if on:
		notice.text = "Attribution en cours…" if phase == "offer" else "Enregistrement…"
	elif not error.is_empty():
		_message = error
		notice.text = error
		notice.add_theme_color_override("font_color", UiNight.GOLD_LIGHT)


static func strongest(rs: Ruleset, list: Array) -> String:
	for rank: Dictionary in rs.employees.rarities:
		for employee: Dictionary in list:
			if employee.rarity == rank.id:
				return str(rank.id)
	return str(list[0].rarity) if not list.is_empty() else ""


func reveal(rs: Ruleset, key: String, recruits: Array, from_shop: bool) -> void:
	phase = "opening"
	_rules = rs
	receipt_id = key
	employees = recruits.duplicate(true)
	_origin_shop = from_shop
	best_rank = strongest(rs, employees)
	_wide = WIDTHS[clampi(employees.size(), 1, WIDTHS.size() - 1)]
	_settings = get_node("/root/GameSettings")
	_settings.changed.connect(_motion)
	if UiNight.still() or (OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))):
		show_results()
		return
	rebuild()
	primary.grab_focus.call_deferred(true)


func _fill_opening() -> void:
	var accent: Color = WorldMapView.RARITY_COLORS.get(best_rank, UiNight.GOLD)
	var order := PackedStringArray()
	for rank: Dictionary in _rules.employees.rarities:
		order.append(str(rank.id))
	var index := order.find(best_rank)
	var tier := 0
	if index >= 0:
		if index <= order.find("C"):
			tier = 2
		elif index <= order.find("E"):
			tier = 1
	_stage = Control.new()
	_stage.custom_minimum_size.y = NightKit.px(330.0, 214.0) * k
	_stage.clip_contents = true
	body.add_child(_stage)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_stage.add_child(center)
	var glow := ColorRect.new()
	glow.custom_minimum_size = Vector2.ONE * NightKit.px(330.0, 214.0) * k
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://empire/ui/recruit_glow.gdshader")
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("strength", float(tier))
	glow.material = mat
	center.add_child(glow)
	var packet := _packet(accent)
	center.add_child(packet)
	notice = NightKit.paragraph("Ta recrue se dévoile…" if employees.size() == 1 else "Tes recrues se dévoilent…", NightKit.px(15.0, 13.0) * k)
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(notice)
	primary = add_action("Passer l’animation", "neutral", show_results)
	var duration: float = [2.1, 2.35, 2.7][tier]
	var unit := k
	_tween = create_tween().set_parallel(true)
	_tween.tween_method(func(t: float) -> void:
		mat.set_shader_parameter("phase", t)
		packet.pivot_offset = packet.size / 2
		packet.scale = Vector2.ONE * lerpf(0.88, 1.0 + 0.025 * tier, smoothstep(0, 0.6, t))
		packet.position.y = (_stage.size.y - packet.size.y) * 0.5 + lerpf(12.0, -6.0, smoothstep(0, 0.7, t)) * unit
		var seal := packet.get_node("Seal") as Control
		seal.position.y = -10 * unit * smoothstep(0.55, 0.85, t)
		seal.modulate.a = 1.0 - smoothstep(0.55, 0.9, t)
		packet.modulate.a = (0.25 + 0.75 * smoothstep(0, 0.15, t)) * (1.0 - smoothstep(0.84, 1.0, t)), 0.0, 1.0, duration)
	_tween.chain().tween_callback(show_results)


func _motion(key: String) -> void:
	if key == "reduced_motion" and bool(_settings.get_value(key)):
		show_results()


## Le pli scellé : carton de nuit au cadre d'or, sceau dans la teinte du meilleur rang.
func _packet(accent: Color) -> Control:
	var pkt := PanelContainer.new()
	pkt.custom_minimum_size = (Vector2(112, 144) if UiNight.phone() else Vector2(150, 194)) * k
	pkt.add_theme_stylebox_override("panel", UiNight.frame(k, true, 8.0 * k, 8.0 * k, 8.0 * k))
	var stack := NightKit.column(8.0 * k)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	pkt.add_child(stack)
	var emblem := NightKit.picture(NightKit.TOKEN, NightKit.px(72.0, 54.0) * k)
	emblem.size_flags_horizontal = SIZE_SHRINK_CENTER
	stack.add_child(emblem)
	var title := NightKit.line("Recrue", NightKit.px(18.0, 15.0) * k, accent, UiNight.PLAYFAIR)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(title)
	var hung := Control.new()
	hung.name = "Seal"
	hung.mouse_filter = MOUSE_FILTER_IGNORE
	hung.draw.connect(func() -> void:
		var at := Vector2(pkt.size.x * 0.5, 0.0)
		hung.draw_circle(at, 17.0 * k, Color("#101c28"), true, -1.0, true)
		hung.draw_circle(at, 14.0 * k, accent, true, -1.0, true)
		hung.draw_arc(at, 9.0 * k, 0.0, TAU, 32, Color(UiNight.INK, 0.6), 1.5 * k, true))
	pkt.add_child(hung)
	return pkt


func show_results() -> void:
	if phase != "opening":
		return
	phase = "result"
	revealed.emit()
	if _tween:
		_tween.kill()
	rebuild()
	primary.grab_focus.call_deferred(true)


func _fill_results() -> void:
	var cards := GridContainer.new()
	cards.name = "Cards"
	var room := UiTheme.available_rect(size).size.x
	var wide := minf(_wide * k * (0.92 if UiNight.phone() else 1.0), room)
	cards.columns = clampi(int(wide / (NightKit.px(230.0, 168.0) * k)), 1, maxi(1, mini(employees.size(), 4)))
	for way: String in ["h_separation", "v_separation"]:
		cards.add_theme_constant_override(way, roundi(NightKit.px(14.0, 8.0) * k))
	cards.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_child(cards)
	for employee: Dictionary in employees:
		cards.add_child(_card(employee))
	var plural := "s" if employees.size() > 1 else ""
	notice = NightKit.paragraph(_message if not _message.is_empty() else "%d employé%s dans ton effectif, meilleur rang %s." % [employees.size(), plural, best_rank], NightKit.px(14.0, 13.0) * k)
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(notice)
	if _origin_shop:
		roster_button = add_action("Voir l’effectif", "neutral", _finish.bind(true))
		roster_button.name = "ViewRoster"
		roster_button.disabled = _busy
	primary = add_action("Continuer", "gold", _finish.bind(false))
	primary.disabled = _busy


func _card(e: Dictionary) -> PanelContainer:
	var tint: Color = WorldMapView.RARITY_COLORS.get(str(e.rarity), UiNight.GOLD)
	var small := UiNight.phone()
	var card := PanelContainer.new()
	card.name = "Recruit%d" % int(e.id)
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UiNight.box(UiNight.TONE, 14.0 * k, (10.0 if small else 16.0) * k, (8.0 if small else 14.0) * k))
	var person := {"portrait": EmployeeRules.portrait_index(_rules, e), "rarity_color": tint, "rarity": e.rarity, "person": e}
	var stack := NightKit.column((2.0 if small else 4.0) * k)
	card.add_child(stack)
	# Au téléphone, l'identité tient sur une ligne : les compétences restent visibles sans défiler.
	var identity: BoxContainer = HBoxContainer.new() if small else VBoxContainer.new()
	identity.add_theme_constant_override("separation", roundi(8.0 * k))
	stack.add_child(identity)
	var portrait := EmployeePortrait.make(person, (54.0 if small else 104.0) * k)
	portrait.size_flags_horizontal = SIZE_SHRINK_CENTER
	identity.add_child(portrait)
	var words := NightKit.column()
	words.size_flags_horizontal = SIZE_EXPAND_FILL
	words.size_flags_vertical = SIZE_SHRINK_CENTER
	identity.add_child(words)
	for part: Array in [[str(e.name), 19.0 if not small else 15.0, UiNight.TEXT, UiNight.PLAYFAIR], ["%s, rang %s" % [_rules.family_name(e.spec), e.rarity], 14.0 if not small else 12.0, tint, UiNight.MEDIUM]]:
		var label := NightKit.paragraph(part[0], part[1] * k, part[2], part[3])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if small else HORIZONTAL_ALIGNMENT_CENTER
		words.add_child(label)
	EmployeePortrait.link(words.get_child(0), person)
	stack.add_child(NightKit.gap((3.0 if small else 6.0) * k))
	for family: String in EmployeeRules.FAMILIES:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", roundi(8.0 * k))
		stack.add_child(line)
		line.add_child(NightKit.line(_rules.family_name(family), (12.0 if small else 14.0) * k, UiNight.SOFT))
		line.add_child(UiNight.label(str(int(e.skills[family])), (13.0 if small else 15.0) * k, UiNight.TEXT if family != str(e.spec) else tint, UiNight.SEMI))
	return card


func connection_status(status: String) -> void:
	if _busy:
		if status == "reconnecting":
			notice.text = "Connexion interrompue. En attente de la confirmation du serveur…"
		elif status == "online":
			wait_for_reply(true)


func _finish(roster: bool) -> void:
	if not _busy:
		consulted.emit(roster)


func back() -> void:
	match phase:
		"opening": show_results()
		"result": _finish(false)
		_: closed_offer()


func closed_offer() -> void:
	hide()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back()


func _exit_tree() -> void:
	if _tween:
		_tween.kill()
