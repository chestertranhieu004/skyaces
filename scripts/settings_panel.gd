class_name SettingsPanel
extends PanelContainer
## Bảng cài đặt: âm lượng, độ nhạy chuột, đảo trục Y. Giá trị lưu qua Game.set_settings().
## Các điều khiển được dựng bằng code để dùng chung theme của dự án.

signal closed

var _vol: HSlider
var _vol_text: Label
var _sens: HSlider
var _sens_text: Label
var _inv: CheckButton
var _close: Button


func _ready() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	add_child(box)
	var head := Label.new()
	head.theme_type_variation = &"Heading"
	head.text = "Cài đặt"
	box.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 12)
	box.add_child(grid)
	var r := _slider_row(grid, "Âm lượng", 0.0, 100.0, 5.0)
	_vol = r[0]
	_vol_text = r[1]
	r = _slider_row(grid, "Độ nhạy chuột", 25.0, 300.0, 5.0)
	_sens = r[0]
	_sens_text = r[1]
	var k := Label.new()
	k.theme_type_variation = &"DimLabel"
	k.text = "Đảo trục dọc chuột"
	grid.add_child(k)
	_inv = CheckButton.new()
	_inv.theme_type_variation = &"ButtonAlt"
	_inv.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	grid.add_child(_inv)
	grid.add_child(Control.new())
	_close = Button.new()
	_close.theme_type_variation = &"ButtonAlt"
	_close.text = "Đóng"
	_close.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(_close)

	refresh()
	_vol.value_changed.connect(func(v: float) -> void:
		Game.set_settings(v / 100.0)
		_update_texts())
	_sens.value_changed.connect(func(v: float) -> void:
		Game.set_settings(null, v / 100.0)
		_update_texts())
	_inv.toggled.connect(func(on: bool) -> void: Game.set_settings(null, null, on))
	_close.pressed.connect(close)


func _slider_row(grid: GridContainer, title: String, lo: float, hi: float, step: float) -> Array:
	var k := Label.new()
	k.theme_type_variation = &"DimLabel"
	k.text = title
	grid.add_child(k)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size = Vector2(260, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid.add_child(s)
	var t := Label.new()
	t.custom_minimum_size = Vector2(56, 0)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(t)
	return [s, t]


## Đọc lại giá trị hiện tại từ Game (không phát sự kiện lưu).
func refresh() -> void:
	_vol.set_value_no_signal(roundf(Game.master_volume * 100.0))
	_sens.set_value_no_signal(roundf(Game.mouse_sens * 100.0))
	_inv.set_pressed_no_signal(Game.invert_y)
	_update_texts()


func _update_texts() -> void:
	_vol_text.text = "%d%%" % int(_vol.value)
	_sens_text.text = "%d%%" % int(_sens.value)


func open() -> void:
	refresh()
	visible = true
	_vol.grab_focus()


func close() -> void:
	visible = false
	closed.emit()
