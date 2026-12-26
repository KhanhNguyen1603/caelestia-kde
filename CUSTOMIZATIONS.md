# Tổng hợp các thay đổi và tối ưu hóa (Customizations & Optimizations)

Tài liệu này tổng hợp toàn bộ các chỉnh sửa, tối ưu hóa và tính năng mới trên fork [KhanhNguyen1603/caelestia-kde](https://github.com/KhanhNguyen1603/caelestia-kde.git) dựa trên bản phát hành **`v3.0.0`** của upstream [`caelestia-kde/caelestia`](https://github.com/caelestia-kde/caelestia).

> **Cấu trúc chuỗi commit (Layered Atomic Commits):**
> - **Tầng 1 (10 commits PR-ready):** Các bản vá lỗi và tính năng sạch, đạt chuẩn CI upstream (0 lỗi linter/hygiene mới, không kèm tài liệu fork).
> - **Tầng 2 (5 commits Fork-only):** Các tùy biến cá nhân, chuyển hướng updater về fork và tài liệu nội bộ này.
> - **Đã gỡ bỏ khi lên `v3.0.0` (upstream đã tích hợp sẵn):**
>   - *Bảng "Create New..." tạo tệp & thư mục mới trên Desktop* → upstream có sẵn menu con **Create New** (`NewFileTemplates.qml`), hỗ trợ cả tệp mẫu trong thư mục Templates của người dùng. Khác bản cũ: không có bảng đặt tên và không có sẵn mục Markdown (thêm một tệp `.md` vào Templates là có).
> - **Đã gỡ bỏ khi lên `v2.8.0` (upstream đã tích hợp sẵn):**
>   - *Khôi phục Built-in Cava Visualizer cho Quickshell Wallpaper* → upstream đã hỗ trợ chính thức (`Visualiser.qml` + chọn engine + Circular Visualizer / Snowfall).
>   - *Xóa khung ảnh động trong Power Menu* → upstream đã chuyển `session/Content.qml` sang danh sách tùy biến trong **Nexus → Services → Session** (có thể xóa entry GIF trực tiếp trong cài đặt).

---

## Tầng 1 — Các cải tiến & bản vá lỗi (PR-ready)

### 1. Biểu tượng Desktop Super Small (32px)
* **Tệp ảnh hưởng:** `shell/modules/background/desktopicons/ViewOptions.qml`, `shell/modules/nexus/pages/desktop/DesktopSettingsPage.qml`, `shell/services/DesktopLayout.qml`
* **Chi tiết:** Bổ sung mức kích thước biểu tượng **Super Small (32px)** bên cạnh các mức mặc định 48px, 64px, 80px, 96px.

### 2. Bảo vệ an toàn con trỏ màn hình khi Output Teardown (Lock/DPMS/Unplug)
* **Tệp ảnh hưởng:** `shell/modules/background/DesktopIcons.qml`, `shell/services/DesktopLayout.qml`, `shell/modules/dashboard/Content.qml`
* **Chi tiết:**
  * Lưu trữ tên màn hình đã đăng ký (`registeredScreenName` / `screenName`) trong `DesktopIcons.qml` (bao gồm các binding reactive `barItem`, `belongsToThisScreen`, `DesktopDrag`, và `Connections` của `DesktopLayout`) và kiểm tra khớp tham chiếu controller trong `DesktopLayout.unregisterController(screenName, controller)` để triệt tiêu `TypeError: Cannot read property 'name' of null` và ngăn màn hình cũ bị `deleteLater` xóa nhầm controller của màn hình mới.
  * Thêm guard `screenState` khác `null` trong `shell/modules/dashboard/Content.qml` (`onDashboardTabsChanged`, `currentIndex`, `onCountChanged`).

### 3. Căn đều lề 4 cạnh lưới Desktop & tránh bị che dưới viền màn hình
* **Tệp ảnh hưởng:** `shell/modules/background/DesktopIcons.qml`, `tests/test_desktop_widget_arrangement.sh`
* **Chi tiết:**
  * `v3.0.0` đã tự giãn chiều ngang; fork giãn thêm `cellHeight` (và giữ ô không nhỏ hơn `nominalCellWidth`/`nominalCellHeight`), giúp 4 cạnh đều nhau thay vì dồn pixel dư xuống dưới.
  * Đảm bảo `baseMargin` không nhỏ hơn `Config.border.thickness` để icon không bị chui xuống dưới viền màn hình.

### 4. AutoScheme đợi `Colours.schemeLoaded` trước khi quyết định chế độ Sáng/Tối
* **Tệp ảnh hưởng:** `shell/services/AutoScheme.qml`
* **Chi tiết:** Chặn `AutoScheme.apply()` chạy trước khi file màu trên đĩa được đọc xong (`Colours.schemeLoaded`), đồng thời so sánh với `Colours.currentLight` thay vì `Colours.light` để tránh tự đảo nhầm sang dark khi khởi động.

### 5. Sửa lỗi mở app terminal & tự động chèn cờ thực thi (`-e` / `--`)
* **Tệp ảnh hưởng:** `shell/utils/Launch.qml`, `tests/test_updates_surface.sh`
* **Chi tiết:**
  * `v3.0.0` đặt trùng tên property `terminalCommand` và hàm `terminalCommand()`, khiến mở app terminal từ launcher bị `TypeError`. Fork đổi property thành `terminalProgram`.
  * `terminalCommandFor()` tự động chèn `--` (cho `foot`, `footclient`, `gnome-terminal`, `ptyxis`, `blackbox`) hoặc `-e` (cho `ghostty`, `alacritty`, `kitty`, `konsole`, `wezterm`, ...) khi chạy lệnh trong terminal mà user chưa chỉ định sẵn cờ.

### 6. Tách riêng cài đặt bo góc viền trên và viền dưới (`roundingTop` / `roundingBottom`)
* **Tệp ảnh hưởng:** `shell/plugin/src/Caelestia/Config/borderconfig.hpp`, `shell/plugin/src/Caelestia/Blobs/*`, `shell/modules/drawers/ContentWindow.qml`, `shell/modules/drawers/Interactions.qml`, `shell/modules/nexus/pages/wallandstyle/AppearancePage.qml`, `shell/modules/nexus/PageRowIndex.qml`, `tests/test_toast_position_and_radius.sh`
* **Chi tiết:** Tách `border.rounding` thành `roundingTop` và `roundingBottom` (có tương thích ngược `syncJson`), cập nhật SDF shader, vùng blur ở góc dùng `RoundedRegion` của `v3.0.0` với bán kính trên/dưới riêng (`rTop`/`rBottom`), có nút reset riêng và đã cập nhật `PageRowIndex.qml` cho tìm kiếm Nexus.

### 7. Khôi phục plugin `org.kde.image` khi shell sở hữu wallpaper và `skwd` đã dừng
* **Tệp ảnh hưởng:** `shell/services/Wallpapers.qml`
* **Chi tiết:** Tích hợp vào `applyWallpaperEngine()`; khi shell thực sự sở hữu wallpaper (`quickshell` hoặc `auto` khi `skwd-walld` không chạy), chỉ chuyển desktop đang kẹt ở plugin `org.skwd.wall.plasma` về `org.kde.image` mà không đụng tới plugin do người dùng chủ động chọn.

### 8. Tự động chuyển cặp hình nền Sáng/Tối theo thay đổi giao diện
* **Tệp ảnh hưởng:** `shell/services/Wallpapers.qml`
* **Chi tiết:** Tự động nhận diện cặp ảnh sáng/tối theo chuẩn KDE Wallpaper Package (`contents/images/` <-> `contents/images_dark/`) và các hậu tố thông dụng (`_dark`/`_light`, `-dark`/`-light`, `.dark`/`.light`, `_night`/`_day`, ...) khi `Colours.currentLight` đổi, có chống vòng lặp ping-pong.

### 9. Không ẩn Visualizer, Lyrics và Desktop Widgets khi bấm `Meta + D` (Show Desktop)
* **Tệp ảnh hưởng:** `shell/services/Kwin.qml`, `shell/services/PlasmaWidgets.qml`
* **Chi tiết:** Kiểm tra `if (root.showingDesktop) return false;` trong `Kwin.windowHidesDesktopWidgets()` và thêm `Kwin.showingDesktop` vào dependency của `windowHidesVisualizer`, giúp Visualizer, Desktop Lyrics, Desktop Shapes và System Widget hiện ngay khi bật Show Desktop (`Meta + D`) thay vì bị auto-hide nhầm do cửa sổ maximized chưa có `minimized = true`.

### 10. Độ trễ mở panel khi rê chuột tới cạnh màn hình (`hoverDelay` + viền sáng báo hiệu)
* **Tệp ảnh hưởng:** `shell/plugin/src/Caelestia/Config/dashboardconfig.hpp`, `shell/plugin/src/Caelestia/Config/utilitiesconfig.hpp`, `shell/plugin/src/Caelestia/Config/osdconfig.hpp`, `shell/modules/drawers/Interactions.qml`, `shell/modules/drawers/ContentWindow.qml`, `shell/components/effects/EdgeGlow.qml`, `shell/modules/nexus/pages/panels/DashboardPanelSettings.qml`, `shell/modules/nexus/pages/panels/UtilitiesPanel.qml`, `shell/modules/nexus/pages/panels/OsdPanel.qml`, `shell/modules/nexus/PageRowIndex.qml`
* **Chi tiết:**
  * Thêm `hoverDelay` (mili giây, mặc định `0`) cho **Dashboard**, **Quick toggle** và **OSD**: con trỏ phải nằm trong vùng trigger đủ thời gian thì panel mới mở, rời vùng sớm hơn là huỷ — chặn tình trạng lỡ vuột chuột qua cạnh đã bật panel.
  * Chỉ áp dụng cho chiều **mở**; chiều đóng giữ nguyên tức thời như cũ. `hoverDelay = 0` cho hành vi cũ (mở ngay), nên mặc định không đổi gì.
  * Timer kiểm tra `containsMouse` trước khi mở, tránh panel bật "ma" khi con trỏ đã sang màn hình khác.
  * Trong lúc đếm giờ, **cạnh màn hình sáng lên** (`shell/components/effects/EdgeGlow.qml`): vệt sáng màu accent (`Colours.palette.m3primary`), dùng `Rectangle` + `Gradient` kết hợp `layer.effect: Mask` (`MultiEffect` với `maskSpreadAtMin: 1`). Cạnh dọc (OSD) bật `verticalEdge: true`. Bề ngang khớp `spanBounds` của vùng trigger; vẽ **dưới** panel; chỉ hiện khi `hoverDelay > 0`.
  * **Độ sáng là một núm duy nhất** (`glowBrightness`, 0–100, mặc định `50`): vừa là alpha đỉnh, vừa là độ sâu (`brightness/100 × 48px`).
  * Cấu hình trong Nexus: **Panels → Dashboard → Hover open delay**, **Panels → Quick toggle panel → Hover open delay**, **Panels → OSD → Open delay** (0–1000ms, bước 50ms, có nút reset); `PageRowIndex.qml` sinh lại bằng `tools/generate_settings_index.py`.

---

## Tầng 2 — Tùy biến nội bộ của Fork (Fork-only)

### 11. Thẻ gạt Keep Awake ở Sidebar & khóa sprite Khủng Long cổ điển
* **Tệp ảnh hưởng:** `shell/modules/sidebar/DinoGame.qml`, `shell/modules/sidebar/NotifDock.qml`
* **Chi tiết:** Khóa game khủng long sử dụng sprite `dino` cổ điển và thay thẻ gạt ở chân NotifDock thành nút **Keep Awake** (biểu tượng cà phê) gắn với `IdleInhibitor.enabled`.

### 12. Chuyển hướng Updater về Fork & ép build cục bộ
* **Tệp ảnh hưởng:** `scripts/08-build-shell.sh`, `update.sh`, `scripts/lib/update-history.sh`, `src/bin/caelestia-update`
* **Chi tiết:** Trỏ toàn bộ URL kiểm tra/cập nhật từ `caelestia-kde/caelestia` về `KhanhNguyen1603/caelestia-kde` và đặt mặc định `CAELESTIA_FORCE_BUILD_SHELL=1` để luôn biên dịch C++ plugin từ mã nguồn fork (bản plugin dựng sẵn của upstream không có `roundingTop`/`roundingBottom`/`hoverDelay`).
* **Lưu ý:** Cập nhật bằng `./update.sh`, không dùng nút Update trong Nexus: nút đó cập nhật theo tag, nên nếu fork có tag của upstream thì nó sẽ cài bản gốc, mất các commit riêng.

### 13. Bỏ viền quanh cửa sổ, giữ góc bo
* **Tệp ảnh hưởng:** `shell/plugin/src/Caelestia/Services/windowroundingconfig.cpp`, `shell/plugin/tests/windowrounding-test.cpp`
* **Chi tiết:** `v3.0.0` vẽ viền 1px quanh mọi cửa sổ (màu accent khi focus, xám khi không). Fork đặt `OutlineThickness` và `InactiveOutlineThickness` về `0`: cửa sổ vẫn bo góc theo **Rounded window corners** nhưng không còn viền. Sửa tay trong `kwinrc` không giữ được vì shell ghi đè nhóm `Round-Corners`.

### 14. Bỏ vệt mờ 1px ở mép màn hình khi `border.thickness = 0`
* **Tệp ảnh hưởng:** `shell/modules/drawers/ContentWindow.qml`
* **Chi tiết:** Khung của shell được khử răng cưa ngay tại mép, nên dù độ dày bằng `0` vẫn lem khoảng 15% lên pixel ngoài cùng, thấy rõ trên cửa sổ phóng to. Mỗi cạnh có độ dày `0` được đẩy ra ngoài màn hình 1px (`sdfOffsetLeft/Right/Top/Bottom`); cạnh có thanh bar hoặc có viền dày từ 1px trở lên không đổi.
