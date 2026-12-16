extends EntityBase
class_name HeroBase

@export_group("Ultimate Auto-Cast")
@export var auto_use_ultimate: bool = true
## Don't auto-fire the ult unless it reaches at least this many enemies
## (AbilityBase.count_reached: inside the ultimate's own area, from where it is
## cast). Prevents Vlad from nuking a single bat with Blood Bomb.
## Not an export: _apply_match_config sets it from MatchConfig in _ready.
var auto_ult_min_enemies: int = 3
## OR: auto-fire if any ally is below this HP fraction (panic ult), when the
## ultimate reaches at least one enemy.
## Not an export: _apply_match_config sets it from MatchConfig in _ready.
var auto_ult_panic_hp_pct: float = 0.25
## How often to evaluate the auto-ult conditions. 4 Hz is plenty.
@export var auto_ult_check_interval: float = 0.25

@export_group("Fight Side")
## Hold a side around the target in a fight (EntityBase._hold_fight_side):
## between swings this hero walks around its target to fight_side_deg. Off =
## the role's default (River strafes).
@export var hold_fight_side: bool = false
## The side's direction from the target in degrees: 0 = east, 90 = south (in
## front of the target as drawn), 180 = west. Each hero scene sets its own, so
## the team spreads around one target and stays in front of or beside an
## evolved monster's body rather than behind it.
@export_range(-180.0, 180.0) var fight_side_deg: float = 90.0

@export_group("Active Auto-Cast")
## Heroes are AI-controlled: without this the active ability (Irelia's shield,
## Ted's Rally Cry, Vlad's mine, River's weapon swap) was never used at all.
@export var auto_use_active: bool = true

@onready var stats: HeroStatsComponent = %HeroStats
@onready var ability_system: AbilitySystem = %AbilitySystem

var max_health: float:
	get: return stats.get_max_health() if stats else 100.0

var health: float:
	get: return stats.get_current_health() if stats else 0.0

var _auto_ult_timer: float = 0.0
var _auto_active_timer: float = 0.0
# Temporary attack-speed boost (Rally Cry etc.); read by AbilitySystem.
var _attack_speed_boost: float = 1.0
var _attack_speed_boost_timer: float = 0.0
## Seconds left in which every hit on this hero is canceled (Irelia's Last
## Stand). A timer on the hero, whatever its chart state; 0 = takes damage.
var _invulnerable_timer: float = 0.0

func _ready() -> void:
	if not stats or not stats.base_stats:
		push_error(name + " requires HeroStatsComponent with base_stats!")
		return

	# HeroStats.health_changed / leveled_up are wired in HeroBaseClass.tscn.
	_setup_combat_role_from_stats()
	_apply_match_config(MatchConfig.for_current_match())
	# The scene VisionArea (HeroBaseClass.tscn) takes its radius from
	# HeroStats in both play modes: it is also the hero AI's exploration
	# memory, which must not depend on the side the player chose.
	var vision := get_node_or_null(^"VisionArea") as VisionArea
	if vision:
		vision.set_vision_radius(stats.base_stats.vision_radius)

	# Apply permanent meta-skill upgrades to this hero's stats BEFORE
	# super._ready() so the EntityBase HUD setup reads the post-bonus
	# max_health for the floating HP bar.
	MetaSkillManager.apply_unlocked_to_hero(self)
	_apply_start_level()

	super._ready()

## Veteran Squad (hero_base key start_level): the hero starts the match at the
## tree's start level (HeroStatsComponent.apply_start_level). Runs after the
## tree is applied and before EntityBase._ready writes the level label and HP
## bar. Nothing happens at level 1, the fresh-save default.
func _apply_start_level() -> void:
	stats.apply_start_level()


## One F3 HUD line for the followed hero: the tree keys without a stat of their
## own it carries ("cd" = active and ultimate; "team speed" = River's
## Pathfinder aura on every hero; "-" on a fresh save).
func debug_keys_line() -> String:
	var tags: Array[String] = []
	if stats.get_damage_taken_multiplier() != 1.0:
		tags.append("dmg taken x%.2f" % stats.get_damage_taken_multiplier())
	if stats.get_cooldown_multiplier() != 1.0:
		tags.append("cd x%.2f" % stats.get_cooldown_multiplier())
	if stats.get_start_level() > 1:
		tags.append("start Lv %d" % stats.get_start_level())
	if team_move_speed_aura() != 1.0:
		tags.append("team speed x%.2f" % team_move_speed_aura())
	return "tree keys: " + (" ".join(tags) if not tags.is_empty() else "-")

func _process(delta: float) -> void:
	if _attack_speed_boost_timer > 0.0:
		_attack_speed_boost_timer -= delta
		if _attack_speed_boost_timer <= 0.0:
			_attack_speed_boost = 1.0
	if _invulnerable_timer > 0.0:
		_invulnerable_timer = maxf(_invulnerable_timer - delta, 0.0)
	if is_stunned():
		return
	if auto_use_active and is_alive():
		_auto_active_timer -= delta
		if _auto_active_timer <= 0.0:
			_auto_active_timer = auto_ult_check_interval
			if is_active_ready() and _should_auto_use_active():
				_use_active_now()
	if not auto_use_ultimate:
		return
	# Throttle the ult-check; it scans the enemy registry.
	_auto_ult_timer -= delta
	if _auto_ult_timer > 0.0:
		return
	_auto_ult_timer = auto_ult_check_interval
	if is_ultimate_ready() and _should_auto_use_ultimate():
		use_ultimate()


## Default: fire the active once actually fighting (target within reach).
## Heroes override for support logic (River swaps weapons, Irelia shields).
func _should_auto_use_active() -> bool:
	if not is_target_valid():
		return false
	return distance_to_target() <= maxf(attack_range * 1.5, 120.0)


func _use_active_now() -> void:
	use_active_ability()


## Temporary attack-speed multiplier (Rally Cry, and the haste of War Cry and
## Rallying Taunt). Folded into basic-attack cooldown recovery by
## AbilitySystem.get_attack_speed_multiplier. A weaker boost never replaces a
## stronger one that is still running; an equal or stronger one restarts it.
func apply_attack_speed_boost(multiplier: float, duration: float) -> void:
	if _attack_speed_boost_timer > 0.0 and multiplier < _attack_speed_boost:
		return
	_attack_speed_boost = maxf(multiplier, 0.01)
	_attack_speed_boost_timer = duration


func get_attack_speed_boost() -> float:
	return _attack_speed_boost

## Pre-round strategy (PreRoundScreen → MatchConfig). Called from _ready, so
## MatchConfig owns these values for every hero (the player's sliders, or the
## neutral defaults when the heroes are the AI opponent). priority_mob stays
## an EntityBase export because mobs and the monster use their scene value.
func _apply_match_config(cfg: MatchConfig) -> void:
	auto_ult_min_enemies = cfg.auto_ult_min_enemies()
	auto_ult_panic_hp_pct = cfg.auto_ult_panic_hp_pct()
	priority_mob = int(cfg.priority_mob())
	if instinct != null:
		instinct.caution = cfg.caution()


## Fire the ultimate when it is worth it: it reaches auto_ult_min_enemies
## enemies inside its own area (AbilityBase.count_reached: Blood Bomb around
## Vlad, Monster Taunt the monster within Irelia's taunt range, Trap Cage
## within Ted's throw range), or it reaches one and an ally is below the panic
## HP. Nothing in reach, no cast: it used to count the enemies around the
## target wherever that stood. River overrides it (Supply Drop heals).
func _should_auto_use_ultimate() -> bool:
	if not is_target_valid() or ability_system == null or ability_system.ultimate_ability == null:
		return false
	var reached: int = ability_system.ultimate_ability.count_reached(self, target_entity as Node2D, auto_ult_min_enemies)
	if reached >= auto_ult_min_enemies:
		return true
	if reached <= 0:
		return false
	var team := TeamRegistry.get_team(TeamRegistry.HEROES)
	return team != null and team.find_lowest_hp_ally(auto_ult_panic_hp_pct, self) != null

## The side this hero holds around its target (fight_side_deg), or none.
func _fight_side() -> Vector2:
	var station: Vector2 = instinct.station_side() if instinct != null else Vector2.ZERO
	if station != Vector2.ZERO:
		return station
	return Vector2.from_angle(deg_to_rad(fight_side_deg)) if hold_fight_side else Vector2.ZERO

## This hero's goal from HeroExplorationController (formation slot or detour).
var exploration_target: Vector2 = Vector2.ZERO
var use_exploration_target: bool = false

func set_exploration_target(new_target: Vector2) -> void:
	exploration_target = new_target
	use_exploration_target = true

## Idle goal: the exploration goal while the controller runs, else the
## random-sample default (which then prefers unexplored fog).
func _get_smart_idle_destination() -> Vector2:
	var goal := _get_exploration_goal()
	if goal != Vector2.ZERO:
		return goal
	return super._get_smart_idle_destination()

## My own exploration target, else the group's; ZERO without a controller.
func _get_exploration_goal() -> Vector2:
	var controller := EntityRegistry.singleton(&"HeroExplorationController") as HeroExplorationController
	if controller == null:
		return Vector2.ZERO
	if exploration_target != Vector2.ZERO:
		return exploration_target
	return controller.get_current_group_target()

## Heroes sample idle points 1.5x further out than their wander radius.
func _idle_sample_radius() -> float:
	return idle_wander_radius * 1.5

## Unexplored fog scores high, explored ground slightly low.
func _destination_bonus(point: Vector2) -> float:
	var fog_system: Node = EntityRegistry.singleton(&"FogOfWar")
	if GameUtils.is_position_explored(fog_system, point):
		return -50.0
	return 200.0

func _setup_combat_role_from_stats() -> void:
	if not stats or not stats.base_stats:
		return
	
	# Read from HeroStats resource
	combat_role = stats.base_stats.combat_role
	preferred_distance = stats.base_stats.preferred_distance
	min_distance = stats.base_stats.min_distance
	max_distance = stats.base_stats.max_distance
	strafe_enabled = stats.base_stats.strafe_enabled
	strafe_speed = stats.base_stats.strafe_speed
	strafe_change_interval = stats.base_stats.strafe_change_interval
	# The Fight gate is `min_distance <= distance <= attack_range`. A minimum at
	# or above the range (Vlad shipped 80 vs 50) means the hero NEVER attacks.
	var reach: float = stats.get_attack_range() if stats.get_attack_range() > 0.0 else stats.base_stats.base_attack_range
	# (Ranged heroes legitimately kite at ~60% of their range; only a band too
	# thin to stand in is a data error.)
	if min_distance > reach * 0.8:
		push_warning("%s: min_distance %.0f leaves no attack band below range %.0f — clamped" % [name, min_distance, reach])
		min_distance = reach * 0.5
	preferred_distance = clampf(preferred_distance, min_distance, maxf(reach, min_distance))


func _is_attack_ready() -> bool:
	if not ability_system:
		return true
	return ability_system.cooldowns[AbilityBase.AbilityType.BASIC_ATTACK] <= 0.0

func _get_entity_level() -> int:
	if stats:
		return stats.level
	return 1

## In-round XP from mob kills nearby (MobBase._share_hero_xp).
func gain_xp(amount: float) -> void:
	if stats:
		stats.add_xp(amount)

func _on_level_changed(new_level: int) -> void:
	if lv_label:
		lv_label.text = str(new_level)

func _get_move_speed() -> float:
	var speed: float = stats.get_move_speed() if stats else 96.0
	return speed * team_move_speed_aura()

## The hero team's move-speed aura (River's Pathfinder); x1.0 without one.
func team_move_speed_aura() -> float:
	var team := TeamRegistry.get_team(TeamRegistry.HEROES)
	return team.move_speed_aura() if team else 1.0

func _get_attack_range() -> float:
	return stats.get_attack_range() if stats else 50.0

func _get_idle_retarget_time() -> float:
	return stats.base_stats.idle_retarget_time if stats and stats.base_stats else 1.2

func _get_idle_wander_radius() -> float:
	return stats.base_stats.idle_wander_radius if stats and stats.base_stats else 160.0

func _get_keep_distance() -> float:
	return stats.base_stats.keep_distance if stats and stats.base_stats else 24.0

func _is_always_full_rate() -> bool:
	return true  # camera anchor: never LOD-throttled

func is_alive() -> bool:
	return stats.is_alive() if stats else false

func get_health() -> float:
	return stats.get_current_health() if stats else 0.0

func get_max_health() -> float:
	return stats.get_max_health() if stats else 0.0

## Every hero heal (River's staff, MediKit, Irelia's regen) goes through here.
func heal(amount: float) -> void:
	if stats:
		stats.heal(amount)


## The caster's own lifesteal (AbilityBase.deal: Vlad's Sanguine Feast). A
## dead hero is never healed back.
func heal_self(amount: float) -> void:
	if amount > 0.0 and is_alive():
		heal(amount)


## Cancel every hit for `duration` seconds (a running immunity is never cut
## short). Irelia's Last Stand.
func make_invulnerable(duration: float) -> void:
	_invulnerable_timer = maxf(_invulnerable_timer, duration)


func is_invulnerable() -> bool:
	return _invulnerable_timer > 0.0


## A hit is about to kill this hero: true when something keeps it alive at
## 1 HP instead (Irelia's Last Stand overrides it). Default: nothing does.
func _survives_lethal_hit() -> bool:
	return false

func _receive_damage(packet: DamagePacket) -> void:
	if not is_alive() or not stats:
		# A hit on a fallen hero (its death frame) lands nowhere.
		packet.canceled = true
		return
	if is_invulnerable():
		# Nothing lands: EventBus skips the reaction and damage_applied.
		packet.canceled = true
		return

	last_attacker = packet.source if packet.source is Node2D else null
	# Tempered Mail / Plated (damage_taken_mult): the hit's final amount, so the
	# damage_applied listeners (numbers, threat, the sim) see what landed.
	packet.amount *= stats.get_damage_taken_multiplier()
	var hp: float = stats.get_current_health()
	if packet.amount >= hp and _survives_lethal_hit():
		packet.amount = maxf(hp - 1.0, 0.0)
	stats.take_damage(packet.amount)

	if not stats.is_alive():
		state_chart.send_event(CombatEvents.SELF_DEAD)

func _on_health_changed(current: float, max_hp: float) -> void:
	set_hp_display(current, max_hp)

func _on_fight_logic(_delta: float) -> void:
	if ability_system and ability_system.use_basic_attack(target_entity) and instinct != null:
		instinct.note_strike()

func is_worthy_foe(node: Node) -> bool:
	return node is MonsterBase

func use_active_ability() -> bool:
	if not ability_system:
		return false
		
	if not is_target_valid():
		return false
	return ability_system.use_active(target_entity)

func use_ultimate() -> bool:
	if not ability_system or ability_system.is_on_cooldown(AbilityBase.AbilityType.ULTIMATE):
		return false
		
	if not is_target_valid():
		return false
		
	return ability_system.use_ultimate(target_entity)

func is_active_ready() -> bool:
	return ability_system and not ability_system.is_on_cooldown(AbilityBase.AbilityType.ACTIVE)

func is_ultimate_ready() -> bool:
	return ability_system and not ability_system.is_on_cooldown(AbilityBase.AbilityType.ULTIMATE)
