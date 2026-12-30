class_name FoundingDialog
extends NightDialog
## Écran de création de la société : un nom et le premier métier (famille d'activité).

signal founded(society_name: String, family: String)

const LONGEST := 24

var _family := "agriculture"
var _rs: Ruleset
var _company := "Ma société"
var _registered := false
var _name_edit: LineEdit
var _start_button: Button


func _init() -> void:
	super("Fonde ta société", "", 620.0, _fill)
	dismissed.connect(hide)


func setup(rs: Ruleset, registered_name: String = "") -> void:
	_rs = rs
	set_heading(_title, "Tu démarres avec %s ducats" % Money.amount(rs.starting_cash(), true))
	_registered = registered_name != ""
	if _registered:
		_company = registered_name


func _fill(_view: NightDialog) -> void:
	var small := UiNight.phone()
	body.add_child(NightKit.line("Nom de ta société", NightKit.px(14.0, 13.0) * k, UiNight.SOFT))
	_name_edit = NightKit.field(k, _company, "Nom de ta société")
	_name_edit.editable = not _registered
	_name_edit.max_length = LONGEST
	_name_edit.text_changed.connect(func(text: String) -> void:
		_company = text
		_refresh())
	body.add_child(_name_edit)
	body.add_child(NightKit.paragraph("Tu débutes dans l’agriculture. Les autres métiers s’ouvrent avec ton niveau.", NightKit.px(14.0, 13.0) * k))
	var grid := NightKit.grid(k, 3)
	body.add_child(grid)
	for fam: Dictionary in _rs.families:
		grid.add_child(_trade(str(fam.id), str(fam.name), small))
	_start_button = add_action("Fonder la société", "gold", func() -> void: founded.emit(_company.strip_edges(), _family))
	_refresh()


## Métier : son pictogramme, son nom et, s'il est encore fermé, le niveau qui l'ouvre.
func _trade(id: String, title: String, small: bool) -> Button:
	var open := _rs.family_unlocked(1, id)
	var on := id == _family
	var button := Button.new()
	button.disabled = not open
	button.custom_minimum_size.y = (62.0 if small else 92.0) * k
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.accessibility_name = title + (", choisi" if on else ("" if open else ", s’ouvre au niveau %d" % _rs.family_unlock_level(id)))
	NightKit._faces(button, k, 12.0, on)
	var column := NightKit.column()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.mouse_filter = MOUSE_FILTER_IGNORE
	button.add_child(column)
	var icon := UiIcon.make(UiIcon.family_kind(id), roundi((22.0 if small else 34.0) * k))
	icon.size_flags_horizontal = SIZE_SHRINK_CENTER
	icon.modulate.a = 1.0 if open else 0.55
	column.add_child(icon)
	var lines := [[title, NightKit.px(14.0, 13.0), UiNight.TEXT if open else UiNight.SOFT, UiNight.SEMI]]
	if not open:
		lines.append(["Niveau %d" % _rs.family_unlock_level(id), NightKit.px(13.0, 12.0), UiNight.GOLD, UiNight.POPPINS])
	for part: Array in lines:
		var words := NightKit.line(part[0], part[1] * k, part[2], part[3])
		words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(words)
	button.pressed.connect(func() -> void:
		_family = id
		rebuild())
	return button


func _refresh() -> void:
	_start_button.disabled = _company.strip_edges().length() < 2
	_start_button.text = "Fonder la société" if not _start_button.disabled else "Donne-lui un nom"
