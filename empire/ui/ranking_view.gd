class_name RankingView
extends Control
## Fenêtre « Social » : le classement et les amis, liste à gauche et fiche du joueur à droite ; puis ses parcelles et leur visite.
## Aucun état de jeu ici : main.gd fournit les données et reçoit les gestes par `action_pressed`.

signal closed()
signal action_pressed(id: String)

const Ranks := preload("res://empire/ui/rank_banners/bandeau_classement.gd")
const Lands := preload("res://empire/ui/social_parcels.gd")
const PAGE_SIZE := 32
const METRICS := {"enterprise_value": "Entreprises"}
const BUCKETS := {"friends": "Mes amis", "received": "Reçues", "sent": "Envoyées"}

var window := NightWindow.new()
var rows: Array = []
var tabs := {}                    # critère → bouton
var players := {}                 # joueur → bouton de sa ligne
var page := 0
var metric := ""
var scroll: ScrollContainer:      # ce qui défile sous le doigt : la liste, ou les détails pendant une visite
	get: return window._side_scroll if _visit else window._left_scroll
var _left_key := []
var _right_key := []
var _mine := -1
var _origin := -1
var _profile_data := {}
var _metrics := []
var _social := "players"
var _bucket := "friends"
var _relations := {}
var _remote: RemoteAuthority
var _busy := false
var _loading := false
var _reload := false
var _loaded := false
var _problem := ""
var _confirm := -1
var _saved_player := -1
var _parcel_id := -1
var _visit := false
var _profile_scroll := 0
var _plots_scroll := 0
var _invited_by := -1


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(_select_social)
	window.refit.connect(func() -> void:
		_left_key = []
		_right_key = []
		_show())


func _ready() -> void:
	var service := get_node_or_null("/root/Authority")
	if service != null and service.is_remote:
		_remote = service.current as RemoteAuthority
		if _remote != null:
			_remote.friends_changed.connect(_refresh_friends)
			_remote.chat_connected.connect(_refresh_friends)
			_refresh_friends()


func _refresh_friends() -> void:
	if not is_inside_tree() or not is_instance_valid(_remote):
		return
	if _loading or _busy:
		_reload = true
		return
	_loading = true
	var result := await _remote.friend_request()
	if not is_inside_tree():
		return
	_loading = false
	_receive(result)


func _receive(result: Dictionary) -> void:
	_problem = str(result.get("error",""))
	if _problem.is_empty():
		_loaded = true
		_relations.clear()
		for item: Dictionary in result.get("relations", []):
			_relations[int(item.peer)] = item
	_confirm = -1
	if _social == "friends":
		_ensure_selection()
	_show()
	if _reload:
		_reload = false
		_refresh_friends.call_deferred()


func _respond(id: int, op: String) -> void:
	if _busy or _loading or not _loaded or not is_instance_valid(_remote):
		return
	if op == "confirm":
		_confirm = id
		_show()
		return
	if op == "keep":
		_confirm = -1
		_show()
		return
	_busy = true
	var data := {"action":op,"peer":id,"id":int(_relations.get(id,{}).get("id",0))}
	_show()
	var result := await _remote.friend_request(data)
	if not is_inside_tree():
		return
	_busy = false
	# Un changement distant peut précéder la réponse HTTP, même en cas de conflit.
	if result.get("stale", false):
		_reload = true
	if not result.has("error") and op == "accept" and _social == "friends" and _origin == id:
		_bucket = "friends"
	_receive(result)


func _open_land(pid: int, large := false) -> void:
	if _parcel_id < 0:
		_profile_scroll = window._left_scroll.scroll_vertical
		_plots_scroll = 0
	elif not _visit:
		_plots_scroll = window._left_scroll.scroll_vertical
	var listed := _parcel_id >= 0 and pid >= 0 and not _visit and not large
	_parcel_id = pid
	_visit = large
	_show()
	if listed:
		return
	window.scroll_to_top(true)
	window._left_scroll.set_deferred("scroll_vertical", 0 if large else (_profile_scroll if pid < 0 else _plots_scroll))


func leave_land() -> bool:
	if _parcel_id < 0:
		return false
	_open_land(_parcel_id if _visit else -1)
	return true


func _peers(bucket: String) -> Array:
	return rows.filter(func(row: Dictionary) -> bool:
		return not row.is_player and _relations.get(int(row.id),{}).get("state","") == bucket)


func _ensure_selection() -> void:
	var filtered := _peers(_bucket)
	if _bucket == "received" and _invited_by >= 0 and _loaded:
		var peer := _invited_by
		_invited_by = -1
		if filtered.any(func(row: Dictionary) -> bool: return int(row.id) == peer):
			action_pressed.emit("player:%d" % peer)
			return
	if filtered.any(func(row: Dictionary) -> bool: return int(row.id) == _origin):
		return
	_profile_data = {}
	_origin = -1
	if not filtered.is_empty():
		action_pressed.emit("player:%d" % int(filtered[0].id))


func open_received(peer: int) -> void:
	_invited_by = peer
	_select_social("friends")
	_select_bucket("received")


func _select_social(key: String) -> void:
	if _parcel_id >= 0:
		_open_land(-1)
	if key == _social:
		return
	_confirm = -1
	if _social == "players":
		_saved_player = _origin
	_social = key
	if key == "friends":
		if _peers("friends").is_empty():
			_bucket = "received" if not _peers("received").is_empty() else ("sent" if not _peers("sent").is_empty() else "friends")
		_ensure_selection()
	else:
		var id := _saved_player
		if not rows.any(func(row: Dictionary) -> bool: return int(row.id) == id) and not rows.is_empty():
			id = int(rows[0].id)
		if id >= 0:
			action_pressed.emit("player:%d" % id)
	_show()


func _select_bucket(key: String) -> void:
	_bucket = key
	_confirm = -1
	_ensure_selection()
	_show()
	scroll.scroll_vertical = 0


func show_ranking(metrics: Array, current: String, data: Array) -> void:
	if rows == data and metric == current and _metrics == metrics:
		return
	if metric != current:
		page = 0
		_origin = -1
		_profile_data = {}
	metric = current
	rows = data
	_metrics = metrics
	_mine = rows.find_custom(func(r: Dictionary) -> bool: return r.is_player)
	page = clampi(page, 0, _last_page())
	_show()


func _last_page() -> int:
	return maxi(0, rows.size() - 1) / PAGE_SIZE


func _show() -> void:
	window.setup("Social", "", [["players", "Classement"], ["friends", "Amis"]], _social)
	var friends := window.tab_button("friends")
	UiTheme.idle_dot(friends, "" if _peers("received").is_empty() else "Demande d’ami en attente", window.k)
	if friends.has_node("IdleDot"):   # près du mot, pas contre le cadre
		for edge: String in ["offset_top", "offset_bottom"]:
			friends.get_node("IdleDot").set(edge, NightKit.px(17.0, 9.0) * window.k + (0.0 if edge == "offset_top" else NightKit.px(12.0, 10.0) * window.k))
	if _parcel_id >= 0:
		var land: Array = _profile_data.get("land", [])
		var idx := land.find_custom(func(p: Dictionary) -> bool: return int(p.id) == _parcel_id)
		if idx >= 0:
			_show_land(land, idx)
			return
		_parcel_id = -1
		_visit = false
	window.set_scrolling(true)
	_show_left()
	_show_right()


## Une parcelle reçue du monde redessine la page sans perdre la lecture en cours.
func _show_land(land: Array, idx: int) -> void:
	var key := [window.k, window.small, _profile_data.title, land, _parcel_id, _visit]
	if key == _left_key:
		return
	var kept := [window._left_scroll.scroll_vertical, window._side_scroll.scroll_vertical]
	_left_key = key
	_right_key = []
	window.clear()
	tabs.clear()
	players.clear()
	window.split(true)
	window.set_scrolling(not _visit)
	(Lands.show_visit if _visit else Lands.show_list).call(window, _profile_data, idx, _open_land, action_pressed.emit)
	window._left_scroll.set_deferred("scroll_vertical", kept[0])
	window._side_scroll.set_deferred("scroll_vertical", kept[1])


## Joueurs de la page ou de la liste d'amis affichée.
func _listed() -> Array:
	return _peers(_bucket) if _social == "friends" else rows.slice(page * PAGE_SIZE, (page + 1) * PAGE_SIZE)


func _show_left() -> void:
	var k := window.k
	var listed := _listed()
	var counts := BUCKETS.keys().map(func(id: String) -> int: return _peers(id).size())
	# Le classement ne dépend pas des amis : leur réponse, juste après l’ouverture, ne refait pas les boutons sous le doigt.
	var friends := [counts, _loaded, _loading and not _loaded] if _social == "friends" else []
	var key := [k, window.small, _social, _bucket, page, metric, _metrics, listed, rows.size(), friends, _problem]
	if key != _left_key:
		var kept := window._left_scroll.scroll_vertical
		_left_key = key
		_right_key = []
		NightWindow.clear_box(window.left)
		tabs.clear()
		players.clear()
		if not _problem.is_empty():
			var bar := HBoxContainer.new()
			window.left.add_child(bar)
			bar.add_child(NightKit.paragraph(_problem, NightKit.px(15.0, 13.0) * k, UiNight.ALERT))
			bar.add_child(NightKit.small_button(k, "Actualiser", "reset", _refresh_friends))
			window.left.add_child(NightKit.gap(8.0 * k))
		if _social == "friends":
			_build_friends(k, listed)
		else:
			_build_ranking(k, listed)
		window._left_scroll.set_deferred("scroll_vertical", kept)
	for id: int in players:
		var row := (players[id] as Button).get_parent() as NightKit.Row
		if row.picked != (id == _origin):
			row.pick(id == _origin)
			_say(row, rows[rows.find_custom(func(r: Dictionary) -> bool: return int(r.id) == id)])


func _build_ranking(k: float, listed: Array) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", roundi(NightKit.px(12.0, 6.0) * k))
	NightKit.tools(window.left, bar, k)
	var entries := _metrics.map(func(pair: Array) -> Array: return [str(pair[0]), METRICS.get(str(pair[0]), str(pair[1]).replace("'", "’"))])
	var pills := NightKit.pill_row(k, entries, metric, func(id: String) -> void: action_pressed.emit("metric:" + id))
	bar.add_child(pills)
	var group := ButtonGroup.new()
	for i in entries.size():
		var button: Button = pills.get_child(i)
		button.toggle_mode = true
		button.button_group = group
		button.set_pressed_no_signal(str(entries[i][0]) == metric)
		button.gui_input.connect(_tab_key.bind(str(entries[i][0])))
		tabs[str(entries[i][0])] = button
	var count := UiNight.label(ActivityFeed.unit(rows.size(), "joueur", "joueurs"), NightKit.px(15.0, 12.0) * k, UiNight.SOFT)
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(count)
	window.left.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	var list := NightKit.Rows.new(k)
	window.left.add_child(list)
	for row: Dictionary in listed:
		_add_row(list, row)
	if rows.is_empty():
		window.left.add_child(NightKit.empty(k, "trophy", "Aucun joueur classé", "Le classement se remplit dès qu’une société est fondée."))
		return
	window.left.add_child(NightKit.gap(NightKit.px(12.0, 6.0) * k))
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation", roundi(8.0 * k))
	window.left.add_child(nav)
	if rows.size() > PAGE_SIZE:
		var before := NightKit.small_button(k, "Précédents", "left", _change_page.bind(page - 1))
		before.disabled = page <= 0
		nav.add_child(before)
	var here := NightKit.small_button(k, "Ma position", "pin", _locate)
	here.disabled = _mine < 0
	nav.add_child(here)
	if rows.size() > PAGE_SIZE:
		var after := NightKit.small_button(k, "Suivants", "right", _change_page.bind(page + 1))
		after.disabled = page >= _last_page()
		nav.add_child(after)


func _build_friends(k: float, listed: Array) -> void:
	if _loaded:
		var entries := BUCKETS.keys().map(func(id: String) -> Array: return [id, BUCKETS[id], _peers(id).size()])
		var pills := NightKit.pills(k, entries, _bucket, _select_bucket)
		window.left.add_child(pills)
		for i in entries.size():
			pills.get_child(i).name = str(entries[i][0])
		if not _peers("received").is_empty():
			UiTheme.idle_dot(pills.get_child(1), "Demande d’ami en attente", k)
		window.left.add_child(NightKit.gap(NightKit.px(12.0, 4.0) * k))
	if listed.is_empty():
		var go := UiNight.button("Voir le classement", "gold", k, _select_social.bind("players"))
		if not _loaded:
			window.left.add_child(NightKit.empty(k, "people", "Chargement…" if _loading else "Pas encore d’ami",
				"Tes amis arrivent." if _loading else "Les amis sont disponibles en ligne. Le classement te montre déjà les autres sociétés.", go))
			return
		var words: Array = {"friends": ["Pas encore d’ami", "Invite un joueur depuis le classement pour suivre son empire et lui proposer des contrats."],
			"received": ["Aucune demande reçue", "Quand un joueur t’invite, sa demande apparaît ici."],
			"sent": ["Aucune demande envoyée", "Choisis un joueur dans le classement, puis « Ajouter en ami »."]}[_bucket]
		window.left.add_child(NightKit.empty(k, "people", words[0], words[1], go))
		return
	var list := NightKit.Rows.new(k)
	window.left.add_child(list)
	for row: Dictionary in listed:
		_add_row(list, row)


func _add_row(list: NightKit.Rows, row: Dictionary) -> void:
	var k := window.k
	var side := NightKit.px(46.0, 40.0) * k
	var medal: Control = NightKit.Seal.person(side, row.get("avatar_texture"), str(row.name))
	if _social == "players":
		var place := NightKit.Seal.place(side, int(row.rank))
		if row.get("avatar_texture") == null:
			medal.free()
			medal = place
		else:   # le rang, puis l'avatar
			var both := HBoxContainer.new()
			both.mouse_filter = MOUSE_FILTER_IGNORE
			both.add_theme_constant_override("separation", roundi(NightKit.px(12.0, 7.0) * k))
			both.add_child(place)
			both.add_child(medal)
			medal = both
	var company := str(row.get("company_name", row.name))
	var made := NightKit.Row.new(k, medal, str(row.name), ", ".join(PackedStringArray((["Toi"] if row.is_player else []) + ([company] if company != str(row.name) else []))))
	if _social == "friends" or metric == "level":
		made.show_value("Niveau %d" % int(row.level))
	else:
		made.show_value(str(row.get("compact", row.value_text)), "", UiNight.TEXT, true)
	list.add_child(made)
	made.pick(int(row.id) == _origin)
	_say(made, row)
	made.button.set_meta("rank_id", int(row.id))
	made.pressed.connect(_open_player.bind(int(row.id)))
	players[int(row.id)] = made.button


## Montant exact et titre du rang, au survol et pour le lecteur d'écran.
func _say(made: NightKit.Row, row: Dictionary) -> void:
	var tier := Ranks.tier_for(int(row.rank))
	made.button.tooltip_text = "%s, %s" % [row.name, row.value_text] + (", rang " + str(Ranks.TITRES[tier]).capitalize() if tier >= 0 else "")
	made.button.accessibility_name = "%s, %s : %s%s" % [made.button.tooltip_text, row.metric_label, row.value_text, ", choisi" if made.picked else ""]


func _open_player(id: int) -> void:
	if id == _origin and not _profile_data.is_empty():
		return
	action_pressed.emit("player:%d" % id)
	window.scroll_to_top(true)
	if players.has(id):
		players[id].grab_focus()


func show_profile(data: Dictionary) -> void:
	if _social == "friends" and _relations.get(int(data.id), {}).get("state", "") != _bucket:
		_ensure_selection()
		return
	if data == _profile_data:
		return
	if _origin != int(data.id):
		_parcel_id = -1
		_visit = false
		_confirm = -1
	_origin = int(data.id)
	_profile_data = data
	_show()


# --- Fiche -----------------------------------------------------------------------------------------------

func _show_right() -> void:
	var known := not _profile_data.is_empty() and (_social == "players" or str(_relations.get(_origin, {}).get("state", "")) == _bucket)
	window.split(known)
	var index := rows.find_custom(func(row: Dictionary) -> bool: return int(row.id) == _origin)
	var rank := int(rows[index].rank) if index >= 0 else 0
	var key := [window.k, window.small, known, _profile_data, rank, rows.size(), metric, _relations.get(_origin, {}), _blocked(_origin), _confirm == _origin, _busy, _loading, _loaded]
	if key == _right_key:
		return
	var kept := window._side_scroll.scroll_vertical if not _right_key.is_empty() and _right_key[3].get("id") == _profile_data.get("id") else 0
	_right_key = key
	NightWindow.clear_box(window.side)
	NightWindow.clear_box(window.foot)
	if not known:
		return
	var k := window.k
	var where := ("1er" if rank == 1 else "%de" % rank) + " sur %d" % rows.size() if rank > 0 else ""
	var company := str(_profile_data.company_name)
	window.side.add_child(NightKit.hero(k, NightKit.Seal.person(NightKit.px(96.0, 60.0) * k, _profile_data.get("logo"), str(_profile_data.title)), str(_profile_data.title),
		where if company == str(_profile_data.title) else "%s%s" % [company, ", " + where if not where.is_empty() else ""]))
	window.side.add_child(NightKit.gap(NightKit.px(12.0, 2.0) * k))
	_relation(k)
	var facts := NightKit.Facts.new(k)
	facts.name = "Facts"
	window.side.add_child(facts)
	for i: int in [1, 6, 3, 2, 4, 5]:
		var fact: Array = _profile_data.rows[i]
		facts.add(str(fact[0]).replace("'", "’"), str(fact[1]), UiNight.TEXT, NightKit.DUCAT if fact.size() > 2 and fact[2] else null)
	if _profile_data.get("can_friend", false) and is_instance_valid(_remote):
		var report := NightKit.link(k, "Signaler ce joueur", preload("res://empire/ui/report_dialog.gd").open.bind(self, _remote, _origin, str(_profile_data.title)))
		report.size_flags_horizontal = SIZE_SHRINK_BEGIN
		window.side.add_child(report)
		if not _blocked(_origin):
			var block := NightKit.link(k, "Bloquer ce joueur", preload("res://empire/ui/block_dialog.gd").confirm.bind(self, _remote, _origin, str(_profile_data.title)))
			block.name = "Block"
			block.size_flags_horizontal = SIZE_SHRINK_BEGIN
			window.side.add_child(block)
	_actions(k)
	window._side_scroll.set_deferred("scroll_vertical", kept)


## Lien d'amitié : état, puis le geste possible.
func _relation(k: float) -> void:
	if not _profile_data.get("can_friend", false):
		return
	var id := int(_profile_data.id)
	var bar := HBoxContainer.new()
	bar.name = "Relation"
	bar.add_theme_constant_override("separation", roundi(8.0 * k))
	bar.custom_minimum_size.y = 44.0 * k
	window.side.add_child(bar)
	if _blocked(id):
		bar.add_child(NightKit.line("Joueur bloqué", NightKit.px(15.0, 13.0) * k, UiNight.SOFT, UiNight.MEDIUM))
		var undo := NightKit.small_button(k, "Débloquer", "", _remote.block_request.bind({"peer": id, "block": false}))
		undo.name = "Unblock"
		bar.add_child(undo)
		return
	var state := str(_relations.get(id, {}).get("state", ""))
	var said: String = {"friends": "Retirer de tes amis ?" if _confirm == id else "Vous êtes amis", "received": "Veut devenir ton ami", "sent": "Demande envoyée"}.get(state, "")
	if not _loaded:
		said = "Chargement…" if _loading else "Amis indisponibles pour l’instant"
	if not said.is_empty():
		bar.add_child(NightKit.line(said, NightKit.px(15.0, 13.0) * k, UiNight.MAKE if state == "friends" and _confirm != id else UiNight.SOFT, UiNight.MEDIUM))
	if not _loaded or state == "received":
		return
	if _confirm == id and state == "friends":
		_gesture(bar, id, "keep", "Garder", "neutral")
		_gesture(bar, id, "remove", "Retirer", "sure")
	elif state == "friends":
		_gesture(bar, id, "confirm", "Retirer des amis", "neutral")
	elif state == "sent":
		_gesture(bar, id, "cancel", "Annuler la demande", "neutral")
	else:
		_gesture(bar, id, "request", "Ajouter en ami", "neutral", "people").size_flags_horizontal = SIZE_EXPAND_FILL


## Un blocage ou un déblocage vient d'être confirmé par le serveur.
func refresh_blocks() -> void:
	_show_right()


func _blocked(id: int) -> bool:
	return is_instance_valid(_remote) and _remote.blocked.has(id)


func _gesture(parent: Control, id: int, op: String, caption: String, role: String, icon := "") -> Button:
	var made: Button
	if parent == window.foot or parent.get_parent() == window.foot:
		made = UiNight.button(caption, role, window.k, _respond.bind(id, op))
		made.size_flags_horizontal = SIZE_EXPAND_FILL
	else:
		made = NightKit.small_button(window.k, caption, icon, _respond.bind(id, op))
		if role == "sure":
			UiNight.dress(made, role, window.k, NightKit.px(15.0, 14.0) * window.k)
	made.disabled = _busy or _loading
	made.name = "Friend_" + op
	parent.add_child(made)
	return made


## Bas de la fiche : ce qu'on peut faire avec ce joueur, le geste principal en doré.
func _actions(k: float) -> void:
	var asked := _loaded and str(_relations.get(_origin, {}).get("state", "")) == "received"
	var quiet := []
	var main := {}
	var land: Array = _profile_data.get("land", [])
	if not land.is_empty():
		quiet.append(["Parcelles", _open_land.bind(int(land[0].id))])
	for spec: Array in _profile_data.buttons:
		if _blocked(_origin) and str(spec[0]).get_slice(":", 0) in ["message", "contract"]:
			continue
		var go := action_pressed.emit.bind(str(spec[0]))
		if str(spec[0]).begins_with("contract:") and not asked:
			main = {"text": str(spec[1]), "go": go}
		else:
			quiet.append([str(spec[1]) if not str(spec[0]).begins_with("contract:") else "Contrat", go])
	var pair := _pair(k)
	for entry: Array in quiet:
		var button := UiNight.button(entry[0], "neutral", k, entry[1])
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.clip_text = true
		button.add_theme_font_size_override("font_size", roundi(NightKit.px(15.0, 13.0) * k))
		pair.add_child(button)
	pair.visible = not quiet.is_empty()
	if asked:
		var answer := _pair(k)
		_gesture(answer, _origin, "decline", "Refuser", "neutral")
		_gesture(answer, _origin, "accept", "Accepter", "gold")
	elif not main.is_empty():
		window.foot.add_child(UiNight.button(main.text, "gold", k, main.go))


func _pair(k: float) -> HBoxContainer:
	var made := HBoxContainer.new()
	made.add_theme_constant_override("separation", roundi(NightKit.px(10.0, 6.0) * k))
	window.foot.add_child(made)
	return made


func close_profile() -> void:
	var previous := _origin
	_origin = -1
	_profile_data = {}
	_show()
	if players.has(previous):
		players[previous].grab_focus()


func _locate() -> void:
	if _mine < 0:
		return
	_change_page(_mine / PAGE_SIZE)
	var id := int(rows[_mine].id)
	_open_player(id)
	if players.has(id):
		window._left_scroll.ensure_control_visible.call_deferred(players[id])


func _change_page(index: int) -> void:
	page = clampi(index, 0, _last_page())
	window.scroll_to_top()
	_origin = -1
	_profile_data = {}
	_show()


func context() -> Dictionary:
	return {"metric": metric, "page": page, "scroll": window._left_scroll.scroll_vertical, "focus": _origin}


func restore(data: Dictionary) -> void:
	_change_page(int(data.page))
	if players.has(int(data.focus)):
		players[int(data.focus)].grab_focus()
		action_pressed.emit("player:%d" % int(data.focus))
	window._left_scroll.set_deferred("scroll_vertical", int(data.scroll))


func _tab_key(event: InputEvent, id: String) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var keys := tabs.keys()
	var idx := keys.find(id)
	match event.keycode:
		KEY_LEFT: idx = posmod(idx - 1, keys.size())
		KEY_RIGHT: idx = posmod(idx + 1, keys.size())
		KEY_HOME: idx = 0
		KEY_END: idx = keys.size() - 1
		_: return
	accept_event()
	var wanted: String = keys[idx]
	action_pressed.emit("metric:" + wanted)
	tabs[wanted].grab_focus()
