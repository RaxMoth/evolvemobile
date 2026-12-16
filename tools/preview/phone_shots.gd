extends Node
## Photographs every screen and a running match at a phone's size, with that
## phone's notch and home indicator (SafeArea.simulated), the way the iPhone
## build lays them out. Not shipped (tools/). It drives the real MenuRoot and
## World, so it buys, unlocks and starts matches: run it only on a copy of the
## project whose user dir is a test one (it refuses any other, as the tests do):
##   godot --path <copy> --audio-driver Dummy res://tools/preview/PhoneShots.tscn --
##         out=<dir> size=1179x2556 safe=177,102
## size = the phone's screen in pixels, safe = its top and bottom inset in the
## same pixels: iPhone 16 1179x2556 / 177,102, Pro Max 1320x2868 / 186,102,
## iPhone XS 1125x2436 / 132,102, iPhone SE 750x1334 / 0,0. Halve them all for a
## window that has to fit a small desk screen. only=<name,...> keeps the shots
## whose name contains one of them.

const MENU := "res://Scenes/UI/Screens/MenuRoot.tscn"
## Seconds a screen gets to settle (slides, pops, staggered cards).
const SETTLE := 0.9
## Seconds of the match before its shots (the first-fight tips open at 1.5 s).
const MATCH_WARMUP := 4.0

var _out := "user://"
var _only: PackedStringArray = []
var _size := Vector2i(1179, 2556)
var _safe := Vector2(177.0, 102.0)


func _ready() -> void:
	if not OS.get_user_data_dir().contains("evolvemobile_tests"):
		push_error("PhoneShots: run it on a copy with a test user dir (it writes the save)")
		get_tree().quit(1)
		return
	_read_args()
	var window := get_window()
	window.borderless = true
	window.size = _size
	await get_tree().process_frame
	await get_tree().process_frame
	var view := get_viewport().get_visible_rect().size
	SafeArea.simulated = _safe * (view.y / float(_size.y))
	print("PHONE window %s, viewport %s, insets %s" % [window.size, view, SafeArea.simulated])
	# The shots outlive the scene changes below.
	get_tree().current_scene = null
	await _menus()
	await _match(MatchRewards.Side.HEROES, "heroes")
	await _match(MatchRewards.Side.MONSTER, "monster")
	get_tree().quit()


func _read_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		if arg.begins_with("out="):
			_out = value
		elif arg.begins_with("only="):
			_only = value.split(",", false)
		elif arg.begins_with("size="):
			_size = Vector2i(int(value.get_slice("x", 0)), int(value.get_slice("x", 1)))
		elif arg.begins_with("safe="):
			_safe = Vector2(float(value.get_slice(",", 0)), float(value.get_slice(",", 1)))


func _menus() -> void:
	TutorialOverlay.mark_seen()
	var menu := await _open_menu()
	await _shot("01_lobby_heroes")
	menu.lobby.choose(MatchRewards.Side.MONSTER)
	await _shot("02_lobby_monster")
	menu._open_tutorial()
	await _shot("03_tutorial")
	BackButton.press(get_viewport())
	await _wait(SETTLE)
	menu._on_settings_requested()
	await _shot("04_settings")
	BackButton.press(get_viewport())
	await _wait(SETTLE)
	menu._on_roster_requested(MatchRewards.Side.HEROES)
	await _shot("05_roster_heroes")
	var hero := GameManager.ROSTER.find(&"irelia")
	menu._on_character_requested(hero)
	await _shot("06_detail")
	menu.detail.set_mode(CharacterDetail.Mode.TREE)
	await _shot("07_skill_tree")
	menu.pop()
	await _wait(SETTLE)
	menu._on_roster_requested(MatchRewards.Side.MONSTER)
	await _shot("08_roster_monsters")
	menu.unlock_sheet.open_for(GameManager.ROSTER.find(&"nyxa"))
	await _shot("09_unlock")
	menu.unlock_sheet.close()
	await _wait(SETTLE)
	menu._open_growth()
	await _shot("10_growth")
	menu._open_codex()
	await _shot("11_codex")
	menu._on_hunt_requested(MatchRewards.Side.HEROES)
	await _shot("12_pre_round_heroes")
	menu.pre_round.open_sheet()
	await _shot("13_quarry_sheet")
	menu.pre_round.close_sheet()
	menu.pop()
	await _wait(SETTLE)
	menu._on_hunt_requested(MatchRewards.Side.MONSTER)
	await _shot("14_pre_round_monster")


func _match(side: int, label: String) -> void:
	# The result screen before it left the tree paused.
	get_tree().paused = false
	GameManager.choose_side(side)
	GameManager.begin_hunt()
	get_tree().change_scene_to_packed(GameManager.get_world_scene())
	await _wait(MATCH_WARMUP)
	var hud := _find(get_tree().root, func(n: Node) -> bool: return n is MatchHud) as MatchHud
	await _shot("2%d_match_%s_tips" % [side, label])
	for child in hud.get_children():
		if child is TutorialOverlay:
			child.queue_free()
	hud.show_toast("Grount evolved to Stage 2")
	await _shot("3%d_match_%s" % [side, label])
	hud.pause_menu().open()
	await _shot("4%d_pause_%s" % [side, label])
	hud.pause_menu().resume()
	GameManager._end_match_with_outcome(MatchRewards.Outcome.WIN if side == MatchRewards.Side.HEROES else MatchRewards.Outcome.LOSS)
	await _wait(3.0)
	await _shot("5%d_result_%s" % [side, label])


func _open_menu() -> MenuRoot:
	get_tree().change_scene_to_file(MENU)
	await _wait(SETTLE)
	return get_tree().current_scene as MenuRoot


## Real seconds, paused tree or not.
func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _shot(shot_name: String) -> void:
	if not _only.is_empty() and not Array(_only).any(func(part: String) -> bool: return shot_name.contains(part)):
		return
	await _wait(SETTLE)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(_out.path_join(shot_name + ".png"))
	print("SHOT %s %dx%d" % [shot_name, image.get_width(), image.get_height()])


func _find(node: Node, wanted: Callable) -> Node:
	if wanted.call(node):
		return node
	for child in node.get_children():
		var found := _find(child, wanted)
		if found != null:
			return found
	return null
