shader_type canvas_item;

// The fog system's exploration map is an R8 texture (1 = explored).
// Paint explored tiles as ground, the thicket on them darker, unexplored as
// dark fog. Minimap._ready sets the colours from palette tokens (moss,
// moss_dark and bg_void); the defaults below are only the editor preview.
uniform vec4 explored_color : source_color = vec4(0.36, 0.42, 0.30, 0.95);
uniform vec4 unexplored_color : source_color = vec4(0.05, 0.06, 0.08, 0.95);
uniform vec4 wall_color : source_color = vec4(0.16, 0.26, 0.16, 0.95);
// One texel per map cell, 1 = thicket (WorldMap.wall_texture); black without a
// map, so a bare fog is all open ground.
uniform sampler2D walls : hint_default_black, filter_linear, repeat_disable;

void fragment() {
	float explored = texture(TEXTURE, UV).r;
	vec4 ground = mix(explored_color, wall_color, smoothstep(0.35, 0.65, texture(walls, UV).r));
	COLOR = mix(unexplored_color, ground, step(0.5, explored));
}
