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

	# G: tính điểm qua signal của Game
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 0.0
	var started := []
	var cleared := []
	Game.wave_started.connect(func(w: int, n: int) -> void: started.append([w, n]))
	Game.wave_cleared.connect(func(w: int) -> void: cleared.append(w))
	await get_tree().process_frame
	await get_tree().process_frame
	_check("G_wave_started_signal", started.size() == 1 and started[0] == [1, 2], str(started))
	_check("G_score_reset", Game.score == 0 and Game.kills == 0)
	var e: Enemy = Game.enemies[0]
	e.hit(10.0, e.position)
	_check("G_hit_score", Game.score == 10 and Game.hit_marker > 0.0, "score=%d" % Game.score)
	e.hit(200.0, e.position)
	_check("G_kill_score", Game.score == 10 + 10 + 100 and Game.kills == 1, "score=%d kills=%d" % [Game.score, Game.kills])
	e.hit(10.0, e.position)
	_check("G_no_score_when_falling", Game.score == 120, "score=%d" % Game.score)
	for x in Game.enemies.duplicate():
		x.remove()
	await get_tree().process_frame
	await get_tree().process_frame
	_check("G_wave_cleared_signal", cleared == [1], str(cleared))

	# H: GameBalance được nạp và có hiệu lực
	_check("H_balance_loaded", Game.balance != null and Game.balance.score_per_hit == 10 and is_equal_approx(Game.balance.enemy_damage(1), 2.5) and is_equal_approx(Game.balance.enemy_damage(4), 3.5))
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	var old_hit := Game.balance.score_per_hit
	Game.balance.score_per_hit = 50
	var e2: Enemy = Game.enemies[0]
	e2.hit(1.0, e2.position)
	_check("H_balance_applies", Game.score == 50, "score=%d" % Game.score)
	Game.balance.score_per_hit = old_hit
	var hp0 := Game.player.health
	Game.player.health = 40.0
	for x in Game.enemies.duplicate():
		x.remove()
	await get_tree().process_frame
	await get_tree().process_frame
	_check("H_wave_heal", is_equal_approx(Game.player.health, 40.0 + Game.balance.wave_clear_heal), "hp=%.1f (trước %.1f)" % [Game.player.health, hp0])

	# I: chất lượng đồ hoạ: đổi, áp dụng, lưu
	var q0 := Game.quality
	Game.set_quality(Game.Quality.LOW)
	var env: Environment = main.get_node("WorldEnvironment").environment
	_check("I_low_applied", not env.glow_enabled and not main.get_node("Sun").shadow_enabled and get_viewport().msaa_3d == Viewport.MSAA_DISABLED and not main.get_node("World/Clouds").visible)
	_check("I_button_text", ui.get_node("%BtnQuality").text == "Đồ hoạ: Thấp", ui.get_node("%BtnQuality").text)
	var cfg := ConfigFile.new()
	cfg.load(Game.SAVE_PATH)
	_check("I_saved", int(cfg.get_value("settings", "quality", -1)) == Game.Quality.LOW)
	Game.cycle_quality()
	_check("I_cycle_medium", Game.quality == Game.Quality.MEDIUM and env.glow_enabled and main.get_node("World/Clouds").visible)
	Game.set_quality(Game.Quality.HIGH)
	_check("I_high_applied", get_viewport().msaa_3d == Viewport.MSAA_2X and main.get_node("Sun").shadow_enabled)
	Game.set_quality(q0)

	main.go_to_menu()
	_check("F_back_to_menu", Game.state == Game.State.MENU and ui.main_menu.visible)
	print("[P2TEST] DONE fails=%d" % _fails)
	get_tree().quit()
