extends Node
## Kiểm thử P4: bảng cài đặt (âm lượng, độ nhạy chuột, đảo trục Y) và xử lý rời vùng chiến sự.
## Chạy scene này (F6), xem [P4TEST] trong Output. Cài đặt của người chơi được khôi phục sau khi chạy.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[P4TEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func _motion(rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	ev.screen_relative = rel
	Game.aim._unhandled_input(ev)


func _ready() -> void:
	var saved := [Game.master_volume, Game.mouse_sens, Game.invert_y]
	var main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	var ui: UI = main.get_node("UI")
	var panel: SettingsPanel = ui.get_node("%Settings")

	# A: mở / đóng bảng cài đặt từ menu chính
	ui.get_node("%BtnSettings").pressed.emit()
	_check("A_open_from_menu", panel.visible)
	panel._close.pressed.emit()
	_check("A_close", not panel.visible)

	# B: âm lượng áp dụng vào bus Master và được lưu
	panel.open()
	await _wait(0.5)
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	get_viewport().get_texture().get_image().save_png("user://ui_shots/settings_menu.png")
	panel._vol.value = 50.0
	_check("B_volume_bus", is_equal_approx(AudioServer.get_bus_volume_db(0), linear_to_db(0.5)), "db=%.2f" % AudioServer.get_bus_volume_db(0))
	var cfg := ConfigFile.new()
	cfg.load(Game.SAVE_PATH)
	_check("B_volume_saved", is_equal_approx(float(cfg.get_value("settings", "master_volume", -1.0)), 0.5))

	# C: độ nhạy chuột và đảo trục Y tác động lên hướng ngắm
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 999.0
	await get_tree().process_frame
	Game.set_settings(null, 1.0, false)
	var p0: float = Game.aim.aim_pitch
	_motion(Vector2(0, -100))
	var d1: float = Game.aim.aim_pitch - p0
	Game.set_settings(null, 2.0, false)
	p0 = Game.aim.aim_pitch
	_motion(Vector2(0, -100))
	var d2: float = Game.aim.aim_pitch - p0
	_check("C_sensitivity_x2", d1 > 0.0 and is_equal_approx(d2, d1 * 2.0), "d1=%.3f d2=%.3f" % [d1, d2])
	Game.set_settings(null, 1.0, true)
	p0 = Game.aim.aim_pitch
	_motion(Vector2(0, -100))
	_check("C_invert_y", is_equal_approx(Game.aim.aim_pitch - p0, -d1), "d=%.3f" % (Game.aim.aim_pitch - p0))

	# D: mở cài đặt trong menu tạm dừng
	main.set_paused(true)
	ui.get_node("%BtnSettingsPause").pressed.emit()
	_check("D_open_from_pause", panel.visible and get_tree().paused)
	await _wait(0.3)
	get_viewport().get_texture().get_image().save_png("user://ui_shots/settings_pause.png")
	main.set_paused(false)
	_check("D_hidden_on_resume", not panel.visible)

	# E: rời vùng chiến sự
	var p: Player = Game.player
	p.position = Vector3(World.ARENA_R + 300.0, 800.0, 0.0)
	await _wait(0.3)
	_check("E_timer_started", Game.arena_timer > 0.0, "t=%.2f" % Game.arena_timer)
	var warn: Label = ui.get_node("%Warning")
	_check("E_warning_countdown", warn.text.begins_with("RỜI VÙNG CHIẾN SỰ"), warn.text)
	var hp := p.health
	Game.arena_timer = Game.balance.arena_grace_time - 0.05
	p.position = Vector3(World.ARENA_R + 300.0, 800.0, 0.0)
	await _wait(1.3)
	_check("E_damage_after_grace", p.health < hp and p.health >= hp - Game.balance.arena_damage_per_sec * 2.0 - 0.01, "hp %.0f -> %.0f" % [hp, p.health])
	_check("E_warning_flak", warn.text.begins_with("PHÁO PHÒNG KHÔNG"), warn.text)
	p.position = Vector3(0.0, 800.0, 0.0)
	await _wait(0.2)
	_check("E_back_inside_reset", Game.arena_timer < 0.0)

	Game.set_settings(saved[0], saved[1], saved[2])
	main.go_to_menu()
	print("[P4TEST] DONE fails=%d" % _fails)
	get_tree().quit()
