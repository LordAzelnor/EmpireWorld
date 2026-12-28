class_name LoginScreen
extends Control
## Écran de connexion au monde en ligne : pseudo + mot de passe, « Se connecter » et une modale dédiée « Créer un compte ».
## L'interface n'écrit rien : elle demande une session à l'autorité distante et affiche la réponse (refus expliqués).

signal entered()
signal loading_changed(active: bool)

var _remote: RemoteAuthority
var _user: LineEdit
var _pass: LineEdit
var _login_btn: Button
var _create_btn: Button
var _status: Label
var _surface := Control.new()
var _art := preload("res://empire/ui/login/atlas_backdrop.gd").new()
var _scroll := ScrollContainer.new()
var _form := VBoxContainer.new()
var _fields := GridContainer.new()
var _links := GridContainer.new()
var _heading: Label
var _host: Label
var _bounds := Rect2()
var _window := Vector2()
var _busy: bool = false


static func reason_text(code: String) -> String:
	match code:
		"protocol_incompatible": return "Mise à jour nécessaire pour rejoindre cette version du monde."
		"atlas_incompatible": return "Le client et le serveur utilisent des atlas différents. Vérifie la version du monde."
		"server_unreachable": return "Serveur injoignable. Vérifie ta connexion puis réessaie."
		"bad_credentials": return "Pseudo ou mot de passe incorrect."
		"username_taken": return "Ce pseudo est déjà pris."
		"bad_username": return "Pseudo : 3 à 24 caractères (lettres, chiffres, _ . -)."
		"bad_password": return "Mot de passe : 8 caractères minimum."
		"rate_limited": return "Trop de tentatives : patiente une minute."
	return "Connexion impossible (%s)." % code


func setup(remote: RemoteAuthority, prefill_user: String = "") -> void:
	_remote = remote
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var base := ColorRect.new()
	base.color = Color("#0c1a28")
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	add_child(_surface)
	_surface.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_surface.add_child(_art)
	_surface.add_child(_scroll)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	UiTheme.touch_scroll(_scroll)
	_scroll.get_v_scroll_bar().custom_minimum_size.x = 5   # la surface est déjà à l'échelle de l'écran
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.add_child(center)
	_form.add_theme_constant_override("separation", 10)
	center.add_child(_form)
	_heading = UiTheme.a_label("Connexion", 40, Color("#f7edda"), true)
	_heading.add_theme_font_override("font", ScreenModal.PLAYFAIR)
	_form.add_child(_heading)
	_fields.add_theme_constant_override("h_separation", 12)
	_fields.add_theme_constant_override("v_separation", 9)
	_form.add_child(_fields)
	_user = _field(false)
	_pass = _field(true)
	_user.text = prefill_user
	for entry: LineEdit in [_user, _pass]:
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", 4)
		group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_fields.add_child(group)
		var caption := "Mot de passe" if entry.secret else "Pseudo"
		entry.accessibility_name = caption
		group.add_child(UiTheme.a_label(caption, 15, Color("#ced9df"), true))
		group.add_child(entry)
	_status = UiTheme.a_label("", 14, UiTheme.A_WARN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	_form.add_child(_status)
	_login_btn = Button.new()
	_login_btn.text = "Se connecter"
	UiTheme.atlas_button(_login_btn, "primary", 48, 16)
	_login_btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_login_btn.pressed.connect(func() -> void: _submit(false))
	_form.add_child(_login_btn)
	_links.add_theme_constant_override("h_separation", 6)
	_links.add_theme_constant_override("v_separation", 2)
	_form.add_child(_links)
	_create_btn = _link("Créer un compte", Color("#f0cf91"))
	_create_btn.pressed.connect(_register_form)
	var forgot := _link("Mot de passe oublié ?", Color("#cad6df"))
	forgot.pressed.connect(func() -> void: OS.shell_open(_remote.base_url + "/v1/account/ui/?action=forgot"))
	_host = UiTheme.a_label("Serveur · " + _host_of(remote.base_url), 13, Color("#a7bac7"))
	_host.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_form.add_child(_host)
	_user.text_submitted.connect(func(_t: String) -> void: _pass.grab_focus())
	_pass.text_submitted.connect(func(_t: String) -> void: _submit(false))
	if not DisplayServer.is_touchscreen_available():
		(_user if prefill_user == "" else _pass).grab_focus()
	_process(0)


func _link(caption: String, tint: Color) -> Button:
	var button := Button.new()
	button.text = caption
	button.flat = true
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", tint)
	button.custom_minimum_size.y = 44
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_links.add_child(button)
	return button


func _process(_delta: float) -> void:
	if not is_instance_valid(_heading) or size.x < 1:
		return
	var rect := UiTheme.available_rect(size)
	var logical := UiTheme.window_size().max(Vector2.ONE)
	if rect == _bounds and logical == _window:
		return
	_bounds = rect
	_window = logical
	var unit := size / logical
	unit *= clampf(minf(logical.x / 1500, logical.y / 820), 1, 2)   # grand écran : la fiche grandit avec lui
	var area := rect.size / unit
	var small := logical.x < 1000 or area.y < 480
	var low := area.y < 265
	var outside := 10.0 if small else 40.0
	var frame_size := (area - Vector2.ONE * outside * 2).max(Vector2.ONE).min(Vector2(1256, 636))
	var frame := Rect2((area - frame_size) * 0.5, frame_size)
	var image_width := floorf(frame.size.x * (0.39 if small else 0.56))
	if low or area.x < 580:
		image_width = 0.0
	var art := Rect2(frame.position, Vector2(image_width, frame.size.y))
	_surface.position = rect.position
	_surface.size = area
	_surface.scale = unit
	_art.arrange(area, frame, art, small)
	var pad := 8 if low else (14 if small else 36)
	var panel := Rect2(frame.position + Vector2(image_width, 0), frame.size - Vector2(image_width, 0)).grow(-pad)
	_scroll.position = panel.position
	_scroll.size = panel.size.max(Vector2.ONE)
	# Une petite marge reste disponible pour la barre de défilement d'un avis long.
	_form.custom_minimum_size.x = clampf(panel.size.x - 16, 1, 370)
	_fields.columns = 2 if low and _form.custom_minimum_size.x >= 300 else 1
	_links.columns = 2 if _form.custom_minimum_size.x >= 267 else 1
	_heading.add_theme_font_size_override("font_size", 23 if low else (30 if small else 46))
	_heading.text = "Empire World · Connexion" if image_width == 0 and not low else "Connexion"
	_heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_form.add_theme_constant_override("separation", 3 if low else (5 if small else 14))
	_host.visible = not low
	var focused := get_viewport().gui_get_focus_owner()
	if focused and _scroll.is_ancestor_of(focused):
		_scroll.ensure_control_visible.call_deferred(focused)


## Message affiché d'emblée (ex. serveur injoignable au lancement) ; la connexion se retente avec le bouton.
func set_notice(text: String) -> void:
	_status.add_theme_color_override("font_color", UiTheme.A_WARN)
	_status.show()
	_status.text = text


## Connexion automatique (lancement avec --user / --password : tests, captures, développement).
func auto_submit(username: String, password: String, create: bool, details: Dictionary = {}) -> void:
	_user.text = username
	_pass.text = password
	_submit(create, details)


func _field(secret: bool) -> LineEdit:
	var e := LineEdit.new()
	e.secret = secret
	e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_PASSWORD if secret else LineEdit.KEYBOARD_TYPE_DEFAULT
	e.max_length = 200 if secret else 24
	e.custom_minimum_size = Vector2(0, 46)
	e.add_theme_font_size_override("font_size", 16)
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	var normal: StyleBoxFlat = UiTheme.a_box(Color("#0e2030"), Color("#536c7d"), 0, 3, 10)
	var focus: StyleBoxFlat = UiTheme.a_box(Color("#0e2030"), Color("#e9bf73"), 0, 3, 10)
	focus.set_border_width_all(2)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focus)
	return e


func _host_of(url: String) -> String:
	return url.replace("https://", "").replace("http://", "")


func _submit(create: bool, details: Dictionary = {}) -> void:
	if _busy:
		return
	_status.show()
	var name_text: String = _user.text.strip_edges()
	if name_text.is_empty() or _pass.text.is_empty():
		_status.text = "Indique ton pseudo et ton mot de passe."
		return
	_busy = true
	_login_btn.disabled = true
	_create_btn.disabled = true
	_status.add_theme_color_override("font_color", UiTheme.A_SOFT)
	_status.text = "Connexion…"
	loading_changed.emit(true)
	var out: Dictionary = await _remote.login(name_text, _pass.text, create, details)
	_busy = false
	_login_btn.disabled = false
	_create_btn.disabled = false
	if bool(out["ok"]):
		_pass.text = ""
		entered.emit()
		return
	_status.add_theme_color_override("font_color", UiTheme.A_WARN)
	_status.text = reason_text(str(out["error"]))
	loading_changed.emit(false)

func _register_form() -> void:
	if _busy:
		return
	_busy = true
	_create_btn.disabled = true
	_login_btn.disabled = true
	_status.hide()
	var result := await _remote.open_account_form("register")
	var success := false
	if result.get("token"):
		loading_changed.emit(true)
		var resumed := await _remote.resume("", str(result.token))
		success = bool(resumed.get("ok", false))
		if not success:
			set_notice("Compte créé. Reconnecte-toi avec ton pseudo.")
			loading_changed.emit(false)
	elif result.has("error"):
		set_notice(str(result.error))
	_busy = false
	_create_btn.disabled = false
	_login_btn.disabled = false
	if success:
		entered.emit()
	else:
		_create_btn.grab_focus()
