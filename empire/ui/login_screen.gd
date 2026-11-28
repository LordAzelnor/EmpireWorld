class_name LoginScreen
extends Control
## Écran de connexion au monde en ligne : pseudo + mot de passe, « Se connecter » ou « Créer le compte ».
## L'interface n'écrit rien : elle demande une session à l'autorité distante et affiche la réponse (refus expliqués).

signal entered()

var _remote: RemoteAuthority
var _user: LineEdit
var _pass: LineEdit
var _login_btn: Button
var _create_btn: Button
var _status: Label
var _busy: bool = false


static func reason_text(code: String) -> String:
	match code:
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
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.a_panel())
	center.add_child(card)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(560, 0)
	box.add_theme_constant_override("separation", 12)
	card.add_child(box)

	box.add_child(UiTheme.a_label("EMPIRE WORLD", 40, UiTheme.A_ACTION, true))
	box.add_child(UiTheme.a_label("Monde en ligne · %s" % _host_of(remote.base_url), 20, UiTheme.A_SOFT))

	box.add_child(UiTheme.a_label("Pseudo", 18, UiTheme.A_SOFT))
	_user = _field(false)
	_user.text = prefill_user
	box.add_child(_user)
	box.add_child(UiTheme.a_label("Mot de passe", 18, UiTheme.A_SOFT))
	_pass = _field(true)
	box.add_child(_pass)

	_status = UiTheme.a_label("", 20, UiTheme.A_WARN)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 52)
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
	_create_btn.text = "Créer le compte"
	_create_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.atlas_button(_create_btn, "secondary", 56.0, 24)
	_create_btn.pressed.connect(func() -> void: _submit(true))
	row.add_child(_create_btn)
	_user.text_submitted.connect(func(_t: String) -> void: _pass.grab_focus())
	_pass.text_submitted.connect(func(_t: String) -> void: _submit(false))
	(_user if prefill_user == "" else _pass).grab_focus.call_deferred()


## Message affiché d'emblée (ex. serveur injoignable au lancement) ; la connexion se retente avec le bouton.
func set_notice(text: String) -> void:
	_status.add_theme_color_override("font_color", UiTheme.A_WARN)
	_status.text = text


## Connexion automatique (lancement avec --user / --password : tests, captures, développement).
func auto_submit(username: String, password: String, create: bool) -> void:
	_user.text = username
	_pass.text = password
	_submit(create)


func _field(secret: bool) -> LineEdit:
	var e := LineEdit.new()
	e.secret = secret
	e.max_length = 200 if secret else 24
	e.custom_minimum_size = Vector2(0, 56)
	e.add_theme_font_size_override("font_size", 24)
	e.add_theme_color_override("font_color", UiTheme.A_TEXT)
	var normal: StyleBoxFlat = UiTheme.a_box(UiTheme.NAVY_DARK, UiTheme.A_BORDER, 0)
	var focus: StyleBoxFlat = UiTheme.a_box(UiTheme.NAVY_DARK, UiTheme.A_FOCUS, 0)
	focus.set_border_width_all(3)
	e.add_theme_stylebox_override("normal", normal)
	e.add_theme_stylebox_override("focus", focus)
	return e


func _host_of(url: String) -> String:
	return url.replace("https://", "").replace("http://", "")


func _submit(create: bool) -> void:
	if _busy:
		return
	var name_text: String = _user.text.strip_edges()
	if name_text.length() < 3 or _pass.text.length() < 8:
		_status.text = "Pseudo : 3 caractères minimum · mot de passe : 8 caractères minimum."
		return
	_busy = true
	_login_btn.disabled = true
	_create_btn.disabled = true
	_status.add_theme_color_override("font_color", UiTheme.A_SOFT)
	_status.text = "Connexion…"
	var out: Dictionary = await _remote.login(name_text, _pass.text, create)
	_busy = false
	_login_btn.disabled = false
	_create_btn.disabled = false
	if bool(out["ok"]):
		_pass.text = ""
		entered.emit()
		return
	_status.add_theme_color_override("font_color", UiTheme.A_WARN)
	_status.text = reason_text(str(out["error"]))
