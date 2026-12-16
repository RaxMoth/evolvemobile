extends SceneTree
## Writes the iPhone's app icon, Assets/AppIcon/ios_icon_1024.png, from
## Assets/Icon.jpg. The source has the rounded tile on a black ground; iOS
## rounds the corners itself and Apple refuses transparency, so the tile is cut
## out, its corners are filled with its own gradient and it is scaled to
## 1024 px. Run it on the project (it writes one PNG, no import needed):
##   godot --headless --path <project> --script res://tools/art/app_icon.gd

const SOURCE := "res://Assets/Icon.jpg"
const TARGET := "res://Assets/AppIcon/ios_icon_1024.png"
## The tile in the source, without its soft rim.
const TILE := Rect2i(106, 106, 812, 812)
## Radius of the tile's rounded corners, with room for the rim.
const CORNER := 262
## Pixels inside the rounded edge where the corners' fill is read.
const INSIDE := 8
const SIZE := 1024


func _init() -> void:
	var tile := Image.load_from_file(ProjectSettings.globalize_path(SOURCE)).get_region(TILE)
	tile.convert(Image.FORMAT_RGB8)
	var edge := TILE.size.x - 1
	for y in TILE.size.y:
		# The tile's gradient runs downwards: each row of a corner goes on in
		# the colour the row has just inside the rounded edge.
		var first := 0
		while _outside(Vector2(first, mini(y, edge - y))):
			first += 1
		if first == 0:
			continue
		first += INSIDE
		var left := tile.get_pixel(first, y)
		var right := tile.get_pixel(edge - first, y)
		for x in first:
			tile.set_pixel(x, y, left)
			tile.set_pixel(edge - x, y, right)
	tile.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	var err := tile.save_png(ProjectSettings.globalize_path(TARGET))
	print("%s: %s" % [TARGET, error_string(err)])
	quit(0 if err == OK else 1)


## Whether a point, measured from its nearest corner, lies outside the tile's
## rounded corner (a superellipse, as Apple draws it).
func _outside(from_corner: Vector2) -> bool:
	if from_corner.x >= CORNER or from_corner.y >= CORNER:
		return false
	var d := (Vector2.ONE * CORNER - from_corner) / CORNER
	return pow(d.x, 2.6) + pow(d.y, 2.6) > 0.955
