class_name EnergyPopup
extends NightPopup
## Petite fenêtre « Énergie », ancrée au compteur de la barre du haut : réserve, recharge et temps avant le plein.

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
	_pace = facts.add("Recharge", "", UiNight.TEXT, null, "par heure")
	_full = facts.add("Réserve pleine", "")
	body.add_child(NightKit.gap(NightKit.px(10.0, 6.0) * k))
	body.add_child(NightKit.paragraph("Une production, une mise en rayon ou une livraison prend toute son énergie au lancement. Si tu l’arrêtes, la part non utilisée revient.", NightKit.px(15.0, 13.0) * k))
	refresh(_energy)


func refresh(energy: Dictionary) -> void:
	_energy = energy
	var now := int(energy.now)
	var cap := int(energy.cap)
	var regen := int(energy.regen)
	set_subtitle("%s sur %s" % [Money.grouped(now / 1000), Money.grouped(cap / 1000)])
	_meter.show_part(float(now) / maxf(cap, 1.0))
	_pace.text = "+" + ("%.1f" % (regen / 1000.0)).replace(".", ",")
	_full.text = "oui" if now >= cap else ("dans %s" % ActivityFeed.short((cap - now) * 3600.0 / regen) if regen > 0 else "–")
