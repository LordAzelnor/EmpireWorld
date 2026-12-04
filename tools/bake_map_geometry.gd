extends SceneTree
## Prépare les contours et les triangles tels que Godot les dessine. Le jeu ne lit que les entrées visibles.

const ROOT := "res://empire/atlas/"
const ORIGIN := AtlasInk.ORIGIN
const STEP := AtlasInk.STEP

func _initialize() -> void:
	var target := ROOT + "geometrie.bin"
	var output := FileAccess.open_compressed(target + ".tmp", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	output.store_32(0)
	var grid := {}
	var shapes := DataLoader.load_json(ROOT + "parcelles.json")
	var offsets := PackedInt32Array()
	offsets.resize(shapes.size() + 1)
	var boxes: Array[Rect2] = []
	boxes.resize(offsets.size())
	for id in range(1, offsets.size()):
		offsets[id] = output.get_position()
		var rings := []
		var bounds := Rect2()
		var occupied := {}
		for path in str(shapes[str(id)]).split("M", false):
			var ring := PackedVector2Array()
			for pair in path.trim_suffix("Z").split(" ", false):
				var xy := pair.split(",")
				ring.append(ORIGIN + Vector2(float(xy[0]), float(xy[1])))
			if ring.size() < 3:
				continue
			var box := Rect2(ring[0], Vector2.ZERO)
			for p in ring:
				box = box.expand(p)
			bounds = box if rings.is_empty() else bounds.merge(box)
			var lo := Vector2i(((box.position - ORIGIN) / STEP).floor())
			var hi := Vector2i(((box.end - ORIGIN) / STEP).floor())
			for y in range(lo.y, hi.y + 1):
				for x in range(lo.x, hi.x + 1):
					occupied[Vector2i(x, y)] = true
			ring.append(ring[0])
			rings.append(ring)
		boxes[id] = bounds
		output.store_var(rings)
		for key in occupied:
			if not grid.has(key):
				grid[key] = PackedInt32Array()
			grid[key].append(id)

	var palette := PackedColorArray()
	for biome: Dictionary in DataLoader.load_json(ROOT + "monde.json").biomes:
		palette.append(Color(biome.color))
	palette.append(Color("#b4b88e"))
	palette.append(Color("#587b79"))
	var fills := FileAccess.open(ROOT + "fills.bin", FileAccess.READ)
	var fills_index := DataLoader.load_json(ROOT + "fills.json")
	var tiles: Dictionary = DataLoader.load_json(ROOT + "tuiles.json").tiles
	var tile_offsets := {}
	for key: String in tiles:
		var xy := key.split(",")
		var coord := Vector2i(int(xy[0]), int(xy[1]))
		var origin := ORIGIN + Vector2(coord * STEP)
		var tile := {}
		for layer in ["coasts", "rivers", "lakeEdges"]:
			var lines := []
			for ring: Array in tiles[key].get(layer, []):
				var line := PackedVector2Array()
				for i in range(0, ring.size(), 2):
					line.append(ORIGIN + Vector2(ring[i], ring[i + 1]) / 1000)
				if line.size() >= 2:
					lines.append(line)
			tile[layer] = lines
		var points := PackedVector2Array()
		var colors := PackedColorArray()
		var offset: Array = fills_index[key]
		fills.seek(int(offset[0]))
		var end := fills.get_position() + int(offset[1])
		while fills.get_position() < end:
			var color := palette[fills.get_8()]
			for i in fills.get_32():
				points.append(origin + Vector2(fills.get_16(), fills.get_16()) / 1000)
				colors.append(color)
		tile.points = points
		tile.colors = colors
		tile_offsets[coord] = output.get_position()
		output.store_var(tile)
	var header := output.get_position()
	var sources := {}
	for file: String in ["parcelles.json", "tuiles.json", "fills.json", "fills.bin"]:
		sources[file] = FileAccess.get_sha256(ROOT + file)
	output.store_var({"grid": grid, "cells": offsets, "bounds": boxes, "tiles": tile_offsets, "sources": sources})
	output.seek(0)
	output.store_32(header)
	output.close()
	if DirAccess.rename_absolute(target + ".tmp", target) != OK:
		push_error("Écriture impossible de " + target)
		quit(1)
		return
	print("%d parcelles et %d tuiles préparées" % [shapes.size(), tiles.size()])
	quit()
