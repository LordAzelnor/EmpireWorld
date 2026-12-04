class_name WorldLoadingScreen
extends CanvasLayer

const TIPS := [
	"Un entrepôt bien approvisionné évite les interruptions de production.",
	"Vous pouvez vendre vos stocks ou les réutiliser dans votre production.",
	"Former un employé augmente l’une de ses statistiques.",
	"Vos entreprises partagent la même réserve d’énergie.",
	"Pensez à votre approvisionnement avant d’augmenter votre production.",
]
const JOKES := [
	"Votre empire est en cours de montage. Il reste deux vis.",
	"Le comptable a trouvé une virgule. Il enquête.",
	"Le service urbanisme a demandé un plan du plan.",
	"On vérifie que les continents sont bien vissés.",
	"Le stagiaire a renommé le monde « Monde_final_v7 ».",
]

@onready var surface: ColorRect = $Surface
@onready var logo: TextureRect = $Surface/Logo
@onready var title_label: Label = $Surface/Title
@onready var percentage: Label = $Surface/Percentage
@onready var bar: ColorRect = $Surface/Progress
@onready var message: Label = $Surface/Message
@onready var message_timer: Timer = $Rotation
@onready var _settings := get_node("/root/GameSettings")

var _rng := RandomNumberGenerator.new()
var _group: Array = []
var _unused := [[], []]
var _last := ["", ""]
var _fade: Tween
var _reduced_motion := false
var _heading_font := FontVariation.new()
var _next_message_at: int


func _ready() -> void:
	_heading_font.base_font = ThemeDB.fallback_font
	for label: Label in [title_label, percentage]:
		label.add_theme_font_override("font", _heading_font)
	surface.resized.connect(_layout)
	get_window().size_changed.connect(_layout)
	_layout()
	_motion_changed("reduced_motion")
	_settings.changed.connect(_motion_changed)
	message_timer.timeout.connect(_show_next_message)
	_next_message_at = Time.get_ticks_msec() + 2000
	message_timer.start(2.0)


func _layout() -> void:
	var view := surface.size
	var pixel := 1.0 / maxf(get_window().get_final_transform().get_scale().x, 0.01)
	var unit := minf(view.y, view.x * 0.93)
	var logo_width := minf(view.x * 1.26, view.y * 1.10)
	var logo_size := Vector2(logo_width, logo_width * 2.0 / 3.0)
	var width := minf(view.x - 36.0 * pixel, maxf(330.0 * pixel, logo_width * 0.76))
	var left := (view.x - width) * 0.5
	var heading := maxi(roundi(13.0 * pixel), roundi(unit * 0.020))
	var body := maxi(roundi(14.0 * pixel), roundi(unit * 0.020))
	_heading_font.spacing_glyph = maxi(1, roundi(heading * 0.08))
	title_label.add_theme_font_size_override("font_size", heading)
	percentage.add_theme_font_size_override("font_size", heading)
	message.add_theme_font_size_override("font_size", body)
	var header_height := ceilf(_heading_font.get_height(heading))
	var bar_height := maxf(8.0 * pixel, unit * 0.023)
	var header_gap := maxf(4.0 * pixel, unit * 0.010)
	var message_gap := maxf(10.0 * pixel, unit * 0.025)
	var message_height := ceilf(message.get_theme_font("font").get_height(body) * 2.0) + message.get_theme_constant("line_spacing")
	var logo_to_header := unit * 0.086
	var logo_visible_height := logo_size.y * 0.77
	var block_height := logo_visible_height + logo_to_header + header_height + header_gap + bar_height + message_gap + message_height
	var top := (view.y - block_height) * 0.5 + unit * 0.016
	logo.position = Vector2((view.x - logo_width) * 0.5, top - logo_size.y * 0.095)
	logo.size = logo_size
	var map_width := maxf(view.x * 0.96, logo_width * 1.42)
	var coasts: TextureRect = $Surface/Coasts
	coasts.size = Vector2(map_width, map_width * 0.40)
	coasts.position = Vector2((view.x - map_width) * 0.5, top + logo_visible_height * 0.45 - coasts.size.y * 0.5)
	var label_y := top + logo_visible_height + logo_to_header
	title_label.position = Vector2(left, label_y)
	title_label.size = Vector2(title_label.get_minimum_size().x, header_height)
	percentage.position = Vector2(left, label_y)
	percentage.size = Vector2(width, header_height)
	bar.position = Vector2(left, label_y + header_height + header_gap)
	bar.size = Vector2(width, bar_height)
	message.position = Vector2(left, bar.position.y + bar_height + message_gap)
	message.size = Vector2(width, message_height)


## Sans total connu, le segment indique uniquement que le chargement est en cours.
func set_progress(completed: int, total: int) -> void:
	var fraction := clampf(float(completed) / total, 0.0, 1.0) if total > 0 else -1.0
	(bar.material as ShaderMaterial).set_shader_parameter("fraction", fraction)
	percentage.visible = total > 0
	percentage.text = "%d %%" % roundi(fraction * 100.0) if total > 0 else ""


func _next_message() -> String:
	if _group.is_empty():
		_group = [0, 0, 0]
		_group[_rng.randi_range(0, 2)] = 1
	var category := int(_group.pop_back())
	var bag: Array = _unused[category]
	if bag.is_empty():
		bag.assign(TIPS if category == 0 else JOKES)
	var index := _rng.randi_range(0, bag.size() - 1)
	if bag.size() > 1 and bag[index] == _last[category]:
		index = (index + _rng.randi_range(1, bag.size() - 1)) % bag.size()
	var chosen := str(bag.pop_at(index))
	_last[category] = chosen
	return chosen


func _show_next_message() -> void:
	# La première frame peut inclure du travail antérieur à l’ouverture de cet écran.
	var now := Time.get_ticks_msec()
	if now < _next_message_at:
		message_timer.start((_next_message_at - now) / 1000.0)
		return
	_next_message_at = now + 4000
	_stop_fade()
	message.text = _next_message()
	if not _reduced_motion:
		message.modulate.a = 0.0
		_fade = create_tween().set_ignore_time_scale(true)
		_fade.tween_property(message, "modulate:a", 1.0, 0.18)
		_fade.tween_interval(3.64)
		_fade.tween_property(message, "modulate:a", 0.0, 0.18)
	message_timer.start(4.0)


func _motion_changed(key: String) -> void:
	if key != "reduced_motion":
		return
	_reduced_motion = bool(_settings.get_value(key)) or (OS.has_feature("web") and bool(JavaScriptBridge.eval("window.matchMedia('(prefers-reduced-motion: reduce)').matches")))
	(bar.material as ShaderMaterial).set_shader_parameter("reduced_motion", _reduced_motion)
	if _reduced_motion:
		_stop_fade()
		message.modulate.a = 1.0


func _stop_fade() -> void:
	if _fade:
		_fade.kill()
		_fade = null


func stop() -> void:
	message_timer.stop()
	_stop_fade()
	hide()


func _exit_tree() -> void:
	stop()
