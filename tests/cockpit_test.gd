extends Node
## Kiểm tra góc nhìn buồng lái: bật/tắt đúng phần mô hình, kim đồng hồ chạy, chụp ảnh.
## Chạy scene này (F6); ảnh lưu vào user://ui_shots/, xem kết quả [CKTEST] trong Output.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _main: Node


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[CKTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/%s.png" % name)
	print("[CKTEST] shot %s" % name)


func _needle(name: String) -> float:
	var ck: CockpitView = Game.player.visual.cockpit
	var nd: Node3D = ck.model.find_child(name, true, false)
	return rad_to_deg(nd.rotation.z)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	Game.player_plane = "sopwith_camel"   # bài test này dành cho buồng lái Sopwith (không lưu cfg)
	_main = MAIN.instantiate()
	add_child(_main)
	await _wait(5)
	var v: PlaneVisual = Game.player.visual
	_check("A_player_has_cockpit", v.cockpit != null)
	_check("A_cockpit_hidden_in_menu", not v.cockpit.visible and v.fuselage.visible)
	_check("A_eye_from_glb", v.cockpit.eye.distance_to(Vector3(0, 0.8, -0.72)) < 0.01, str(v.cockpit.eye))
	_main.start_game(Game.StartMode.RUNWAY)
	_main._wave_t = 999.0
	Game.camera.mode = CameraRig.Mode.COCKPIT
	await _wait(30)
	_check("B_cockpit_on", v.cockpit.visible and not v.fuselage.visible and not v.pilot.visible)
	await _shot("cockpit_runway")
	_main.start_game(Game.StartMode.AIR)
	_main._wave_t = 3.0
	Game.camera.mode = CameraRig.Mode.COCKPIT
	await _wait(240)
	var p: Player = Game.player
	var checks := [["Needle_MPH", p.speed * 3.6, 0.0, 300.0], ["Needle_RPM", p.throttle * 100.0, 0.0, 100.0],
		["Needle_FEET", (p.position.y - p.gear_h) / 1000.0, 0.0, 3.0], ["Needle_OIL", p.vel.y, -20.0, 20.0],
		["Needle_AIR", p.gforce, -1.0, 5.0]]
	for c in checks:
		var expd := -45.0 + 270.0 * clampf((c[1] - c[2]) / (c[3] - c[2]), 0.0, 1.0)
		var got := _needle(c[0])
		_check("C_sync_" + c[0], absf(rad_to_deg(angle_difference(deg_to_rad(got), deg_to_rad(expd)))) < 3.0, "value=%.2f needle=%.1f° expect=%.1f°" % [c[1], got, expd])
	_check("C_hud_panel_hidden", not _main.ui.get_node("HUD/FlightPanel").visible)
	print("[CKTEST] fps=%d" % Engine.get_frames_per_second())
	await _shot("cockpit_air")
	var enemy_ok := true
	for e in Game.enemies:
		if e.visual and e.visual.cockpit != null:
			enemy_ok = false
	_check("D_enemies_no_cockpit", enemy_ok, "enemies=%d" % Game.enemies.size())
	Game.camera.mode = CameraRig.Mode.CHASE
	await _wait(5)
	_check("E_back_to_chase", not v.cockpit.visible and v.fuselage.visible and v.pilot.visible)
	_check("E_hud_panel_shown", _main.ui.get_node("HUD/FlightPanel").visible)
	await _shot("chase_after_cockpit")
	print("[CKTEST] DONE fails=%d" % _fails)
	get_tree().quit()
