class_name Enemy
extends Node3D
## Máy bay do máy điều khiển: AI truy đuổi có đón đầu, né khi bị bám đuôi, tránh địa hình.
## Bay theo mô hình động học đơn giản (tốc độ + giới hạn tốc độ quay).
## team = TEAM_AXIS: máy bay địch (Game.enemies), nhắm người chơi hoặc đồng minh gần nhất.
## team = TEAM_ALLY: máy bay đồng minh Liên Xô (Game.allies, chế độ đồng đội), nhắm địch gần nhất,
## không có địch thì bay hộ tống bên cánh người chơi.

const TEAM_AXIS := 0
const TEAM_ALLY := 1
const PLAYER_BASE_DAMAGE := 9.0   ## bằng Player.damage_per_hit mặc định (đạn đồng minh trước đây dùng đúng số này)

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
var team := TEAM_AXIS
var wing_slot := 0   ## đồng minh: vị trí trong đội hình hộ tống (0, 1, 2…)
var stats := PlaneCatalog.NEUTRAL   ## hệ số theo thông số thật của mẫu (PlaneCatalog.stats)
var size_k := 1.0                   ## bán kính trúng đạn (máy bay ném bom lớn dễ trúng hơn)

enum AIState { ATTACK, EVADE, EXTEND, WAIT }   ## WAIT: bay vòng chờ đến lượt tấn công

var _state := AIState.ATTACK
var _state_t := 0.0
var _evade_dir := Vector3.ZERO
var _fire_cd := 0.0
var _aim_t := 0.0        ## thời gian đã giữ ngắm trúng
var _burst_t := 0.0      ## thời gian đã bắn trong loạt hiện tại
var _pause_t := 0.0      ## thời gian nghỉ còn lại giữa các loạt
var _orbit_dir := 1.0
var _gun_heat := 0.0
var _spin := 0.0
var _fall_t := 0.0
var _yaw_rate := 0.0
var _smoke: GPUParticles3D
var _fire: GPUParticles3D
var _target: Node3D       ## Player hoặc Enemy (phe kia)
var _retarget_t := 0.0


func setup(pos: Vector3, dir: Vector3, team_ := TEAM_AXIS) -> void:
	team = team_
	position = pos
	fwd = dir.normalized()
	vel = fwd * speed
	skill = Game.balance.enemy_skill(Game.wave) if team == TEAM_AXIS else Game.balance.ally_skill
	hit_center_local = visual.bounds.get_center()
	stats = PlaneCatalog.stats(visual.model_id)
	size_k = stats["size"]
	_smoke = Game.effects.make_trail(self, Vector3(0, 0.3, 0.8), "smoke")
	_fire = Game.effects.make_trail(self, Vector3(0, 0.3, 0.8), "fire")
	_orient()
	if team == TEAM_ALLY:
		Game.allies.append(self)
	else:
		Game.enemies.append(self)


func hit_center() -> Vector3:
	return transform * hit_center_local


func forward() -> Vector3:
	return fwd


func is_active() -> bool:
	return not dead and not falling


## Sát thương mỗi viên theo hoả lực của mẫu: địch theo đợt, đồng minh theo mức chuẩn của người chơi.
func _shot_damage() -> float:
	var base := Game.balance.enemy_damage(Game.wave) if team == TEAM_AXIS else PLAYER_BASE_DAMAGE
	return base * float(stats["guns"])


static func _alive(t: Node3D) -> bool:
	if t is Player:
		return (t as Player).alive
	return t is Enemy and (t as Enemy).is_active()


## Mục tiêu gần nhất của phe kia. Địch ưu tiên người chơi một chút (khoảng cách × 0.8).
func _pick_target() -> Node3D:
	var best: Node3D = null
	var best_d := INF
	var list: Array = Game.enemies if team == TEAM_ALLY else Game.allies
	for e in list:
		if is_instance_valid(e) and (e as Enemy).is_active():
			var d := position.distance_to((e as Enemy).position)
			if d < best_d:
				best_d = d
				best = e
	if team == TEAM_AXIS and Game.player and Game.player.alive:
		if position.distance_to(Game.player.position) * 0.8 < best_d:
			best = Game.player
	return best


func _orient() -> void:
	var z := fwd
	var x := Vector3.UP.cross(z)
	if x.length_squared() < 1e-5:
		x = Vector3.RIGHT
	x = x.normalized()
	var y := z.cross(x)
	basis = Basis(x, y, z) * Basis(Vector3(0, 0, 1), bank)


## by_player: đạn của người chơi (mới tính điểm); đạn đồng minh / địch bắn đồng minh thì không.
func hit(dmg: float, at: Vector3, by_player := true) -> void:
	health -= dmg / float(stats["armor"])
	if falling:
		return
	var scored := by_player and team == TEAM_AXIS
	if scored:
		Game.sfx.hit()
	Game.effects.sparks(at)
	if scored:
		Game.enemy_hit.emit(self)
	if _state == AIState.ATTACK and randf() < 0.3 * skill:
		_start_evade()
	if health <= 0.0:
		falling = true
		_spin = randf_range(1.5, 3.0) * (1.0 if randf() < 0.5 else -1.0)
		Game.release_attack(self)
		if scored:
			Game.enemy_killed.emit(self)
		elif team == TEAM_ALLY:
			Game.ally_lost.emit(self)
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
	_retarget_t -= dt
	if _retarget_t <= 0.0 or _target == null or not is_instance_valid(_target) or not _alive(_target):
		_retarget_t = randf_range(1.5, 2.5)
		var nt := _pick_target()
		if nt != _target and _target == Game.player:
			Game.release_attack(self)
		_target = nt
	var P: Node3D = _target if _target else Game.player
	var t_alive := _target != null and _alive(_target)
	var vs_player := P == Game.player   ## chỉ khi nhắm người chơi mới giới hạn số chiếc lao vào cùng lúc
	var ppos := P.position
	var pvel: Vector3 = P.get("vel")
	var to_p := ppos - position
	var dist := to_p.length()
	# điểm đón đầu
	var tf := dist / Game.BULLET_SPEED
	var lead := ppos + pvel * tf * (0.6 + 0.4 * skill) - vel * tf
	var lead_dir := (lead - position).normalized()
	var desired := lead_dir if t_alive else Vector3(fwd.x, 0, fwd.z).rotated(Vector3.UP, 0.3).normalized()
	if not t_alive and team == TEAM_ALLY and Game.player.alive:
		desired = _escort_dir()

	_state_t -= dt
	# chỉ một số chiếc được lao vào cùng lúc; số còn lại bay vòng chờ lượt
	if _state == AIState.ATTACK and t_alive and vs_player and not Game.try_attack(self):
		_state = AIState.WAIT
		_state_t = randf_range(0.8, 1.6)
		_orbit_dir = 1.0 if randf() < 0.5 else -1.0
	if _state == AIState.WAIT:
		var flat := Vector3(to_p.x, 0.0, to_p.z)
		var side := Vector3.UP.cross(flat).normalized() * _orbit_dir
		var r := Game.balance.wait_radius
		var radial := clampf((dist - r) / 300.0, -1.0, 1.0)
		desired = (side + flat.normalized() * radial).normalized()
		desired.y = clampf((ppos.y + 150.0 - position.y) / 300.0, -0.4, 0.4)
		if _state_t <= 0.0:
			_state_t = randf_range(0.8, 1.6)
			if not t_alive or not vs_player or Game.try_attack(self):
				_state = AIState.ATTACK
	elif _state == AIState.ATTACK:
		if dist < 85.0 and t_alive:
			_state = AIState.EXTEND
			_state_t = randf_range(2.5, 4.5)
			_evade_dir = (fwd + Vector3(randf_range(-0.5, 0.5), randf_range(0.0, 0.3), randf_range(-0.5, 0.5))).normalized()
		elif t_alive and dist < 380.0:
			var from_p := (position - ppos).normalized()
			if from_p.dot(P.call("forward")) > 0.96 and randf() < dt * 1.2 * skill:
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
	var agility := lerpf(1.0, (float(stats["roll"]) + float(stats["pitch"])) * 0.5, 0.8)
	var max_turn := (0.5 + 0.45 * skill) * agility * (1.25 if _state == AIState.EVADE else 1.0)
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
	var t_speed := (Game.balance.enemy_base_speed + Game.wave * Game.balance.enemy_speed_per_wave) * float(stats["speed"]) - fwd.y * 18.0
	if team == TEAM_ALLY and not t_alive:   # hộ tống: theo kịp người chơi
		t_speed = maxf(t_speed, Game.player.vel.length() * 1.15)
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
	var B := Game.balance
	_aim_t = _aim_t + dt if aim < 0.1 and _state == AIState.ATTACK else 0.0
	_pause_t = maxf(0.0, _pause_t - dt)
	if _aim_t <= 0.0:
		_burst_t = 0.0
	if _burst_t > B.enemy_burst_time:
		_burst_t = 0.0
		_pause_t = B.enemy_burst_pause
	if t_alive and _state == AIState.ATTACK and dist < B.enemy_fire_range and _aim_t >= B.enemy_aim_delay and _pause_t <= 0.0 and _gun_heat < 1.0 and _fire_cd <= 0.0:
		_burst_t += 0.11
		_fire_cd = 0.11 / float(stats["rate"])
		_gun_heat += 0.11 / 1.3
		var spread := 0.032 - 0.022 * skill
		for mz in Player.MUZZLES:
			var origin: Vector3 = transform * (mz as Vector3)
			var dir := (fwd + Vector3(randf_range(-spread, spread), randf_range(-spread, spread), randf_range(-spread, spread))).normalized()
			Game.bullets.fire(origin, dir, vel, Bullets.OWNER_ENEMY if team == TEAM_AXIS else Bullets.OWNER_ALLY, _shot_damage())
		if Game.camera:
			Game.sfx.enemy_gun(position.distance_to(Game.camera.global_position))

	# va chạm trên không (chỉ địch với người chơi)
	var pl := Game.player
	if team == TEAM_AXIS and pl.alive and position.distance_to(pl.position) < Game.balance.collision_distance:
		Game.effects.explosion(position, 1.2)
		remove()
		pl.crash(Player.CrashReason.COLLISION)


## Đồng minh không có địch: bay hộ tống so le sau cánh người chơi.
func _escort_dir() -> Vector3:
	var pl := Game.player
	var side := 1.0 if wing_slot % 2 == 0 else -1.0
	var rank := float(wing_slot / 2 + 1)
	var slot := pl.position + pl.basis.x * side * 45.0 * rank - pl.forward() * 35.0 * rank + Vector3.UP * 8.0 * rank
	var to := slot + pl.vel * 1.5 - position
	if to.length() < 20.0:
		return pl.vel.normalized() if pl.vel.length() > 1.0 else fwd
	return to.normalized()


func remove() -> void:
	if dead:
		return
	Game.release_attack(self)
	dead = true
	Game.enemies.erase(self)
	Game.allies.erase(self)
	queue_free()
