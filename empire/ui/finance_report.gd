class_name FinanceReport
extends Node
## Onglet « Évolution » : solde, variation, point haut, prochaine paie et courbe des clôtures sur 5 à 90 jours.

const PERIOD_DAYS := [5, 15, 30, 90]

var period := 5
var active := false
var chart: FinanceChart
var _w: NightWindow
var _history: Array = []
var _since := ""
var _points: Array = []

var _periods: HBoxContainer
var _top: HBoxContainer
var _closing := 0
var _change := 0
var _pay_time := ""
var _balance: Label
var _variation: Label
var _peak: Label
var _period_label: Label
var _pay_label: Label
var _pay: Label
var _payroll: Label
var _status: Label
var _retry: Button
var _detail := ""                 # jour et montant choisis, écrits dans la bulle
var _failed := false
var _cash := 0
var _day := ""
var _loading := false
var _latest_cash := 0
var _state: GameState
var _sequence := -1
var _remote: RemoteAuthority
var _selected_day := ""


func _init(window: NightWindow) -> void:
	_w = window


func _ready() -> void:
	var midnight := Timer.new()
	midnight.wait_time = 1.0
	midnight.autostart = true
	midnight.timeout.connect(func() -> void:
		if active and _w.is_visible_in_tree() and not _day.is_empty():
			refresh(_remote, _latest_cash, _state))
	add_child(midnight)


func activate(on: bool) -> void:
	active = on
	if on:
		draw()


## Montant d'une tuile : au centime, puis abrégé quand il ne tiendrait plus.
static func money(cents: int, signed := false) -> String:
	var text := Money.amount(cents) if absi(cents) < 100000000000 else UiNight.short_number(cents / 100)
	return ("+" if signed and cents > 0 else "") + text.replace("-", "−")


func draw() -> void:
	if not active:
		return
	var k := _w.k
	NightWindow.clear_box(_w.left)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", roundi(NightKit.px(38.0, 18.0) * k))
	NightKit.tools(_w.left, top, k)
	_top = top
	(top.get_parent() if _w.small else top).resized.connect(_fit)
	_balance = _tile(top, "Solde", true, true)[1]
	var change := _tile(top, "", false, false)
	_period_label = change[0]
	_variation = change[1]
	_peak = _tile(top, "Point haut", false, true)[1]
	var pay := _tile(top, "Prochaine paie", false, true)
	_pay_label = pay[0]
	_pay = pay[1]
	_pay.name = "NextPayroll"
	var stretch := Control.new()
	stretch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stretch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(stretch)
	_periods = NightKit.pill_row(k, PERIOD_DAYS.map(func(n: int) -> Array: return [str(n), ("%d j" if _w.small else "%d jours") % n]), str(period), func(id: String) -> void: _choose_period(int(id)))
	for button: Button in _periods.get_children():
		button.accessibility_name = "%d jours%s" % [PERIOD_DAYS[button.get_index()], ", choisi" if PERIOD_DAYS[button.get_index()] == period else ""]
	top.add_child(_periods)
	_w.left.add_child(NightKit.gap(NightKit.px(14.0, 4.0) * k))
	chart = FinanceChart.new(k)
	chart.selected.connect(_select_point)
	_w.left.add_child(chart)
	_w.left.add_child(NightKit.gap(NightKit.px(12.0, 2.0) * k))
	_retry = UiNight.button("Réessayer", "gold", k, _retry_history)
	_retry.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_status = NightKit.paragraph("", NightKit.px(14.0, 12.0) * k)
	_payroll = NightKit.paragraph("", NightKit.px(14.0, 12.0) * k)
	_w.left.add_child(_status)
	_w.left.add_child(_retry)
	_w.left.add_child(_payroll)
	_render()
	_show_payroll()


## [libellé, valeur]
func _tile(row: HBoxContainer, caption: String, large: bool, coin: bool) -> Array:
	var k := _w.k
	var box := NightKit.column()
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_child(box)
	var title := UiNight.label(caption, NightKit.px(14.0, 12.0) * k, UiNight.SOFT)
	box.add_child(title)
	var size_px := NightKit.px(30.0, 21.0) if large else NightKit.px(19.0, 15.0)
	var pair := NightKit.coin_label("–", size_px * k, UiNight.TEXT, k)
	pair.custom_minimum_size.y = NightKit.px(42.0, 28.0) * k
	pair.get_child(0).visible = coin
	box.add_child(pair)
	return [title, pair.get_node("Text")]


func _choose_period(n: int) -> void:
	period = n
	_selected_day = ""
	draw()
	_periods.get_child(PERIOD_DAYS.find(n)).grab_focus.call_deferred(true)


func _retry_history() -> void:
	_day = ""
	refresh(_remote, _latest_cash, _state)


func _show_payroll() -> void:
	if not active:
		return
	var known := _state != null and _state.has_society()
	_pay_label.get_parent().visible = known
	_payroll.visible = known
	if not known:
		return
	var roll := EmployeeRules.payroll(get_node("/root/DataRegistry").ruleset as Ruleset, _state)
	var minutes := (24 - _state.tick % 24) * 60 - _state.phase_ms / 60000
	if _remote:
		minutes = (23 - _remote.current_tick() % 24) * 60 + ceili(_remote.seconds_to_next_tick() / 60.0)
	_pay_time = "%d h %02d" % [minutes / 60, minutes % 60]
	_pay_label.text = ("Paie dans " if _w.small else "Prochaine paie, dans ") + _pay_time
	_pay.text = money(-roll.total)
	var late: bool = roll.balance < 0
	_payroll.text = "Après la paie, il te manquera %s ducats : ton équipe s’arrête tant que les salaires ne sont pas payés. Remets de l’argent sur le compte avant la prochaine paie." % money(-roll.balance) if late else "Après la prochaine paie, estimée d’après ton équipe d’aujourd’hui, il te restera %s ducats." % money(roll.balance)
	_payroll.add_theme_color_override("font_color", UiNight.ALERT if late else UiNight.SOFT)


func refresh(remote: RemoteAuthority, cash: int, state: GameState = null) -> void:
	_remote = remote
	_state = state
	_latest_cash = cash
	_show_payroll()
	var now := remote.server_time_seconds() if remote else Time.get_unix_time_from_system()
	var day := Time.get_date_string_from_unix_time(int(now))
	var sequence := int(state.society.get("cash_sequence", 0)) if state else 0
	if _loading or (day == _day and cash == _cash and sequence == _sequence):
		return
	_sequence = sequence
	_day = day
	_cash = cash
	_failed = false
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
		_failed = true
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
	if not active:
		return
	_period_label.text = "Sur %d jours" % period
	var available := not _points.is_empty() and not _failed
	chart.visible = available
	_retry.visible = _failed
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if available else HORIZONTAL_ALIGNMENT_CENTER
	_status.size_flags_vertical = Control.SIZE_SHRINK_BEGIN if available else Control.SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_TOP if available else VERTICAL_ALIGNMENT_CENTER
	if not available:
		for value: Label in [_balance, _variation, _peak]:
			value.text = "–"
		_status.text = "Historique indisponible." if _failed else ("Chargement de la trésorerie…" if _loading else "Aucun solde disponible.")
		_status.show()
		return
	var first: Dictionary = _points.front()
	var closing := int(_points.back().cents)
	var index := _points.find_custom(func(p: Dictionary) -> bool: return p.day == _selected_day)
	chart.series(_points, index if index >= 0 else _points.size() - 1)
	_change = 0
	_variation.text = "–"
	if first.get("opening_cents") != null:
		var change := closing - int(first.opening_cents)
		_change = change
		_variation.text = money(change, true)
		_variation.add_theme_color_override("font_color", UiNight.MAKE if change > 0 else (UiNight.ALERT if change < 0 else UiNight.TEXT))
	_closing = closing
	_fit()
	_show_detail(chart.chosen)
	_status.visible = not _since.is_empty() and (_points.size() < period or str(first.day) == _since)
	if _status.visible:
		_status.text = "Historique disponible depuis le " + FinanceChart.date_fr(_since)


func _select_point(index: int) -> void:
	_selected_day = str(_points[index].day)
	chart.chosen = index
	_show_detail(index)


## Les soldes restent au centime tant qu'ils tiennent sur la rangée ; sinon le point haut, la variation, le mot « prochaine » puis le solde s'abrègent.
func _fit() -> void:
	if not is_instance_valid(_top) or _points.is_empty():
		return
	_balance.text = money(_closing)
	_peak.text = money(chart.high)
	if _change != 0:
		_variation.text = money(_change, true)
	if not _pay_time.is_empty():
		_pay_label.text = ("Paie dans " if _w.small else "Prochaine paie, dans ") + _pay_time
	var room: float = _top.get_parent().size.x if _w.small else _w.area().size.x - (_w._panel.size.x - _top.size.x)   # sur PC : sans les bords ni les marges de la fenêtre
	for part: Array in [[_peak, chart.high], [_variation, _change], [_balance, _closing]]:
		if _top.get_combined_minimum_size().x <= room or room <= 0.0:
			return
		if part[0] == _balance and not _pay_time.is_empty():
			_pay_label.text = "Paie dans " + _pay_time
			if _top.get_combined_minimum_size().x <= room:
				return
		if absi(part[1]) >= 100000000:
			(part[0] as Label).text = ("+" if part[0] == _variation and part[1] > 0 else "") + UiNight.short_number(int(part[1]) / 100).replace("-", "−")


func _show_detail(index: int) -> void:
	var point: Dictionary = _points[index]
	_detail = "%s UTC, %s ducats" % [FinanceChart.date_fr(point.day), money(point.cents)]
	chart.bubble = _detail if not _selected_day.is_empty() else ""
	chart.accessibility_name = "Courbe de trésorerie, flèches pour parcourir les dates. " + _detail
	chart.queue_redraw()
