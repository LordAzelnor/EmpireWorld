class_name CompaniesPanel
extends Control
## Écran « Entreprises » : tes entreprises (bâtiments, état de production) et l'entrepôt de la
## société avec la vente des produits. Aucun état de jeu ici : il affiche le dictionnaire donné
## par main.gd (refresh) et émet des signaux.

const S := preload("res://empire/ui/management_style.gd")

signal closed()
signal warehouse_requested(parcel_id: int, slot: int)
signal locate_pressed(parcel_id: int)
signal tab_requested(tab: String)
signal attention_chosen(target: Dictionary)
var _only_pending := false

var finance: bool
var tab := ""
var location_slot := -1
const WindowStyle := preload("res://empire/ui/economy_window.gd")
const Journal := preload("res://empire/ui/finance_journal.gd")
var shell: WindowStyle
var journal: Journal
var report: FinanceReport
var _wallet: HBoxContainer
var _company_scroll: ScrollContainer
var _staff_scroll: ScrollContainer
var _box: VBoxContainer
var _token_label: Label
var _cash_label: Label
var _scroll: ScrollContainer
var _tabs: Dictionary = {}
var _info: Dictionary = {}
var _body: VBoxContainer


func _init(is_finance: bool = false) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	finance = is_finance
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not finance:
		_build_management()
		return
	_build_finance()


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
	_cash_label.text = Money.amount(cash)
	_token_label.text = Money.grouped(tokens)


func _build_management() -> void:
	_body = VBoxContainer.new()
	var dim := ModalBackdrop.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.dismissed.connect(closed.emit)
	add_child(dim)
	var frame := S.panel(ScreenModal.BODY, ScreenModal.GOLD_EDGE, 8, 1, 1)
	frame.clip_contents = true
	dim.panel = frame
	add_child(frame)
	var stack := S.col(0)
	frame.add_child(stack)
	var bar := S.panel(ScreenModal.BAR, Color.TRANSPARENT, 6, 12, 3)
	stack.add_child(bar)
	var top := S.row(10)
	bar.add_child(top)
	var identity := S.row(7)
	S.expand(identity)
	top.add_child(identity)
	identity.add_child(UiIcon.make(UiIcon.Kind.PIN, 18 * S.D))
	var serif := FontVariation.new()
	serif.base_font = ScreenModal.PLAYFAIR
	serif.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 650}
	identity.add_child(S.label("Parcelles", 20 if UiTheme.narrow_layout() else UiTheme.PC.title, ScreenModal.TEXT, serif))
	var tabs := S.panel(ScreenModal.CARD, ScreenModal.LINE, 6, 3, 3)
	tabs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(tabs)
	var switches := S.row(4)
	tabs.add_child(switches)
	var group := ButtonGroup.new()
	for key: String in ["companies", "employees"]:
		var b := S.button("Parcelles" if key == "companies" else "Employés", tab_requested.emit.bind(key), "tab")
		b.toggle_mode = true
		b.button_group = group
		_tabs[key] = b
		switches.add_child(b)
	var spacer := Control.new()
	S.expand(spacer)
	top.add_child(spacer)
	_wallet = S.row(5)
	top.add_child(_wallet)
	_wallet.add_child(S.picture(ScreenModal.DUCAT, 20))
	_cash_label = S.label("", 14, ScreenModal.GOLD, ScreenModal.POPPINS_SEMI)
	_wallet.add_child(_cash_label)
	_wallet.add_child(S.picture(ScreenModal.TOKEN, 16))
	_token_label = S.label("", 12, ScreenModal.GOLD, ScreenModal.POPPINS_SEMI)
	_wallet.add_child(_token_label)
	var close := S.button("×", closed.emit)
	close.add_theme_font_size_override("font_size", 20 * S.D)
	close.accessibility_name = "Fermer"
	S.header_target(close)
	close.set_meta("tut", "panel_close")
	top.add_child(close)
	_company_scroll = _management_scroll(stack, _body)
	_scroll = _company_scroll
	_box = S.col(8)
	_body.add_child(_box)
	var layout := S.layout.bind(self, frame, Vector2(1060, 580))
	resized.connect(layout)
	# Le canevas peut conserver la même taille si le ratio reste identique.
	tree_entered.connect(func() -> void:
		if not get_window().size_changed.is_connected(layout):
			get_window().size_changed.connect(layout, CONNECT_DEFERRED))
	tree_exiting.connect(func() -> void:
		if get_window().size_changed.is_connected(layout):
			get_window().size_changed.disconnect(layout))
	frame.minimum_size_changed.connect(layout, CONNECT_DEFERRED)
	layout.call()
	select_tab("companies")

func _management_scroll(stack: Node, content: Control) -> ScrollContainer:
	var sc := S.scroll()
	stack.add_child(sc)
	var pad := S.panel(ScreenModal.INK, Color.TRANSPARENT, 6, 12, 10)
	S.expand(pad)
	sc.add_child(pad)
	pad.add_child(content)
	return sc


func attach_employees(page: EmployeesPanel) -> void:
	_staff_scroll = _management_scroll(_company_scroll.get_parent(), page)
	_staff_scroll.visible = tab == "employees"

func select_tab(id: String) -> void:
	if not _tabs.has(id) or tab == id:
		return
	if not finance:
		tab = id
		for key: String in _tabs:
			S.skin(_tabs[key], "selected_tab" if key == id else "tab")
			S.header_target(_tabs[key])
			(_tabs[key] as Button).set_pressed_no_signal(key == id)
		_wallet.visible = id == "companies" and not UiTheme.narrow_layout()
		_company_scroll.visible = id == "companies"
		if _staff_scroll != null:
			_staff_scroll.visible = id == "employees"
		_scroll = _company_scroll if id == "companies" else _staff_scroll
		return
	tab = id
	shell.select_tab(id)
	_finance_metrics()
	journal.visible = id == "transactions"
	report.visible = id == "evolution"


## Rafraîchit la liste des parcelles en gardant la position et le contrôle actif.
func refresh(info: Dictionary) -> void:
	if finance:
		return
	_cash_label.text = str(info.get("cash_amount", info.get("cash_text", "")))
	if info.has("tokens"):
		_token_label.text = Money.grouped(int(info.tokens))
	var model := {"enterprises": info.get("enterprises", []), "pending": info.get("pending", {}), "filtered": _only_pending}
	if _info == model:
		return
	_info = model.duplicate(true)
	var keep_scroll := _company_scroll.scroll_vertical
	var focus_path := NodePath()
	var focus := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus != null and _box.is_ancestor_of(focus):
		focus_path = _box.get_path_to(focus)
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	var filter := S.button("Toutes les parcelles" if _only_pending else "À traiter (%d)" % model.pending.size(), _toggle_pending)
	filter.name = "AttentionFilter"
	S.header_target(filter)
	_box.add_child(filter)
	UiTheme.idle_dot(filter, "À traiter" if not model.pending.is_empty() else "", S.D)
	if _only_pending:
		if model.pending.is_empty():
			_box.add_child(S.label("Aucune ligne à traiter", 13, ScreenModal.SOFT))
		for pid in model.pending:
			for target: Dictionary in model.pending[pid]:
				var button := S.button("%s · n° %d\n%s" % [target.place,pid,target.caption], attention_chosen.emit.bind(target))
				button.custom_minimum_size.y = 48 * S.D
				button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				button.set_meta("idle_line",target)
				_box.add_child(button)
		_company_scroll.set_deferred("scroll_vertical",keep_scroll)
		return
	if model.enterprises.is_empty():
		_box.add_child(S.label("Aucune entreprise.", 12, ScreenModal.SOFT))
	for e in model.enterprises:
		_box.add_child(_enterprise_card(e))
	_company_scroll.set_deferred("scroll_vertical", keep_scroll)
	if not focus_path.is_empty():
		var target := _box.get_node_or_null(focus_path) as Control
		if target != null:
			target.grab_focus.call_deferred()


func _toggle_pending() -> void:
	_only_pending = not _only_pending
	_company_scroll.scroll_vertical = 0
	refresh(_info.merged({"cash_amount":_cash_label.text}))
	_box.get_node("AttentionFilter").grab_focus.call_deferred()


func focus_company(eid: int) -> void:
	await get_tree().process_frame
	if not is_inside_tree() or tab != "companies":
		return
	var card := _box.get_node_or_null("Company%d" % eid)
	if card:
		_scroll.ensure_control_visible(card.find_child("CompanyHeading", true, false))

func _enterprise_card(e: Dictionary) -> Control:
	var card := S.panel(ScreenModal.BODY, Color.TRANSPARENT, 6, 0, 0)
	card.name = "Company%d" % int(e.id)
	var v := S.col(5)
	card.add_child(v)
	var header := S.panel(ScreenModal.BODY, Color.TRANSPARENT, 4, 10, 5)
	header.name = "CompanyHeading"
	v.add_child(header)
	var head := S.row(7)
	header.add_child(head)
	var titles := S.flow(6)
	S.expand(titles)
	head.add_child(titles)
	titles.add_child(S.name_label(e.name, 335))
	titles.add_child(S.badge(str(e.get("family_name", e.family_id))))
	head.add_child(S.label("%d parcelle%s" % [e.parcel_count, "s" if e.parcel_count > 1 else ""], 12, ScreenModal.SOFT))
	for plot: Dictionary in e.get("plots", []):
		v.add_child(_plot_row(plot))
	if e.get("plots", []).is_empty():
		v.add_child(S.label("Aucune parcelle.", 12, ScreenModal.SOFT))
	return card


func _plot_row(plot: Dictionary) -> Control:
	var pid := int(plot.id)
	var frame := S.panel(ScreenModal.CARD, ScreenModal.LINE, 5, 6, 4)
	frame.name = "Plot%d" % pid
	var row := S.row(5)
	frame.add_child(row)
	var title := S.button(str(plot.name).get_slice(" · ", 0), _locate.bind(pid, -1))
	title.name = "Terrain"
	_plot_button(title, "N° %d · Niv. %d" % [pid, plot.level], "%s · %s" % [plot.name, plot.region])
	row.add_child(title)
	var activities := S.row(4)
	S.expand(activities)
	activities.size_flags_stretch_ratio = 3.2
	row.add_child(activities)
	if plot.units.is_empty():
		activities.add_child(S.label("Aucun bâtiment d’activité", 11, ScreenModal.SOFT, ScreenModal.POPPINS, true))
	for slot in GameState.ACTIVITY_SLOTS:
		if not plot.units.has(slot):
			if not plot.units.is_empty():
				var space := Control.new()
				space.mouse_filter = Control.MOUSE_FILTER_IGNORE
				S.expand(space)
				activities.add_child(space)
			continue
		var bd: Dictionary = plot.units[slot]
		var unit := S.button(str(bd.name), _locate.bind(pid, slot))
		unit.name = "Activity%d" % slot
		if UiTheme.window_size().x > 740:
			unit.icon = _building_portrait(bd)
			unit.expand_icon = true
			unit.add_theme_constant_override("icon_max_width", 26 * S.D)
		_plot_button(unit, "Niv. %d · %s" % [bd.level, bd.status], str(bd.name))
		activities.add_child(unit)
		UiTheme.idle_dot(unit, str(bd.get("idle", "")), S.D)
	var slot := int(plot.warehouse_slot)
	var stock := S.button("Entrepôt", warehouse_requested.emit.bind(pid, slot))
	stock.name = "Warehouse"
	stock.icon = UiIcon.atlas_texture(UiIcon.Kind.FACTORY)
	stock.expand_icon = true
	stock.add_theme_constant_override("icon_max_width", 16 * S.D)
	stock.disabled = slot < 0
	_plot_button(stock, "Absent" if slot < 0 else "Niv. %d" % plot.warehouse_level, "Entrepôt local")
	stock.size_flags_horizontal = SIZE_SHRINK_END
	stock.text = "" if UiTheme.window_size().x <= 740 else "Entrepôt"
	stock.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if stock.text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
	stock.custom_minimum_size.x = (44 if stock.text.is_empty() else 92) * S.D
	row.add_child(stock)
	return frame


func _plot_button(button: Button, detail: String, description: String) -> void:
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.tooltip_text = "%s · %s" % [description, detail]
	button.accessibility_name = button.tooltip_text
	button.text += "\n" + detail
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.add_theme_font_size_override("font_size", 12 * S.D)
	button.custom_minimum_size = Vector2(0, 44 * S.D)
	S.expand(button)


func _locate(pid: int, slot: int) -> void:
	location_slot = slot
	locate_pressed.emit(pid)


func _building_portrait(bd: Dictionary) -> Texture2D:
	var path := ParcelScene.ROOT + "buildings/%s.webp" % bd.get("type", "")
	if not ResourceLoader.exists(path):
		return UiIcon.atlas_texture(UiIcon.Kind.FACTORY)
	var portrait := AtlasTexture.new()
	portrait.atlas = load(path)
	portrait.region = ParcelScene.level_frame(int(bd.level))
	return portrait

## Entrepôt propre à l'entreprise : ses produits et sa capacité par produit.
