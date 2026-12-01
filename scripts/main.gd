extends Node3D
## Điều phối trận đấu: menu → bay → các đợt địch → rơi máy bay → kết thúc.
## Node gốc chạy cả khi game tạm dừng (process_mode = Always) để xử lý phím P/Esc.

const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const SUN_DIR := Vector3(0.45, 0.62, -0.64)

@export var first_wave_delay_runway := 35.0
@export var first_wave_delay_air := 6.0
@export var wave_break := 10.0
@export var max_enemies_per_wave := 7

@onready var player: Player = $Player
@onready var enemies_root: Node3D = $Enemies
@onready var ui: UI = $UI
@onready var sun: DirectionalLight3D = $Sun
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var world: World = $World

var _wave_t := 0.0
var _base := {}   ## cách bay chuẩn (Yak-3) đọc từ Player lúc khởi động
var _between := true
var _dead_t := 0.0
var _over_reason := Player.CrashReason.GROUND


func _ready() -> void:
	sun.look_at_from_position(SUN_DIR.normalized() * 100.0, Vector3.ZERO, Vector3.UP)
	player.crashed.connect(_on_player_crashed)
	ui.start_requested.connect(start_game)
	ui.resume_requested.connect(func() -> void: set_paused(false))
	ui.quit_requested.connect(go_to_menu)
	Game.quality_changed.connect(apply_quality)
	Game.player_plane_changed.connect(apply_player_plane)
	apply_quality(Game.quality)
	apply_player_plane(Game.player_plane)
	go_to_menu()


## Đổi mô hình máy bay người chơi (chọn ở menu) và cập nhật chiều cao càng / tâm trúng đạn theo mô hình mới.
## Cách bay lấy theo thông số thật (PlaneCatalog.stats) so với cách bay chuẩn đã chỉnh trong main.tscn (Yak-3).
func apply_player_plane(id: String) -> void:
	if _base.is_empty():
		_base = {"thrust": player.max_thrust, "pitch": player.pitch_rate, "roll": player.roll_rate,
			"yaw": player.yaw_rate, "dmg": player.damage_per_hit, "fire": player.fire_interval, "cd0": player.cd0}
	var st := PlaneCatalog.stats(id)
	# Máy bay chậm hơn chuẩn: giữ phần lớn lực đẩy (vẫn cất cánh, leo được) và hạ tốc độ tối đa bằng lực cản;
	# nhanh hơn chuẩn: tăng lực đẩy.
	player.cd0 = _base["cd0"]
	var v_top: float = _top_speed(_base["thrust"]) * st["speed"]
	if st["speed"] < 1.0:
		player.max_thrust = _base["thrust"] * (0.5 + 0.5 * st["speed"])
		player.cd0 = _cd0_for_top_speed(v_top, player.max_thrust)
	else:
		player.max_thrust = _thrust_for_top_speed(v_top)
	player.pitch_rate = _base["pitch"] * st["pitch"]
	player.roll_rate = _base["roll"] * st["roll"]
	player.yaw_rate = _base["yaw"] * (st["pitch"] + st["roll"]) * 0.5
	player.damage_per_hit = _base["dmg"] * st["guns"]
	player.fire_interval = _base["fire"] / st["rate"]
	Game.player_armor = st["armor"]
	player.visual.set_model(id)
	player.gear_h = -player.visual.bounds.position.y
	player.hit_center_local = player.visual.bounds.get_center()
	if Game.state == Game.State.MENU:
		player.reset(Game.StartMode.RUNWAY)


## Tốc độ bay bằng tối đa (m/s) với lực đẩy `thrust`, theo đúng công thức lực đẩy/lực cản trong Player._flight
## (lực nâng = trọng lượng; lực đẩy giảm dần theo tốc độ: 1.1 - v/115, tối thiểu 0.15).
func _top_speed(thrust: float) -> float:
	var lo := 10.0
	var hi := 250.0
	for i in 40:
		var v := (lo + hi) * 0.5
		if thrust * _thrust_falloff(v) > _level_drag(v):
			lo = v
		else:
			hi = v
	return lo


func _thrust_for_top_speed(v: float) -> float:
	return _level_drag(v) / _thrust_falloff(v)


func _cd0_for_top_speed(v: float, thrust: float) -> float:
	var qs := 0.5 * Player.RHO * v * v * player.wing_area
	var cl := player.mass * Player.G / qs
	return thrust * _thrust_falloff(v) / qs - player.k_induced * cl * cl


func _thrust_falloff(v: float) -> float:
	return clampf(1.1 - v / 115.0, 0.15, 1.1)


func _level_drag(v: float) -> float:
	var qs := 0.5 * Player.RHO * v * v * player.wing_area
	var cl := player.mass * Player.G / qs
	return qs * (player.cd0 + player.k_induced * cl * cl)


## Áp dụng mức chất lượng đồ hoạ (GPU yếu: chọn THẤP).
func apply_quality(q: Game.Quality) -> void:
	world.set_battlefield_quality(q)
	var vp := get_viewport()
	var env := world_env.environment
	match q:
		Game.Quality.LOW:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.67
			env.glow_enabled = false
			sun.shadow_enabled = false
			world.set_clouds_visible(false)
			world.set_tree_view_distance(2000.0)
		Game.Quality.MEDIUM:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
			vp.scaling_3d_scale = 0.85
			env.glow_enabled = true
			sun.shadow_enabled = true
			world.set_clouds_visible(true)
			world.set_tree_view_distance(3000.0)
		_:
			vp.msaa_3d = Viewport.MSAA_2X
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = 1.0
			env.glow_enabled = true
			sun.shadow_enabled = true
			world.set_clouds_visible(true)
			world.set_tree_view_distance(3500.0)


func go_to_menu() -> void:
	get_tree().paused = false
	_clear_world()
	player.reset(Game.StartMode.RUNWAY)
	Game.state = Game.State.MENU
	ui.show_screen(UI.Screen.MENU)


func start_game(mode: Game.StartMode) -> void:
	get_tree().paused = false
	_clear_world()
	Game.reset_match()
	Game.arena_timer = -1.0
	_wave_t = first_wave_delay_runway if mode == Game.StartMode.RUNWAY else first_wave_delay_air
	_between = true
	player.reset(mode)
	var team := Game.game_mode == Game.GameMode.TEAM
	if team:
		if mode == Game.StartMode.AIR:
			_wave_t = Game.balance.team_first_wave_delay
			_place_player_over_front()
		_spawn_allies(Game.balance.team_allies_in_wave(1))
	Game.state = Game.State.PLAY
	Game.camera.snap()
	ui.show_screen(UI.Screen.HUD)
	if mode == Game.StartMode.RUNWAY:
		Game.show_message("TĂNG GA (R) VÀ CẤT CÁNH!", "Đồng đội chờ bạn trên mặt trận phía bắc" if team else "Máy bay địch sẽ xuất hiện sau ít phút", 4.0)
	else:
		Game.show_message("CHUẨN BỊ CHIẾN ĐẤU!", "Bay cùng %d đồng đội — địch tới từ phía trước mặt" % Game.allies.size() if team else "", 3.0)


## Tâm chiến trường (hoặc gốc toạ độ nếu không có dữ liệu chiến trường).
func _front_center() -> Vector3:
	return world.battlefield.position if world.battlefield else Vector3(0, 0, 3000)


## Chế độ đồng đội, bắt đầu trên không: đặt người chơi phía quân Liên Xô (+X), mũi hướng về phía quân Đức (-X).
func _place_player_over_front() -> void:
	var c := _front_center()
	player.position = Vector3(c.x + 900.0, c.y + 450.0, c.z)
	player.basis = Basis(Vector3.UP, -PI * 0.5)
	player.vel = player.basis.z * 46.0
	player.speed = 46.0
	if Game.aim:
		Game.aim.reset(player.basis.z)


## Bổ sung đồng minh cho đủ `count` chiếc, xếp đội hình sau cánh người chơi (hoặc trên phía Liên Xô nếu người chơi còn ở sân bay).
func _spawn_allies(count: int) -> void:
	var have := Game.active_allies()
	var ids := ["yak3", "la5fn", "i16", "yak3", "la5fn"]
	var c := _front_center()
	var base_pos := player.position
	var dir := player.forward()
	if player.on_ground or player.position.distance_to(c) > 2500.0:
		base_pos = Vector3(c.x + 700.0, c.y + 420.0, c.z)
		dir = Vector3(-1, 0, 0)
	dir = Vector3(dir.x, 0.0, dir.z).normalized()
	var right := Vector3.UP.cross(dir).normalized()
	for k in range(have, count):
		var e: Enemy = ENEMY_SCENE.instantiate()
		(e.get_node("Visual") as PlaneVisual).model_id = ids[k % ids.size()]
		enemies_root.add_child(e)
		var side := 1.0 if k % 2 == 0 else -1.0
		var rank := float(k / 2 + 1)
		var pos := base_pos - right * side * 45.0 * rank - dir * 35.0 * rank + Vector3.UP * 8.0 * rank
		e.setup(pos, dir, Enemy.TEAM_ALLY)
		e.wing_slot = k


func _clear_world() -> void:
	for e in Game.enemies.duplicate():
		e.remove()
	for a in Game.allies.duplicate():
		a.remove()
	Game.enemies.clear()
	Game.allies.clear()
	for c in enemies_root.get_children():
		c.queue_free()
	Game.bullets.clear()
	Game.effects.clear()


func _process(delta: float) -> void:
	match Game.state:
		Game.State.PLAY:
			_update_arena(delta)
			if Game.active_enemies() == 0:
				if not _between:
					_between = true
					_wave_t = wave_break
					var sub := "đợt tiếp theo sau %d giây" % int(wave_break)
					if player.alive and not player.engine_out:
						player.health = minf(100.0, player.health + Game.balance.wave_clear_heal)
						sub = "+%d thân máy · " % int(Game.balance.wave_clear_heal) + sub
					Game.show_message("HOÀN THÀNH ĐỢT %d!" % Game.wave, sub, 4.0)
					Game.wave_cleared.emit(Game.wave)
				_wave_t -= delta
				if _wave_t <= 0.0:
					_between = false
					_spawn_wave()
		Game.State.DEAD:
			_dead_t -= delta
			if _dead_t <= 0.0:
				_end_game()


## Rời vùng chiến sự: đếm ngược `arena_grace_time` giây, sau đó bị pháo phòng không bắn.
func _update_arena(delta: float) -> void:
	var pos := player.position
	if not player.alive or Vector2(pos.x, pos.z).length() <= World.ARENA_R:
		Game.arena_timer = -1.0
		return
	var prev := Game.arena_timer
	Game.arena_timer = maxf(Game.arena_timer, 0.0) + delta
	var grace := Game.balance.arena_grace_time
	if Game.arena_timer > grace:
		# trừ máu theo từng giây (mỗi lần 1 phát trúng) để không dồn hiệu ứng mỗi khung hình
		if floori(Game.arena_timer - grace) != floori(maxf(prev, grace) - grace) or prev <= grace:
			player.damage(Game.balance.arena_damage_per_sec, pos + Vector3(randf_range(-6, 6), randf_range(-3, 3), randf_range(-6, 6)))


func _spawn_wave() -> void:
	if Game.game_mode == Game.GameMode.TEAM:
		_spawn_team_wave()
		return
	Game.wave += 1
	var n := mini(Game.balance.enemies_in_wave(Game.wave), max_enemies_per_wave)
	var pp := player.position
	var base := randf() * TAU
	for i in n:
		var a := base + (i - n * 0.5) * 0.18
		var d := randf_range(1500.0, 2100.0) + i * 150.0   # đến lần lượt, không ập vào cùng lúc
		var pos := Vector3(pp.x + sin(a) * d, 0.0, pp.z + cos(a) * d)
		pos.y = maxf(Game.ground_h(pos.x, pos.z) + 250.0, maxf(pp.y, 350.0) + randf_range(-50.0, 250.0))
		var dir := Vector3(pp.x - pos.x, 0.0, pp.z - pos.z).normalized()
		var e: Enemy = ENEMY_SCENE.instantiate()
		(e.get_node("Visual") as PlaneVisual).model_id = PlaneCatalog.random_enemy(Game.wave)
		enemies_root.add_child(e)
		e.setup(pos, dir)
	Game.show_message("ĐỢT %d: %d MÁY BAY ĐỊCH ĐANG TỚI!" % [Game.wave, n], "Xem radar ở góc dưới bên phải", 3.5)
	Game.wave_started.emit(Game.wave, n)


## Chế độ đồng đội: địch Luftwaffe tới từ phía quân Đức (-X) của chiến trường, đồng minh được bổ sung đủ số.
func _spawn_team_wave() -> void:
	Game.wave += 1
	var B := Game.balance
	_spawn_allies(B.team_allies_in_wave(Game.wave))
	var n := B.team_enemies_in_wave(Game.wave)
	var c := _front_center()
	for i in n:
		var pos := Vector3(c.x - 1300.0 - randf_range(0.0, 400.0) - (i / 3) * 120.0,
			c.y + randf_range(350.0, 650.0), c.z + (i % 3 - 1) * 180.0 + randf_range(-60.0, 60.0))
		var e: Enemy = ENEMY_SCENE.instantiate()
		(e.get_node("Visual") as PlaneVisual).model_id = PlaneCatalog.random_enemy(Game.wave)
		enemies_root.add_child(e)
		e.setup(pos, Vector3(1, 0, 0))
	Game.show_message("ĐỢT %d: %d MÁY BAY ĐỊCH ĐANG TỚI!" % [Game.wave, n], "Bạn có %d đồng đội — xem radar" % Game.active_allies(), 3.5)
	Game.wave_started.emit(Game.wave, n)


func _on_player_crashed(reason: Player.CrashReason) -> void:
	_over_reason = reason
	_dead_t = 3.2
	Game.state = Game.State.DEAD


func _end_game() -> void:
	Game.state = Game.State.OVER
	var new_best := Game.save_best()
	var titles := {
		Player.CrashReason.SHOT: "MÁY BAY BỊ BẮN HẠ",
		Player.CrashReason.COLLISION: "VA CHẠM TRÊN KHÔNG",
		Player.CrashReason.WATER: "RƠI XUỐNG NƯỚC",
		Player.CrashReason.GROUND: "RƠI MÁY BAY",
	}
	var text := "Kỷ lục mới!" if new_best else ""   # điểm, số máy bay hạ, đợt: UI tự lấy từ Game
	ui.show_game_over(titles.get(_over_reason, "KẾT THÚC"), text)


func set_paused(on: bool) -> void:
	if on and Game.state == Game.State.PLAY:
		Game.state = Game.State.PAUSE
		get_tree().paused = true
		ui.show_screen(UI.Screen.PAUSE)
	elif not on and Game.state == Game.State.PAUSE:
		Game.state = Game.State.PLAY
		get_tree().paused = false
		ui.show_screen(UI.Screen.HUD)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if Game.state == Game.State.PLAY:
			set_paused(true)
		elif Game.state == Game.State.PAUSE:
			set_paused(false)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mute"):
		Game.sfx.toggle_mute()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and Game.state == Game.State.PLAY:
		set_paused(true)
