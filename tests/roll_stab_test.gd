extends Node
## Đo độ lắc khi liệng (bank) trái/phải. Kết quả [ROLLTEST] trong log.
## "rev" = số lần tốc độ lăn đổi chiều (|w.z| > 0.15) — càng ít càng ổn định.

const MAIN := preload("res://scenes/main.tscn")

var _fails := 0
var p: Player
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
	_out("[ROLLTEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _bank() -> float:
	var lu := p.basis.transposed() * Vector3.UP
	return atan2(lu.x, lu.y)


func _yaw(v: Vector3) -> float:
	return atan2(v.x, v.z)


## Bay `seconds` giây, gọi `drive` mỗi khung (nếu có). Trả về số lần đảo chiều lăn,
## biên độ bank (max-min) trong `tail` giây cuối, và độ lệch mũi/tâm ngắm cuối.
func _fly(seconds: float, tail: float, drive := Callable()) -> Dictionary:
	var t := 0.0
	var rev := 0
	var last_sign := 0
	var bmin := INF
	var bmax := -INF
	var stalled := false
	while t < seconds:
		await get_tree().process_frame
		if get_tree().paused:   # cửa sổ mất focus -> game tự tạm dừng; test thì bỏ qua
			main.set_paused(false)
		var dt := get_process_delta_time()
		t += dt
		if drive.is_valid():
			drive.call(dt)
		if p.stalled:
			stalled = true
		var s := 0
		if p.w.z > 0.15:
			s = 1
		elif p.w.z < -0.15:
			s = -1
		if s != 0:
			if last_sign != 0 and s != last_sign:
				rev += 1
			last_sign = s
		if t > seconds - tail:
			var b := _bank()
			bmin = minf(bmin, b)
			bmax = maxf(bmax, b)
	var off := rad_to_deg(acos(clampf(Game.aim.direction().dot(p.basis.z), -1.0, 1.0)))
	return {"rev": rev, "amp": rad_to_deg(bmax - bmin), "off": off, "stall": stalled, "bank": rad_to_deg(_bank())}


func _fmt(r: Dictionary) -> String:
	return "rev=%d amp=%.1f° off=%.1f° bank=%.0f° stall=%s" % [r.rev, r.amp, r.off, r.bank, r.stall]


func _ready() -> void:
	_log = FileAccess.open("user://roll_test.txt", FileAccess.WRITE)
	_out("[ROLLTEST] start")
	main = MAIN.instantiate()
	add_child(main)
	await get_tree().process_frame
	Game.aim.sensitivity = 0.0
	main.start_game(Game.StartMode.AIR)
	main._wave_t = 9999.0
	p = Game.player
	await _fly(2.0, 0.5)

	# A: các góc ngắm ngang nhỏ/lớn, trái rồi phải
	for deg in [8.0, 20.0, 45.0, 90.0]:
		for side in [-1.0, 1.0]:
			Game.aim.reset(p.basis.z)
			Game.aim.aim_pitch = 0.0
			Game.aim.aim_yaw = wrapf(_yaw(p.basis.z) - side * deg_to_rad(deg), -PI, PI)
			var r: Dictionary = await _fly(6.0, 2.0)
			_check("A_step_%s%d" % ["R" if side > 0 else "L", deg], r.rev <= 2 and r.amp < 6.0 and not r.stall, _fmt(r))

	# B: kéo chuột đều sang một bên (rẽ liên tục) rồi đổi chiều
	for side in [1.0, -1.0]:
		Game.aim.reset(p.basis.z)
		Game.aim.aim_pitch = 0.0
		var rate: float = side * deg_to_rad(25.0)
		var r: Dictionary = await _fly(8.0, 4.0, func(dt): Game.aim.aim_yaw = wrapf(Game.aim.aim_yaw - rate * dt, -PI, PI))
		_check("B_sweep_%s" % ("R" if side > 0 else "L"), r.rev <= 2 and r.amp < 8.0 and not r.stall, _fmt(r))

	# C: lắc chuột trái-phải nhanh (s-turn), đo đảo chiều thừa
	Game.aim.reset(p.basis.z)
	var h0 := _yaw(p.basis.z)
	var tt := [0.0]
	var r: Dictionary = await _fly(12.0, 0.0, func(dt):
		tt[0] += dt
		Game.aim.aim_yaw = wrapf(h0 + deg_to_rad(35.0) * signf(sin(tt[0] * PI / 3.0)), -PI, PI))
	_check("C_s_turns", r.rev <= 6 and not r.stall, _fmt(r) + " (4 lần đổi hướng)")

	# D: bàn phím — tắt chuột, giữ D 1 s rồi thả, xem có lắc không
	Game.aim.enabled = false
	await _fly(2.0, 0.0)
	Input.action_press("roll_right")
	await _fly(0.8, 0.0)
	Input.action_release("roll_right")
	r = await _fly(4.0, 2.0)
	_check("D_keyboard_roll_release", r.rev <= 2, _fmt(r))
	Game.aim.enabled = true

	_check("Z_alive", p.alive)
	_out("[ROLLTEST] DONE fails=%d" % _fails)
	get_tree().quit()
