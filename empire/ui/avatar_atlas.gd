class_name AvatarAtlas
extends RefCounted
## Les 100 avatars de profil (CC0, voir empire/assets/AVATARS.txt) : planche `empire/assets/avatars_atlas.webp` de 10 × 10 cases de 128 px.
## Un avatar est un numéro de 1 à 100 (0 = aucun, le HUD affiche alors l'initiale). Chaque case est extraite en texture autonome
## (nécessaire au masque rond de `avatar_rond.gdshader`, qui suppose une texture entière) et mise en cache.

const ATLAS_PATH: String = "res://empire/assets/avatars_atlas.webp"
const CELL: int = 128
const COLS: int = 10
const COUNT: int = 100

static var _image: Image = null
static var _cache: Dictionary = {}


## Texture de l'avatar `index` (1 à 100), ou null (0 ou hors plage).
static func texture(index: int) -> Texture2D:
	if index < 1 or index > COUNT:
		return null
	if _cache.has(index):
		return _cache[index]
	if _image == null:
		var atlas: Texture2D = load(ATLAS_PATH) as Texture2D
		if atlas == null:
			return null
		_image = atlas.get_image()
		if _image == null:
			return null
		if _image.is_compressed():
			_image.decompress()
	var i: int = index - 1
	var tex: ImageTexture = ImageTexture.create_from_image(_image.get_region(Rect2i((i % COLS) * CELL, (i / COLS) * CELL, CELL, CELL)))
	_cache[index] = tex
	return tex
