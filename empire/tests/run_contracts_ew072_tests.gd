extends "res://empire/tests/run_multi_tests.gd"
## Recette EW-072, horloge déterministe et sociétés temporaires.
const Deals := preload("res://empire/core/game/deal_rules.gd")
const Economics := preload("res://empire/core/game/economic_content.gd")
const OFFER := {"partner_id":2,"role":"seller","product":"wheat","qty":20,"unit_cents":95,"recurrence":"daily"}

var a: LocalAuthority
var b: LocalAuthority


func _initialize() -> void:
	_rs = Ruleset.load_from_dir()
	_setup()
	_quota_cases()
	_setup()
	_recurrence()
	_setup()
	_refusals()
	_setup()
	_isolation()
	_setup()
	_solo_save()
	_setup()
	_overrides()
	_host.engines.clear()
	for message in _failures:
		printerr("ÉCHEC ",message)
	print("EW-072 C01–C10 · %d vérifications, %d échec(s)" % [_checks,_failures.size()])
	quit(0 if _failures.is_empty() else 1)


func _setup() -> void:
	if _host != null:
		_host.engines.clear()
	_host = WorldHost.new(_rs,2026)
	for i in [1,2,3]:
		_do(i,"FoundSociety",{"name":"Comptoir %d" % i,"family":"agriculture"})
		var pid := _pick(["H","G","F","E"], "agriculture", _host.owners_all.keys())
		_do(i,"AcquireParcel",{"parcel_id":pid})
		_do(i,"BuildBuilding",{"parcel_id":pid,"building_id":"field_wheat"})
		var engine: LocalAuthority = _host.engines[i]
		engine.state.society.deals = []
		engine.state.energy_pool = 100000
		engine.state.energy_ready = true
		StockRules.give(_rs,engine.state,"wheat",300)
	a = _host.engines[1]
	b = _host.engines[2]


func _reload() -> void:
	var fresh := WorldHost.new(_rs,2026)
	fresh.set_tick(_host.tick)
	for id in _host.holding_ids():
		var rows := HoldingCodec.to_rows(id,_host.engines[id].state)
		fresh.load_holding(JSON.parse_string(JSON.stringify(rows)))
	_host.engines.clear()
	_host = fresh
	a = fresh.engines[1]
	b = fresh.engines[2]


func _count(engine: LocalAuthority) -> Array:
	return [engine._count_deals("active"),engine._count_deals("proposed")]


func _quota_cases() -> void:
	check_eq(_count(a),[0,0],"A initial")
	check_eq(_count(b),[0,0],"B initial")
	var command := _do(1,"ProposeDeal",OFFER)
	check(_ok(command) and command.rows.size() == 2,"C01 création atomique")
	_reload()
	check_eq(_count(a),[0,1],"C01 A")
	check_eq(_count(b),[0,1],"C01 B")
	var other := OFFER.merged({"partner_id":1},true)
	check(_ok(_do(3,"ProposeDeal",other)),"C02 proposition entrante")
	var refused := _do(1,"ProposeDeal",OFFER)
	check_eq(_reason(refused),"deal_proposal_limit","C02 refus du joueur")
	check_eq(int(refused.result.deal_quota.proposed),2,"C02 compteur joueur")
	var peer := _do(2,"ProposeDeal",other)
	check_eq(_reason(peer),"peer_proposal_limit","C03 refus du partenaire")
	check(not peer.result.has("deal_quota"),"C03 aucun compteur privé")
	check(not _ok(_do(1,"CancelDeal",{"id":2,"withdraw":true})),"Seul l’expéditeur retire")
	check(_ok(_do(1,"CancelDeal",{"id":1,"withdraw":true})),"Retrait sortant")
	check_eq(b._deal(1).end_reason,"withdrawn","Retrait chez B")
	check(_ok(_do(1,"AnswerDeal",{"id":2,"accept":false})),"Refus entrant")
	for i in 5:
		var record := a._new_deal("buyer","Partenaire","wheat",10,95,"active","sim")
		GameTime.schedule(a.state,record,"next",24*GameTime.HOUR_MS)
	check_eq(_reason(_do(2,"ProposeDeal",other)),"peer_active_limit","C03 partenaire à cinq")
	check_eq(_reason(_do(1,"ProposeDeal",OFFER)),"deal_active_limit","C04 joueur à cinq")
	check(_ok(_do(1,"CancelDeal",{"id":3})),"C04 fin")
	check(_ok(_do(1,"ProposeDeal",OFFER)),"C04 place rendue")
	check_eq(_count(a),[4,1],"C04 totaux")


func _recurrence() -> void:
	_do(1,"ProposeDeal",OFFER)
	_do(1,"ProposeDeal",OFFER)
	var cash := _cash(1)
	var before := _stock(1,"wheat")
	var answer := {"id":1,"accept":true}
	var simulation := _host.process_command(2,{"type":"AnswerDeal","payload":answer})
	_host.revert(simulation.token)
	check_eq(_cash(1),cash,"C07 annulation du crédit")
	check_eq(_stock(1,"wheat"),before,"C07 annulation de la sortie")
	check_eq(_count(a),[0,2],"C07 annulation du statut")
	check(_ok(_do(2,"AnswerDeal",answer)),"C06 deux propositions en attente")
	check_eq(_count(b),[1,1],"C06 une active")
	check_eq(_cash(1)-cash,1900,"C06 première livraison")
	check_eq(a.state.energy_pool,99000,"C06 une énergie pour 20")
	check(not _ok(_do(2,"AnswerDeal",answer)),"C06 double réponse")
	_reload()
	for day in [1,2]:
		var advanced := _host.advance_to(24*day)
		_host.confirm(int(advanced.token))
		check_eq(_events(advanced,"DealDelivered",1).size(),1,"Une livraison à l’échéance")
		check_eq(int(a._deal(1).balance),1900*(day+1),"C06 bilan quotidien")
		check_eq(int(b._deal(1).balance),-1900*(day+1),"C06 bilan opposé")
		check_eq(int(a._deal(1).next),24*(day+1),"C06 prochaine livraison")
	check(_ok(_do(1,"CancelDeal",{"id":1})),"C06 résiliation")
	a.state.society.deals = []
	b.state.society.deals = []
	for kind: String in ["once","weekly"]:
		check(_ok(_do(1,"ProposeDeal",OFFER.merged({"recurrence":kind},true))),"C07 proposition "+kind)
		var d: Dictionary = a._deals().back()
		check(_ok(_do(2,"AnswerDeal",{"id":d.peer_deal,"accept":true})),"C07 première livraison "+kind)
		check_eq(int(d.delivered),20,"C07 un seul transfert "+kind)
		if kind == "once":
			check_eq(d.end_reason,"done","C07 fin immédiate")
		else:
			check_eq(int(d.next),216,"C07 un seul délai hebdomadaire")
			for day in 7:
				var next := _host.advance_to(_host.tick+24)
				_host.confirm(next.token)
			check_eq(int(d.delivered),40,"C07 une seule livraison à sept jours")


func _refusals() -> void:
	for bad: Array in [["product","energy","unknown_product"],["qty",0,"bad_qty"],["unit_cents",0,"bad_price"],["partner_id",99,"unknown_partner"]]:
		var payload := OFFER.duplicate()
		payload[bad[0]] = bad[1]
		check_eq(_reason(_do(1,"ProposeDeal",payload)),bad[2],"Motif "+bad[0])
	_do(1,"ProposeDeal",OFFER)
	var cash := b.state.cash()
	for engine: LocalAuthority in [a,b]:
		for i in 5:
			engine._new_deal("buyer","Actif","wheat",20,95,"active","sim")
		var limited := _do(2,"AnswerDeal",{"id":1,"accept":true})
		check_eq(_reason(limited),"peer_active_limit" if engine==a else "deal_active_limit","Revalidation des deux plafonds à l’acceptation")
		check(limited.rows.is_empty() and limited.events.is_empty(),"Refus sans livraison partielle")
		engine._deals().resize(1)
	for reason: String in ["peer_not_enough_stock","peer_no_energy","insufficient_funds","storage_full"]:
		StockRules.set_total(_rs,a.state,"wheat",0 if reason=="peer_not_enough_stock" else 300)
		a.state.energy_pool = 0 if reason == "peer_no_energy" else 100000
		b.state.society.cash = 0 if reason == "insufficient_funds" else cash
		StockRules.set_total(_rs,b.state,"wheat",StockRules.capacity(_rs,b.state) if reason=="storage_full" else 0)
		var out := _do(2,"AnswerDeal",{"id":1,"accept":true})
		check_eq(_reason(out),reason,"C08 "+reason)
		check(out.rows.is_empty() and out.events.is_empty(),"C08 refus sans mutation "+reason)
		check_eq(_count(a),[0,1],"C08 proposition conservée")
	StockRules.set_total(_rs,b.state,"wheat",0)
	check(_ok(_do(2,"AnswerDeal",{"id":1,"accept":true})),"C08 reprise")


func _isolation() -> void:
	_do(1,"ProposeDeal",OFFER)
	_do(1,"ProposeDeal",OFFER)
	for engine: LocalAuthority in [a,b]:
		engine._deal(1)["expires_ms"] = 30000
		for reason: String in ["done","withdrawn","refused","resigned"]:
			var d := engine._new_deal("seller","Ancien","wheat",10,95,"ended","sim")
			d.end_reason = reason
	var expired := _host.advance_partial([1],30000)
	_host.confirm(int(expired.token))
	check_eq(expired.rows.size(),2,"C05 expiration transactionnelle des deux côtés")
	check_eq(_count(a),[0,1],"C05 expiration A")
	check_eq(_count(b),[0,1],"C05 expiration B")
	check_eq(b._deal(1).end_reason,"expired","C05 miroir expiré")
	a._deals().append(a._deal(2).duplicate(true))
	_reload()
	check_eq(_count(a),[0,1],"C05 copie locale dupliquée")
	check_eq(_host.view(1).society.deals.filter(func(d): return d.status=="proposed").size(),1,"C05 une proposition visible")
	b._deal(2).qty = 456
	check_eq(_reason(_do(2,"AnswerDeal",{"id":2,"accept":true})),"deal_review","C05 transfert divergent bloqué")
	b._deal(2).qty = 20
	check(_ok(_do(2,"AnswerDeal",{"id":2,"accept":true})), "C05 activation après réparation")
	_reload()
	check_eq(_count(a),[1,0],"C05 contrat toujours actif après reprise")
	check_eq(int(a._deal(2).delivered),20,"C05 une livraison après dédoublonnage")


func _solo_save() -> void:
	var solo := LocalAuthority.new()
	var path := "user://ew072-contracts-%d.json" % Time.get_ticks_usec()
	solo.start(_rs,2026)
	solo.state = a.state
	solo.save_path = path
	var partner := solo._new_deal("seller","Contact","wheat",20,95,"proposed","sim")
	solo._deals().append(partner.duplicate(true))
	check(solo._save(),"C05 ancienne sauvegarde solo")
	var next := LocalAuthority.new()
	next.start(_rs,2026,path)
	check_eq(next._deals().size(),1,"C05 migration du miroir")
	check(FileAccess.file_exists(path+".pre-ew072-contracts"),"C05 sauvegarde avant migration")
	var answer := GameCommand.make("AnswerDeal",{"id":partner.id,"accept":true})
	var cash := next.state.cash()
	next.save_path = path+"/impossible"
	check_eq(next.submit(answer).reason_code,"save_failed","C07 échec local")
	check_eq(next.state.cash(),cash,"C07 aucune écriture locale partielle")
	next.save_path = path
	check(next.submit(answer).accepted,"C07 reprise solo")
	var again := LocalAuthority.new()
	again.start(_rs,2026,path)
	var replay := again.submit(answer)
	check(replay.accepted and replay.replayed,"C07 reçu durable")
	check_eq(again.state.cash(),cash+1900,"C07 crédit non doublé")


func _overrides() -> void:
	var old := _rs.sales.duplicate(true)
	_rs.sales.deals.erase("max_active")
	check_eq(Deals.limits(_rs).max_active,5,"C10 clé absente")
	Economics.apply_economy(_rs,{"max_active":0,"max_proposals":1},23)
	_reload()
	check_eq(_reason(_do(1,"ProposeDeal",OFFER)),"deal_active_limit","C10 zéro volontaire")
	Economics.apply_economy(_rs,{"max_active":3,"max_proposals":1},24)
	check_eq(_host.view(1).society.deal_limits,{"max_active":3,"max_proposals":1},"C10 limites de l’instantané")
	check(_ok(_do(1,"ProposeDeal",OFFER)),"C09 dernière place")
	check_eq(_reason(_do(1,"ProposeDeal",OFFER)),"deal_proposal_limit","C09 place déjà prise")
	_rs.sales.deals.max_proposals = null
	check_eq(_reason(_do(1,"ProposeDeal",OFFER)),"deal_rules_unavailable","C10 configuration invalide")
	_rs.sales = old
