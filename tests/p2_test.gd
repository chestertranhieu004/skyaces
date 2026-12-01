extends Node
## Kiểm thử P2 (enum trạng thái, signal sự kiện, GameBalance). Chạy scene này (F6), xem [P2TEST] trong Output.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[P2TEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func _ready() -> void:
	var main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	if Game.aim:
		Game.aim.sensitivity = 0.0
	var ui: UI = main.get_node("UI")
	_check("A_menu_screen", Game.state == Game.State.MENU and ui.main_menu.visible and not ui.hud.visible)

	# B: bắt đầu từ đường băng -> HUD, máy bay trên mặt đất
	main.start_game(Game.StartMode.RUNWAY)
	await get_tree().process_frame
	_check("B_runway_start", Game.state == Game.State.PLAY and ui.hud.visible and Game.player.on_ground)

	# C: tạm dừng / tiếp tục
	main.set_paused(true)
	_check("C_pause", Game.state == Game.State.PAUSE and ui.pause_menu.visible and get_tree().paused)
	main.set_paused(false)
	_check("C_resume", Game.state == Game.State.PLAY and not ui.pause_menu.visible and not get_tree().paused)

	# D: rơi xuống nước -> DEAD -> OVER với tiêu đề đúng
	main.start_game(Game.StartMode.AIR)
	await get_tree().process_frame
	Game.player.crash(Player.CrashReason.WATER)
	_check("D_dead_state", Game.state == Game.State.DEAD)
	await _wait(3.6)
	_check("D_over_screen", Game.state == Game.State.OVER and ui.game_over.visible, "title=%s" % ui.get_node("%OverTitle").text)
	_check("D_over_title", ui.get_node("%OverTitle").text == "RƠI XUỐNG NƯỚC")

	# E: bị bắn hạ (máu = 0) -> lý do SHOT
	main.start_game(Game.StartMode.AIR)
	await get_tree().process_frame
	Game.player.health = 0.0
	Game.player.crash(Player.CrashReason.GROUND)
	await _wait(3.6)
	_check("E_shot_title", ui.get_node("%OverTitle").text == "MÁY BAY BỊ BẮN HẠ")

	main.go_to_menu()
	_check("F_back_to_menu", Game.state == Game.State.MENU and ui.main_menu.visible)
	print("[P2TEST] DONE fails=%d" % _fails)
	get_tree().quit()
