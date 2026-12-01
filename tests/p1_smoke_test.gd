extends Node
## Smoke test cho các sửa lỗi P1. Chạy scene này (F6), xem kết quả [P1TEST] trong Output.

const MAIN := preload("res://scenes/main.tscn")
const ENEMY := preload("res://scenes/enemy.tscn")

var _fails := 0


func _check(name: String, ok: bool, info := "") -> void:
	if not ok:
		_fails += 1
	print("[P1TEST] %s %s %s" % ["PASS" if ok else "FAIL", name, info])


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _ready() -> void:
	var main = MAIN.instantiate()
	add_child(main)
	await _frames(3)

	# A: trail của Player được tạo (Effects sẵn sàng trước Player._ready)
	var p: Player = Game.player
	_check("A_player_trails", p.get_node_or_null("Trail_smoke") != null and p.get_node_or_null("Trail_fire") != null)

	main.start_game(Game.StartMode.AIR)
	await _frames(2)

	# B1: hết đợt khi động cơ cháy -> không hồi máu
	p.engine_out = true
	p.health = 0.0
	Game.wave = 1
	main._between = false
	await _frames(2)
	_check("B1_no_heal_engine_out", p.health == 0.0, "hp=%.1f" % p.health)

	# B2: hết đợt bình thường -> +25
	main.start_game(Game.StartMode.AIR)
	await _frames(2)
	p.health = 50.0
	Game.wave = 1
	main._between = false
	await _frames(2)
	_check("B2_heal_normal", is_equal_approx(p.health, 75.0), "hp=%.1f" % p.health)

	# C: đạn người chơi bỏ qua địch đang rơi, vẫn trúng địch đang bay
	var pp := p.position
	var e1: Enemy = ENEMY.instantiate()
	main.get_node("Enemies").add_child(e1)
	e1.setup(pp + Vector3(0, 0, 220), Vector3(1, 0, 0))
	e1.falling = true
	var e2: Enemy = ENEMY.instantiate()
	main.get_node("Enemies").add_child(e2)
	e2.setup(pp + Vector3(80, 0, 220), Vector3(-1, 0, 0))
	await _frames(1)
	var c1 := e1.hit_center()
	var c2 := e2.hit_center()
	Game.bullets.fire(c1 - Vector3(0, 0, 4), Vector3(0, 0, 1), Vector3.ZERO, 0)
	Game.bullets.fire(c2 - Vector3(0, 0, 4), Vector3(0, 0, 1), Vector3.ZERO, 0)
	await _frames(2)
	_check("C1_falling_not_hit", is_equal_approx(e1.health, 100.0), "hp=%.1f" % e1.health)
	_check("C2_flying_hit", e2.health < 100.0, "hp=%.1f" % e2.health)
	for e in Game.enemies.duplicate():
		e.remove()
	await _frames(1)

	# D: địch bay dưới mặt đất -> nổ và bị xoá; địch trên cao -> vẫn bay
	var best := Vector3.ZERO
	for ix in range(-20, 21):
		for iz in range(-20, 21):
			var x := ix * 200.0
			var z := iz * 200.0
			var h := Game.terrain_h(x, z)
			if h > best.y:
				best = Vector3(x, h, z)
	var e3: Enemy = ENEMY.instantiate()
	main.get_node("Enemies").add_child(e3)
	e3.setup(Vector3(best.x, best.y - 20.0, best.z), Vector3(1, 0, 0))
	var e4: Enemy = ENEMY.instantiate()
	main.get_node("Enemies").add_child(e4)
	e4.setup(Vector3(best.x, best.y + 400.0, best.z), Vector3(1, 0, 0))
	await _frames(2)
	_check("D1_underground_removed", not is_instance_valid(e3) or e3.dead, "terrain=%.0f m" % best.y)
	_check("D2_high_alive", is_instance_valid(e4) and not e4.dead)

	print("[P1TEST] DONE fails=%d" % _fails)
	get_tree().quit()
