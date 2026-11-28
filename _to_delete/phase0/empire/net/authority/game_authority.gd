class_name GameAuthority
extends RefCounted
## Interface unique de l'autorité de jeu (D-01). Deux implémentations :
##   - LocalAuthority  : prototype / solo, tout en local.
##   - RemoteAuthority : serveur Godot headless (phase 6), même protocole de commandes.
## Le reste du jeu ne sait pas laquelle est active.

signal event_emitted(event: GameEvent)


func submit(_command: GameCommand) -> CommandResult:
	push_error("GameAuthority.submit() doit être surchargée")
	return CommandResult.rejected("not_implemented")


func current_tick() -> int:
	return 0
