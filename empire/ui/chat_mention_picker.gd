class_name ChatMentionPicker
extends ScrollContainer
## Suggestions du canal global, sous le curseur du compositeur. Le clavier appartient toujours au LineEdit.
var _remote: RemoteAuthority
var _edit: LineEdit
var _items := VBoxContainer.new()
var _token := RegEx.new()
var _players: Array = []
var _prefix := ""
var _text_before := ""
var _caret_before := -1
var _refresh_in := 0.0
var _request_epoch := 0
var _loading := false
var _error := ""

func setup(remote: RemoteAuthority, edit: LineEdit) -> void:
	_remote = remote
	_edit = edit
	_token.compile("(?<![\\p{L}\\p{N}_.@-])@[\\p{L}\\p{N}_.-]*")
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	size_flags_vertical = SIZE_EXPAND_FILL
	UiTheme.touch_scroll(self)
	ChatSkin.scrollbar(self)
	add_theme_stylebox_override("panel", ChatSkin.box(ChatSkin.ENTRY, 10, 8, 4, ChatSkin.HAIR))
	_items.size_flags_horizontal = SIZE_EXPAND_FILL
	add_child(_items)
	hide()

func _active_token() -> RegExMatch:
	for token: RegExMatch in _token.search_all(_edit.text):
		if token.get_start() < _edit.caret_column and _edit.caret_column <= token.get_end():
			return token
	return null

func _process(delta: float) -> void:
	if not _edit.is_visible_in_tree() or not _edit.editable or not _edit.has_focus():
		_dismiss()
		return
	if _edit.text != _text_before or _edit.caret_column != _caret_before:
		_text_before = _edit.text
		_caret_before = _edit.caret_column
		var token := _active_token()
		if token == null:
			_dismiss()
			return
		_prefix = _edit.text.substr(token.get_start() + 1, _caret_before - token.get_start() - 1).to_lower()
		show()
		_render()
	if visible:
		_refresh_in -= delta
		if _refresh_in <= 0 and not _loading:
			_refresh()

func _dismiss() -> void:
	if visible:
		hide()
		_players.clear()
		_error = ""
		_request_epoch += 1
		_loading = false
		_refresh_in = 0.0
		_caret_before = -1

func _refresh() -> void:
	_loading = true
	var epoch := _request_epoch
	var r := await _remote.chat_request("online")
	if epoch != _request_epoch or not is_inside_tree():
		return
	_loading = false
	_refresh_in = 3.0
	var players: Array = r.get("players", [])
	var changed := players != _players or str(r.get("error", "")) != _error
	_players = players
	_error = str(r.get("error", ""))
	if changed or players.is_empty():
		_render()

func _render() -> void:
	for child in _items.get_children():
		_items.remove_child(child)
		child.queue_free()
	_items.add_child(UiTheme.a_label("Mentionner un joueur en ligne", 12, ChatSkin.MUTED, true))
	for username: String in _players:
		if not username.to_lower().begins_with(_prefix):
			continue
		var option := Button.new()
		option.text = "@" + username
		ChatSkin.button(option, ChatSkin.ENTRY, ChatSkin.GREEN)
		option.alignment = HORIZONTAL_ALIGNMENT_LEFT
		option.focus_mode = FOCUS_NONE
		option.pressed.connect(_insert.bind(username))
		_items.add_child(option)
	if _items.get_child_count() == 1:
		var hint := _error
		if hint.is_empty():
			hint = "Recherche…" if _refresh_in <= 0.0 else "Aucun joueur correspondant"
		_items.add_child(UiTheme.a_label(hint, 13, ChatSkin.MUTED))

func _insert(username: String) -> void:
	var token := _active_token()
	if token == null:
		return
	var left := _edit.text.left(token.get_start()) + "@" + username
	var right := _edit.text.substr(token.get_end())
	if right.begins_with(" "):
		left += " "
		right = right.substr(1)
	elif (right.is_empty() or not ",;:!?)]}".contains(right[0])) and left.length() + right.length() < _edit.max_length:
		left += " "
	if left.length() + right.length() > _edit.max_length:
		return
	_edit.text = left + right
	_edit.caret_column = left.length()
	_edit.text_changed.emit(_edit.text)
	_dismiss()
	_edit.grab_focus()
	if not _edit.is_editing():
		_edit.edit()
	# Synchronise aussi le texte et le curseur de la saisie native ou HTML.
	if OS.has_feature("web"):
		var input: JavaScriptObject = JavaScriptBridge.get_interface("document").activeElement
		if input != null and str(input.tagName) == "INPUT" and str(input.type) == "text":
			# Le navigateur compte en unités UTF-16. Conserver cet input évite de fermer puis rouvrir le clavier.
			var offset := left.to_utf16_buffer().size() >> 1
			input.value = _edit.text
			input.setSelectionRange(offset, offset)
			return
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		var rect := _edit.get_screen_transform() * Rect2(Vector2.ZERO, _edit.size)
		DisplayServer.virtual_keyboard_show(_edit.text, rect, DisplayServer.KEYBOARD_TYPE_DEFAULT,
			_edit.max_length, _edit.caret_column, _edit.caret_column)
