class_name ListTools
extends HBoxContainer
## Outils d'une liste : recherche, catégorie et tri. Le choix vit dans `state`, un dictionnaire gardé par l'écran :
## {query, category, sort, down}. `apply` filtre et trie.

signal changed()

var state := {}
var search: LineEdit
var category: OptionButton
var order: OptionButton


static func fresh(sort := "", down := false) -> Dictionary:
	return {"query": "", "category": "", "sort": sort, "down": down}


## `categories` : [[id, texte], …] ; `sorts` : [[clé, texte], …], la clé commence par « - » pour un tri décroissant.
func _init(k: float, kept: Dictionary, hint: String, categories: Array, sorts: Array) -> void:
	state = kept
	size_flags_horizontal = SIZE_EXPAND_FILL
	add_theme_constant_override("separation", roundi(NightKit.px(10.0, 6.0) * k))
	search = NightKit.field(k, str(kept.query), hint)
	search.name = "Search"
	search.accessibility_name = hint
	search.clear_button_enabled = true
	search.custom_minimum_size.y = NightKit.px(40.0, 44.0) * k
	search.size_flags_stretch_ratio = 1.2
	search.text_changed.connect(func(text: String) -> void:
		state.query = text
		changed.emit())
	add_child(search)
	if categories.size() > 1:
		if not categories.any(func(entry: Array) -> bool: return entry[0] == kept.category):
			kept.category = ""
		category = NightKit.options(k, categories, str(kept.category), func(id: String) -> void:
			state.category = id
			changed.emit())
		category.name = "Category"
		category.accessibility_name = "Catégorie"
		add_child(category)
	if sorts.is_empty():
		return
	order = NightKit.options(k, sorts, _sort_id(str(kept.sort), bool(kept.down)), func(id: String) -> void:
		state.sort = id.trim_prefix("-")
		state.down = id.begins_with("-")
		changed.emit())
	order.name = "Sort"
	order.accessibility_name = "Trier par"
	add_child(order)


static func _sort_id(key: String, down: bool) -> String:
	return ("-" if down else "") + key


## `words` : texte cherché d'un élément ; `belongs(élément, catégorie)` : vrai s'il est dans la catégorie.
static func apply(items: Array, kept: Dictionary, words: Callable, belongs: Callable) -> Array:
	var asked := SearchRules.norm(str(kept.query))
	var found := items.filter(func(item: Dictionary) -> bool:
		return (str(kept.category).is_empty() or belongs.call(item, str(kept.category))) and (asked.is_empty() or SearchRules.matches(SearchRules.norm(words.call(item)), asked)))
	var key := str(kept.sort)
	if not key.is_empty():
		found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var first: Variant = a.get(key, 0)
			var second: Variant = b.get(key, 0)
			if first == second:
				return str(a.get("name", "")).naturalnocasecmp_to(str(b.get("name", ""))) < 0
			if first is String:
				return str(first).naturalnocasecmp_to(str(second)) < 0 if not kept.down else str(first).naturalnocasecmp_to(str(second)) > 0
			return first > second if kept.down else first < second)
	return found


static func filtering(kept: Dictionary) -> bool:
	return not str(kept.query).strip_edges().is_empty() or not str(kept.category).is_empty()
