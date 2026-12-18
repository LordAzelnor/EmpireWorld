class_name AcquisitionRules
extends RefCounted
## Règles d'acquisition d'une parcelle au prix d'achat. Fonction pure : l'autorité l'utilise
## pour décider, l'interface pour afficher « ce bouton est grisé parce que… ».
## Ordre des vérifications = ordre des messages affichés au joueur.

## Résultat : { ok, reason, price, enterprise_id }
static func check(rs: Ruleset, state: GameState, parcel: Dictionary, auction: bool = false, escrow: int = 0) -> Dictionary:
	var rarity: String = str(parcel["rarity"])
	var out: Dictionary = {"ok": false, "reason": "", "price": rs.purchase_price(parcel, state.owned_count()),
		"enterprise_id": -1, "family": ""}
	if not state.has_society():
		out["reason"] = "no_society"
		return out
	if state.owners.has(int(parcel["id"])) or state.world_owners.has(int(parcel["id"])):
		out["reason"] = "parcel_taken"
		return out
	if auction != (rs.acquisition_mode(rarity) == "system_auction"):
		out["reason"] = "auction_only"
		return out
	out = eligible(rs, state, parcel)
	if out.ok and state.cash() + escrow < int(out.price):
		out.ok = false
		out.reason = "insufficient_funds"
	return out


## Pour un transfert le titre est déjà pris. Le prix réellement dû dépend du marché.
static func eligible(rs: Ruleset, state: GameState, parcel: Dictionary, owned := -1) -> Dictionary:
	var rarity := str(parcel.rarity)
	var out := {"ok":false, "reason":"", "price":rs.purchase_price(parcel, state.owned_count() if owned < 0 else owned),
		"enterprise_id":-1, "family":""}
	if not state.has_society():
		out.reason = "no_society"
		return out
	if not rs.can_acquire_rarity(state.level(), rarity):
		out["reason"] = "level_too_low"
		return out
	var fam: String = ""
	for f in [str(parcel["family"]), str(parcel["family2"])]:
		if fam == "" and rs.family_unlocked(state.level(), f):
			fam = f
	if fam == "":
		out["reason"] = "family_locked"
		return out
	out["family"] = fam
	if int(out["price"]) < 0:
		out["reason"] = "insufficient_funds"
		return out
	var eid := state.company_id()
	if eid <= 0:
		out.reason = "unknown_enterprise"
		return out
	out.enterprise_id = eid
	out.ok = true
	return out
