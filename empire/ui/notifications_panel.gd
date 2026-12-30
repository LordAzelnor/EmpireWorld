class_name NotificationsPanel
extends NightPopup
## Petite fenêtre « Notifications », ancrée à la cloche : des plus récentes aux plus anciennes, regroupées par jour. Les messages
## privés n'y figurent jamais : NotificationCenter.alerts() les écarte, ils restent dans Social. Un appui sur une ligne la marque lue
## et émet `activated(item)` : le jeu ouvre alors sa cible (bâtiment, menu).

signal activated(item: Dictionary)
signal account_requested()

## Sorte → pictogramme et teinte.
const LOOK: Dictionary = {
	"idle": ["plus", UiNight.SELL],
	"production": ["leaf", UiNight.MAKE],
	"sale": ["market", UiNight.SELL],
	"contract": ["contract", UiNight.GOLD],
	"works": ["building", UiNight.GOLD],
	"training": ["training", UiNight.GOLD],
	"finance": ["chart", UiNight.GOLD],
	"event": ["trophy", UiNight.GOLD],
}

var _center: NotificationCenter
var _only_unread := false
var _account_text := ""


func _init(center: NotificationCenter, anchor: Control, hud: Hud) -> void:
	super("Notifications", 420.0, anchor, hud)
	_center = center
	center.changed.connect(refresh)


## Rappel d'adresse e-mail à confirmer, en tête de liste.
func set_account_reminder(message: String) -> void:
	if message == _account_text:
		return
	_account_text = message
	if is_instance_valid(body):
		refresh()


func refresh() -> void:
	if not is_instance_valid(body) or is_queued_for_deletion():
		return
	var kept := get_viewport().gui_get_focus_owner()
	var row := str(kept.get_parent().name) if kept != null and body.is_ancestor_of(kept) else ""
	var tool := str(kept.name) if kept != null and bar.is_ancestor_of(kept) else ""
	var at := _scroll.scroll_vertical
	_fill(_k)
	_scroll.set_deferred("scroll_vertical", at)
	var next: Control = null
	if not row.is_empty():
		next = body.get_node_or_null("List/%s/Open" % row)
	elif not tool.is_empty():
		next = bar.find_child(tool, true, false)
	if kept != null and not is_instance_valid(next) and not (row + tool).is_empty():
		next = _close
	if next != null:
		next.grab_focus(true)


func _fill(k: float) -> void:
	NightWindow.clear_box(body)
	NightWindow.clear_box(bar)
	var unread: int = _center.alert_unread_total()
	var blank: bool = _center.alerts().is_empty()
	set_subtitle("" if blank else (ActivityFeed.unit(unread, "non lue", "non lues") if unread > 0 else "Tout est lu"))
	bar.visible = not blank
	if not blank:
		_tools(k, unread)
	if not _account_text.is_empty():
		var reminder := NightKit.Row.new(k, NightKit.disc(k, "mail", NightKit.px(44.0, 38.0) * k, UiNight.GOLD_LIGHT), _account_text, "")
		reminder.name = "Account"
		_wrap(reminder.title)
		reminder.show_value("Ouvrir", "", UiNight.GOLD_LIGHT)
		reminder.pressed.connect(func() -> void:
			close()
			account_requested.emit())
		body.add_child(reminder)
	var shown: Array = _center.alerts(_only_unread)
	if shown.is_empty():
		var back := UiNight.button("Voir toutes les notifications", "neutral", k, _choose.bind("all")) if not blank else null
		if back != null:
			back.name = "SeeAll"
		var nothing := NightKit.empty(k, "bell" if blank else "checks", "Aucune notification" if blank else "Tout est lu",
			"Les prochaines nouvelles de ton empire apparaîtront ici." if blank else "Tu n’as plus de notification à lire.", back)
		nothing.name = "Empty"
		nothing.get_child(0).visible = not UiNight.phone()   # sans le disque, le bouton reste visible sur téléphone
		body.add_child(NightKit.gap(NightKit.px(10.0, 2.0) * k))
		body.add_child(nothing)
		return
	var rows := NightKit.Rows.new(k)
	rows.name = "List"
	body.add_child(rows)
	var now := Time.get_unix_time_from_system()
	var day := ""
	for it: Dictionary in shown:
		var label := NotificationCenter.day_label(float(it.time), now)
		if label != day:
			day = label
			var head := UiNight.label(label, NightKit.px(14.0, 12.0) * k, UiNight.SOFT, UiNight.MEDIUM)
			head.name = "Day"
			head.custom_minimum_size.y = NightKit.px(30.0, 24.0) * k
			rows.add_child(head)
		rows.add_child(_row(it, now, k))


## Filtre et lecture de tout : au-dessus de la liste, toujours visibles.
func _tools(k: float, unread: int) -> void:
	var pills := NightKit.pill_row(k, [["all", "Toutes"], ["unread", "Non lues" + ("  %d" % unread if unread > 0 else "")]], "unread" if _only_unread else "all", _choose)
	pills.name = "Filters"
	pills.get_child(0).name = "All"
	pills.get_child(1).name = "Unread"
	bar.add_child(pills)
	var room := Control.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(room)
	var mark := NightKit.link(k, "Tout marquer lu" if UiNight.phone() else "Tout marquer comme lu", func() -> void:
		_center.mark_all_read()
		_hud.toast("Toutes les notifications sont marquées comme lues."))
	mark.name = "MarkAllRead"
	mark.accessibility_name = "Tout marquer comme lu"
	mark.disabled = unread == 0
	bar.add_child(mark)


func _row(it: Dictionary, now: float, k: float) -> NightKit.Row:
	var kind := str(it.kind)
	var look: Array = LOOK.get(kind, ["bell", UiNight.GOLD])
	var unread := not bool(it.read)
	var medal := NightKit.disc(k, look[0], NightKit.px(44.0, 38.0) * k, look[1] if unread else UiNight.PALE)
	var row := NightKit.Row.new(k, medal, str(it.title), str(it.body))
	row.name = "Row%d" % int(it.id)
	row.button.name = "Open"
	row.title.name = "Subject"
	row.sub.name = "Detail"
	for words: Label in [row.title, row.sub]:
		_wrap(words)
	if not unread:
		row.title.add_theme_font_override("font", UiNight.font(UiNight.POPPINS))
		row.title.add_theme_color_override("font_color", UiNight.SOFT)
	else:   # la pastille accompagne le gras : la couleur n'est jamais seule
		medal.draw.connect(func() -> void:
			medal.draw_circle(Vector2(medal.size.x * 0.88, medal.size.y * 0.14), 4.5 * k, UiNight.GOLD_LIGHT, true, -1.0, true))
	row.show_value("Voir" if not (it.get("target", {}) as Dictionary).is_empty() else "", NotificationCenter.when_text(float(it.time), now), UiNight.GOLD_LIGHT)
	row.button.accessibility_name = "%s : %s, %s" % [NotificationCenter.KINDS[kind].label, it.title, "non lue" if unread else "lue"]
	row.pressed.connect(_activate.bind(it))
	return row


static func _wrap(words: Label) -> void:
	words.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _choose(id: String) -> void:
	_only_unread = id == "unread"
	refresh()
	_scroll.set_deferred("scroll_vertical", 0)


func _activate(it: Dictionary) -> void:
	_center.mark_read(int(it.id))
	if (it.get("target", {}) as Dictionary).is_empty():
		return   # rien à ouvrir : la ligne est lue et la liste reste affichée
	close()
	activated.emit(it)
