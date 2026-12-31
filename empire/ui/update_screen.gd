class_name UpdateScreen
extends CanvasLayer
## « Mise à jour nécessaire » : le serveur refuse cette version du jeu. L'écran couvre tout et reste jusqu'à la nouvelle version.
## Android ouvre la fiche Google Play de l'application installée, le web recharge la page, l'ordinateur n'a que « Réessayer ».

var dialog: NightDialog
var opener: Callable = OS.shell_open   # remplacé par les tests


func _init() -> void:
	layer = 120


func _ready() -> void:
	var base := ColorRect.new()
	base.color = Color("#0c1a28")
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(base)
	dialog = NightDialog.new("Mise à jour nécessaire", "", 520.0, _fill)
	add_child(dialog)
	dialog.close_button.hide()


func _fill(box: NightDialog) -> void:
	box.body.add_child(NightKit.paragraph("Cette version du jeu ne peut plus rejoindre le monde. Installe la dernière version pour reprendre ta partie : elle t’attend sur le serveur.", 16.0 * box.k))
	box.add_action("Réessayer", "neutral", func() -> void: get_tree().reload_current_scene())
	if OS.has_feature("web"):
		box.add_action("Recharger le jeu", "gold", func() -> void: JavaScriptBridge.eval("location.reload()"))
	elif store_url() != "":
		box.add_action("Ouvrir Google Play", "gold", func() -> void: opener.call(store_url()))


## Fiche de l'application installée. L'identifiant vient du téléphone : aucun nom à tenir à jour ici.
static func store_url() -> String:
	if not Engine.has_singleton("AndroidRuntime"):
		return ""
	return "https://play.google.com/store/apps/details?id=" + str(Engine.get_singleton("AndroidRuntime").getActivity().getPackageName())
