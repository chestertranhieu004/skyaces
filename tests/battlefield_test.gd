extends Node
## Kiểm tra chiến trường mặt trận: nạp dữ liệu, độ cao khớp địa hình, FPS theo mức đồ hoạ, ảnh chụp.
## Ảnh lưu vào user://ui_shots/bf_*.png, kết quả [BFTEST]. Không lưu thay đổi mức đồ hoạ vào cfg.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _main: Node


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[BFTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/bf_%s.png" % name)


## Đặt máy bay người chơi tại vị trí/hướng cho trước, bay thẳng.
func _place(pos: Vector3, yaw: float, speed := 50.0) -> void:
	var p: Player = Game.player
	p.position = pos
	p.basis = Basis(Vector3.UP, yaw)
	p.vel = p.basis.z * speed
	Game.camera.snap()


func _fps(seconds: float) -> float:
	var frames := 0
	var t := 0.0
	while t < seconds:
		await get_tree().process_frame
		t += get_process_delta_time()
		frames += 1
	return frames / maxf(t, 0.001)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	var t0 := Time.get_ticks_msec()
	_main = MAIN.instantiate()
	add_child(_main)
	var load_ms := Time.get_ticks_msec() - t0
	await _wait(5)
	Game.aim.sensitivity = 0.0
	var w: World = Game.world
	var bf := w.battlefield
	_check("A_loaded", bf != null and bf.get_child_count() == 36, "chunks=%d load=%d ms" % [bf.get_child_count() if bf else 0, load_ms])
	if bf == null:
		print("[BFTEST] DONE fails=%d" % _fails)
		get_tree().quit()
		return
	var r := bf.rect()
	_check("A_rect", r.size.is_equal_approx(Vector2(2400, 2400)), str(r))
	# độ cao: so terrain_h với lưới gốc tại vài điểm nút lưới
	var worst := 0.0
	for k in 50:
		var ix := randi_range(0, 600)
		var iz := randi_range(0, 600)
		var x := r.position.x + ix * 4.0
		var z := r.position.y + iz * 4.0
		worst = maxf(worst, absf(w.terrain_h(x, z) - (bf.position.y + bf.heights[iz * 601 + ix])))
	_check("B_height_matches_grid", worst < 0.01, "max err=%.4f" % worst)
	var inside := Vector2(r.get_center().x + 300, r.get_center().y)
	_check("B_ground_h_inside", absf(Game.ground_h(inside.x, inside.y) - bf.height_at(inside.x, inside.y)) < 0.01)
	var e := r.position.y - 5.0
	_check("B_seam_continuous", absf(w.terrain_h(0, e) - w.terrain_h(0, r.position.y + 1.0)) < 3.0, "outside=%.1f inside=%.1f" % [w.terrain_h(0, e), w.terrain_h(0, r.position.y + 1.0)])

	_main.start_game(Game.StartMode.AIR)
	_main._wave_t = 999.0
	var c := r.get_center()
	for q in [Game.Quality.LOW, Game.Quality.MEDIUM, Game.Quality.HIGH]:
		Game.quality = q
		_main.apply_quality(q)
		Game.camera.mode = CameraRig.Mode.CHASE
		_place(Vector3(c.x - 150, bf.position.y + 320.0, r.position.y + 200.0), 0.0)
		await _wait(20)
		var f1 := await _fps(3.0)
		await _shot("q%d_high" % q)
		_place(Vector3(c.x + 60, bf.position.y + 70.0, c.y - 500.0), 0.0)
		await _wait(20)
		var f2 := await _fps(3.0)
		await _shot("q%d_low" % q)
		print("[BFTEST] fps quality=%d at320m=%.1f at70m=%.1f" % [q, f1, f2])
	Game.camera.mode = CameraRig.Mode.COCKPIT
	_place(Vector3(c.x + 40, bf.position.y + 60.0, c.y - 300.0), 0.0)
	await _wait(30)
	await _shot("cockpit")
	Game.camera.mode = CameraRig.Mode.CHASE
	_place(Vector3(0, 500, -200), 0.0)
	await _wait(20)
	await _shot("from_airfield")
	var saved := ConfigFile.new()
	saved.load(Game.SAVE_PATH)
	Game.quality = int(saved.get_value("settings", "quality", Game.Quality.HIGH)) as Game.Quality
	_main.go_to_menu()
	print("[BFTEST] DONE fails=%d" % _fails)
	get_tree().quit()
