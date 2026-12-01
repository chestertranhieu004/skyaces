class_name Player
extends Node3D
## Máy bay người chơi: vật lý bay (lực đẩy, lực nâng theo góc tấn, lực cản, thất tốc),
## lăn bánh / cất hạ cánh với càng đuôi, hai khẩu súng máy có quá nhiệt.

enum CrashReason { SHOT, COLLISION, WATER, GROUND }

signal crashed(reason: CrashReason)

# --- thông số khí động học (Sopwith Camel, đơn vị SI) ---
@export var mass := 660.0
@export var wing_area := 21.5
@export var max_thrust := 2700.0
@export var cl0 := 0.25
@export var cl_slope := 4.8
@export var stall_aoa := 0.27
@export var cd0 := 0.034
@export var k_induced := 0.07
@export_group("Điều khiển")
@export var pitch_rate := 1.05
@export var roll_rate := 2.6
@export var yaw_rate := 0.7
@export_subgroup("Lái tự động (ngắm chuột)")
@export var aim_bank_gain := 6.0            ## độ liệng mong muốn / rad lệch hướng
@export var aim_max_bank := deg_to_rad(70.0)
@export var aim_roll_gain := 2.0
@export var aim_roll_damp := 0.45           ## giảm chấn theo tốc độ lăn (rad/s)
@export_group("Súng")
@export var fire_interval := 0.065
@export var damage_per_hit := 9.0

const G := 9.81
const RHO := 1.2
const MUZZLES := [Vector3(0.12, 0.6, 1.45), Vector3(-0.12, 0.6, 1.45)]
const COCKPIT_EYE := Vector3(0, 1.0, -0.68)

@onready var visual: PlaneVisual = $Visual

var vel := Vector3.ZERO
var w := Vector3.ZERO              ## vận tốc góc (hệ toạ độ máy bay)
var throttle := 0.0
var health := 100.0
var heat := 0.0
var jammed := false
var on_ground := true
var alive := true
var engine_out := false
var repairing := false
var aoa := 0.0
var speed := 0.0
var gforce := 1.0
var stalled := false
var flash := 0.0                   ## hiệu ứng đỏ màn hình khi trúng đạn
var gear_h := 0.5
var hit_center_local := Vector3.ZERO

var c_p := 0.0
var c_r := 0.0
var c_y := 0.0
var _rpm := 0.0
var _fire_cd := 0.0
var _gun := 0
var _wobble := 0.0
var _smoke: GPUParticles3D
var _fire: GPUParticles3D


func _ready() -> void:
	Game.player = self
	gear_h = -visual.bounds.position.y
	hit_center_local = visual.bounds.get_center()
	_smoke = Game.effects.make_trail(self, Vector3(0, 0.3, 1.4), "smoke")
	_fire = Game.effects.make_trail(self, Vector3(0, 0.3, 1.4), "fire")


func lift_coef(a: float) -> float:
	if a > stall_aoa:
		return maxf(0.35, cl0 + cl_slope * stall_aoa - (a - stall_aoa) * 3.2)
	if a < -stall_aoa:
		return minf(-0.3, cl0 - cl_slope * stall_aoa + (-stall_aoa - a) * 3.2)
	return cl0 + cl_slope * a


func hit_center() -> Vector3:
	return transform * hit_center_local


func forward() -> Vector3:
	return basis.z


func reset(mode: Game.StartMode) -> void:
	visible = true
	vel = Vector3.ZERO
	w = Vector3.ZERO
	health = 100.0
	heat = 0.0
	jammed = false
	alive = true
	engine_out = false
	gforce = 1.0
	c_p = 0.0
	c_r = 0.0
	c_y = 0.0
	_rpm = 0.0
	flash = 0.0
	_smoke.emitting = false
	_fire.emitting = false
	if mode == Game.StartMode.RUNWAY:
		position = Vector3(0, World.FIELD_H + gear_h, -World.RUNWAY_LEN * 0.5 + 25.0)
		basis = Basis.from_euler(Vector3(deg_to_rad(-10.0), 0, 0))
		throttle = 0.0
		on_ground = true
	else:
		position = Vector3(0, 650, -900)
		basis = Basis.IDENTITY
		vel = Vector3(0, 0, 46)
		throttle = 0.75
		on_ground = false
	speed = vel.length()
	if Game.aim:
		Game.aim.reset(basis.z)


func _unhandled_input(event: InputEvent) -> void:
	if Game.state != Game.State.PLAY or engine_out:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			throttle = minf(1.0, throttle + 0.05)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			throttle = maxf(0.0, throttle - 0.05)


func _process(delta: float) -> void:
	if Game.state == Game.State.MENU:
		visual.animate(0.0, 0.0, delta)
		return
	if Game.state != Game.State.PLAY or not alive:
		return
	_read_input(delta)
	var n := maxi(1, ceili(delta / 0.008))
	var h := delta / n
	for i in n:
		_step_flight(h)
		_ground_contact(h)
		if not alive:
			return
	_guns(delta)
	_damage_fx(delta)
	repairing = on_ground and speed < 2.0 and Vector2(position.x, position.z).length() < Game.balance.repair_radius and health < 100.0 and not engine_out
	if repairing:
		health = minf(100.0, health + delta * Game.balance.repair_rate)
	flash = maxf(0.0, flash - delta)
	_rpm = lerpf(_rpm, 0.0 if engine_out else 6.0 + throttle * 60.0, minf(1.0, delta * 2.0))
	visual.animate(_rpm, -c_y * 0.45, delta)
	Game.sfx.set_engine(throttle, speed, not engine_out)


func _read_input(dt: float) -> void:
	var ip := Input.get_axis("pitch_down", "pitch_up")
	var ir := Input.get_axis("roll_left", "roll_right")
	var iy := Input.get_axis("yaw_left", "yaw_right")
	if Game.aim and Game.aim.is_active():
		# phím bấm ghi đè lái tự động trên từng trục
		var ai := _aim_commands()
		if absf(ip) < 0.05:
			ip = ai.x
		if absf(ir) < 0.05:
			ir = ai.y
		if absf(iy) < 0.05:
			iy = ai.z
	if engine_out:
		ip *= 0.35
		ir *= 0.35
		iy *= 0.35
		throttle = maxf(0.0, throttle - dt)
	else:
		var t := Input.get_action_strength("throttle_up") - Input.get_action_strength("throttle_down")
		throttle = clampf(throttle + t * dt * 0.6, 0.0, 1.0)
	c_p = move_toward(c_p, ip, dt * 4.0)
	c_r = move_toward(c_r, ir, dt * 5.0)
	c_y = move_toward(c_y, iy, dt * 4.0)


## Lái tự động theo hướng ngắm chuột. Trả về (chúi/ngóc, lăn, hướng) trong [-1, 1].
func _aim_commands() -> Vector3:
	var d: Vector3 = basis.transposed() * Game.aim.direction()
	var right := -d.x            # cánh phải là -X
	var up := d.y
	var fwd := d.z
	if on_ground:
		var steer := clampf(atan2(right, maxf(fwd, 0.1)) * 3.0, -1.0, 1.0)
		var lift_off := clampf(atan2(up, maxf(fwd, 0.1)) * 3.0, 0.0, 1.0) if speed > 24.0 else 0.0
		return Vector3(lift_off, 0.0, steer)
	var off := atan2(Vector2(right, up).length(), fwd)        # góc lệch giữa mũi và hướng ngắm
	var lu := basis.transposed() * Vector3.UP
	var bank := atan2(lu.x, lu.y)                               # >0: đang nghiêng phải
	# Gần mũi: giữ một góc liệng ổn định tỉ lệ với độ lệch hướng (rẽ phối hợp), thay vì
	# lật qua lại giữa "cân bằng cánh" và "lăn về mục tiêu" (gây lắc khi kéo chuột rẽ đều).
	var nose := basis.z
	var aim_dir: Vector3 = Game.aim.direction()
	var horiz := Vector2(nose.x, nose.z).length()
	var heading_err := wrapf(atan2(aim_dir.x, aim_dir.z) - atan2(nose.x, nose.z), -PI, PI)   # >0: mục tiêu bên trái
	var bank_des := clampf(-heading_err * aim_bank_gain, -aim_max_bank, aim_max_bank)
	var near_err := bank_des - bank
	# Xa mũi (hoặc mũi gần thẳng đứng): lăn về phía mục tiêu, không lộn ngửa
	var roll_to_target := atan2(right, absf(up) + 0.05)
	var far := maxf(smoothstep(0.3, 0.7, off), 1.0 - smoothstep(0.25, 0.5, horiz))
	var roll_err := lerpf(near_err, roll_to_target, far)
	# P + giảm chấn theo tốc độ lăn hiện tại để không vọt lố rồi lắc ngược lại
	var roll := clampf(roll_err * aim_roll_gain - w.z * aim_roll_damp, -1.0, 1.0)
	var pitch := clampf(atan2(up, maxf(fwd, 0.0) + 0.001) * 3.0, -1.0, 1.0)
	var yaw := clampf(atan2(right, maxf(fwd, 0.05)) * 4.0, -1.0, 1.0) * (1.0 - 0.7 * far)
	# chống thất tốc: không kéo thêm khi góc tấn gần giới hạn
	if pitch > 0.0 and aoa > stall_aoa * 0.8:
		pitch *= clampf((stall_aoa - aoa) / (stall_aoa * 0.2), 0.0, 1.0)
	return Vector3(pitch, roll, yaw)


func _step_flight(dt: float) -> void:
	var b := basis
	var f := b.z
	var u := b.y
	var r := -b.x
	var lv := b.transposed() * vel
	speed = vel.length()
	var a := 0.0
	var beta := 0.0
	if speed > 3.0:
		var fz := maxf(lv.z, 0.5)
		a = atan2(-lv.y, fz)
		beta = atan2(lv.x, fz)
	var qs := 0.5 * RHO * speed * speed * wing_area
	var cl := lift_coef(a)
	var st := absf(a) > stall_aoa and speed > 3.0
	var force := Vector3(0, -mass * G, 0)
	var thrust := 0.0 if engine_out else throttle * max_thrust * clampf(1.1 - maxf(0.0, lv.z) / 115.0, 0.15, 1.1)
	force += f * thrust
	var aero_up := 0.0
	if speed > 0.5:
		var vd := vel / speed
		var ld := r.cross(vd).normalized()
		var lift := qs * cl * (0.95 if on_ground else 1.0)
		force += ld * lift
		var cd := cd0 + k_induced * cl * cl + (0.22 if st else 0.0) + absf(beta) * 0.35 + (0.012 if health < 35.0 else 0.0)
		force -= vd * qs * cd
		force += r * qs * 0.55 * beta
		aero_up = ld.dot(u) * lift
	vel += force * (dt / mass)
	position += vel * dt
	gforce = lerpf(gforce, aero_up / (mass * G), minf(1.0, dt * 4.0))

	# chuyển động quay: điều khiển + ổn định khí động (mũi tự hướng theo vận tốc)
	var eff := clampf(speed / 38.0, 0.06, 1.25)
	var stab := clampf(speed / 40.0, 0.0, 1.4)
	var tx := -c_p * pitch_rate * eff + (a - 0.03) * 3.4 * stab
	var ty := -c_y * yaw_rate * eff + beta * 2.6 * stab
	var tz := c_r * roll_rate * eff
	if st and not on_ground:
		_wobble += dt
		tz += sin(_wobble * 2.1) * 1.4
		tx += 0.4
	var k := 1.0 - exp(-dt * 5.0)
	w += (Vector3(tx, ty, tz) - w) * k
	var ang := w.length() * dt
	if ang > 1e-7:
		basis = (basis * Basis(w.normalized(), ang)).orthonormalized()
	aoa = a
	stalled = st and not on_ground


func _ground_contact(dt: float) -> void:
	var th := Game.terrain_h(position.x, position.z)
	var floor_h := maxf(th, 0.0)
	if position.y - gear_h > floor_h + 0.03:
		on_ground = false
		return
	var e := basis.get_euler(EULER_ORDER_YXZ)
	var vs := vel.y
	var sl := Vector2(Game.terrain_h(position.x + 4.0, position.z) - th, Game.terrain_h(position.x, position.z + 4.0) - th).length() / 4.0
	if th < 0.4 or vs < -6.5 or absf(e.z) > deg_to_rad(28.0) or e.x > deg_to_rad(16.0) or sl > 0.3 or speed > 55.0 or health <= 0.0:
		crash(CrashReason.WATER if th < 0.4 else CrashReason.GROUND)
		return
	if not on_ground and vs < -2.5:
		Game.shake(0.25)
	on_ground = true
	position.y = floor_h + gear_h
	if vel.y < 0.0:
		vel.y = 0.0
	# ma sát lăn & bám ngang
	var fx := sin(e.y)
	var fz := cos(e.y)
	var fs := vel.x * fx + vel.z * fz
	var lx := vel.x - fx * fs
	var lz := vel.z - fz * fs
	var kl := minf(1.0, dt * 8.0)
	var decel := (0.45 + (4.5 if Input.is_action_pressed("brake") else 0.0)) * dt
	fs = signf(fs) * maxf(0.0, absf(fs) - decel)
	vel.x = fx * fs + lx * (1.0 - kl)
	vel.z = fz * fs + lz * (1.0 - kl)
	# càng đuôi: đuôi chạm đất khi chạy chậm
	e.z *= 1.0 - minf(1.0, dt * 8.0)
	if speed < 16.0:
		e.x = lerpf(e.x, deg_to_rad(-10.0), minf(1.0, dt * 3.0))
	e.x = clampf(e.x, deg_to_rad(-12.0), deg_to_rad(3.0))
	e.y -= c_y * 0.9 * dt * clampf(absf(fs) / 4.0, 0.0, 1.0)
	basis = Basis.from_euler(e, EULER_ORDER_YXZ)
	w.z *= 0.3


func _guns(dt: float) -> void:
	_fire_cd -= dt
	heat = maxf(0.0, heat - dt * (0.22 if jammed else 0.16))
	if jammed and heat < 0.35:
		jammed = false
		Game.show_message("SÚNG ĐÃ NGUỘI", "", 1.2)
	if Input.is_action_pressed("fire") and not jammed and not engine_out:
		while _fire_cd <= 0.0:
			_fire_cd += fire_interval
			heat += fire_interval / 5.5 + fire_interval * 0.16
			if heat >= 1.0:
				jammed = true
				Game.show_message("SÚNG QUÁ NHIỆT!", "Ngừng bắn để làm nguội", 1.8)
				break
			_gun ^= 1
			var origin: Vector3 = transform * (MUZZLES[_gun] as Vector3)
			var dir := (basis * Vector3(randf_range(-0.004, 0.004), randf_range(-0.004, 0.004), 1.0)).normalized()
			Game.bullets.fire(origin, dir, vel, 0)
			Game.sfx.gun(0.8)
	else:
		_fire_cd = maxf(_fire_cd, 0.0)


func _damage_fx(_dt: float) -> void:
	_smoke.emitting = health < 45.0
	_fire.emitting = engine_out


func damage(amount: float, at: Vector3) -> void:
	if not alive:
		return
	health = maxf(0.0, health - amount)
	flash = 0.35
	Game.shake(0.15)
	Game.sfx.hit()
	Game.effects.sparks(at)
	if health <= 0.0 and not engine_out:
		engine_out = true
		Game.show_message("ĐỘNG CƠ BỐC CHÁY!", "Không thể cứu vãn — máy bay đang rơi", 4.0)


func crash(reason: CrashReason) -> void:
	if not alive:
		return
	alive = false
	Game.effects.explosion(position, 1.4, reason == CrashReason.WATER)
	visible = false
	_smoke.emitting = false
	_fire.emitting = false
	Game.sfx.set_engine(0.0, 0.0, false)
	crashed.emit(CrashReason.SHOT if health <= 0.0 else reason)


## Tốc độ quay cánh quạt hiện tại (rad/s), dùng cho đồng hồ vòng tua trong buồng lái.
func rpm_rad() -> float:
	return _rpm
