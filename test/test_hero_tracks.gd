extends TestCase

## Tracks (README "Hero Exploration AI"): a hunt has to end in a fight. Early
## the group explores; from tracks_from on the match clock it follows the
## monster's tracks, at first off by up to tracks_error, exactly from
## tracks_sure_at; one reading holds for tracks_renew.

const CTRL := "res://Scenes/NPCs/Hero/HeroExplorationController.tscn"
const VLAD := "res://Scenes/NPCs/Hero/Heros/DMG/Vlad/Vlad.tscn"
const GROUNT := "res://Scenes/NPCs/Monster/Grount/Grount.tscn"
const DEN := Vector2(1500, 1000)


func after_each() -> void:
	GameManager.abort_match()
	GameManager.match_ended_flag = true  # the runner's guard: deaths never end a match


func test_the_group_follows_the_monsters_tracks_as_the_match_goes_on() -> void:
	var region := await bake_nav_rect(Rect2(0, 0, 3000, 2000))
	var vlad := await spawn_frozen(VLAD, Vector2(200, 1000))
	var grount := await spawn_frozen(GROUNT, DEN)
	grount.global_position = DEN
	var ctrl := (load(CTRL) as PackedScene).instantiate() as HeroExplorationController
	add_child(ctrl)
	await wait_frames(2)
	ctrl.set_process(false)
	assert_eq([ctrl.tracks_from, ctrl.tracks_sure_at, ctrl.tracks_error, ctrl.tracks_renew], [75.0, 160.0, 800.0, 9.0])

	assert_false(ctrl._fresh_tracks().is_finite(), "no match, no tracks")
	GameManager.start_new_match()
	GameManager._match_time = ctrl.tracks_from - 1.0
	assert_false(ctrl._fresh_tracks().is_finite(), "early in the match the group explores")

	# The first tracks are vague, never further off than tracks_error.
	var furthest := 0.0
	for i in 40:
		GameManager._match_time = ctrl.tracks_from + 0.1 + i * (ctrl.tracks_renew + 0.01) * 0.0001
		ctrl._track_until = 0.0
		var lead := ctrl._fresh_tracks()
		assert_true(lead.is_finite(), "tracks from tracks_from on")
		furthest = maxf(furthest, lead.distance_to(DEN))
	assert_true(furthest > 150.0 and furthest <= ctrl.tracks_error + 1.0, "vague at first (up to %.0f px off)" % furthest)

	# One reading holds for tracks_renew, wherever the monster walks meanwhile.
	ctrl._track_until = 0.0
	ctrl._fresh_tracks()
	var error := ctrl._track_error
	GameManager._match_time += ctrl.tracks_renew - 0.5
	ctrl._fresh_tracks()
	assert_eq(ctrl._track_error, error, "the reading is kept")
	GameManager._match_time += 1.0
	ctrl._fresh_tracks()
	assert_true(ctrl._track_error != error, "and renewed after tracks_renew")

	GameManager._match_time = ctrl.tracks_sure_at
	ctrl._track_until = 0.0
	assert_true(ctrl._fresh_tracks().distance_to(DEN) < 1.0, "from tracks_sure_at they lead straight to it")

	ctrl.tracks_from = 0.0
	assert_false(ctrl._fresh_tracks().is_finite(), "0 switches the rule off")
	for n in [ctrl, vlad, grount, region]:
		n.queue_free()
	await wait_physics_frames(6)
