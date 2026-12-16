extends Node2D
class_name DebugOverlay

## DebugOverlay — visual replacement for print() debugging.
##
## Toggled by F3. When active, draws over the world:
##   • Active hero ring (cyan)
##   • Each entity's target line (yellow)
##   • Each entity's HP bar mini-icon (red/green) above the head
##   • Each entity's name + state-chart state label, and why it left its
##     fight (CombatInstinct.debug_line)
##   • Top-3 threat sources for each ally on the heroes team
##   • The abilities of each monster and of the followed hero: cooldown,
##     skill-tree modifiers and what the HUD slot shows (time left, ready,
##     locked)
##
## Designed to be cheap when off: when invisible, _draw and _process bail
## immediately. When active, redraws at a throttled rate (default 10 Hz)
## rather than every frame.
##
## Lives as a direct child of the GameCamera (MainCam.tscn) with
## top_level = true: it ignores the camera's transform and draws on the world
## canvas, so its local coordinates are world coordinates and _draw can use
## global positions as-is. Never put it under a CanvasLayer: that draws the
## world coordinates in screen space. The HUD text sits on its own
## screen-space CanvasLayer, created in _ready.

# ============================================
# Tunables
# ============================================

@export var entity_label_color: Color = Color(0.9, 0.9, 0.9, 0.95)
@export var target_line_color: Color = Color(1.0, 1.0, 0.3, 0.7)
@export var active_hero_ring_color: Color = Color(0.2, 0.9, 1.0, 0.9)
@export var aabb_color: Color = Color(0.4, 0.8, 1.0, 0.5)
@export var threat_color: Color = Color(1.0, 0.4, 0.4, 0.9)
@export_range(1.0, 60.0) var refresh_rate_hz: float = 10.0

# ============================================
# State
# ============================================

var _active: bool = false
var _refresh_timer: float = 0.0
var _font: Font = null
var _hud_label: Label = null
# CharacterRig.awake_count() summed once per frame while the overlay is on
# (the HUD's rigs-awake mean, as tools/bench.sh reports rigs_awake_mean).
var _rig_awake_sum: int = 0
var _rig_awake_frames: int = 0

# Cached snapshots for cheap _draw — refreshed at refresh_rate_hz.
class EntitySnapshot:
	var entity: WeakRef
	var pos: Vector2
	var name_str: String
	var state_str: String
	var hp_pct: float
	var target_pos: Vector2
	var has_target: bool
	var is_active_hero: bool
	var top_threats: Array  # Array of {enemy: Node, score: float}

var _snapshots: Array[EntitySnapshot] = []


func _ready() -> void:
	_font = ThemeDB.fallback_font
	visible = false
	# Lightweight HUD: a screen-space label hosted on a CanvasLayer so it
	# follows the viewport rather than the world. The Label is created on
	# demand to avoid forcing scene-tree edits.
	var hud_layer := CanvasLayer.new()
	hud_layer.name = "DebugHUDLayer"
	hud_layer.layer = 50  # above world, below regular UI
	add_child(hud_layer)
	_hud_label = Label.new()
	_hud_label.text = ""
	_hud_label.position = Vector2(8, 88)  # under the MatchHud's top bar
	_hud_label.add_theme_color_override("font_color", Color.WHITE)
	_hud_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hud_label.add_theme_constant_override("outline_size", 4)
	hud_layer.add_child(_hud_label)


func set_active(active: bool) -> void:
	_active = active
	_rig_awake_sum = 0
	_rig_awake_frames = 0
	if not active:
		_snapshots.clear()
		queue_redraw()
		if _hud_label:
			_hud_label.text = ""


func _process(delta: float) -> void:
	if not _active:
		return
	_rig_awake_sum += CharacterRig.awake_count()
	_rig_awake_frames += 1
	_refresh_timer -= delta
	if _refresh_timer <= 0.0:
		_refresh_timer = 1.0 / max(1.0, refresh_rate_hz)
		_collect_snapshots()
		queue_redraw()


## Mean number of animating CharacterRigs per frame since F3 was pressed.
func rigs_awake_mean() -> float:
	return float(_rig_awake_sum) / maxf(1.0, float(_rig_awake_frames))


# ============================================
# Snapshot collection (read once per refresh, draw cheaply many times)
# ============================================

func _collect_snapshots() -> void:
	_snapshots.clear()

	var active_hero: Node = _get_active_hero_from_camera()
	var heroes_team: TeamBlackboard = TeamRegistry.get_team(TeamRegistry.HEROES)

	# Walk both teams' members. We don't iterate scene groups — the team
	# blackboard is the canonical source of "live entities" and is much
	# cheaper than a scene-tree walk.
	var all: Array = []
	if heroes_team:
		all.append_array(heroes_team.members)
	var enemies_team := TeamRegistry.get_team(TeamRegistry.ENEMIES)
	if enemies_team:
		all.append_array(enemies_team.members)

	for entity in all:
		if not is_instance_valid(entity) or not (entity is Node2D):
			continue
		var snap := EntitySnapshot.new()
		snap.entity = weakref(entity)
		snap.pos = (entity as Node2D).global_position
		snap.name_str = String(entity.name)
		snap.state_str = _state_name_of(entity)
		if entity is EntityBase:
			snap.state_str += " [" + TickScheduler.lod_name(TickScheduler.lod_of(entity as EntityBase)) + "]"
			if (entity as EntityBase).is_stunned():
				snap.state_str += " STUN"
			var instinct: CombatInstinct = (entity as EntityBase).instinct
			if instinct != null and not instinct.debug_line().is_empty():
				snap.state_str += "  " + instinct.debug_line()
		if entity is MonsterBase:
			var m := entity as MonsterBase
			if m.strategy_profile and m.strategy_profile.enabled:
				snap.state_str += " " + String(MonsterBase.Strategy.keys()[m.strategy]) + (" REST" if m.is_resting() else "")
			# Skill-tree behaviour nodes active right now (Grount tree).
			if m.is_enraged():
				snap.state_str += " ENRAGED"
			if m.is_titan():
				snap.state_str += " TITAN"
		elif entity is MobBase and (entity as MobBase).is_in_warband():
			# Gorrak's Call of the Herd: fighting for the monster.
			snap.state_str += " WARBAND"
		snap.hp_pct = _hp_pct_of(entity)
		snap.is_active_hero = (entity == active_hero)

		# Target line (EntityBase only; the pet has no target pair).
		if entity is EntityBase:
			var t: Variant = (entity as EntityBase).target_entity
			if is_instance_valid(t) and t is Node2D:
				snap.has_target = true
				snap.target_pos = (t as Node2D).global_position

		# Top 3 threats — only for the active hero, to keep the screen clean.
		if snap.is_active_hero and heroes_team:
			snap.top_threats = _top_threats_for(heroes_team, entity, 3)

		_snapshots.append(snap)

	# Update HUD label (top-left status).
	_update_hud_label(active_hero, heroes_team, enemies_team)


func _state_name_of(entity: Node) -> String:
	# Read the active state name from the godot_state_charts addon.
	# Each entity has a StateChart node accessible via %StateChart.
	var chart: Node = entity.get_node_or_null("%StateChart")
	if chart == null:
		return ""
	var compound := chart.get_child(0) if chart.get_child_count() > 0 else null
	if compound == null:
		return ""
	# Walk the compound state's children to find the active atomic state.
	for child in compound.get_children():
		if "active" in child and child.get("active"):
			return String(child.name)
	return ""


## Snapshots come from the team blackboards, whose members are all EntityBase.
func _hp_pct_of(entity: Node) -> float:
	if not (entity is EntityBase):
		return -1.0
	var e := entity as EntityBase
	var e_max: float = e.get_max_health()
	if e_max <= 0.0:
		return -1.0
	return clampf(e.get_health() / e_max, 0.0, 1.0)


func _top_threats_for(team: TeamBlackboard, ally: Node, k: int) -> Array:
	var threats: Dictionary = team.get_threat_on(ally)
	var entries: Array = []
	for enemy in threats.keys():
		if is_instance_valid(enemy):
			entries.append({"enemy": enemy, "score": float(threats[enemy])})
	entries.sort_custom(func(a, b): return a.score > b.score)
	if entries.size() > k:
		entries.resize(k)
	return entries


func _get_active_hero_from_camera() -> Node:
	# The camera owns the match HUD; ask it which hero is selected.
	var cam: Node = get_parent()
	while cam and not (cam is GameCamera):
		cam = cam.get_parent()
	if cam == null:
		return null
	var hud: MatchHud = (cam as GameCamera).hud
	return hud.active_hero if hud else null


# ============================================
# Drawing
# ============================================

func _draw() -> void:
	if not _active:
		return
	for snap in _snapshots:
		_draw_entity(snap)


func _draw_entity(snap: EntitySnapshot) -> void:
	# top_level with an identity transform on the world canvas: global
	# positions are the right local coords for _draw (as long as nothing
	# moves the DebugOverlay node).
	var p: Vector2 = snap.pos

	# Active-hero ring.
	if snap.is_active_hero:
		draw_arc(p, 32.0, 0.0, TAU, 32, active_hero_ring_color, 2.5)

	# Name + state label, slightly above the entity.
	if _font:
		var label: String = snap.name_str
		if not snap.state_str.is_empty():
			label += " : " + snap.state_str
		draw_string(_font, p + Vector2(-30, -36), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, entity_label_color)

	# Mini HP bar above the entity (only when we know HP).
	if snap.hp_pct >= 0.0:
		var bar_w: float = 28.0
		var bar_h: float = 3.0
		var bar_origin: Vector2 = p + Vector2(-bar_w * 0.5, -22)
		draw_rect(Rect2(bar_origin, Vector2(bar_w, bar_h)), Color(0, 0, 0, 0.5))
		var fill_color: Color = Color.GREEN.lerp(Color.RED, 1.0 - snap.hp_pct)
		draw_rect(Rect2(bar_origin, Vector2(bar_w * snap.hp_pct, bar_h)), fill_color)

	# Target line.
	if snap.has_target:
		draw_line(p, snap.target_pos, target_line_color, 1.5)
		draw_circle(snap.target_pos, 4.0, target_line_color)

	# Threat tags — only on active hero (avoids visual noise).
	if snap.is_active_hero and snap.top_threats.size() > 0 and _font:
		for i in snap.top_threats.size():
			var entry: Dictionary = snap.top_threats[i]
			var enemy = entry["enemy"]
			if not is_instance_valid(enemy) or not (enemy is Node2D):
				continue
			var ep: Vector2 = (enemy as Node2D).global_position
			# Connector line + threat score.
			draw_line(p, ep, threat_color, 1.0)
			draw_string(_font, ep + Vector2(8, -4), "T:%d" % int(entry["score"]),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, threat_color)


# ============================================
# HUD label (top-left counters)
# ============================================

func _update_hud_label(active_hero: Node, heroes_team: TeamBlackboard, enemies_team: TeamBlackboard) -> void:
	if not _hud_label:
		return
	var lines: Array[String] = []
	lines.append("[F3] Debug Overlay  ON")
	# Perf line: the numbers PROGRESS.md tracks per optimisation phase.
	lines.append("FPS %d  proc %.1f ms  phys %.1f ms" % [
		Engine.get_frames_per_second(),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])
	lines.append("Nodes %d  Phys2D objs %d  pairs %d" % [
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.PHYSICS_2D_ACTIVE_OBJECTS),
		Performance.get_monitor(Performance.PHYSICS_2D_COLLISION_PAIRS)])
	# Match speed: Engine.time_scale now, the base speed, the button's setting.
	lines.append(GameManager.debug_speed_line())
	if heroes_team:
		lines.append("Heroes alive: %d" % heroes_team.members.size())
	if enemies_team:
		lines.append("Enemies live: %d" % enemies_team.members.size())
	var buckets: Array[int] = TickScheduler.bucket_counts()
	lines.append("LOD  FULL %d  NEAR %d  MID %d  FAR %d" % [buckets[0], buckets[1], buckets[2], buckets[3]])
	# Animating SVG rigs now and on average since F3 was pressed; past the
	# budget the mob rigs (tier BUDGETED) animate every other frame and skip
	# their authored moves and swing effects.
	var awake: int = CharacterRig.awake_count()
	lines.append("Rigs awake %d  mean %.1f  budget %d%s" % [
		awake,
		rigs_awake_mean(),
		CharacterRig.BUDGET,
		"  mobs half rate, no moves" if not CharacterRig.within_budget(CharacterRig.Tier.BUDGETED, awake) else ""])
	# The match's VfxManager: its pools against their caps and hit counters.
	var vfx := get_tree().get_first_node_in_group(&"vfx") as VfxManager
	if vfx:
		lines.append(vfx.debug_line())
	# The match's AbilityVfx: programs played and culled, its pools.
	var ability_vfx := get_tree().get_first_node_in_group(&"ability_vfx") as AbilityVfx
	if ability_vfx:
		lines.append(ability_vfx.debug_line())
	lines.append("Registry: H%d P%d M%d Mob%d" % [
		EntityRegistry.heroes.size(),
		EntityRegistry.hero_side.size() - EntityRegistry.heroes.size(),
		EntityRegistry.monsters.size(),
		EntityRegistry.mobs.size()])
	# The heroes' exploration: the walk mask's fill and the walkable fog left.
	var explore := EntityRegistry.singleton(&"HeroExplorationController") as HeroExplorationController
	if explore:
		lines.append(explore.debug_line())
	# Opponent Threat: the played side's power ranks, the threat and the AI
	# opponent's build (the side rule).
	lines.append(GameManager.debug_threat_line())
	# Per monster: stage, HP, its build and the behaviour nodes it carries,
	# then its generic tree keys (damage taken, regen, cooldowns, Apex, Head Start)
	# and its camp choice (obstacles, the boxed-in transit).
	for mon in EntityRegistry.monsters:
		if is_instance_valid(mon) and mon is MonsterBase:
			lines.append((mon as MonsterBase).debug_meta_line())
			lines.append("  " + (mon as MonsterBase).debug_keys_line())
			var camps: String = (mon as MonsterBase).debug_camps_line()
			if not camps.is_empty():
				lines.append("  " + camps)
			_append_ability_lines(lines, CooldownSource.Monster.new(mon as MonsterBase))
	if active_hero and is_instance_valid(active_hero):
		lines.append("Camera focus: %s" % active_hero.name)
		if active_hero is EntityBase:
			var t: Variant = (active_hero as EntityBase).target_entity
			if is_instance_valid(t):
				lines.append("  → targeting: %s" % t.name)
		# The tree keys without a stat of their own (damage taken, cooldowns,
		# start level), then its own ability copies.
		if active_hero is HeroBase:
			lines.append("  " + (active_hero as HeroBase).debug_keys_line())
		var abilities := active_hero.get_node_or_null("AbilitySystem") as AbilitySystem
		if abilities:
			_append_ability_lines(lines, CooldownSource.Hero.new(abilities))
	_hud_label.text = "\n".join(lines)


## One line per ability of `source`, in the HUD's slot order: the cooldown it
## starts and the skill-tree modifiers applied at spawn (AbilityBase
## .debug_line), then what its HUD slot shows, read through the same
## CooldownSource ("Blood Bomb  cd 20.00 s  left 11.42 s", "... ready",
## "Ground Slam  cd 999999.00 s  locked II"; nothing more for a passive).
func _append_ability_lines(lines: Array[String], source: CooldownSource) -> void:
	for slot in source.slot_count():
		var a := source.ability(slot)
		if a == null:
			continue
		var state := source.debug_state(slot)
		lines.append("  " + a.debug_line() + ("" if state.is_empty() else "  " + state))
