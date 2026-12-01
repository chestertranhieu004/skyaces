class_name Sfx
extends Node
## Âm thanh tổng hợp thủ tục (không cần file âm thanh):
## - Động cơ quay + tiếng gió: AudioStreamGenerator, tính từng mẫu.
## - Súng, nổ, trúng đạn: AudioStreamWAV sinh sẵn lúc khởi động.
## Có thể thay bằng file .wav/.ogg thật sau này bằng cách đổi các stream.

const RATE := 22050.0

var _engine: AudioStreamPlayer
var _pb: AudioStreamGeneratorPlayback
var _pool: Array[AudioStreamPlayer] = []
var _pool_i := 0
var _gun_wav: AudioStreamWAV
var _boom_wav: AudioStreamWAV
var _hit_wav: AudioStreamWAV

var _throttle := 0.0
var _speed := 0.0
var _engine_on := false
var _freq := 40.0
var _eng_vol := 0.0
var _wind_vol := 0.0
var _ph1 := 0.0
var _ph2 := 0.0
var _lfo := 0.0
var _lp := 0.0
var _w1 := 0.0
var _w2 := 0.0
var _last_enemy_gun := 0
var muted := false


func _enter_tree() -> void:
	Game.sfx = self


func _ready() -> void:
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = RATE
	gen.buffer_length = 0.12
	_engine = AudioStreamPlayer.new()
	_engine.stream = gen
	_engine.volume_db = -4.0
	add_child(_engine)
	_engine.play()
	_pb = _engine.get_stream_playback()
	for i in 14:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool.append(p)
	_gun_wav = _make_gun()
	_boom_wav = _make_boom()
	_hit_wav = _make_hit()


func set_engine(throttle: float, speed: float, on: bool) -> void:
	_throttle = throttle
	_speed = speed
	_engine_on = on


func gun(vol := 1.0) -> void:
	_play(_gun_wav, vol * 0.6, randf_range(0.92, 1.08))


func enemy_gun(dist: float) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_enemy_gun < 60:
		return
	_last_enemy_gun = now
	_play(_gun_wav, clampf(1.0 - dist / 700.0, 0.0, 0.6) * 0.6, randf_range(0.8, 0.95))


func boom(vol: float) -> void:
	_play(_boom_wav, vol, randf_range(0.85, 1.1))


func hit() -> void:
	_play(_hit_wav, 0.5, randf_range(0.9, 1.2))


func toggle_mute() -> void:
	muted = not muted
	AudioServer.set_bus_mute(0, muted)


func _play(stream: AudioStream, vol: float, pitch := 1.0) -> void:
	if vol <= 0.01:
		return
	var p := _pool[_pool_i]
	_pool_i = (_pool_i + 1) % _pool.size()
	p.stream = stream
	p.volume_db = linear_to_db(vol)
	p.pitch_scale = pitch
	p.play()


func _process(_delta: float) -> void:
	if _pb == null:
		return
	var playing := Game.state == Game.State.PLAY and not get_tree().paused
	var tgt_vol := (0.07 + _throttle * 0.13) if (playing and _engine_on) else 0.0
	var tgt_wind := clampf(_speed / 70.0, 0.0, 1.0) * 0.22 if playing else 0.0
	var tgt_f := 30.0 + _throttle * 55.0 + _speed * 0.25
	var a_lp := 1.0 - exp(-TAU * 650.0 / RATE)
	var smooth := 1.0 / (RATE * 0.15)
	var n := _pb.get_frames_available()
	for i in n:
		_freq += (tgt_f - _freq) * smooth
		_eng_vol += (tgt_vol - _eng_vol) * smooth
		_wind_vol += (tgt_wind - _wind_vol) * smooth
		_ph1 = fmod(_ph1 + _freq / RATE, 1.0)
		_ph2 = fmod(_ph2 + _freq * 0.5 / RATE, 1.0)
		_lfo = fmod(_lfo + _freq * 0.25 / RATE, 1.0)
		var x := (_ph1 * 2.0 - 1.0) + (0.4 if _ph2 < 0.5 else -0.4)
		_lp += a_lp * (x - _lp)
		var am := 1.0 if _lfo < 0.5 else 0.25
		var noise := randf() * 2.0 - 1.0
		_w1 += 0.2 * (noise - _w1)
		_w2 += 0.03 * (noise - _w2)
		var s := _lp * am * _eng_vol * 2.4 + (_w1 - _w2) * _wind_vol * 2.2
		_pb.push_frame(Vector2(s, s))


# ---------------------------------------------------------------- sinh âm
func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.stereo = false
	w.data = data
	return w


func _make_gun() -> AudioStreamWAV:
	var n := int(RATE * 0.12)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := i / RATE
		var noise := randf() * 2.0 - 1.0
		lp += 0.4 * (noise - lp)
		lp2 += 0.05 * (noise - lp2)
		s[i] = (lp - lp2) * exp(-t * 45.0) * 0.9 + sin(TAU * 110.0 * t) * exp(-t * 32.0) * 0.6 + lp2 * exp(-t * 20.0) * 1.5
	return _wav(s)


func _make_boom() -> AudioStreamWAV:
	var n := int(RATE * 2.2)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	var lp2 := 0.0
	for i in n:
		var t := i / RATE
		var noise := randf() * 2.0 - 1.0
		lp += 0.08 * (noise - lp)
		lp2 += 0.015 * (noise - lp2)
		s[i] = (lp * 2.2 * exp(-t * 2.6) + lp2 * 6.0 * exp(-t * 1.4) + sin(TAU * 45.0 * t) * exp(-t * 3.0) * 0.5) * minf(1.0, t * 200.0)
	return _wav(s)


func _make_hit() -> AudioStreamWAV:
	var n := int(RATE * 0.05)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := i / RATE
		var noise := randf() * 2.0 - 1.0
		lp += 0.5 * (noise - lp)
		s[i] = (noise - lp) * exp(-t * 90.0) * 0.9
	return _wav(s)
