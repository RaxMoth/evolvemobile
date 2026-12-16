class_name MoodBubble
extends Node2D

## A small speech bubble over a fighter's head that says why it leaves the
## fight (README "Fight Identity"): it saw an attack coming, it is scared, it
## is hurt, or the team falls back. Pictures only, so there is nothing to
## translate. The "Mood" node in the Hud of HeroBaseClass.tscn and
## monster_base_class.tscn; EntityBase.mood_shown is connected to show_mood
## there. Presentation only: it draws, and nothing reads it.

const MOODS: Array[StringName] = [&"alert", &"scared", &"hurt", &"regroup"]

## Seconds a bubble stays, its pop included.
@export var hold_time: float = 1.1
@export var radius: float = 11.0
## Seconds before the same mood shows again (a dodger sees a warning often).
@export var repeat_rest: float = 4.0

## The mood on show (empty = none).
var mood: StringName = &""

var _age: float = 0.0
var _last_shown: Dictionary[StringName, float] = {}
var _palette: UiPalette


func _ready() -> void:
	_palette = UiPalette.get_default()
	visible = false
	set_process(false)


func show_mood(kind: StringName) -> void:
	if not MOODS.has(kind) or (visible and kind == mood):
		return
	var now: float = Time.get_ticks_msec() * 0.001
	if now - float(_last_shown.get(kind, -INF)) < repeat_rest:
		return
	_last_shown[kind] = now
	mood = kind
	_age = 0.0
	visible = true
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_age += delta
	if _age >= hold_time:
		mood = &""
		visible = false
		set_process(false)
		return
	# Pops in with a small overshoot, fades out at the end.
	var pop: float = clampf(_age / 0.16, 0.0, 1.0)
	scale = Vector2.ONE * (1.0 + 0.35 * sin(pop * PI)) * maxf(pop, 0.01)
	modulate.a = clampf((hold_time - _age) / 0.2, 0.0, 1.0)


func _draw() -> void:
	if mood == &"":
		return
	var ink: Color = _palette.ink
	var paper: Color = _palette.parchment
	var tail := PackedVector2Array([Vector2(-4, radius - 2.0), Vector2(4, radius - 2.0), Vector2(0, radius + 6.0)])
	draw_circle(Vector2.ZERO, radius + 1.5, ink)
	draw_colored_polygon(PackedVector2Array([tail[0] + Vector2(-2, 0), tail[1] + Vector2(2, 0), tail[2] + Vector2(0, 2.5)]), ink)
	draw_circle(Vector2.ZERO, radius, paper)
	draw_colored_polygon(tail, paper)
	match mood:
		&"alert":  # an exclamation mark
			var red: Color = _palette.danger
			draw_colored_polygon(PackedVector2Array([Vector2(-2.6, -7), Vector2(2.6, -7), Vector2(1.4, 1.5), Vector2(-1.4, 1.5)]), red)
			draw_circle(Vector2(0, 5), 1.9, red)
		&"scared":  # two drops of sweat
			_draw_drop(Vector2(-3.4, 1.0), 3.0, _palette.teal)
			_draw_drop(Vector2(3.6, -1.6), 2.4, _palette.teal)
		&"hurt":  # a heart with a crack
			_draw_heart(Vector2(0, -1.0), 6.4, _palette.danger)
			draw_polyline(PackedVector2Array([Vector2(-0.6, -5), Vector2(1.6, -1.6), Vector2(-1.4, 0.8), Vector2(0.6, 5)]), paper, 1.6)
		&"regroup":  # a flag
			draw_line(Vector2(-3.5, -7), Vector2(-3.5, 7), ink, 1.8)
			draw_colored_polygon(PackedVector2Array([Vector2(-2.6, -7), Vector2(6, -3.8), Vector2(-2.6, -0.6)]), _palette.moss)


func _draw_drop(at: Vector2, size: float, color: Color) -> void:
	draw_circle(at + Vector2(0, size * 0.5), size, color)
	draw_colored_polygon(PackedVector2Array([at + Vector2(-size * 0.9, size * 0.2), at + Vector2(0, -size * 1.7), at + Vector2(size * 0.9, size * 0.2)]), color)


func _draw_heart(at: Vector2, size: float, color: Color) -> void:
	var r: float = size * 0.52
	draw_circle(at + Vector2(-r * 0.92, -r * 0.5), r, color)
	draw_circle(at + Vector2(r * 0.92, -r * 0.5), r, color)
	draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 1.85, -r * 0.1), at + Vector2(r * 1.85, -r * 0.1), at + Vector2(0, size * 1.15)]), color)
