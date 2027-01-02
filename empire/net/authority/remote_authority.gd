class_name RemoteAuthority
extends GameAuthority
## Autorité distante : le client d'un monde persistant. Elle ne décide de rien.
##   - les commandes partent en HTTPS (FIFO, une à la fois, `command_id` stable : un réessai ne duplique jamais) ;
##   - le résultat (accepté / refusé + motif) revient par HTTPS ; l'état affiché est TOUJOURS le dernier état validé par le serveur ;
##   - les événements en direct arrivent par WSS, après validation en base ; à la reconnexion, le curseur rattrape les manquants
##     (ou donne un état neuf si le trou est trop grand) ;
##   - l'heure de jeu suit l'horloge du serveur (décalage mesuré), pas celle du téléphone.
## Le reste du jeu (main.gd, HUD, écrans) ne sait pas qu'elle est distante : même interface que LocalAuthority.

signal status_changed(status: String)     # "offline" | "online" | "reconnecting"
signal pending_changed(count: int)        # commandes envoyées ou en file, sans réponse définitive
signal chat_event(event: Dictionary)
signal chat_connected()
signal friends_changed()
signal friend_snapshot(relations: Array)
signal blocks_changed()
var blocked: Dictionary = {}      # joueurs que je bloque : société → { id, username, name }
var _friend_seq := 0
var _friend_applied := 0
signal form_closed()
signal verification_required()
signal account_changed()
signal empire_tokens_changed(count: int)
signal profiles_changed()
signal update_required()                  # version du jeu trop ancienne pour ce monde
signal session_lost()                     # le serveur refuse la session (expirée) : il faut se reconnecter

const BACKOFF_S: Array = [1.0, 2.0, 4.0, 8.0, 15.0]
const PING_EVERY_S: float = 20.0
const SILENCE_LIMIT_S: float = 60.0
const MAX_REPLAYED_EVENTS: int = 30       # au retour d'une longue absence, on ne rejoue en notifications que les plus récents

var net: RemoteNet
var base_url: String = ""
var token: String = ""
var username: String = ""
var account: Dictionary = {}
var profiles: Dictionary = {}
var _profile_revision := 0
var _form_active := false
var auction_notices: Array = []
var holding_id: int = 0
var status: String = "offline"
var world_seed: int = 2026
var _retired: Variant = null
var server_version: String = ""   # lus dans /v1/world : affichés dans Paramètres → Général
var server_build: String = ""
var cursor: int = 0
var deadlines: Array = []                 # [{kind, ref, due_tick, due_at_ms}] reçues du serveur
var last_error: String = ""

var _host: Node
var _rs: Ruleset
var _world: Dictionary = {}
var _snapshot: Dictionary = {}
var _calc: LocalAuthority                 # simple calculatrice des taux (aucune décision) alimentée par le dernier état validé
var _tick: int = 0
var _epoch_ms: float = 0.0
var _tick_ms: float = 3600000.0
var _offset_s: float = 0.0                # heure du serveur − heure locale (secondes)
var _queue: Array = []
var _running: bool = false
var _emitted_seq: int = 0
var _live: bool = false                   # on veut une connexion WSS
var _ws_ready: bool = false               # WSS ouverte ET authentifiée (premier « update » reçu)
var _reconnect_attempt: int = 0
var _last_message_s: float = 0.0
var _ping_timer: Timer
var _disposed: bool = false


func _init(host: Node, p_base_url: String) -> void:
	_host = host
	base_url = p_base_url.rstrip("/")
	net = RemoteNet.new()
	net.base_url = base_url
	host.add_child(net)
	net.ws_opened.connect(_on_ws_opened)
	net.ws_closed.connect(_on_ws_closed)
	net.ws_text.connect(_on_ws_text)
	net.outdated.connect(_refuse_version)
	_ping_timer = Timer.new()
	_ping_timer.wait_time = PING_EVERY_S
	_ping_timer.one_shot = false
	_ping_timer.timeout.connect(_on_ping_timer)
	host.add_child(_ping_timer)


## Le direct s'arrête : inutile de se reconnecter avec une version refusée.
func _refuse_version() -> void:
	_live = false
	net.close_ws()
	_ping_timer.stop()
	update_required.emit()


func dispose() -> void:
	_disposed = true
	_live = false
	net.close_ws()
	_ping_timer.stop()
	net.queue_free()
	_ping_timer.queue_free()


# --- Session -----------------------------------------------------------------------------------

## Connecte (ou crée) un compte et charge l'état validé. Retourne { ok, error }. Aucune écriture locale.
func login(p_username: String, password: String, create: bool = false, registration: Dictionary = {}) -> Dictionary:
	var w: Dictionary = await net.request(HTTPClient.METHOD_GET, "/v1/world")
	if bool(w["net_error"]) or int(w["status"]) != 200:
		last_error = "server_unreachable"
		return {"ok": false, "error": last_error}
	var wj: Dictionary = w["json"]
	if int(wj.get("protocol", 0)) != 2:
		last_error = "protocol_incompatible"
		_refuse_version()
		return {"ok": false, "error": last_error}
	if not _accept_atlas(wj):
		last_error = "atlas_incompatible"
		return {"ok": false, "error": last_error}
	world_seed = int(wj.get("seed", 2026))
	server_version = str(wj.get("version", ""))
	server_build = str(wj.get("build", ""))
	_read_clock(wj)
	var body := registration.duplicate()
	body["username"] = p_username
	body["password"] = password
	var r: Dictionary = await net.request(HTTPClient.METHOD_POST, "/v1/auth/register" if create else "/v1/auth/login", body)
	if bool(r["net_error"]):
		last_error = "server_unreachable"
		return {"ok": false, "error": last_error}
	var rj: Dictionary = r["json"]
	if int(r["status"]) != 200 and int(r["status"]) != 201:
		last_error = str(rj.get("error", "http_%d" % int(r["status"])))
		return {"ok": false, "error": last_error}
	account = rj.get("account", {})
	token = str(rj.get("token", ""))
	username = str(rj.get("username", p_username))
	holding_id = int(rj.get("holding_id", 0))
	cursor = 0
	_tick = 0
	_emitted_seq = 0
	if account.get("blocked", false):
		return {"ok":true}
	var ok: bool = await _sync(-1, false)   # -1 : état neuf + curseur, sans rejouer l'historique
	if not ok:
		last_error = "server_unreachable"
		return {"ok": false, "error": last_error}
	return {"ok": true, "error": ""}


## Version des conditions à accepter pour créer un compte. Le joueur, lui, les accepte dans le formulaire du serveur.
func terms_version() -> String:
	var r := await net.request(HTTPClient.METHOD_GET, "/v1/terms")
	return str(r.json.get("version", "")) if int(r.status) == 200 else ""


func refresh_account() -> Dictionary:
	var result := await net.request(HTTPClient.METHOD_GET, "/v1/account", null, token)
	if int(result.status) != 200:
		return {"ok":false,"error":"unauthorized" if int(result.status) == 401 else "server_unreachable"}
	account = result.json
	username = str(account.username)
	holding_id = int(account.holding_id)
	account_changed.emit()
	return {"ok":true}


## Mondes proposés par ce serveur (voir ServerPicker). Vide si le serveur ne connaît pas encore cette liste ou ne répond pas.
func list_worlds() -> Array:
	var r := await net.request(HTTPClient.METHOD_GET, "/v1/worlds", null, token)
	var list: Variant = r.json.get("worlds")
	return list if int(r.status) == 200 and typeof(list) == TYPE_ARRAY else []


## Entre dans un autre monde avec le même compte : une société neuve y est créée. Retourne { ok, error }.
func join_world(url: String) -> Dictionary:
	var other := RemoteNet.new()
	other.base_url = url
	_host.add_child(other)
	var r := await other.request(HTTPClient.METHOD_POST, "/v1/worlds/join", {}, token)
	other.queue_free()
	if int(r.status) == 200:
		return {"ok": true, "error": ""}
	return {"ok": false, "error": "server_unreachable" if bool(r.net_error) else str(r.json.get("error", "http_%d" % int(r.status)))}


## Vitesse du monde : ×1 quand une heure de jeu dure une heure réelle.
func speed() -> float:
	return 3600000.0 / maxf(_tick_ms, 1.0)


func _accept_atlas(meta: Dictionary) -> bool:
	if int(meta.get("atlas_version", 0)) != ParcelAtlas.VERSION or not ParcelAtlas.valid_plan(meta.get("retired"), int(meta.get("parcel_count", 0))):
		return false
	_retired = meta.retired
	return true


## Change l'avatar du compte (1 à 100, ou 0 pour le retirer) ; le serveur valide et prévient les autres joueurs. Retourne { ok, error }.
func set_avatar(avatar: int) -> Dictionary:
	var r := await net.request(HTTPClient.METHOD_POST, "/v1/account/update", {"field": "avatar", "value": null if avatar == 0 else avatar}, token)
	if int(r.status) != 200:
		return {"ok": false, "error": str(r.json.get("error", "server_unreachable")) if r.json is Dictionary else "server_unreachable"}
	account = r.json
	account_changed.emit()
	refresh_profiles()
	return {"ok": true, "error": ""}


func open_account_form(mode: String) -> Dictionary:
	if _form_active:
		return {"error":"Un formulaire est déjà ouvert."}
	_form_active = true
	var portal := AccountPortal.new()
	_host.add_child(portal)
	var result := await portal.run(self, mode)
	portal.free()
	_form_active = false
	form_closed.emit()
	return result


func refresh_profiles() -> void:
	_profile_revision += 1
	var rev := _profile_revision
	var r := await net.request(HTTPClient.METHOD_GET, "/v1/profiles", null, token)
	if rev != _profile_revision or int(r.status) != 200:
		return
	var fresh := {}
	for entry: Dictionary in r.json.get("profiles", []):
		var id := int(entry.id)
		fresh[id] = entry
	profiles = fresh
	profiles_changed.emit()


## Après une nouvelle connexion (session expirée) : rouvre le direct avec la nouvelle session.
func resume_live() -> void:
	if _live:
		_reconnect_attempt = 0
		net.open_ws()


## Reprend une session déjà ouverte (jeton gardé sur l'appareil) : pas de mot de passe à ressaisir. Retourne { ok, error } ;
## error = "unauthorized" (session expirée : écran de connexion) ou "server_unreachable".
func resume(p_username: String, p_token: String) -> Dictionary:
	var w: Dictionary = await net.request(HTTPClient.METHOD_GET, "/v1/world")
	if bool(w["net_error"]) or int(w["status"]) != 200:
		last_error = "server_unreachable"
		return {"ok": false, "error": last_error}
	var wj: Dictionary = w["json"]
	if int(wj.get("protocol", 0)) != 2:
		last_error = "protocol_incompatible"
		_refuse_version()
		return {"ok": false, "error": last_error}
	if not _accept_atlas(wj):
		last_error = "atlas_incompatible"
		return {"ok": false, "error": last_error}
	world_seed = int(wj.get("seed", 2026))
	server_version = str(wj.get("version", ""))
	server_build = str(wj.get("build", ""))
	_read_clock(wj)
	token = p_token
	var details := await refresh_account()
	if not bool(details.get("ok", false)):
		return details
	if account.get("blocked", false):
		return {"ok":true}
	cursor = 0
	_tick = 0
	_emitted_seq = 0
	var r: Dictionary = await net.request(HTTPClient.METHOD_GET, "/v1/sync?after=-1", null, token)
	if bool(r["net_error"]):
		last_error = "server_unreachable"
		return {"ok": false, "error": last_error}
	if int(r["status"]) != 200:
		token = ""
		last_error = "unauthorized" if int(r["status"]) == 401 else "http_%d" % int(r["status"])
		return {"ok": false, "error": last_error}
	var update: Dictionary = r["json"]
	username = str(update.get("username", p_username))
	_apply_update(update, false)
	return {"ok": true, "error": ""}


func logout() -> void:
	_live = false
	net.close_ws()
	_ping_timer.stop()
	if token != "":
		await net.request(HTTPClient.METHOD_POST, "/v1/auth/logout", {}, token)
	token = ""
	_set_status("offline")


# --- GameAuthority -------------------------------------------------------------------------------

func start(rs: Ruleset, p_world_seed: int, _save_path: String = "") -> void:
	_rs = rs
	if _snapshot.has("published") or not rs.published.is_empty():
		WorldContent.apply(rs,_snapshot.get("published",[]),true)
	if token != "":
		p_world_seed = world_seed   # le monde est celui du serveur
	world_seed = p_world_seed
	_world = ParcelAtlas.world(world_seed, _retired)
	_calc = LocalAuthority.new()
	_calc.setup(rs, world_seed, "", _world)
	_calc.state = GameState.from_dict(_snapshot)
	_apply_clock_to_game_clock()
	_live = true
	net.open_ws()


func world() -> Dictionary:
	return _world


func snapshot() -> Dictionary:
	return _snapshot


## Temps de jeu estimé sur l'horloge du serveur (jamais celle du téléphone seule).
func current_tick() -> int:
	if _tick_ms <= 0.0 or _epoch_ms <= 0.0:
		return _tick
	return maxi(_tick, int(floor((_server_now_ms() - _epoch_ms) / _tick_ms)))


## Le serveur fait seul avancer le temps : le client n'avance rien.
func advance(_hours: int) -> void:
	pass


## Appel synchrone hérité de l'interface : met la commande en file et rend un résultat « en attente ».
func submit(command: GameCommand) -> CommandResult:
	submit_async(command, Callable())
	return CommandResult.waiting()


func submit_async(command: GameCommand, on_done: Callable) -> void:
	_queue.append({"cmd": command, "cb": on_done})
	pending_changed.emit(_queue.size())
	if not _running:
		_run_queue()


func pending_count() -> int:
	return _queue.size()


# Calculatrices (même formules que le serveur, mêmes règles ; alimentées par le dernier état validé).
func deal_energy_cost(d: Dictionary) -> int:
	return _calc.deal_energy_cost(d)


func market_flow_rate_milli(listing: Dictionary) -> int:
	return _calc.market_flow_rate_milli(listing)


func sale_rate_milli(b: Dictionary, sale: Dictionary, li := 0) -> int:
	return _calc.sale_rate_milli(b, sale, li)


## Secondes avant une échéance annoncée par le serveur (compte à rebours sur l'heure du SERVEUR).
func seconds_until(due_at_ms: float) -> float:
	return (due_at_ms - _server_now_ms()) / 1000.0


func seconds_to_next_tick() -> float:
	if _tick_ms <= 0.0:
		return 0.0
	var n: float = _server_now_ms() - _epoch_ms
	return (_tick_ms - fmod(n, _tick_ms)) / 1000.0


# --- File de commandes ---------------------------------------------------------------------------

func _run_queue() -> void:
	_running = true
	while not _queue.is_empty():
		var item: Dictionary = _queue[0]
		var res: CommandResult = await _deliver(item["cmd"])
		_queue.pop_front()
		pending_changed.emit(_queue.size())
		var cb: Callable = item["cb"]
		if cb.is_valid():
			cb.call(res)
	_running = false


## Envoie une commande jusqu'à obtenir une réponse DÉFINITIVE du serveur (même command_id à chaque essai).
func _deliver(command: GameCommand) -> CommandResult:
	var attempt: int = 0
	while not _disposed:
		var body: Dictionary = {"protocol": 2, "command_id": command.command_id, "type": command.type, "payload": command.payload}
		var r: Dictionary = await net.request(HTTPClient.METHOD_POST, "/v1/commands", body, token)
		if not bool(r["net_error"]):
			var st: int = int(r["status"])
			var j: Dictionary = r["json"]
			if st == 200 and j.has("accepted"):
				if _ws_ready:
					_set_status("online")
				# Un refus de devis ou un reçu rejoué peut ne pas avancer le curseur.
				var priced := command.type in ["TradeEnergy", "BuyPremiumOffer", "AccelerateTask", "BuyMaterials", "BuildBuilding", "UpgradeBuilding", "UpgradeHq", "DemolishBuilding"]
				var review := (priced or command.type in ["ProposeDeal","AnswerDeal","CancelDeal"]) and (bool(j.get("replayed", false)) or not bool(j.accepted))
				var synced := true
				if review or int(j.get("cursor", 0)) > cursor or str(j.get("reason", "")) in ["land_price_changed", "parcel_taken", "bid_changed"]:
					synced = await _sync(cursor, true)
				# Après une démolition, ne jamais rendre la main sur l'ancien site.
				# Si la lecture a échoué, reprendre avec le même reçu et le même délai.
				if synced or command.type not in ["DemolishBuilding","TradeEnergy"]:
					return _result_from(j)
			if st == 403:
				verification_required.emit()
				return CommandResult.rejected("verification_required")
			if st == 401:
				session_lost.emit()
				return CommandResult.rejected("unauthorized")
			if st == 400 or st == 404 or st == 409 or st == 413:
				return CommandResult.rejected(str(j.get("error", "http_%d" % st)))
			# 429, 5xx (world_unavailable, persistence_failed, state_refreshed…) : rien n'a été appliqué ou le même id rejoue — on réessaie
		_set_status("reconnecting")
		await _host.get_tree().create_timer(float(BACKOFF_S[mini(attempt, BACKOFF_S.size() - 1)])).timeout
		attempt += 1
	return CommandResult.rejected("unreachable")   # seulement si l'autorité est abandonnée (fermeture)


func _result_from(j: Dictionary) -> CommandResult:
	var res := CommandResult.new()
	res.accepted = bool(j.get("accepted", false))
	res.reason_code = str(j.get("reason", ""))
	res.detail = str(j.get("detail", ""))
	res.deal_quota = j.get("deal_quota", {})
	res.replayed = bool(j.get("replayed", false))
	for e in j.get("events", []):
		var ed: Dictionary = e
		res.events.append(GameEvent.make(str(ed.get("type", "")), ed.get("payload", {}), int(ed.get("tick", 0))))
	return res


# --- Synchronisation ----------------------------------------------------------------------------

## État validé + événements manqués depuis `after`. Retourne false si le serveur est injoignable.
func _sync(after: int, emit_events: bool) -> bool:
	var r: Dictionary = await net.request(HTTPClient.METHOD_GET, "/v1/sync?after=%d" % after, null, token)
	if bool(r["net_error"]):
		return false
	if int(r["status"]) == 403:
		verification_required.emit()
		return false
	if int(r["status"]) == 401:
		session_lost.emit()
		return false
	if int(r["status"]) != 200:
		return false
	_apply_update(r["json"], emit_events)
	return true


func _apply_update(msg: Dictionary, emit_events: bool) -> void:
	if not msg.has("state"):
		return
	var c: int = int(msg.get("cursor", 0))
	var t: int = int(msg.get("tick", 0))
	var reset: bool = bool(msg.get("reset", false))
	if not reset and (c < cursor or (c == cursor and t < _tick)):
		return   # réponse plus ancienne que ce que l'écran montre déjà
	_read_clock(msg)
	var before: int = JSON.stringify(_snapshot).hash()
	var previous_tokens := maxi(0, int(_snapshot.get("empire_tokens", 0)))
	_snapshot = msg["state"]
	if _snapshot.has("auction_notices") or int(_snapshot.get("holding_id",holding_id)) != holding_id:
		auction_notices = _snapshot.get("auction_notices",[])
	if _rs != null and _rs.published != _snapshot.get("published",[]):
		WorldContent.apply(_rs,_snapshot.get("published",[]),true)
	holding_id = int(_snapshot.get("holding_id", holding_id))
	_tick = t
	cursor = c
	deadlines = msg.get("deadlines", [])
	if _calc != null:
		_calc.state = GameState.from_dict(_snapshot)
	var tokens := maxi(0, int(_snapshot.get("empire_tokens", 0)))
	if tokens != previous_tokens:
		empire_tokens_changed.emit(tokens)
	var private_events: Array = []
	for e in msg.get("events", []):
		var ed: Dictionary = e
		if int(ed.get("seq", 0)) > _emitted_seq and not bool(ed.get("public", false)):
			private_events.append(ed)
	_emitted_seq = maxi(_emitted_seq, c)   # tout ce qui précède le curseur est couvert par l'état reçu
	if not emit_events:
		return
	if private_events.size() > MAX_REPLAYED_EVENTS:
		private_events = private_events.slice(private_events.size() - MAX_REPLAYED_EVENTS)
	for ed2 in private_events:
		event_emitted.emit(GameEvent.make(str(ed2.get("type", "")), ed2.get("payload", {}), int(ed2.get("tick", 0))))
	if private_events.is_empty() and JSON.stringify(_snapshot).hash() != before:
		event_emitted.emit(GameEvent.make("RemoteSynced", {}, _tick))   # état changé sans événement privé (tick, annonce d'un autre joueur…)


func _read_clock(j: Dictionary) -> void:
	if j.has("epoch_ms"):
		_epoch_ms = float(j["epoch_ms"])
	if j.has("tick_ms"):
		_tick_ms = float(j["tick_ms"])
	if j.has("server_time_ms"):
		_offset_s = float(j["server_time_ms"]) / 1000.0 - Time.get_unix_time_from_system()
	_apply_clock_to_game_clock()


func _server_now_ms() -> float:
	return (Time.get_unix_time_from_system() + _offset_s) * 1000.0


func _apply_clock_to_game_clock() -> void:
	if _host == null or not _host.is_inside_tree():
		return
	var gc: Node = _host.get_node_or_null("/root/GameClock")
	if gc != null and gc.has_method("use_server_clock") and _epoch_ms > 0.0 and _tick_ms > 0.0:
		gc.call("use_server_clock", _epoch_ms / 1000.0, _tick_ms / 1000.0, _offset_s)


func _set_status(s: String) -> void:
	if s != status:
		status = s
		status_changed.emit(s)


# --- Direct (WSS) --------------------------------------------------------------------------------

func _on_ws_opened() -> void:
	_ws_ready = false
	_last_message_s = Time.get_unix_time_from_system()
	net.send_ws({"type": "auth", "token": token, "after": cursor, "client": RemoteNet.client_id()})


func _on_ws_text(text: String) -> void:
	_last_message_s = Time.get_unix_time_from_system()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var msg: Dictionary = parsed
	match str(msg.get("type", "")):
		"update":
			_apply_update(msg, true)
			if not _ws_ready:
				_ws_ready = true
				_reconnect_attempt = 0
				_ping_timer.start()
				_set_status("online")
				refresh_profiles()
				block_request()
				chat_connected.emit()
		"friends_changed":
			friends_changed.emit()
		"blocks_changed":
			block_request()
		"profiles_changed":
			if int(msg.get("holding_id", -1)) == holding_id:
				await refresh_account()
			await _sync(-1, false)
			refresh_profiles()
		"account_changed":
			refresh_account()
		"chat_message", "chat_read", "chat_mentions_read", "chat_removed":
			chat_event.emit(msg)
		"pong":
			_read_clock(msg)


func _on_ws_closed(code: int) -> void:
	_ws_ready = false
	_ping_timer.stop()
	if not _live:
		return
	if code == 4426:
		_refuse_version()
		return
	if code == 4403:
		verification_required.emit()
		return
	if code == 4401:   # session refusée
		session_lost.emit()
		_set_status("offline")
		return
	_set_status("reconnecting")
	var wait: float = float(BACKOFF_S[mini(_reconnect_attempt, BACKOFF_S.size() - 1)])
	_reconnect_attempt += 1
	await _host.get_tree().create_timer(wait).timeout
	if _live and not net.ws_is_open():
		net.open_ws()


func _on_ping_timer() -> void:
	if not net.ws_is_open():
		return
	if Time.get_unix_time_from_system() - _last_message_s > SILENCE_LIMIT_S:
		net.close_ws()   # silence prolongé : connexion morte, on repart (curseur conservé)
		_on_ws_closed(1006)
		return
	net.send_ws({"type": "ping"})

## Requêtes de messagerie indépendantes de la file de commandes économiques.
func chat_request(path: String, data: Variant = null) -> Dictionary:
	var session_token := token
	var method := HTTPClient.METHOD_GET if data == null else HTTPClient.METHOD_POST
	var r := await net.request(method, "/v1/chat/" + path, data, session_token)
	if session_token != token:
		return {"error": "Session modifiée"}
	if r.net_error:
		return {"error": "Connexion interrompue"}
	if int(r.status) == 401:
		session_lost.emit()
	if int(r.status) != 200:
		return {"error": str(r.json.get("message", "Service indisponible"))}
	return r.json

func report_player(holding: int, reason: String, message: int = 0) -> Dictionary:
	var session_token := token
	var data := {"holding":holding,"reason":reason}
	if message>0:
		data.message_id=message
	var r := await net.request(HTTPClient.METHOD_POST,"/v1/reports",data,session_token)
	if session_token!=token or r.net_error:
		return {"error":"Connexion interrompue"}
	if int(r.status)==401:
		session_lost.emit()
	if int(r.status)!=201:
		return {"error":str(r.json.get("message","Signalement indisponible"))}
	return r.json


func admin_notices() -> Array:
	return _snapshot.get("admin_notices",[])


## Les relations sont privées et ne font pas partie des instantanés économiques.
func friend_request(data: Variant = null) -> Dictionary:
	_friend_seq += 1
	var seq := _friend_seq
	var session_token := token
	var method := HTTPClient.METHOD_GET if data == null else HTTPClient.METHOD_POST
	var r := await net.request(method, "/v1/friends", data, session_token)
	if session_token != token or r.net_error:
		return {"error":"Connexion interrompue"}
	if int(r.status) == 401:
		session_lost.emit()
	if int(r.status) != 200:
		return {"error":str(r.json.get("message","Service indisponible")), "stale":int(r.status) == 409}
	if seq > _friend_applied and r.json.get("relations") is Array:
		_friend_applied = seq
		friend_snapshot.emit(r.json.relations)
	return r.json

## Liste des joueurs bloqués (sans donnée), ou blocage et déblocage : { peer, block }.
func block_request(data: Variant = null) -> Dictionary:
	var session_token := token
	var r := await net.request(HTTPClient.METHOD_GET if data == null else HTTPClient.METHOD_POST, "/v1/blocks", data, session_token)
	if session_token != token or r.net_error:
		return {"error": "Connexion interrompue"}
	if int(r.status) == 401:
		session_lost.emit()
	if int(r.status) != 200 or not r.json.get("blocked") is Array:
		return {"error": str(r.json.get("message", "Service indisponible"))}
	var now := {}
	for player: Dictionary in r.json.blocked:
		now[int(player.id)] = player
	if now != blocked:
		blocked = now
		blocks_changed.emit()
	return r.json


func server_time_seconds() -> float:
	return _server_now_ms() / 1000.0

func cash_history() -> Dictionary:
	var session_token := token
	var r := await net.request(HTTPClient.METHOD_GET, "/v1/finance", null, session_token)
	if session_token != token or int(r.status) != 200:
		return {"error": "Historique indisponible"}
	return r.json


func cash_transactions(days: int, mode: String, flow: String, cursor: Dictionary) -> Dictionary:
	var session_token := token
	var path := "/v1/finance/transactions?days=%d&mode=%s&flow=%s" % [days, mode, flow]
	if not cursor.is_empty():
		path += "&ms=%d&seq=%d" % [int(cursor.at_ms), int(cursor.seq)]
	var r := await net.request(HTTPClient.METHOD_GET, path, null, session_token)
	if session_token != token or int(r.status) != 200:
		return {"error": "Journal indisponible"}
	return r.json
