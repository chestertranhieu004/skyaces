class_name UI
extends CanvasLayer
## Giao diện: HUD (số liệu bay, điểm, máu, nhiệt súng, thông báo) và các màn hình
## menu chính / tạm dừng / kết thúc. Bố cục chỉnh trong scenes/ui.tscn.

enum Screen { MENU, HUD, PAUSE, OVER }

signal start_requested(mode: Game.StartMode)
signal resume_requested
signal quit_requested

@onready var hud: Control = $HUD
@onready var main_menu: Control = $MainMenu
@onready var pause_menu: Control = $PauseMenu
@onready var game_over: Control = $GameOver
@onready var _over_card: Control = $GameOver/Center/Card
@onready var _stats: Control = $GameOver/Center/Card/VBox/Stats

var _msg_t := 0.0
var _help_t := 0.0   ## thời gian còn lại trước khi dòng hướng dẫn phím mờ đi
var _screen := Screen.MENU
var _time := 0.0
var _heat_fill: StyleBoxFlat
var _hp_fill: StyleBoxFlat


func _ready() -> void:
	%BtnRunway.pressed.connect(func() -> void: start_requested.emit(Game.StartMode.RUNWAY))
	%BtnAir.pressed.connect(func() -> void: start_requested.emit(Game.StartMode.AIR))
	%BtnAgainRunway.pressed.connect(func() -> void: start_requested.emit(Game.StartMode.RUNWAY))
	%BtnAgainAir.pressed.connect(func() -> void: start_requested.emit(Game.StartMode.AIR))
	%BtnResume.pressed.connect(func() -> void: resume_requested.emit())
	%BtnQuit.pressed.connect(func() -> void: quit_requested.emit())
	%BtnMenu.pressed.connect(func() -> void: quit_requested.emit())
	%BtnExit.pressed.connect(func() -> void: get_tree().quit())
	%BtnGuide.pressed.connect(_show_guide.bind(true))
	%BtnGuideClose.pressed.connect(_show_guide.bind(false))
	%BtnQuality.pressed.connect(Game.cycle_quality)
	%BtnPlane.pressed.connect(Game.cycle_player_plane)
	%BtnMode.pressed.connect(Game.cycle_game_mode)
	Game.game_mode_changed.connect(func(_m: Game.GameMode) -> void: _update_mode_text())
	_update_mode_text()
	%BtnPlane.gui_input.connect(_on_plane_button_input)
	Game.player_plane_changed.connect(func(_id: String) -> void: _update_plane_text())
	_update_plane_text()
	%BtnSettings.pressed.connect(_open_settings)
	%BtnSettingsPause.pressed.connect(_open_settings)
	%Settings.closed.connect(_on_settings_closed)
	%BtnQualityPause.pressed.connect(Game.cycle_quality)
	Game.quality_changed.connect(func(_q: Game.Quality) -> void: _update_quality_text())
	_update_quality_text()
	Game.message.connect(_on_message)
	_hp_fill = _fill(Color(0.5, 0.68, 0.33))
	_heat_fill = _fill(Color(0.88, 0.45, 0.2))
	%Health.add_theme_stylebox_override("fill", _hp_fill)
	%Heat.add_theme_stylebox_override("fill", _heat_fill)
	%MessageBox.modulate.a = 0.0


func _update_quality_text() -> void:
	var q: String = Game.QUALITY_NAMES[Game.quality]
	var t: String = "Đồ hoạ: " + q.left(1) + q.substr(1).to_lower()
	%BtnQuality.text = t
	%BtnQualityPause.text = t


func _update_mode_text() -> void:
	%BtnMode.text = "Chế độ: " + Game.MODE_NAMES[Game.game_mode]


func _update_plane_text() -> void:
	var info := PlaneCatalog.find(Game.player_plane)
	%BtnPlane.text = "Máy bay: " + str(info.get("title", Game.player_plane))
	_update_plane_card()


## Thẻ thông số thật (data/plane_specs.json) và hệ số trong game của máy bay đang chọn.
func _update_plane_card() -> void:
	var id := Game.player_plane
	var sp := PlaneCatalog.specs(id)
	%PlaneName.text = str(PlaneCatalog.find(id).get("title", id))
	for c in %PlaneSpecs.get_children():
		c.queue_free()
	if sp.is_empty():
		%PlaneRole.text = "Tiêm kích Thế chiến I · không có trong bảng thông số"
		%PlaneGame.text = "Bay theo thông số chuẩn của game."
		return
	%PlaneRole.text = "%s · %s · bản %s" % [sp.get("vai_tro", ""), sp.get("phe", ""), sp.get("phien_ban_so_lieu", "")]
	var rows := [
		["Sải cánh / dài", "%s m / %s m" % [_num(sp.get("sai_canh_m")), _num(sp.get("dai_m"))]],
		["Khối lượng", "%s kg (%s)" % [_num(sp.get("khoi_luong_kg")), sp.get("loai_khoi_luong", "")]],
		["Động cơ", str(sp.get("dong_co", "—"))],
		["Tốc độ tối đa", "%s km/h%s" % [_num(sp.get("toc_do_max_kmh")), _alt_text(sp.get("do_cao_toc_do_max_m"))]],
		["Trần bay / tầm bay", "%s m / %s" % [_num(sp.get("tran_bay_m")), "—" if sp.get("tam_bay_km") == null else _num(sp.get("tam_bay_km")) + " km"]],
		["Vũ khí", str(sp.get("vu_khi", "—"))],
	]
	for r in rows:
		var k := Label.new()
		k.theme_type_variation = &"DimLabel"
		k.text = r[0]
		var v := Label.new()
		v.text = r[1]
		v.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.custom_minimum_size.x = 360.0
		%PlaneSpecs.add_child(k)
		%PlaneSpecs.add_child(v)
	var st := PlaneCatalog.stats(id)
	%PlaneGame.text = "Trong game (so với Yak-3): tốc độ ×%.2f · lăn ×%.2f · ngóc ×%.2f · giáp ×%.2f · hoả lực ×%.2f" % [
		st["speed"], st["roll"], st["pitch"], st["armor"], st["guns"] * st["rate"]]


static func _alt_text(v: Variant) -> String:
	if v == null:
		return ""
	return " sát mặt đất" if float(v) <= 0.0 else " ở %s m" % _num(v)


static func _num(v: Variant) -> String:
	if v == null:
		return "—"
	var f := float(v)
	var s := str(int(round(f))) if is_equal_approx(f, round(f)) else ("%.2f" % f).rstrip("0").rstrip(".")
	# dấu chấm ngăn hàng nghìn kiểu Việt Nam, dấu phẩy thập phân
	var parts := s.split(".")
	var ip: String = parts[0]
	var out := ""
	while ip.length() > 3:
		out = "." + ip.right(3) + out
		ip = ip.left(ip.length() - 3)
	out = ip + out
	return out + ("," + parts[1] if parts.size() > 1 else "")


func _on_plane_button_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
		Game.cycle_player_plane(-1)
		%BtnPlane.accept_event()


func _fill(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(4)
	return s


func show_screen(screen: Screen) -> void:
	if screen == Screen.HUD and (_screen == Screen.MENU or _screen == Screen.OVER):
		_help_t = 10.0
		%Help.modulate.a = 1.0
	_screen = screen
	%Settings.visible = false
	$PauseMenu/Center.visible = true
	hud.visible = screen == Screen.HUD or screen == Screen.PAUSE
	main_menu.visible = screen == Screen.MENU
	pause_menu.visible = screen == Screen.PAUSE
	game_over.visible = screen == Screen.OVER
	match screen:
		Screen.MENU:
			_show_guide(false)
			%MenuBest.text = "Kỷ lục: %d điểm" % Game.best
			%MenuBest.visible = Game.best > 0
			_reveal(%Sidebar, Vector2(-48.0, 0.0))
			%BtnRunway.grab_focus()
		Screen.PAUSE: %BtnResume.grab_focus()
		Screen.OVER:
			_reveal(_over_card, Vector2.ZERO)
			%BtnAgainRunway.grab_focus()
		_:
			var f := get_viewport().gui_get_focus_owner()
			if f:
				f.release_focus()


## Hiệu ứng xuất hiện duy nhất của menu: mờ dần vào, trượt nhẹ từ `from` (pixel) về chỗ cũ.
func _reveal(c: Control, from: Vector2) -> void:
	c.modulate.a = 0.0
	var tw := create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(c, "modulate:a", 1.0, 0.35)
	if from != Vector2.ZERO:
		if not c.has_meta("rest_pos"):
			c.set_meta("rest_pos", c.position)
		var to: Vector2 = c.get_meta("rest_pos")
		c.position = to + from
		tw.tween_property(c, "position", to, 0.45)


func _open_settings() -> void:
	_show_guide(false)
	$PauseMenu/Center.visible = false   # tránh hai thẻ chồng lên nhau
	%Settings.open()


func _on_settings_closed() -> void:
	$PauseMenu/Center.visible = true
	if _screen == Screen.PAUSE:
		%BtnSettingsPause.grab_focus()
	elif _screen == Screen.MENU:
		%BtnSettings.grab_focus()


func _show_guide(on: bool) -> void:
	%Guide.visible = on
	%PlaneCard.visible = not on
	if on:
		%Settings.visible = false
		%BtnGuideClose.grab_focus()
	elif main_menu.visible and %BtnGuide.is_visible_in_tree():
		%BtnGuide.grab_focus()


## text: dòng phụ dưới tiêu đề (vd. "Kỷ lục mới!"); số liệu trận lấy trực tiếp từ Game.
func show_game_over(title: String, text: String) -> void:
	%OverTitle.text = title
	%OverText.text = text
	%OverText.visible = text != ""
	_stats.get_node("Score/Value").text = str(Game.score)
	_stats.get_node("Kills/Value").text = str(Game.kills)
	_stats.get_node("Wave/Value").text = str(Game.wave)
	_stats.get_node("Best/Value").text = str(Game.best)
	show_screen(Screen.OVER)


func _on_message(text: String, sub: String, duration: float) -> void:
	%Message.text = text
	%MessageSub.text = sub
	%MessageSub.visible = sub != ""
	%MessageBox.modulate.a = 1.0
	_msg_t = duration


func _process(delta: float) -> void:
	_time += delta
	if _msg_t > 0.0:
		_msg_t -= delta
		if _msg_t <= 0.0:
			create_tween().tween_property(%MessageBox, "modulate:a", 0.0, 0.4)
	if _help_t > 0.0 and _screen == Screen.HUD:
		_help_t -= delta
		if _help_t <= 0.0:
			create_tween().tween_property(%Help, "modulate:a", 0.0, 1.5)
	if not hud.visible or Game.player == null:
		return
	var p := Game.player
	var pos := p.position
	# ở góc buồng lái, các đồng hồ trên táp-lô thay cho bảng số liệu bay góc trái
	$HUD/FlightPanel.visible = not p.visual.is_cockpit_view()
	%SpeedGauge.value = p.speed * 3.6
	%AltGauge.value = maxf(0.0, pos.y - p.gear_h)
	%Vs.text = "%+.1f m/s" % p.vel.y
	%GLoad.text = "%.1f g" % p.gforce
	%Throttle.value = p.throttle
	%ThrottleText.text = "%d%%" % roundi(p.throttle * 100.0)
	%Score.text = str(Game.score)
	%Wave.text = str(Game.wave) if Game.wave > 0 else "—"
	%Enemies.text = str(Game.active_enemies())
	%Best.text = str(maxi(Game.best, Game.score))
	%Health.value = p.health
	%HealthText.text = str(roundi(p.health))
	_hp_fill.bg_color = Color(0.72, 0.22, 0.18).lerp(Color(0.5, 0.68, 0.33), p.health / 100.0)
	%Heat.value = p.heat
	_heat_fill.bg_color = Color(1.0, 0.23, 0.16) if p.jammed else Color(0.88, 0.6, 0.25)
	%HeatText.text = "KẸT" if p.jammed else "%d%%" % roundi(p.heat * 100.0)

	# cảnh báo
	var warn := ""
	if p.alive:
		var agl := pos.y - p.gear_h - Game.ground_h(pos.x, pos.z)
		var tt_impact := agl / -p.vel.y if p.vel.y < -1.0 else 99.0
		if p.engine_out:
			warn = "ĐỘNG CƠ CHÁY"
		elif not p.on_ground and tt_impact < 4.0 and agl < 250.0:
			warn = "KÉO LÊN!"
		elif p.stalled or (not p.on_ground and p.speed < 20.0):
			warn = "THẤT TỐC"
		elif Game.arena_timer >= 0.0:
			var left := Game.balance.arena_grace_time - Game.arena_timer
			warn = ("RỜI VÙNG CHIẾN SỰ — QUAY LẠI TRONG %d GIÂY" % ceili(left)) if left > 0.0 else "PHÁO PHÒNG KHÔNG ĐANG BẮN — QUAY LẠI!"
		if p.repairing and _msg_t <= 0.0:
			_on_message("ĐANG SỬA CHỮA… %d%%" % roundi(p.health), "", 0.3)
	%Warning.text = warn
	%Warning.visible = warn != "" and fmod(_time, 0.5) < 0.3
	var low := 0.12 + sin(_time * 6.0) * 0.06 if (p.alive and p.health < 30.0) else 0.0
	%Flash.color.a = clampf(p.flash * 1.6, 0.0, 0.5) + low
