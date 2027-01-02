extends RefCounted
## Une société conserve un identifiant local stable par contrat. Le miroir d’une
## autre société est privé et ne fournit jamais un second contrat à celle-ci.
const DEFAULTS := Ruleset.DEAL_LIMITS
const LIVE := ["proposed", "active"]


static func limits(rs: Ruleset) -> Dictionary:
	if rs.sales.is_empty() or not rs.sales.get("deals") is Dictionary:
		return {}
	var out := {}
	for key: String in DEFAULTS:
		var value: Variant = rs.sales.deals.get(key, DEFAULTS[key])
		if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or value != int(value) or value < 0:
			return {}
		out[key] = int(value)
	return out


## Aucun délai fictif pour les anciens contrats sans date d’expiration.
## Avec une échéance précise, seule l’horloge du monde fait foi.
static func expiry(d: Dictionary) -> int:
	if d.has("expires_ms"):
		return int(d.expires_ms)
	if d.has("expires"):
		return int(d.expires) * GameTime.HOUR_MS
	return -1


static func expired(st: GameState, d: Dictionary) -> bool:
	var until := expiry(d)
	return d.get("status") in LIVE and until >= 0 and GameTime.elapsed(st) >= until


## Matérialiser une seule copie au chargement, avant la première mutation.
## Les variantes contradictoires restent intactes dans le stockage.
static func unique(rows: Array) -> Array:
	var index := {}
	var out := []
	for d: Dictionary in rows:
		var id := int(d.get("id", -1))
		if index.has(id) and index[id] == d:
			continue
		index[id] = d
		out.append(d)
	return out


## Les doublons stricts ne doivent ni compter ni livrer deux fois. Une paire
## ambiguë est suspendue sans effacer les lignes nécessaires à la réparation.
static func canonical(rows: Array) -> Array:
	var index := {}
	var conflicts := {}
	for d: Dictionary in rows:
		var id := int(d.get("id", -1))
		if id <= 0 or d.has("review"):
			continue
		if not index.has(id):
			index[id] = d
		elif index[id] != d:
			conflicts[id] = true
	for id in conflicts:
		index.erase(id)
	return index.values()


static func visible(st: GameState) -> Array:
	var rows := canonical(st.society.get("deals", []))
	for i in rows.size():
		var d: Dictionary = rows[i]
		if d.status == "ended":
			continue
		var past := expired(st, d)
		if past or d.status not in LIVE:
			rows[i] = d.merged({"status":"ended", "end_reason":"expired" if past else d.get("end_reason",d.status)}, true)
	return rows


static func totals(st: GameState, settings: Dictionary) -> Dictionary:
	var rows := visible(st)
	var result := {"active":0,"proposed":0,"available":not settings.is_empty()}
	if st.society.get("deal_review", false) or rows.size() < unique(st.society.get("deals", [])).size():
		result.review = true
	result.merge(settings)
	for d: Dictionary in rows:
		if d.status in LIVE:
			result[d.status] += 1
	return result


static func check(rs: Ruleset, st: GameState, proposal: bool, peer := false) -> CommandResult:
	var q := totals(st, limits(rs))
	if not q.available:
		return CommandResult.rejected("deal_rules_unavailable")
	var reason := ""
	if q.active >= q.max_active:
		reason = "peer_active_limit" if peer else "deal_active_limit"
	elif proposal and q.proposed >= q.max_proposals:
		reason = "peer_proposal_limit" if peer else "deal_proposal_limit"
	if reason.is_empty():
		return null
	var result := CommandResult.rejected(reason)
	if not peer:
		result.deal_quota = q
	return result


static func pair(hid: int, d: Dictionary, other: Dictionary) -> bool:
	if other.is_empty() or int(other.get("peer_id", 0)) != hid or int(other.get("peer_deal", 0)) != int(d.id):
		return false
	if d.role not in ["buyer","seller"] or other.role not in ["buyer","seller"] or d.role == other.role:
		return false
	if d.proposer not in ["player","peer"] or other.proposer not in ["player","peer"] or d.proposer == other.proposer:
		return false
	if int(d.balance) != -int(other.balance) or d.product == "energy" or int(d.qty) <= 0 or int(d.unit_cents) <= 0:
		return false
	for key in ["product","unit_cents","qty","recurrence","delivered","status"]:
		if d.get(key) != other.get(key):
			return false
	return expiry(d) == expiry(other) and (d.status != "active" or GameTime.deadline(d,"next") == GameTime.deadline(other,"next"))
