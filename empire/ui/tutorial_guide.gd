class_name TutorialGuide
extends CanvasLayer
## Tutoriel pas à pas : un halo + une flèche sur l'élément à toucher, le reste de l'écran assombri et verrouillé tant que
## l'étape n'est pas faite, et une carte d'instruction (étape n / total, texte, Passer, Quitter).
## Les cibles sont des noms (meta « tut » posée sur les boutons de l'interface, ou meta « atlas_action » → « action_<tag> »).
## Pour chaque étape, la liste de cibles va du plus précis au plus général : la première qui est visible ET atteignable
## (aucune fenêtre ne la recouvre) est désignée. Sans cible atteignable, il n'y a ni halo ni verrou : le joueur n'est
## jamais bloqué.

signal next_pressed()                 # « OK » d'une étape manuelle
signal skip_pressed()                 # « Passer l'étape »
signal quit_pressed()                 # « Quitter le tutoriel »
signal welcome_chosen(start: bool)
signal blocked_pressed()              # clic sur la zone verrouillée

const DIM: Color = Color(0.03, 0.07, 0.08, 0.64)
const RESOLVE_EVERY: float = 0.15

var host: Node = null
var avoid_provider: Callable = Callable()      # → Rect2 : zone que la carte d'instruction ne doit pas recouvrir (menu du bas)

var _root: Control
var _blockers: Array = []
var _ring: Panel
var _arrow: Label
var _card: PanelContainer
var _welcome: Control = null
var _idx: int = -1
var _total: int = 0
var _step: Dictionary = {}
var _targets: Array = []
var _locked: bool = false
var _waiting: bool = false
var _key: String = ""
var _acc: float = 0.0
var _target: Dictionary = {}
var _scrolled: Control = null
var _t: float = 0.0
var _last_pos: Vector2 = Vector2(-1, -1)


func _ready() -> void:
	layer = 41   # au-dessus des grandes fenêtres (38) et de leurs devis : la consigne et le halo restent visibles dedans
	_root = Control.new()
	_root.name = "TutorialRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	for i in 4:
		var r := ColorRect.new()
		r.color = DIM
		r.mouse_filter = Control.MOUSE_FILTER_STOP
		r.visible = false
		r.gui_input.connect(func(ev: InputEvent) -> void:
			if (ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed) or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed):
				blocked_pressed.emit())
		_root.add_child(r)
		_blockers.append(r)
	_ring = Panel.new()
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.set_border_width_all(4)
	sb.border_color = UiTheme.A_ACTION
	sb.set_corner_radius_all(4)
	_ring.add_theme_stylebox_override("panel", sb)
	_root.add_child(_ring)
	_arrow = UiTheme.a_label("▼", 34, UiTheme.A_ACTION, true)
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.visible = false
	_root.add_child(_arrow)
	set_process(true)


# --- API ----------------------------------------------------------------------------------------------------------

## Affiche l'étape (sans reconstruire la carte si elle est déjà affichée à l'identique).
## waiting : l'étape attend un événement du jeu (ex. du stock) : on montre le texte d'attente, sans halo ni verrou.
func set_step(idx: int, total: int, step: Dictionary, waiting: bool) -> void:
	var key: String = "%d|%d|%s" % [idx, total, str(waiting)]
	_idx = idx
	_total = total
	_step = step
	_waiting = waiting
	_targets = [] if waiting else (step.get("targets", []) as Array)
	_locked = bool(step.get("lock", false)) and not waiting and not _targets.is_empty()
	if _welcome != null:
		return
	if key != _key or _card == null or not is_instance_valid(_card):
		_key = key
		_target = {}
		_scrolled = null
		_build_card()
	_acc = RESOLVE_EVERY   # résout tout de suite


func clear_step() -> void:
	_key = ""
	_idx = -1
	_target = {}
	if _card != null and is_instance_valid(_card):
		_card.queue_free()
	_card = null
	_hide_marks()


func is_welcome_open() -> bool:
	return _welcome != null and is_instance_valid(_welcome)


func has_target() -> bool:
	return not _target.is_empty()


func target_name() -> String:
	return str(_target.get("name", ""))


func is_locked_now() -> bool:
	return _locked and not _target.is_empty()


func card() -> Control:
	return _card


func show_welcome(title: String, text: String) -> void:
	close_welcome()
	clear_step()
	_welcome = Control.new()
	_welcome.name = "TutorialWelcome"
	_welcome.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_welcome)
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_welcome)
	dim.color = Color(0.03, 0.07, 0.08, 0.82)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_welcome.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_welcome.add_child(center)
	var card := PanelContainer.new()
	dim.panel = card
	card.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_ACTION, 0, 4, UiTheme.sp(22)))
	center.add_child(card)
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(minf(720.0, UiTheme.window_size().x * 0.86 * UiTheme.design_k()), 0)
	v.add_theme_constant_override("separation", UiTheme.sp(12))
	card.add_child(v)
	var t: Label = UiTheme.a_label(title, UiTheme.fs(34, 20), UiTheme.GOLD, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var body: Label = UiTheme.a_label(text, UiTheme.fs(22, 13), UiTheme.A_TEXT)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(body)
	var go: Button = _button("Commencer le tutoriel", "primary", func() -> void:
		close_welcome()
		welcome_chosen.emit(true))
	go.name = "TutorialStart"
	v.add_child(go)
	var no: Button = _button("Passer le tutoriel", "secondary", func() -> void:
		close_welcome()
		welcome_chosen.emit(false))
	no.name = "TutorialSkipAll"
	v.add_child(no)
	_hide_marks()


func close_welcome() -> void:
	if _welcome != null and is_instance_valid(_welcome):
		_welcome.queue_free()
	_welcome = null


# --- Carte d'instruction -----------------------------------------------------------------------------------------

func _button(text: String, role: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	var h: float = maxf(UiTheme.tap(), 44.0)
	b.custom_minimum_size = Vector2(0, h)
	UiTheme.atlas_button(b, role, h, UiTheme.fs(20, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	return b


func _build_card() -> void:
	if _card != null and is_instance_valid(_card):
		_card.queue_free()
	_card = PanelContainer.new()
	_card.name = "TutorialCard"
	_card.add_theme_stylebox_override("panel", _card_face())
	var compact: bool = UiTheme.compact_mode()
	var view := UiTheme.view_size()
	var w: float = 470.0 if not compact else minf(view.x * (0.46 if view.x > view.y else 0.86), UiTheme.sp(280))
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(w, 0)
	v.add_theme_constant_override("separation", UiTheme.sp(6))
	_card.add_child(v)
	var head: Label = UiTheme.a_label("Tutoriel · étape %d / %d" % [_idx + 1, _total], UiTheme.fs(16, 10), UiTheme.A_FOCUS, true)
	head.name = "TutorialHead"
	v.add_child(head)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.min_value = 0.0
	bar.max_value = float(maxi(_total, 1))
	bar.value = float(_idx + 1)
	bar.custom_minimum_size = Vector2(0, UiTheme.sp(6))
	var fill := StyleBoxFlat.new()
	fill.bg_color = UiTheme.A_ACTION
	var back := StyleBoxFlat.new()
	back.bg_color = UiTheme.A_BG
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", back)
	v.add_child(bar)
	var title: Label = UiTheme.a_label(str(_step.get("title", "")), UiTheme.fs(26, 15), UiTheme.GOLD, true)
	title.name = "TutorialTitle"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(title)
	var text: String = str(_step.get("wait_text", "")) if _waiting else str(_step.get("text", ""))
	var body: Label = UiTheme.a_label(text, UiTheme.fs(20, 12), UiTheme.A_TEXT)
	body.name = "TutorialText"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(body)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.sp(8))
	v.add_child(row)
	var manual: bool = str(_step.get("check", "")) == "manual"
	var main_btn: Button = _button("OK" if manual else "Passer l'étape", "primary" if manual else "secondary", func() -> void:
		if manual:
			next_pressed.emit()
		else:
			skip_pressed.emit())
	main_btn.name = "TutorialNext" if manual else "TutorialSkip"
	main_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_btn.custom_minimum_size.x = UiTheme.sp(96)
	row.add_child(main_btn)
	var quit: Button = _button("Quitter le tutoriel", "secondary", func() -> void: quit_pressed.emit())
	quit.name = "TutorialQuit"
	quit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(quit)
	_root.add_child(_card)
	_last_pos = Vector2(-1, -1)


func _card_face() -> StyleBoxFlat:
	var face := UiTheme.window_frame(UiTheme.fs(10, 9) / 10.0)
	face.set_content_margin_all(UiTheme.sp(12))
	return face


# --- Cible : résolution et affichage -----------------------------------------------------------------------------

func _hide_marks() -> void:
	for b in _blockers:
		(b as Control).visible = false
	_ring.visible = false
	_arrow.visible = false


func _process(dt: float) -> void:
	_t += dt
	if is_welcome_open() or _card == null or not is_instance_valid(_card):
		return
	_acc += dt
	if _acc >= RESOLVE_EVERY:
		_acc = 0.0
		_resolve()
	_update_marks()
	_place_card()


func _view_size() -> Vector2:
	return _root.get_viewport().get_visible_rect().size


func _resolve() -> void:
	var scan: Dictionary = {"tut": {}, "stops": [], "order": 0}
	if host != null:
		_scan(host, 0, Rect2(-100000, -100000, 200000, 200000), scan)
	var found: Dictionary = {}
	for spec in _targets:
		var s: String = str(spec)
		var ctrl: Control = null
		var rect: Rect2 = Rect2()
		ctrl = (scan["tut"] as Dictionary).get(s)
		if ctrl != null:
			rect = ctrl.get_global_rect()
		if ctrl == null or not is_instance_valid(ctrl) or rect.size.x < 4.0 or rect.size.y < 4.0:
			continue
		var vis: Rect2 = _clip_to_scrolls(ctrl, rect)
		if vis.size.x < 4.0 or vis.size.y < 4.0:
			_reveal(ctrl)   # hors de la zone visible d'une liste : on la fait défiler une fois
			continue
		if not _reachable(scan["stops"], ctrl, vis.get_center()):
			continue
		found = {"name": s, "ctrl": ctrl, "rect": vis}
		break
	if found.is_empty() or str(found["name"]) != str(_target.get("name", "")) or found["ctrl"] != _target.get("ctrl"):
		_scrolled = null
	_target = found


func _scan(n: Node, layer: int, clip: Rect2, acc: Dictionary) -> void:
	for ch in n.get_children():
		if ch == self or ch.is_queued_for_deletion():
			continue
		if ch is CanvasLayer:
			if (ch as CanvasLayer).visible:
				_scan(ch, (ch as CanvasLayer).layer, Rect2(-100000, -100000, 200000, 200000), acc)
			continue
		if ch is Control:
			var c: Control = ch as Control
			if not c.visible:
				continue
			var r: Rect2 = c.get_global_rect()
			var cc: Rect2 = clip
			if c.clip_contents or c is ScrollContainer:
				cc = clip.intersection(r)
				if cc.size.x <= 0.0 or cc.size.y <= 0.0:
					continue
			if c.has_meta("tut"):
				var nm: String = str(c.get_meta("tut"))
				if not (acc["tut"] as Dictionary).has(nm):
					(acc["tut"] as Dictionary)[nm] = c
			if c.has_meta("atlas_action"):
				var an: String = "action_" + str(c.get_meta("atlas_action"))
				if not (acc["tut"] as Dictionary).has(an):
					(acc["tut"] as Dictionary)[an] = c
			acc["order"] = int(acc["order"]) + 1
			if c.mouse_filter == Control.MOUSE_FILTER_STOP:
				(acc["stops"] as Array).append({"c": c, "layer": layer, "order": int(acc["order"]), "rect": clip.intersection(r)})
			_scan(c, layer, cc, acc)
		else:
			_scan(ch, layer, clip, acc)


## La cible est-elle ce qui reçoit réellement le clic à cet endroit ? (sinon une fenêtre la recouvre)
func _reachable(stops: Array, ctrl: Control, pt: Vector2) -> bool:
	var best: Dictionary = {}
	for s in stops:
		var sd: Dictionary = s
		if not (sd["rect"] as Rect2).has_point(pt):
			continue
		if best.is_empty() or int(sd["layer"]) > int(best["layer"]) or (int(sd["layer"]) == int(best["layer"]) and int(sd["order"]) > int(best["order"])):
			best = sd
	if best.is_empty():
		return true
	var top: Control = best["c"]
	return top == ctrl or ctrl.is_ancestor_of(top) or top.is_ancestor_of(ctrl)


func _clip_to_scrolls(ctrl: Control, rect: Rect2) -> Rect2:
	var r: Rect2 = rect
	var p: Node = ctrl.get_parent()
	while p != null:
		if p is ScrollContainer:
			r = r.intersection((p as ScrollContainer).get_global_rect())
			if r.size.x <= 0.0 or r.size.y <= 0.0:
				return Rect2()
		p = p.get_parent()
	return r


func _reveal(ctrl: Control) -> void:
	if _scrolled == ctrl:
		return
	_scrolled = ctrl
	var p: Node = ctrl.get_parent()
	while p != null:
		if p is ScrollContainer:
			(p as ScrollContainer).ensure_control_visible(ctrl)
			return
		p = p.get_parent()


func _update_marks() -> void:
	if _target.is_empty():
		_hide_marks()
		return
	var cv: Variant = _target["ctrl"]
	if not is_instance_valid(cv):
		_target = {}
		_hide_marks()
		return
	var ctrl: Control = cv as Control
	var rect: Rect2 = _target["rect"]
	rect = _clip_to_scrolls(ctrl, ctrl.get_global_rect())
	_target["rect"] = rect
	if rect.size.x < 4.0:
		_hide_marks()
		return
	var pad: float = 8.0
	var hole: Rect2 = rect.grow(pad)
	var vs: Vector2 = _view_size()
	_blockers[0].position = Vector2.ZERO
	_blockers[0].size = Vector2(vs.x, maxf(hole.position.y, 0.0))
	_blockers[1].position = Vector2(0, hole.end.y)
	_blockers[1].size = Vector2(vs.x, maxf(vs.y - hole.end.y, 0.0))
	_blockers[2].position = Vector2(0, hole.position.y)
	_blockers[2].size = Vector2(maxf(hole.position.x, 0.0), hole.size.y)
	_blockers[3].position = Vector2(hole.end.x, hole.position.y)
	_blockers[3].size = Vector2(maxf(vs.x - hole.end.x, 0.0), hole.size.y)
	for b in _blockers:
		(b as Control).visible = _locked
	var pulse: float = 0.5 + 0.5 * sin(_t * 5.0)
	_ring.visible = true
	_ring.position = hole.position
	_ring.size = hole.size
	_ring.modulate = Color(1, 1, 1, 0.55 + 0.45 * pulse)
	# flèche : au-dessus si la place existe, sinon en dessous
	_arrow.visible = true
	var ah: float = _arrow.get_minimum_size().y
	var above: bool = hole.position.y - ah - 6.0 >= 0.0
	_arrow.text = "▼" if above else "▲"
	var bob: float = 6.0 * pulse
	var ax: float = hole.get_center().x - _arrow.get_minimum_size().x * 0.5
	_arrow.position = Vector2(ax, (hole.position.y - ah - 4.0 - bob) if above else (hole.end.y + 4.0 + bob))


func _place_card() -> void:
	if _card == null or not is_instance_valid(_card):
		return
	var vs: Vector2 = _view_size()
	var cs: Vector2 = _card.get_combined_minimum_size()
	_card.size = cs
	var k: float = UiTheme.design_k() if UiTheme.compact_mode() else 1.0
	var m: float = 14.0 * k
	var top_y: float = 96.0 * k
	var avoid: Rect2 = Rect2()
	if not _target.is_empty():
		avoid = (_target["rect"] as Rect2).grow(28.0)
		avoid = avoid.merge(Rect2(avoid.position - Vector2(0, 44), avoid.size + Vector2(0, 44)))   # flèche comprise
	var nav: Rect2 = Rect2()
	if avoid_provider.is_valid():
		nav = avoid_provider.call()
	var by: float = vs.y - cs.y - m
	if nav.size.x > 0.0 and nav.size.y > 0.0:
		by = minf(by, nav.position.y - cs.y - m)   # au-dessus du menu du bas
	var cands: Array = [
		Vector2(vs.x - cs.x - m, vs.y - cs.y - m),
		Vector2(m, vs.y - cs.y - m),
		Vector2(vs.x - cs.x - m, by),
		Vector2(m, by),
		Vector2(vs.x - cs.x - m, top_y),
		Vector2(m, top_y),
		Vector2((vs.x - cs.x) * 0.5, by),
		Vector2((vs.x - cs.x) * 0.5, top_y),
	]
	var chosen: Vector2 = Vector2(-1, -1)
	if _last_pos.x >= 0.0 and not Rect2(_last_pos, cs).intersects(avoid) and not Rect2(_last_pos, cs).intersects(nav):
		chosen = _last_pos
	if chosen.x < 0.0:
		for c in cands:
			var cp: Vector2 = c
			if cp.x < 0.0 or cp.y < 0.0 or cp.x + cs.x > vs.x or cp.y + cs.y > vs.y:
				continue
			if not Rect2(cp, cs).intersects(avoid) and not Rect2(cp, cs).intersects(nav):
				chosen = cp
				break
	if chosen.x < 0.0:
		chosen = cands[0]
	_last_pos = chosen
	_card.position = chosen
