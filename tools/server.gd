extends SceneTree
## Serveur de monde headless (processus permanent). Il n'a PAS d'accès réseau public : il n'écoute que sur la boucle locale et
## n'obéit qu'au service Node (passerelle HTTPS/WSS + PostgreSQL), qui lui transmet des opérations au format JSON, une par ligne.
##   godot --headless --path . --script res://tools/server.gd -- --port 47001 [--seed 2026] [--bind 127.0.0.1]
## Aucune règle n'est écrite ici : tout vit dans WorldHost et dans les règles du dépôt (empire/core).

const DEFAULT_PORT: int = 47001
const AdminWorld = preload("res://empire/server/admin_world.gd")
const ServiceWorld = preload("res://empire/server/service_world.gd")

var _tcp := TCPServer.new()
var _peer: StreamPeerTCP = null
var _buf := PackedByteArray()
var _migration_blocked := false
var _host: WorldHost
var _seed: int = 2026
var _test_controls: bool = false   # --test-controls : opérations réservées aux tests automatisés (jamais en production)


func _initialize() -> void:
	var port: int = DEFAULT_PORT
	var bind: String = "127.0.0.1"
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--port":
				i += 1
				port = int(args[i])
			"--seed":
				i += 1
				_seed = int(args[i])
			"--bind":
				i += 1
				bind = args[i]
			"--test-controls":
				_test_controls = true
		i += 1
	var rs: Ruleset = Ruleset.load_from_dir()
	if not rs.errors.is_empty():
		push_error("Données invalides : %s" % str(rs.errors))
		quit(2)
		return
	_host = WorldHost.new(rs, _seed)
	var err: int = _tcp.listen(port, bind)
	if err != OK:
		push_error("Écoute impossible sur %s:%d (erreur %d)" % [bind, port, err])
		quit(3)
		return
	print("SERVER_READY port=%d seed=%d parcels=%d" % [port, _seed, (_host.world["parcels"] as Array).size()])


func _process(_delta: float) -> bool:
	if _tcp.is_connection_available():
		if _peer != null:
			_peer.disconnect_from_host()   # un seul client : la passerelle ; une nouvelle connexion remplace l'ancienne
		_peer = _tcp.take_connection()
		_buf = PackedByteArray()
	if _peer == null:
		return false
	_peer.poll()
	if _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		_peer = null
		return false
	var n: int = _peer.get_available_bytes()
	if n > 0:
		var got: Array = _peer.get_data(n)
		if int(got[0]) == OK:
			_buf.append_array(got[1])
	while true:
		var nl: int = _buf.find(10)
		if nl < 0:
			break
		var line: String = _buf.slice(0, nl).get_string_from_utf8()
		_buf = _buf.slice(nl + 1)
		if line.strip_edges() != "":
			_handle(line)
	return false


func _reply(rid: Variant, body: Dictionary) -> void:
	body["rid"] = rid
	if _peer != null:
		_peer.put_data((JSON.stringify(body) + "\n").to_utf8_buffer())


func _handle(line: String) -> void:
	var parsed: Variant = JSON.parse_string(line)
	if typeof(parsed) != TYPE_DICTIONARY:
		_reply(null, {"ok": false, "error": "bad_json"})
		return
	var req: Dictionary = parsed
	var rid: Variant = req.get("rid")
	if _migration_blocked and req.get("op") not in ["reset", "hello", "validate_legacy_atlas"]:
		_reply(rid, {"ok": false, "error": "migration_blocked"})
		return
	match str(req.get("op", "")):
		"hello":
			_reply(rid, {"ok": true, "protocol": 2, "partial_clock": true, "resale_pricing": 2, "atlas_version": ParcelAtlas.VERSION, "default_parcels": ParcelAtlas.COUNT, "seed": _seed, "tick": _host.tick, "parcels": (_host.world["parcels"] as Array).size(), "holdings": _host.engines.size()})
		"validate_legacy_atlas":
			var collision := ParcelAtlas.legacy_collision(_seed)
			_reply(rid, {"ok": collision.is_empty(), "error": collision})
		"reset":   # Node recharge tout le monde (démarrage du service, reconnexion)
			var rs: Ruleset = Ruleset.load_from_dir()
			var world := _host.world
			if req.has("atlas"):
				var atlas: Dictionary = req.atlas
				if not ParcelAtlas.valid_plan(atlas.get("retired"), int(atlas.get("parcel_count", 0))):
					_reply(rid, {"ok": false, "error": "atlas_incompatible"})
					return
				world = ParcelAtlas.world(_seed, atlas.retired)
			var candidate := WorldHost.new(rs, _seed, world)
			candidate.tick_milliseconds = maxi(1, int(req.get("tick_ms", 3600000)))
			candidate.set_tick(int(req.get("tick", 0)))
			for lid in req.get("junior_hires", []):
				candidate.recruited_juniors.append(int(lid))
			for row: Dictionary in req.get("free_staff", []):
				candidate.free_staff[int(row.id)] = GameState._employee_from(row.employee)
			var investments := {}
			for rows in req.get("holdings", []):
				var issue := candidate.load_holding(rows)
				if not issue.is_empty():
					_reply(rid, {"ok": false, "error": "migration_blocked", "detail": issue, "holding_id": rows.holding_id})
					_migration_blocked = true
					return
				if rows.holding.founded and int(rows.extra.get("investment_schema", 0)) < 1:
					var state: GameState = candidate.engines[int(rows.holding_id)].state
					investments[str(int(rows.holding_id))] = HoldingCodec.investments(state)
			if req.has("records") or not _host.rs.published.is_empty():
				for a: LocalAuthority in candidate.engines.values():
					AdminWorld.snapshot_orders(a)
				WorldContent.apply(rs,req.get("records",[]),true)
				for a: LocalAuthority in candidate.engines.values():
					WorldContent.reconcile_lines(rs,a.state)
			_host = candidate
			_migration_blocked = false
			_reply(rid, {"ok": true, "holdings": candidate.engines.size(), "investments":investments, "tick": candidate.tick, "deadlines":candidate._deadlines_of(candidate.holding_ids())})
		"admin_catalog":
			_reply(rid,{"ok":true,"catalog":AdminWorld.baseline(Ruleset.load_from_dir())})
		"admin_staff":
			_reply(rid, AdminWorld.staff(_host))
		"admin_preview":
			_reply(rid,AdminWorld.preview(_host,req))
		"admin_apply":
			_reply(rid,AdminWorld.apply(_host,req))
		"service_apply":
			_reply(rid, ServiceWorld.apply(_host, req))
		"ensure":
			_host.ensure_holding(int(req["holding_id"]))
			_reply(rid, {"ok": true})
		"command":
			_host.online_since = req.get("online_since", {})
			var out: Dictionary = _host.process_command(int(req["holding_id"]), req.get("command", {}), int(req.get("elapsed_ms", -1)))
			out["ok"] = not out.has("error")
			_reply(rid, out)
		"advance_partial":
			_host.online_since = req.get("online_since", {})
			_host.epoch_ms = int(req["epoch_ms"])
			var part := _host.advance_partial(req["ids"], int(req["elapsed_ms"]))
			part.ok = not part.has("error")
			_reply(rid, part)
		"advance":
			_host.online_since = req.get("online_since", {})
			_host.epoch_ms = int(req.get("epoch_ms", 0))
			var out2: Dictionary = _host.advance_to(int(req["target"]), int(req.get("max", WorldHost.MAX_CATCHUP_TICKS)))
			out2["ok"] = not out2.has("error")
			_reply(rid, out2)
		"view":
			_reply(rid, {"ok": true, "state": _host.view(int(req["holding_id"])), "tick": _host.tick, "deadlines": _host.deadlines_of(int(req["holding_id"]))})
		"confirm":
			var ok := _host.confirm(int(req["token"]))
			var response := {"ok":ok}
			if ok and req.get("refresh_deadlines",false):
				response.deadlines = _host._deadlines_of(_host.holding_ids())
			_reply(rid, response)
		"revert":
			_reply(rid, {"ok": _host.revert(int(req["token"]))})
		"pick_parcels":   # tests : parcelles peu chères d'une famille, hors liste d'exclusion
			if not _test_controls:
				_reply(rid, {"ok": false, "error": "test_controls_disabled"})
				return
			var ids: Array = []
			var prices: Array = []
			var skip: Array = []
			for sk in req.get("skip", []):   # JSON → flottants : on compare en entiers
				skip.append(int(sk))
			for p in _host.world["parcels"]:
				var d: Dictionary = p
				if ids.size() >= int(req.get("count", 1)):
					break
				if ["G", "H"].has(str(d["rarity"])) and str(d["family"]) == str(req.get("family", "agriculture")) and str(d["family2"]) == "" and not skip.has(int(d["id"])):
					ids.append(int(d["id"]))
					prices.append(_host.rs.purchase_price(d, clampi(int(req.get("owned", 0)), 0, _host.world.parcels.size())))
			_reply(rid, {"ok": true, "ids": ids, "prices": prices})
		"shutdown":
			_reply(rid, {"ok": true})
			quit(0)
		_:
			_reply(rid, {"ok": false, "error": "unknown_op"})
