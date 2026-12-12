extends RefCounted
## Transformation sur copie avant décodage solo/SQL. Un conflit rend uniquement un diagnostic.
const Land := preload("res://empire/core/game/parcel_development.gd")

static func upgrade(original: Dictionary) -> Dictionary:
	if int(original.get("parcel_schema", 0)) == 1:
		return {"data": original.duplicate(true)}
	var data := original.duplicate(true)
	var companies: Array = data.get("enterprises", [])
	if data.get("society", {}).is_empty():
		return {"data":data}
	var owners: Dictionary = data.get("owners", {})
	var plots := {}
	for key in owners:
		var pid := str(key)
		var rights := clampi(int(data.get("parcel_tiers", {}).get(pid, 1)), 1, 3)
		plots[pid] = Land.fresh()
		plots[pid].level = int(Land.rules.activity_levels[rights - 1])
	for building: Dictionary in data.get("buildings", []):
		var key := str(int(building.parcel_id))
		if not plots.has(key):
			return {"error": "Bâtiment %s sans parcelle détenue %s" % [building.id, key]}
		if int(building.get("slot", 0)) < 0 or int(building.get("slot", 0)) >= Land.rules.activity_levels.size():
			return {"error": "Bâtiment %s : site invalide" % building.id}
		var available := int(building.get("slot", 0)) + int(int(building.get("level", 1)) >= 7)
		var threshold := int(Land.rules.activity_levels[clampi(available, 0, 2)])
		plots[key].level = maxi(int(plots[key].level), threshold)
	companies.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.id) < int(b.id))
	var known := {}
	for company: Dictionary in companies:
		var eid := int(company.id)
		if eid <= 0 or known.has(eid):
			return {"error": "Identifiant d’entreprise ambigu %d" % eid}
		known[eid] = true
		var issue := _services(company, owners, plots)
		if not issue.is_empty():
			return {"error": issue}
	if companies.is_empty():
		var recovered := {}
		for key in owners:
			if int(owners[key]) > 0:
				recovered[int(owners[key])] = true
		if recovered.size() > 1:
			return {"error": "Entreprises manquantes pour les propriétaires %s" % str(recovered.keys())}
		var eid := int(recovered.keys()[0]) if not recovered.is_empty() else maxi(1, int(data.get("next_enterprise_id", 1)))
		var family := "agriculture"
		for employee: Dictionary in data.get("employees", []):
			if int(employee.id) == 1000000:
				family = str(employee.spec)
		companies.append({"id": eid, "name": "", "family": family})
		known[eid] = true
	var home: Dictionary = companies.front()
	var id := int(home.id)
	for key in owners:
		if not known.has(int(owners[key])):
			return {"error": "Parcelle %s : propriétaire inconnu %s" % [key, owners[key]]}
		owners[key] = id
	home.name = str(data.society.name)
	home.hq = {}
	data.enterprises = [home]
	data.next_enterprise_id = maxi(int(known.keys().max()) + 1, int(data.get("next_enterprise_id", 1)))
	var inventory := {}
	for key in data.get("stocks", {}):
		for product in data.stocks[key]:
			inventory[product] = int(inventory.get(product, 0)) + int(data.stocks[key][product])
	data.stocks = {str(id): inventory}
	for contract: Dictionary in data.get("deals", []):
		for key in ["enterprise_id","enterprise"]:
			if int(contract.get(key, 0)) > 0:
				contract[key] = id
	for building: Dictionary in data.get("buildings", []):
		building.enterprise_id = id
		for line: Dictionary in building.get("lines", []):
			_sources(line.get("taken", []), id)
			_sources(line.get("sale", {}).get("src", []), id)
	for listing: Dictionary in data.get("listings", []):
		if str(listing.get("seller", "")) == "player":
			_sources(listing.get("src", []), id)
	var manager := -1
	for employee: Dictionary in data.get("employees", []):
		if str(employee.get("role", "")) == "manager" and int(employee.get("enterprise", 0)) == id:
			manager = int(employee.id)
			break
	for employee: Dictionary in data.get("employees", []):
		if int(employee.get("enterprise", 0)) > 0:
			if manager < 0 and employee.get("role") == "manager":
				manager = int(employee.id)
			employee.enterprise = id if manager == int(employee.id) else 0
		var training: Dictionary = employee.get("training", {})
		if int(training.get("enterprise", 0)) > 0:
			training.enterprise = id if int(employee.id) == manager or manager < 0 else 0
	data.parcel_development = plots
	data.parcel_schema = 1
	return {"data": data}

static func _sources(entries: Array, id: int) -> void:
	for entry: Dictionary in entries:
		if int(entry.get("eid", 0)) >= 0:
			entry.eid = id

static func _services(company: Dictionary, owners: Dictionary, plots: Dictionary) -> String:
	var hq: Dictionary = company.get("hq", {})
	var kinds: Array = Land.rules.service_levels.keys()
	kinds.sort_custom(func(a: String, b: String) -> bool: return hq.get("place", {}).has(a) and not hq.get("place", {}).has(b))
	for kind: String in kinds:
		var lvl := int(hq.get(kind, 0))
		var pending := str(hq.get("upgrade_kind", "")) == kind and int(hq.get("upgrade_to", 0)) > 0
		var pos: Dictionary = hq.get("place", {}).get(kind, {})
		if lvl == 0 and not pending and pos.is_empty():
			continue
		var key := str(int(pos.get("parcel", 0)))
		if pos.is_empty():
			var candidates := []
			for pid in owners:
				if int(owners[pid]) == int(company.id):
					candidates.append(str(pid))
			if candidates.size() != 1:
				return "Entreprise %s · %s : emplacement historique indéterminé" % [company.id, kind]
			key = candidates[0]
		if not plots.has(key) or int(owners.get(key, -1)) != int(company.id):
			return "Entreprise %s · %s : parcelle historique %s absente" % [company.id, kind, key]
		var services: Dictionary = plots[key].services
		var occupied := []
		for service: Dictionary in services.values():
			occupied.append(int(service.slot))
		var slot := int(pos.get("slot", -1))
		if pos.is_empty():
			slot = 0
			while occupied.has(slot):
				slot += 1
		if services.has(kind) or slot < 0 or slot >= 3 or occupied.has(slot):
			return "Entreprise %s · %s : emplacement %s/%d ambigu" % [company.id, kind, key, slot]
		services[kind] = {"level": lvl, "slot": slot, "upgrade_to": int(hq.upgrade_to) if pending else 0, "upgrade_left": int(hq.upgrade_left) if pending else 0}
		plots[key].level = maxi(int(plots[key].level), int(Land.rules.service_levels[kind]))
	return ""
