class_name NotificationCenter
extends RefCounted
## Centre de notifications du joueur (session en cours) : messages privés non lus, fins de production, travaux, ventes,
## contrats, formations, événements. Il ne décide de rien : main.gd le nourrit avec les événements de l'autorité et le tchat,
## le HUD affiche le total sur la cloche et par menu, NotificationsPanel liste les entrées.
##
## Une notification : {id, kind, title, body, time (secondes Unix), read, target, key}
## target = {} (rien) | {type: "chat", peer, name} | {type: "building", id} | {type: "menu", id}.
signal changed()

const MAX_ITEMS: int = 60
## kind → libellé, menu du bas qui porte le badge ("" = cloche seulement), couleur de l'étiquette.
const KINDS: Dictionary = {
	"message": {"label": "Message", "menu": "ranking", "color": Color("#3fa0ff")},
	"production": {"label": "Production", "menu": "companies", "color": Color("#ff9f1c")},
	"works": {"label": "Travaux", "menu": "companies", "color": Color("#e2553f")},
	"sale": {"label": "Vente", "menu": "market", "color": Color("#8edb4b")},
	"contract": {"label": "Contrat", "menu": "market", "color": Color("#2fd1b0")},
	"training": {"label": "Formation", "menu": "employees", "color": Color("#b45cff")},
	"finance": {"label": "Finance", "menu": "finance", "color": Color("#f29a3c")},
	"event": {"label": "Événement", "menu": "", "color": Color("#ffc93c")},
}

var items: Array = []   # plus récentes d'abord
var _next_id: int = 1


## Ajoute une notification (non lue). Avec `key`, une entrée existante de même clé est remplacée et remonte en tête.
func push(kind: String, title: String, body: String = "", target: Dictionary = {}, key: String = "") -> void:
	if key != "":
		for i in items.size():
			if str((items[i] as Dictionary).get("key", "")) == key:
				items.remove_at(i)
				break
	items.push_front({"id": _next_id, "kind": kind if KINDS.has(kind) else "event", "title": title, "body": body,
		"time": Time.get_unix_time_from_system(), "read": false, "target": target, "key": key})
	_next_id += 1
	if items.size() > MAX_ITEMS:
		items.resize(MAX_ITEMS)
	changed.emit()


## Messages privés : une entrée par conversation qui a des messages non lus (threads = liste de la messagerie).
## Elles disparaissent d'elles-mêmes quand la conversation est lue (dans le tchat).
func set_messages(threads: Array) -> void:
	var unread: Dictionary = {}
	for t: Dictionary in threads:
		if int(t.get("unread", 0)) > 0:
			unread["msg:%d" % int(t["peer"])] = t
	var dirty := false
	for i in range(items.size() - 1, -1, -1):
		var key: String = str((items[i] as Dictionary).get("key", ""))
		if key.begins_with("msg:") and not unread.has(key):
			items.remove_at(i)
			dirty = true
	for key: String in unread:
		var t: Dictionary = unread[key]
		var count: int = int(t["unread"])
		var name: String = str(t.get("username", t.get("name", "?")))
		var previous: Dictionary = _find(key)
		if not previous.is_empty() and int(previous.get("count", 0)) == count:
			continue
		var body: String = str(t.get("body", "")).replace("\n", " ")
		if count > 1:
			body = "%d messages · %s" % [count, body]
		push("message", "Message de %s" % name, body, {"type": "chat", "peer": int(t["peer"]), "name": name}, key)
		(items[0] as Dictionary)["count"] = count
		dirty = false
	if dirty:
		changed.emit()


func _find(key: String) -> Dictionary:
	for it: Dictionary in items:
		if str(it.get("key", "")) == key:
			return it
	return {}


func unread_total() -> int:
	var n := 0
	for it: Dictionary in items:
		if not bool(it["read"]):
			n += 1
	return n


## Non lus portés par un menu du bas (« companies », « market », « employees », « finance », « ranking »).
func unread_for_menu(menu: String) -> int:
	var n := 0
	for it: Dictionary in items:
		if not bool(it["read"]) and str(KINDS[it["kind"]]["menu"]) == menu:
			n += 1
	return n


func mark_read(id: int) -> void:
	for it: Dictionary in items:
		if int(it["id"]) == id and not bool(it["read"]):
			it["read"] = true
			changed.emit()
			return


## Ouvrir un menu en lit les notifications, sauf les messages (lus en ouvrant la conversation).
func mark_menu_read(menu: String) -> void:
	var dirty := false
	for it: Dictionary in items:
		if not bool(it["read"]) and str(it["kind"]) != "message" and str(KINDS[it["kind"]]["menu"]) == menu:
			it["read"] = true
			dirty = true
	if dirty:
		changed.emit()


func mark_all_read() -> void:
	var dirty := false
	for it: Dictionary in items:
		if not bool(it["read"]) and str(it["kind"]) != "message":
			it["read"] = true
			dirty = true
	if dirty:
		changed.emit()


func clear_all() -> void:
	items = items.filter(func(it: Dictionary) -> bool: return str(it["kind"]) == "message")
	changed.emit()


## « à l'instant », « il y a 5 min », « il y a 2 h », « il y a 3 j ».
static func time_ago(unix_time: float, now: float = -1.0) -> String:
	var s: int = int((Time.get_unix_time_from_system() if now < 0.0 else now) - unix_time)
	if s < 45:
		return "à l'instant"
	if s < 3600:
		return "il y a %d min" % maxi(1, s / 60)
	if s < 86400:
		return "il y a %d h" % (s / 3600)
	return "il y a %d j" % (s / 86400)
