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
var _payroll := S.label("", 13, ScreenModal.TEXT, ScreenModal.POPPINS_MEDIUM, true)
var _cash := 0
var _day := ""
var _loading := false
var _latest_cash := 0
var _state: GameState
var _sequence := -1
var _remote: RemoteAuthority
var _selected_day := ""

func _init() -> void:
	add_theme_constant_override("separation", 8 * S.D)
	var heading := S.row(5)
	add_child(heading)
	var title := S.label("Évolution de la trésorerie", 14, ScreenModal.TEXT, ScreenModal.POPPINS_SEMI)
	S.expand(title)
	heading.add_child(title)
	heading.add_child(_periods)
	_periods.add_theme_constant_override("separation", 4 * S.D)
	for n: int in PERIOD_DAYS:
		var b := S.button("%d j" % n, _choose_period.bind(n), "tab")
		b.toggle_mode = true
		b.accessibility_name = "%d jours" % n
		_periods.add_child(b)
	_style_periods()
	var panel_cards := S.panel(Color("#263548"), ScreenModal.LINE, 7, 5, 5)
	add_child(panel_cards)
	panel_cards.add_child(_cards)
	_balance = _metric("Solde actuel")
	_variation = _metric("Variation", ScreenModal.GOLD)
	_period_label = _metrics[1].get_child(0)
	_peak = _metric("Point haut")
	_payroll.name = "NextPayroll"
	add_child(_payroll)
	var panel := S.panel(Color("#1b2837"), ScreenModal.LINE, 7, 8, 7)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(panel)
	var stack := S.col(1)
	panel.add_child(stack)
	var badge := S.panel(ScreenModal.INK, ScreenModal.GOLD_EDGE, 5, 7, 3)
	badge.size_flags_horizontal = SIZE_SHRINK_END
	stack.add_child(badge)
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
			refresh(_remote, _latest_cash, _state))
	add_child(midnight)


func _metric(caption: String, color: Color = ScreenModal.TEXT) -> Label:
	var card := CenterContainer.new()
	card.custom_minimum_size.y = (54 if UiTheme.narrow_layout() else 70) * S.D
	S.expand(card)
	_cards.add_child(card)
	var cells := S.col(2)
	card.add_child(cells)
	_metrics.append(cells)
	cells.add_child(S.label(caption, 11, ScreenModal.SOFT))
	var pair := S.row(6)
	cells.add_child(pair)
	pair.add_child(S.picture(ScreenModal.DUCAT, 18))
	var value := S.label("—", 16, ScreenModal.GOLD if color == ScreenModal.TEXT else color, ScreenModal.POPPINS_SEMI)
	pair.add_child(value)
	return value


func _fit_metrics() -> void:
	for cells in _metrics:
		var value: Label = cells.get_child(1).get_child(1)
		var font := value.get_theme_font("font")
		var w := font.get_string_size(value.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 16*S.D).x
		value.add_theme_font_size_override("font_size", clampi(floori(16*S.D*(size.x/3-38*S.D)/maxf(1,w)),9*S.D,16*S.D))


func _choose_period(n: int) -> void:
	period = n
	_selected_day = ""
	_style_periods()
	_render()


func _style_periods() -> void:
	for button: Button in _periods.get_children():
		var active: bool = PERIOD_DAYS[button.get_index()] == period
		S.skin(button, "selected_tab" if active else "action")
		button.custom_minimum_size.y = 34 * S.D
		button.set_pressed_no_signal(active)


func _retry_history() -> void:
	_day = ""
	refresh(_remote, _latest_cash, _state)


func refresh(remote: RemoteAuthority, cash: int, state: GameState = null) -> void:
	_payroll.visible = state != null and state.has_society()
	if _payroll.visible:
		var roll := EmployeeRules.payroll(get_node("/root/DataRegistry").ruleset as Ruleset, state)
		var minutes := (24 - state.tick % 24) * 60 - state.phase_ms / 60000
		if remote:
			minutes = (23 - remote.current_tick() % 24) * 60 + ceili(remote.seconds_to_next_tick() / 60.0)
		var text := "Prochaine paie estimée · %s dans %d h %02d · Solde après paie %s" % [Money.format_short(roll.total),minutes/60,minutes%60,Money.format_short(roll.balance)]
		if roll.balance < 0:
			text += "\nSalaires impayés · équipe suspendue. Approvisionne le compte avant la prochaine paie pour reprendre."
		_payroll.text = text
		_payroll.add_theme_color_override("font_color", UiTheme.A_WARN if roll.balance < 0 else ScreenModal.TEXT)
	_remote = remote
	_state = state
	_latest_cash = cash
	var now := remote.server_time_seconds() if remote else Time.get_unix_time_from_system()
	var day := Time.get_date_string_from_unix_time(int(now))
	var sequence := int(state.society.get("cash_sequence", 0)) if state else 0
	if _loading or (day == _day and cash == _cash and sequence == _sequence):
		return
	_sequence = sequence
	_day = day
	_cash = cash
	_retry.hide()
	if not remote:
		var points := []
		var since := day
		if state and not state.cash_entries.is_empty():
			var daily := {}
			for tx: Dictionary in state.cash_entries:
				var entry_day := Time.get_date_string_from_unix_time(int(tx.at_ms)/1000)
				if not daily.has(entry_day):
					daily[entry_day] = {"day":entry_day, "opening_cents":int(tx.before_cents)}
				daily[entry_day].cents = int(tx.after_cents)
			var ordered := daily.keys()
			ordered.sort()
			since = ordered.front()
			var first := Time.get_unix_time_from_datetime_string(since+"T00:00:00")
			var today := Time.get_unix_time_from_datetime_string(day+"T00:00:00")
			var start := maxi(first, today - 89*86400)
			var closing := int(daily[since].opening_cents)
			for key: String in ordered:
				if key >= Time.get_date_string_from_unix_time(start):
					break
				closing = int(daily[key].cents)
			for at in range(start, today+1, 86400):
				var key := Time.get_date_string_from_unix_time(at)
				var point: Dictionary = daily.get(key, {"day":key, "opening_cents":closing, "cents":closing})
				closing = int(point.cents)
				points.append(point)
		if points.is_empty():
			points.append({"day":day,"cents":cash})
		set_history({"since": since, "points": points})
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
		refresh(_remote, _latest_cash, _state)


func set_history(data: Dictionary) -> void:
	_history = data.get("points", [])
	_since = str(data.since) if data.get("since") != null else ""
	_render()


func _render() -> void:
	_points = _history.slice(maxi(0, _history.size() - period))
	_period_label.text = "Variation"
	_period_label.tooltip_text = "Variation (%d j)" % period
	var available := not _points.is_empty() and not _retry.visible
	chart.visible = available
	_detail.get_parent().visible = available and _selected_day != ""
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
	_detail.get_parent().show()
	chart.chosen = index
	chart.queue_redraw()
	_show_detail(index)


func _show_detail(index: int) -> void:
	var point: Dictionary = _points[index]
	_detail.text = "%s UTC  ·  %s" % [FinanceChart.date_fr(point.day), Money.format_short(point.cents)]
