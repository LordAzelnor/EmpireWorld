class_name ChatThread
extends VBoxContainer
## Un compositeur appartient à un seul canal durant toute sa vie.

var remote: RemoteAuthority
var channel: String
var correspondent: String
var drafts: Dictionary
var _scroll := ScrollContainer.new()
var _rows := VBoxContainer.new()
var _older := Button.new()
var _latest := Button.new()
var _edit := LineEdit.new()
var _send := Button.new()
var _notice: Label
var _empty: Label
var _badges: Array = []   # [{slot, author, name}] : repeints quand les profils (avatars) changent
var _messages: Dictionary = {}
var _unread: Dictionary = {}
var _sending := false
var _loading := false
var _catch_up := false
# Curseur de la dernière page confirmée. Un message WSS peut précéder la réponse HTTP
# ou la première trame de reconnexion ; il ne doit pas faire sauter la page manquante.
var _page_tail := 0
var _events_since_page := 0
var _has_older := false
var _retry_direction := "before"
var _initial := false
var _positioning := 0
var _reading := false
var _read_timer := 0.0

func setup(authority: RemoteAuthority, destination: String, display_name: String, saved: Dictionary) -> void:
	remote = authority
	channel = destination
	correspondent = display_name
	drafts = saved
	add_theme_constant_override("separation", 0)
	_older.text = "Messages précédents"
	_style(_older)
	_older.hide()
	_older.pressed.connect(func() -> void: _load(_retry_direction))
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	UiTheme.touch_scroll(_scroll)
	ChatSkin.scrollbar(_scroll)
	add_child(_scroll)
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 0)
	var history := VBoxContainer.new()
	history.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(history)
	history.add_child(_older)
	history.add_child(_rows)
	_empty = NightKit.paragraph("", 14, ChatSkin.MUTED)
	_empty.add_theme_stylebox_override("normal", ChatSkin.box(Color.TRANSPARENT, 0, 15, 12))
	_rows.add_child(_empty)
	_style(_latest)
	_latest.text = "Messages récents"
	_latest.tooltip_text = "Voir les messages les plus récents"
	_latest.pressed.connect(_bottom)
	add_child(_latest)
	_latest.hide()
	_notice = NightKit.paragraph("", 13, ChatSkin.ALERT)
	_notice.add_theme_stylebox_override("normal", ChatSkin.box(Color.TRANSPARENT, 0, 15, 4))
	add_child(_notice)
	_notice.hide()
	var footer := ChatSkin.band(self, ChatSkin.box(Color.TRANSPARENT, 0, 12, 8))
	var composer := HBoxContainer.new()
	composer.add_theme_constant_override("separation", 8)
	footer.add_child(composer)
	_edit.placeholder_text = ("Écrire…" if UiTheme.compact_mode() else "Écrire dans le général…") if channel == "global" else "Écrire à " + correspondent + "…"
	_edit.accessibility_name = "Message pour " + correspondent
	_edit.max_length = 500
	_edit.size_flags_horizontal = SIZE_EXPAND_FILL
	NightKit.dress_field(_edit, 1.0, 14.0, 14.0)
	_edit.custom_minimum_size.y = 44
	if channel == "global":   # rappelle que l'on peut citer un joueur
		for state: String in ["normal", "read_only", "focus"]:
			(_edit.get_theme_stylebox(state) as StyleBoxFlat).content_margin_left = 36
		var at := ChatSkin.label("@", 17, ChatSkin.GOLD, UiNight.SEMI)
		_edit.add_child(at)
		at.set_anchors_and_offsets_preset(PRESET_LEFT_WIDE)
		at.offset_left = 13
		at.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	composer.add_child(_edit)
	ChatSkin.button(_send, "gold")
	ChatSkin.glyph_button(_send, ChatSkin.Glyph.SEND, 20, "Envoyer le message")
	_send.custom_minimum_size.x = 44
	composer.add_child(_send)
	_send.pressed.connect(_submit)
	_edit.text_submitted.connect(func(_text: String) -> void: _submit())
	var draft: Dictionary = drafts.get(channel, {})
	_edit.text = str(draft.get("body", ""))
	_send.disabled = _edit.text.strip_edges().is_empty()
	if draft.has("send_id"):
		_send.text = "Réessayer"
	_edit.text_changed.connect(func(value: String) -> void:
		drafts[channel] = {"body": value}
		_send.text = ""
		_send.disabled = value.strip_edges().is_empty())
	if remote == null:
		_empty.text = "La messagerie nécessite le mode en ligne."
		_edit.editable = false
		_send.disabled = true
		return
	if channel == "global":
		var picker := ChatMentionPicker.new()
		add_child(picker)
		move_child(picker, _scroll.get_index() + 1)
		picker.setup(remote, _edit)
		picker.visibility_changed.connect(func() -> void: _scroll.visible = not picker.visible)
	remote.chat_connected.connect(_reconnect)
	remote.profiles_changed.connect(_repaint_badges)
	_load("")

func _style(button: Button) -> void:
	ChatSkin.button(button)

func _reconnect() -> void:
	if _loading:
		_catch_up = true
	else:
		_load("after" if _initial else "")

func _load(direction: String) -> void:
	if _loading or remote == null:
		return
	_loading = true
	_older.disabled = true
	var path := channel
	if direction == "after":
		path += "?after=%d" % _page_tail
	elif direction == "before" and not _messages.is_empty():
		path += "?before=%d" % int(_messages.keys().min())
	var r := await remote.chat_request(path)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_loading = false
	_older.disabled = false
	if r.has("error"):
		_notice.text = str(r.error)
		_notice.show()
		_retry_direction = direction
		_older.text = "Réessayer le chargement"
		_older.show()
		return
	_retry_direction = "before"
	_older.text = "Messages précédents"
	if direction != "before" and not r.messages.is_empty():
		_page_tail = maxi(_page_tail, int(r.messages.back().id))
	if direction != "before":
		_events_since_page = 0
	if direction != "after":
		_has_older = bool(r.more)
	_older.visible = _has_older
	if _send.text != "Réessayer":
		_notice.hide()
	_merge(r.messages, direction == "before" and _initial)
	_initial = true
	if _messages.is_empty():
		_empty.text = "Commence la discussion"
	if _catch_up or (direction == "after" and bool(r.more)):
		_catch_up = false
		_reconnect()

func _submit() -> void:
	if remote == null or _sending or _edit.text.strip_edges().is_empty():
		return
	var draft: Dictionary = drafts.get(channel, {}).duplicate()
	draft.body = _edit.text
	if not draft.has("send_id"):
		draft.send_id = GameCommand.new_id()
	drafts[channel] = draft
	_sending = true
	_send.disabled = true
	_edit.editable = false
	var result := await remote.chat_request(channel, draft)
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_sending = false
	_edit.editable = true
	_send.disabled = false
	if result.has("error"):
		_notice.text = str(result.error)
		_notice.show()
		_send.text = "Réessayer"
	else:
		_merge([result.message], false)
		drafts.erase(channel)
		_edit.clear()
		_send.text = ""
		_send.disabled = true
		_notice.hide()

func _is_own(msg: Dictionary) -> bool:
	if msg.has("is_own"):
		return bool(msg.is_own)
	# Compatibilité avec une passerelle antérieure pendant le déploiement.
	return remote.holding_id > 0 and remote.holding_id == int(msg.author_id)

## Message retiré par la modération : il disparaît aussi des écrans ouverts.
func _remove(id: int) -> void:
	if not _messages.has(id):
		return
	var gone: MessageRow = _messages[id]
	_messages.erase(id)
	_unread.erase(id)
	_badges = _badges.filter(func(b: Dictionary) -> bool: return not gone.is_ancestor_of(b.slot))
	_rows.remove_child(gone)
	gone.queue_free()
	var previous: MessageRow
	var keys := _messages.keys()
	keys.sort()
	for key: int in keys:
		var row: MessageRow = _messages[key]
		row.arrange_after(previous)
		previous = row
	if _messages.is_empty():
		_empty.text = "Commence la discussion"
		_empty.show()


func receive(event: Dictionary) -> void:
	if event.type == "chat_removed":
		_remove(int(event.id))
		return
	if event.type in ["chat_read", "chat_mentions_read"]:
		if event.type == "chat_mentions_read" or str(int(event.peer)) == channel:
			for id in event.ids:
				_unread.erase(int(id))
		return
	var msg: Dictionary = event.message
	var target := "global"
	if msg.recipient_id != null:
		target = str(int(msg.recipient_id) if _is_own(msg) else int(msg.author_id))
	if target == channel:
		_merge([msg], false)
		_events_since_page += 1
		if _events_since_page >= 30 and not _loading:
			_reconnect()

var _keyboard_scroll := -1


func follow_keyboard(typing: bool) -> void:
	if typing:
		if _keyboard_scroll == -1:
			_keyboard_scroll = _scroll.scroll_vertical if not _at_bottom() else -2
		_latest.hide()
	elif _keyboard_scroll == -1:
		return
	var anchor := _keyboard_scroll
	if not typing:
		_keyboard_scroll = -1
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if typing or anchor == -2:
		_bottom()
	else:
		_scroll.scroll_vertical = anchor


func _at_bottom() -> bool:
	var bar := _scroll.get_v_scroll_bar()
	return bar.max_value - bar.page - bar.value <= 2.0

func _bottom() -> void:
	_scroll.scroll_vertical = ceili(_scroll.get_v_scroll_bar().max_value)
	_latest.hide()

## Mentions « @pseudo » : même motif que le sélecteur de mentions (ChatMentionPicker).
const MENTION_PATTERN: String = "(?<![\\p{L}\\p{N}_.@-])@[\\p{L}\\p{N}_.-]*[\\p{L}\\p{N}_]"
static var _mention_re: RegEx = null


## Texte d'un message en BBCode : le texte du joueur est neutralisé (« [ » littéral), les mentions passent en gras ;
## celles qui visent `me` (mon pseudo) prennent en plus la couleur d'accent.
static func mention_bbcode(text: String, me: String = "") -> String:
	if _mention_re == null:
		_mention_re = RegEx.create_from_string(MENTION_PATTERN)
	var safe: String = text.replace("[", "[lb]")
	var out := ""
	var at := 0
	for m in _mention_re.search_all(safe):
		var tag: String = m.get_string()
		out += safe.substr(at, m.get_start() - at)
		var mine: bool = me != "" and tag.substr(1).to_lower() == me.to_lower()
		out += ("[b][color=#%s]%s[/color][/b]" % [ChatSkin.GOLD.to_html(false), tag]) if mine else "[b]%s[/b]" % tag
		at = m.get_end()
	return out + safe.substr(at)


func _body_label(text: String) -> RichTextLabel:
	var size := 14
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = false
	body.selection_enabled = false
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE   # le défilement tactile passe à la liste
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = SIZE_EXPAND_FILL
	body.add_theme_font_size_override("normal_font_size", size)
	body.add_theme_font_size_override("bold_font_size", size)
	body.add_theme_font_override("normal_font", UiNight.font(UiNight.POPPINS))
	body.add_theme_font_override("bold_font", UiNight.font(UiNight.SEMI))
	body.add_theme_color_override("default_color", ChatSkin.BODY)
	body.text = mention_bbcode(text, remote.username if remote != null else "")
	return body


class MessageRow extends VBoxContainer:
	var day: String
	var sent_at: int
	var author: int
	var mention: bool
	var divider: HBoxContainer
	var heading: HBoxContainer
	var avatar: Control
	var background: StyleBoxFlat

	func arrange_after(previous: MessageRow) -> void:
		var new_day := previous == null or day != previous.day
		if new_day and divider == null:
			divider = HBoxContainer.new()
			divider.add_theme_constant_override("separation", 8)
			for i in 2:
				var rule := ColorRect.new()
				rule.color = ChatSkin.HAIR
				rule.mouse_filter = MOUSE_FILTER_IGNORE
				rule.custom_minimum_size.y = 1
				rule.size_flags_horizontal = SIZE_EXPAND_FILL
				rule.size_flags_vertical = SIZE_SHRINK_CENTER
				divider.add_child(rule)
				if i == 0:
					var d := day.split("-")
					var title := "Aujourd’hui" if Time.get_date_string_from_system() == day else "%s/%s/%s" % [d[2], d[1], d[0]]
					divider.add_child(ChatSkin.label(title, 12))
			add_child(divider)
			move_child(divider, 0)
		if divider != null:
			divider.visible = new_day
		var continued := not new_day and not mention and author == previous.author and absi(sent_at - previous.sent_at) <= 180
		heading.visible = not continued
		avatar.visible = not continued
		background.content_margin_top = 1 if continued else background.content_margin_bottom


func _message_row(msg: Dictionary, id: int) -> MessageRow:
	var own := _is_own(msg)
	var seconds := int(float(msg.time_ms) / 1000.0)
	var local: Dictionary = Time.get_datetime_dict_from_unix_time(seconds + int(Time.get_time_zone_from_system().bias) * 60)
	var date := "%04d-%02d-%02d" % [local.year, local.month, local.day]
	var author := str(msg.get("author_username", msg.get("author_name", "")))
	var group := MessageRow.new()
	group.add_theme_constant_override("separation", 0)
	group.day = date
	group.sent_at = seconds
	group.author = int(msg.author_id)
	var body := _body_label(str(msg.body))
	var mentioned := not own and (bool(msg.get("mention_unread", false)) or body.text.contains("[b][color="))
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 4)
	pad.add_theme_constant_override("margin_right", 4)
	group.add_child(pad)
	var style := ChatSkin.box(Color(UiNight.GOLD, 0.1) if mentioned else Color.TRANSPARENT, 10, 4, 4 if UiTheme.compact_mode() else 8)
	group.mention = mentioned
	group.background = style
	if mentioned:
		style.border_color = UiNight.GOLD
		style.border_width_left = 3
	var row := ChatSkin.band(pad, style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	row.add_child(col)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	col.add_child(line)
	var side := 27.0 if UiTheme.compact_mode() else 34.0
	var slot := Control.new()
	slot.custom_minimum_size = Vector2(side, side)
	slot.size_flags_vertical = SIZE_SHRINK_CENTER
	group.avatar = slot
	line.add_child(slot)
	_badges.append({"slot": slot, "author": int(msg.author_id), "name": author, "side": side})
	_paint_badge(_badges.back())
	var head := HBoxContainer.new()
	group.heading = head
	head.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(head)
	head.add_theme_constant_override("separation", 6)
	var who := ChatSkin.label(author, 14, ChatSkin.INK, UiNight.SEMI)
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.clip_text = true
	who.size_flags_horizontal = SIZE_EXPAND_FILL
	who.tooltip_text = author
	head.add_child(who)
	if own:
		head.add_child(ChatSkin.label("toi", 12))
	var stamp := ChatSkin.label("%02d:%02d" % [local.hour, local.minute], 12)
	line.alignment = BoxContainer.ALIGNMENT_END
	line.add_child(stamp)
	col.add_child(body)
	if not own and is_instance_valid(remote):
		var report := Button.new()
		ChatSkin.button(report, "quiet", 0)
		report.text="⋯"
		report.tooltip_text="Signaler ou bloquer"
		report.accessibility_name=report.tooltip_text
		report.custom_minimum_size = Vector2(44, 36)
		report.size_flags_vertical=Control.SIZE_SHRINK_BEGIN
		report.add_theme_color_override("font_color",ChatSkin.MUTED)
		report.pressed.connect(preload("res://empire/ui/block_dialog.gd").menu.bind(self,remote,int(msg.author_id),author,id))
		line.add_child(report)
	if bool(msg.get("mention_unread", false)) or (channel != "global" and not own and msg.read_at == null):
		_unread[id] = row
	return group


func _merge(batch: Array, prepend: bool) -> void:
	if batch.is_empty():
		return
	var follow := not prepend and (_at_bottom() or not _initial)
	var old_anchor: Control
	var anchor_y := 0.0
	if prepend:
		for row in _rows.get_children():
			if row.visible and row.get_global_rect().end.y > _scroll.global_position.y:
				old_anchor = row
				anchor_y = (_scroll.get_global_transform().affine_inverse() * row.global_position).y
				break
	var added := false
	for msg: Dictionary in batch:
		var id := int(msg.id)
		if _messages.has(id):
			continue
		var group := _message_row(msg, id)
		_rows.add_child(group)
		_messages[id] = group
		added = true
	if not added:
		return
	_empty.hide()
	var keys := _messages.keys()
	keys.sort()
	var previous: MessageRow
	for i in keys.size():
		var group: MessageRow = _messages[keys[i]]
		_rows.move_child(group, i)
		group.arrange_after(previous)
		previous = group
	_positioning += 1
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	if is_instance_valid(old_anchor):
		_scroll.scroll_vertical += roundi((_scroll.get_global_transform().affine_inverse() * old_anchor.global_position).y - anchor_y)
	elif follow:
		_bottom()
	else:
		_latest.show()
	_positioning -= 1

## Avatar du joueur `author` (profil public, ou compte pour soi) dans sa pastille.
func _avatar_of(author: int) -> int:
	if remote == null:
		return 0
	if author == remote.holding_id:
		return AvatarAtlas.index_in(remote.account)
	return AvatarAtlas.index_in(remote.profiles.get(author, {}))


func _paint_badge(entry: Dictionary) -> void:
	var slot: Control = entry["slot"]
	if not is_instance_valid(slot):
		return
	for c in slot.get_children():
		slot.remove_child(c)
		c.queue_free()
	slot.add_child(AvatarAtlas.badge(_avatar_of(int(entry["author"])), str(entry["name"]), float(entry["side"])))


func _repaint_badges() -> void:
	for entry: Dictionary in _badges:
		_paint_badge(entry)


func _process(dt: float) -> void:
	if remote == null or not _scroll.is_visible_in_tree() or not _initial or _positioning > 0:
		return
	if _at_bottom():
		_latest.hide()
	_read_timer -= dt
	if _read_timer > 0 or _reading or _unread.is_empty() or not get_window().has_focus():
		return
	_read_timer = 0.25
	var visible_ids := []
	var area := _scroll.get_global_rect()
	for id in _unread:
		if area.intersects((_unread[id] as Control).get_global_rect()):
			visible_ids.append(id)
		if visible_ids.size() == 100:
			break
	if visible_ids.is_empty():
		return
	_reading = true
	var result := await remote.chat_request(channel + "/read", {"ids": visible_ids})
	_reading = false
	if not result.has("error"):
		for id in visible_ids:
			_unread.erase(id)
