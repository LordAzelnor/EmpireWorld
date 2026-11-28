class_name GameAuthority
extends RefCounted
## Interface unique de l'autorité de jeu (D-01). Deux implémentations :
##   - LocalAuthority  : prototype / solo, tout en local.
##   - RemoteAuthority : serveur Godot headless (phase 6), même protocole de commandes.
## Le reste du jeu ne sait pas laquelle est active.

signal event_emitted(event: GameEvent)


## Démarre la partie (génère/charge le monde, charge la sauvegarde ou se connecte).
func start(_rs: Ruleset, _world_seed: int, _save_path: String = "") -> void:
	pass


func submit(_command: GameCommand) -> CommandResult:
	push_error("GameAuthority.submit() doit être surchargée")
	return CommandResult.rejected("not_implemented")


## Fait avancer le temps de jeu de `hours` heures (le serveur le fait seul ; en local, le client
## relaie l'horloge). Les événements produits sont émis via event_emitted.
func advance(_hours: int) -> void:
	pass


func current_tick() -> int:
	return 0


## Monde généré (régions, parcelles). Côté serveur distant : reçu à la connexion.
func world() -> Dictionary:
	return {}


## Copie de l'état de la partie du joueur (GameState.to_dict()). Lecture seule.
func snapshot() -> Dictionary:
	return {}
