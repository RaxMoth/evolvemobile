extends RefCounted

## Turns the match map's source, Scenes/World/Map/jungle_map.txt, into what the
## World draws and walks on: the map scene (tile layers, scenery) and the
## navigation mesh. tools/build_map.gd writes both to disk; test_world_map
## builds them again and compares, so neither is ever edited by hand.
##
## The text: `size <columns> <rows>`, then `map` and one line per row of cells
## (CELL px each): # thicket (solid), " darker meadow, . grass. Then one line
## per thing, in cells from the top left: `trail <width> <x>,<y> <x>,<y> ...`
## (trodden earth curving through the points), `prop <name> <x> <y>` (solid
## scenery standing there, its foot on the point) and `floor <name> <x> <y>`
## (flat, its middle on the point). The names are those of tools/art/world.py,
## with their sizes in Assets/World/world_props.json. Lines starting with ;
## are comments.
##
## Corner tiles: a drawn tile lies between the middles of four cells, and its
## picture says which of the four are covered (tools/art/world.py).

const LAYOUT := "res://Scenes/World/Map/jungle_map.txt"
const TILES := "res://Assets/World/world_tiles.svg"
const PROPS := "res://Assets/World/world_props.svg"
const PROP_TABLE := "res://Assets/World/world_props.json"
const MAP_SCRIPT := "res://Scenes/World/Map/world_map.gd"

## World px per cell.
const CELL := 64
## The sheets are imported at this scale (their .import files: svg/scale).
const ART_SCALE := 3
## Art px round a tile on the sheet, per side (world.py PAD).
const TILE_PAD := 4
const COLUMNS := 16
## The rows of the tile sheet (world.py ROWS): one picture per corner mask and
## row, the sets with two looks on two rows.
const ROW_CANOPY := 0
const ROW_FACE := 2
const ROW_SHADOW := 4
const ROW_GRASS := 5
const ROW_DEKO := 6
const ROWS := 7

## How far the thicket's trunks show below its canopy (world px): the height
## that makes it read as a wall. They are solid as well.
const FACE_HEIGHT := 22
const SHADOW_OFFSET := Vector2(7, 33)
## Cells of thicket drawn past the map's edge (the camera sees past it).
const MARGIN := 5
## Bodies keep this far from everything solid (world px, the navigation mesh's
## agent radius): nobody walks into a trunk or a wall.
const AGENT_RADIUS := 14.0
## Everything flat lies far below the characters and the ability markers.
const GROUND_Z := -20
## Seed of everything scattered (flowers, ferns at the walls, tree crowns).
const SEED := 20

var size := Vector2i.ZERO
var rows := PackedStringArray()
## {name: String, at: Vector2 (world px)}
var props: Array[Dictionary] = []
var floors: Array[Dictionary] = []
## {width: float, points: PackedVector2Array (world px, the drawn curve)}
var trails: Array[Dictionary] = []
## name -> {region: Rect2, foot: Vector2, solid: Vector2} in world px.
var table: Dictionary[String, Dictionary] = {}
var colors: Dictionary[String, Color] = {}
var errors := PackedStringArray()


func _init(path: String = LAYOUT) -> void:
	_read_table()
	_read_layout(FileAccess.get_file_as_string(path))


func _read_table() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PROP_TABLE))
	var named: Dictionary = data["colors"]
	for key: String in named:
		colors[key] = Color(str(named[key]))
	data.erase("colors")
	for key: String in data:
		var entry: Dictionary = data[key]
		var r: Array = entry["region"]
		var f: Array = entry["foot"]
		var s: Array = entry["solid"]
		table[key] = {
			"region": Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])),
			"foot": Vector2(float(f[0]), float(f[1])),
			"solid": Vector2(float(s[0]), float(s[1])),
		}


func _read_layout(text: String) -> void:
	var in_map := false
	for raw: String in text.split("\n"):
		var line := raw.strip_edges(false, true)
		if line.is_empty() or line.begins_with(";"):
			continue
		if in_map and rows.size() < size.y:
			if line.length() != size.x:
				errors.append("map row %d has %d cells, not %d" % [rows.size(), line.length(), size.x])
			rows.append(line)
			continue
		var words := line.split(" ", false)
		match words[0]:
			"size":
				size = Vector2i(int(words[1]), int(words[2]))
			"map":
				in_map = true
			"trail":
				var through := PackedVector2Array()
				for word in words.slice(2):
					through.append(Vector2(float(word.get_slice(",", 0)), float(word.get_slice(",", 1))) * CELL)
				trails.append({"width": float(words[1]) * CELL, "points": _curve(through, trails.size())})
			"prop", "floor":
				if not table.has(words[1]):
					errors.append("unknown %s %s" % [words[0], words[1]])
					continue
				var thing := {"name": words[1], "at": Vector2(float(words[2]), float(words[3])) * CELL}
				if words[0] == "prop":
					props.append(thing)
				else:
					floors.append(thing)
			_:
				errors.append("cannot read: %s" % line)
	if rows.size() != size.y:
		errors.append("%d map rows, not %d" % [rows.size(), size.y])


## The map's rectangle in world px.
func world_rect() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(size * CELL))


## The character of a cell; everything past the edge is thicket.
func cell(x: int, y: int) -> String:
	if x < 0 or y < 0 or x >= size.x or y >= size.y:
		return "#"
	return rows[y][x]


func is_wall(x: int, y: int) -> bool:
	return cell(x, y) == "#"


## Which of the four cells round the tile's corners show `kind` (bit 1 top
## left, 2 top right, 4 bottom left, 8 bottom right).
func mask(tile: Vector2i, kind: String) -> int:
	var m := 0
	for i in 4:
		if cell(tile.x - 1 + i % 2, tile.y - 1 + floori(i / 2.0)) == kind:
			m |= 1 << i
	return m


# ---------------------------------------------------------------- tiles ----

func tile_set() -> TileSet:
	var source := TileSetAtlasSource.new()
	source.texture = load(TILES)
	source.use_texture_padding = false
	source.margins = Vector2i.ONE * TILE_PAD * ART_SCALE
	source.separation = Vector2i.ONE * TILE_PAD * 2 * ART_SCALE
	source.texture_region_size = Vector2i.ONE * CELL * ART_SCALE
	for y in ROWS:
		for x in COLUMNS:
			# The first picture of a corner set is the empty one.
			if x == 0 and y < ROW_GRASS:
				continue
			source.create_tile(Vector2i(x, y))
	var tiles := TileSet.new()
	tiles.tile_size = Vector2i.ONE * CELL * ART_SCALE
	tiles.add_source(source, 0)
	return tiles


func _layer(parent: Node, title: String, tiles: TileSet, at: Vector2) -> TileMapLayer:
	var layer := TileMapLayer.new()
	layer.name = title
	layer.tile_set = tiles
	layer.position = at
	layer.scale = Vector2.ONE / ART_SCALE
	layer.collision_enabled = false
	layer.navigation_enabled = false
	parent.add_child(layer)
	return layer


func _put(layer: TileMapLayer, tile: Vector2i, row: int, picture: int) -> void:
	layer.set_cell(tile, 0, Vector2i(picture, row))


## A steady random number generator per place, so one edited cell never
## reshuffles the rest of the map.
func _dice(x: int, y: int, what: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector4i(x, y, what, SEED))
	return rng


# ---------------------------------------------------------------- scene ----

## The map scene's root, ready to pack.
func build(tiles: TileSet) -> Node2D:
	var root := Node2D.new()
	root.name = "JungleMap"
	root.y_sort_enabled = true
	root.set_script(load(MAP_SCRIPT))
	root.set("size", world_rect().size)
	root.add_to_group(&"WorldMap", true)
	var ground := Node2D.new()
	ground.name = "Ground"
	ground.z_index = GROUND_Z
	ground.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	root.add_child(ground)
	_build_tiles(ground, tiles)
	var scenery := Node2D.new()
	scenery.name = "Scenery"
	scenery.y_sort_enabled = true
	scenery.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	root.add_child(scenery)
	for thing in props:
		_sprite(scenery, thing["name"], thing["at"])
	_own(root, root)
	return root


func _own(node: Node, root: Node) -> void:
	for child in node.get_children():
		child.owner = root
		_own(child, root)


func _build_tiles(ground: Node2D, tiles: TileSet) -> void:
	var half := Vector2.ONE * -CELL / 2.0
	var grass := _layer(ground, "Grass", tiles, half)
	var meadow := _group(ground, "Meadow")
	var trail := _group(ground, "Trails")
	var deko := _layer(ground, "Deko", tiles, Vector2.ZERO)
	var flat := _group(ground, "Floors")
	var shadow := _layer(ground, "WallShadow", tiles, half + SHADOW_OFFSET)
	var face := _layer(ground, "WallFace", tiles, half + Vector2(0, FACE_HEIGHT))
	var canopy := _layer(ground, "WallCanopy", tiles, half)
	var plants := _group(ground, "WallPlants")
	for y in range(-MARGIN, size.y + MARGIN + 1):
		for x in range(-MARGIN, size.x + MARGIN + 1):
			var tile := Vector2i(x, y)
			var wall := mask(tile, "#")
			var dice := _dice(x, y, 0)
			var look := dice.randi_range(0, 1)
			if wall < 15:
				_put(grass, tile, ROW_GRASS, dice.randi_range(0, COLUMNS - 1))
			if wall > 0:
				_put(canopy, tile, ROW_CANOPY + look, wall)
				# Trunks and shadow only where the canopy leaves them visible.
				if wall < 15 or mask(tile + Vector2i.DOWN, "#") < 15:
					_put(face, tile, ROW_FACE + look, wall)
					_put(shadow, tile, ROW_SHADOW, wall)
	_lay_meadow(meadow)
	_lay_trails(trail)
	for thing in floors:
		_sprite(flat, thing["name"], thing["at"])
	_scatter(deko)
	_grow_crowns(plants)
	_grow_ferns(plants)


func _group(parent: Node, title: String) -> Node2D:
	var group := Node2D.new()
	group.name = title
	parent.add_child(group)
	return group


## A smooth curve through the points, a little uneven like a trodden path.
func _curve(through: PackedVector2Array, number: int) -> PackedVector2Array:
	var curve := Curve2D.new()
	for i in through.size():
		var before := through[maxi(i - 1, 0)]
		var after := through[mini(i + 1, through.size() - 1)]
		var along := (after - before) / 6.0
		curve.add_point(through[i], -along, along)
	var dice := _dice(number, 0, 4)
	var phase := dice.randf_range(0.0, TAU)
	var length := curve.get_baked_length()
	var out := PackedVector2Array()
	var steps := maxi(2, ceili(length / 18.0))
	for i in steps + 1:
		var way := length * i / steps
		var at := curve.sample_baked(way, true)
		var ahead := curve.sample_baked(minf(way + 4.0, length), true) - curve.sample_baked(maxf(way - 4.0, 0.0), true)
		var bend := sin(way / 41.0 + phase) * 5.0 + sin(way / 97.0 + phase * 2.0) * 8.0
		out.append(at + ahead.normalized().orthogonal() * bend * smoothstep(0.0, 90.0, minf(way, length - way)))
	return out


## Every trail's edge first, then every trail, so crossings merge.
func _lay_trails(parent: Node2D) -> void:
	for edge: bool in [true, false]:
		for i in trails.size():
			var line := Line2D.new()
			line.points = trails[i]["points"]
			line.width = float(trails[i]["width"]) + (7.0 if edge else 0.0)
			line.default_color = colors["trail_edge" if edge else "trail"]
			line.joint_mode = Line2D.LINE_JOINT_ROUND
			line.begin_cap_mode = Line2D.LINE_CAP_ROUND
			line.end_cap_mode = Line2D.LINE_CAP_ROUND
			line.antialiased = true
			var breadth := Curve.new()
			var dice := _dice(i, 0, 5)
			for k in 7:
				breadth.add_point(Vector2(k / 6.0, dice.randf_range(0.82, 1.0)))
			line.width_curve = breadth
			parent.add_child(line)
			line.name = "%s%d" % ["Edge" if edge else "Trail", i + 1]


## How far a point lies from the middle of the nearest trail (world px).
func _trail_distance(at: Vector2) -> float:
	var best := INF
	for trail in trails:
		var points: PackedVector2Array = trail["points"]
		for i in points.size() - 1:
			best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, points[i], points[i + 1])))
	return best


## Patches of the darker green over the map text's meadow cells.
func _lay_meadow(parent: Node2D) -> void:
	for y in size.y:
		for x in size.x:
			var dice := _dice(x, y, 6)
			if cell(x, y) != "\"" or dice.randf() > 0.34:
				continue
			var at := Vector2(x + dice.randf(), y + dice.randf()) * CELL
			var patch := _sprite(parent, ["meadow_a", "meadow_b"][dice.randi_range(0, 1)], at)
			patch.scale *= dice.randf_range(0.6, 1.15)
			patch.flip_h = dice.randf() < 0.5


## Small flat things on the open ground.
func _scatter(deko: TileMapLayer) -> void:
	for y in size.y:
		for x in size.x:
			if is_wall(x, y) or is_wall(x, y - 1) or _has_floor(Vector2(x + 0.5, y + 0.5) * CELL):
				continue
			var dice := _dice(x, y, 1)
			var roll := dice.randf()
			var picture := -1
			var off_trail := _trail_distance(Vector2(x + 0.5, y + 0.5) * CELL)
			if off_trail < 16.0:
				# Pebbles, leaves, twigs, cracks; a puddle now and then.
				if roll < 0.30:
					picture = [8, 8, 9, 10, 11, 11][dice.randi_range(0, 5)]
				elif roll < 0.33:
					picture = 15
			elif off_trail > 52.0 and roll < 0.38:
				var near_wall := is_wall(x - 1, y) or is_wall(x + 1, y) or is_wall(x, y + 1)
				picture = [4, 6, 7, 4, 5][dice.randi_range(0, 4)] if near_wall else [0, 1, 2, 3, 5, 5, 6, 6, 4][dice.randi_range(0, 8)]
			if picture >= 0:
				_put(deko, Vector2i(x, y), ROW_DEKO, picture)


func _has_floor(at: Vector2) -> bool:
	for thing in floors:
		var box: Rect2 = table[thing["name"]]["region"]
		var d: Vector2 = (at - Vector2(thing["at"])) / (box.size * 0.5)
		if d.length() < 1.15:
			return true
	return false


## Tree crowns standing out of the thicket, only where it is deep enough that
## none of them hangs over open ground.
func _grow_crowns(parent: Node2D) -> void:
	var taken: Array[Vector2] = []
	for y in range(-2, size.y + 3):
		for x in range(-2, size.x + 3):
			var dice := _dice(x, y, 2)
			if dice.randf() > 0.3:
				continue
			var title: String = ["crown_round", "crown_tall", "crown_palm"][[0, 0, 1, 1, 2][dice.randi_range(0, 4)]]
			var at := Vector2(x + dice.randf_range(0.2, 0.8), y + dice.randf_range(0.2, 0.8)) * CELL
			var box: Rect2 = table[title]["region"]
			var reach := Rect2(at - Vector2(table[title]["foot"]), box.size).grow(10)
			if not _all_wall(reach) or taken.any(func(p: Vector2) -> bool: return p.distance_to(at) < 118.0):
				continue
			taken.append(at)
			_sprite(parent, title, at)


func _all_wall(area: Rect2) -> bool:
	for y in range(floori(area.position.y / CELL), floori(area.end.y / CELL) + 1):
		for x in range(floori(area.position.x / CELL), floori(area.end.x / CELL) + 1):
			if not is_wall(x, y):
				return false
	return true


## Ferns and bushes at the foot of the walls that face the camera, in the
## strip the bodies' radius keeps free.
func _grow_ferns(parent: Node2D) -> void:
	for y in range(1, size.y):
		for x in range(1, size.x - 1):
			if is_wall(x, y) or not (is_wall(x, y - 1) and is_wall(x - 1, y - 1) and is_wall(x + 1, y - 1)):
				continue
			if is_wall(x - 1, y) or is_wall(x + 1, y):
				continue
			var dice := _dice(x, y, 3)
			var roll := dice.randf()
			if roll > 0.42:
				continue
			var title: String = "fern" if roll < 0.22 else ("bush" if roll < 0.32 else "rock_small")
			_sprite(parent, title, Vector2((x + dice.randf_range(0.3, 0.7)) * CELL, y * CELL + FACE_HEIGHT + 5.0))


## One picture of the prop sheet, its foot at `at`.
func _sprite(parent: Node, title: String, at: Vector2) -> Sprite2D:
	var entry: Dictionary = table[title]
	var box: Rect2 = entry["region"]
	var sprite := Sprite2D.new()
	sprite.texture = load(PROPS)
	sprite.region_enabled = true
	sprite.region_rect = Rect2(box.position * ART_SCALE, box.size * ART_SCALE)
	sprite.centered = false
	sprite.offset = -Vector2(entry["foot"]) * ART_SCALE
	sprite.scale = Vector2.ONE / ART_SCALE
	sprite.position = at.round()
	parent.add_child(sprite)
	sprite.name = "%s%d" % [title.to_pascal_case(), parent.get_child_count()]
	return sprite


# ----------------------------------------------------------- navigation ----

## Where a body can stand: the map minus everything solid, AGENT_RADIUS away
## from it, without the pockets nobody can walk to.
func navigation() -> NavigationPolygon:
	var source := NavigationMeshSourceGeometryData2D.new()
	var rect := world_rect()
	source.add_traversable_outline(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]))
	for outline in solid_outlines():
		source.add_obstruction_outline(outline)
	var polygon := NavigationPolygon.new()
	polygon.agent_radius = AGENT_RADIUS
	NavigationServer2D.bake_from_source_geometry_data(polygon, source)
	_keep_largest_island(polygon)
	return polygon


## Everything solid, as drawn: the thicket with its trunks and the props' feet.
func solid_outlines() -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for y in range(0, size.y + 1):
		var run := -1     # first column of a run of fully covered tiles
		for x in range(0, size.x + 2):
			var m := mask(Vector2i(x, y), "#") if x <= size.x else 0
			if m == 15:
				if run < 0:
					run = x
				continue
			if run >= 0:
				out.append(_box(Vector2(run, y), Vector2(x, y + 1)))
				run = -1
			out.append_array(_tile_outlines(Vector2(x, y), m))
	var below: Array[PackedVector2Array] = []
	for outline in out:
		below.append(Transform2D(0.0, Vector2(0, FACE_HEIGHT)) * outline)
	out.append_array(below)
	for thing in props:
		var half: Vector2 = table[thing["name"]]["solid"]
		if half.x <= 0.0:
			continue
		var ring := PackedVector2Array()
		for i in 10:
			ring.append(Vector2(thing["at"]) + Vector2.from_angle(TAU * (i + 0.5) / 10.0) * half)
		out.append(ring)
	return out


## Corners in tiles (half a cell up and left of the cells).
func _box(from: Vector2, to: Vector2) -> PackedVector2Array:
	var a := (from - Vector2(0.5, 0.5)) * CELL
	var b := (to - Vector2(0.5, 0.5)) * CELL
	return PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])


## The covered part of one corner tile, as world.py's region() draws it.
func _tile_outlines(tile: Vector2, m: int) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	match m:
		0:
			return out
		3:
			out.append(_box(tile, tile + Vector2(1, 0.5)))
			return out
		12:
			out.append(_box(tile + Vector2(0, 0.5), tile + Vector2(1, 1)))
			return out
		5:
			out.append(_box(tile, tile + Vector2(0.5, 1)))
			return out
		10:
			out.append(_box(tile + Vector2(0.5, 0), tile + Vector2(1, 1)))
			return out
	var origin := (tile - Vector2(0.5, 0.5)) * CELL
	var open_corner := m in [7, 11, 13, 14]
	for i in 4:
		if bool(m & (1 << i)) == open_corner:
			continue
		# A quarter circle round this corner: covered, or the only open part.
		var corner := Vector2(i % 2, floori(i / 2.0))
		var inward := Vector2.ONE - corner * 2.0
		var arc := PackedVector2Array()
		for k in 5:
			var v := Vector2.from_angle(PI / 2.0 * k / 4.0) * 0.5
			arc.append(origin + (corner + v * inward) * CELL)
		if open_corner:
			var far := Vector2.ONE - corner
			arc.append(origin + Vector2(corner.x, far.y) * CELL)
			arc.append(origin + far * CELL)
			arc.append(origin + Vector2(far.x, corner.y) * CELL)
		else:
			arc.append(origin + corner * CELL)
		out.append(arc)
	return out


## Drops every group of polygons (linked by shared edges, as the navigation
## map links them) but the largest: nobody can reach them, yet closest-point
## queries would land there.
func _keep_largest_island(polygon: NavigationPolygon) -> void:
	var verts := polygon.vertices
	var count := polygon.get_polygon_count()
	var parent := PackedInt32Array()
	for i in count:
		parent.append(i)
	var edge_owner: Dictionary[Vector2i, int] = {}
	for i in count:
		var ring := polygon.get_polygon(i)
		for k in ring.size():
			var a := ring[k]
			var b := ring[(k + 1) % ring.size()]
			var key := Vector2i(mini(a, b), maxi(a, b))
			if edge_owner.has(key):
				parent[_root(parent, i)] = _root(parent, edge_owner[key])
			else:
				edge_owner[key] = i
	var area: Dictionary[int, float] = {}
	var best := -1
	for i in count:
		var r := _root(parent, i)
		area[r] = area.get(r, 0.0) + _area(verts, polygon.get_polygon(i))
	for r in area:
		if best < 0 or area[r] > area[best]:
			best = r
	islands = area.size()
	var kept: Array[PackedInt32Array] = []
	for i in count:
		if _root(parent, i) == best:
			kept.append(polygon.get_polygon(i))
	var place: Dictionary[int, int] = {}
	var used := PackedVector2Array()
	polygon.clear_polygons()
	for ring in kept:
		var moved := PackedInt32Array()
		for index in ring:
			if not place.has(index):
				place[index] = used.size()
				used.append(verts[index])
			moved.append(place[index])
		polygon.add_polygon(moved)
	polygon.vertices = used


## Separate walkable areas the last bake found (one is kept).
var islands := 0


func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


func _area(verts: PackedVector2Array, ring: PackedInt32Array) -> float:
	var sum := 0.0
	for k in ring.size():
		sum += verts[ring[k]].cross(verts[ring[(k + 1) % ring.size()]])
	return absf(sum) * 0.5
