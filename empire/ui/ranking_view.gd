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

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shell)
	shell.setup("Classement","trophy",{})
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
	line.add_child(V.text(str(row.rank),12,14,M.GOLD))
	_avatar(line,row)
	var identity := S.col(0)
	S.expand(identity)
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(identity)
	identity.add_child(V.clipped(V.text(str(row.name) + (" · Toi" if row.is_player else ""),13,15,M.TEXT,M.POPPINS_SEMI)))
	identity.add_child(V.clipped(V.text(str(row.get("company_name",row.name)),11,13,M.SOFT)))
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
	if data == _profile_data:
		return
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
	V.rule(right)
	var sc := S.scroll()
	right.add_child(sc)
	var stats: Array = _profile_data.rows
	V.stats(sc,[stats[1],stats[3],stats[2],stats[4],stats[5],stats[6]])
	var actions := S.row(8)
	right.add_child(actions)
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
