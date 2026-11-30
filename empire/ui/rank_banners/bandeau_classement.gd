extends Button
## Bouton natif. La scène de classement reste propriétaire de la navigation.

const FONDS = [
    preload("decors/01-titan.svg"), preload("decors/02-emeraude.svg"),
    preload("decors/03-diamant.svg"), preload("decors/04-09-argent.svg"),
    preload("decors/10-20-bronze.svg"),
]
const TITRES = ["TITAN", "ÉMERAUDE", "DIAMANT", "ARGENT", "BRONZE"]
const ACCENTS = [Color("#f4bc51"), Color("#66dfae"), Color("#86d9ff"), Color("#b5c9d4"), Color("#dda079")]
const LUEURS = [Color("#fff1bd"), Color("#d5ffe8"), Color("#e6f8ff"), Color("#f2f7fa"), Color("#fff0d7")]
const EFFET = preload("rang_fx.gdshader")
const MASQUE = preload("avatar_rond.gdshader")
var _fields: Array[Dictionary] = []
var _face: TextureRect
var _font := SystemFont.new()
var _panel: TextureRect
var _ready_for_layout := false

static func tier_for(rank: int) -> int:
    if rank < 1 or rank > 20:
        return -1
    if rank <= 3:
        return rank - 1
    return 3 if rank <= 9 else 4

## Appeler une fois sur un bouton neuf, avec l'identifiant traité par le signal pressed du parent.
func setup(rank: int, pseudo: String, level_text: String, points_text: String, avatar: Texture2D = null, reduced_motion: bool = false, initials: String = "") -> void:
    var tier := tier_for(rank)
    assert(tier >= 0 and not _ready_for_layout)
    focus_mode = Control.FOCUS_ALL
    mouse_filter = Control.MOUSE_FILTER_PASS
    mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    size_flags_horizontal = Control.SIZE_EXPAND_FILL
    custom_minimum_size = Vector2(0, 72)
    for state in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
        add_theme_stylebox_override(state, StyleBoxEmpty.new())
    tooltip_text = "Voir le profil de " + pseudo
    accessibility_name = "%s · Rang %d · Niveau %s · %s points · Voir le profil" % [pseudo, rank, level_text, points_text]
    _font.font_names = PackedStringArray(["DejaVu Sans", "Arial", "Noto Sans"])
    _font.font_weight = 700
    _panel = TextureRect.new()
    _panel.texture = FONDS[tier]
    _panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
    _panel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _panel.stretch_mode = TextureRect.STRETCH_SCALE
    var mat := ShaderMaterial.new()
    mat.shader = EFFET
    mat.set_shader_parameter("organic", tier < 3)
    mat.set_shader_parameter("phase", float(rank) * 0.43)
    mat.set_shader_parameter("accent", LUEURS[tier])
    mat.set_shader_parameter("reduced_motion", reduced_motion)
    _panel.material = mat
    add_child(_panel)
    _panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var tone: Color = ACCENTS[tier]
    _add_label(str(rank), Rect2(33, 43 if rank == 1 else 39, 52, 40), 20 if rank < 10 else 16, LUEURS[tier], HORIZONTAL_ALIGNMENT_CENTER)
    if avatar:
        _face = TextureRect.new()
        _face.mouse_filter = Control.MOUSE_FILTER_IGNORE
        _face.texture = avatar
        _face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
        _face.stretch_mode = TextureRect.STRETCH_SCALE
        var photo_mat := ShaderMaterial.new()
        photo_mat.shader = MASQUE
        _face.material = photo_mat
        add_child(_face)
    else:
        _add_label(initials if initials != "" else pseudo.strip_edges().left(1).to_upper(), Rect2(119, 25, 70, 66), 34, Color("#171d20"), HORIZONTAL_ALIGNMENT_CENTER)
    _add_label(TITRES[tier], Rect2(238, 23, 250, 26), 13, tone)
    _add_label(pseudo, Rect2(208, 46, 391, 45), 32, Color("#faf8f2"))
    _add_label("NIVEAU", Rect2(638, 23, 108, 26), 12, tone)
    _add_label(level_text, Rect2(638, 46, 96, 45), 27, Color("#f4f4ec"))
    _add_label("POINTS", Rect2(753, 23, 117, 26), 12, tone, HORIZONTAL_ALIGNMENT_RIGHT)
    _add_label(points_text, Rect2(735, 46, 135, 45), 29, Color("#faf8f3"), HORIZONTAL_ALIGNMENT_RIGHT)
    _ready_for_layout = true
    resized.connect(_layout)
    mouse_entered.connect(_highlight)
    mouse_exited.connect(_highlight)
    focus_entered.connect(_highlight)
    focus_exited.connect(_highlight)
    _layout()

func _add_label(value: String, frame: Rect2, px: int, tint: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
    var label := Label.new()
    label.text = value
    label.clip_text = true
    label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    label.horizontal_alignment = align
    label.mouse_filter = Control.MOUSE_FILTER_IGNORE
    label.add_theme_font_override("font", _font)
    label.add_theme_color_override("font_color", tint)
    add_child(label)
    _fields.append({"label": label, "rect": frame, "px": px})

func _layout() -> void:
    if not _ready_for_layout or size.x <= 0 or size.y <= 0:
        return
    var desired_height := maxf(size.x * 116.0 / 960.0, UiTheme.tap())
    if absf(custom_minimum_size.y - desired_height) > 0.5:
        custom_minimum_size.y = desired_height
    var ratio := size / Vector2(960, 116)
    var text_scale := minf(ratio.x, ratio.y)
    for item in _fields:
        var label: Label = item.label
        var box: Rect2 = item.rect
        label.position = box.position * ratio
        label.add_theme_font_size_override("font_size", maxi(8, roundi(float(item.px) * text_scale)))
        label.size = box.size * ratio
    if _face:
        var diameter := 78.0 * text_scale
        _face.position = Vector2(154, 58) * ratio - Vector2.ONE * diameter * 0.5
        _face.size = Vector2.ONE * diameter

func _highlight() -> void:
    self.modulate = Color(1.14, 1.14, 1.12) if is_hovered() or has_focus() else Color.WHITE
