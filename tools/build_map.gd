extends SceneTree

## Builds the match map from Scenes/World/Map/jungle_map.txt (see
## tools/map_builder.gd for the format): the tile set, the map scene and the
## navigation mesh. Run after editing the text or redrawing the world art,
## through tools/build_map.sh (a temp copy of the project).

const Builder := preload("res://tools/map_builder.gd")
const TILE_SET := "res://Scenes/World/Map/jungle_tiles.tres"
const MAP := "res://Scenes/World/Map/JungleMap.tscn"
## The map scene's uid: every build keeps it, so World.tscn's reference holds.
const MAP_UID := "uid://ohiev2byr6rl"
const NAVIGATION := "res://Scenes/World/world_navigation.tres"


func _initialize() -> void:
	var builder := Builder.new()
	for problem in builder.errors:
		push_error("jungle_map.txt: " + problem)
	if not builder.errors.is_empty():
		quit(1)
		return
	var tiles := builder.tile_set()
	ResourceSaver.save(tiles, TILE_SET)
	tiles.take_over_path(TILE_SET)
	var root_node := builder.build(tiles)
	var scene := PackedScene.new()
	scene.pack(root_node)
	var failed := ResourceSaver.save(scene, MAP) != OK
	failed = ResourceSaver.set_uid(MAP, ResourceUID.text_to_id(MAP_UID)) != OK or failed
	var nav := builder.navigation()
	failed = ResourceSaver.save(nav, NAVIGATION) != OK or failed or nav.get_polygon_count() == 0
	var props := root_node.get_node(^"Scenery").get_child_count()
	print("MAP cells=%s px=%s props=%d nav_polygons=%d nav_vertices=%d pockets_dropped=%d" % [
		str(builder.size), str(builder.world_rect().size), props, nav.get_polygon_count(), nav.vertices.size(), builder.islands - 1])
	root_node.free()
	quit(1 if failed else 0)
