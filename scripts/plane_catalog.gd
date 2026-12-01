class_name PlaneCatalog
extends RefCounted
## Danh mục mô hình máy bay. Mọi mô hình dùng chung quy ước của sopwith_camel.glb:
## mũi hướng +Z, trục Y hướng lên, đơn vị mét.
## - model: mô hình ngoài (PlaneVisual).
## - cockpit: mô hình buồng lái cùng hệ toạ độ (chỉ máy bay người chơi), "" = không có.
## - weight / from_wave: chỉ dùng cho máy bay địch (tỉ lệ xuất hiện, đợt bắt đầu xuất hiện).
## Thông số thật của từng mẫu nằm ở data/plane_specs.json (khoá "file" = id). stats() quy đổi chúng
## thành hệ số trong game, so với Yak-3 (= cách bay đã cân chỉnh sẵn): sửa tệp JSON là game đổi theo.

const DEFAULT_PLAYER := "yak3"
const SPECS_PATH := "res://data/plane_specs.json"
const REF_ID := "yak3"   ## mẫu chuẩn: mọi hệ số = 1
## Hoả lực tương đối (so với Yak-3: 1 pháo 20 mm + 2 súng máy) và nhịp bắn, rút từ mục "vu_khi".
const GUNS := {
	"yak3": [1.0, 1.0], "la5fn": [1.2, 1.0], "i16": [0.75, 1.35], "il2_sturmovik": [1.35, 0.95], "pe2": [0.8, 1.0],
	"bf109_g": [1.05, 1.0], "fw190_a8": [1.4, 1.0], "ju87_b_stuka": [0.7, 1.0], "he111_h": [0.6, 1.0], "me262_a": [1.6, 0.85],
}
const NEUTRAL := {"speed": 1.0, "roll": 1.0, "pitch": 1.0, "armor": 1.0, "guns": 1.0, "rate": 1.0, "size": 1.0}

static var _specs := {}

const PLAYER := [
	{"id": "yak3", "title": "Yakovlev Yak-3", "short": "Yak-3",
		"model": "res://assets/planes/lienxo/yak3.glb", "cockpit": "res://assets/planes/lienxo/yak3_cockpit.glb"},
	{"id": "la5fn", "title": "Lavochkin La-5FN", "short": "La-5FN",
		"model": "res://assets/planes/lienxo/la5fn.glb", "cockpit": "res://assets/planes/lienxo/la5fn_cockpit.glb"},
	{"id": "i16", "title": "Polikarpov I-16", "short": "I-16",
		"model": "res://assets/planes/lienxo/i16.glb", "cockpit": "res://assets/planes/lienxo/i16_cockpit.glb"},
	{"id": "il2_sturmovik", "title": "Ilyushin Il-2 Sturmovik", "short": "Il-2",
		"model": "res://assets/planes/lienxo/il2_sturmovik.glb", "cockpit": "res://assets/planes/lienxo/il2_sturmovik_cockpit.glb"},
	{"id": "pe2", "title": "Petlyakov Pe-2", "short": "Pe-2",
		"model": "res://assets/planes/lienxo/pe2.glb", "cockpit": "res://assets/planes/lienxo/pe2_cockpit.glb"},
	{"id": "sopwith_camel", "title": "Sopwith Camel", "short": "Camel",
		"model": "res://assets/sopwith_camel.glb", "cockpit": "res://assets/sopwith_camel_cockpit.glb"},
]

const ENEMY := [
	{"id": "bf109_g", "title": "Messerschmitt Bf 109 G", "model": "res://assets/planes/luftwaffe/bf109_g.glb",
		"weight": 4.0, "from_wave": 1},
	{"id": "fw190_a8", "title": "Focke-Wulf Fw 190 A-8", "model": "res://assets/planes/luftwaffe/fw190_a8.glb",
		"weight": 3.0, "from_wave": 1},
	{"id": "ju87_b_stuka", "title": "Junkers Ju 87 B Stuka", "model": "res://assets/planes/luftwaffe/ju87_b_stuka.glb",
		"weight": 2.0, "from_wave": 2},
	{"id": "he111_h", "title": "Heinkel He 111 H", "model": "res://assets/planes/luftwaffe/he111_h.glb",
		"weight": 1.0, "from_wave": 3},
	{"id": "me262_a", "title": "Messerschmitt Me 262 A", "model": "res://assets/planes/luftwaffe/me262_a.glb",
		"weight": 1.0, "from_wave": 5},
]


static func find(id: String) -> Dictionary:
	for e in PLAYER + ENEMY:
		if e["id"] == id:
			return e
	return {}


## Thông số thật của mẫu `id` (rỗng nếu tệp không có mẫu này, ví dụ Sopwith Camel).
static func specs(id: String) -> Dictionary:
	if _specs.is_empty():
		var f := FileAccess.open(SPECS_PATH, FileAccess.READ)
		if f:
			var data = JSON.parse_string(f.get_as_text())
			if data is Array:
				for e in data:
					if e is Dictionary and e.has("file"):
						_specs[str(e["file"])] = e
		if _specs.is_empty():
			push_warning("PlaneCatalog: không đọc được " + SPECS_PATH)
			_specs[""] = {}
	return _specs.get(id, {})


## Hệ số trong game của mẫu `id` so với Yak-3:
## speed (tốc độ tối đa), roll / pitch (tốc độ lăn / ngóc), armor (chia sát thương nhận vào),
## guns (sát thương mỗi viên), rate (nhịp bắn), size (bán kính trúng đạn theo sải cánh).
## Chênh lệch tốc độ được nén 30% để máy bay chậm vẫn chơi được.
static func stats(id: String) -> Dictionary:
	var s := specs(id)
	var r := specs(REF_ID)
	if s.is_empty() or r.is_empty():
		return NEUTRAL.duplicate()
	var v := float(s["toc_do_max_kmh"]) / float(r["toc_do_max_kmh"])
	var span := float(s["sai_canh_m"])
	var mass := float(s["khoi_luong_kg"])
	var armor := pow(mass / float(r["khoi_luong_kg"]), 0.35)
	if str(s.get("vai_tro", "")).begins_with("Cường kích"):
		armor *= 1.5   # Il-2: khoang lái và động cơ bọc thép
	var g: Array = GUNS.get(id, [1.0, 1.0])
	return {
		"speed": 1.0 + (v - 1.0) * 0.7,
		"roll": clampf(pow(float(r["sai_canh_m"]) / span, 0.8), 0.45, 1.1),
		"pitch": clampf(pow(float(r["khoi_luong_kg"]) / mass, 0.3), 0.55, 1.15),
		"armor": clampf(armor, 0.8, 2.0),
		"guns": float(g[0]),
		"rate": float(g[1]),
		"size": clampf(span / float(r["sai_canh_m"]), 1.0, 2.4),
	}


static func player_index(id: String) -> int:
	for i in PLAYER.size():
		if PLAYER[i]["id"] == id:
			return i
	return -1


## Máy bay người chơi kế tiếp (vòng lại đầu danh sách).
static func next_player(id: String, step := 1) -> String:
	var i := maxi(player_index(id), 0)
	return PLAYER[posmod(i + step, PLAYER.size())]["id"]


## Chọn ngẫu nhiên một mẫu máy bay địch theo trọng số, chỉ trong các mẫu đã mở ở đợt `wave`.
static func random_enemy(wave: int) -> String:
	var pool := ENEMY.filter(func(e: Dictionary) -> bool: return wave >= int(e["from_wave"]))
	if pool.is_empty():
		pool = [ENEMY[0]]
	var total := 0.0
	for e in pool:
		total += float(e["weight"])
	var r := randf() * total
	for e in pool:
		r -= float(e["weight"])
		if r <= 0.0:
			return e["id"]
	return pool[-1]["id"]
