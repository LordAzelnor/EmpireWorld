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


## L’API renvoie explicitement null quand le joueur retire son avatar.
static func index_in(profile: Dictionary) -> int:
	var value: Variant = profile.get("avatar")
	return int(value) if value != null else 0


static func prepare() -> bool:
	if _image == null:
		var atlas: Texture2D = load(ATLAS_PATH) as Texture2D
		if atlas == null:
			return false
		_image = atlas.get_image()
		if _image == null:
			return false
		if _image.is_compressed() and _image.decompress() != OK:
			_image = null
			return false
	return true


## Texture de l'avatar `index` (1 à 100), ou null (0 ou hors plage).
static func texture(index: int) -> Texture2D:
	if index < 1 or index > COUNT:
		return null
	if _cache.has(index):
		return _cache[index]
	if not prepare():
		return null
	var i: int = index - 1
	var tex: ImageTexture = ImageTexture.create_from_image(_image.get_region(Rect2i((i % COLS) * CELL, (i / COLS) * CELL, CELL, CELL)))
	_cache[index] = tex
	return tex


## Pastille ronde d'un joueur : avatar dans un anneau vert, ou initiale du pseudo si le joueur n'en a pas choisi.
## Remplit tout son parent (qui fixe la taille) ; `side` sert au rayon et à la taille de l'initiale.
static func badge(avatar: int, pseudo: String, side: float) -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring := Panel.new()
	ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var st := StyleBoxFlat.new()
	st.bg_color = UiTheme.NAVY_DARK
	st.set_corner_radius_all(int(side / 2.0))
	st.set_border_width_all(2)
	st.border_color = UiTheme.GREEN
	ring.add_theme_stylebox_override("panel", st)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(ring)
	var tex: Texture2D = texture(avatar)
	if tex != null:
		var face := TextureRect.new()
		face.texture = tex
		face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		face.stretch_mode = TextureRect.STRETCH_SCALE
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 3)
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://empire/ui/rank_banners/avatar_rond.gdshader")
		face.material = mat
		face.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(face)
	else:
		var ini := UiTheme.a_label(pseudo.strip_edges().left(1).to_upper(), int(side * 0.5), UiTheme.A_TEXT, true)
		ini.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ini.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ini.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		root.add_child(ini)
	return root
