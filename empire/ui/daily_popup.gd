class_name DailyPopup
extends NightPopup
## Petite fenêtre « Récompense du jour », ancrée au calendrier de la carte : la semaine en cases, le contenu du jour choisi, puis
## l'action. Toutes les valeurs viennent de l'autorité ; un lot resté en attente a sa propre case, après les jours du cycle.

signal action_pressed(id: String)

const STATES := ["Reçu", "Disponible", "À venir"]

var selected := -1
var claim: Button
var _model := {}


func _init(anchor: Control, hud: Hud) -> void:
	super("Récompense du jour", 520.0, anchor, hud)
	beside = true


func title_text() -> String:
	return _title


## Aucun tirage dans l’aperçu. Les rangs sont ceux qu’autorise le moteur
## pour le lot figé du jour, même si le calendrier vient d’être republié.
static func describe(rs: Ruleset, items: Array) -> Dictionary:
	var groups := {}
	for gift: Dictionary in items:
		var detail := WorldRewards.summary(rs, [gift])
		var title := ""
		match gift.kind:
			"resource": title = "Produits"
			"person": title = "Employés"
			"pack":
				title = "Packs"
				var ranks := EmployeeRules.premium_weights(rs, gift.allowed).keys()
				var n := int(gift.get("qty", 1))
				var count := "%d recrues" % n if n > 1 else "1 recrue"
				if ranks.is_empty():
					detail = "Tirage indisponible"
				elif ranks.size() == 1:
					detail = "%s · rang %s garanti" % [count, ranks[0]]
				else:
					detail = "%s · tirage parmi les rangs %s" % [count, ", ".join(ranks)]
			"ducats":
				title = "Monnaies"
				detail += " ducats"
			"tokens": title = "Monnaies"
			"xp": title = "Expérience"
			"energy", "full": title = "Énergie"
			"boost": title = "Bonus"
			_: title = "Autres"
		if not groups.has(title):
			groups[title] = []
		groups[title].append(detail)
	var summary := WorldRewards.summary(rs, items)
	var line := "%d cadeaux" % items.size() if items.size() > 1 else ("Pack de recrues" if groups.has("Packs") else summary)
	return {"summary": summary, "line": line, "groups": groups, "face": _face(items)}


## Image et nombre d'une case, d'après le premier cadeau du lot : [pièce ou pictogramme, texte court].
static func _face(items: Array) -> Array:
	if items.is_empty():
		return []
	var gift: Dictionary = items[0]
	var n := int(gift.get("qty", 1))
	var text := "+%d" % (items.size() - 1) if items.size() > 1 else ""
	match gift.kind:
		"ducats": return [NightKit.DUCAT, UiNight.short_number(n / 100) + text]
		"tokens": return [NightKit.TOKEN, str(n) + text]
		"resource": return ["stocks", "×%d" % n + text]
		"person", "pack": return ["people", "×%d" % n + text]
		"xp": return ["trophy", "+%d XP" % n if text.is_empty() else "%d XP" % n + text]
		"energy": return ["bolt", "+%d" % n if text.is_empty() else str(n) + text]
		"full": return ["bolt", "Plein" + text]
		"boost": return ["bolt", "+%d %%" % n]
	return ["trophy", str(items.size())]


func update_view(model: Dictionary) -> void:
	if _model == model:
		return
	_model = model
	if selected < 0 or selected >= _model.days.size():
		selected = _model.current
	if is_instance_valid(body):
		_redraw()


func _redraw() -> void:
	var kept := get_viewport().gui_get_focus_owner()
	var held := str(kept.name) if kept != null and panel.is_ancestor_of(kept) else ""
	NightWindow.clear_box(body)
	NightWindow.clear_box(foot)
	_fill(_k)
	if not held.is_empty():
		var again := panel.find_child(held, true, false) as Button
		(again if again != null and not again.disabled else _close).grab_focus(true)


func _fill(k: float) -> void:
	if _model.is_empty():
		return
	var streak := int(_model.streak)
	set_subtitle("%d jour%s de suite. Reviens demain pour continuer." % [streak, "s" if streak > 1 else ""])
	var cells := GridContainer.new()
	cells.name = "Days"
	cells.columns = 7
	for way: String in ["h_separation", "v_separation"]:
		cells.add_theme_constant_override(way, roundi(NightKit.px(8.0, 5.0) * k))
	body.add_child(cells)
	for i in _model.days.size():
		cells.add_child(_cell(i, k))
	var day: Dictionary = _model.days[selected]
	body.add_child(NightKit.gap(NightKit.px(14.0, 8.0) * k))
	if UiNight.phone() and day.groups.is_empty():   # une phrase : l'action reste sous les yeux sans défiler
		var words := "%s, %s : %s ducats" % [_day_name(selected), STATES[int(day.state)].to_lower(), day.cash]
		if int(day.xp) > 0:
			words += ", +%d XP" % int(day.xp)
		if day.energy:
			words += ", réserve d’énergie pleine"
		var line := NightKit.paragraph(words + ".", 13.0 * k)
		line.name = "Detail"
		body.add_child(line)
	else:
		_facts(day, k)
	if _model.error != "":
		var wrong := NightKit.paragraph(_model.error, 13.0 * k, UiNight.ALERT)
		wrong.name = "Error"
		body.add_child(wrong)
	var open := int(day.state) == 1
	var caption := "Recevoir le lot" if day.has("day") or not day.groups.is_empty() else "Recevoir %s ducats" % day.cash
	if not open:
		caption = "Déjà reçu" if int(day.state) == 0 else "Disponible plus tard"
	elif _model.pending:
		caption = "Envoi en cours…"
	claim = UiNight.button(caption, "gold" if open else "neutral", k, action_pressed.emit.bind("daily_retry:" + str(day.day) if day.has("day") else "claim"))
	claim.name = "Claim"
	claim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	claim.disabled = not open or _model.pending
	if int(day.state) == 2:
		claim.tooltip_text = "Reviens chaque jour pour arriver à cette case."
	foot.add_child(claim)
	foot.show()


func _facts(day: Dictionary, k: float) -> void:
	var detail := NightKit.Facts.new(k)
	detail.name = "Detail"
	body.add_child(detail)
	detail.add(_day_name(selected), STATES[int(day.state)] if not day.has("day") else "En attente", UiNight.GOLD_LIGHT if int(day.state) == 1 else UiNight.SOFT)
	if day.groups.is_empty():
		detail.add("Ducats", day.cash, UiNight.TEXT, NightKit.DUCAT)
		if int(day.xp) > 0:
			detail.add("Expérience", "+%d XP" % int(day.xp))
		if day.energy:
			detail.add("Énergie", "réserve pleine")
	else:
		for category: String in day.groups:
			var lots: Array = day.groups[category]
			var single: bool = lots.size() == 1 and str(lots[0]).length() < 26
			detail.add(category, str(lots[0]) if single else "")
			if not single:
				detail.add_child(NightKit.paragraph("\n".join(lots), NightKit.px(14.0, 13.0) * k, UiNight.TEXT))


func _day_name(i: int) -> String:
	var day: Dictionary = _model.days[i]
	if day.has("day"):
		var parts := str(day.day).split("-")
		return "Lot du %s/%s" % [parts[2], parts[1]] if parts.size() == 3 else str(day.day)
	return "Jour %d" % (i + 1)


## Une case : jour, image, nombre. L'état se lit sans la couleur : coche si reçu, cadre si disponible, image pâle si à venir.
func _cell(i: int, k: float) -> Button:
	var day: Dictionary = _model.days[i]
	var state := int(day.state)
	var small := UiNight.phone()
	var made := Button.new()
	made.name = "Day%d" % (i + 1)
	made.accessibility_name = "%s, %s, %s" % [_day_name(i), STATES[state].to_lower(), day.line if day.line != "" else "%s ducats" % day.cash]
	made.tooltip_text = made.accessibility_name
	made.custom_minimum_size.y = (68.0 if small else 92.0) * k
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var fills := {"normal": 0.07 if i == selected else 0.03, "hover": 0.09, "pressed": 0.12, "hover_pressed": 0.12}
	for look: String in fills:
		var face := UiNight.box(Color(1, 1, 1, fills[look]), 10.0 * k)
		if state == 1 or i == selected:
			face.border_color = UiNight.GOLD if state == 1 else Color(UiNight.SOFT, 0.5)
			face.set_border_width_all(maxi(1, roundi((1.6 if state == 1 else 1.0) * k)))
		made.add_theme_stylebox_override(look, face)
	made.add_theme_stylebox_override("focus", UiNight.focus(k, 10.0 * k))
	made.pressed.connect(func() -> void:
		selected = i
		_redraw())
	var stack := NightKit.column(NightKit.px(5.0, 3.0) * k)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	made.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tint := UiNight.PALE if state == 0 else (UiNight.GOLD_LIGHT if state == 1 else UiNight.SOFT)
	var head := NightKit.line(_day_name(i) if not day.has("day") else _day_name(i).trim_prefix("Lot du "), 12.0 * k, tint)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(head)
	var face: Array = day.get("face", [])
	if face.is_empty():
		face = [NightKit.DUCAT, day.short]
	var side := (24.0 if small else 32.0) * k
	var image: Control
	if state == 0:
		image = UiNight.icon("checks", side * 0.85, UiNight.MAKE)
	elif face[0] is String:
		image = UiNight.icon(face[0], side * 0.85, UiNight.GOLD)
	else:
		image = NightKit.picture(face[0], side)
	image.custom_minimum_size.y = side
	image.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(image)
	var amount := NightKit.line(str(face[1]), 13.0 * k, UiNight.PALE if state == 0 else UiNight.TEXT, UiNight.SEMI)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(amount)
	if state == 2:
		image.modulate.a = 0.75
	return made
