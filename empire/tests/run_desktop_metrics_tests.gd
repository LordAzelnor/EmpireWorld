extends SceneTree
## Contrôle la dimension réellement occupée après redimensionnement à chaud.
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
	# EW-069 : toutes les grandes fenêtres partagent NightWindow, plafonné à 1180 px de maquette au lieu de 80 % de l'écran.
	var market := NightWindow.new()
	market.setup("Marché", "", [["buy","Acheter"],["sell","Vendre"],["auctions","Enchères"]], "buy")
	root.add_child(market)
	market.set_wallet("1 234 567,89", "250")
	var production := NightWindow.new()
	root.add_child(production)
	production.setup("Production", "Parcelle, niveau 3")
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
			await create_timer(.3).timeout   # la fenêtre glisse à l'ouverture
			var viewport := root.get_visible_rect().size
			for window: NightWindow in [market, production]:
				var bounds := window._panel.get_global_rect()
				check(bounds.get_center().distance_to(viewport*.5)<2 and absf(bounds.size.x-minf(1180*window.k,viewport.x-200*window.k))<3 and Rect2(Vector2.ZERO,viewport).encloses(bounds), "fenêtre centrée, 1180 px de maquette au plus")
			var a := font_height(market._panel.find_child("Title", true, false))
			var b := font_height(production._panel.find_child("Title", true, false))
			check(absf(a-b)<.4 and absf(a - 30.0*market.k*root.size.y/viewport.y) < 1.0, "titre de même hauteur en production et au marché")
			var tabs := (market._panel.find_child("Tabs", true, false) as Control).get_global_rect()
			var purse := market._panel.find_child("Purse", true, false) as Control   # sur PC le solde reste dans la barre du haut
			check((purse == null or not purse.get_global_rect().intersects(tabs)) and not tabs.intersects(market.close_button.get_global_rect()),"onglets dégagés du solde et de la croix")
			print("MESURE ",root.size," réglage ",pref," titre marché ",snappedf(a,.1)," production ",snappedf(b,.1))
	UiTheme.preview_phone = true
	check(UiTheme.desktop_factor()==1.0, "pas de seconde échelle sur téléphone")
	print("EW066 · %d vérifications de dimensions · %d échecs" % [checks,failures])
	quit(1 if failures else 0)
