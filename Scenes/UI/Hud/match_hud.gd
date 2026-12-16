class_name MatchHud
extends CanvasLayer

## The in-match HUD of both sides (a MainCam child, MainCam.tscn). Presentation
## only: it reads the entities and GameManager, never writes gameplay state.
##
## Top bar (Root/Top), refreshed at TOP_HZ, each label written only on change:
##   - Pause: opens the PauseMenu while a match runs (it pauses the tree;
##     resume, settings, quit to lobby); so do Escape and the Android back
##     button (ui_cancel; MatchHud replays the OS back request through
##     BackButton, and the result screen or the menu itself take it first),
##     and so does leaving the app on a phone: the player comes back to a
##     paused match, not into a running fight;
##   - Speed: switches the match between its normal and its fast speed
##     (GameManager.set_match_fast, kept for the next matches). Two arrows
##     always: on the grey round button at the normal speed, on the amber
##     (lit) one at the fast speed;
##   - the clock, GameManager.get_match_elapsed(), in game seconds: it runs
##     with the match speed;
##   - the enemy tracker: heroes side, the monster's head (of the stage it
##     reached), stage and HP;
##     monster side, a head and mini HP bar per hero (from the HeroChip
##     template in the scene), greyed when the hero falls;
##   - the kills chip: the played side's mob kills
##     (GameManager.played_side_kills(), the result screen's tally);
##   - Follow: follow_requested (MainCam.recenter, wired in MainCam.tscn).
## Root keeps inside the display's safe area (SafeArea.fit, at _ready and on
## a viewport resize): every part of the HUD stays clear of a notch or a home
## indicator. Under the top bar, MinimapFrame holds the match's Minimap (its
## own frame hidden); a tap on the map selects the nearest hero
## (Minimap.hero_picked -> select_hero, wired in this scene).
## Bottom: heroes side, one HeroHudCard per hero (the "Hero" group's HeroBase
## nodes, in tree order); monster side, the MonsterHudPanel.
## Event toasts (show_toast): the crimson BannerMonster ribbon at y 250
## (Root/ToastBar, in a PopSlot so the bar's layout cannot reset its pop)
## pops in, holds and fades; toasts queue, at most one shows. They run on game
## time like the match, but hold at least TOAST_MIN_REAL_HOLD real seconds,
## whenever the speed changes.
## The scene's Announcer (MatchAnnouncer) feeds it: monster evolved, hero
## fell, ultimate cast (Announcer.announced -> show_toast, wired in this scene).
##
## Hero focus (heroes side; the monster side has no cards, so every call is a
## no-op there): a card press, the 1-4 keys and Tab (MainCam), a tap on a hero
## in the world (MainCam) or on the minimap all go through select_hero /
## cycle_to_next_hero, which keep the lifted card in sync and emit
## hero_selected (MainCam.switch_to_hero, wired in MainCam.tscn). A dead hero
## cannot take the focus; when the followed hero dies, the focus moves on to the
## next living hero so the camera does not stay at the death spot.
## The first match plays the tutorial's HUD chapter (TutorialOverlay
## CHAPTER_HUD: the cooldown slots, the pause and speed buttons)
## HUD_TUTORIAL_DELAY seconds of the running match after the HUD binds (a
## pausable timer: a pause menu opened first holds it back until the resume,
## so the tips never open over the menu); it never pauses the match.

signal hero_selected(hero: Node)
## The Follow button: centre the camera on what it follows again.
signal follow_requested

const HERO_CARD: PackedScene = preload("res://Scenes/UI/Hud/HeroHudCard.tscn")
const TUTORIAL_SCENE: PackedScene = preload("res://Scenes/UI/Tutorial/TutorialOverlay.tscn")
## Seconds after the HUD binds before the first match's HUD tips open.
const HUD_TUTORIAL_DELAY := 1.5
## Top bar refresh rate (clock, kills, enemy tracker).
const TOP_HZ := 4.0
## Event toast timing (s): pop-in from TOAST_POP_FROM to full size (TRANS_BACK)
## while fading in, hold, fade out.
const TOAST_POP_FROM := 0.7
const TOAST_POP := 0.3
const TOAST_FADE_IN := 0.15
const TOAST_HOLD := 2.2
const TOAST_FADE_OUT := 0.3
## Real seconds a toast holds at least: the hold is game time, so a fast
## match (Engine.time_scale) would be shorter. A real-time tween runs beside
## the game-time hold from the end of the pop, and the fade starts when both
## are over, even if the speed changes while the toast is up.
const TOAST_MIN_REAL_HOLD := 1.2
## Toasts waiting behind the visible one; when full, the oldest waiting one
## gives way to the newest.
const TOAST_MAX_PENDING := 3

@export var pause_icon: Texture2D
@export var play_icon: Texture2D

## One card per hero, in roster (tree) order; empty on the monster side.
var cards: Array[HeroHudCard] = []
## The hero the camera follows (heroes side).
var active_hero: Node = null

var _heroes_side: bool = true
var _monster: MonsterBase = null
var _top_timer: float = 0.0
var _shown_seconds: int = -1
var _shown_kills: int = -1
var _shown_stage: int = 0
## Monster side's tracker, by index: the heroes (untyped: a dead hero is
## freed), their chips and HP bars, and whether the chip already shows the fall.
var _tracked: Array = []
var _tracked_chips: Array[Control] = []
var _tracked_bars: Array[ProgressBar] = []
var _tracked_down: Array[bool] = []
## The toast on screen ("" when none), the ones waiting, and its tween.
var _toast_shown: String = ""
var _toast_queue: Array[String] = []
var _toast_tween: Tween = null
## The real-time floor's tween (set_ignore_time_scale) and how many holds the
## toast on screen still waits for (the game-time hold and that floor).
var _toast_floor: Tween = null
var _toast_holds: int = 0

@onready var _root: Control = $Root
@onready var _hero_cards: HBoxContainer = %HeroCards
@onready var _monster_panel: MonsterHudPanel = %MonsterPanel
@onready var _enemy_monster: Control = %EnemyMonster
@onready var _enemy_heroes: Control = %EnemyHeroes
@onready var _enemy_head: TextureRect = %EnemyHead
@onready var _enemy_stage: Label = %EnemyStage
@onready var _enemy_hp: ProgressBar = %EnemyHp
@onready var _hero_row: HBoxContainer = %HeroRow
## The tracker's per-hero chip (head + mini HP bar), duplicated per hero.
@onready var _hero_chip: Control = _hero_row.get_node(^"HeroChip")
@onready var _pause: Button = %Pause
@onready var _speed: Button = %Speed
@onready var _pause_menu: PauseMenu = %PauseMenu
@onready var _clock: Label = %Clock
@onready var _kills: Label = %Kills
@onready var _toast: Control = %Toast
@onready var _toast_text: Label = %ToastText


func _ready() -> void:
	_heroes_side = GameManager.chosen_side == MatchRewards.Side.HEROES
	_hero_cards.visible = _heroes_side
	_monster_panel.visible = not _heroes_side
	_enemy_monster.visible = _heroes_side
	_enemy_heroes.visible = not _heroes_side
	_hero_chip.visible = false
	_toast.visible = false
	_show_speed()
	# The whole HUD inside the display's safe area (notch, home indicator).
	SafeArea.watch(self, _fit_safe_area)
	set_process(false)
	# Two frames so the entities finish their own _ready (which awaits
	# physics frames) before the HUD reads their stats.
	await get_tree().process_frame
	await get_tree().process_frame
	_bind()


func _bind() -> void:
	var heroes: Array[HeroBase] = []
	for node in get_tree().get_nodes_in_group("Hero"):
		# Ted's pet is in the Hero group too, but it is no HeroBase.
		if node is HeroBase:
			heroes.append(node as HeroBase)
	for node in get_tree().get_nodes_in_group("Monster"):
		if node is MonsterBase:
			_monster = node as MonsterBase
			break
	if _heroes_side:
		for hero in heroes:
			var card := HERO_CARD.instantiate() as HeroHudCard
			_hero_cards.add_child(card)
			card.bind_to_hero(hero)
			card.selected.connect(select_hero)
			cards.append(card)
		if not cards.is_empty():
			_set_active_card(cards[0])
		if _monster != null:
			_enemy_head.texture = _head_of(_monster_id(_monster), _monster.get_stage())
	else:
		for hero in heroes:
			_add_tracked_hero(hero)
		if _monster != null:
			_monster_panel.bind_to_monster(_monster, heroes.size())
	EventBus.entity_died.connect(_on_entity_died)
	_refresh_top()
	set_process(true)
	if not TutorialOverlay.has_been_seen(TutorialOverlay.CHAPTER_HUD):
		# process_always false: the delay only runs while the tree is unpaused.
		get_tree().create_timer(HUD_TUTORIAL_DELAY, false).timeout.connect(_open_hud_tutorial)


## The first match's HUD tips (TutorialOverlay CHAPTER_HUD) over the HUD.
func _open_hud_tutorial() -> void:
	if not is_inside_tree() or not GameManager.is_match_active() or TutorialOverlay.has_been_seen(TutorialOverlay.CHAPTER_HUD):
		return
	for child in get_children():
		if child is TutorialOverlay:
			return
	var overlay := TUTORIAL_SCENE.instantiate() as TutorialOverlay
	overlay.chapter = TutorialOverlay.CHAPTER_HUD
	add_child(overlay)


## The pause menu (PauseMenu.tscn, a Root child).
func pause_menu() -> PauseMenu:
	return _pause_menu


func _fit_safe_area() -> void:
	SafeArea.fit(_root)


## The Android back button in a match: ui_cancel for the result screen, the
## pause menu (or its settings) or, while the match runs, this HUD. A language
## switch (the pause menu's settings) writes the tracker's stage line again.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		BackButton.press(get_viewport())
	elif what == NOTIFICATION_APPLICATION_PAUSED and is_node_ready():
		_open_pause_menu()
	elif what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready() and is_processing():
		_shown_stage = 0
		_refresh_top()


## Escape / back while the match runs opens the pause menu (paused, the menu
## takes ui_cancel itself).
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and _open_pause_menu():
		get_viewport().set_input_as_handled()


## Opens the pause menu over a running match; false when there is none or the
## menu is open already.
func _open_pause_menu() -> bool:
	if not GameManager.is_match_active() or _pause_menu.is_open():
		return false
	_pause_menu.open()
	return true


func _process(delta: float) -> void:
	_top_timer -= delta
	if _top_timer > 0.0:
		return
	_top_timer += 1.0 / TOP_HZ
	_refresh_top()


func _refresh_top() -> void:
	var seconds := floori(GameManager.get_match_elapsed())
	if seconds != _shown_seconds:
		_shown_seconds = seconds
		_clock.text = clock_text(seconds)
	var kills := GameManager.played_side_kills()
	if kills != _shown_kills:
		_shown_kills = kills
		_kills.text = str(_shown_kills)
	if _heroes_side:
		_refresh_enemy_monster()
	else:
		_refresh_tracked_heroes()


## "03:42" for 222 s.
static func clock_text(seconds: int) -> String:
	return "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]


func _refresh_enemy_monster() -> void:
	if not is_instance_valid(_monster):
		return
	var stage := _monster.get_stage()
	if stage != _shown_stage:
		_shown_stage = stage
		var last := CooldownSource.STAGE_NUMERALS.size() - 1
		_enemy_stage.text = tr("STAGE %s") % CooldownSource.STAGE_NUMERALS[clampi(stage, 1, last)]
		_enemy_head.texture = _head_of(_monster_id(_monster), clampi(stage, 1, last))
	_enemy_hp.value = _monster.get_health() / maxf(1.0, _monster.get_max_health()) * 100.0


func _add_tracked_hero(hero: HeroBase) -> void:
	var chip := _hero_chip.duplicate() as Control
	chip.visible = true
	_hero_row.add_child(chip)
	(chip.get_node(^"Head") as TextureRect).texture = _head_of(MetaSkillManager.hero_id_of(hero))
	_tracked.append(hero)
	_tracked_chips.append(chip)
	_tracked_bars.append(chip.get_node(^"Hp") as ProgressBar)
	_tracked_down.append(false)


func _refresh_tracked_heroes() -> void:
	for i in _tracked.size():
		if _tracked_down[i]:
			continue
		var frac := 0.0
		if is_instance_valid(_tracked[i]):
			var hero := _tracked[i] as HeroBase
			if hero.is_alive():
				frac = hero.get_health() / maxf(1.0, hero.get_max_health())
		_tracked_bars[i].value = frac * 100.0
		if frac <= 0.0:
			_tracked_down[i] = true
			_tracked_chips[i].modulate = UiPalette.FALLEN_MODULATE


static func _monster_id(m: MonsterBase) -> StringName:
	if m.monster_stats != null and m.monster_stats.monster_id != &"":
		return m.monster_stats.monster_id
	return StringName(String(m.name).to_lower())


## The head portrait of a roster character at evolution stage `stage` (null
## when it has no def).
static func _head_of(character_id: StringName, stage: int = 1) -> Texture2D:
	var def := GameManager.ROSTER.find(character_id)
	return def.head_texture(stage) if def != null else null


# ============================================
# Event toasts
# ============================================

## Shows `text` on the toast ribbon: it pops in (0.7 -> 1, TRANS_BACK, 0.3 s),
## holds 2.2 s (game time) and at least TOAST_MIN_REAL_HOLD real seconds, and
## fades out in 0.3 s, then the next waiting toast shows. At
## most one toast is visible. While one is up, `queued` true waits in line
## (TOAST_MAX_PENDING; a full line drops its oldest) and `queued` false is
## dropped (moment-to-moment news: an ultimate). A text already showing or
## waiting is not added twice.
func show_toast(text: String, queued: bool = true) -> void:
	if text.is_empty() or text == _toast_shown or _toast_queue.has(text):
		return
	if _toast_tween == null:
		_play_toast(text)
	elif queued:
		if _toast_queue.size() >= TOAST_MAX_PENDING:
			_toast_queue.remove_at(0)
		_toast_queue.append(text)


## The toast on screen, "" when none.
func current_toast() -> String:
	return _toast_shown


## The toasts waiting behind the current one, oldest first.
func pending_toasts() -> PackedStringArray:
	return PackedStringArray(_toast_queue)


func _play_toast(text: String) -> void:
	_toast_shown = text
	_toast_text.text = text
	_toast.visible = true
	_toast.scale = Vector2.ONE * TOAST_POP_FROM
	_toast.modulate.a = 0.0
	_toast_holds = 2
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, ^"modulate:a", 1.0, TOAST_FADE_IN)
	_toast_tween.parallel().tween_property(_toast, ^"scale", Vector2.ONE, TOAST_POP) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_toast_tween.tween_callback(_start_toast_floor)
	_toast_tween.tween_interval(TOAST_HOLD)
	_toast_tween.tween_callback(_end_toast_hold)


## The real-time floor from the end of the pop: a tween that ignores the time
## scale; bound to the HUD, it stops while the tree is paused, as the toast's
## own tween does.
func _start_toast_floor() -> void:
	if _toast_floor:
		_toast_floor.kill()
	_toast_floor = create_tween().set_ignore_time_scale()
	_toast_floor.tween_interval(TOAST_MIN_REAL_HOLD)
	_toast_floor.tween_callback(_end_toast_hold)


## One of the two holds is over; after the second the toast fades out.
func _end_toast_hold() -> void:
	_toast_holds -= 1
	if _toast_holds > 0:
		return
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, ^"modulate:a", 0.0, TOAST_FADE_OUT)
	_toast_tween.finished.connect(_on_toast_finished)


func _on_toast_finished() -> void:
	_toast_tween = null
	_toast_shown = ""
	_toast.visible = false
	if not _toast_queue.is_empty():
		var next: String = _toast_queue.pop_front()
		_play_toast(next)


# ============================================
# Hero focus (also used by MainCam: keys, taps)
# ============================================

## Focus `hero` (card press, 1-4 keys, a tap in the world or on the minimap).
## A dead hero, or one without a card, is ignored.
func select_hero(hero: Node) -> void:
	for card in cards:
		if card.hero == hero:
			if _is_selectable(card):
				_set_active_card(card)
				hero_selected.emit(hero)
			return


## Tab: focus the next living hero after the active one, in card order. Does
## nothing when no hero is alive.
func cycle_to_next_hero() -> void:
	var count := cards.size()
	var current := -1
	for i in count:
		if cards[i].hero == active_hero:
			current = i
			break
	# From current + 1 round to current itself (from card 0 without a match).
	for step in range(1, count + 1):
		var card := cards[(current + step) % count]
		if _is_selectable(card):
			_set_active_card(card)
			hero_selected.emit(card.hero)
			return


## The hero of card `index` (the 1-4 keys), or null.
func hero_at(index: int) -> Node:
	if index < 0 or index >= cards.size() or not is_instance_valid(cards[index].hero):
		return null
	return cards[index].hero


func _set_active_card(active: HeroHudCard) -> void:
	for card in cards:
		card.set_active(card == active)
	active_hero = active.hero


## A card can take the focus while its hero lives. A hero that just died is
## still a valid instance until the end of the frame (queue_free), so the
## liveness check matters too.
func _is_selectable(card: HeroHudCard) -> bool:
	return is_instance_valid(card.hero) and (card.hero as EntityBase).is_alive()


## EventBus.entity_died. Only the followed hero's death matters: the active
## hero is always a carded hero, so mobs, the monster and Ted's pet return
## early. With nobody left to follow, active_hero clears (the hero is freed at
## the end of this frame).
func _on_entity_died(entity: Node, _killer: Node) -> void:
	if entity == null or entity != active_hero:
		return
	cycle_to_next_hero()
	if active_hero == entity:
		active_hero = null


func _on_pause_pressed() -> void:
	if not GameManager.is_match_active():
		return
	if _pause_menu.is_open():
		_pause_menu.resume()
	else:
		_pause_menu.open()


func _on_pause_menu_opened() -> void:
	_pause.icon = play_icon


func _on_pause_menu_resumed() -> void:
	_pause.icon = pause_icon


func _on_speed_pressed() -> void:
	GameManager.set_match_fast(not GameManager.match_fast)
	_show_speed()


## The Speed button shows the setting: its two arrows (the scene's icon) on
## the grey round button at the normal speed, on the amber one (lit) at the
## fast speed. One arrow alone read as "play" next to the pause icon.
func _show_speed() -> void:
	_speed.theme_type_variation = &"ButtonRoundPrimary" if GameManager.match_fast else &"ButtonRound"


func _on_follow_pressed() -> void:
	follow_requested.emit()
