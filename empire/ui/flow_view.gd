class_name FlowView
extends VBoxContainer
## Vue des flux : suit une marchandise « Ligne de production → Stock de la société → Marché / Commerce ».
## Les traits représentent les mouvements déjà possibles dans le jeu (aucun transport automatique) ; un canal
## incompatible est tracé en pointillés et expliqué par un texte. Chaque étape émet `step_pressed(kind, data)`.

signal step_pressed(kind: String, data: Dictionary)


## Trait entre deux étapes : flèche simple ou séparation en deux branches (pleines ou en pointillés).
class FlowLink extends Control:
	var kind: String = "down"       # down | split
	var dashed_a: bool = false
	var dashed_b: bool = false

	func _init(k: String = "down", da: bool = false, db: bool = false) -> void:
		kind = k
		dashed_a = da
		dashed_b = db
		custom_minimum_size = Vector2(0, UiTheme.tap() * 0.8)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _seg(a: Vector2, b: Vector2, dashed: bool, col: Color) -> void:
		if not dashed:
			draw_line(a, b, col, 3.0)
			return
		var dist: float = a.distance_to(b)
		var dir: Vector2 = (b - a).normalized()
		var d: float = 0.0
		while d < dist:
			draw_line(a + dir * d, a + dir * minf(d + 8.0, dist), col, 3.0)
			d += 15.0

	func _arrow(tip: Vector2, col: Color) -> void:
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-8, -12), tip + Vector2(8, -12)]), col)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		var ok: Color = UiTheme.A_ACTION
		var no: Color = UiTheme.A_SOFT
		if kind == "down":
			_seg(Vector2(w * 0.5, 0), Vector2(w * 0.5, h - 10), dashed_a, no if dashed_a else ok)
			_arrow(Vector2(w * 0.5, h), no if dashed_a else ok)
			if dashed_a:
				draw_string(ThemeDB.fallback_font, Vector2(w * 0.5 + 12, h * 0.6), "✕", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, no)
			return
		var xa: float = w * 0.25
		var xb: float = w * 0.75
		var mid: float = h * 0.45
		_seg(Vector2(w * 0.5, 0), Vector2(w * 0.5, mid), false, ok)
		_seg(Vector2(w * 0.5, mid), Vector2(xa, mid), dashed_a, no if dashed_a else ok)
		_seg(Vector2(w * 0.5, mid), Vector2(xb, mid), dashed_b, no if dashed_b else ok)
		_seg(Vector2(xa, mid), Vector2(xa, h - 10), dashed_a, no if dashed_a else ok)
		_seg(Vector2(xb, mid), Vector2(xb, h - 10), dashed_b, no if dashed_b else ok)
		_arrow(Vector2(xa, h), no if dashed_a else ok)
		_arrow(Vector2(xb, h), no if dashed_b else ok)


func _lbl(text: String, d: int, c: int, color: Color = UiTheme.A_TEXT, bold: bool = false) -> Label:
	var l: Label = UiTheme.a_label(text, UiTheme.fs(d, c), color, bold)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _chip(text: String, selected: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, UiTheme.tap())
	UiTheme.atlas_button(b, "primary" if selected else "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.pressed.connect(cb)
	return b


func _node(title: String, value: String, enabled: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = "%s\n%s" % [title, value]
	b.custom_minimum_size = Vector2(0, UiTheme.tap() * 1.5)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.atlas_button(b, "secondary" if enabled else "locked", UiTheme.tap() * 1.5, UiTheme.fs(21, 12))
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.disabled = not enabled
	b.pressed.connect(cb)
	return b


## info : {products: [{id, name}], views: {id: {...}}} ; sel : {prod, line, target}.
func setup(info: Dictionary, sel: Dictionary) -> void:
	var comp: bool = UiTheme.compact_mode()
	add_theme_constant_override("separation", UiTheme.sp(4) if comp else 8)
	var products: Array = info["products"]
	if products.is_empty():
		add_child(_lbl("Aucune marchandise à suivre : produis ou achète un produit pour voir son parcours.", 21, 12, UiTheme.A_WARN))
		return
	add_child(_lbl("Marchandise suivie", 20, 11, UiTheme.A_SOFT, true))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", UiTheme.sp(6) if comp else 10)
	chips.add_theme_constant_override("v_separation", UiTheme.sp(6) if comp else 10)
	add_child(chips)
	var prod: String = str(sel.get("prod", ""))
	var v: Dictionary = (info["views"] as Dictionary).get(prod, {})
	if v.is_empty():
		prod = str((products[0] as Dictionary)["id"])
		v = info["views"][prod]
	for p in products:
		var pid: String = str((p as Dictionary)["id"])
		var button := _chip(str(p.name), pid == prod, func() -> void: step_pressed.emit("product", {"id": pid}))
		chips.add_child(ProductPortrait.on_button(button, pid, UiTheme.fs(36, 22)))
	var lines: Array = v["lines"]
	var line_sel: int = int(sel.get("line", -1))
	if lines.size() > 1:
		add_child(_lbl("Source à inspecter", 20, 11, UiTheme.A_SOFT, true))
		var lc := HFlowContainer.new()
		lc.add_theme_constant_override("h_separation", UiTheme.sp(6) if comp else 10)
		add_child(lc)
		var found: bool = false
		for ln in lines:
			if int((ln as Dictionary)["index"]) == line_sel:
				found = true
		if not found:
			line_sel = int((lines[0] as Dictionary)["index"])
		for ln in lines:
			var li: int = int((ln as Dictionary)["index"])
			lc.add_child(_chip(str((ln as Dictionary)["label"]), li == line_sel, func() -> void: step_pressed.emit("line_pick", {"line": li})))
	elif lines.size() == 1:
		line_sel = int((lines[0] as Dictionary)["index"])
	var has_line: bool = not lines.is_empty()
	var line_value: String = str(v["line_text"])
	for ln in lines:
		if int((ln as Dictionary)["index"]) == line_sel:
			line_value = "%s · %s" % [str((ln as Dictionary)["label"]), str((ln as Dictionary)["state_text"])]
	var pid_now: String = prod
	var ls: int = line_sel
	add_child(_node("Ligne de production", line_value, has_line, func() -> void: step_pressed.emit("line", {"id": pid_now, "line": ls})))
	add_child(FlowLink.new("down", not has_line))
	add_child(_node("Stock de la société", str(v["stock_text"]), true, func() -> void: step_pressed.emit("stock", {"id": pid_now})))
	var shelf: Dictionary = v["shelf"]
	var market: Dictionary = v["market"]
	add_child(FlowLink.new("split", false, not bool(shelf["compatible"])))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", UiTheme.sp(8) if comp else 16)
	add_child(row)
	row.add_child(_node("Marché", str(market["text"]), true, func() -> void: step_pressed.emit("market", {"id": pid_now})))
	var shelf_ok: bool = bool(shelf["compatible"])
	var tsel: String = str(sel.get("target", ""))
	row.add_child(_node("Commerce", str(shelf["text"]), shelf_ok, func() -> void: step_pressed.emit("shelf", {"id": pid_now, "target": tsel})))
	var targets: Array = shelf["targets"]
	if shelf_ok and targets.size() > 1:
		add_child(_lbl("Rayon à inspecter", 20, 11, UiTheme.A_SOFT, true))
		var tc := HFlowContainer.new()
		tc.add_theme_constant_override("h_separation", UiTheme.sp(6) if comp else 10)
		tc.add_theme_constant_override("v_separation", UiTheme.sp(6) if comp else 10)
		add_child(tc)
		var any: bool = false
		for t in targets:
			if "%d:%d" % [int((t as Dictionary)["parcel_id"]), int((t as Dictionary)["line"])] == tsel:
				any = true
		for t in targets:
			var key: String = "%d:%d" % [int((t as Dictionary)["parcel_id"]), int((t as Dictionary)["line"])]
			tc.add_child(_chip("%s · %d" % [str((t as Dictionary)["label"]), int((t as Dictionary)["qty"])], key == tsel or (not any and t == targets[0]), func() -> void: step_pressed.emit("target_pick", {"target": key})))
	elif not shelf_ok:
		add_child(_lbl(str(shelf["reason"]), 20, 11, UiTheme.A_WARN))
	add_child(_lbl("Le stock disponible exclut les unités déjà réservées (annonces et rayons). Choisis une étape pour ouvrir la vue associée ; aucun transport automatique n'est créé.", 19, 11, UiTheme.A_SOFT))
