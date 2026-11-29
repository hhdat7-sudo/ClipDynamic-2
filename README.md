# ClipDynamic — bản đã sửa (build ra IPA chưa ký)

Project gốc không archive được (exit code 65). Bản này đã sửa hết các lỗi
khiến compiler chết ở bước `EmitSwiftModule`, và thêm sẵn công cụ đóng gói IPA.

---

## 1. Đã sửa những gì

| # | Lỗi | Cách sửa |
|---|-----|----------|
| 1 | `ClipDynamicAttributes` chỉ nằm trong target extension → app chính báo `cannot find type ... in scope` (đúng 3 lỗi trong log) | Tách ra file riêng `ClipDynamic/ClipDynamicAttributes.swift`, add vào **cả 2** target |
| 2 | Extension thiếu `@main` → build ra `.appex` nhưng bundle không load, Live Activity không bao giờ chạy | Thêm `@main struct ClipDynamicWidgetBundle: WidgetBundle` |
| 3 | `Info.plist` app chính thiếu `NSSupportsLiveActivities` → Dynamic Island không hiện | Đã thêm `NSSupportsLiveActivities` + `NSSupportsLiveActivitiesFrequentUpdates` |
| 4 | `CODE_SIGN_ENTITLEMENTS` trỏ tới `ClipDynamic/ClipDynamic.entitlements` — file không tồn tại → `Build input file cannot be found` | Bỏ reference tới file không có (Live Activity không cần entitlement riêng) |
| 5 | App target không depends vào extension target → appex có thể chưa build xong đã bị embed | Thêm `PBXTargetDependency` + `PBXContainerItemProxy` |
| 6 | Thiếu shared scheme → `xcodebuild -scheme` fail trên CI | Thêm `ClipDynamic.xcodeproj/xcshareddata/xcschemes/ClipDynamic.xcscheme` |
| 7 | `ContentView` dùng `UIImage` nhưng không import UIKit | Thêm `import UIKit` |
| 8 | Không có icon → cài lên máy hiện ô trắng | Thêm `Assets.xcassets/AppIcon` (1024×1024, không alpha) |
| 9 | Target không có Resources build phase | Đã thêm |
| 10 | Workflow cũ chạy `sudo xcode-select -s /Applications/Xcode_16.app` — tên này không tồn tại trên runner → CI chết ngay bước đầu | Viết lại workflow, dùng Xcode mặc định của `macos-15` |

Ngoài ra: `ActivityAttributes.ContentState` được đánh dấu `Sendable`, và `ContentView`
đánh dấu `@MainActor` để không vướng strict concurrency khi mở bằng Xcode 16.

---

## 2. Build ra IPA

⚠️ iOS **chỉ** build được trên macOS có Xcode. Không có cách nào build iOS trên Linux/Windows.
Chọn 1 trong 2 cách dưới.

### Cách A — có Mac (nhanh nhất, ~2 phút)

```bash
cd ClipDynamic-builder
bash make-ipa.sh
```

Xong sẽ có `ClipDynamic-unsigned.ipa` ngay trong thư mục.

Script làm: build Release cho `iphoneos`, tắt ký (`CODE_SIGNING_ALLOWED=NO`),
kiểm tra `.app` + `.appex` + `NSSupportsLiveActivities`,
rồi đóng gói `Payload/` bằng `ditto` → IPA.

### Cách B — không có Mac → dùng GitHub Actions (miễn phí)

1. Tạo repo mới trên GitHub (private cũng được).
2. Upload toàn bộ thư mục này lên (nhớ giữ thư mục `.github/workflows/`).
3. Vào tab **Actions** → chọn **Build unsigned IPA** → **Run workflow**.
4. Đợi ~2–4 phút → mở run vừa chạy → mục **Artifacts** → tải
   `ClipDynamic-unsigned-ipa.zip`, giải nén ra `ClipDynamic-unsigned.ipa`.

Workflow có sẵn `workflow_dispatch` nên bấm chạy tay được, không cần push commit mới.

---

## 3. Ký rồi cài lên iPhone

File IPA xuất ra **chưa ký**. Cài thẳng sẽ báo lỗi. Ký bằng:

- **Sideloadly** (Windows/Mac) — kéo IPA vào, nhập Apple ID, Sign. Miễn phí, cert 7 ngày.
- **AltStore / SideStore** — ký + tự gia hạn.
- **ESign / iMazing / TrollStore** — tuỳ máy và iOS.
- Có Mac + Apple Developer account thì mở Xcode, chọn Team, chạy trực tiếp lên máy cũng được.

Sau khi cài: **Cài đặt → ClipDynamic → Bật "Live Activities"** thì Dynamic Island mới hiện.

---

## 4. Lưu ý

- **Deployment target đang là iOS 18.0** (giữ nguyên như project gốc). Máy chạy iOS 17
  sẽ không cài được. Muốn hạ xuống 17.0: mở Xcode → chọn cả 2 target → General →
  Minimum Deployments → 17.0. Code hiện tại không dùng API nào riêng của iOS 18 nên
  hạ được, nhưng bạn tự kiểm tra lại phần bạn thêm sau này.
- **Bundle ID** đang là `com.clipdynamic.app` / `com.clipdynamic.app.liveactivity`.
  Nếu ký bằng Apple ID cá nhân mà bị trùng, đổi sang domain của bạn
  (nhớ đổi **cả 2** target, và bundle của extension phải bắt đầu bằng bundle của app).
- **Live Activity cần iPhone** (Dynamic Island chỉ có trên 14 Pro trở lên; máy không có
  Dynamic Island vẫn hiện ở Lock Screen).
- Sau khi sửa file `.swift` nào, nhớ kiểm tra file đó có nằm trong đúng target không
  (Xcode → chọn file → File Inspector → Target Membership). Đây chính là loại lỗi đã
  làm project này chết lúc đầu.

---

## 5. Cấu trúc

```
ClipDynamic-builder/
├── ClipDynamic/
│   ├── ClipDynamicApp.swift
│   ├── ContentView.swift
│   ├── ClipboardManager.swift
│   ├── ClipboardItem.swift
│   ├── ClipDynamicAttributes.swift      ← file dùng chung 2 target
│   ├── Assets.xcassets/AppIcon.appiconset/
│   └── Info.plist                        ← có NSSupportsLiveActivities
├── ClipDynamicLiveActivity/
│   ├── ClipDynamicLiveActivity.swift     ← có @main WidgetBundle
│   └── Info.plist
├── ClipDynamic.xcodeproj/
│   ├── project.pbxproj
│   └── xcshareddata/xcschemes/ClipDynamic.xcscheme
├── .github/workflows/build-ipa.yml
├── make-ipa.sh
└── README.md
```

---

## 6. Về việc kiểm chứng

Mình **không có macOS/Xcode** nên **chưa build thử được** — không thể nói "chắc chắn 100%".
Những gì đã làm được: đọc toàn bộ project, đối chiếu từng lỗi trong log với code,
sửa đúng 10 điểm ở trên, và kiểm tra lại cấu trúc project (mọi reference trong
`project.pbxproj` đều trỏ tới file có thật, cả 2 target đều có `ClipDynamicAttributes`).

Nếu build vẫn lỗi: gửi log từ dòng đầu tiên có chữ `error:` trở xuống — chỉ đúng file/dòng.
