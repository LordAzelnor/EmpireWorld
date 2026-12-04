extends Node2D
## Décor passif du panneau, hors de la liste des contrôles et de leur mise en page.

const GRID := preload("res://empire/atlas/blueprint/quadrillage.svg")
const QUAY := preload("res://empire/atlas/blueprint/quai.webp")
const WORKS := preload("res://empire/atlas/blueprint/usine.webp")

var _content: Control
var _active_page: Control
var _art: Texture2D

static func frame(panel: Control) -> void:
	if panel.has_node(^"BlueprintFrame"):
		return
	var paper := new()
	paper.name = "BlueprintFrame"
	paper.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	panel.add_child(paper, false, Node.INTERNAL_MODE_FRONT)
	panel.resized.connect(paper.queue_redraw)

static func illustration(area: ScrollContainer, content: Control, art: Texture2D, page: Control = null) -> void:
	var paper := new()
	paper.name = "BlueprintIllustration"
	paper._content = content
	paper._active_page = page
	paper._art = art
	area.add_child(paper, false, Node.INTERNAL_MODE_FRONT)
	area.resized.connect(paper.queue_redraw)
	content.minimum_size_changed.connect(paper.queue_redraw)
	if page != null:
		page.visibility_changed.connect(paper.queue_redraw)

func _draw() -> void:
	var area := get_parent() as Control
	if area == null:
		return
	var bounds := Rect2(Vector2.ZERO, area.size).grow(-3)
	if not bounds.has_area():
		return
	if _art != null:
		if _active_page != null and not _active_page.is_visible_in_tree():
			return
		var text_height := _content.get_combined_minimum_size().y + 10.0
		var free_height := bounds.size.y - text_height
		if free_height < 58:
			return
		var scale_factor := minf(bounds.size.x / _art.get_width(), free_height / _art.get_height())
		var image_size := _art.get_size() * minf(scale_factor, 1.65)
		draw_texture_rect(_art, Rect2(bounds.end - image_size, image_size), false, Color(1, 1, 1, 0.72))
		return
	draw_texture_rect(GRID, bounds, true, Color(1, 1, 1, 0.35))
	draw_rect(bounds, Color("#607d91"), false, 1)
	for direction: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var corner := Vector2(bounds.position.x if direction.x > 0 else bounds.end.x, bounds.position.y if direction.y > 0 else bounds.end.y)
		draw_line(corner, corner + Vector2(direction.x * 11, 0), Color("#b8c5c9"), 1.5)
		draw_line(corner, corner + Vector2(0, direction.y * 11), Color("#b8c5c9"), 1.5)
		var rivet := corner + direction * 2.8
		draw_circle(rivet, 1.6, Color("#b8c5c9"))
		draw_line(rivet - Vector2(0.7, -0.7), rivet + Vector2(0.7, -0.7), Color("#263b4a"), 1)
