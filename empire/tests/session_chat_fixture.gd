extends RemoteAuthority
## La recette graphique remplace uniquement la session de messagerie, sans ouvrir de connexion.

static func attach(dock: ChatDock) -> void:
	var fixture := new(dock, "")
	fixture.status = "online"
	fixture.username = "Camille"
	fixture.holding_id = 1
	dock.remote = fixture
	dock._display_status(fixture.status)


func chat_request(path: String, _data: Variant = null) -> Dictionary:
	if path == "inbox":
		return {"threads": [], "total": 0}
	if path == "mentions":
		return {"unread": false}
	return {"messages": [], "more": false}
