extends Control
## Écran de démarrage de la phase 0 : vérifie que le projet démarre en paysage, que les
## données se chargent sans erreur et que la chaîne commande -> autorité -> événement
## fonctionne. Sera remplacé par le menu principal et la carte du monde.

var _label: Label


func _ready() -> void:
	var background := ColorRect.new()
	background.color = Color(0.09, 0.11, 0.16)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 32)
	add_child(_label)

	EventBus.subscribe("Pong", _on_pong)
	_refresh("en attente")
	var result: CommandResult = Authority.submit(GameCommand.make("Ping", {"echo": "ok"}))
	if not result.accepted:
		_refresh("rejeté : " + result.reason_code)


func _on_pong(_event: GameEvent) -> void:
	_refresh("OK")


func _refresh(authority_status: String) -> void:
	var rs: Ruleset = DataRegistry.ruleset
	var lines: PackedStringArray = PackedStringArray()
	lines.append("EMPIRE WORLD")
	lines.append("Phase 0 — fondations")
	lines.append("")
	if rs.errors.is_empty():
		lines.append("Données : OK (%d raretés, %d familles)" % [rs.rarities.size(), rs.families.size()])
	else:
		lines.append("Données : %d erreur(s)" % rs.errors.size())
		for message in rs.errors:
			lines.append("  - " + message)
	lines.append("Temps : x%s, un tick toutes les %s s réelles" % [str(rs.time_scale()), str(GameClock.tick_real_seconds())])
	lines.append("Autorité locale : " + authority_status)
	_label.text = "\n".join(lines)
