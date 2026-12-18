extends Node
## Autoload : point d'accès à l'autorité de jeu courante (locale en solo, distante en ligne).
## Relaie ses événements vers le bus. Le reste du jeu n'appelle que `send` (et lit `current`).

signal status_changed(status: String)   # connexion : "online" | "reconnecting" | "offline" (l'autorité distante seulement)
signal pending_changed(count: int)

var current: GameAuthority
var is_remote: bool = false
## Le jeu démarre dans le monde en ligne persistant. Seuls les outils de test / de capture (et `--solo`, pour le développement) le mettent à false.
var online_default: bool = true


func _ready() -> void:
	use_local()


## Adresse du monde en ligne : --server, variable EMPIRE_SERVER, réglage server_url, sinon `empire/data/online.json`. "" = solo demandé.
func online_url() -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.has("--solo") or not online_default:
		return ""
	var i: int = args.find("--server")
	if i >= 0 and i + 1 < args.size():
		return args[i + 1]
	if OS.get_environment("EMPIRE_SERVER") != "":
		return OS.get_environment("EMPIRE_SERVER")
	if GameSettings.values.has("server_url"):
		var configured := str(GameSettings.get_value("server_url"))
		if configured != "" or OS.is_debug_build():
			return configured
	var f: FileAccess = FileAccess.open("res://empire/data/online.json", FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if typeof(parsed) == TYPE_DICTIONARY:
			return str((parsed as Dictionary).get("server_url", ""))
	return ""


func use_local() -> void:
	if current is RemoteAuthority and not DataRegistry.ruleset.published.is_empty():
		WorldContent.apply(DataRegistry.ruleset,[],true)
	_unbind_remote()
	is_remote = false
	var local := LocalAuthority.new()
	local.boost_phase = GameClock.tick_phase_ms
	_bind(local)


## Monde en ligne : l'autorité distante est créée ici, la connexion (login) est faite par l'écran de connexion.
func use_remote(base_url: String) -> RemoteAuthority:
	_unbind_remote()
	var remote := RemoteAuthority.new(self, base_url)
	remote.status_changed.connect(func(s: String) -> void: status_changed.emit(s))
	remote.pending_changed.connect(func(n: int) -> void: pending_changed.emit(n))
	is_remote = true
	_bind(remote)
	return remote


func _unbind_remote() -> void:
	if current is RemoteAuthority:
		(current as RemoteAuthority).dispose()


func _bind(authority: GameAuthority) -> void:
	if current != null and current.event_emitted.is_connected(_on_event):
		current.event_emitted.disconnect(_on_event)
	current = authority
	current.event_emitted.connect(_on_event)


## Envoie une commande sans bloquer l'interface. `on_done(result: CommandResult)` est appelé :
##   - tout de suite en solo (réponse immédiate) ;
##   - en ligne, quand le serveur a répondu définitivement (accepté ou refusé avec son motif), APRÈS la mise à jour de l'état affiché.
## Tant que la réponse n'est pas là, `pending_changed` indique le nombre d'actions en attente (le HUD l'affiche).
func send(command: GameCommand, on_done: Callable = Callable()) -> void:
	if current is RemoteAuthority:
		(current as RemoteAuthority).submit_async(command, on_done)
		return
	var result: CommandResult = current.submit(command)
	if on_done.is_valid():
		on_done.call(result)


## Usage synchrone hérité (solo, tests). En ligne, le résultat est « en attente » : préférer `send`.
func submit(command: GameCommand) -> CommandResult:
	return current.submit(command)


func _on_event(event: GameEvent) -> void:
	EventBus.publish(event)
