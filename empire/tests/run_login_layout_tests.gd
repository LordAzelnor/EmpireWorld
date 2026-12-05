extends SceneTree
## Parcours local du formulaire d'entrée ; aucun compte ni réseau requis.
var failures := PackedStringArray()


class TestAuthority extends RemoteAuthority:
	var accepted := false
	var calls := 0

	func login(_username: String, _password: String, _create: bool = false, _registration: Dictionary = {}) -> Dictionary:
		calls += 1
		return {"ok": true} if accepted else {"ok": false, "error": "bad_credentials"}


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		printerr(message)


func settle() -> void:
	for i in 5:
		await process_frame


func run() -> void:
	var screen := LoginScreen.new()
	root.add_child(screen)
	var authority := TestAuthority.new(root, "https://example.test")
	screen.setup(authority, "Testeur")
	for viewport: Vector2i in [Vector2i(1440,810), Vector2i(844,390), Vector2i(740,360), Vector2i(2400,1080), Vector2i(390,844)]:
		UiTheme._pixel_ratio = 3.0 if viewport.x == 2400 else 1.0
		root.size = viewport
		await settle()
		var bounds := screen._scroll.get_global_rect()
		for control: Control in [screen._user, screen._pass, screen._login_btn, screen._create_btn, screen._links.get_child(1)]:
			var hit := control.get_global_rect()
			check(bounds.encloses(hit), "%s : contrôle hors écran (%s)" % [viewport, control.name])
			var pixels := hit.size * root.get_final_transform().get_scale() / UiTheme.pixel_ratio()
			check(pixels.y >= 43.9, "%s : hauteur tactile (%s)" % [viewport, control.name])
		check(screen._art.picture.has_area() == (viewport.x > viewport.y), "Illustration et orientation")
	check(screen._user.text == "Testeur", "Pseudo prérempli")
	screen._submit(false)
	check(screen._status.is_visible_in_tree() and "mot de passe" in screen._status.text, "Retour de validation")
	screen._user.text_submitted.emit("Testeur")
	check(screen._pass.has_focus(), "Entrée du pseudo vers le mot de passe")
	screen._pass.text = "exemple"
	root.size = Vector2i(740,210)
	await settle()
	check(not screen._art.picture.has_area() and screen._fields.columns == 2, "Espace réduit pour le clavier")
	check(screen._pass.text == "exemple" and screen._pass.secret and screen._pass.has_focus(), "Saisie intacte après redimensionnement")
	screen._scroll.ensure_control_visible(screen._login_btn)
	await settle()
	check(screen._scroll.get_global_rect().encloses(screen._login_btn.get_global_rect()), "Action accessible dans la zone réduite")
	await screen._submit(false)
	check(authority.calls == 1 and screen._status.text == LoginScreen.reason_text("bad_credentials") and not screen._login_btn.disabled, "Retour de refus et nouvelle tentative")
	authority.accepted = true
	var events: Array = []
	screen.entered.connect(func() -> void: events.append(true))
	screen._pass.text_submitted.emit(screen._pass.text)
	check(authority.calls == 2 and events.size() == 1 and screen._pass.text.is_empty(), "Entrée du mot de passe ouvre la session et efface le secret")
	print("EW-019 · ", failures.size(), " échec(s)")
	quit(0 if failures.is_empty() else 1)
