class_name SearchModal
extends NightDialog
## Fenêtre « tous les résultats » d'une famille de recherche. Elle liste TOUS les résultats du texte saisi (jamais
## réduite à un seul aperçu), paginée par PAGE_SIZE ; chaque ligne mène à sa destination.
## Aucun état de jeu ici : main.gd fournit les lignes et exécute la destination (go_pressed).

signal go_pressed(group: String, data: Dictionary)
signal closed()

const PAGE_SIZE: int = 25

var group_id: String = ""
var group_title: String = ""
var action_label: String = ""
var query: String = ""
var items: Array = []
var page: int = 0

var _note: String = ""
var _list: NightKit.Rows
var _prev_focus: Control = null


func _init() -> void:
	super("", "", 720.0, _fill)
	name = "SearchModal"
	dismissed.connect(close_modal)


## Ouvre la fenêtre pour une famille. `p_items` = TOUS les résultats.
func open_group(p_group: String, p_title: String, p_action: String, p_query: String, p_items: Array) -> void:
	group_id = p_group
	group_title = p_title
	action_label = p_action
	query = p_query
	items = p_items
	page = 0
	_prev_focus = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	_render()


## Actualise la liste (nouveaux résultats pour le même texte) en gardant la page ; `note` explique le changement.
func update_items(p_items: Array, note: String = "") -> void:
	items = p_items
	_note = note
	page = mini(page, page_count() - 1)
	_render()


func page_count() -> int:
	return maxi(int(ceil(float(items.size()) / float(PAGE_SIZE))), 1)


func _render() -> void:
	set_heading(group_title, "%d résultat%s pour « %s »" % [items.size(), "s" if items.size() > 1 else "", query])
	rebuild()
	var first := _list.get_child(0) as NightKit.Row if _list.get_child_count() > 0 else null
	if first != null and is_inside_tree():
		first.button.grab_focus.call_deferred(true)


func _fill(_dialog: NightDialog) -> void:
	if not _note.is_empty():
		var why := NightKit.paragraph(_note, NightKit.px(15.0, 13.0) * k, UiNight.GOLD_LIGHT)
		why.name = "Note"
		body.add_child(why)
	_list = NightKit.Rows.new(k)
	_list.name = "List"
	body.add_child(_list)
	if items.is_empty():
		body.add_child(NightKit.empty(k, "search", "Plus rien ici", "Plus aucun résultat pour cette recherche."))
		return
	var start: int = page * PAGE_SIZE
	var end := mini(start + PAGE_SIZE, items.size())
	for i in range(start, end):
		_list.add_child(_row(items[i], i))
	if page_count() > 1:
		var before := add_action("Précédent", "neutral", func() -> void: _goto_page(page - 1))
		before.name = "Prev"
		before.disabled = page <= 0
		var info := UiNight.label("%d à %d sur %d" % [start + 1, end, items.size()], NightKit.px(15.0, 13.0) * k, UiNight.SOFT)
		info.name = "Pages"
		info.size_flags_horizontal = SIZE_EXPAND_FILL
		info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		foot.add_child(info)
		var after := add_action("Suivant", "neutral", func() -> void: _goto_page(page + 1))
		after.name = "Next"
		after.disabled = page >= page_count() - 1


func _goto_page(p: int) -> void:
	page = clampi(p, 0, page_count() - 1)
	_render()
	_scroll.scroll_vertical = 0


## Image d'un résultat : la marchandise si elle est connue, sinon le pictogramme de sa famille.
static func medal(group: String, it: Dictionary, k: float) -> Control:
	var side := NightKit.px(44.0, 38.0) * k
	if it.has("product_id"):
		var made := NightMedallion.make(side, 0.0, k)
		made.show_product(ParcelArtCatalog.texture(str(it.product_id)))
		return made
	return NightKit.disc(k, {"parcels": "pin", "players": "people", "lines": "leaf"}.get(group, "stocks"), side, UiNight.GOLD_LIGHT)


func _row(it: Dictionary, index: int) -> NightKit.Row:
	var row := NightKit.Row.new(k, medal(group_id, it, k), str(it.title), str(it.sub))
	row.name = "Row%d" % index
	row.button.name = "Go"
	for words: Label in [row.title, row.sub]:
		words.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.show_value(action_label, "", UiNight.GOLD_LIGHT)
	row.value.add_theme_font_size_override("font_size", roundi(NightKit.px(15.0, 13.0) * k))
	row.pressed.connect(func() -> void: go_pressed.emit(group_id, it.duplicate()))
	return row


func close_modal() -> void:
	var prev: Control = _prev_focus
	closed.emit()
	if prev != null and is_instance_valid(prev) and prev.is_inside_tree() and prev.focus_mode != Control.FOCUS_NONE and not (prev is LineEdit):
		prev.call_deferred("grab_focus")
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_modal()
