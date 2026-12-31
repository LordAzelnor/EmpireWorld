extends "res://empire/tests/gameplay_ui_test.gd"
## EW-070 · Sons et musique : quel événement donne quel son, rafales, réglages, arrière-plan, enchaînement des morceaux, fichiers.
##   godot --headless --path . --script res://empire/tests/run_audio_tests.gd
## Avec une vraie sortie audio (« -- --ecoute »), vérifie aussi que la musique avance, s'arrête en arrière-plan et reprend.

const Reveal := preload("res://empire/ui/recruit_reveal.gd")

var audio: GameAudio
var heard: Array = []


func _initialize() -> void:
	_run.call_deferred()


## Oublie les sons déjà joués : chaque vérification part d'un silence.
func _quiet() -> void:
	heard.clear()
	audio._last.clear()
	audio._last_event = -GameAudio.EVENT_GAP


func _publish(type: String, payload := {}) -> void:
	root.get_node("EventBus").publish(GameEvent.make(type, payload, 0))


func _run() -> void:
	await settle()
	var settings := root.get_node("GameSettings")
	settings.set_value("sound", true)
	settings.set_value("music", true)
	audio = GameAudio.of(self)
	check(GameAudio.of(self) == audio, "un seul lecteur, même demandé deux fois de suite")
	await settle()
	check(root.get_node_or_null("GameAudio") == audio, "le lecteur vit sous la racine")
	audio.played.connect(heard.append)

	# Fichiers : tous présents, courts pour les sons, assez longs pour la musique.
	for name: String in GameAudio.SOUNDS:
		var length: float = GameAudio.SOUNDS[name].get_length()
		check(length > 0.02 and length < 1.2, "son court : %s (%.2f s)" % [name, length])
	for path: String in GameAudio.MUSIC:
		var song := load(path) as AudioStream
		check(song != null and song.get_length() > 60.0, "morceau lisible : " + path)
	check(GameAudio.MUSIC.size() == 3, "trois morceaux")
	check(GameAudio.SOUND_DB <= -6.0 and GameAudio.MUSIC_DB <= -10.0, "volumes bas")
	for type: String in GameAudio.EVENTS:
		check(GameAudio.SOUNDS.has(GameAudio.EVENTS[type]), "son connu pour " + type)

	# Boutons et fenêtres.
	_quiet()
	var button := Button.new()
	button.text = "Essai"
	button.size = Vector2(120, 60)
	root.add_child(button)
	await settle()
	await press(button)
	check(heard == ["appui"], "un appui sur un bouton : " + str(heard))
	button.pressed.emit()
	button.pressed.emit()
	check(heard.size() <= 2, "un double appui ne crépite pas")
	button.reparent(self.current_scene if self.current_scene != null else audio)
	_quiet()
	button.pressed.emit()
	check(heard == ["appui"], "un bouton déplacé ne sonne qu'une fois")
	button.queue_free()
	_quiet()
	var window := NightWindow.new()
	root.add_child(window)
	check(heard == ["fenetre"], "une fenêtre ouverte sans bouton : " + str(heard))
	window.queue_free()
	await settle()

	# Événements.
	for pair: Array in [["ParcelAcquired", "achat"], ["MaterialsBought", "achat"], ["SaleDone", "vente"], ["ListingSold", "vente"], ["ProductionOrderDone", "fin"],
			["BuildingUpgraded", "fin"], ["TrainingDone", "fin"], ["LevelUp", "niveau"], ["DailyClaimed", "recompense"]]:
		_quiet()
		_publish(pair[0])
		check(heard == [pair[1]], "%s donne « %s » : %s" % [pair[0], pair[1], heard])
	_quiet()
	_publish("ListingSold", {"quiet": true})
	_publish("ProductSold")
	_publish("MarketTick")
	check(heard.is_empty(), "le flux régulier des ventes reste silencieux")
	_quiet()
	for i in 40:
		_publish("ProductionOrderDone")
		_publish("SaleDone")
	audio.play("message")
	check(heard == ["fin"], "quarante fins d'un coup : un seul son")
	_publish("LevelUp")
	check(heard == ["fin", "niveau"], "un grand moment passe toujours")

	# Recrutement révélé.
	_quiet()
	var reveal := Reveal.new("Essai")
	reveal.revealed.connect(audio.play.bind("recrutement"))
	root.add_child(reveal)
	await settle()
	_quiet()
	reveal._rules = root.get_node("DataRegistry").ruleset
	reveal.phase = "opening"
	reveal.show_results()
	check(heard.has("recrutement"), "recrutement révélé : " + str(heard))
	heard.clear()
	reveal.show_results()
	check(heard.is_empty(), "le résultat affiché ne sonne pas deux fois")
	reveal.queue_free()
	await settle()

	# Réglages.
	_quiet()
	settings.set_value("sound", false)
	_publish("LevelUp")
	audio.play("appui")
	check(heard.is_empty(), "effets sonores coupés")
	settings.set_value("sound", true)
	audio.play("appui")
	check(heard == ["appui"], "effets sonores rallumés")
	check(audio.track == -1, "pas de musique pendant le chargement")
	audio.start_music()
	check(audio.track == 0, "premier morceau")
	audio._next()
	audio._next()
	check(audio.track == 2, "les morceaux s'enchaînent")
	audio._next()
	check(audio.track == 0, "puis recommencent")
	settings.set_value("music", false)
	check(audio.track == -1 and not audio._music.playing, "musique coupée")
	audio._next()
	check(audio.track == -1, "une musique coupée ne repart pas seule")
	settings.set_value("music", true)
	check(audio.track == 0, "musique rallumée")

	# Arrière-plan.
	_quiet()
	audio.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	audio.play("appui")
	_publish("LevelUp")
	check(audio.away and (audio._music.stream_paused or audio._mute) and heard.is_empty(), "silence en arrière-plan")
	settings.set_value("music", false)
	settings.set_value("music", true)
	check(audio._music.stream_paused or audio._mute, "rallumer la musique en arrière-plan ne la fait pas entendre")
	audio.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	check(not audio.away and not audio._music.stream_paused, "reprise au retour")
	if "--ecoute" in OS.get_cmdline_user_args() and not audio._mute:
		await _listen()

	# Nouvelle notification dans le jeu : le numéro augmente, la lecture ne le change pas.
	var center := NotificationCenter.new()
	center.push("event", "Un")
	var last := center.latest()
	center.mark_all_read()
	check(center.latest() == last, "lire une notification n'en fait pas une nouvelle")
	center.push("event", "Deux")
	check(center.latest() == last + 1, "une nouvelle notification est repérée")
	print("DONE audio ", errors, " échec(s)")
	quit(errors)


func _listen() -> void:
	AudioServer.set_bus_mute(0, true)   # la lecture est réelle, mais rien ne sort des haut-parleurs
	await create_timer(1.0).timeout
	var at := audio._music.get_playback_position()
	check(at > 0.3, "la musique avance (%.2f s)" % at)
	audio.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await create_timer(0.3).timeout
	at = audio._music.get_playback_position()
	await create_timer(0.8).timeout
	check(absf(audio._music.get_playback_position() - at) < 0.05, "elle s'arrête en arrière-plan")
	audio.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	await create_timer(0.8).timeout
	check(audio._music.get_playback_position() > at + 0.3, "elle reprend où elle en était")
	audio._music.seek(audio._music.stream.get_length() - 0.5)
	await create_timer(1.0).timeout
	check(not audio._music.playing and not audio._rest.is_stopped(), "un silence après le morceau")
	audio._rest.start(0.1)
	await create_timer(0.8).timeout
	check(audio.track == 1 and audio._music.playing, "le morceau suivant part seul")
