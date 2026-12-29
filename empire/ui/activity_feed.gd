class_name ActivityFeed
extends RefCounted
## Ce qui tourne en ce moment, en lecture seule : productions et ventes en cours, lignes libres.
## Même calcul du temps restant que la vue parcelle. Aucun état de jeu ici.

## Produits au singulier dont le premier mot se termine par « s » : « 200 de bois ».
const MASS_WORDS: Array = ["bois", "maïs", "jus"]


## Lignes d'un bâtiment, dans l'ordre : [{kind: "prod", "sale" ou "free", line, product, name, done, total (0 en continu), ratio,
## left (secondes, -1 en pause ou en continu), endless, parcel, slot, building_id, building, shop}].
static func lines(rs: Ruleset, st: GameState, b: Dictionary, sale_rate: Callable) -> Array:
	var rows := []
	var pid := int(b.parcel_id)
	var level := int(b.get("level", 0))
	if int(st.owners.get(pid, -1)) != int(b.enterprise_id) or level <= 0 or int(b.get("upgrade_to", 0)) > 0 or st.for_sale(pid) or int(b.get("slot", 0)) >= st.available_sites(pid):
		return rows
	var def := rs.building(str(b.type))
	for li in mini(b.lines.size(), rs.lines_for(def, level)):
		var line: Dictionary = b.lines[li]
		var row := {"line": li, "rank": li, "parcel": pid, "slot": int(b.get("slot", 0)), "building_id": int(b.id), "building": str(def.name), "shop": rs.is_sales(def), "left": -1.0, "ratio": 0.0, "endless": false}
		var sale: Dictionary = line.get("sale", {})
		if not sale.is_empty():
			var rate := int(sale_rate.call(b, sale, li))
			var sold := int(sale.qty) - int(sale.left)
			row.merge({"kind": "sale", "product": str(sale.product), "name": rs.product_name(str(sale.product)), "done": sold, "total": int(sale.qty),
				"ratio": float(sold) / maxf(float(sale.qty), 1.0), "cents": int(sale.left) * int(sale.unit_cents),
				"left": float(int(sale.left) * 1000 - int(sale.get("acc", 0))) * 3600.0 / rate if rate > 0 else -1.0}, true)
		elif not rs.is_sales(def) and not (line.queue as Array).is_empty():
			var order: Dictionary = line.queue[0]
			var recipe := ProductionRules.order_recipe(rs, b, order)
			var product := str(recipe.outputs[0].product)
			var made := int(order.get("made", 0))
			var rest := int(order.left)
			var fraction := ProductionRules.unit_progress_permille(rs, b, li) / 1000.0
			var mult := ProductionRules.line_mult_permille(rs, st, b, li)
			var seconds := -1.0
			if bool(line.running) and mult > 0 and rest > 0:
				var one := float(ProductionRules.work_for(recipe, 1, made)) * float(order.get("legacy_tick_ms", _tick_seconds() * 1000.0)) / (1000.0 * ProductionRules.effective_budget(recipe, mult))
				seconds = one * maxf(float(rest) - fraction, 0.0)
			row.merge({"kind": "prod", "product": product, "name": rs.product_name(product), "done": made, "total": made + rest if rest >= 0 else 0,
				"endless": rest < 0 and bool(line.running) and mult > 0,
				"ratio": clampf((made + fraction) / maxf(float(made + rest), 1.0), 0.0, 1.0) if rest >= 0 else fraction, "left": seconds}, true)
		else:
			row["kind"] = "free"
		rows.append(row)
	return rows


## Toute la société, dans l'ordre des bâtiments.
static func all(rs: Ruleset, st: GameState, sale_rate: Callable) -> Array:
	var rows := []
	for b: Dictionary in st.buildings:
		rows.append_array(lines(rs, st, b, sale_rate))
	for i in rows.size():
		rows[i]["rank"] = i
	return rows


## Les mêmes lignes à l'instant `now`, la fin la plus proche d'abord ; celles en continu ou en pause puis les libres suivent.
## L'état du jeu n'est recalculé que de temps en temps : entre deux calculs, le temps restant et l'avancement suivent l'horloge.
## `memory` retient, pour chaque ligne, la valeur calculée et l'instant où elle est apparue.
static func at(rows: Array, memory: Dictionary, now: float) -> Array:
	var kept := {}
	var moved := []
	for base: Dictionary in rows:
		var row := base.duplicate()
		moved.append(row)
		if row.left < 0.0:
			continue
		var id := key(row)
		var seen: Dictionary = memory.get(id, {})
		if seen.is_empty() or not is_equal_approx(seen.left, row.left) or seen.done != row.done:
			seen = {"left": row.left, "ratio": row.ratio, "done": row.done, "at": now}
		kept[id] = seen
		var passed: float = minf(now - seen.at, seen.left)
		row.left = maxf(seen.left - passed, 1.0)
		row.ratio = seen.ratio + (1.0 - seen.ratio) * passed / maxf(seen.left, 0.001)
	memory.clear()
	memory.merge(kept)
	moved.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.rank < b.rank if is_equal_approx(_order(a), _order(b)) else _order(a) < _order(b))
	return moved


static func _order(row: Dictionary) -> float:
	if row.kind == "free":
		return 1e12
	if row.left >= 0.0:
		return row.left
	return 1e10 if row.endless else 1e11


static func key(row: Dictionary) -> String:
	return "%d:%d:%s:%s" % [row.building_id, row.line, row.kind, row.get("product", "")]


static func _tick_seconds() -> float:   # par le chemin : les outils lancés en --script compilent ce fichier avant les autoloads
	return (Engine.get_main_loop() as SceneTree).root.get_node("GameClock").tick_real_seconds()


## Durée courte : « 25 s », « 38 min », « 4 h 24 ».
static func short(seconds: float) -> String:
	if seconds < 0.0:
		return "En pause"
	if seconds < 60.0:
		return "%d s" % ceili(seconds)
	var minutes := ceili(seconds / 60.0)
	if minutes < 60:
		return "%d min" % minutes
	return "%d h" % (minutes / 60) if minutes % 60 == 0 else "%d h %02d" % [minutes / 60, minutes % 60]


## Heure locale dans `seconds` secondes : « 17:10 ».
static func clock(seconds: float) -> String:
	var at := _local(seconds)
	return "%02d:%02d" % [at.hour, at.minute]


## Heure de fin en mots : « fini à 17:10 », « fini demain à 08:12 », « fini le 14 à 08:12 ».
static func ends(seconds: float) -> String:
	var at := _local(seconds)
	var day := ""
	if at.day != _local(0.0).day:
		day = " demain" if at.day == _local(86400.0).day and seconds < 172800.0 else " le %d" % at.day
	return "fini%s à %02d:%02d" % [day, at.hour, at.minute]


static func _local(seconds: float) -> Dictionary:
	return Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_system() + int(Time.get_time_zone_from_system().bias) * 60 + seconds))


## Temps restant d'une ligne en cours.
static func time(row: Dictionary) -> String:
	return "En continu" if row.endless else short(row.left)


static func unit(count: int, one: String, many: String) -> String:
	return "%d %s" % [count, many if count > 1 else one]


## « 200 de blé », « 80 fruits », « 40 d’acier », « 1 brique ».
static func amount(count: int, product_name: String) -> String:
	var words := product_name.get_slice(" (", 0).split(" ")
	words[0] = words[0].left(1).to_lower() + words[0].substr(1)
	var plural: bool = words[0].right(1) in ["s", "x"] and not words[0] in MASS_WORDS
	if not plural:
		return "%s %s%s" % [Money.grouped(count), "d’" if words[0].left(1) in "aeiouyéèêœ" else "de ", " ".join(words)]
	if count <= 1:
		for i in words.size():
			if words[i] in ["de", "à", "en", "et"]:
				break
			if words[i].right(1) in ["s", "x"] and words[i] != "bus":
				words[i] = words[i].left(-1)
	return "%s %s" % [Money.grouped(count), " ".join(words)]
