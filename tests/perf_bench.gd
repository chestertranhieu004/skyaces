extends Node
## Đo hiệu năng (P3). Chạy scene này (F6), xem [PERF] trong Output.

const MAIN := preload("res://scenes/main.tscn")


func _ms(t0: int) -> float:
	return (Time.get_ticks_usec() - t0) / 1000.0


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# 1) sinh thế giới từng bước
	var w := World.new()
	var t := Time.get_ticks_usec()
	w._setup_noise()
	w._build_heights()
	print("[PERF] world.heights %.0f ms" % _ms(t))
	t = Time.get_ticks_usec(); w._build_terrain_mesh(); print("[PERF] world.terrain_mesh %.0f ms" % _ms(t))
	t = Time.get_ticks_usec(); w._build_trees(); print("[PERF] world.trees %.0f ms" % _ms(t))
	t = Time.get_ticks_usec(); w._build_villages(); print("[PERF] world.villages %.0f ms" % _ms(t))
	t = Time.get_ticks_usec(); w._build_clouds(); print("[PERF] world.clouds %.0f ms" % _ms(t))
	w.free()

	# 2) khởi động scene chính
	t = Time.get_ticks_usec()
	var main = MAIN.instantiate()
	add_child(main)
	print("[PERF] main_scene_ready %.0f ms" % _ms(t))
	await get_tree().process_frame
	if Game.aim:
		Game.aim.sensitivity = 0.0
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 999.0
	var q0 := Game.quality
	for q in [Game.Quality.HIGH, Game.Quality.MEDIUM, Game.Quality.LOW]:
		Game.set_quality(q)
		await _measure("warmup", 1.5, false)
		await _measure("idle_flight_q" + Game.QUALITY_NAMES[q], 3.0, false)
	Game.set_quality(q0)
	print("[PERF] window=%s draw_calls=%d primitives=%d" % [str(DisplayServer.window_get_size()), Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])

	# 3) giao chiến: 7 địch trước mặt, bắn liên tục trúng địch (nhiều tia lửa)
	var p: Player = Game.player
	for i in 7:
		var e: Enemy = main.ENEMY_SCENE.instantiate()
		main.get_node("Enemies").add_child(e)
		e.setup(p.position + p.basis.z * (250.0 + i * 30.0) + Vector3((i - 3) * 25.0, 20.0, 0), p.basis.z)
		e.health = 1e9
	await _measure("combat_hits", 5.0, true)
	get_tree().quit()


func _measure(label: String, seconds: float, shoot: bool) -> void:
	var frames := 0
	var proc := 0.0
	var worst := 0.0
	var max_nodes := 0
	var el := 0.0
	var t0 := Time.get_ticks_usec()
	while el < seconds:
		if shoot:
			for e in Game.enemies:
				var c: Vector3 = e.hit_center()
				Game.bullets.fire(c - Vector3(0, 0, 3), Vector3(0, 0, 1), Vector3.ZERO, 0)
				Game.bullets.fire(c - Vector3(0, 0, 3), Vector3(0, 0, 1), Vector3.ZERO, 0)
		var f0 := Time.get_ticks_usec()
		await get_tree().process_frame
		var ft := (Time.get_ticks_usec() - f0) / 1000.0
		worst = maxf(worst, ft)
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		max_nodes = maxi(max_nodes, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
		frames += 1
		el = (Time.get_ticks_usec() - t0) / 1e6
	print("[PERF] %s fps=%.0f avg_frame=%.2f ms worst_frame=%.1f ms avg_process=%.2f ms max_nodes=%d" % [label, frames / el, el * 1000.0 / frames, worst, proc / frames, max_nodes])
	if label == "combat_hits":
		print("[PERF] DONE")
