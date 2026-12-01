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
var cam_shake := 0.0
var hit_marker := 0.0


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = int(cfg.get_value("score", "best", 0))
		quality = clampi(int(cfg.get_value("settings", "quality", Quality.HIGH)), 0, 2) as Quality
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


func cycle_quality() -> void:
	set_quality(((quality + 1) % 3) as Quality)


func _save_cfg() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("score", "best", best)
	cfg.set_value("settings", "quality", int(quality))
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
