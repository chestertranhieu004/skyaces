class_name PlaneVisual
extends Node3D
## Bọc mô hình sopwith_camel.glb: tạo trục quay cho cánh quạt và bánh lái hướng,
## thêm đĩa mờ khi cánh quạt quay nhanh, đổi màu sơn cho phe địch.
## Quy ước: mũi máy bay hướng +Z, trục Y hướng lên, cánh phải là -X.

const ENEMY_COLORS := {
	"olive": Color("3b1512"), "canvas": Color("7d2a22"), "blue": Color("111111"),
	"white": Color("f0ece0"), "red": Color("141414"), "leather": Color("2a1a10"),
}
static var _enemy_mats := {}

@export var enemy_livery := false
## Chỉ máy bay người chơi: tạo buồng lái (scenes/cockpit.tscn) cho góc nhìn thứ nhất.
@export var has_cockpit := false

var prop_pivot: Node3D
var rudder_pivot: Node3D
var blades: Node3D
var pilot: Node3D
var disc: MeshInstance3D
var bounds := AABB()   ## khung bao của toàn bộ máy bay (hệ toạ độ của PlaneVisual)
var cockpit: CockpitView
var fuselage: Node3D
var _cockpit_on := false

var _disc_mat: StandardMaterial3D

@onready var model: Node3D = $Model


func _ready() -> void:
	bounds = aabb_of(model, self)
	var prop := model.find_child("Propeller", true, false) as Node3D
	if prop:
		var b := aabb_of(prop, prop.get_parent() as Node3D)
		prop_pivot = _make_pivot(prop, b.get_center())
		blades = prop
		_add_disc(b)
	var rud := model.find_child("Rudder", true, false) as Node3D
	if rud:
		var b2 := aabb_of(rud, rud.get_parent() as Node3D)
		rudder_pivot = _make_pivot(rud, Vector3(0.0, b2.get_center().y, b2.end.z))
	pilot = model.find_child("Pilot", true, false) as Node3D
	fuselage = model.find_child("Fuselage", true, false) as Node3D
	if has_cockpit:
		cockpit = (load("res://scenes/cockpit.tscn") as PackedScene).instantiate() as CockpitView
		add_child(cockpit)
	if enemy_livery:
		_apply_enemy_livery()


## Khung bao của mọi MeshInstance3D dưới `root`, tính trong hệ toạ độ `space`.
static func aabb_of(root: Node, space: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := space.global_transform.affine_inverse()
	var list: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		list.append(root)
	for n in list:
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var box: AABB = (inv * mi.global_transform) * mi.mesh.get_aabb()
		if first:
			out = box
			first = false
		else:
			out = out.merge(box)
	return out


func _make_pivot(node: Node3D, pivot_pos: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.name = String(node.name) + "Pivot"
	node.get_parent().add_child(pivot)
	pivot.position = pivot_pos
	node.reparent(pivot, true)
	return pivot


func _add_disc(b: AABB) -> void:
	var cm := CylinderMesh.new()
	cm.top_radius = maxf(b.size.x, b.size.y) * 0.5
	cm.bottom_radius = cm.top_radius
	cm.height = 0.004
	cm.radial_segments = 40
	cm.rings = 1
	_disc_mat = StandardMaterial3D.new()
	_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_disc_mat.albedo_color = Color(0.23, 0.16, 0.09, 0.0)
	_disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cm.material = _disc_mat
	disc = MeshInstance3D.new()
	disc.name = "PropDisc"
	disc.mesh = cm
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.rotation.x = PI * 0.5
	prop_pivot.get_parent().add_child(disc)
	disc.position = prop_pivot.position + Vector3(0, 0, 0.02)
	disc.visible = false


func _apply_enemy_livery() -> void:
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m == null or not ENEMY_COLORS.has(m.resource_name):
				continue
			var key: String = m.resource_name
			if not _enemy_mats.has(key):
				var dup := m.duplicate() as BaseMaterial3D
				if dup == null:
					continue
				dup.albedo_color = ENEMY_COLORS[key]
				_enemy_mats[key] = dup
			mi.set_surface_override_material(s, _enemy_mats[key])


## rpm: tốc độ quay cánh quạt (rad/s); rudder: góc bánh lái (rad).
func animate(rpm: float, rudder: float, delta: float) -> void:
	if prop_pivot:
		prop_pivot.rotation.z = fmod(prop_pivot.rotation.z + rpm * delta, TAU)
	if blades:
		blades.visible = rpm < 28.0
	if disc:
		disc.visible = rpm > 12.0
		_disc_mat.albedo_color.a = clampf((rpm - 12.0) / 40.0, 0.0, 0.25)
	if rudder_pivot:
		rudder_pivot.rotation.y = lerpf(rudder_pivot.rotation.y, rudder, minf(1.0, delta * 8.0))


func set_pilot_visible(v: bool) -> void:
	if pilot:
		pilot.visible = v


## Bật/tắt góc buồng lái: ẩn phi công và thân kín, hiện thân khoét lỗ + nội thất.
## Không có buồng lái (máy bay địch) thì chỉ ẩn phi công như trước.
func is_cockpit_view() -> bool:
	return _cockpit_on


func set_cockpit_view(on: bool) -> void:
	if on == _cockpit_on:
		return
	_cockpit_on = on
	set_pilot_visible(not on)
	if cockpit:
		cockpit.visible = on
		if fuselage:
			fuselage.visible = not on
