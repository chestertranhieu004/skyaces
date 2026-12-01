class_name Countryside
extends Node3D
## Vùng quê ngoài chiến trường: rừng phủ gần kín đảo và làng mạc, dùng lại mô hình của chiến trường
## (assets/battlefield/props: vân sam, thông, bạch dương, sồi; House, Church, Ruin).
## - Rừng: lưới rải ngẫu nhiên theo bản đồ rừng của World (World.forest_at), gom theo ô CHUNK mét × từng loài
##   thành MultiMesh. Gần: cây đầy đủ; vừa: cây LOD; xa: một phần cây LOD phóng to để rừng vẫn kín khi nhìn xa.
## - Tính toán chạy ở luồng nền (WorkerThreadPool, mỗi hàng ô một việc) nên không kéo dài lúc tải;
##   xong thì tạo node ở luồng chính và phát `built`.
## - Làng: theo World.villages (x, z, bán kính), nhà xếp hai bên đường, nhà thờ ở làng lớn, một ít nhà đổ nát.

signal built

const CHUNK := 600.0        ## ô gom cây/nhà gần
const CHUNK_FAR := 1800.0   ## ô gom cây xa (bội số của CHUNK)
const FAR_EVERY := 7        ## cứ ngần này cây thì có một cây ở tầng xa
const CONIFERS := ["Spruce_A", "Spruce_B", "Pine_Tall", "Spruce_Young"]
const CONIFER_W := [0.35, 0.3, 0.2, 0.15]
const BROADLEAF := ["Birch_A", "Birch_B", "Oak_A", "Oak_B"]
const BROADLEAF_W := [0.3, 0.2, 0.25, 0.25]

## Mật độ cây trong lõi rừng (cây/km²). Giảm nếu máy yếu hoặc dựng lâu.
var density := 8000.0
var tree_count := 0
var building_count := 0
var is_built := false
var gen_ms := 0   ## thời gian tính ở luồng nền

var _world: World
var _bf: Battlefield
var _rng := RandomNumberGenerator.new()
var _groups := {"tree": [], "tree_lod": [], "tree_far": [], "big": []}
var _far_end := 2000.0
var _q := 0
var _forest_task := -1
var _village_task := -1
var _t0 := 0
var _nchunks := 0
var _species: Array = []   ## tên mô hình cây đầy đủ (CONIFERS + BROADLEAF)
var _lods: Array = []      ## tên mô hình LOD
var _lod_of: Array = []    ## chỉ số loài -> chỉ số LOD
var _rows: Array = []      ## kết quả từng hàng ô
var _houses := {}          ## Vector2i ô -> {mô hình -> PackedFloat32Array}


func setup(world: World, bf: Battlefield) -> void:
	_world = world
	_bf = bf


func build(q: int) -> void:
	_q = q
	for kind: String in ["Forest", "Villages"]:
		var root := Node3D.new()
		root.name = kind
		add_child(root)
	_species = CONIFERS + BROADLEAF
	var lod: Dictionary = _bf.meta["lod"]
	for s: String in _species:
		var ln: String = lod.get(s, "LOD_Conifer")
		if not _lods.has(ln):
			_lods.append(ln)
		_lod_of.append(_lods.find(ln))
	_nchunks = int(World.SIZE / CHUNK)
	_rows.resize(_nchunks)
	process_mode = Node.PROCESS_MODE_ALWAYS   # vẫn dựng tiếp khi game đang dừng ở menu
	_t0 = Time.get_ticks_msec()
	_forest_task = WorkerThreadPool.add_group_task(_gen_row, _nchunks, -1, true, "Countryside forest")
	_village_task = WorkerThreadPool.add_task(_build_villages, true, "Countryside villages")


func _process(_dt: float) -> void:
	if _forest_task < 0 or not WorkerThreadPool.is_group_task_completed(_forest_task) \
			or not WorkerThreadPool.is_task_completed(_village_task):
		return
	_wait_tasks()
	gen_ms = Time.get_ticks_msec() - _t0
	var t := Time.get_ticks_msec()
	_emit_forest()
	for key: Vector2i in _houses:
		var d: Dictionary = _houses[key]
		for name_: String in d:
			_add_mm($Villages, name_, key, CHUNK, d[name_], "big")
	_houses = {}
	apply_quality(_q)
	is_built = true
	set_process(false)
	print("[Countryside] cây %d, nhà %d: tính %d ms (luồng nền), tạo node %d ms" % [tree_count, building_count, gen_ms, Time.get_ticks_msec() - t])
	built.emit()


func _wait_tasks() -> void:
	if _forest_task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_forest_task)
		_forest_task = -1
	if _village_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_village_task)
		_village_task = -1


func _exit_tree() -> void:
	_wait_tasks()


# ---------------------------------------------------------------- rừng
## Dựng một hàng ô CHUNK (chạy song song trên nhiều luồng, mỗi hàng có bộ số ngẫu nhiên riêng nên kết quả cố định).
func _gen_row(r: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1941 + r * 7919
	var half := World.SIZE * 0.5 - 700.0
	var cells := int(CHUNK / sqrt(1.0e6 / density))
	var sp := CHUNK / cells
	var z0 := -World.SIZE * 0.5 + r * CHUNK
	var fz := floori((z0 + CHUNK * 0.5) / CHUNK_FAR)
	var near := {}   ## Vector2i -> Array[PackedFloat32Array] theo _species
	var mid := {}    ## Vector2i -> Array[PackedFloat32Array] theo _lods
	var far := {}    ## Vector2i ô xa -> Array[PackedFloat32Array] theo _lods
	var count := 0
	for c in _nchunks:
		var x0 := -World.SIZE * 0.5 + c * CHUNK
		var key := Vector2i(floori((x0 + 1.0) / CHUNK), floori((z0 + 1.0) / CHUNK))
		var ccx := (key.x + 0.5) * CHUNK
		var ccz := (key.y + 0.5) * CHUNK
		var nb: Array[PackedFloat32Array] = []
		nb.resize(_species.size())
		var mb: Array[PackedFloat32Array] = []
		mb.resize(_lods.size())
		var fkey := Vector2i(floori((x0 + CHUNK * 0.5) / CHUNK_FAR), fz)
		if not far.has(fkey):
			var fb: Array[PackedFloat32Array] = []
			fb.resize(_lods.size())
			far[fkey] = fb
		var fbuf: Array[PackedFloat32Array] = far[fkey]
		var fcx := (fkey.x + 0.5) * CHUNK_FAR
		var fcz := (fkey.y + 0.5) * CHUNK_FAR
		var n := 0
		for iz in cells:
			for ix in cells:
				var x := x0 + (ix + rng.randf()) * sp
				var z := z0 + (iz + rng.randf()) * sp
				if absf(x) > half or absf(z) > half:
					continue
				var a := _world.forest_at(x, z)
				if a <= 0.0 or rng.randf() > a:
					continue
				var h := _world.grid_h(x, z)
				if h < 3.0:
					continue   # bờ nước
				var conifer_p := clampf(0.4 + (h - 80.0) / 300.0 + _world.forest_mix(x, z), 0.05, 0.95)
				var si: int
				if rng.randf() < conifer_p:
					si = _pick(rng, CONIFER_W)
				else:
					si = CONIFERS.size() + _pick(rng, BROADLEAF_W)
				var li: int = _lod_of[si]
				var sc := rng.randf_range(0.85, 1.45) * lerpf(0.75, 1.0, a)
				var yaw := rng.randf() * TAU
				var cs := cos(yaw)
				var sn := sin(yaw)
				var y := h - 0.3
				var row := [cs * sc, 0.0, sn * sc, x - ccx, 0.0, sc, 0.0, y, -sn * sc, 0.0, cs * sc, z - ccz]
				nb[si].append_array(row)
				mb[li].append_array(row)
				n += 1
				if (count + n) % FAR_EVERY == 0:
					fbuf[li].append_array([cs * sc * 2.3, 0.0, sn * sc * 2.3, x - fcx, 0.0, sc * 1.3, 0.0, y, -sn * sc * 2.3, 0.0, cs * sc * 2.3, z - fcz])
		if n > 0:
			near[key] = nb
			mid[key] = mb
		count += n
	_rows[r] = {"near": near, "mid": mid, "far": far, "count": count}


static func _pick(rng: RandomNumberGenerator, w: Array) -> int:
	var r := rng.randf()
	for i in w.size():
		r -= w[i]
		if r <= 0.0:
			return i
	return w.size() - 1


## Tạo MultiMesh từ kết quả các hàng (luồng chính).
func _emit_forest() -> void:
	var root: Node3D = $Forest
	var far_all := {}
	tree_count = 0
	for res: Dictionary in _rows:
		tree_count += int(res["count"])
		for key: Vector2i in res["near"]:
			_emit_bufs(root, key, CHUNK, _species, res["near"][key], "tree")
			_emit_bufs(root, key, CHUNK, _lods, res["mid"][key], "tree_lod")
		for fkey: Vector2i in res["far"]:
			var fb: Array = res["far"][fkey]
			if not far_all.has(fkey):
				far_all[fkey] = fb.duplicate()
			else:
				var acc: Array = far_all[fkey]
				for i in fb.size():
					acc[i].append_array(fb[i])
	for fkey: Vector2i in far_all:
		_emit_bufs(root, fkey, CHUNK_FAR, _lods, far_all[fkey], "tree_far")
	_rows = []


func _emit_bufs(root: Node3D, key: Vector2i, chunk: float, names: Array, bufs: Array, kind: String) -> void:
	for i in bufs.size():
		var buf: PackedFloat32Array = bufs[i]
		if buf.is_empty():
			continue
		_add_mm(root, names[i], key, chunk, buf, kind)


func _add_mm(root: Node3D, name_: String, key: Vector2i, chunk: float, buf: PackedFloat32Array, kind: String) -> void:
	var mesh := _bf.prop_mesh(name_)
	if mesh == null:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = buf.size() / 12
	mm.buffer = buf
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "%s_%d_%d" % [name_, key.x, key.y]
	mmi.multimesh = mm
	mmi.position = Vector3((key.x + 0.5) * chunk, 0.0, (key.y + 0.5) * chunk)
	mmi.material_override = _bf.shared_material()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == "big" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mmi)
	_groups[kind].append(mmi)


## Thêm một vật thể vào bộ đệm MultiMesh (12 số/vật thể, toạ độ tính từ tâm ô).
func _push(dict: Dictionary, key: Vector2i, name_: String, pos: Vector3, yaw: float, s: Vector3, chunk: float) -> void:
	if not dict.has(key):
		dict[key] = {}
	var d: Dictionary = dict[key]
	if not d.has(name_):
		d[name_] = PackedFloat32Array()
	var buf: PackedFloat32Array = d[name_]
	d[name_] = PackedFloat32Array()   # bỏ tham chiếu trong từ điển để nối thêm tại chỗ (không sao chép cả mảng)
	var c := cos(yaw)
	var sn := sin(yaw)
	var ox := pos.x - (key.x + 0.5) * chunk
	var oz := pos.z - (key.y + 0.5) * chunk
	buf.append_array([c * s.x, 0.0, sn * s.z, ox, 0.0, s.y, 0.0, pos.y, -sn * s.x, 0.0, c * s.z, oz])
	d[name_] = buf


# ---------------------------------------------------------------- làng
func _build_villages() -> void:
	_rng.seed = 1812
	var items := _houses
	for v: Vector3 in _world.villages:
		var cx := v.x
		var cz := v.y
		var r := v.z
		var a := _rng.randf() * PI
		var dir := Vector2(cos(a), sin(a))
		var side := Vector2(-dir.y, dir.x)
		var streets := [[dir, side]]
		if r > 95.0:
			streets.append([side, dir])   # làng lớn: thêm một phố cắt ngang
		if r > 105.0 or (r > 80.0 and _rng.randf() < 0.4):
			_place(items, "Church", Vector2(cx, cz) + side * 22.0, a)
		for st: Array in streets:
			var d: Vector2 = st[0]
			var s: Vector2 = st[1]
			var t := -r
			while t < r:
				for sgn: float in [-1.0, 1.0]:
					if _rng.randf() < 0.12:
						continue   # khoảng trống giữa các nhà
					var off := sgn * _rng.randf_range(13.0, 17.0)
					var p := Vector2(cx, cz) + d * t + s * off
					if Vector2(t, off).length() < 30.0:
						continue   # chừa quảng trường giữa làng
					var yaw := atan2(-s.x * sgn, -s.y * sgn) + _rng.randf_range(-0.12, 0.12)   # mặt nhà quay ra phố
					var model := "Ruin" if _rng.randf() < 0.14 else "House"
					_place(items, model, p, yaw)
					# nhà phụ / kho phía sau
					if _rng.randf() < 0.35:
						_place(items, "House", p + s * sgn * _rng.randf_range(18.0, 24.0), yaw + _rng.randf_range(-0.3, 0.3), 0.7)
				t += _rng.randf_range(15.0, 20.0)
	for f: Vector3 in _world.farms:
		var a2 := _rng.randf() * TAU
		for j in _rng.randi_range(2, 4):
			var p2 := Vector2(f.x, f.y) + Vector2(cos(a2 + j * 1.7), sin(a2 + j * 1.7)) * _rng.randf_range(8.0, 18.0)
			_place(items, "House" if _rng.randf() > 0.15 else "Ruin", p2, a2 + j * PI * 0.5, _rng.randf_range(0.75, 1.0))


func _place(items: Dictionary, model: String, p: Vector2, yaw: float, scale := 1.0) -> void:
	var h := _world.terrain_h(p.x, p.y)
	if h < 2.5 or _world.in_battlefield(p.x, p.y, 20.0):
		return
	var s := scale * _rng.randf_range(0.9, 1.1)
	_push(items, Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK)), model, Vector3(p.x, h - 0.4, p.y), yaw, Vector3.ONE * s, CHUNK)
	building_count += 1


# ---------------------------------------------------------------- tầm nhìn
## q: mức đồ hoạ; khoảng nhìn giống cây trong chiến trường để hai vùng liền mạch.
func apply_quality(q: int) -> void:
	_q = clampi(q, 0, 2)
	var tn: float = Battlefield.TREE_NEAR[_q]
	var tf: float = Battlefield.TREE_FAR[_q]
	for g in _groups["tree"]:
		Battlefield._range(g, 0.0, tn)
	for g in _groups["tree_lod"]:
		Battlefield._range(g, tn, tf)
	for g in _groups["tree_far"]:
		Battlefield._range(g, tf, maxf(_far_end, tf + 200.0))
	for g in _groups["big"]:
		Battlefield._range(g, 0.0, Battlefield.BIG_FAR[_q])


## Tầm nhìn xa nhất của rừng (World.set_tree_view_distance).
func set_far_distance(d: float) -> void:
	_far_end = d
	apply_quality(_q)
