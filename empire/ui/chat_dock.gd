class_name ChatDock
extends Control
## Couche indépendante des vues de gestion : leur sélection et leur défilement sont conservés.
signal unread_changed(count: int)
signal threads_changed(threads: Array)

const GROUP := &"session_chat"
const LAYER := 43   # les fenêtres occupent 38 et 39, le signalement depuis le tchat 44
const TARGET := Vector2(72, 50)
const GAP := 6.0

var remote: RemoteAuthority
var _tab := Button.new()
var _mention_badge: Label
var _mention_revision := 0
# Le voile ne laisse traverser que les contrôles du filtre accessibles.
# Tous les autres gestes restent consommés, y compris pendant la translation.
class ChatShield extends Button:
	var allow_filter: Callable

	func _has_point(point: Vector2) -> bool:
		return Rect2(Vector2.ZERO, size).has_point(point) and not (allow_filter.is_valid() and allow_filter.call(point))


var _shield := ChatShield.new()
var _filter: ParcelFilter
var _return_filter := false
var _return_chat := false
var _switching := false
var _rail := Control.new()
var _drawer := PanelContainer.new()
var _clip := Control.new()
var _content := VBoxContainer.new()
var _anchor := Vector2.ZERO
var _safe_x := 0.0
var _clip_left := false
var _chevron := TextureRect.new()
var _tab_general: Button
var _tab_private: Button
var _general_holder: VBoxContainer
var _private_holder: VBoxContainer
var _page := "general"
var _thread: ChatThread
var _thread_banner: PanelContainer
var _global: ChatThread
var _inbox_scroll: ScrollContainer
var _inbox_y := 0
var _list: VBoxContainer
var _threads: Array = []
var _drafts: Dictionary = {}
var _open := false
var _slide := 0.0
var _tween: Tween
var _held_tween: Tween
var _pending := false
var _refreshing := false
var _generation := 0
var _global_seen := 0
var _global_last := 0
var _inbox_error := ""
var _layout_key := Rect2()
var _layout_unit := 0.0
var _layout_canvas := Vector2.ZERO
var _layout_in := 0.0
var _unread_total := 0
var _header: PanelContainer
var _heading: Label
var _status: Label
var _status_dot: Label
var _pages: HBoxContainer
var _sharp := false
var _global_dot: Panel
var _tab_icon := TextureRect.new()
var _tab_layout := []
var _blocked := false


## La zone réservée n'existe qu'en présence du tchat de session.
static func left_limit(node: Node) -> float:
	if not node.is_inside_tree():
		return 0.0
	var dock := node.get_tree().get_first_node_in_group(GROUP) as ChatDock
	return dock.tab_end() + GAP * UiNight.pixel() if dock != null and dock._tab.is_visible_in_tree() else 0.0


## Les fonds de fenêtre interceptent _input avant la distribution GUI. Ils doivent laisser
## la languette et le tiroir traiter le geste en entier, sans fermer la fenêtre sous-jacente.
static func owns_input(node: Node, event: InputEvent) -> bool:
	var dock := node.get_tree().get_first_node_in_group(GROUP) as ChatDock
	if dock == null or not dock._tab.is_visible_in_tree():
		return false
	if not dock._blocked and dock._shield.visible:
		return true
	return (event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag) and dock._contains(dock._tab, event.position)


static func reserve_left(node: Node, room: Rect2) -> Rect2:
	var end := room.end
	room.position.x = maxf(room.position.x, left_limit(node))
	room.end = end
	return room


func setup(authority: RemoteAuthority) -> void:
	remote = authority
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_to_group(GROUP)
	# Le voile transparent empêche un clic de fermeture de traverser le tiroir,
	# même quand le toucher génère un second événement de souris.
	_shield.mouse_force_pass_scroll_events = false
	_shield.flat = true
	_shield.focus_mode = FOCUS_NONE
	_shield.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		_shield.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_shield.pressed.connect(func() -> void: _toggle(false))
	_shield.hide()
	add_child(_shield)
	_rail.clip_contents = true
	_rail.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_rail)
	_rail.add_child(_drawer)
	_drawer.mouse_force_pass_scroll_events = false
	_drawer.mouse_filter = MOUSE_FILTER_STOP
	_drawer.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
	_drawer.scale = Vector2.ONE * _canvas_units_per_pixel()
	_drawer.add_theme_stylebox_override("panel", UiNight.frame(1.0, true, 6, 6, 7))
	_drawer.hide()
	_build_drawer()
	_tab.name = "SessionChat"
	_tab.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_tab.mouse_force_pass_scroll_events = false
	_tab_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tab_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_tab_icon.modulate = UiNight.GOLD_LIGHT
	_tab_icon.mouse_filter = MOUSE_FILTER_IGNORE
	_tab_icon.texture = ChatSkin.icon(ChatSkin.Glyph.CHAT)
	_tab.add_child(_tab_icon)
	_chevron.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_chevron.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_chevron.modulate = UiNight.GOLD_LIGHT
	_chevron.mouse_filter = MOUSE_FILTER_IGNORE
	_tab.add_child(_chevron)
	_global_dot = Panel.new()
	_global_dot.mouse_filter = MOUSE_FILTER_IGNORE
	_tab.add_child(_global_dot)
	_mention_badge = UiNight.label("@", 14, UiNight.INK, UiNight.SEMI)
	_mention_badge.name = "MentionBadge"
	_mention_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tab.add_child(_mention_badge)
	_mention_badge.hide()
	# Pendant un appui rapide, garder la cible sous le doigt jusqu’au relâchement.
	# La validation standard du Button unifie toucher et clic émulé.
	_tab.button_down.connect(func() -> void:
		if _tween and _tween.is_running():
			_held_tween = _tween
			_held_tween.pause())
	_tab.button_up.connect(func() -> void:
		if _held_tween and _held_tween.is_valid():
			_held_tween.play()
		_held_tween = null)
	_tab.pressed.connect(func() -> void: _toggle(not _open))
	add_child(_tab)
	_layout_tab()
	_update_tab()
	if remote != null:
		remote.status_changed.connect(_display_status)
		remote.chat_event.connect(_event)
		remote.chat_connected.connect(_connected)
		remote.blocks_changed.connect(_blocks_changed)
		_connected()

func _refresh_mentions() -> void:
	_mention_revision += 1
	var revision := _mention_revision
	var result := await remote.chat_request("mentions")
	if revision == _mention_revision and not result.has("error"):
		_set_mentioned(bool(result.unread))

func _set_mentioned(unread: bool) -> void:
	_mention_badge.visible = unread
	_update_tab()


func _connected() -> void:
	_refresh_mentions()
	refresh_inbox()
	var gen := _generation
	var r := await remote.chat_request("global")
	if gen == _generation and not r.has("error") and not r.messages.is_empty():
		_global_last = maxi(_global_last, int(r.messages.back().id))
		_update_tab()

## Blocage ou déblocage : les fils ouverts sont relus, la conversation privée d'un joueur bloqué se ferme.
func _blocks_changed() -> void:
	if not visible:
		return
	if is_instance_valid(_global):
		_general_holder.remove_child(_global)
		_global.queue_free()
		_global = null
		_ensure_global()
	if is_instance_valid(_thread) and remote.blocked.has(int(_thread.channel)):
		_show_inbox()
	_refresh_mentions()
	refresh_inbox()


func _event(event: Dictionary) -> void:
	if not visible:
		return
	if event.type in ["chat_mentions_read", "chat_removed"]:
		if is_instance_valid(_global):
			_global.receive(event)
		_refresh_mentions()
		return
	if event.type == "chat_message" and event.message.recipient_id == null:
		if bool(event.message.get("mention_unread", false)):
			_set_mentioned(true)
			_refresh_mentions()
		_global_last = maxi(_global_last, int(event.message.id))
		if _open and _page == "general":
			_global_seen = _global_last
		_update_tab()
		if is_instance_valid(_global):
			_global.receive(event)
		return
	if is_instance_valid(_thread):
		_thread.receive(event)
	refresh_inbox()

func _update_tab() -> void:
	_tab.visible = remote != null and remote.status != "offline"
	_tab.disabled = _blocked or (not _open and remote != null and remote.status != "online")
	_tab.modulate.a = 0.6 if _tab.disabled else 1.0
	_tab.tooltip_text = "Fermer le tchat" if _open else "Ouvrir le tchat"
	_tab.accessibility_name = _tab.tooltip_text
	if _mention_badge.visible:
		_tab.accessibility_name += " · mention non lue"
	elif _unread_total > 0 or _global_last > _global_seen:
		_tab.accessibility_name += " · messages non lus"
	_chevron.texture = ChatSkin.icon(ChatSkin.Glyph.BACK if _open else ChatSkin.Glyph.NEXT)
	_global_dot.visible = (_global_last > _global_seen or _unread_total > 0) and not _mention_badge.visible
	if _tab_general != null:
		var fresh: bool = _page != "general" and _global_last > _global_seen
		_tab_general.text = "Général" + ("  •" if fresh else "")
		_tab_general.accessibility_name = "Discussion générale" + (", nouveaux messages" if fresh else "")

func refresh_inbox() -> void:
	if remote == null or not visible:
		return
	if _refreshing:
		_pending = true
		return
	var gen := _generation
	_refreshing = true
	while true:
		_pending = false
		var r := await remote.chat_request("inbox")
		if gen != _generation or not is_inside_tree():
			return
		_inbox_error = str(r.get("error", ""))
		if not r.has("error"):
			_threads = r.threads
			_unread_total = int(r.total)
			_style_tabs()
			_update_tab()
			unread_changed.emit(_unread_total)
			threads_changed.emit(_threads)
		if is_instance_valid(_list):
			_render_list()
		if not _pending:
			break
	_refreshing = false

func _new_chat(parent: Control, channel: String, display_name: String) -> ChatThread:
	var view := ChatThread.new()
	parent.add_child(view)
	view.setup(remote, channel, display_name, _drafts)
	return view

## Bord droit de la languette, en coordonnées du viewport.
func tab_end() -> float:
	# Les fenêtres sous le tiroir gardent la réservation de la languette fermée.
	return _anchor.x + _tab.size.x if _tab.is_visible_in_tree() else 0.0


func _can_open() -> bool:
	return is_visible_in_tree() and remote != null and remote.status == "online" and _blocking_dialog() == null


func _blocking_dialog() -> NightDialog:
	for shade: ModalBackdrop in get_tree().get_nodes_in_group(&"modal_backdrops"):
		if shade.get_parent() is NightDialog and shade.is_visible_in_tree() and not shade.get_parent().is_queued_for_deletion():
			return shade.get_parent()
	return null


func _sync_blocker() -> void:
	var dialog := _blocking_dialog()
	if (dialog != null) == _blocked:
		return
	_blocked = dialog != null
	var layer := get_canvas_layer_node()
	if layer:
		# Une confirmation garde systématiquement la priorité. La languette
		# reste dessinée sous le voile et ne ferme pas la confirmation.
		layer.layer = mini(LAYER, dialog._shade._layer() - 1) if _blocked else LAYER
	_update_tab()


func link_filter(control: ParcelFilter) -> void:
	_filter = control
	_filter.opened.connect(_filter_opened)
	_filter.closed.connect(_filter_closed)
	_shield.allow_filter = _filter_hit


func _filter_available() -> bool:
	return is_instance_valid(_filter) and _filter.is_visible_in_tree() and not _blocked and not get_tree().get_nodes_in_group(&"modal_backdrops").any(func(node: Node) -> bool:
		return node.is_visible_in_tree() and not node.is_queued_for_deletion())


func _filter_hit(point: Vector2) -> bool:
	if not _open or not _filter_available():
		return false
	return _filter._button.get_global_rect().has_point(point) or (_filter.is_open() and _filter._panel.get_global_rect().has_point(point))


func _crosses_filter() -> bool:
	if not is_instance_valid(_filter) or not _filter.is_open() or not _filter_available():
		return false
	var panel := _filter._panel.get_global_rect()
	var drawer := _drawer.get_global_rect()
	drawer.position.x = 0
	var tab := _tab.get_global_rect()
	tab.position.x = maxf(drawer.end.x, _safe_x)
	return panel.intersects(drawer) or panel.intersects(tab)


func _fold_filter() -> void:
	_switching = true
	_filter.close()
	_switching = false
	_return_filter = true


func _filter_opened() -> void:
	if not _open or not _crosses_filter():
		return
	# Attendre la fin du mouvement pour révéler le panneau de droite.
	_return_chat = not _return_filter
	_fold_filter()
	_toggle(false)


func _filter_closed() -> void:
	if not _switching and _return_chat:
		_return_chat = false
		if _filter_available():
			_toggle(true)


func _toggle(open: bool) -> void:
	if open == _open or (open and not _can_open()):
		return
	_open = open
	if open:
		_shield.show()
		_drawer.show()
		_show_page(_page)
		_layout(UiTheme.available_rect(size))
		if _crosses_filter():
			var returning := _return_chat
			_return_chat = false
			_fold_filter()
			if returning:
				_return_filter = false
		_tab.grab_focus(true)
	else:
		_release_edit(_drawer)
	if is_instance_valid(_global):
		_global.set_process(false)
	_update_tab()
	if _tween:
		_tween.kill()
	var goal := 1.0 if open else 0.0
	if UiNight.still() or not _tab.visible or is_equal_approx(_slide, goal):
		_set_slide(goal)
		_end_slide()
		return
	_tween = create_tween()
	_tween.tween_method(_set_slide, _slide, goal, 0.18 * absf(goal - _slide)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_end_slide)


func _end_slide() -> void:
	if not _open:
		_safe_x = _anchor.x
		_tab.position.y = _anchor.y
		_set_slide(0.0)
	_drawer.visible = _open
	_shield.visible = _open
	if not _open and _return_filter:
		_return_filter = false
		if _filter_available() and not _filter.is_open():
			_filter.toggle()
		else:
			_return_chat = false
	if is_instance_valid(_global):
		_global.set_process(_open)


func _ensure_global() -> void:
	if not is_instance_valid(_global):
		_global = _new_chat(_general_holder, "global", "Tchat général")
		_global.size_flags_vertical = SIZE_EXPAND_FILL


## Tiroir : titre et état de la connexion, choix Général ou Privé, puis une page à la fois.
func _build_drawer() -> void:
	# La fenêtre de découpe protège le texte en mouvement sans recomposer les lignes.
	var paper := Control.new()
	_drawer.add_child(paper)
	paper.add_child(_clip)
	_clip.clip_contents = true
	_clip.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var box := _content
	_clip.add_child(box)
	box.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 0)
	_header = ChatSkin.band(box, ChatSkin.box(Color.TRANSPARENT, 0, 14, 0))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	_header.add_child(header)
	var titles := NightKit.column()
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(titles)
	_heading = ChatSkin.label("Discussion", 23, ChatSkin.INK, UiNight.PLAYFAIR)
	titles.add_child(_heading)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 6)
	header.add_child(status_row)
	_status_dot = ChatSkin.label("●", 12)
	status_row.add_child(_status_dot)
	_status = ChatSkin.label("", 13)
	status_row.add_child(_status)
	_display_status(remote.status if remote != null else "solo")
	var strip := ChatSkin.band(box, ChatSkin.box(Color.TRANSPARENT, 0, 14, 4))
	_pages = HBoxContainer.new()
	_pages.add_theme_constant_override("separation", 6)
	strip.add_child(_pages)
	_general_holder = VBoxContainer.new()
	_general_holder.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_general_holder)
	_private_holder = VBoxContainer.new()
	_private_holder.size_flags_vertical = SIZE_EXPAND_FILL
	box.add_child(_private_holder)
	_private_holder.hide()
	_style_tabs()


func _style_tabs() -> void:
	if _tab_general == null:
		for page: String in ["general", "private"]:
			var made := Button.new()
			made.name = page.capitalize()
			made.pressed.connect(_show_page.bind(page))
			_pages.add_child(made)
		_tab_general = _pages.get_child(0)
		_tab_private = _pages.get_child(1)
	_tab_private.text = "Privé" + ("  %d" % _unread_total if _unread_total > 0 else "")
	_tab_private.accessibility_name = "Messages privés" + (", %d non lus" % _unread_total if _unread_total > 0 else "")
	for button: Button in [_tab_general, _tab_private]:
		var on := (button == _tab_general) == (_page == "general")
		button.custom_minimum_size = Vector2(44, 44)
		button.add_theme_font_override("font", UiNight.font(UiNight.MEDIUM))
		button.add_theme_font_size_override("font_size", 14)
		for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(state, UiNight.GOLD_LIGHT if on else UiNight.SOFT)
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			var face := UiNight.box(UiNight.PICKED if on else (UiNight.TONE if state == "normal" else UiNight.TONE_UP), 20.0, 15.0)
			face.expand_margin_top = -3   # 38 de haut à l'œil, 44 sous le doigt
			face.expand_margin_bottom = -3
			button.add_theme_stylebox_override(state, face)
		button.add_theme_stylebox_override("focus", UiNight.focus(1.0, 20.0))


func _display_status(status: String) -> void:
	var labels := {"online": "En ligne", "reconnecting": "Reconnexion…", "offline": "Hors ligne", "solo": "Mode solo"}
	_status.text = labels.get(status, "Hors ligne")
	if is_instance_valid(_global_dot):
		_update_tab()
		if status == "offline":
			_toggle(false)
	_status_dot.add_theme_color_override("font_color", UiNight.MAKE if status == "online" else UiNight.SELL)


func _show_page(page: String) -> void:
	_page = page
	_general_holder.visible = page == "general"
	_private_holder.visible = page == "private"
	if page == "general":
		_global_seen = _global_last
		_release_edit(_private_holder)
		_ensure_global_if_open()
	else:
		_release_edit(_general_holder)
		if _private_holder.get_child_count() == 0:
			_show_inbox()
		refresh_inbox()
	_style_tabs()
	_update_tab()


func _ensure_global_if_open() -> void:
	if _open:
		_ensure_global()


func _release_edit(parent: Control) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus and parent.is_ancestor_of(focus):
		focus.release_focus()
		if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
			DisplayServer.virtual_keyboard_hide()

func _set_slide(value: float) -> void:
	_slide = value
	var width := _drawer.size.x * _drawer.scale.x
	var seam := value * width
	_drawer.position.x = seam - width
	_tab.position.x = maxf(seam, _safe_x)
	# Seul le fond décoratif se prolonge sous la caméra. Le focus reste dans la cible.
	var extension := _tab.position.x - seam
	if not is_equal_approx(_tab.get_theme_stylebox("normal").expand_margin_left, extension):
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			_tab.get_theme_stylebox(state).expand_margin_left = extension
	var hidden_width := -_drawer.position.x / _drawer.scale.x if _clip_left else 0.0
	_clip.offset_left = minf(hidden_width, _drawer.size.x - _drawer.get_theme_stylebox("panel").get_minimum_size().x)
	_content.offset_left = -_clip.offset_left


func _process(delta: float) -> void:
	_layout_in -= delta
	if not is_visible_in_tree():
		return
	_sync_blocker()
	if _open and _crosses_filter():
		_fold_filter()
	if _layout_in > 0:
		return
	_layout_in = 0.10
	_layout_tab()
	var rect := UiTheme.available_rect(size)
	if rect != _layout_key or size != _layout_canvas or _layout_unit != _canvas_units_per_pixel():
		_layout_unit = _canvas_units_per_pixel()
		_layout_canvas = size
		_layout_key = rect
		_layout(rect)

func _canvas_units_per_pixel() -> float:
	if not UiTheme.phone_layout() and not UiTheme.narrow_layout() and is_inside_tree():
		return UiNight.unit()
	var window := UiTheme.window_size()
	return 1.0 / maxf(0.1, minf(window.x / 1920.0, window.y / 1080.0))


## Facteur de réduction du tchat selon la fenêtre (en pixels réels) : 1 dès 1100 px de large, jusqu'à 0,6 en dessous ;
## 1 aussi en portrait (< 566 px) et sur téléphone en paysage (compact et bas), dont la mise en page est propre.
static func shrink_for(area: Vector2, compact: bool) -> float:
	if area.x < 566.0 or (area.y < 566.0 and compact):
		return 1.0
	return clampf(area.x / 1100.0, 0.6, 1.0)


## L'ancrage ignore les vues, le défilement, l'animation et le clavier.
## row_area ne restitue le bord que si la bande entière échappe à la découpe élargie.
func _layout_tab() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var safe := UiTheme.safe_rect(size)
	var unit := UiNight.pixel()
	var key := [size, safe, UiTheme.window_cutouts(), unit]
	if _tab_layout == key:
		return
	_tab_layout = key.duplicate(true)
	var target := (TARGET * unit).max(Vector2.ONE * UiTheme.tap())
	var top := safe.get_center().y - target.y * 0.5
	var band := UiTheme.row_area(size, safe, top, top + target.y)
	_tab.custom_minimum_size = target
	_tab.size = target
	_anchor = Vector2(band.position.x, top)
	_safe_x = _anchor.x
	_tab.position.y = top
	ChatSkin.tab_face(_tab, unit)
	_tab_icon.size = Vector2.ONE * 32.0 * unit
	_tab_icon.position = (target - _tab_icon.size) * 0.5 - Vector2.RIGHT * 8 * unit
	_chevron.size = Vector2.ONE * 16 * unit
	_chevron.position = (target - _chevron.size) * 0.5 + Vector2.RIGHT * 16 * unit
	_global_dot.add_theme_stylebox_override("panel", UiNight.box(UiNight.BADGE, 5.0 * unit))
	_global_dot.size = Vector2.ONE * 9.0 * unit
	_global_dot.position = Vector2(target.x - 16.0 * unit, 6.0 * unit)
	_mention_badge.add_theme_stylebox_override("normal", UiNight.box(UiNight.GOLD_LIGHT, 10.0 * unit))
	_mention_badge.add_theme_font_size_override("font_size", roundi(12.0 * unit))
	_mention_badge.size = Vector2.ONE * 20.0 * unit
	_mention_badge.position = Vector2(target.x - 24.0 * unit, 3.0 * unit)
	_set_slide(_slide)
	_layout_key = Rect2()   # le rail suit le déplacement du poinçon, même à taille constante


func _layout(rect: Rect2) -> void:
	if rect.size.x <= 0:
		return
	# Le clavier peut couvrir le bas du bouton. Ne corriger que le dépassement,
	# sans modifier la réservation de la languette dans la vue sous-jacente.
	if _open:
		var y := clampf(_anchor.y, rect.position.y, maxf(rect.position.y, rect.end.y - _tab.size.y))
		_tab.position.y = y
		_safe_x = UiTheme.row_area(size, rect, y, y + _tab.size.y).position.x
	_rail.position = Vector2(0, rect.position.y)
	_rail.size = Vector2(rect.end.x, rect.size.y)
	# Le papier est composé en pixels de référence, puis converti dans le canevas du jeu.
	var unit := _canvas_units_per_pixel()
	var area := rect.size / unit
	# Fenêtre réduite (navigateur PC) : sous 1100 px de large le tchat rétrécit avec la fenêtre (jusqu'à 60 %), au lieu de garder sa taille fixe.
	# Sur téléphone (paysage bas) et en portrait, la mise en page reste celle d'avant ; à partir de 1100 px elle est inchangée.
	var shrink := shrink_for(area, UiTheme.compact_mode())
	if shrink < 1.0:
		unit *= shrink
		area = rect.size / unit
	var low := area.y < 566
	var portrait := area.x < 566
	var top := 49.0 if low else (64.0 if portrait else 82.0)
	var bottom := 4.0 if low else 16.0
	var width := clampf(area.x * 0.32, 366.0, 520.0)
	if portrait:
		width = minf(430.0, area.x)
	elif UiTheme.narrow_layout():
		width = minf(430.0, size.x * 0.45 / unit)
		top = 8.0
		bottom = 8.0
	# Quand le clavier réduit la zone, la priorité revient au canal et à sa saisie.
	if area.y < 275:
		top = 2.0
	var typing := rect.end.y + unit < UiTheme.safe_rect(size).end.y
	_header.visible = area.y >= 240
	# Le bandeau du canal privé comporte déjà son propre retour et son auteur.
	# Pendant la saisie, rendre aux messages la hauteur des deux onglets.
	_pages.get_parent().visible = not (typing and (area.y < 186 or (area.y < 240 and _page == "private" and is_instance_valid(_thread))))
	if is_instance_valid(_thread_banner):
		# Sur une vue encore plus courte, le destinataire reste dans la saisie.
		_thread_banner.visible = not typing or area.y >= 186
	_header.custom_minimum_size.y = 46 if low else 66
	_heading.add_theme_font_size_override("font_size", 19 if low else 23)
	if not low and not portrait and not UiTheme.narrow_layout():   # sur PC, entre les deux barres
		var hud := get_tree().get_first_node_in_group(&"world_navigation")
		if hud != null and hud.is_visible_in_tree():
			top = (hud.status_bottom() - rect.position.y) / unit + 16.0
			bottom = (rect.end.y - hud.nav_top()) / unit + 16.0
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if not is_equal_approx(_drawer.scale.x, unit):
		_drawer.scale = Vector2.ONE * unit
		_sharp = false
	if not _sharp and _drawer.visible:   # les textes déjà posés gardent la finesse de l'ancienne échelle : on la leur fait recalculer
		_drawer.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_DISABLED
		_drawer.oversampling_with_scale = OVERSAMPLING_WITH_SCALE_ENABLED
		_sharp = true
	# Fond bord à bord, mais marges intérieures calculées en unités du tiroir.
	var face := _drawer.get_theme_stylebox("panel")
	_clip_left = rect.position.x > 0
	face.content_margin_left = maxf(6, rect.position.x / unit)
	width = minf(width, (_rail.size.x - _tab.size.x) / unit)
	_drawer.size = Vector2(maxf(1, width), minf(845, maxf(1, area.y - top - bottom)))
	_drawer.position.y = top * unit
	_set_slide(_slide)
	var current := _thread if _page == "private" else _global
	if _open and is_instance_valid(current):
		current.follow_keyboard(typing)


func _clear_private() -> void:
	_release_edit(_private_holder)
	_thread = null
	_thread_banner = null
	_inbox_scroll = null
	_list = null
	for child in _private_holder.get_children():
		_private_holder.remove_child(child)
		child.queue_free()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _tab.disabled and owns_input(self, event) and not _shield.visible:
		get_viewport().set_input_as_handled()
		return
	if not _open:
		return
	if event.is_action_pressed("ui_cancel") and close_top():
		get_viewport().set_input_as_handled()
		return
	if _blocked:
		return
	if event.is_action_pressed("ui_focus_next") or event.is_action_pressed("ui_focus_prev"):
		var stops := find_children("*", "Control", true, false).filter(func(c: Control) -> bool:
			return c.focus_mode == FOCUS_ALL and c.is_visible_in_tree() and not (c is BaseButton and c.disabled))
		if not stops.is_empty():
			var step := 1 if event.is_action_pressed("ui_focus_next") else -1
			var focus := get_viewport().gui_get_focus_owner()
			(stops[posmod(stops.find(focus) + step, stops.size())] as Control).grab_focus()
		get_viewport().set_input_as_handled()


func _contains(control: Control, point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, control.size).has_point(control.get_global_transform_with_canvas().affine_inverse() * point)


func open_thread(peer: int, display_name: String, _from_inbox := false) -> void:
	if not _can_open():
		return
	_page = "private"
	_general_holder.hide()
	_private_holder.show()
	_clear_private()
	_open_thread_view(peer, display_name)
	_style_tabs()
	if not _open:
		_toggle(true)


func open_inbox(restore := false) -> void:
	if not _can_open():
		return
	if not restore:
		_inbox_y = 0
	_show_page("private")
	if _private_holder.get_child_count() == 0 or _thread != null:
		_show_inbox()
	if not _open:
		_toggle(true)


func _avatar_of(peer: int) -> int:
	return AvatarAtlas.index_in(remote.profiles.get(peer, {})) if remote != null else 0


func _open_thread_view(peer: int, display_name: String) -> void:
	var band := ChatSkin.band(_private_holder, ChatSkin.box(Color.TRANSPARENT, 0, 8, 2))
	_thread_banner = band
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	band.add_child(head)
	var back := UiNight.round_button("left", "Retour aux conversations", 44.0, 20.0)
	back.pressed.connect(_back_to_inbox)
	head.add_child(back)
	head.add_child(_portrait(peer, display_name, 32.0))
	var who := NightKit.line(display_name, 15, ChatSkin.INK, UiNight.SEMI)
	head.add_child(who)
	_thread = _new_chat(_private_holder, str(peer), display_name)
	_thread.size_flags_vertical = SIZE_EXPAND_FILL


func _portrait(peer: int, display_name: String, side: float) -> Control:
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(side, side)
	slot.size_flags_vertical = SIZE_SHRINK_CENTER
	slot.mouse_filter = MOUSE_FILTER_IGNORE
	slot.add_child(AvatarAtlas.badge(_avatar_of(peer), display_name, side))
	return slot


func _back_to_inbox() -> void:
	_show_inbox()
	refresh_inbox()


func _show_inbox() -> void:
	_clear_private()
	var scroll := ScrollContainer.new()
	_inbox_scroll = scroll
	UiTheme.touch_scroll(scroll)
	ChatSkin.scrollbar(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_private_holder.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	scroll.add_child(_list)
	_render_list()
	scroll.set_deferred("scroll_vertical", _inbox_y)


var _admin_messages: Array = []


func admin_message(title: String, text: String) -> void:
	_admin_messages.push_front(title+"\n"+text)
	if _admin_messages.size()>50:
		_admin_messages.resize(50)
	if is_instance_valid(_list):
		_render_list()


func _render_list() -> void:
	var keep := _inbox_scroll.scroll_vertical
	NightWindow.clear_box(_list)
	if _inbox_error != "":
		_list.add_child(NightKit.gap(8))
		_list.add_child(_paragraph(_inbox_error))
		var retry := Button.new()
		retry.text = "Réessayer"
		ChatSkin.button(retry)
		retry.pressed.connect(refresh_inbox)
		_list.add_child(retry)
	elif _threads.is_empty() and _admin_messages.is_empty():
		_list.add_child(NightKit.gap(8))
		_list.add_child(_paragraph("Aucune conversation. Ouvre la fiche d'un joueur depuis le classement pour lui écrire." if remote != null else "La messagerie nécessite le mode en ligne."))
	for text: String in _admin_messages:
		_list.add_child(_paragraph("Empire World · " + text, ChatSkin.INK, UiNight.TONE))
	for entry: Dictionary in _threads:
		_list.add_child(_inbox_row(entry))
	_inbox_scroll.set_deferred("scroll_vertical", keep)


func _paragraph(text: String, color := ChatSkin.MUTED, fill := Color.TRANSPARENT) -> Label:
	var words := NightKit.paragraph(text, 14, color)
	words.add_theme_stylebox_override("normal", ChatSkin.box(fill, 10, 14, 10 if fill.a > 0.0 else 0))
	return words


## Une conversation : avatar, nom, aperçu du dernier message, nombre de non-lus.
func _inbox_row(entry: Dictionary) -> NightKit.Row:
	var name := str(entry.get("username", entry.name))
	var count := int(entry.unread)
	var row := NightKit.Row.new(1.0, _portrait(int(entry.peer), name, 40.0), name, str(entry.body).replace("\n", " "))
	row.name = "Peer%d" % int(entry.peer)
	row.title.add_theme_font_size_override("font_size", 15)
	row.sub.add_theme_font_size_override("font_size", 13)
	row.custom_minimum_size.y = 60
	if count > 0:
		row.sub.add_theme_color_override("font_color", ChatSkin.INK)
		row.show_value(str(count), "", ChatSkin.GOLD)
	row.button.accessibility_name = name + (", %d non lus" % count if count > 0 else "")
	row.pressed.connect(open_thread.bind(int(entry.peer), name))
	return row


func close_top() -> bool:
	if not _open:
		return _shield.visible
	var dialog := _blocking_dialog()
	if dialog != null:
		if not is_ancestor_of(dialog):
			return false
		# La confirmation de blocage ou de signalement appartient au tchat.
		dialog.dismissed.emit()
		return true
	_toggle(false)
	return true


func reset_session() -> void:
	_return_filter = false
	_return_chat = false
	_admin_messages.clear()
	_generation += 1
	_mention_revision += 1
	_set_mentioned(false)
	_refreshing = false
	_clear_private()
	_page = "general"
	_general_holder.show()
	_private_holder.hide()
	_toggle(false)
	if _tween:
		_tween.kill()
	_set_slide(0.0)
	_end_slide()
	if _global:
		_general_holder.remove_child(_global)
		_global.queue_free()
		_global = null
	_threads.clear()
	_drafts.clear()
	_global_seen = 0
	_global_last = 0
	_unread_total = 0
	_style_tabs()
	unread_changed.emit(0)
	threads_changed.emit([])
	hide()
