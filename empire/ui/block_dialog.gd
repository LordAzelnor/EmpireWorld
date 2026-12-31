extends RefCounted
## Bloquer un joueur : le menu « ⋯ » d'un message et la confirmation. La règle est appliquée par le serveur.

const Report := preload("res://empire/ui/report_dialog.gd")
const EFFECT := "Tu ne verras plus ses messages. Il ne pourra plus t’écrire, te demander en ami ni te proposer de contrat, et vous ne serez plus amis."
const LEFT := "Il n’est pas prévenu. Tes contrats en cours avec lui continuent."


## Menu d'un message : signaler ce message, ou bloquer son auteur.
static func menu(parent: Node, remote: RemoteAuthority, holding: int, name: String, message: int) -> void:
	if not is_instance_valid(remote) or remote.holding_id == holding:
		return
	var dialog := Report._dialog(parent, name, "")
	dialog.fill = func(view: NightDialog) -> void:
		var rows := NightKit.Rows.new(view.k)
		view.body.add_child(rows)
		var pick := func(id: String, icon: String, caption: String, go: Callable) -> void:
			var row := NightKit.Row.new(view.k, NightKit.disc(view.k, icon, NightKit.px(44.0, 38.0) * view.k), caption, "")
			row.button.name = id
			row.pressed.connect(func() -> void:
				view.dismissed.emit()
				go.call())
			rows.add_child(row)
		pick.call("Report", "contract", "Signaler ce message", Report.open.bind(parent, remote, holding, name, message))
		pick.call("Block", "lock", "Bloquer ce joueur", confirm.bind(parent, remote, holding, name))
		view.add_action("Fermer", "neutral", view.dismissed.emit)
	dialog.rebuild()


static func confirm(parent: Node, remote: RemoteAuthority, holding: int, name: String) -> void:
	if not is_instance_valid(remote) or remote.holding_id == holding:
		return
	var dialog := Report._dialog(parent, "Bloquer ce joueur ?", name)
	var draft := {"busy": false, "error": ""}
	dialog.fill = func(view: NightDialog) -> void:
		view.body.add_child(NightKit.paragraph(EFFECT, NightKit.px(16.0, 14.0) * view.k, UiNight.TEXT))
		view.body.add_child(NightKit.paragraph(LEFT, NightKit.px(15.0, 13.0) * view.k))
		if draft.error != "":
			view.body.add_child(NightKit.paragraph(draft.error, NightKit.px(14.0, 12.0) * view.k, UiNight.ALERT))
		view.add_action("Annuler", "neutral", view.dismissed.emit)
		var sure := view.add_action("Blocage…" if draft.busy else "Bloquer", "sure", func() -> void:
			draft.busy = true
			view.rebuild()
			var result := await remote.block_request({"peer": holding, "block": true})
			if not is_instance_valid(view) or not view.is_inside_tree():
				return
			draft.busy = false
			draft.error = str(result.get("error", ""))
			if draft.error == "":
				view.dismissed.emit()
			else:
				view.rebuild())
		sure.name = "BlockConfirm"
		sure.disabled = draft.busy
	dialog.rebuild()
