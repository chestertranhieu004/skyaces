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

var _msg_t := 0.0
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
	%BtnQuality.pressed.connect(Game.cycle_quality)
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
	var t: String = "ĐỒ HOẠ: " + Game.QUALITY_NAMES[Game.quality]
	%BtnQuality.text = t
	%BtnQualityPause.text = t


func _fill(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(4)
	return s


func show_screen(screen: Screen) -> void:
	hud.visible = screen == Screen.HUD or screen == Screen.PAUSE
	main_menu.visible = screen == Screen.MENU
	pause_menu.visible = screen == Screen.PAUSE
	game_over.visible = screen == Screen.OVER
	match screen:
		Screen.MENU: %BtnRunway.grab_focus()
		Screen.PAUSE: %BtnResume.grab_focus()
		Screen.OVER: %BtnAgainRunway.grab_focus()
		_:
			var f := get_viewport().gui_get_focus_owner()
			if f:
				f.release_focus()


func show_game_over(title: String, text: String) -> void:
	%OverTitle.text = title
	%OverText.text = text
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
	if not hud.visible or Game.player == null:
		return
	var p := Game.player
	var pos := p.position
	%Speed.text = "%d km/h" % roundi(p.speed * 3.6)
	%Alt.text = "%d m" % roundi(maxf(0.0, pos.y - p.gear_h))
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
		elif Vector2(pos.x, pos.z).length() > World.ARENA_R:
			warn = "RỜI VÙNG CHIẾN SỰ — QUAY LẠI"
		if p.repairing and _msg_t <= 0.0:
			_on_message("ĐANG SỬA CHỮA… %d%%" % roundi(p.health), "", 0.3)
	%Warning.text = warn
	%Warning.visible = warn != "" and fmod(_time, 0.5) < 0.3
	var low := 0.12 + sin(_time * 6.0) * 0.06 if (p.alive and p.health < 30.0) else 0.0
	%Flash.color.a = clampf(p.flash * 1.6, 0.0, 0.5) + low
