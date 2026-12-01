## 0. Bản 1.12 — vuốt để xoá + Thùng rác + copy là nhảy lên đầu

**Ba việc bạn yêu cầu:**

1. **Vuốt sang trái trên một dòng trong bảng tạm** (giống kiểu iOS):
   - **Vuốt nhẹ** → dòng trượt sang trái, **lộ ra nút 🗑 đỏ** ("Xoá"). Bấm nút đó là xoá.
   - **Vuốt mạnh qua trái** (quá ~150pt) → **xoá luôn** dòng đó, có rung thông báo.
   - Dòng đang mở thì chạm vào dòng là **đóng lại**, không copy (đúng thói quen iOS).
   - Vuốt dọc vẫn cuộn danh sách bình thường (cử chỉ ngang mới tính là vuốt xoá).
2. **Thùng rác** — cuối thẻ bảng tạm có dòng **"Thùng rác (số)"**:
   - Mục bị xoá **không mất ngay**, nằm trong thùng rác, **file ảnh vẫn còn**.
   - Mỗi mục có **↺ khôi phục** (đưa lên đầu bảng tạm) và **🗑 xoá vĩnh viễn** (có hỏi lại).
   - Nút **"Xoá hết"** trong thùng rác cũng hỏi xác nhận trước khi xoá hẳn.
   - Nút **"Xoá hết"** ở bảng tạm giờ **hỏi xác nhận** và **chuyển vào thùng rác** (khôi phục được),
     không xoá thẳng như trước.
3. **Sửa lỗi copy mục cũ bị lặp / không nhảy lên đầu.** Trước đây chạm "def" ở vị trí số 3 thì nó
   đứng yên ở số 3. Giờ chạm sao chép mục nào là mục đó **nhảy lên đầu danh sách**, **vị trí cũ bị bỏ**
   — không còn hai dòng cùng nội dung. Cùng lúc: mốc thời gian cập nhật thành "vừa xong",
   đảo động sắp xếp lại theo, banner xanh "Sao chép thành công" vẫn hiện như cũ.
   (Nếu trong danh sách đã có sẵn bản trùng nội dung, bản trùng cũng bị gộp luôn.)

**File thay đổi trong bản này**

| File | Việc |
|---|---|
| `ClipStorage.swift` | Thêm `TrashEntry` + `trash.json`; `moveToTrash` / `restore` / `deletePermanently` / `emptyTrash`; `clearAll` chuyển vào thùng rác; thêm `promote()` — copy là đưa lên đầu + gộp bản trùng |
| `ContentView.swift` | Dòng `ClipRowView` vuốt-xoá; dòng "Thùng rác" cuối thẻ; màn hình `TrashView`; hộp thoại xác nhận "Xoá hết"; copy có animation nhảy lên đầu |
| `project.pbxproj` | Version 1.12 (build 12) |

**Không thêm file mới** → `project.pbxproj` không phải sửa reference, không có rủi ro thiếu Sources.

**Nói thật như cũ:** máy mình không có Xcode nên **không build ra .ipa** được, mình chỉ kiểm tra
tĩnh (cân bằng ngoặc, mọi type/hàm dùng chéo đều tồn tại, `project.pbxproj` vẫn trỏ đúng 12 file,
`Info.plist` đọc hợp lệ). Build bằng GitHub Actions: đẩy repo lên → **Actions** → *Build unsigned IPA*
→ **Run workflow**.

---

## 0a. Bản 1.11 — bỏ PiP, ảnh thu nhỏ xem to, chọn mọi ứng dụng

**Năm thay đổi bạn yêu cầu:**

1. **Bỏ hẳn PiP.** Xoá toàn bộ phần Picture-in-Picture (file `PiPKeepAlive.swift` → thay bằng
   `AudioKeepAlive.swift`). Giữ app sống ở nền bây giờ chỉ bằng **một phiên âm thanh im lặng**
   (file WAV toàn số 0, lặp vô hạn, âm lượng rất nhỏ, có `mixWithOthers` nên không tắt nhạc của bạn).
   Không còn khung nổi nào trên màn hình, không có nút PiP, không có cửa sổ 16×16.
   Watchdog 6 giây tự bật lại nếu iOS ngắt audio (cuộc gọi, rút tai nghe, reset media).
   *Nếu thấy hao pin thì gạt tắt "Giữ chạy nền bằng âm thanh" trong Cài đặt — đổi lại app có thể
   bị iOS tạm dừng khi ở nền, đúng như bạn nói "hao pin thì thôi".*
2. **Ô lối tắt chọn được mọi ứng dụng.** Bảng chọn mới: **124 ứng dụng** chia 7 nhóm
   (Việt Nam, Ngân hàng, Mạng xã hội, Tiện ích, Giải trí, Công việc, Đời sống), có **ô tìm kiếm**,
   tab **"Trên máy"** (chỉ hiện app đã cài — dò qua 50 scheme khai báo trong `LSApplicationQueriesSchemes`),
   vẫn giữ **tự nhập URL scheme** và **gán theo tên Phím tắt** cho app lạ.
   *Giới hạn thật của iOS:* app không được đọc danh sách app đã cài, và `canOpenURL` chỉ hỏi được
   tối đa 50 scheme đã khai báo. Vì vậy tab "Trên máy" dò được ~50 app phổ biến; app khác cứ chọn
   ở tab "Tất cả" (hoặc nhập scheme) — bấm vẫn mở bình thường, chỉ là không dò trước được.
3. **Ảnh trong bảng tạm hiện ảnh thu nhỏ thật** (42×42, bo góc, có dấu ⤢ ở góc) để nhìn là biết
   ảnh gì. Ảnh cũ bị mất file thì hiện ô `photo` thay vì dòng trống.
4. **Chạm vào ảnh thu nhỏ → mở to đúng tỉ lệ gốc**, nền đen, có **nút ✕ (đóng)** góc trên trái và
   **nút ⧉ (sao chép)** góc trên phải. **Chạm ra ngoài vùng ảnh là quay lại bảng tạm** — không cần
   bấm ✕ (khung ảnh được tính đúng vùng ảnh sau khi co tỉ lệ, nên phần viền đen vẫn nhận cú chạm).
   Nút copy trong khung to cũng hiện dòng "Sao chép thành công".
5. **Thông báo trạng thái bật/tắt app chuyển xuống ĐÁY màn hình** (banner trượt lên từ dưới).
   Mỗi lần chạm một dòng trong bảng tạm để sao chép: **cả dòng loé xanh ~0,9 giây** + **rung nhẹ**
   + banner trong app **"Sao chép thành công"** + nội dung vừa copy.
   *Ngoại lệ đúng như bạn dặn:* chạm vào **icon ảnh** thì chỉ mở ảnh to, **không** loé xanh, **không**
   báo "Sao chép thành công" — vì đó là xem ảnh, chưa phải sao chép.

**File thay đổi trong bản này**

| File | Việc |
|---|---|
| `AudioKeepAlive.swift` | **Mới** (thay `PiPKeepAlive.swift`) — chỉ âm thanh im lặng, bỏ hết PiP |
| `ImageViewer.swift` | **Mới** — khung xem ảnh to, nút ✕ / ⧉, chạm ngoài để đóng |
| `ContentView.swift` | Bỏ PiP; ảnh thu nhỏ 42×42; chạm dòng loé xanh + "Sao chép thành công" |
| `SettingsView.swift` | Bỏ mục PiP → "Chạy nền bằng âm thanh"; bảng chọn app mới (tìm kiếm + Trên máy) |
| `ShortcutLauncher.swift` | Danh mục 124 app có nhóm + `detectInstalled()` dò app đã cài |
| `ClipNotifier.swift` | Banner xuống đáy; tiêu đề "Sao chép thành công" màu xanh |
| `ClipDynamicApp.swift` | Overlay banner đổi sang `.bottom` |
| `Info.plist` | `LSApplicationQueriesSchemes` đồng bộ đúng 50 scheme; giữ `UIBackgroundModes=audio` |
| `project.pbxproj` | Thay file PiP → AudioKeepAlive, thêm ImageViewer, version 1.11 (build 11) |

**Nói thật như cũ:** máy mình không có Xcode nên **không tự build ra .ipa** được; mình chỉ kiểm tra
tĩnh (mọi reference trong `project.pbxproj` trỏ đúng file thật, không trùng khai báo, 12 file đều
vào Sources của app target, `Info.plist` đọc hợp lệ bằng `plistlib`). Build bằng GitHub Actions như
thường lệ: đẩy repo lên → tab **Actions** → *Build unsigned IPA* → **Run workflow**.

---

# ClipDynamic — bảng tạm + Dynamic Island (bản 1.12)

App nhẹ (không thư viện ngoài, không CoreData), lưu mọi thứ bạn copy và hiện trên đảo động.

---

## 0. Bản 1.10 — thiết kế lại màn hình theo ý bạn

**Ba thay đổi bạn yêu cầu:**

1. **Hàng ô vuông `[+]` ở trên → lối tắt mở ứng dụng tuỳ thích.**
   - Chạm ô có dấu `＋` → mở bảng chọn: 33 ứng dụng có sẵn (Zalo, Messenger, TikTok, Telegram,
     Shopee, Grab, Ảnh, Ghi chú, Tệp, Phím tắt…) hoặc tự nhập **URL scheme** của app bất kỳ.
   - Muốn mở app nào không có scheme? Tạo một **Phím tắt** có hành động "Mở ứng dụng" rồi gán tên
     phím tắt đó — cách này chắc ăn cho mọi app.
   - Đã gán rồi: chạm là mở thẳng app đó. **Nhấn giữ** ô để đổi hoặc bỏ gán.
   - Đổi 4 ô / 8 ô trong Cài đặt.
2. **Bên dưới là lịch sử bảng tạm** — gọn hơn, mỗi dòng có ảnh thu nhỏ (34×34), nội dung xem trước
   và giờ lưu. Chạm dòng hoặc nút `⧉` để copy lại. Đảo động vẫn giữ 3 mục mới nhất.
3. **Nút cài đặt ở góc trên TRÁI** — mọi tuỳ chọn dồn vào trong:
   - Công tắc tổng (bật/tắt toàn bộ ClipDynamic).
   - Khối **Trạng thái**: đảo động / PiP / thông báo / quyền dán — mỗi cái một chấm màu,
     kèm câu giải thích đang ổn hay đang bị chặn.
   - **Quyền**: mở Cài đặt hệ thống, xin quyền thông báo, lưu nội dung đang chờ.
   - **Chạy nền**: công tắc PiP.
   - **Bộ nhớ tạm**: số mục, tự xoá 24 giờ / 7 ngày / không xoá, nút "Dán nội dung vừa copy",
     xoá toàn bộ.
   - **Ô lối tắt**: 4 ô / 8 ô, số ô đã gán, bỏ gán tất cả.
   - **Về ClipDynamic**: phiên bản, máy có hỗ trợ đảo động không.

Góc trên phải giữ nút `⚡` làm công tắc nhanh (bật/tắt không cần vào Cài đặt).

**Thêm file:** `ShortcutLauncher.swift` (model + danh sách app + lưu trữ), `SettingsView.swift`
(Cài đặt + màn hình gán ô). `Info.plist` thêm `LSApplicationQueriesSchemes` để iOS cho phép hỏi
"app này có cài không" — thiếu phần này thì nút lối tắt im lặng không mở.

---

## 0. Bản 1.9 — nút sao chép trên đảo chạy thật + công tắc bật/tắt toàn bộ

**Triệu chứng bạn gặp:** bấm nút sao chép trên Đảo động thì **không có gì được copy**.

**Nguyên nhân thật:** nút đó dùng `Button(intent:)` + `LiveActivityIntent`. Intent này
có thể bị iOS chạy trong **process của widget extension** — ở đó:
- không thấy `clips.json` của app (extension có thư mục riêng) → `entry(id:)` trả `nil`;
- extension **không ghi được** vào `UIPasteboard`.

Hàm cũ gặp `nil` thì `return false` luôn, không báo gì → đúng kiểu "im ru, không copy gì cả".

**Bản 1.9 sửa:**

- **Nút sao chép đổi sang `Link`** mở app bằng `clipdynamic://copy?id=<id>&p=<preview>`.
  Việc copy chạy trong **process của app** nên chắc chắn ghi được vào bộ nhớ tạm.
  Bấm là app mở, copy ngay, hiện banner "Đã sao chép" và dấu ✓ trên đảo.
  Xong bạn chuyển lại app trước để dán (nút chuyển app của iOS).
- **Có đường dự phòng khi dữ liệu cũ**: id trên đảo có thể cũ hơn `clips.json`, nên app tìm
  thêm theo phần xem trước (`p=`). Không tìm thấy thì báo rõ "Mục này không còn trong bảng tạm"
  thay vì im lặng.
- **Công tắc tổng "ClipDynamic đang bật"** ở đầu màn hình chính:
  - **Tắt** → dừng quét bộ nhớ tạm, tắt PiP + âm thanh nền, **kết thúc Đảo động**, dọn thông báo.
  - **Bật** → mọi thứ chạy lại như cũ (quét, PiP, đảo động, thông báo).
  - Trạng thái được nhớ qua các lần mở app; các mục còn lại bị làm mờ khi đang tắt.
  - Vẫn xem và copy lại các mục cũ trong danh sách khi app đang tắt.
- **Copy trong app giờ báo đúng**: mục ảnh bị mất file → báo "Không đọc được mục này"
  thay vì lặng lẽ không làm gì.

---

## 0a. Bản 1.8 — copy là báo ngay, và không im lặng bỏ qua nữa

**Triệu chứng bạn gặp:** copy xong không thấy thông báo nào, và nội dung không được lưu khi app ở nền.

**Nguyên nhân thật (không phải PiP hỏng trước tiên):**

1. Ở nền, iOS **không cho app đọc nội dung bộ nhớ tạm** (`UIPasteboard.string` trả về `nil`)
   cho tới khi bạn cấp quyền *Cài đặt › ClipDynamic › Dán từ ứng dụng khác › Cho phép*.
   Bản 1.7 gặp trường hợp này thì **thử 3 nhịp rồi tự đóng dấu `changeCount`** → coi như đã xử lý
   → nội dung bị nuốt, và **không bắn một thông báo nào**. Đó chính là "im ru".
2. Lớp giữ nền chỉ có PiP. PiP không mở được (máy tắt "Hình trong hình", hoặc iOS từ chối
   `startPictureInPicture()` lúc vừa vào nền) → app bị treo → vòng quét dừng → càng không có gì xảy ra.

**Bản 1.8 sửa:**

- **Báo ngay khi phát hiện vừa copy.** Chỉ cần `changeCount` đổi là có thông báo
  "Có nội dung mới trong bảng tạm — chạm để lưu", kể cả khi iOS đang chặn đọc nội dung.
  Chạm vào thông báo là app mở và lưu ngay.
- **Không bao giờ tự đóng dấu khi đọc hụt.** Nội dung được giữ lại để lần sau đọc tiếp;
  quay lại app là tự lưu (chỉ hỏi "Cho phép dán" đúng một lần).
- **Giữ nền 2 lớp.** Thêm phiên âm thanh nền (WAV im lặng lặp) chạy song song PiP —
  PiP có lỗi thì app **vẫn chạy**, vẫn quét và vẫn báo. Có watchdog 5 giây tự bật lại
  audio/PiP nếu bị hệ thống ngắt.
- **Màn hình chính hiện rõ quyền**: thông báo đã bật chưa, quyền dán có bị chặn không,
  kèm nút mở thẳng Cài đặt và nút "Lưu nội dung đang chờ".
- **Sửa mốc thời gian khung hình PiP** (bản cũ lệch 600 lần khiến khung dễ trắng/đen)
  và chỉ cho PTS tăng dần.

**Cách dùng đúng (30 giây, làm 1 lần):**

1. Mở ClipDynamic → bấm **Mở Cài đặt để bật thông báo** → bật *Cho phép thông báo*.
2. Trong Cài đặt › ClipDynamic → **Dán từ ứng dụng khác** → chọn **Cho phép**.
3. Giữ công tắc "Giữ chạy nền bằng PiP" bật, rồi thoát ra app khác copy thử.
   Có thông báo ngay, và nội dung nằm trong danh sách.

Nếu bước 2 để "Hỏi": lần copy đầu tiên iOS sẽ hỏi "Cho phép dán?" — chọn **Cho phép**.
Từ lần sau app tự lưu, không hỏi lại.

---

## 0b. Bản 1.7 — sửa lỗi biên dịch `requiresFlushToResumeDecoding`

`requiresFlushToResumeDecoding` là thuộc tính **chỉ đọc** trên iOS 18 SDK; bản 1.6 gán giá trị cho nó
nên build fail (exit 65). Bản 1.7 bỏ dòng gán đó. Workflow cũng in sẵn các dòng `error:` ở đầu log.

---

## 0c. Bản 1.6 — sửa lỗi biên dịch + 2 lỗi hành vi

**1. Sửa lỗi build (exit code 65)**
- Lớp `PiPKeepAlive` bản 1.5 dùng `nonisolated override init()` trên một lớp kế thừa `NSObject` lại vừa `@MainActor` — Swift 6 compiler báo lỗi *actor isolation* ở phần này.
  Bản 1.6 bỏ hẳn `NSObject` (không cần thiết), `init` để riêng tư bình thường → hết lỗi.
- Bỏ luôn `extension ... : @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate` và các hàm `nonisolated`.
  Delegate của AVKit giờ nằm ở một lớp **proxy** riêng (không `@MainActor`), proxy nhảy về main bằng `Task { @MainActor in ... }`.
- Phần vẽ thẻ, tạo video đen, tạo WAV được đưa ra **hàm tự do** ở cuối file → không còn chỗ nào vướng isolation.

**2. Dấu ✓ trên Đảo động không còn bị xoá ngay sau khi bấm sao chép**
- Nguyên nhân: sau khi copy, `ClipCoordinator` gọi `IslandManager.sync()` → dựng lại state **không có** `lastCopiedID` → dấu ✓ vừa hiện bị ghi đè mất.
- Sửa: không sync lại khi chỉ copy (dữ liệu không đổi), và `sync()` giữ nguyên `lastCopiedID` nếu danh sách dòng chưa thay đổi.

**3. Kéo thanh thông báo / vuốt màn hình không còn tự bật khung PiP**
- Nguyên nhân: `canStartPictureInPictureAutomaticallyFromInline = true` khiến iOS tự mở PiP mỗi khi có tương tác ngoài khung.
- Sửa: đặt `false` ở cả 2 engine — PiP chỉ bật khi app thực sự vào nền.

---

## 0d. Bản 1.5 — PiP hiện nội dung, chạy song song Đảo động, có thông báo

**1. Khung PiP không còn đen thui — nó hiện luôn nội dung vừa copy**
- Cửa sổ PiP giờ vẽ nội dung thật (khung 512×512): tên app, 3 mục mới nhất trong bảng tạm, dòng "Copied…".
- Copy được mục mới → khung PiP nhảy sang thẻ **"Đã lưu ✓"** (dấu ✓ xanh to) trong ~4 giây, rồi tự về lại danh sách.
- Bấm nút sao chép trên Đảo động → khung PiP hiện **"Đã sao chép"** + nội dung đó.
- Kỹ thuật: `AVSampleBufferDisplayLayer` + `AVSampleBufferRenderSynchronizer`, mỗi giây đẩy lại 1 khung (cờ `DisplayImmediately`) nên khung không bị trắng/đen.
- Nếu máy/iOS không nhận kiểu PiP vẽ nội dung, app **tự lui về** kiểu video đen cũ (vẫn giữ nền được) — không mất chức năng chạy nền.

**2. Khung nhỏ, đúng hình dạng icon**
- Nội dung là hình **vuông 1:1** nên cửa sổ PiP nhỏ nhất mà iOS cho phép (iOS chỉ co giãn khung theo tỉ lệ video, không cho đặt kích thước tuỳ ý).
- Muốn nhỏ hơn nữa: **chụm 2 ngón trên khung PiP** — iOS nhớ kích thước cho lần sau.

**3. Đảo động và PiP chạy song song**
- Bản 4 tắt PiP mỗi khi app quay lại, và hay đụng nhau. Bản này có `ClipCoordinator` làm chỗ duy nhất điều phối:
  clipboard mới → lưu → cập nhật Đảo động **và** cập nhật PiP **và** báo thông báo, không cái nào tắt cái kia.
- Sửa luôn lỗi bản 4: ở nền iOS không cho tạo Live Activity mới, giờ app **không thử tạo** khi đang ở nền (tránh báo lỗi giả), quay lại app là đảo tự dựng lại.
- Lưu ý thật: khi cửa sổ PiP đang bật, iOS dùng phần Đảo động để hiện chỉ báo phát PiP, nên **nội dung Live Activity tạm bị che**; đóng PiP là đảo hiện lại. Đó là giới hạn của iOS, app không đổi được.

**4. Thông báo khi lưu được nội dung**
- App đang mở → **banner trượt từ trên xuống** (icon ✓ xanh, "Đã lưu vào ClipDynamic" + nội dung). Không cần quyền gì.
- App ở nền → **notification hệ thống** (hỏi quyền 1 lần ở lần chạy đầu). Bấm vào là mở app.
- Nút sao chép trên Đảo động cũng bắn thông báo "Đã sao chép" + thẻ trong PiP.

**File mới:** `ClipNotifier.swift` (banner + notification + `ClipCoordinator`). `PiPKeepAlive.swift` được viết lại để vẽ nội dung; phần video đen giữ làm dự phòng.

---

## 0e. Bản 1.3 — chạy nền bằng PiP

**Vấn đề:** trước đây app bị iOS treo vài giây sau khi bạn vuốt ra (về Home hoặc sang app khác). App treo → vòng quét clipboard dừng → copy ở app khác không được lưu.

**Cách sửa:** thêm module **PiPKeepAlive** — giữ app sống ở nền bằng 2 lớp:

1. **Video đen 16×16 tự sinh** (AVAssetWriter, lưu cache, không cần file trong bundle) phát lặp trong `AVPlayerLayer`. Khi app vào nền, iOS tự mở **cửa sổ PiP nhỏ** → app được phép chạy tiếp.
2. **File WAV im lặng** phát lặp với audio session `.playback` + `.mixWithOthers` (không cắt nhạc bạn đang nghe) → iOS coi app là "đang phát audio nền" nên không treo.

Kèm theo:
- `UIBackgroundModes = audio` trong Info.plist.
- Xin thêm ~30 giây `beginBackgroundTask` lúc vào nền để kịp bật PiP.
- Vòng quét clipboard **không còn bị dừng** khi app ra nền (`scenePhase == .background` không `stop()` nữa).
- Đọc clipboard thất bại ở nền → **không đóng dấu `changeCount`**, để lúc quay lại app còn đọc đúng nội dung đó (không mất).
- Công tắc **"Giữ chạy nền bằng PiP"** trong app để bật/tắt.

⚠️ Cửa sổ PiP nhỏ đó **đừng tắt** — tắt là iOS treo app lại như cũ. Muốn dừng hẳn thì gạt công tắc trong app.

---

## 0f. Bản 1.2 có gì mới

**1. Nút "sao chép" ngay trên đảo động** — mỗi dòng trong đảo (màn hình khoá và bản mở rộng) có nút 📄 riêng. Bấm là nội dung đó vào thẳng clipboard, **không mở app**, bấm xong nút đổi thành dấu ✓ xanh.

Cơ chế: nút dùng `Button(intent:)` + `CopyClipIntent` khai báo `LiveActivityIntent` — iOS chạy hành động này trong **process của app** (extension widget không được ghi vào clipboard), nên copy được mà không cần bật app lên.

**2. Sửa lỗi "ấn sao chép mà không lưu được"** — đây là lỗi thật trong bản trước:

| Lỗi bản cũ | Sửa ở bản này |
|---|---|
| `start()` gọi `syncChangeCount()` ngay khi app quay lại foreground → mốc `changeCount` bị ghi đè bằng giá trị hiện tại, nội dung vừa copy ở app khác **bị nuốt mất**, `pollNow()` sau đó thấy "không đổi" nên không lưu | Không bao giờ ghi đè mốc khi `start()`. Mốc lưu vào `UserDefaults` → tắt app mở lại vẫn biết cái nào mới |
| Đọc clipboard thất bại (iOS chưa cho dán) vẫn đóng dấu mốc → mất luôn nội dung đó | Thêm kết quả `.unreadable`: thử lại 3 nhịp, chỉ bỏ qua khi quá 3 lần |
| Copy lại nội dung cũ tạo mục trùng | Trùng `sha` → đưa mục đó lên đầu, không tạo rác |

**3. Mục "Dán từ ứng dụng khác"** trong app: nút dán ngay + đèn báo đang theo dõi + hướng dẫn bật `Cài đặt → ClipDynamic → Dán từ ứng dụng khác → Cho phép` để iOS không hỏi lại.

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
Nhấn giữ đảo  →  mở rộng: 3 mục mới nhất, mỗi mục có nút sao chép riêng
Bấm nút 📄    →  app mở + copy ngay mục đó, nút đổi thành ✓ (rồi chuyển lại app trước để dán)
Bấm "Mở bảng tạm"  →  app mở sheet ~1/4 màn hình, chạm 1 dòng là copy lại
```

- **Tự xoá**: 24 giờ / 7 ngày / Không xoá (mặc định 24h) — chọn trong app, xoá cả file ảnh đi kèm.
- **Không giới hạn** số mục khi chọn "Không xoá".
- **Ảnh** được thu nhỏ còn tối đa 1600px, JPEG 72% để không phình bộ nhớ.
- Copy trùng nội dung liền trước → bỏ qua (không tạo rác).

## 3. Một giới hạn của iOS bạn cần biết (không phải lỗi app)

iOS không cho app chạy nền "chay". Muốn chạy nền phải đang phát video/audio — đó là lý do bản 1.3 dùng PiP.

- Bật **"Giữ chạy nền bằng PiP"** (mặc định bật) → vuốt ra vẫn quét, đảo cập nhật theo.
- Cửa sổ PiP mà bạn tắt đi, hoặc iOS tự thu hồi → app bị treo như cũ, mở app lên là chạy lại.
- Nếu iOS chưa cấp quyền dán (Cài đặt → ClipDynamic → Dán từ ứng dụng khác → Cho phép) thì ở nền app không đọc được nội dung — nó giữ mốc lại và lưu ngay khi bạn quay về app, không mất nội dung.

Muốn bấm 1 phát là mở app để quét ngay:

**Cài đặt → Trợ năng → Chạm → Chạm mặt sau → Chạm 2 lần → ClipDynamic**
(hoặc gán vào nút Tác vụ nếu máy có). Chạm mặt sau máy là app mở + quét + đảo hiện, mất chưa tới 1 giây.

**Nút sao chép trên đảo** (bản 1.9) luôn copy được: bấm là app mở ra và copy trong chính app. Bạn chỉ cần chuyển lại app trước để dán.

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
  PiPKeepAlive.swift          cửa sổ PiP: vẽ nội dung + giữ app chạy nền
  ClipNotifier.swift          banner + notification + ClipCoordinator
  ClipDynamicAttributes.swift ⚠️ SHARED — có trong cả 2 target
  Info.plist                  NSSupportsLiveActivities + URL scheme
ClipDynamicLiveActivity/
  ClipDynamicLiveActivity.swift  UI đảo động + màn hình khoá (@main WidgetBundle)
  Info.plist
```
