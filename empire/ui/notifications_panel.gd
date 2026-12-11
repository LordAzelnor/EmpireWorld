class_name NotificationsPanel
extends Control
## Modale « Notifications » (cloche du HUD) : liste des notifications du NotificationCenter, les plus récentes d'abord.
## Un appui sur une entrée la marque lue et émet `activated(item)` : main.gd ouvre la cible (conversation, bâtiment, menu).

signal activated(item: Dictionary)
signal closed()
signal account_requested()

var _center: NotificationCenter
var _list: VBoxContainer
var _read_all: Button
var _account := Button.new()


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func open(center: NotificationCenter) -> void:
	_center = center
	var dim := ModalBackdrop.new()
	dim.dismissed.connect(close_dialog)
	dim.color = Color(0.03, 0.06, 0.08, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var comp: bool = UiTheme.compact_mode()
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var side: int = UiTheme.sp(60) if comp else 560
	m.add_theme_constant_override("margin_left", side)
	m.add_theme_constant_override("margin_right", side)
	m.add_theme_constant_override("margin_top", UiTheme.sp(14) if comp else 90)
	m.add_theme_constant_override("margin_bottom", UiTheme.sp(14) if comp else 90)
	add_child(m)
	if not UiTheme.phone_layout():
		var fit := func() -> void:
			var area := UiTheme.modal_rect(size)
			for side_name: String in ["left", "right"]:
				m.add_theme_constant_override("margin_" + side_name, roundi(area.position.x))
			for side_name: String in ["top", "bottom"]:
				m.add_theme_constant_override("margin_" + side_name, roundi(area.position.y))
		resized.connect(fit)
		fit.call_deferred()
	var panel := PanelContainer.new()
	dim.panel = panel
	panel.add_theme_stylebox_override("panel", UiTheme.a_box(UiTheme.A_PANEL, UiTheme.A_BORDER, 0, 4, UiTheme.sp(12) if comp else 22))
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER if UiTheme.phone_layout() else Control.SIZE_EXPAND_FILL
	m.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", UiTheme.sp(6) if comp else 12)
	panel.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UiTheme.sp(8))
	v.add_child(head)
	var title: Label = UiTheme.a_label("NOTIFICATIONS", UiTheme.fs(20, 12), UiTheme.A_ACTION, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_read_all = Button.new()
	_read_all.text = "Tout marquer comme lu"
	UiTheme.atlas_button(_read_all, "secondary", UiTheme.tap(), UiTheme.fs(20, 12))
	_read_all.pressed.connect(_center.mark_all_read)
	head.add_child(_read_all)
	var close := Button.new()
	close.text = "Fermer"
	close.custom_minimum_size = Vector2(UiTheme.tap() * 2.0, UiTheme.tap())
	UiTheme.atlas_button(close, "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	close.alignment = HORIZONTAL_ALIGNMENT_CENTER
	close.set_meta("tut", "modal_close")
	close.pressed.connect(close_dialog)
	head.add_child(close)
	UiTheme.atlas_button(_account, "secondary", UiTheme.tap(), UiTheme.fs(20, 12))
	_account.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_account.hide()
	_account.pressed.connect(func() -> void:
		close_dialog()
		account_requested.emit())
	v.add_child(_account)
	var scroll := ScrollContainer.new()
	UiTheme.touch_scroll(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, UiTheme.sp(230) if UiTheme.phone_layout() else 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", UiTheme.sp(6))
	scroll.add_child(_list)
	_center.changed.connect(_render)
	_render()


func set_account_reminder(message: String) -> void:
	_account.text = message
	_account.visible = not message.is_empty()


func _render() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_read_all.disabled = _center.unread_total() == 0
	if _center.items.is_empty():
		var empty: Label = UiTheme.a_label("Aucune notification. Les messages privés, fins de production, ventes, contrats et événements apparaîtront ici.", UiTheme.fs(22, 14), UiTheme.A_SOFT)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
		return
	for it: Dictionary in _center.items:
		_list.add_child(_row(it))


func _row(it: Dictionary) -> Button:
	var kind: Dictionary = NotificationCenter.KINDS[it["kind"]]
	var unread: bool = not bool(it["read"])
	var btn := Button.new()
	UiTheme.atlas_button(btn, "secondary", float(UiTheme.fs(92, 66)), UiTheme.fs(22, 14))
	btn.accessibility_name = "%s : %s%s" % [kind["label"], it["title"], "" if not unread else ", non lue"]
	btn.pressed.connect(func() -> void:
		_center.mark_read(int(it["id"]))
		activated.emit(it)
		close_dialog())
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	margin.mouse_filter = MOUSE_FILTER_IGNORE
	for side_name in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side_name, UiTheme.sp(8))
	btn.add_child(margin)
	var line := HBoxContainer.new()
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_theme_constant_override("separation", UiTheme.sp(10))
	margin.add_child(line)
	# Barre d'état : lime = non lue, discrète sinon.
	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(5, 0)
	bar.color = UiTheme.A_ACTION if unread else Color(UiTheme.A_BORDER, 0.6)
	bar.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_child(bar)
	var col := VBoxContainer.new()
	col.mouse_filter = MOUSE_FILTER_IGNORE
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.size_flags_vertical = SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 2)
	line.add_child(col)
	var top := HBoxContainer.new()
	top.mouse_filter = MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", UiTheme.sp(8))
	col.add_child(top)
	var tag: Label = UiTheme.a_label(str(kind["label"]).to_upper(), UiTheme.fs(15, 10), UiTheme.A_BG, true)
	var tag_box: StyleBoxFlat = UiTheme.a_box(kind["color"], kind["color"], 0, 4, 6)
	tag_box.content_margin_top = 1
	tag_box.content_margin_bottom = 1
	tag.add_theme_stylebox_override("normal", tag_box)
	tag.mouse_filter = MOUSE_FILTER_IGNORE
	top.add_child(tag)
	var title: Label = UiTheme.a_label(str(it["title"]), UiTheme.fs(23, 14), UiTheme.A_TEXT if unread else UiTheme.A_SOFT, unread)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.clip_text = true
	top.add_child(title)
	top.add_child(UiTheme.a_label(NotificationCenter.time_ago(float(it["time"])), UiTheme.fs(17, 11), UiTheme.A_SOFT))
	if str(it["body"]) != "":
		var body: Label = UiTheme.a_label(str(it["body"]), UiTheme.fs(20, 12), UiTheme.A_SOFT)
		body.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		body.clip_text = true
		col.add_child(body)
	return btn


func close_dialog() -> void:
	if is_instance_valid(_center) and _center.changed.is_connected(_render):
		_center.changed.disconnect(_render)
	closed.emit()
	queue_free()
