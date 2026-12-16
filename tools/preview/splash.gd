extends SubViewport
## Renders the launch image, Assets/AppIcon/splash.png: the lobby's title sign
## on nothing, so the launch screen's charcoal (the menus' clear colour) runs on
## into the first screen. Not shipped itself (tools/). Run it on a copy of the
## project (windowed, the GPU draws it) and copy the PNG back:
##   godot --path <copy> --audio-driver Dummy res://tools/preview/Splash.tscn

const TARGET := "res://Assets/AppIcon/splash.png"


func _ready() -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var err := get_texture().get_image().save_png(ProjectSettings.globalize_path(TARGET))
	print("%s: %s" % [TARGET, error_string(err)])
	get_tree().quit(0 if err == OK else 1)
