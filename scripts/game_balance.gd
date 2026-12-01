class_name GameBalance
extends Resource
## Thông số cân bằng gameplay, chỉnh trong Inspector tại res://data/game_balance.tres.
## (Thông số bay nằm ở node Player; nhịp đợt địch nằm ở node Main.)

@export_group("Điểm")
@export var score_per_hit := 10                 ## mỗi viên đạn trúng địch
@export var score_per_kill_per_wave := 100      ## điểm hạ 1 máy bay = giá trị này × số đợt

@export_group("Người chơi")
@export var wave_clear_heal := 25.0             ## máu hồi khi xong một đợt
@export var repair_rate := 12.0                 ## máu/giây khi đứng yên ở sân bay
@export var repair_radius := 450.0              ## bán kính vùng sửa chữa quanh sân bay (m)
@export var arena_grace_time := 10.0            ## giây được phép ở ngoài vùng chiến sự
@export var arena_damage_per_sec := 8.0         ## sát thương/giây sau đó (pháo phòng không)

@export_group("Máy bay địch")
@export var enemy_bullet_damage := 2.5          ## sát thương mỗi viên đạn địch
@export var enemy_bullet_damage_hard := 3.5     ## sát thương từ đợt `hard_from_wave`
@export var hard_from_wave := 4
@export var enemy_base_skill := 0.25            ## kỹ năng ở đợt 0 (0..1)
@export var enemy_skill_per_wave := 0.1
@export var enemy_base_speed := 44.0            ## m/s
@export var enemy_speed_per_wave := 1.2
@export var enemy_fire_range := 450.0           ## m
@export var collision_distance := 7.5           ## va chạm trên không (m)


func enemy_damage(wave: int) -> float:
	return enemy_bullet_damage_hard if wave >= hard_from_wave else enemy_bullet_damage


func enemy_skill(wave: int) -> float:
	return minf(1.0, enemy_base_skill + wave * enemy_skill_per_wave)
