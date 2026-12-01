class_name PlaneVisual
extends Node3D
## Bọc mô hình máy bay (mặc định sopwith_camel.glb, đổi bằng model_id theo PlaneCatalog):
## tạo trục quay cho cánh quạt (một hoặc nhiều động cơ) và bánh lái hướng,
## thêm đĩa mờ khi cánh quạt quay nhanh, đổi màu sơn cho phe địch (chỉ mô hình Sopwith).
## Quy ước: mũi máy bay hướng +Z, trục Y hướng lên, cánh phải là -X.

const ENEMY_COLORS := {
	"olive": Color("3b1512"), "canvas": Color("7d2a22"), "blue": Color("111111"),
	"white": Color("f0ece0"), "red": Color("141414"), "leather": Color("2a1a10"),
}
static var _enemy_mats := {}

@export var enemy_livery := false
## Chỉ máy bay người chơi: tạo buồng lái (scenes/cockpit.tscn) cho góc nhìn thứ nhất.
@export var has_cockpit := false
## Mã mẫu máy bay trong PlaneCatalog; "" = giữ mô hình có sẵn trong plane.tscn (Sopwith Camel).
@export var model_id := ""

signal model_changed

var prop_pivot: Node3D   ## cánh quạt đầu tiên (giữ để tương thích)
var rudder_pivot: Node3D
var blades: Node3D
var pilot: Node3D
var disc: MeshInstance3D
var canopy: Node3D
var cockpit_rim: Node3D   ## viền da quanh buồng lái (chỉ nhìn từ ngoài; I-16 mới)
var _props: Array[Node3D] = []   ## trục quay của từng cánh quạt
var _blades: Array[Node3D] = []
var _discs: Array[MeshInstance3D] = []
var bounds := AABB()   ## khung bao của toàn bộ máy bay (hệ toạ độ của PlaneVisual)
var cockpit: CockpitView
var fuselage: Node3D
var _cockpit_on := false

var _disc_mat: StandardMaterial3D

@onready var model: Node3D = $Model


func _ready() -> void:
	if model_id != "":
		_swap_model(model_id)
	_setup()


## Đổi mẫu máy bay lúc đang chạy (ví dụ chọn máy bay ở menu). Phát model_changed khi xong.
func set_model(id: String) -> void:
	if id == model_id:
		return
	var was_on := _cockpit_on
	set_cockpit_view(false)
	if cockpit:
		cockpit.queue_free()
		cockpit = null
	model_id = id
	_swap_model(id)
	_setup()
	set_cockpit_view(was_on)
	model_changed.emit()


func _swap_model(id: String) -> void:
	var info := PlaneCatalog.find(id)
	if info.is_empty():
		push_warning("PlaneVisual: không có mẫu máy bay '%s'" % id)
		return
	var ps := load(info["model"]) as PackedScene
	if ps == null:
		push_warning("PlaneVisual: không tải được %s" % info["model"])
		return
	var old := model
	var m := ps.instantiate() as Node3D
	m.name = "Model"
	if old:
		remove_child(old)
		old.queue_free()
	add_child(m)
	model = m


func _setup() -> void:
	_props.clear()
	_blades.clear()
	_discs.clear()
	prop_pivot = null
	blades = null
	disc = null
	rudder_pivot = null
	bounds = aabb_of(model, self)
	# "Propeller" (một động cơ) hoặc "PropellerL"/"PropellerR" (hai động cơ); máy bay phản lực không có.
	for n in model.find_children("Propeller*", "Node3D", true, false):
		if not (n.name == &"Propeller" or n.name == &"PropellerL" or n.name == &"PropellerR"):
			continue
		var prop := n as Node3D
		var b := aabb_of(prop, prop.get_parent() as Node3D)
		# Mô hình WW2 đặt gốc nút ngay tại trục (cánh 3 lá lệch tâm khung bao); Sopwith gốc ở 0 thì dùng tâm khung bao.
		var c := b.get_center()
		if prop.position != Vector3.ZERO:
			c = Vector3(prop.position.x, prop.position.y, c.z)
		var piv := _make_pivot(prop, c)
		_props.append(piv)
		_blades.append(prop)
		_discs.append(_add_disc(b, piv))
	if not _props.is_empty():
		prop_pivot = _props[0]
		blades = _blades[0]
		disc = _discs[0]
	var rud := model.find_child("Rudder", true, false) as Node3D
	if rud:
		var b2 := aabb_of(rud, rud.get_parent() as Node3D)
		rudder_pivot = _make_pivot(rud, Vector3(0.0, b2.get_center().y, b2.end.z))
	pilot = model.find_child("Pilot", true, false) as Node3D
	fuselage = model.find_child("Fuselage", true, false) as Node3D
	canopy = model.find_child("Canopy", false, false) as Node3D
	cockpit_rim = model.find_child("CockpitRim", false, false) as Node3D
	if has_cockpit:
		cockpit = (load("res://scenes/cockpit.tscn") as PackedScene).instantiate() as CockpitView
		var info := PlaneCatalog.find(model_id)
		if not info.is_empty():
			cockpit.model_path = info.get("cockpit", "")
		cockpit.exterior = model
		add_child(cockpit)
	if enemy_livery and model_id == "":   # mô hình WW2 đã có sẵn màu sơn riêng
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


func _add_disc(b: AABB, pivot: Node3D) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	var c := pivot.position   # bán kính đĩa = khoảng xa nhất từ trục tới mép khung bao
	cm.top_radius = maxf(maxf(c.x - b.position.x, b.end.x - c.x), maxf(c.y - b.position.y, b.end.y - c.y))
	cm.bottom_radius = cm.top_radius
	cm.height = 0.004
	cm.radial_segments = 40
	cm.rings = 1
	if _disc_mat == null:
		_disc_mat = StandardMaterial3D.new()
		_disc_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_disc_mat.albedo_color = Color(0.23, 0.16, 0.09, 0.0)
		_disc_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cm.material = _disc_mat
	var d := MeshInstance3D.new()
	d.name = String(pivot.name) + "Disc"
	d.mesh = cm
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	d.rotation.x = PI * 0.5
	pivot.get_parent().add_child(d)
	d.position = pivot.position + Vector3(0, 0, 0.02)
	d.visible = false
	return d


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
	for piv in _props:
		piv.rotation.z = fmod(piv.rotation.z + rpm * delta, TAU)
	for b in _blades:
		b.visible = rpm < 28.0
	for d in _discs:
		d.visible = rpm > 12.0
	if _disc_mat:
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
		if canopy:   # mô hình buồng lái đã có kính chắn gió riêng
			canopy.visible = not on
		if cockpit_rim:   # nằm sát mắt phi công, che mất bảng đồng hồ
			cockpit_rim.visible = not on
