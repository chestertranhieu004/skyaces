class_name MouseAim
extends Node
## Ngắm bằng chuột (mouse-aim): giữ một hướng ngắm trong không gian thế giới.
## Di chuột để xoay hướng ngắm; Player tự lái theo hướng này, Camera bám theo nó.
## Phím T bật/tắt; giữ chuột phải để nhìn quanh (khi đó hướng ngắm đứng yên).

@export var enabled := true
@export_range(0.0005, 0.01, 0.0001) var sensitivity := 0.0022   ## rad mỗi pixel chuột
@export_range(10.0, 89.0) var max_pitch_deg := 85.0

var aim_yaw := 0.0     ## 0 = +Z (Bắc); dương = quay sang trái (+X)
var aim_pitch := 0.0   ## dương = ngẩng lên


func _enter_tree() -> void:
	Game.aim = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_actions()


## Đang điều khiển bằng chuột (đang bay và đã bật).
func is_active() -> bool:
	return enabled and Game.state == Game.State.PLAY


func direction() -> Vector3:
	var cp := cos(aim_pitch)
	return Vector3(sin(aim_yaw) * cp, sin(aim_pitch), cos(aim_yaw) * cp)


## Khung toạ độ của hướng ngắm (Z = hướng ngắm, Y gần với trục thẳng đứng).
func frame() -> Basis:
	var z := direction()
	var x := Vector3.UP.cross(z).normalized()
	return Basis(x, z.cross(x), z)


## Đặt hướng ngắm trùng với hướng `dir` (vd. mũi máy bay khi bắt đầu).
func reset(dir: Vector3) -> void:
	var d := dir.normalized()
	aim_yaw = atan2(d.x, d.z)
	aim_pitch = clampf(asin(clampf(d.y, -1.0, 1.0)), -deg_to_rad(max_pitch_deg), deg_to_rad(max_pitch_deg))


func _process(_delta: float) -> void:
	var want := Input.MOUSE_MODE_CAPTURED if is_active() else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != want:
		Input.mouse_mode = want


func _unhandled_input(event: InputEvent) -> void:
	if Game.state != Game.State.PLAY:
		return
	if event.is_action_pressed("toggle_mouse_aim"):
		enabled = not enabled
		if enabled and Game.player:
			reset(Game.player.basis.z)
		Game.show_message("NGẮM BẰNG CHUỘT: " + ("BẬT" if enabled else "TẮT"), "" if enabled else "Điều khiển bằng bàn phím / tay cầm", 1.5)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and enabled and not Input.is_action_pressed("free_look"):
		var rel: Vector2 = event.screen_relative   # pixel màn hình thật, không phụ thuộc co giãn UI
		var s := sensitivity * Game.mouse_sens
		aim_yaw = wrapf(aim_yaw - rel.x * s, -PI, PI)
		var lim := deg_to_rad(max_pitch_deg)
		aim_pitch = clampf(aim_pitch - rel.y * s * (-1.0 if Game.invert_y else 1.0), -lim, lim)


## Dự phòng: thêm các action nếu Input Map trong project.godot chưa có.
func _ensure_actions() -> void:
	_add_mouse_action("fire", MOUSE_BUTTON_LEFT)
	_add_mouse_action("free_look", MOUSE_BUTTON_RIGHT)
	if not InputMap.has_action("toggle_mouse_aim"):
		InputMap.add_action("toggle_mouse_aim")
		var k := InputEventKey.new()
		k.physical_keycode = KEY_T
		InputMap.action_add_event("toggle_mouse_aim", k)


func _add_mouse_action(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for ev in InputMap.action_get_events(action):
		if ev is InputEventMouseButton and ev.button_index == button:
			return
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	InputMap.action_add_event(action, mb)
