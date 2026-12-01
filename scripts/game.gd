extends Node
## Autoload "Game": trạng thái toàn cục, điểm số và tham chiếu giữa các hệ thống.
## Truy cập từ bất kỳ script nào: Game.player, Game.world, Game.show_message(...)

enum State { MENU, PLAY, PAUSE, DEAD, OVER }
enum StartMode { RUNWAY, AIR }   ## cất cánh từ đường băng / bắt đầu trên không
enum Quality { LOW, MEDIUM, HIGH }
const QUALITY_NAMES := ["THẤP", "TRUNG BÌNH", "CAO"]

signal message(text: String, sub: String, duration: float)
signal enemy_hit(enemy: Enemy)           ## đạn người chơi trúng máy bay địch (còn đang bay)
signal enemy_killed(enemy: Enemy)        ## máy bay địch bị bắn hạ
signal wave_started(wave: int, count: int)
signal wave_cleared(wave: int)
signal quality_changed(quality: Quality)
signal settings_changed                 ## âm lượng / độ nhạy chuột / đảo trục Y

const BULLET_SPEED := 560.0
const SAVE_PATH := "user://skyaces.cfg"

var balance: GameBalance = preload("res://data/game_balance.tres")

var state: State = State.MENU
var world: World
var player: Player
var effects: Effects
var bullets: Bullets
var sfx: Sfx
var camera: CameraRig
var aim: MouseAim
var enemies: Array[Enemy] = []

var score := 0
var wave := 0
var kills := 0
var best := 0
var quality: Quality = Quality.HIGH
var master_volume := 0.8      ## 0..1
var mouse_sens := 1.0         ## hệ số nhân độ nhạy chuột (0.25..3)
var invert_y := false
var arena_timer := -1.0       ## giây đã ở ngoài vùng chiến sự (-1 = đang ở trong)
var cam_shake := 0.0
var hit_marker := 0.0


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = int(cfg.get_value("score", "best", 0))
		quality = clampi(int(cfg.get_value("settings", "quality", Quality.HIGH)), 0, 2) as Quality
		master_volume = clampf(float(cfg.get_value("settings", "master_volume", master_volume)), 0.0, 1.0)
		mouse_sens = clampf(float(cfg.get_value("settings", "mouse_sens", mouse_sens)), 0.25, 3.0)
		invert_y = bool(cfg.get_value("settings", "invert_y", invert_y))
	_apply_volume()
	enemy_hit.connect(_on_enemy_hit)
	enemy_killed.connect(_on_enemy_killed)


## Đặt lại điểm / đợt / số máy bay hạ cho trận mới.
func reset_match() -> void:
	score = 0
	wave = 0
	kills = 0


func _on_enemy_hit(_enemy: Enemy) -> void:
	score += balance.score_per_hit
	hit_marker = 0.15


func _on_enemy_killed(_enemy: Enemy) -> void:
	var pts := balance.score_per_kill_per_wave * wave
	score += pts
	kills += 1
	show_message("ĐÃ HẠ 1 MÁY BAY ĐỊCH!", "+%d điểm" % pts, 2.0)


func _process(delta: float) -> void:
	hit_marker = maxf(0.0, hit_marker - delta)


## Lưu kỷ lục; trả về true nếu là kỷ lục mới.
func save_best() -> bool:
	if score <= best:
		return false
	best = score
	_save_cfg()
	return true


## Đổi chất lượng đồ hoạ, lưu lại và báo cho Main áp dụng.
func set_quality(q: Quality) -> void:
	quality = q
	_save_cfg()
	quality_changed.emit(q)


## Đổi cài đặt người chơi (giá trị nào truyền null thì giữ nguyên), áp dụng và lưu.
func set_settings(volume: Variant = null, sens: Variant = null, inv_y: Variant = null) -> void:
	if volume != null:
		master_volume = clampf(volume, 0.0, 1.0)
	if sens != null:
		mouse_sens = clampf(sens, 0.25, 3.0)
	if inv_y != null:
		invert_y = inv_y
	_apply_volume()
	_save_cfg()
	settings_changed.emit()


func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_volume, 0.0001)))


func cycle_quality() -> void:
	set_quality(((quality + 1) % 3) as Quality)


func _save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("score", "best", best)
	cfg.set_value("settings", "quality", int(quality))
	cfg.set_value("settings", "master_volume", master_volume)
	cfg.set_value("settings", "mouse_sens", mouse_sens)
	cfg.set_value("settings", "invert_y", invert_y)
	cfg.save(SAVE_PATH)


func terrain_h(x: float, z: float) -> float:
	return world.terrain_h(x, z) if world else 0.0


## Độ cao bề mặt (mặt nước = 0).
func ground_h(x: float, z: float) -> float:
	return maxf(0.0, terrain_h(x, z))


func show_message(text: String, sub := "", duration := 3.0) -> void:
	message.emit(text, sub, duration)


func shake(amount: float) -> void:
	cam_shake = maxf(cam_shake, amount)


## Số máy bay địch còn đang bay (chưa bị bắn rơi).
func active_enemies() -> int:
	var n := 0
	for e in enemies:
		if is_instance_valid(e) and not e.falling:
			n += 1
	return n
