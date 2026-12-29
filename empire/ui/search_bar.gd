class_name SearchBar
extends Control
## Bouton de recherche du HUD. Un clic,
## le focus clavier ou un toucher l'active et déplie les suggestions (quatre groupes : nombre de résultats + aperçus).
## Choisir un groupe OU un aperçu ouvre la modale de TOUS les résultats de la famille.
## Recherche asynchrone : ~200 ms après la dernière frappe ; seule la dernière requête met à jour un champ encore ouvert.
## Aucun état de jeu ici : `provider` (Callable(texte) -> SearchRules.run) fournit les résultats, main.gd exécute les destinations.

signal go_pressed(group: String, data: Dictionary)
signal modal_changed()

const DEBOUNCE_S: float = 0.2

var provider: Callable = Callable()
var anchor: Control = null          # emplacement stable du bouton entre profil et compteurs

var _bar: PanelContainer
var _loupe: TextureRect
var _edit: LineEdit
var _drop: PanelContainer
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
var _suppress_open: bool = false


func _ready() -> void:
	name = "SearchBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar = PanelContainer.new()
	_bar.name = "Bar"
	_bar.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_bar)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(row)
	_loupe = UiNight.icon("search", 19.0, UiNight.GOLD)
	row.add_child(_loupe)
	_glass = UiNight.round_button("search", "Rechercher", 44.0, 22.0)
	_glass.pressed.connect(func() -> void:
		_active = true
		_apply_layout()
		_edit.grab_focus()
		_edit.edit())
	add_child(_glass)
	_edit = LineEdit.new()
	_edit.name = "Field"
	_edit.placeholder_text = "Rechercher"
	_edit.clear_button_enabled = true
	_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit.virtual_keyboard_enabled = true
	_edit.flat = true
	for state: String in ["normal", "focus", "read_only"]:
		_edit.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_edit.add_theme_color_override("font_color", UiNight.TEXT)
	_edit.add_theme_color_override("font_placeholder_color", UiNight.SOFT)
	_edit.add_theme_color_override("caret_color", UiNight.GOLD)
	_edit.add_theme_font_override("font", UiNight.font(UiNight.POPPINS))
	_edit.text_changed.connect(_on_text_changed)
	_edit.focus_entered.connect(_on_focus_in)
	_edit.focus_exited.connect(_on_focus_out)
	_edit.gui_input.connect(_on_edit_input)
	row.add_child(_edit)
	_drop = PanelContainer.new()
	_drop.name = "Suggestions"
	_drop.visible = false
	_drop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_drop)
	_drop_scroll = ScrollContainer.new()
	UiTheme.touch_scroll(_drop_scroll)
	_drop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_drop.add_child(_drop_scroll)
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


# --- Géométrie ----------------------------------------------------------------------------------------------

func _compact() -> bool:
	return UiTheme.compact_mode()


func _bar_h() -> float:
	return UiTheme.tap() if _compact() or not is_instance_valid(anchor) else anchor.size.y


## Pastille sombre à loupe dorée. Le contour doré marque la saisie.
func _dress_bar() -> void:
	var u := _bar_h() / (44.0 if _compact() else 42.0)
	if u <= 0.0:
		return
	var face := UiNight.box(Color("#101c29") if _compact() else UiNight.FIELD, _bar_h() * 0.5, 16.0 * u)
	if _active:
		face.border_color = UiNight.GOLD
		face.set_border_width_all(maxi(1, roundi(1.5 * u)))
	_bar.add_theme_stylebox_override("panel", face)
	_loupe.custom_minimum_size = Vector2.ONE * 19.0 * u
	_loupe.get_parent().add_theme_constant_override("separation", roundi(10.0 * u))
	_edit.add_theme_font_size_override("font_size", roundi(15.0 * u))
	_edit.add_theme_icon_override("clear", UiTheme.scaled_icon("x", roundi(18.0 * u)))
	if _compact() and is_instance_valid(anchor):
		UiNight.round_face(_glass, anchor.size.x, anchor.size.x * 0.5)


func _apply_layout() -> void:
	if _bar == null:
		return
	_bar.visible = not _compact() or _active or _modal != null
	_dress_bar()
	var width: float = UiTheme.sp(UiTheme.window_size().x * 0.9) if _compact() else (anchor.size.x if is_instance_valid(anchor) else 335.0)
	_bar.custom_minimum_size = Vector2(width, _bar_h())
	_bar.size = _bar.custom_minimum_size
	_follow_anchor()
	_layout_drop()


func _follow_anchor() -> void:
	if not is_instance_valid(anchor) or not anchor.is_inside_tree():
		_glass.hide()
		return
	_glass.visible = _compact()
	var r := anchor.get_global_rect()
	if not _compact():
		if _bar.size != Vector2(maxf(1, r.size.x), _bar_h()):
			_dress_bar()
			_bar.custom_minimum_size = Vector2(maxf(1, r.size.x), _bar_h())
			_bar.size = _bar.custom_minimum_size
		var point := Vector2(r.position.x, r.get_center().y - _bar.size.y * 0.5)
		if _bar.position != point:
			_bar.position = point
			_layout_drop()
		return
	if _glass.size != r.size:
		_glass.custom_minimum_size = Vector2.ZERO
		_glass.size = r.size
		_dress_bar()
	_glass.position = r.position
	if not _bar.visible:
		return
	var vp := get_viewport_rect().size
	var cx := r.get_center().x
	var top := r.end.y + UiTheme.sp(3)
	if _compact():
		cx = vp.x * 0.5
	var w: float = _bar.size.x
	var x: float = clampf(cx - w * 0.5, 4.0, maxf(vp.x - w - 4.0, 4.0))
	if _bar.position != Vector2(x, top):
		_bar.position = Vector2(x, top)
		_layout_drop()


func _layout_drop() -> void:
	if _drop == null or not _drop.visible:
		return
	var vp: Vector2 = get_viewport_rect().size
	var k: float = UiTheme.design_k() if _compact() else 1.0
	var w: float = (vp.x - 8.0) if _compact() else maxf(_bar.size.x, 760.0)
	w = minf(w, vp.x - 8.0)
	var x: float = clampf(_bar.position.x + _bar.size.x * 0.5 - w * 0.5, 4.0, maxf(vp.x - w - 4.0, 4.0))
	var y: float = _bar.position.y + _bar.size.y + 6.0 * k
	var kb: float = float(DisplayServer.virtual_keyboard_get_height()) * vp.y / maxf(float(UiTheme.physical_window_size().y), 1.0) if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) else 0.0   # clavier tactile : on réserve sa place
	var max_h: float = maxf(vp.y - y - kb - 8.0, 120.0)
	var want_h: float = minf(_content_height() + 2.0 * UiTheme.sp(8), max_h)
	_drop.position = Vector2(x, y)
	_drop.size = Vector2(w, want_h)
	_drop.custom_minimum_size = Vector2(w, want_h)


func _content_height() -> float:
	var n: float = 0.0
	for c in _drop_box.get_children():
		n += (c as Control).get_combined_minimum_size().y + float(_drop_box.get_theme_constant("separation"))
	return n


# --- Saisie et requêtes -------------------------------------------------------------------------------------

func _on_focus_in() -> void:
	_active = true
	_apply_layout()
	if _suppress_open:
		_suppress_open = false
		return
	_show_for_text()


func _on_focus_out() -> void:
	# les suggestions ne prennent pas le focus : une perte de focus = le joueur est passé ailleurs
	if _modal != null:
		return
	call_deferred("_maybe_close")


func _maybe_close() -> void:
	if _modal != null or (_edit != null and _edit.has_focus()):
		return
	_active = false
	_hi = -1
	_drop.visible = false
	_apply_layout()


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
	for c in _drop_box.get_children():
		_drop_box.remove_child(c)
		c.queue_free()
	_rows.clear()
	_hi = -1
	var comp: bool = _compact()
	_drop.add_theme_stylebox_override("panel", _drop_face(UiTheme.sp(8) if comp else 12))
	_drop_box.add_theme_constant_override("separation", UiTheme.sp(3) if comp else 6)
	var fsz: int = UiTheme.fs(19, 13)
	match _state:
		"idle":
			_note("Cherche une parcelle, un joueur, un produit en cours de production ou en entrepôt.", fsz)
		"short":
			_note("Saisis au moins %d caractères." % SearchRules.MIN_CHARS, fsz)
		"loading":
			_note("Recherche en cours…", fsz)
		"empty":
			_note("Aucun résultat pour « %s »." % _edit.text.strip_edges(), fsz)
		"results":
			_build_groups(fsz)
	_drop.visible = _active and (_edit.has_focus() or _modal == null)
	_layout_drop()
	call_deferred("_layout_drop")


func _drop_face(pad: int) -> StyleBoxFlat:
	var face := UiTheme.window_frame(UiTheme.fs(10, 6) / 10.0)
	face.set_content_margin_all(pad)
	return face


func _note(text: String, fsz: int) -> void:
	var l: Label = UiTheme.a_label(text, fsz, UiTheme.A_SOFT)
	l.name = "Note"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drop_box.add_child(l)


func _build_groups(fsz: int) -> void:
	var groups: Dictionary = _result["groups"]
	for g in SearchRules.GROUPS:
		var gid: String = str((g as Array)[0])
		var gd: Dictionary = groups[gid]
		var count: int = int(gd["count"])
		var head := Button.new()
		head.name = "Group_" + gid
		head.focus_mode = Control.FOCUS_NONE   # le champ garde le focus : on tape et on navigue aux flèches
		head.text = "%s · %d" % [str((g as Array)[1]), count]
		UiTheme.atlas_button(head, "secondary", UiTheme.tap(), fsz)
		head.add_theme_color_override("font_color", UiTheme.GOLD)
		head.add_theme_color_override("font_hover_color", UiTheme.GOLD)
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.focus_mode = Control.FOCUS_NONE
		head.disabled = count == 0
		head.pressed.connect(func() -> void: open_modal(gid))
		_drop_box.add_child(head)
		_rows.append({"ctrl": head, "group": gid})
		if count == 0:
			head.text = "%s · aucun résultat" % str((g as Array)[1])
		var shown: Array = (gd["items"] as Array).slice(0, SearchRules.PREVIEW)
		for it in shown:
			var b := Button.new()
			b.name = "Preview_%s_%d" % [gid, _rows.size()]
			if it.has("product_id"):
				ProductPortrait.on_button(b, str(it.product_id), fsz * 2)
			b.focus_mode = Control.FOCUS_NONE
			b.text = "%s — %s" % [str((it as Dictionary)["title"]), str((it as Dictionary)["sub"])]
			b.clip_text = true
			b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			UiTheme.atlas_button(b, "secondary", UiTheme.tap(), fsz - 1)
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(func() -> void: open_modal(gid))   # un aperçu ouvre TOUTE la famille, pas ce seul résultat
			_drop_box.add_child(b)
			_rows.append({"ctrl": b, "group": gid})
		if count > shown.size():
			var more: Label = UiTheme.a_label("… et %d autre%s" % [count - shown.size(), "s" if count - shown.size() > 1 else ""], fsz - 2, UiTheme.A_SOFT)
			more.name = "More_" + gid
			_drop_box.add_child(more)


func _set_highlight(i: int) -> void:
	for k in _rows.size():
		var c: Button = (_rows[k] as Dictionary)["ctrl"]
		if k == i:
			c.add_theme_stylebox_override("normal", c.get_theme_stylebox("hover"))
		else:
			c.remove_theme_stylebox_override("normal")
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
			if _drop.visible:
				_drop.visible = false   # premier Échap : replie les suggestions
				_timer.stop()
				_req += 1
			else:
				_edit.release_focus()   # second Échap : quitte le champ
			_edit.accept_event()


func _activate() -> void:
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
		_suppress_open = true
		_drop.visible = false
		_active = _edit.has_focus()
		_apply_layout()
		modal_changed.emit())
	_modal.open_group(gid, title, action, _edit.text.strip_edges(), group_items(gid))
	_drop.visible = false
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
	_drop.visible = false
	_timer.stop()
	_req += 1
	_active = false
	if _edit.has_focus():
		_edit.release_focus()
	_apply_layout()


# --- Clic en dehors ---------------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _active or is_modal_open():
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var p: Vector2 = (event as InputEventMouseButton).global_position
		if not _glass.get_global_rect().has_point(p) and not _bar.get_global_rect().has_point(p) and not (_drop.visible and _drop.get_global_rect().has_point(p)):
			_drop.visible = false
			_active = false
			if _edit.has_focus():
				_edit.release_focus()
			_apply_layout()
