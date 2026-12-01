class_name World
extends Node3D
## Sinh thế giới thủ tục: đảo 12×12 km (đồng ruộng, sông hồ, núi), sân bay dã chiến,
## rừng cây, làng mạc và mây. Khi có dữ liệu chiến trường, rừng và làng dùng mô hình thật (Countryside). Cung cấp terrain_h() để tra độ cao địa hình.

const SIZE := 12000.0
const SEG := 300
const CELL := SIZE / SEG
const HN := SEG + 1
const FIELD_H := 6.0          ## độ cao sân bay
const RUNWAY_LEN := 720.0
const RUNWAY_W := 36.0
const ARENA_R := 5200.0       ## bán kính vùng chiến sự
## Chiến trường mặt trận (assets/battlefield, 2,4 × 2,4 km) đặt phía bắc sân bay, tâm tại đây.
const BATTLEFIELD_POS := Vector3(0.0, 20.0, 3000.0)
const BATTLEFIELD_BLEND := 700.0   ## địa hình cũ chuyển dần về độ cao mép chiến trường trong khoảng này

@export var terrain_seed := 1917
@export var tree_count := 5200
@export var cloud_clusters := 55
@export var tree_view_distance := 3500.0   ## cây xa hơn khoảng này không được vẽ (theo từng khối 1.5 km)

var heights := PackedFloat32Array()
var battlefield: Battlefield
var countryside: Countryside
var villages: Array[Vector3] = []   ## làng: (x, z, bán kính)
var farms: Array[Vector3] = []      ## trang trại lẻ: (x, z, bán kính)
var _forest := PackedFloat32Array() ## mức rừng 0..1 trên lưới địa hình (HN × HN); rỗng = không phủ rừng

var _n_base := FastNoiseLite.new()
var _n_mount := FastNoiseLite.new()
var _n_river := FastNoiseLite.new()
var _n_detail := FastNoiseLite.new()
var _n_forest := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _mats := {}


func _enter_tree() -> void:
	Game.world = self


func _ready() -> void:
	_setup_noise()
	_load_battlefield()
	_build_heights()
	if battlefield:
		_plan_villages()
		_build_forest_map()
	_build_terrain_mesh()
	_build_water()
	_build_airfield()
	if battlefield == null:
		_build_trees()      # dự phòng khi thiếu mô hình chiến trường: cây khối đơn giản
		_build_villages()
	_build_clouds()
	if battlefield:
		battlefield.build(Game.quality)
		countryside = Countryside.new()
		countryside.name = "Countryside"
		add_child(countryside)
		countryside.setup(self, battlefield)
		countryside.set_far_distance(tree_view_distance)
		countryside.build(Game.quality)


func _load_battlefield() -> void:
	battlefield = Battlefield.new()
	battlefield.name = "Battlefield"
	battlefield.position = BATTLEFIELD_POS
	if not battlefield.load_data():
		battlefield.free()
		battlefield = null
		return
	add_child(battlefield)


## Mức đồ hoạ cho chiến trường (khoảng nhìn cây, vật nhỏ, địa hình chi tiết).
func set_battlefield_quality(q: int) -> void:
	if battlefield:
		battlefield.apply_quality(q)
	if countryside:
		countryside.apply_quality(q)


## Điểm (x, z) có nằm trong chiến trường (nới thêm `margin` mét) không.
func in_battlefield(x: float, z: float, margin := 0.0) -> bool:
	return battlefield != null and battlefield.rect().grow(margin).has_point(Vector2(x, z))


# ---------------------------------------------------------------- địa hình
func _setup_noise() -> void:
	var cfg := [
		[_n_base, 0, 1.0 / 1700.0, 5],
		[_n_mount, 1, 1.0 / 2600.0, 5],
		[_n_river, 2, 1.0 / 3000.0, 3],
		[_n_detail, 3, 1.0 / 260.0, 2],
		[_n_forest, 4, 1.0 / 800.0, 3],
	]
	for c in cfg:
		var n: FastNoiseLite = c[0]
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.fractal_type = FastNoiseLite.FRACTAL_FBM
		n.seed = terrain_seed + int(c[1])
		n.frequency = c[2]
		n.fractal_octaves = c[3]


func raw_height(x: float, z: float) -> float:
	var h := _n_base.get_noise_2d(x, z) * 260.0 + 45.0
	var far := clampf((Vector2(x, z).length() - 1800.0) / 2200.0, 0.0, 1.0)
	h += maxf(0.0, _n_mount.get_noise_2d(x, z) + 0.05) * 1200.0 * far
	# lòng sông
	var river := absf(_n_river.get_noise_2d(x, z)) * 3000.0
	if river < 70.0:
		h = lerpf(h, -8.0, 1.0 - river / 70.0)
	# làm phẳng vùng sân bay (kéo dài theo trục Z)
	var d := Vector2(x * 1.25, z * 0.62).length()
	var t := clampf((d - 430.0) / 650.0, 0.0, 1.0)
	h = lerpf(FIELD_H, h, t * t * (3.0 - 2.0 * t))
	# chiến trường: bên trong hạ lưới thô xuống dưới địa hình chi tiết, bên ngoài nối dần về mép
	if battlefield:
		var r := battlefield.rect()
		var q := Vector2(x, z)
		var cq := q.clamp(r.position, r.end)
		var target := battlefield.edge_height(x, z)
		if r.has_point(q):
			var inside := minf(minf(q.x - r.position.x, r.end.x - q.x), minf(q.y - r.position.y, r.end.y - q.y))
			h = target - 8.0 * clampf(inside / 40.0, 0.0, 1.0)
		else:
			var t2 := clampf(q.distance_to(cq) / BATTLEFIELD_BLEND, 0.0, 1.0)
			h = lerpf(target, h, t2 * t2 * (3.0 - 2.0 * t2))
	# biên đảo chìm xuống biển
	var e := clampf((SIZE * 0.5 - maxf(absf(x), absf(z))) / 900.0, 0.0, 1.0)
	return lerpf(-25.0, h, e)


func _build_heights() -> void:
	heights.resize(HN * HN)
	for iz in HN:
		for ix in HN:
			heights[iz * HN + ix] = raw_height(-SIZE * 0.5 + ix * CELL, -SIZE * 0.5 + iz * CELL)


## Độ cao địa hình tại (x, z) — nội suy đúng theo tam giác của lưới.
func terrain_h(x: float, z: float) -> float:
	if battlefield:
		var hb := battlefield.height_at(x, z)
		if not is_nan(hb):
			return hb
	return grid_h(x, z)


## Độ cao lưới địa hình thô (không tính chiến trường); nhanh hơn terrain_h, dùng khi rải cây.
func grid_h(x: float, z: float) -> float:
	var fx := (x + SIZE * 0.5) / CELL
	var fz := (z + SIZE * 0.5) / CELL
	if fx < 0.0 or fz < 0.0 or fx >= SEG or fz >= SEG:
		return -25.0
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * HN + ix
	var h00 := heights[i]
	var h10 := heights[i + 1]
	var h01 := heights[i + HN]
	var h11 := heights[i + HN + 1]
	if tx + tz <= 1.0:
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


func _hcell(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, SEG) * HN + clampi(ix, 0, SEG)]


func _build_terrain_mesh() -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(HN * HN)
	normals.resize(HN * HN)
	colors.resize(HN * HN)
	var fields := [Color("5b7c31"), Color("6d8b38"), Color("88994a"), Color("a39b58"),
		Color("4d6c2b"), Color("7b9140"), Color("93a052"), Color("667a35")]
	for iz in HN:
		for ix in HN:
			var i := iz * HN + ix
			var h := heights[i]
			var x := -SIZE * 0.5 + ix * CELL
			var z := -SIZE * 0.5 + iz * CELL
			verts[i] = Vector3(x, h, z)
			var dx := _hcell(ix - 1, iz) - _hcell(ix + 1, iz)
			var dz := _hcell(ix, iz - 1) - _hcell(ix, iz + 1)
			normals[i] = Vector3(dx, 2.0 * CELL, dz).normalized()
			var slope := Vector2(dx, dz).length() / (2.0 * CELL)
			var n := _n_detail.get_noise_2d(x, z)
			var c: Color
			if h < 1.2:
				c = Color("b9a97c")
			elif h > 640.0 + n * 80.0:
				c = Color("eef1f4")
			elif slope > 0.6 or h > 420.0 + n * 60.0:
				c = Color("7a7264").lerp(Color("5d6a3e"), clampf(1.0 - (h - 380.0) / 200.0, 0.0, 0.6))
			elif Vector2(x * 1.25, z * 0.62).length() < 520.0:
				c = Color("7f9c4a")
			else:
				var k := absi(hash(Vector2i(floori(x / 170.0), floori(z / 230.0)))) % fields.size()
				c = fields[k]
				if h > 200.0:
					c = c.lerp(Color("4a6430"), clampf((h - 200.0) / 200.0, 0.0, 1.0))
			if not _forest.is_empty():
				c = c.lerp(Color("24381c"), _forest[i] * 0.95)   # nền rừng: nhìn xa vẫn thấy kín
			var f := 0.9 + n * 0.25
			colors[i] = Color(c.r * f, c.g * f, c.b * f)
	var idx := PackedInt32Array()
	idx.resize(SEG * SEG * 6)
	var j := 0
	for iz in SEG:
		for ix in SEG:
			var a := iz * HN + ix
			var b := a + HN
			var c2 := b + 1
			var d := a + 1
			idx[j] = a; idx[j + 1] = d; idx[j + 2] = b
			idx[j + 3] = d; idx[j + 4] = c2; idx[j + 5] = b
			j += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	# địa hình vẫn nhận bóng (máy bay, nhà) nhưng không tự đổ bóng: tránh vẽ lại 180k tam giác trong pass bóng
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(90000, 90000)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("2d5f7c")
	mat.roughness = 0.12
	mat.metallic = 0.25
	pm.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = pm
	mi.position.y = 0.05
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


# ---------------------------------------------------------------- sân bay
func _mat(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = color
		m.roughness = 0.95
		_mats[key] = m
	return _mats[key]


func _add_mesh(mesh: Mesh, color: Color, pos: Vector3, rot := Vector3.ZERO, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(color)
	mi.position = pos
	mi.rotation = rot
	(parent if parent else self).add_child(mi)
	return mi


func _build_airfield() -> void:
	var field := Node3D.new()
	field.name = "Airfield"
	add_child(field)
	var strip := PlaneMesh.new()
	strip.size = Vector2(RUNWAY_W, RUNWAY_LEN)
	_add_mesh(strip, Color("9a9468"), Vector3(0, FIELD_H + 0.04, 0), Vector3.ZERO, field)
	var mark := BoxMesh.new()
	mark.size = Vector3(2.4, 0.3, 5)
	var z := -RUNWAY_LEN * 0.5
	while z <= RUNWAY_LEN * 0.5:
		for x in [-RUNWAY_W * 0.5 - 2.0, RUNWAY_W * 0.5 + 2.0]:
			_add_mesh(mark, Color("f2efe6"), Vector3(x, FIELD_H + 0.15, z), Vector3.ZERO, field)
		z += 60.0
	# nhà chứa máy bay
	var body := BoxMesh.new()
	body.size = Vector3(26, 6, 22)
	var roof := CylinderMesh.new()
	roof.top_radius = 11.0
	roof.bottom_radius = 11.0
	roof.height = 26.0
	roof.radial_segments = 18
	var door := BoxMesh.new()
	door.size = Vector3(0.4, 5.5, 16)
	for k in 3:
		var hz := -170.0 + k * 36.0
		_add_mesh(body, Color("cfc3a0"), Vector3(-62, FIELD_H + 3.0, hz), Vector3.ZERO, field)
		var r := _add_mesh(roof, Color("cfc3a0"), Vector3(-62, FIELD_H + 6.0, hz), Vector3(0, 0, PI * 0.5), field)
		r.scale = Vector3(0.45, 1, 1)
		_add_mesh(door, Color("6b4b2e"), Vector3(-48.9, FIELD_H + 2.75, hz), Vector3.ZERO, field)
	# lều
	var tent := CylinderMesh.new()
	tent.top_radius = 0.0
	tent.bottom_radius = 3.2
	tent.height = 3.6
	tent.radial_segments = 4
	for k in 6:
		_add_mesh(tent, Color("8b875f"), Vector3(60 + (k % 3) * 9, FIELD_H + 1.8, -120 + (k / 3) * 10), Vector3(0, PI * 0.25, 0), field)
	# cột ống gió
	var pole := CylinderMesh.new()
	pole.top_radius = 0.1
	pole.bottom_radius = 0.12
	pole.height = 8.0
	_add_mesh(pole, Color("6b4b2e"), Vector3(32, FIELD_H + 4.0, 120), Vector3.ZERO, field)
	var sock := CylinderMesh.new()
	sock.top_radius = 0.25
	sock.bottom_radius = 0.6
	sock.height = 3.0
	_add_mesh(sock, Color("e0742c"), Vector3(33.5, FIELD_H + 7.6, 120), Vector3(0, 0, PI * 0.5), field)


# ---------------------------------------------------------------- cây & làng
func _multimesh(mesh: Mesh, items: Array, name_: String, shadows := false) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		mm.set_instance_transform(i, items[i][0])
		mm.set_instance_color(i, items[i][1])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = name_
	mmi.multimesh = mm
	if not shadows:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


## Đổi tầm nhìn của cây (theo khối) lúc đang chạy.
func set_tree_view_distance(d: float) -> void:
	tree_view_distance = d
	if countryside:
		countryside.set_far_distance(d)
	for group in ["TreesRound", "TreesConifer"]:
		var root := get_node_or_null(group)
		if root:
			for mmi: GeometryInstance3D in root.get_children():
				mmi.visibility_range_end = d


func set_clouds_visible(v: bool) -> void:
	var c := get_node_or_null("Clouds") as Node3D
	if c:
		c.visible = v


## Như _multimesh nhưng chia theo lưới `chunk` mét, mỗi khối có giới hạn tầm nhìn riêng.
func _multimesh_chunked(mesh: Mesh, items: Array, name_: String, chunk: float, view_dist: float) -> void:
	var groups := {}
	for it in items:
		var o: Vector3 = (it[0] as Transform3D).origin
		var key := Vector2i(floori(o.x / chunk), floori(o.z / chunk))
		if not groups.has(key):
			groups[key] = []
		groups[key].append(it)
	var root := Node3D.new()
	root.name = name_
	add_child(root)
	for key: Vector2i in groups:
		var list: Array = groups[key]
		var center := Vector3((key.x + 0.5) * chunk, 0.0, (key.y + 0.5) * chunk)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			var t: Transform3D = list[i][0]
			t.origin -= center
			mm.set_instance_transform(i, t)
			mm.set_instance_color(i, list[i][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.position = center
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = view_dist
		mmi.visibility_range_end_margin = 300.0
		root.add_child(mmi)


func _vc_mat(flat := true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	if flat:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	return m


func _build_trees() -> void:
	_rng.seed = 42
	var round_trees := []
	var cone_trees := []
	var tries := 0
	while round_trees.size() + cone_trees.size() < tree_count and tries < tree_count * 4:
		tries += 1
		var x := _rng.randf_range(-0.5, 0.5) * (SIZE - 1600.0)
		var z := _rng.randf_range(-0.5, 0.5) * (SIZE - 1600.0)
		if Vector2(x * 1.25, z * 0.62).length() < 700.0 or in_battlefield(x, z, 120.0):
			continue
		var h := terrain_h(x, z)
		if h < 3.0 or h > 520.0:
			continue
		if _n_forest.get_noise_2d(x, z) < 0.05 and _rng.randf() > 0.04:
			continue
		var sc := _rng.randf_range(0.7, 1.4)
		var v := _rng.randf()
		var b := Basis(Vector3.UP, v * TAU)
		if h > 220.0 or _rng.randf() < 0.25:
			var t := Transform3D(b.scaled(Vector3(3.4, 13.0, 3.4) * sc), Vector3(x, h + 6.2 * sc, z))
			cone_trees.append([t, Color("2c4d26") * (0.75 + v * 0.45)])
		else:
			var t2 := Transform3D(b.scaled(Vector3(4.2, 5.2, 4.2) * sc), Vector3(x, h + 4.6 * sc, z))
			round_trees.append([t2, Color("3f6a2a") * (0.75 + v * 0.45)])
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 7
	sphere.rings = 3
	sphere.material = _vc_mat()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 1.0
	cone.height = 1.0
	cone.radial_segments = 7
	cone.material = _vc_mat()
	_multimesh_chunked(sphere, round_trees, "TreesRound", 1500.0, tree_view_distance)
	_multimesh_chunked(cone, cone_trees, "TreesConifer", 1500.0, tree_view_distance)


func _build_villages() -> void:
	_rng.seed = 7
	var walls := []
	var roofs := []
	for v in 40:
		var cx := _rng.randf_range(-4500, 4500)
		var cz := _rng.randf_range(-4500, 4500)
		var h0 := terrain_h(cx, cz)
		if h0 < 4.0 or h0 > 160.0 or Vector2(cx, cz).length() < 900.0 or in_battlefield(cx, cz, 200.0):
			continue
		for k in _rng.randi_range(6, 17):
			var x := cx + _rng.randf_range(-80, 80)
			var z := cz + _rng.randf_range(-80, 80)
			var h := terrain_h(x, z)
			if h < 2.0:
				continue
			var w := _rng.randf_range(6, 11)
			var l := _rng.randf_range(8, 14)
			var a := _rng.randf() * PI
			walls.append([Transform3D(Basis(Vector3.UP, a).scaled(Vector3(w, 5, l)), Vector3(x, h + 2.0, z)), Color("e8dcc0")])
			roofs.append([Transform3D(Basis(Vector3.UP, a + PI * 0.25).scaled(Vector3(w * 0.72, 4.4, l * 0.72)), Vector3(x, h + 6.7, z)), Color("a4472e")])
	var box := BoxMesh.new()
	box.material = _vc_mat(false)
	var roof := CylinderMesh.new()
	roof.top_radius = 0.0
	roof.bottom_radius = 1.0
	roof.height = 1.0
	roof.radial_segments = 4
	roof.material = _vc_mat()
	_multimesh(box, walls, "Houses", true)
	_multimesh(roof, roofs, "Roofs", true)


# ---------------------------------------------------------------- rừng & làng (mô hình thật)
## Chọn vị trí làng và trang trại (trước khi dựng bản đồ rừng để chừa khoảng trống).
func _plan_villages() -> void:
	_rng.seed = 7
	for k in 2000:
		if villages.size() >= 70:
			break
		var x := _rng.randf_range(-4800.0, 4800.0)
		var z := _rng.randf_range(-4800.0, 4800.0)
		if not _site_ok(x, z, 340.0, 1100.0, 300.0, 70.0):
			continue
		if _too_close(x, z, villages, 520.0):
			continue
		villages.append(Vector3(x, z, _rng.randf_range(65.0, 135.0)))
	for k in 2000:
		if farms.size() >= 140:
			break
		var x := _rng.randf_range(-5000.0, 5000.0)
		var z := _rng.randf_range(-5000.0, 5000.0)
		if not _site_ok(x, z, 320.0, 1000.0, 120.0, 30.0):
			continue
		if _too_close(x, z, villages, 260.0) or _too_close(x, z, farms, 220.0):
			continue
		farms.append(Vector3(x, z, 30.0))


func _site_ok(x: float, z: float, max_h: float, airfield_r: float, bf_margin: float, probe: float) -> bool:
	var h := terrain_h(x, z)
	if h < 5.0 or h > max_h:
		return false
	if Vector2(x * 1.25, z * 0.62).length() < airfield_r or in_battlefield(x, z, bf_margin):
		return false
	for o: Vector2 in [Vector2(probe, 0), Vector2(-probe, 0), Vector2(0, probe), Vector2(0, -probe)]:
		var h2 := terrain_h(x + o.x, z + o.y)
		if h2 < 3.0 or absf(h2 - h) > probe * 0.4:
			return false   # dốc quá hoặc sát sông
	return true


static func _too_close(x: float, z: float, list: Array[Vector3], d: float) -> bool:
	for v in list:
		if Vector2(v.x - x, v.y - z).length() < d + v.z:
			return true
	return false


## Bản đồ rừng: phủ phần lớn đất liền, chừa sân bay, chiến trường, sông, núi cao, làng và trang trại.
func _build_forest_map() -> void:
	_forest.resize(HN * HN)
	for iz in HN:
		for ix in HN:
			var i := iz * HN + ix
			var x := -SIZE * 0.5 + ix * CELL
			var z := -SIZE * 0.5 + iz * CELL
			var h := heights[i]
			var a := 0.0
			if h >= 3.0 and not in_battlefield(x, z, 10.0):
				# phủ gần kín: chỉ chừa vài trảng cỏ nhỏ nơi nhiễu thấp nhất
				a = smoothstep(-0.6, -0.45, _n_forest.get_noise_2d(x, z))
				a *= 1.0 - smoothstep(520.0, 620.0, h)   # tới sát mép tuyết
				a *= smoothstep(850.0, 1050.0, Vector2(x * 1.25, z * 0.62).length())
				var slope := absf(_hcell(ix + 1, iz) - _hcell(ix - 1, iz)) + absf(_hcell(ix, iz + 1) - _hcell(ix, iz - 1))
				a *= 1.0 - smoothstep(2.2, 3.2, slope / (2.0 * CELL))
				if _hcell(ix + 1, iz) < 2.0 or _hcell(ix - 1, iz) < 2.0 or _hcell(ix, iz + 1) < 2.0 or _hcell(ix, iz - 1) < 2.0:
					a = 0.0   # bờ sông/biển
			_forest[i] = a
	for list in [villages, farms]:
		for v: Vector3 in list:
			var r := v.z + 60.0
			for iz in range(maxi(0, int((v.y - r + SIZE * 0.5) / CELL)), mini(SEG, int((v.y + r + SIZE * 0.5) / CELL) + 1) + 1):
				for ix in range(maxi(0, int((v.x - r + SIZE * 0.5) / CELL)), mini(SEG, int((v.x + r + SIZE * 0.5) / CELL) + 1) + 1):
					var d := Vector2(-SIZE * 0.5 + ix * CELL - v.x, -SIZE * 0.5 + iz * CELL - v.y).length()
					_forest[iz * HN + ix] *= smoothstep(v.z + 15.0, v.z + 60.0, d)


## Mức rừng 0..1 tại (x, z) (nội suy từ lưới).
func forest_at(x: float, z: float) -> float:
	if _forest.is_empty():
		return 0.0
	var fx := (x + SIZE * 0.5) / CELL
	var fz := (z + SIZE * 0.5) / CELL
	if fx < 0.0 or fz < 0.0 or fx >= SEG or fz >= SEG:
		return 0.0
	var ix := int(fx)
	var iz := int(fz)
	var tx := fx - ix
	var tz := fz - iz
	var i := iz * HN + ix
	return lerpf(lerpf(_forest[i], _forest[i + 1], tx), lerpf(_forest[i + HN], _forest[i + HN + 1], tx), tz)


## Thiên hướng cây lá kim (-0.4..0.4) để rừng có mảng thông và mảng cây lá rộng.
func forest_mix(x: float, z: float) -> float:
	return _n_detail.get_noise_2d(x * 0.25 + 900.0, z * 0.25) * 0.8


# ---------------------------------------------------------------- mây
func _cloud_texture() -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var blobs := []
	_rng.seed = 5
	for k in 16:
		blobs.append(Vector3(64 + _rng.randf_range(-30, 30), 64 + _rng.randf_range(-16, 16), _rng.randf_range(16, 40)))
	for y in sz:
		for x in sz:
			var a := 0.0
			for bl: Vector3 in blobs:
				var d := Vector2(x - bl.x, y - bl.y).length() / bl.z
				if d < 1.0:
					a += (1.0 - d) * (1.0 - d) * 0.55
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _build_clouds() -> void:
	var tex := _cloud_texture()
	var mats := []
	for shade in [1.0, 0.95, 0.89]:
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.albedo_color = Color(shade, shade, shade * 1.02, 0.9)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		mats.append(m)
	var root := Node3D.new()
	root.name = "Clouds"
	add_child(root)
	_rng.seed = 99
	for k in cloud_clusters:
		var cx := _rng.randf_range(-5500, 5500)
		var cz := _rng.randf_range(-5500, 5500)
		var cy := _rng.randf_range(750, 1250)
		for j in 7:
			var q := QuadMesh.new()
			var s := _rng.randf_range(180, 400)
			q.size = Vector2(s * 1.6, s)
			q.material = mats[j % 3]
			var mi := MeshInstance3D.new()
			mi.mesh = q
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = Vector3(cx + _rng.randf_range(-160, 160), cy + _rng.randf_range(-30, 30), cz + _rng.randf_range(-160, 160))
			root.add_child(mi)
