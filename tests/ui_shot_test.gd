extends Node
## Chụp ảnh giao diện (menu, HUD, tạm dừng, kết thúc) ở nhiều cỡ cửa sổ để kiểm tra bố cục.
## Chạy scene này (F6); ảnh lưu vào user://ui_shots/, xem kết quả [UISHOT] trong Output.

const MAIN := preload("res://scenes/main.tscn")
const SIZES := [Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(1280, 720)]

var _main: Node


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var path := "user://ui_shots/%s.png" % name
	img.save_png(path)
	print("[UISHOT] %s %dx%d" % [path, img.get_width(), img.get_height()])


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	get_window().mode = Window.MODE_WINDOWED
	_main = MAIN.instantiate()
	add_child(_main)
	await _wait(40)
	print("[UISHOT] stretch mode=%d aspect=%d base=%s visible=%s" % [get_window().content_scale_mode, get_window().content_scale_aspect, get_window().content_scale_size, get_viewport().get_visible_rect().size])
	for s in SIZES:
		get_window().size = s
		await _wait(10)
		await _shot("menu_%dx%d" % [s.x, s.y])
	_main.ui.get_node("%BtnGuide").pressed.emit()
	await _wait(5)
	await _shot("guide_1600x900")
	_main.ui.get_node("%BtnGuideClose").pressed.emit()
	get_window().size = SIZES[0]
	_main.start_game(Game.StartMode.AIR)
	_main._wave_t = 1.0
	await _wait(240)
	for s in SIZES:
		get_window().size = s
		await _wait(10)
		await _shot("hud_%dx%d" % [s.x, s.y])
	get_window().size = SIZES[0]
	await _wait(5)
	_main.ui.show_screen(UI.Screen.PAUSE)
	await _wait(5)
	await _shot("pause_1600x900")
	Game.score = 1200
	Game.kills = 7
	Game.wave = 3
	_main.ui.show_game_over("MÁY BAY BỊ BẮN HẠ", "Kỷ lục mới!")
	await _wait(30)
	await _shot("over_1600x900")
	print("[UISHOT] DONE")
	get_tree().quit()
