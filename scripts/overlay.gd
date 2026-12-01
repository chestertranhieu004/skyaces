extends Control
## Lớp HUD vẽ động: la bàn, tâm ngắm, điểm đón đầu, khung đánh dấu địch,
## mũi tên chỉ địch ngoài màn hình, radar.

const INK := Color(0.94, 0.89, 0.78, 0.9)
const BRASS := Color(0.84, 0.66, 0.3)
const RED := Color(1.0, 0.35, 0.28)
const GREEN := Color(0.56, 0.82, 0.42)
const PANEL := Color(0.12, 0.12, 0.08, 0.62)
const COMPASS := {0: "B", 45: "ĐB", 90: "Đ", 135: "ĐN", 180: "N", 225: "TN", 270: "T", 315: "TB"}
const RADAR_RANGE := 3000.0

var _font: Font


func _ready() -> void:
	_font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _text(center: Vector2, s: String, col: Color, fsize := 12) -> void:
	draw_string(_font, center + Vector2(-120, fsize * 0.35), s, HORIZONTAL_ALIGNMENT_CENTER, 240, fsize, col)


func _draw() -> void:
	if Game.state != Game.State.PLAY and Game.state != Game.State.PAUSE:
		return
	var p := Game.player
	var cam := Game.camera
	if p == null or cam == null:
		return
	var W := size.x
	var H := size.y
	var pos := p.position
	var f := p.basis.z

	# --- la bàn ---
	var hdg := fposmod(rad_to_deg(atan2(-f.x, f.z)), 360.0)
	var cw := 380.0
	var cx := W * 0.5
	var cy := 26.0
	draw_rect(Rect2(cx - cw * 0.5, cy - 16, cw, 34), PANEL)
	var d0 := floori((hdg - 50.0) / 5.0) * 5
	for d in range(d0, int(hdg + 50.0) + 1, 5):
		var x := cx + (d - hdg) * (cw / 100.0)
		if absf(x - cx) > cw * 0.5:
			continue
		var dd := posmod(d, 360)
		var major := dd % 15 == 0
		draw_line(Vector2(x, cy + 17), Vector2(x, cy + (6.0 if major else 11.0)), INK, 1.0)
		if major:
			_text(Vector2(x, cy - 5), COMPASS.get(dd, str(dd)), BRASS if COMPASS.has(dd) else INK, 14)
	draw_colored_polygon(PackedVector2Array([Vector2(cx, cy + 18), Vector2(cx - 6, cy + 26), Vector2(cx + 6, cy + 26)]), BRASS)
	_text(Vector2(cx, cy + 38), "%03d°" % int(round(hdg)), BRASS, 15)

	if not p.alive:
		return

	# --- mục tiêu gần nhất phía trước ---
	var target: Enemy = null
	var best := 0.9
	for e in Game.enemies:
		if e.dead or e.falling:
			continue
		var to := e.position - pos
		var dist := to.length()
		if dist > 900.0:
			continue
		var dot := to.dot(f) / dist
		if dot > best:
			best = dot
			target = e

	# --- tâm ngắm (đặt ở cự ly mục tiêu) ---
	var aim_dist := 300.0
	if target:
		aim_dist = clampf(target.position.distance_to(pos), 60.0, 800.0)
	var gp := pos + f * aim_dist + p.basis.y * 0.6
	if not cam.is_position_behind(gp):
		var s := cam.unproject_position(gp)
		var col := RED if Game.hit_marker > 0.0 else INK
		draw_arc(s, 18, 0, TAU, 40, col, 1.5, true)
		draw_circle(s, 2.0, col)
		for v in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
			draw_line(s + v * 24.0, s + v * 34.0, col, 1.5)
		if Game.hit_marker > 0.0:
			for v in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				draw_line(s + v * 8.0, s + v * 15.0, RED, 2.0)

	# --- vòng ngắm chuột ---
	if Game.aim and Game.aim.is_active():
		var ap3 := cam.global_position + Game.aim.direction() * 1000.0
		if not cam.is_position_behind(ap3):
			var asp := cam.unproject_position(ap3)
			draw_arc(asp, 11.0, 0, TAU, 32, Color(INK, 0.85), 2.0, true)
			draw_circle(asp, 1.5, Color(INK, 0.85))

	# --- điểm đón đầu ---
	if target:
		var t := target.position.distance_to(pos) / Game.BULLET_SPEED
		var lp := target.position + target.vel * t - p.vel * t
		if not cam.is_position_behind(lp):
			var ls := cam.unproject_position(lp)
			var pts := PackedVector2Array([ls + Vector2(0, -7), ls + Vector2(7, 0), ls + Vector2(0, 7), ls + Vector2(-7, 0), ls + Vector2(0, -7)])
			draw_polyline(pts, BRASS, 1.5, true)

	# --- đánh dấu địch ---
	var inv := cam.global_transform.affine_inverse()
	for e in Game.enemies:
		if e.dead:
			continue
		var d := e.position.distance_to(pos)
		var col := Color(0.63, 0.63, 0.63, 0.6) if e.falling else RED
		var behind := cam.is_position_behind(e.position)
		var s := cam.unproject_position(e.position) if not behind else Vector2(-1e5, -1e5)
		var on := not behind and s.x > 0 and s.x < W and s.y > 0 and s.y < H
		if on:
			var r := clampf(2400.0 / maxf(d, 1.0), 10.0, 40.0)
			var k := r * 0.45
			var lw := 2.0 if e == target else 1.2
			for sg in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				draw_polyline(PackedVector2Array([s + Vector2(sg.x * r, sg.y * (r - k)), s + Vector2(sg.x * r, sg.y * r), s + Vector2(sg.x * (r - k), sg.y * r)]), col, lw)
			if not e.falling:
				_text(s + Vector2(0, r + 12), ("%d m" % d) if d < 1000.0 else ("%.1f km" % (d / 1000.0)), col, 14)
				if d < 900.0:
					draw_rect(Rect2(s.x - 16, s.y - r - 9, 32, 4), Color(0, 0, 0, 0.5))
					draw_rect(Rect2(s.x - 16, s.y - r - 9, 32 * clampf(e.health / 100.0, 0.0, 1.0), 4), col)
		elif not e.falling:
			var cs := inv * e.position
			var dir := Vector2(cs.x, -cs.y)
			if dir.length() < 1e-3:
				dir = Vector2(0, 1)
			var ang := dir.angle()
			var rx := W * 0.5 - 50.0
			var ry := H * 0.5 - 50.0
			var tt := minf(rx / maxf(absf(cos(ang)), 1e-6), ry / maxf(absf(sin(ang)), 1e-6))
			var ap := Vector2(W * 0.5, H * 0.5) + Vector2(cos(ang), sin(ang)) * tt
			var tri := PackedVector2Array([Vector2(12, 0), Vector2(-6, -8), Vector2(-6, 8)])
			for i in tri.size():
				tri[i] = ap + tri[i].rotated(ang)
			draw_colored_polygon(tri, RED)
			_text(ap - Vector2(cos(ang), sin(ang)) * 26.0, "%.1f km" % (d / 1000.0), RED, 13)

	# --- đánh dấu đồng minh (chế độ đồng đội): hình thoi xanh nhỏ ---
	for al in Game.allies:
		if not al.is_active() or cam.is_position_behind(al.position):
			continue
		var sa := cam.unproject_position(al.position + Vector3.UP * 4.0)
		var da := al.position.distance_to(pos)
		var ra := clampf(1600.0 / maxf(da, 1.0), 5.0, 12.0)
		draw_polyline(PackedVector2Array([sa + Vector2(0, -ra), sa + Vector2(ra, 0), sa + Vector2(0, ra), sa + Vector2(-ra, 0), sa + Vector2(0, -ra)]), GREEN, 1.5, true)

	# --- radar ---
	var R := 78.0
	var rc := Vector2(W - R - 20.0, H - R - 20.0)
	draw_circle(rc, R, PANEL)
	draw_arc(rc, R, 0, TAU, 64, Color(BRASS, 0.5), 1.0, true)
	draw_arc(rc, R * 0.5, 0, TAU, 48, Color(BRASS, 0.3), 1.0, true)
	draw_line(rc - Vector2(R, 0), rc + Vector2(R, 0), Color(BRASS, 0.3), 1.0)
	draw_line(rc - Vector2(0, R), rc + Vector2(0, R), Color(BRASS, 0.3), 1.0)
	var fh := Vector2(f.x, f.z)
	if fh.length() < 1e-3:
		fh = Vector2(0, 1)
	fh = fh.normalized()
	var rg := Vector2(-fh.y, fh.x)   # hướng phải trên mặt phẳng ngang
	_blip(rc, R, Vector2(-pos.x, -pos.z), fh, rg, GREEN, 4.0, true)
	for e in Game.enemies:
		if not e.dead:
			_blip(rc, R, Vector2(e.position.x - pos.x, e.position.z - pos.z), fh, rg, Color(0.55, 0.55, 0.55) if e.falling else RED, 4.0 if e.position.y > pos.y + 100.0 else 3.0, false)
	for al in Game.allies:
		if al.is_active():
			_blip(rc, R, Vector2(al.position.x - pos.x, al.position.z - pos.z), fh, rg, GREEN, 3.0, false)
	draw_colored_polygon(PackedVector2Array([rc + Vector2(0, -7), rc + Vector2(-5, 5), rc + Vector2(5, 5)]), BRASS)
	_text(rc + Vector2(0, -R - 10), "Radar 3 km", Color(INK, 0.75), 13)


func _blip(rc: Vector2, R: float, d: Vector2, fh: Vector2, rg: Vector2, col: Color, sz: float, square: bool) -> void:
	var v := Vector2(d.dot(rg), -d.dot(fh)) / RADAR_RANGE * R
	if v.length() > R - 4.0:
		v = v.normalized() * (R - 4.0)
	if square:
		draw_rect(Rect2(rc + v - Vector2(sz, sz), Vector2(sz, sz) * 2.0), col)
	else:
		draw_circle(rc + v, sz, col)
