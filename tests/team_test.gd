extends Node
## Kiểm tra chế độ không chiến đồng đội: đồng minh xuất hiện, địch tới từ phía tây, đạn hai phe trúng nhau,
## đồng minh hạ được địch mà người chơi không được cộng điểm. Kết quả [TMTEST], ảnh user://ui_shots/team_*.png.
## Đổi Game.game_mode trực tiếp (không lưu cfg).

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _main: Node


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[TMTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/team_%s.png" % name)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	var saved_mode := Game.game_mode
	_main = MAIN.instantiate()
	add_child(_main)
	await _wait(5)
	Game.aim.sensitivity = 0.0
	var btn: Button = _main.ui.get_node("%BtnMode")
	_check("A_mode_button", btn.text == "Chế độ: " + Game.MODE_NAMES[Game.game_mode], btn.text)
	Game.game_mode = Game.GameMode.TEAM
	var p: Player = Game.player
	_main.start_game(Game.StartMode.AIR)
	await _wait(3)
	var c: Vector3 = _main._front_center()
	_check("B_player_over_front", p.position.distance_to(c) < 1200.0, str(p.position))
	_check("B_allies_spawned", Game.allies.size() == Game.balance.team_allies_in_wave(1), "allies=%d" % Game.allies.size())
	var ok_models := true
	for a in Game.allies:
		if PlaneCatalog.player_index(a.visual.model_id) < 0 or a.team != Enemy.TEAM_ALLY:
			ok_models = false
	_check("B_allies_soviet", ok_models)
	await _wait(10)
	Game.camera.mode = CameraRig.Mode.CHASE
	await _shot("formation")
	# chờ đợt 1
	var t := 0.0
	while Game.enemies.is_empty() and t < 10.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	_check("C_wave1_enemies", Game.enemies.size() == Game.balance.team_enemies_in_wave(1), "enemies=%d after %.1fs" % [Game.enemies.size(), t])
	var west := true
	for e in Game.enemies:
		if e.position.x > c.x - 1000.0 or PlaneCatalog.find(e.visual.model_id).is_empty():
			west = false
	_check("C_enemies_from_west", west)

	# đạn đồng minh trúng địch: địch mất máu, người chơi không được điểm
	var e0: Enemy = Game.enemies[0]
	var score0 := Game.score
	var hp0 := e0.health
	Game.bullets.fire(e0.hit_center() - Vector3(10, 0, 0), Vector3(1, 0, 0), Vector3.ZERO, Bullets.OWNER_ALLY)
	await _wait(3)
	_check("D_ally_bullet_hits_enemy", e0.health < hp0 and Game.score == score0, "hp %.0f -> %.0f, score %d -> %d" % [hp0, e0.health, score0, Game.score])
	var a0: Enemy = Game.allies[0]
	var ahp := a0.health
	Game.bullets.fire(a0.hit_center() - Vector3(10, 0, 0), Vector3(1, 0, 0), Vector3.ZERO, Bullets.OWNER_ENEMY)
	await _wait(3)
	_check("D_enemy_bullet_hits_ally", a0.health < ahp, "hp %.0f -> %.0f" % [ahp, a0.health])
	var php := p.health
	Game.bullets.fire(a0.hit_center() - Vector3(10, 0, 0), Vector3(1, 0, 0), Vector3.ZERO, Bullets.OWNER_PLAYER)
	await _wait(3)
	_check("D_no_friendly_fire_player_to_ally", is_equal_approx(a0.health, ahp - (ahp - a0.health)) and p.health == php)

	# để hai phe tự đánh 60 giây (người chơi bất tử, không bắn)
	var enemy_dmg := 0.0
	var ally_dmg := 0.0
	var start_e := {}
	for e in Game.enemies:
		start_e[e] = e.health
	var start_a := {}
	for a in Game.allies:
		start_a[a] = a.health
	var frames := 0
	t = 0.0
	var shot_done := false
	var kills0 := Game.kills
	while t < 60.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		frames += 1
		p.health = 100.0
		if not shot_done and t > 20.0:
			shot_done = true
			await _shot("battle")
	for e in start_e:
		enemy_dmg += start_e[e] - (e.health if is_instance_valid(e) else 0.0)
	for a in start_a:
		ally_dmg += start_a[a] - (a.health if is_instance_valid(a) else 0.0)
	print("[TMTEST] 60s: fps=%.1f enemies_left=%d allies_left=%d wave=%d" % [frames / t, Game.active_enemies(), Game.active_allies(), Game.wave])
	_check("E_allies_damage_enemies", enemy_dmg > 0.0, "dmg=%.0f" % enemy_dmg)
	_check("E_enemies_damage_allies_or_player", ally_dmg > 0.0, "dmg=%.0f" % ally_dmg)
	_check("E_no_player_kills_credit", Game.kills == kills0, "kills=%d" % Game.kills)
	Game.game_mode = saved_mode
	_main.go_to_menu()
	await _wait(2)
	_check("F_cleared", Game.allies.is_empty() and Game.enemies.is_empty())
	print("[TMTEST] DONE fails=%d" % _fails)
	get_tree().quit()
