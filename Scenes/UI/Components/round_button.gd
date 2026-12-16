class_name RoundButton
extends Button

## A round button (ButtonRound) that also takes a near miss: its art is 60 px,
## about 33 pt on a phone, and a thumb wants 44. The slop grows only the area
## that takes a press, never the look or the layout.

## How far beyond its rect a press still counts (px): x to the left and right,
## y above and below. Keep x under half the gap to a neighbour, or the two fight
## over a tap.
@export var slop: Vector2 = Vector2(3.0, 12.0)


func _has_point(point: Vector2) -> bool:
	return Rect2(Vector2.ZERO, size).grow_individual(slop.x, slop.y, slop.x, slop.y).has_point(point)
