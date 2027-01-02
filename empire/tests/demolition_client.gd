extends SceneTree
## Devis sur l'instantané issu de /v1/sync. L'option send exerce la reprise
## du protocole HTTP sur le seul serveur local de recette.
const Demolition := preload("res://empire/core/game/demolition.gd")
const Materials := preload("res://empire/core/game/work_materials.gd")
const Auction := preload("res://empire/core/game/parcel_auction.gd")

class InterruptedClient extends RemoteAuthority:
	var lost := false

	func _sync(after: int, emit_events: bool) -> bool:
		if emit_events and not lost:
			lost = true
			return false
		return await super._sync(after, emit_events)


func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var body: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var rs := Ruleset.load_from_dir()
	WorldContent.apply(rs, body.state.get("published", []), true)
	var st := GameState.from_dict(body.state)
	var q := Demolition.quote(rs, st, int(body.pid), int(body.slot), body.service, null, body.get("replacement", ""))
	var sale := Auction.preview(rs, st, int(body.pid))
	var result := {"quote":q, "confirmation":Demolition.confirmation(q), "sale":sale}
	if body.has("work"):
		var work: Dictionary = body.work
		var terms := Materials.site(rs, st, work)
		if terms.reason == "":
			work.merge({"work_quote":terms.stamp, "target":terms.target, "cost":terms.cost,
				"epoch":st.plot_state(int(body.pid)).get("epoch",0)})
			result.work = work
	if body.has("send"):
		if not str(body.send.url).begins_with("http://127.0.0.1:"):
			quit(1)
			return
		var remote := InterruptedClient.new(root, body.send.url)
		var auth := await remote.login(body.send.user, "motdepasse-test")
		if not auth.ok:
			quit(1)
			return
		var cmd := GameCommand.make("DemolishBuilding", result.confirmation)
		remote.submit_async(cmd, func(res: CommandResult) -> void:
			result.accepted = res.accepted
			result.replayed = res.replayed
			result.sentId = cmd.command_id
			var current := GameState.from_dict(remote.snapshot())
			result.empty = current.hq_at(int(body.pid), int(body.slot)).is_empty())
		while not result.has("accepted"):
			await process_frame
		remote.dispose()
	var output := FileAccess.open(args[1], FileAccess.WRITE)
	output.store_string(JSON.stringify(result))
	output.close()
	quit()
