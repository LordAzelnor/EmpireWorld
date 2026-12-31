class_name LocalNotices
extends RefCounted
## Notifications Android programmées sur l'appareil, pour les fins que le jeu connaît d'avance : productions, ventes, travaux et
## formations. Elles sont posées quand le jeu passe en arrière-plan et retirées dès qu'il revient ; le serveur n'intervient pas.
## Un changement fait depuis le web n'est donc corrigé qu'à la prochaine ouverture de l'application.
## Sans le plugin (PC, web, APK exporté sans Gradle), `available()` est faux et rien d'autre ne se passe.

const PLUGIN := "NotificationSchedulerPlugin"
const CHANNEL := "fins"
const ICON := "ic_empire"         # tools/android/res
const LIMIT := 24                 # notifications en attente au plus
const SOONEST := 60.0             # secondes : une fin plus proche se voit en revenant au jeu
## Deux fins séparées de moins de dix minutes ne font qu'une notification, à la dernière des deux.
## Android espace de toute façon les réveils d'un téléphone au repos d'environ dix minutes.
const TOGETHER := 600.0
const KINDS := {
	"prod": ["Production terminée", "production", "productions"],
	"sale": ["Vente terminée", "vente", "ventes"],
	"works": ["Travaux terminés", "chantier", "chantiers"],
	"training": ["Formation terminée", "formation", "formations"],
}

var _plugin: Object
var _memory := {}
var _rows: Array = []


func _init() -> void:
	if not Engine.has_singleton(PLUGIN):
		return
	_plugin = Engine.get_singleton(PLUGIN)
	_plugin.initialize()
	_plugin.create_notification_channel({"channel_id": CHANNEL, "channel_name": "Fins de production, ventes, travaux et formations",
		"channel_description": "Prévient quand une activité lancée dans Empire World se termine.", "channel_importance": 3})


func available() -> bool:
	return _plugin != null


func allowed() -> bool:
	return available() and bool(_plugin.has_post_notifications_permission())


## Fait apparaître la demande d'Android. Après deux refus, Android n'affiche plus rien : seuls ses réglages permettent d'autoriser.
func ask() -> void:
	if available() and not allowed():
		_plugin.request_post_notifications_permission()


## À appeler à chaque changement de l'état du jeu : retient quand chaque durée est apparue, pour la faire avancer ensuite.
func track(rows: Array, now: float) -> void:
	_rows = rows
	ActivityFeed.at(_rows, _memory, now)


func plan(now: float) -> void:
	clear()
	if not allowed():
		return
	var id := 1
	for notice: Dictionary in merge(ActivityFeed.at(_rows, _memory, now)):
		_plugin.schedule({"notification_id": id, "channel_id": CHANNEL, "title": notice.title, "content": notice.body,
			"small_icon_name": ICON, "delay": notice.delay})
		id += 1


func clear() -> void:
	if available():
		for id in range(1, LIMIT + 1):
			_plugin.cancel(id)


## Travaux et formations, dans la forme des lignes d'ActivityFeed. `pace` : secondes réelles par milliseconde de jeu.
static func other_rows(rs: Ruleset, st: GameState, pace: float) -> Array:
	var rows := []
	for b: Dictionary in st.buildings:
		if int(b.get("upgrade_to", 0)) > 0:
			rows.append(_row("works", int(b.id), GameTime.work_left(b) * pace, "%s · niveau %d" % [rs.building(str(b.type)).name, int(b.upgrade_to)]))
	for key in st.parcel_development:
		var land := st.plot_state(int(key))
		var tasks: Dictionary = land.services.duplicate()
		tasks["parcel"] = land
		for kind: String in tasks:
			if int(tasks[kind].upgrade_to) > 0:
				rows.append(_row("works", int(key), GameTime.work_left(tasks[kind]) * pace,
					"%s · niveau %d" % ["Parcelle" if kind == "parcel" else str(rs.hq_kind(kind).name), int(tasks[kind].upgrade_to)], kind))
	for e: Dictionary in st.employees:
		if EmployeeRules.is_training(e):
			rows.append(_row("training", int(e.id), maxi(0, GameTime.deadline(e.training, "end") - GameTime.elapsed(st)) * pace, "%s a fini sa formation." % str(e.name)))
	return rows


static func _row(kind: String, id: int, left: float, text: String, product := "") -> Dictionary:
	return {"kind": kind, "building_id": id, "line": -1, "product": product, "left": left, "done": 0, "ratio": 0.0, "rank": 0, "endless": false, "text": text}


## Les notifications à poser : [{delay (secondes), title, body}], la plus proche d'abord.
static func merge(rows: Array) -> Array:
	var ends := rows.filter(func(row: Dictionary) -> bool: return KINDS.has(row.kind) and float(row.left) >= SOONEST)
	ends.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.left < b.left)
	var groups := []
	for row: Dictionary in ends:
		if groups.is_empty() or row.left - groups.back()[0].left > TOGETHER:
			if groups.size() == LIMIT:
				break
			groups.append([])
		groups.back().append(row)
	return groups.map(func(group: Array) -> Dictionary:
		var delay := ceili(group.back().left)
		if group.size() == 1:
			return {"delay": delay, "title": KINDS[group[0].kind][0], "body": _text(group[0])}
		var counts := PackedStringArray()
		for kind: String in KINDS:
			var count := group.filter(func(row: Dictionary) -> bool: return row.kind == kind).size()
			if count > 0:
				counts.append("%d %s" % [count, KINDS[kind][2 if count > 1 else 1]])
		return {"delay": delay, "title": "%d activités terminées" % group.size() if counts.size() > 1 else "%s terminé%s" % [counts[0], "s" if group[0].kind == "works" else "es"], "body": ", ".join(counts) if counts.size() > 1 else ", ".join(_places(group))})


static func _text(row: Dictionary) -> String:
	match row.kind:
		"prod": return "%s · %d × %s" % [row.building, row.total, row.name]
		"sale": return "%s · %s" % [row.building, row.name]
	return str(row.text)


## Bâtiments ou personnes d'un groupe, sans doublon.
static func _places(group: Array) -> PackedStringArray:
	var places := PackedStringArray()
	for row: Dictionary in group:
		var place := str(row.get("building", str(row.get("text", "")).get_slice(" · ", 0).trim_suffix(" a fini sa formation.")))
		if not places.has(place):
			places.append(place)
	return places
