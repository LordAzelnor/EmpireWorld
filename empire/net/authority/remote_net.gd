class_name RemoteNet
extends Node
## Transport du client en ligne : requêtes HTTPS (une HTTPRequest par appel) et connexion WSS pour les événements en direct.
## Aucune règle de jeu ici : seulement des octets, des statuts HTTP et des messages JSON.

signal ws_opened()
signal ws_closed(code: int)
signal ws_text(text: String)
signal outdated()                         # le serveur refuse cette version du jeu

const HTTP_TIMEOUT_S: float = 15.0

var base_url: String = ""   # ex. https://play.exemple.fr ou http://127.0.0.1:8080 (sans « / » final)

var _ws: WebSocketPeer = null
var _ws_state: int = WebSocketPeer.STATE_CLOSED


func _ready() -> void:
	set_process(false)


## Retourne { net_error: bool, status: int, json: Dictionary }. `net_error` = pas de réponse exploitable (coupure, délai, TLS).
func request(method: int, path: String, body: Variant = null, token: String = "") -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = HTTP_TIMEOUT_S
	add_child(http)
	var headers: PackedStringArray = PackedStringArray(["Content-Type: application/json", "Accept: application/json", "X-Empire-Client: " + client_id()])
	if token != "":
		headers.append("Authorization: Bearer " + token)
	var payload: String = "" if body == null else JSON.stringify(body)
	var err: int = http.request(base_url + path, headers, method, payload)
	if err != OK:
		http.queue_free()
		return {"net_error": true, "status": 0, "json": {}}
	var res: Array = await http.request_completed   # [result, code, headers, body]
	http.queue_free()
	if int(res[0]) != HTTPRequest.RESULT_SUCCESS:
		return {"net_error": true, "status": int(res[1]), "json": {}}
	if int(res[1]) == 426:
		outdated.emit()
	var parsed: Variant = JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())
	return {"net_error": false, "status": int(res[1]), "json": parsed if typeof(parsed) == TYPE_DICTIONARY else {}}


## « android/184 » : plateforme et numéro de cette version.
static func client_id() -> String:
	return OS.get_name().to_lower() + "/" + AppVersion.number()


func ws_url() -> String:
	var u: String = base_url
	if u.begins_with("https://"):
		u = "wss://" + u.substr(8)
	elif u.begins_with("http://"):
		u = "ws://" + u.substr(7)
	return u + "/v1/live"


func open_ws() -> void:
	close_ws()
	_ws = WebSocketPeer.new()
	# Les 4 200 parcelles équipées occupent déjà environ 830 ko, avant les données du joueur.
	_ws.inbound_buffer_size = 4 * 1024 * 1024
	_ws_state = WebSocketPeer.STATE_CLOSED
	if _ws.connect_to_url(ws_url()) != OK:
		_ws = null
		ws_closed.emit(-1)
		return
	set_process(true)


func close_ws() -> void:
	if _ws != null:
		_ws.close()
	_ws = null
	_ws_state = WebSocketPeer.STATE_CLOSED
	set_process(false)


func ws_is_open() -> bool:
	return _ws != null and _ws_state == WebSocketPeer.STATE_OPEN


func send_ws(msg: Dictionary) -> void:
	if ws_is_open():
		_ws.send_text(JSON.stringify(msg))


func _process(_delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var st: int = _ws.get_ready_state()
	if st != _ws_state:
		_ws_state = st
		if st == WebSocketPeer.STATE_OPEN:
			ws_opened.emit()
		elif st == WebSocketPeer.STATE_CLOSED:
			var code: int = _ws.get_close_code()
			_ws = null
			set_process(false)
			ws_closed.emit(code)
			return
	if st == WebSocketPeer.STATE_OPEN:
		while _ws != null and _ws.get_available_packet_count() > 0:
			ws_text.emit(_ws.get_packet().get_string_from_utf8())
