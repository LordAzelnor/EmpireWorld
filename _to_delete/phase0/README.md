# Empire World

Jeu de gestion économique multijoueur — Godot 4 (GDScript), mobile en priorité (paysage), PC ensuite.
Conception complète dans `docs/` (GDD, ECONOMY, EMPLOYEES, MAP_AND_LAND, PROGRESSION, TECHNICAL_ARCHITECTURE, ROADMAP).

## État : phase 0 — fondations

Le projet contient la structure, les types de base et la chaîne commande → autorité → événement. Il n'y a pas encore de gameplay.

> **Ce code n'a pas pu être exécuté lors de sa création** (Godot n'était pas disponible dans l'environnement de rédaction). Premier réflexe : lancer les tests ci-dessous et me transmettre les messages d'erreur éventuels.

## Démarrage

1. Installer **Godot 4.3 ou plus récent** (version « Standard », pas .NET) : https://godotengine.org/download
2. Dans Godot : *Importer* → sélectionner `project.godot`.
3. Lancer avec F5 : un écran sombre doit afficher « Données : OK », l'échelle de temps (x24, tick = 150 s) et « Autorité locale : OK ».

## Tests (headless)

```
godot --headless --path . --import
godot --headless --path . --script res://empire/tests/run_tests.gd
```

Sous Windows, utiliser l'exécutable console de Godot (`Godot_v4.x-stable_win64_console.exe`) à la place de `godot`.
La première commande (import) est nécessaire une seule fois : elle génère le cache des classes (`class_name`). Le code de sortie est 0 si tout est vert.

## Structure

```
empire/
  core/        Logique pure (sans Node) : util (Money, Units, GameRng), sim (GameTime), data (Ruleset, DataValidator)
  data/        Définitions en JSON : raretés S→H, familles, niveaux et plafonds de parcelles, monde
  net/         Protocole (GameCommand, GameEvent, CommandResult) et autorités (GameAuthority, LocalAuthority)
  services/    Autoloads minces : DataRegistry, EventBus, Session, Store, Authority, GameClock
  features/    Un dossier par fonctionnalité visible (boot pour l'instant)
  ui/          Thème et composants (à venir)
  tests/       Tests headless
docs/          Documents de conception
tools/         Générateur de monde, simulateur d'économie (à venir)
```

## Règles d'architecture (extraits de `docs/TECHNICAL_ARCHITECTURE.md`)

- `core/` ne dépend jamais de `Node`, `SceneTree` ni `Input` ; `features/` peut dépendre de `core/`, jamais l'inverse.
- Les écrans n'écrivent jamais l'état : ils envoient une **commande** à l'autorité et réagissent aux **événements**.
- Argent en **centimes** (`Money`), quantités en **milli-unités** (`Units`) : jamais de float.
- Tout aléa de simulation passe par `GameRng.derive(world_seed, entity_id, tick, purpose)` : résultats reproductibles.
- Les règles sont des **données** (`empire/data/*.json`), validées au chargement.
- Godot lit les nombres JSON comme des float : convertir avec `int()`.

## Prochaines étapes

1. Valider les tests chez vous (et corriger ce qui doit l'être).
2. Générateur de monde (`tools/`) : régions, ≥ 40 parcelles par joueur, types, raretés, polygones pré-triangulés.
3. Phase 1 : tranche verticale solo (société, entreprise, parcelle, blé → farine → pain → vente).
