extends Node
## Smoke test cho điều khiển ngắm bằng chuột. Chạy scene này (F6), xem kết quả [AIMTEST] trong Output.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var _stalled := false


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[AIMTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _fly(seconds: float) -> void:
	var t := 0.0
	while t < seconds:
		await get_tree().process_frame
		t += get_process_delta_time()
		if Game.player.stalled:
			_stalled = true


func _yaw(v: Vector3) -> float:
	return atan2(v.x, v.z)


func _ready() -> void:
	var main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	_check("A_aim_registered", Game.aim != null)
	Game.aim.sensitivity = 0.0   # bỏ qua chuột thật khi đang test
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 999.0
	var p: Player = Game.player
	await _fly(0.5)
	_check("A_aim_reset_to_nose", Game.aim.direction().dot(p.basis.z) > 0.99)

	# B: giữ thẳng -> bay ổn định, cánh thăng bằng
	await _fly(3.0)
	var lu := p.basis.transposed() * Vector3.UP
	_check("B_level_flight", absf(atan2(lu.x, lu.y)) < 0.2 and p.alive, "bank=%.2f y=%.0f" % [atan2(lu.x, lu.y), p.position.y])

	# C: ngắm sang phải 70° -> máy bay rẽ phải
	var h0 := _yaw(p.basis.z)
	Game.aim.aim_yaw = wrapf(h0 - deg_to_rad(70.0), -PI, PI)
	Game.aim.aim_pitch = 0.0
	var y0 := p.position.y
	await _fly(6.0)
	var turned := wrapf(h0 - _yaw(p.basis.z), -PI, PI)
	_check("C_turn_right", turned > deg_to_rad(45.0), "turned=%.0f° dy=%.0f m" % [rad_to_deg(turned), p.position.y - y0])
	_check("C_aim_aligned", Game.aim.direction().dot(p.basis.z) > 0.9, "dot=%.2f" % Game.aim.direction().dot(p.basis.z))

	# D: ngắm sang trái
	h0 = _yaw(p.basis.z)
	Game.aim.aim_yaw = wrapf(h0 + deg_to_rad(70.0), -PI, PI)
	await _fly(6.0)
	turned = wrapf(_yaw(p.basis.z) - h0, -PI, PI)
	_check("D_turn_left", turned > deg_to_rad(45.0), "turned=%.0f°" % rad_to_deg(turned))

	# E: ngắm lên 25° -> leo cao
	Game.aim.reset(p.basis.z)
	Game.aim.aim_pitch = deg_to_rad(25.0)
	y0 = p.position.y
	await _fly(4.0)
	_check("E_climb", p.position.y - y0 > 30.0, "dy=%.0f m pitch=%.0f°" % [p.position.y - y0, rad_to_deg(asin(p.basis.z.y))])

	# F: ngắm xuống -> hạ độ cao
	Game.aim.aim_pitch = deg_to_rad(-20.0)
	y0 = p.position.y
	for k in 4:
		await _fly(2.0)
		print("[AIMTEST]   descend t=%ds pitch=%.0f° dy=%.0f" % [(k + 1) * 2, rad_to_deg(asin(p.basis.z.y)), p.position.y - y0])
	var nose := rad_to_deg(asin(p.basis.z.y))
	_check("F_descend", p.position.y - y0 < 0.0 and nose < -10.0, "dy=%.0f m pitch=%.0f°" % [p.position.y - y0, nose])

	_check("G_no_stall", not _stalled)
	_check("G_alive", p.alive)
	print("[AIMTEST] DONE fails=%d" % _fails)
	get_tree().quit()
