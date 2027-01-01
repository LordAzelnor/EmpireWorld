extends RefCounted
## Registre privé des dépenses par niveau. Les niveaux en chantier ont déjà
## été payés, mais ne figurent jamais dans la base avant leur achèvement.
static var tariffs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://empire/data/investment_ew070.json"))


static func identity(pid: int, epoch: int, slot: int, kind: String, id: int, origin: String) -> String:
	return JSON.stringify([pid, epoch, slot, kind, id, origin]).sha256_text()


static func debit(task: Dictionary, level: int, cents: int, instance: String = "") -> void:
	if level == 1:
		task.investment = {"instance":instance, "levels":{}}
	task.investment.levels[str(level)] = {"cents":cents, "source":"paid"}


static func totals(task: Dictionary) -> Dictionary:
	var parts := {"construction":0, "upgrades":0, "estimated":0, "unknown":0}
	for level in range(1, int(task.level) + 1):
		var row: Dictionary = task.investment.levels.get(str(level), {})
		if row.get("source", "unknown") == "unknown":
			parts.unknown += 1
			continue
		var amount := int(row.cents)
		parts["construction" if level == 1 else "upgrades"] += amount
		if row.source == "estimate":
			parts.estimated += amount
	return parts


## Plus haut niveau déjà atteint sur ce site par cette société, même après
## cession/réacquisition. Un service unique peut changer de dalle.
static func progress(society: Dictionary, pid: int, site: String, level: int) -> bool:
	var key := "%d:%s" % [pid, site]
	var record: Dictionary = society.get_or_add("site_progress", {})
	if int(record.get(key, 0)) >= level:
		return false
	record[key] = level
	return true


## La grille est celle du build 205, pas le catalogue administrable actuel.
## Coefficient travaux minimal validé par AdminWorld, puis remise manager
## maximale accessible (5 × 30 ‰) pour les améliorations d’activité uniquement.
static func _estimate(kind: String, service: bool, level: int) -> Dictionary:
	var table: Array = tariffs["service_multipliers" if service else "multipliers"]
	var item: Array = tariffs["service" if service else "activity"].get(kind, [])
	if item.is_empty() or level >= table.size():
		return {"source":"unknown"}
	var amount := int(item[1])
	if service or level > 1:
		amount = amount * int(table[level]) / 1000
		amount = (amount * int(tariffs.min_factor_pct) + 50) / 100
		if not service:
			amount = amount * (1000 - int(tariffs.max_manager_discount_permille)) / 1000
	return {"cents":amount, "source":"estimate"}


## Les reçus solo EW-066 identifient les activités par id et les services
## par titre, type et dalle. Les lignes Finance plus anciennes n'ont pas
## toujours l'emplacement. Une ligne ambiguë ne doit servir à aucun site.
static func _receipts(data: Dictionary) -> Dictionary:
	# La passerelle ne transmet que les reçus du monde et du titulaire concernés.
	var out: Dictionary = data.get("investment_receipts", {}).duplicate()
	for receipt in data.get("shop_receipts", {}).values():
		if not receipt is Dictionary:
			continue
		var req: Dictionary = receipt.get("request", {})
		var pid := int(req.get("parcel_id", -1))
		for event: Dictionary in receipt.get("effects", []) + [{"type":receipt.get("event",""), "payload":receipt.get("data",{})}]:
			var p: Dictionary = event.payload
			if event.type == "BuildingBuilt" and p.has("cost"):
				out["b:%d:1" % int(p.building.id)] = int(p.cost)
			elif event.type == "UpgradeStarted" and p.has("cost"):
				out["b:%d:%d" % [int(p.building_id), int(p.level)]] = int(p.cost)
			elif event.type == "HqUpgradeStarted" and req.has("epoch") and req.has("cost"):
				var plot: Dictionary = data.get("parcel_development", {}).get(str(pid), {})
				if int(plot.get("epoch",0)) == int(req.epoch) and int(plot.get("services",{}).get(p.kind,{}).get("slot",-1)) == int(req.get("slot",-2)):
					out["s:%d:%s:%d" % [pid, p.kind, int(p.level)]] = int(req.cost)
	return out


static func _history(rows: Array) -> Dictionary:
	var out := {}
	for tx: Dictionary in rows:
		var info: Dictionary = tx.get("details", {})
		var source := str(tx.get("source", ""))
		var pid := int(info.get("parcel_id", source.trim_prefix("Parcelle n° ").to_int()))
		if pid <= 0:
			continue
		var key := ""
		var lvl := int(info.get("level", 1))
		match str(tx.reason):
			"Acquisition foncière", "Acquisition aux enchères", "Cession foncière", "Vente de parcelle":
				out.erase(pid)
				continue
			"Construction", "Amélioration":
				key = "%s:%d" % [source, lvl]
			"Travaux":
				# Avant EW-071, un travail de terrain n'a pas de matériaux.
				if not info.has("materials"):
					continue
				key = "service:%d" % lvl
			_:
				continue
		var book: Dictionary = out.get_or_add(pid, {})
		book[key] = -1 if book.has(key) else -int(tx.net)
	return out


static func _last(task: Dictionary) -> int:
	return maxi(int(task.get("level", 1)), int(task.get("upgrade_to", 0)))


static func _legacy(task: Dictionary, kind: String, pid: int, epoch: int, service: bool, peers: Array, receipts: Dictionary, book: Dictionary) -> Dictionary:
	var id := int(task.get("id", 0))
	var levels := {}
	var prefix := "s:%d:%s:" % [pid, kind] if service else "b:%d:" % id
	var label := "service" if service else str(tariffs.activity.get(kind, [""])[0])
	for n in range(1, _last(task) + 1):
		var cost := int(receipts.get(prefix + str(n), -1))
		if cost < 0 and not label.is_empty():
			var candidates := 0
			for other: Dictionary in peers:
				if (service or other.type == kind) and _last(other) >= n:
					candidates += 1
			if candidates == 1:
				cost = int(book.get("%s:%d" % [label, n], -1))
		if (n == 1 and (task.get("free", false) or task.get("gifted", false))) or n in task.get("free_levels", []):
			cost = 0
		levels[str(n)] = {"cents":cost, "source":"history"} if cost >= 0 else _estimate(kind, service, n)
	return {"instance":identity(pid, epoch, int(task.get("slot", 0)), kind, id, "legacy"), "levels":levels}


static func _normalize(investment: Dictionary) -> void:
	for row: Dictionary in investment.levels.values():
		if row.has("cents"):
			row.cents = int(row.cents)


## Appelé au décodage, avant que les champs hérités ne soient filtrés. Ne
## consulte jamais l'historique pour une instance déjà valorisée.
static func restore(data: Dictionary, buildings: Array, plots: Dictionary) -> void:
	var missing := []
	var by_plot := {}
	for i in buildings.size():
		var b: Dictionary = buildings[i]
		var raw: Dictionary = data.buildings[i]
		if raw.has("investment"):
			b.investment = raw.investment.duplicate(true)
			_normalize(b.investment)
		else:
			missing.append(i)
	if not missing.is_empty():
		for raw: Dictionary in data.buildings:
			by_plot.get_or_add(int(raw.parcel_id), []).append(raw)
	var missing_services := []
	for key: String in plots:
		var pads: Dictionary = plots[key].services
		for kind: String in pads:
			if pads[kind].has("investment"):
				_normalize(pads[kind].investment)
			else:
				missing_services.append([key, kind])
	if missing.is_empty() and missing_services.is_empty():
		return
	var receipts := _receipts(data)
	var history := _history(data.get("investment_history", data.get("cash_entries", [])))
	for i in missing:
		var b: Dictionary = buildings[i]
		var pid := int(b.parcel_id)
		var epoch := int(plots.get(str(pid), {}).get("epoch", 0))
		b.investment = _legacy(data.buildings[i], b.type, pid, epoch, false, by_plot[pid], receipts, history.get(pid, {}))
	for ref: Array in missing_services:
		var pid := int(ref[0])
		var plot: Dictionary = plots[ref[0]]
		var kind: String = ref[1]
		var pad: Dictionary = plot.services[kind]
		pad.investment = _legacy(pad, kind, pid, int(plot.get("epoch", 0)), true, plot.services.values(), receipts, history.get(pid, {}))
