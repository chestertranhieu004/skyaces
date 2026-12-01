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
@export var enemy_base_speed := 40.0            ## m/s
@export var enemy_speed_per_wave := 0.8
@export var enemy_fire_range := 450.0           ## m
@export var collision_distance := 7.5           ## va chạm trên không (m)
@export_subgroup("Nhịp tấn công")
@export var max_attackers := 1                  ## số máy bay địch được lao vào tấn công cùng lúc ở đợt đầu
@export var attackers_per_waves := 3            ## thêm 1 suất tấn công sau mỗi chừng này đợt
@export var max_attackers_cap := 3
@export var waves_per_extra_enemy := 2          ## đợt n có 1 + ceil(n / giá trị này) máy bay
@export var enemy_aim_delay := 0.5              ## giây phải giữ ngắm trước khi nổ súng
@export var enemy_burst_time := 1.4             ## bắn liên tục tối đa (giây) rồi ngừng
@export var enemy_burst_pause := 1.2            ## nghỉ giữa các loạt (giây)
@export var wait_radius := 900.0                ## máy bay chờ lượt bay vòng ở khoảng cách này (m)


func enemy_damage(wave: int) -> float:
	return enemy_bullet_damage_hard if wave >= hard_from_wave else enemy_bullet_damage


@export_subgroup("Không chiến đồng đội")
@export var team_allies := 3                 ## số đồng minh đầu trận (được bổ sung đủ mỗi đợt)
@export var team_allies_per_waves := 3       ## thêm 1 đồng minh sau mỗi bấy nhiêu đợt
@export var team_allies_max := 5
@export var team_enemies := 4                ## số địch ở đợt 1
@export var team_enemies_per_wave := 1.0
@export var team_enemies_max := 10
@export var ally_skill := 0.55
@export var ally_damage_taken := 1.0         ## hệ số sát thương đạn địch lên đồng minh
@export var team_first_wave_delay := 5.0     ## giây chờ đợt đầu khi bắt đầu trên không


func team_allies_in_wave(wave: int) -> int:
	return mini(team_allies + maxi(wave - 1, 0) / maxi(team_allies_per_waves, 1), team_allies_max)


func team_enemies_in_wave(wave: int) -> int:
	return mini(team_enemies + floori(maxi(wave - 1, 0) * team_enemies_per_wave), team_enemies_max)


func attackers_allowed(wave: int) -> int:
	return mini(max_attackers + maxi(wave - 1, 0) / maxi(attackers_per_waves, 1), max_attackers_cap)


func enemies_in_wave(wave: int) -> int:
	return 1 + ceili(float(wave) / maxf(waves_per_extra_enemy, 1.0))


func enemy_skill(wave: int) -> float:
	return minf(1.0, enemy_base_skill + wave * enemy_skill_per_wave)
