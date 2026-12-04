class_name FinanceReport
extends VBoxContainer

var period := 5
var _history: Array = []
var _since := ""
var _points: Array = []
var _periods := HBoxContainer.new()
var _summary := Label.new()
var _detail := Label.new()
var chart := FinanceChart.new()
var _retry := Button.new()
var _cash := -1
var _day := ""
var _loading := false
var _latest_cash := -1
var _remote: RemoteAuthority
var _selected_day := ""

func _init() -> void:
	add_theme_constant_override("separation", UiTheme.sp(3))
	add_child(_periods)
	var group := ButtonGroup.new()
	for n: int in [5, 15, 30, 90]:
		var button := Button.new()
		button.text = "%d j" % n
		button.accessibility_name = "%d jours" % n
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = n == period
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UiTheme.management_tab(button)
		button.pressed.connect(func() -> void:
			period = n
			_selected_day = ""
			_render())
		_periods.add_child(button)
	for label in [_summary, _detail]:
		label.add_theme_font_size_override("font_size", UiTheme.fs(21, 12))
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_summary)
	add_child(chart)
	add_child(_detail)
	chart.selected.connect(func(i: int) -> void:
		_selected_day = str(_points[i].day)
		_render())
	_retry.text = "Réessayer"
	UiTheme.atlas_button(_retry, "secondary", UiTheme.tap(), UiTheme.fs(22, 12))
	_retry.hide()
	_retry.pressed.connect(func() -> void:
		_day = ""
		refresh(_remote, _cash))
	add_child(_retry)
	var midnight := Timer.new()
	midnight.wait_time = 1.0
	midnight.autostart = true
	midnight.timeout.connect(func() -> void:
		if is_visible_in_tree() and _latest_cash >= 0:
			refresh(_remote, _latest_cash))
	add_child(midnight)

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
		set_history({"since": day, "points": [{"day": day, "cents": cash, "opening_cents": cash}]})
		return
	_loading = true
	if _history.is_empty():
		_summary.text = "Chargement de la trésorerie…"
	var result := await remote.cash_history()
	_loading = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if result.has("error"):
		_summary.text = "Historique indisponible."
		chart.hide()
		_detail.text = ""
		_retry.show()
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
	chart.visible = not _points.is_empty() and not _retry.visible
	if _retry.visible:
		return
	if _points.is_empty():
		_summary.text = "Aucun solde disponible."
		_detail.text = ""
		return
	var last: Dictionary = _points.back()
	var first: Dictionary = _points.front()
	_summary.text = "Solde actuel %s  ·  %d jours" % [Money.format_short(last.cents), period]
	if _points.size() > 1:
		var change := int(last.cents) - int(first.opening_cents)
		_summary.text += "  ·  Variation %s%s" % ["+" if change > 0 else "", Money.format_short(change)]
	var index := _points.find_custom(func(p: Dictionary) -> bool: return p.day == _selected_day)
	if index < 0:
		index = _points.size() - 1
	chart.series(_points, index)
	var chosen: Dictionary = _points[index]
	_detail.text = "%s UTC · %s" % [FinanceChart.date_fr(chosen.day), Money.format_short(chosen.cents)]
	if _points.size() < period or str(first.day) == _since:
		_detail.text += "   ·   Historique disponible depuis le " + FinanceChart.date_fr(_since)
