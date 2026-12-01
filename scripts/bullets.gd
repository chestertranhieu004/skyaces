class_name Bullets
extends MultiMeshInstance3D
## Quản lý đạn vạch đường (tracer) bằng MultiMesh: di chuyển, kiểm tra trúng
## (đoạn thẳng – hình cầu) với máy bay, chạm đất.

const MAX := 700
const LIFE := 1.5
const HIT_R := 3.9
const COL_PLAYER := Color(1.0, 0.85, 0.45)
const COL_ENEMY := Color(1.0, 0.42, 0.22)
const OWNER_PLAYER := 0
const OWNER_ENEMY := 1
const OWNER_ALLY := 2   ## máy bay đồng minh (chế độ đồng đội)

var _p := PackedVector3Array()
var _v := PackedVector3Array()
var _life := PackedFloat32Array()
var _owner := PackedInt32Array()
var _dmg := PackedFloat32Array()   ## sát thương mỗi viên; < 0: mặc định theo phe bắn
var _next := 0


func _enter_tree() -> void:
	Game.bullets = self


func _ready() -> void:
	_p.resize(MAX)
	_v.resize(MAX)
	_life.resize(MAX)
	_life.fill(0.0)
	_owner.resize(MAX)
	_dmg.resize(MAX)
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


## owner_id: OWNER_PLAYER, OWNER_ENEMY hoặc OWNER_ALLY.
## damage: sát thương mỗi viên (theo hoả lực mẫu máy bay); < 0 = mặc định (người chơi: damage_per_hit, địch: theo đợt).
func fire(pos: Vector3, dir: Vector3, carrier_vel: Vector3, owner_id: int, damage := -1.0) -> void:
	var i := _next
	_next = (_next + 1) % MAX
	_p[i] = pos
	_v[i] = dir * Game.BULLET_SPEED + carrier_vel
	_life[i] = LIFE
	_owner[i] = owner_id
	_dmg[i] = damage


func clear() -> void:
	_life.fill(0.0)
	multimesh.visible_instance_count = 0


func _enemy_dmg(i: int) -> float:
	return _dmg[i] if _dmg[i] >= 0.0 else Game.balance.enemy_damage(Game.wave)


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
			if _owner[i] != OWNER_ENEMY:
				for e in Game.enemies:
					if e.dead or e.falling:
						continue
					if seg_hits_sphere(a, b, e.hit_center(), HIT_R * e.size_k):
						e.hit(_dmg[i] if _dmg[i] >= 0.0 else Game.player.damage_per_hit, b, _owner[i] == OWNER_PLAYER)
						hit = true
						break
			elif Game.player.alive and seg_hits_sphere(a, b, Game.player.hit_center(), HIT_R * 0.85):
				Game.player.damage(_enemy_dmg(i) / Game.player_armor, b)
				hit = true
			else:
				for al in Game.allies:
					if al.dead or al.falling:
						continue
					if seg_hits_sphere(a, b, al.hit_center(), HIT_R * al.size_k):
						al.hit(_enemy_dmg(i) * Game.balance.ally_damage_taken, b, false)
						hit = true
						break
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
		multimesh.set_instance_color(k, COL_ENEMY if _owner[i] == OWNER_ENEMY else COL_PLAYER)
		k += 1
	multimesh.visible_instance_count = k
