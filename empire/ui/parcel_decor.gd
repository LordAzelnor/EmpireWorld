class_name ParcelDecor
extends RefCounted

## Réglages visuels uniquement. Les positions sont en unités du plateau 800 × 440.
const UPPER_GRADES := ["C", "B", "A", "S"]
const BIOME_EDGE := {
	"taiga": ["lisiere_de_pins", "lisiere_de_pins", "affleurement"],
	"temperate": ["bosquet_feuillus", "bosquet_feuillus", "affleurement"],
	"rainforest": ["bosquet_feuillus", "bosquet_feuillus", "affleurement"],
	"mountain": ["lisiere_de_pins", "affleurement", "affleurement"],
	"mediterranean": ["bosquet_feuillus", "", "affleurement"],
	"savanna": ["bosquet_feuillus", "", "affleurement"],
	"steppe": ["", "bosquet_feuillus", "affleurement"],
	"tundra": ["", "lisiere_de_pins", "affleurement"],
	"semiarid": ["", "", "affleurement"],
	"desert": ["", "", "affleurement"],
	"ice": ["", "", "affleurement"],
}
const ACTIVITY_ART := {
	"agriculture": ["chariot_maraicher", "cloture_bois", "chariot_maraicher"],
	"extraction": ["reserve_du_quai", "reverbere", "reserve_du_quai"],
	"manufacturing": ["reserve_du_quai", "reverbere", "reserve_du_quai"],
	"transformation": ["reserve_du_quai", "reverbere", "reserve_du_quai"],
	"commerce": ["banc_public", "jardiniere_fleurie", "fontaine"],
	"services_tech": ["banc_public", "reverbere", "fontaine"],
}
const ACTIVITY_POINTS := [Vector2(310, 221), Vector2(488, 292), Vector2(406, 330)]
const HQ_ART := {"warehouse": "reserve_du_quai", "management": "banc_public", "logistics": "reverbere"}
const HQ_POINTS := [Vector2(268, 134), Vector2(211, 165), Vector2(157, 241)]
static var _edge_points := {}


static func _piece(id: String, point: Vector2, width: float) -> Dictionary:
	var tex := ParcelArtCatalog.texture(id)
	var rect := Rect2(point - ParcelArtCatalog.anchor(id) * width, Vector2.ONE * width)
	return {"decor": id, "y": point.y, "rect": rect, "tex": tex}


static func pieces(info: Dictionary, biome: String) -> Array:
	if _edge_points.is_empty():
		_edge_points = DataLoader.load_json("res://empire/atlas/ancrages_decors.json")
	var layout: Array = BIOME_EDGE.get(biome, BIOME_EDGE.temperate)
	var points: Array = _edge_points.get(biome, _edge_points.temperate)
	var result := []
	for i in layout.size():
		if layout[i] != "":
			var xy: Array = points[i]
			result.append(_piece(layout[i], Vector2(xy[0], xy[1]), 68 if i == 0 else 52))
	if str(info.get("rarity", "H")) in UPPER_GRADES:
		result.append(_piece("panneau_direction", Vector2(244, 281), 56))
		result.append(_piece("puits_couvert", Vector2(291, 147), 65))
	var sites: Array = info.get("sites", [])
	for i in sites.size():
		var site: Dictionary = sites[i]
		var family := str(site.get("family", ""))
		if site.has("id") and int(site.get("level", 0)) > 0 and ACTIVITY_ART.has(family):
			result.append(_piece(ACTIVITY_ART[family][i], ACTIVITY_POINTS[i], 63))
	var pads: Array = info.get("hq_pads", [])
	for i in pads.size():
		var pad: Dictionary = pads[i]
		var kind := str(pad.get("kind", ""))
		if HQ_ART.has(kind) and int(pad.get("level", 0)) > 0:
			result.append(_piece(HQ_ART[kind], HQ_POINTS[i], 41))
	return result
