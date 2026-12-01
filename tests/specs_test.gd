extends Node
## Kiểm tra thông số thật của máy bay (data/plane_specs.json): đọc tệp, hệ số stats(), áp lên máy bay người chơi
## (tốc độ tối đa đo thực tế khi bay bằng), địch (giáp, bán kính trúng đạn), thẻ thông số ở menu. Kết quả [SPTEST].
## Không lưu lựa chọn máy bay vào cfg.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _main: Node


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[SPTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _wait(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func _use(id: String) -> void:
	Game.player_plane = id
	Game.player_plane_changed.emit(id)


## Bay bằng ở 900 m, ga tối đa, `secs` giây; trả về tốc độ cuối (m/s).
func _level_speed(secs: float) -> float:
	var p: Player = Game.player
	p.position = Vector3(-3000, 900, -3000)
	p.basis = Basis(Vector3.UP, PI * 0.25)
	p.vel = p.basis.z * 60.0
	p.throttle = 1.0
	Game.aim.reset(p.basis.z)
	var t := 0.0
	while t < secs:
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		p.throttle = 1.0
		p.position.y = 900.0   # giữ độ cao để đo đúng tốc độ bay bằng
		p.vel.y = 0.0
		Game.aim.reset(Vector3(p.basis.z.x, 0.0, p.basis.z.z).normalized())
	return p.vel.length()


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://ui_shots")
	_main = MAIN.instantiate()
	add_child(_main)
	await _wait(5)
	var saved_plane := Game.player_plane
	var ids := ["bf109_g", "fw190_a8", "ju87_b_stuka", "he111_h", "me262_a", "yak3", "la5fn", "il2_sturmovik", "pe2", "i16"]
	var missing := ids.filter(func(i: String) -> bool: return PlaneCatalog.specs(i).is_empty())
	_check("A_specs_loaded", missing.is_empty(), "missing=%s" % str(missing))
	_check("A_camel_neutral", PlaneCatalog.specs("sopwith_camel").is_empty() and PlaneCatalog.stats("sopwith_camel") == PlaneCatalog.NEUTRAL)
	for id in ids:
		var s := PlaneCatalog.stats(id)
		print("[SPTEST] stats %-14s speed=%.2f roll=%.2f pitch=%.2f armor=%.2f guns=%.2f rate=%.2f size=%.2f" % [id, s["speed"], s["roll"], s["pitch"], s["armor"], s["guns"], s["rate"], s["size"]])
	var y := PlaneCatalog.stats("yak3")
	_check("A_yak3_reference", y["speed"] == 1.0 and y["roll"] == 1.0 and y["pitch"] == 1.0 and is_equal_approx(y["armor"], 1.0))
	_check("A_speed_order", PlaneCatalog.stats("me262_a")["speed"] > y["speed"] and y["speed"] > PlaneCatalog.stats("il2_sturmovik")["speed"])
	_check("A_bomber_less_agile", PlaneCatalog.stats("he111_h")["roll"] < 0.6 and PlaneCatalog.stats("pe2")["pitch"] < 0.8)
	_check("A_il2_armored", PlaneCatalog.stats("il2_sturmovik")["armor"] > 1.5)

	# người chơi: thông số bay theo mẫu
	_main.start_game(Game.StartMode.AIR)
	_main._wave_t = 999.0
	var p: Player = Game.player
	var top := {}
	for id in ["yak3", "il2_sturmovik", "i16"]:
		_use(id)
		var v := await _level_speed(35.0)
		top[id] = v
		print("[SPTEST] %s cd0=%.4f thrust=%.0f roll=%.2f pitch=%.2f dmg=%.1f fire=%.3f armor=%.2f level_speed=%.1f m/s (%.0f km/h)" % [id, p.cd0, p.max_thrust, p.roll_rate, p.pitch_rate, p.damage_per_hit, p.fire_interval, Game.player_armor, v, v * 3.6])
	var r_il2: float = top["il2_sturmovik"] / top["yak3"]
	var r_i16: float = top["i16"] / top["yak3"]
	_check("B_il2_slower", absf(r_il2 - PlaneCatalog.stats("il2_sturmovik")["speed"]) < 0.06, "ratio=%.2f" % r_il2)
	_check("B_i16_slower", absf(r_i16 - PlaneCatalog.stats("i16")["speed"]) < 0.06, "ratio=%.2f" % r_i16)
	_use("yak3")
	_check("B_yak3_base_tuning", is_equal_approx(p.roll_rate, 3.3) and is_equal_approx(p.pitch_rate, 1.3), "roll=%.2f pitch=%.2f" % [p.roll_rate, p.pitch_rate])

	# địch: giáp, bán kính trúng, tốc độ
	var e: Enemy = preload("res://scenes/enemy.tscn").instantiate()
	(e.get_node("Visual") as PlaneVisual).model_id = "he111_h"
	Game.enemies_root.add_child(e) if "enemies_root" in Game else _main.get_node("Enemies").add_child(e)
	e.setup(Vector3(0, 800, 0), Vector3(1, 0, 0))
	var h0 := e.health
	e.hit(20.0, e.position, false)
	_check("C_he111_armor", absf((h0 - e.health) - 20.0 / PlaneCatalog.stats("he111_h")["armor"]) < 0.01, "lost=%.1f" % (h0 - e.health))
	_check("C_he111_bigger_target", e.size_k > 2.0, "size_k=%.2f" % e.size_k)
	e.remove()

	# cất cánh được với mẫu chậm nhất (lực đẩy thấp nhất)
	for id in ["yak3", "il2_sturmovik", "pe2"]:
		_main.go_to_menu()
		_use(id)
		_main.start_game(Game.StartMode.RUNWAY)
		_main._wave_t = 999.0
		var y0 := p.position.y
		var tt := 0.0
		while tt < 50.0:
			await get_tree().physics_frame
			tt += get_physics_process_delta_time()
			p.throttle = 1.0
			var f := Vector3(p.basis.z.x, 0.0, p.basis.z.z).normalized()
			var up := 0.0 if p.vel.length() < 33.0 else 0.22
			Game.aim.reset((f + Vector3.UP * up).normalized())
		_check("E_takeoff_" + id, p.alive and p.position.y - y0 > 60.0, "climbed=%.0f m speed=%.0f km/h" % [p.position.y - y0, p.vel.length() * 3.6])

	# thẻ thông số ở menu
	_main.go_to_menu()
	_use("il2_sturmovik")
	await _wait(10)
	var ui := _main.get_node("UI")
	var card := ui.get_node("%PlaneCard") as Control
	var txt := ""
	for c in ui.get_node("%PlaneSpecs").get_children():
		txt += (c as Label).text + " "
	_check("D_card_visible", card.is_visible_in_tree())
	_check("D_card_text", txt.contains("407 km/h") and txt.contains("5.681 kg"), txt.left(120))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/sp_menu_il2.png")
	_use("pe2")
	await _wait(10)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("user://ui_shots/sp_menu_pe2.png")

	Game.set_player_plane(saved_plane)   # trong lúc test cfg có thể đã lưu mẫu khác: lưu lại lựa chọn cũ
	print("[SPTEST] DONE fails=%d" % _fails)
	get_tree().quit()
