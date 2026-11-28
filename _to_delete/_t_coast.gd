extends SceneTree
func _initialize() -> void:
	var t0: int = Time.get_ticks_msec()
	var g: CoastGeometry = CoastGeometry.load_default()
	print("terres ", g.land_rings.size(), " triangles ", g.land_indices.size() / 3, " lacs ", g.lake_rings.size(), " triangles ", g.lake_indices.size() / 3, " échecs ", g.failed_rings, " ms ", Time.get_ticks_msec() - t0)
	print("Paris ", g.contains_land(2.35, 48.85), " Atlantique ", g.contains_land(-30, 0), " Sahara ", g.contains_land(10, 25), " lac Victoria ", g.contains_land(33, -1))
	quit(0)
