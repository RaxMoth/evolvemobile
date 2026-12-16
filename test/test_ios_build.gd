extends TestCase

## What the iPhone build reads from the project (Docs/RELEASE.md): portrait, the
## name under the icon, a version, the launch image, an icon Apple accepts, and
## an export preset that ships the game without its tests and tools and leaves
## the signing to the workflow.

const PRESETS := "res://export_presets.cfg"
const ICON := "res://Assets/AppIcon/ios_icon_1024.png"
const WORKFLOW := "res://.github/workflows/ios-testflight.yml"

var _options := {}
var _preset := {}


func before_each() -> void:
	var config := ConfigFile.new()
	assert_eq(config.load(PRESETS), OK, "export_presets.cfg loads")
	for section in config.get_sections():
		if not section.ends_with(".options") and config.get_value(section, "platform", "") == "iOS":
			for key in config.get_section_keys(section):
				_preset[key] = config.get_value(section, key)
			for key in config.get_section_keys(section + ".options"):
				_options[key] = config.get_value(section + ".options", key)


func test_the_project_is_set_up_for_an_iphone() -> void:
	# A number: Godot 4 reads the old text "portrait" as 0, which is landscape.
	var orientation: Variant = ProjectSettings.get_setting("display/window/handheld/orientation")
	assert_true(orientation is int and orientation == DisplayServer.SCREEN_PORTRAIT, "portrait, as a number")
	assert_false(bool(ProjectSettings.get_setting("display/window/ios/allow_high_refresh_rate", true)), "60 frames a second on a 120 Hz iPhone")
	assert_eq(ProjectSettings.get_setting("application/config/name.ios"), "Better Hunt", "the name under the icon")
	# Without it Godot exports on an ARM Mac only, and elsewhere refuses without naming a reason.
	assert_true(bool(ProjectSettings.get_setting("rendering/textures/vram_compression/import_etc2_astc", false)), "the iPhone's texture format")
	var version := String(ProjectSettings.get_setting("application/config/version", ""))
	assert_true(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(version) != null, "config/version is three numbers (%s)" % version)
	assert_true(ResourceLoader.exists(String(ProjectSettings.get_setting("application/boot_splash/image", ""))), "the launch image exists")
	assert_eq(ProjectSettings.get_setting("application/boot_splash/bg_color"), UiPalette.get_default().bg_void, "on the menus' clear colour")


func test_the_app_icon_is_what_apple_accepts() -> void:
	var icon := Image.load_from_file(ProjectSettings.globalize_path(ICON))
	assert_eq(icon.get_size(), Vector2i(1024, 1024))
	assert_eq(icon.detect_alpha(), Image.ALPHA_NONE, "no transparency")
	for corner: Vector2i in [Vector2i.ZERO, Vector2i(1023, 0), Vector2i(0, 1023), Vector2i(1023, 1023)]:
		assert_true(icon.get_pixelv(corner).get_luminance() > 0.3, "corner %s is filled: iOS rounds it itself" % corner)
	for key: String in ["icons/icon_1024x1024", "icons/app_store_1024x1024"]:
		assert_eq(_options.get(key), ICON, key)


func test_the_preset_ships_the_game_only() -> void:
	var excluded := String(_preset.get("exclude_filter", "")).split(",")
	var filters := PackedStringArray()
	for part in excluded:
		filters.append(part.strip_edges())
	for folder: String in ["test/*", "tools/*", "Docs/*", ".github/*", "*.md"]:
		assert_true(filters.has(folder), "%s stays out of the app" % folder)
	assert_false(filters.has("Assets/AppIcon/*"), "the launch image goes in")


func test_the_preset_holds_no_account() -> void:
	assert_eq(_options.get("application/app_store_team_id"), "", "the workflow fills in the team; it is not in the public repository")
	assert_true(bool(_options.get("application/export_project_only")), "Xcode signs, in the workflow")
	var bundle := String(_options.get("application/bundle_identifier"))
	assert_true(FileAccess.get_file_as_string(WORKFLOW).contains("= %s\n" % bundle), "the workflow checks the same bundle id (%s)" % bundle)
	for key: String in ["camera", "microphone", "photolibrary"]:
		assert_false(String(_options.get("privacy/%s_usage_description" % key, "")).is_empty(), "Apple wants no empty %s text" % key)
