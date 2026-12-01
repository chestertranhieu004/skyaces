extends Node
## So sánh cảm giác ngắm chuột giữa góc nhìn bám đuôi và buồng lái.
## Kéo chuột rẽ đều sang phải, đo: tâm ngắm lệch tâm màn hình bao nhiêu (px) và camera nghiêng bao nhiêu độ.
## Kết quả [VIEWTEST] trong user://view_test.txt, ảnh trong user://ui_shots/.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var main
var _log: FileAccess


func _out(line: String) -> void:
	print(line)
	if _log:
		_log.store_line(line)
		_log.flush()


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	_out("[VIEWTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _measure(mode: CameraRig.Mode, label: String) -> Dictionary:
	var p: Player = Game.player
	Game.camera.mode = mode
	Game.aim.reset(p.basis.z)
	Game.aim.aim_pitch = 0.0
	var rate := deg_to_rad(25.0)
	var t := 0.0
	var roll_max := 0.0
	var bank_max := 0.0
	var aim_px := Vector2.ZERO
	var mid := Vector2.ZERO
	while t < 5.0:
		await get_tree().process_frame
		if get_tree().paused:
			main.set_paused(false)
		var dt := get_process_delta_time()
		t += dt
		Game.aim.aim_yaw = wrapf(Game.aim.aim_yaw - rate * dt, -PI, PI)
		if t > 2.5:
			var cam: Camera3D = Game.camera
			var cx := cam.global_basis.x
			roll_max = maxf(roll_max, rad_to_deg(absf(asin(clampf(cx.y, -1.0, 1.0)))))
			var lu := p.basis.transposed() * Vector3.UP
			bank_max = maxf(bank_max, rad_to_deg(absf(atan2(lu.x, lu.y))))
			mid = get_viewport().get_visible_rect().size * 0.5
			aim_px = cam.unproject_position(cam.global_position + Game.aim.direction() * 1000.0) - mid
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/turn_%s.png" % label)
	var r := {"roll": roll_max, "bank": bank_max, "aim_px": aim_px, "h": mid.y * 2.0}
	_out("[VIEWTEST] %s: camera nghiêng tối đa %.1f°, máy bay liệng %.0f°, tâm ngắm lệch tâm màn hình (%.0f, %.0f) px" % [label, r.roll, r.bank, aim_px.x, aim_px.y])
	return r


func _ready() -> void:
	_log = FileAccess.open("user://view_test.txt", FileAccess.WRITE)
	_out("[VIEWTEST] start")
	main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	Game.aim.sensitivity = 0.0
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 9999.0
	for i in 60:
		await get_tree().process_frame

	var chase: Dictionary = await _measure(CameraRig.Mode.CHASE, "chase")
	var cock: Dictionary = await _measure(CameraRig.Mode.COCKPIT, "cockpit")
	_check("A_turn_banks_plane", cock.bank > 30.0, "bank=%.0f°" % cock.bank)
	_check("B_cockpit_horizon_level_like_chase", cock.roll < 5.0 and chase.roll < 5.0, "chase=%.1f° cockpit=%.1f°" % [chase.roll, cock.roll])
	# tâm ngắm phải đứng gần cùng một chỗ trên màn hình ở cả hai góc nhìn (không trôi theo thân máy bay)
	_check("C_aim_reticle_steady", absf(cock.aim_px.x) < 0.05 * cock.h, "cockpit dx=%.0f px" % cock.aim_px.x)

	Game.camera.mode = CameraRig.Mode.CHASE
	_check("Z_alive", Game.player.alive)
	_out("[VIEWTEST] DONE fails=%d" % _fails)
	get_tree().quit()
