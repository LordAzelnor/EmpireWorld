class_name EmployeeRules
extends RefCounted
## Employés (docs/EMPLOYEES.md, version simplifiée) : génération déterministe de candidats par
## « époque », valeur et salaire, efficacité d'un employé dans un bâtiment, rendement d'équipe.
## Un employé : { id, name, age, rarity, skills {famille: 0-100}, spec (famille), assigned (id de
## bâtiment, 0 = libre), suspended (salaire impayé) }.

const FAMILIES: Array = ["agriculture", "extraction", "transformation", "manufacturing", "commerce", "services_tech"]


const EFFECTS = preload("res://empire/data/employee_effects.json")
const EFFECT_LABELS := {"cadence": "Cadence", "energy": "Énergie consommée", "wage": "Salaire individuel"}


## Le profil versionné suit la personne, même si le marché change son identifiant local.
static func with_profile(e: Dictionary, origin := "") -> Dictionary:
	if e.has("talent") and int(e.talent.get("version", 0)) == 1:
		return e
	var seed_text := "%s|%s|%s|%s|%s|%s" % [origin, e.get("id", 0), e.get("name", ""), e.get("age", 0), e.get("rarity", "H"), e.get("spec", "")]
	var cfg: Dictionary = EFFECTS.data
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_text.hash()
	var options: Array = cfg.ranks.get(str(e.get("rarity", "H")), cfg.ranks.H)
	var pair: Array = options[rng.randi_range(0, options.size() - 1)]
	var traits: Array = cfg.traits.keys()
	traits.sort()
	e["talent"] = {"version": 1, "origin": seed_text.sha256_text(), "job": "cadence" if e.get("spec") == "commerce" else cfg.jobs[rng.randi_range(0, cfg.jobs.size() - 1)],
		"trait": traits[rng.randi_range(0, traits.size() - 1)], "job_pct": int(pair[0]), "trait_pct": int(pair[1])}
	return e


static func effects(e: Dictionary, family: String) -> Array:
	var t: Dictionary = with_profile(e).talent
	var trait_def: Dictionary = EFFECTS.data.traits[str(t.trait)]
	var cap := int(EFFECTS.data.max_percent)
	var personal := str(trait_def.target) == "wage"
	return [{"name": "Bonus métier", "target": str(t.job), "pct": clampi(int(t.job_pct), 0, cap),
		"families": [str(e.spec)], "active": family == str(e.spec) and not family.is_empty()},
		{"name": str(trait_def.name), "target": str(trait_def.target), "pct": clampi(int(t.trait_pct), 0, cap),
		"families": trait_def.families, "active": personal or (not family.is_empty() and (trait_def.families.is_empty() or trait_def.families.has(family)))}]


static func percent(e: Dictionary, family: String, target: String) -> int:
	var pct := 0
	for effect: Dictionary in effects(e, family):
		if effect.active and effect.target == target:
			pct += int(effect.pct)
	return mini(pct, int(EFFECTS.data.max_percent))


static func crew_energy_permille(rs: Ruleset, team: Array, family: String) -> int:
	var savings: Array[int] = []
	for person: Dictionary in team:
		savings.append(percent(person, family, "energy") * 10)
	savings.sort()
	savings.reverse()
	var remaining := 1000
	for i in savings.size():
		var weight := 1000 if i == 0 else int(rs.employees.second_worker_weight_permille)
		remaining = roundi(remaining * (1.0 - savings[i] * weight / 1000000.0))
	return remaining


static func _rarity_entry(rs: Ruleset, id: String) -> Dictionary:
	for r in rs.employees.get("rarities", []):
		if str((r as Dictionary)["id"]) == id:
			return r
	return {}


static func _age_factor(age: int) -> float:
	if age <= 24:
		return 1.1
	if age <= 45:
		return 1.0
	if age <= 55:
		return 0.85
	if age <= 62:
		return 0.6
	return 0.35


## Valeur estimée (centimes) : base × rareté × (0,5 + compétence moyenne/100) × âge.
static func value_cents(rs: Ruleset, e: Dictionary) -> int:
	var skills: Dictionary = e["skills"]
	var total: float = 0.0
	for f in FAMILIES:
		total += float(skills.get(f, 0))
	var avg: float = total / float(FAMILIES.size())
	var mult: float = float(_rarity_entry(rs, str(e["rarity"])).get("value_mult_permille", 1000)) / 1000.0
	var v: float = float(rs.employees["base_value_cents"]) * mult * (0.5 + avg / 100.0) * _age_factor(int(e["age"]))
	if is_manager(e):
		v *= float(rs.employees["manager"]["value_mult_permille"]) / 1000.0
	return int(round(v))


static func is_manager(e: Dictionary) -> bool:
	return str(e.get("role", "worker")) == "manager"


## Niveau d'un manager (1..5) selon sa rareté ; 0 pour un employé ordinaire.
static func manager_level(rs: Ruleset, e: Dictionary) -> int:
	if not is_manager(e):
		return 0
	return int((rs.employees["manager"]["level_by_rarity"] as Dictionary).get(str(e["rarity"]), 1))


## Bonus (‰) d'un manager pour un domaine : production, sales, upgrade_cost, wages.
static func manager_bonus_permille(rs: Ruleset, e: Dictionary, kind: String) -> int:
	if e.is_empty() or not is_manager(e) or bool(e.get("suspended", false)):
		return 0
	return manager_level(rs, e) * int((rs.employees["manager"]["bonus_permille_per_level"] as Dictionary).get(kind, 0))


static func wage_cents_per_day(rs: Ruleset, e: Dictionary) -> int:
	var base := value_cents(rs, e) * int(rs.employees["wage_permille_per_day"]) / 1000
	return rs.scaled(roundi(int(e.get("base_wage",base)) * (100 - percent(e, "", "wage")) / 100.0),"wages")


## La trésorerie est déjà nette des réservations. Le recrutement n'affecte
## pas automatiquement un manager, donc la remise en vigueur reste la même.
static func payroll(rs: Ruleset, st: GameState) -> Dictionary:
	var gross := 0
	var employees := []
	for e: Dictionary in st.employees:
		var wage := wage_cents_per_day(rs, e)
		gross += wage
		employees.append({"name":str(e.name), "id":int(e.id), "wage":wage})
	var cut := 0
	for enterprise: Dictionary in st.enterprises:
		cut += manager_bonus_permille(rs, st.manager_of(int(enterprise.id)), "wages")
	cut = mini(300, cut)
	var total := gross * (1000 - cut) / 1000
	return {"gross":gross, "total":total, "employees":employees, "cut":cut, "balance":st.cash()-total}


static func hiring_delta(rs: Ruleset, roll: Dictionary, person: Dictionary) -> int:
	return (int(roll.gross)+wage_cents_per_day(rs,person)) * (1000-int(roll.cut))/1000-int(roll.total)


static func pool_price_cents(rs: Ruleset, e: Dictionary) -> int:
	return value_cents(rs, e) * int(rs.employees["pool_markup_permille"]) / 1000


static func hire_blocked(rs: Ruleset, buyer: GameState, employee: Dictionary, price: int) -> String:
	if buyer.employees.size() >= rs.max_employees(buyer.level()):
		return "employee_cap_reached"
	if is_manager(employee) and buyer.level() < rs.manager_min_level():
		return "manager_locked"
	if buyer.cash() < price:
		return "insufficient_funds"
	return ""


## Travail de base d’un employé, pondéré par ses effets de cadence actifs dans cette famille.
static func efficiency(rs: Ruleset, e: Dictionary, family: String) -> float:
	var skill: float = float((e["skills"] as Dictionary).get(family, 0)) / 100.0
	var gamma: float = float(rs.employees["gamma_permille"]) / 1000.0
	var aff := percent(e, family, "cadence") / 100.0
	return pow(maxf(skill, 0.0), gamma) * (1.0 + aff)


## Rendement d'équipe (‰) pour une liste d'employés affectés : le 2e pèse moins ; borné.
static func team_yield_permille(rs: Ruleset, team: Array, family: String) -> int:
	if team.is_empty():
		return 0
	var effs: Array = []
	for e in team:
		effs.append(efficiency(rs, e, family))
	effs.sort()
	effs.reverse()
	var total: float = 0.0
	for i in effs.size():
		total += float(effs[i]) * (1.0 if i == 0 else float(rs.employees["second_worker_weight_permille"]) / 1000.0)
	return clampi(int(round(total * 1000.0)), int(rs.employees["yield_min_permille"]), int(rs.employees["yield_max_permille"]))


static func pool_epoch(rs: Ruleset, tick: int) -> int:
	return tick / int(rs.employees["pool_epoch_hours"])


## Candidat déterministe n° `index` de l'époque `epoch` (id = epoch × 100 + index).
static func candidate(rs: Ruleset, world_seed: int, epoch: int, index: int) -> Dictionary:
	var cid: int = epoch * 100 + index
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, cid, "candidate"])
	var rarities: Array = rs.employees["rarities"]
	var total_w: int = 0
	for r in rarities:
		total_w += int((r as Dictionary)["weight"])
	var pick: int = rng.randi_range(1, total_w)
	var rar: Dictionary = rarities[0]
	for r in rarities:
		pick -= int((r as Dictionary)["weight"])
		if pick <= 0:
			rar = r
			break
	var is_mgr: bool = index % int(rs.employees["manager"]["index_modulo"]) == int(rs.employees["manager"]["index_modulo"]) - 1
	return _build(rs, rng, cid, rar, is_mgr)


## Construit un employé de rareté `rar` à partir du générateur `rng` (même ordre de tirage pour tous les appelants).
static func _build(rs: Ruleset, rng: RandomNumberGenerator, cid: int, rar: Dictionary, is_mgr: bool, specialty: String = "") -> Dictionary:
	var avg: float = rng.randf_range(float(rar["avg_min"]), float(rar["avg_max"]))
	var spec: String = specialty if specialty != "" else str(FAMILIES[rng.randi_range(0, FAMILIES.size() - 1)])
	var skills: Dictionary = {}
	for f in FAMILIES:
		var v: float = avg + rng.randf_range(-12.0, 8.0)
		if f == spec:
			v = avg + rng.randf_range(12.0, 22.0)
		skills[f] = clampi(int(round(v)), 5, 100)
	var firsts: Array = rs.employees["first_names"]
	var lasts: Array = rs.employees["last_names"]
	return with_profile({
		"id": cid,
		"role": "manager" if is_mgr else "worker",
		"enterprise": 0,
		"name": "%s %s" % [firsts[rng.randi_range(0, firsts.size() - 1)], lasts[rng.randi_range(0, lasts.size() - 1)]],
		"age": rng.randi_range(18, 58),
		"rarity": str(rar["id"]),
		"skills": skills,
		"spec": spec,
		"assigned": 0,
		"suspended": false,
		"train_level": 1,
		"training": {},
	}, str(rng.state))


## Huit recrues par famille, puis deux managers. L’identité et le prix sont stables pendant la rotation.
static func junior_roster(rs: Ruleset, world_seed: int, ep: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, ep, "junior_market_v1"])
	var names: Array[String] = []
	for first in rs.employees["first_names"]:
		for last in rs.employees["last_names"]:
			names.append("%s %s" % [first, last])
	var workers := 8 * FAMILIES.size()
	var roster: Array = []
	for i in workers + 2:
		var manager := i >= workers
		var grade: String = ["H", "G"][i - workers] if manager else ["H", "G", "F"][(i / FAMILIES.size()) % 3]
		var family: String = FAMILIES[(i + ep) % FAMILIES.size()]
		var employee := _build(rs, rng, i, _rarity_entry(rs, grade), manager, family)
		if not names.is_empty():
			var idx := rng.randi_range(0, names.size() - 1)
			employee.name = names[idx]
			names[idx] = names.back()
			names.pop_back()
		roster.append(employee)
	return roster


## Les cartes et le tirage autoritaire utilisent les mêmes poids de employees.json.
static func premium_weights(rs: Ruleset, allowed: Variant) -> Dictionary:
	var weights := {}
	if not allowed is Array:
		return weights
	for grade in allowed:
		if grade not in ["E", "D", "C", "B"] or weights.has(grade):
			return {}
		var entry := _rarity_entry(rs, grade)
		if entry.get("id", "") != grade or int(entry.get("weight", 0)) <= 0:
			return {}
		weights[grade] = int(entry.weight)
	return weights


static func premium_recruit(rs: Ruleset, rng: RandomNumberGenerator, id: int, weights: Dictionary) -> Dictionary:
	var total := 0
	for weight: int in weights.values():
		total += weight
	if total <= 0:
		return {}
	var roll := rng.randi_range(1, total)
	for grade: String in weights:
		roll -= int(weights[grade])
		if roll <= 0:
			return _build(rs, rng, id, _rarity_entry(rs, grade), false)
	return {}


## Récompense de mission déterministe pour la graine du monde et la clé.
static func reward(rs: Ruleset, world_seed: int, key: String, cid: int, rarity_ids: Array) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world_seed, key, "reward"])
	var pool: Array = []
	var total_w: int = 0
	for r in rs.employees["rarities"]:
		if rarity_ids.is_empty() or rarity_ids.has(str((r as Dictionary)["id"])):
			pool.append(r)
			total_w += int((r as Dictionary)["weight"])
	if pool.is_empty():
		pool = rs.employees["rarities"]
		for r in pool:
			total_w += int((r as Dictionary)["weight"])
	var pick: int = rng.randi_range(1, total_w)
	var rar: Dictionary = pool[0]
	for r in pool:
		pick -= int((r as Dictionary)["weight"])
		if pick <= 0:
			rar = r
			break
	return _build(rs, rng, cid, rar, false)


## Nombre de portraits de la planche `empire/assets/employees_atlas.webp` (10 × 10).
const PORTRAIT_COUNT: int = 100


## Numéro (0 à 99) du portrait d'un employé dans la planche. Le portrait est choisi parmi ceux du même genre que son prénom
## (employees.json : `first_name_gender` et `portraits`), puis déduit du nom et de l'âge : stable, identique chez tous les
## joueurs, il suit l'employé quand il est vendu. Rien à stocker ni à synchroniser. Prénom inconnu : toute la planche.
static func portrait_index(rs: Ruleset, e: Dictionary) -> int:
	if e.has("portrait"):
		return clampi(int(e.portrait),0,99)
	var h: int = int(("%s|%d" % [str(e.get("name", "")), int(e.get("age", 0))]).hash())
	var first: String = str(e.get("name", "")).get_slice(" ", 0)
	var gender: Dictionary = rs.employees.get("first_name_gender", {})
	var pools: Dictionary = rs.employees.get("portraits", {})
	for g in ["female", "male"]:
		if (gender.get(g, []) as Array).has(first) and not (pools.get(g, []) as Array).is_empty():
			var pool: Array = pools[g]
			return int(pool[h % pool.size()])
	return h % PORTRAIT_COUNT


## Identifiant libre pour un employé qui rejoint une société (acheté à un joueur, gagné) : au-dessus des identifiants de candidats et de départ.
static func reserve_id(society: Dictionary, employees: Array, listings: Array) -> int:
	var id := maxi(int(society.get("next_employee_id", 0)), next_id(employees, listings))
	society.next_employee_id = id + 1
	return id


static func next_id(employees: Array, listings: Array = []) -> int:
	var best: int = 2000000
	for e in employees:
		best = maxi(best, int((e as Dictionary)["id"]) + 1)
	for offer: Dictionary in listings:
		if offer.get("seller") == "player" and offer.get("kind") == "employee":
			best = maxi(best, int(offer.employee.id) + 1)
	return best


## Candidats actuellement disponibles (ceux déjà embauchés sont retirés).
static func pool(rs: Ruleset, world_seed: int, tick: int, hired: Array) -> Array:
	var epoch: int = pool_epoch(rs, tick)
	var list: Array = []
	for i in int(rs.employees["pool_size"]):
		var c: Dictionary = candidate(rs, world_seed, epoch, i)
		if not hired.has(int(c["id"])):
			list.append(c)
	return list


## Employé de départ : rarité E, spécialisé dans le métier choisi.
static func starter(rs: Ruleset, family: String, id: int, name: String, origin := "") -> Dictionary:
	var st: Dictionary = rs.employees["starter"]
	var skills: Dictionary = {}
	for f in FAMILIES:
		skills[f] = int(st["skill"]) - 14
	skills[family] = int(st["skill"])
	return with_profile({"id": id, "name": name, "age": int(st["age"]), "rarity": str(st["rarity"]), "skills": skills, "spec": family, "assigned": 0, "suspended": false, "train_level": 1, "training": {}}, origin)


# --- Formation (une compétence, un point, payé en centimes) ---------------------------------------------------

static func training_cfg(rs: Ruleset) -> Dictionary:
	return rs.employees.get("training", {})


## Une formation est-elle en cours pour cet employé ?
static func is_training(e: Dictionary) -> bool:
	return not (e.get("training", {}) as Dictionary).is_empty()


## Prix (centimes) de la prochaine formation : base + (niveau de formation − 1) × palier. Le niveau est celui du lancement.
static func training_cost_cents(rs: Ruleset, e: Dictionary) -> int:
	var cfg: Dictionary = training_cfg(rs)
	return int(cfg.get("base_cents", 0)) + (maxi(int(e.get("train_level", 1)), 1) - 1) * int(cfg.get("step_cents", 0))


static func training_hours(rs: Ruleset) -> int:
	return maxi(int(training_cfg(rs).get("hours", 1)), 1)


static func skill_max(rs: Ruleset) -> int:
	return int(training_cfg(rs).get("skill_max", 100))


## "" si la compétence peut être entraînée, sinon la raison (unknown_skill, skill_max, already_training).
static func training_block(rs: Ruleset, e: Dictionary, skill: String) -> String:
	if is_training(e):
		return "already_training"
	if not (e["skills"] as Dictionary).has(skill):
		return "unknown_skill"
	if int((e["skills"] as Dictionary)[skill]) >= skill_max(rs):
		return "skill_max"
	return ""


## Effet attendu sur le poste occupé : rendement (‰) de l'équipe avant/après le point, ou {} si l'employé ne travaille nulle part.
static func training_preview(rs: Ruleset, state: GameState, e: Dictionary, skill: String) -> Dictionary:
	var out: Dictionary = {"skill": skill, "from": int((e["skills"] as Dictionary).get(skill, 0)), "cost": training_cost_cents(rs, e), "hours": training_hours(rs), "effect": ""}
	out["to"] = int(out["from"]) + 1
	if is_manager(e):
		return out
	var bid: int = int(e.get("assigned", 0))
	if bid == 0:
		return out
	for b in state.buildings:
		if int((b as Dictionary)["id"]) != bid:
			continue
		var family: String = str(rs.building(str((b as Dictionary)["type"]))["family"])
		var li: int = int(e.get("line", 0))
		var team: Array = state.team_of_line(bid, li)
		var after: Array = []
		for x in team:
			if int((x as Dictionary)["id"]) == int(e["id"]):
				var y: Dictionary = (x as Dictionary).duplicate(true)
				y["skills"][skill] = int(y["skills"][skill]) + 1
				after.append(y)
			else:
				after.append(x)
		out["yield_before"] = team_yield_permille(rs, team, family)
		out["yield_after"] = team_yield_permille(rs, after, family)
		out["building_id"] = bid
		out["line"] = li
	return out
