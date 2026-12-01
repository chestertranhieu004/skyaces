extends Node
## Đo độ linh hoạt máy bay và áp lực tấn công của địch. Chạy scene này (F6), xem [AGI] trong Output.

const MAIN := preload("res://scenes/main.tscn")

var main


func _yaw(v: Vector3) -> float:
	return atan2(v.x, v.z)


func _bank(p: Player) -> float:
	var lu := p.basis.transposed() * Vector3.UP
	return atan2(lu.x, lu.y)


func _fresh_air() -> Player:
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 999.0
	await get_tree().process_frame
	var p: Player = Game.player
	p.throttle = 1.0
	return p


func _ready() -> void:
	main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	Game.aim.sensitivity = 0.0

	# 1) rẽ 90° bằng ngắm chuột
	var p := await _fresh_air()
	for i in 60:
		await get_tree().process_frame
	Game.aim.aim_yaw = wrapf(_yaw(p.basis.z) - PI * 0.5, -PI, PI)
	Game.aim.aim_pitch = 0.0
	var t := 0.0
	while Game.aim.direction().dot(p.basis.z) < 0.97 and t < 15.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	print("[AGI] turn90_mouse %.2f s speed=%d km/h" % [t, roundi(p.speed * 3.6)])

	# 2) lăn 90° bằng phím (tắt ngắm chuột)
	p = await _fresh_air()
	Game.aim.enabled = false
	for i in 30:
		await get_tree().process_frame
	Input.action_press("roll_right")
	t = 0.0
	while absf(_bank(p)) < PI * 0.5 and t < 5.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	Input.action_release("roll_right")
	print("[AGI] roll90_key %.2f s" % t)
	Game.aim.enabled = true

	# 3) tăng tốc khi bay bằng, ga tối đa
	p = await _fresh_air()
	var v0 := p.speed
	t = 0.0
	while t < 8.0:
		await get_tree().process_frame
		t += get_process_delta_time()
	print("[AGI] accel_8s %d -> %d km/h" % [roundi(v0 * 3.6), roundi(p.speed * 3.6)])

	# 4) áp lực của địch: đợt 4, đếm số chiếc bắn trong mỗi giây
	p = await _fresh_air()
	Game.wave = 3
	main._wave_t = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	for e in Game.enemies:
		e.position = p.position + p.basis.z * randf_range(500.0, 900.0) + Vector3(randf_range(-300, 300), randf_range(-50, 150), randf_range(-300, 300))
	var last := {}
	var shooters_sec := {}
	var max_shooters := 0
	var shots := 0
	var sec := 0.0
	t = 0.0
	while t < 20.0:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		t += dt
		sec += dt
		p.health = 100.0
		for e in Game.enemies:
			var cd: float = e._fire_cd
			if last.has(e) and cd > last[e] + 0.05:
				shots += 1
				shooters_sec[e] = true
			last[e] = cd
		if sec >= 1.0:
			max_shooters = maxi(max_shooters, shooters_sec.size())
			shooters_sec.clear()
			sec = 0.0
	print("[AGI] enemy_pressure wave=%d enemies=%d shots/s=%.1f max_shooters_per_s=%d" % [Game.wave, Game.enemies.size(), shots / 20.0, max_shooters])
	print("[AGI] DONE")
	get_tree().quit()
