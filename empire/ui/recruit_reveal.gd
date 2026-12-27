extends "res://empire/ui/profile_frame.gd"
## Présentation du reçu fourni par l’autorité, avec fermeture en deux étapes.
signal open_gift
signal consulted(roster: bool)

var phase := "offer"
var receipt_id := ""
var best_rank := ""
var employees: Array = []
var primary: Button
var roster_button: Button
var notice: Label
var _compact := false
var _inside: VBoxContainer
var _stage: Control
var _footer: HBoxContainer
var _tween: Tween
var _busy := false
var _settings: Node
var _origin_shop := false
var _rules: Ruleset


func _init(caption: String, small := false) -> void:
	super(caption)
	_compact = small
	dismissed.connect(back)


func _layout() -> void:
	if not _compact:
		super()
		return
	if not is_instance_valid(_inside) or size.x <= 0:
		return
	var unit := UiTheme.panel_unit(size)
	var area := UiTheme.safe_rect(size)
	var room := (area.size / unit - Vector2.ONE * 16).max(Vector2.ONE)
	panel.scale = Vector2.ONE * unit / D
	var height := (panel.get_combined_minimum_size().y + _inside.get_combined_minimum_size().y) / D
	panel.size = Vector2(minf(475, room.x), minf(height, room.y)) * D
	panel.position = area.get_center() - panel.size * panel.scale * 0.5


func offer(mission: Dictionary) -> void:
	phase = "offer"
	var sc := S.scroll()
	body.add_child(sc)
	_inside = S.col(10)
	S.expand(_inside)
	sc.add_child(_inside)
	var pad := S.panel(M.INK, Color.TRANSPARENT, 0, 12, 10)
	_inside.add_child(pad)
	var copy := S.col(8)
	pad.add_child(copy)
	var row := S.row(12)
	copy.add_child(row)
	row.add_child(_packet(M.GOLD, true))
	var desc := S.col(4)
	desc.alignment = BoxContainer.ALIGNMENT_CENTER
	S.expand(desc)
	row.add_child(desc)
	desc.add_child(S.label("Un employé rejoint ton empire", 20, M.GOLD, M.PLAYFAIR, true))
	desc.add_child(S.label("Ton premier bâtiment est construit." if mission.condition == "has_building" else str(mission.text), 13, M.TEXT, M.POPPINS, true))
	desc.add_child(S.label("1 employé offert · Rangs " + " / ".join(mission.reward.employee.rarities), 12, M.SOFT, M.POPPINS, true))
	notice = S.label("Son identité et ses compétences seront révélées à l’ouverture.", 12, M.SOFT, M.POPPINS, true)
	copy.add_child(notice)
	_make_footer()
	_footer.add_child(S.label("Gratuit · Cadeau unique", 13, M.TEXT, M.POPPINS_SEMI, true))
	primary = action("Ouvrir mon cadeau", _request_gift, "gold")
	primary.set_meta("tut", "claim_mission")
	_footer.add_child(primary)
	primary.grab_focus.call_deferred()


func _request_gift() -> void:
	if not _busy:
		wait_for_reply(true)
		open_gift.emit()


func wait_for_reply(on: bool, error := "") -> void:
	_busy = on
	primary.disabled = on
	if is_instance_valid(roster_button):
		roster_button.disabled = on
	if on:
		notice.text = "Attribution en cours…" if phase == "offer" else "Enregistrement…"
	elif not error.is_empty():
		notice.text = error
		notice.add_theme_color_override("font_color", M.GOLD)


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
	_settings = get_node("/root/GameSettings")
	_settings.changed.connect(_motion)
	var accent: Color = WorldMapView.RARITY_COLORS.get(best_rank, M.GOLD)
	var order := PackedStringArray()
	for rank: Dictionary in rs.employees.rarities:
		order.append(str(rank.id))
	var index := order.find(best_rank)
	var tier := 0
	if index >= 0:
		if index <= order.find("C"):
			tier = 2
		elif index <= order.find("E"):
			tier = 1
	_stage = Control.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.clip_contents = true
	body.add_child(_stage)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.add_child(center)
	var glow := ColorRect.new()
	glow.custom_minimum_size = Vector2.ONE * (220 if UiTheme.phone_layout() else 300) * D
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://empire/ui/recruit_glow.gdshader")
	mat.set_shader_parameter("accent", accent)
	mat.set_shader_parameter("strength", float(tier))
	glow.material = mat
	center.add_child(glow)
	var packet := _packet(accent, false)
	center.add_child(packet)
	var hint := S.label("Ta recrue se dévoile…" if employees.size() == 1 else "Tes recrues se dévoilent…", 12, M.SOFT)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -24 * D
	_make_footer()
	notice = S.label("Ouverture du pack", 13, M.TEXT, M.POPPINS_SEMI, true)
	_footer.add_child(notice)
	primary = action("Passer l’animation", show_results)
	_footer.add_child(primary)
	if bool(_settings.get_value("reduced_motion")) or (OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))):
		show_results()
		return
	primary.grab_focus.call_deferred()
	var duration: float = [2.1, 2.35, 2.7][tier]
	_tween = create_tween().set_parallel(true)
	_tween.tween_method(func(t: float) -> void:
		mat.set_shader_parameter("phase", t)
		packet.pivot_offset = packet.size / 2
		packet.scale = Vector2.ONE * lerpf(0.88, 1.0 + 0.025 * tier, smoothstep(0, 0.6, t))
		packet.position.y = (_stage.size.y - packet.size.y) * 0.5 + lerpf(12.0, -6.0, smoothstep(0, 0.7, t)) * D
		var seal := packet.get_node("Seal") as Control
		seal.position.y = -10 * D * smoothstep(0.55, 0.85, t)
		seal.modulate.a = 1.0 - smoothstep(0.55, 0.9, t)
		packet.modulate.a = (0.25 + 0.75 * smoothstep(0, 0.15, t)) * (1.0 - smoothstep(0.84, 1.0, t)), 0.0, 1.0, duration)
	_tween.chain().tween_callback(show_results)


func _motion(key: String) -> void:
	if key == "reduced_motion" and bool(_settings.get_value(key)):
		show_results()


func _packet(accent: Color, miniature: bool) -> Panel:
	var pkt := Panel.new()
	var phone := UiTheme.phone_layout()
	pkt.custom_minimum_size = (Vector2(82, 108) if miniature else (Vector2(106, 136) if phone else Vector2(128, 165))) * D
	pkt.add_theme_stylebox_override("panel", S.box(M.BAR, accent, 8))
	var inset := Panel.new()
	pkt.add_child(inset)
	inset.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inset.offset_left = 6 * D
	inset.offset_top = 6 * D
	inset.offset_right = -6 * D
	inset.offset_bottom = -6 * D
	inset.add_theme_stylebox_override("panel", S.box(M.CARD, accent.darkened(0.4), 5))
	var seal := ColorRect.new()
	seal.name = "Seal"
	seal.color = Color(accent, 0.65)
	pkt.add_child(seal)
	seal.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	seal.offset_bottom = (5 if miniature else 20) * D
	var center := CenterContainer.new()
	pkt.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := S.col(6)
	center.add_child(v)
	var emblem := S.picture(M.TOKEN, 41 if miniature else 52)
	emblem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(emblem)
	var title := S.label("RECRUE" if miniature else "E M P I R E", 10, accent, M.POPPINS_SEMI)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	if not miniature:
		v.add_child(S.label("RECRUTEMENT", 10, M.SOFT))
	return pkt


func _make_footer() -> void:
	var pad := S.panel(M.BAR, M.LINE, 0, 12, 5)
	body.add_child(pad)
	_footer = S.row(8)
	pad.add_child(_footer)


func show_results() -> void:
	if phase != "opening":
		return
	phase = "result"
	if _tween:
		_tween.kill()
	_stage.hide()
	_stage.queue_free()
	var scroll := S.scroll()
	body.add_child(scroll)
	body.move_child(scroll, 0)
	var center := CenterContainer.new()
	S.expand(center)
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(center)
	var row := GridContainer.new()
	var width := UiTheme.window_size().x * (1.0 if UiTheme.phone_layout() else UiTheme.WINDOW_SHARE)
	row.columns = clampi(int((width-28)/168),1,maxi(1,employees.size()))
	row.add_theme_constant_override("h_separation",6*D)
	row.add_theme_constant_override("v_separation",6*D)
	center.add_child(row)
	for employee: Dictionary in employees:
		row.add_child(_card(employee))
	S.clear(_footer)
	notice = S.label("%d employé%s révélé%s · Meilleur rang %s" % [employees.size(), "s" if employees.size() > 1 else "", "s" if employees.size() > 1 else "", best_rank], 12, M.TEXT, M.POPPINS_MEDIUM, true)
	_footer.add_child(notice)
	if _origin_shop:
		roster_button = action("Voir l’effectif", _finish.bind(true))
		roster_button.name = "ViewRoster"
		_footer.add_child(roster_button)
	primary = action("Continuer", _finish.bind(false), "gold")
	_footer.add_child(primary)
	primary.grab_focus.call_deferred()


func _card(e: Dictionary) -> PanelContainer:
	var color: Color = WorldMapView.RARITY_COLORS.get(str(e.rarity), M.GOLD)
	var card := S.panel(M.BAR, color, 7, 8, 7)
	var space := UiTheme.window_size().x * (1.0 if UiTheme.phone_layout() else UiTheme.WINDOW_SHARE)
	card.custom_minimum_size.x = clampf((space - 28) / employees.size() - 8, 100, 213 if UiTheme.narrow_layout() else 270) * D
	var v := S.col(2)
	card.add_child(v)
	var short_layout := UiTheme.window_size().y <= 370
	var identity: BoxContainer = S.row(4) if short_layout else S.col(2)
	v.add_child(identity)
	var details := S.col(1)
	S.expand(details)
	var portrait_size := 44 if short_layout else (54 if UiTheme.narrow_layout() else 96)
	var person := {"portrait": EmployeeRules.portrait_index(_rules, e), "rarity_color": color, "rarity": e.rarity, "person": e}
	var portrait := EmployeePortrait.make(person, portrait_size * D)
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if short_layout:
		identity.add_child(portrait)
	identity.add_child(details)
	_center_label(details, "Rang " + str(e.rarity), 12, color)
	if not short_layout:
		details.add_child(portrait)
	_center_label(details, str(e.name), 12 if short_layout else 15, M.TEXT)
	EmployeePortrait.link(details.get_child(-1), person)
	_center_label(details, _rules.family_name(e.spec), 11 if short_layout else 12, M.TEXT)
	v.add_child(M.rule())
	for family: String in EmployeeRules.FAMILIES:
		var line := S.row(3)
		v.add_child(line)
		var ample := not UiTheme.narrow_layout()
		line.add_child(S.label(_rules.family_name(family), 13 if ample else 10, M.SOFT, M.POPPINS, true))
		line.add_child(S.label(str(int(e.skills[family])), 14 if ample else 11, color, M.POPPINS_SEMI))
	return card


func _center_label(parent: Control, caption: String, px: int, color: Color) -> void:
	var label := S.label(caption, px, color, M.POPPINS_SEMI, true)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(label)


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


func _exit_tree() -> void:
	if _tween:
		_tween.kill()
