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
	apply_quality(Game.quality)
	go_to_menu()


## Áp dụng mức chất lượng đồ hoạ (GPU yếu: chọn THẤP).
func apply_quality(q: Game.Quality) -> void:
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
	Game.state = Game.State.PLAY
	Game.camera.snap()
	ui.show_screen(UI.Screen.HUD)
	if mode == Game.StartMode.RUNWAY:
		Game.show_message("TĂNG GA (R) VÀ CẤT CÁNH!", "Máy bay địch sẽ xuất hiện sau ít phút", 4.0)
	else:
		Game.show_message("CHUẨN BỊ CHIẾN ĐẤU!", "", 3.0)


func _clear_world() -> void:
	for e in Game.enemies.duplicate():
		e.remove()
	Game.enemies.clear()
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
	Game.wave += 1
	var n := mini(1 + Game.wave, max_enemies_per_wave)
	var pp := player.position
	var base := randf() * TAU
	for i in n:
		var a := base + (i - n * 0.5) * 0.18
		var d := randf_range(1500.0, 2100.0)
		var pos := Vector3(pp.x + sin(a) * d, 0.0, pp.z + cos(a) * d)
		pos.y = maxf(Game.ground_h(pos.x, pos.z) + 250.0, maxf(pp.y, 350.0) + randf_range(-50.0, 250.0))
		var dir := Vector3(pp.x - pos.x, 0.0, pp.z - pos.z).normalized()
		var e: Enemy = ENEMY_SCENE.instantiate()
		enemies_root.add_child(e)
		e.setup(pos, dir)
	Game.show_message("ĐỢT %d: %d MÁY BAY ĐỊCH ĐANG TỚI!" % [Game.wave, n], "Xem radar ở góc dưới bên phải", 3.5)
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
