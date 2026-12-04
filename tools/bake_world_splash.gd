extends SceneTree
## Régénération des deux PNG depuis les éléments fixes d’EW-011, avec le rendu Compatibility.
## godot --rendering-method gl_compatibility --path . --script res://tools/bake_world_splash.gd

const DIR := "res://empire/ui/loading/"

func _initialize() -> void:
	bake.call_deferred()

func bake() -> void:
	var art := preload("res://tools/loading_art.tscn").instantiate() as ColorRect
	var stage := SubViewport.new()
	stage.size = Vector2i(art.size)
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	stage.add_child(art)
	await RenderingServer.frame_post_draw
	var splash := stage.get_texture().get_image()
	splash.convert(Image.FORMAT_RGB8)
	var written := splash.save_png(DIR + "splash-empire-world.png")
	# Marge autour du logo pour le masque de l’icône système Android.
	var source := Image.load_from_file(ProjectSettings.globalize_path(DIR + "logo-empire-world.png"))
	var side := source.get_width()
	var icon := Image.create_empty(side, side, false, source.get_format())
	icon.fill(source.get_pixel(0, 0))
	icon.blit_rect(source, Rect2i(Vector2i.ZERO, source.get_size()), Vector2i(0, 270))
	icon.resize(432, 432, Image.INTERPOLATE_LANCZOS)
	quit(0 if written == OK and icon.save_png(DIR + "icon-empire-world.png") == OK else 1)
