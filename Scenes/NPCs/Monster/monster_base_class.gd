extends EntityBase
class_name MonsterBase

## Presentation: the rig shows the new stage's parts (scene-wired to Rig.set_stage).
signal evolved(stage: int)

@export_group("Monster Configuration")
@export var monster_stats: MonsterStats
## true (the tuned build): evolving refills HP. false: the README rule
## "Healing on Evolution: gains (new max HP - old max HP)". The Grount node
## Second Wind (+200 on the Stage 2 heal, capped at max) only shows with false.
@export var heal_to_full_on_evolution: bool = true

@export_group("Monster Abilities")
@export var ability_1: AbilityBase
@export var ability_2: AbilityBase
@export var ability_3: AbilityBase
@export var passive_ability: AbilityBase

@export_group("Monster Strategy")
## Behaviour profile (hide & farm → ambush → hunt, retreat when hurt, combos).
## null or enabled=false keeps the legacy "hunt the nearest hero" behaviour.
@export var strategy_profile: MonsterStrategy

@export_group("Skill Tree Behaviours")
## Numbers of the Grount tree's behaviour nodes (README "Grount Tree"). They
## only act while the matching node is unlocked (_meta_enrage / _meta_titan).
## Enrage: below this fraction of max HP, move speed and all damage go up.
@export_range(0.0, 1.0) var enrage_hp_pct: float = 0.2
@export var enrage_speed_mult: float = 1.3
@export var enrage_damage_mult: float = 1.5
## Titan Form: from this stage on, bigger (scale on top of the stage scale),
## tougher (flat max HP after the % nodes) and longer reach (flat range).
@export var titan_stage: int = TITAN_STAGE
@export var titan_scale_mult: float = 1.5
@export var titan_bonus_health: float = TITAN_BONUS_HEALTH
@export var titan_bonus_range: float = 20.0
## Rampage (Grount capstone, monster_rampage): every hero this monster kills
## resets all its ability cooldowns and heals this fraction of max HP.
@export_range(0.0, 1.0) var rampage_heal_pct: float = 0.15
## Vampiric Rebirth (Nyxa capstone, monster_rebirth): once per match the
## lethal hit sends the monster into its chart's Scattered state instead of
## Dead. The state's own delayed ToIdle transition (monster_base_class.tscn,
## 3 s) ends it; she re-forms with this fraction of max HP ...
@export_range(0.0, 1.0) var rebirth_health_pct: float = 0.3
## ... at least this far from every living hero ...
@export var rebirth_return_distance: float = 400.0
## ... after flying away from them at this multiple of her move speed.
@export var rebirth_flee_speed_mult: float = 1.5

## The last evolution stage (Stage III, "Apex Predator").
const FINAL_STAGE: int = 3
## Titan Form's stage and flat max HP: the defaults of titan_stage and
## titan_bonus_health, which build_max_health reads without an instance.
const TITAN_STAGE: int = 3
const TITAN_BONUS_HEALTH: float = 500.0
## Vampiric Rebirth: the scattered body's alpha, its fade time, and the radius
## steps of the scatter point search (x rebirth_return_distance).
const SCATTER_ALPHA: float = 0.3
const SCATTER_FADE_TIME: float = 0.25
const SCATTER_RADIUS_FACTORS: Array[float] = [1.0, 1.5, 2.0]
## How close a path from her must end to a scatter point for it to count
## (px). Not nav_path_reaches' default 32: three of the world's sealed
## pockets lie 19-30 px from the main mesh.
const SCATTER_REACH_TOLERANCE: float = 4.0

## Current strategy. A pure function of stage, health and nearby heroes,
## recomputed every strategy_eval_interval (see _compute_strategy). It only
## biases target scoring, idle destinations and ability choice — the state
## chart remains the one state machine.
enum Strategy { FARM, AMBUSH, HUNT, RETREAT }
var strategy: Strategy = Strategy.HUNT
var _strategy_timer: float = 0.0
var _heroes_near: int = 0
var _had_heroes_near: bool = false
## Mobs above this stage's farming gate that are attacking us (refreshed with
## the strategy): we flee from them instead of farming next to them.
var _mob_threats: Array[Node2D] = []
var _cast_lock: float = 0.0
## Seconds until a fight may cast ability 2 again
## (MonsterStrategy.fight_ability_2_interval, restarted by every cast of it).
var _ability_2_rest: float = 0.0
var _resting: bool = false
## Seconds since the last damage packet (rest regeneration waits regen_delay).
var _since_damage: float = 0.0
var _camp_goal: MobSpawnArea = null
## Obstacles (README Monster AI "Barred camps"): the camps of mobs above the
## farming gate that came at it, until the strategy clock passes the value
## (MonsterStrategy.barred_camp_time). _pick_camp skips them and every camp
## whose way leads past one, not the camp it was walking to.
var _obstacle_camps: Dictionary[MobSpawnArea, float] = {}
## Boxed in (every camp behind an obstacle): until the strategy clock passes
## _transit_until it walks past the mobs of _transit_camps to its camp
## (MonsterStrategy.transit_time). No timer: a time stamp, like the obstacles.
var _transit_until: float = -INF
var _transit_camps: Array[MobSpawnArea] = []
## How often mobs above the farming gate came at it (F3, tools/sim_match.gd).
var obstacle_events: int = 0
## Game seconds of strategy ticks (_pre_tick): the clock of the obstacles and
## the transit.
var _strategy_clock: float = 0.0
## The running stage scale tween (_update_stage_scale), killed by the next one.
var _stage_tween: Tween


var current_stage: int = 1
var current_health: float
var current_xp: float = 0.0
var damage_multiplier: float = 1.0

# Permanent meta-skill multipliers (from MetaSkillManager.collect_monster_modifiers).
# 1.0 = no upgrade purchased. Loaded once in _ready before stage config so the
# Monster Base skill tree actually affects gameplay (was previously seeded +
# purchasable but never consumed).
## The build behind them (README "Opponent Threat"): -1 when the player plays
## the monster (the save's trees), else the AI build's threat (0-4). F3 only.
var _ai_threat: int = -1
var _meta_health_mult: float = 1.0
var _meta_damage_mult: float = 1.0
var _meta_speed_mult: float = 1.0
var _meta_xp_mult: float = 1.0
var _meta_evo_threshold_mult: float = 1.0
var _meta_range_mult: float = 1.0
# Generic keys (README "Generic stat keys"), one apply site each, neutral when
# not owned: incoming hits (_receive_damage), rest regeneration (_update_rest),
# cast cooldowns (_cast), damage at the final stage (effective_ability_damage)
# and the XP banked at spawn (_ready; additive, 0 = none).
var _meta_damage_taken_mult: float = 1.0
var _meta_regen_mult: float = 1.0
var _meta_cooldown_mult: float = 1.0
var _meta_final_stage_damage_mult: float = 1.0
var _meta_start_xp: float = 0.0
# Behaviour nodes (additive keys from the same collect_monster_modifiers call;
# 0 = not unlocked). Enrage and Titan Form are flags, Second Wind an amount.
var _meta_enrage: bool = false
var _meta_titan: bool = false
var _meta_stage_2_evo_heal: float = 0.0
# Capstone flags of the monster trees (additive keys, 0 = off).
var _meta_rampage: bool = false
## Heroes this monster killed while Rampage applies (F3 only).
var _rampage_kills: int = 0
var _meta_rebirth: bool = false
## Vampiric Rebirth is once per match: set when the lethal hit is taken.
var _rebirth_spent: bool = false
## Seconds until the bats re-form, from the Scattered state's pending
## transition (F3 only).
var _scatter_left: float = 0.0
## The Body's collision layer while the bats are scattered (restored on exit).
var _scatter_body_layer: int = 0
var _meta_cc_immune: bool = false

## The chart's Vampiric Rebirth state; is_scattered() asks it, so no flag
## mirrors the chart.
@onready var _scattered_state: StateChartState = get_node_or_null(^"StateChart/CompoundState/Scattered") as StateChartState
@onready var _body_area: Area2D = %Body
## The Body circle's radius before any scaling: a standard body (reach_bonus).
@onready var _body_radius: float = _unscaled_body_radius()

var ability_cooldowns := {
	"ability_1": 0.0,
	"ability_2": 0.0,
	"ability_3": 0.0,
}
## The cooldown each slot started at on its last cast, so the HUD can draw
## remaining / total (get_cooldown_progress). Written by _cast only, never
## read by gameplay.
var _cooldown_totals: Dictionary[String, float] = {}

func _ready() -> void:
	if not monster_stats:
		push_error(name + " missing MonsterStats resource!")
		return
	# Load permanent upgrades BEFORE stage config so stage-1 health/damage
	# already reflect any purchased Monster Base skills.
	_load_meta_modifiers()
	# Head Start (monster_start_xp): XP banked before the first kill. Set, not
	# gained, so Bloodhound's XP bonus does not scale it; the next XP gain
	# checks evolution as usual.
	current_xp = _meta_start_xp
	# Rampage listens to every death only while the node applies: a fresh
	# save adds no EventBus listener.
	if _meta_rampage:
		EventBus.entity_died.connect(_on_entity_died_rampage)
	_enter_stage()
	super._ready()

func _process(delta: float) -> void:
	_cast_lock = maxf(_cast_lock - delta, 0.0)
	_ability_2_rest = maxf(_ability_2_rest - delta, 0.0)
	for key in ability_cooldowns.keys():
		if ability_cooldowns[key] > 0.0:
			ability_cooldowns[key] -= delta

	if passive_ability:
		passive_ability.on_passive_update(self, delta)
	# Abilities that keep acting after their cast (an aura, a thrown weapon in
	# flight). Three direct calls: no per-frame array.
	if ability_1:
		ability_1.tick_active(self, delta)
	if ability_2:
		ability_2.tick_active(self, delta)
	if ability_3:
		ability_3.tick_active(self, delta)


## Lifesteal (AbilityBase.deal with lifesteal_pct) and other self-heals: never
## above max HP, and a dead monster is never healed back.
func heal_self(amount: float) -> void:
	if amount <= 0.0 or not is_alive():
		return
	var max_hp: float = get_max_health()
	current_health = minf(current_health + amount, max_hp)
	set_hp_display(current_health, max_hp)


## Applies everything that depends on current_stage: HP, damage, XP value,
## ability stats, size, aggro radius and the Fight leave distance.
## Idempotent, so re-entering a stage never stacks anything. The values that
## never change per stage live on the monster_base_class.tscn root:
## min_distance 20 and taunt_strength 1.5 (more threat per damage point than a
## mob, so a hero Tank has to work harder to peel the monster); a monster
## scene overrides them on its own root. A monster is MELEE: in a fight it
## closes to its reach and holds there between casts (no strafing, no
## preferred distance; EntityBase._melee_reposition). Reach and the Fight
## leave distance are MonsterStats numbers (base_attack_range,
## fight_leave_distance).
func _enter_stage() -> void:
	var stage: int = current_stage
	var new_health: float = _max_health_for_stage(stage)

	if stage == 1 or heal_to_full_on_evolution:
		current_health = new_health
	else:
		# README "Healing on Evolution": gain (new max HP - old max HP).
		current_health = minf(current_health + new_health - _max_health_for_stage(stage - 1), new_health)

	damage_multiplier = monster_stats.get_damage_mult_for_stage(stage) * _meta_damage_mult
	xp_value = monster_stats.get_xp_value_for_stage(stage)
	
	_configure_abilities_for_stage(stage)
	
	set_hp_display(current_health, new_health)
	
	_update_stage_scale(stage)
	# Titan Form's extra size must not widen the aggro circle (see
	# _get_detection_shape_radius; the scale tween keeps it in step).
	_update_detection_radius()

	# Approach enters Fight at attack_range and Fight leaves past max_distance:
	# Titan Form's flat reach moves both by the same amount, so the hysteresis
	# stays what it was (no Approach/Fight ping-pong at the longer range). The
	# range multipliers (Wide Sweep, Long Reach) do not move it; for them
	# EntityBase.fight_leave_range keeps the leave 15 % past the reach.
	max_distance = monster_stats.fight_leave_distance + get_range_bonus()

func _get_entity_level() -> int:
	return current_stage

	
func _configure_abilities_for_stage(stage: int) -> void:
	if ability_1:
		ability_1.apply_stage_stats(stage)

	if ability_2:
		ability_2.apply_stage_stats(stage)

	if ability_3:
		# Locked below its unlock_stage (Ground Slam: 2, or 1 with "Early Slam").
		ability_3.apply_stage_stats(stage)

func _update_stage_scale(stage: int) -> void:
	# Absolute per stage (Titan Form included), so re-applying never compounds.
	var target_scale: Vector2 = _scale_for_stage(stage)
	# A newer evolution takes over from a running one (one scale writer).
	if _stage_tween and _stage_tween.is_valid():
		_stage_tween.kill()
	_stage_tween = create_tween()
	_stage_tween.tween_method(_set_stage_scale, scale, target_scale, 0.5) \
		.set_trans(Tween.TRANS_BACK) \
		.set_ease(Tween.EASE_OUT)


## One step of the stage scale tween. The Hud is re-pinned on every step, so
## the HP bar and level label keep their pixel size through the growth and its
## overshoot. The aggro radius follows the growing root scale step by step (see
## _get_detection_shape_radius): writing the Titan-sized radius before the body
## had grown shrank the circle and dropped the chase target. Without Titan Form
## the radius is constant and _update_detection_radius skips the write.
func _set_stage_scale(s: Vector2) -> void:
	scale = s
	_apply_ui_counter_scale()
	_update_detection_radius()

func _is_attack_ready() -> bool:
	if not _strategy_enabled():
		return ability_cooldowns.get("ability_1", 0.0) <= 0.0
	return not _is_busy() and (is_ability_ready("ability_1") or _slam_ready() or _ability_2_fight_ready())


# ============================================
# EntityBase Virtual Method Overrides
# ============================================

func _get_move_speed() -> float:
	return monster_stats.get_speed_for_stage(current_stage) * _meta_speed_mult * _enrage_factor(enrage_speed_mult)

func _get_attack_range() -> float:
	if not monster_stats:
		return 0.0
	return monster_stats.base_attack_range * _meta_range_mult + get_range_bonus()

## What the stage scale (and Titan Form) grew the body by beyond a standard
## one: the Body circle at the live root scale, less its unscaled radius
## (Grount at Stage III, x1.5: 15.5 px). Ranges to the monster are measured
## from that edge (EntityBase.range_to), so heroes and mobs stand around his
## body instead of inside it; it follows the evolution tween.
func reach_bonus() -> float:
	return _body_radius * maxf(absf(scale.x) - 1.0, 0.0)

func _unscaled_body_radius() -> float:
	if _body_area == null:
		return 0.0
	var shape := _body_area.get_node_or_null(^"CollisionShape2D") as CollisionShape2D
	if shape == null or not (shape.shape is CircleShape2D):
		return 0.0
	return (shape.shape as CircleShape2D).radius

## The aggro circle is a child of the root, so it scales with the monster. With
## Titan Form its world radius follows the live root scale up to the stage's
## own size and holds there: the extra size never widens it (the node buys size,
## HP and reach, not wider senses), and mid-evolution, while the body is still
## growing, it never drops below the radius it had before.
func _get_detection_shape_radius() -> float:
	if not is_titan() or scale.x <= 0.0:
		return detection_radius
	return detection_radius * minf(1.0, monster_stats.get_scale_for_stage(current_stage).x / scale.x)

func _get_idle_retarget_time() -> float:
	return 2.0

func _get_idle_wander_radius() -> float:
	# Roam freely across the map like heroes!
	return 300.0 # Larger radius for exploration

func _get_keep_distance() -> float:
	return 50.0

func _is_always_full_rate() -> bool:
	return true  # camera anchor: never LOD-throttled

func is_alive() -> bool:
	return current_health > 0.0

func get_health() -> float:
	return current_health

func get_max_health() -> float:
	return _max_health_for_stage(current_stage) if monster_stats else current_health

func _receive_damage(packet: DamagePacket) -> void:
	if is_scattered():
		# Vampiric Rebirth: nothing lands on the scattered bats. Canceled, so
		# EventBus skips the reaction and damage_applied, and deal() heals no one.
		packet.canceled = true
		return
	if not is_alive():
		# A hit on the corpse in its death frame (it is freed at the frame's
		# end) lands nowhere: no number, no lifesteal, no threat.
		packet.canceled = true
		return

	last_attacker = packet.source if packet.source is Node2D else null
	_since_damage = 0.0
	# Scarred Hide / Thick Hide (monster_damage_taken_mult), then the stage's
	# own toughness (MonsterStats.damage_taken_mult_per_stage, Gorrak's armour):
	# the hit's final amount, so the damage_applied listeners see what landed.
	packet.amount *= _meta_damage_taken_mult
	packet.amount *= monster_stats.get_damage_taken_mult(current_stage)
	current_health -= packet.amount
	set_hp_display(current_health, get_max_health())

	if current_health <= 0.0:
		current_health = 0.0
		if _try_rebirth():
			return
		state_chart.send_event(CombatEvents.SELF_DEAD)


# ============================================
# XP & Evolution System (Resource-Driven)
# ============================================

func gain_xp(amount: float) -> void:
	current_xp += amount * _meta_xp_mult
	_check_evolution()

func _check_evolution() -> void:
	var next_threshold = _get_next_evolution_threshold()
	
	if current_xp >= next_threshold:
		var new_stage = current_stage + 1
		
		if new_stage <= FINAL_STAGE:
			_evolve_to_stage(new_stage)

func _evolve_to_stage(new_stage: int) -> void:
	current_stage = new_stage

	# Reset cooldowns on evolution
	for key in ability_cooldowns.keys():
		ability_cooldowns[key] = 0.0
		
	if lv_label:
		lv_label.text = str(current_stage)
	# Visual update
	_update_stage_visuals(current_stage)
	
	# Stage stats from the resource (HP, damage, size, spacing).
	_enter_stage()
	# Grount "Second Wind" tops the evolution heal up.
	_apply_evolution_bonus_heal(current_stage)

	evolved.emit(current_stage)
	EventBus.notify_monster_evolved(self, current_stage)

func _get_next_evolution_threshold() -> int:
	if not monster_stats:
		return 999999

	# Lower threshold = faster evolution (Quick Evolution skill = 0.90).
	return int(monster_stats.get_xp_threshold_for_stage(current_stage + 1) * _meta_evo_threshold_mult)


func _load_meta_modifiers() -> void:
	## Pull the monster's build from MetaSkillManager: the player's purchased
	## Monster Base and own-tree upgrades when the player plays the monster,
	## else the AI build at this match's threat (the side rule). Keys default
	## to 1.0 when no matching skill is in it, so an un-upgraded monster
	## behaves exactly as before.
	# Monster Base tree merged with this monster's own tree (monster_<id>).
	var monster_id: StringName = monster_stats.monster_id if monster_stats else &""
	_ai_threat = MetaSkillManager.opponent_threat() if MetaSkillManager.is_ai_side(MatchRewards.Side.MONSTER) else -1
	var mods: Dictionary = MetaSkillManager.collect_monster_modifiers(monster_id)
	_meta_health_mult = float(mods.get("monster_health_mult", 1.0))
	_meta_damage_mult = float(mods.get("monster_damage_mult", 1.0))
	_meta_speed_mult = float(mods.get("monster_speed_mult", 1.0))
	_meta_xp_mult = float(mods.get("monster_xp_mult", 1.0))
	_meta_evo_threshold_mult = float(mods.get("monster_evo_threshold", 1.0))
	_meta_range_mult = float(mods.get("monster_range_mult", 1.0))
	_meta_damage_taken_mult = float(mods.get("monster_damage_taken_mult", 1.0))
	_meta_regen_mult = float(mods.get("monster_regen_mult", 1.0))
	_meta_cooldown_mult = float(mods.get("monster_cooldown_mult", 1.0))
	_meta_final_stage_damage_mult = float(mods.get("monster_s3_damage_mult", 1.0))
	# Additive keys: missing = 0.0 = none / off (Head Start, behaviour nodes).
	_meta_start_xp = float(mods.get("monster_start_xp", 0.0))
	_meta_enrage = float(mods.get("monster_enrage", 0.0)) > 0.5
	_meta_titan = float(mods.get("monster_titan_form", 0.0)) > 0.5
	_meta_stage_2_evo_heal = float(mods.get("monster_stage_2_evo_heal", 0.0))
	_meta_rampage = float(mods.get("monster_rampage", 0.0)) > 0.5
	_meta_rebirth = float(mods.get("monster_rebirth", 0.0)) > 0.5
	_meta_cc_immune = float(mods.get("monster_cc_immune", 0.0)) > 0.5
	# Per-entity ability copies, then the tree's ability nodes (cooldown, dash
	# distance, …). apply_stage_stats re-applies them on every evolution.
	_make_abilities_unique()
	MetaSkillManager.apply_ability_nodes_to_monster(monster_id, _all_abilities())

func _make_abilities_unique() -> void:
	if ability_1 and not ability_1.resource_path.is_empty():
		ability_1 = ability_1.duplicate()
	if ability_2 and not ability_2.resource_path.is_empty():
		ability_2 = ability_2.duplicate()
	if ability_3 and not ability_3.resource_path.is_empty():
		ability_3 = ability_3.duplicate()
	if passive_ability and not passive_ability.resource_path.is_empty():
		passive_ability = passive_ability.duplicate()


func _all_abilities() -> Array[AbilityBase]:
	var out: Array[AbilityBase] = []
	for a in [ability_1, ability_2, ability_3, passive_ability]:
		if a != null:
			out.append(a)
	return out


# ============================================
# A build's numbers without an instance (the menus' overview)
# ============================================
# `mods` is a build as MetaSkillManager merges it (collect_monster_modifiers
# for a spawn, owned_monster_modifiers for the player's own; {} = no nodes).
# These read the keys _load_meta_modifiers reads and give what a healthy
# monster of `stats` has at `stage`: the numbers of _max_health_for_stage,
# _get_move_speed, _get_next_evolution_threshold and effective_ability_damage.
# test_character_detail compares them with a spawned monster of every roster
# def, so the character overview cannot drift from the match.

## Max HP at `stage`: the stats' table x the % HP nodes, plus Titan Form's
## flat bonus from its stage on.
static func build_max_health(stats: MonsterStats, stage: int, mods: Dictionary) -> float:
	var hp: float = stats.get_health_for_stage(stage) * float(mods.get("monster_health_mult", 1.0))
	if float(mods.get("monster_titan_form", 0.0)) > 0.5 and stage >= TITAN_STAGE:
		hp += TITAN_BONUS_HEALTH
	return hp


## Move speed at `stage` (not enraged).
static func build_move_speed(stats: MonsterStats, stage: int, mods: Dictionary) -> float:
	return stats.get_speed_for_stage(stage) * float(mods.get("monster_speed_mult", 1.0))


## XP that evolves the monster into `stage` (2 or 3).
static func build_evolution_xp(stats: MonsterStats, stage: int, mods: Dictionary) -> int:
	return int(stats.get_xp_threshold_for_stage(stage) * float(mods.get("monster_evo_threshold", 1.0)))


## Damage of one cast of `ability` at `stage` (not enraged). `ability` is a
## copy that already holds the stage's numbers (apply_stage_stats(stage)) and
## the build's ability nodes (MetaSkillManager.owned_ability).
static func build_ability_damage(stats: MonsterStats, ability: AbilityBase, stage: int, mods: Dictionary) -> float:
	var tree_mult: float = float(mods.get("monster_damage_mult", 1.0))
	var dmg: float = ability.damage * tree_mult
	if ability.damage_per_stage.is_empty():
		dmg = ability.damage * (stats.get_damage_mult_for_stage(stage) * tree_mult)
	if stage >= FINAL_STAGE:
		dmg *= float(mods.get("monster_s3_damage_mult", 1.0))
	return dmg


# ============================================
# Skill-tree behaviour nodes (Grount tree)
# ============================================

## Max HP of a stage: README table x the % HP nodes, plus Titan Form's flat
## bonus. The single source for get_max_health and the evolution heal.
func _max_health_for_stage(stage: int) -> float:
	var hp: float = monster_stats.get_health_for_stage(stage) * _meta_health_mult
	if _titan_at(stage):
		hp += titan_bonus_health
	return hp


func _scale_for_stage(stage: int) -> Vector2:
	var s: Vector2 = monster_stats.get_scale_for_stage(stage)
	return s * titan_scale_mult if _titan_at(stage) else s


## Grount "Enrage": below enrage_hp_pct of the current max HP. A pure function
## of HP (no stored flag), so it can neither stick nor stack, and every HP
## change — a hit, rest regeneration, the evolution heal — toggles it at once.
func is_enraged() -> bool:
	return _meta_enrage and is_alive() and current_health < get_max_health() * enrage_hp_pct


func _enrage_factor(mult: float) -> float:
	return mult if is_enraged() else 1.0


## Grount "Titan Form": active from titan_stage on. Every effect is derived
## from the stage (max HP, scale, reach), so re-entering a stage never stacks it.
func is_titan() -> bool:
	return _titan_at(current_stage)


func _titan_at(stage: int) -> bool:
	return _meta_titan and stage >= titan_stage


## Flat reach on top of the % range nodes (Titan Form). The attack range,
## Front Cleave's hit radius and the Fight leave distance all grow by it.
func get_range_bonus() -> float:
	return titan_bonus_range if is_titan() else 0.0


## Grount "Second Wind": extra HP when evolving into Stage 2, never above max.
func _apply_evolution_bonus_heal(stage: int) -> void:
	if stage != 2 or _meta_stage_2_evo_heal <= 0.0:
		return
	var max_hp: float = get_max_health()
	current_health = minf(current_health + _meta_stage_2_evo_heal, max_hp)
	set_hp_display(current_health, max_hp)


## Grount "Rampage": a hero this monster killed (EventBus.entity_died with
## killer == self; HeroBase reports its last attacker) resets every ability
## cooldown and heals rampage_heal_pct of max HP. Connected in _ready only
## while the capstone applies.
func _on_entity_died_rampage(entity: Node, killer: Node) -> void:
	if killer != self or not (entity is HeroBase) or not is_alive():
		return
	for key in ability_cooldowns.keys():
		ability_cooldowns[key] = 0.0
	var before: float = current_health
	heal_self(get_max_health() * rampage_heal_pct)
	_rampage_kills += 1
	# Presentation: the rampage cue and its "+N" (AbilityVfx, VfxManager).
	EventBus.notify_ability_event(self, passive_ability, FxEvents.RAMPAGE, global_position, current_health - before)


## Gorrak "Unstoppable" (monster_cc_immune): Irelia's Monster Taunt and Ted's
## Trap Cage skip this monster (IreliaUltimateTaunt, TrapCage). The scattered
## bats of Vampiric Rebirth are immune too, so a cage lets them fly.
func is_cc_immune() -> bool:
	return _meta_cc_immune or is_scattered()


## Nyxa "Vampiric Rebirth": true while the chart's Scattered state is active.
func is_scattered() -> bool:
	return _scattered_state != null and _scattered_state.active


## The first lethal hit of the match sends the monster into the chart's
## Scattered state instead of Dead (HP stays 0 until the bats re-form). False
## (die) when the node does not apply or is spent.
func _try_rebirth() -> bool:
	if not _meta_rebirth or _rebirth_spent or _scattered_state == null:
		return false
	_rebirth_spent = true
	state_chart.send_event(CombatEvents.SELF_SCATTERED)
	return true


## Scattered (scene-wired): the bats are untargetable. At 0 HP no one keeps
## her as a target (is_alive), hits are canceled (_receive_damage) and with
## the Body layer off no area or overlap query finds her. She drops her target,
## any stun and Irelia's taunt (the bats are cc-immune; a taunt that outlived
## the scatter sent her back to the taunter) and flies away from the heroes.
func _on_scattered_state_entered() -> void:
	clear_target()
	clear_stun()
	var taunt: Node = get_node_or_null(^"TauntEffect")
	if taunt != null:
		remove_child(taunt)
		taunt.queue_free()
	_scatter_left = 0.0
	_scatter_body_layer = _body_area.collision_layer
	_body_area.collision_layer = 0
	_set_nav_target(_scatter_point())
	_fade_visual(SCATTER_ALPHA)
	# Presentation: the bat-scatter burst (AbilityVfx).
	EventBus.notify_ability_event(self, passive_ability, FxEvents.SCATTERED, global_position)


## One AI tick while scattered (the chart's step()): fly toward the scatter
## point at rebirth_flee_speed_mult of the move speed.
func _on_scattered_state_stepped() -> void:
	_steer_along_nav(move_speed * rebirth_flee_speed_mult, _tick_delta)


## The delayed ToIdle transition counting down (F3 only).
func _on_scattered_transition_pending(_initial_delay: float, remaining_delay: float) -> void:
	_scatter_left = remaining_delay


## The bats re-form (Scattered -> Idle): still within rebirth_return_distance
## of a hero, she re-forms at the scatter point instead; then the Body layer is
## back and she has rebirth_health_pct of max HP. Idle's entry handler then
## looks for targets as usual.
func _on_scattered_state_exited() -> void:
	var bats_at: Vector2 = global_position
	var near: Node2D = EntityRegistry.nearest(EntityRegistry.heroes, global_position, rebirth_return_distance)
	if near != null:
		teleport_to(_scatter_point())
	_body_area.collision_layer = _scatter_body_layer
	var max_hp: float = get_max_health()
	current_health = max_hp * rebirth_health_pct
	set_hp_display(current_health, max_hp)
	_since_damage = 0.0
	_scatter_left = 0.0
	_fade_visual(1.0)
	# Presentation: the bats fly from where they were and re-form (AbilityVfx).
	EventBus.notify_ability_event(self, passive_ability, FxEvents.REFORMED, bats_at)


## Where the bats fly and re-form: away from the living heroes within twice
## rebirth_return_distance (their centroid), on the first point of the flee
## fan, rebirth_return_distance from her and then further out, that is on the
## navigation mesh and at least rebirth_return_distance from every living
## hero; else the first mesh point of the fan; her own spot when no hero is
## that close or no point fits. A fan point counts only snapped onto the mesh
## and reached by a path from her (within SCATTER_REACH_TOLERANCE): the baked
## world has sealed pockets (tools/bake_nav.gd keeps islands from 400 px2) and
## a point in one, or in a wall edge, would hold her for the rest of the match.
func _scatter_point() -> Vector2:
	var reach: float = rebirth_return_distance * 2.0
	var centroid := Vector2.ZERO
	var n: int = 0
	for h in EntityRegistry.heroes:
		if is_instance_valid(h) and EntityRegistry.is_entity_alive(h) \
				and h.global_position.distance_squared_to(global_position) <= reach * reach:
			centroid += h.global_position
			n += 1
	if n == 0:
		return global_position
	centroid /= float(n)
	var away: Vector2 = global_position - centroid
	away = away.normalized() if away.length_squared() > 0.0001 else Vector2.from_angle(_facing_angle + PI)
	var fallback: Vector2 = global_position
	var found_fallback: bool = false
	var world := get_world_2d()
	for factor: float in SCATTER_RADIUS_FACTORS:
		for deg: float in FLEE_ANGLES_DEG:
			var p: Vector2 = global_position + away.rotated(deg_to_rad(deg)) * rebirth_return_distance * factor
			if not _is_on_nav_mesh(p):
				continue
			p = GameUtils.snap_to_nav(world, p)
			if not GameUtils.nav_path_reaches(world, global_position, p, SCATTER_REACH_TOLERANCE):
				continue
			if EntityRegistry.nearest(EntityRegistry.heroes, p, rebirth_return_distance) == null:
				return p
			if not found_fallback:
				fallback = p
				found_fallback = true
	return fallback


## Presentation: the scattered bats show as a faded body (the CharacterRig's
## fade_alpha, as Ground Slam's leap does: a corpse ignores it).
func _fade_visual(alpha: float) -> void:
	var vis: Node2D = visual_root()
	if vis == null:
		return
	create_tween().tween_property(vis, ^"fade_alpha", alpha, SCATTER_FADE_TIME)


## One F3 HUD line: the monster id, stage, HP, its build ("save" when the
## player plays it; "AI T2 6+4" = the AI build at threat 2, 6 ranks of its own
## tree and 4 of monster_base) and the behaviour nodes this monster carries
## ("!" = active right now; Gravity Slam shows how many the
## last slam pulled, Rampage the heroes killed, Vampiric Rebirth "rebirth" /
## "rebirth! 1.2 s" while scattered / "rebirth spent", Unstoppable), then
## after " | " the live state its abilities report (AbilityBase.debug_tag:
## Night Swarm "swarm! 2.4 s left" / "swarm off", Ram Dash "trample 70 px",
## Cleaver Chop "whirlwind!", Warcry Stomp "warband(last 3)").
func debug_meta_line() -> String:
	var tags: Array[String] = []
	if ability_3 != null and "pull_radius" in ability_3 and float(ability_3.get("pull_radius")) > 0.0:
		var pulled: int = int(ability_3.get("last_pull_count")) if "last_pull_count" in ability_3 else 0
		tags.append("pull(last %d)" % pulled)
	if _meta_enrage:
		tags.append("enrage!" if is_enraged() else "enrage")
	if _meta_stage_2_evo_heal > 0.0:
		tags.append("evoheal +%d" % roundi(_meta_stage_2_evo_heal))
	if _meta_titan:
		tags.append("titan!" if is_titan() else "titan")
	if _meta_rampage:
		tags.append("rampage(%d)" % _rampage_kills)
	if _meta_cc_immune:
		tags.append("unstoppable")
	if _meta_rebirth:
		if is_scattered():
			tags.append("rebirth! %.1f s" % _scatter_left)
		else:
			tags.append("rebirth spent" if _rebirth_spent else "rebirth")
	var listed: String = " ".join(tags) if not tags.is_empty() else "-"
	var monster_id: StringName = monster_stats.monster_id if monster_stats else &""
	var line: String = "%s [%s] S%d HP %d/%d %s nodes: %s" % [name, monster_id, current_stage,
			roundi(current_health), roundi(get_max_health()), _debug_build_tag(monster_id), listed]
	var states: Array[String] = []
	for a: AbilityBase in [ability_1, ability_2, ability_3]:
		var tag: String = a.debug_tag() if a != null else ""
		if not tag.is_empty():
			states.append(tag)
	return line + " | " + " ".join(states) if not states.is_empty() else line


## debug_meta_line's build: "save", or "AI T<threat> <own ranks>+<base ranks>".
func _debug_build_tag(monster_id: StringName) -> String:
	if _ai_threat < 0:
		return "save"
	return "AI T%d %d+%d" % [_ai_threat,
			MetaSkillManager.ai_build_size(MetaSkillManager.monster_tree_id(monster_id), _ai_threat),
			MetaSkillManager.ai_build_size(MetaSkillManager.TREE_MONSTER_BASE, _ai_threat)]


## The F3 line of the camp choice (README Monster AI "Barred camps"): the live
## obstacle camps and the seconds a boxed-in walk past them has left; "" with
## no strategy.
func debug_camps_line() -> String:
	if not _strategy_enabled():
		return ""
	return "camps: obst %d  transit %.1fs" % [_live_obstacles().size(), maxf(_transit_until - _strategy_clock, 0.0)]


## The F3 line under debug_meta_line: the generic tree keys this monster
## carries ("!" = Apex Predator active now; "-" on a fresh save).
func debug_keys_line() -> String:
	var tags: Array[String] = []
	if _meta_damage_taken_mult != 1.0:
		tags.append("dmg taken x%.2f" % _meta_damage_taken_mult)
	if _meta_regen_mult != 1.0:
		tags.append("regen x%.2f" % _meta_regen_mult)
	if _meta_cooldown_mult != 1.0:
		tags.append("cd x%.2f" % _meta_cooldown_mult)
	if _meta_final_stage_damage_mult != 1.0:
		var apex: String = "apex x%.2f" % _meta_final_stage_damage_mult
		tags.append(apex + "!" if current_stage >= FINAL_STAGE else apex)
	if _meta_start_xp > 0.0:
		tags.append("xp +%d" % roundi(_meta_start_xp))
	return "tree keys: " + (" ".join(tags) if not tags.is_empty() else "-")


# ============================================
# Stage Visuals
# ============================================


## Presentation of an evolution. The CharacterRig shows the new stage's parts
## and flashes itself (scene-wired to `evolved`); this adds the expanding ring
## under the monster: the palette's gold, amber at Stage 2, danger at Stage 3,
## 3 px wide as it grows (the Phase 7 toning-down rules).
func _update_stage_visuals(stage: int) -> void:
	var palette := UiPalette.get_default()
	var ring_color: Color = palette.gold
	match stage:
		2: ring_color = palette.amber
		3: ring_color = palette.danger
	RingPulse.spawn(get_parent(), global_position, ring_color, 50.0, 5.0, 3.0, 0.8, 10)

# ============================================
# Combat & AI
# ============================================

func _on_fight_logic(_delta: float) -> void:
	if not is_target_valid():
		return
	
	_choose_and_use_ability()

func _choose_and_use_ability() -> void:
	if _strategy_enabled():
		_choose_and_use_ability_combo()
		return
	match current_stage:
		1:
			_cast("ability_1", ability_1, target_entity)
		2:
			if ability_cooldowns["ability_2"] <= 0.0 and ability_2:
				_cast("ability_2", ability_2, target_entity)
			else:
				_cast("ability_1", ability_1, target_entity)
		_:
			# Stage 3: Prioritize abilities
			if ability_cooldowns["ability_3"] <= 0.0 and ability_3:
				_cast("ability_3", ability_3, target_entity)
			elif ability_cooldowns["ability_2"] <= 0.0 and ability_2:
				_cast("ability_2", ability_2, target_entity)
			else:
				_cast("ability_1", ability_1, target_entity)


## Damage one cast of `ability` deals. README per-stage tables already include
## the stage multiplier (Front Cleave 12/17/24 = 12 x 1.0/1.4/2.0, Ram Dash
## 18/25/36), so a tabled ability only gets the permanent skill-tree bonus;
## applying the stage multiplier again made a stage-3 cleave hit for 48.
## Apex Predator (monster_s3_damage_mult) multiplies at the final stage, and
## Enrage on top of everything at cast time (Grount has no separate basic
## attack: Front Cleave, Ram Dash and Ground Slam all come through here).
func effective_ability_damage(ability: AbilityBase) -> float:
	var dmg: float = ability.damage * _meta_damage_mult
	if ability.damage_per_stage.is_empty():
		dmg = ability.damage * damage_multiplier
	return dmg * _final_stage_damage_factor() * _enrage_factor(enrage_damage_mult)


func _final_stage_damage_factor() -> float:
	return _meta_final_stage_damage_mult if current_stage >= FINAL_STAGE else 1.0


## Cast with an explicit target (null = facing-direction cast, e.g. an escape
## dash). Starts the shared cast lock so abilities never fire on consecutive
## frames while another one is still moving the monster.
func _cast(ability_name: String, ability: AbilityBase, cast_target: Node2D) -> bool:
	if not ability or ability_cooldowns.get(ability_name, 0.0) > 0.0:
		return false
	if not ability.is_unlocked_at(current_stage) or not ability.can_use(self):
		return false
	ability.execute(self, cast_target, effective_ability_damage(ability))
	# Primal Rhythm (monster_cooldown_mult) shortens every cast's cooldown.
	# Less the overshoot of the frame its last cooldown ended in (_process
	# leaves it below zero, at most one frame): casts keep their pace at any
	# step size (README "Watched match against the sims").
	var cooldown: float = ability.cooldown * _meta_cooldown_mult + minf(float(ability_cooldowns.get(ability_name, 0.0)), 0.0)
	ability_cooldowns[ability_name] = cooldown
	_cooldown_totals[ability_name] = cooldown
	if strategy_profile:
		_cast_lock = strategy_profile.cast_lock_time
		if ability_name == "ability_2":
			_ability_2_rest = strategy_profile.fight_ability_2_interval
	EventBus.notify_ability_cast(self, ability, cast_target)
	if instinct != null and ability_name == "ability_1" and is_worthy_foe(cast_target):
		instinct.note_strike()
	return true


# ============================================
# Strategy layer (README "Monster AI — planned")
# ============================================

func _strategy_enabled() -> bool:
	return strategy_profile != null and strategy_profile.enabled


## Its instinct takes it in and out of fights with heroes; mobs are the
## strategy's business (rest, barred camps), and a taunt holds it.
func fights_by_instinct() -> bool:
	return super.fights_by_instinct() and _strategy_enabled() and _get_taunter() == null \
			and is_target_valid() and is_worthy_foe(target_entity)


## Cornered into a fight its strategy did not look for: heroes on a farming or
## resting monster, or a second one at an ambush.
func wants_to_flee() -> bool:
	return is_target_valid() and is_worthy_foe(target_entity) and not _looks_for(target as Node2D)


func can_break_off() -> bool:
	return not _is_busy()


func is_worthy_foe(node: Node) -> bool:
	return node != null and node.is_in_group("Hero")


## What the heroes' instinct asks: would one of my announced attacks hit a
## fighter standing at `at` (within `margin` px)?
func is_in_danger(at: Vector2, margin: float) -> bool:
	for a: AbilityBase in [ability_1, ability_2, ability_3]:
		if a != null and a.is_in_danger(self, at, margin):
			return true
	return false


## The nearest point out of the announced attack `at` lies in.
func danger_exit(at: Vector2, margin: float) -> Vector2:
	for a: AbilityBase in [ability_1, ability_2, ability_3]:
		if a != null and a.is_in_danger(self, at, margin):
			return a.danger_exit(self, at, margin)
	return at


## Pure decision from the current situation (no transitions are stored):
## hurt early-stage monster with heroes close → RETREAT; then by stage.
func _compute_strategy() -> Strategy:
	var p := strategy_profile
	var hp_ratio: float = current_health / maxf(get_max_health(), 1.0)
	if current_stage <= p.retreat_max_stage and hp_ratio < p.retreat_hp_pct and _heroes_near >= p.retreat_min_heroes:
		return Strategy.RETREAT
	if current_stage >= p.hunt_from_stage:
		return Strategy.HUNT
	if current_stage >= p.ambush_from_stage:
		return Strategy.AMBUSH
	return Strategy.FARM


func _pre_tick(delta: float) -> void:
	super._pre_tick(delta)
	if not _strategy_enabled() or not is_alive():
		return
	_since_damage += delta
	_strategy_clock += delta
	_update_rest(delta)
	_strategy_timer -= delta
	if _strategy_timer <= 0.0:
		# Keep the overshoot: at 1/12.5 s a step the 0.5 s tick took 0.56 s.
		# One huge step still updates once.
		_strategy_timer += strategy_profile.strategy_eval_interval
		if _strategy_timer <= 0.0:
			_strategy_timer = strategy_profile.strategy_eval_interval
		_update_strategy()


func _update_strategy() -> void:
	var p := strategy_profile
	_heroes_near = EntityRegistry.count_within(EntityRegistry.heroes, global_position, p.hero_awareness_radius)
	var next: Strategy = _compute_strategy()
	var heroes_close: bool = _heroes_near > 0
	var was_threatened: bool = not _mob_threats.is_empty()
	_mob_threats = _find_mob_threats(next)
	if not was_threatened and not _mob_threats.is_empty():
		# Mobs it cannot beat came at it: their camp is an obstacle, and so is
		# the way past it. Barring only the camp it walked to sent Nyxa to the
		# next camp behind the same Hogs, 9-12 times a minute (seeds 1, 3, 8, 13).
		obstacle_events += 1
		for m: Node2D in _mob_threats:
			var camp: MobSpawnArea = (m as MobBase).spawn_area if m is MobBase else null
			if camp != null:
				_obstacle_camps[camp] = _strategy_clock + p.barred_camp_time
	if next != strategy or heroes_close != _had_heroes_near or was_threatened != not _mob_threats.is_empty():
		strategy = next
		_camp_goal = null
		_idle_timer = 0.0  # Idle re-picks its destination on this step
		if is_target_valid():
			# May drop a hero we are no longer allowed to fight (ENEMY_EXITED;
			# Fight then sends TARGET_LOST on its next step).
			_reevaluate_current_target(0.0)
	_had_heroes_near = heroes_close
	if _get_taunter() != null and is_target_valid():
		state_chart.send_event(CombatEvents.ENEMY_ENTERED)
	elif not is_target_valid():
		# Picks up a cornering hero or a strategy flip while areas already
		# overlap (no new area_entered would fire).
		_check_for_nearby_enemies()
	_try_escape_dash()


## Low-HP rest mode with hysteresis (rest_hp_pct .. resume_hp_pct). Resting
## drops mob targets, keeps away from camps and regenerates out of combat.
func _update_rest(delta: float) -> void:
	var p := strategy_profile
	var max_hp: float = maxf(get_max_health(), 1.0)
	var hp_ratio: float = current_health / max_hp
	var was_resting: bool = _resting
	if strategy == Strategy.HUNT:
		_resting = false
	elif not _resting and hp_ratio < p.rest_hp_pct:
		_resting = true
	elif _resting and hp_ratio >= p.resume_hp_pct:
		_resting = false
	if _resting != was_resting:
		_camp_goal = null
		_idle_timer = 0.0
		if _resting and is_target_valid():
			_reevaluate_current_target(0.0)
	if _resting and _since_damage >= p.regen_delay and p.rest_regen_pct_per_sec > 0.0 and current_health < max_hp:
		# Primal Regeneration (monster_regen_mult) speeds the rest regeneration.
		current_health = minf(current_health + max_hp * p.rest_regen_pct_per_sec * _meta_regen_mult * delta, max_hp)
		set_hp_display(current_health, max_hp)


func is_resting() -> bool:
	return _resting


func _score_target(target_node: Node2D) -> float:
	if not _strategy_enabled():
		return super._score_target(target_node)
	var taunter := _get_taunter()
	if taunter != null:
		return 10000.0 if target_node == taunter else -1000.0
	if _passes_in_transit(target_node):
		return -1000.0  # boxed in: walk past the obstacle's mobs, like a hunt
	var is_hero: bool = target_node.is_in_group("Hero")
	if _resting and not is_hero and not _is_attacking_me(target_node):
		return -1000.0
	if strategy == Strategy.HUNT and not is_hero and not _is_attacking_me(target_node):
		# A hunt walks past camps: it stopped at every one on the way, so a
		# Stage 3 Nyxa spent half her last 100 s on mobs and never reached
		# the heroes (seed 1). Mobs that go for it are still fought.
		return -1000.0
	if not is_hero and not _mob_threats.is_empty():
		return -1000.0  # a mob we cannot beat is on us: leave, don't farm beside it
	if not is_hero and strategy != Strategy.HUNT and target_node is EntityBase \
			and (target_node as EntityBase).get_max_health() > strategy_profile.max_mob_health_for_stage(current_stage):
		return -1000.0  # too tough to farm at this stage: walk on, it leashes home
	if is_hero and not _may_engage_hero(target_node):
		return -1000.0
	var score: float = super._score_target(target_node)
	match strategy:
		Strategy.FARM, Strategy.RETREAT:
			if not is_hero:
				score += 60.0 if _heroes_near == 0 else -200.0
		Strategy.HUNT:
			score += 50.0 if is_hero else -40.0
	if is_hero:
		score += _prey_score(target_node)
	return score


## My taste in heroes (CombatTemperament "Prey"): the one who stands alone, the
## hurt one, and how soon I let one go who got away.
func _prey_score(hero: Node2D) -> float:
	var t: CombatTemperament = instinct.temperament if instinct != null else null
	if t == null:
		return 0.0
	var score: float = 0.0
	var h := hero as EntityBase
	if h != null:
		score += t.prey_hurt * (1.0 - h.get_health() / maxf(h.get_max_health(), 1.0))
		if h.is_withdrawing() and range_to(h) > attack_range:
			score -= t.let_go
	if t.prey_alone > 0.0 and EntityRegistry.count_within(EntityRegistry.heroes, hero.global_position, t.prey_alone_radius, 2) < 2:
		score += t.prey_alone
	return score


## Resting skips mob fights, but not mobs that are already going for us: a
## resting monster that only walked away could be pecked to death by Bats.
## Mobs above the farming gate still get walked away from (they leash home).
func _is_attacking_me(node: Node2D) -> bool:
	return node is EntityBase and (node as EntityBase).target_entity == self


## Mobs above the farming gate that are going for us. A stage-1 Grount cannot
## beat Hogs (fighting back lost more HP in the sim), and while it kept farming
## the Bats next to them, the Hogs killed it (~1 match in 8).
func _find_mob_threats(for_strategy: Strategy) -> Array[Node2D]:
	var out: Array[Node2D] = []
	if for_strategy == Strategy.HUNT:
		return out
	var gate: float = strategy_profile.max_mob_health_for_stage(current_stage)
	for m in EntityRegistry.mobs:
		if is_instance_valid(m) and _is_attacking_me(m) and (m as EntityBase).get_max_health() > gate \
				and not _passes_in_transit(m):
			out.append(m)
	return out


## A mob of a camp a boxed-in monster is walking past (_pick_camp's transit):
## no threat and no target while the transit holds and its HP is at least
## rest_hp_pct (lower, it rests and flees as usual).
func _passes_in_transit(node: Node2D) -> bool:
	if _strategy_clock >= _transit_until or not (node is MobBase):
		return false
	if current_health < strategy_profile.rest_hp_pct * get_max_health():
		return false
	return _transit_camps.has((node as MobBase).spawn_area)


func _may_engage_hero(hero: Node2D) -> bool:
	var p := strategy_profile
	if global_position.distance_squared_to(hero.global_position) <= p.cornered_radius * p.cornered_radius:
		return true  # README "Desperation": cornered, fight back
	return _looks_for(hero)


## A hero the strategy wants to fight.
func _looks_for(hero: Node2D) -> bool:
	var p := strategy_profile
	match strategy:
		Strategy.HUNT:
			return true
		Strategy.AMBUSH:
			if _resting:
				return false  # recover first; a cornered fight is handled above
			if EntityRegistry.count_within(EntityRegistry.heroes, hero.global_position, p.isolation_radius) <= p.ambush_max_heroes:
				return true
			if hero is EntityBase:
				var e := hero as EntityBase
				return e.get_max_health() > 0.0 and e.get_health() / e.get_max_health() < 0.3
			return false
		_:
			return false


func _get_smart_idle_destination() -> Vector2:
	if not _strategy_enabled():
		return super._get_smart_idle_destination()
	if ((strategy == Strategy.FARM or strategy == Strategy.RETREAT or _resting) and _heroes_near > 0) \
			or not _mob_threats.is_empty():
		return _get_flee_destination()
	if strategy == Strategy.HUNT:
		var prey: Node2D = EntityRegistry.nearest(EntityRegistry.heroes, global_position, strategy_profile.hunt_sense_radius)
		if prey:
			return prey.global_position
	elif _resting:
		return _get_rest_destination()
	else:
		var camp := _pick_camp()
		if camp:
			return camp.global_position
	return super._get_smart_idle_destination()


## Best world-eligible camp with mobs left and no hero close to it: more mobs
## and less distance score higher; the current goal is sticky. A live
## obstacle (see _update_strategy) bars itself and every camp behind it: one
## whose straight line, or for the best candidates whose nav path, passes
## within obstacle_clearance of the obstacle's centre (_way_passes). Boxed in
## (every candidate behind one), it takes the best camp anyway and walks past
## the obstacles' mobs for transit_time (_passes_in_transit).
func _pick_camp() -> MobSpawnArea:
	var mgr := EntityRegistry.singleton(&"SpawnManager") as SpawnManager
	if mgr == null:
		return null
	var p := strategy_profile
	var candidates: Array = []  # [score, camp] of every camp it may farm
	var best: MobSpawnArea = null
	var best_score: float = -INF
	for camp in mgr.get_active_spawns():
		if not is_instance_valid(camp):
			continue
		var available: int = camp.virtual_count + _count_huntable(camp.spawned_mobs)
		if available <= 0:
			continue
		if _camp_mob_health(camp) > p.max_mob_health_for_stage(current_stage):
			continue
		if EntityRegistry.count_within(EntityRegistry.heroes, camp.global_position, p.camp_hero_avoid_radius, 1) > 0:
			continue
		var score: float = available * 100.0 - global_position.distance_to(camp.global_position)
		if camp == _camp_goal:
			score += 150.0
		candidates.append([score, camp])
		if score > best_score:
			best_score = score
			best = camp
	var obstacles: Array[MobSpawnArea] = _live_obstacles()
	if best != null and not obstacles.is_empty() and _strategy_clock >= _transit_until:
		var clear: MobSpawnArea = _camp_past_obstacles(candidates, obstacles)
		if clear != null:
			best = clear
		else:
			# Boxed in: pacing beside the obstacle's mobs kept Nyxa at Stage 2
			# for minutes (seed 3: to the 600 s timeout). Walk past them to the
			# best camp; while the transit holds, the goal stays the best.
			_transit_until = _strategy_clock + p.transit_time
			_transit_camps = obstacles
	_camp_goal = best
	return best


## How many candidate camps may cost a nav path query per _pick_camp.
const OBSTACLE_PATH_CHECKS: int = 3


## The best candidate whose way is clear of `obstacles`: the straight line for
## every candidate, then the nav path of the best ones in turn (at most
## OBSTACLE_PATH_CHECKS); null when none is clear.
func _camp_past_obstacles(candidates: Array, obstacles: Array[MobSpawnArea]) -> MobSpawnArea:
	var ranked: Array = candidates.duplicate()
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	var nav_map: RID = GameUtils.usable_nav_map(get_world_2d())
	var checks: int = 0
	for entry: Array in ranked:
		var camp: MobSpawnArea = entry[1]
		if obstacles.has(camp) or _way_passes(PackedVector2Array([global_position, camp.global_position]), obstacles):
			continue
		if not nav_map.is_valid():
			return camp
		if checks >= OBSTACLE_PATH_CHECKS:
			return null
		checks += 1
		if not _way_passes(NavigationServer2D.map_get_path(nav_map, global_position, camp.global_position, true), obstacles):
			return camp
	return null


## True when the polyline `way` comes within obstacle_clearance of an
## obstacle's centre, and closer to it than the monster stands now (a way
## that leads away from an obstacle it just fled from is clear).
func _way_passes(way: PackedVector2Array, obstacles: Array[MobSpawnArea]) -> bool:
	for camp: MobSpawnArea in obstacles:
		var c: Vector2 = camp.global_position
		var limit: float = minf(strategy_profile.obstacle_clearance, global_position.distance_to(c) - 1.0)
		for i in range(way.size() - 1):
			if Geometry2D.get_closest_point_to_segment(c, way[i], way[i + 1]).distance_to(c) < limit:
				return true
	return false


## Obstacle camps whose time has not run out, that still hold mobs and whose
## mobs are still above this stage's farming gate (an evolution can open it).
func _live_obstacles() -> Array[MobSpawnArea]:
	var out: Array[MobSpawnArea] = []
	var gate: float = strategy_profile.max_mob_health_for_stage(current_stage)
	for key: Variant in _obstacle_camps.keys():
		if not is_instance_valid(key) or _obstacle_camps[key] <= _strategy_clock:
			continue
		var camp := key as MobSpawnArea
		if camp.total_mob_count() > 0 and _camp_mob_health(camp) > gate:
			out.append(camp)
	return out


## Mobs of `mobs` this monster may hit: its own warband (Gorrak's Call of the
## Herd) spares it and is spared by every ability, so it is no prey.
func _count_huntable(mobs: Array) -> int:
	var n: int = 0
	for mob: Node in mobs:
		if is_instance_valid(mob) and GameUtils.can_entity_target(self, mob):
			n += 1
	return n


## Stay put once clear of every camp with mobs left; otherwise step away from
## all camps within rest_camp_clearance at once (stepping away from only the
## nearest one ping-ponged between two camps).
func _get_rest_destination() -> Vector2:
	var mgr := EntityRegistry.singleton(&"SpawnManager") as SpawnManager
	if mgr == null:
		return global_position
	var clearance: float = strategy_profile.rest_camp_clearance
	var push := Vector2.ZERO
	for camp in mgr.get_active_spawns():
		if not is_instance_valid(camp) or camp.spawned_mobs.size() + camp.virtual_count <= 0:
			continue
		var off: Vector2 = global_position - camp.global_position
		var d: float = off.length()
		if d < clearance:
			push += off.normalized() * (clearance - d) if d > 0.001 else Vector2.from_angle(_facing_angle + PI)
	if push.length_squared() < 0.0001:
		return global_position
	var dest: Vector2 = global_position + push.normalized() * idle_wander_radius
	if not _is_on_nav_mesh(dest):
		return super._get_smart_idle_destination()
	return dest


## Max HP of the mobs a camp spawns (cached per mob scene; read from an
## instance that never enters the tree, so nothing registers).
static var _scene_mob_health: Dictionary = {}

func _camp_mob_health(camp: MobSpawnArea) -> float:
	if not camp.spawned_mobs.is_empty() and is_instance_valid(camp.spawned_mobs[0]):
		return camp.spawned_mobs[0].get_max_health()
	if camp.mob_scene == null:
		return 0.0
	var key: String = camp.mob_scene.resource_path
	if not _scene_mob_health.has(key):
		var probe := camp.mob_scene.instantiate() as MobBase
		_scene_mob_health[key] = probe.max_health if probe else 0.0
		if probe:
			probe.free()
	return float(_scene_mob_health[key])


## Flee candidates: headings off the straight-away direction, straight first,
## then alternating sides, tried at each fraction of idle_wander_radius in turn.
const FLEE_ANGLES_DEG: Array[float] = [0.0, -30.0, 30.0, -60.0, 60.0, -90.0, 90.0, -120.0, 120.0, -150.0, 150.0]
const FLEE_RADIUS_FACTORS: Array[float] = [1.0, 0.5]

## A reachable point away from the heroes close by (heroes outrun a stage-1
## monster, so hiding relies on breaking awareness early + the escape dash).
func _get_flee_destination() -> Vector2:
	var centroid := Vector2.ZERO
	var n: int = 0
	var r_sq: float = strategy_profile.hero_awareness_radius * strategy_profile.hero_awareness_radius
	for h in EntityRegistry.heroes:
		if is_instance_valid(h) and h.global_position.distance_squared_to(global_position) <= r_sq:
			centroid += h.global_position
			n += 1
	for m in _mob_threats:
		if is_instance_valid(m):
			centroid += m.global_position
			n += 1
	if n == 0:
		return super._get_smart_idle_destination()
	centroid /= float(n)
	var away: Vector2 = global_position - centroid
	away = away.normalized() if away.length_squared() > 0.0001 else Vector2.from_angle(_facing_angle + PI)
	# Widen the fan and shorten the step before giving up: against a wall the
	# straight-away candidates are all off the mesh, and returning our own
	# position froze the monster there while ranged heroes shot it.
	var best: Vector2 = global_position
	var best_d: float = -1.0
	var wander: float = idle_wander_radius
	for factor: float in FLEE_RADIUS_FACTORS:
		var radius: float = wander * factor
		for deg: float in FLEE_ANGLES_DEG:
			var p2: Vector2 = global_position + away.rotated(deg_to_rad(deg)) * radius
			if not _is_on_nav_mesh(p2):
				continue
			var d: float = p2.distance_squared_to(centroid)
			if d > best_d:
				best_d = d
				best = p2
		if best_d >= 0.0:
			return best
	return super._get_smart_idle_destination()


## Irelia's taunt marks us with a TauntEffect child carrying the taunter.
func _get_taunter() -> Node2D:
	var fx: Node = get_node_or_null(^"TauntEffect")
	if fx == null:
		return null
	var t: Variant = fx.get_meta(&"taunter", null)
	if is_instance_valid(t) and t is Node2D:
		return t as Node2D
	return null


# ---------- combos ----------

func _is_busy() -> bool:
	if _cast_lock > 0.0:
		return true
	for a in [ability_1, ability_2, ability_3]:
		if a != null and (a as AbilityBase).is_channeling():
			return true
	return false


func _slam_ready() -> bool:
	return ability_3 != null and ability_3.is_unlocked_at(current_stage) and is_ability_ready("ability_3")


## Fight: Ground Slam when it would hit enough targets, else Front Cleave
## (aimed first: the cleave reads the sprite's facing).
func _choose_and_use_ability_combo() -> void:
	if _is_busy() or not is_target_valid():
		return
	if _slam_ready() and _count_slam_targets() >= strategy_profile.slam_min_targets:
		if _cast("ability_3", ability_3, target_entity):
			return
	if _ability_2_fight_ready():
		_aim_at_target()
		if _cast("ability_2", ability_2, target_entity):
			return
	if is_ability_ready("ability_1"):
		_aim_at_target()
		_cast("ability_1", ability_1, target_entity)


## Fight: ability 2 at the target when it is ready, the target is in its reach
## and fight_ability_2_interval passed since its last cast (MonsterStrategy):
## Ram Dash rams the hero, Shadow Swoop swoops through, the Tusk Axe is thrown.
## A hero (or any target with dash_on_mobs), in AMBUSH or HUNT; in FARM and
## RETREAT a movement skill stays the escape (escape_with_ability_2), a thrown
## axe is used there too.
func _ability_2_fight_ready() -> bool:
	var p := strategy_profile
	if p.fight_ability_2_interval <= 0.0 or _ability_2_rest > 0.0 or ability_2 == null or not is_ability_ready("ability_2"):
		return false
	if not ability_2.is_unlocked_at(current_stage) or not ability_2.can_use(self):
		return false
	if p.escape_with_ability_2 and strategy != Strategy.AMBUSH and strategy != Strategy.HUNT:
		return false
	if not is_target_valid() or not (target_entity.is_in_group("Hero") or p.dash_on_mobs):
		return false
	return distance_to_target() <= ability_2.get_reach()


func _count_slam_targets() -> int:
	var reach: float = ability_3.get_reach()
	# Where the ultimate lands: Ground Slam's leap target, or the monster
	# itself for an aura or an in-place stomp.
	var center: Vector2 = ability_3.get_cast_center(self, target_entity)
	var n: int = EntityRegistry.count_within(EntityRegistry.hero_side, center, reach)
	if strategy != Strategy.HUNT:
		# Living mobs in reach, less his own warband (the slam spares it).
		var r_sq: float = reach * reach
		for mob in EntityRegistry.mobs:
			if is_instance_valid(mob) and EntityRegistry.is_entity_alive(mob) \
					and center.distance_squared_to(mob.global_position) <= r_sq \
					and GameUtils.can_entity_target(self, mob):
				n += 1
	return n


func _aim_at_target() -> void:
	if not is_target_valid():
		return
	var dir: Vector2 = target.global_position - global_position
	if dir.length_squared() < 0.0001:
		return
	_facing_angle = dir.angle()
	if sprite:
		sprite.rotation = _facing_angle


## Approach: Ram Dash as a gap closer (lands in Cleave range with Cleave about
## to be ready). FARM keeps the dash for escapes.
func _try_gap_close() -> bool:
	var p := strategy_profile
	if ability_2 == null or not is_ability_ready("ability_2") or not is_target_valid():
		return false
	if strategy != Strategy.AMBUSH and strategy != Strategy.HUNT:
		return false
	if not target_entity.is_in_group("Hero") and not p.dash_on_mobs:
		return false
	# Cheap gates before the full score (this runs every Approach tick).
	var d: float = distance_to_target()
	if d < p.dash_min_range or d > ability_2.get_reach():
		return false
	if get_ability_cooldown("ability_1") > p.dash_cleave_window:
		return false
	# The target may have become off-limits since the last re-evaluation (a
	# second hero joined an ambushed one); the dash would land inside the
	# cornered radius and force the fight the strategy refused.
	if _score_target(target_entity) <= 0.0:
		return false
	_aim_at_target()
	return _cast("ability_2", ability_2, target_entity)


func _try_escape_dash() -> void:
	var p := strategy_profile
	if not p.escape_with_ability_2:
		return
	if ability_2 == null or not is_ability_ready("ability_2") or _is_busy() or _get_taunter() != null:
		return
	var runs_for_life: bool = instinct != null and (instinct.reason == CombatInstinct.Reason.HURT or instinct.reason == CombatInstinct.Reason.FLIGHT)
	if not (runs_for_life or strategy == Strategy.RETREAT or (strategy == Strategy.FARM and _heroes_near >= p.retreat_min_heroes)):
		return
	var h: Node2D = EntityRegistry.nearest(EntityRegistry.heroes, global_position, p.escape_dash_radius)
	if h == null:
		return
	var away: Vector2 = global_position - h.global_position
	away = away.normalized() if away.length_squared() > 0.0001 else Vector2.RIGHT
	if not _is_on_nav_mesh(global_position + away * ability_2.get_reach()):
		return
	_facing_angle = away.angle()
	if sprite:
		sprite.rotation = _facing_angle
	_cast("ability_2", ability_2, null)


func _on_approach_state_processing(delta: float) -> void:
	if _strategy_enabled():
		if _is_busy():
			return  # a dash / leap is moving us
		if _try_gap_close():
			return
	super._on_approach_state_processing(delta)


func _on_fight_state_processing(delta: float) -> void:
	if _strategy_enabled() and _is_busy():
		return
	super._on_fight_state_processing(delta)


## A cast still running (a dash, a leap) moves the monster itself.
func _on_withdraw_state_processing(delta: float) -> void:
	if _strategy_enabled() and _is_busy():
		return
	super._on_withdraw_state_processing(delta)

# ============================================
# Helper Methods
# ============================================

func get_stage() -> int:
	return current_stage

## Total XP (current_xp) at which the monster evolves next, meta upgrades
## included (999999 past the last stage). Read by the monster HUD.
func get_evolution_threshold() -> int:
	return _get_next_evolution_threshold()

func get_ability_cooldown(ability_name: String) -> float:
	return ability_cooldowns.get(ability_name, 0.0)

## 0.0 right after a cast, 1.0 when ready. Polled by the monster HUD
## (CooldownSource.Monster), like AbilitySystem.get_cooldown_progress.
func get_cooldown_progress(ability_name: String) -> float:
	var remaining: float = ability_cooldowns.get(ability_name, 0.0)
	var total: float = _cooldown_totals.get(ability_name, 0.0)
	if remaining <= 0.0 or total <= 0.0:
		return 1.0
	return clampf(1.0 - remaining / total, 0.0, 1.0)

func is_ability_ready(ability_name: String) -> bool:
	return ability_cooldowns.get(ability_name, 0.0) <= 0.0
