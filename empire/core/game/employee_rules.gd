class_name EmployeeRules
extends RefCounted
## Employés (docs/EMPLOYEES.md, version simplifiée) : génération déterministe de candidats par
## « époque », valeur et salaire, efficacité d'un employé dans un bâtiment, rendement d'équipe.
## Un employé : { id, name, age, rarity, skills {famille: 0-100}, spec (famille), assigned (id de
## bâtiment, 0 = libre), suspended (salaire impayé) }.

const FAMILIES: Array = ["agriculture", "extraction", "transformation", "manufacturing", "commerce", "services_tech"]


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
	return value_cents(rs, e) * int(rs.employees["wage_permille_per_day"]) / 1000


static func pool_price_cents(rs: Ruleset, e: Dictionary) -> int:
	return value_cents(rs, e) * int(rs.employees["pool_markup_permille"]) / 1000


## Efficacité brute dans un bâtiment de la famille `family` : (compétence/100)^γ × (1 + affinité).
static func efficiency(rs: Ruleset, e: Dictionary, family: String) -> float:
	var skill: float = float((e["skills"] as Dictionary).get(family, 0)) / 100.0
	var gamma: float = float(rs.employees["gamma_permille"]) / 1000.0
	var aff: float = float(rs.employees["spec_bonus_permille"]) / 1000.0 if str(e["spec"]) == family else 0.0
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
	var avg: float = rng.randf_range(float(rar["avg_min"]), float(rar["avg_max"]))
	var spec: String = FAMILIES[rng.randi_range(0, FAMILIES.size() - 1)]
	var skills: Dictionary = {}
	for f in FAMILIES:
		var v: float = avg + rng.randf_range(-12.0, 8.0)
		if f == spec:
			v = avg + rng.randf_range(12.0, 22.0)
		skills[f] = clampi(int(round(v)), 5, 100)
	var firsts: Array = rs.employees["first_names"]
	var lasts: Array = rs.employees["last_names"]
	var is_mgr: bool = index % int(rs.employees["manager"]["index_modulo"]) == int(rs.employees["manager"]["index_modulo"]) - 1
	return {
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
	}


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
static func starter(rs: Ruleset, family: String, id: int, name: String) -> Dictionary:
	var st: Dictionary = rs.employees["starter"]
	var skills: Dictionary = {}
	for f in FAMILIES:
		skills[f] = int(st["skill"]) - 14
	skills[family] = int(st["skill"])
	return {"id": id, "name": name, "age": int(st["age"]), "rarity": str(st["rarity"]), "skills": skills, "spec": family, "assigned": 0, "suspended": false}
