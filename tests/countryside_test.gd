extends Node
## Kiểm tra rừng/làng ngoài chiến trường (Countryside): số cây, số nhà, không mọc trên sân bay/chiến trường/nước,
## thời gian tải, FPS theo mức đồ hoạ, ảnh chụp user://ui_shots/cs_*.png. Kết quả [CSTEST].

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _main: Node


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[CSTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/cs_%s.png" % name)


func _place(pos: Vector3, yaw: float, pitch := 0.0) -> void:
	var p: Player = Game.player
	p.position = pos
	p.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	p.vel = p.basis.z * 50.0
	Game.camera.snap()


func _fps(seconds: float) -> float:
	var frames := 0
	var t := 0.0
	while t < seconds:
		await get_tree().process_frame
		t += get_process_delta_time()
		frames += 1
	return frames / maxf(t, 0.001)


## Duyệt mọi cây (toạ độ thế giới) của một nhóm MultiMesh.
func _origins(root: Node) -> Array:
	var out := []
	for mmi: MultiMeshInstance3D in root.get_children():
		var mm := mmi.multimesh
		for i in mm.instance_count:
			out.append(mmi.position + mm.get_instance_transform(i).origin)
	return out


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	var t0 := Time.get_ticks_msec()
	_main = MAIN.instantiate()
	add_child(_main)
	var load_ms := Time.get_ticks_msec() - t0
	await _wait(5)
	if Game.world.countryside and not Game.world.countryside.is_built:
		await Game.world.countryside.built
	print("[CSTEST] countryside ready after %d ms" % (Time.get_ticks_msec() - t0))
	Game.aim.sensitivity = 0.0
	var w: World = Game.world
	var cs := w.countryside
	_check("A_built", cs != null and cs.tree_count > 100000 and cs.building_count > 600,
		"trees=%d buildings=%d villages=%d farms=%d load=%d ms" % [cs.tree_count if cs else 0, cs.building_count if cs else 0, w.villages.size(), w.farms.size(), load_ms])
	if cs == null:
		print("[CSTEST] DONE fails=%d" % _fails)
		get_tree().quit()
		return
	# chỉ lấy cây gần (mỗi cây xuất hiện đúng một lần ở nhóm này)
	var bad_air := 0
	var bad_bf := 0
	var bad_water := 0
	var n := 0
	var forest := cs.get_node("Forest")
	for mmi: MultiMeshInstance3D in forest.get_children():
		if cs._groups["tree"].has(mmi):
			var mm := mmi.multimesh
			for i in mm.instance_count:
				var o := mmi.position + mm.get_instance_transform(i).origin
				n += 1
				if Vector2(o.x * 1.25, o.z * 0.62).length() < 820.0:
					bad_air += 1
				if w.in_battlefield(o.x, o.z):
					bad_bf += 1
				if o.y < 2.0:
					bad_water += 1
	_check("B_trees_counted", n == cs.tree_count, "%d/%d" % [n, cs.tree_count])
	_check("B_no_trees_airfield", bad_air == 0, str(bad_air))
	_check("B_no_trees_battlefield", bad_bf == 0, str(bad_bf))
	_check("B_no_trees_in_water", bad_water == 0, str(bad_water))
	var bad_house := 0
	for o: Vector3 in _origins(cs.get_node("Villages")):
		if w.in_battlefield(o.x, o.z) or o.y < 2.0:
			bad_house += 1
	_check("C_houses_on_land", bad_house == 0, str(bad_house))

	_main.start_game(Game.StartMode.AIR)
	_main._wave_t = 999.0
	var v: Vector3 = w.villages[0]
	var hv := w.terrain_h(v.x, v.y)
	var bfc := w.battlefield.rect().get_center()
	for q in [Game.Quality.LOW, Game.Quality.MEDIUM, Game.Quality.HIGH]:
		Game.quality = q
		_main.apply_quality(q)
		Game.camera.mode = CameraRig.Mode.CHASE
		_place(Vector3(-1500, 380, -1200), PI * 0.75, 0.15)   # trên rừng phía nam, nhìn ra xa
		await _wait(20)
		var f1 := await _fps(3.0)
		await _shot("q%d_forest" % q)
		_place(Vector3(v.x + 260, hv + 90.0, v.y + 260), PI * 1.25, 0.2)   # bay thấp tới làng
		await _wait(20)
		var f2 := await _fps(3.0)
		await _shot("q%d_village" % q)
		_place(Vector3(bfc.x - 150, w.battlefield.position.y + 320.0, bfc.y - 1000.0), 0.0)
		await _wait(20)
		var f3 := await _fps(3.0)
		await _shot("q%d_battlefield" % q)
		print("[CSTEST] fps quality=%d forest=%.1f village=%.1f battlefield=%.1f" % [q, f1, f2, f3])
	var saved := ConfigFile.new()
	saved.load(Game.SAVE_PATH)
	Game.quality = int(saved.get_value("settings", "quality", Game.Quality.HIGH)) as Game.Quality
	_main.go_to_menu()
	print("[CSTEST] DONE fails=%d" % _fails)
	get_tree().quit()
