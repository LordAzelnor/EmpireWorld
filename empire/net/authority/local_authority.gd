class_name LocalAuthority
extends GameAuthority
## Autorité locale (prototype solo) : valide les commandes, modifie l'état, émet des
## événements et sauvegarde. Commandes : Ping, FoundSociety, AcquireParcel, BuildBuilding, UpgradeBuilding, StartSale, CancelSale, ProposeDeal, AnswerDeal, CancelDeal, ListProduct, ListEmployee, CancelListing, BuyListing, AssignEmployee, DismissEmployee, ResetGame.

const SAVE_VERSION: int = 1
const STARTER_ID: int = 1000000
const MAX_TEAM: int = 2   # ancien plafond fixe (voir Ruleset.staff_slots)
const MAX_QUEUE: int = 6

var state: GameState = GameState.new()
var save_path: String = ""

var _rs: Ruleset
var _seed: int = 2026
var _world: Dictionary = {}
var _parcels: Dictionary = {}            # id -> parcelle
var _results_by_command: Dictionary = {} # command_id -> CommandResult (idempotence)


## `p_world` permet d'injecter un monde déjà généré (tests) ; sinon il est généré.
func start(rs: Ruleset, world_seed: int, p_save_path: String = "") -> void:
	setup(rs, world_seed, p_save_path, {})


func setup(rs: Ruleset, world_seed: int, p_save_path: String, p_world: Dictionary) -> void:
	_rs = rs
	_seed = world_seed
	save_path = p_save_path
	_world = p_world if not p_world.is_empty() else WorldGenerator.generate(rs, world_seed, int(rs.world.get("mvp_parcel_count", 4200)))
	_parcels.clear()
	for p in _world["parcels"]:
		var d: Dictionary = p
		_parcels[int(d["id"])] = d
	state = GameState.new()
	_load()


func current_tick() -> int:
	return state.tick


func world() -> Dictionary:
	return _world


func snapshot() -> Dictionary:
	return state.to_dict()


func submit(command: GameCommand) -> CommandResult:
	if _results_by_command.has(command.command_id):
		return _results_by_command[command.command_id]
	var result: CommandResult
	match command.type:
		"Ping":
			result = CommandResult.ok([GameEvent.make("Pong", {"echo": command.payload.get("echo", "")}, state.tick)])
		"FoundSociety":
			result = _found_society(command.payload)
		"AcquireParcel":
			result = _acquire_parcel(command.payload)
		"BuildBuilding":
			result = _build_building(command.payload)
		"SetProduction":
			result = _set_production(command.payload)
		"QueueProduction":
			result = _queue_production(command.payload)
		"RemoveOrder":
			result = _remove_order(command.payload)
		"UpgradeBuilding":
			result = _upgrade_building(command.payload)
		"CheckIn":
			result = _check_in(command.payload)
		"UpgradeHq":
			result = _upgrade_hq(command.payload)
		"ClaimDaily":
			result = _claim_daily(command.payload)
		"AssignManager":
			result = _assign_manager(command.payload)
		"StartSale":
			result = _start_sale(command.payload)
		"CancelSale":
			result = _cancel_sale(command.payload)
		"ProposeDeal":
			result = _propose_deal(command.payload)
		"AnswerDeal":
			result = _answer_deal(command.payload)
		"CancelDeal":
			result = _cancel_deal(command.payload)
		"ListProduct":
			result = _list_product(command.payload)
		"ListEmployee":
			result = _list_employee(command.payload)
		"RelistListing":
			result = _relist(command.payload)
		"CancelListing":
			result = _cancel_listing(command.payload)
		"BuyListing":
			result = _buy_listing(command.payload)
		"AssignEmployee":
			result = _assign_employee(command.payload)
		"DismissEmployee":
			result = _dismiss_employee(command.payload)
		"ResetGame":
			result = _reset()
		_:
			result = CommandResult.rejected("unknown_command")
	_results_by_command[command.command_id] = result
	if result.accepted:
		for e in result.events:
			event_emitted.emit(e)
	return result


# --- Commandes ----------------------------------------------------------------

func _found_society(payload: Dictionary) -> CommandResult:
	if state.has_society():
		return CommandResult.rejected("society_exists")
	var society_name: String = str(payload.get("name", "")).strip_edges()
	if society_name.length() < 2 or society_name.length() > 24:
		return CommandResult.rejected("invalid_name")
	var family: String = str(payload.get("family", ""))
	if not _rs.family_ids().has(family):
		return CommandResult.rejected("invalid_family")
	if not _rs.family_unlocked(1, family):
		return CommandResult.rejected("family_locked")
	state.society = {"name": society_name, "cash": _rs.starting_cash(), "level": 1, "xp": 0}
	var enterprise: Dictionary = _new_enterprise(family)
	state.employees.append(EmployeeRules.starter(_rs, family, STARTER_ID, "Marc Lefèvre"))
	_refresh_npc_listings()
	_refresh_deals()
	_save()
	return CommandResult.ok([
		GameEvent.make("SocietyFounded", {"society": state.society.duplicate(true), "enterprise": enterprise.duplicate(true)}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick),
	])


func _acquire_parcel(payload: Dictionary) -> CommandResult:
	var pid: int = int(payload.get("parcel_id", -1))
	if not _parcels.has(pid):
		return CommandResult.rejected("unknown_parcel")
	var parcel: Dictionary = _parcels[pid]
	var check: Dictionary = AcquisitionRules.check(_rs, state, parcel)
	if not bool(check["ok"]):
		return CommandResult.rejected(str(check["reason"]))
	var events: Array = []
	var eid: int = int(check["enterprise_id"])
	if bool(check["creates_enterprise"]):
		var created: Dictionary = _new_enterprise(str(check["family"]))
		eid = int(created["id"])
		events.append(GameEvent.make("EnterpriseCreated", {"enterprise": created.duplicate(true)}, state.tick))
	var price: int = int(check["price"])
	state.society["cash"] = state.cash() - price
	state.owners[pid] = eid
	_save()
	events.append(GameEvent.make("ParcelAcquired", {"parcel_id": pid, "enterprise_id": eid, "price": price}, state.tick))
	events.append(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	events.append_array(_gain_xp(_rs.xp_gain("parcel")))
	_save()
	return CommandResult.ok(events)


func _build_building(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var pid: int = int(payload.get("parcel_id", -1))
	if not _parcels.has(pid):
		return CommandResult.rejected("unknown_parcel")
	if not state.owners.has(pid):
		return CommandResult.rejected("parcel_not_owned")
	if not state.building_on(pid).is_empty():
		return CommandResult.rejected("parcel_built")
	var def: Dictionary = _rs.building(str(payload.get("building_id", "")))
	if def.is_empty():
		return CommandResult.rejected("unknown_building")
	if def["recipe"] == null and not _rs.is_sales(def):
		return CommandResult.rejected("building_unavailable")
	var eid: int = int(state.owners[pid])
	if str(state.enterprise(eid).get("family", "")) != str(def["family"]):
		return CommandResult.rejected("wrong_family")
	if not _rs.family_unlocked(state.level(), str(def["family"])):
		return CommandResult.rejected("family_locked")
	if state.level() < int(def["unlock_level"]):
		return CommandResult.rejected("level_too_low")
	var cost: int = int(def["cost_cents"])
	if state.cash() < cost:
		return CommandResult.rejected("insufficient_funds")
	state.society["cash"] = state.cash() - cost
	var b: Dictionary = {"id": state.next_building_id, "parcel_id": pid, "enterprise_id": eid, "type": str(def["id"]), "level": 1, "progress": 0, "running": false, "lines": [{"queue": [] if _rs.is_sales(def) else [{"recipe": 0, "left": -1}], "progress": 0, "running": false}], "upgrade_to": 0, "upgrade_left": 0, "cycles": 0}
	state.next_building_id += 1
	state.buildings.append(b)
	state.energy[pid] = _rs.energy_cap(1) * 1000
	_start_all(b)
	_save()
	var built_events: Array = [
		GameEvent.make("BuildingBuilt", {"building": b.duplicate(true), "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick),
	]
	built_events.append_array(_gain_xp(_rs.xp_gain("build")))
	_save()
	return CommandResult.ok(built_events)


func _upgrade_building(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var pid: int = int(payload.get("parcel_id", -1))
	var b: Dictionary = state.building_on(pid)
	if b.is_empty():
		return CommandResult.rejected("no_building")
	var to_level: int = int(b["level"]) + 1
	if int(b.get("upgrade_to", 0)) > 0:
		return CommandResult.rejected("upgrading")
	if to_level > _rs.building_max_level():
		return CommandResult.rejected("max_building_level")
	if state.level() < _rs.upgrade_min_player_level(to_level):
		return CommandResult.rejected("level_too_low")
	var cost: int = _rs.upgrade_cost_cents(_rs.building(str(b["type"])), to_level)
	cost = cost * (1000 - mini(_manager_bonus(int(b["enterprise_id"]), "upgrade_cost"), 500)) / 1000
	if state.cash() < cost:
		return CommandResult.rejected("insufficient_funds")
	state.society["cash"] = state.cash() - cost
	# Travaux : le bâtiment ne produit plus pendant `upgrade_hours`, puis passe au niveau supérieur.
	b["upgrade_to"] = to_level
	b["upgrade_left"] = maxi(_rs.upgrade_hours(to_level), 1)
	var events: Array = [
		GameEvent.make("UpgradeStarted", {"building_id": int(b["id"]), "level": to_level, "cost": cost, "hours": int(b["upgrade_left"])}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick),
	]
	_save()
	return CommandResult.ok(events)


func _line_ref(payload: Dictionary) -> Dictionary:
	if not state.has_society():
		return {"error": "no_society"}
	var b: Dictionary = state.building_on(int(payload.get("parcel_id", -1)))
	if b.is_empty():
		return {"error": "no_building"}
	var li: int = int(payload.get("line", 0))
	if li < 0 or li >= (b["lines"] as Array).size():
		return {"error": "unknown_line"}
	return {"b": b, "li": li}


func _check_recipe(b: Dictionary, idx: int) -> bool:
	return idx >= 0 and idx < _rs.recipes_of(_rs.building(str(b["type"]))).size()


## Remplace la file d'une ligne par une production continue.
func _set_production(payload: Dictionary) -> CommandResult:
	var ref: Dictionary = _line_ref(payload)
	if ref.has("error"):
		return CommandResult.rejected(str(ref["error"]))
	var b: Dictionary = ref["b"]
	var li: int = int(ref["li"])
	var idx: int = int(payload.get("recipe", -1))
	if not _check_recipe(b, idx):
		return CommandResult.rejected("unknown_recipe")
	_refund_line(b, li)
	((b["lines"] as Array)[li] as Dictionary)["queue"] = [{"recipe": idx, "left": -1}]
	_start_all(b)
	_save()
	return CommandResult.ok([GameEvent.make("ProductionChanged", {"building_id": int(b["id"]), "line": li, "recipe": idx}, state.tick)])


## Ajoute une commande à la file d'une ligne : `count` cycles (0 ou moins = en continu, jusqu'à la commande suivante).
func _queue_production(payload: Dictionary) -> CommandResult:
	var ref: Dictionary = _line_ref(payload)
	if ref.has("error"):
		return CommandResult.rejected(str(ref["error"]))
	var b: Dictionary = ref["b"]
	var li: int = int(ref["li"])
	var idx: int = int(payload.get("recipe", -1))
	if not _check_recipe(b, idx):
		return CommandResult.rejected("unknown_recipe")
	var q: Array = ((b["lines"] as Array)[li] as Dictionary)["queue"]
	if q.size() >= MAX_QUEUE:
		return CommandResult.rejected("queue_full")
	var count: int = int(payload.get("count", 0))
	q.append({"recipe": idx, "left": count if count > 0 else -1})
	_start_all(b)
	_save()
	return CommandResult.ok([GameEvent.make("ProductionQueued", {"building_id": int(b["id"]), "line": li}, state.tick)])


func _remove_order(payload: Dictionary) -> CommandResult:
	var ref: Dictionary = _line_ref(payload)
	if ref.has("error"):
		return CommandResult.rejected(str(ref["error"]))
	var b: Dictionary = ref["b"]
	var li: int = int(ref["li"])
	var q: Array = ((b["lines"] as Array)[li] as Dictionary)["queue"]
	var index: int = int(payload.get("index", -1))
	if index < 0 or index >= q.size():
		return CommandResult.rejected("unknown_order")
	if index == 0:
		_refund_line(b, li)
	q.remove_at(index)
	_start_all(b)
	_save()
	return CommandResult.ok([GameEvent.make("ProductionQueued", {"building_id": int(b["id"]), "line": li}, state.tick)])


func _ref_price(product_id: String) -> int:
	return MarketRules.price_cents(_rs, state, _seed, product_id)


func _list_product(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var pid: String = str(payload.get("product", ""))
	if _rs.product(pid).is_empty():
		return CommandResult.rejected("unknown_product")
	var qty: int = int(payload.get("qty", 0))
	if qty <= 0 or qty > state.stock(pid):
		return CommandResult.rejected("nothing_to_sell")
	var unit: int = int(payload.get("unit_cents", 0))
	if unit < 1 or unit > _ref_price(pid) * ListingRules.MAX_PRICE_FACTOR:
		return CommandResult.rejected("invalid_price")
	if state.player_listing_count() >= ListingRules.MAX_PLAYER_LISTINGS:
		return CommandResult.rejected("too_many_listings")
	state.add_stock(pid, -qty)
	var l: Dictionary = {"id": state.next_listing_id, "kind": "product", "seller": "player", "seller_name": str(state.society["name"]),
		"product": pid, "qty": qty, "unit_cents": unit, "expires": state.tick + ListingRules.LISTING_HOURS, "employee": {}}
	state.next_listing_id += 1
	state.listings.append(l)
	_save()
	return CommandResult.ok([GameEvent.make("ListingCreated", {"listing": l.duplicate(true)}, state.tick)])


func _list_employee(payload: Dictionary) -> CommandResult:
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")
	var price: int = int(payload.get("price_cents", 0))
	if price < 1 or price > EmployeeRules.value_cents(_rs, e) * ListingRules.MAX_PRICE_FACTOR:
		return CommandResult.rejected("invalid_price")
	if state.player_listing_count() >= ListingRules.MAX_PLAYER_LISTINGS:
		return CommandResult.rejected("too_many_listings")
	state.employees.erase(e)
	e["assigned"] = 0
	e["enterprise"] = 0
	e["suspended"] = false
	var l: Dictionary = {"id": state.next_listing_id, "kind": "employee", "seller": "player", "seller_name": str(state.society["name"]),
		"product": "", "qty": 1, "unit_cents": price, "expires": state.tick + ListingRules.LISTING_HOURS, "employee": e}
	state.next_listing_id += 1
	state.listings.append(l)
	_save()
	return CommandResult.ok([GameEvent.make("ListingCreated", {"listing": l.duplicate(true)}, state.tick), GameEvent.make("EmployeeDismissed", {"employee_id": int(e["id"])}, state.tick)])


## Remet en vente une annonce du joueur avec un nouveau prix et une nouvelle durée.
func _relist(payload: Dictionary) -> CommandResult:
	var l: Dictionary = state.listing(int(payload.get("listing_id", -1)))
	if l.is_empty() or str(l["seller"]) != "player":
		return CommandResult.rejected("unknown_listing")
	var price: int = int(payload.get("price_cents", 0))
	var cap: int = EmployeeRules.value_cents(_rs, l["employee"]) * ListingRules.MAX_PRICE_FACTOR if str(l["kind"]) == "employee" else _ref_price(str(l["product"])) * ListingRules.MAX_PRICE_FACTOR
	if price < 1 or price > cap:
		return CommandResult.rejected("invalid_price")
	l["unit_cents"] = price
	l["expires"] = state.tick + ListingRules.LISTING_HOURS
	_save()
	return CommandResult.ok([GameEvent.make("ListingRelisted", {"listing_id": int(l["id"])}, state.tick)])


## Annonces du joueur arrivées à échéance : retour du stock / de l'employé (décalé si l'équipe est pleine).
func _expire_listings() -> void:
	for l in state.listings.duplicate():
		var d: Dictionary = l
		if str(d["seller"]) != "player" or int(d.get("expires", state.tick + 1)) > state.tick:
			continue
		if str(d["kind"]) == "employee":
			if state.employees.size() >= _rs.max_employees(state.level()):
				d["expires"] = state.tick + 24
				continue
			state.employees.append(d["employee"])
		else:
			state.add_stock(str(d["product"]), int(d["qty"]))
		state.listings.erase(d)
		event_emitted.emit(GameEvent.make("ListingExpired", {"listing_id": int(d["id"])}, state.tick))


func _cancel_listing(payload: Dictionary) -> CommandResult:
	var l: Dictionary = state.listing(int(payload.get("listing_id", -1)))
	if l.is_empty() or str(l["seller"]) != "player":
		return CommandResult.rejected("unknown_listing")
	if str(l["kind"]) == "employee":
		if state.employees.size() >= _rs.max_employees(state.level()):
			return CommandResult.rejected("employee_cap_reached")
		state.employees.append(l["employee"])
	else:
		state.add_stock(str(l["product"]), int(l["qty"]))
	state.listings.erase(l)
	_save()
	return CommandResult.ok([GameEvent.make("ListingCancelled", {"listing_id": int(l["id"])}, state.tick)])


## Achat d'une annonce PNJ (employé : en entier ; matière : `qty` unités, tout par défaut).
func _buy_listing(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var l: Dictionary = state.listing(int(payload.get("listing_id", -1)))
	if l.is_empty() or str(l["seller"]) != "npc":
		return CommandResult.rejected("unknown_listing")
	var events: Array = []
	if str(l["kind"]) == "employee":
		var price: int = int(l["unit_cents"])
		if state.employees.size() >= _rs.max_employees(state.level()):
			return CommandResult.rejected("employee_cap_reached")
		if EmployeeRules.is_manager(l["employee"]) and state.level() < _rs.manager_min_level():
			return CommandResult.rejected("manager_locked")
		if state.cash() < price:
			return CommandResult.rejected("insufficient_funds")
		state.society["cash"] = state.cash() - price
		state.employees.append(l["employee"])
		state.listings.erase(l)
		events.append(GameEvent.make("EmployeeHired", {"employee": (l["employee"] as Dictionary).duplicate(true), "price": price}, state.tick))
	else:
		var qty: int = int(payload.get("qty", -1))
		if qty <= 0 or qty > int(l["qty"]):
			qty = int(l["qty"])
		var cost: int = qty * int(l["unit_cents"])
		if state.cash() < cost:
			return CommandResult.rejected("insufficient_funds")
		state.society["cash"] = state.cash() - cost
		state.add_stock(str(l["product"]), qty)
		l["qty"] = int(l["qty"]) - qty
		if int(l["qty"]) <= 0:
			state.listings.erase(l)
		events.append(GameEvent.make("ListingBought", {"listing_id": int(l["id"]), "product": str(l["product"]), "qty": qty, "cost": cost}, state.tick))
	events.append(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	_save()
	return CommandResult.ok(events)


## Renouvelle les annonces PNJ à chaque époque (24 h de jeu) et fait agir les acheteurs PNJ.
func _refresh_npc_listings() -> void:
	var kept: Array = []
	for l in state.listings:
		if str((l as Dictionary)["seller"]) != "npc":
			kept.append(l)
	var fresh: Array = ListingRules.generate_npc(_rs, _seed, state.tick, state.next_listing_id, _ref_price)
	state.next_listing_id += fresh.size()
	state.listings = kept
	state.listings.append_array(fresh)


func _npc_buyers() -> void:
	for l in state.listings.duplicate():
		var d: Dictionary = l
		if str(d["seller"]) != "player":
			continue
		var ref: int
		if str(d["kind"]) == "employee":
			ref = EmployeeRules.value_cents(_rs, d["employee"])
		else:
			ref = _ref_price(str(d["product"]))
		var ratio: int = int(d["unit_cents"]) * 1000 / maxi(ref, 1)
		var roll: int = absi(hash([_seed, state.tick, int(d["id"])])) % 1000
		if roll >= ListingRules.npc_chance_permille(ratio):
			continue
		var units: int = 1
		if str(d["kind"]) == "product":
			var frac: int = 30 + absi(hash([_seed, state.tick, int(d["id"]), "frac"])) % 71
			units = clampi(int(d["qty"]) * frac / 100, 1, int(d["qty"]))
			d["qty"] = int(d["qty"]) - units
		var revenue: int = units * int(d["unit_cents"]) if str(d["kind"]) == "product" else int(d["unit_cents"])
		if str(d["kind"]) == "employee" or int(d["qty"]) <= 0:
			state.listings.erase(d)
		state.society["cash"] = state.cash() + revenue
		state.society["sales_total"] = int(state.society.get("sales_total", 0)) + revenue
		event_emitted.emit(GameEvent.make("ListingSold", {"listing_id": int(d["id"]), "kind": str(d["kind"]), "product": str(d["product"]), "qty": units, "revenue": revenue}, state.tick))
		for e in _gain_xp(_rs.xp_for_sale(revenue)):
			event_emitted.emit(e)
		event_emitted.emit(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))


## building_id = 0 : l'employé redevient libre.
func _assign_employee(payload: Dictionary) -> CommandResult:
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")
	var bid: int = int(payload.get("building_id", 0))
	var line: int = int(payload.get("line", 0))
	if bid != 0 and EmployeeRules.is_manager(e):
		return CommandResult.rejected("manager_not_worker")
	if bid != 0:
		var target: Dictionary = {}
		for b in state.buildings:
			if int((b as Dictionary)["id"]) == bid:
				target = b
		if target.is_empty():
			return CommandResult.rejected("unknown_building")
		var assigned: int = 0
		for x in state.employees:
			if int((x as Dictionary)["assigned"]) == bid and int((x as Dictionary)["id"]) != int(e["id"]):
				assigned += 1
		if assigned >= _rs.staff_slots(int(target["level"])):
			return CommandResult.rejected("team_full")
		if line < 0 or line >= (target["lines"] as Array).size():
			return CommandResult.rejected("unknown_line")
	e["assigned"] = bid
	e["line"] = line if bid != 0 else 0
	for b in state.buildings:
		if int((b as Dictionary)["id"]) == bid:
			_start_all(b)
	_save()
	return CommandResult.ok([GameEvent.make("EmployeeAssigned", {"employee_id": int(e["id"]), "building_id": bid}, state.tick)])


# --- Énergie par parcelle ----------------------------------------------------------------

func _energy_cap_milli(b: Dictionary) -> int:
	return _rs.energy_cap(int(b["level"])) * 1000


func _energy_now(b: Dictionary) -> int:
	var pid: int = int(b["parcel_id"])
	if not state.energy.has(pid):
		state.energy[pid] = _energy_cap_milli(b)
	return int(state.energy[pid])


func energy_coverage(enterprise_id: int) -> int:
	return EnergyRules.coverage(_rs, state, enterprise_id)


func energy_regen_milli(b: Dictionary) -> int:
	return EnergyRules.regen_milli(_rs, state, b)


func _regen_energy(b: Dictionary) -> void:
	state.energy[int(b["parcel_id"])] = mini(_energy_now(b) + energy_regen_milli(b), _energy_cap_milli(b))


## Dépense `milli` d'énergie sur ces bâtiments, en commençant par les plus chargés.
func _spend_energy(blds: Array, milli: int) -> void:
	var left: int = milli
	var order: Array = blds.duplicate()
	order.sort_custom(func(a: Dictionary, c: Dictionary) -> bool: return _energy_now(a) > _energy_now(c))
	for bv in order:
		if left <= 0:
			return
		var take: int = mini(_energy_now(bv), left)
		state.energy[int((bv as Dictionary)["parcel_id"])] = _energy_now(bv) - take
		left -= take


## Jour de connexion (date du jour fournie par le client) : série de jours consécutifs = rétention.
func _check_in(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var day: String = str(payload.get("date", ""))
	if day.length() != 10:
		return CommandResult.rejected("invalid_date")
	var last: String = str(state.society.get("last_checkin", ""))
	if last == day:
		return CommandResult.ok([])
	var gap: int = 99
	if last != "":
		gap = int((Time.get_unix_time_from_datetime_string(day + "T00:00:00") - Time.get_unix_time_from_datetime_string(last + "T00:00:00")) / 86400)
	state.society["streak"] = int(state.society.get("streak", 0)) + 1 if gap == 1 else 1
	state.society["last_checkin"] = day
	_save()
	return CommandResult.ok([GameEvent.make("CheckedIn", {"streak": int(state.society["streak"])}, state.tick)])


# --- Rétention -----------------------------------------------------------------------------------

func _claim_daily(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var day: String = str(payload.get("date", ""))
	if day == "":
		return CommandResult.rejected("bad_date")
	if str(state.society.get("last_claim", "")) == day:
		return CommandResult.rejected("already_claimed")
	var streak: int = maxi(int(state.society.get("streak", 1)), 1)
	var idx: int = (streak - 1) % _rs.daily_days()
	var cash: int = _rs.daily_cash_cents(idx, state.level())
	var refill: bool = _rs.daily_refills_energy(idx + 1)
	state.society["last_claim"] = day
	state.society["cash"] = state.cash() + cash
	if refill:
		for bv in state.buildings:
			state.energy[int((bv as Dictionary)["parcel_id"])] = _energy_cap_milli(bv)
	var events: Array = [GameEvent.make("DailyClaimed", {"day": idx + 1, "cash": cash, "xp": _rs.daily_xp(idx), "energy": refill}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)]
	events.append_array(_gain_xp(_rs.daily_xp(idx)))
	_save()
	return CommandResult.ok(events)


# --- Ventes aux PNJ (bâtiments de vente) ---------------------------------------------------------

func _sales_building(pid: int) -> Dictionary:
	var b: Dictionary = state.building_on(pid)
	if b.is_empty() or not _rs.is_sales(_rs.building(str(b["type"]))):
		return {}
	return b


## Bonus de vente (‰) : managers de vente et bureau d'entreprise. La capacité vient du niveau du bâtiment (courbe de sales.json).
func _sales_quality(b: Dictionary) -> int:
	var eid: int = int(b["enterprise_id"])
	return 1000 + _manager_bonus(eid, "sales") + _rs.hq_bonus("management", "production_permille_per_level", state.hq_level(eid, "management"))


func _start_sale(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var b: Dictionary = _sales_building(int(payload.get("parcel_id", -1)))
	if b.is_empty():
		return CommandResult.rejected("not_sales_building")
	var li: int = int(payload.get("line", 0))
	if li < 0 or li >= (b["lines"] as Array).size():
		return CommandResult.rejected("bad_line")
	var line: Dictionary = (b["lines"] as Array)[li]
	if not (line.get("sale", {}) as Dictionary).is_empty():
		return CommandResult.rejected("line_busy")
	var pid: String = str(payload.get("product", ""))
	if _rs.product(pid).is_empty():
		return CommandResult.rejected("unknown_product")
	var def: Dictionary = _rs.building(str(b["type"]))
	if not _rs.building_sells(def, pid):
		return CommandResult.rejected("not_sellable_here")
	var qty: int = int(payload.get("qty", 0))
	if qty <= 0 or qty > state.stock(pid):
		return CommandResult.rejected("not_enough_stock")
	var reserved: int = 0
	for ln in b["lines"]:
		reserved += int(((ln as Dictionary).get("sale", {}) as Dictionary).get("left", 0))
	if reserved + qty > _rs.sales_storage(def, int(b["level"])):
		return CommandResult.rejected("storage_full")
	var unit: int = int(payload.get("unit_cents", 0))
	if unit < 1 or unit > _ref_price(pid) * ListingRules.MAX_PRICE_FACTOR:
		return CommandResult.rejected("bad_price")
	state.add_stock(pid, -qty)
	line["sale"] = {"product": pid, "qty": qty, "left": qty, "unit_cents": unit, "acc": 0, "earned": 0}
	_save()
	return CommandResult.ok([GameEvent.make("SaleStarted", {"parcel_id": int(b["parcel_id"]), "line": li, "product": pid, "qty": qty}, state.tick)])


func _cancel_sale(payload: Dictionary) -> CommandResult:
	var b: Dictionary = _sales_building(int(payload.get("parcel_id", -1)))
	if b.is_empty():
		return CommandResult.rejected("not_sales_building")
	var li: int = int(payload.get("line", 0))
	if li < 0 or li >= (b["lines"] as Array).size():
		return CommandResult.rejected("bad_line")
	var line: Dictionary = (b["lines"] as Array)[li]
	var sale: Dictionary = line.get("sale", {})
	if sale.is_empty():
		return CommandResult.rejected("no_sale")
	state.add_stock(str(sale["product"]), int(sale["left"]))
	line["sale"] = {}
	_save()
	return CommandResult.ok([GameEvent.make("SaleCancelled", {"parcel_id": int(b["parcel_id"]), "line": li}, state.tick)])


## Vitesse d'écoulement d'une vente (millièmes d'unité par heure de jeu) :
## vitesse de base du produit × courbe du niveau du bâtiment × bonus × facteur de prix (tolérance propre au bâtiment).
func sale_rate_milli(b: Dictionary, sale: Dictionary) -> int:
	var def: Dictionary = _rs.building(str(b["type"]))
	var ref: int = maxi(_ref_price(str(sale["product"])) * _rs.sales_tolerance_permille(def) / 1000, 1)
	var ratio: int = int(sale["unit_cents"]) * 1000 / ref
	var base: int = _rs.product_sale_speed_milli(str(sale["product"])) * _rs.sales_level_curve_permille(int(b["level"])) / 1000
	return base * _sales_quality(b) / 1000 * _rs.sales_speed_permille(ratio) / 1000


func _tick_sales(b: Dictionary) -> void:
	var eid: int = int(b["enterprise_id"])
	var earned_total: int = 0
	for ln in b["lines"]:
		var line: Dictionary = ln
		var sale: Dictionary = line.get("sale", {})
		if sale.is_empty():
			continue
		sale["acc"] = int(sale["acc"]) + sale_rate_milli(b, sale)
		var units: int = mini(int(sale["acc"]) / 1000, int(sale["left"]))
		sale["acc"] = int(sale["acc"]) % 1000
		if units <= 0:
			continue
		var pid: String = str(sale["product"])
		var revenue: int = units * int(sale["unit_cents"])
		revenue = revenue * (1000 + _manager_bonus(eid, "sales")) / 1000
		revenue = revenue * (1000 + _rs.sales_bonus_permille(state.level())) / 1000
		MarketRules.register_sale(state, pid, units)
		sale["left"] = int(sale["left"]) - units
		sale["earned"] = int(sale["earned"]) + revenue
		state.society["cash"] = state.cash() + revenue
		state.society["sales_total"] = int(state.society.get("sales_total", 0)) + revenue
		earned_total += revenue
		event_emitted.emit(GameEvent.make("ProductSold", {"product": pid, "qty": units, "revenue": revenue, "quiet": true}, state.tick))
		for e in _gain_xp(_rs.xp_for_sale(revenue)):
			event_emitted.emit(e)
		if int(sale["left"]) <= 0:
			event_emitted.emit(GameEvent.make("SaleDone", {"parcel_id": int(b["parcel_id"]), "product": pid, "earned": int(sale["earned"])}, state.tick))
			line["sale"] = {}
	if earned_total > 0:
		event_emitted.emit(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))


# --- Contrats entre joueurs ----------------------------------------------------------------------
# Livraison quotidienne d'une marchandise contre de l'argent (versé par l'acheteur au vendeur) ;
# le vendeur dépense de l'énergie pour livrer. En solo, des sociétés simulées jouent l'autre partie.

func _deals() -> Array:
	return state.society.get("deals", [])


func _deal(id: int) -> Dictionary:
	for d in _deals():
		if int((d as Dictionary)["id"]) == id:
			return d
	return {}


func _count_deals(status: String) -> int:
	var n: int = 0
	for d in _deals():
		if str((d as Dictionary)["status"]) == status:
			n += 1
	return n


func _new_deal(role: String, partner: String, product: String, qty: int, unit: int, status: String, proposer: String) -> Dictionary:
	var id: int = int(state.society.get("next_deal_id", 1))
	state.society["next_deal_id"] = id + 1
	var d: Dictionary = {"id": id, "role": role, "partner": partner, "product": product, "qty": qty, "unit_cents": unit, "status": status, "proposer": proposer, "delivered": 0, "balance": 0, "fails": 0}
	var list: Array = _deals()
	list.append(d)
	state.society["deals"] = list
	return d


## Produits fabriqués (sorties) ou consommés (entrées) par les bâtiments du joueur.
func _deal_pool(outputs: bool) -> Array:
	var pool: Array = []
	for bv in state.buildings:
		for rec in _rs.recipes_of(_rs.building(str((bv as Dictionary)["type"]))):
			for o in (rec as Dictionary)["outputs" if outputs else "inputs"]:
				var pid: String = str((o as Dictionary)["product"])
				if not pool.has(pid):
					pool.append(pid)
	return pool


## Chaque jour, une société simulée peut proposer un contrat au joueur.
func _refresh_deals() -> void:
	if not state.has_society() or _count_deals("proposed") >= _rs.deal_param("max_proposals"):
		return
	var h: int = absi(hash([_seed, state.tick, "deal"]))
	var role: String = "seller" if h % 2 == 0 else "buyer"
	var pool: Array = _deal_pool(role == "seller")
	if pool.is_empty():
		pool = _deal_pool(true)
		role = "seller"
	if pool.is_empty():
		return
	var product: String = str(pool[(h / 3) % pool.size()])
	var ref: int = _ref_price(product)
	var unit: int = maxi(ref * (900 + (h / 11) % 250) / 1000, 1)
	var qty: int = (_rs.deal_param("qty_base") + _rs.deal_param("qty_per_level") * state.level()) * (50 + (h / 7) % 60) / 100
	qty = maxi(10, qty / 10 * 10)
	_new_deal(role, str(ListingRules.NPC_SELLERS[(h / 13) % ListingRules.NPC_SELLERS.size()]), product, qty, unit, "proposed", "sim")
	event_emitted.emit(GameEvent.make("DealUpdated", {}, state.tick))


func _propose_deal(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var role: String = str(payload.get("role", ""))
	if role != "seller" and role != "buyer":
		return CommandResult.rejected("bad_role")
	var pid: String = str(payload.get("product", ""))
	if _rs.product(pid).is_empty():
		return CommandResult.rejected("unknown_product")
	var qty: int = int(payload.get("qty", 0))
	var unit: int = int(payload.get("unit_cents", 0))
	if qty <= 0:
		return CommandResult.rejected("bad_qty")
	var ref: int = _ref_price(pid)
	if unit < 1 or unit > ref * ListingRules.MAX_PRICE_FACTOR:
		return CommandResult.rejected("bad_price")
	if _count_deals("active") >= _rs.deal_param("max_active"):
		return CommandResult.rejected("too_many_deals")
	var ratio: int = unit * 1000 / maxi(ref, 1)
	# la société simulée répond tout de suite : un acheteur refuse un prix trop haut, un vendeur un prix trop bas
	if role == "seller" and ratio > _rs.deal_param("buyer_max_ratio_permille"):
		return CommandResult.rejected("deal_refused")
	if role == "buyer" and ratio < _rs.deal_param("seller_min_ratio_permille"):
		return CommandResult.rejected("deal_refused")
	var h: int = absi(hash([_seed, state.tick, int(state.society.get("next_deal_id", 1))]))
	var partner: String = str(payload.get("partner", ""))
	if partner == "":
		partner = str(ListingRules.NPC_SELLERS[h % ListingRules.NPC_SELLERS.size()])
	var d: Dictionary = _new_deal(role, partner, pid, qty, unit, "proposed", "player")
	var fail: String = _activate_deal(d)   # la société simulée accepte aussitôt : première livraison immédiate
	if fail != "":
		_deals().erase(d)   # refus immédiat : rien n'est enregistré
		_save()
		return CommandResult.rejected(fail)
	_save()
	return CommandResult.ok([GameEvent.make("DealUpdated", {"id": int(d["id"])}, state.tick)])


func _answer_deal(payload: Dictionary) -> CommandResult:
	var d: Dictionary = _deal(int(payload.get("id", -1)))
	if d.is_empty() or str(d["status"]) != "proposed":
		return CommandResult.rejected("unknown_deal")
	if bool(payload.get("accept", false)):
		if _count_deals("active") >= _rs.deal_param("max_active"):
			return CommandResult.rejected("too_many_deals")
		var fail: String = _activate_deal(d)
		if fail != "":
			_save()
			return CommandResult.rejected(fail)
	else:
		_deals().erase(d)
	_save()
	return CommandResult.ok([GameEvent.make("DealUpdated", {"id": int(d["id"])}, state.tick)])


func _cancel_deal(payload: Dictionary) -> CommandResult:
	var d: Dictionary = _deal(int(payload.get("id", -1)))
	if d.is_empty():
		return CommandResult.rejected("unknown_deal")
	if str(d["status"]) == "active":
		_end_deal(d, "resigned")
	else:
		_deals().erase(d)
	_save()
	return CommandResult.ok([GameEvent.make("DealUpdated", {"id": int(d["id"])}, state.tick)])


## Énergie (millièmes) que le vendeur dépense pour livrer `qty` unités, et bâtiments qui la fournissent.
func _delivery_sources(pid: String) -> Array:
	var eid: int = state.enterprise_for_families(_rs.product_family(pid), "")
	var sources: Array = []
	for bv in state.buildings:
		if eid < 0 or int((bv as Dictionary)["enterprise_id"]) == eid:
			sources.append(bv)
	if sources.is_empty():
		sources = state.buildings.duplicate()
	return [eid, sources]


func _delivery_energy_milli(eid: int, qty: int) -> int:
	var cut: int = mini(_rs.hq_bonus("logistics", "sale_energy_cut_permille_per_level", state.hq_level(eid, "logistics")), 600)
	var per: int = _rs.energy_sale_units_per_energy()
	return (qty * maxi(1000 - cut, 1) + per - 1) / per


## Énergie (unités entières, arrondie au supérieur) que coûte une livraison du contrat au vendeur.
func deal_energy_cost(d: Dictionary) -> int:
	var src: Array = _delivery_sources(str(d["product"]))
	return (_delivery_energy_milli(int(src[0]), int(d["qty"])) + 999) / 1000


## Une livraison du contrat `d` : renvoie "" si elle a eu lieu, sinon la raison de l'échec.
func _deliver_deal(d: Dictionary) -> String:
	var qty: int = int(d["qty"])
	var pid: String = str(d["product"])
	var total: int = qty * int(d["unit_cents"])
	if str(d["role"]) == "seller":
		var src: Array = _delivery_sources(pid)
		var need: int = _delivery_energy_milli(int(src[0]), qty)
		var avail: int = 0
		for sv in src[1]:
			avail += _energy_now(sv)
		if state.stock(pid) < qty:
			return "not_enough_stock"
		if avail < need:
			return "no_energy"
		_spend_energy(src[1], need)
		state.add_stock(pid, -qty)
		state.society["cash"] = state.cash() + total
		state.society["sales_total"] = int(state.society.get("sales_total", 0)) + total
		d["balance"] = int(d["balance"]) + total
	else:
		if state.cash() < total:
			return "insufficient_funds"
		state.society["cash"] = state.cash() - total
		state.add_stock(pid, qty)
		d["balance"] = int(d["balance"]) - total
	d["delivered"] = int(d["delivered"]) + qty
	d["next"] = state.tick + _rs.deal_param("interval_hours")
	event_emitted.emit(GameEvent.make("DealDelivered", {"id": int(d["id"]), "qty": qty, "product": pid, "role": str(d["role"]), "total": total}, state.tick))
	event_emitted.emit(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	if str(d["role"]) == "seller":
		for e in _gain_xp(_rs.xp_for_sale(total)):
			event_emitted.emit(e)
	return ""


## Contrat terminé (annulé) : il reste dans l'historique, sans pénalité.
func _end_deal(d: Dictionary, reason: String) -> void:
	d["status"] = "ended"
	d["end_reason"] = reason
	d["ended_at"] = state.tick
	var ended: Array = []
	for x in _deals():
		if str((x as Dictionary)["status"]) == "ended":
			ended.append(x)
	while ended.size() > 10:
		_deals().erase(ended.pop_front())
	event_emitted.emit(GameEvent.make("DealEnded", {"id": int(d["id"]), "reason": reason, "partner": str(d["partner"])}, state.tick))


## Active un contrat accepté : première livraison tout de suite ; si elle échoue, le contrat est annulé.
func _activate_deal(d: Dictionary) -> String:
	d["status"] = "active"
	var fail: String = _deliver_deal(d)
	if fail != "":
		_end_deal(d, fail)
	return fail


## Échéance des contrats actifs : une livraison toutes les 24 h de jeu après l'acceptation. Un manquement annule le contrat.
func _run_deals() -> void:
	for dv in _deals().duplicate():
		var d: Dictionary = dv
		if str(d["status"]) != "active" or int(d.get("next", 0)) > state.tick:
			continue
		var fail: String = _deliver_deal(d)
		if fail != "":
			_end_deal(d, fail)


## Mémorise l'instant de la dernière activité (pour la progression hors ligne).
func touch(now_unix: float) -> void:
	if state.has_society():
		state.society["last_seen"] = now_unix
		_save()


## À l'ouverture : fait avancer la partie du temps passé hors ligne (plafonné) et résume ce qui s'est passé.
func apply_offline(now_unix: float) -> Dictionary:
	if not state.has_society():
		return {}
	var last: float = float(state.society.get("last_seen", 0.0))
	state.society["last_seen"] = now_unix
	if last <= 0.0 or now_unix <= last:
		return {}
	var real: float = minf(now_unix - last, _rs.offline_cap_hours() * 3600.0)
	var hours: int = int(real / GameTime.tick_real_seconds(_rs.time_scale(), _rs.tick_game_hours())) * _rs.tick_game_hours()
	if hours < _rs.offline_min_game_hours():
		return {}
	var cash0: int = state.cash()
	var inv0: Dictionary = state.inventory.duplicate()
	var level0: int = state.level()
	advance(hours)
	var stock: Dictionary = {}
	for k in state.inventory:
		var d: int = int(state.inventory[k]) - int(inv0.get(k, 0))
		if d != 0:
			stock[str(k)] = d
	_save()
	return {"real_seconds": real, "game_hours": hours, "cash_delta": state.cash() - cash0, "stock": stock, "level_ups": state.level() - level0}


# --- Bâtiments d'entreprise ------------------------------------------------------------------

func _upgrade_hq(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var ent: Dictionary = state.enterprise(int(payload.get("enterprise_id", -1)))
	if ent.is_empty():
		return CommandResult.rejected("unknown_enterprise")
	var kind: String = str(payload.get("kind", ""))
	if _rs.hq_kind(kind).is_empty():
		return CommandResult.rejected("unknown_hq")
	var hq: Dictionary = ent["hq"]
	if int(hq["upgrade_to"]) > 0:
		return CommandResult.rejected("hq_busy")
	var place: Dictionary = hq["place"]
	var new_spot: bool = not place.has(kind)
	var spot_pid: int = int(payload.get("parcel_id", 0))
	var spot_slot: int = int(payload.get("slot", -1))
	if new_spot:   # première construction : uniquement sur un emplacement libre d'une parcelle bâtie de l'entreprise
		if spot_pid <= 0 or spot_slot < 0 or spot_slot >= GameState.HQ_SLOTS:
			return CommandResult.rejected("hq_needs_spot")
		if int(state.owners.get(spot_pid, -1)) != int(ent["id"]) or state.building_on(spot_pid).is_empty():
			return CommandResult.rejected("bad_spot")
		if state.hq_at(spot_pid, spot_slot) != "":
			return CommandResult.rejected("spot_taken")
	var to_level: int = int(hq[kind]) + 1
	if to_level > _rs.hq_max_level():
		return CommandResult.rejected("max_level")
	if state.level() < _rs.hq_min_player_level(to_level):
		return CommandResult.rejected("level_too_low")
	var cost: int = _rs.hq_cost_cents(kind, to_level)
	if state.cash() < cost:
		return CommandResult.rejected("insufficient_funds")
	state.society["cash"] = state.cash() - cost
	if new_spot:
		place[kind] = {"parcel": spot_pid, "slot": spot_slot}
	hq["upgrade_kind"] = kind
	hq["upgrade_to"] = to_level
	hq["upgrade_left"] = maxi(_rs.hq_hours(to_level), 1)
	_save()
	return CommandResult.ok([GameEvent.make("HqUpgradeStarted", {"enterprise_id": int(ent["id"]), "kind": kind, "level": to_level, "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)])


## Anciennes sauvegardes : les bâtiments d'entreprise déjà construits reçoivent un emplacement.
func _migrate_hq() -> void:
	for en in state.enterprises:
		var hq: Dictionary = (en as Dictionary)["hq"]
		for k in _rs.hq_kinds():
			var kind: String = str((k as Dictionary)["id"])
			var active: bool = int(hq[kind]) > 0 or str(hq["upgrade_kind"]) == kind
			if not active or (hq["place"] as Dictionary).has(kind):
				continue
			for pid in state.parcels_of(int((en as Dictionary)["id"])):
				if state.building_on(int(pid)).is_empty():
					continue
				for slot in GameState.HQ_SLOTS:
					if state.hq_at(int(pid), slot) == "" and not (hq["place"] as Dictionary).has(kind):
						(hq["place"] as Dictionary)[kind] = {"parcel": int(pid), "slot": slot}


func _tick_hq() -> void:
	for en in state.enterprises:
		var hq: Dictionary = (en as Dictionary)["hq"]
		if int(hq["upgrade_to"]) <= 0:
			continue
		hq["upgrade_left"] = int(hq["upgrade_left"]) - 1
		if int(hq["upgrade_left"]) <= 0:
			hq[str(hq["upgrade_kind"])] = int(hq["upgrade_to"])
			event_emitted.emit(GameEvent.make("HqUpgraded", {"enterprise_id": int((en as Dictionary)["id"]), "kind": str(hq["upgrade_kind"]), "level": int(hq["upgrade_to"])}, state.tick))
			hq["upgrade_kind"] = ""
			hq["upgrade_to"] = 0
			hq["upgrade_left"] = 0
			for e in _gain_xp(_rs.xp_gain("upgrade")):
				event_emitted.emit(e)


## Bonus (‰) du manager d'une entreprise pour un domaine (0 sans manager).
func _manager_bonus(enterprise_id: int, kind: String) -> int:
	return EmployeeRules.manager_bonus_permille(_rs, state.manager_of(enterprise_id), kind)


## Affecte un manager à une entreprise (un seul par entreprise) ; enterprise_id 0 = le libérer.
func _assign_manager(payload: Dictionary) -> CommandResult:
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")
	if not EmployeeRules.is_manager(e):
		return CommandResult.rejected("not_a_manager")
	var eid: int = int(payload.get("enterprise_id", 0))
	if eid != 0:
		if state.enterprise(eid).is_empty():
			return CommandResult.rejected("unknown_enterprise")
		for x in state.employees:
			var xd: Dictionary = x
			if str(xd.get("role", "worker")) == "manager" and int(xd.get("enterprise", 0)) == eid and int(xd["id"]) != int(e["id"]):
				return CommandResult.rejected("manager_taken")
	e["enterprise"] = eid
	_save()
	return CommandResult.ok([GameEvent.make("ManagerAssigned", {"employee_id": int(e["id"]), "enterprise_id": eid}, state.tick)])


func _dismiss_employee(payload: Dictionary) -> CommandResult:
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")
	state.employees.erase(e)
	_save()
	return CommandResult.ok([GameEvent.make("EmployeeDismissed", {"employee_id": int(e["id"])}, state.tick)])


# --- Temps et production ------------------------------------------------------------

func advance(hours: int) -> void:
	if hours <= 0:
		return
	for h in mini(hours, 24 * 30):
		state.tick += 1
		if state.has_society():
			MarketRules.hourly(_rs, state, _seed)
			if state.tick % 24 == 0:
				_pay_wages()
				_refresh_npc_listings()
				_refresh_deals()
			_run_deals()
			_npc_buyers()
			_expire_listings()
		var produced: Array = []
		_tick_hq()
		for bv in state.buildings:
			var b: Dictionary = bv
			_regen_energy(b)
			if int(b.get("upgrade_to", 0)) > 0:
				b["upgrade_left"] = int(b["upgrade_left"]) - 1
				if int(b["upgrade_left"]) <= 0:
					b["level"] = int(b["upgrade_to"])
					while (b["lines"] as Array).size() < _rs.lines_for(_rs.building(str(b["type"])), int(b["level"])):
						(b["lines"] as Array).append({"queue": [], "progress": 0, "running": false})
					b["upgrade_to"] = 0
					b["upgrade_left"] = 0
					event_emitted.emit(GameEvent.make("BuildingUpgraded", {"building_id": int(b["id"]), "level": int(b["level"])}, state.tick))
					for e in _gain_xp(_rs.xp_gain("upgrade")):
						event_emitted.emit(e)
				continue
			if _rs.is_sales(_rs.building(str(b["type"]))):
				_tick_sales(b)
				continue
			var lines: Array = b["lines"]
			for li in lines.size():
				var line: Dictionary = lines[li]
				if (line["queue"] as Array).is_empty():
					line["running"] = false
					continue
				if not bool(line["running"]):
					_try_start(b, li)
					continue
				var team: Array = state.team_of_line(int(b["id"]), li)
				if team.is_empty():
					continue   # personne sur la ligne : le cycle est en pause
				line["progress"] = int(line["progress"]) + 1
				var order: Dictionary = (line["queue"] as Array)[0]
				var recipe: Dictionary = _rs.recipe_at(_rs.building(str(b["type"])), int(order["recipe"]))
				if int(line["progress"]) >= int(recipe["cycle_hours"]):
					var yield_pm: int = EmployeeRules.team_yield_permille(_rs, team, str(_rs.building(str(b["type"]))["family"]))
					yield_pm = yield_pm * (1000 + _manager_bonus(int(b["enterprise_id"]), "production") + _rs.hq_bonus("management", "production_permille_per_level", state.hq_level(int(b["enterprise_id"]), "management"))) / 1000
					for o in recipe["outputs"]:
						state.add_stock(str((o as Dictionary)["product"]), int(round(float((o as Dictionary)["qty"]) * float(yield_pm) / 1000.0 * float(_rs.building_output_permille(int(b["level"]))) / 1000.0)))
					produced.append({"building_id": int(b["id"]), "type": str(b["type"]), "line": li})
					line["progress"] = 0
					line["running"] = false
					b["cycles"] = int(b.get("cycles", 0)) + 1
					if int(order["left"]) > 0:
						order["left"] = int(order["left"]) - 1
						if int(order["left"]) <= 0:
							(line["queue"] as Array).pop_front()
					elif (line["queue"] as Array).size() > 1:
						(line["queue"] as Array).pop_front()   # production continue : cède la place à la commande suivante
					_try_start(b, li)
			_sync_building(b)
		if not produced.is_empty():
			event_emitted.emit(GameEvent.make("ProductionDone", {"batches": produced}, state.tick))
			for e in _gain_xp(_rs.xp_gain("cycle") * produced.size()):
				event_emitted.emit(e)
	if state.has_society():
		event_emitted.emit(GameEvent.make("MarketTick", {}, state.tick))
	_save()


## Salaires quotidiens : si la société ne peut pas tout payer, les employés sont suspendus.
func _pay_wages() -> void:
	var total: int = 0
	for e in state.employees:
		total += EmployeeRules.wage_cents_per_day(_rs, e)
	if total <= 0:
		return
	var cut: int = 0
	for en in state.enterprises:
		cut += _manager_bonus(int((en as Dictionary)["id"]), "wages")
	total = total * (1000 - mini(cut, 300)) / 1000
	var can_pay: bool = state.cash() >= total
	if can_pay:
		state.society["cash"] = state.cash() - total
	for e in state.employees:
		(e as Dictionary)["suspended"] = not can_pay
	event_emitted.emit(GameEvent.make("WagesPaid" if can_pay else "WagesUnpaid", {"total": total}, state.tick))


## Lance un cycle sur une ligne si elle a un employé, une commande en file et les intrants (consommés au démarrage).
func _try_start(b: Dictionary, li: int) -> void:
	var line: Dictionary = (b["lines"] as Array)[li]
	if (line["queue"] as Array).is_empty() or state.team_of_line(int(b["id"]), li).is_empty():
		line["running"] = false
		_sync_building(b)
		return
	var recipe: Dictionary = _rs.recipe_at(_rs.building(str(b["type"])), int(((line["queue"] as Array)[0] as Dictionary)["recipe"]))
	for i in recipe["inputs"]:
		if state.stock(str((i as Dictionary)["product"])) < int((i as Dictionary)["qty"]):
			line["running"] = false
			_sync_building(b)
			return
	var family: String = str(_rs.building(str(b["type"]))["family"])
	var e_cost: int = _rs.energy_cycle_cost(family, recipe) * 1000
	if _energy_now(b) < e_cost:
		line["running"] = false   # pas assez d'énergie : la recharge automatique relancera le cycle
		_sync_building(b)
		return
	for o in recipe["outputs"]:
		if state.stock(str((o as Dictionary)["product"])) >= _rs.warehouse_capacity(state.hq_level(int(b["enterprise_id"]), "warehouse")):
			line["running"] = false   # entrepôt plein
			_sync_building(b)
			return
	for i in recipe["inputs"]:
		state.add_stock(str((i as Dictionary)["product"]), -int((i as Dictionary)["qty"]))
	state.energy[int(b["parcel_id"])] = _energy_now(b) - e_cost
	line["running"] = true
	line["progress"] = 0
	_sync_building(b)


func _start_all(b: Dictionary) -> void:
	if int(b.get("upgrade_to", 0)) > 0:
		return
	var lines: Array = b["lines"]
	for li in lines.size():
		if not bool((lines[li] as Dictionary)["running"]):
			_try_start(b, li)


## Champs agrégés (compatibilité) : running = une ligne tourne ; progress = celui de la ligne 0.
func _sync_building(b: Dictionary) -> void:
	var any: bool = false
	for ln in b["lines"]:
		if bool((ln as Dictionary)["running"]):
			any = true
	b["running"] = any
	b["progress"] = int(((b["lines"] as Array)[0] as Dictionary)["progress"])


## Rend les intrants d'un cycle en cours sur une ligne (annulation / changement de commande).
func _refund_line(b: Dictionary, li: int) -> void:
	var line: Dictionary = (b["lines"] as Array)[li]
	if bool(line["running"]) and not (line["queue"] as Array).is_empty():
		var recipe: Dictionary = _rs.recipe_at(_rs.building(str(b["type"])), int(((line["queue"] as Array)[0] as Dictionary)["recipe"]))
		for i in recipe["inputs"]:
			state.add_stock(str((i as Dictionary)["product"]), int((i as Dictionary)["qty"]))
		var fam_r: String = str(_rs.building(str(b["type"]))["family"])
		state.energy[int(b["parcel_id"])] = mini(_energy_now(b) + _rs.energy_cycle_cost(fam_r, recipe) * 1000, _energy_cap_milli(b))
	line["running"] = false
	line["progress"] = 0


## Ajoute de l'XP à la société ; retourne les événements (XpGained, et LevelUp par niveau franchi).
func _gain_xp(amount: int) -> Array:
	var events: Array = []
	if amount <= 0 or not state.has_society():
		return events
	state.society["xp"] = int(state.society.get("xp", 0)) + amount
	events.append(GameEvent.make("XpGained", {"xp": amount}, state.tick))
	while state.level() < _rs.max_level() and int(state.society["xp"]) >= _rs.xp_to_next(state.level()):
		state.society["xp"] = int(state.society["xp"]) - _rs.xp_to_next(state.level())
		state.society["level"] = state.level() + 1
		events.append(GameEvent.make("LevelUp", {"level": state.level(), "unlocks": Array(_rs.unlocks_at(state.level()))}, state.tick))
	return events


func _reset() -> CommandResult:
	state = GameState.new()
	if save_path != "" and FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	return CommandResult.ok([GameEvent.make("GameReset", {}, state.tick)])


func _new_enterprise(family: String) -> Dictionary:
	var e: Dictionary = {
		"id": state.next_enterprise_id,
		"name": "%s %s" % [_rs.enterprise_label(family), str(state.society.get("name", ""))],
		"family": family,
		"hq": GameState._hq_from({}),
	}
	state.next_enterprise_id += 1
	state.enterprises.append(e)
	return e


# --- Sauvegarde ------------------------------------------------------------------

func _save() -> void:
	if save_path == "":
		return
	var f: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		push_warning("Sauvegarde impossible : " + save_path)
		return
	f.store_string(JSON.stringify({"version": SAVE_VERSION, "world_seed": _seed, "state": state.to_dict()}))


func _load() -> void:
	if save_path == "" or not FileAccess.file_exists(save_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	if int(d.get("version", 0)) != SAVE_VERSION or int(d.get("world_seed", -1)) != _seed:
		return
	var loaded: GameState = GameState.from_dict(d.get("state", {}))
	for pid in loaded.owners:
		if not _parcels.has(int(pid)):
			return
	state = loaded
	_migrate_hq()
	if state.has_society():
		var has_npc: bool = false
		for l in state.listings:
			has_npc = has_npc or str((l as Dictionary)["seller"]) == "npc"
		if not has_npc:
			_refresh_npc_listings()
