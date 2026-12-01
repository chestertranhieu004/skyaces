class_name CameraRig
extends Camera3D
## Camera: bám đuôi / buồng lái / xa (phím C), nhìn sau (V), giữ chuột phải để nhìn quanh.
## Khi ngắm bằng chuột, camera (cả buồng lái) đặt theo hướng ngắm thay vì theo thân máy bay.
## Xoay quanh máy bay ở menu và quanh xác máy bay khi rơi.

enum Mode { CHASE, COCKPIT, FAR }

const COCKPIT_TILT := deg_to_rad(-8.0)   ## cúi nhìn nhẹ trong buồng lái để thấy hàng đồng hồ

## Buồng lái + ngắm chuột: 1 = chân trời luôn thẳng (giống camera bám đuôi), 0 = nghiêng theo cánh máy bay.
@export_range(0.0, 1.0) var cockpit_horizon_lock := 1.0

var mode: Mode = Mode.CHASE
var look_yaw := 0.0
var look_pitch := 0.0
var dragging := false

var _pos := Vector3.ZERO
var _up := Vector3.UP
var _orbit := 0.0


func _enter_tree() -> void:
	Game.camera = self


func _ready() -> void:
	process_priority = 100   # chạy sau máy bay


func snap() -> void:
	var p := Game.player
	_pos = p.position + p.basis * Vector3(0, 4, -15)
	_up = Vector3.UP


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera") and Game.state == Game.State.PLAY:
		mode = ((mode + 1) % 3) as Mode
	if event.is_action("free_look") and not event.is_echo():
		dragging = event.is_pressed()
	elif event is InputEventMouseMotion and dragging and Game.state == Game.State.PLAY:
		look_yaw = clampf(look_yaw - event.screen_relative.x * 0.006, -PI, PI)
		look_pitch = clampf(look_pitch - event.screen_relative.y * 0.006, -1.2, 1.2)


func _process(delta: float) -> void:
	var p := Game.player
	if p == null:
		return
	var ppos := p.position
	var b := p.basis
	if not dragging:
		look_yaw *= exp(-delta * 4.0)
		look_pitch *= exp(-delta * 4.0)
	var ly := PI if Input.is_action_pressed("look_back") else look_yaw
	p.visual.set_cockpit_view(mode == Mode.COCKPIT and Game.state != Game.State.MENU and p.alive)

	if Game.state == Game.State.MENU:
		_orbit += delta * 0.12
		fov = 50.0
		global_position = ppos + Vector3(sin(_orbit) * 13.0, 2.5, cos(_orbit) * 13.0)
		look_at(ppos + Vector3(0, 0.3, 0), Vector3.UP)
		return

	if not p.alive:
		_orbit += delta * 0.25
		var target := ppos + Vector3(sin(_orbit) * 45.0, 22.0, cos(_orbit) * 45.0)
		target.y = maxf(target.y, Game.ground_h(target.x, target.z) + 5.0)
		global_position = global_position.lerp(target, minf(1.0, delta * 2.0))
		look_at(ppos, Vector3.UP)
		return

	if mode == Mode.COCKPIT:
		fov = lerpf(fov, 75.0, minf(1.0, delta * 5.0))
		# Ngắm bằng chuột: đầu phi công nhìn theo hướng ngắm, giữ chân trời thẳng như camera
		# bám đuôi, để di chuột ở hai góc nhìn cho cùng một cảm giác (máy bay đuổi theo tâm ngắm).
		if Game.aim != null and Game.aim.is_active():
			var level: Basis = Game.aim.frame()
			if cockpit_horizon_lock < 0.999:
				var z := level.z
				var x := b.y.cross(z)
				if x.length_squared() > 1e-4:
					x = x.normalized()
					level = Basis(x, z.cross(x), z).slerp(level, cockpit_horizon_lock)
			b = level
		var cb := b * Basis(Vector3.UP, PI + ly) * Basis(Vector3.RIGHT, look_pitch + COCKPIT_TILT)
		var eye := Player.COCKPIT_EYE
		if p.visual.cockpit:
			eye = p.visual.cockpit.eye
			p.visual.cockpit.update_from(p, delta)
		global_transform = Transform3D(cb, p.transform * eye)
	else:
		var far := mode == Mode.FAR
		var aiming := Game.aim != null and Game.aim.is_active()
		if aiming:
			b = Game.aim.frame()
		var tfov := 55.0 if far else 65.0 + clampf((p.speed - 40.0) * 0.3, 0.0, 8.0)
		fov = lerpf(fov, tfov, minf(1.0, delta * 3.0))
		var off := Vector3(0, 6.0 if far else 3.0, -30.0 if far else -13.0)
		off = off.rotated(Vector3.RIGHT, -look_pitch * 0.8).rotated(Vector3.UP, ly)
		var target := ppos + b * off
		_pos += p.vel * delta
		_pos = _pos.lerp(target, 1.0 - exp(-delta * (4.0 if far else 7.0)))
		_pos.y = maxf(_pos.y, Game.ground_h(_pos.x, _pos.z) + 1.2)
		_up = _up.lerp(Vector3.UP if aiming else b.y, 1.0 - exp(-delta * 4.0)).normalized()
		global_position = _pos
		var look := ppos
		if absf(ly) < 0.05 and absf(look_pitch) < 0.05:
			look = ppos + b * Vector3(0, 0.8, 22)
		if not global_position.is_equal_approx(look):
			look_at(look, _up)

	var sh := maxf(Game.cam_shake, 0.04 if p.stalled else 0.0)
	if sh > 0.001:
		global_position += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * sh * 0.4
	Game.cam_shake *= exp(-delta * 5.0)
