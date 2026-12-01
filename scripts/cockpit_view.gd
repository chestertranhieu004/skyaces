class_name CockpitView
extends Node3D
## Buồng lái nhìn từ góc thứ nhất (sopwith_camel_cockpit.glb): thân có khoét lỗ buồng lái,
## nội thất, cần lái và 5 kim đồng hồ. Phần thân ngoài còn lại dùng chung mô hình PlaneVisual.
## Kim quay quanh trục Z: góc -45° = vạch nhỏ nhất, quét 270° tới vạch lớn nhất.
## Mặt số gốc (MPH, RPM, FEET, OIL, AIR) được thay bằng assets/cockpit_dials/ để khớp HUD.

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

var eye := Vector3(0, 0.8, -0.72)   ## vị trí mắt phi công (hệ toạ độ máy bay), lấy từ nút PilotEye

var _stick: Node3D
var _needles := {}   ## khoá trong DIALS -> Node3D kim

@onready var model: Node3D = $Model


func _ready() -> void:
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
			_needles[key] = nd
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


func _set_needle(key: String, v: float) -> void:
	if not _needles.has(key):
		return
	var d: Array = DIALS[key]
	var k := clampf((v - d[3]) / (d[4] - d[3]), 0.0, 1.0)
	(_needles[key] as Node3D).rotation.z = deg_to_rad(ZERO_DEG + SWEEP_DEG * k)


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
