class_name FinanceReport
extends VBoxContainer

const S := preload("res://empire/ui/management_style.gd")

const PERIOD_DAYS := [5, 15, 30, 90]

var period := 5
var _history: Array = []
var _since := ""
var _points: Array = []

var _periods := S.row(0)
var _cards := S.row(7)
var _metrics: Array[BoxContainer] = []
var _balance: Label
var _variation: Label
var _peak: Label
var _period_label: Label
var _detail := S.label("", 12, ScreenModal.GOLD)
var chart := FinanceChart.new()
var _status := S.label("", 11, ScreenModal.SOFT)
var _retry: Button
var _cash := 0
var _day := ""
var _loading := false
var _latest_cash := 0
var _remote: RemoteAuthority
var _selected_day := ""

func _init() -> void:
	add_theme_constant_override("separation", 8 * S.D)
	var summary := S.row(10)
	add_child(summary)
	S.expand(_cards)
	summary.add_child(_cards)
	_balance = _metric("Solde actuel")
	_variation = _metric("Variation (5 j)", ScreenModal.GOLD)
	_period_label = _metrics[1].get_child(0)
	_peak = _metric("Point haut")
	var selector := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 3, 0)
	selector.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary.add_child(selector)
	selector.add_child(_periods)
	for n: int in PERIOD_DAYS:
		var button := S.button("%d j" % n, _choose_period.bind(n), "tab")
		button.accessibility_name = "%d jours" % n
		button.toggle_mode = true
		_periods.add_child(button)
	_style_periods()
	var panel := S.panel(ScreenModal.CARD, ScreenModal.LINE, 7, 9, 7)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(panel)
	var stack := S.col(4)
	panel.add_child(stack)
	var heading := S.row(4)
	stack.add_child(heading)
	heading.add_child(S.label("●", 10, ScreenModal.GOLD))
	var title := S.label("Évolution de la trésorerie", 13, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI)
	S.expand(title)
	heading.add_child(title)
	var badge := S.panel(ScreenModal.INK, ScreenModal.GOLD_EDGE, 5, 7, 3)
	heading.add_child(badge)
	badge.add_child(_detail)
	badge.hide()
	chart.selected.connect(_select_point)
	stack.add_child(chart)
	chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(_status)
	_retry = S.button("Réessayer", _retry_history)
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	stack.add_child(_retry)
	_retry.hide()
	resized.connect(_fit_metrics)
	_render()
	var midnight := Timer.new()
	midnight.wait_time = 1.0
	midnight.autostart = true
	midnight.timeout.connect(func() -> void:
		if is_visible_in_tree() and not _day.is_empty():
			refresh(_remote, _latest_cash))
	add_child(midnight)


func _metric(caption: String, color: Color = ScreenModal.TEXT) -> Label:
	var card := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 7, 3)
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.custom_minimum_size.y = 28 * S.D
	S.expand(card)
	_cards.add_child(card)
	var cells := BoxContainer.new()
	cells.add_theme_constant_override("separation", 3 * S.D)
	card.add_child(cells)
	_metrics.append(cells)
	var label := S.label(caption, 11, ScreenModal.SOFT)
	S.expand(label)
	cells.add_child(label)
	var value := S.label("—", 13, color, ScreenModal.POPPINS_SEMI)
	cells.add_child(value)
	return value


func _fit_metrics() -> void:
	if _metrics.size() != 3:
		return
	var available := (size.x - _periods.get_combined_minimum_size().x - 30 * S.D) / 3.0
	var stacked := false
	for cells in _metrics:
		var value: Label = cells.get_child(1)
		var font := value.get_theme_font("font")
		var fs := 13 * S.D
		if available > 24 * S.D:
			var width := font.get_string_size(value.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			fs = clampi(floori(fs * (available - 16 * S.D) / maxf(width, 1)), 9 * S.D, fs)
		value.add_theme_font_size_override("font_size", fs)
		var required: float = cells.get_child(0).get_minimum_size().x + value.get_minimum_size().x
		if required + 19 * S.D > available:
			stacked = true
	for cells in _metrics:
		cells.vertical = stacked
		cells.add_theme_constant_override("separation", 0 if stacked else 3 * S.D)


func _choose_period(n: int) -> void:
	period = n
	_selected_day = ""
	_style_periods()
	_render()


func _style_periods() -> void:
	for button: Button in _periods.get_children():
		var active: bool = PERIOD_DAYS[button.get_index()] == period
		S.skin(button, "gold" if active else "tab")
		S.header_target(button)
		button.set_pressed_no_signal(active)


func _retry_history() -> void:
	_day = ""
	refresh(_remote, _latest_cash)


func refresh(remote: RemoteAuthority, cash: int) -> void:
	_remote = remote
	_latest_cash = cash
	var now := remote.server_time_seconds() if remote else Time.get_unix_time_from_system()
	var day := Time.get_date_string_from_unix_time(int(now))
	if _loading or (day == _day and cash == _cash):
		return
	_day = day
	_cash = cash
	_retry.hide()
	if not remote:
		# Le jeu local connaît le solde courant, sans journal d'ouverture quotidien.
		set_history({"since": day, "points": [{"day": day, "cents": cash}]})
		return
	_loading = true
	if _history.is_empty():
		_render()
	var result := await remote.cash_history()
	_loading = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if result.has("error"):
		_retry.show()
		_render()
		return
	set_history(result)
	if _latest_cash != cash:
		refresh(_remote, _latest_cash)


func set_history(data: Dictionary) -> void:
	_history = data.get("points", [])
	_since = str(data.since) if data.get("since") != null else ""
	_render()


func _render() -> void:
	_points = _history.slice(maxi(0, _history.size() - period))
	_period_label.text = "Variation (%d j)" % period
	var available := not _points.is_empty() and not _retry.visible
	chart.visible = available
	_detail.get_parent().visible = available
	if not available:
		_balance.text = "—"
		_variation.text = "—"
		_peak.text = "—"
		_status.text = "Historique indisponible." if _retry.visible else ("Chargement de la trésorerie…" if _loading else "Aucun solde disponible.")
		_status.show()
		return
	var first: Dictionary = _points.front()
	var closing := int(_points.back().cents)
	var index := _points.find_custom(func(p: Dictionary) -> bool: return p.day == _selected_day)
	chart.series(_points, index if index >= 0 else _points.size() - 1)
	_balance.text = Money.format_short(closing, "d.")
	_peak.text = Money.format_short(chart.high, "d.")
	_variation.text = "—"
	if first.get("opening_cents") != null:
		var change := closing - int(first.opening_cents)
		_variation.text = ("+" if change > 0 else "") + Money.format_short(change, "d.")
	_fit_metrics()
	_show_detail(chart.chosen)
	_status.visible = not _since.is_empty() and (_points.size() < period or str(first.day) == _since)
	if _status.visible:
		_status.text = "Historique disponible depuis le " + FinanceChart.date_fr(_since)


func _select_point(index: int) -> void:
	_selected_day = str(_points[index].day)
	chart.chosen = index
	chart.queue_redraw()
	_show_detail(index)


func _show_detail(index: int) -> void:
	var point: Dictionary = _points[index]
	_detail.text = "%s UTC  ·  %s" % [FinanceChart.date_fr(point.day), Money.format_short(point.cents)]
