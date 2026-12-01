class_name Bullets
extends MultiMeshInstance3D
## Quản lý đạn vạch đường (tracer) bằng MultiMesh: di chuyển, kiểm tra trúng
## (đoạn thẳng – hình cầu) với máy bay, chạm đất.

const MAX := 700
const LIFE := 1.5
const HIT_R := 3.9
const COL_PLAYER := Color(1.0, 0.85, 0.45)
const COL_ENEMY := Color(1.0, 0.42, 0.22)

var _p := PackedVector3Array()
var _v := PackedVector3Array()
var _life := PackedFloat32Array()
var _owner := PackedInt32Array()
var _next := 0


func _enter_tree() -> void:
	Game.bullets = self


func _ready() -> void:
	_p.resize(MAX)
	_v.resize(MAX)
	_life.resize(MAX)
	_life.fill(0.0)
	_owner.resize(MAX)
	var box := BoxMesh.new()
	box.size = Vector3(0.09, 0.09, 7.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	box.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	custom_aabb = AABB(Vector3(-1e5, -1e5, -1e5), Vector3(2e5, 2e5, 2e5))


## owner_id: 0 = người chơi, 1 = địch
func fire(pos: Vector3, dir: Vector3, carrier_vel: Vector3, owner_id: int) -> void:
	var i := _next
	_next = (_next + 1) % MAX
	_p[i] = pos
	_v[i] = dir * Game.BULLET_SPEED + carrier_vel
	_life[i] = LIFE
	_owner[i] = owner_id


func clear() -> void:
	_life.fill(0.0)
	multimesh.visible_instance_count = 0


static func seg_hits_sphere(a: Vector3, b: Vector3, c: Vector3, r: float) -> bool:
	var seg := b - a
	var l2 := seg.length_squared()
	var t := clampf((c - a).dot(seg) / l2, 0.0, 1.0) if l2 > 0.0 else 0.0
	return (a + seg * t).distance_squared_to(c) < r * r


func _process(delta: float) -> void:
	if Game.state == Game.State.MENU:
		return
	var k := 0
	var cam_pos := Game.camera.global_position if Game.camera else Vector3.ZERO
	for i in MAX:
		if _life[i] <= 0.0:
			continue
		var a := _p[i]
		var b := a + _v[i] * delta
		_p[i] = b
		_life[i] -= delta
		var hit := _life[i] <= 0.0
		if not hit:
			if _owner[i] == 0:
				for e in Game.enemies:
					if e.dead or e.falling:
						continue
					if seg_hits_sphere(a, b, e.hit_center(), HIT_R):
						e.hit(Game.player.damage_per_hit, b)
						hit = true
						break
			elif Game.player.alive and seg_hits_sphere(a, b, Game.player.hit_center(), HIT_R * 0.85):
				Game.player.damage(Game.balance.enemy_damage(Game.wave), b)
				hit = true
			if not hit:
				var gh := Game.terrain_h(b.x, b.z)
				if b.y < maxf(gh, 0.0):
					hit = true
					if b.distance_squared_to(cam_pos) < 1600.0 * 1600.0:
						Game.effects.dust(Vector3(b.x, maxf(gh, 0.0) + 0.3, b.z), gh < 0.0)
		if hit:
			_life[i] = 0.0
			continue
		var dir := _v[i].normalized()
		var up := Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT
		multimesh.set_instance_transform(k, Transform3D(Basis.looking_at(dir, up), b))
		multimesh.set_instance_color(k, COL_PLAYER if _owner[i] == 0 else COL_ENEMY)
		k += 1
	multimesh.visible_instance_count = k
