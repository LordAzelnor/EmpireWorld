class_name SearchRules
extends RefCounted
## Recherche locale du HUD (fonctions pures, testables). Quatre familles de résultats :
##   parcels (types de parcelles : famille principale / secondaire et biome), players (pseudos du classement),
##   lines (produits en cours de production : lignes ACTIVES seulement), stock (produits en entrepôt, quantité > 0).
## La casse et les accents sont ignorés ; tous les mots saisis doivent être présents (« foret temperee »).

const MIN_CHARS: int = 2
const PREVIEW: int = 3
const GROUPS: Array = [
	["parcels", "Types de parcelles", "Voir sur la carte"],
	["players", "Joueurs", "Voir la fiche"],
	["lines", "Produits en cours de production", "Voir la ligne"],
	["stock", "Produits en entrepôt", "Ouvrir l'entrepôt"],
]
const _FOLD: Dictionary = {
	"à": "a", "á": "a", "â": "a", "ä": "a", "ã": "a", "å": "a", "ç": "c", "é": "e", "è": "e", "ê": "e", "ë": "e",
	"í": "i", "ì": "i", "î": "i", "ï": "i", "ñ": "n", "ó": "o", "ò": "o", "ô": "o", "ö": "o", "õ": "o",
	"ú": "u", "ù": "u", "û": "u", "ü": "u", "ý": "y", "ÿ": "y", "œ": "oe", "æ": "ae", "’": "'",
}


## Minuscules sans accents.
static func norm(text: String) -> String:
	var low: String = text.to_lower()
	var out: String = ""
	for i in low.length():
		var ch: String = low[i]
		out += str(_FOLD.get(ch, ch))
	return out.strip_edges()


## Tous les mots de la requête (déjà normalisée) figurent-ils dans `hay` (déjà normalisé) ?
static func matches(hay: String, query_norm: String) -> bool:
	if query_norm == "":
		return false
	for tok in query_norm.split(" ", false):
		if hay.find(tok) < 0:
			return false
	return true


## Index des données stables : une entrée par parcelle (famille principale / secondaire, biome, région).
static func build_parcel_index(rs: Ruleset, world: Dictionary) -> Array:
	var out: Array = []
	var regions: Array = world["regions"]
	for p in world["parcels"]:
		var d: Dictionary = p
		var f1: String = rs.family_name(str(d["family"]))
		var f2: String = rs.family_name(str(d["family2"])) if str(d["family2"]) != "" else ""
		var biome: String = rs.biome_name(int(d["biome"]))
		var type_text: String = f1 + ((" / " + f2) if f2 != "" else "") + " · " + biome
		out.append({"id": int(d["id"]), "region": str((regions[int(d["region"])] as Dictionary)["name"]), "type_text": type_text, "rarity": str(d["rarity"]),
			"name": d.get("name", ""), "hay": norm("%d %s %s %s %s %s" % [d.id, d.get("name", ""), regions[int(d.region)].name, f1, f2, biome])})
	return out


## Lignes de production actives du joueur (cycle en cours) : une entrée par ligne.
static func active_lines(rs: Ruleset, state: GameState) -> Array:
	var out: Array = []
	for bv in state.buildings:
		var b: Dictionary = bv
		var def: Dictionary = rs.building(str(b["type"]))
		if rs.is_sales(def):
			continue
		var ent: String = str(state.enterprise(int(b["enterprise_id"])).get("name", ""))
		for li in (b["lines"] as Array).size():
			var line: Dictionary = (b["lines"] as Array)[li]
			if not bool(line.get("running", false)) or (line["queue"] as Array).is_empty():
				continue
			var rec: Dictionary = rs.recipe_at(def, int(((line["queue"] as Array)[0] as Dictionary)["recipe"]))
			var names: PackedStringArray = PackedStringArray()
			for o in rec["outputs"]:
				names.append(rs.product_name(str((o as Dictionary)["product"])))
			var ratio: float = clampf(float(int(line.get("acc", 0))) / float(ProductionRules.unit_work(rec)), 0.0, 1.0)   # avancement de l'unité en cours
			out.append({"parcel_id": int(b["parcel_id"]), "building_id": int(b["id"]), "line": li, "enterprise": ent, "enterprise_id": int(b["enterprise_id"]),
				"product": ", ".join(names), "ratio": ratio, "hay": norm(" ".join(names))})
	return out


## Produits dont la quantité disponible est positive : une entrée par couple produit–entreprise.
static func warehouse_items(rs: Ruleset, state: GameState) -> Array:
	var out: Array = []
	for p in rs.products:
		var pid: String = str((p as Dictionary)["id"])
		for h in StockRules.holders(state, pid):
			var eid: int = int((h as Dictionary)["eid"])
			out.append({"product_id": pid, "product": rs.product_name(pid), "enterprise_id": eid, "enterprise": str(state.enterprise(eid).get("name", "Sans entreprise")),
				"qty": int((h as Dictionary)["qty"]), "hay": norm(rs.product_name(pid))})
	return out


## Recherche complète : {groupe: {count, items}} pour les quatre familles ; groupes vides inclus (count 0).
static func run(rs: Ruleset, state: GameState, parcel_index: Array, rank_entries: Array, query: String) -> Dictionary:
	var q: String = norm(query)
	var out: Dictionary = {"query": query, "groups": {}}
	var groups: Dictionary = out["groups"]
	for g in GROUPS:
		groups[str((g as Array)[0])] = {"count": 0, "items": []}
	if q.length() < MIN_CHARS and not q.is_valid_int():
		return out
	var items: Array = []
	for pe in parcel_index:
		if (str(pe.id) == q if q.is_valid_int() else matches(str(pe.hay), q)):
			var owned: bool = state.owners.has(int((pe as Dictionary)["id"]))
			var it: Dictionary = (pe as Dictionary).duplicate()
			it["status"] = "À toi" if owned else "Libre"
			it["title"] = ParcelAtlas.title(it)
			it["sub"] = "%s · %s · %s" % [str(it["region"]), str(it["type_text"]), str(it["status"])]
			items.append(it)
	(groups["parcels"] as Dictionary)["items"] = items
	items = []
	for e in rank_entries:
		var ed: Dictionary = e
		if matches(norm(str(ed["name"])), q):
			var tag: String = "toi" if bool(ed.get("is_player", false)) else ("société simulée" if bool(ed.get("simulated", false)) else "joueur")
			items.append({"id": int(ed["id"]), "title": str(ed["name"]), "sub": "Niveau %d · %s" % [int(ed["level"]), tag], "simulated": bool(ed.get("simulated", false)), "is_player": bool(ed.get("is_player", false))})
	(groups["players"] as Dictionary)["items"] = items
	items = []
	for l in active_lines(rs, state):
		if matches(str((l as Dictionary)["hay"]), q):
			var li: Dictionary = (l as Dictionary).duplicate()
			li["title"] = str(li["product"])
			li["sub"] = "%s · Parcelle n° %d · Ligne %d · %d %%" % [str(li["enterprise"]), int(li["parcel_id"]), int(li["line"]) + 1, int(round(float(li["ratio"]) * 100.0))]
			items.append(li)
	(groups["lines"] as Dictionary)["items"] = items
	items = []
	for w in warehouse_items(rs, state):
		if matches(str((w as Dictionary)["hay"]), q):
			var wi: Dictionary = (w as Dictionary).duplicate()
			wi["title"] = "%s × %d" % [str(wi["product"]), int(wi["qty"])]
			wi["sub"] = "Disponible chez %s" % str(wi["enterprise"])
			items.append(wi)
	(groups["stock"] as Dictionary)["items"] = items
	for k in groups:
		(groups[k] as Dictionary)["count"] = ((groups[k] as Dictionary)["items"] as Array).size()
	return out
