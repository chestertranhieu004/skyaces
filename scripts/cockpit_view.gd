class_name CockpitView
extends Node3D
## Buồng lái nhìn từ góc thứ nhất (sopwith_camel_cockpit.glb): thân có khoét lỗ buồng lái,
## nội thất, cần lái và 5 kim đồng hồ. Phần thân ngoài còn lại dùng chung mô hình PlaneVisual.
## Kim quay quanh trục Z: góc -45° = vạch nhỏ nhất, quét 270° tới vạch lớn nhất.
## Mặt số gốc (MPH, RPM, FEET, OIL, AIR) được thay bằng assets/cockpit_dials/ để khớp HUD.
## Buồng lái máy bay WW2 (assets/planes/*_cockpit.glb, chọn qua model_path): kim tên Needle_Speed,
## Needle_Alt, Needle_RPM… được gán vào 5 chỉ số HUD theo GENERIC; mặt số HUD được dán lên trước
## mặt đồng hồ gốc. Góc gốc và bán kính đồng hồ đọc từ hình dạng kim nên không cần nhập tay.

## Các nhóm ngoại thất trùng với sopwith_camel.glb: bỏ đi để không vẽ hai lần.
const EXTERIOR := ["Guns", "Cowling", "Engine", "Propeller", "WingUpper", "WingLower", "Struts",
	"Wires", "TailPlane", "Fin", "Rudder", "Markings", "WheelL", "WheelR", "Gear"]
const ZERO_DEG := -45.0
const SWEEP_DEG := 270.0
## 5 đồng hồ trên bảng táp-lô, cùng chỉ số với bảng HUD góc trái.
## [tên kim trong glb, vị trí mặt số (để tìm mesh), mặt số thay thế, giá trị nhỏ nhất, lớn nhất]
const DIALS := {
	"speed": ["Needle_MPH", Vector3(0, 0.355, -0.068), "res://assets/cockpit_dials/dial_speed.png", 0.0, 300.0],
	"throttle": ["Needle_RPM", Vector3(0.15, 0.35, -0.068), "res://assets/cockpit_dials/dial_throttle.png", 0.0, 100.0],
	"alt": ["Needle_FEET", Vector3(-0.15, 0.35, -0.068), "res://assets/cockpit_dials/dial_alt.png", 0.0, 3.0],
	"vs": ["Needle_OIL", Vector3(0.085, 0.235, -0.068), "res://assets/cockpit_dials/dial_vs.png", -20.0, 20.0],
	"g": ["Needle_AIR", Vector3(-0.085, 0.235, -0.068), "res://assets/cockpit_dials/dial_g.png", -1.0, 5.0],
}

## Thứ tự ưu tiên tên kim cho từng chỉ số (buồng lái WW2). "throttle" lấy mọi kim RPM (máy bay 2 động cơ).
const GENERIC := {
	"speed": ["Needle_Speed"],
	"throttle": ["Needle_RPM", "Needle_RPM_L", "Needle_RPM_R"],
	"alt": ["Needle_Alt"],
	"vs": ["Needle_Horizon", "Needle_Temp", "Needle_Oil", "Needle_Fuel"],
	"g": ["Needle_Boost", "Needle_Fuel", "Needle_Oil", "Needle_Temp"],
}
const NEEDLE_TIP := 0.72   ## đầu kim nằm ở 0.72 × bán kính đồng hồ
const FACE_R := 0.86       ## mặt số chiếm 0.86 × bán kính (phần còn lại là viền)

## Đặt trước khi thêm vào cây: đường dẫn glb buồng lái khác Sopwith ("" = giữ mô hình trong cockpit.tscn).
var model_path := ""
## Mô hình ngoài của PlaneVisual: các nhóm trùng tên sẽ bị bỏ khỏi buồng lái để không vẽ hai lần.
var exterior: Node3D

var eye := Vector3(0, 0.8, -0.72)   ## vị trí mắt phi công (hệ toạ độ máy bay), lấy từ nút PilotEye

var _stick: Node3D
var _needles := {}   ## khoá trong DIALS -> mảng [Node3D kim, góc bù (rad)]

@onready var model: Node3D = $Model


func _ready() -> void:
	if model_path != "" and model_path != model.scene_file_path:
		var ps := load(model_path) as PackedScene
		if ps:
			var m := ps.instantiate() as Node3D
			remove_child(model)
			model.queue_free()
			m.name = "Model"
			add_child(m)
			model = m
	if model.find_child("Needle_MPH", true, false) == null:
		_setup_generic()
		visible = false
		return
	for n in EXTERIOR:
		var node := model.find_child(n, true, false)
		if node:
			node.queue_free()
	var inv := global_transform.affine_inverse()
	var pe := model.find_child("PilotEye", true, false) as Node3D
	if pe:
		eye = (inv * pe.global_transform).origin
	_stick = model.find_child("Stick", true, false) as Node3D
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	for key in DIALS:
		var d: Array = DIALS[key]
		var nd := model.find_child(d[0], true, false) as Node3D
		if nd:
			_needles[key] = [[nd, deg_to_rad(ZERO_DEG)]]
		for m in meshes:
			var mi := m as MeshInstance3D
			if (inv * mi.global_transform).origin.distance_to(d[1]) < 0.004:
				_replace_face(mi, load(d[2]) as Texture2D)
				break
	visible = false


## Thay ảnh mặt số (giữ nguyên các thông số khác của vật liệu gốc).
func _replace_face(mi: MeshInstance3D, tex: Texture2D) -> void:
	var mat := mi.get_active_material(0) as BaseMaterial3D
	if mat == null or tex == null:
		return
	var m2 := mat.duplicate() as BaseMaterial3D
	m2.albedo_texture = tex
	mi.set_surface_override_material(0, m2)


## Buồng lái WW2: bỏ phần ngoại thất trùng với mô hình ngoài (giữ thân khoét lỗ), gán kim, dán mặt số.
func _setup_generic() -> void:
	if exterior:
		for c in model.get_children():
			if c.name == &"Fuselage" or c.name == &"Canopy":
				continue
			# tìm cả nút lồng: PlaneVisual đã chuyển Propeller vào trong PropellerPivot
			if exterior.find_child(String(c.name), true, false) != null:
				c.queue_free()
	var pe := model.find_child("PilotEye", true, false) as Node3D
	if pe:
		eye = (global_transform.affine_inverse() * pe.global_transform).origin
	else:
		eye = _eye_from_stick()
	_stick = model.find_child("Stick", false, false) as Node3D
	var used := {}
	for key in GENERIC:
		var list: Array = []
		for nm in GENERIC[key]:
			if used.has(nm):
				continue
			var nd := model.get_node_or_null(NodePath(nm)) as Node3D
			if nd == null:
				continue
			used[nm] = true
			var tip := _needle_tip(nd)
			if tip == Vector2.ZERO:
				continue
			# góc kim lúc xuất mô hình -> góc bù để giá trị nhỏ nhất nằm ở góc dưới bên trái mặt số
			list.append([nd, PI * 1.75 - tip.angle()])
			_add_face(nd, tip.length() / NEEDLE_TIP, load(DIALS[key][2]) as Texture2D)
			if key != "throttle":
				break
		if not list.is_empty():
			_needles[key] = list


## Đầu kim (xa trục quay nhất) trong mặt phẳng XY của nút kim.
static func _needle_tip(nd: Node3D) -> Vector2:
	var best := Vector2.ZERO
	for c in nd.find_children("*", "MeshInstance3D", true, false):
		var mi := c as MeshInstance3D
		if mi.mesh == null:
			continue
		var xf := nd.global_transform.affine_inverse() * mi.global_transform
		for si in mi.mesh.get_surface_count():
			var verts: PackedVector3Array = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			for v in verts:
				var p := xf * v
				var q := Vector2(p.x, p.y)
				if q.length() > best.length():
					best = q
	return best


## Dán mặt số HUD (ảnh trong assets/cockpit_dials, lưu lật dọc) ngay trước mặt đồng hồ, sau kim.
func _add_face(nd: Node3D, r: float, tex: Texture2D) -> void:
	if tex == null:
		return
	var q := QuadMesh.new()
	q.size = Vector2.ONE * r * FACE_R * 2.0
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	m.roughness = 0.8
	m.uv1_scale = Vector3(1, -1, 1)
	m.uv1_offset = Vector3(0, 1, 0)
	q.material = m
	var mi := MeshInstance3D.new()
	mi.name = String(nd.name) + "_Face"
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	nd.get_parent().add_child(mi)
	# quay 180° quanh Y để mặt ảnh hướng về phi công (-Z); lùi 1.2 mm về phía mặt đồng hồ
	mi.transform = Transform3D(Basis(Vector3.UP, PI), nd.position + Vector3(0, 0, 0.0012))


## Không có nút PilotEye: đặt mắt phía trên-sau cần lái (theo quy ước của bộ mô hình WW2).
func _eye_from_stick() -> Vector3:
	var st := model.find_child("Stick", false, false) as Node3D
	if st == null:
		return eye
	return st.position + Vector3(0, 0.62, -0.42)


func _set_needle(key: String, v: float) -> void:
	if not _needles.has(key):
		return
	var d: Array = DIALS[key]
	var k := clampf((v - d[3]) / (d[4] - d[3]), 0.0, 1.0)
	for e in _needles[key]:
		(e[0] as Node3D).rotation.z = e[1] + deg_to_rad(SWEEP_DEG) * k


## Cập nhật kim và cần lái (chỉ gọi khi đang ở góc buồng lái).
## Dùng đúng các giá trị mà bảng HUD góc trái hiển thị (ui.gd), không làm trễ.
func update_from(p: Player, delta: float) -> void:
	_set_needle("speed", p.speed * 3.6)
	_set_needle("throttle", p.throttle * 100.0)
	_set_needle("alt", maxf(0.0, p.position.y - p.gear_h) / 1000.0)
	_set_needle("vs", p.vel.y)
	_set_needle("g", p.gforce)
	if _stick:
		_stick.rotation.x = lerpf(_stick.rotation.x, -p.c_p * 0.3, minf(1.0, delta * 10.0))
		_stick.rotation.z = lerpf(_stick.rotation.z, p.c_r * 0.3, minf(1.0, delta * 10.0))
