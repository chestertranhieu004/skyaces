class_name Battlefield
extends Node3D
## Chiến trường mặt trận phía đông 2,4 × 2,4 km (assets/battlefield, chuyển từ gói chunks bằng tools/convert_map.py).
## - Địa hình: 36 ô 400 m, mỗi ô có bản chi tiết (lưới 4 m) khi ở gần và bản giản lược (16 m) khi ở xa.
## - Vật thể (cây, nhà, xe tăng, hào…): gom theo từng ô × từng loại thành MultiMesh, cây ở xa đổi sang mô hình LOD.
## - Độ cao: lưới 4 m lấy đúng từ địa hình chi tiết (heights.bin) để va chạm khớp với hình vẽ.
## Toạ độ trong các tệp là toạ độ riêng của chiến trường; node này đặt chúng vào thế giới bằng `position`.

const DIR := "res://assets/battlefield/"
## Khoảng cách nhìn (m) theo mức đồ hoạ [THẤP, TRUNG BÌNH, CAO]
const TERRAIN_NEAR := [420.0, 560.0, 700.0]   ## địa hình chi tiết tới đây, xa hơn dùng bản giản lược
const TREE_NEAR := [160.0, 280.0, 380.0]      ## cây đầy đủ tới đây, xa hơn dùng cây LOD
const TREE_FAR := [1100.0, 1800.0, 2600.0]    ## cây LOD tới đây
const SMALL_FAR := [0.0, 220.0, 320.0]        ## bụi, cỏ, dây thép gai… (THẤP: không vẽ)
const BIG_FAR := [2500.0, 3500.0, 5000.0]     ## nhà, xe tăng, cầu…

var meta: Dictionary = {}
var heights := PackedFloat32Array()
var _nx := 0
var _nz := 0
var _step := 4.0
var _pos := Vector3.ZERO   ## bản sao `position` (đọc được từ luồng nền khi dựng rừng)
var _min := Vector2.ZERO   ## góc nhỏ nhất (x, z) theo toạ độ riêng
var _size := Vector2.ZERO
var _meshes := {}          ## tên vật thể -> Mesh
var _terrain_near: Array[GeometryInstance3D] = []
var _terrain_far: Array[GeometryInstance3D] = []
var _groups := {"tree": [], "tree_lod": [], "small": [], "big": []}
var _built := false
var _mat: StandardMaterial3D   ## mọi mô hình chiến trường tô màu theo đỉnh (COLOR_0, tuyến tính)
var _water_mat: StandardMaterial3D


## Đọc manifest và lưới độ cao (gọi trước khi World dựng địa hình).
func load_data() -> bool:
	var f := FileAccess.open(DIR + "battlefield.json", FileAccess.READ)
	if f == null:
		push_warning("Battlefield: thiếu %sbattlefield.json" % DIR)
		return false
	meta = JSON.parse_string(f.get_as_text())
	_pos = position
	_step = float(meta["height_step"])
	_nx = int(meta["height_size"][0])
	_nz = int(meta["height_size"][1])
	_min = Vector2(float(meta["world_min"][0]), float(meta["world_min"][1]))
	_size = Vector2((_nx - 1) * _step, (_nz - 1) * _step)
	var hb := FileAccess.get_file_as_bytes(DIR + "heights.bin")
	heights = hb.to_float32_array()
	return heights.size() == _nx * _nz


## Hình chữ nhật chiến trường theo toạ độ thế giới (x, z).
func rect() -> Rect2:
	return Rect2(Vector2(_pos.x, _pos.z) + _min, _size)


## Độ cao mặt đất tại (x, z) toạ độ thế giới; NAN nếu nằm ngoài chiến trường.
## Nội suy theo đúng tam giác của lưới 4 m (đường chéo giống tệp gốc).
func height_at(x: float, z: float) -> float:
	var fx := (x - _pos.x - _min.x) / _step
	var fz := (z - _pos.z - _min.y) / _step
	if fx < 0.0 or fz < 0.0 or fx > _nx - 1 or fz > _nz - 1:
		return NAN
	var ix := mini(int(fx), _nx - 2)
	var iz := mini(int(fz), _nz - 2)
	var u := fx - ix
	var w := fz - iz
	var i := iz * _nx + ix
	var h00 := heights[i]
	var h10 := heights[i + 1]
	var h01 := heights[i + _nx]
	var h11 := heights[i + _nx + 1]
	if u + w <= 1.0:
		return _pos.y + h00 + (h10 - h00) * u + (h01 - h00) * w
	return _pos.y + h11 + (h01 - h11) * (1.0 - u) + (h10 - h11) * (1.0 - w)


## Độ cao tại điểm gần nhất trên mép chiến trường (dùng để nối địa hình cũ xung quanh).
func edge_height(x: float, z: float) -> float:
	var r := rect()
	return height_at(clampf(x, r.position.x, r.end.x), clampf(z, r.position.y, r.end.y))


## Dựng địa hình + vật thể. q: mức đồ hoạ (Game.Quality).
func build(q: int) -> void:
	if _built or meta.is_empty():
		return
	_built = true
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.roughness = 0.9
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED   # tệp gốc dùng doubleSided
	_water_mat = StandardMaterial3D.new()
	_water_mat.vertex_color_use_as_albedo = true
	_water_mat.roughness = 0.15
	_water_mat.metallic = 0.2
	var inst := FileAccess.get_file_as_bytes(DIR + "instances.bin").to_float32_array()
	var lod: Dictionary = meta["lod"]
	var small: Array = meta["small"]
	for c in meta["chunks"]:
		var cname: String = c["name"]
		var o: Array = c["origin"]
		var root := Node3D.new()
		root.name = cname
		root.position = Vector3(float(o[0]), float(o[1]), float(o[2]))
		add_child(root)
		_add_terrain(root, DIR + "terrain/%s.glb" % cname, _terrain_near)
		_add_terrain(root, DIR + "terrain/%s_lod1.glb" % cname, _terrain_far)
		var lod_items := {}   ## mô hình LOD -> mảng Transform3D (gộp mọi loài cây cùng dáng)
		for a in c["items"]:
			var rng: Array = c["items"][a]
			var xf := _transforms(inst, int(rng[0]), int(rng[1]))
			var kind := "big"
			if lod.has(a):
				kind = "tree"
				var ln: String = lod[a]
				if not lod_items.has(ln):
					lod_items[ln] = []
				lod_items[ln].append_array(xf)
			elif small.has(a):
				kind = "small"
			_add_multimesh(root, String(a), xf, kind)
		for ln in lod_items:
			_add_multimesh(root, String(ln), lod_items[ln], "tree_lod")
	apply_quality(q)


## Mô hình vật thể theo tên tệp trong props/ (dùng chung cho rừng/làng ngoài chiến trường).
func prop_mesh(name_: String) -> Mesh:
	return _mesh(name_)


## Vật liệu tô màu theo đỉnh của chiến trường (có sau build()).
func shared_material() -> StandardMaterial3D:
	return _mat


func _transforms(inst: PackedFloat32Array, first: int, count: int) -> Array:
	var out := []
	out.resize(count)
	for k in count:
		var j := (first + k) * 5
		var b := Basis(Vector3.UP, inst[j + 3]).scaled(Vector3.ONE * inst[j + 4])
		out[k] = Transform3D(b, Vector3(inst[j], inst[j + 1], inst[j + 2]))
	return out


func _add_terrain(root: Node3D, path: String, list: Array[GeometryInstance3D]) -> void:
	var ps := load(path) as PackedScene
	if ps == null:
		push_warning("Battlefield: không tải được " + path)
		return
	var n := ps.instantiate()
	root.add_child(n)
	for g in n.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gi.material_override = _water_mat if gi.name.begins_with("Water") else _mat
		list.append(gi)


func _mesh(name_: String) -> Mesh:
	if _meshes.has(name_):
		return _meshes[name_]
	var m: Mesh = null
	var ps := load(DIR + "props/%s.glb" % name_) as PackedScene
	if ps:
		var n := ps.instantiate()
		var mi := n.find_children("*", "MeshInstance3D", true, false)
		if not mi.is_empty():
			m = (mi[0] as MeshInstance3D).mesh
		n.free()
	_meshes[name_] = m
	return m


func _add_multimesh(root: Node3D, name_: String, xf: Array, kind: String) -> void:
	var mesh := _mesh(name_)
	if mesh == null or xf.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xf.size()
	for i in xf.size():
		mm.set_instance_transform(i, xf[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name_
	mmi.multimesh = mm
	mmi.material_override = _mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == "big" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)
	_groups[kind].append(mmi)


## Đặt khoảng cách nhìn theo mức đồ hoạ (gọi lại được khi người chơi đổi mức).
func apply_quality(q: int) -> void:
	q = clampi(q, 0, 2)
	for g in _terrain_near:
		_range(g, 0.0, TERRAIN_NEAR[q])
	for g in _terrain_far:
		_range(g, TERRAIN_NEAR[q], 0.0)
	for g in _groups["tree"]:
		_range(g, 0.0, TREE_NEAR[q])
	for g in _groups["tree_lod"]:
		_range(g, TREE_NEAR[q], TREE_FAR[q])
	for g in _groups["small"]:
		g.visible = SMALL_FAR[q] > 0.0
		_range(g, 0.0, SMALL_FAR[q])
	for g in _groups["big"]:
		_range(g, 0.0, BIG_FAR[q])


static func _range(g: GeometryInstance3D, begin: float, end: float) -> void:
	g.visibility_range_begin = begin
	g.visibility_range_end = end
	g.visibility_range_begin_margin = 20.0 if begin > 0.0 else 0.0
	g.visibility_range_end_margin = 20.0 if end > 0.0 else 0.0
