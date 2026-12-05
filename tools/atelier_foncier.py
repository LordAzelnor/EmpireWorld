"""Génère et vérifie le barème commun au client et à l'autorité du monde."""

import argparse
import json
from decimal import Decimal, ROUND_HALF_UP, getcontext
from itertools import islice
from pathlib import Path


getcontext().prec = 70
ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "empire/data"
CONFIG = json.loads((DATA / "atelier_foncier.json").read_bytes())
ATLAS = json.loads((ROOT / "empire/atlas/monde.json").read_bytes())
RESERVE = json.loads((ROOT / "empire/atlas/retrait.json").read_bytes())
DEFINITIONS = json.loads((DATA / "buildings.json").read_bytes())
PRODUCTS = {p["id"]: p for p in DEFINITIONS["products"]}
BUILDINGS = {b["id"]: b for b in DEFINITIONS["buildings"]}
GRADES = {r["id"]: r["price"] for r in ATLAS["rarities"]}
WORLD_SIZE = 5250
MAX_SAFE_CENTS = 2**53 - 1


def daily_income(owned, profile):
    model = CONFIG["simulation"]
    employed = Decimal(owned) * model[profile + "_active_percent"] / 100
    sites = min(Decimal(model[profile + "_active_limit"]), max(Decimal(1), employed))
    net_dollars = Decimal(model["sales_cents"] - model["wages_cents"]) / 100
    real_days = Decimal(model["sample_game_days"] * 24) / model["game_hours_per_real_day"]
    return sites * net_dollars / real_days


def reference_income(owned):
    measured = CONFIG["r95_overrides_daily_cents"].get(str(owned))
    if measured is None:
        return daily_income(owned, "optimized")
    if type(measured) is not int or measured <= 0:
        raise ValueError(f"R95({owned}) doit être exprimé en centimes positifs par jour réel.")
    return Decimal(measured) / 100


def floor_prices(reference):
    anchors = {int(rank): Decimal(price) for rank, price in CONFIG["anchors_dollars"].items()}
    top = CONFIG["exceptional_rank"]
    days = CONFIG["savings_days"]
    anchors[top] = days * reference(top - 1)
    growth = 1 + Decimal(CONFIG["growth_bps"]) / 10000
    previous = anchors[1]
    for rank in range(1, WORLD_SIZE + 1):
        if rank > top:
            previous = max(previous * growth, days * reference(rank - 1))
        elif rank in anchors:
            previous = anchors[rank]
        else:
            left = max(i for i in anchors if i < rank)
            right = min(i for i in anchors if i > rank)
            fraction = Decimal(rank - left) / (right - left)
            previous = anchors[left] * (anchors[right] / anchors[left]) ** fraction
        yield previous


def sector_effects(grade, family):
    effect = CONFIG["effect_by_sector"][family]
    traits = {effect: CONFIG["grade_rate_permille"][grade]}
    if grade in CONFIG["compound_grades"] and effect in ("yield", "saving"):
        traits["speed"] = 50
    return traits


def site_effects(plot):
    grade = plot["rarity"]
    families = [plot["type"]]
    if plot["type2"] and grade in CONFIG["secondary_from_grades"]:
        families.append(plot["type2"])
    return {family: sector_effects(grade, family) for family in families}


def reference_flows(building):
    """Valeur vendable et coût des matières en dollars par heure de jeu."""
    if building.get("sales"):
        fruit = PRODUCTS["fruit"]
        turnover = Decimal(fruit["base_price_cents"]) * fruit["sale_speed_milli"] / 100000
        return turnover, turnover * (1 - Decimal(CONFIG["retail_margin_bps"]) / 10000)
    recipes = building.get("recipes") or [building.get("recipe")]
    recipe = recipes[0]
    if not recipe:
        return Decimal(0), Decimal(0)

    def hourly_value(items):
        cents = sum(i["qty"] * PRODUCTS[i["product"]]["base_price_cents"] for i in items)
        return Decimal(cents) / (100 * recipe["cycle_hours"])

    return hourly_value(recipe["outputs"]), hourly_value(recipe["inputs"])


def gain(building, effects):
    turnover, inputs = reference_flows(building)
    speed = 1 + Decimal(effects.get("speed", 0) + effects.get("retail", 0)) / 1000
    yield_factor = 1 + Decimal(effects.get("yield", 0)) / 1000
    materials = 1 - Decimal(effects.get("saving", 0)) / 1000
    improved = speed * (turnover * yield_factor - inputs * materials)
    return max(Decimal(0), improved - (turnover - inputs))


def coefficient(grade, effects):
    witnesses = CONFIG["reference_buildings"]
    gains = sum(gain(BUILDINGS[witnesses[family]], traits) for family, traits in effects.items())
    rarity = Decimal(GRADES[grade]) / GRADES["H"]
    return rarity + Decimal(gains) / CONFIG["standard_margin_dollars_hour"]


def cents(dollars):
    return int((dollars * 100).to_integral_value(rounding=ROUND_HALF_UP))


def generate():
    floors = []
    for price in floor_prices(reference_income):
        if cents(price) > MAX_SAFE_CENTS:
            break
        floors.append(price)
    classes, class_ids = [], {}

    def add_class(grade, effects):
        key = (grade, json.dumps(effects, sort_keys=True))
        if key not in class_ids:
            factor = coefficient(grade, effects)
            payable = (cents(floor * factor) for floor in floors)
            class_ids[key] = len(classes)
            classes.append({"grade": grade, "effects": effects,
                            "prices": [p for p in payable if p <= MAX_SAFE_CENTS]})
        return class_ids[key]

    base = {grade: add_class(grade, {}) for grade in GRADES}
    by_id = [None] * WORLD_SIZE
    plots = (plot for region in ATLAS["regions"]
             for plot in region["plots"] + RESERVE[region["id"]]["plots"])
    for plot in sorted(plots, key=lambda p: p["id"]):
        index = plot["id"] - 1
        if not 0 <= index < WORLD_SIZE or by_id[index] is not None:
            raise ValueError(f'Identifiant de parcelle invalide ou dupliqué : {plot["id"]}')
        by_id[index] = add_class(plot["rarity"], site_effects(plot))
    if None in by_id:
        raise ValueError("Identifiant de parcelle absent du barème.")
    return {
        "version": 1,
        "r95_daily_cents": [cents(reference_income(n)) for n in range(WORLD_SIZE)],
        "base": base,
        "sector_effects": {grade: {family: sector_effects(grade, family) for family in CONFIG["effect_by_sector"]}
                           for grade in GRADES},
        "plots": by_id,
        "classes": classes,
        "project_hourly_cents": {b["id"]: [float(v * 100) for v in reference_flows(b)]
                                 for b in DEFINITIONS["buildings"]},
    }


def report():
    days = {profile: Decimal(0) for profile in ("regular", "optimized")}
    initial_cents = CONFIG["simulation"]["initial_cash_dollars"] * 100
    spent = 0
    for rank, floor in enumerate(islice(floor_prices(reference_income), 100), 1):
        price = cents(floor)
        available = max(0, initial_cents - spent)
        to_save = Decimal(max(0, price - available)) / 100
        for profile in days:
            days[profile] += to_save / daily_income(rank - 1, profile)
        spent += price
        if rank in (30, 40, 50, 100):
            print(rank, f"{Decimal(spent)/100:.2f}", *(f"{value:.2f}" for value in days.values()))


def check_examples():
    million = Decimal(1_000_000)
    flat = list(islice(floor_prices(lambda owned: million), 101))
    payable = [cents(flat[n - 1]) for n in (39, 40, 41, 50, 100, 101)]
    assert payable == [2996946048, 6000000000, 6480000000, 12953549984, 607542382003, 656145772564]
    assert sum(cents(price) for price in flat[40:100]) == 8120822157044
    shock = islice(floor_prices(lambda owned: 5 * million if owned == 49 else million), 49, 51)
    assert [cents(price) for price in shock] == [30000000000, 32400000000]

    plot = next(p for r in ATLAS["regions"] for p in r["plots"] if p["id"] == 570)
    effects = site_effects(plot)
    orchard = BUILDINGS["orchard"]
    assert gain(orchard, effects["agriculture"]) == Decimal("1.60")
    land = cents(flat[39] * coefficient(plot["rarity"], effects))
    assert land == 13497142857 and land + orchard["cost_cents"] == 13497362857
    assert gain(BUILDINGS["supermarket"], {"retail": 100}) == Decimal("0.60")
    assert coefficient("H", {}) == 1
    assert coefficient("F", {**effects, "commerce": {"retail": 100}}) > coefficient("F", effects)
    levels = json.loads((DATA / "levels.json").read_bytes())["building"]["upgrade_cost_mult_permille"]
    upgrades = sum(orchard["cost_cents"] * rate // 1000 for rate in levels[2:])
    assert orchard["cost_cents"] + upgrades == 11638000


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="Enregistrer le barème recalculé.")
    args = parser.parse_args()
    check_examples()
    output = json.dumps(generate(), ensure_ascii=False, separators=(",", ":")) + "\n"
    target = DATA / "foncier_prix.json"
    if args.write:
        target.write_bytes(output.encode("utf-8"))
    elif output != target.read_text(encoding="utf-8"):
        raise SystemExit("Barème à régénérer avec --write")
    report()
