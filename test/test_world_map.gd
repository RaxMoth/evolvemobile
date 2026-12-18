extends TestCase

## The match map (README "Map Design"): Scenes/World/Map/jungle_map.txt is the
## source, tools/build_map.sh turns it into the map scene and the navigation
## mesh. Both must equal a fresh build, every wall, tree and rock is solid,
## everything that spawns stands on open ground, the art is the vector style of
## the characters, and the map is small enough for a match of minutes.

const Builder := preload("res://tools/map_builder.gd")
const WORLD := "res://Scenes/World/World.tscn"
const MAP := "res://Scenes/World/Map/JungleMap.tscn"
const NAVIGATION := "res://Scenes/World/world_navigation.tres"
const VLAD := "res://Scenes/NPCs/Hero/Heros/DMG/Vlad/Vlad.tscn"
const STALE := "stale: run tools/build_map.sh"


## The navigation mesh on a private map, to ask without a running world.
var _map: RID
var _region: RID


func _open_mesh(mesh: NavigationPolygon) -> void:
	_map = NavigationServer2D.map_create()
	NavigationServer2D.map_set_active(_map, true)
	_region = NavigationServer2D.region_create()
	NavigationServer2D.region_set_map(_region, _map)
	NavigationServer2D.region_set_navigation_polygon(_region, mesh)
	assert_true(await wait_for_nav_map(_map, mesh.vertices[0]), "the mesh answers")


func _close_mesh() -> void:
	NavigationServer2D.free_rid(_region)
	NavigationServer2D.free_rid(_map)


## How far `point` lies from where a body may stand (0 = on open ground).
func _gap(point: Vector2) -> float:
	return NavigationServer2D.map_get_closest_point(_map, point).distance_to(point)


func test_the_map_scene_is_a_fresh_build_of_the_text() -> void:
	var builder := Builder.new()
	assert_eq(builder.errors.size(), 0, "jungle_map.txt reads without errors: %s" % str(builder.errors))
	var fresh := builder.build(builder.tile_set())
	var shipped := (load(MAP) as PackedScene).instantiate() as WorldMap
	assert_eq(shipped.size, builder.world_rect().size, STALE)
	var nodes := fresh.find_children("*", "", true, false)
	assert_eq(shipped.find_children("*", "", true, false).size(), nodes.size(), STALE)
	var wrong := PackedStringArray()
	for node in nodes:
		var path := fresh.get_path_to(node)
		var twin := shipped.get_node_or_null(path)
		if twin == null or not _same(node, twin):
			wrong.append(str(path))
	assert_eq(wrong.size(), 0, "%s (%s)" % [STALE, ", ".join(wrong.slice(0, 5))])
	fresh.free()
	shipped.free()


func _same(a: Node, b: Node) -> bool:
	if a.get_class() != b.get_class():
		return false
	if a is Node2D and not (a as Node2D).position.is_equal_approx((b as Node2D).position):
		return false
	if a is TileMapLayer:
		return (a as TileMapLayer).tile_map_data == (b as TileMapLayer).tile_map_data
	if a is Sprite2D:
		return (a as Sprite2D).region_rect == (b as Sprite2D).region_rect
	if a is Line2D:
		return (a as Line2D).points.size() == (b as Line2D).points.size()
	return true


func test_the_navigation_mesh_is_a_fresh_bake_in_one_piece() -> void:
	var fresh := Builder.new().navigation()
	var shipped := load(NAVIGATION) as NavigationPolygon
	assert_eq(shipped.get_polygon_count(), fresh.get_polygon_count(), STALE)
	assert_eq(shipped.vertices.size(), fresh.vertices.size(), STALE)
	var off := 0
	for i in mini(shipped.vertices.size(), fresh.vertices.size()):
		if not shipped.vertices[i].is_equal_approx(fresh.vertices[i]):
			off += 1
	assert_eq(off, 0, STALE)
	assert_eq(shipped.agent_radius, Builder.AGENT_RADIUS, "bodies keep their distance")
	var world := (load(WORLD) as PackedScene).instantiate()
	assert_eq((world.get_node("Navigation") as NavigationRegion2D).navigation_polygon, shipped, "the World walks on it")
	for layer in world.find_children("*", "TileMapLayer", true, false):
		assert_false((layer as TileMapLayer).navigation_enabled, "%s brings no navigation of its own" % layer.name)
	world.free()


## The user's report: "the tile trees are walkable". Nobody can stand in a
## wall, a tree, a rock or a ruin, and the open ground is open.
func test_everything_that_looks_solid_is_solid() -> void:
	var builder := Builder.new()
	await _open_mesh(load(NAVIGATION) as NavigationPolygon)
	var walkable_walls := 0
	var closed_ground := 0
	# A cell under a wall: the trunks and a body's radius reach past its middle.
	var below_a_wall := Builder.FACE_HEIGHT + Builder.AGENT_RADIUS - Builder.CELL * 0.5 + 1.0
	for y in builder.size.y:
		for x in builder.size.x:
			var middle := (Vector2(x, y) + Vector2.ONE * 0.5) * Builder.CELL
			if builder.is_wall(x, y):
				if _gap(middle) < Builder.AGENT_RADIUS:
					walkable_walls += 1
			elif _gap(middle) > below_a_wall and not _near_a_prop(builder, middle):
				closed_ground += 1
	assert_eq(walkable_walls, 0, "no body in the thicket")
	assert_eq(closed_ground, 0, "the open ground is open")
	var solid := 0
	for thing in builder.props:
		var half: Vector2 = builder.table[thing["name"]]["solid"]
		if half.x <= 0.0:
			continue
		solid += 1
		assert_true(_gap(thing["at"]) >= minf(half.x, half.y), "%s at %s is solid" % [thing["name"], str(thing["at"])])
	assert_true(solid > 25, "trees, rocks and ruins stand on the map (%d)" % solid)
	_close_mesh()


func _near_a_prop(builder: Builder, point: Vector2) -> bool:
	for thing in builder.props:
		var half: Vector2 = builder.table[thing["name"]]["solid"]
		if absf(point.x - thing["at"].x) < half.x + Builder.AGENT_RADIUS and absf(point.y - thing["at"].y) < half.y + Builder.AGENT_RADIUS:
			return true
	return false


func test_camps_heroes_and_the_monster_start_on_open_ground() -> void:
	var world := (load(WORLD) as PackedScene).instantiate()
	await _open_mesh(load(NAVIGATION) as NavigationPolygon)
	for hero in world.get_node("Heros").get_children():
		assert_true(_gap((hero as Node2D).position) < 1.5, "%s" % hero.name)
	var slot := world.get_node("MonsterSlot") as MonsterSlot
	assert_true(_gap(slot.spawn_position) < 1.5, "the monster's place in the scene")
	var zone: Rect2 = world.get("monster_spawn_zone")
	assert_true(zone.has_point(slot.spawn_position), "inside its spawn zone")
	assert_true(Rect2(Vector2.ZERO, (world.get_node("%Map") as WorldMap).size).encloses(zone), "which lies on the map")
	var camps := world.find_children("*", "MobSpawnArea", true, false)
	assert_eq(camps.size(), 14, "the camps")
	for camp in camps:
		var at := (camp as Node2D).position
		assert_true(_gap(at) < 1.5, "%s" % camp.name)
		for i in 8:
			assert_true(_gap(at + Vector2.from_angle(TAU * i / 8.0) * 60.0) < 24.0, "%s has room for its mobs" % camp.name)
		for other in camps:
			if other != camp:
				assert_true(at.distance_to((other as Node2D).position) > 200.0, "%s and %s stand apart" % [camp.name, other.name])
	_close_mesh()
	world.free()


## Run length (README "Match length"): the way from the heroes to the far edge
## of the monster's zone takes a fraction of the 5-minute cap.
func test_the_map_is_crossed_in_well_under_a_minute() -> void:
	assert_eq(GameManager.DEFAULT_MAX_DURATION_SEC, 300.0, "a run never passes five minutes")
	var world := (load(WORLD) as PackedScene).instantiate()
	await _open_mesh(load(NAVIGATION) as NavigationPolygon)
	var from := (world.get_node("Heros").get_child(0) as Node2D).position
	var zone: Rect2 = world.get("monster_spawn_zone")
	for corner: Vector2 in [Vector2(zone.end.x, zone.position.y), zone.end]:
		var path := NavigationServer2D.map_get_path(_map, from, corner, true)
		var length := 0.0
		for i in range(1, path.size()):
			length += path[i - 1].distance_to(path[i])
		assert_true(length / 95.0 < 45.0, "a hero walks to %s in %.0f s" % [str(corner), length / 95.0])
	_close_mesh()
	world.free()


func test_camp_floors_show_their_own_picture() -> void:
	var builder := Builder.new()
	for pair: Array in [["BatCamp", "bat_ground"], ["HogCamp", "hog_ground"]]:
		var camp := (load("res://Scenes/World/MobSpawnArea/%s.tscn" % pair[0]) as PackedScene).instantiate()
		var ground := camp.get_node(^"Floor") as Sprite2D
		var region: Rect2 = builder.table[pair[1]]["region"]
		assert_eq(ground.region_rect, Rect2(region.position * Builder.ART_SCALE, region.size * Builder.ART_SCALE), "%s: the sheet moved" % pair[0])
		assert_near(ground.scale.x * Builder.ART_SCALE, 1.0, 0.001, "drawn at world size")
		camp.free()


## The characters are smooth vector art: so is the ground (it used to be a
## pixel tileset drawn with nearest filtering).
func test_the_ground_is_drawn_like_the_characters() -> void:
	for sheet: String in [Builder.TILES, Builder.PROPS]:
		var settings := ConfigFile.new()
		assert_eq(settings.load(sheet + ".import"), OK, sheet)
		assert_eq(settings.get_value("params", "svg/scale"), float(Builder.ART_SCALE), "%s is sharp at the closest zoom" % sheet)
		assert_true(settings.get_value("params", "mipmaps/generate"), "%s stays calm when zoomed out" % sheet)
	var world := (load(WORLD) as PackedScene).instantiate()
	for node in world.find_children("*", "CanvasItem", true, false):
		assert_true((node as CanvasItem).texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST, "%s: no pixel filtering" % node.name)
	assert_eq(world.find_children("*", "CanvasModulate", true, false).size(), 0, "nothing dims the rigs and the HUD")
	var map := world.get_node("%Map") as WorldMap
	assert_true(world.y_sort_enabled and map.y_sort_enabled and (map.get_node(^"Scenery") as Node2D).y_sort_enabled,
			"trees and characters sort by their feet")
	assert_true((map.get_node(^"Ground") as Node2D).z_index < -10, "the ground lies under the markers")
	world.free()


func test_the_minimap_knows_the_thicket() -> void:
	var builder := Builder.new()
	var map := (load(MAP) as PackedScene).instantiate() as WorldMap
	assert_true(map.is_in_group(&"WorldMap"), "found by the minimap")
	var picture := map.wall_texture().get_image()
	assert_eq(picture.get_size(), builder.size, "one texel per cell")
	var wrong := 0
	for y in builder.size.y:
		for x in builder.size.x:
			if (picture.get_pixel(x, y).r > 0.5) != builder.is_wall(x, y):
				wrong += 1
	assert_eq(wrong, 0, "white where the thicket stands")
	assert_eq(map.wall_texture(), map.wall_texture(), "made once")
	map.free()


## A tree never hides a fight: it turns see-through while somebody stands
## behind it, and comes back after.
func test_a_tree_turns_see_through_over_a_character() -> void:
	var map := (load(MAP) as PackedScene).instantiate() as WorldMap
	add_child(map)
	var tree: Sprite2D = null
	for prop in map.get_node(^"Scenery").get_children():
		if prop is Sprite2D and WorldMap._picture(prop as Sprite2D).size.y > 100.0:
			tree = prop
			break
	assert_true(tree != null, "a tall tree on the map")
	var picture := WorldMap._picture(tree)
	var vlad := await spawn_frozen(VLAD, Vector2(-500, -500))
	var steps := ceili((1.0 / map.check_hz + map.fade_sec) * 60.0) + 12
	vlad.global_position = picture.get_center() + Vector2(0, WorldMap.BODY_HEIGHT * 0.5)
	assert_true(vlad.global_position.y < tree.position.y, "behind the tree")
	await wait_frames(steps)
	assert_near(tree.self_modulate.a, map.hidden_alpha, 0.02, "see-through")
	vlad.global_position = tree.position + Vector2(0, 30)
	await wait_frames(steps)
	assert_near(tree.self_modulate.a, 1.0, 0.02, "whole again in front of it")
	vlad.queue_free()
	map.queue_free()
	await wait_frames(2)
