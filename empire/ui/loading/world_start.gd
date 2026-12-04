extends Control
## L’écran EW-011 entre dans l’arbre avant même la lecture de la scène de jeu.

const GAME := "res://main.tscn"
@onready var loading: WorldLoadingScreen = $WorldLoading


func _ready() -> void:
	var tree := get_tree()
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		if not is_inside_tree() or is_queued_for_deletion():
			return
		if OS.has_feature("web"):
			JavaScriptBridge.eval("window.empireWorldFirstFrame?.()", true)
	await tree.process_frame
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if ResourceLoader.load_threaded_request(GAME, "PackedScene") == OK:
		var status := ResourceLoader.load_threaded_get_status(GAME)
		while status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			await tree.process_frame
			if not is_inside_tree() or is_queued_for_deletion():
				return
			status = ResourceLoader.load_threaded_get_status(GAME)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var scene := ResourceLoader.load_threaded_get(GAME) as PackedScene
			var game = scene.instantiate()
			game.use_loading_screen(loading)
			add_child(game)
			return
	loading.show_error("Impossible de charger le jeu. Relance Empire World pour réessayer.")
