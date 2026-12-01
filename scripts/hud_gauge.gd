class_name HudGauge
extends Control
## Đồng hồ kim kiểu buồng lái 1917 (tốc độ, độ cao). Vẽ bằng _draw, không cần texture.
## Kim quét 270° từ góc dưới-trái theo chiều kim đồng hồ; số đọc chính xác hiện ở giữa mặt đồng hồ.

const FACE := Color(0.075, 0.07, 0.055, 0.88)
const BRASS := Color(0.788, 0.635, 0.29)
const INK := Color(0.902, 0.863, 0.753)
const DIM := Color(0.69, 0.65, 0.54)
const RED := Color(0.85, 0.27, 0.2)
const SWEEP_START := 135.0
const SWEEP := 270.0

@export var unit := "km/h"
@export var max_value := 300.0
@export var major_step := 50.0
@export var minor_step := 10.0
## Ghi số trên mặt đồng hồ sau mỗi khoảng này (0 = mỗi vạch lớn).
@export var label_step := 0.0
## Số trên vạch được chia cho giá trị này (vd. 1000 để ghi độ cao theo km).
@export var label_div := 1.0
## Chữ thêm sau số đọc chính xác ở giữa (vd. " m").
@export var readout_suffix := ""
## Vùng cảnh báo màu đỏ từ 0 tới giá trị này (0 = không có).
@export var warn_below := 0.0

var value := 0.0:
	set(v):
		if not is_equal_approx(v, value):
			value = v
			queue_redraw()

var _font: Font
var _bold: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	_bold = get_theme_font("font", &"HudValue")


func _angle(v: float) -> float:
	return deg_to_rad(SWEEP_START + SWEEP * clampf(v / max_value, 0.0, 1.0))


func _text(at: Vector2, s: String, col: Color, fsize: int, font: Font) -> void:
	draw_string(font, at + Vector2(-60, fsize * 0.35), s, HORIZONTAL_ALIGNMENT_CENTER, 120, fsize, col)


func _draw() -> void:
	var c := size * 0.5
	var R := minf(size.x, size.y) * 0.5 - 2.0
	draw_circle(c, R, FACE)
	draw_arc(c, R, 0.0, TAU, 64, BRASS, 3.0, true)
	if warn_below > 0.0:
		draw_arc(c, R - 7.0, _angle(0.0), _angle(warn_below), 24, Color(RED, 0.75), 5.0, true)
	var per_major := maxi(1, roundi(major_step / minor_step))
	for i in roundi(max_value / minor_step) + 1:
		var v := i * minor_step
		var a := _angle(v)
		var dir := Vector2(cos(a), sin(a))
		var major := i % per_major == 0
		draw_line(c + dir * (R - (13.0 if major else 8.0)), c + dir * (R - 3.0), INK if major else DIM, 2.0 if major else 1.0, true)
		var step := label_step if label_step > 0.0 else major_step
		if major and is_zero_approx(fmod(v + step * 0.5, step) - step * 0.5):
			var lv := v / label_div
			var txt := str(roundi(lv)) if is_equal_approx(lv, roundf(lv)) else "%.1f" % lv
			_text(c + dir * (R - 26.0), txt, INK, 14, _font)
	_text(c + Vector2(0, -R * 0.36), unit, DIM, 13, _font)
	_text(c + Vector2(0, R * 0.56), str(roundi(value)) + readout_suffix, INK, 18, _bold)
	var na := _angle(value)
	var nd := Vector2(cos(na), sin(na))
	draw_line(c - nd * 10.0, c + nd * (R - 12.0), INK, 2.5, true)
	draw_circle(c, 4.5, BRASS)
