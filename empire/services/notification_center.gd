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
	"friend": {"label": "Amis", "menu": "ranking", "color": Color("#e2c481")},
	"idle": {"label": "Inactivité", "menu": "", "color": Color("#ef4848")},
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


## Alertes d'état par bâtiment, distinctes de l'historique limité à MAX_ITEMS.
## Un rafraîchissement ne réarme pas les alertes déjà lues.
var _idle: Dictionary = {}
var _invites: Dictionary = {}
var _notice_refs := {}


func auction_notice(p: Dictionary) -> void:
	var key := "auction:%s:%d" % [p.id, int(p.version)]
	if not _notice_refs.has(key):
		_notice_refs[key] = true
		push("sale", str(p.title), str(p.detail), {"type":"auction","id":p.id}, key)


func admin_notice(p: Dictionary) -> bool:
	var key := str(p.get("reference",""))
	if key.is_empty() or _notice_refs.has(key):
		return false
	_notice_refs[key]=true
	var target := {"type":"admin_chat" if p.get("channel","")=="chat" else "admin_notice"}
	push("event",str(p.title),str(p.body),target,"admin:"+key)
	return true


## Numéro de la dernière notification reçue : il augmente à chaque nouvelle, jamais quand on en lit une.
func latest() -> int:
	return _next_id - 1


func reset_session() -> void:
	items.clear()
	_idle.clear()
	_invites.clear()
	_notice_refs.clear()
	changed.emit()


## Une entrée par invitation en attente. Un rafraîchissement conserve son état de lecture.
func sync_invites(relations: Array, profiles: Dictionary) -> void:
	var pending := {}
	for rel: Dictionary in relations:
		if rel.get("state") != "received":
			continue
		var rid := int(rel.id)
		var peer := int(rel.peer)
		var user := str(profiles.get(peer, {}).get("username", "Un joueur"))
		var body := "%s souhaite devenir ton ami." % user
		var old: Dictionary = _invites.get(rid, {})
		if not old.is_empty():
			pending[rid] = old.merged({"body":body}, true) if profiles.has(peer) else old
			continue
		pending[rid] = {"id":_next_id, "kind":"friend", "key":"friend:%d"%rid,
			"time":Time.get_unix_time_from_system(), "read":false, "title":"Demande d’ami",
			"body":body, "target":{"type":"friend", "peer":peer, "request_id":rid}}
		_next_id += 1
	if _invites != pending:
		_invites = pending
		changed.emit()



func has_idle() -> bool:
	return not _idle.is_empty()


func idle_detail(building_id: int) -> String:
	return str(_idle[building_id].detail) if _idle.has(building_id) else ""


## Même instantané que les pastilles et les notifications, indexé par parcelle.
func pending_plots() -> Dictionary:
	var result := {}
	for alert: Dictionary in _idle.values():
		var target: Dictionary = alert.target
		for li in target.lines:
			var entry := target.duplicate()
			entry.lines = {li:target.lines[li]}
			entry.caption = "%s · %s %d · %s" % [target.name, "Rayon" if target.sales else "Ligne", int(li)+1, target.lines[li]]
			result.get_or_add(int(target.parcel), []).append(entry)
	return result


## Le récit des travaux et productions reste lisible après une démolition ou une cession.
func sync_building_links(present: Dictionary) -> void:
	var dirty := false
	for item: Dictionary in items:
		var target: Dictionary = item.target
		if target.get("type") == "building" and not present.has(int(target.id)):
			item.target = {}
			dirty = true
	if dirty:
		changed.emit()


func sync_idle(snapshot: Dictionary) -> void:
	var dirty := false
	for bid in _idle.keys():
		if not snapshot.has(bid):
			_idle.erase(bid)
			dirty = true
	for bid in snapshot:
		var data: Dictionary = snapshot[bid]
		var old: Dictionary = _idle.get(bid, {})
		if not old.is_empty() and old.target == data:
			continue
		var notify := old.is_empty()
		var details := PackedStringArray()
		var label := "Rayon" if data.sales else "Ligne"
		for li in data.lines:
			if not notify and not old.target.lines.has(li):
				notify = true
			details.append("%s %d · %s" % [label, int(li) + 1, data.lines[li]])
		var title := ("Rayon inactif" if data.sales else "Ligne inactive") if details.size() == 1 else ("%d rayons inactifs" if data.sales else "%d lignes inactives") % details.size()
		var detail := "   •   ".join(details)
		_idle[bid] = {"id": _next_id if notify else old.id, "kind": "idle", "key": "idle:%d" % bid,
			"time": Time.get_unix_time_from_system() if notify else old.time, "read": false if notify else old.read,
			"title": "%s · %s" % [title, data.name], "body": "%s · n° %d\n%s" % [data.place, data.parcel, detail],
			"target": data, "detail": detail}
		if notify:
			_next_id += 1
		dirty = true
	if dirty:
		changed.emit()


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


## Alertes = toutes les notifications sauf les messages privés. Les messages vivent dans le tchat et dans le badge Social :
## ils ne figurent ni dans la fenêtre des notifications, ni sur la cloche, ni dans son filtre « Non lues » ni dans ses états vides.
## Ce filtre commun est l'unique manière de les écarter ; aucune donnée n'est supprimée.
static func is_alert(it: Dictionary) -> bool:
	return str(it.get("kind", "")) != "message"


## Alertes les plus récentes d'abord ; `only_unread` ne garde que les non lues.
func alerts(only_unread: bool = false) -> Array:
	var result := (items + _idle.values() + _invites.values()).filter(func(it: Dictionary) -> bool: return is_alert(it) and (not only_unread or not bool(it["read"])))
	if has_idle() or not _invites.is_empty():
		result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.id) > int(b.id))
	return result


## Compteur de la cloche et du filtre « Non lues » (hors messages).
func alert_unread_total() -> int:
	return alerts(true).size()


func unread_total() -> int:
	var n := 0
	for it: Dictionary in items + _idle.values() + _invites.values():
		if not bool(it["read"]):
			n += 1
	return n


## Non lus portés par un menu du bas (« companies », « market », « employees », « finance », « ranking »).
func unread_for_menu(menu: String) -> int:
	var n := 0
	for it: Dictionary in items + _invites.values():
		if not bool(it["read"]) and str(KINDS[it["kind"]]["menu"]) == menu:
			n += 1
	return n


func mark_read(id: int) -> void:
	for it: Dictionary in items + _idle.values() + _invites.values():
		if int(it["id"]) == id and not bool(it["read"]):
			it["read"] = true
			changed.emit()
			return


## Ouvrir un menu en lit les notifications, sauf les messages (lus en ouvrant la conversation).
func mark_menu_read(menu: String) -> void:
	var dirty := false
	for it: Dictionary in items + _invites.values():
		if not bool(it["read"]) and str(it["kind"]) != "message" and str(KINDS[it["kind"]]["menu"]) == menu:
			it["read"] = true
			dirty = true
	if dirty:
		changed.emit()


func mark_all_read() -> void:
	var dirty := false
	for it: Dictionary in items + _idle.values() + _invites.values():
		if not bool(it["read"]) and str(it["kind"]) != "message":
			it["read"] = true
			dirty = true
	if dirty:
		changed.emit()


func clear_all() -> void:
	_invites.clear()
	_idle.clear()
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


const MONTHS: PackedStringArray = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
const SYSTEM_OFFSET: int = 0x7fffffff


## Décalage local en secondes (fuseau du système) ; un `offset` explicite sert aux tests.
static func local_offset(offset: int = SYSTEM_OFFSET) -> int:
	return int(Time.get_time_zone_from_system().bias) * 60 if offset == SYSTEM_OFFSET else offset


static func day_index(unix_time: float, offset: int = SYSTEM_OFFSET) -> int:
	return floori((unix_time + local_offset(offset)) / 86400.0)


## Titre de groupe : « Aujourd’hui », « Hier », puis « 8 décembre » (avec l'année si ce n'est pas l'année en cours).
static func day_label(unix_time: float, now: float = -1.0, offset: int = SYSTEM_OFFSET) -> String:
	var current: float = Time.get_unix_time_from_system() if now < 0.0 else now
	var gap: int = day_index(current, offset) - day_index(unix_time, offset)
	if gap <= 0:
		return "Aujourd’hui"
	if gap == 1:
		return "Hier"
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_time) + local_offset(offset))
	var text: String = "%d %s" % [int(date["day"]), MONTHS[int(date["month"]) - 1]]
	if int(date["year"]) != int(Time.get_datetime_dict_from_unix_time(int(current) + local_offset(offset))["year"]):
		text += " %d" % int(date["year"])
	return text


static func clock_text(unix_time: float, offset: int = SYSTEM_OFFSET) -> String:
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(int(unix_time) + local_offset(offset))
	return "%02d h %02d" % [int(date["hour"]), int(date["minute"])]


## Colonne de droite d'une ligne : temps écoulé aujourd'hui (« Il y a 5 min »), heure (« 16 h 42 ») les jours précédents.
static func when_text(unix_time: float, now: float = -1.0, offset: int = SYSTEM_OFFSET) -> String:
	var current: float = Time.get_unix_time_from_system() if now < 0.0 else now
	if day_index(current, offset) - day_index(unix_time, offset) > 0:
		return clock_text(unix_time, offset)
	var ago: String = time_ago(unix_time, current)
	return ago.substr(0, 1).to_upper() + ago.substr(1)
