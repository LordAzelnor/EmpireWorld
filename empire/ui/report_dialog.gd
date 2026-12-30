extends RefCounted
## Signalement d'un joueur ou d'un message, et lecture d'un avis de l'équipe.
## Le serveur vérifie l'auteur et le droit de consulter le message signalé.
## Le client ne transmet jamais une conversation ou une copie du texte.

const LEAST := 3
const MOST := 400


static func _dialog(parent: Node, title: String, subtitle: String) -> NightDialog:
	var layer := CanvasLayer.new()
	layer.layer = 44
	parent.add_child(layer)
	var dialog := NightDialog.new(title, subtitle, 480.0)
	dialog.dismissed.connect(layer.queue_free)
	layer.add_child(dialog)
	return dialog


static func read_notice(parent: Node, item: Dictionary) -> void:
	var dialog := _dialog(parent, str(item.title), "Empire World")
	dialog.fill = func(view: NightDialog) -> void:
		view.body.add_child(NightKit.paragraph(str(item.body), NightKit.px(16.0, 14.0) * view.k, UiNight.TEXT))
		view.add_action("Fermer", "gold", view.dismissed.emit)
	dialog.rebuild()


static func open(parent: Node, remote: RemoteAuthority, holding: int, title: String, message: int = 0) -> void:
	if not is_instance_valid(remote) or remote.holding_id == holding:
		return
	var dialog := _dialog(parent, "Signaler un message" if message > 0 else "Signaler un joueur", title)
	var draft := {"text": "", "status": "", "busy": false, "sent": false}
	dialog.fill = _fill.bind(draft, remote, holding, message)
	dialog.rebuild()


static func _fill(dialog: NightDialog, draft: Dictionary, remote: RemoteAuthority, holding: int, message: int) -> void:
	var k := dialog.k
	if draft.sent:
		dialog.body.add_child(NightKit.paragraph("Ton signalement est transmis. Merci, l’équipe de modération va le lire.", NightKit.px(16.0, 14.0) * k, UiNight.TEXT))
		dialog.add_action("Fermer", "gold", dialog.dismissed.emit)
		return
	dialog.body.add_child(NightKit.paragraph("Seul le message choisi sera joint à ton signalement." if message > 0 else "Ton signalement sera transmis à l’équipe de modération.", NightKit.px(15.0, 13.0) * k))
	var reason := TextEdit.new()
	reason.name = "Reason"
	reason.accessibility_name = "Décris le problème"
	reason.placeholder_text = "Décris le problème…"
	reason.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	reason.custom_minimum_size.y = NightKit.px(150.0, 92.0) * k
	reason.text = draft.text
	reason.editable = not draft.busy
	reason.add_theme_font_override("font", UiNight.font(UiNight.POPPINS))
	reason.add_theme_font_size_override("font_size", roundi(NightKit.px(16.0, 14.0) * k))
	reason.add_theme_color_override("font_color", UiNight.TEXT)
	reason.add_theme_color_override("font_placeholder_color", UiNight.PALE)
	reason.add_theme_color_override("caret_color", UiNight.GOLD)
	for state: String in ["normal", "read_only", "focus"]:
		var face := UiNight.box(UiNight.FIELD, 10.0 * k, 12.0 * k, 10.0 * k)
		if state == "focus":
			face.border_color = UiNight.GOLD
			face.set_border_width_all(maxi(1, roundi(1.5 * k)))
		reason.add_theme_stylebox_override(state, face)
	dialog.body.add_child(reason)
	var status := NightKit.paragraph(draft.status, NightKit.px(14.0, 12.0) * k, UiNight.SOFT)
	status.name = "Status"
	dialog.body.add_child(status)
	dialog.add_action("Annuler", "neutral", dialog.dismissed.emit)
	var send := dialog.add_action("Envoi en cours…" if draft.busy else "Envoyer", "gold", _send.bind(dialog, draft, remote, holding, message))
	send.size_flags_stretch_ratio = 1.8
	var check := func() -> void:
		var count := reason.text.strip_edges().length()
		draft.text = reason.text
		send.disabled = draft.busy or count < LEAST or count > MOST
		if draft.status == "":
			status.text = "Écris de %d à %d caractères." % [LEAST, MOST] if count < LEAST else "%d sur %d caractères" % [count, MOST]
		status.add_theme_color_override("font_color", UiNight.ALERT if count > MOST or draft.status != "" and not draft.busy else UiNight.SOFT)
	reason.text_changed.connect(func() -> void:
		draft.status = ""
		check.call())
	check.call()
	if not draft.busy:
		reason.grab_focus.call_deferred(true)
		reason.set_caret_column.call_deferred(reason.text.length())


static func _send(dialog: NightDialog, draft: Dictionary, remote: RemoteAuthority, holding: int, message: int) -> void:
	if draft.busy:
		return
	draft.busy = true
	draft.status = "Envoi en cours…"
	dialog.rebuild()
	var result := await remote.report_player(holding, str(draft.text).strip_edges(), message)
	if not is_instance_valid(dialog) or not dialog.is_inside_tree():
		return
	draft.busy = false
	draft.status = str(result.get("error", ""))
	draft.sent = not result.has("error")
	dialog.rebuild()
