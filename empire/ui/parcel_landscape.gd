class_name ParcelLandscape
extends VBoxContainer
## Le paysage est peint sous le contenu existant de la fiche. Il suit son défilement.
const MANIFEST := "res://empire/atlas/paysages.json"

static var _variants := _read_variants()
var landscape: Texture2D


static func _read_variants() -> Dictionary[int, Array]:
	var result: Dictionary[int, Array] = {}
	if FileAccess.file_exists(MANIFEST):
		for biome in DataLoader.load_json(MANIFEST).get("biomes", []):
			if biome is Dictionary and biome.get("variants") is Array:
				result[int(biome.get("id", -1))] = biome.variants
	return result


static func for_parcel(parcel_id: int, biome_id: int) -> Texture2D:
	var variants: Array = _variants.get(biome_id, [])
	if parcel_id < 1 or biome_id < 1 or variants.size() != 3:
		return null
	var variant: Variant = variants[posmod(parcel_id, 3)]
	if not variant is Dictionary or not variant.get("svg") is String:
		return null
	var path := "res://empire/atlas/" + str(variant.svg)
	if not ResourceLoader.exists(path, "Texture2D"):
		return null
	return load(path) as Texture2D


func _draw() -> void:
	if landscape == null:
		return
	var ratio := landscape.get_size().aspect()
	var width := minf(size.x, size.y * ratio)
	var bounds := Rect2((size.x - width) * 0.5, 0, width, width / ratio)
	var corners := PackedVector2Array([bounds.position, Vector2(bounds.end.x, 0), bounds.end, Vector2(bounds.position.x, bounds.end.y)])
	var left := Color(0.85, 0.9, 0.87, 0.38)
	var right := Color(0.94, 0.97, 0.95, 0.64)
	draw_polygon(corners, PackedColorArray([left, right, right, left]),
		PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]), landscape)

## Sur téléphone, le paysage couvre la fenêtre du résumé. Le texte peut défiler au-dessus.
class PreviewScroll extends ScrollContainer:
	var landscape: Texture2D:
		set(value):
			landscape = value
			queue_redraw()

	func _ready() -> void:
		resized.connect(queue_redraw)

	func _draw() -> void:
		if landscape == null or size.x <= 0 or size.y <= 0:
			return
		var pixels := landscape.get_size()
		var scale_to_cover := maxf(size.x / pixels.x, size.y / pixels.y)
		var uv_span := size / (pixels * scale_to_cover)
		var uv := Rect2((Vector2.ONE - uv_span) * 0.5, uv_span)
		var points := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)])
		var coords := PackedVector2Array([uv.position, Vector2(uv.end.x, uv.position.y), uv.end, Vector2(uv.position.x, uv.end.y)])
		# Le bleu de la fiche transparaît davantage sous les libellés, à gauche.
		var left := Color(0.9, 0.94, 1, 0.27)
		var right := Color(1, 1, 1, 0.76)
		draw_polygon(points, PackedColorArray([left, right, right, left]), coords, landscape)
