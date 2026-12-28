extends SceneTree
## Contrôle la dimension réellement occupée après redimensionnement à chaud.
const WindowStyle = preload("res://empire/ui/economy_window.gd")
var checks := 0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("ÉCHEC · ", label, " ", root.size)


func font_height(label: Label) -> float:
	return label.get_theme_font_size("font_size") * label.get_global_transform().get_scale().y * root.size.y / root.get_visible_rect().size.y


func run() -> void:
	var market := WindowStyle.new()
	market.setup("Marché","market",{"buy":"Acheter","sell":"Vendre","auctions":"Enchères"})
	root.add_child(market)
	var production := ScreenModal.new()
	root.add_child(production)
	production.setup("Production","niv. 3","Parcelle",null)
	var settings := root.get_node("GameSettings")
	for pixels: Vector2i in [Vector2i(1280,720),Vector2i(1366,768),Vector2i(1920,1080),Vector2i(2560,1440),Vector2i(3440,1440),Vector2i(1280,720)]:
		root.size = pixels
		for system in [1.0,1.25,1.5]:
			var normal := UiTheme.desktop_density(pixels,system,1.0)
			check(normal >= 1.0 and normal <= system and is_equal_approx(UiTheme.desktop_density(pixels,system,.85),normal*.85),"DPI simulé")
			check(UiTheme.desktop_density(pixels,system,0) <= minf(pixels.x/1280.0,pixels.y/720.0)+.001,"budget utile")
		for pref in [0.0,1.0,.85]:
			settings.values.ui_scale = pref
			settings.apply_ui_scale(root)
			for i in 5:
				await process_frame
			market._process(.2)
			await process_frame
			var viewport := root.get_visible_rect().size
			for c: Control in [market.frame,production._panel]:
				var bounds := c.get_global_rect()
				check(bounds.get_center().distance_to(viewport*.5)<2 and bounds.size.distance_to(viewport*UiTheme.WINDOW_SHARE)<3, "modale centrée à 80 %")
			var a := font_height(market._title)
			var b := font_height(production._title)
			check(absf(a-b)<.4 and absf(a-UiTheme.PC.title*UiTheme.desktop_factor())<.4, "titre de même hauteur en production et au marché")
			check(not market._wallet.get_global_rect().intersects(market._switch_box.get_global_rect()),"solde hors des onglets")
			print("MESURE ",root.size," réglage ",pref," titre marché ",snappedf(a,.1)," production ",snappedf(b,.1))
	UiTheme.preview_phone = true
	check(UiTheme.desktop_factor()==1.0, "pas de seconde échelle sur téléphone")
	print("EW066 · %d vérifications de dimensions · %d échecs" % [checks,failures])
	quit(1 if failures else 0)
