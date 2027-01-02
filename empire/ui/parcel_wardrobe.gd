extends RefCounted
## Aperçu dans la Boutique. La scène est celle des visites, les commandes
## et les droits restent dans l'autorité. Le devis n'est jamais implicite.
const Social := preload("res://empire/ui/social_parcels.gd")

signal requested(payload: Dictionary)
signal review(offer: Dictionary)
signal changed()
signal back()
signal confirm_all()

var plots := {}
var scope := ""
var pid := -1
var skin := ""
var active := false
var direct := false
var pending := false
var warning := ""


func enter(parcel_id: int, selected: String, from_plot: bool) -> void:
	if plots.is_empty():
		return
	pid = parcel_id if plots.has(parcel_id) else int(plots.keys()[0])
	skin = selected
	active = true
	direct = from_plot
	warning = ""
	changed.emit()


func update(land: Dictionary, holdings: String) -> bool:
	if plots == land and scope == holdings:
		return false
	plots = land
	scope = holdings
	if not plots.has(pid):
		if active:
			warning = "Tes parcelles ont changé. Vérifie le terrain choisi."
		pid = -1 if plots.is_empty() else int(plots.keys()[0])
	return true


func _pick(choice: String) -> void:
	skin = choice
	warning = ""
	changed.emit()


func _step(by: int) -> void:
	var ids := plots.keys()
	pid = int(ids[posmod(ids.find(pid) + by, ids.size())])
	warning = ""
	changed.emit()


func draw(w: NightWindow, offers: Array, owned: Array) -> void:
	w.setup("Apparence", "")
	w.split(true)
	w.clear()
	var k := w.k
	if not plots.has(pid):
		w.left.add_child(NightKit.empty(k, "pin", "Aucune parcelle", "Achète une parcelle pour y appliquer un skin.", UiNight.button("Retour","neutral",k,back.emit)))
		return
	var current: Dictionary = plots[pid]
	var nav := HBoxContainer.new()
	w.left.add_child(nav)
	if plots.size() > 1:
		var previous := UiNight.button("‹", "neutral", k, _step.bind(-1))
		previous.name = "PreviousPlot"
		previous.custom_minimum_size.x = 44 * k
		previous.accessibility_name = "Parcelle précédente"
		nav.add_child(previous)
	var title := NightKit.line("%s · n° %d · niv. %d" % [str(current.title).get_slice(" · ",0), pid, current.level], NightKit.px(18.0,13.0) * k, UiNight.TEXT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.tooltip_text = str(current.title)
	title.custom_minimum_size.y = 44 * k
	nav.add_child(title)
	if plots.size() > 1:
		var next := UiNight.button("›", "neutral", k, _step.bind(1))
		next.name = "NextPlot"
		next.custom_minimum_size.x = 44 * k
		next.accessibility_name = "Parcelle suivante"
		nav.add_child(next)
	var scene := Social._board(current.merged({"skin":skin}, true), 0.0)
	scene.name = "SkinPreview"
	w.left.add_child(scene)
	var selected := {}
	for item: Dictionary in offers:
		var choice := str(item.id)
		var worn: bool = current.skin == choice
		var known := choice.is_empty() or choice in owned
		var status := "Équipé ici" if worn else ("Possédé" if known else "À acheter")
		if w.side.get_child_count() > 0:
			w.side.add_child(NightKit.gap(4.0 * k))
		var action := UiNight.button(item.name + " · " + status, "neutral", k, _pick.bind(choice))
		if choice == skin:
			action.add_theme_color_override("font_color", UiNight.GOLD_LIGHT)
			action.add_theme_stylebox_override("normal", UiNight.focus(k, 10.0 * k))
		action.add_theme_font_size_override("font_size", roundi(NightKit.px(16.0,12.0) * k))
		action.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		action.name = "Look_" + ("original" if choice.is_empty() else choice)
		action.disabled = pending
		w.side.add_child(action)
		if choice == skin:
			selected = item
			_reveal.call_deferred(action, w._side_scroll)
	if not warning.is_empty():
		w.foot.add_child(NightKit.paragraph(warning, NightKit.px(14.0,12.0)*k, UiNight.ALERT))
	if selected.is_empty():
		w.foot.add_child(NightKit.paragraph("Cette apparence n’est plus disponible.", NightKit.px(15.0,13.0)*k,UiNight.ALERT))
		return
	var mine := skin.is_empty() or skin in owned
	if not mine:
		var buy := UiNight.button("Acheter · " + selected.price, "gold", k, review.emit.bind(selected.offer))
		buy.name = "BuyLook"
		buy.disabled = pending or selected.get("blocked",false)
		w.foot.add_child(buy)
		return
	var one := UiNight.button("Appliquer à cette parcelle", "gold", k, apply_here)
	one.name = "ApplyHere"
	one.add_theme_font_size_override("font_size", roundi(NightKit.px(17.0,14.0)*k))
	one.disabled = pending or skin == current.skin
	w.foot.add_child(one)
	if plots.size() > 1:
		var all := NightKit.link(k,"Appliquer à mes %d parcelles" % plots.size(), confirm_all.emit)
		all.name = "ApplyAll"
		all.disabled = pending or plots.values().all(func(p): return p.skin == skin)
		w.foot.add_child(all)


## À l’ouverture depuis une offre, afficher le choix même si le tiroir est court.
func _reveal(action: Button, scroll: ScrollContainer) -> void:
	if is_instance_valid(action) and action.is_inside_tree() and is_instance_valid(scroll):
		scroll.ensure_control_visible(action)


func apply_here() -> void:
	if pending or not plots.has(pid):
		return
	var current: Dictionary = plots[pid]
	_send({"parcel_id":pid,"skin":skin,"epoch":current.epoch,"previous":current.skin})


func _send(payload: Dictionary) -> void:
	if pending:
		return
	pending = true
	warning = ""
	changed.emit()
	requested.emit(payload)


func result(message: String) -> void:
	pending = false
	warning = message
	changed.emit()
