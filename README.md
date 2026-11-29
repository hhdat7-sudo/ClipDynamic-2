# ClipDynamic — bảng tạm + Dynamic Island

App nhẹ (không thư viện ngoài, không CoreData), lưu mọi thứ bạn copy và hiện trên đảo động.

---

## 1. Vì sao bản cũ "ấn sao chép mà app không hoạt động"

Bản cũ có 4 lỗi logic, không phải lỗi build:

| # | Lỗi | Hệ quả |
|---|-----|--------|
| 1 | Chỉ đọc clipboard **1 lần** trong `.onAppear` | Copy xong quay lại app vẫn không thấy gì, phải kill app mở lại |
| 2 | `guard activity == nil else { return }` | Live Activity chỉ được tạo **1 lần duy nhất** trong đời app; nó kết thúc là không bao giờ bật lại |
| 3 | Không có mốc `changeCount` | Không biết "vừa có nội dung mới" hay "vẫn nội dung cũ" |
| 4 | Đọc `UIPasteboard.general.string` mà không kiểm tra `hasStrings` / `hasImages` | Nội dung là ảnh → trả về nil → im lặng không lưu |

## 2. Bản này hoạt động thế nào

```
Copy nội dung  →  ClipDynamic quét changeCount (0,4s/lần khi app mở)
              →  lưu vào bảng tạm (chữ + ảnh, không giới hạn số mục)
              →  Live Activity thu gọn hiện trên Dynamic Island kèm số mục
Nhấn giữ đảo  →  mở rộng: 3 mục mới nhất + nút "Mở bảng tạm"
Bấm nút       →  app mở bảng tạm dạng sheet ~1/4 màn hình, chạm 1 dòng là copy lại
```

- **Tự xoá**: 24 giờ / 7 ngày / Không xoá (mặc định 24h) — chọn trong app, xoá cả file ảnh đi kèm.
- **Không giới hạn** số mục khi chọn "Không xoá".
- **Ảnh** được thu nhỏ còn tối đa 1600px, JPEG 72% để không phình bộ nhớ.
- Copy trùng nội dung liền trước → bỏ qua (không tạo rác).

## 3. Một giới hạn của iOS bạn cần biết (không phải lỗi app)

iOS **không cho app nào chạy nền và đọc clipboard liên tục**. Vì vậy:

- App đang mở (hoặc vừa quay lại foreground) → đảo hiện **ngay lập tức**.
- App đã bị hệ thống treo hẳn → nội dung vẫn được lưu, nhưng đảo chỉ cập nhật khi bạn mở lại app một nhịp.

Muốn bấm 1 phát là mở app để quét ngay:

**Cài đặt → Trợ năng → Chạm → Chạm mặt sau → Chạm 2 lần → ClipDynamic**
(hoặc gán vào nút Tác vụ nếu máy có). Chạm mặt sau máy là app mở + quét + đảo hiện, mất chưa tới 1 giây.

Ngoài ra bật cái này để iOS **không hỏi "Cho phép dán?"** mỗi lần:

**Cài đặt → ClipDynamic → Dán từ ứng dụng khác → Cho phép**

## 4. Build ra file IPA

Không có Mac → dùng GitHub Actions (miễn phí):

```bash
cd ClipDynamic-builder
git init
git add -A
git commit -m "clipdynamic v2"
git branch -M main
git remote add origin https://github.com/<tên-bạn>/ClipDynamic.git
git push -u origin main
```

Vào repo → tab **Actions** → **Build unsigned IPA** → **Run workflow** → đợi ~3 phút
→ mở lần chạy đó → kéo xuống mục **Artifacts** → tải `ClipDynamic-unsigned-ipa` → giải nén ra `.ipa`.

Có Mac:

```bash
bash make-ipa.sh
```

## 5. Ký để cài máy thật

IPA sinh ra **chưa ký** (không có Apple ID của bạn nên không ký được).

- **Sideloadly** (Windows/Mac) — kéo IPA vào, nhập Apple ID, Start
- **AltStore / SideStore / ESign** — cũng được

Cài xong nhớ vào **Cài đặt → ClipDynamic**:
1. bật **Live Activities**
2. **Dán từ ứng dụng khác → Cho phép**

## 6. Yêu cầu

- iOS **17.0+** (Dynamic Island chỉ có trên iPhone 14 Pro trở lên; máy khác vẫn thấy banner ở màn hình khoá)

## 7. Cấu trúc

```
ClipDynamic/
  ClipDynamicApp.swift        entry point
  ContentView.swift           UI chính + sheet 1/4 màn hình
  ClipStorage.swift           lưu JSON + ảnh, tự xoá theo hạn
  PasteboardWatcher.swift     quét clipboard 0,4s/lần
  IslandManager.swift         tạo/cập nhật/kết thúc Live Activity
  ClipDynamicAttributes.swift ⚠️ SHARED — có trong cả 2 target
  Info.plist                  NSSupportsLiveActivities + URL scheme
ClipDynamicLiveActivity/
  ClipDynamicLiveActivity.swift  UI đảo động + màn hình khoá (@main WidgetBundle)
  Info.plist
```
