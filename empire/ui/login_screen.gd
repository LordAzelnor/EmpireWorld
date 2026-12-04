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
var _center := CenterContainer.new()
var _fields := GridContainer.new()
var _heading := VBoxContainer.new()
var _bounds := Rect2()
var _busy: bool = false


static func reason_text(code: String) -> String:
	match code:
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
	var back := ColorRect.new()
	back.color = UiTheme.A_BG
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(back)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.a_panel())
	_center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(maxf(560, UiTheme.sp(280)), 0)
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	box.add_child(_heading)
	_heading.add_child(UiTheme.a_label("EMPIRE WORLD", 40, UiTheme.A_ACTION, true))
	_heading.add_child(UiTheme.a_label("Monde en ligne · %s" % _host_of(remote.base_url), 20, UiTheme.A_SOFT))

	box.add_child(_fields)
	_user = _field(false)
	_pass = _field(true)
	_user.text = prefill_user
	for field: LineEdit in [_user, _pass]:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_fields.add_child(col)
		var caption := "Mot de passe" if field.secret else "Pseudo"
		field.accessibility_name = caption
		col.add_child(UiTheme.a_label(caption, UiTheme.fs(18, 12), UiTheme.A_SOFT))
		col.add_child(field)

	_status = UiTheme.a_label("", 20, UiTheme.A_WARN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	box.add_child(_status)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	_login_btn = Button.new()
	_login_btn.text = "Se connecter"
	_login_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.atlas_button(_login_btn, "primary", 56.0, 24)
	_login_btn.pressed.connect(func() -> void: _submit(false))
	row.add_child(_login_btn)
	_create_btn = Button.new()
	_create_btn.text = "Créer un compte"
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.atlas_button(_create_btn, "secondary", 56.0, 24)
	_create_btn.pressed.connect(_register_form)
	row.add_child(_create_btn)
	var forgot := Button.new()
	forgot.text = "Mot de passe oublié ?"
	UiTheme.atlas_button(forgot, "secondary", maxf(48.0, UiTheme.tap()), UiTheme.fs(20, 14))
	forgot.pressed.connect(func() -> void: OS.shell_open(_remote.base_url + "/v1/account/ui/?action=forgot"))
	box.add_child(forgot)
	_user.text_submitted.connect(func(_t: String) -> void: _pass.grab_focus())
	_pass.text_submitted.connect(func(_t: String) -> void: _submit(false))
	# Sur écran tactile, seul le toucher du joueur commence la session de saisie.
	if not DisplayServer.is_touchscreen_available():
		(_user if prefill_user == "" else _pass).grab_focus()
	_process(0)


func _process(_delta: float) -> void:
	var rect := UiTheme.available_rect(size)
	if rect == _bounds:
		return
	_bounds = rect
	var shallow := rect.size.y < 540 or rect.size.y < size.y * 0.8
	_heading.visible = not shallow
	_fields.columns = 2 if shallow else 1
	_center.position = rect.position
	_center.size = rect.size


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
	e.custom_minimum_size = Vector2(0, maxf(56, UiTheme.tap()))
	e.add_theme_font_size_override("font_size", UiTheme.fs(24, 16))
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	var normal: StyleBoxFlat = UiTheme.a_box(UiTheme.NAVY_DARK, UiTheme.A_BORDER, 0)
	var focus: StyleBoxFlat = UiTheme.a_box(UiTheme.NAVY_DARK, UiTheme.A_FOCUS, 0)
	focus.set_border_width_all(3)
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
