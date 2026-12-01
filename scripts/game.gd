extends Node
## Autoload "Game": trạng thái toàn cục, điểm số và tham chiếu giữa các hệ thống.
## Truy cập từ bất kỳ script nào: Game.player, Game.world, Game.show_message(...)

enum State { MENU, PLAY, PAUSE, DEAD, OVER }
enum StartMode { RUNWAY, AIR }   ## cất cánh từ đường băng / bắt đầu trên không

signal message(text: String, sub: String, duration: float)

const BULLET_SPEED := 560.0
const SAVE_PATH := "user://skyaces.cfg"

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
var cam_shake := 0.0
var hit_marker := 0.0


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best = int(cfg.get_value("score", "best", 0))


func _process(delta: float) -> void:
	hit_marker = maxf(0.0, hit_marker - delta)


## Lưu kỷ lục; trả về true nếu là kỷ lục mới.
func save_best() -> bool:
	if score <= best:
		return false
	best = score
	var cfg := ConfigFile.new()
	cfg.set_value("score", "best", best)
	cfg.save(SAVE_PATH)
	return true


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
