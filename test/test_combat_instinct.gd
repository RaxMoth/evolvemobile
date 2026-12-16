extends TestCase

## README "Fight Identity": every fighter has a temperament, leaves a fight for
## its own reasons (the chart's Withdraw state) and comes back.

const VLAD := "res://Scenes/NPCs/Hero/Heros/DMG/Vlad/Vlad.tscn"
const RIVER := "res://Scenes/NPCs/Hero/Heros/Healer/River/River.tscn"
const TED := "res://Scenes/NPCs/Hero/Heros/Support/Ted/Ted.tscn"
const IRELIA := "res://Scenes/NPCs/Hero/Heros/Support/Irelia/Irelia.tscn"
const HOG := "res://Scenes/NPCs/Mob/Mobs/Hog/Hog.tscn"
const GROUNT := "res://Scenes/NPCs/Monster/Grount/Grount.tscn"
const NYXA := "res://Scenes/NPCs/Monster/Nyxa/Nyxa.tscn"
const GORRAK := "res://Scenes/NPCs/Monster/Gorrak/Gorrak.tscn"
const FIGHT_STATS := "res://tools/fight_stats.gd"
const STEP := 0.1

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	await wait_physics_frames(6)
	super.after_each()


## A frozen fighter (the tests step its AI) with its auto-casts off. It wakes
## up far from everybody else, so nobody has met it before the test begins.
func _spawn(path: String, pos: Vector2) -> EntityBase:
	var e := (await spawn_frozen(path, Vector2(20000.0 + 5000.0 * _nodes.size(), 20000.0))) as EntityBase
	e.global_position = pos
	if e is HeroBase:
		(e as HeroBase).auto_use_ultimate = false
		(e as HeroBase).auto_use_active = false
	_nodes.append(e)
	return e


## `who` fights `foe`: the chart is in Fight and the pair is set.
func _engage(who: EntityBase, foe: EntityBase) -> void:
	who.set_target(foe)
	who.state_chart.send_event(CombatEvents.ENEMY_ENTERED)
	who.state_chart.send_event(CombatEvents.ENEMY_FIGHT)


func _ground() -> void:
	_nodes.append(await bake_nav_rect(Rect2(-900, -900, 1800, 1800)))


func _set_hp(e: EntityBase, share: float) -> void:
	if e is HeroBase:
		(e as HeroBase).stats.take_damage(e.get_health() - e.get_max_health() * share)
	else:
		(e as MonsterBase).current_health = e.get_max_health() * share


# ------------------------------------------------------------------ data

func test_every_hero_and_monster_has_its_own_temperament() -> void:
	var traits: Array[String] = []
	for path: String in [VLAD, RIVER, TED, IRELIA, GROUNT, NYXA, GORRAK]:
		var e := await _spawn(path, Vector2(_nodes.size() * 4000.0, 0))
		assert_true(e.instinct != null and e.instinct.temperament != null, "%s has one" % e.name)
		assert_false(e.instinct.temperament.trait_name.is_empty(), "%s: named for the F3 overlay" % e.name)
		assert_false(traits.has(e.instinct.temperament.trait_name), "%s: nobody else's" % e.name)
		traits.append(e.instinct.temperament.trait_name)
	var hog := await _spawn(HOG, Vector2(0, 4000))
	assert_true(hog.instinct == null, "mobs have no instinct")


# ------------------------------------------------------------------ the state

func test_a_fighter_leaves_through_the_chart_and_comes_back_into_approach() -> void:
	await _ground()
	var ted := await _spawn(TED, Vector2(60, 0))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	assert_false(ted.is_withdrawing())
	ted.instinct.break_off(CombatInstinct.Reason.HURT)
	assert_false(ted.is_withdrawing(), "no way to Withdraw from Idle")
	assert_eq(ted.instinct.reason, CombatInstinct.Reason.NONE)
	_engage(ted, g)
	assert_eq(active_state_of(ted), "Fight")
	ted.instinct.break_off(CombatInstinct.Reason.HURT)
	assert_eq(active_state_of(ted), "Withdraw")
	ted.state_chart.send_event(CombatEvents.ENEMY_ENTERED)
	assert_eq(active_state_of(ted), "Withdraw", "an enemy that comes near does not pull it back in")
	ted.instinct.come_back()
	assert_eq(active_state_of(ted), "Approach")
	assert_true(ted.target_entity == g, "still after the same enemy")


func test_a_target_that_dies_meanwhile_ends_the_withdrawal() -> void:
	var ted := await _spawn(TED, Vector2(60, 0))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	_engage(ted, g)
	ted.instinct.break_off(CombatInstinct.Reason.HURT)
	EventBus.deal_damage(null, g, 99999.0)
	ted._on_withdraw_state_processing(STEP)
	assert_eq(active_state_of(ted), "Idle")
	assert_eq(ted.instinct.reason, CombatInstinct.Reason.NONE)


# ------------------------------------------------------------------ characters

func test_vlad_dives_out_after_his_strikes_and_returns_from_another_side() -> void:
	await _ground()
	var vlad := await _spawn(VLAD, Vector2(60, 0))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	evolve_to(g, 3)
	_engage(vlad, g)
	var t: CombatTemperament = vlad.instinct.temperament
	for i in t.strikes_per_dive - 1:
		vlad.instinct.note_strike()
	vlad.instinct.think(STEP)
	assert_eq(active_state_of(vlad), "Fight", "one strike to go")
	vlad.instinct.note_strike()
	vlad.instinct.think(STEP)
	assert_eq(active_state_of(vlad), "Withdraw")
	assert_eq(vlad.instinct.reason, CombatInstinct.Reason.DIVE)
	vlad._on_withdraw_state_processing(STEP)
	var away: Vector2 = vlad.instinct.goal - g.global_position
	assert_true(away.length() > vlad.attack_range + 60.0, "out of reach (%.0f px)" % away.length())
	assert_true(absf(away.angle()) > 0.3, "not straight back the way he came")
	for i in ceili(t.dive_time / STEP):
		vlad._on_withdraw_state_processing(STEP)
	assert_eq(active_state_of(vlad), "Approach", "and in again")


func test_mobs_are_fought_without_hit_and_run() -> void:
	var vlad := await _spawn(VLAD, Vector2(50, 0))
	var hog := await _spawn(HOG, Vector2.ZERO)
	_engage(vlad, hog)
	for i in 9:
		vlad.instinct.note_strike()
	vlad.instinct.think(STEP)
	assert_eq(active_state_of(vlad), "Fight")


func test_river_runs_behind_irelia_when_the_monster_comes_for_her() -> void:
	await _ground()
	var river := await _spawn(RIVER, Vector2(130, 0))
	var irelia := await _spawn(IRELIA, Vector2(150, 160))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	evolve_to(g, 3)
	_engage(river, g)
	g.set_target(irelia)
	river.instinct.think(STEP)
	assert_false(river.is_withdrawing(), "he is after Irelia: she stays")
	g.set_target(river)
	river.instinct.think(STEP)
	assert_eq(river.instinct.reason, CombatInstinct.Reason.PANIC)
	river._on_withdraw_state_processing(STEP)
	var goal: Vector2 = river.instinct.goal
	assert_true(goal.distance_to(g.global_position) > river.global_position.distance_to(g.global_position) + 60.0, "away from him")


func test_the_guardian_stands_between_the_monster_and_its_prey() -> void:
	var irelia := await _spawn(IRELIA, Vector2(-80, 0))
	var vlad := await _spawn(VLAD, Vector2(0, 90))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	_engage(irelia, g)
	g.set_target(vlad)
	assert_near(irelia.instinct.station_side().angle(), PI / 2.0, 0.01, "on Vlad's side of him")
	assert_near(irelia.instinct.station_speed(), irelia.move_speed, 0.01, "and she hurries")
	g.set_target(irelia)
	assert_eq(irelia.instinct.station_side(), Vector2.ZERO, "her own side when he is after her")


func test_the_hurt_leave_and_run_to_the_healer() -> void:
	await _ground()
	var ted := await _spawn(TED, Vector2(60, 0))
	var river := await _spawn(RIVER, Vector2(250, 0))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	evolve_to(g, 3)
	_engage(ted, g)
	ted.instinct.think(STEP)
	assert_eq(active_state_of(ted), "Fight", "healthy: he stays")
	_set_hp(ted, 0.3)
	ted.instinct.think(STEP)
	assert_eq(ted.instinct.reason, CombatInstinct.Reason.HURT)
	ted._on_withdraw_state_processing(STEP)
	assert_true(ted.instinct.goal.distance_to(river.global_position) < 200.0, "to River (%s)" % str(ted.instinct.goal))
	_set_hp(ted, 0.3)
	ted.instinct._since_hit = 10.0
	var hp: float = ted.get_health()
	ted._on_withdraw_state_processing(1.0)
	assert_near(ted.get_health() - hp, ted.get_max_health() * ted.instinct.temperament.breath_pct_per_sec, 0.05, "he catches his breath")
	ted.instinct.come_back()
	ted.instinct.think(STEP)
	assert_false(ted.is_withdrawing(), "not again at once")


func test_nobody_leaves_when_the_monster_is_nearly_down() -> void:
	var ted := await _spawn(TED, Vector2(60, 0))
	await _spawn(RIVER, Vector2(250, 0))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	_engage(ted, g)
	_set_hp(ted, 0.3)
	_set_hp(g, 0.05)
	ted.instinct.think(STEP)
	assert_false(ted.is_withdrawing())


func test_the_last_hero_makes_a_stand() -> void:
	var ted := await _spawn(TED, Vector2(60, 0))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	evolve_to(g, 3)
	_engage(ted, g)
	_set_hp(ted, 0.3)
	ted.instinct.think(STEP)
	assert_false(ted.is_withdrawing())


# ------------------------------------------------------------------ dodging

func test_a_fast_fighter_steps_out_of_an_announced_charge_and_irelia_does_not() -> void:
	await _ground()
	var vlad := await _spawn(VLAD, Vector2(200, 10))
	var irelia := await _spawn(IRELIA, Vector2(200, -10))
	var g := (await _spawn(GROUNT, Vector2.ZERO)) as MonsterBase
	evolve_to(g, 3)
	_engage(vlad, g)
	_engage(irelia, g)
	var dash := g.ability_2 as BullRamDash
	assert_false(g.is_in_danger(vlad.global_position, 0.0), "nothing announced yet")
	assert_true(g._cast("ability_2", dash, vlad))
	assert_true(dash.is_channeling() and not dash.is_dashing, "the warning first")
	assert_true(g.is_in_danger(vlad.global_position, 0.0), "he stands in the lane")
	assert_false(g.is_in_danger(Vector2(100, 200), 0.0), "beside it is safe")
	for i in 3:
		vlad.instinct.think(STEP)
		irelia.instinct.think(STEP)
	assert_eq(vlad.instinct.reason, CombatInstinct.Reason.DODGE)
	assert_false(irelia.is_withdrawing(), "the guardian takes it")
	vlad._on_withdraw_state_processing(STEP)
	assert_false(g.is_in_danger(vlad.instinct.goal, 0.0), "his way out leads out of the lane")


func test_a_stun_breaks_the_charge_in_its_warning() -> void:
	var vlad := await _spawn(VLAD, Vector2(200, 0))
	var g := (await _spawn(GROUNT, Vector2.ZERO)) as MonsterBase
	evolve_to(g, 2)
	var dash := g.ability_2 as BullRamDash
	assert_true(g._cast("ability_2", dash, vlad))
	g.apply_stun(2.0)
	await wait_seconds(dash.windup + 0.3)
	assert_false(dash.is_channeling(), "called off")
	assert_near(g.global_position.x, 0.0, 1.0, "he stays where he was")


# ------------------------------------------------------------------ the monster

func test_a_farming_monster_bolts_from_the_heroes_and_a_taunt_holds_it() -> void:
	await _ground()
	var vlad := await _spawn(VLAD, Vector2(50, 0))
	var g := (await _spawn(GROUNT, Vector2.ZERO)) as MonsterBase
	g._update_strategy()
	assert_eq(g.strategy, MonsterBase.Strategy.FARM)
	_engage(g, vlad)
	assert_true(g.wants_to_flee())
	var taunt := Node2D.new()
	taunt.name = "TauntEffect"
	taunt.set_meta(&"taunter", vlad)
	g.add_child(taunt)
	g.instinct.think(STEP)
	assert_false(g.is_withdrawing(), "taunted: he fights")
	g.remove_child(taunt)
	taunt.free()
	g.instinct.think(STEP)
	assert_eq(g.instinct.reason, CombatInstinct.Reason.FLIGHT)
	g._on_withdraw_state_processing(STEP)
	assert_true(g.instinct.goal.distance_to(vlad.global_position) > 300.0, "a real run")


func test_the_hunting_monster_lets_a_runner_go_and_nyxa_picks_the_lone_one() -> void:
	var g := (await _spawn(GROUNT, Vector2.ZERO)) as MonsterBase
	evolve_to(g, 3)
	g._update_strategy()
	var vlad := await _spawn(VLAD, Vector2(300, 0))
	_engage(vlad, g)
	var before: float = g._prey_score(vlad)
	vlad.instinct.break_off(CombatInstinct.Reason.HURT)
	assert_true(vlad.is_withdrawing())
	assert_near(g._prey_score(vlad), before - g.instinct.temperament.let_go, 0.01)
	var n := (await _spawn(NYXA, Vector2(0, 2000))) as MonsterBase
	var lone := await _spawn(TED, Vector2(300, 2000))
	var one := await _spawn(IRELIA, Vector2(-300, 2000))
	await _spawn(RIVER, Vector2(-320, 2060))
	assert_true(n._prey_score(lone) > n._prey_score(one), "the one who stands alone")


# ------------------------------------------------------------------ the team

func test_the_team_falls_back_together_and_the_guardian_leaves_last() -> void:
	var irelia := await _spawn(IRELIA, Vector2(60, 0))
	var vlad := await _spawn(VLAD, Vector2(-60, 0))
	var ted := await _spawn(TED, Vector2(0, 60))
	var g := await _spawn(GROUNT, Vector2.ZERO)
	evolve_to(g, 3)
	var team := TeamRegistry.team_of(ted)
	team._regroup_rest = 0.0
	assert_false(team.call_regroup(g, 1.0), "everybody is fine")
	for h: EntityBase in [irelia, vlad, ted]:
		_engage(h, g)
		_set_hp(h, TeamBlackboard.REGROUP_HP - 0.02)
	assert_true(team.call_regroup(g, 1.0))
	assert_false(team.call_regroup(g, 1.0), "once, then a rest")
	ted.instinct.think(STEP)
	assert_eq(ted.instinct.reason, CombatInstinct.Reason.REGROUP)
	assert_true(irelia.instinct._regroup_in > 1.0, "Irelia covers them first")
	team._regroup_rest = 0.0


# ------------------------------------------------------------------ the bubble

func test_the_mood_shows_over_the_head() -> void:
	var ted := await _spawn(TED, Vector2(60, 0))
	var bubble := ted.get_node("Hud/Mood") as MoodBubble
	assert_false(bubble.visible)
	ted.show_mood(&"hurt")
	assert_true(bubble.visible)
	assert_eq(bubble.mood, &"hurt")
	await wait_seconds(bubble.hold_time + 0.1)
	assert_false(bubble.visible)
	ted.show_mood(&"")
	assert_false(bubble.visible, "a dive has no bubble")


# ------------------------------------------------------------------ the measure

func test_fight_stats_count_clashes_returns_and_comebacks() -> void:
	var script := load(FIGHT_STATS) as GDScript
	var hits: Array[float] = [1.0, 2.0, 3.0, 9.0, 10.0, 20.0]
	assert_eq(int(script.call("clashes", hits)), 3)
	var stats: RefCounted = script.new()
	stats.call("hit", 0.0)
	var track: Array = [[50.0, 1.0], [300.0, 0.3], [60.0, 0.6], [60.0, 0.6]]
	for step: Array in track:
		stats.call("sample", "Vlad", Vector2(float(step[0]), 0), float(step[0]), float(step[1]), 1.0)
	stats.call("sides", 0.9, 0.5)
	stats.call("sides", 0.4, 0.5)
	var result: Dictionary = stats.call("result", 4.0)
	var vlad: Dictionary = (result["fighters"] as Dictionary)["Vlad"]
	assert_eq(int(vlad["returns"]), 1, "out past 210 px and back within 130")
	assert_eq(int(vlad["comebacks"]), 1)
	assert_near(float(vlad["still"]), 1.0 / 3.0, 0.001, "one of three steps on the spot")
	assert_eq(int(result["lead_changes"]), 1)
