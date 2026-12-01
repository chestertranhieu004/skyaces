# Sky Aces 1917 — bản Godot 4

Bản chuyển từ phiên bản web (Three.js) sang **Godot 4.7**. Dùng cùng mô hình `assets/sopwith_camel.glb`.

## Mở và chạy
- **Mở trong editor:** nhấp đúp `mo_editor.bat`, hoặc trong Godot Project Manager chọn *Import* → chọn `project.godot`.
- **Chơi ngay:** nhấp đúp `choi_game.bat`, hoặc trong editor nhấn **F5**.
- **Xuất file .exe:** Project → Export → Add… → Windows Desktop (lần đầu cần tải *Export Templates*).

Không cần Internet; mọi âm thanh và địa hình được sinh bằng code.

## Cấu trúc project
```
project.godot        cấu hình, Input Map (bàn phím + tay cầm), autoload Game
assets/              sopwith_camel.glb (Godot tự import)
scenes/
  main.tscn          scene chính: môi trường, mặt trời, World, Player, Enemies, Camera, UI
  plane.tscn         mô hình máy bay + script PlaneVisual (cánh quạt, bánh lái, màu địch)
  player.tscn        máy bay người chơi
  enemy.tscn         máy bay địch (plane.tscn với enemy_livery = true)
  ui.tscn            HUD + menu chính / tạm dừng / kết thúc
ui/theme.tres        theme giao diện (màu, khung, nút)
scripts/
  game.gd            autoload: trạng thái, điểm, tham chiếu giữa các hệ thống
  main.gd            điều phối: bắt đầu, các đợt địch, tạm dừng, kết thúc
  world.gd           sinh địa hình, sân bay, cây, làng, mây; terrain_h()
  player.gd          vật lý bay, cất/hạ cánh, súng
  enemy.gd           AI máy bay địch
  bullets.gd         đạn vạch đường (MultiMesh) + kiểm tra trúng
  effects.gd         nổ, khói, tia lửa (GPUParticles3D)
  sfx.gd             âm thanh tổng hợp (động cơ, súng, nổ)
  camera_rig.gd      camera bám đuôi / buồng lái / xa
  ui.gd, overlay.gd  HUD chữ và HUD vẽ (la bàn, radar, tâm ngắm)
```

## Chỉnh nhanh trong editor
- **Thông số bay:** chọn node `Player` trong `main.tscn` → Inspector (khối lượng, lực đẩy, tốc độ lăn/chúc…).
- **Bản đồ:** chọn node `World` → `terrain_seed`, `tree_count`, `cloud_clusters`.
- **Độ khó / nhịp đợt địch:** chọn node `Main` → `wave_break`, `max_enemies_per_wave`…
- **Phím điều khiển:** Project → Project Settings → Input Map.
- **Bầu trời, sương mù, ánh sáng:** node `WorldEnvironment` và `Sun`.

## Quy ước toạ độ
Mũi máy bay hướng **+Z**, trục **Y** hướng lên, cánh phải là **−X** (giữ nguyên như file GLB).
Hướng 0° (Bắc) là +Z.
