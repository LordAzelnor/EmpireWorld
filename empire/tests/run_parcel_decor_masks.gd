extends SceneTree
## EW-072 V02 · contrôle pixel par pixel des PNG distribués.
## Le polygone intérieur du kit exclut les deux berges, la chaussée et les accès.
const Art := preload("res://empire/ui/parcel_visuals.gd")
const LAND := "M92 402 836 34 1570 405 1490 476 848 788 152 452Z"
const FULL := Rect2i(0,0,1672,941)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Art.prepare()
	var protected := Image.create_empty(FULL.size.x,FULL.size.y,false,Image.FORMAT_RGBA8)
	var shapes := '<svg xmlns="http://www.w3.org/2000/svg" width="1672" height="941">'
	shapes += '<path fill="white" fill-rule="evenodd" d="M0 0H1672V941H0Z ' + LAND + '"/>'
	var scene := ParcelScene.new()
	for key: String in Art.slots:
		var center := Art.center(key) + ParcelScene.PAD_DROP
		var radius := scene.pad_radius({"radius":Art.slots[key].ring_rx})
		shapes += '<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="white"/>' % [center.x,center.y,radius.x,radius.y]
	scene.free()
	if protected.load_svg_from_string(shapes + '</svg>') != OK:
		quit(1)
		return
	# Chacune des trois variantes natives couvre les mêmes chemins aujourd'hui.
	var roads := {}
	for climate: Dictionary in Art._climates.values():
		if roads.has(climate.roads):
			continue
		var image := Image.load_from_file(ProjectSettings.globalize_path(Art.ROOT + str(climate.roads)))
		if image == null or image.get_size() != FULL.size:
			printerr("Chemin absent ", climate.roads)
			quit(1)
			return
		image.convert(Image.FORMAT_RGBA8)
		protected.blend_rect(image,FULL,Vector2i.ZERO)
		roads[climate.roads] = true
	var mask := protected.get_data()
	for i in range(3,mask.size(),4):
		mask[i] = 255 if mask[i] > 127 else 0
	protected.set_data(FULL.size.x,FULL.size.y,false,Image.FORMAT_RGBA8,mask)
	var layer := Image.create_empty(FULL.size.x,FULL.size.y,false,Image.FORMAT_RGBA8)
	var seen := {}
	var failures := 0
	for biome: String in Art._climates:
		for skin: String in ["","cerisiers","hiver","palais_dore","station_orbitale"]:
			for level in range(2,11):
				var key := Art.decor_key(biome,skin,level)
				if seen.has(key):
					continue
				seen[key] = true
				var source := Image.load_from_file(ProjectSettings.globalize_path(Art.ROOT + "decor/" + key + ".png"))
				if source == null or source.get_size() != FULL.size:
					printerr("Calque absent ", key)
					quit(1)
					return
				source.convert(Image.FORMAT_RGBA8)
				layer.blit_rect_mask(source,protected,FULL,Vector2i.ZERO)
				if not layer.is_invisible():
					var bounds := layer.get_used_rect()
					if failures < 10:
						printerr(key, " · intersection ",bounds)
					failures += 1
	print("EW-072 V02 · %d calques, %d chemins, six emplacements et lisières · %d intersections" % [seen.size(),roads.size(),failures])
	quit(0 if failures == 0 and seen.size() == 297 and roads.size() == 3 else 1)
