class_name SearchBar
extends Control
## Recherche de la barre du haut. Sa pastille (loupe seule au téléphone) ouvre une petite fenêtre : champ de saisie, puis
## suggestions en quatre groupes (nombre de résultats et aperçus). Choisir un groupe OU un aperçu ouvre TOUS les résultats de la famille.
## Recherche asynchrone : ~200 ms après la dernière frappe ; seule la dernière requête met à jour un champ encore ouvert.
## Aucun état de jeu ici : `provider` (Callable(texte) -> SearchRules.run) fournit les résultats, `mine` (Callable() -> Array) les
## parcelles du joueur montrées avant la saisie, et main.gd exécute les destinations.

signal go_pressed(group: String, data: Dictionary)
signal modal_changed()

const DEBOUNCE_S: float = 0.2
const OPEN_SECONDS := 0.2

var provider: Callable = Callable()
var mine: Callable = Callable()
var anchor: Control = null          # emplacement stable du bouton entre profil et compteurs

var _bar: PanelContainer            # pastille de la barre du haut, sur PC
var _loupe: TextureRect
var _hint: Label
var _edit: LineEdit
var _drop: PanelContainer           # la petite fenêtre
var _head: VBoxContainer
var _drop_scroll: ScrollContainer
var _drop_box: VBoxContainer
var _glass: Button
var _timer: Timer
var _req: int = 0
var _result: Dictionary = {}
var _state: String = "idle"          # idle | short | loading | results | empty
var _active: bool = false
var _hi: int = -1
var _rows: Array = []                # [{ctrl, group}] : entrées navigables au clavier
var _modal: SearchModal = null
var _k := 0.0
var _slide := 0.0:
	set(value):
		_slide = value
		_layout_drop()


func _ready() -> void:
	name = "SearchBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar = PanelContainer.new()
	_bar.name = "Bar"
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(row)
	_loupe = UiNight.icon("search", 19.0, UiNight.GOLD)
	row.add_child(_loupe)
	_hint = UiNight.label("Rechercher", 15.0, UiNight.SOFT)
	row.add_child(_hint)
	_glass = UiNight.round_button("search", "Rechercher", 44.0, 22.0)
	_glass.pressed.connect(func() -> void:
		if _active:
			close_all()
		else:
			open())
	add_child(_glass)
	_drop = PanelContainer.new()
	_drop.name = "Suggestions"
	_drop.visible = false
	_drop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_drop)
	var column := VBoxContainer.new()
	_drop.add_child(column)
	_head = VBoxContainer.new()
	column.add_child(_head)
	_edit = LineEdit.new()
	_edit.name = "Field"
	_edit.placeholder_text = "Parcelle, joueur, produit…"
	_edit.clear_button_enabled = true
	_edit.virtual_keyboard_enabled = true
	_edit.text_changed.connect(_on_text_changed)
	_edit.focus_entered.connect(_on_focus_in)
	_edit.focus_exited.connect(_on_focus_out)
	_edit.gui_input.connect(_on_edit_input)
	column.add_child(_edit)
	_drop_scroll = ScrollContainer.new()
	UiTheme.touch_scroll(_drop_scroll)
	_drop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_drop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_drop_scroll)
	_drop_box = VBoxContainer.new()
	_drop_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drop_scroll.add_child(_drop_box)
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = DEBOUNCE_S
	_timer.timeout.connect(_run_query)
	add_child(_timer)
	get_viewport().size_changed.connect(func() -> void: _apply_layout())
	_apply_layout()


func _process(_dt: float) -> void:
	_follow_anchor()
	if _drop.visible:
		_layout_drop()


## Ouvre la petite fenêtre, champ prêt à écrire.
func open() -> void:
	var fresh := not _drop.visible
	_active = true
	_apply_layout()
	_edit.grab_focus()
	_edit.edit()
	_show_for_text()
	if not fresh or UiNight.still():
		return
	_drop.modulate.a = 0.0
	_slide = 1.0
	var rise := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(_drop, "modulate:a", 1.0, OPEN_SECONDS)
	rise.tween_property(self, "_slide", 0.0, OPEN_SECONDS)


# --- Géométrie ----------------------------------------------------------------------------------------------

func _compact() -> bool:
	return UiTheme.compact_mode()


func _apply_layout() -> void:
	if _bar == null:
		return
	_bar.visible = not _compact()
	_dress_bar()
	_dress_drop()
	_follow_anchor()
	_layout_drop()


## Pastille sombre à loupe dorée ; un contour doré quand sa fenêtre est ouverte. Le bouton la couvre.
func _dress_bar() -> void:
	if not is_instance_valid(anchor) or anchor.size.y <= 0.0:
		return
	(_glass.get_node("Icon") as Control).show()
	if _compact():
		UiNight.round_face(_glass, anchor.size.x, anchor.size.x * 0.5)
		return
	var tall := anchor.size.y
	var u := tall / 42.0
	var face := UiNight.box(UiNight.FIELD, tall * 0.5, 16.0 * u)
	if _active:
		face.border_color = UiNight.GOLD
		face.set_border_width_all(maxi(1, roundi(1.5 * u)))
	_bar.add_theme_stylebox_override("panel", face)
	_loupe.custom_minimum_size = Vector2.ONE * 19.0 * u
	_loupe.get_parent().add_theme_constant_override("separation", roundi(10.0 * u))
	_hint.add_theme_font_size_override("font_size", roundi(15.0 * u))
	(_glass.get_node("Icon") as Control).hide()
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		_glass.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, tall * 0.5))
	_glass.add_theme_stylebox_override("focus", UiNight.focus(u, tall * 0.5))


func _dress_drop() -> void:
	var k := UiNight.unit()
	if is_equal_approx(k, _k):
		return
	_k = k
	var small := UiNight.phone()
	_drop.add_theme_stylebox_override("panel", UiNight.frame(k, true, (16.0 if small else 22.0) * k, (13.0 if small else 20.0) * k, (15.0 if small else 22.0) * k))
	_head.get_parent().add_theme_constant_override("separation", roundi((8.0 if small else 14.0) * k))
	NightWindow.clear_box(_head)
	var top := HBoxContainer.new()
	_head.add_child(top)
	var title := NightKit.line("Rechercher", (19.0 if small else 23.0) * k, UiNight.TEXT, UiNight.PLAYFAIR)
	title.name = "Title"
	top.add_child(title)
	var cross := UiNight.close_button(k, true, close_all)
	cross.focus_mode = Control.FOCUS_NONE   # le champ garde la saisie jusqu'à l'appui
	cross.set_meta("tut", "modal_close")
	top.add_child(cross)
	NightKit.dress_field(_edit, k, NightKit.px(16.0, 15.0), 16.0)
	_edit.custom_minimum_size.y = 44.0 * k
	_edit.add_theme_icon_override("clear", UiTheme.scaled_icon("x", roundi(18.0 * k)))
	NightKit.dress_scroll(_drop_scroll, k)


func _follow_anchor() -> void:
	if not is_instance_valid(anchor) or not anchor.is_inside_tree():
		_glass.hide()
		return
	_glass.show()
	var r := anchor.get_global_rect()
	if _glass.size != r.size:
		_glass.custom_minimum_size = Vector2.ZERO
		_dress_bar()
		_glass.size = r.size
		_bar.custom_minimum_size = r.size
		_bar.size = r.size
	_glass.position = r.position
	_bar.position = r.position


## Sous la barre du haut, centrée sur son bouton, au-dessus de la barre du bas et du clavier tactile.
func _layout_drop() -> void:
	if _drop == null or not _drop.visible or not is_instance_valid(anchor):
		return
	var small := UiNight.phone()
	var view := get_viewport_rect().size
	var safe := UiTheme.available_rect(view)
	var hud := get_tree().get_first_node_in_group(&"world_navigation")
	var top: float = hud.status_bottom() if hud != null else anchor.get_global_rect().end.y
	var bottom := safe.end.y
	if hud != null:
		bottom = minf(hud.nav_top(), bottom)
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):   # clavier tactile : on réserve sa place
		bottom = minf(bottom, view.y - float(DisplayServer.virtual_keyboard_get_height()) * view.y / maxf(float(UiTheme.physical_window_size().y), 1.0))
	var gap := (8.0 if small else 16.0) * _k
	var edge := (8.0 if small else 20.0) * _k
	var room := Rect2(safe.position.x + edge, top + gap, safe.size.x - edge * 2.0, maxf(bottom - top - gap * 2.0, 120.0 * _k))
	var wide := minf(NightKit.px(440.0, 336.0) * _k, room.size.x)
	var column := _drop.get_child(0) as Control
	var around := column.get_combined_minimum_size().y - _drop_scroll.get_combined_minimum_size().y + _drop.get_theme_stylebox("panel").get_minimum_size().y
	var tall := minf(ceilf(around + _drop_box.get_combined_minimum_size().y) + 1.0, room.size.y)
	var x := clampf(anchor.get_global_rect().get_center().x - wide * 0.5, room.position.x, room.end.x - wide)
	var wanted := Rect2(Vector2(x, room.position.y + _slide * 12.0 * _k).round(), Vector2(wide, tall).round())
	if _drop.get_rect() != wanted:
		_drop.position = wanted.position
		_drop.size = wanted.size


# --- Saisie et requêtes -------------------------------------------------------------------------------------

func _on_focus_in() -> void:
	if not _active:
		open()


func _on_focus_out() -> void:
	# les suggestions ne prennent pas le focus : une perte de focus = le joueur est passé ailleurs
	if _modal != null:
		return
	call_deferred("_maybe_close")


func _maybe_close() -> void:
	if _modal != null or (_edit != null and _edit.has_focus()):
		return
	close_all()


func _on_text_changed(_t: String) -> void:
	_req += 1
	_hi = -1
	_show_for_text()


## Selon la longueur du texte : aide courte, ou démarrage du délai de recherche (état « chargement » entre-temps).
func _show_for_text() -> void:
	var q: String = _edit.text.strip_edges()
	if q.length() < SearchRules.MIN_CHARS and not q.is_valid_int():
		_timer.stop()
		_state = "short" if q.length() > 0 else "idle"
		_render_drop()
		return
	_state = "loading"
	_render_drop()
	_timer.start(DEBOUNCE_S)


func _run_query() -> void:
	var my: int = _req
	await get_tree().process_frame
	if my != _req or not _active or not provider.is_valid():
		return   # une requête plus récente existe, ou le champ est refermé : cette réponse est ignorée
	var res: Dictionary = provider.call(_edit.text)
	if my != _req or not _active:
		return
	_result = res
	var total: int = 0
	for g in (res["groups"] as Dictionary):
		total += int(((res["groups"] as Dictionary)[g] as Dictionary)["count"])
	_state = "results" if total > 0 else "empty"
	_hi = -1
	_render_drop()


## Pour les tests et main : exécute tout de suite la requête en cours (sans attendre le délai).
func run_now() -> void:
	_req += 1
	_timer.stop()
	_active = true
	var res: Dictionary = provider.call(_edit.text) if provider.is_valid() else {}
	_result = res
	var total: int = 0
	for g in (res.get("groups", {}) as Dictionary):
		total += int(((res["groups"] as Dictionary)[g] as Dictionary)["count"])
	_state = "results" if total > 0 else "empty"
	_render_drop()


func set_text(t: String) -> void:
	_edit.text = t
	_on_text_changed(t)


func field() -> LineEdit:
	return _edit


## Bouton visible de recherche (cible du tutoriel).
func bar_control() -> Control:
	return _glass


func state() -> String:
	return _state


func is_modal_open() -> bool:
	return _modal != null and is_instance_valid(_modal)


func modal() -> SearchModal:
	return _modal


# --- Suggestions --------------------------------------------------------------------------------------------

func _render_drop() -> void:
	NightWindow.clear_box(_drop_box)
	_rows.clear()
	_hi = -1
	_dress_drop()
	match _state:
		"idle":
			_build_mine()
		"short":
			_note("Écris au moins %d caractères." % SearchRules.MIN_CHARS)
		"loading":
			_note("Recherche en cours…")
		"empty":
			_note("Aucun résultat pour « %s »." % _edit.text.strip_edges())
		"results":
			_build_groups()
	_drop.visible = _active and (_edit.has_focus() or _modal == null)
	_layout_drop()


func _note(text: String) -> void:
	var words := NightKit.paragraph(text, NightKit.px(15.0, 13.0) * _k)
	words.name = "Note"
	_drop_box.add_child(words)


## Avant la saisie : les parcelles du joueur, sinon ce que l'on peut chercher.
func _build_mine() -> void:
	var plots: Array = mine.call() if mine.is_valid() else []
	if plots.is_empty():
		_note("Cherche une parcelle, un joueur, un produit en cours de production ou en stock.")
		return
	var rows := NightKit.Rows.new(_k)
	rows.name = "Mine"
	_drop_box.add_child(rows)
	for plot: Dictionary in plots:
		var row := _entry("parcels", plot, "Plot_%d" % int(plot.id))
		row.show_value("À toi", "", UiNight.SOFT)
		row.value.add_theme_font_size_override("font_size", roundi(NightKit.px(14.0, 12.0) * _k))
		row.pressed.connect(func() -> void: go_pressed.emit("parcels", plot))
		rows.add_child(row)


## Une ligne de la liste. Le champ garde le focus : on tape et on navigue aux flèches.
func _entry(group: String, it: Dictionary, id: String) -> NightKit.Row:
	var row := NightKit.Row.new(_k, SearchModal.medal(group, it, _k), str(it.title), str(it.sub))
	row.name = id
	row.button.focus_mode = Control.FOCUS_NONE
	_rows.append({"ctrl": row.button, "group": group})
	return row


func _build_groups() -> void:
	var groups: Dictionary = _result["groups"]
	for g: Array in SearchRules.GROUPS:
		var gid := str(g[0])
		var count := int(groups[gid].count)
		var head := Button.new()
		head.name = "Group_" + gid
		head.focus_mode = Control.FOCUS_NONE
		head.disabled = count == 0
		head.custom_minimum_size.y = NightKit.px(40.0, 44.0) * _k
		head.accessibility_name = "%s, %s" % [g[1], ActivityFeed.unit(count, "résultat", "résultats") if count > 0 else "aucun résultat"]
		head.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			head.add_theme_stylebox_override(state, UiNight.box(Color.TRANSPARENT if state in ["normal", "disabled"] else UiNight.TONE, 10.0 * _k))
		var words := HBoxContainer.new()
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(words)
		words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		words.offset_left = NightKit.px(12.0, 8.0) * _k
		words.offset_right = -NightKit.px(16.0, 10.0) * _k
		words.add_child(NightKit.line(str(g[1]), NightKit.px(14.0, 12.0) * _k, UiNight.SOFT if count > 0 else UiNight.PALE, UiNight.MEDIUM))
		words.add_child(UiNight.label("Voir les %d" % count if count > 1 else ("Voir" if count == 1 else "Aucun résultat"), NightKit.px(14.0, 12.0) * _k, UiNight.GOLD_LIGHT if count > 0 else UiNight.PALE, UiNight.MEDIUM))
		head.pressed.connect(open_modal.bind(gid))
		_drop_box.add_child(head)
		_rows.append({"ctrl": head, "group": gid})
		for it: Dictionary in (groups[gid].items as Array).slice(0, SearchRules.PREVIEW):
			var row := _entry(gid, it, "Preview_%s_%d" % [gid, _rows.size()])
			row.pressed.connect(open_modal.bind(gid))   # un aperçu ouvre TOUTE la famille, pas ce seul résultat
			_drop_box.add_child(row)


func _set_highlight(i: int) -> void:
	for k in _rows.size():
		var c: Button = (_rows[k] as Dictionary)["ctrl"]
		if not c.has_meta("rest"):
			c.set_meta("rest", c.get_theme_stylebox("normal"))
		c.add_theme_stylebox_override("normal", c.get_theme_stylebox("hover") if k == i else c.get_meta("rest"))
	_hi = i
	if i >= 0 and i < _rows.size():
		_drop_scroll.ensure_control_visible((_rows[i] as Dictionary)["ctrl"])


func _move(delta: int) -> void:
	if _rows.is_empty():
		return
	var n: int = _rows.size()
	var i: int = _hi + delta
	if _hi < 0:
		i = 0 if delta > 0 else n - 1
	i = posmod(i, n)
	# saute les entrées désactivées
	for _t in n:
		if not ((_rows[i] as Dictionary)["ctrl"] as Button).disabled:
			break
		i = posmod(i + delta, n)
	_set_highlight(i)


func _on_edit_input(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not (ev as InputEventKey).pressed:
		return
	var k: InputEventKey = ev
	match k.keycode:
		KEY_DOWN:
			_move(1)
			_edit.accept_event()
		KEY_UP:
			_move(-1)
			_edit.accept_event()
		KEY_ENTER, KEY_KP_ENTER:
			_activate()
			_edit.accept_event()
		KEY_ESCAPE:
			close_all()
			accept_event()


func _activate() -> void:
	if _state == "idle" and _hi >= 0:
		(_rows[_hi].ctrl as Button).pressed.emit()
		return
	if _state == "idle" or _state == "short":
		return
	if _state == "loading":
		run_now()
	if _hi >= 0 and _hi < _rows.size():
		var c: Button = (_rows[_hi] as Dictionary)["ctrl"]
		if not c.disabled:
			open_modal(str((_rows[_hi] as Dictionary)["group"]))
		return
	for g in SearchRules.GROUPS:   # sans surlignage : première famille qui a des résultats
		if int((((_result.get("groups", {}) as Dictionary).get(str((g as Array)[0]), {}) as Dictionary)).get("count", 0)) > 0:
			open_modal(str((g as Array)[0]))
			return


# --- Modale ---------------------------------------------------------------------------------------------------

func group_items(gid: String) -> Array:
	return (((_result.get("groups", {}) as Dictionary).get(gid, {}) as Dictionary).get("items", []) as Array)


func open_modal(gid: String) -> void:
	var title: String = gid
	var action: String = ""
	for g in SearchRules.GROUPS:
		if str((g as Array)[0]) == gid:
			title = str((g as Array)[1])
			action = str((g as Array)[2])
	if is_modal_open():
		_modal.queue_free()
	_modal = SearchModal.new()
	get_parent().add_child(_modal) if get_parent() != null else add_child(_modal)
	_modal.go_pressed.connect(func(group: String, data: Dictionary) -> void: go_pressed.emit(group, data))
	_modal.closed.connect(func() -> void:
		_modal = null
		close_all()
		modal_changed.emit())
	_modal.open_group(gid, title, action, _edit.text.strip_edges(), group_items(gid))
	_drop.hide()
	modal_changed.emit()


## Relance la recherche du texte courant et actualise la modale ouverte (cible disparue, cycle terminé…).
func refresh_modal(note: String = "") -> void:
	if not is_modal_open() or not provider.is_valid():
		return
	_result = provider.call(_edit.text)
	_modal.update_items(group_items(_modal.group_id), note)


## Vrai quand la recherche affiche une fenêtre ou des suggestions.
func is_open() -> bool:
	return is_modal_open() or _active


## Ferme la couche la plus haute de la recherche (modale, puis suggestions) ; false s'il n'y a rien à fermer.
func close_top() -> bool:
	if is_modal_open():
		_modal.close_modal()
		return true
	if _active:
		close_all()
		return true
	return false


func close_all() -> void:
	if is_modal_open():
		_modal.close_modal()
		return
	_drop.hide()
	_timer.stop()
	_req += 1
	_active = false
	if _edit.has_focus():
		_edit.release_focus()
	_apply_layout()


# --- Clic en dehors ---------------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if ChatDock.owns_input(self, event):
		return
	if not _active or is_modal_open():
		return
	if event is InputEventMouseButton and event.pressed:
		if not _glass.get_global_rect().has_point(event.position) and not (_drop.visible and _drop.get_global_rect().has_point(event.position)):
			close_all()
