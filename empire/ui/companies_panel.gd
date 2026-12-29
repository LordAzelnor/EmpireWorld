class_name CompaniesPanel
extends Control
## Fenêtre « Parcelles » : onglets Parcelles (ParcelsView) et Employés (EmployeesPanel) dans la même grande fenêtre. Avec `is_finance`,
## l'écran Finance. Aucun état de jeu ici : main.gd fournit les données et reçoit les gestes.

const S := preload("res://empire/ui/management_style.gd")

signal closed()
signal parcel_asked(kind: String, args: Array)   # gestes de l'onglet Parcelles (voir ParcelsView)
signal tab_requested(tab: String)

var finance: bool
var tab := ""
const WindowStyle := preload("res://empire/ui/economy_window.gd")
const Journal := preload("res://empire/ui/finance_journal.gd")
var shell: WindowStyle
var journal: Journal
var report: FinanceReport
var window: NightWindow
var parcels: ParcelsView
var staff: EmployeesPanel
var _token_label: Label
var _cash_label: Label
var _tabs: Dictionary = {}
var _info := {}
var _read_to := {}                # onglet → position de lecture
var _cash := 0
var _box: VBoxContainer:
	get: return window.left
var _scroll: ScrollContainer:
	get: return window._left_scroll


func _init(is_finance: bool = false) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	finance = is_finance
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if finance:
		_build_finance()
		return
	window = NightWindow.new()
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(func(id: String) -> void:
		if id != tab:
			tab_requested.emit(id))
	window.refit.connect(_redraw)
	parcels = ParcelsView.new(window)
	add_child(parcels)
	parcels.asked.connect(parcel_asked.emit)
	select_tab("companies")


func _build_finance() -> void:
	shell = preload("res://empire/ui/economy_window.gd").new()
	add_child(shell)
	shell.setup("Finance", "chart", {"evolution":"Évolution", "transactions":"Transactions"})
	shell.closed.connect(closed.emit)
	shell.tab_requested.connect(tab_requested.emit)
	_tabs = shell.tabs
	_cash_label = shell._cash_label
	_token_label = shell._tokens_label
	report = FinanceReport.new()
	report.size_flags_vertical = SIZE_EXPAND_FILL
	shell.body.add_child(report)
	journal = preload("res://empire/ui/finance_journal.gd").new()
	shell.body.add_child(journal)
	journal.setup(shell)
	shell.metrics_changed.connect(_finance_metrics)
	select_tab("evolution")


func _finance_metrics() -> void:
	var fs := shell.font_px
	var factor := .9 if shell.tiny else 1.0
	for key: String in _tabs:
		var b: Button = _tabs[key]
		var width := fs * ((6.4 if key == "evolution" else 8.5) if shell.phone else (7.4 if key == "evolution" else 9.5))
		b.custom_minimum_size.x = width * factor * S.D
	shell._body_margin.add_theme_constant_override("margin_bottom", (4 if shell.phone else shell.gap) * S.D)


func update_wallet(cash: int, tokens: int) -> void:
	_cash = cash
	if finance:
		_cash_label.text = Money.amount(cash)
		_token_label.text = Money.grouped(tokens)
	else:
		_show_wallet()


## Sur téléphone la barre du haut est cachée : le solde se lit là où l'on dépense.
func _show_wallet() -> void:
	window.set_wallet(Money.grouped(_cash / 100) if tab == "employees" else "")


func attach_employees(page: EmployeesPanel) -> void:
	staff = page
	add_child(page)
	page.activate(tab == "employees")


func select_tab(id: String) -> void:
	if tab == id or finance and not _tabs.has(id):
		return
	if not finance:
		_read_to[tab] = window._left_scroll.scroll_vertical
		tab = id
		window.clear()
		window.split(id == "employees")
		window.scroll_to_top()
		parcels.activate(id == "companies", _read_to.get(id, 0))
		if staff != null:
			staff.activate(id == "employees", _read_to.get(id, 0))
		_show_head()
		_show_wallet()
		return
	tab = id
	shell.select_tab(id)
	_finance_metrics()
	journal.visible = id == "transactions"
	report.visible = id == "evolution"


func _show_head() -> void:
	var plots: Array = _info.get("plots", [])
	var continents := {}
	for plot: Dictionary in plots:
		continents[plot.continent] = true
	window.setup("Parcelles", "" if plots.is_empty() else "%s sur %s" % [ActivityFeed.unit(plots.size(), "parcelle", "parcelles"), ActivityFeed.unit(continents.size(), "continent", "continents")],
		[["companies", "Parcelles"], ["employees", "Employés"]], tab)


## Parcelles, en gardant la position et le contrôle actif.
func refresh(info: Dictionary) -> void:
	if finance:
		return
	_info = info
	_show_head()
	parcels.refresh(info)


func _redraw() -> void:
	if tab == "companies" and not _info.is_empty():
		parcels.refresh(_info)
	elif staff != null:
		staff._show()


## Première parcelle d'une entreprise.
func focus_company(eid: int) -> void:
	for plot: Dictionary in _info.get("plots", []):
		if int(plot.enterprise) == eid:
			parcels.focus_plot(int(plot.id))
			return
