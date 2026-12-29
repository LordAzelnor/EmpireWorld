class_name InfoPanel
extends Control
## Fenêtre que le jeu garde ouverte, une seule à la fois. Seule, c'est une petite fenêtre (devis, confirmation) dont main.gd remplit
## `dialog`, ou le classement ; le profil, les paramètres et la boutique s'appuient aussi dessus. Aucun état de jeu ici.

signal closed()
signal setting_changed(key: String, value: Variant)
signal action_pressed(id: String)

var ranking: RankingView
var dialog: NightDialog

var _scroll: ScrollContainer


func _init(title: String = "", standard_layout: bool = true) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not standard_layout:
		return
	if title == "Classement":
		ranking = RankingView.new()
		add_child(ranking)
		ranking.action_pressed.connect(action_pressed.emit)
		ranking.closed.connect(closed.emit)
		return
	dialog = NightDialog.new(title, "", 440.0)
	add_child(dialog)
	dialog.dismissed.connect(closed.emit)


func title_text() -> String:
	return "Classement" if ranking != null else dialog.title_text()


func show_profile(section: Dictionary) -> void:
	ranking.show_profile(section)


func show_ranking(metrics: Array, current: String, rows: Array) -> void:
	ranking.show_ranking(metrics, current, rows)
