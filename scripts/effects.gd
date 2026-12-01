class_name Effects
extends Node3D
## Hiệu ứng hạt (GPUParticles3D): vụ nổ, tia lửa khi trúng đạn, bụi/nước bắn,
## và vệt khói / lửa bám theo máy bay bị hư hại.

var _soft: Texture2D
var _quad_add: QuadMesh
var _quad_mix: QuadMesh
var _ramp_fire: GradientTexture1D
var _ramp_smoke: GradientTexture1D
var _ramp_spray: GradientTexture1D
var _ramp_dust: GradientTexture1D
var _grow: CurveTexture
var _dust_cooldown := 0.0

# pool cho hiệu ứng nhỏ, xảy ra liên tục (tia lửa khi trúng đạn, bụi/nước khi đạn chạm đất):
# dùng lại node + material thay vì tạo GPUParticles3D mới mỗi lần.
const SPARK_POOL := 32
const DUST_POOL := 8
var _pool_root: Node3D
var _sparks: Array[GPUParticles3D] = []
var _dusts: Array[GPUParticles3D] = []
var _sprays: Array[GPUParticles3D] = []
var _spark_i := 0
var _dust_i := 0
var _spray_i := 0


func _enter_tree() -> void:
	Game.effects = self
	if _soft == null:
		_build_resources()


func _ready() -> void:
	_pool_root = Node3D.new()
	_pool_root.name = "Pool"
	add_child(_pool_root)
	var spark_pm := _pm(3, 9, Vector3.ZERO, 1.0, 0.4, 0.7, _ramp_fire, false)
	var dust_pm := _pm(1, 6, Vector3(0, -4, 0), 2.0, 1.0, 3.0, _ramp_dust)
	var spray_pm := _pm(1, 6, Vector3(0, -4, 0), 2.0, 1.0, 3.0, _ramp_spray)
	for i in SPARK_POOL:
		_sparks.append(_pooled(6, 0.3, _quad_add, spark_pm))
	for i in DUST_POOL:
		_dusts.append(_pooled(4, 0.9, _quad_mix, dust_pm))
		_sprays.append(_pooled(4, 0.9, _quad_mix, spray_pm))
	# chạy trước một lần (dưới mặt đất) để biên dịch shader, tránh giật lag lần nổ đầu
	explosion(Vector3(0, -800, 0), 0.3, false, true)
	sparks(Vector3(0, -800, 0))
	dust(Vector3(0, -800, 0), false)


## Tạo texture/material dùng chung. Gọi trong _enter_tree để các node khác
## (Player, Enemy) dùng được make_trail() trong _ready bất kể thứ tự node.
func _build_resources() -> void:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.6))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	_soft = t
	_quad_add = _make_quad(true)
	_quad_mix = _make_quad(false)
	_ramp_fire = _ramp([[0.0, Color(1.0, 0.95, 0.6, 1)], [0.3, Color(1.0, 0.55, 0.15, 0.9)], [1.0, Color(0.5, 0.1, 0.02, 0)]])
	_ramp_smoke = _ramp([[0.0, Color(0.2, 0.19, 0.18, 0)], [0.08, Color(0.18, 0.17, 0.16, 0.8)], [1.0, Color(0.55, 0.55, 0.55, 0)]])
	_ramp_spray = _ramp([[0.0, Color(1, 1, 1, 0.9)], [1.0, Color(0.8, 0.86, 0.9, 0)]])
	_ramp_dust = _ramp([[0.0, Color(0.48, 0.4, 0.3, 0.7)], [1.0, Color(0.5, 0.45, 0.38, 0)]])
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.3))
	curve.add_point(Vector2(1, 1.0))
	_grow = CurveTexture.new()
	_grow.curve = curve


func _process(delta: float) -> void:
	_dust_cooldown = maxf(0.0, _dust_cooldown - delta)


func _make_quad(additive: bool) -> QuadMesh:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft
	var q := QuadMesh.new()
	q.material = m
	return q


func _ramp(points: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array()
	g.colors = PackedColorArray()
	for p in points:
		g.add_point(p[0], p[1])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


func _pm(vmin: float, vmax: float, gravity: Vector3, damping: float, smin: float, smax: float, ramp: Texture2D, grow := true) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.8
	m.direction = Vector3.UP
	m.spread = 180.0
	m.initial_velocity_min = vmin
	m.initial_velocity_max = vmax
	m.gravity = gravity
	m.damping_min = damping
	m.damping_max = damping
	m.scale_min = smin
	m.scale_max = smax
	if grow:
		m.scale_curve = _grow
	m.color_ramp = ramp
	return m


func _burst(pos: Vector3, amount: int, lifetime: float, quad: QuadMesh, pm: ParticleProcessMaterial, explosiveness := 0.95) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = maxi(1, amount)
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = explosiveness
	p.process_material = pm
	p.draw_pass_1 = quad
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-80, -80, -80), Vector3(160, 160, 160))
	add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p


## Vụ nổ: lửa + khói + mảnh vỡ. water = true: cột nước thay cho lửa.
func explosion(pos: Vector3, scale_: float = 1.0, water := false, silent := false) -> void:
	var s := scale_
	if water:
		_burst(pos, int(40 * s), 2.2, _quad_mix, _pm(4 * s, 14 * s, Vector3(0, -12, 0), 1.5, 3 * s, 9 * s, _ramp_spray))
	else:
		_burst(pos, int(40 * s), 1.1, _quad_add, _pm(4 * s, 22 * s, Vector3(0, 3, 0), 2.5, 3 * s, 14 * s, _ramp_fire))
		_burst(pos, int(18 * s), 1.4, _quad_add, _pm(15, 40, Vector3(0, -9.8, 0), 0.8, 0.5, 0.9, _ramp_fire, false))
	_burst(pos, int(30 * s), 4.5, _quad_mix, _pm(2 * s, 9 * s, Vector3(0, 2.5, 0), 1.2, 5 * s, 22 * s, _ramp_spray if water else _ramp_smoke), 0.85)
	if silent:
		return
	var dist := pos.distance_to(Game.camera.global_position) if Game.camera else 0.0
	Game.sfx.boom(clampf(1.4 - dist / 2500.0, 0.05, 1.0) * minf(1.3, s))
	Game.shake(clampf(1.2 - dist / 250.0, 0.0, 1.0) * s)


func _pooled(amount: int, lifetime: float, quad: QuadMesh, pm: ParticleProcessMaterial) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.one_shot = true
	p.explosiveness = 0.95
	p.process_material = pm
	p.draw_pass_1 = quad
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-80, -80, -80), Vector3(160, 160, 160))
	_pool_root.add_child(p)
	return p


func _fire_pooled(p: GPUParticles3D, pos: Vector3) -> void:
	p.global_position = pos
	p.restart()


func sparks(pos: Vector3) -> void:
	_fire_pooled(_sparks[_spark_i], pos)
	_spark_i = (_spark_i + 1) % _sparks.size()


func dust(pos: Vector3, water: bool) -> void:
	if _dust_cooldown > 0.0:
		return
	_dust_cooldown = 0.06
	if water:
		_fire_pooled(_sprays[_spray_i], pos)
		_spray_i = (_spray_i + 1) % _sprays.size()
	else:
		_fire_pooled(_dusts[_dust_i], pos)
		_dust_i = (_dust_i + 1) % _dusts.size()


## Vệt khói / lửa liên tục gắn vào máy bay (bật/tắt bằng .emitting).
func make_trail(parent: Node3D, offset: Vector3, kind: String) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Trail_" + kind
	p.local_coords = false
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-200, -200, -200), Vector3(400, 400, 400))
	if kind == "fire":
		p.amount = 40
		p.lifetime = 0.4
		p.draw_pass_1 = _quad_add
		p.process_material = _pm(0.5, 2.0, Vector3.ZERO, 1.0, 1.2, 2.6, _ramp_fire)
	else:
		p.amount = 90
		p.lifetime = 3.0
		p.draw_pass_1 = _quad_mix
		p.process_material = _pm(0.2, 1.5, Vector3(0, 1.2, 0), 0.8, 1.5, 5.0, _ramp_smoke)
	parent.add_child(p)
	p.position = offset
	return p


func clear() -> void:
	for c in get_children():
		if c != _pool_root:
			c.queue_free()
	for p: GPUParticles3D in _pool_root.get_children():
		p.emitting = false
