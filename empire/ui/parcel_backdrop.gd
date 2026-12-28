extends TextureRect
## Région autour de la parcelle, floutée et assombrie comme dans la maquette EW-068.
## Elle est calculée une fois à l'ouverture, à demi-définition, puis gardée en image.

const UNITS_PER_DEGREE := 70.0
const SQUASH := 0.82
const DETAIL := 0.5             # le flou de 5 px rend la pleine définition inutile

var _pass := SubViewport.new()
var _world := WorldSurface.new()
var _blur := ShaderMaterial.new()
var _center := Vector2.ZERO      # longitude, latitude


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	texture_filter = TEXTURE_FILTER_LINEAR
	_blur.shader = preload("res://empire/ui/parcel_backdrop.gdshader")
	_pass.disable_3d = true
	_pass.size_2d_override_stretch = true
	_pass.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_pass)
	_world.detail = DETAIL
	_world.material = _blur
	_world.set_anchors_and_offsets_preset(PRESET_TOP_LEFT)
	_pass.add_child(_world)   # l'image du monde est un enfant : elle est toujours dessinée avant le flou
	_world.redrawn.connect(func() -> void: _pass.render_target_update_mode = SubViewport.UPDATE_ONCE)
	texture = _pass.get_texture()
	resized.connect(_redraw)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


func _ready() -> void:
	_redraw()


func look_at_point(longitude: float, latitude: float) -> void:
	_center = Vector2(longitude, latitude)
	_redraw()


func _redraw() -> void:
	if not is_node_ready() or size.x < 2.0 or size.y < 2.0:
		return
	_pass.size_2d_override = Vector2i(size)
	_pass.size = Vector2i((size * _world.pixels_per_unit()).round()).maxi(2)
	_blur.set_shader_parameter("unit", Vector2.ONE / size)
	_world.size = size
	var tall := UNITS_PER_DEGREE * 180.0 / PI
	_world.render({"flat_map": true, "map_center": Vector2(deg_to_rad(_center.x), deg_to_rad(_center.y)),
		"map_scale": Vector2(tall * maxf(0.55, cos(deg_to_rad(_center.y))), tall * SQUASH)}, 0.0, false)
