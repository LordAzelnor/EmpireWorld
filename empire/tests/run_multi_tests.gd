extends SceneTree
## Tests headless du monde partagé (WorldHost) : deux sociétés, parcelle unique, annonce publique, achat entre joueurs, course sur le dernier lot,
## annulation d'une transaction (revert), aller-retour des lignes SQL (HoldingCodec), échéances.
##   godot --headless --path . --script res://empire/tests/run_multi_tests.gd
## Code de sortie 0 = tout est vert.

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0
var _rs: Ruleset
var _host: WorldHost


func check(c: bool, m: String) -> void:
	_checks += 1
	if not c:
		_failures.append(m)


func check_eq(actual: Variant, expected: Variant, m: String) -> void:
	check(actual == expected, "%s (obtenu %s, attendu %s)" % [m, str(actual), str(expected)])


func _initialize() -> void:
	_rs = Ruleset.load_from_dir()
	_host = WorldHost.new(_rs, 2026)
	test_shared_world()
	test_codec_roundtrip()
	test_revert()
	test_catchup_and_deadlines()
	test_employee_market()
	test_junior_rotation()
	test_recruitment_office()
	test_bilateral_contracts()
	print("--------------------------------")
	if _failures.is_empty():
		print("OK : %d vérifications" % _checks)
		quit(0)
	else:
		for f in _failures:
			printerr("ECHEC : " + f)
		printerr("%d échec(s) sur %d vérifications" % [_failures.size(), _checks])
		quit(1)


func _pick(rarities: Array, family: String, skip: Array = []) -> int:
	for p in _host.world["parcels"]:
		var d: Dictionary = p
		if rarities.has(str(d["rarity"])) and str(d["family"]) == family and str(d["family2"]) == "" and not skip.has(int(d["id"])):
			return int(d["id"])
	return -1


func _do(hid: int, type: String, payload: Dictionary = {}) -> Dictionary:
	if type == "AcquireParcel" and not payload.has("price_cents"):
		var a: LocalAuthority = _host.engines[hid]
		payload.price_cents = a._rs.purchase_price(a._parcels[int(payload.parcel_id)], a.state.owned_count())
	var out: Dictionary = _host.process_command(hid, {"command_id": "t", "type": type, "payload": payload})
	_host.confirm(int(out["token"]))
	return out


func _reason(out: Dictionary) -> String:
	return str((out["result"] as Dictionary)["reason"])


func _ok(out: Dictionary) -> bool:
	return bool((out["result"] as Dictionary)["accepted"])


func _cash(hid: int) -> int:
	return (_host.engines[hid] as LocalAuthority).state.cash()


func _stock(hid: int, pid: String) -> int:
	return (_host.engines[hid] as LocalAuthority).state.stock(pid)


func _events(out: Dictionary, type: String, holding: int) -> Array:
	var r: Array = []
	for e in out["events"]:
		if str((e as Dictionary)["type"]) == type and int((e as Dictionary)["holding_id"]) == holding:
			r.append(e)
	return r


func test_shared_world() -> void:
	var cheap: Array = ["E", "F", "G", "H"]
	var pa: int = _pick(cheap, "agriculture")
	var pb: int = _pick(cheap, "agriculture", [pa])
	check(_ok(_do(1, "FoundSociety", {"name": "Alpha", "family": "agriculture"})), "A fonde sa société")
	check(_ok(_do(2, "FoundSociety", {"name": "Beta", "family": "agriculture"})), "B fonde sa société")
	check(_ok(_do(3, "FoundSociety", {"name": "Gamma", "family": "agriculture"})), "C fonde sa société")
	check_eq(_cash(1), 1000000, "capital de A")

	# Une parcelle n'a qu'un propriétaire
	var acq: Dictionary = _do(1, "AcquireParcel", {"parcel_id": pa})
	check(_ok(acq), "A acquiert une parcelle")
	check_eq(_events(acq, "ParcelOwnerChanged", 0).size(), 1, "événement public : la parcelle change de propriétaire")
	var denied: Dictionary = _do(2, "AcquireParcel", {"parcel_id": pa})
	check_eq(_reason(denied), "parcel_taken", "B ne peut pas acquérir la parcelle de A")
	check_eq(_cash(2), 1000000, "B refusé : aucun débit")
	check(denied["rows"].is_empty(), "un refus ne produit aucune ligne à écrire")
	check(_ok(_do(2, "AcquireParcel", {"parcel_id": pb})), "B acquiert une autre parcelle")
	var vb: Dictionary = _host.view(2)
	var scene := GameState.from_dict(JSON.parse_string(JSON.stringify(vb)))
	var display: Dictionary = scene.world_owners[pa].display
	check(display.size()==3 and display.has("level") and display.has("sites") and display.has("pads"),"visite publique après le trajet réseau")
	check(not _host.owners_all[pa].has("display"),"les propriétaires partagés restent inchangés")
	check(display.sites.is_empty() and display.pads.is_empty(), "pas de bâtiment inventé sur un terrain nu")
	check(not (vb["world_owners"] as Dictionary).is_empty(), "la vue de B connaît les propriétaires de parcelles")
	check_eq(int(((vb["world_owners"] as Dictionary)[str(pa)] as Dictionary)["holding"]), 1, "…dont A pour la parcelle de A")
	var wps: Array = vb["world_players"]
	var wp_ids: Array = []
	for wpe in wps:
		wp_ids.append(int((wpe as Dictionary)["id"]))
	check_eq(wp_ids, [1, 3], "la vue de B liste les AUTRES joueurs (A et C), pas B lui-même")
	var wa: Dictionary = wps[0]
	check(not bool(wa["is_player"]) and not bool(wa["simulated"]), "profil public : joueur réel (ni « toi », ni simulé)")
	check_eq(int(wa["parcels"]), 1, "profil public de A : sa parcelle comptée")
	check(int(wa["level"]) >= 1 and int(wa["wealth"]) > 0 and str(wa["name"]) != "", "profil public : nom, niveau, fortune")
	check(not wa.has("cash") and not wa.has("stock") and not wa.has("employees"), "profil public : aucune donnée privée détaillée")
	check_eq(GameState.from_dict(vb).world_players.size(), 2, "le client relit les profils publics")
	check(not JSON.stringify(_host.engines[2].state.to_dict()).contains("world_players"), "jamais écrit dans la sauvegarde d'une société")

	# Production chez A
	check(_ok(_do(1, "BuildBuilding", {"parcel_id": pa, "building_id": "field_wheat"})), "A construit un champ de blé")
	var bid: int = int((_host.engines[1] as LocalAuthority).state.building_on(pa)["id"])
	check(_ok(_do(1, "AssignEmployee", {"employee_id": 1000000, "building_id": bid})), "A affecte son employé")
	check(_ok(_do(1, "StartProduction", {"parcel_id": pa, "line": 0, "recipe": 0, "count": 100})), "A lance 100 blés à la main")
	var active_view := GameState.from_dict(JSON.parse_string(JSON.stringify(_host.view(2))))
	var public_field: Dictionary = active_view.world_owners[pa].display
	check_eq(public_field.sites.size(), 1, "le visiteur voit un seul champ")
	if public_field.sites.size() == 1:
		var field: Array = public_field.sites[0]
		check(field.size() == 3 and field[0] == "field_wheat" and int(field[1]) == 0 and int(field[2]) == 1,
			"le visiteur voit seulement le type, l’emplacement et le niveau du champ en production")
	check(not active_view.to_dict().has("world_owners"), "la sauvegarde privée exclut les données de visite")
	var dl: Array = _host.deadlines_of(1)
	check(dl.is_empty() or str((dl[0] as Dictionary)["kind"]) != "", "échéances calculables")
	var adv: Dictionary = _host.advance_to(_host.tick + 1)
	_host.confirm(int(adv["token"]))
	check(_stock(1, "wheat") >= 10, "une heure de jeu : A a produit au moins 10 blés (%d)" % _stock(1, "wheat"))
	check_eq(_stock(2, "wheat"), 0, "B n'a rien reçu de la production de A")
	check((adv["rows"] as Dictionary).has("1"), "le tick produit les lignes de A")
	check((adv["deadlines"] as Dictionary).has("1"), "…et ses échéances")
	var deadl: Array = adv["deadlines"]["1"]
	var has_prod: bool = false
	for d in deadl:
		has_prod = has_prod or str((d as Dictionary)["kind"]) == "production_unit"
	check(has_prod, "échéance de production enregistrée")

	# Mise en vente : l'annonce est publique, sans rien de privé
	var unit: int = 120   # prix doublé : les acheteurs PNJ ne s'en mêlent pas
	var stock_a0: int = _stock(1, "wheat")
	var listed: Dictionary = _do(1, "ListProduct", {"product": "wheat", "qty": 10, "unit_cents": unit})
	check(_ok(listed), "A met 10 blés en vente")
	check_eq(_stock(1, "wheat"), stock_a0 - 10, "les unités réservées quittent l'entrepôt de A")
	check_eq(_events(listed, "PublicListingUpserted", 0).size(), 1, "annonce publiée au marché")
	var pub: Dictionary = (_events(listed, "PublicListingUpserted", 0)[0] as Dictionary)["payload"]["listing"]
	check(not (pub as Dictionary).has("src"), "l'annonce publique ne révèle pas la provenance")
	var seen_b: Array = (_host.view(2)["foreign_listings"] as Array)
	check_eq(seen_b.size(), 1, "B voit l'annonce publique de A")
	check_eq(int((seen_b[0] as Dictionary)["id"]), TradeRules.view_id(1, int(pub["id"]) % TradeRules.VIEW_ID_BASE), "identifiant de vue = société × base + id local")
	check_eq((_host.view(1)["foreign_listings"] as Array).size(), 0, "A ne voit pas sa propre annonce parmi celles des autres")
	var lid: int = int((seen_b[0] as Dictionary)["id"])
	var local_lid: int = TradeRules.local_id(lid)

	# Seul A peut agir sur son entrepôt : B ne peut ni annuler ni retirer l'annonce de A
	check_eq(_reason(_do(2, "CancelListing", {"listing_id": local_lid})), "unknown_listing", "B ne peut pas annuler l'annonce de A (id local de A inconnu de B)")
	check_eq(_reason(_do(2, "CancelListing", {"listing_id": lid})), "unknown_listing", "…ni avec l'identifiant de vue")
	check_eq(_stock(1, "wheat"), stock_a0 - 10, "l'entrepôt de A est intact")

	# Refus explicites
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": lid})), "own_listing", "A ne peut pas acheter sa propre annonce")
	check_eq(_reason(_do(2, "BuyListing", {"listing_id": lid, "qty": 11})), "quantity_unavailable", "plus que le lot : refus explicite")
	var b_cash: int = _cash(2)
	var a_cash: int = _cash(1)
	var buy: Dictionary = _do(2, "BuyListing", {"listing_id": lid, "qty": 10})
	check(_ok(buy), "B achète le lot de A")
	check_eq(_cash(2), b_cash - 1212, "B débité de 10 × prix")
	check_eq(_cash(1), a_cash + 1188, "A crédité du net après commission")
	check_eq(_stock(2, "wheat"), 10, "B reçoit 10 blés dans son entrepôt")
	check_eq(int((_host.engines[1] as LocalAuthority).state.society["sales_total"]), 10 * unit, "chiffre d'affaires de A")
	check_eq(_events(buy, "ListingSold", 1).size(), 1, "A reçoit « ListingSold » (privé)")
	check_eq(_events(buy, "CashChanged", 1).size(), 1, "A reçoit son nouveau solde")
	check_eq(_events(buy, "ListingBought", 2).size(), 1, "B reçoit « ListingBought »")
	check_eq(_events(buy, "PublicListingRemoved", 0).size(), 1, "l'annonce disparaît du marché public")
	check_eq((buy["rows"] as Dictionary).size(), 2, "deux sociétés à écrire dans la même transaction")
	check_eq(_reason(_do(2, "BuyListing", {"listing_id": lid, "qty": 1})), "listing_gone", "le lot est parti : motif « listing_gone »")
	check_eq(_reason(_do(2, "ResetGame")), "unsupported_online", "ResetGame refusé en ligne")

	# Course sur le dernier lot : B et C visent la même annonce, une seule vente aboutit, le perdant garde son argent
	check(_ok(_do(1, "ListProduct", {"product": "wheat", "qty": 5, "unit_cents": unit})), "A republie un dernier lot")
	var last: int = int((_host.view(3)["foreign_listings"] as Array)[0]["id"])
	var b0: int = _cash(2)
	var c0: int = _cash(3)
	var rb: Dictionary = _do(2, "BuyListing", {"listing_id": last, "qty": 5})
	var rc: Dictionary = _do(3, "BuyListing", {"listing_id": last, "qty": 5})
	check(_ok(rb) != _ok(rc), "une seule des deux ventes aboutit")
	check_eq(_reason(rc), "listing_gone", "le perdant reçoit un motif explicite")
	check_eq(_cash(3), c0, "le perdant conserve son argent")
	check_eq(_cash(2), b0 - 606, "le gagnant est débité une seule fois")
	check_eq(_stock(3, "wheat"), 0, "le perdant ne reçoit rien")

	# Annulation : le reliquat retourne dans l'entrepôt d'origine
	var more: Dictionary = _host.advance_to(_host.tick + 1)
	_host.confirm(int(more["token"]))
	var st_a: GameState = (_host.engines[1] as LocalAuthority).state
	check(_ok(_do(1, "ListProduct", {"product": "wheat", "qty": 4, "unit_cents": unit})), "A publie 4 blés")
	var eid0: int = int(st_a.enterprises[0]["id"])
	var in_wh: int = StockRules.in_enterprise(st_a, eid0, "wheat")
	var mine: Dictionary = {}
	for l in st_a.listings:
		if str((l as Dictionary)["seller"]) == "player":
			mine = l
	check_eq(StockRules.src_total(mine["src"]), 4, "provenance des 4 unités conservée")
	var partial: Dictionary = _do(3, "BuyListing", {"listing_id": TradeRules.view_id(1, int(mine["id"])), "qty": 3})
	check(_ok(partial), "C achète 3 des 4 blés")
	check_eq(StockRules.src_total((st_a.listing(int(mine["id"])))["src"]), 1, "la provenance suit les unités restantes")
	check(_ok(_do(1, "CancelListing", {"listing_id": int(mine["id"])})), "A annule le reliquat")
	check_eq(StockRules.in_enterprise(st_a, eid0, "wheat"), in_wh + 1, "le reliquat revient dans le bon entrepôt")

	# Fonds insuffisants / propre annonce
	check(_ok(_do(1, "ListProduct", {"product": "wheat", "qty": 5, "unit_cents": 300})), "A publie à 3 $ pièce")
	var lid2: int = int((_host.view(3)["foreign_listings"] as Array)[0]["id"])
	(_host.engines[3] as LocalAuthority).state.society["cash"] = 100
	check_eq(_reason(_do(3, "BuyListing", {"listing_id": lid2})), "insufficient_funds", "fonds insuffisants")
	check_eq(_cash(3), 100, "…sans débit")
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": TradeRules.view_id(1, TradeRules.local_id(lid2))})), "own_listing", "on n'achète pas sa propre annonce")


func test_codec_roundtrip() -> void:
	for hid in _host.holding_ids():
		var st: GameState = (_host.engines[hid] as LocalAuthority).state
		st.empire_tokens = int(hid) * 47
		check_eq(_host.view(int(hid)).get("empire_tokens"), st.empire_tokens, "solde privé dans la vue autoritaire")
		var before: String = _norm(GameState.from_dict(st.to_dict()))   # forme normalisée (from_dict complète les champs absents)
		var rows: Dictionary = HoldingCodec.to_rows(int(hid), st)
		var json: Variant = JSON.parse_string(JSON.stringify(rows))   # aller-retour JSON comme sur le réseau (entiers devenus flottants)
		var after: String = _norm(HoldingCodec.from_rows(json))
		check(after == before, "aller-retour SQL de la société %d sans perte : %s" % [hid, _diff(JSON.parse_string(before), JSON.parse_string(after), "")])
		for s in rows["stocks"]:
			check(int((s as Dictionary)["qty"]) > 0, "aucune ligne de stock vide")


## Forme comparable : annonces triées par identifiant (leur ordre n'a pas de sens métier).
func _norm(st: GameState) -> String:
	var d: Dictionary = st.to_dict()
	(d["listings"] as Array).sort_custom(func(x: Variant, y: Variant) -> bool: return int((x as Dictionary)["id"]) < int((y as Dictionary)["id"]))
	return JSON.stringify(d)


func _diff(a: Variant, b: Variant, path: String) -> String:
	if typeof(a) == TYPE_DICTIONARY and typeof(b) == TYPE_DICTIONARY:
		for k in (a as Dictionary):
			if not (b as Dictionary).has(k):
				return "%s/%s absent" % [path, k]
			var d: String = _diff(a[k], b[k], "%s/%s" % [path, k])
			if d != "":
				return d
		for k in (b as Dictionary):
			if not (a as Dictionary).has(k):
				return "%s/%s en trop" % [path, k]
		return ""
	if typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY:
		if (a as Array).size() != (b as Array).size():
			return "%s taille %d/%d" % [path, (a as Array).size(), (b as Array).size()]
		for i in (a as Array).size():
			var d2: String = _diff(a[i], b[i], "%s[%d]" % [path, i])
			if d2 != "":
				return d2
		return ""
	return "" if a == b else "%s : %s != %s" % [path, str(a), str(b)]


func test_revert() -> void:
	var st: GameState = (_host.engines[1] as LocalAuthority).state
	var before: String = JSON.stringify(GameState.from_dict(st.to_dict()).to_dict())
	var cash0: int = _cash(1)
	var pa: int = _pick(["E", "F", "G", "H"], "agriculture", _host.owners_all.keys())
	var engine: LocalAuthority = _host.engines[1]
	var quote := engine._rs.purchase_price(engine._parcels[pa], engine.state.owned_count())
	var out: Dictionary = _host.process_command(1, {"command_id": "x", "type": "AcquireParcel", "payload": {"parcel_id": pa, "price_cents": quote}})
	check(_ok(out), "acquisition avant annulation")
	check(_cash(1) < cash0, "argent débité en mémoire")
	check(_host.owners_all.has(pa), "registre mis à jour")
	check(_host.revert(int(out["token"])), "annulation de la transaction")
	check_eq(JSON.stringify((_host.engines[1] as LocalAuthority).state.to_dict()), before, "état de A restitué à l'identique")
	check(not _host.owners_all.has(pa), "registre des parcelles restitué")
	check_eq(_cash(1), cash0, "argent restitué")
	var again: Dictionary = _do(1, "AcquireParcel", {"parcel_id": pa, "price_cents": quote})
	check(_ok(again), "la même commande, rejouée après annulation, s'applique (pas de résultat périmé en mémoire)")
	# une transaction à la fois
	var open: Dictionary = _host.process_command(1, {"command_id": "y", "type": "Ping", "payload": {}})
	check_eq(str(_host.process_command(1, {"command_id": "z", "type": "Ping", "payload": {}}).get("error", "")), "transaction_open", "pas de deuxième transaction avant confirmation")
	_host.confirm(int(open["token"]))


func test_catchup_and_deadlines() -> void:
	var t0: int = _host.tick
	var step1: Dictionary = _host.advance_to(t0 + 100, 24)
	check_eq(int(step1["to"]) - int(step1["from"]), 24, "rattrapage borné à 24 ticks par lot")
	_host.confirm(int(step1["token"]))
	var step2: Dictionary = _host.advance_to(t0 + 100, 24)
	check_eq(int(step2["from"]), t0 + 24, "le lot suivant reprend où le précédent s'est arrêté")
	_host.revert(int(step2["token"]))
	check_eq(_host.tick, t0 + 24, "un lot annulé n'avance pas l'horloge")
	check_eq(((_host.engines[1] as LocalAuthority).state.tick), t0 + 24, "…ni les sociétés")


## Revente entre joueurs. Les offres du bureau commun sont ajoutées à la vue du marché.
func test_employee_market() -> void:
	_host = WorldHost.new(_rs, 2026)
	var cheap: Array = ["E", "F", "G", "H"]
	var pa: int = _pick(cheap, "agriculture")
	var pb: int = _pick(cheap, "agriculture", [pa])
	check(_ok(_do(1, "FoundSociety", {"name": "Alpha", "family": "agriculture"})), "emp : A fonde")
	check(_ok(_do(2, "FoundSociety", {"name": "Beta", "family": "agriculture"})), "emp : B fonde")
	for hid in [1, 2]:
		for l in (_host.engines[hid] as LocalAuthority).state.listings:
			check(not (str((l as Dictionary)["seller"]) == "npc" and str((l as Dictionary)["kind"]) == "employee"), "emp : aucune annonce d'employé PNJ en ligne (société %d)" % hid)
	var starter: Dictionary = (_host.engines[1] as LocalAuthority).state.employee(1000000)
	var price: int = EmployeeRules.value_cents(_rs, starter)
	var listed: Dictionary = _do(1, "ListEmployee", {"employee_id": 1000000, "price_cents": price})
	check(_ok(listed), "emp : A met son employé en vente")
	var seen: Array = (_host.view(2)["foreign_listings"] as Array)
	check_eq(seen.size(), 1, "emp : B voit l'annonce d'employé de A")
	var ad: Dictionary = seen[0]
	check_eq(str(ad["kind"]), "employee", "emp : annonce de type employé")
	check(not (ad["employee"] as Dictionary).is_empty(), "emp : la carte (compétences, rareté) est publique")
	var parsed: GameState = GameState.from_dict(_host.view(2))
	check_eq(str((parsed.foreign_listings[0] as Dictionary)["kind"]), "employee", "emp : le client relit l'annonce d'employé")
	check(not ((parsed.foreign_listings[0] as Dictionary)["employee"] as Dictionary).is_empty(), "emp : …avec sa carte")
	# Le marché reste aux joueurs : aucun acheteur PNJ ne vide l'annonce, même à prix très bas
	check(_ok(_do(1, "CancelListing", {"listing_id": _player_listing(1)})), "emp : A retire l'annonce")
	check(_ok(_do(1, "ListEmployee", {"employee_id": 1000000, "price_cents": 1})), "emp : A remet l'employé à 1 centime")
	var adv: Dictionary = _host.advance_to(_host.tick + 48, 48)
	_host.confirm(int(adv["token"]))
	check_eq((_host.view(2)["foreign_listings"] as Array).size(), 1, "emp : 48 h plus tard, aucun acheteur PNJ n'a pris l'annonce")
	check(_ok(_do(1, "CancelListing", {"listing_id": _player_listing(1)})), "emp : A retire de nouveau")
	check(_ok(_do(1, "ListEmployee", {"employee_id": 1000000, "price_cents": price})), "emp : A remet en vente au prix de la carte")
	var lid: int = int(((_host.view(2)["foreign_listings"] as Array)[0] as Dictionary)["id"])
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": lid})), "own_listing", "emp : A n'achète pas sa propre carte")
	var a0: int = _cash(1)
	var b0: int = _cash(2)
	var buy: Dictionary = _do(2, "BuyListing", {"listing_id": lid})
	check(_ok(buy), "emp : B achète l'employé de A")
	check_eq(_cash(2), b0 - price, "emp : B débité du prix")
	check_eq(_cash(1), a0 + price, "emp : A crédité du prix plein")
	var emps_b: Array = (_host.engines[2] as LocalAuthority).state.employees
	check_eq(emps_b.size(), 2, "emp : B a 2 employés")
	var ids: Array = []
	for e in emps_b:
		ids.append(int((e as Dictionary)["id"]))
	check_eq(ids.size(), ids.duplicate().size(), "emp : identifiants distincts")
	check(ids.has(1000000) and ids.has(2000000), "emp : le nouvel employé reçoit un identifiant libre (≥ 2 000 000), pas celui de A")
	check_eq((_host.engines[1] as LocalAuthority).state.employees.size(), 0, "emp : A n'a plus l'employé")
	check_eq((_host.view(2)["foreign_listings"] as Array).size(), 0, "emp : l'annonce a disparu")
	check_eq(_reason(_do(2, "BuyListing", {"listing_id": lid})), "listing_gone", "emp : on n'achète pas deux fois la même carte")
	check_eq(int(((buy["trade"]) as Dictionary)["qty"]), 1, "emp : l'échange décrit à la base (qté 1)")
	check_eq(int(((buy["trade"]) as Dictionary)["cost"]), price, "emp : …au prix plein")
	# Missions : un employé GAGNÉ (rareté basse), une seule fois, seulement une fois la condition remplie
	check_eq(_reason(_do(2, "ClaimMission", {"mission_id": "first_employee"})), "mission_not_done", "emp : mission non accomplie")
	check(_ok(_do(2, "AcquireParcel", {"parcel_id": pb})), "emp : B acquiert une parcelle")
	check(_ok(_do(2, "BuildBuilding", {"parcel_id": pb, "building_id": "field_wheat"})), "emp : B construit")
	var claim: Dictionary = _do(2, "ClaimMission", {"mission_id": "first_employee"})
	check(_ok(claim), "emp : B récupère l'employé offert")
	var won: Dictionary = (_host.engines[2] as LocalAuthority).state.employees.back()
	check(["E", "F", "G", "H"].has(str(won["rarity"])), "emp : employé gagné de rareté basse (%s)" % str(won["rarity"]))
	check_eq(str(won["role"]), "worker", "emp : employé ordinaire")
	check_eq(_reason(_do(2, "ClaimMission", {"mission_id": "first_employee"})), "already_claimed", "emp : récompense unique")
	check_eq(_reason(_do(2, "ClaimMission", {"mission_id": "nope"})), "unknown_mission", "emp : mission inconnue")
	# Le reçu privé provient de cette attribution, même après conversion en lignes SQL.
	var state: GameState = (_host.engines[2] as LocalAuthority).state
	var saved := HoldingCodec.from_rows(JSON.parse_string(JSON.stringify(HoldingCodec.to_rows(2, state))))
	check_eq(saved.society.unseen_recruits["mission:first_employee"][0].id, won.id, "reçu du cadeau restauré")
	test_codec_roundtrip()
	var team := state.employees.size()
	check(_ok(_do(2, "RecruitRevealSeen", {"receipt_id": "mission:first_employee"})), "consultation du cadeau")
	check(state.society.unseen_recruits.is_empty() and state.employees.size() == team, "consultation sans nouveau gain")


## Identifiant local de la première annonce publiée par le joueur `hid` (les annonces PNJ de sa vue sont ignorées).
func _player_listing(hid: int) -> int:
	for l in (_host.engines[hid] as LocalAuthority).state.listings:
		if str((l as Dictionary)["seller"]) == "player":
			return int((l as Dictionary)["id"])
	return -1


func test_junior_rotation() -> void:
	_host = WorldHost.new(_rs, 2026)
	_do(1, "FoundSociety", {"name": "Atlas", "family": "agriculture"})
	var offers: Array = _host.view(1).listings.filter(func(l: Dictionary) -> bool: return int(l.id) < -1)
	check_eq(offers.size(), 50, "bureau : 50 nouvelles recrues")
	var lid: int = int(offers[0].id)
	var buyer: LocalAuthority = _host.engines[1]
	var initial := buyer.state.cash()
	buyer.state.society.cash = 0
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": lid})), "insufficient_funds", "fonds insuffisants")
	buyer.state.society.cash = initial
	var team := buyer.state.employees.duplicate(true)
	while buyer.state.employees.size() < _rs.max_employees(buyer.state.level()):
		buyer.state.employees.append(team[0].duplicate(true))
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": lid})), "employee_cap_reached", "équipe complète")
	buyer.state.employees = team
	var pending := _host.process_command(1, {"type":"BuyListing", "payload":{"listing_id":lid}})
	check(_ok(pending), "embauche après les refus")
	_host.revert(int(pending.token))
	check_eq(buyer.state.cash(), initial, "annulation : aucun débit")
	check(_ok(_do(1, "BuyListing", {"listing_id":lid})), "annulation : la recrue est disponible")
	var advance := _host.advance_to(24, 24)
	check_eq(_events(advance, "RecruitmentRenewed", 0).size(), 1, "rotation à minuit")
	_host.revert(int(advance.token))
	check_eq(_reason(_do(1, "BuyListing", {"listing_id":lid})), "listing_gone", "rotation annulée : l’embauche précédente est toujours enregistrée")
	advance = _host.advance_to(24, 24)
	_host.confirm(int(advance.token))
	var next: Array = _host.view(1).listings.filter(func(l: Dictionary) -> bool: return int(l.id) < -1)
	check_eq(next.size(), 50, "nouvelle journée : cinquante offres")
	check_eq(_reason(_do(1, "BuyListing", {"listing_id":int(offers[1].id)})), "listing_gone", "une ancienne offre encore affichée ne peut pas être achetée")
	check_eq(GameState.from_dict(_host.view(1)).listing(int(next[0].id)).employee.train_level, 1, "carte lisible sur le client")

## Employés rendus au bureau, limite du monde et achats de la boutique.
func test_recruitment_office() -> void:
	_host = WorldHost.new(_rs, 2026)
	for i in [1, 2]:
		_do(i, "FoundSociety", {"name": "Bureau %d" % i, "family": "agriculture"})
	var office := func(hid: int) -> Array: return _host.view(hid).listings.filter(func(l: Dictionary) -> bool: return int(l.id) < -1)
	var a: LocalAuthority = _host.engines[1]
	var b: LocalAuthority = _host.engines[2]
	var marc: Dictionary = a.state.employees[0].duplicate(true)
	check_eq([_host.staff_count(), _host.staff_limit()], [2, 40], "deux compagnies, vingt employés chacune")
	# Licenciement annulé, puis validé.
	var pending := _host.process_command(1, {"type": "DismissEmployee", "payload": {"employee_id": int(marc.id)}})
	_host.revert(int(pending.token))
	check_eq([_host.free_staff.size(), a.state.employees.size()], [0, 1], "licenciement annulé : personne au bureau")
	check(_events(_do(1, "DismissEmployee", {"employee_id": int(marc.id)}), "EmployeeReleased", 0).size() == 1, "départ annoncé à tous")
	var offers: Array = office.call(2)
	check_eq([offers.size(), offers[0].employee.name, offers[0].employee.rarity, offers[0].seller_name], [51, marc.name, "E", "Bureau de recrutement"], "l’ancien employé en tête, sans retirer de débutant de rang E")
	check_eq(_host.staff_count(), 2, "un employé libre compte toujours")
	# Même relu par le client, il garde son profil. L'acheteur paie le prix du bureau.
	var lid := int(offers[0].id)
	check_eq(GameState.from_dict(_host.view(2)).listing(lid).employee.talent, marc.talent, "profil conservé")
	var cash := b.state.cash()
	pending = _host.process_command(2, {"type": "BuyListing", "payload": {"listing_id": lid}})
	_host.revert(int(pending.token))
	check(_host.free_staff.has(lid) and b.state.cash() == cash, "embauche annulée : il est encore libre")
	check(_events(_do(2, "BuyListing", {"listing_id": lid}), "EmployeeRehired", 0).size() == 1, "embauche annoncée")
	var hired: Dictionary = b.state.employees.back()
	check_eq([hired.name, hired.skills, hired.talent, b.state.cash()], [marc.name, marc.skills, marc.talent, cash - int(offers[0].unit_cents)], "même personne, prix payé")
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": lid})), "listing_gone", "une seule embauche")
	# Un débutant licencié prend la place d'un débutant de même profil.
	var junior: Dictionary = office.call(1)[0]
	_do(1, "BuyListing", {"listing_id": int(junior.id)})
	check_eq(office.call(1).size(), 49, "un débutant de moins")
	_do(1, "DismissEmployee", {"employee_id": int(a.state.employees.back().id)})
	offers = office.call(1)
	check_eq([offers.size(), offers[0].employee.name], [49, junior.employee.name], "il revient à la place d’une création")
	check(int(offers[0].id) < lid, "numéro d’offre jamais repris")
	# Un employé mis en vente compte, puis revient au bureau si sa compagnie disparaît.
	_do(2, "ListEmployee", {"employee_id": int(hired.id), "price_cents": 100})
	check_eq(_host.staff_count(), 3, "employé en vente compté")
	var service := preload("res://empire/server/service_world.gd")
	for action in ["wind_down", "remove"]:
		_host.confirm(int(service.apply(_host, {"action": action, "holding_id": 2}).token))
	check_eq([_host.free_staff.size(), _host.staff_count(), _host.staff_limit()], [3, 3, 20], "compagnie supprimée : ses deux employés au bureau")
	check(_host.free_staff.values().all(func(e: Dictionary) -> bool: return e.assigned == 0 and e.enterprise == 0 and not e.suspended), "tous disponibles")
	# Limite atteinte : plus de création au bureau, mais la boutique livre toujours.
	_rs.world.staff_per_company = 3
	offers = office.call(1)
	check_eq(offers.size(), 3, "limite atteinte : seulement les employés existants")
	check_eq(_reason(_do(1, "BuyListing", {"listing_id": int(junior.id) - 5})), "listing_gone", "aucune création au bureau")
	a.state.empire_tokens = 1000
	var offer: Dictionary = _rs.premium_offers.filter(func(o: Dictionary) -> bool: return str(o.id).begins_with("releve"))[0]
	check(_ok(_do(1, "BuyPremiumOffer", {"offer_id": offer.id, "price": offer.price, "weights": EmployeeRules.premium_weights(_rs, offer.rewards[0].allowed), "rewards": offer.rewards})), "recrutement en boutique livré au-delà de la limite")
	check_eq(_host.staff_count(), 4, "un employé de plus que la limite")
	_rs.world.staff_per_company = 20
	check(office.call(1).size() > 3, "limite relevée : les débutants reviennent")


func test_bilateral_contracts() -> void:
	_host = WorldHost.new(_rs, 2026)
	for i in [1, 2, 3]:
		_do(i, "FoundSociety", {"name":"Comptoir %d" % i, "family":"agriculture"})
	var parcels: Array = []
	for i in [1,2]:
		var pid := _pick(["H","G","F","E"], "agriculture", parcels)
		parcels.append(pid)
		check(_ok(_do(i,"AcquireParcel",{"parcel_id":pid})), "parcelle de recette")
		check(_ok(_do(i,"BuildBuilding",{"parcel_id":pid,"building_id":"field_wheat"})), "réserve d’énergie de recette")
	var a: LocalAuthority = _host.engines[1]
	var b: LocalAuthority = _host.engines[2]
	var c: LocalAuthority = _host.engines[3]
	for engine: LocalAuthority in [a,b,c]:
		engine.state.society["deals"] = []
	StockRules.give(_rs, a.state, "wheat", 70)
	var offer := {"partner_id":2, "role":"seller", "product":"wheat", "qty":70, "unit_cents":95, "recurrence":"once"}
	var initial_a := a.state.cash()
	var initial_b := b.state.cash()
	var sent := _do(1, "ProposeDeal", offer)
	check(_ok(sent) and sent.rows.size() == 2, "proposition persistée par paire")
	var da: Dictionary = a._deals().back()
	var db: Dictionary = b._deals().back()
	check_eq(da.peer_id, 2, "cible stable")
	check_eq(db.peer_id, 1, "expéditeur stable")
	check_eq(a.state.cash(), initial_a, "envoi sans débit")
	check_eq(a.state.stock("wheat"), 70, "envoi sans réservation")
	check(not _ok(_do(1, "AnswerDeal", {"id":da.id, "accept":true})), "expéditeur ne peut accepter")
	check(not _ok(_do(3, "AnswerDeal", {"id":db.id, "accept":true})), "tiers ne peut accepter")
	var reloaded := WorldHost.new(_rs, 2026)
	for hid in _host.holding_ids():
		reloaded.load_holding(HoldingCodec.to_rows(hid, _host.engines[hid].state))
	_host = reloaded
	a = _host.engines[1]
	b = _host.engines[2]
	b.state.society.cash = 0
	check(_do(2, "AnswerDeal", {"id":db.id, "accept":true}).rows.is_empty(), "refus initial atomique sans écritures")
	b.state.society.cash = initial_b
	var accepted := _do(2, "AnswerDeal", {"id":db.id,"accept":true})
	check(_ok(accepted), "acceptation après reconnexion · " + _reason(accepted))
	check_eq(a.state.cash(), initial_a + 6650, "net reçu exact")
	check_eq(b.state.cash(), initial_b - 6650, "net payé exact")
	check_eq(a.state.stock("wheat"), 0, "sortie vendeur")
	check_eq(b.state.stock("wheat"), 70, "entrée acheteur")
	check_eq(a._deal(da.id).end_reason, "done", "ponctuel terminé")
	check(not _ok(_do(2, "AnswerDeal", {"id":db.id,"accept":true})), "double validation refusée")
	offer.role = "buyer"
	offer.recurrence = "daily"
	check(_ok(_do(1, "ProposeDeal",offer)), "proposition d'achat")
	da = a._deals().back()
	db = b._deals().back()
	check(_ok(_do(2,"AnswerDeal",{"id":db.id,"accept":true})), "contrat d'achat accepté")
	check_eq(a.state.stock("wheat"),70,"livraison inverse")
	var before := int(da.balance)
	var advanced := _host.advance_to(int(da.next))
	_host.confirm(int(advanced.token))
	check_eq(da.fails, 1, "échéance impossible reportée")
	check_eq(db.next, da.next, "date identique chez les deux sociétés")
	check_eq(int(da.balance), before, "report sans débit")
	check_eq(_events(advanced,"DealDelivered",1).size(),0,"aucune livraison au report")
	check(_ok(_do(1,"CancelDeal",{"id":da.id})), "résiliation")
	check_eq(b._deal(db.id).get("end_reason", ""), "resigned", "résiliation visible chez le partenaire")
	check(_ok(_do(1,"ProposeDeal",offer)), "seconde proposition")
	da = a._deals().back()
	db = b._deals().back()
	check(_ok(_do(2,"AnswerDeal",{"id":db.id,"accept":false})), "refus explicite")
	check_eq(da.end_reason, "refused", "refus persistant chez l'expéditeur")
