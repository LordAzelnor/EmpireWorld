extends Control
signal closed
signal action_pressed(id: String)

const S := preload("res://empire/ui/management_style.gd")
const M := preload("res://empire/ui/screen_modal.gd")
const W := preload("res://empire/ui/economy_window.gd")
const V := preload("res://empire/ui/economy_detail.gd")
const Ranks := preload("res://empire/ui/rank_banners/bandeau_classement.gd")
const PAGE_SIZE := 32
var shell := W.new()
var rows: Array = []
var tabs := {}
var players := {}
var page := 0
var metric := ""
var scroll: ScrollContainer
var list: VBoxContainer
var right: VBoxContainer
var _mine := -1
var _origin := -1
var _profile_data := {}
var _metrics := []
var _compact := false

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

func _open_land(pid: int, large := false) -> void:
	if _parcel_id < 0:
		_profile_scroll = scroll.scroll_vertical
		_plots_scroll = 0
	elif not _visit:
		_plots_scroll = scroll.scroll_vertical
	_parcel_id = pid
	_visit = large
	_draw()
	var position_y := _profile_scroll if pid < 0 else _plots_scroll
	scroll.set_deferred("scroll_vertical", 0 if large else position_y)

func leave_land() -> bool:
	if _parcel_id < 0:
		return false
	_open_land(_parcel_id if _visit else -1)
	return true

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
	_draw()
	if _reload:
		_reload = false
		_refresh_friends.call_deferred()

func _respond(id: int, op: String) -> void:
	if _busy or _loading or not _loaded or not is_instance_valid(_remote):
		return
	if op == "confirm":
		_confirm = id
		_draw()
		return
	if op == "keep":
		_confirm = -1
		_draw()
		return
	_busy = true
	var data := {"action":op,"peer":id,"id":int(_relations.get(id,{}).get("id",0))}
	_draw()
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

func _button_for(parent: Control, id: int, op: String, caption: String, gold := false) -> Button:
	var b := S.button(caption,_respond.bind(id,op),"gold" if gold else "action")
	b.custom_minimum_size.y = (35 if _compact else 38) * S.D
	b.disabled = _busy or _loading
	b.name = "Friend_" + op
	parent.add_child(b)
	return b

func _relation_header(header: Control, data: Dictionary) -> void:
	if not data.get("can_friend",false):
		return
	var id := int(data.id)
	if not _loaded:
		header.add_child(V.text("Chargement…" if _loading else "Indisponible",11,12,M.SOFT))
		return
	var state := str(_relations.get(id,{}).get("state",""))
	if _confirm == id and state == "friends":
		_button_for(header,id,"keep","Garder")
		_button_for(header,id,"remove","Retirer")
	elif state == "friends":
		var b := _button_for(header,id,"confirm","Amis")
		b.tooltip_text = "Retirer des amis"
		b.add_theme_color_override("font_color",S.RUN)
	elif state == "received":
		_button_for(header,id,"decline","Refuser")
		_button_for(header,id,"accept","Accepter",true)
	elif state == "sent":
		var b := _button_for(header,id,"cancel","Annuler la demande")
		b.tooltip_text = "Demande envoyée"
	else:
		var b := _button_for(header,id,"request","Ajouter en ami")
		b.add_theme_color_override("font_color",M.GOLD)
		b.icon = preload("res://empire/atlas/pictogrammes/people.svg")
		b.add_theme_constant_override("icon_max_width",16*S.D)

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

var _invited_by := -1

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
	_draw()

func _select_bucket(key: String) -> void:
	_bucket = key
	_confirm = -1
	_ensure_selection()
	_draw()
	scroll.scroll_vertical = 0

func _draw_friends() -> void:
	var bar := S.row(5)
	shell.body.add_child(bar)
	var labels := {"friends":"Mes amis","received":"Reçues","sent":"Envoyées"}
	for key: String in labels:
		var choice := V.choice(labels[key],key == _bucket,_select_bucket.bind(key))
		bar.add_child(choice)
		if key == "received" and not _peers(key).is_empty():
			UiTheme.idle_dot(choice, "Demande d’ami en attente", S.D)
	V.rule(shell.body)
	var gap := Control.new()
	gap.custom_minimum_size.y = (7 if _compact else 11)*S.D
	shell.body.add_child(gap)
	var split := V.split(shell.body)
	scroll = split.scroll
	list = split.list
	right = split.right
	var data := _peers(_bucket)
	for row: Dictionary in data:
		_draw_row(row)
	if data.is_empty():
		var message := str({"friends":"Aucun ami pour le moment.","received":"Aucune demande reçue.","sent":"Aucune demande envoyée."}[_bucket])
		if not _loaded:
			message = "Chargement…" if _loading else "Les amis sont disponibles en ligne."
		list.add_child(V.text(message,12,14,M.SOFT))
		right.add_child(S.button("Voir le classement",_select_social.bind("players")))
	elif not _profile_data.is_empty() and _relations.get(_origin,{}).get("state","") == _bucket:
		_draw_profile()

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shell)
	shell.setup("Social","people",{"friends":"Amis","players":"Classement"})
	shell.select_tab("players")
	shell.tab_requested.connect(_select_social)
	shell.closed.connect(closed.emit)
	_compact = V.compact()
	shell.metrics_changed.connect(_spacing)
	_spacing()
	resized.connect(_resize,CONNECT_DEFERRED)

func update_wallet(cash: int, tokens: int) -> void:
	shell.update_wallet(cash,tokens)

func _spacing() -> void:
	var compact := V.compact()
	shell.body.add_theme_constant_override("separation",0)
	shell._body_margin.add_theme_constant_override("margin_top",(7 if compact else 10) * S.D)
	shell._body_margin.add_theme_constant_override("margin_bottom",(7 if compact else 11) * S.D)

func _resize() -> void:
	if _compact != V.compact():
		_compact = V.compact()
		_draw()

func show_ranking(metrics: Array, current: String, data: Array) -> void:
	if rows == data and metric == current and _metrics == metrics:
		return
	if metric != current:
		page = 0
		_origin = -1
		_profile_data.clear()
	metric = current
	rows = data
	_metrics = metrics
	_mine = rows.find_custom(func(r: Dictionary) -> bool: return r.is_player)
	page = clampi(page,0,_last_page())
	_draw()

func _last_page() -> int:
	return maxi(0,rows.size() - 1) / PAGE_SIZE

func _draw() -> void:
	var offset := scroll.scroll_vertical if is_instance_valid(scroll) else 0
	S.clear(shell.body)
	tabs.clear()
	players.clear()
	var friends_tab: Button = shell.tabs.friends
	friends_tab.accessibility_name = "Amis"
	friends_tab.tooltip_text = ""
	UiTheme.idle_dot(friends_tab, "" if _peers("received").is_empty() else "Demande d’ami en attente", S.D)
	shell.select_tab(_social)
	if _parcel_id >= 0:
		var land: Array = _profile_data.get("land",[])
		var idx := land.find_custom(func(p: Dictionary) -> bool: return int(p.id) == _parcel_id)
		if idx >= 0:
			var page_view := preload("res://empire/ui/social_parcels.gd")
			scroll = page_view.draw(shell.body,_profile_data,idx,_visit,_open_land,action_pressed.emit)
			# Les instantanés du monde peuvent arriver pendant la lecture de la liste ou de la visite.
			scroll.set_deferred("scroll_vertical",offset)
			return
		_parcel_id = -1
		_visit = false
	if not _problem.is_empty():
		var error_bar := S.row(5)
		shell.body.add_child(error_bar)
		var message := V.clipped(V.text(_problem,11,13,M.SOFT))
		S.expand(message)
		error_bar.add_child(message)
		error_bar.add_child(S.button("Actualiser",_refresh_friends))
	if _social == "friends":
		_draw_friends()
		scroll.set_deferred("scroll_vertical",offset)
		return
	var bar := S.row(5)
	shell.body.add_child(bar)
	var group := ButtonGroup.new()
	for pair: Array in _metrics:
		var id := str(pair[0])
		var b := V.choice("Entreprises" if id == "enterprise_value" else str(pair[1]).replace("'","’"), id == metric, action_pressed.emit.bind("metric:"+id))
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(id == metric)
		b.gui_input.connect(_tab_key.bind(id))
		tabs[id] = b
		bar.add_child(b)
	var count := V.text("%d joueur%s" % [rows.size(),"s" if rows.size() > 1 else ""],11,13,M.SOFT)
	S.expand(count)
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(count)
	V.rule(shell.body)
	var gap := Control.new()
	gap.custom_minimum_size.y = (7 if _compact else 11) * S.D
	shell.body.add_child(gap)
	var split := V.split(shell.body)
	scroll = split.scroll
	list = split.list
	right = split.right
	for idx in range(page * PAGE_SIZE,mini(rows.size(),(page + 1) * PAGE_SIZE)):
		_draw_row(rows[idx])
	if rows.size() > 0:
		var nav := S.row(4)
		list.add_child(nav)
		for pair: Array in [["‹",page-1,"Joueurs précédents"],["Ma position",(_mine / PAGE_SIZE) if _mine >= 0 else -1,"Ma position"],["›",page+1,"Joueurs suivants"]]:
			if rows.size() <= PAGE_SIZE and pair[0] != "Ma position":
				continue
			var b := V.action(nav,pair[0],_locate if pair[0] == "Ma position" else _change_page.bind(int(pair[1])))
			b.accessibility_name = pair[2]
			b.disabled = int(pair[1]) < 0 or int(pair[1]) > _last_page()
	if _profile_data.is_empty():
		right.add_child(V.text("Choisissez une société." if not rows.is_empty() else "Aucun joueur classé.",12,14,M.SOFT))
	else:
		_draw_profile()
	scroll.set_deferred("scroll_vertical",offset)

func _draw_row(row: Dictionary) -> void:
	var values := V.item(list,_origin == int(row.id),50 if _compact else 62, _open_player.bind(int(row.id)))
	var b: Button = values[0]
	var line: HBoxContainer = values[1]
	players[int(row.id)] = b
	b.set_meta("rank_id",int(row.id))
	b.tooltip_text = "%s · %s" % [row.name,row.value_text]
	var tier := Ranks.tier_for(int(row.rank))
	b.accessibility_description = "%s · %s" % [row.metric_label,row.value_text]
	if tier >= 0:
		b.tooltip_text += " · " + str(Ranks.TITRES[tier]).capitalize()
	b.accessibility_name = b.tooltip_text
	if _social == "players":
		line.add_child(V.text(str(row.rank),12,14,M.GOLD))
	_avatar(line,row)
	var identity := S.col(0)
	S.expand(identity)
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(identity)
	identity.add_child(V.clipped(V.text(str(row.name) + (" · Toi" if row.is_player else ""),13,15,M.TEXT,M.POPPINS_SEMI)))
	identity.add_child(V.clipped(V.text(str(row.get("company_name",row.name)),11,13,M.SOFT)))
	if _social == "friends":
		line.add_child(V.text("Niv. %d" % int(row.level),12,14,M.SOFT))
	else:
		line.add_child(V.text(("Niv. " if metric == "level" else "") + str(row.get("compact",row.value_text)),12,14,M.TEXT,M.POPPINS_SEMI))
	line.add_child(V.text("›",11,14,M.SOFT))
	for child: Control in line.find_children("*","Control",true,false):
		child.mouse_filter = MOUSE_FILTER_IGNORE

func _avatar(parent: Control, row: Dictionary) -> void:
	var tex: Texture2D = row.get("avatar_texture")
	var ring := S.panel(M.BAR,M.GOLD_EDGE,25,1,1)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(ring)
	if tex != null:
		var icon := S.picture(tex,32 if _compact else 40)
		var material := ShaderMaterial.new()
		material.shader = Ranks.MASQUE
		icon.material = material
		ring.add_child(icon)
	else:
		var letter := V.text(str(row.name).left(1),15,17,M.GOLD)
		letter.custom_minimum_size = Vector2.ONE * (32 if _compact else 40) * S.D
		letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ring.add_child(letter)

func _open_player(id: int) -> void:
	action_pressed.emit("player:%d" % id)
	if players.has(id):
		players[id].grab_focus()

func show_profile(data: Dictionary) -> void:
	if _social == "friends" and _relations.get(int(data.id),{}).get("state","") != _bucket:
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
	_draw()

func _draw_profile() -> void:
	var header := S.row(8)
	right.add_child(header)
	_avatar(header,{"name":_profile_data.title,"avatar_texture":_profile_data.get("logo")})
	var identity := S.col(0)
	S.expand(identity)
	header.add_child(identity)
	identity.add_child(V.clipped(V.text(str(_profile_data.title),16,22,M.TEXT,M.PLAYFAIR)))
	identity.add_child(V.clipped(V.text(str(_profile_data.company_name),11,13,M.SOFT)))
	_relation_header(header,_profile_data)
	V.rule(right)
	var sc := S.scroll()
	right.add_child(sc)
	var stats: Array = _profile_data.rows
	V.stats(sc,[stats[1],stats[3],stats[2],stats[4],stats[5],stats[6]])
	if _profile_data.get("can_friend",false) and is_instance_valid(_remote):
		V.action(sc,"Signaler ce joueur",preload("res://empire/ui/report_dialog.gd").open.bind(self,_remote,_origin,str(_profile_data.title)))
	var actions := S.row(8)
	right.add_child(actions)
	var land: Array = _profile_data.get("land",[])
	if not land.is_empty():
		var plots := V.action(actions,"Parcelles",_open_land.bind(int(land[0].id)))
		plots.tooltip_text = "Voir les parcelles de " + str(_profile_data.title)
		if not _compact:
			plots.icon = preload("res://empire/atlas/pictogrammes/map.svg")
			plots.add_theme_constant_override("icon_max_width",17*S.D)
	for spec: Array in _profile_data.buttons:
		V.action(actions,str(spec[1]),action_pressed.emit.bind(str(spec[0])),str(spec[1]) == "Contrat")

func close_profile() -> void:
	var previous := _origin
	_origin = -1
	_profile_data = {}
	_draw()
	if players.has(previous):
		players[previous].grab_focus()

func _locate() -> void:
	if _mine < 0:
		return
	_change_page(_mine / PAGE_SIZE)
	var id := int(rows[_mine].id)
	_open_player(id)
	if players.has(id):
		scroll.ensure_control_visible.call_deferred(players[id])

func _change_page(index: int) -> void:
	page = clampi(index,0,_last_page())
	scroll.scroll_vertical = 0
	_origin = -1
	_profile_data = {}
	_draw()

func context() -> Dictionary:
	return {"metric":metric,"page":page,"scroll":scroll.scroll_vertical,"focus":_origin}

func restore(data: Dictionary) -> void:
	_change_page(int(data.page))
	if players.has(int(data.focus)):
		players[int(data.focus)].grab_focus()
		action_pressed.emit("player:%d" % int(data.focus))
	scroll.set_deferred("scroll_vertical",int(data.scroll))

func _tab_key(event: InputEvent, id: String) -> void:
	if not event is InputEventKey or not event.pressed:
		return
	var keys := tabs.keys()
	var idx := keys.find(id)
	match event.keycode:
		KEY_LEFT: idx = posmod(idx-1,keys.size())
		KEY_RIGHT: idx = posmod(idx+1,keys.size())
		KEY_HOME: idx = 0
		KEY_END: idx = keys.size()-1
		_: return
	accept_event()
	action_pressed.emit("metric:" + str(keys[idx]))
	tabs[keys[idx]].grab_focus()
