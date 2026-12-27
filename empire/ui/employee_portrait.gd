class_name EmployeePortrait
extends Control
## Portrait d'un employé : une case de la planche `empire/assets/employees_atlas.webp` (10 × 10 portraits, 128 px chacun),
## cadre à la couleur de la rareté et pastille de rareté en bas à droite. Le portrait est déduit du nom et de l'âge
## (EmployeeRules.portrait_index) : rien à stocker ni à synchroniser, il suit l'employé quand il change de joueur.

const ATLAS_PATH: String = "res://empire/assets/employees_atlas.webp"
const CELL: int = 128
const COLS: int = 10

static var _atlas: Texture2D = null

var portrait: int = 0
var rarity: String = ""
var frame_color: Color = UiTheme.GREY


## card : carte employé (main.gd `_employee_card`) ; px : côté du carré.
static func make(card: Dictionary, px: float = 72.0) -> EmployeePortrait:
	var p := EmployeePortrait.new()
	p.portrait = int(card.get("portrait", 0))
	p.rarity = str(card.get("rarity", ""))
	p.frame_color = card.get("rarity_color", UiTheme.GREY)
	p.custom_minimum_size = Vector2(px, px)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if card.has("person"):
		link(p, card)
	return p


## Superpose une cible clavier/tactile sans changer les dimensions de l’identité.
static func link(control: Control, card: Dictionary) -> Control:
	if not card.has("person"):
		return control
	var button := Button.new()
	button.flat = true
	button.accessibility_name = "Fiche de %s" % card.person.name
	button.tooltip_text = button.accessibility_name
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	control.add_child(button)
	button.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	button.pressed.connect(func() -> void: show_details(button, card))
	return control


static func show_details(origin: Control, card: Dictionary) -> void:
	var tree := origin.get_tree()
	if tree.root.has_node("EmployeeDetailLayer"):
		return
	var layer := CanvasLayer.new()
	layer.name = "EmployeeDetailLayer"
	layer.layer = 100
	tree.root.add_child(layer)
	var frame = load("res://empire/ui/employee_details.gd").new(card, origin.get_node("/root/DataRegistry").ruleset)
	layer.add_child(frame)
	frame.dismissed.connect(func() -> void:
		layer.queue_free()
		if is_instance_valid(origin) and origin.is_visible_in_tree():
			origin.grab_focus.call_deferred())


## En largeur réduite, le portrait et le nom précèdent les badges qui reviennent à la ligne.
static func heading(parent: Control, employee: Dictionary, prefix: String = "", action: Button = null) -> HFlowContainer:
	var content := parent
	if action != null:
		var row := HBoxContainer.new()
		parent.add_child(row)
		var identity := VBoxContainer.new()
		identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(identity)
		action.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(action)
		content = identity
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", UiTheme.sp(8))
	content.add_child(head)
	head.add_child(make(employee, UiTheme.sp(27)))
	var title := UiTheme.a_label(prefix + str(employee.name), UiTheme.sp(14), UiTheme.A_TEXT, true)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(link(title, employee))
	var badges := HFlowContainer.new()
	badges.add_theme_constant_override("h_separation", UiTheme.sp(5))
	content.add_child(badges)
	badges.add_child(UiTheme.chip(str(employee.spec_name), employee.spec_color, UiTheme.sp(11)))
	return badges


static func region(index: int) -> Rect2:
	var i: int = clampi(index, 0, COLS * COLS - 1)
	return Rect2(Vector2((i % COLS) * CELL, (i / COLS) * CELL), Vector2(CELL, CELL))


static func atlas_texture() -> Texture2D:
	if _atlas == null:
		_atlas = load(ATLAS_PATH) as Texture2D
	return _atlas


func _draw() -> void:
	var atlas := atlas_texture()
	var r := Rect2(Vector2.ZERO, size)
	draw_style_box(UiTheme.box(UiTheme.NAVY, 4, 0, frame_color, false), r)
	if atlas != null:
		draw_texture_rect_region(atlas, r.grow(-3), region(portrait))
	draw_style_box(_frame(), r)
	if rarity != "":
		var f: Font = get_theme_default_font()
		var d: float = maxf(size.x * 0.34, 20.0)
		var c: Vector2 = Vector2(size.x - d * 0.5, size.y - d * 0.5)
		draw_circle(c, d * 0.5, frame_color)
		var fs: int = int(d * 0.62)
		var ts: Vector2 = f.get_string_size(rarity, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(f, Vector2(c.x - ts.x * 0.5, c.y + f.get_ascent(fs) * 0.5 - 1.0), rarity, HORIZONTAL_ALIGNMENT_CENTER, -1, fs, UiTheme.NAVY_DARK)


func _frame() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_corner_radius_all(4)
	s.set_border_width_all(3)
	s.border_color = frame_color
	return s
