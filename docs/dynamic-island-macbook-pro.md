# MacBook Pro PROLED XDR + Dynamic Island: ảnh hưởng tới CamNotch

Nghiên cứu ngày 2026-12-12 từ báo chí/review, **chưa có máy thật để đo**. Mỗi dòng ghi rõ mức chắc chắn.

## Sự thật đã xác nhận

- Apple công bố 2026-10-28: MacBook Pro 14"/16" PROLED XDR (M5 Pro/Max), màn cảm ứng, giao hàng từ 2026-11-06. Là Mac **duy nhất** có Dynamic Island. ([TidBITS](https://tidbits.com/2026/10/28/new-macbook-pro-gets-proled-xdr-display-touchscreen-dynamic-island/), [Apple Newsroom](https://www.apple.com/newsroom/2026/10/apple-unveils-groundbreaking-macbook-pro-with-proled-xdr-display/))
- Camera nằm trong lỗ khoét tròn nhỏ ("hole-punch"); menu bar "không còn mất một mảng lớn ở giữa". Island nằm "dead center in the menu bar"; menu item vẫn phải "nhảy qua" island như qua notch. ([Six Colors](https://sixcolors.com/post/2026/11/macbook-pro-with-proled-review-you-could-even-say-it-glows/))
- Island là "nơi ở mới của Spotlight, Live Activities và Siri AI": nghe máy, điều khiển nhạc, nhận AirDrop. Bấm/chạm để mở rộng; trỏ chuột dưới island có animation riêng của hệ thống. (Apple, Six Colors)
- Cảm ứng được macOS dịch thành click; không có hover khi dùng ngón tay. (TidBITS)
- macOS 27.3 (RC ngày 2026-12-07, chưa phát hành lúc viết): Live Activities cho **mọi Mac được hỗ trợ**, hiển thị dạng các viên nhỏ bên trái icon menu bar; trên PROLED MBP thì vào island. App bên thứ ba dùng được. Có cả Live Activity hệ thống (chỉ báo Protection Override) không ẩn được. ([AppleInsider](https://appleinsider.com/articles/26/11/04/macos-273-brings-live-activities-to-all-supported-macs), [Macworld](https://www.macworld.com/article/3277220/you-dont-need-a-3000-macbook-to-get-live-activities-in-your-menu-bar.html), [Daring Fireball](https://daringfireball.net/2026/12/macos_27-3_live_activity_protection_override))

## Chưa xác nhận

- Kích thước island/lỗ khoét, chiều cao menu bar, island có chạm mép trên không, hình dạng khi idle: **không nguồn nào nêu số**.
- Màn PROLED có báo `auxiliaryTopLeftArea/RightArea` và `safeAreaInsets.top` hay không: **không rõ**.
- ActivityKit cho macOS 27.3 (`Activity`, `ActivityConfiguration`, `DynamicIsland`, `LiveActivityIntent`): chỉ có một bài bên thứ ba đọc lại tài liệu Apple ([ideaxecution](https://www.ideaxecution.com/live-activities-macos-27-3-menu-bar-app/)). Đã kiểm tra trên máy này: SDK macOS **27.2** đánh dấu ActivityKit `@available(macOS, unavailable)` (chỉ có bản Mac Catalyst), nên **chưa build được** cho đến khi có Xcode với SDK 27.3. App menu-bar (accessory) có được tính là "foreground" để gọi `Activity.request` không thì chưa rõ.
- Island có chia trái/phải khi có hai activity như iPhone: chưa nêu.

## Ảnh hưởng lên code hiện tại

1. **Hai island chồng nhau (nghiêm trọng nhất).** `NotchController.init` (`Sources/CamNotch/NativeShell.swift:245`) chỉ coi màn có notch khi khoảng giữa hai vùng auxiliary nằm trong 40–400 pt. Lỗ khoét tròn gần như chắc chắn không thỏa → `detached = true`, CamNotch vẽ viên pill ở **chính giữa mép trên, cách mép 4 pt** (`NativeShell.swift:510`), ở level `.statusBar`, đè lên island của hệ thống. Đây cùng loại lỗi với quy tắc "Never double-HUD" trong [hud-spec](hud-spec.md): không bao giờ để hai bên cùng vẽ một chỗ.
2. **Trùng nội dung.** Từ 27.3, nhạc (Apple Music), ghi màn hình, cuộc gọi, AirDrop đã có Live Activity hệ thống, trong island hoặc menu bar. Activity media/ghi màn hình/mic-camera của CamNotch sẽ hiện **lần thứ hai** trên mọi Mac, không riêng PROLED.
3. **Hover không tồn tại với cảm ứng.** Khi chạm thì không có hover-peek (`expandOnHover`, camera sentinel); khi island nghỉ, panel ẩn và `ignoresMouseEvents`, nên không có gì để chạm. Menu ⌥⌘N đã bỏ theo ý chủ dự án (2026-12-13): người dùng cảm ứng và người chỉ dùng bàn phím không còn cách mở riêng; island vẫn mở bằng bấm khi đang có activity. Ở chế độ detached thì camera-peek vốn đã tắt (`NativeShell.swift:296`).

## Hướng đề xuất (cần chủ dự án chọn)

| Hướng | Làm gì | Đánh đổi |
|---|---|---|
| **A. Nhường island (khuyên dùng trước)** | Trên màn built-in có island hệ thống: không vẽ pill ở giữa mép trên; chỉ giữ panel mở bằng menu/phím tắt, hoặc đặt dưới island. | Ít code nhất, hết chồng hình. Cần một cách nhận diện màn PROLED đã đo trên máy thật (model id hoặc hình học màn); hiện **chưa biết**, không đoán. |
| **B. Xuất Live Activity qua ActivityKit** | Khi có SDK 27.3: widget extension + `ActivityConfiguration` (compact/minimal/expanded), app gửi activity của mình; hệ thống tự hiển thị vào island hoặc menu bar. | Đây là đường chính thống, dùng được trên mọi Mac 27.3+. Nhưng nâng deployment một phần lên 27.3, cần widget extension và có thể cần ký; chủ dự án không dùng Apple Developer ID nên extension có thể bị chặn. Phải xác minh. |
| **C. Giữ nguyên, vẽ đè** | Không đổi. | Hai island chồng nhau. Không chấp nhận được. |

Đề xuất: **A ngay khi có số đo**, B là việc sau, khi đã có SDK 27.3 và đã xác minh yêu cầu ký. Riêng vấn đề trùng nội dung (mục 2) nên có tùy chọn ẩn activity mà hệ thống đã hiển thị. Việc này chỉ làm được khi 27.3 phát hành và quan sát được hành vi thật.

## Đo trên máy PROLED (khi có quyền truy cập)

```sh
echo 'import AppKit; for s in NSScreen.screens { print(s.localizedName, s.frame, s.safeAreaInsets, s.auxiliaryTopLeftArea as Any, s.auxiliaryTopRightArea as Any) }' | swift -
sysctl -n hw.model
```

Ghi lại kết quả trước khi viết code nhận diện cho hướng A.

## Island hoạt động thế nào (HIG + review), và CamNotch đã khớp đến đâu

Nguồn: [HIG Live Activities](https://developer.apple.com/design/human-interface-guidelines/live-activities) (Apple, có thẩm quyền), [MacRumors](https://www.macrumors.com/2026/10/28/apple-brings-dynamic-island-to-mac/), [Lowyat](https://www.lowyat.net/2026/409419/macbook-pro-proled-xdr-hands-on/), Six Colors, Macworld.

| Hành vi của island | CamNotch |
|---|---|
| Compact: một activity, hai cánh trái/phải quanh camera | Đã có (`IslandHeader`) |
| Minimal: hai activity thì **cả hai** thu thành glyph, một dính vào island, một tách rời | **Đổi 2026-12-13 theo chủ dự án**: trên Mac, activity đầu **giữ dạng compact** với dữ liệu sống (thời gian, sóng nhạc…), activity thứ hai chỉ được thêm thành bong bóng bên cạnh. Bản thu cả hai về glyph (theo iPhone) làm mất dữ liệu và để trống cánh phải |
| Hai cánh dẫn tới cùng một chỗ; chạm/bấm vào island để mở rộng | **Đã sửa**: trước chỉ cánh trái bấm được; giờ cả island đóng là một vùng bấm (`PanelPresentation.activate`) |
| Chạm khi island nghỉ (cảm ứng không có hover) | **Đã sửa**: bấm/chạm vào notch lúc nghỉ sẽ mở island (`CameraClickView`). Màn không có notch vẫn chưa có vùng bấm |
| Nền đen đặc; viền mảnh (key line) ở chế độ tối | **Đã thêm** viền trắng 14% dày 1 pt, chỉ ở cạnh dưới và hai bên với notch, cả viền với pill; **chỉ khi hệ thống ở chế độ tối** (theo `NSApp.effectiveAppearance`) |
| Alert: cập nhật quan trọng hiện dạng expanded của activity trong chốc lát | **Đã sửa**: thông báo nhạc (đổi bài) và lịch hiện thành trang mở rộng của activity đó trong thời gian của thông báo rồi tự thu lại (`PanelPresentation.alertTab`); bấm vào sẽ ghim mở. Các thông báo khác (âm lượng, pin, Bluetooth…) vẫn là dòng 64 pt |
| Bo góc đồng tâm, lề đều (ContainerRelativeShape) | **Đã sửa**: ảnh bìa, hàng dự báo, ô kéo tệp dùng `IslandWorkspace.innerRadius` = 32 − 24 = 8 pt. Không dùng `ContainerRelativeShape` vì island gắn notch có góc trên vuông |
| Hiệu ứng thay nội dung cho số | **Đã thêm** `.numericText` cho phần trăm tải, số tệp, đếm ngược sự kiện; tắt khi Reduce Motion. Đồng hồ `Text(.timer)` do hệ thống tự cập nhật nên không áp dụng |
| Animation ≤ 2 s, Reduce Motion | Đã có (spring, tắt khi Reduce Motion) |
| Kéo xuống từ island để mở bản lớn hơn | Đã có (vuốt xuống mở rộng) |
| Activity kết thúc là biến khỏi island ngay | Đã có. Riêng nhạc tạm dừng được giữ 5 phút (`pausedGrace`), chủ ý |
| Spotlight/Siri trong island | Không làm (ngoài phạm vi) |
| Compact sát camera | Giữ chữ ở cánh trái theo ý chủ dự án (2026-12-13), cắt bằng dấu … khi dài (tên tệp cắt ở giữa để giữ đuôi). Mỗi cánh **đo nội dung đang hiện** rồi cộng 12 pt mỗi bên (`PanelPresentation.leadingMeasure`/`trailingMeasure`); cánh trái không vượt mức của loại activity (120, ghi màn hình 88), quá thì chữ bị cắt. Trước khi đo được, dùng trường hợp rộng nhất (`Live.wings`). Đồng hồ dùng chữ số rộng đều nên chỉ đổi bề rộng khi thêm chữ số. Island lệch khỏi tâm camera; khe camera giữ đúng chỗ nhờ tính phần bên phải từ kích thước và độ lệch đang chạy. HIG khuyên hai cánh cân nhau; chủ dự án chọn bỏ khoảng trống |
| Minimal hiển thị dữ liệu sống, không chỉ logo | **Đã sửa** cho bong bóng: sự kiện hiện số phút còn lại ("12m"/"12p") theo màu lịch; khay tệp hiện số tệp; nhạc có vòng tiến độ; tải tệp vốn có vòng |
| Minimal chỉ có một glyph | Bỏ cùng thay đổi trên: không còn glyph trên island, cánh phải không còn phải khép về 0 |
| Key line nhuộm màu theo nội dung | Thử rồi bỏ theo ý chủ dự án (2026-12-13): viền giữ trắng 14% |
| Thay đổi phần tử bằng cách di chuyển, không xóa rồi chèn lại | **Đã sửa**: mở/đóng island ở trang nhạc, ảnh bìa compact 22 pt bay tới ảnh bìa 52 pt của trình phát và ngược lại, theo cùng lò xo với kích thước island (`ExpandedArtworkKey`, `artworkInFlight`) |
| Ưu tiên phía phải (chủ dự án, 2026-12-13) | Menu bar bên phải là các mục trạng thái (có thể rất nhiều), bên trái chỉ là menu của app: dữ liệu đặt bên trái khi được, cánh phải chỉ giữ một dữ liệu ngắn, bubble vẫn ở bên phải. Khay tệp: thử đặt số tệp cạnh khay rồi bỏ theo ý chủ dự án: số tệp vẫn ở cánh phải |
| Hai cánh bổ sung, không lặp nhau | Cuộc gọi: chỉ đồng hồ (bỏ dấu camera). Cánh trái luôn có dấu và tên (app, bài, sự kiện, tệp; "Recording", "Files", "Camera" khi không có app); chỉ bubble (minimal) là dấu đơn, theo ý chủ dự án. Micro/camera: đồng hồ cam (có micro) hoặc xanh (chỉ camera), không còn biểu tượng micro/camera. Tải tệp: % hoặc vòng khi chưa biết kích thước, không cả hai. Nhạc tạm dừng: dấu ⏸ thay sóng nhạc đứng im |
| Sự kiện đang diễn ra | Cánh phải hiện số phút còn lại ("còn 20 phút"), không còn "Now" cố định; sự kiện cả ngày vẫn "Now" |
| Trang cho activity không có trang riêng | Trang **Live** (`ActivityTab.live`): cuộc gọi, micro/camera, ghi màn hình, tải tệp; mỗi dòng có app, loại (gọi video/thoại…), thời gian hoặc %, nút mở app hoặc hiện tệp. Hover vào island mở trang này thay vì trang dùng gần nhất |
| Từ 3 activity | Bubble có số "+N" ở góc; VoiceOver đọc "…, and N more" |
| VoiceOver đọc dữ liệu sống | Island compact có giá trị: thời lượng cuộc gọi/ghi/micro, %, đang phát/tạm dừng, phút sự kiện |
| Thời gian cuộc gọi qua lần khởi động lại | `CaptureResume`: giờ bắt đầu được lưu (nhịp mỗi phút và khi thoát); mở lại trong 90 s mà cùng app vẫn giữ micro thì đếm tiếp. Rủi ro: cúp máy rồi gọi cuộc mới trong lúc CamNotch tắt dưới 90 s thì đếm tiếp nhầm |
| QA | `CAMNOTCH_SWIFT_FLAGS=-DCAMNOTCH_QA scripts/build-app.sh` build bản QA có `CAMNOTCH_QA=call,mic,camera,recording,paused,no-media,event-now,files=N,expand=<tab>` để dựng trạng thái chụp ảnh; bản thường không có mã này |
| Chế độ island gọn (Cài đặt › Chung › Live activities › "Compact island", mặc định tắt) | Bật: cánh trái chỉ còn dấu (icon app, ảnh bìa, dấu lịch), cánh phải giữ dữ liệu sống. Không có mức "chỉ icon" cả hai bên: dữ liệu bên phải là điều chủ dự án muốn giữ |
