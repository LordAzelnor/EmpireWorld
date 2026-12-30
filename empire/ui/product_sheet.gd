class_name ProductSheet
extends VBoxContainer
## Fiche d'un produit à vendre : au marché ou en rayon (avec la raison si ce n'est pas possible), quantité, prix à l'unité, puis ce
## que la vente rapporte. Affichage pur : les données viennent de main.gd (`_product_sale_info`) ; la saisie vit dans `_draft`, un
## dictionnaire gardé par l'appelant. Les actions sont dans `foot`. `asked` porte le nom du signal que l'appelant relaie.

signal asked(kind: String, args: Array)

var foot := VBoxContainer.new()
var _k := 1.0
var _info: Dictionary = {}
var _draft: Dictionary = {}
var _lock: Dictionary = {}
var _flow_link := true
var _key := []
var _quantity: NightKit.Stepper
var _price: NightKit.Stepper
var _qty_edit: LineEdit
var _unit_edit: LineEdit
var _stock: Label
var _facts := {}
var _hint: Label
var _err: Label
var _go: Button


## Prix saisi (« 0,65 », « 0.65 », « 1 », « 1,5 ducat ») → centimes entiers ; -1 si invalide (jamais de flottant d'argent).
static func parse_cents(text: String) -> int:
	var s := text.strip_edges().to_lower().trim_suffix("ducats").trim_suffix("ducat").trim_suffix("$")
	s = s.replace(" ", "").replace(Money.NBSP, "").replace("\u202f", "").replace(",", ".")
	if s == "":
		return -1
	var parts: PackedStringArray = s.split(".")
	if parts.size() > 2 or parts[0].length() > 15 or not parts[0].is_valid_int() or parts[0].begins_with("-") or parts[0].begins_with("+"):
		return -1
	var frac: String = parts[1] if parts.size() == 2 else ""
	if frac.length() > 2 or (frac != "" and not frac.is_valid_int()) or frac.begins_with("-") or frac.begins_with("+"):
		return -1
	if frac.length() == 1:
		frac += "0"
	return int(parts[0]) * 100 + (int(frac) if frac != "" else 0)


static func cents_text(cents: int) -> String:
	return "%d,%02d" % [cents / 100, cents % 100]


## `lock` : {parcel_id, building_id, line} quand le joueur arrive d'un rayon précis : ce rayon est imposé.
func setup(info: Dictionary, draft: Dictionary, lock: Dictionary = {}, flow_link := false) -> void:
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)
	foot.size_flags_horizontal = SIZE_EXPAND_FILL
	_draft = draft
	_lock = lock
	_flow_link = flow_link
	_info = info
	if str(_draft.get("pid", "")) != str(info["id"]):
		_draft.clear()
		_draft["pid"] = str(info["id"])
	if not _lock.is_empty():
		_draft["chan"] = "shelf"
	elif not _draft.has("chan"):
		_draft["chan"] = "market" if bool(_channel("market")["ok"]) or not bool(_channel("shelf")["ok"]) else "shelf"
	refresh(info)


## Données à jour, sans toucher à la saisie. La fiche n'est refaite que si ce qu'elle propose change.
func refresh(info: Dictionary) -> void:
	_info = info
	if not _draft.has("qty"):
		_draft["qty"] = str(maxi(1, roundi(int(info["stock"]) * 0.5))) if int(info["stock"]) > 0 else ""
	if not _draft.has("unit"):
		_draft["unit"] = cents_text(int(info["ref_cents"]))
	var key := [UiNight.unit(), _draft.chan, _draft.get("target", ""), int(info.stock) > 0]
	for channel: Dictionary in info.channels:
		key.append([channel.ok, channel.reason, channel.get("targets", []).map(func(target: Dictionary) -> Array: return [target.building_id, target.line, target.free])])
	if key != _key:
		_build()
		key[2] = _draft.get("target", "")
		_key = key
	_update()


func _channel(id: String) -> Dictionary:
	for channel: Dictionary in _info["channels"]:
		if str(channel["id"]) == id:
			return channel
	return {"id": id, "ok": false, "reason": "", "name": id}


func _shelf() -> bool:
	return str(_draft["chan"]) == "shelf"


static func _target_key(target: Dictionary) -> String:
	return "%d:%d" % [int(target["building_id"]), int(target["line"])]


## Rayon choisi, ou {} s'il n'est plus libre.
func _target() -> Dictionary:
	for target: Dictionary in _channel("shelf").get("targets", []):
		if _target_key(target) == str(_draft.get("target", "")) and bool(target["free"]):
			return target
	return {}


func _most() -> int:
	var stock := maxi(int(_info["stock"]), 0)
	if not _shelf():
		return stock
	var room := mini(stock, int(_target().get("capacity_free", 0)))
	return mini(room, OrderDialog.max_qty_energy(_target(), int(_info.energy_milli))) if room > 0 else 0


# --- Mise en place -------------------------------------------------------------------------------------------

func _build() -> void:
	_k = UiNight.unit()
	NightWindow.clear_box(self)
	NightWindow.clear_box(foot)
	foot.add_theme_constant_override("separation", roundi(NightKit.px(10.0, 6.0) * _k))
	_quantity = null
	_price = null
	_qty_edit = null
	_unit_edit = null
	_facts = {}
	_go = null
	var medal := NightMedallion.make(NightKit.px(96.0, 52.0) * _k, 0.0, _k)
	medal.show_product(ParcelArtCatalog.texture(str(_info.id)))
	var hero := NightKit.hero(_k, medal, str(_info.name), " ")
	_stock = hero.find_child("Detail", true, false)
	add_child(hero)
	add_child(NightKit.gap(NightKit.px(14.0, 6.0) * _k))
	var channels := HBoxContainer.new()
	channels.add_theme_constant_override("separation", roundi(8.0 * _k))
	add_child(channels)
	for entry: Array in [["market", "Au marché"], ["shelf", "En rayon"]]:
		var pill := NightKit.pill(_k, entry[1], _draft.chan == entry[0], func() -> void:
			_draft["chan"] = entry[0]
			refresh(_info))
		pill.size_flags_horizontal = SIZE_EXPAND_FILL
		pill.disabled = not _lock.is_empty() and entry[0] == "market"
		channels.add_child(pill)
	add_child(NightKit.gap(NightKit.px(12.0, 8.0) * _k))
	var channel := _channel(str(_draft["chan"]))
	_err = NightKit.paragraph("", NightKit.px(14.0, 12.0) * _k, UiNight.ALERT)
	_err.name = "Error"
	foot.add_child(_err)
	if not bool(channel["ok"]) or int(_info.stock) <= 0:
		var why := "Tout ton stock est déjà en vente ou épuisé." if int(_info.stock) <= 0 else str(channel["reason"])
		add_child(NightKit.paragraph(why, NightKit.px(15.0, 13.0) * _k, UiNight.SOFT))
	else:
		_build_form(channel)
	_go = UiNight.button("", "gold", _k, _submit)
	_go.name = "Sell"
	_go.clip_text = true
	_go.custom_minimum_size.y = NightKit.px(54.0, 46.0) * _k
	_go.set_meta("tut", "publish")
	foot.add_child(_go)
	if _flow_link:
		var way := NightKit.link(_k, "Voir le parcours de ce produit", asked.emit.bind("flow", [str(_info["id"])]))
		way.size_flags_horizontal = SIZE_SHRINK_BEGIN
		add_child(way)


func _build_form(channel: Dictionary) -> void:
	if _shelf():
		_build_targets(channel["targets"])
	_quantity = NightKit.Stepper.new(_k, "Quantité" if UiNight.phone() else "Quantité à vendre", NightKit.px(38.0, 24.0), true)
	_qty_edit = _quantity.field
	_quantity.edited.connect(_set_qty)
	_quantity.stepped.connect(func(way: int) -> void: _set_qty(str(clampi(int(_draft["qty"]) + way, 1, maxi(_most(), 1)))))
	add_child(_quantity)
	add_child(NightKit.gap(NightKit.px(6.0, 0.0) * _k))
	var fast := []
	for part: Array in [["¼", 0.25], ["½", 0.5], ["¾", 0.75], ["Max", 1.0]]:
		fast.append([part[0], func() -> void: _set_qty(str(maxi(1, roundi(_most() * float(part[1]))) if _most() > 0 else 0))])
	add_child(NightKit.shortcuts(_k, fast))
	add_child(NightKit.gap(NightKit.px(12.0, 4.0) * _k))
	_price = NightKit.Stepper.new(_k, "Prix à l’unité", NightKit.px(30.0, 22.0), false)
	_unit_edit = _price.field
	_unit_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	_price.edited.connect(_set_unit)
	_price.stepped.connect(func(way: int) -> void: _set_unit(cents_text(maxi(maxi(parse_cents(str(_draft["unit"])), 0) + way * maxi(1, roundi(int(_info["ref_cents"]) / 100.0)), 1))))
	add_child(_price)
	_hint = NightKit.paragraph("", NightKit.px(14.0, 12.0) * _k)
	var row := HBoxContainer.new()
	_hint.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(_hint)
	row.add_child(NightKit.link(_k, "Au cours", func() -> void: _set_unit(cents_text(int(_info["ref_cents"])))))
	add_child(row)
	add_child(NightKit.gap(NightKit.px(8.0, 2.0) * _k))
	var facts := NightKit.Facts.new(_k)
	add_child(facts)
	_facts.net = facts.add("Tu reçois", "–", UiNight.GOLD_LIGHT, NightKit.DUCAT)
	if _shelf():
		_facts.energy = facts.add("Énergie", "–")
	_facts.rest = facts.add("Restera en stock", "–")
	_facts.pace = facts.add("Cadence", "–", UiNight.TEXT, null, "par heure")
	_facts.time = facts.add("Tout vendu en", "–")
	_facts.gross = facts.add("Montant brut", "–", UiNight.TEXT, NightKit.DUCAT)
	_facts.fees = facts.add("Bonus du commerce" if _shelf() else "Frais de vente", "–", UiNight.TEXT, NightKit.DUCAT)
	if _shelf():
		_facts.room = facts.add("Place libre dans ce commerce", "–")
	add_child(NightKit.gap(8.0 * _k))
	add_child(NightKit.paragraph(str(channel.help), NightKit.px(14.0, 12.0) * _k))
	var holders := str(_info.get("holders_text", ""))
	if not holders.is_empty():
		add_child(NightKit.gap(4.0 * _k))
		add_child(NightKit.paragraph("Dans tes entrepôts : %s" % holders, NightKit.px(14.0, 12.0) * _k))


## Rayon où vendre : le premier libre est proposé, les occupés sont fermés.
func _build_targets(targets: Array) -> void:
	if not _lock.is_empty():
		targets = targets.filter(func(target: Dictionary) -> bool: return int(target["building_id"]) == int(_lock["building_id"]) and int(target["line"]) == int(_lock["line"]))
	if _target().is_empty():
		_draft["target"] = ""
		for target: Dictionary in targets:
			if bool(target["free"]) and _draft["target"] == "":
				_draft["target"] = _target_key(target)
	var entries := targets.map(func(target: Dictionary) -> Array: return [_target_key(target), str(target["label"]).replace(" · ", ", ") + ("" if bool(target["free"]) else ", occupé"), not bool(target["free"])])
	var pick := NightKit.options(_k, entries, str(_draft["target"]), func(id: String) -> void:
		_draft["target"] = id
		refresh(_info))
	pick.name = "Target"
	pick.accessibility_name = "Rayon"
	pick.disabled = entries.size() < 2
	add_child(pick)
	add_child(NightKit.gap(NightKit.px(12.0, 6.0) * _k))


func _set_qty(text: String) -> void:
	_draft["qty"] = text
	_update()


func _set_unit(text: String) -> void:
	_draft["unit"] = text
	_update()


# --- Calcul ----------------------------------------------------------------------------------------------------

## Valide la saisie (stock, capacité, prix). Rend {ok, msg, why (mots du bouton), qty, unit, target}.
func validate() -> Dictionary:
	var channel := _channel(str(_draft["chan"]))
	if int(_info["stock"]) <= 0:
		return {"ok": false, "msg": "", "why": "Rien en stock"}
	if not bool(channel.ok):
		return {"ok": false, "msg": "", "why": ("Pas de rayon libre" if bool(channel.compatible) else "Ne se vend pas en rayon") if _shelf() else "Trop d’annonces"}
	var target := _target()
	if _shelf() and target.is_empty():
		return {"ok": false, "msg": "Choisis un rayon libre.", "why": "Choisis un rayon"}
	var typed := str(_draft.get("qty", "")).strip_edges()
	if not typed.is_valid_int() or int(typed) <= 0:
		return {"ok": false, "msg": "Écris une quantité : un nombre entier, au moins 1.", "why": "Choisis une quantité"}
	var qty := int(typed)
	if _shelf() and qty > _most() and _most() < mini(int(_info.stock), int(target.capacity_free)):
		return {"ok": false, "msg": "Énergie insuffisante : %s au maximum." % Money.grouped(_most()) if _most() > 0 else "Ton énergie se recharge toute seule : reviens un peu plus tard.", "why": "Baisse la quantité" if _most() > 0 else "Énergie insuffisante"}
	if qty > _most():
		return {"ok": false, "msg": "%s au maximum." % Money.grouped(_most()), "why": "Baisse la quantité"}
	var unit := parse_cents(str(_draft.get("unit", "")))
	if unit < 1:
		return {"ok": false, "msg": "Écris un prix en ducats, avec 2 décimales au plus (0,65 par exemple).", "why": "Choisis un prix"}
	if unit > int(_info["max_unit"]):
		return {"ok": false, "msg": "Prix trop élevé : %s au maximum." % Money.format_short(int(_info["max_unit"])), "why": "Baisse le prix"}
	if _shelf():
		var rate := int(target["base_rate_milli"]) * _speed_pm(unit * 1000 / maxi(int(target["tol_ref_cents"]), 1)) / 1000
		var longest := int(_info.get("max_hours", 24)) * 1000
		if rate > 0 and int(ceil(float(qty) * 1000000.0 / float(rate))) > longest:
			return {"ok": false, "msg": "Trop long (%s au plus) : %s au maximum." % [OrderDialog.real_text(longest, _tick_s()), Money.grouped(longest * rate / 1000000)], "why": "Baisse la quantité"}
	return {"ok": true, "msg": "", "why": "", "qty": qty, "unit": unit, "target": target}


func _tick_s() -> float:
	return float(_info.get("tick_s", GameTime.SECONDS_PER_GAME_HOUR))


## Facteur de vitesse (‰) selon l'écart de prix : même table que le moteur (sales.json), fournie par main.gd.
func _speed_pm(ratio_permille: int) -> int:
	for step: Array in _info.get("speed_steps", []):
		if ratio_permille <= int(step[0]):
			return int(step[1])
	return 0


func _update() -> void:
	if _go == null:
		return
	var reserved := int(_info.reserved_market) + int(_info.reserved_shelf)
	_stock.text = "%s en stock%s" % [Money.grouped(int(_info.stock)), ", %s en vente" % Money.grouped(reserved) if reserved > 0 else ""]
	var r := validate()
	var pending := bool(_info.get("pending", false))
	if _quantity != null:
		var typed := str(_draft["qty"]).strip_edges()
		_quantity.show_text(str(_draft["qty"]), int(typed) if typed.is_valid_int() else -1, _most())
		_quantity.note("jusqu’à %s" % Money.grouped(_most()))
		_show_result(r)
	var error := str(_info.get("error", ""))
	_err.text = error if not error.is_empty() else str(r["msg"])
	_err.visible = not _err.text.is_empty()
	_go.disabled = not bool(r["ok"]) or pending
	if pending:
		_go.text = "Envoi en cours…"
	elif bool(r["ok"]):
		_go.text = "Mettre %s %s" % [ActivityFeed.amount(int(r["qty"]), str(_info["name"])), "en rayon" if _shelf() else "au marché"]
	else:
		_go.text = str(r["why"])


func _show_result(r: Dictionary) -> void:
	var ref := maxi(int(_info["ref_cents"]), 1)
	var unit := parse_cents(str(_draft["unit"]))
	var gap := roundi((float(unit) / ref - 1.0) * 100.0)
	_price.show_text(str(_draft["unit"]))
	_price.note("cours %s" % cents_text(ref))
	_price.show_tail("" if unit < 1 else ("au cours" if gap == 0 else "%s%d %%" % ["+" if gap > 0 else "−", absi(gap)]), UiNight.SOFT if gap == 0 else (UiNight.SELL if gap > 0 else UiNight.MAKE))
	if _facts.has("room"):
		_facts.room.text = Money.grouped(int(_target().get("capacity_free", 0)))
	_hint.text = ""
	if not bool(r["ok"]):
		for id: String in ["net", "rest", "pace", "time", "gross", "fees", "energy"]:
			if _facts.has(id):
				_facts[id].text = "–"
		return
	var rate: int
	var gross := int(r["qty"]) * int(r["unit"])
	var net: int
	if _shelf():
		var target: Dictionary = r["target"]
		rate = int(target["base_rate_milli"]) * _speed_pm(unit * 1000 / maxi(int(target["tol_ref_cents"]), 1)) / 1000
		net = gross * int(target["revenue_permille"]) / 1000
		_facts.energy.text = "%s sur %s" % [OrderDialog.energy_text(OrderDialog.energy_milli(target, int(r.qty))), Money.grouped(int(_info.energy_milli) / 1000)]
		_hint.text = "Bonus de vente compris."
	else:
		rate = int(_info["market_flow_milli"]) * int(_info["market_quality"]) / 1000 * _speed_pm(unit * 1000 / ref) / 1000
		net = int(TradeRules.settlement(get_node("/root/DataRegistry").ruleset, gross).credit)
		var chance := ListingRules.npc_chance_permille(unit * 1000 / ref)
		_hint.text = "Se vendra très vite." if chance >= 600 else ("Se vendra vite." if chance >= 330 else ("Vente moyenne." if chance >= 140 else ("Vente lente." if chance > 0 else "Trop cher.")))
	_facts.net.text = Money.amount(net)
	_facts.gross.text = Money.amount(gross)
	_facts.fees.text = "%s%s" % ["+" if net > gross else ("−" if net < gross else ""), Money.amount(absi(net - gross))]
	_facts.rest.text = Money.grouped(int(_info["stock"]) - int(r["qty"]))
	_facts.pace.text = OrderDialog.rate_text(rate)
	_facts.time.text = OrderDialog.real_text(int(ceil(float(int(r["qty"])) * 1000000.0 / float(rate))), _tick_s()) if rate > 0 else "–"
	if rate <= 0:
		_hint.text = "À ce prix, personne n’achète."
	_hint.add_theme_color_override("font_color", UiNight.SOFT if rate > 0 else UiNight.ALERT)


func _submit() -> void:
	if bool(_info.get("pending", false)) or _go.disabled:
		return
	var r := validate()
	if not bool(r["ok"]):
		_update()
		return
	if _shelf():
		var target: Dictionary = r["target"]
		asked.emit("shelve_pressed", [str(_info["id"]), int(target["parcel_id"]), int(target["building_id"]), int(target["line"]), int(r["qty"]), int(r["unit"])])
	else:
		asked.emit("publish_pressed", [str(_info["id"]), int(r["qty"]), int(r["unit"])])
