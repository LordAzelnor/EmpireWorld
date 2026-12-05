class_name SearchBar
extends Control
## Barre de recherche du HUD, au centre de la barre du haut. Compacte au repos, elle s'élargit au survol ; un clic,
## le focus clavier ou un toucher l'active et déplie les suggestions (quatre groupes : nombre de résultats + aperçus).
## Choisir un groupe OU un aperçu ouvre la modale de TOUS les résultats de la famille.
## Recherche asynchrone : ~200 ms après la dernière frappe ; seule la dernière requête met à jour un champ encore ouvert.
## Aucun état de jeu ici : `provider` (Callable(texte) -> SearchRules.run) fournit les résultats, main.gd exécute les destinations.

signal go_pressed(group: String, data: Dictionary)
signal modal_changed()

const DEBOUNCE_S: float = 0.2

var provider: Callable = Callable()
var anchor: Control = null          # emplacement réservé dans la barre du HUD (le champ y est centré)

var _bar: PanelContainer
var _edit: LineEdit
var _drop: PanelContainer
var _drop_scroll: ScrollContainer
var _drop_box: VBoxContainer
var _glass: Control
var _timer: Timer
var _req: int = 0
var _result: Dictionary = {}
var _state: String = "idle"          # idle | short | loading | results | empty
var _hover: bool = false
var _active: bool = false
var _hi: int = -1
var _rows: Array = []                # [{ctrl, group}] : entrées navigables au clavier
var _modal: SearchModal = null
var _suppress_open: bool = false
var _w_now: float = 0.0


func _ready() -> void:
	name = "SearchBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bar = PanelContainer.new()
	_bar.name = "Bar"
	_bar.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_bar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	_bar.add_child(h)
	_glass = _Glass.new()
	h.add_child(_glass)
	_edit = LineEdit.new()
	_edit.name = "Field"
	_edit.placeholder_text = "Rechercher"
	_edit.clear_button_enabled = true
	_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit.virtual_keyboard_enabled = true
	_edit.flat = true
	_edit.add_theme_color_override("font_color", UiTheme.A_TEXT)
	_edit.add_theme_color_override("font_placeholder_color", UiTheme.A_SOFT)
	_edit.add_theme_color_override("caret_color", UiTheme.A_ACTION)
	_edit.add_theme_font_override("font", UiTheme.bold_font())
	_edit.text_changed.connect(_on_text_changed)
	_edit.focus_entered.connect(_on_focus_in)
	_edit.focus_exited.connect(_on_focus_out)
	_edit.gui_input.connect(_on_edit_input)
	h.add_child(_edit)
	_bar.mouse_entered.connect(func() -> void:
		_hover = true
		_apply_layout(true))
	_bar.mouse_exited.connect(func() -> void:
		_hover = false
		_apply_layout(true))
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
	get_viewport().size_changed.connect(func() -> void: _apply_layout(false))
	_apply_layout(false)


func _process(_dt: float) -> void:
	_follow_anchor()


# --- Géométrie ----------------------------------------------------------------------------------------------

func _compact() -> bool:
	return UiTheme.compact_mode()


## Largeurs en unités de conception : repos / étendu (survol, saisie).
func _widths() -> Vector2:
	if _compact():
		var k: float = UiTheme.design_k()
		var win_w: float = float(UiTheme.window_size().x)
		return Vector2(UiTheme.tap(), minf(win_w - 24.0, win_w * 0.9) * k)
	return Vector2(340.0, 590.0)


func _bar_h() -> float:
	return UiTheme.tap() if _compact() else 56.0


var _parcel_mode := false


func set_parcel_mode(on: bool) -> void:
	if _parcel_mode != on:
		_parcel_mode = on
		_apply_layout(false)


func _apply_layout(animate: bool) -> void:
	if _bar == null:
		return
	var wv: Vector2 = _widths()
	var want: float = wv.y if (_active or _hover or _modal != null) else wv.x
	if _compact() and not _active and not _hover:
		want = wv.x   # repos mobile : simple icône, sans prendre la place des pastilles du HUD
	_bar.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_FOCUS if _active else UiTheme.A_BORDER, 0, 4, UiTheme.sp(6) if _compact() else 14))
	if _parcel_mode and want == wv.x:
		_bar.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_edit.add_theme_font_size_override("font_size", UiTheme.fs(22, 14))
	_edit.visible = not (_compact() and want <= wv.x + 1.0)
	_bar.custom_minimum_size = Vector2(want, _bar_h())
	_bar.size = Vector2(want, _bar_h())
	_w_now = want
	_follow_anchor()
	_layout_drop()


## Le champ est centré sur l'emplacement du HUD ; actif sur mobile, il passe en haut de l'écran sur toute la largeur utile.
func _follow_anchor() -> void:
	if _bar == null:
		return
	var vp: Vector2 = get_viewport_rect().size
	var cx: float = vp.x * 0.5
	var top: float = 18.0 * (UiTheme.design_k() if _compact() else 1.0)
	if anchor != null and is_instance_valid(anchor) and anchor.is_inside_tree():
		var r: Rect2 = anchor.get_global_rect()
		cx = r.position.x + r.size.x * 0.5
		top = r.position.y + maxf((r.size.y - _bar_h()) * 0.5, 0.0)
	if _compact() and (_active or _modal != null):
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
	var kb: float = float(DisplayServer.virtual_keyboard_get_height()) * (vp.y / maxf(float(UiTheme.physical_window_size().y), 1.0))   # clavier tactile : on réserve sa place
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
	_apply_layout(true)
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
	_apply_layout(true)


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


## Conteneur visible de la barre (cible du tutoriel).
func bar_control() -> Control:
	return _bar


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
	_drop.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(8) if comp else 12))
	_drop_box.add_theme_constant_override("separation", UiTheme.sp(3) if comp else 6)
	var fsz: int = UiTheme.fs(21, 13)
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
		UiTheme.atlas_button(head, "primary" if count > 0 else "locked", UiTheme.tap(), fsz)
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
		_apply_layout(true)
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


## Ferme la couche la plus haute de la recherche (modale, puis suggestions) ; false s'il n'y a rien à fermer.
func close_top() -> bool:
	if is_modal_open():
		_modal.close_modal()
		return true
	if _drop.visible:
		_drop.visible = false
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
	_apply_layout(true)


# --- Clic en dehors ---------------------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _active or is_modal_open():
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var p: Vector2 = (event as InputEventMouseButton).global_position
		if not _bar.get_global_rect().has_point(p) and not (_drop.visible and _drop.get_global_rect().has_point(p)):
			_drop.visible = false
			_active = false
			if _edit.has_focus():
				_edit.release_focus()
			_apply_layout(true)


## Loupe dessinée (aucune police d'icônes requise).
class _Glass extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(UiTheme.sp(18) if UiTheme.compact_mode() else 30, 0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r: float = minf(size.x, size.y) * 0.5
		var c: Vector2 = size * 0.5 - Vector2(r * 0.15, r * 0.15)
		draw_arc(c, r * 0.55, 0.0, TAU, 24, UiTheme.A_ACTION, maxf(r * 0.16, 2.0), true)
		draw_line(c + Vector2(r * 0.4, r * 0.4), c + Vector2(r * 0.85, r * 0.85), UiTheme.A_ACTION, maxf(r * 0.2, 2.5), true)
