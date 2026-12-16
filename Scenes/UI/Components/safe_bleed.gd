class_name SafeBleed
extends Node

## Runs its parent on to the edges of the screen. The screens keep inside the
## display's safe area (SafeArea.fit), but what lies behind them must not stop
## there: a scrim that ends at the notch leaves a bright strip above it, a
## sheet floats over the home indicator. Put one under such a Control (scene
## side): it moves the parent's top and bottom offsets out by the insets. The
## parent still takes its taps there, so nothing behind it is hit.
##
## A bottom sheet (top = false) also names its `spacer`, the last child of its
## column: the spacer takes the bottom inset, so the sheet's ground reaches the
## edge while its buttons stay above the home indicator.

@export var top: bool = true
@export var bottom: bool = true
## The empty Control at the end of a sheet's BoxContainer, hidden without an
## inset. None for a scrim or a background.
@export var spacer: Control = null

var _offset_top := 0.0
var _offset_bottom := 0.0

@onready var _control: Control = get_parent() as Control


func _ready() -> void:
	_offset_top = _control.offset_top
	_offset_bottom = _control.offset_bottom
	SafeArea.watch(self, fit)


## Reads the insets again (on a resize).
func fit() -> void:
	var inset := SafeArea.insets(get_viewport())
	if top:
		_control.offset_top = _offset_top - inset.x
	if bottom:
		_control.offset_bottom = _offset_bottom + inset.y
	if spacer != null:
		# The column puts its separation in front of the spacer too.
		var gap := float((spacer.get_parent() as Control).get_theme_constant(&"separation"))
		spacer.custom_minimum_size.y = maxf(inset.y - gap, 0.0)
		spacer.visible = inset.y > 0.0
