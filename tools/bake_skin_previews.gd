extends SceneTree
## Vignettes de l'onglet Skins de la boutique, faites avec le rendu du jeu : à relancer dans une vraie fenêtre quand des calques changent.
##   godot --path . --script res://tools/bake_skin_previews.gd
## Écrit empire/atlas/boutique/skin_<id>.webp, plus l'original.

const SIZE := Vector2i(836, 470)      # moitié du plateau
const TOWN := {"sites": [["bakery", 0, 5], ["mill", 1, 5], ["field_wheat", 2, 5]], "pads": [["management", 0, 5], ["warehouse", 1, 5], ["logistics", 2, 5]]}


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	var rs := Ruleset.load_from_dir()
	root.size = SIZE
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	for id: String in ["original"] + rs.skins.skins.map(func(skin: Dictionary) -> String: return skin.id):
		var frame := Control.new()
		root.add_child(frame)
		frame.size = SIZE
		var region: Control = load("res://empire/ui/parcel_backdrop.gd").new()
		frame.add_child(region)
		region.look_at_point(2.0, 47.0)
		var scene := ParcelScene.new()
		frame.add_child(scene)
		scene.size = SIZE
		scene.place(Rect2(Vector2.ZERO, SIZE))
		var town := TOWN.merged({"skin": "" if id == "original" else id})
		var info := {"id": 1, "biome_key": "temperate", "built": false, "foreign_owner": true}
		scene.configure(info.merged(preload("res://empire/ui/social_parcels.gd").layout(rs, town)), -1)
		for i in 12:
			await process_frame
		await RenderingServer.frame_post_draw
		var path := "res://empire/atlas/boutique/skin_%s.webp" % id
		print(path, " ", error_string(root.get_texture().get_image().save_webp(ProjectSettings.globalize_path(path), true, 0.86)))
		frame.queue_free()
	quit()
