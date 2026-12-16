extends TestCase

## The display's safe area (review components-3, README "Safe area"): SafeArea
## maps DisplayServer.get_display_safe_area() into the viewport, MenuRoot, the
## MatchHud's Root and the result screen fit themselves inside it, and what lies
## behind them (backgrounds, scrims, sheets: SafeBleed) still reaches the edges
## of the screen. Round buttons take a near miss (RoundButton). No device or simulator is
## at hand, so the display is faked: the pure mapping gets a phone's numbers,
## and SafeArea.simulated feeds the screens an inset.

const MENU_ROOT := preload("res://Scenes/UI/Screens/MenuRoot.tscn")
const HUD := preload("res://Scenes/UI/Hud/MatchHud.tscn")
const RESULT := preload("res://Scenes/UI/Screens/MatchResultScreen.tscn")
const SETTINGS := preload("res://Scenes/UI/Settings/SettingsScreen.tscn")
## A 1179x2556 px phone with its camera island and home indicator: the safe
## area starts 177 px down and ends 102 px above the bottom edge.
const PHONE := Vector2i(1179, 2556)
const PHONE_SAFE := Rect2i(0, 177, 1179, 2556 - 177 - 102)
## The insets the screens get here (viewport px).
const FAKE := Vector2(100.0, 60.0)

var _world_before: PackedScene = null


func before_each() -> void:
	SafeArea.simulated = Vector2(-1.0, -1.0)
	# MenuRoot starts the background World load unless the session holds the
	# scene: a stand-in keeps this suite from loading the whole match.
	_world_before = GameManager.world_scene
	if GameManager.world_scene == null:
		GameManager.world_scene = PackedScene.new()
	if is_isolated():
		TutorialOverlay.mark_seen()


func after_each() -> void:
	SafeArea.simulated = Vector2(-1.0, -1.0)
	GameManager.world_scene = _world_before


func test_the_display_safe_area_maps_into_the_viewport() -> void:
	# The 720 px wide viewport of that phone is 720 * 2556 / 1179 tall.
	var view := Vector2(720.0, 720.0 * PHONE.y / PHONE.x)
	var inset := SafeArea.from_display(PHONE_SAFE, Rect2i(Vector2i.ZERO, PHONE), view)
	var k := view.y / PHONE.y
	assert_near(inset.x, 177.0 * k, 0.01, "the top inset in viewport px (%.1f)" % inset.x)
	assert_near(inset.y, 102.0 * k, 0.01, "the bottom inset in viewport px (%.1f)" % inset.y)
	assert_eq(SafeArea.from_display(Rect2i(Vector2i.ZERO, PHONE), Rect2i(Vector2i.ZERO, PHONE), view), Vector2.ZERO,
			"a display without cut-outs: no inset")
	assert_eq(SafeArea.from_display(PHONE_SAFE, Rect2i(), view), Vector2.ZERO, "no window: no inset")
	assert_eq(SafeArea.from_display(Rect2i(0, -20, 1179, 2600), Rect2i(Vector2i.ZERO, PHONE), view), Vector2.ZERO,
			"a safe rect beyond the window is no inset")


func test_off_a_phone_there_is_no_inset() -> void:
	if OS.has_feature("mobile"):
		skip("runs on desktop or headless")
		return
	assert_eq(SafeArea.insets(get_viewport()), Vector2.ZERO, "desktop: the screen's safe area says nothing about the window")
	SafeArea.simulated = FAKE
	assert_eq(SafeArea.insets(get_viewport()), FAKE, "a simulated inset wins")


func test_the_menus_fit_inside_the_safe_area() -> void:
	var height := get_viewport().get_visible_rect().size.y
	SafeArea.simulated = FAKE
	var root := MENU_ROOT.instantiate() as MenuRoot
	add_child(root)
	await wait_frames(2)
	assert_near(root.get_global_rect().position.y, FAKE.x, 0.5, "the menu starts under the top inset")
	assert_near(root.get_global_rect().end.y, height - FAKE.y, 0.5, "and ends above the bottom inset")
	var lobby := root.lobby
	var top_bar := lobby.get_node("%TopBar") as Control
	var nav := lobby.get_node("%NavBar") as Control
	assert_true(top_bar.get_global_rect().position.y >= FAKE.x - 0.5, "the top bar is clear of the notch (%.0f)" % top_bar.get_global_rect().position.y)
	assert_true(nav.get_global_rect().end.y <= height - FAKE.y + 0.5, "the nav bar is clear of the home indicator (%.0f)" % nav.get_global_rect().end.y)
	root.queue_free()
	await wait_frames(1)
	SafeArea.simulated = Vector2(-1.0, -1.0)
	var plain := MENU_ROOT.instantiate() as MenuRoot
	add_child(plain)
	await wait_frames(2)
	assert_eq(plain.get_global_rect(), Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size), "no inset: edge to edge as before")
	plain.queue_free()
	await wait_frames(1)
	AudioManager.stop_music()


func test_the_match_hud_fits_inside_the_safe_area() -> void:
	var height := get_viewport().get_visible_rect().size.y
	SafeArea.simulated = FAKE
	var hud := HUD.instantiate() as MatchHud
	add_child(hud)
	await wait_frames(3)
	var pause := hud.get_node(^"%Pause") as Control
	var cards := hud.get_node(^"%HeroCards") as Control
	var panel := hud.get_node(^"%MonsterPanel") as Control
	assert_true(pause.get_global_rect().position.y >= FAKE.x, "the top bar's buttons are clear of the notch (%.0f)" % pause.get_global_rect().position.y)
	assert_true(cards.get_global_rect().end.y <= height - FAKE.y + 0.5, "the hero cards are clear of the home indicator (%.0f)" % cards.get_global_rect().end.y)
	assert_true(panel.get_global_rect().end.y <= height - FAKE.y + 0.5, "so is the monster panel")
	SafeArea.simulated = Vector2(-1.0, -1.0)
	hud._fit_safe_area()
	await wait_frames(1)
	assert_true(pause.get_global_rect().position.y < FAKE.x, "a new inset applies (a resize asks again)")
	hud.queue_free()
	await wait_frames(1)


func test_the_result_screen_fits_inside_the_safe_area() -> void:
	var height := get_viewport().get_visible_rect().size.y
	SafeArea.simulated = FAKE
	var screen := RESULT.instantiate() as MatchResultScreen
	screen.changes_scene = false
	add_child(screen)
	await wait_frames(2)
	var ribbon := screen.get_node(^"%Ribbon") as Control
	var again := screen.get_node(^"%PlayAgain") as Control
	assert_true(ribbon.get_global_rect().position.y >= FAKE.x, "the ribbon is clear of the notch (%.0f)" % ribbon.get_global_rect().position.y)
	assert_true(again.get_global_rect().end.y <= height - FAKE.y + 0.5, "the buttons are clear of the home indicator (%.0f)" % again.get_global_rect().end.y)
	_assert_edge_to_edge(screen.get_node(^"%Scrim") as Control, "the result's scrim")
	screen.queue_free()
	await wait_frames(1)


func test_backgrounds_and_scrims_reach_the_screens_edges() -> void:
	var height := get_viewport().get_visible_rect().size.y
	SafeArea.simulated = FAKE
	var root := MENU_ROOT.instantiate() as MenuRoot
	add_child(root)
	await wait_frames(2)
	for screen: Control in [root.lobby, root.hero_roster, root.monster_roster, root.detail, root.growth, root.codex]:
		var ground := screen.get_node(^"Background") as Control
		assert_near(ground.get_global_rect().position.y, 0.0, 0.5, "%s: the ground runs on behind the notch" % screen.name)
		assert_near(ground.get_global_rect().end.y, height - FAKE.y, 0.5, "%s: below, the nav bar's ground goes on" % screen.name)
	_assert_edge_to_edge(root.pre_round.get_node(^"Background") as Control, "the pre-round's ground")
	_assert_edge_to_edge(root.pre_round.get_node(^"%Scrim") as Control, "the quarry sheet's scrim")
	_assert_edge_to_edge(root.unlock_sheet.get_node(^"%Scrim") as Control, "the unlock sheet's scrim")
	root.queue_free()
	await wait_frames(1)
	AudioManager.stop_music()
	var hud := HUD.instantiate() as MatchHud
	add_child(hud)
	await wait_frames(3)
	_assert_edge_to_edge(hud.pause_menu().get_node(^"%Scrim") as Control, "the pause menu's scrim")
	hud.queue_free()
	await wait_frames(1)


func test_a_sheet_reaches_the_edge_and_keeps_its_buttons_above_it() -> void:
	var height := get_viewport().get_visible_rect().size.y
	var plain := await _open_settings(Vector2.ZERO)
	var close_plain := (plain.get_node(^"%Close") as Control).get_global_rect()
	var sheet_plain := (plain.get_node(^"Slide/Sheet") as Control).get_global_rect()
	assert_near(sheet_plain.end.y, height, 0.5, "no inset: the sheet ends at the edge as before")
	assert_false((plain.get_node(^"Slide/Sheet/VBox/SafeSpacer") as Control).visible, "and has no spacer")
	plain.free()
	var inset := await _open_settings(FAKE)
	var close := (inset.get_node(^"%Close") as Control).get_global_rect()
	var sheet := (inset.get_node(^"Slide/Sheet") as Control).get_global_rect()
	assert_near(sheet.end.y, height, 0.5, "the sheet's ground runs on to the edge")
	assert_near(close.end.y, close_plain.end.y - FAKE.y, 1.0, "its buttons move up by the home indicator")
	assert_near(sheet.position.y, sheet_plain.position.y - FAKE.y, 1.0, "with everything above them")
	inset.free()


func test_round_buttons_take_a_near_miss() -> void:
	var hud := HUD.instantiate() as MatchHud
	add_child(hud)
	await wait_frames(3)
	var pause := hud.get_node(^"%Pause") as RoundButton
	var speed := hud.get_node(^"%Speed") as RoundButton
	# 44 pt on a 390 pt wide iPhone, whose canvas is 720 px wide.
	assert_true(pause.size.y + pause.slop.y * 2.0 >= 44.0 * 720.0 / 390.0, "a thumb's height")
	assert_true(pause._has_point(Vector2(30.0, -10.0)), "a press just above counts")
	assert_false(pause._has_point(Vector2(30.0, -20.0)), "one further off does not")
	var gap := speed.position.x - (pause.position.x + pause.size.x)
	assert_true(pause.slop.x + speed.slop.x <= gap, "neighbours never share a press (gap %.0f)" % gap)
	hud.queue_free()
	await wait_frames(1)


## The settings sheet in a frame that keeps inside `inset`, as the menu and the
## HUD hold it, slid in.
func _open_settings(inset: Vector2) -> Control:
	SafeArea.simulated = inset
	var frame := Control.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(frame)
	SafeArea.fit(frame)
	var sheet := SETTINGS.instantiate() as SettingsScreen
	frame.add_child(sheet)
	sheet.tree_exited.connect(frame.queue_free)
	await wait_seconds(SettingsScreen.SLIDE_TIME + 0.1)
	return sheet


func _assert_edge_to_edge(control: Control, what: String) -> void:
	var height := get_viewport().get_visible_rect().size.y
	assert_near(control.get_global_rect().position.y, 0.0, 0.5, "%s starts at the top edge" % what)
	assert_near(control.get_global_rect().end.y, height, 0.5, "%s ends at the bottom edge" % what)
