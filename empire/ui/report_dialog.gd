extends RefCounted

## Le serveur vérifie l'auteur et le droit de consulter le message signalé.
## Le client ne transmet jamais une conversation ou une copie du texte.
static func _dialog(parent: Node, title: String, subtitle: String) -> ScreenModal:
	var layer := CanvasLayer.new()
	layer.layer = 44
	parent.add_child(layer)
	var dialog := ScreenModal.new()
	layer.add_child(dialog)
	dialog.setup(title,"",subtitle,null)
	dialog._cash.get_parent().get_parent().hide()
	dialog._tokens.get_parent().get_parent().hide()
	dialog.set_tabs([],"")
	dialog.set_footer_visible(true)
	dialog.closed.connect(layer.queue_free)
	return dialog


static func read_notice(parent: Node, item: Dictionary) -> void:
	var dialog := _dialog(parent, str(item.title), "Empire World")
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	UiTheme.touch_scroll(scroll)
	dialog.body.add_child(scroll)
	var message := ScreenModal.text(str(item.body),18)
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	message.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	scroll.add_child(message)
	dialog.add_footer_button("Fermer","primary",dialog.closed.emit)


static func open(parent: Node, remote: RemoteAuthority, holding: int, title: String, message: int = 0) -> void:
	if not is_instance_valid(remote) or remote.holding_id==holding:
		return
	var dialog := _dialog(parent, "Signaler un message" if message>0 else "Signaler un joueur", title)
	var note := ScreenModal.text("Seul le message choisi sera joint à votre signalement." if message>0 else "Votre signalement sera transmis à l’équipe de modération.",16)
	note.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	dialog.body.add_child(note)
	var reason := TextEdit.new()
	reason.placeholder_text="Décrivez le problème…"
	reason.wrap_mode=TextEdit.LINE_WRAPPING_BOUNDARY
	reason.size_flags_vertical=Control.SIZE_EXPAND_FILL
	reason.add_theme_font_size_override("font_size",ScreenModal.fs(17))
	dialog.body.add_child(reason)
	var send := dialog.add_footer_button("Envoyer","primary",_send.bind(dialog,reason,remote,holding,message))
	send.disabled=true
	dialog.set_status("3 à 400 caractères")
	reason.text_changed.connect(func() -> void:
		var n := reason.text.strip_edges().length()
		send.disabled = n<3 or n>400
		dialog.set_status("%d / 400" % n))
	reason.grab_focus.call_deferred()


static func _send(dialog: ScreenModal, reason: TextEdit, remote: RemoteAuthority, holding: int, message: int) -> void:
	if not reason.editable:
		return
	reason.editable=false
	dialog.set_status("Envoi en cours…")
	var result := await remote.report_player(holding,reason.text.strip_edges(),message)
	if not is_instance_valid(dialog) or not dialog.is_inside_tree():
		return
	if result.has("error"):
		reason.editable=true
		dialog.set_status(str(result.error))
		return
	dialog.clear_footer()
	dialog.set_status("Signalement transmis")
	dialog.add_footer_button("Fermer","primary",dialog.closed.emit)
