class_name EnergyPopup
extends NightPopup
## Petite fenêtre « Énergie », ancrée au compteur de la barre du haut : réserve, recharge et temps avant le plein.

signal navigate(action: String)

var _solar: Label
var _free: Label
var _energy := {}                 # {now, cap, regen} en millièmes
var _meter: NightKit.Meter
var _pace: Label
var _full: Label


func _init(energy: Dictionary, anchor: Control, hud: Hud) -> void:
	super("Énergie", 400.0, anchor, hud)
	_energy = energy


func _fill(k: float) -> void:
	_meter = NightKit.Meter.new(NightKit.px(8.0, 7.0) * k, UiNight.GOLD_LIGHT)
	body.add_child(_meter)
	body.add_child(NightKit.gap(NightKit.px(10.0, 6.0) * k))
	var facts := NightKit.Facts.new(k)
	body.add_child(facts)
	_pace = facts.add("Recharge naturelle / h", "")
	_solar = facts.add("Production solaire / h", "")
	_free = facts.add("Dont solaire revendable", "", UiNight.GOLD_LIGHT)
	_full = facts.add("Réserve pleine", "")
	body.add_child(NightKit.gap(NightKit.px(10.0, 6.0) * k))
	var actions := HBoxContainer.new()
	body.add_child(actions)
	for action: Array in [["Acheter","buy"],["Vendre","sell"]]:
		var button := UiNight.button(action[0], "gold" if action[1] == "buy" else "dark", k, _go.bind(action[1]))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 44*k
		actions.add_child(button)
	var solar := UiNight.button("Centrale solaire", "dark", k, _go.bind("solar"))
	solar.custom_minimum_size.y = 44*k
	body.add_child(solar)
	body.add_child(NightKit.paragraph("La réserve est commune. Les apports sont versés chaque heure de jeu, le solaire en premier. Une annulation rend la part inutilisée dans la limite du plafond.", NightKit.px(15.0, 13.0) * k))
	refresh(_energy)


func _go(action: String) -> void:
	close()
	navigate.emit(action)


func refresh(energy: Dictionary) -> void:
	_energy = energy
	var now := int(energy.now)
	var cap := int(energy.cap)
	var regen := int(energy.regen) + int(energy.get("solar",0))
	set_subtitle("%s sur %s" % [Money.grouped(now / 1000), Money.grouped(cap / 1000)])
	_meter.show_part(float(now) / maxf(cap, 1.0))
	_pace.text = "+" + EnergyRules.exact_amount(energy.regen)
	_solar.text = "+" + EnergyRules.exact_amount(energy.get("solar",0))
	_free.text = Money.grouped(int(energy.get("green",0))/1000)
	_full.text = "oui" if now >= cap else ("dans %s" % ActivityFeed.short((cap - now) * 3600.0 / regen) if regen > 0 else "–")
