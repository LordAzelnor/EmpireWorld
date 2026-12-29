class_name CompaniesPanel
extends Control
## Fenêtre « Parcelles », onglets Parcelles (ParcelsView) et Employés (EmployeesPanel), ou fenêtre « Finance », onglets Évolution
## (FinanceReport) et Transactions (FinanceJournal). Aucun état de jeu ici : main.gd fournit les données et reçoit les gestes.

signal closed()
signal parcel_asked(kind: String, args: Array)   # gestes de l'onglet Parcelles (voir ParcelsView)
signal tab_requested(tab: String)

const FINANCE_TABS := [["evolution", "Évolution"], ["transactions", "Transactions"]]

var finance: bool
var tab := ""
var window := NightWindow.new()
var parcels: ParcelsView
var staff: EmployeesPanel
var report: FinanceReport
var journal: FinanceJournal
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
	add_child(window)
	window.closed.connect(closed.emit)
	window.tab_picked.connect(func(id: String) -> void:
		if id != tab:
			tab_requested.emit(id))
	window.refit.connect(_redraw)
	if finance:
		report = FinanceReport.new(window)
		journal = FinanceJournal.new(window)
		add_child(report)
		add_child(journal)
	else:
		parcels = ParcelsView.new(window)
		add_child(parcels)
		parcels.asked.connect(parcel_asked.emit)
	select_tab("evolution" if finance else "companies")


func update_wallet(cash: int, _tokens: int) -> void:
	_cash = cash
	_show_wallet()


## Sur téléphone la barre du haut est cachée : le solde se lit là où l'on dépense.
func _show_wallet() -> void:
	window.set_wallet(Money.grouped(_cash / 100) if tab == "employees" else "")


func attach_employees(page: EmployeesPanel) -> void:
	staff = page
	add_child(page)
	page.activate(tab == "employees")


func select_tab(id: String) -> void:
	if tab == id:
		return
	_read_to[tab] = window._left_scroll.scroll_vertical
	tab = id
	window.clear()
	window.split(id == "employees")
	window.set_scrolling(id != "evolution")   # la courbe prend toute la hauteur
	window.scroll_to_top()
	_show_head()
	if finance:
		report.activate(id == "evolution")
		journal.activate(id == "transactions")
		return
	parcels.activate(id == "companies", _read_to.get(id, 0))
	if staff != null:
		staff.activate(id == "employees", _read_to.get(id, 0))
	_show_wallet()


func _show_head() -> void:
	if finance:
		window.setup("Finance", "", FINANCE_TABS, tab)
		return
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
	if finance:
		report.draw()
		journal.draw()
	elif tab == "companies" and not _info.is_empty():
		parcels.refresh(_info)
	elif staff != null:
		staff._show()


## Première parcelle d'une entreprise.
func focus_company(eid: int) -> void:
	for plot: Dictionary in _info.get("plots", []):
		if int(plot.enterprise) == eid:
			parcels.focus_plot(int(plot.id))
			return
