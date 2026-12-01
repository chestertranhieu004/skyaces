extends Node
## Kiểm tra mẫu máy bay: đổi mô hình người chơi theo PlaneCatalog, buồng lái WW2 (kim chạy theo HUD),
## máy bay địch dùng mô hình Luftwaffe. Ảnh lưu vào user://ui_shots/planes_*.png, kết quả [PLTEST].
## Không ghi đè lựa chọn máy bay đã lưu của người chơi (đổi trực tiếp Game.player_plane, không lưu cfg).

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _main: Node


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[PLTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/planes_%s.png" % name)


func _select(id: String) -> void:
	Game.player_plane = id
	Game.player_plane_changed.emit(id)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	var saved_plane := Game.player_plane
	_main = MAIN.instantiate()
	add_child(_main)
	await _wait(5)
	Game.aim.sensitivity = 0.0
	var p: Player = Game.player
	var v: PlaneVisual = p.visual
	var btn: Button = _main.ui.get_node("%BtnPlane")
	_check("A_menu_button", btn.visible and btn.text.begins_with("Máy bay: "), btn.text)
	var before := Game.player_plane
	btn.pressed.emit()
	await _wait(2)
	_check("A_button_cycles", Game.player_plane == PlaneCatalog.next_player(before), "%s -> %s" % [before, Game.player_plane])
	_check("A_button_text", btn.text == "Máy bay: " + PlaneCatalog.find(Game.player_plane)["title"], btn.text)
	Game.set_player_plane(saved_plane)   # nút đã lưu lựa chọn: trả lại như cũ

	for info in PlaneCatalog.PLAYER:
		var id: String = info["id"]
		_select(id)
		await _wait(3)
		_check("B_model_" + id, v.model.scene_file_path == info["model"], v.model.scene_file_path)
		_check("B_gear_" + id, p.gear_h > 0.5 and p.gear_h < 3.0, "gear_h=%.2f" % p.gear_h)
		var nprops := 2 if id == "pe2" else 1
		_check("B_props_" + id, v._props.size() == nprops, "props=%d" % v._props.size())
		var model_glb := (load(info["model"]) as PackedScene).instantiate() as Node3D
		for piv in v._props:
			var orig := model_glb.get_node_or_null(NodePath(String(piv.name).trim_suffix("Pivot"))) as Node3D
			if orig and orig.position != Vector3.ZERO:
				_check("B_prop_axis_" + id + "_" + piv.name, Vector2(piv.position.x, piv.position.y).distance_to(Vector2(orig.position.x, orig.position.y)) < 0.005, "pivot=%s hub=%s" % [piv.position, orig.position])
		model_glb.free()
		_main.start_game(Game.StartMode.AIR)
		_main._wave_t = 999.0
		Game.camera.mode = CameraRig.Mode.CHASE
		await _wait(40)
		await _shot(id + "_chase")
		Game.camera.mode = CameraRig.Mode.COCKPIT
		await _wait(60)
		var ck := v.cockpit
		_check("C_cockpit_on_" + id, ck != null and ck.visible and not v.fuselage.visible)
		if ck and id != "sopwith_camel":
			var dup := ck.model.find_children("Propeller*", "Node3D", false, false)
			_check("C_no_static_prop_" + id, dup.is_empty(), str(dup))
			_check("C_exterior_hidden_" + id, (v.canopy == null or not v.canopy.visible) and (v.cockpit_rim == null or not v.cockpit_rim.visible) and (v.pilot == null or not v.pilot.visible))
			var keys := ["speed", "throttle", "alt", "vs"] + ([] if id == "i16" else ["g"])
			var ok := true
			var bad := ""
			for k in keys:
				if not ck._needles.has(k):
					ok = false
					bad += k + " "
			_check("C_needles_" + id, ok, "thiếu: " + bad)
			if ck._needles.has("speed"):
				var nd: Node3D = ck._needles["speed"][0][0]
				var tip := CockpitView._needle_tip(nd)
				var k := clampf(p.speed * 3.6 / 300.0, 0.0, 1.0)
				var got := nd.rotation.z + tip.angle()
				var expd := PI * (1.75 + 1.5 * k)
				_check("C_speed_needle_" + id, absf(angle_difference(got, expd)) < deg_to_rad(3.0),
					"v=%d km/h got=%.1f° expect=%.1f°" % [p.speed * 3.6, rad_to_deg(wrapf(got, 0, TAU)), rad_to_deg(wrapf(expd, 0, TAU))])
			_check("C_eye_" + id, ck.eye.y > 0.5 and ck.eye.y < 1.3, str(ck.eye))
		await _shot(id + "_cockpit")
		Game.camera.mode = CameraRig.Mode.CHASE
		_main.go_to_menu()
		await _wait(3)

	_select(saved_plane)
	_main.start_game(Game.StartMode.AIR)
	Game.wave = 5
	_main._wave_t = 0.0
	await _wait(10)
	var ids := []
	var ok_e := Game.enemies.size() > 0
	for e in Game.enemies:
		var mid: String = e.visual.model_id
		ids.append(mid)
		var info := PlaneCatalog.find(mid)
		if info.is_empty() or PlaneCatalog.player_index(mid) >= 0 or e.visual.model.scene_file_path != info["model"]:
			ok_e = false
	_check("D_enemy_luftwaffe", ok_e, str(ids))
	var sel := {}
	for i in 400:
		sel[PlaneCatalog.random_enemy(5)] = true
	_check("D_enemy_variety", sel.size() == PlaneCatalog.ENEMY.size(), str(sel.keys()))
	_check("D_no_me262_wave1", not range(200).map(func(_i: int) -> String: return PlaneCatalog.random_enemy(1)).has("me262_a"))
	print("[PLTEST] fps=%d" % Engine.get_frames_per_second())
	_main.go_to_menu()
	print("[PLTEST] DONE fails=%d" % _fails)
	get_tree().quit()
