# Sons et musique

Tous les fichiers sont sous licence **CC0 1.0** (domaine public). Licences vérifiées sur chaque page le **31 décembre 2026**.

**Changer un son ou un morceau** : remplace le fichier en gardant son nom (Ogg Vorbis), puis ouvre le projet dans Godot pour le réimporter. Mets à jour ce tableau et `empire/ui/credits_page.gd`. Les volumes sont en haut de `empire/services/game_audio.gd`.

## Sons (`sons/`)

| Fichier | Quand | Origine |
|---|---|---|
| `appui.ogg` | appui sur un bouton | Kenney, Interface Sounds, `click_001` |
| `fenetre.ogg` | fenêtre ouverte sans bouton (carte, parcelle) | Kenney, RPG Audio, `bookOpen` |
| `achat.ogg` | achat, construction, travaux ou formation lancés | Kenney, RPG Audio, `handleCoins2` |
| `vente.ogg` | vente terminée, annonce vendue, parcelle cédée | Kenney, RPG Audio, `handleCoins` |
| `fin.ogg` | production, travaux ou formation terminés | Kenney, Interface Sounds, `confirmation_001` |
| `message.ogg` | message ou notification | Kenney, Interface Sounds, `drop_004` |
| `niveau.ogg` | niveau gagné | Kenney, Music Jingles, `jingles_PIZZI10` |
| `recrutement.ogg` | recrutement révélé | Kenney, Music Jingles, `jingles_PIZZI02` |
| `recompense.ogg` | récompense ou mission récupérée | Kenney, Music Jingles, `jingles_PIZZI08` |

Pages : <https://kenney.nl/assets/interface-sounds>, <https://kenney.nl/assets/rpg-audio>, <https://kenney.nl/assets/music-jingles>.

Modifications : aigus adoucis (surtout les pièces), volume égalisé, mono.

## Musique (`musique/`, dans l'ordre de lecture)

| Fichier | Morceau | Auteur | Page |
|---|---|---|---|
| `exploration.ogg` | Exploration | johnclark | <https://opengameart.org/content/exploration-0> |
| `foret.ogg` | Beautiful Forest | nene | <https://opengameart.org/content/beautiful-forest-orchestra> |
| `ville.ogg` | Town Theme RPG | cynicmusic | <https://opengameart.org/content/town-theme-rpg> |

Modifications : même volume pour les trois (−20 LUFS), entrée et sortie en fondu ; « Exploration », une boucle de 21 secondes, est jouée quatre fois.

« Forest Charm », demandé au départ, n'est plus public sur OpenGameArt (« You are not authorized to access this page ») : sa licence ne peut pas être vérifiée. « Beautiful Forest » le remplace.
