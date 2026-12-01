class_name Enemy
extends Node3D
## Máy bay địch: AI truy đuổi có đón đầu, né khi bị bám đuôi, tránh địa hình.
## Bay theo mô hình động học đơn giản (tốc độ + giới hạn tốc độ quay).

@onready var visual: PlaneVisual = $Visual

var fwd := Vector3(0, 0, 1)
var speed := 46.0
var vel := Vector3.ZERO
var bank := 0.0
var health := 100.0
var falling := false
var dead := false
var skill := 0.5
var hit_center_local := Vector3.ZERO

enum AIState { ATTACK, EVADE, EXTEND }

var _state := AIState.ATTACK
var _state_t := 0.0
var _evade_dir := Vector3.ZERO
var _fire_cd := 0.0
var _gun_heat := 0.0
var _spin := 0.0
var _fall_t := 0.0
var _yaw_rate := 0.0
var _smoke: GPUParticles3D
var _fire: GPUParticles3D


func setup(pos: Vector3, dir: Vector3) -> void:
	position = pos
	fwd = dir.normalized()
	vel = fwd * speed
	skill = minf(1.0, 0.25 + Game.wave * 0.1)
	hit_center_local = visual.bounds.get_center()
	_smoke = Game.effects.make_trail(self, Vector3(0, 0.3, 0.8), "smoke")
	_fire = Game.effects.make_trail(self, Vector3(0, 0.3, 0.8), "fire")
	_orient()
	Game.enemies.append(self)


func hit_center() -> Vector3:
	return transform * hit_center_local


func _orient() -> void:
	var z := fwd
	var x := Vector3.UP.cross(z)
	if x.length_squared() < 1e-5:
		x = Vector3.RIGHT
	x = x.normalized()
	var y := z.cross(x)
	basis = Basis(x, y, z) * Basis(Vector3(0, 0, 1), bank)


func hit(dmg: float, at: Vector3) -> void:
	health -= dmg
	if falling:
		return
	Game.sfx.hit()
	Game.effects.sparks(at)
	Game.score += 10
	Game.hit_marker = 0.15
	if _state == AIState.ATTACK and randf() < 0.3 * skill:
		_start_evade()
	if health <= 0.0:
		falling = true
		_spin = randf_range(1.5, 3.0) * (1.0 if randf() < 0.5 else -1.0)
		Game.score += 100 * Game.wave
		Game.kills += 1
		Game.show_message("ĐÃ HẠ 1 MÁY BAY ĐỊCH!", "+%d điểm" % (100 * Game.wave), 2.0)
		Game.effects.explosion(position, 0.5)


func _start_evade() -> void:
	_state = AIState.EVADE
	_state_t = randf_range(1.5, 3.0)
	var side := fwd.cross(Vector3.UP).normalized() * (1.0 if randf() < 0.5 else -1.0)
	_evade_dir = side + fwd * 0.3
	_evade_dir.y = randf_range(-0.45, 0.25)
	_evade_dir = _evade_dir.normalized()


func _process(delta: float) -> void:
	if dead or Game.state == Game.State.MENU:
		return
	visual.animate(15.0 if falling else 55.0, clampf(_yaw_rate * 0.6, -0.4, 0.4), delta)
	if falling:
		_update_falling(delta)
	else:
		_update_ai(delta)


func _update_falling(dt: float) -> void:
	_fall_t += dt
	vel.y -= 9.81 * 0.8 * dt
	vel *= 1.0 - 0.05 * dt
	position += vel * dt
	fwd = fwd.lerp(vel.normalized(), minf(1.0, dt * 1.5)).normalized()
	bank += _spin * dt
	_orient()
	_smoke.emitting = true
	_fire.emitting = true
	var gh := Game.terrain_h(position.x, position.z)
	if position.y < maxf(gh, 0.0) + 1.0 or _fall_t > 30.0:
		Game.effects.explosion(position, 1.3, gh < 0.0)
		remove()


func _update_ai(dt: float) -> void:
	var P := Game.player
	var ppos := P.position
	var to_p := ppos - position
	var dist := to_p.length()
	# điểm đón đầu
	var tf := dist / Game.BULLET_SPEED
	var lead := ppos + P.vel * tf * (0.6 + 0.4 * skill) - vel * tf
	var lead_dir := (lead - position).normalized()
	var desired := lead_dir if P.alive else Vector3(fwd.x, 0, fwd.z).rotated(Vector3.UP, 0.3).normalized()

	_state_t -= dt
	if _state == AIState.ATTACK:
		if dist < 85.0 and P.alive:
			_state = AIState.EXTEND
			_state_t = randf_range(2.5, 4.5)
			_evade_dir = (fwd + Vector3(randf_range(-0.5, 0.5), randf_range(0.0, 0.3), randf_range(-0.5, 0.5))).normalized()
		elif P.alive and dist < 380.0:
			var from_p := (position - ppos).normalized()
			if from_p.dot(P.forward()) > 0.96 and randf() < dt * 1.2 * skill:
				_start_evade()
	else:
		desired = _evade_dir
		if _state_t <= 0.0:
			_state = AIState.ATTACK

	# tránh mặt đất / giới hạn độ cao / vùng chiến sự
	var ahead := position + fwd * speed * 3.0
	var agl := position.y - maxf(Game.ground_h(ahead.x, ahead.z), Game.ground_h(position.x, position.z))
	if agl < 160.0:
		desired.y = lerpf(desired.y, 0.75, clampf((160.0 - agl) / 110.0, 0.0, 1.0))
	if position.y > 2600.0 and desired.y > 0.0:
		desired.y *= 0.2
	if Vector2(position.x, position.z).length() > World.ARENA_R + 400.0:
		desired.x -= position.x * 0.0003
		desired.z -= position.z * 0.0003
	desired.y = clampf(desired.y, -0.7, 0.85)
	desired = desired.normalized()

	# quay mũi về hướng mong muốn với tốc độ quay giới hạn
	var max_turn := (0.5 + 0.45 * skill) * (1.25 if _state == AIState.EVADE else 1.0)
	var ang := fwd.angle_to(desired)
	_yaw_rate = 0.0
	if ang > 1e-4:
		var axis := fwd.cross(desired)
		if axis.length_squared() < 1e-9:
			axis = Vector3.UP
		axis = axis.normalized()
		var step := minf(ang, max_turn * dt)
		fwd = fwd.rotated(axis, step).normalized()
		_yaw_rate = axis.y * step / dt
	var t_bank := clampf(-_yaw_rate * 1.9, -1.35, 1.35)
	bank += (t_bank - bank) * minf(1.0, dt * 2.5)
	var t_speed := 44.0 + Game.wave * 1.2 - fwd.y * 18.0
	speed += (t_speed - speed) * minf(1.0, dt * 0.6)
	vel = fwd * speed
	position += vel * dt
	_orient()
	_smoke.emitting = health < 55.0

	# va chạm địa hình (AI tránh đất thất bại): nổ, không cộng điểm
	var gh := Game.terrain_h(position.x, position.z)
	if position.y < maxf(gh, 0.0) + 1.0:
		Game.effects.explosion(position, 1.3, gh < 0.0)
		remove()
		return

	# bắn
	_fire_cd -= dt
	_gun_heat = maxf(0.0, _gun_heat - dt * 0.5)
	var aim := fwd.angle_to(lead_dir)
	if P.alive and _state == AIState.ATTACK and dist < 450.0 and aim < 0.1 and _gun_heat < 1.0 and _fire_cd <= 0.0:
		_fire_cd = 0.11
		_gun_heat += 0.11 / 1.3
		var spread := 0.032 - 0.022 * skill
		for mz in Player.MUZZLES:
			var origin: Vector3 = transform * (mz as Vector3)
			var dir := (fwd + Vector3(randf_range(-spread, spread), randf_range(-spread, spread), randf_range(-spread, spread))).normalized()
			Game.bullets.fire(origin, dir, vel, 1)
		if Game.camera:
			Game.sfx.enemy_gun(position.distance_to(Game.camera.global_position))

	# va chạm trên không
	if P.alive and dist < 7.5:
		Game.effects.explosion(position, 1.2)
		remove()
		P.crash(Player.CrashReason.COLLISION)


func remove() -> void:
	if dead:
		return
	dead = true
	Game.enemies.erase(self)
	queue_free()
