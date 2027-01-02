class_name LocalAuthority
extends GameAuthority
## Autorité locale (prototype solo) : valide les commandes, modifie l'état, émet des
## événements et sauvegarde. Commandes : Ping, FoundSociety, SetAvatar, AcquireParcel, BuildBuilding, UpgradeBuilding, StartProduction, StartSale, CancelSale, ProposeDeal, AnswerDeal, CancelDeal, ListProduct, ListEmployee, CancelListing, BuyListing, AssignEmployee, DismissEmployee, ResetGame.

const DealRules := preload("res://empire/core/game/deal_rules.gd")
const Investment := preload("res://empire/core/game/investment.gd")
const Demolition := preload("res://empire/core/game/demolition.gd")
const Materials := preload("res://empire/core/game/work_materials.gd")
const SAVE_VERSION: int = 6   # 2 : stocks par entreprise, énergie commune, formation ; 3 : production unité par unité (voir _migrate_state)
const STARTER_ID: int = 1000000
const MAX_TEAM: int = 2   # ancien plafond fixe (voir Ruleset.staff_slots)
const MAX_QUEUE: int = 6
const MAX_UNITS_PER_TICK: int = ProductionRules.MAX_UNITS_PER_TICK

var state: GameState = GameState.new()
var save_path: String = ""
var tick_milliseconds: int = 3600000
var _wall_ms := -1
var _wake_wall_ms := 0
var boost_phase: Callable  # Millisecondes naturellement écoulées depuis le dernier tick.
var load_error: String = ""

var _rs: Ruleset
var _seed: int = 2026
var _world: Dictionary = {}
var _parcels: Dictionary = {}            # id -> parcelle
## En solo, les PNJ et le Bureau alimentent le marché local. En ligne, WorldHost gère le Bureau commun.
var npc_employee_market: bool = true
var _results_by_command: Dictionary = {} # command_id -> CommandResult (idempotence)
var dedupe_commands: bool = true         # solo : mémorise les résultats ; serveur : l'idempotence durable est celle de la base (par monde et par compte)


## `p_world` permet d'injecter un monde déjà généré (tests) ; sinon il est généré.
func start(rs: Ruleset, world_seed: int, p_save_path: String = "") -> void:
	setup(rs, world_seed, p_save_path, {})


func setup(rs: Ruleset, world_seed: int, p_save_path: String, p_world: Dictionary) -> void:
	load_error = ""
	_rs = rs
	tick_milliseconds = maxi(1, roundi(GameTime.tick_real_seconds(rs.time_scale(), rs.tick_game_hours()) * 1000))
	_seed = world_seed
	save_path = p_save_path
	_set_world(p_world if not p_world.is_empty() else ParcelAtlas.world(world_seed))
	state = GameState.new()
	_load()


func _set_world(value: Dictionary) -> void:
	_world = value
	_parcels.clear()
	for p in _world["parcels"]:
		var d: Dictionary = p
		_parcels[int(d["id"])] = d


## Le mode et l’instant sont fournis par l'horloge pendant le rattrapage.
var cash_mode := "hand"
var cash_time_ms: int = 0
var _cash_command: GameCommand
var _saved_cash_commands: Dictionary = {}


func _cash_entry(soc: Dictionary, entries: Array, delta: int, reason: String, source: String, details: Dictionary) -> void:
	if delta == 0 and reason != Demolition.REASON:
		return
	var before := int(soc.get("cash", 0))
	var stamp := cash_time_ms if cash_time_ms > 0 else roundi(Time.get_unix_time_from_system() * 1000)
	var seq := int(soc.get("cash_sequence", 0)) + 1
	soc.cash_sequence = seq
	soc.cash_since_ms = mini(int(soc.get("cash_since_ms", stamp)), stamp)
	soc.cash = before + delta
	var row := {"seq": seq, "at_ms": stamp, "mode": cash_mode, "reason": reason, "source": source,
		"net": delta, "before_cents": before, "after_cents": soc.cash, "details": details.duplicate(true)}
	if dedupe_commands and _cash_command != null:
		row.command_id = _cash_command.command_id
		row.fingerprint = _cash_fingerprint(_cash_command)
	entries.append(row)


static func _cash_fingerprint(command: GameCommand) -> String:
	# La relecture JSON normalise les entiers de la commande et de sa copie enregistrée.
	return (command.type + JSON.stringify(JSON.parse_string(JSON.stringify(command.payload)))).sha256_text()


func record_cash(delta: int, reason: String, source: String, details: Dictionary = {}) -> void:
	_cash_entry(state.society, state.cash_entries, delta, reason, source, details)


func current_tick() -> int:
	return state.tick


func world() -> Dictionary:
	return _world


func snapshot() -> Dictionary:
	return state.to_dict()


func submit(command: GameCommand) -> CommandResult:
	if _wall_ms >= 0:
		sync_wall(roundi(Time.get_unix_time_from_system() * 1000), true)
	if not load_error.is_empty():
		return CommandResult.rejected("migration_blocked", load_error)
	var payload := command.payload
	if command.type == "QuoteMaterials":
		return Materials.proposal(Materials.quote(_rs, state, payload, []), state.tick)
	if command.type in ["BuildBuilding","StartProduction","RemoveOrder","UpgradeBuilding","UpgradeParcel","UpgradeHq","StartSale","CancelSale","CedeParcel"] and state.for_sale(int(payload.get("parcel_id",0))):
		return CommandResult.rejected("parcel_for_sale", "Cette parcelle est aux enchères.")
	if command.type == "AssignEmployee":
		var site := state.building_by_id(int(payload.get("building_id",0)))
		if site.get("type") == EnergyRules.PLANT:
			return CommandResult.rejected("solar_passive", "Une centrale fonctionne sans employé.")
		if not site.is_empty() and state.for_sale(int(site.parcel_id)):
			return CommandResult.rejected("parcel_for_sale", "Cette parcelle est aux enchères.")
	if command.type in ["ProposeDeal", "AnswerDeal", "CancelDeal", "DemolishBuilding", "TradeEnergy", "BuyMaterials", "BuildBuilding", "BuyPremiumOffer", "ChooseSkin", "AccelerateTask", "UpgradeBuilding", "UpgradeParcel", "UpgradeHq"] or (command.type == "StartProduction" and command.payload.has("team")):
		var replay := _premium_replay(command)
		if replay != null:
			return replay
	if dedupe_commands and _results_by_command.has(command.command_id):
		return _results_by_command[command.command_id]
	if dedupe_commands and _saved_cash_commands.has(command.command_id):
		if _saved_cash_commands[command.command_id] != _cash_fingerprint(command):
			return CommandResult.rejected("command_conflict")
		var replayed := CommandResult.ok()
		replayed.replayed = true
		return replayed
	_cash_command = command
	var result: CommandResult
	match command.type:
		"Ping":
			result = CommandResult.ok([GameEvent.make("Pong", {"echo": command.payload.get("echo", "")}, state.tick)])
		"FoundSociety":
			result = _found_society(command.payload, command.command_id)
		"RenameSociety":
			var name := str(command.payload.get("name","")).strip_edges()
			if not state.has_society() or name.length() < 2 or name.length() > 24:
				result = CommandResult.rejected("invalid_name")
			else:
				state.society.name = name
				state.enterprise(state.company_id()).name = name
				_save()
				result = CommandResult.ok([GameEvent.make("SocietyRenamed", {"name":name},state.tick)])
		"SetAvatar":
			var avatar: int = int(command.payload.get("avatar", 0))
			if not state.has_society() or avatar < 1 or avatar > 100:
				result = CommandResult.rejected("bad_avatar")
			else:
				state.society.avatar = avatar
				_save()
				result = CommandResult.ok([GameEvent.make("AvatarChanged", {"avatar": avatar}, state.tick)])
		"ChooseSkin":
			result = _choose_skin(command)
		"AccelerateTask":
			result = _accelerate(command)
		"BuyPremiumOffer":
			result = _buy_premium_offer(command)
		"AcquireParcel":
			result = _acquire_parcel(command.payload)
		"PlaceLandBid":
			result = place_bid(command.payload, own_bid(int(command.payload.get("parcel_id", 0))))
		"CedeParcel":
			result = _cede_plot(command.payload)
		"DemolishBuilding":
			result = _demolish(command)
		"BuildBuilding", "BuyMaterials":
			result = _construction_order(command)
		"StartProduction":
			result = _start_production(command)
		"RemoveOrder":
			result = _remove_order(command.payload)
		"UpgradeBuilding", "UpgradeParcel", "UpgradeHq":
			result = _start_works(command)
		"CheckIn":
			result = _check_in(command.payload)
		"ClaimDaily":
			result = _claim_daily(command.payload)
		"RecruitRevealSeen":
			result = _see_recruit_receipt(str(command.payload.get("receipt_id", "")))
		"ClaimMission":
			result = _claim_mission(command.payload)
		"AssignManager":
			result = _assign_manager(command.payload)
		"StartSale":
			result = _start_sale(command.payload)
		"CancelSale":
			result = _cancel_sale(command.payload)
		"ProposeDeal","AnswerDeal","CancelDeal":
			result = _deal_command(command)
		"ListProduct":
			result = _list_product(command.payload)
		"ListEmployee":
			result = _list_employee(command.payload)
		"RelistListing":
			result = _relist(command.payload)
		"CancelListing":
			result = _cancel_listing(command.payload)
		"TradeEnergy":
			result = _trade_energy(command)
		"BuyListing":
			result = _buy_listing(command.payload)
		"AssignEmployee":
			result = _assign_employee(command.payload)
		"DismissEmployee":
			result = _dismiss_employee(command.payload)
		"TrainEmployee":
			result = _train_employee(command.payload)
		"ResetGame":
			result = _reset()
		_:
			result = CommandResult.rejected("unknown_command")
	_cash_command = null
	if dedupe_commands and result.reason_code != "save_failed":
		_results_by_command[command.command_id] = result
	if result.accepted:
		if command.type in ["AcquireParcel","HireEmployee","TrainEmployee"]:
			WorldRewards.progress(_rs,state,command.type,1)
		for e in result.events:
			event_emitted.emit(e)
	return result


# --- Commandes ----------------------------------------------------------------

func _found_society(payload: Dictionary, origin: String) -> CommandResult:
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
	state.society = {"name": society_name, "cash": 0, "level": 1, "xp": 0}
	record_cash(_rs.starting_cash(), "Capital initial", society_name)
	var enterprise: Dictionary = _new_enterprise(family)
	state.employees.append(EmployeeRules.starter(_rs, family, STARTER_ID, "Marc Lefèvre", origin))
	_refresh_npc_listings()
	_refresh_deals()
	_save()
	return CommandResult.ok([
		GameEvent.make("SocietyFounded", {"society": state.society.duplicate(true), "enterprise": enterprise.duplicate(true)}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick),
	])


static func _same_json(left: Variant, right: Variant) -> bool:
	# Le transport JSON relit les entiers comme des flottants, même dans les tableaux imbriqués.
	return JSON.parse_string(JSON.stringify(left)) == JSON.parse_string(JSON.stringify(right))


## En solo le reçu accompagne le débit. En ligne PostgreSQL conserve le résultat par compte.
func _premium_replay(command: GameCommand) -> CommandResult:
	if not dedupe_commands or not state.shop_receipts.has(command.command_id):
		return null
	var receipt: Variant = state.shop_receipts[command.command_id]
	var result := CommandResult.ok()
	if receipt is String:  # EW-027 conservait seulement l'identifiant de l'offre.
		if command.type != "BuyPremiumOffer" or receipt != command.payload.get("offer_id"):
			return CommandResult.rejected("command_conflict")
	else:
		if receipt.type != command.type or not _same_json(receipt.request, command.payload):
			return CommandResult.rejected("command_conflict")
		for prior: Dictionary in receipt.get("effects", []):
			result.events.append(GameEvent.make(prior.type, prior.payload, int(receipt.tick)))
		result.events.append(GameEvent.make(receipt.event, receipt.data, int(receipt.tick)))
	result.replayed = true
	return result


func _receipt(command: GameCommand, kind: String, data: Dictionary, effects: Array = []) -> Dictionary:
	var receipts := state.shop_receipts.duplicate()
	if dedupe_commands:
		var prior := []
		for effect: GameEvent in effects:
			prior.append({"type": effect.type, "payload": effect.payload})
		receipts[command.command_id] = {"effects": prior, "type": command.type, "request": command.payload.duplicate(true), "event": kind, "data": data, "tick": state.tick}
	return receipts


func _choose_skin(command: GameCommand) -> CommandResult:
	var args := command.payload
	if not state.has_society():
		return CommandResult.rejected("no_society")
	if state.skin_rights_pending:
		return CommandResult.rejected("skin_rights_pending")
	if not args.get("skin") is String:
		return CommandResult.rejected("skin_missing")
	var skin := str(args.skin)
	if skin != "" and (skin not in state.owned_skins or _rs.skin(skin).is_empty()):
		return CommandResult.rejected("skin_missing")
	var group: bool = args.get("scope") == "all"
	var pid := -1
	if not group:
		if typeof(args.get("parcel_id")) not in [TYPE_INT, TYPE_FLOAT]:
			return CommandResult.rejected("skin_scope_changed")
		pid = int(args.parcel_id)
		if args.parcel_id != pid or not state.owners.has(pid):
			return CommandResult.rejected("not_owner")
	if state.owners.is_empty() or not _same_json(args, state.skin_request(pid, skin)):
		return CommandResult.rejected("skin_scope_changed")
	var plots := state.parcel_development.duplicate()
	var targets := state.owners.keys() if group else [pid]
	for target: int in targets:
		plots[str(target)] = state.plot_state(target).merged({"skin":skin}, true)
	var data := {"skin":skin, "parcel_id":pid, "count":targets.size()}
	var receipts := _receipt(command, "SkinChosen", data)
	if not _save({"parcel_development":plots, "shop_receipts":receipts}):
		return CommandResult.rejected("save_failed")
	state.parcel_development = plots
	state.shop_receipts = receipts
	return CommandResult.ok([GameEvent.make("SkinChosen", data, state.tick)])


func _buy_premium_offer(command: GameCommand) -> CommandResult:
	var offer_id := str(command.payload.get("offer_id", ""))
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var offer: Dictionary = {}
	for entry: Dictionary in _rs.premium_offers:
		if entry.id == offer_id:
			offer = entry
			break
	if offer.is_empty() or offer.currency != "tokens" or offer.rewards.is_empty():
		return CommandResult.rejected("offer_unavailable")
	var bought: Dictionary = state.society.get("premium_purchases",{})
	if int(offer.get("limit",0)) > 0 and int(bought.get(offer_id,0))>=int(offer.limit):
		return CommandResult.rejected("offer_unavailable")
	var cost := int(offer.price)
	if cost <= 0 or command.payload.get("price", -1) != cost:
		return CommandResult.rejected("offer_changed")
	if state.empire_tokens < cost:
		return CommandResult.rejected("insufficient_tokens")
	var employees := state.employees.duplicate()
	var society := state.society.duplicate()
	society.premium_purchases = bought.duplicate()
	society.premium_purchases[offer_id] = int(bought.get(offer_id,0))+1
	var tokens := state.empire_tokens - cost
	var recruits := []
	var skins := state.owned_skins.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for reward: Dictionary in offer.rewards:
		var qty := int(reward.qty)
		if qty <= 0:
			return CommandResult.rejected("offer_unavailable")
		match reward.type:
			"recruit":
				var weights := EmployeeRules.premium_weights(_rs, reward.get("allowed", []))
				if weights.is_empty():
					return CommandResult.rejected("invalid_pool")
				if not _same_json(command.payload.get("weights", {}), weights):
					return CommandResult.rejected("offer_changed")
				if employees.size() + qty > _rs.max_employees(state.level()):
					return CommandResult.rejected("employee_cap_reached")
				for i in qty:
					var eid := EmployeeRules.reserve_id(society, employees, state.listings)
					var employee := EmployeeRules.premium_recruit(_rs, rng, eid, weights)
					employees.append(employee)
					recruits.append(employee.duplicate(true))
			"ducats":
				society.cash += qty * Money.CENTS_PER_UNIT
			"tokens":
				tokens += qty
			"skin":   # gardé définitivement : un second achat ne débite rien
				var skin := str(reward.get("skin", ""))
				if state.skin_rights_pending:
					return CommandResult.rejected("skin_rights_pending")
				if _rs.skin(skin).is_empty():
					return CommandResult.rejected("offer_unavailable")
				if skin in skins:
					return CommandResult.rejected("skin_owned")
				skins.append(skin)
			_:
				return CommandResult.rejected("offer_unavailable")
	if tokens < int(command.payload.get("after_tokens", 0)) or int(society.cash) < int(command.payload.get("after_cash", 0)) or not _same_json(command.payload.get("rewards", []), offer.rewards):
		return CommandResult.rejected("offer_changed")
	var data := {"offer_id": offer_id, "paid_tokens":cost, "recruits": recruits, "tokens": tokens, "cash": society.cash}
	if not recruits.is_empty():
		# L’identifiant réservé ne se recycle pas, même après revente ou redémarrage du serveur.
		data["receipt_id"] = "pack:%d" % int(recruits[0].id)
		_keep_recruit_receipt(society, data.receipt_id, recruits)
	var entries := state.cash_entries.duplicate()
	var reward_cash := int(society.cash) - state.cash()
	society.cash = state.cash()
	_cash_entry(society, entries, reward_cash, "Récompense de la boutique", str(offer.get("name", offer_id)), {})
	var receipts := _receipt(command, "PremiumOfferBought", data)
	if not _save({"society": society, "empire_tokens": tokens, "employees": employees, "owned_skins": skins, "shop_receipts": receipts, "cash_entries": entries}):
		return CommandResult.rejected("save_failed")
	state.society = society
	state.employees = employees
	state.owned_skins = skins
	state.empire_tokens = tokens
	state.shop_receipts = receipts
	state.cash_entries = entries
	return CommandResult.ok([GameEvent.make("PremiumOfferBought", data, state.tick)])


## Projette sur une copie de la société. La prévisualisation et la confirmation parcourent
## la même ligne avec les mêmes intrants, la même énergie et les mêmes règles de livraison.
static func boost_simulator(rs: Ruleset, st: GameState, tick_ms: int) -> LocalAuthority:
	var sim := LocalAuthority.new()
	sim._rs = rs
	sim.tick_milliseconds = maxi(1, tick_ms)
	sim.state = GameState.from_dict(st.to_dict())
	return sim


func project_boost(target: Dictionary, mode: String, phase_ms: int, events: Array) -> Dictionary:
	if not state.has_society():
		return {"error": "no_society"}
	if mode not in ["short", "finish"]:
		return {"error": "quote_changed"}
	var window := int(_rs.acceleration.get("short_seconds", 900)) * 1000
	var phase := maxi(0, phase_ms - state.phase_ms * tick_milliseconds / GameTime.HOUR_MS)
	if phase >= tick_milliseconds:
		return {"error": "quote_changed"}   # Attendre le tick naturel déjà dû avant de facturer.
	var id := int(target.get("id", -1))
	var b := state.building_by_id(id)
	var q := {"target": target, "mode": mode, "units": 0, "gain_ms": 0, "remaining_ms": 0,
		"limited": false, "finished": false}
	if target.get("kind") == "production":
		var li := int(target.get("line", -1))
		if b.is_empty() or li < 0 or li >= b.lines.size() or int(b.upgrade_to) != 0:
			return {"error": "task_gone"}
		var line: Dictionary = b.lines[li]
		if line.queue.is_empty() or str(line.queue[0].get("task_id", "legacy-0")) != str(target.get("task_id", "")):
			return {"error": "task_gone"}
		var order: Dictionary = line.queue[0]
		var mult := production_mult(b, li)
		if mult <= 0:
			return {"error": "no_staff"}
		var finite: bool = int(order.left) > 0 or line.queue.size() > 1
		if not finite and mode == "finish":
			return {"error": "continuous_order"}
		var recipe := ProductionRules.order_recipe(_rs,b,order)
		var speed := ProductionRules.effective_budget(recipe, mult)
		var period := int(order.get("legacy_tick_ms", tick_milliseconds))
		var remainder := int(line.get("work_remainder", 0))
		var left := maxi(1, int(order.left))
		var work := maxi(0, ProductionRules.work_for(recipe, left, int(order.get("made", 0))) - ProductionRules.progress(line))
		var budget := work if mode == "finish" else int(window * speed / period)
		if finite:
			budget = mini(budget, work)
		var remain := maxi(0, _production_time(line, work, speed, period, remainder) - phase)
		if finite and remain <= 0:
			return {"error": "task_gone"}
		q.remaining_ms = remain if finite else -1
		var done := {"batches": [], "orders_done": [], "cycles": 0}
		var used := _work_line(b, li, budget, done, true)
		q.units = int(done.batches[0].units) if not done.batches.is_empty() else 0
		q.finished = line.queue.is_empty() or not is_same(line.queue[0], order)
		q.limited = used < budget and not q.finished
		if q.limited:
			q.blocked_by = done.get("blocked_by", "production_blocked")
		var natural_delivery := maxi(0, ceili(float(used) * period / speed) - phase)
		q.gain_ms = mini(ceili(float(used) * period / speed), natural_delivery)
		if q.finished:
			q.gain_ms = remain
		elif finite:
			var remaining_after := maxi(0, _production_time(line, work - used, speed, period, remainder) - phase)
			# Une livraison immédiate reste utile même si la dernière unité finit au même tick.
			q.gain_ms = mini(q.gain_ms, remain) if q.units > 0 else mini(q.gain_ms, remain - remaining_after)
			q.after_ms = remaining_after
		if used <= 0 or q.gain_ms <= 0:
			return {"error": done.get("blocked_by", "no_time_gain")}
		_sync_building(b)
		if not done.batches.is_empty():
			events.append(GameEvent.make("ProductionDone", {"batches": done.batches}, state.tick))
			events.append_array(_gain_xp(_rs.xp_gain("cycle") * int(done.cycles)))
		for completed: Dictionary in done.orders_done:
			events.append(GameEvent.make("ProductionOrderDone", completed, state.tick))
	else:
		var kind := str(target.get("kind", ""))
		var service_kind := str(target.get("hq_kind", ""))
		var task := b
		if kind in ["hq", "parcel"] and int(target.get("epoch", -1)) != int(state.plot_state(id).get("epoch", 0)):
			return {"error": "task_gone"}
		if kind == "hq":
			task = state.service(id, service_kind)
		elif kind == "parcel":
			task = state.plot_state(id)
		elif kind != "building":
			return {"error": "task_gone"}
		if task.is_empty() or int(task.upgrade_to) <= 0 or int(task.upgrade_to) != int(target.get("level", -1)):
			return {"error": "task_gone"}
		var left := GameTime.work_left(task)
		q.remaining_ms = maxi(0, (left * tick_milliseconds + GameTime.HOUR_MS - 1) / GameTime.HOUR_MS - phase)
		if q.remaining_ms <= 0:
			return {"error": "no_time_gain"}
		q.finished = mode == "finish" or int(q.remaining_ms) <= window
		q.gain_ms = q.remaining_ms if q.finished else window
		var amount := left if q.finished else window * GameTime.HOUR_MS / tick_milliseconds
		if kind == "building":
			events.append_array(_advance_works(task, id, amount))
		else:
			events.append_array(_advance_local_work(task, id, service_kind, amount))
	var step := int(_rs.acceleration.get("step_seconds", 300)) * 1000
	if step <= 0 or q.gain_ms <= 0:
		return {"error": "no_time_gain"}
	q.price = maxi(1,_rs.scaled(ceili(float(q.gain_ms) / step),"boost"))
	q.after_tokens = state.empire_tokens - int(q.price)
	if not q.has("after_ms"):
		q.after_ms = maxi(0, int(q.remaining_ms) - int(q.gain_ms)) if int(q.remaining_ms) >= 0 else -1
	return q


func _accelerate(command: GameCommand) -> CommandResult:
	var quoted := command.payload
	if not quoted.get("target") is Dictionary:
		return CommandResult.rejected("task_gone")
	var sim := boost_simulator(_rs, state, tick_milliseconds)
	var events := []
	var q := sim.project_boost(quoted.target, str(quoted.get("mode", "")), int(boost_phase.call()) if boost_phase.is_valid() else 0, events)
	if q.has("error"):
		return CommandResult.rejected(q.error)
	if q.after_tokens < 0:
		return CommandResult.rejected("insufficient_tokens")
	if int(q.price) > int(quoted.get("price", -1)) or int(q.after_tokens) < int(quoted.get("after_tokens", 0)) or int(q.units) < int(quoted.get("units", 0)) or (not q.finished and quoted.get("finished", false)) or (q.limited and int(q.gain_ms) < int(quoted.get("gain_ms", 0))) or int(q.after_ms) > int(quoted.get("after_ms", -1)):
		return CommandResult.rejected("quote_changed")
	sim.state.empire_tokens = q.after_tokens
	sim.state.shop_receipts = _receipt(command, "TaskAccelerated", q, events)
	if not _save(sim.state.to_dict()):
		return CommandResult.rejected("save_failed")
	# Seules les structures utilisées par les travaux et leur livraison sont remplacées.
	state.cash_entries = sim.state.cash_entries
	state.society = sim.state.society
	state.buildings = sim.state.buildings
	state.enterprises = sim.state.enterprises
	state.stocks = sim.state.stocks
	state.energy_pool = sim.state.energy_pool
	state.solar_pool = sim.state.solar_pool
	state.solar_remainder = sim.state.solar_remainder
	state.natural_remainder = sim.state.natural_remainder
	state.energy_ready = sim.state.energy_ready
	state.parcel_development = sim.state.parcel_development
	state.plot_stocks = sim.state.plot_stocks
	state.empire_tokens = sim.state.empire_tokens
	state.shop_receipts = sim.state.shop_receipts
	events.append(GameEvent.make("TaskAccelerated", q, state.tick))
	return CommandResult.ok(events)


func _acquire_parcel(payload: Dictionary) -> CommandResult:
	var pid: int = int(payload.get("parcel_id", -1))
	if not _parcels.has(pid):
		return CommandResult.rejected("unknown_parcel")
	var parcel: Dictionary = _parcels[pid]
	var check: Dictionary = AcquisitionRules.check(_rs, state, parcel)
	# Un ancien client affiche toujours le prix de base.
	var quoted := int(payload.get("price_cents", _rs.parcel_price_cents(str(parcel.rarity))))
	if (check.ok or check.reason == "insufficient_funds") and (quoted != int(check.price) or int(payload.get("rank", state.owned_count()+1)) != state.owned_count()+1):
		return CommandResult.rejected("land_price_changed")
	if not bool(check["ok"]):
		return CommandResult.rejected(str(check["reason"]))
	record_cash(-int(check.price), "Acquisition foncière", "Parcelle n° %d" % pid)
	var events := _grant_plot(pid, check, int(check.price))
	_save()
	return CommandResult.ok(events)


func _grant_plot(pid: int, check: Dictionary, amount: int) -> Array:
	var events: Array = []
	var eid: int = int(check["enterprise_id"])
	state.owners[pid] = eid
	state.society.plot_epoch = int(state.society.get("plot_epoch", 0)) + 1
	state.parcel_development[str(pid)] = GameState.Land.fresh()
	state.parcel_development[str(pid)].epoch = state.society.plot_epoch
	events.append(GameEvent.make("ParcelAcquired", {"parcel_id": pid, "enterprise_id": eid, "rank": state.owned_count(), "price": amount}, state.tick))
	events.append(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	events.append_array(_gain_xp(_rs.xp_gain("parcel")))
	return events


func _cede_plot(payload: Dictionary) -> CommandResult:
	var pid := int(payload.get("parcel_id", 0))
	if not state.owners.has(pid):
		return CommandResult.rejected("not_owner")
	if not state.building_on(pid).is_empty():
		return CommandResult.rejected("developed_plot", "La cession est réservée aux terrains nus.")
	var resale := _rs.parcel_price_cents(str(_parcels[pid].rarity))
	if int(payload.get("price_cents", -1)) != resale:
		return CommandResult.rejected("land_price_changed")
	var plot := state.plot_state(pid)
	if not plot.services.is_empty() or int(plot.upgrade_to) > 0:
		return CommandResult.rejected("developed_plot", "Cette parcelle contient un service ou un chantier.")
	state.plot_stocks.erase(str(pid))  # Les quantités restent dans le total de l'entreprise.
	state.owners.erase(pid)
	state.parcel_development.erase(str(pid))
	record_cash(resale, "Cession foncière", "Parcelle n° %d" % pid)
	_save()
	return CommandResult.ok([GameEvent.make("ParcelCeded", {"parcel_id":pid,"price":resale}, state.tick)])


func own_bid(pid: int) -> Dictionary:
	return state.society.get("land_bids", {}).get(str(pid), {})


func release_bid(pid: int) -> void:
	var bid := own_bid(pid)
	record_cash(int(bid.total), "Remboursement d’enchère", "Parcelle n° %d" % pid)
	state.society.land_bids.erase(str(pid))
	event_emitted.emit(GameEvent.make("LandBidReleased", {"parcel_id":pid, "refund":int(bid.total)}, state.tick))


func place_bid(payload: Dictionary, incumbent: Dictionary, elapsed_ms: int = -1) -> CommandResult:
	var pid := int(payload.get("parcel_id", 0))
	if not _parcels.has(pid):
		return CommandResult.rejected("unknown_parcel")
	var parcel: Dictionary = _parcels[pid]
	var refunded := int(own_bid(pid).get("total",0))
	var eligibility := AcquisitionRules.check(_rs, state, parcel, true, refunded)
	if not eligibility.ok:
		return CommandResult.rejected(str(eligibility.reason))
	var rank := state.owned_count()+1
	if int(payload.get("rank",0)) != rank or int(payload.get("price_cents",-1)) != int(eligibility.price):
		return CommandResult.rejected("land_price_changed")
	var reserve := _rs.parcel_price_cents(str(parcel.rarity))
	var duty := maxi(0, int(eligibility.price)-reserve)
	var offer := int(payload.get("bid_cents",0))
	var current := int(incumbent.get("bid", 0))
	var now := maxi(elapsed_ms, state.tick * tick_milliseconds + state.phase_ms * tick_milliseconds / GameTime.HOUR_MS)
	var duration := int(_rs.atelier.bid_hours) * 3600000
	var original_end := int(incumbent.get("original_end_ms", now + duration))
	var end := int(incumbent.get("end_ms", original_end))
	if now >= end or int(payload.get("last_bid_cents", 0)) != current or offer < _rs.minimum_bid(parcel, current):
		return CommandResult.rejected("bid_changed")
	if offer > Ruleset.MAX_SAFE_CENTS-duty or offer+duty > state.cash()+refunded:
		return CommandResult.rejected("insufficient_funds")
	var extension := int(_rs.atelier.bid_extension_minutes) * 60000
	if current > 0 and end - now <= extension:
		end = mini(end + extension, original_end + int(_rs.atelier.bid_max_extension_hours) * 3600000)
	var bid := {"bid":offer, "total":offer+duty, "duty":duty, "rank":rank,
		"original_end_ms":original_end, "end_ms":end}
	record_cash(refunded, "Remboursement d’enchère", "Parcelle n° %d" % pid)
	record_cash(-int(bid.total), "Enchère foncière", "Parcelle n° %d" % pid, {"gross": offer, "fees": duty})
	if not state.society.has("land_bids"):
		state.society.land_bids = {}
	state.society.land_bids[str(pid)] = bid
	_save()
	return CommandResult.ok([GameEvent.make("LandBidPlaced", {"parcel_id":pid,"bid":offer,"duty":duty,"rank":rank,"end_ms":bid.end_ms}, state.tick)])


func _settle_bids() -> void:
	var bids: Dictionary = state.society.get("land_bids",{})
	for key in bids.keys():
		var bid: Dictionary = bids[key]
		if state.tick * tick_milliseconds + state.phase_ms * tick_milliseconds / GameTime.HOUR_MS < int(bid.end_ms):
			continue
		var pid := int(key)
		var check := AcquisitionRules.check(_rs, state, _parcels[pid], true, int(bid.total))
		if not check.ok or state.owned_count()+1 != int(bid.rank) or int(bid.duty) != maxi(0,int(check.price)-_rs.parcel_price_cents(str(_parcels[pid].rarity))):
			release_bid(pid)
			continue
		bids.erase(key)
		for event in _grant_plot(pid, check, int(bid.total)):
			event_emitted.emit(event)


## Les modifications et le reçu restent privés jusqu'au remplacement atomique
## du fichier solo. En ligne le lot de WorldHost passe ensuite en transaction.
func _demolish(command: GameCommand) -> CommandResult:
	var args := command.payload
	if command.command_id.is_empty() or args.get("confirmed") != true or not args.get("service") is bool:
		return CommandResult.rejected("quote_changed", "Confirme le nouveau devis de démolition.")
	for key in ["parcel_id", "slot", "epoch", "level"]:
		if typeof(args.get(key)) not in [TYPE_INT, TYPE_FLOAT] or args[key] != int(args[key]):
			return CommandResult.rejected("quote_changed")
	var after := GameState.new()
	if not args.get("replacement", "") is String:
		return CommandResult.rejected("quote_changed")
	var q := Demolition.quote(_rs, state, int(args.parcel_id), int(args.slot), args.service, after, args.get("replacement", ""))
	if q.reason != "":
		return CommandResult.rejected(q.reason, q.message)
	if not _same_json(args, Demolition.confirmation(q)):
		return CommandResult.rejected("quote_changed", "Les conditions ont changé. Vérifie le nouveau devis.")
	var details := {}
	for key in ["parcel_id","slot","service","instance","kind","level","construction","upgrades","estimated","unknown","revision","percent","refund"]:
		details[key] = q[key]
	if q.has("energy_lost_milli"):
		details.energy_lost_milli = q.energy_lost_milli
	if q.has("solar_lost_milli"):
		details.solar_lost_milli = q.solar_lost_milli
	if q.has("replacement"):
		return _replace_site(command, q, after, details)
	var entries := state.cash_entries.duplicate()
	_cash_entry(after.society, entries, int(q.refund), Demolition.REASON, q.name, details)
	var cash := GameEvent.make("CashChanged", {"cash":after.cash()}, state.tick)
	var receipt := _receipt(command, "BuildingDemolished", details, [cash])
	var changes := {"society":after.society, "employees":after.employees, "buildings":after.buildings,
		"parcel_development":after.parcel_development, "cash_entries":entries, "shop_receipts":receipt,
		"energy_pool":after.energy_pool, "energy_ready":after.energy_ready, "solar_pool":after.solar_pool,
		"natural_remainder":after.natural_remainder, "solar_remainder":after.solar_remainder}
	if not _save(changes):
		return CommandResult.rejected("save_failed", "Écriture impossible. Le bâtiment est conservé.")
	for key in changes:
		state.set(key, changes[key])
	return CommandResult.ok([cash, GameEvent.make("BuildingDemolished", details, state.tick)])


## Construire dans un moteur isolé, sans sauvegarde ni publication partielle.
## La construction ordinaire décide du niveau, du chantier et des matériaux.
## Seuls le reçu net et les changements vérifiés sont ensuite rendus visibles.
func _replace_site(command: GameCommand, q: Dictionary, after: GameState, details: Dictionary) -> CommandResult:
	var sim := boost_simulator(_rs, state, tick_milliseconds)
	sim._parcels = _parcels
	sim._cash_command = command
	var temp := sim.state
	temp.buildings = after.buildings.duplicate(true)
	temp.society = after.society
	temp.employees = after.employees
	temp.parcel_development = after.parcel_development.duplicate(true)
	temp.energy_pool = after.energy_pool
	temp.energy_ready = after.energy_ready
	temp.solar_pool = after.solar_pool
	temp.natural_remainder = after.natural_remainder
	temp.solar_remainder = after.solar_remainder
	temp.society.cash = state.cash() + int(q.refund)
	var plot := temp.plot_state(q.parcel_id)
	var args := {"parcel_id":q.parcel_id, "slot":q.slot, "building_id":q.replacement, "kind":q.replacement,
		"epoch":plot.epoch, "work_quote":q.work.stamp, "target":1, "cost":q.work.cost}
	var result: CommandResult
	if q.service:
		var task := GameCommand.make("UpgradeHq", args)
		task.command_id = command.command_id
		result = sim._start_plot_work(q.parcel_id, plot, task)
	else:
		result = sim._build_building(args)
	if not result.accepted:
		return result
	if temp.cash() != int(q.balance):
		return CommandResult.rejected("quote_changed")
	var built := temp.service(q.parcel_id, q.replacement) if q.service else temp.building_on(q.parcel_id, q.slot)
	details.merge({"replacement":q.replacement, "replacement_name":q.replacement_name, "new_instance":built.investment.instance,
		"new_cost":q.work.cost, "materials":q.work.needs, "net":q.net})
	# La ligne de chantier n'a existé que dans la projection. Une seule écriture,
	# même quand le remboursement est exactement égal au prix neuf.
	temp.cash_entries = state.cash_entries.duplicate()
	temp.society.cash_sequence = int(state.society.get("cash_sequence", 0))
	temp.society.cash = state.cash()
	_cash_entry(temp.society, temp.cash_entries, q.net, Demolition.REASON, "%s → %s" % [q.name, q.replacement_name], details)
	temp.shop_receipts = _receipt(command, "BuildingDemolished", details, result.events)
	if not _save(temp.to_dict()):
		return CommandResult.rejected("save_failed", "Écriture impossible. Le bâtiment est conservé.")
	for key in ["society", "employees", "buildings", "parcel_development", "cash_entries", "shop_receipts",
			"energy_pool", "energy_ready", "solar_pool", "natural_remainder", "solar_remainder", "stocks", "plot_stocks", "next_building_id"]:
		state.set(key, temp.get(key))
	result.events.append(GameEvent.make("BuildingDemolished", details, state.tick))
	return result


## Le lot complet (ou le chantier) et le reçu sont écrits d'un seul bloc.
## En ligne WorldHost coordonne lui-même les vendeurs de BuyMaterials.
func _construction_order(command: GameCommand) -> CommandResult:
	var before := state.to_dict() if save_path != "" or command.type == "BuyMaterials" else {}
	var result: CommandResult
	if command.type == "BuyMaterials":
		var quote := Materials.quote(_rs, state, command.payload, [])
		var reason := Materials.verify_purchase(quote, command.payload)
		if reason != "":
			return CommandResult.rejected(reason)
		var events := []
		for part: Dictionary in quote.lines:
			var purchase := _buy_listing(part, false)
			if not purchase.accepted:
				state = GameState.from_dict(before)
				return purchase
			events.append_array(purchase.events)
		events.append(GameEvent.make("MaterialsBought", {"qty":quote.missing, "cost":quote.total}, state.tick))
		result = CommandResult.ok(events)
	else:
		result = _build_building(command.payload)
		if not result.accepted:
			return result
	var last: GameEvent = result.events.back()
	state.shop_receipts = _receipt(command, last.type, last.payload, result.events.slice(0, -1))
	if not _save():
		state = GameState.from_dict(before)
		return CommandResult.rejected("save_failed")
	return result


func _build_building(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var pid: int = int(payload.get("parcel_id", -1))
	if not _parcels.has(pid):
		return CommandResult.rejected("unknown_parcel")
	if not state.owners.has(pid):
		return CommandResult.rejected("parcel_not_owned")
	var slot := int(payload.get("slot", 0))
	if slot < 0 or slot >= GameState.ACTIVITY_SLOTS:
		return CommandResult.rejected("slot_locked")
	if slot >= state.available_sites(pid):
		return CommandResult.rejected("slot_locked", state.site_requirement(_rs, pid, slot))
	if not state.building_on(pid, slot).is_empty():
		return CommandResult.rejected("parcel_built")
	var def: Dictionary = _rs.building(str(payload.get("building_id", "")))
	if def.is_empty():
		return CommandResult.rejected("unknown_building")
	if not _rs.is_activity_building(def):
		return CommandResult.rejected("building_unavailable")
	var eid: int = int(state.owners[pid])
	if def.id == EnergyRules.PLANT and not EnergyRules.plant(state, pid).is_empty():
		return CommandResult.rejected("solar_exists", "Une centrale fonctionne déjà sur cette parcelle.")
	if def.id != EnergyRules.PLANT and not _rs.family_unlocked(state.level(), str(def["family"])):
		return CommandResult.rejected("family_locked")
	if state.level() < _rs.building_required_level(def):
		return CommandResult.rejected("level_too_low")
	var cost: int = int(def["cost_cents"])
	if payload.get("target", 1) != 1 or payload.get("cost", cost) != cost:
		return CommandResult.rejected("quote_changed")
	var reason := Materials.consume(_rs, state, payload, def.id, 1, cost)
	if reason != "":
		return CommandResult.rejected(reason)
	var instance := Investment.identity(pid, int(state.plot_state(pid).get("epoch",0)), slot, def.id, state.next_building_id, _cash_command.command_id)
	record_cash(-cost, "Construction", str(def.name), {"parcel_id": pid, "instance":instance, "slot":slot, "materials": _rs.work_materials.get("%s:1" % def.id, [])})
	var b: Dictionary = {"id": state.next_building_id, "parcel_id": pid, "slot": slot, "enterprise_id": eid, "type": str(def["id"]), "level": 1, "progress": 0, "running": false, "lines": [{"queue": [], "acc": 0, "running": false, "e_paid": 0, "cyc": 0}], "upgrade_to": 0, "upgrade_left": 0, "cycles": 0}
	Investment.debit(b, 1, cost, instance)
	var build_minutes := _rs.work_minutes(str(def.id), 1)
	if build_minutes > 0:
		b.level = 0
		b.upgrade_to = 1
		GameTime.begin_work(b, build_minutes)
	_apply_site_effects(b, _parcels[pid], str(def.family))
	state.next_building_id += 1
	if def.id == EnergyRules.PLANT:
		# Même la toute première centrale ne crédite aucune énergie à la pose.
		_init_energy()
		b.lines = []
	state.buildings.append(b)
	WorldContent.reconcile_lines(_rs, state)
	_init_energy()
	_start_all(b)
	var built_events: Array = [
		GameEvent.make("BuildingBuilt", {"building": b.duplicate(true), "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick),
	]
	if Investment.progress(state.society, pid, str(slot), 1):
		WorldRewards.progress(_rs, state, "BuildBuilding", 1)
		built_events.append_array(_gain_xp(_rs.xp_gain("build")))
	return CommandResult.ok(built_events)


func _upgrade_building(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var b: Dictionary = _activity(payload)
	if b.is_empty():
		return CommandResult.rejected("no_building")
	var to_level: int = int(b["level"]) + 1
	if int(b.get("upgrade_to", 0)) > 0:
		return CommandResult.rejected("upgrading")
	if b.type == EnergyRules.PLANT or to_level > _rs.building_max_level():
		return CommandResult.rejected("max_building_level")
	if state.level() < _rs.upgrade_min_player_level(to_level):
		return CommandResult.rejected("level_too_low")
	var cost := Materials.upgrade_cost(_rs, state, b, to_level)
	if payload.get("cost", cost) != cost:
		return CommandResult.rejected("quote_changed")
	var reason := Materials.consume(_rs, state, payload, str(b.type), to_level, cost)
	if reason != "":
		return CommandResult.rejected(reason)
	Investment.debit(b, to_level, cost)
	record_cash(-cost, "Amélioration", str(_rs.building(str(b.type)).name), {"instance":b.investment.instance, "parcel_id": b.parcel_id, "level": to_level,
		"materials": _rs.work_materials.get("%s:%d" % [b.type, to_level], [])})
	# Travaux : le bâtiment ne produit plus pendant `upgrade_hours`, puis passe au niveau supérieur.
	b["upgrade_to"] = to_level
	GameTime.begin_work(b, maxi(1, _rs.work_minutes(str(b.type), to_level)))
	var events: Array = [
		GameEvent.make("UpgradeStarted", {"building_id": int(b["id"]), "level": to_level, "cost": cost, "hours": int(b["upgrade_left"])}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick),
	]
	return CommandResult.ok(events)


## Les clients antérieurs ciblent le premier emplacement. Un identifiant explicite doit
## appartenir à cette société ET à cette parcelle.
func _activity(payload: Dictionary) -> Dictionary:
	var pid := int(payload.get("parcel_id", -1))
	if not payload.has("building_id"):
		return state.building_on(pid, 0)
	var b := state.building_by_id(int(payload.building_id))
	return b if int(b.get("parcel_id", -2)) == pid else {}


func _line_ref(payload: Dictionary) -> Dictionary:
	if not state.has_society():
		return {"error": "no_society"}
	var b: Dictionary = _activity(payload)
	if b.is_empty():
		return {"error": "no_building"}
	var li: int = int(payload.get("line", 0))
	if li < 0 or li >= (b["lines"] as Array).size():
		return {"error": "unknown_line"}
	return {"b": b, "li": li}


func _check_recipe(b: Dictionary, idx: int) -> bool:
	return idx >= 0 and idx < _rs.recipes_of(_rs.building(str(b["type"]))).size()


## Démarre une production sur une ligne libre : `count` unités (1 à MAX_ORDER_UNITS) d'une recette, pour une durée de jeu d'au plus
## `max_order_hours` heures avec l'équipe actuelle. Rien ne démarre tout seul : ni la construction, ni l'affectation d'un employé.
func _start_production(command: GameCommand) -> CommandResult:
	var payload := command.payload
	if payload.get("recipe_revision",0) != _rs.recipe_revision:
		return CommandResult.rejected("recipe_changed")
	var ref: Dictionary = _line_ref(payload)
	if ref.has("error"):
		return CommandResult.rejected(str(ref["error"]))
	var b: Dictionary = ref["b"]
	var li: int = int(ref["li"])
	var idx: int = int(payload.get("recipe", -1))
	if not _check_recipe(b, idx):
		return CommandResult.rejected("unknown_recipe")
	if int(b.get("upgrade_to", 0)) > 0:
		return CommandResult.rejected("upgrading")
	var q: Array = ((b["lines"] as Array)[li] as Dictionary)["queue"]
	if not q.is_empty():
		return CommandResult.rejected("line_busy")
	var count: int = int(payload.get("count", 0))
	if count < 1 or count > ProductionRules.MAX_ORDER_UNITS:
		return CommandResult.rejected("invalid_count")
	var team := state.team_of_line(int(b.id), li)
	var selecting := payload.has("team")
	if selecting:
		if not payload.team is Array:
			return CommandResult.rejected("unknown_employee")
		if payload.has("expected_team"):
			if not payload.expected_team is Array:
				return CommandResult.rejected("team_changed")
			var prior: Array = []
			for e: Dictionary in state.employees:
				if int(e.assigned) == int(b.id) and int(e.get("line", 0)) == li:
					prior.append(int(e.id))
			var expected: Array = []
			for id in payload.expected_team:
				if typeof(id) != TYPE_INT and (typeof(id) != TYPE_FLOAT or id != floor(id)):
					return CommandResult.rejected("team_changed")
				expected.append(int(id))
			prior.sort()
			expected.sort()
			if not _same_json(prior, expected):
				return CommandResult.rejected("team_changed")
		var draft := ProductionRules.draft_team(_rs, state, b, li, payload.team)
		if draft.has("error"):
			return CommandResult.rejected(draft.error)
		team = draft.team
	var mult := ProductionRules.team_mult_permille(_rs, state, b, team)
	if mult <= 0:
		return CommandResult.rejected("no_staff")
	var recipe: Dictionary = ProductionRules.recipe_at(_rs, b, idx)
	if count > ProductionRules.max_units_for_time(recipe, mult, _rs.max_order_hours()):
		return CommandResult.rejected("too_long")
	var cycle_energy := ProductionRules.crew_cycle_energy(_rs, state, b, recipe, team)
	var energy := ProductionRules.order_energy_milli(cycle_energy, ProductionRules.batch_units(recipe), count)
	if EnergyRules.now_milli(_rs, state) < energy:
		return CommandResult.rejected("no_energy")
	var before := {}
	if selecting:
		for need: Dictionary in ProductionRules.inputs_for(recipe, count):
			if state.stock(str(need.product)) < int(need.qty):
				return CommandResult.rejected("missing_inputs")
		if not _unit_fits(b, recipe, 1):
			return CommandResult.rejected("warehouse_full")
		if not save_path.is_empty():
			before = state.to_dict()
		for e: Dictionary in state.employees:
			if int(e.assigned) == int(b.id) and int(e.get("line", 0)) == li:
				e.assigned = 0
				e.line = 0
		for e: Dictionary in team:
			e.assigned = int(b.id)
			e.line = li
	_init_energy_if_built()
	var order := _new_order(idx, count)
	order.cycle_energy_milli = cycle_energy
	order.energy_paid = energy
	order.recipe_snapshot = _rs.recipe_at(_rs.building(str(b.type)),idx).duplicate(true)
	order.recipe_revision = _rs.recipe_revision
	var previous_solar := state.solar_pool
	_energy_take(energy)
	order.solar_paid = previous_solar - state.solar_pool
	q.append(order)
	_pay_unit(b, li)
	var data := {"building_id": int(b.id), "line": li, "energy": energy}
	if selecting:
		state.shop_receipts = _receipt(command, "ProductionQueued", data)
	if not _save() and not before.is_empty():
		state = GameState.from_dict(before)
		return CommandResult.rejected("save_failed")
	return CommandResult.ok([GameEvent.make("ProductionQueued", data, state.tick)])


## Commande de production : `units` unités à fabriquer (0 ou moins = en continu).
func _new_order(recipe_idx: int, units: int) -> Dictionary:
	return {"task_id": GameCommand.new_id(), "recipe": recipe_idx, "left": units if units > 0 else -1, "made": 0, "qty0": maxi(units, 0)}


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
	var back := 0
	if index == 0:
		back = _refund_line(b, li)
	q.remove_at(index)
	_start_all(b)
	_sync_building(b)
	_save()
	return CommandResult.ok([GameEvent.make("ProductionQueued", {"building_id": int(b["id"]), "line": li, "energy_back": back}, state.tick)])


## Débit, crédit, cours, reçu et Finance sont enregistrés dans la même sauvegarde.
## En ligne, la transaction et le rejeu sont ceux de WorldHost et du journal SQL.
func _trade_energy(command: GameCommand) -> CommandResult:
	var args := command.payload
	if not state.has_society():
		return CommandResult.rejected("no_society")
	if args.get("side") not in ["buy", "sell"] or not WorldContent.whole(args.get("qty"), _rs.product_depth("energy")):
		return CommandResult.rejected("bad_quantity", "Choisis une quantité entière dans le volume disponible.")
	var buy: bool = args.side == "buy"
	var qty := int(args.qty)
	var q := TradeRules.energy_quote(_rs, state, _seed, buy, qty)
	if not _same_json(args, q.request):
		return CommandResult.rejected("quote_changed", "Le cours ou les frais ont changé. Vérifie le nouveau devis.")
	if q.reason != "":
		return CommandResult.rejected("energy_unavailable", q.reason)
	var soc := state.society.duplicate()
	var entries := state.cash_entries.duplicate()
	var market := state.market.duplicate()
	var book: Dictionary = market.get("energy", {"sat":0, "hist":[]}).duplicate()
	book.hour = state.tick
	book.volume = int(q.used) + qty
	if not buy:
		book.sat = int(book.sat) + qty
	market.energy = book
	var balance := int(q.now) + (qty if buy else -qty) * 1000
	var green := state.solar_pool - (0 if buy else qty * 1000)
	var details := {"product":"energy", "qty":qty, "gross":q.gross, "fees":q.fee, "net":q.delta,
		"side":args.side, "unit_cents":q.price, "energy_pool":balance, "solar_pool":green}
	_cash_entry(soc, entries, int(q.delta), "Achat d’énergie" if buy else "Vente d’énergie solaire", "Marché", details)
	var cash := GameEvent.make("CashChanged", {"cash":soc.cash}, state.tick)
	var changes := {"energy_pool":balance, "solar_pool":green, "energy_ready":true,
		"society":soc, "market":market, "cash_entries":entries,
		"shop_receipts":_receipt(command, "EnergyTraded", details, [cash])}
	if not _save(changes):
		return CommandResult.rejected("save_failed", "Échange annulé, sauvegarde impossible.")
	for key in changes:
		state.set(key, changes[key])
	return CommandResult.ok([cash, GameEvent.make("EnergyTraded", details, state.tick)])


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
	var from_eid: int = int(payload.get("enterprise_id", StockRules.default_enterprise(_rs, state, pid)))   # vente lancée depuis un entrepôt : il passe en premier
	var src: Array = StockRules.take(state, pid, qty, from_eid, int(payload.get("parcel_id", 0)))
	if src.is_empty():
		return CommandResult.rejected("nothing_to_sell")
	var l: Dictionary = {"id": state.next_listing_id, "kind": "product", "seller": "player", "seller_name": str(state.society["name"]),
		"product": pid, "qty": qty, "unit_cents": unit, "employee": {}, "qty0": qty, "sold": 0, "earned": 0, "src": src}
	GameTime.schedule(state, l, "expires", _rs.listing_hours() * GameTime.HOUR_MS)
	state.next_listing_id += 1
	state.listings.append(l)
	state.society.product_published = true
	_save()
	return CommandResult.ok([GameEvent.make("ListingCreated", {"listing": l.duplicate(true)}, state.tick)])


func _list_employee(payload: Dictionary) -> CommandResult:
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")
	var busy := _production_lock(e)
	if busy != null:
		return busy
	if EmployeeRules.is_training(e):
		return CommandResult.rejected("training_busy")   # formation et mise en vente s'excluent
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
		"product": "", "qty": 1, "unit_cents": price, "employee": e}
	GameTime.schedule(state, l, "expires", _rs.listing_hours() * GameTime.HOUR_MS)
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
	GameTime.schedule(state, l, "expires", _rs.listing_hours() * GameTime.HOUR_MS)
	_save()
	return CommandResult.ok([GameEvent.make("ListingRelisted", {"listing_id": int(l["id"])}, state.tick)])


## Annonces du joueur arrivées à échéance : retour du stock / de l'employé (décalé si l'équipe est pleine).
func _expire_listings() -> void:
	for l in state.listings.duplicate():
		var d: Dictionary = l
		if str(d["seller"]) != "player" or not GameTime.due(state, d, "expires"):
			continue
		if str(d["kind"]) == "employee":
			if state.employees.size() >= _rs.max_employees(state.level()):
				GameTime.schedule(state, d, "expires", 24 * GameTime.HOUR_MS)
				continue
			state.employees.append(d["employee"])
		else:
			StockRules.give_back(_rs, state, str(d["product"]), d.get("src", []), int(d["qty"]))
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
		StockRules.give_back(_rs, state, str(l["product"]), l.get("src", []), int(l["qty"]))
	state.listings.erase(l)
	_save()
	return CommandResult.ok([GameEvent.make("ListingCancelled", {"listing_id": int(l["id"])}, state.tick)])


## Achat d'une annonce PNJ (employé : en entier ; matière : `qty` unités, tout par défaut).
func _buy_listing(payload: Dictionary, persist := true) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var l: Dictionary = state.listing(int(payload.get("listing_id", -1)))
	if l.is_empty() or str(l["seller"]) != "npc":
		return CommandResult.rejected("unknown_listing")
	if int(payload.get("expected_unit_cents", l.unit_cents)) != int(l.unit_cents):
		return CommandResult.rejected("invalid_price", "Le prix a changé. Vérifie la nouvelle offre.")
	var events: Array = []
	if str(l["kind"]) == "employee":
		var price: int = int(l["unit_cents"])
		var reason := EmployeeRules.hire_blocked(_rs, state, l.employee, price)
		if reason != "":
			return CommandResult.rejected(reason)
		record_cash(-price, "Recrutement", str(l.employee.name), {"listing_id": l.id})
		if int(l["id"]) <= -2:
			l.employee.id = EmployeeRules.reserve_id(state.society, state.employees, state.listings)
		state.employees.append(l["employee"])
		state.listings.erase(l)
		events.append(GameEvent.make("EmployeeHired", {"employee": (l["employee"] as Dictionary).duplicate(true), "price": price}, state.tick))
	else:
		var qty: int = int(payload.get("qty", -1))
		if qty > int(l["qty"]):
			return CommandResult.rejected("quantity_unavailable")
		if qty <= 0:
			qty = int(l["qty"])
		var payment := TradeRules.settlement(_rs, qty * int(l["unit_cents"]))
		var cost: int = payment.debit
		if int(payload.get("expected_debit",cost)) != cost:
			return CommandResult.rejected("quote_changed", "Le total frais inclus a changé. Vérifie le devis.")
		var dest: int = int(payload.get("enterprise_id", 0))   # sans destination explicite : famille du produit, sinon entreprise la plus ancienne
		if state.enterprise(dest).is_empty():
			dest = StockRules.default_enterprise(_rs, state, str(l["product"]))
		if StockRules.room(_rs, state, dest, str(l["product"])) < qty:
			return CommandResult.rejected("warehouse_full")   # capacité traitée avant de valider l'achat
		if state.cash() < cost:
			return CommandResult.rejected("insufficient_funds")
		record_cash(-cost, "Achat au marché", str(l.get("seller_name", "Marché")), {"product": l.product, "qty": qty, "unit_cents": l.unit_cents, "gross": payment.gross, "fees": payment.buyer_fee})
		StockRules.give(_rs, state, str(l["product"]), qty)
		l["qty"] = int(l["qty"]) - qty
		if int(l["qty"]) <= 0:
			state.listings.erase(l)
		events.append(GameEvent.make("ListingBought", {"listing_id": int(l["id"]), "product": str(l["product"]), "qty": qty, "cost": cost, "gross":payment.gross, "buyer_fee":payment.buyer_fee}, state.tick))
	events.append(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	if persist:
		_save()
	return CommandResult.ok(events)


## Monde partagé — côté ACHETEUR : `qty` unités d'une annonce d'un autre joueur (déjà contrôlée par TradeRules.check) arrivent dans l'entrepôt `dest`.
## Renvoie les événements (le serveur les publie au seul acheteur).
func apply_player_purchase(view_listing_id: int, product: String, qty: int, cost: int, dest: int, gross: int, seller_name: String) -> Array:
	record_cash(-cost, "Achat au marché", seller_name, {"product": product, "qty": qty, "unit_cents": gross / qty, "gross": gross, "fees": cost - gross})
	StockRules.give(_rs, state, product, qty)
	return [GameEvent.make("ListingBought", {"listing_id": view_listing_id, "product": product, "qty": qty, "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)]


## Monde partagé — côté VENDEUR : une de ses annonces est achetée par un autre joueur. Il encaisse le prix net des frais,
## l'annonce diminue (la provenance des unités restantes suit) et l'expérience de vente est créditée comme pour une vente PNJ.
func apply_player_sale(listing_id: int, qty: int, cost: int, gross: int, buyer_name: String) -> Array:
	var events: Array = []
	var d: Dictionary = state.listing(listing_id)
	if d.is_empty():
		return events
	d["qty"] = int(d["qty"]) - qty
	d["src"] = StockRules.consume(d.get("src", []), qty)
	d["sold"] = int(d.get("sold", 0)) + qty
	d["earned"] = int(d.get("earned", 0)) + cost
	var product: String = str(d["product"])
	if int(d["qty"]) <= 0:
		state.listings.erase(d)
	record_cash(cost, "Vente au marché", buyer_name, {"product": product, "qty": qty, "unit_cents": d.unit_cents, "gross": gross, "fees": gross - cost})
	state.society["sales_total"] = int(state.society.get("sales_total", 0)) + gross
	WorldRewards.progress(_rs, state, "sell", qty, product)
	events.append(GameEvent.make("ListingSold", {"listing_id": listing_id, "kind": "product", "product": product, "qty": qty, "revenue": cost, "quiet": false}, state.tick))
	events.append_array(_sale_xp(gross))
	events.append(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	return events


## Monde partagé — côté ACHETEUR d'une carte d'employé : il paie, l'employé rejoint sa société (nouvel identifiant : ceux des autres sociétés peuvent coïncider).
func apply_player_employee_purchase(view_listing_id: int, employee: Dictionary, cost: int) -> Array:
	var e: Dictionary = employee.duplicate(true)
	e["id"] = EmployeeRules.reserve_id(state.society, state.employees, state.listings)
	e["assigned"] = 0
	e["line"] = 0
	e["enterprise"] = 0
	e["suspended"] = false
	record_cash(-cost, "Recrutement", str(e.name), {"listing_id": view_listing_id})
	state.employees.append(e)
	return [GameEvent.make("EmployeeHired", {"employee": e.duplicate(true), "price": cost}, state.tick),
		GameEvent.make("ListingBought", {"listing_id": view_listing_id, "product": "", "qty": 1, "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)]


## Monde partagé — côté VENDEUR d'une carte d'employé : il encaisse le prix plein (l'employé a quitté sa société à la mise en vente) ;
## expérience de vente comme pour toute vente.
func apply_player_employee_sale(listing_id: int, cost: int) -> Array:
	var events: Array = []
	var d: Dictionary = state.listing(listing_id)
	if d.is_empty():
		return events
	state.listings.erase(d)
	record_cash(cost, "Cession d’employé", str(d.employee.name))
	state.society["sales_total"] = int(state.society.get("sales_total", 0)) + cost
	events.append(GameEvent.make("ListingSold", {"listing_id": listing_id, "kind": "employee", "product": "", "qty": 1, "revenue": cost, "quiet": false}, state.tick))
	events.append_array(_sale_xp(cost))
	events.append(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	return events


## Renouvelle les annonces PNJ à chaque époque (24 h de jeu) et fait agir les acheteurs PNJ.
func _refresh_npc_listings() -> void:
	var kept: Array = []
	for l in state.listings:
		if str((l as Dictionary)["seller"]) != "npc":
			kept.append(l)
	var fresh: Array = ListingRules.generate_npc(_rs, _seed, state.tick, state.next_listing_id, _ref_price)
	state.next_listing_id += fresh.size()   # tous les numéros réservés, même ceux des annonces d'employés écartées ci-dessous (pas de doublon d'identifiant)
	if not npc_employee_market:
		fresh = fresh.filter(func(x: Dictionary) -> bool: return str(x["kind"]) != "employee")
	state.listings = kept
	state.listings.append_array(fresh)
	if npc_employee_market:
		_add_junior_offers()


func _add_junior_offers() -> void:
	state.listings.append_array(ListingRules.junior_offers(_rs, _seed, state.tick))
	state.society["junior_market_v1"] = true


## Retire les annonces d'employés PNJ déjà présentes dans l'état (société créée avant que le marché en ligne ne soit réservé aux joueurs).
func purge_npc_employees() -> void:
	state.listings = state.listings.filter(func(x: Dictionary) -> bool: return not (str(x["seller"]) == "npc" and str(x["kind"]) == "employee"))


## Acheteurs PNJ. Produits : flux régulier à chaque heure de jeu (pas de gros lots aléatoires) dont le débit dépend du produit
## et de l'écart entre le prix demandé et le prix de référence ; mêmes bonus de vente que les rayons (manager, niveau de société).
## Employés : une seule vente, tirée au sort selon l'écart de prix.
func _npc_buyers() -> void:
	for l in state.listings.duplicate():
		var d: Dictionary = l
		if str(d["seller"]) != "player":
			continue
		if str(d["kind"]) == "product":
			_market_flow(d)
			continue
		if not npc_employee_market:
			continue   # en ligne : une carte d'employé ne se vend qu'à un autre joueur
		var ratio: int = int(d["unit_cents"]) * 1000 / maxi(EmployeeRules.value_cents(_rs, d["employee"]), 1)
		var roll: int = absi(hash([_seed, state.tick, int(d["id"])])) % 1000
		if roll >= ListingRules.npc_chance_permille(ratio):
			continue
		var revenue: int = int(d["unit_cents"])
		state.listings.erase(d)
		record_cash(revenue, "Cession d’employé", str(d.employee.name))
		state.society["sales_total"] = int(state.society.get("sales_total", 0)) + revenue
		event_emitted.emit(GameEvent.make("ListingSold", {"listing_id": int(d["id"]), "kind": str(d["kind"]), "product": str(d["product"]), "qty": 1, "revenue": revenue}, state.tick))
		for e in _sale_xp(revenue):
			event_emitted.emit(e)
		event_emitted.emit(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))


## Débit d'une annonce de produit (millièmes d'unité par heure de jeu) : débit du produit × facteur de prix (même table que les rayons).
func market_flow_rate_milli(listing: Dictionary) -> int:
	var ratio: int = int(listing["unit_cents"]) * 1000 / maxi(_ref_price(str(listing["product"])), 1)
	return _rs.market_flow_milli(str(listing["product"])) * ProductionRules.sales_quality(_rs, state, _listing_eid(listing)) / 1000 * _rs.sales_speed_permille(ratio) / 1000


## Entreprise qui fournit le stock d'une annonce (la première de sa provenance), sinon celle par défaut du produit.
func _listing_eid(listing: Dictionary) -> int:
	var src: Array = listing.get("src", [])
	return int((src[0] as Dictionary)["eid"]) if not src.is_empty() else StockRules.default_enterprise(_rs, state, str(listing["product"]))


## Bonus de revenu appliqué aux ventes d'une annonce : manager de l'entreprise qui fournit le stock, plus bonus de niveau de société.
func market_revenue_permille(listing: Dictionary) -> int:
	return ProductionRules.sales_revenue_permille(_rs, state, _listing_eid(listing))


func _market_flow(d: Dictionary) -> void:
	d["acc"] = int(d.get("acc", 0)) + market_flow_rate_milli(d)
	var units: int = mini(int(d["acc"]) / 1000, int(d["qty"]))
	d["acc"] = int(d["acc"]) % 1000
	if units <= 0:
		return
	var gross: int = units * int(d["unit_cents"]) * market_revenue_permille(d) / 1000
	var revenue: int = TradeRules.settlement(_rs, gross).credit
	d["qty"] = int(d["qty"]) - units
	d["src"] = StockRules.consume(d.get("src", []), units)   # les unités vendues sortent de la provenance dans l'ordre du prélèvement
	d["sold"] = int(d.get("sold", 0)) + units
	d["earned"] = int(d.get("earned", 0)) + revenue
	if int(d["qty"]) <= 0:
		state.listings.erase(d)
	record_cash(revenue, "Vente au marché", "Annonce n° %d" % int(d.id), {"product": d.product, "qty": units, "unit_cents": d.unit_cents, "gross": gross, "fees": gross - revenue, "bonus": gross - units * int(d.unit_cents)})
	state.society["sales_total"] = int(state.society.get("sales_total", 0)) + gross
	WorldRewards.progress(_rs, state, "sell", units, str(d.product))
	event_emitted.emit(GameEvent.make("ListingSold", {"listing_id": int(d["id"]), "kind": "product", "product": str(d["product"]), "qty": units, "gross":gross, "seller_fee":gross-revenue, "revenue": revenue, "quiet": int(d["qty"]) > 0}, state.tick))
	for e in _sale_xp(gross):
		event_emitted.emit(e)
	event_emitted.emit(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))


## building_id = 0 : l'employé redevient libre.
func _production_lock(e: Dictionary) -> CommandResult:
	var b := state.building_by_id(int(e.get("assigned", 0)))
	var li := int(e.get("line", 0))
	if b.is_empty() or li < 0 or li >= b.lines.size():
		return null
	var line: Dictionary = b.lines[li]
	if line.queue.is_empty() or (not line.running and int(line.queue[0].get("made", 0)) == 0):
		return null
	var order: Dictionary = line.queue[0]
	var def := _rs.building(str(b.type))
	var recipe := ProductionRules.order_recipe(_rs,b,order)
	var message := "%s · %s · %s." % [ParcelAtlas.title(_parcels[int(b.parcel_id)]), def.name, _rs.product_name(str(recipe.outputs[0].product))]
	var rate := production_mult(b, li)
	if rate > 0 and line.running and int(order.left) > 0:
		var work := ProductionRules.work_for(recipe, int(order.left), int(order.get("made", 0))) - ProductionRules.progress(line)
		var remaining := _production_time(line, work, ProductionRules.effective_budget(recipe, rate), int(order.get("legacy_tick_ms", GameTime.HOUR_MS)), int(line.get("work_remainder", 0)))
		message += " Environ %s restantes." % GameTime.duration(remaining)
	return CommandResult.rejected("employee_producing", message + " Termine ou arrête la commande pour libérer cet employé.")


func _assign_employee(payload: Dictionary) -> CommandResult:
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")
	var bid: int = int(payload.get("building_id", 0))
	var line: int = int(payload.get("line", 0))
	if bid != int(e.assigned) or line != int(e.get("line", 0)):
		var busy := _production_lock(e)
		if busy != null:
			return busy
	if bid != 0 and EmployeeRules.is_manager(e):
		return CommandResult.rejected("manager_not_worker")
	if bid != 0 and EmployeeRules.is_training(e):
		return CommandResult.rejected("employee_unavailable", "Attends la fin de la formation avant l’affectation.")
	if bid != 0 and bool(e.suspended):
		return CommandResult.rejected("employee_unavailable", "Employé suspendu · salaire impayé.")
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


# --- Énergie commune au joueur ----------------------------------------------------------------

## Première réserve : pleine au plafond du premier bâtiment. Ensuite, un plafond plus haut ne crée pas d'énergie.
func _init_energy() -> void:
	if not state.energy_ready:
		state.energy_pool = EnergyRules.total_cap_milli(_rs, state)
		state.energy_ready = true


func _init_energy_if_built() -> void:
	if not state.energy_ready and not state.buildings.is_empty():
		_init_energy()


func _energy_now() -> int:
	return EnergyRules.now_milli(_rs, state)


func energy_coverage(enterprise_id: int) -> int:
	return EnergyRules.coverage(_rs, state, enterprise_id)


func energy_regen_milli(b: Dictionary) -> int:
	return EnergyRules.regen_milli(_rs, state, b)


func _regen_energy_pool() -> void:
	EnergyRules.recharge(_rs, state, GameTime.HOUR_MS)


## Dépense `milli` sur la réserve commune ; false (rien débité) si le solde ne suffit pas.
func _energy_take(milli: int) -> bool:
	if milli <= 0:
		return true
	_init_energy_if_built()
	if _energy_now() < milli:
		return false
	state.energy_pool = _energy_now() - milli
	state.solar_pool = mini(state.solar_pool, state.energy_pool)
	return true


## Rend de l'énergie (annulation) sans dépasser le plafond commun : ce qui est réellement revenu.
func _energy_give(milli: int, solar := 0) -> int:
	_init_energy_if_built()
	var back := EnergyRules.refund_room(_rs, state, milli)
	state.energy_pool += back
	state.solar_pool += clampi(solar, 0, back)
	return back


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
	var index: int=(int(state.society.streak)-1)%_rs.daily_days()+1
	var previous: Dictionary=state.society.get("daily_entitlement",{})
	if previous.has("items") and previous.day!=state.society.get("last_claim",""):
		var pending: Dictionary=state.society.get("pending_daily",{})
		pending[previous.day]=previous
		state.society.pending_daily=pending
	state.society.daily_entitlement=WorldRewards.daily(_rs,day,index)
	_save()
	return CommandResult.ok([GameEvent.make("CheckedIn", {"streak": int(state.society["streak"])}, state.tick)])


# --- Rétention -----------------------------------------------------------------------------------

func _claim_daily(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var day: String = str(payload.get("date", ""))
	if day == "":
		return CommandResult.rejected("bad_date")
	var requested := str(payload.get("entitlement_day",day))
	var retry := requested!=day
	var pending: Dictionary=state.society.get("pending_daily",{})
	if (retry and not pending.has(requested)) or (not retry and str(state.society.get("last_claim",""))==day):
		return CommandResult.rejected("already_claimed")
	var streak: int = maxi(int(state.society.get("streak", 1)), 1)
	var idx: int = (streak - 1) % _rs.daily_days()
	var entitlement: Dictionary=pending[requested] if retry else state.society.get("daily_entitlement",{})
	if entitlement.get("day","")!=requested:
		entitlement=WorldRewards.daily(_rs,day,idx+1)
	if entitlement.has("items"):
		if not retry and state.society.get("last_checkin","")!=day:
			return CommandResult.rejected("bad_date")
		var gift := WorldRewards.daily_items(entitlement,state.level(),_rs)
		var receipt:=WorldRewards.grant(self,gift,"daily:"+requested)
		if receipt.has("error"):
			return CommandResult.rejected(receipt.error)
		if retry:
			pending.erase(requested)
		else:
			state.society.last_claim=day
		receipt.day=int(entitlement.get("index",idx+1))
		receipt.energy=gift.any(func(x):return x.kind in ["energy","full"])
		_save()
		return CommandResult.ok([GameEvent.make("DailyClaimed",receipt,state.tick)])
	var cash := _rs.daily_amount(int(entitlement.base),state.level(),int(entitlement.bonus))
	var refill := bool(entitlement.full)
	state.society["last_claim"] = day
	record_cash(cash, "Récompense quotidienne", "Jour %d" % (idx + 1))
	if refill and not state.buildings.is_empty():
		_init_energy()
		state.energy_pool = maxi(state.energy_pool, EnergyRules.total_cap_milli(_rs, state))
	var events: Array = [GameEvent.make("DailyClaimed", {"day": idx + 1, "cash": cash, "xp": int(entitlement.xp), "energy": refill}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)]
	events.append_array(_gain_xp(int(entitlement.xp)))
	_save()
	return CommandResult.ok(events)


# --- Missions (récompense unique, données : missions.json) ----------------------------------------------------------

func _claim_mission(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var id: String = str(payload.get("mission_id", ""))
	var m: Dictionary = state.society.get("mission_progress",{}).get(id,{}).get("mission",_rs.mission(id))
	if m.is_empty():
		return CommandResult.rejected("unknown_mission")
	var done: Array = state.society.get("missions_done", [])
	if done.has(id):
		return CommandResult.rejected("already_claimed")
	if m.has("objective"):
		if not WorldRewards.ready(m,state):
			return CommandResult.rejected("mission_not_done")
		var recorded: Dictionary=state.society.mission_progress[id].mission
		var granted:=WorldRewards.grant(self,recorded.items,"mission:"+id)
		if granted.has("error"):
			return CommandResult.rejected(granted.error)
		state.society.missions_done=done+[id]
		_save()
		return CommandResult.ok([GameEvent.make("MissionClaimed",{"mission_id":id},state.tick)])
	if not TutorialRules.is_done(str(m.get("condition", "")), state, {}, -1):
		return CommandResult.rejected("mission_not_done")
	var events: Array = []
	var society := state.society.duplicate()
	var employees := state.employees.duplicate()
	var completed := done.duplicate()
	var data := {"mission_id": id}
	var reward: Dictionary = m.get("reward", {})
	if reward.has("employee"):
		if employees.size() >= _rs.max_employees(state.level()):
			return CommandResult.rejected("employee_cap_reached")
		var spec: Dictionary = reward.employee
		var key := "%s|%s" % [id, str(society.get("name", ""))]
		var eid := EmployeeRules.reserve_id(society, employees, state.listings)
		var e := EmployeeRules.reward(_rs, _seed, key, eid, spec.get("rarities", []))
		employees.append(e)
		events.append(GameEvent.make("EmployeeHired", {"employee": e.duplicate(true), "price": 0}, state.tick))
		data["receipt_id"] = "mission:" + id
		_keep_recruit_receipt(society, data.receipt_id, [e])
	completed.append(id)
	society.missions_done = completed
	if not _save({"society": society, "employees": employees}):
		return CommandResult.rejected("save_failed")
	state.society = society
	state.employees = employees
	events.append(GameEvent.make("MissionClaimed", data, state.tick))
	return CommandResult.ok(events)


## Photos des recrues au moment de la transaction, conservées jusqu’à consultation.
## Le droit au gain reste dans missions_done ou dans le reçu d’achat idempotent.
func _keep_recruit_receipt(society: Dictionary, key: String, employees: Array) -> void:
	var pending: Dictionary = society.get("unseen_recruits", {}).duplicate()
	pending[key] = employees.duplicate(true)
	society.unseen_recruits = pending


func _see_recruit_receipt(key: String) -> CommandResult:
	var pending: Dictionary = state.society.get("unseen_recruits", {}).duplicate()
	if not pending.erase(key):
		return CommandResult.ok()
	var society := state.society.duplicate()
	society.unseen_recruits = pending
	if not _save({"society": society}):
		return CommandResult.rejected("save_failed")
	state.society = society
	return CommandResult.ok([GameEvent.make("RecruitRevealSeen", {"receipt_id": key}, state.tick)])


# --- Ventes aux PNJ (bâtiments de vente) ---------------------------------------------------------

func _sales_building(payload: Dictionary) -> Dictionary:
	var b: Dictionary = _activity(payload)
	if b.is_empty() or not _rs.is_sales(_rs.building(str(b["type"]))):
		return {}
	return b


## Bonus de vente (‰) : managers de vente et bureau d'entreprise. La capacité vient du niveau du bâtiment (courbe de sales.json).
func _sales_quality(b: Dictionary, li: int) -> int:
	return ProductionRules.shelf_quality(_rs, state, b, li)


func _start_sale(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var b: Dictionary = _sales_building(payload)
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
	var rate: int = sale_rate_milli(b, {"product": pid, "unit_cents": unit}, li)
	if rate <= 0:
		return CommandResult.rejected("no_buyers")   # à ce prix, plus personne n'achète
	if (qty * 1000000 + rate - 1) / rate > _rs.max_order_hours() * 1000:
		return CommandResult.rejected("too_long")
	var energy := EnergyRules.tariff_cost(EnergyRules.sale_tariff(_rs, state, pid, int(b.enterprise_id), int(b.parcel_id)), qty)
	var previous_solar := state.solar_pool
	if not _energy_take(energy):
		return CommandResult.rejected("no_energy")
	var src: Array = StockRules.take(state, pid, qty, int(b["enterprise_id"]), int(b.parcel_id))   # l'entrepôt de l'entreprise du magasin passe en premier
	line["sale"] = {"product": pid, "qty": qty, "left": qty, "unit_cents": unit, "acc": 0, "earned": 0, "src": src, "energy_paid": energy, "solar_paid": previous_solar - state.solar_pool}
	_save()
	return CommandResult.ok([GameEvent.make("SaleStarted", {"building_id": int(b.id), "parcel_id": int(b["parcel_id"]), "line": li, "product": pid, "qty": qty, "energy": energy}, state.tick)])


func _cancel_sale(payload: Dictionary) -> CommandResult:
	var b: Dictionary = _sales_building(payload)
	if b.is_empty():
		return CommandResult.rejected("not_sales_building")
	var li: int = int(payload.get("line", 0))
	if li < 0 or li >= (b["lines"] as Array).size():
		return CommandResult.rejected("bad_line")
	var line: Dictionary = (b["lines"] as Array)[li]
	var sale: Dictionary = line.get("sale", {})
	if sale.is_empty():
		return CommandResult.rejected("no_sale")
	StockRules.give_back(_rs, state, str(sale["product"]), sale.get("src", []), int(sale["left"]))
	var back := _energy_give(EnergyRules.sale_refund(sale), int(sale.get("solar_paid", 0)) * int(sale.left) / maxi(1, int(sale.qty)))
	line["sale"] = {}
	_save()
	return CommandResult.ok([GameEvent.make("SaleCancelled", {"building_id": int(b.id), "parcel_id": int(b["parcel_id"]), "line": li, "energy_back": back}, state.tick)])


## Vitesse d'écoulement d'une vente (millièmes d'unité par heure de jeu) :
## vitesse de base du produit × courbe du niveau du bâtiment × bonus × facteur de prix (tolérance propre au bâtiment).
func sale_rate_milli(b: Dictionary, sale: Dictionary, li := 0) -> int:
	var def: Dictionary = _rs.building(str(b["type"]))
	var ref: int = maxi(_ref_price(str(sale["product"])) * _rs.sales_tolerance_permille(def) / 1000, 1)
	var ratio: int = int(sale["unit_cents"]) * 1000 / ref
	var base: int = _rs.product_sale_speed_milli(str(sale["product"])) * _rs.sales_level_curve_permille(int(b["level"])) / 1000
	return base * _sales_quality(b, li) / 1000 * _rs.sales_speed_permille(ratio) / 1000


func _tick_sales(b: Dictionary, elapsed: int) -> void:
	var eid: int = int(b["enterprise_id"])
	var earned_total: int = 0
	for li in b.lines.size():
		var line: Dictionary = b.lines[li]
		var sale: Dictionary = line.get("sale", {})
		if sale.is_empty():
			continue
		var period := int(sale.get("legacy_tick_ms", GameTime.HOUR_MS))
		var span := elapsed
		if sale.has("legacy_tick_ms"):
			span += int(sale.get("legacy_elapsed_ms", 0))
			sale.legacy_elapsed_ms = span % period
			span -= int(sale.legacy_elapsed_ms)
		var credit := int(sale.get("time_remainder", 0)) + sale_rate_milli(b, sale, li) * span
		sale.time_remainder = credit % period
		sale["acc"] = int(sale["acc"]) + credit / period
		var units: int = mini(int(sale["acc"]) / 1000, int(sale["left"]))
		sale["acc"] = int(sale["acc"]) % 1000
		if units <= 0:
			continue
		var pid: String = str(sale["product"])
		var revenue: int = units * int(sale["unit_cents"])
		var manager := revenue * (1000 + _manager_bonus(eid, "sales")) + int(sale.get("manager_remainder", 0))
		sale.manager_remainder = manager % 1000
		var earned := (manager / 1000) * (1000 + _rs.sales_bonus_permille(state.level())) + int(sale.get("level_remainder", 0))
		sale.level_remainder = earned % 1000
		revenue = earned / 1000
		MarketRules.register_sale(state, pid, units)
		sale["left"] = int(sale["left"]) - units
		sale["src"] = StockRules.consume(sale.get("src", []), units)
		sale["earned"] = int(sale["earned"]) + revenue
		record_cash(revenue, "Vente en rayon", str(_rs.building(str(b.type)).name), {"product": pid, "qty": units, "unit_cents": sale.unit_cents, "gross": units * int(sale.unit_cents), "bonus": revenue - units * int(sale.unit_cents)})
		state.society["sales_total"] = int(state.society.get("sales_total", 0)) + revenue
		earned_total += revenue
		WorldRewards.progress(_rs,state,"sell",units,pid)
		event_emitted.emit(GameEvent.make("ProductSold", {"product": pid, "qty": units, "revenue": revenue, "quiet": true}, state.tick))
		for e in _sale_xp(revenue):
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
	for d: Dictionary in DealRules.canonical(_deals()):
		if int(d.id) == id:
			return d
	return {}


func _count_deals(status: String) -> int:
	return int(DealRules.totals(state, DealRules.limits(_rs)).get(status, 0))


## La sauvegarde solo est la frontière de validation. Les événements issus de la
## première livraison restent privés jusqu’à l’écriture atomique du reçu.
func _deal_command(command: GameCommand) -> CommandResult:
	var saving := not save_path.is_empty()
	var engine := boost_simulator(_rs, state, tick_milliseconds) if saving else self
	var events := []
	if saving:
		engine._cash_command = command
		engine._seed = _seed
		engine.event_emitted.connect(func(event: GameEvent) -> void: events.append(event))
	var result: CommandResult
	match command.type:
		"ProposeDeal": result = engine._propose_deal(command.payload)
		"AnswerDeal": result = engine._answer_deal(command.payload)
		_: result = engine._cancel_deal(command.payload)
	if not saving or not result.accepted:
		return result
	var update: GameEvent = result.events.front()
	engine.state.shop_receipts[command.command_id] = {"type":command.type,"request":command.payload.duplicate(true),
		"tick":engine.state.tick,"event":update.type,"data":update.payload}
	if not _save(engine.state.to_dict()):
		return CommandResult.rejected("save_failed")
	state = engine.state
	result.events = events + result.events
	return result


func _new_deal(role: String, partner: String, product: String, qty: int, unit: int, status: String, proposer: String, recurrence: String = "daily") -> Dictionary:
	var id: int = int(state.society.get("next_deal_id", 1))
	for old: Dictionary in _deals():
		id = maxi(id, int(old.id) + 1)
	state.society["next_deal_id"] = id + 1
	var d: Dictionary = {"id": id, "role": role, "partner": partner, "product": product, "qty": qty, "unit_cents": unit, "status": status, "proposer": proposer, "delivered": 0, "balance": 0, "fails": 0, "recurrence": recurrence}
	var list: Array = _deals()
	list.append(d)
	state.society["deals"] = list
	return d


## Intervalle (heures de jeu) entre deux livraisons selon la récurrence choisie.
func deal_interval_hours(d: Dictionary) -> int:
	return _rs.deal_param("weekly_hours") if str(d.get("recurrence", "daily")) == "weekly" else _rs.deal_param("interval_hours")


## Le joueur a-t-il de quoi livrer (vendeur : stock et énergie) ou payer (acheteur : argent) ? Renvoie "" ou la raison.
func deal_resources_missing(d: Dictionary) -> String:
	var qty: int = int(d["qty"])
	var pid: String = str(d["product"])
	if str(d["role"]) == "seller":
		if state.stock(pid) < qty:
			return "not_enough_stock"
		if _energy_now() < _delivery_energy_milli(_delivery_enterprise(pid), qty, pid):
			return "no_energy"
	elif state.cash() < qty * int(d["unit_cents"]):
		return "insufficient_funds"
	elif StockRules.room(_rs, state, StockRules.default_enterprise(_rs, state, pid), pid) < qty:
		return "storage_full"
	return ""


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
	if not state.has_society() or DealRules.check(_rs, state, true) != null:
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
	if pid == "energy" or _rs.product(pid).is_empty():
		return CommandResult.rejected("unknown_product")
	var qty: int = int(payload.get("qty", 0))
	var unit: int = int(payload.get("unit_cents", 0))
	if qty <= 0 or qty > 9007199254740991 / maxi(1,unit):
		return CommandResult.rejected("bad_qty")
	var ref: int = _ref_price(pid)
	if unit < 1 or unit > ref * ListingRules.MAX_PRICE_FACTOR:
		return CommandResult.rejected("bad_price")
	var limit := DealRules.check(_rs, state, true)
	if limit != null:
		return limit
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
	var rec: String = str(payload.get("recurrence", "daily"))
	if rec != "once" and rec != "daily" and rec != "weekly":
		return CommandResult.rejected("bad_recurrence")
	var d: Dictionary = _new_deal(role, partner, pid, qty, unit, "proposed", "player", rec)
	if payload.has("simulated_id"):
		d["simulated_id"] = int(payload.simulated_id)
	var lack: String = deal_resources_missing(d)   # impossible d'envoyer un contrat sans les ressources de la première livraison
	if lack != "":
		_deals().erase(d)
		state.society["next_deal_id"] = int(d["id"])
		return CommandResult.rejected(lack)
	var fail: String = _activate_deal(d)   # la société simulée accepte aussitôt : première livraison immédiate
	if fail != "":
		_deals().erase(d)   # refus immédiat : rien n'est enregistré
		return CommandResult.rejected(fail)
	return CommandResult.ok([GameEvent.make("DealUpdated", {"id": int(d["id"])}, state.tick)])


func _answer_deal(payload: Dictionary) -> CommandResult:
	var d: Dictionary = _deal(int(payload.get("id", -1)))
	if d.is_empty() or d.status != "proposed" or d.proposer == "player" or DealRules.expired(state,d) or not payload.get("accept") is bool:
		return CommandResult.rejected("unknown_deal")
	if bool(payload.get("accept", false)):
		var limit := DealRules.check(_rs, state, false)
		if limit != null:
			return limit
		var lack: String = deal_resources_missing(d)
		if lack != "":
			return CommandResult.rejected(lack)   # la proposition reste en attente
		var fail: String = _activate_deal(d)
		if fail != "":
			return CommandResult.rejected(fail)
	else:
		_end_deal(d, "refused")
	return CommandResult.ok([GameEvent.make("DealUpdated", {"id": int(d["id"])}, state.tick)])


func _cancel_deal(payload: Dictionary) -> CommandResult:
	var d: Dictionary = _deal(int(payload.get("id", -1)))
	if d.is_empty() or DealRules.expired(state,d):
		return CommandResult.rejected("unknown_deal")
	if payload.get("withdraw", d.status == "proposed") != (d.status == "proposed"):
		return CommandResult.rejected("unknown_deal")
	if d.status == "active":
		_end_deal(d, "resigned")
	elif d.status == "proposed" and d.proposer == "player":
		_end_deal(d, "withdrawn")
	else:
		return CommandResult.rejected("unknown_deal")
	return CommandResult.ok([GameEvent.make("DealUpdated", {"id": int(d["id"])}, state.tick)])


## Entreprise du vendeur pour une livraison : celle de la famille du produit, sinon -1 (aucune préférence).
func _delivery_enterprise(pid: String) -> int:
	return state.company_id()


func _delivery_energy_milli(eid: int, qty: int, product := "") -> int:
	var src := StockRules.sources(state, product, qty, eid)
	return EnergyRules.sale_cost(_rs, state, src, qty)


## Énergie (unités entières, arrondie au supérieur) que coûte une livraison du contrat au vendeur.
func deal_energy_cost(d: Dictionary) -> int:
	return (_delivery_energy_milli(_delivery_enterprise(str(d["product"])), int(d["qty"]), str(d.product)) + 999) / 1000


## Une livraison du contrat `d` : renvoie "" si elle a eu lieu, sinon la raison de l'échec.
func _deliver_deal(d: Dictionary) -> String:
	var qty: int = int(d["qty"])
	var pid: String = str(d["product"])
	var total: int = qty * int(d["unit_cents"])
	if str(d["role"]) == "seller":
		var deal_eid: int = _delivery_enterprise(pid)
		var need: int = _delivery_energy_milli(deal_eid, qty, pid)
		if state.stock(pid) < qty:
			return "not_enough_stock"
		if _energy_now() < need:
			return "no_energy"
		_energy_take(need)
		d["last_energy_milli"] = need
		StockRules.take(state, pid, qty, deal_eid)   # d'abord l'entreprise de la famille, puis les autres
		record_cash(total, "Livraison de contrat", str(d.partner), {"product": pid, "qty": qty, "unit_cents": d.unit_cents, "contract_id": d.id, "energy_milli":need})
		state.society["sales_total"] = int(state.society.get("sales_total", 0)) + total
		WorldRewards.progress(_rs, state, "sell", qty, pid)
		d["balance"] = int(d["balance"]) + total
	else:
		if state.cash() < total:
			return "insufficient_funds"
		var dest: int = StockRules.default_enterprise(_rs, state, pid)
		if StockRules.room(_rs, state, dest, pid) < qty:
			return "storage_full"   # capacité traitée avant de payer
		record_cash(-total, "Livraison de contrat", str(d.partner), {"product": pid, "qty": qty, "unit_cents": d.unit_cents, "contract_id": d.id})
		StockRules.give(_rs, state, pid, qty)
		d["balance"] = int(d["balance"]) - total
	d["delivered"] = int(d["delivered"]) + qty
	GameTime.schedule(state, d, "next", deal_interval_hours(d) * GameTime.HOUR_MS)
	event_emitted.emit(GameEvent.make("DealDelivered", {"id": int(d["id"]), "qty": qty, "product": pid, "role": str(d["role"]), "total": total, "energy_milli":d.get("last_energy_milli",0)}, state.tick))
	event_emitted.emit(GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick))
	if str(d["role"]) == "seller":
		for e in _sale_xp(total):
			event_emitted.emit(e)
	if str(d.get("recurrence", "daily")) == "once":
		_end_deal(d, "done")   # contrat ponctuel : une seule livraison
	return ""


## Contrat terminé (annulé) : il reste dans l'historique, sans pénalité.
func _end_deal(d: Dictionary, reason: String) -> void:
	d["status"] = "ended"
	d["end_reason"] = reason
	d["ended_at"] = state.tick
	var ended: Array = []
	for x in _deals():
		if str((x as Dictionary)["status"]) == "ended" and not x.has("peer_id"):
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


## Échéance des contrats actifs (selon la récurrence choisie). Un manque de stock, d'énergie ou d'argent ne casse pas
## le contrat : la livraison est reportée à la prochaine échéance.
func _run_deals() -> void:
	for d: Dictionary in DealRules.canonical(_deals()):
		if DealRules.expired(state,d):
			_end_deal(d, "expired")
			continue
		if d.has("peer_id") or str(d["status"]) != "active" or not GameTime.due(state, d, "next"):
			continue
		var fail: String = _deliver_deal(d)
		if fail != "":
			d["fails"] = int(d.get("fails", 0)) + 1
			GameTime.schedule(state, d, "next", deal_interval_hours(d) * GameTime.HOUR_MS)
			event_emitted.emit(GameEvent.make("DealSkipped", {"id": int(d["id"]), "reason": fail, "product": str(d["product"]), "partner": str(d["partner"])}, state.tick))


## Mémorise l'instant de la dernière activité (pour la progression hors ligne).
## Pilotage solo uniquement. Le serveur injecte toujours son temps de confiance.
func use_wall_clock(now_ms: int) -> void:
	_wall_ms = now_ms
	_wake_wall_ms = 0


func sync_wall(now_ms: int, force := false) -> void:
	if _wall_ms < 0 or now_ms <= _wall_ms or (not force and now_ms < _wake_wall_ms):
		return
	var diff := mini(now_ms - _wall_ms, roundi(_rs.offline_cap_hours() * GameTime.HOUR_MS))
	_wall_ms = now_ms
	if state.has_society():
		state.society.last_seen = now_ms / 1000.0
		advance_ms(diff)
	_wake_wall_ms = now_ms + mini(GameTime.MINUTE_MS, next_delay()) if not force else now_ms + 1000


func touch(now_unix: float) -> void:
	sync_wall(roundi(now_unix * 1000), true)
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
	var hours: int = floori(real / 3600.0)
	var cash0: int = state.cash()
	var inv0: Dictionary = StockRules.totals(state)
	var level0: int = state.level()
	cash_mode = "away"
	cash_time_ms = roundi(last * 1000)
	advance_ms(roundi(real * 1000))
	cash_time_ms = 0
	cash_mode = "hand"
	var stock: Dictionary = {}
	var inv1: Dictionary = StockRules.totals(state)   # chaque entrepôt est compté une seule fois
	for k in inv1:
		var d: int = int(inv1[k]) - int(inv0.get(k, 0))
		if d != 0:
			stock[str(k)] = d
	_save()
	if hours < _rs.offline_min_game_hours():
		return {}  # Le seuil concerne le résumé, pas les gains.
	return {"real_seconds": real, "game_hours": hours, "cash_delta": state.cash() - cash0, "stock": stock, "level_ups": state.level() - level0}


# --- Bâtiments d'entreprise ------------------------------------------------------------------

func _start_works(command: GameCommand) -> CommandResult:
	var args := command.payload
	var pid := int(args.get("parcel_id", -1))
	if not state.owners.has(pid):
		return CommandResult.rejected("parcel_not_owned")
	var plot := state.plot_state(pid)
	if (args.has("epoch") or command.type != "UpgradeBuilding") and int(args.get("epoch", -1)) != int(plot.get("epoch", 0)):
		return CommandResult.rejected("quote_changed")
	var before := state.to_dict() if not save_path.is_empty() else {}
	var result: CommandResult
	if command.type == "UpgradeBuilding":
		var b := _activity(args)
		if b.is_empty():
			return CommandResult.rejected("no_building")
		if not args.has("building_id") or int(args.get("target", int(b.level) + 1)) != int(b.level) + 1:
			return CommandResult.rejected("quote_changed")
		result = _upgrade_building(args)
	else:
		result = _start_plot_work(pid, plot, command)
	if not result.accepted:
		return result
	var event: GameEvent = result.events.back()
	state.shop_receipts = _receipt(command, event.type, event.payload, result.events.slice(0, -1))
	if not _save():
		state = GameState.from_dict(before)
		return CommandResult.rejected("save_failed")
	return result


func _start_plot_work(pid: int, plot: Dictionary, command: GameCommand) -> CommandResult:
	var args := command.payload
	var task := plot
	var kind := ""
	var cost: int
	var duration: int
	var target: int
	if command.type == "UpgradeParcel":
		target = int(plot.level) + 1
		if target > int(GameState.Land.rules.max_level):
			return CommandResult.rejected("max_level")
		cost = GameState.Land.cost(target)
		duration = _rs.work_minutes("plot", target)
	else:
		kind = str(args.get("kind", ""))
		if _rs.hq_kind(kind).is_empty():
			return CommandResult.rejected("unknown_hq")
		if int(args.get("enterprise_id", state.company_id())) != int(state.owners[pid]):
			return CommandResult.rejected("unknown_enterprise")
		if int(plot.level) < int(GameState.Land.rules.service_levels[kind]):
			return CommandResult.rejected("slot_locked")
		task = plot.services.get(kind, {})
		var slot := int(args.get("slot", task.get("slot", -1)))
		if slot < 0 or slot >= GameState.HQ_SLOTS:
			return CommandResult.rejected("hq_needs_spot")
		if task.is_empty():
			if state.hq_at(pid, slot) != "":
				return CommandResult.rejected("spot_taken")
			task = {"slot": slot, "level": 0, "upgrade_to": 0, "upgrade_left": 0}
		elif int(task.slot) != slot:
			return CommandResult.rejected("bad_spot")
		target = int(task.level) + 1
		if target > _rs.hq_max_level():
			return CommandResult.rejected("max_level")
		if state.level() < _rs.hq_min_player_level(target):
			return CommandResult.rejected("level_too_low")
		cost = _rs.hq_cost_cents(kind, target)
		duration = _rs.work_minutes(kind, target)
	if int(task.upgrade_to) > 0:
		return CommandResult.rejected("upgrading")
	if int(args.get("target", -1)) != target or int(args.get("cost", cost)) != cost:
		return CommandResult.rejected("quote_changed")
	if state.cash() < cost:
		return CommandResult.rejected("insufficient_funds")
	var details := {"level":target}
	if kind != "":
		var reason := Materials.consume(_rs, state, args, kind, target, cost)
		if reason != "":
			return CommandResult.rejected(reason)
		var instance := Investment.identity(pid, int(plot.get("epoch", 0)), int(task.slot), kind, 0, command.command_id)
		Investment.debit(task, target, cost, instance)
		details.merge({"kind":kind, "slot":int(task.slot), "parcel_id":pid, "instance":task.investment.instance})
		details.materials = _rs.work_materials.get("%s:%d" % [kind, target], [])
	record_cash(-cost, "Travaux", "Parcelle n° %d" % pid, details)
	task.upgrade_to = target
	GameTime.begin_work(task, maxi(duration, 1))
	if kind != "":
		plot.services[kind] = task
	state.parcel_development[str(pid)] = plot
	var event := "ParcelUpgradeStarted" if kind.is_empty() else "HqUpgradeStarted"
	return CommandResult.ok([GameEvent.make(event, {"parcel_id": pid, "kind": kind, "level": target, "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)])


func _tick_hq(elapsed: int) -> void:
	for key in state.parcel_development:
		var plot: Dictionary = state.parcel_development[key]
		if int(plot.upgrade_to) > 0:
			for event in _advance_local_work(plot, int(key), "", elapsed):
				event_emitted.emit(event)
		for kind in plot.services:
			var service: Dictionary = plot.services[kind]
			if int(service.upgrade_to) > 0:
				for event in _advance_local_work(service, int(key), kind, elapsed):
					event_emitted.emit(event)


func _advance_local_work(task: Dictionary, pid: int, kind: String, elapsed: int) -> Array:
	if not GameTime.spend_work(task, elapsed):
		return []
	task.level = int(task.upgrade_to)
	task.upgrade_to = 0
	var events := [GameEvent.make("ParcelUpgraded" if kind.is_empty() else "HqUpgraded",
		{"parcel_id": pid, "kind": kind, "level": task.level}, state.tick)]
	if not kind.is_empty() and Investment.progress(state.society, pid, kind, int(task.level)):
		events.append_array(_gain_xp(_rs.xp_gain("upgrade")))
	return events


func _advance_works(task: Dictionary, id: int, elapsed: int) -> Array:
	if not GameTime.spend_work(task, elapsed):
		return []
	var to := int(task.upgrade_to)
	var events := []
	task.level = to
	while task.lines.size() < _rs.lines_for(_rs.building(task.type), to):
		task.lines.append({"queue": [], "acc": 0, "running": false, "e_paid": 0, "cyc": 0})
	events.append(GameEvent.make("BuildingUpgraded", {"building_id": id, "level": to}, state.tick))
	task.upgrade_to = 0
	if to > 1 and Investment.progress(state.society, int(task.parcel_id), str(int(task.slot)), to):
		events.append_array(_gain_xp(_rs.xp_gain("upgrade")))
	return events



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
	var busy := _production_lock(e)
	if busy != null:
		return busy
	state.employees.erase(e)
	_save()
	return CommandResult.ok([GameEvent.make("EmployeeDismissed", {"employee_id": int(e["id"])}, state.tick)])


# --- Temps et production ------------------------------------------------------------

func advance(hours: int) -> void:
	advance_ms(mini(hours, 24 * 30) * GameTime.HOUR_MS)


## Une seule horloge de simulation par société. Les fractions de travail sont
## conservées sur les lignes et les compteurs horaires restent des heures.
func line_delay(b: Dictionary, li: int) -> int:
	var line: Dictionary = b.lines[li]
	if not line.running or line.queue.is_empty():
		return -1
	var mult := production_mult(b, li)
	if mult <= 0:
		return -1
	var order: Dictionary = line.queue[0]
	var recipe := ProductionRules.order_recipe(_rs, b, order)
	var left := ProductionRules.work_for(recipe, 1, int(order.get("made", 0))) - ProductionRules.progress(line)
	if left <= 0:
		return -1  # Unité bloquée, aucune boucle à vide.
	var speed := ProductionRules.effective_budget(recipe, mult)
	return _production_time(line, left, speed, int(order.get("legacy_tick_ms", GameTime.HOUR_MS)), int(line.get("work_remainder", 0)))


func _production_time(line: Dictionary, work: int, speed: int, period: int, remainder: int) -> int:
	if not line.queue.is_empty() and line.queue[0].has("legacy_tick_ms"):
		return maxi(1, (work + speed - 1) / speed * period - int(line.get("legacy_elapsed_ms", 0)))
	return maxi(1, (work * period - remainder + speed - 1) / speed)


func sale_delay(b: Dictionary, li: int) -> int:
	var sale: Dictionary = b.lines[li].get("sale", {})
	if sale.is_empty():
		return -1
	var rate := sale_rate_milli(b, sale, li)
	if rate <= 0:
		return -1
	if sale.has("legacy_tick_ms"):
		return maxi(1, (1000 - int(sale.acc) + rate - 1) / rate * int(sale.legacy_tick_ms) - int(sale.get("legacy_elapsed_ms", 0)))
	var remaining := (1000 - int(sale.acc)) * GameTime.HOUR_MS - int(sale.get("time_remainder", 0))
	return maxi(1, (remaining + rate - 1) / rate)


## Bornes indépendantes du nombre de réveils du client ou du serveur.
func next_delay() -> int:
	var delay := GameTime.HOUR_MS - state.phase_ms
	if not state.has_society():
		return delay
	var now := GameTime.elapsed(state)
	var boost: Dictionary = state.society.get("gift_boost", {})
	if not GameTime.due(state, boost, "end"):
		delay = mini(delay, GameTime.deadline(boost, "end") - now)
	for bid: Dictionary in state.society.get("land_bids", {}).values():
		var end := int(bid.end_ms)
		var due := (end / tick_milliseconds) * GameTime.HOUR_MS + (end % tick_milliseconds * GameTime.HOUR_MS + tick_milliseconds - 1) / tick_milliseconds
		delay = mini(delay, due - now)
	for item: Dictionary in state.listings:
		if item.seller == "player":
			delay = mini(delay, GameTime.deadline(item, "expires") - now)
	for deal: Dictionary in _deals():
		if deal.status in DealRules.LIVE and DealRules.expiry(deal) >= 0 and not deal.has("review"):
			delay = mini(delay, DealRules.expiry(deal) - now)
		if deal.status == "active" and not deal.has("peer_id") and not deal.has("review"):
			delay = mini(delay, GameTime.deadline(deal, "next") - now)
	for employee: Dictionary in state.employees:
		var training: Dictionary = employee.get("training", {})
		if not training.is_empty():
			delay = mini(delay, GameTime.deadline(training, "end") - now)
	for plot: Dictionary in state.parcel_development.values():
		for task: Dictionary in [plot] + plot.services.values():
			if int(task.upgrade_to) > 0:
				delay = mini(delay, GameTime.work_left(task))
	for b: Dictionary in state.buildings:
		if state.for_sale(int(b.parcel_id)):
			continue
		if int(b.upgrade_to) > 0:
			delay = mini(delay, GameTime.work_left(b))
			continue
		var sales := _rs.is_sales(_rs.building(str(b.type)))
		for li in b.lines.size():
			var wait := sale_delay(b, li) if sales else line_delay(b, li)
			if wait > 0:
				delay = mini(delay, wait)
	return maxi(1, delay)


func _hour_boundary() -> void:
	if not state.has_society():
		return
	MarketRules.hourly(_rs, state, _seed)
	if state.tick % 24 == 0:
		_pay_wages()
		_refresh_npc_listings()
		_refresh_deals()
	_npc_buyers()


func advance_ms(elapsed: int) -> void:
	if elapsed <= 0:
		return
	var previous_tick := state.tick
	var old_mode := cash_mode
	if cash_mode == "hand":
		cash_mode = "auto"
	var produced := {"batches": [], "cycles": 0, "orders_done": []}
	var remaining := elapsed
	while remaining > 0:
		for b: Dictionary in state.buildings:
			if not state.for_sale(int(b.parcel_id)) and not _rs.is_sales(_rs.building(str(b.type))):
				_start_all(b)
		var step := mini(remaining, next_delay())
		remaining -= step
		EnergyRules.recharge(_rs, state, step)
		if cash_mode == "away" and npc_employee_market and cash_time_ms > 0:
			cash_time_ms += step * tick_milliseconds / GameTime.HOUR_MS
		# La tranche écoulée est imputée à l’équipe et aux bonus qui étaient
		# actifs au début de la tranche, avant les échéances de la borne.
		for b: Dictionary in state.buildings:
			if state.for_sale(int(b.parcel_id)):
				continue
			if int(b.upgrade_to) > 0:
				for event: GameEvent in _advance_works(b, int(b.id), step):
					event_emitted.emit(event)
				continue
			if _rs.is_sales(_rs.building(str(b.type))):
				_tick_sales(b, step)
				continue
			for li in b.lines.size():
				_tick_line(b, li, produced, step)
			_sync_building(b)
		state.phase_ms += step
		_tick_hq(step)
		if state.phase_ms == GameTime.HOUR_MS:
			state.phase_ms = 0
			state.tick += 1
			_hour_boundary()
		if state.has_society():
			_settle_bids()
			_run_deals()
			_expire_listings()
			_tick_training()
			for b: Dictionary in state.buildings:
				if not state.for_sale(int(b.parcel_id)) and not _rs.is_sales(_rs.building(str(b.type))):
					_start_all(b)
		# Appliquer immédiatement l’XP utile à la tranche suivante. Le journal
		# groupe les unités de chaque ligne par heure ou réveil sous-horaire.
		if produced.cycles > 0:
			for e in _gain_xp(_rs.xp_gain("cycle") * int(produced.cycles)):
				event_emitted.emit(e)
			produced.cycles = 0
		if not produced.batches.is_empty() and (state.phase_ms == 0 or remaining == 0):
			event_emitted.emit(GameEvent.make("ProductionDone", {"batches": produced.batches}, state.tick))
			for od in produced.orders_done:
				event_emitted.emit(GameEvent.make("ProductionOrderDone", od, state.tick))
			produced = {"batches": [], "cycles": 0, "orders_done": []}
	if state.has_society() and state.tick != previous_tick:
		event_emitted.emit(GameEvent.make("MarketTick", {}, state.tick))
	cash_mode = old_mode
	_save()


## Salaires quotidiens : si la société ne peut pas tout payer, les employés sont suspendus.
func _pay_wages() -> void:
	var roll := EmployeeRules.payroll(_rs,state)
	var gross := int(roll.gross)
	if gross <= 0:
		return
	var employees: Array = roll.employees
	var cut := int(roll.cut)
	var total := int(roll.total)
	var can_pay: bool = state.cash() >= total
	if can_pay:
		# Ventiler la remise sans perdre de centime à cause des arrondis par personne.
		var cumulative := 0
		var allocated := 0
		for employee: Dictionary in employees:
			cumulative += int(employee.wage)
			var paid := cumulative * (1000 - mini(cut, 300)) / 1000
			employee.gross = int(employee.wage)
			employee.wage = paid - allocated
			allocated = paid
		record_cash(-total, "Salaires", "%d employés · Paie quotidienne" % employees.size(), {"employees": employees, "gross": gross, "bonus": gross - total})
	for e in state.employees:
		(e as Dictionary)["suspended"] = not can_pay
	event_emitted.emit(GameEvent.make("WagesPaid" if can_pay else "WagesUnpaid", {"total": total}, state.tick))


## Multiplicateur de production d'une ligne en ‰ (1000 = nominal) : rendement de l'équipe, manager et siège (production), niveau du bâtiment.
## Il accélère la production : la durée d'une unité est divisée par ce multiplicateur.
func production_mult(b: Dictionary, li: int) -> int:
	return ProductionRules.line_mult_permille(_rs, state, b, li)


## Une heure de jeu sur une ligne : paie et termine des unités tant que le travail disponible le permet (une ligne rapide en finit plusieurs).
## Chaque unité terminée est déposée tout de suite dans l'entrepôt de l'entreprise propriétaire.
func _tick_line(b: Dictionary, li: int, done: Dictionary, elapsed: int = GameTime.HOUR_MS) -> void:
	var line: Dictionary = (b["lines"] as Array)[li]
	var q: Array = line["queue"]
	if q.is_empty():
		line["running"] = false
		line["acc"] = 0
		line.erase("work_sub")
		return
	if not line.running:
		return
	var mult: int = production_mult(b, li)
	if mult <= 0:
		return   # personne sur la ligne : l'unité en cours est en pause
	var recipe := ProductionRules.order_recipe(_rs, b, q[0])
	var period := int(q[0].get("legacy_tick_ms", GameTime.HOUR_MS))
	var legacy: bool = q[0].has("legacy_tick_ms")
	if legacy:
		elapsed += int(line.get("legacy_elapsed_ms", 0))
		line.legacy_elapsed_ms = elapsed % period
		elapsed -= int(line.legacy_elapsed_ms)
		if elapsed <= 0:
			return
	var credit := int(line.get("work_remainder", 0)) + ProductionRules.effective_budget(recipe, mult) * elapsed
	var requested := credit / period
	var used := _work_line(b, li, requested, done, false)
	line.work_remainder = credit % period if used == requested and not q.is_empty() else 0
	if legacy and (q.is_empty() or not q[0].has("legacy_tick_ms")):
		line.erase("legacy_elapsed_ms")


func _work_line(b: Dictionary, li: int, budget: int, done: Dictionary, only_head: bool) -> int:
	var line: Dictionary = b.lines[li]
	var q: Array = line.queue
	var initial := budget
	var guard: int = 0
	while not q.is_empty() and (budget > 0 if only_head else guard < MAX_UNITS_PER_TICK):
		guard += 1
		var order: Dictionary = q[0]
		var recipe: Dictionary = ProductionRules.order_recipe(_rs,b,order)
		if not bool(line["running"]) and not _pay_unit(b, li, done):
			break   # intrants, énergie ou place en entrepôt manquants : la ligne attend
		if only_head and not _unit_fits(b, recipe, int(order.get("made", 0)) + 1, 0, int(line.get("excess_ceiling", 0))):
			done.blocked_by = "warehouse_full"
			break
		var w: int = ProductionRules.work_for(recipe, 1, int(order.get("made", 0)))
		var need := maxi(0, w - ProductionRules.progress(line))
		if budget < need:
			var partial := ProductionRules.progress(line) + budget
			line.acc = partial / 3
			line.work_sub = partial % 3
			budget = 0
			break
		if not _unit_fits(b, recipe, int(order.get("made", 0)) + 1, 0, int(line.get("excess_ceiling", 0))):
			line.work_sub = w % 3
			line.acc = w / 3   # unité terminée mais entrepôt plein : elle attend sa place
			break
		budget -= need
		_complete_unit(b, li, done)
		if (only_head and (q.is_empty() or not is_same(q[0], order))) or (order.has("legacy_tick_ms") and not q.is_empty() and not q[0].has("legacy_tick_ms")):
			break
	return initial - budget


## Les sorties de la n-ième unité tiennent-elles dans l'entrepôt de l'entreprise ?
func _unit_fits(_b: Dictionary, recipe: Dictionary, n: int, inputs_consumed := 0, prior_excess_ceiling := 0) -> bool:
	var batch := ProductionRules.batch_units(recipe)
	var outputs := 0
	for item: Dictionary in recipe.outputs:
		outputs += ProductionRules.floor_share(int(item.qty), batch, n)
	var growth := outputs - inputs_consumed
	if growth <= 0:
		return true
	var ceiling := maxi(StockRules.capacity(_rs, state), prior_excess_ceiling)
	return StockRules.used(state) + growth <= ceiling


## Démarre la prochaine unité de la commande en tête : intrants (provenance mémorisée) prélevés pour CETTE unité seulement.
## L'énergie de toute la commande a été prise au lancement. Une commande plus ancienne paie encore la sienne unité par unité.
func _pay_unit(b: Dictionary, li: int, progress: Dictionary = {}) -> bool:
	var line: Dictionary = (b["lines"] as Array)[li]
	if (line["queue"] as Array).is_empty():
		return false
	var order: Dictionary = (line["queue"] as Array)[0]
	var recipe: Dictionary = ProductionRules.order_recipe(_rs,b,order)
	var n: int = int(order.get("made", 0)) + 1
	var q: int = ProductionRules.batch_units(recipe)
	var needs: Array = ProductionRules.inputs_for(recipe, 1, n - 1)
	var inputs_consumed := 0
	for i in needs:
		inputs_consumed += int(i.qty)
		if state.stock(str((i as Dictionary)["product"])) < int((i as Dictionary)["qty"]):   # disponible au total, toutes entreprises
			progress.blocked_by = "missing_inputs"
			return false
	var family: String = str(_rs.building(str(b["type"]))["family"])
	var e_cost := 0 if order.has("energy_paid") else ProductionRules.ceil_share(int(order.get("cycle_energy_milli", _rs.energy_cycle_cost(family, recipe) * 1000)), q, n)
	if e_cost > 0 and _energy_now() < e_cost:
		progress.blocked_by = "no_energy"
		return false
	if not _unit_fits(b, recipe, n, inputs_consumed):
		progress.blocked_by = "warehouse_full"
		return false
	# Une transformation commencée en excédent peut restituer sa production sans
	# dépasser le stock présent avant le prélèvement des matières premières.
	if StockRules.used(state) > StockRules.capacity(_rs, state):
		line["excess_ceiling"] = StockRules.used(state)
	var taken: Array = []   # provenance des intrants : l'entreprise qui lance la production d'abord, puis les autres
	for i in needs:
		for f in StockRules.take(state, str((i as Dictionary)["product"]), int((i as Dictionary)["qty"]), int(b["enterprise_id"]), int(b.parcel_id)):
			taken.append({"parcel": int(f.get("parcel", 0)), "product": str((i as Dictionary)["product"]), "eid": int((f as Dictionary)["eid"]), "qty": int((f as Dictionary)["qty"])})
	var previous_solar := state.solar_pool
	_energy_take(e_cost)
	line.g_paid = previous_solar - state.solar_pool
	line["taken"] = taken
	line["e_paid"] = e_cost
	line["running"] = true
	line["acc"] = 0
	line.erase("work_sub")
	return true


## Termine l'unité en cours : sorties déposées, commande décomptée (et retirée quand elle est finie), cycles et XP fractionnés.
func _complete_unit(b: Dictionary, li: int, done: Dictionary) -> void:
	var line: Dictionary = (b["lines"] as Array)[li]
	var q: Array = line["queue"]
	var order: Dictionary = q[0]
	var recipe: Dictionary = ProductionRules.order_recipe(_rs,b,order)
	var n: int = int(order.get("made", 0)) + 1
	var qu: int = ProductionRules.batch_units(recipe)
	for o in recipe["outputs"]:
		var amt: int = ProductionRules.floor_share(int((o as Dictionary)["qty"]), qu, n)
		if amt > 0:
			StockRules.deposit(state, int(b["enterprise_id"]), str((o as Dictionary)["product"]), amt, int(b.parcel_id))
	WorldRewards.progress(_rs,state,"produce",1,str(recipe.outputs[0].product))
	order["made"] = n
	line["running"] = false
	line["acc"] = 0
	line.erase("work_sub")
	line["e_paid"] = 0
	line.erase("taken")
	line.erase("excess_ceiling")
	var batches: Array = done["batches"]
	var key := Vector2i(int(b.id), li)
	var by_line: Dictionary = done.get_or_add("by_line", {})
	if not by_line.has(key):
		var batch := {"building_id": int(b.id), "type": str(b.type), "line":li, "units":0}
		batches.append(batch)
		by_line[key] = batch
	by_line[key].units += 1
	if state.society.has("cycle_credit"):
		line.cyc = int(line.get("cyc", 0)) + int(state.society.cycle_credit)
		state.society.erase("cycle_credit")
	line["cyc"] = int(line.get("cyc", 0)) + (1000000 * int(recipe.get("reference_cycles",1)) + qu - 1) / qu   # un lot de référence = un « cycle » (XP, statistiques)
	while int(line["cyc"]) >= 1000000:
		line["cyc"] = int(line["cyc"]) - 1000000
		b["cycles"] = int(b.get("cycles", 0)) + 1
		done["cycles"] = int(done["cycles"]) + 1
	if int(order["left"]) > 0:
		order["left"] = int(order["left"]) - 1
		if int(order["left"]) <= 0:
			(done["orders_done"] as Array).append({"building_id": int(b["id"]), "type": str(b["type"]), "recipe": int(order["recipe"]), "units": n})
			q.pop_front()
	elif q.size() > 1:
		q.pop_front()   # production continue : cède la place à la commande suivante


## Démarre (paie) la première unité d'une ligne si elle peut tourner ; sans effet sur une ligne en cours.
func _try_start(b: Dictionary, li: int) -> void:
	var line: Dictionary = (b["lines"] as Array)[li]
	if not bool(line["running"]) and not (line["queue"] as Array).is_empty() and not state.team_of_line(int(b["id"]), li).is_empty():
		_pay_unit(b, li)
	_sync_building(b)


func _start_all(b: Dictionary) -> void:
	if int(b.get("upgrade_to", 0)) > 0:
		return
	var lines: Array = b["lines"]
	for li in lines.size():
		if not bool((lines[li] as Dictionary)["running"]):
			_try_start(b, li)


## Champs agrégés (compatibilité) : running = une ligne tourne ; progress = avancement (‰) de l'unité en cours de la ligne 0.
func _sync_building(b: Dictionary) -> void:
	var any: bool = false
	for ln in b["lines"]:
		if bool((ln as Dictionary)["running"]):
			any = true
	b["running"] = any
	b["progress"] = line_progress_permille(b, 0) if not b.lines.is_empty() else 0


## Avancement (0..1000) de l'unité en cours sur une ligne.
func line_progress_permille(b: Dictionary, li: int) -> int:
	return ProductionRules.unit_progress_permille(_rs, b, li)


## Arrêt de la commande en tête : rend les intrants de l'unité EN COURS et l'énergie de tout ce qui ne sera pas produit. Les unités déjà
## produites restent en stock. Renvoie l'énergie revenue dans la réserve ; l'appelant retire ensuite la commande.
func _refund_line(b: Dictionary, li: int) -> int:
	b.lines[li].erase("work_remainder")
	b.lines[li].erase("legacy_elapsed_ms")
	var line: Dictionary = (b["lines"] as Array)[li]
	var order: Dictionary = line.queue[0] if not line.queue.is_empty() else {}
	var solar := int(order.get("solar_paid", 0)) * int(order.get("left", 0)) / maxi(1, int(order.get("qty0", 1))) if order.has("energy_paid") else int(line.get("g_paid", 0))
	var back := _energy_give(EnergyRules.line_refund(line), solar)
	line.erase("g_paid")
	if bool(line["running"]) and not (line["queue"] as Array).is_empty():
		for t in line.get("taken", []):   # chaque intrant retourne à l'entrepôt d'où il a été pris
			StockRules.deposit(state, int((t as Dictionary)["eid"]), str((t as Dictionary)["product"]), int((t as Dictionary)["qty"]), int(t.get("parcel", 0)))
	line.erase("taken")
	line.erase("excess_ceiling")
	line["e_paid"] = 0
	line["running"] = false
	line["acc"] = 0
	line.erase("work_sub")
	return back


## Appelé uniquement avec le crédit d'une vente déjà validée.
func _sale_xp(gross: int) -> Array:
	var result := _gain_xp(_rs.xp_for_sale(gross, state.society))
	if gross > 0 and int(state.society.get("sales_total",0)) == gross and not state.society.get("first_sale_reported", false):
		state.society.first_sale_reported = true
		result.append(GameEvent.make("FirstSaleReceived", {}, state.tick))
	return result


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
	_saved_cash_commands.clear()
	_results_by_command.clear()
	state = GameState.new()
	if save_path != "" and FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	return CommandResult.ok([GameEvent.make("GameReset", {}, state.tick)])


func _new_enterprise(family: String) -> Dictionary:
	var e: Dictionary = {
		"id": state.next_enterprise_id,
		"name": str(state.society.name),
		"family": family,
		"hq": GameState._hq_from({}),
	}
	state.next_enterprise_id += 1
	state.enterprises.append(e)
	StockRules.adopt_unassigned(state, int(e["id"]))   # l'entreprise a son entrepôt dès sa création
	return e


# --- Sauvegarde ------------------------------------------------------------------

func _save(overrides: Dictionary = {}) -> bool:
	if save_path == "":
		return true
	if not load_error.is_empty():
		return false
	var temp := save_path + ".tmp"
	var f: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		push_warning("Sauvegarde impossible : " + save_path)
		return false
	var snapshot_data := state.to_dict()
	snapshot_data.merge(overrides, true)
	var data := {"version": SAVE_VERSION, "world_seed": _seed, "state": snapshot_data}
	if _world.has("retired"):
		data["retired"] = _world.retired
	f.store_string(JSON.stringify(data))
	f.flush()
	var err := f.get_error()
	f.close()
	if err != OK or DirAccess.rename_absolute(temp, save_path) != OK:
		push_error("Écriture incomplète de la sauvegarde")
		return false
	return true


## Dernier instant enregistré = coupure locale. La sauvegarde antérieure ne
## persistait que les heures entières. Le rattrapage ultérieur part de last_seen.
func _migrate_local_clock() -> void:
	const OLD_HOUR := 150000
	var shift := state.tick * (GameTime.HOUR_MS - OLD_HOUR)
	var works := state.buildings.duplicate()
	for plot: Dictionary in state.parcel_development.values():
		works.append(plot)
		works.append_array(plot.services.values())
	for task: Dictionary in works:
		if int(task.get("upgrade_to", 0)) > 0:
			task.work_left_ms = int(task.upgrade_left) * OLD_HOUR
			task.upgrade_left = (int(task.work_left_ms) + GameTime.HOUR_MS - 1) / GameTime.HOUR_MS
	for b: Dictionary in state.buildings:
		for line: Dictionary in b.lines:
			for order: Dictionary in line.queue:
				order.legacy_tick_ms = OLD_HOUR
			if not line.get("sale", {}).is_empty():
				line.sale.legacy_tick_ms = OLD_HOUR
	for bid: Dictionary in state.society.get("land_bids", {}).values():
		bid.end_ms = int(bid.end_ms) + shift
		if bid.has("original_end_ms"):
			bid.original_end_ms = int(bid.original_end_ms) + shift
	for listing: Dictionary in state.listings:
		if listing.seller == "player":
			GameTime.schedule(state, listing, "expires", maxi(0, int(listing.expires) - state.tick) * OLD_HOUR)
	for deal: Dictionary in _deals():
		if deal.status == "active":
			GameTime.schedule(state, deal, "next", maxi(0, int(deal.next) - state.tick) * OLD_HOUR)
	var boost: Dictionary = state.society.get("gift_boost", {})
	if int(boost.get("end",0)) > state.tick:
		GameTime.schedule(state, boost, "end", (int(boost.end) - state.tick) * OLD_HOUR)
	for employee: Dictionary in state.employees:
		var training: Dictionary = employee.get("training", {})
		if not training.is_empty():
			GameTime.schedule(state, training, "end", maxi(0, int(training.end) - state.tick) * OLD_HOUR)


func _load() -> void:
	if save_path == "" or not FileAccess.file_exists(save_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		load_error = "Sauvegarde illisible."
		return
	var d: Dictionary = parsed
	var version: int = int(d.get("version", 0))
	if version < 1 or version > SAVE_VERSION or int(d.get("world_seed", -1)) != _seed:
		load_error = "Version ou graine de sauvegarde incompatible."
		return
	if not d.get("state") is Dictionary:
		load_error = "État de partie illisible."
		return
	if version < 4 and _world.has("atlas_version"):
		load_error = ParcelAtlas.legacy_collision(_seed)
		if not load_error.is_empty():
			return
	var loaded: GameState = GameState.from_dict(d.get("state", {}))
	if not loaded.migration_error.is_empty():
		load_error = loaded.migration_error
		return
	var legacy_clock: bool = not d.get("state", {}).has("phase_ms")
	var clean_deals := DealRules.unique(loaded.society.get("deals", []))
	var legacy_deals: bool = clean_deals.size() != loaded.society.get("deals", []).size()
	if legacy_deals:
		loaded.society.deals = clean_deals
	var legacy_investments: bool = not d.state.has("investment_schema")
	var legacy_ew072 := int(d.state.get("energy_schema", 0)) == 0 or int(d.state.get("appearance_schema", 0)) == 0
	var migrate := version < SAVE_VERSION or legacy_clock or legacy_deals or legacy_investments or legacy_ew072
	if migrate:
		var digest := FileAccess.get_sha256(save_path)
		var backup := save_path + (".pre-ew045" if version < SAVE_VERSION else (".pre-ew066" if legacy_clock else ".pre-ew071"))
		if version == SAVE_VERSION and not legacy_clock and not legacy_investments:
			backup = save_path + (".pre-ew072-contracts" if legacy_deals else ".pre-ew072")
		if FileAccess.file_exists(backup) and FileAccess.get_sha256(backup) != digest:
			backup += "." + digest
		if not FileAccess.file_exists(backup):
			var source := ProjectSettings.globalize_path(save_path)
			if DirAccess.copy_absolute(source, ProjectSettings.globalize_path(backup)) != OK:
				load_error = "Copie de restauration impossible"
				return
		if FileAccess.get_sha256(backup) != FileAccess.get_sha256(save_path):
			load_error = "La copie de restauration diffère de la sauvegarde"
			return
	var protected_ids := loaded.owners.duplicate()
	for key in loaded.society.get("land_bids", {}):
		protected_ids[int(key)] = true
	if _world.has("atlas_version"):
		var retired: Variant = d.get("retired")
		if not d.has("retired"):
			retired = ParcelAtlas.retire_free(protected_ids)
		if not retired is Array or not ParcelAtlas.valid_plan(retired, ParcelAtlas.HISTORICAL_COUNT - retired.size()):
			load_error = "Réduction régionale de la sauvegarde invalide."
			return
		_set_world(ParcelAtlas.world(_seed, retired))
	for pid in protected_ids:
		if not _parcels.has(int(pid)):
			load_error = "Identifiant de parcelle inconnu : %s" % pid
			return
	state = loaded
	restore_holding()
	if version < 3:
		_migrate_production()
	_drop_continuous_orders()
	if legacy_clock:
		_migrate_local_clock()
	if state.has_society():
		var has_npc: bool = false
		for l in state.listings:
			has_npc = has_npc or str((l as Dictionary)["seller"]) == "npc"
		if not has_npc and not state.society.has("junior_market_v1"):
			_refresh_npc_listings()
			_save()
		elif npc_employee_market and not state.society.has("junior_market_v1"):
			_add_junior_offers()
			_save()

	if migrate or (_world.has("retired") and not d.has("retired")):
		if not _save():
			load_error = "Impossible d’enregistrer la migration de la sauvegarde."


## La production « en continu » n'existe plus (le joueur démarre une quantité) : les anciennes sont arrêtées, les unités déjà
## produites restent en stock et l'unité en cours rend ses intrants. Idempotent.
func _drop_continuous_orders() -> void:
	for bv in state.buildings:
		var b: Dictionary = bv
		for li in (b["lines"] as Array).size():
			var q: Array = ((b["lines"] as Array)[li] as Dictionary)["queue"]
			if q.is_empty():
				continue
			if int((q[0] as Dictionary)["left"]) < 0:
				_refund_line(b, li)
			var kept: Array = []
			for o in q:
				if int((o as Dictionary)["left"]) >= 0:
					kept.append(o)
			if kept.size() != q.size():
				q.clear()
				q.append_array(kept)
		_sync_building(b)


func _apply_site_effects(b: Dictionary, parcel: Dictionary, family: String) -> void:
	b.effects = {} if b.type == EnergyRules.PLANT else _rs.site_effects(parcel, family)
	b.favored = not b.effects.is_empty()


func restore_activity_sites() -> void:
	for b: Dictionary in state.buildings:
		_apply_site_effects(b, _parcels.get(int(b.parcel_id), {}), str(_rs.building(str(b.type)).family))


## Migration des anciennes sauvegardes (idempotente : charger deux fois donne le même état).
## - inventaire global -> entrepôt de l'entreprise de la famille du produit, sinon de la plus ancienne ; sans entreprise,
##   le stock reste en réserve (clé 0) jusqu'à la première création. Quantités historiques conservées, même au-delà d'un plafond ;
## - énergie par parcelle -> réserve commune : somme des soldes valides, bornée par la somme des plafonds ;
## - annonces et rayons déjà engagés -> provenance = entrepôt par défaut du produit ; cycles en cours et files conservés.
func restore_holding() -> void:
	_saved_cash_commands.clear()
	if dedupe_commands:
		for entry: Dictionary in state.cash_entries:
			if entry.has("command_id"):
				_saved_cash_commands[entry.command_id] = entry.fingerprint
	if state.has_society() and not state.society.has("cash_since_ms"):
		state.society.cash_since_ms = roundi(Time.get_unix_time_from_system() * 1000)
	restore_activity_sites()
	for e in state.enterprises:
		if not state.stocks.has(int((e as Dictionary)["id"])):
			state.stocks[int((e as Dictionary)["id"])] = {}
	StockRules.migrate_inventory(_rs, state)
	EnergyRules.migrate_pool(_rs, state)
	for l in state.listings:
		var ld: Dictionary = l
		if str(ld["seller"]) == "player" and str(ld["kind"]) == "product" and (ld.get("src", []) as Array).is_empty() and int(ld["qty"]) > 0:
			ld["src"] = [{"parcel": 0, "eid": StockRules.default_enterprise(_rs, state, str(ld["product"])), "qty": int(ld["qty"])}]
	for bv in state.buildings:
		for ln in (bv as Dictionary)["lines"]:
			var sale: Dictionary = (ln as Dictionary).get("sale", {})
			if not sale.is_empty() and (sale.get("src", []) as Array).is_empty() and int(sale["left"]) > 0:
				sale["src"] = [{"parcel": 0, "eid": int((bv as Dictionary)["enterprise_id"]), "qty": int(sale["left"])}]
	StockRules.prune(state)


## Sauvegardes v1-v2 : la production comptait des cycles entiers (progress en heures, left en cycles).
## - cycle en cours : les unités déjà « faites » (progress × lot / cycle_hours, arrondi vers le bas) sont créditées au stock de l'entreprise
##   ; les intrants du reste du cycle sont rendus au prorata (arrondi vers le haut pour l'unité en cours : rien n'est perdu) ;
## - commande de n cycles -> n × lot unités ; en continu reste en continu ; files, affectations et progression des autres lignes conservées.
func _migrate_production() -> void:
	for bv in state.buildings:
		var b: Dictionary = bv
		if _rs.is_sales(_rs.building(str(b["type"]))):
			continue
		for ln in b["lines"]:
			var line: Dictionary = ln
			var q: Array = line["queue"]
			var hours: int = int(line.get("legacy_progress", 0))
			line.erase("legacy_progress")
			line["acc"] = 0
			line.erase("work_sub")
			line["cyc"] = 0
			line["e_paid"] = 0
			if q.is_empty():
				line["running"] = false
				line.erase("taken")
				line.erase("excess_ceiling")
				continue
			var order: Dictionary = q[0]
			var recipe: Dictionary = ProductionRules.order_recipe(_rs,b,order)
			var qu: int = ProductionRules.batch_units(recipe)
			var cyc_h: int = maxi(int(recipe["cycle_hours"]), 1)
			if bool(line.get("running", false)):
				var done_u: int = clampi(hours * qu / cyc_h, 0, qu)
				var kept: int = 0
				for o in recipe["outputs"]:   # unités déjà terminées : créditées
					var amt: int = done_u * int((o as Dictionary)["qty"]) / qu   # total cumulé des unités déjà faites
					if amt > 0:
						StockRules.deposit(state, int(b["enterprise_id"]), str((o as Dictionary)["product"]), amt, int(b.parcel_id))
				kept = done_u
				for t in line.get("taken", []):   # intrants du cycle : la part consommée par les unités faites est gardée, le reste rendu
					var tq: int = int((t as Dictionary)["qty"])
					var back: int = tq - tq * kept / qu
					if back > 0:
						StockRules.deposit(state, int((t as Dictionary)["eid"]), str((t as Dictionary)["product"]), back, int(t.get("parcel", 0)))
				var fam: String = str(_rs.building(str(b["type"]))["family"])
				_energy_give(_rs.energy_cycle_cost(fam, recipe) * 1000 * (qu - kept) / qu)
				if int(order["left"]) > 0:   # le cycle en cours est compté dans left : il reste (left − 1) cycles complets + la part non faite
					order["left"] = (int(order["left"]) - 1) * qu + (qu - kept)
					order["qty0"] = int(order["left"]) + kept
					order["made"] = kept
				else:
					order["made"] = 0
			elif int(order["left"]) > 0:
				order["left"] = int(order["left"]) * qu
				order["qty0"] = int(order["left"])
				order["made"] = 0
			line["running"] = false
			line.erase("taken")
			line.erase("excess_ceiling")
			for k in range(1, q.size()):   # commandes suivantes : cycles -> unités
				var o2: Dictionary = q[k]
				if int(o2["left"]) > 0:
					var r2: Dictionary = ProductionRules.order_recipe(_rs,b,o2)
					o2["left"] = int(o2["left"]) * ProductionRules.batch_units(r2)
					o2["qty0"] = int(o2["left"])
					o2["made"] = 0
		_sync_building(b)


# --- Formation des employés -----------------------------------------------------------------------

## Lance la formation d'une compétence : validation (propriété, disponibilité, plafond, fonds), puis encaissement unique.
## Pendant la formation, l'employé est retiré de son poste (contribution suspendue) ; il y revient à la fin si c'est encore valide.
func _train_employee(payload: Dictionary) -> CommandResult:
	if not state.has_society():
		return CommandResult.rejected("no_society")
	var e: Dictionary = state.employee(int(payload.get("employee_id", -1)))
	if e.is_empty():
		return CommandResult.rejected("unknown_employee")   # inclut les employés mis en vente : ils ne sont plus à nous
	var busy := _production_lock(e)
	if busy != null:
		return busy
	var skill: String = str(payload.get("skill", ""))
	var block: String = EmployeeRules.training_block(_rs, e, skill)
	if block != "":
		return CommandResult.rejected(block)
	var cost: int = EmployeeRules.training_cost_cents(_rs, e)
	if state.cash() < cost:
		return CommandResult.rejected("insufficient_funds")
	record_cash(-cost, "Formation", str(e.name), {"skill": _rs.family_name(skill)})
	var from_level: int = int((e["skills"] as Dictionary)[skill])
	e["training"] = {"skill": skill, "from": from_level, "to": from_level + 1, "start": state.tick, "cost": cost,
		"assigned": int(e.get("assigned", 0)), "line": int(e.get("line", 0)), "enterprise": int(e.get("enterprise", 0))}
	GameTime.schedule(state, e.training, "end", _rs.training_minutes() * GameTime.MINUTE_MS)
	var bid: int = int(e.get("assigned", 0))
	e["assigned"] = 0
	e["line"] = 0
	e["enterprise"] = 0
	for b in state.buildings:
		if int((b as Dictionary)["id"]) == bid:
			_start_all(b)
	_save()
	return CommandResult.ok([GameEvent.make("TrainingStarted", {"employee_id": int(e["id"]), "skill": skill, "end": int(e.training.end), "end_ms": int(e.training.end_ms), "cost": cost}, state.tick),
		GameEvent.make("CashChanged", {"cash": state.cash()}, state.tick)])


## Fin des formations arrivées à échéance : +1 exactement, une seule fois (la formation est effacée dans le même geste).
func _tick_training() -> void:
	for ev in state.employees:
		var e: Dictionary = ev
		var t: Dictionary = e.get("training", {})
		if t.is_empty() or not GameTime.due(state, t, "end"):
			continue
		var skill: String = str(t["skill"])
		(e["skills"] as Dictionary)[skill] = mini(int((e["skills"] as Dictionary)[skill]) + 1, EmployeeRules.skill_max(_rs))
		e["train_level"] = int(e.get("train_level", 1)) + 1
		e["training"] = {}
		var bid: int = int(t.get("assigned", 0))
		if bid != 0:
			var target: Dictionary = {}
			for b in state.buildings:
				if int((b as Dictionary)["id"]) == bid:
					target = b
			var taken: int = 0
			for x in state.employees:
				if int((x as Dictionary)["assigned"]) == bid and int((x as Dictionary)["id"]) != int(e["id"]):
					taken += 1
			if not target.is_empty() and int(t["line"]) < (target["lines"] as Array).size() and taken < _rs.staff_slots(int(target["level"])):
				e["assigned"] = bid
				e["line"] = int(t["line"])
				_start_all(target)
		var eid: int = int(t.get("enterprise", 0))
		if eid != 0 and EmployeeRules.is_manager(e) and not state.enterprise(eid).is_empty() and state.manager_of(eid).is_empty():
			e["enterprise"] = eid
		event_emitted.emit(GameEvent.make("TrainingDone", {"employee_id": int(e["id"]), "skill": skill, "level": int((e["skills"] as Dictionary)[skill])}, state.tick))
