extends RefCounted

const Rules = preload("res://empire/core/game/parcel_auction.gd")
const Exchange = preload("res://empire/server/parcel_exchange.gd")
var host: WorldHost
var rs: Ruleset
var now := 0
var trace: FileAccess

func _init(data: Ruleset, world := {}, journal: FileAccess = null) -> void:
	rs = data
	host = WorldHost.new(rs,2026,world)
	for hid in [1,2,3]:
		act(hid,"FoundSociety",{"name":["","Azelnor","Atlas","Boréal"][hid],"family":"agriculture"})
		st(hid).society.level = 30
		st(hid).society.cash = 24000000
	trace = journal

# Traces facultatives limitées aux trois sociétés synthétiques du banc de test.
func _snapshot() -> Array:
	var accounts := []
	if trace != null:
		for hid in [1,2,3]:
			var data := st(hid).to_dict()
			data.erase("market")
			data.capacity = StockRules.capacity(rs,st(hid))
			accounts.append(data)
	return accounts

func _record(kind: String, hid: int, payload: Dictionary, result: Dictionary, before: Array) -> void:
	if trace != null:
		trace.store_line(JSON.stringify({"command":kind,"actor":hid,"payload":payload,"result":result,
			"time_ms":now,"before":before,"after":_snapshot()}))

func st(hid: int) -> GameState:
	return host.engines[hid].state

func act(hid: int, kind: String, payload: Dictionary) -> Dictionary:
	var before := _snapshot()
	var out := host.process_command(hid,{"type":kind,"payload":payload},now)
	host.confirm(out.token)
	_record(kind,hid,payload,out.result,before)
	return out.result

func give(hid: int, pid: int, level := 5, sites := 1, services := 0) -> void:
	var state := st(hid)
	state.owners[pid] = state.company_id()
	var plot := GameState.Land.fresh()
	plot.level = level
	plot.epoch = pid
	state.parcel_development[str(pid)] = plot
	for i in services:
		plot.services[["management","warehouse","logistics"][i]] = {"level":2 if level == 7 and i < 2 else 1,"slot":i,"upgrade_to":0,"upgrade_left":0}
	for i in sites:
		var kind: String = ["field_wheat","orchard","supermarket"][i]
		var result := act(hid,"BuildBuilding",{"parcel_id":pid,"slot":i,"building_id":kind})
		assert(result.accepted,str(result))
		var b := state.building_on(pid,i)
		if level == 7:
			b.level = 3 if i == 0 else 2
			while b.lines.size() < rs.lines_for(rs.building(kind),int(b.level)):
				b.lines.append({"queue":[],"acc":0,"running":false,"e_paid":0,"cyc":0})
	host._rebuild_owners()

func publish(hid: int, pid: int, price := 80000) -> Dictionary:
	return act(hid,"PublishParcelSale",{"parcel_id":pid,"price_cents":price,"confirmed":true,"quote":Rules.preview(rs,st(hid),pid).quote})

func sale(pid: int) -> Dictionary:
	return Exchange.current(host,pid)

func payload(hid: int, pid: int, amount := -1) -> Dictionary:
	var q := Rules.quote(rs,st(hid),host.engines[hid]._parcels[pid],sale(pid))
	return Rules.bid_payload(sale(pid),q,amount if amount >= 0 else int(q.minimum))

func bid(hid: int, pid: int, amount := -1) -> Dictionary:
	return act(hid,"BidParcelSale",payload(hid,pid,amount))

func withdraw(hid: int, pid: int) -> Dictionary:
	return act(hid,"WithdrawParcelSale",{"parcel_id":pid,"sale_id":sale(pid).id,"version":sale(pid).version})

func expire(pid: int) -> Dictionary:
	# La durée de référence reste en millisecondes réelles. Un tick de recette
	# franchit la première échéance sans simuler 576 h de production annexe.
	var before := _snapshot()
	host.tick_milliseconds = ceili(float(sale(pid).end_ms)/(host.tick+1))
	var batch := host.advance_to(host.tick+1)
	host.confirm(batch.token)
	now = host.tick * host.tick_milliseconds
	_record("Settlement",0,{"parcel_id":pid},{"events":batch.events},before)
	return batch
