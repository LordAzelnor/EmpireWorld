class_name WorldSurface
extends TextureRect
## Image du monde calculée par le shader de la maquette EW-068, pour le globe comme pour la carte à plat.
## Rien n'est recalculé tant que la vue ne change pas : définition réduite en mouvement, pleine à l'arrêt.

signal redrawn()

const TEXTURES := {
	"geo_map": preload("res://empire/features/world_map/globe/geo.webp"),
	"base_map": preload("res://empire/features/world_map/globe/base.webp"),
	"veg_map": preload("res://empire/features/world_map/globe/veg.webp"),
	"misc_map": preload("res://empire/features/world_map/globe/misc.webp"),
	"continent_map": preload("res://empire/features/world_map/globe/cont.png"),
}
const HALF_HEIGHT := 540.0      # demi-hauteur du cadre de la maquette
const MOVING_SCALE := 0.6       # définition pendant un mouvement, pleine 180 ms après l'arrêt
const SETTLE_SECONDS := 0.18
const RELEASED := Vector2i(2, 2)

var detail := 1.0               # part de la définition de l'écran

var _canvas := SubViewport.new()
var _world := ColorRect.new()
var _material := ShaderMaterial.new()
var _drawn := {}
var _still := 0.0
var _sharp := false
@onready var _settings := get_node("/root/GameSettings")
var _system_still := OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches"))


func _init() -> void:
	_material.shader = preload("res://empire/features/world_map/globe/globe.gdshader")
	for key: String in TEXTURES:
		_material.set_shader_parameter(key, TEXTURES[key])
	_canvas.disable_3d = true
	_canvas.size = RELEASED
	_canvas.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_canvas)
	_world.material = _material
	_canvas.add_child(_world)
	texture = _canvas.get_texture()
	expand_mode = EXPAND_IGNORE_SIZE
	texture_filter = TEXTURE_FILTER_LINEAR
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)


## `view` : réglages du shader pour cette image. `coarse` : la définition réduite est permise pendant le mouvement.
func render(view: Dictionary, delta: float, coarse: bool) -> void:
	var state := {"view": view, "size": size, "pixels": pixels_per_unit()}
	if state != _drawn:
		_drawn = state
		_still = 0.0
		_sharp = false
		_draw_world(state.pixels * (MOVING_SCALE if coarse else 1.0))
		return
	_still += delta
	if not _sharp and _still > SETTLE_SECONDS:
		_sharp = true
		_draw_world(state.pixels)


func reduced_motion() -> bool:
	return _system_still or bool(_settings.get_value("reduced_motion"))


func refresh() -> void:
	_drawn = {}


## Pixels rendus par unité de conception, avec les plafonds de la maquette (densité 2, ×1,35).
func pixels_per_unit() -> float:
	var density := UiTheme.pixel_ratio()
	return minf(get_window().get_final_transform().get_scale().x * minf(density, 2.0) / density, 1.35) * detail


func _draw_world(pixels: float) -> void:
	var target := Vector2i((size * pixels).round()).maxi(2)
	if _canvas.size != target:
		_canvas.size = target
	_world.size = target
	for key: String in _drawn.view:
		_material.set_shader_parameter(key, _drawn.view[key])
	_material.set_shader_parameter("resolution", Vector2(target))
	_material.set_shader_parameter("half_height", HALF_HEIGHT * target.y / size.y)
	_canvas.render_target_update_mode = SubViewport.UPDATE_ONCE
	redrawn.emit()


## Une vue cachée ne garde pas son image en mémoire.
func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_canvas.size = RELEASED
		_drawn = {}
