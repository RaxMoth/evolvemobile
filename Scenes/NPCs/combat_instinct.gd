class_name CombatInstinct
extends Node

## Decides when its fighter leaves a fight, where it goes and when it comes
## back (README "Fight Identity"). The %Instinct node of HeroBaseClass.tscn
## and monster_base_class.tscn; the character's scene sets `temperament`.
##
## The state chart stays the one state machine: leaving is its Withdraw state
## (CombatEvents.BREAK_OFF from Approach and Fight, RETURN_TO_FIGHT back to
## Approach). `reason` only says why the fighter left, as
## MonsterBase.strategy says what a monster is up to. EntityBase calls think()
## every AI tick and step_withdraw() while the chart is in Withdraw.

enum Reason { NONE, DODGE, PANIC, DIVE, HURT, REGROUP, FLIGHT }

## Px past the edge of an announced attack a dodge aims for.
const DODGE_MARGIN: float = 22.0
## Longest a dodge lasts, whatever the attack does.
const DODGE_TIME: float = 2.5
## Seconds between two looks for a better place while withdrawing.
const REPLAN_TIME: float = 0.5
## An enemy this close for CORNERED_TIME while the fighter runs: it cannot get
## away, so it turns and fights.
const CORNERED_PX: float = 75.0
const CORNERED_TIME: float = 1.4
## Seconds between two runs for shelter.
const PANIC_REST: float = 2.5
## Below this share of the enemy's HP nobody breaks off for its own HP.
const FINISH_HP: float = 0.12
## Enemy fighters further away than this do not count as a threat.
const THREAT_PX: float = 520.0
## The line: how far from the guardian a fighter waits for a darting enemy.
const LINE_PX: float = 220.0
## How far behind the guardian a fighter in its shelter stands.
const SHELTER_PX: float = 130.0
## Directions tried around the fighter for a place to go, and how many of the
## best ones are checked against the navigation mesh.
const PLACES: int = 8
const PLACE_CHECKS: int = 5
const PLACE_PX: float = 230.0
## The same for a flight: a real run, not a step aside.
const FLIGHT_PX: float = 420.0
## A place closer than this is no way out.
const MIN_WAY: float = 50.0

## Seconds between two looks at how the team is doing.
const CALL_INTERVAL: float = 0.5

@export var temperament: CombatTemperament

## Why the fighter is out of the fight (NONE while it fights).
var reason: Reason = Reason.NONE
## Where it is going.
var goal: Vector2 = Vector2.ZERO
## How often it broke off in this life, by reason (F3, the sims).
var breaks: Dictionary[Reason, int] = {}
## Scales break_hp_pct (the heroes' aggression dial, MatchConfig.caution; 1 =
## as in the data).
var caution: float = 1.0

var _away: float = 0.0
var _replan: float = 0.0
var _strikes: int = 0
var _hurt_rest: float = 0.0
var _panic_rest: float = 0.0
var _flight_rest: float = 0.0
var _danger_time: float = 0.0
var _cornered: float = 0.0
var _hang: float = 0.0
var _since_hit: float = INF
## Which way round the enemy the next dive goes (1 or -1): it alternates.
var _dive_side: float = 1.0
var _call_timer: float = 0.0
## Share of the maximum HP lost lately; runs out over shock_window.
var _shock: float = 0.0
## REGROUP: seconds until this fighter joins a called fall-back (the guardian
## leaves last) and how long the team stays out; < 0 = none called.
var _regroup_in: float = -1.0
var _regroup_time: float = 0.0

@onready var _me: EntityBase = get_parent() as EntityBase


# ============================================
# What EntityBase asks and tells
# ============================================

## Every AI tick outside Withdraw.
func think(delta: float) -> void:
	_tick_timers(delta)
	if temperament == null or not _me.fights_by_instinct() or not _me.is_target_valid():
		_strikes = 0
		_danger_time = 0.0
		return
	if not _me.can_break_off():
		return
	_call_timer -= delta
	if _call_timer <= 0.0:
		_call_timer = CALL_INTERVAL
		_call_the_team_back()
	var why: Reason = _why_leave(delta)
	if why != Reason.NONE:
		break_off(why)


## Leave the fight now, for `why` (nothing happens outside Approach and
## Fight: the chart has no way to Withdraw from there).
func break_off(why: Reason) -> void:
	reason = why
	_away = 0.0
	_replan = 0.0
	_cornered = 0.0
	_strikes = 0
	_me.state_chart.send_event(CombatEvents.BREAK_OFF)
	if not _me.is_withdrawing():
		reason = Reason.NONE
		return
	breaks[why] = int(breaks.get(why, 0)) + 1
	_me.show_mood(_mood_of(why))


## One AI tick of the chart's Withdraw state.
func step_withdraw(delta: float) -> void:
	_tick_timers(delta)
	_away += delta
	if _should_return(delta):
		come_back()
		return
	_catch_breath(delta)
	_replan -= delta
	# A flight keeps its goal until it is there: a new look on the way turned
	# the monster back into its hunters.
	if _replan <= 0.0 and (reason != Reason.FLIGHT or _away <= delta or _me.global_position.distance_to(goal) < MIN_WAY):
		_replan = REPLAN_TIME
		var next: Vector2 = _pick_goal()
		if next.is_finite():
			goal = next
		elif _away <= delta:
			come_back()  # its back to the wall: it fights
			return
	var speed: float = _me.move_speed * _speed_mult()
	if _me.global_position.distance_squared_to(goal) > 16.0:
		_me.walk_to(goal, speed, delta)
	elif _me.is_target_valid():
		_me.look_at_target(delta)


func _speed_mult() -> float:
	match reason:
		Reason.DODGE:
			return temperament.dodge_speed_mult
		Reason.FLIGHT:
			return temperament.flight_speed_mult
	return temperament.run_speed_mult


## Back into the fight. Every further break for its wounds comes later than
## the one before: a fight gets tighter, not endless.
func come_back() -> void:
	match reason:
		Reason.HURT:
			_hurt_rest = temperament.break_rest * float(breaks.get(Reason.HURT, 1))
		Reason.PANIC:
			_panic_rest = PANIC_REST
		Reason.FLIGHT:
			_flight_rest = temperament.flight_rest
	reason = Reason.NONE
	_hang = temperament.hang_back_time if temperament else 0.0  # it was in already
	_me.state_chart.send_event(CombatEvents.RETURN_TO_FIGHT)


## The chart left Withdraw by another way (dead, target lost).
func left_withdraw() -> void:
	reason = Reason.NONE


## A new approach from Idle: the fighter may hang back again.
func new_engagement() -> void:
	_hang = 0.0
	_strikes = 0


## The fighter's basic attack (a monster: any cast) went off.
func note_strike() -> void:
	_strikes += 1


func note_damage(amount: float) -> void:
	_since_hit = 0.0
	_shock += amount / maxf(_me.get_max_health(), 1.0)


## Approach: true while the fighter lets the guardian go in first.
func hangs_back(delta: float) -> bool:
	if temperament == null or temperament.hang_back_time <= 0.0 or _hang >= temperament.hang_back_time:
		return false
	if not _me.is_target_valid() or _me.distance_to_target() > temperament.hang_back_distance:
		return false
	var guardian: EntityBase = _guardian()
	if guardian == null or guardian.global_position.distance_to(_me.global_position) > THREAT_PX:
		return false
	var foe := _me.target_entity as Node2D
	if guardian.range_to(foe) <= guardian.fight_enter_range() + 10.0:
		return false  # the guardian is in: follow
	_hang += delta
	return true


## Approach: the fighter waits where it is. Either the next step leads into an
## announced attack (a running swarm, a charge's lane), or the enemy fighter
## darted out of reach and is about to come back: the team holds its line then
## instead of running after it one by one; the guardian still steps up to it.
func holds_the_line() -> bool:
	if temperament == null or not _me.is_target_valid() or not _me.is_worthy_foe(_me.target_entity):
		return false
	if temperament.dodges():
		var ahead: Vector2 = (_me.target_entity as Node2D).global_position - _me.global_position
		if _in_danger(_me.global_position + ahead.limit_length(DODGE_MARGIN), 0.0):
			return true
	var foe := _me.target_entity as EntityBase
	if foe == null or foe.instinct == null or foe.instinct.reason != Reason.DIVE:
		return false
	var guardian: EntityBase = _guardian()
	return guardian != null and guardian.global_position.distance_to(_me.global_position) <= LINE_PX


## Fight: the direction from the enemy to the side this fighter holds, or ZERO
## for its scene's own side.
func station_side() -> Vector2:
	if temperament == null or temperament.station == CombatTemperament.Station.OWN_SIDE or not _me.is_target_valid():
		return Vector2.ZERO
	var foe := _me.target_entity as Node2D
	if temperament.station == CombatTemperament.Station.GUARD:
		var prey := _prey_of(foe)
		return (prey.global_position - foe.global_position).normalized() if prey != null else Vector2.ZERO
	var guardian: EntityBase = _guardian()
	if guardian == null or guardian.is_withdrawing():
		return Vector2.ZERO
	var side: Vector2 = guardian.global_position - foe.global_position
	return side.normalized() if side.length() > 8.0 else Vector2.ZERO


## The guardian hurries to its place, everybody else walks round at leisure.
func station_speed() -> float:
	if temperament != null and temperament.station == CombatTemperament.Station.GUARD and station_side() != Vector2.ZERO:
		return _me.move_speed
	return _me.strafe_speed


## The team falls back (TeamBlackboard.call_regroup): this fighter goes in
## `wait` seconds and stays out for `time`.
func order_regroup(wait: float, time: float) -> void:
	_regroup_in = maxf(wait, 0.0)
	_regroup_time = time


## F3: "Hit and run  out: HURT 2.1 s" or "Hit and run  strikes 2/3".
func debug_line() -> String:
	if temperament == null:
		return ""
	var line: String = temperament.trait_name
	if reason != Reason.NONE:
		line += "  out: %s %.1f s" % [Reason.keys()[reason], _away]
	elif temperament.strikes_per_dive > 0:
		line += "  strikes %d/%d" % [_strikes, temperament.strikes_per_dive]
	return line


# ============================================
# When to leave
# ============================================

func _tick_timers(delta: float) -> void:
	_since_hit += delta
	_hurt_rest = maxf(_hurt_rest - delta, 0.0)
	_panic_rest = maxf(_panic_rest - delta, 0.0)
	_flight_rest = maxf(_flight_rest - delta, 0.0)
	if temperament != null and _shock > 0.0:
		_shock = maxf(_shock - temperament.shock_pct / maxf(temperament.shock_window, 0.1) * delta, 0.0)


## The heroes fall back together when the fight with the monster goes badly
## (TeamBlackboard.call_regroup); any of them may call it.
func _call_the_team_back() -> void:
	if not _me.is_worthy_foe(_me.target_entity) or _me.faction != GameUtils.Faction.HERO:
		return
	var foe := _me.target_entity as EntityBase
	if _share(foe) >= FINISH_HP:
		TeamRegistry.team_of(_me).call_regroup(foe, caution)


func _why_leave(delta: float) -> Reason:
	var t := temperament
	if t.dodges():
		_danger_time = _danger_time + delta if _in_danger(_me.global_position, 0.0) else 0.0
		if _danger_time > t.reaction_time:
			_danger_time = 0.0
			return Reason.DODGE
	if t.flight_time > 0.0 and _flight_rest <= 0.0 and _me.wants_to_flee():
		return Reason.FLIGHT
	if t.strikes_per_dive > 0 and _strikes >= t.strikes_per_dive and _me.is_worthy_foe(_me.target_entity):
		return Reason.DIVE
	if _last_hero_stands():
		return Reason.NONE
	if _regroup_in >= 0.0:
		_regroup_in -= delta
		if _regroup_in < 0.0:
			return Reason.REGROUP
	if _should_run_for_shelter():
		return Reason.PANIC
	if _is_too_hurt():
		return Reason.HURT
	return Reason.NONE


## One hero left: a last stand. Neither side leaves for its wounds any more
## (a lone healer ran in circles for two minutes).
func _last_hero_stands() -> bool:
	if not _me.is_worthy_foe(_me.target_entity):
		return false
	var living: int = 0
	for h: Node2D in EntityRegistry.heroes:
		if is_instance_valid(h) and EntityRegistry.is_entity_alive(h):
			living += 1
	return living <= 1


func _should_run_for_shelter() -> bool:
	if temperament.panic_distance <= 0.0 or _panic_rest > 0.0:
		return false
	var foe := _me.target_entity as EntityBase
	return foe != null and foe.target_entity == _me and _me.range_to(foe) < temperament.panic_distance


func _is_too_hurt() -> bool:
	if _hurt_rest > 0.0:
		return false
	var t := temperament
	var hp: float = _share(_me)
	if t.frenzy_hp_pct > 0.0 and hp <= t.frenzy_hp_pct:
		return false
	if _me.is_worthy_foe(_me.target_entity) and _share(_me.target_entity as EntityBase) < FINISH_HP:
		return false  # it is nearly down: nobody leaves now
	if t.shock_pct > 0.0 and _shock >= t.shock_pct:
		return true
	return t.break_hp_pct > 0.0 and hp < t.break_hp_pct * caution


# ============================================
# When to come back
# ============================================

func _should_return(delta: float) -> bool:
	if temperament == null or not _me.fights_by_instinct():
		return true
	if reason == Reason.DODGE:
		return _away >= DODGE_TIME or not _in_danger(_me.global_position, DODGE_MARGIN * 0.5)
	if reason == Reason.FLIGHT:
		return _away >= temperament.flight_time
	# It cannot shake the enemy off: turn and fight.
	var close: Node2D = _nearest_threat()
	_cornered = _cornered + delta if close != null and _me.range_to(close) < CORNERED_PX else 0.0
	if _cornered >= CORNERED_TIME:
		return true
	match reason:
		Reason.DIVE:
			return _away >= temperament.dive_time and not _in_danger(_me.global_position, DODGE_MARGIN)
		Reason.PANIC:
			return _away >= temperament.panic_time
		Reason.HURT:
			return _away >= temperament.break_time or _share(_me) >= temperament.return_hp_pct
		Reason.REGROUP:
			return _away >= _regroup_time
	return true


func _catch_breath(delta: float) -> void:
	if temperament.breath_pct_per_sec <= 0.0 or _since_hit < temperament.breath_delay:
		return
	if reason == Reason.HURT or reason == Reason.REGROUP:
		_me.heal_self(_me.get_max_health() * temperament.breath_pct_per_sec * delta)


# ============================================
# Where to go
# ============================================

func _pick_goal() -> Vector2:
	match reason:
		Reason.DODGE:
			return _way_out()
		Reason.DIVE:
			return _dive_point()
	return _shelter_point()


## The nearest edge of the attack the fighter stands in.
func _way_out() -> Vector2:
	var m := _me.target_entity as MonsterBase
	var at: Vector2 = _me.global_position
	var out: Vector2 = m.danger_exit(at, DODGE_MARGIN) if m != null else at
	if _me.is_open_ground(out):
		return out
	# A wall on the short way: the other side of the attack's middle line.
	var other: Vector2 = at - (out - at)
	return other if _me.is_open_ground(other) else at


## Out of reach, round the enemy: each dive goes the other way, so the fighter
## comes back in from another side.
func _dive_point() -> Vector2:
	var foe := _nearest_threat()
	if foe == null:
		return _me.global_position
	if _replan == REPLAN_TIME and _away < REPLAN_TIME:
		_dive_side = -_dive_side
	var from: Vector2 = (_me.global_position - foe.global_position).normalized()
	if from == Vector2.ZERO:
		from = Vector2.from_angle(_dive_side)
	for turn: float in [0.9, 0.4, -0.5, -1.1, 0.0]:
		var p: Vector2 = foe.global_position + from.rotated(turn * _dive_side) * (temperament.dive_distance + EntityBase.reach_bonus_of(foe))
		if _me.is_open_ground(p):
			return p
	return _shelter_point()


## The best place nearby to get away to: far from every enemy fighter, behind
## a wall if there is one, near the healer when hurt and behind the guardian
## otherwise, and never past an enemy. Every place is put on the navigation
## mesh first (most of a jungle path's surroundings are walls). INF = there is
## no way out.
func _shelter_point() -> Vector2:
	var at: Vector2 = _me.global_position
	var threats: Array[Node2D] = _threats()
	if threats.is_empty():
		return at
	var world: World2D = _me.get_world_2d()
	var friend: EntityBase = _friend_to_run_to()
	var places := PackedVector2Array()
	if friend != null:
		var off: Vector2 = friend.global_position - threats[0].global_position
		places.append(friend.global_position + off.normalized() * SHELTER_PX)
	var away: float = (at - threats[0].global_position).angle()
	var far: float = FLIGHT_PX if reason == Reason.FLIGHT else PLACE_PX
	for i in PLACES:
		places.append(at + Vector2.from_angle(away + TAU * i / PLACES) * far)
	var ranked: Array = []
	for p: Vector2 in places:
		var ground: Vector2 = GameUtils.snap_to_nav(world, p)
		ranked.append([_rate_place(ground, at, threats, friend), ground])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) > float(b[0]))
	for i in mini(PLACE_CHECKS, ranked.size()):
		var p: Vector2 = ranked[i][1]
		if p.distance_to(at) >= MIN_WAY and _way_is_free(at, p, threats[0].global_position):
			return p
	return Vector2.INF


## The path to `p` arrives, is no long way round and does not lead closer past
## `enemy` than the fighter stands now.
func _way_is_free(at: Vector2, p: Vector2, enemy: Vector2) -> bool:
	var nav_map: RID = GameUtils.usable_nav_map(_me.get_world_2d())
	if not nav_map.is_valid():
		return true
	var way: PackedVector2Array = NavigationServer2D.map_get_path(nav_map, at, p, true)
	if way.is_empty() or way[way.size() - 1].distance_to(p) > 24.0:
		return false
	var keep: float = minf(at.distance_to(enemy) - 4.0, 80.0)
	var length: float = 0.0
	for k in range(way.size() - 1):
		length += way[k].distance_to(way[k + 1])
		if Geometry2D.get_closest_point_to_segment(enemy, way[k], way[k + 1]).distance_to(enemy) < keep:
			return false
	return length <= at.distance_to(p) * 2.0 + 60.0


func _rate_place(p: Vector2, at: Vector2, threats: Array[Node2D], friend: EntityBase) -> float:
	var score: float = -0.2 * p.distance_to(at)
	var closest: float = INF
	for foe: Node2D in threats:
		var f: Vector2 = foe.global_position
		closest = minf(closest, p.distance_to(f))
		if Geometry2D.get_closest_point_to_segment(f, at, p).distance_to(f) < minf(90.0, at.distance_to(f) - 1.0):
			score -= 300.0  # the way there leads past an enemy
	score += minf(closest, 420.0)
	if friend != null:
		score -= 0.5 * p.distance_to(friend.global_position)
	if _is_hidden(p, threats[0].global_position):
		score += 120.0
	return score


## A wall stands between `p` and the enemy (the exploration's walk mask; never
## without one).
func _is_hidden(p: Vector2, from: Vector2) -> bool:
	var ground := EntityRegistry.singleton(&"HeroExplorationController") as HeroExplorationController
	return ground != null and ground.is_wall_between(from, p)


# ============================================
# Who is around
# ============================================

func _in_danger(at: Vector2, margin: float) -> bool:
	var m := _me.target_entity as MonsterBase
	return m != null and _me.is_target_valid() and m.is_in_danger(at, margin)


## Enemy fighters that count, the nearest first.
func _threats() -> Array[Node2D]:
	# The heroes, not Ted's fox: nobody is cornered by a pet.
	var list: Array[Node2D] = EntityRegistry.heroes if _me.faction == GameUtils.Faction.MONSTER else EntityRegistry.enemies
	var out: Array[Node2D] = []
	var at: Vector2 = _me.global_position
	for e: Node2D in list:
		if is_instance_valid(e) and EntityRegistry.is_entity_alive(e) \
				and e.global_position.distance_squared_to(at) <= THREAT_PX * THREAT_PX \
				and GameUtils.can_entity_target(_me, e):
			out.append(e)
	out.sort_custom(func(a: Node2D, b: Node2D) -> bool:
		return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	return out


func _nearest_threat() -> Node2D:
	var all: Array[Node2D] = _threats()
	return all[0] if not all.is_empty() else null


## Hurt: the healer. Otherwise the guardian, unless it is leaving itself.
func _friend_to_run_to() -> EntityBase:
	var team := TeamRegistry.team_of(_me)
	if team == null or _me.faction != GameUtils.Faction.HERO:
		return null
	if reason == Reason.HURT:
		var healer: EntityBase = team.find_healer(_me)
		if healer != null and healer.global_position.distance_to(_me.global_position) <= THREAT_PX:
			return healer
	var guardian: EntityBase = _guardian()
	return guardian if guardian != null and not guardian.is_withdrawing() else null


## The living ally whose temperament guards the others (Irelia), never me.
func _guardian() -> EntityBase:
	var team := TeamRegistry.team_of(_me)
	return team.find_guardian(_me) if team != null else null


## The ally `foe` goes for, when it is not me.
func _prey_of(foe: Node2D) -> Node2D:
	var f := foe as EntityBase
	if f == null or not f.is_target_valid() or f.target_entity == _me:
		return null
	var prey := f.target_entity as Node2D
	return prey if prey != null and prey.is_in_group("Hero") else null


static func _share(e: EntityBase) -> float:
	if e == null:
		return 1.0
	return e.get_health() / maxf(e.get_max_health(), 1.0)


static func _mood_of(why: Reason) -> StringName:
	match why:
		Reason.DODGE:
			return &"alert"
		Reason.PANIC:
			return &"scared"
		Reason.HURT, Reason.FLIGHT:
			return &"hurt"
		Reason.REGROUP:
			return &"regroup"
	return &""
