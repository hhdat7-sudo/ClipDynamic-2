#!/bin/bash
# ============================================================
#  ClipDynamic — build ra file IPA CHƯA KÝ (unsigned)
#  Chạy trên macOS có Xcode (bắt buộc — iOS chỉ build được trên macOS)
#
#  Dùng:  bash make-ipa.sh
#  Kết quả: ClipDynamic-unsigned.ipa (ở cùng thư mục)
# ============================================================
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="ClipDynamic"
SCHEME="ClipDynamic"
PROJECT="ClipDynamic.xcodeproj"
BUILD_DIR="build"
OUT_IPA="${APP_NAME}-unsigned.ipa"

echo "==> 1/5 Kiểm tra môi trường"
if [ "$(uname -s)" != "Darwin" ]; then
  echo "LỖI: script này phải chạy trên macOS (cần Xcode)."
  echo "     Không có Mac thì dùng GitHub Actions — xem README.md"
  exit 1
fi
if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "LỖI: chưa có xcodebuild. Cài Xcode từ App Store rồi chạy lại."
  exit 1
fi
xcodebuild -version

echo "==> 2/5 Dọn build cũ"
rm -rf "$BUILD_DIR" "out" "$OUT_IPA"

echo "==> 3/5 Build Release (không ký)"
xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration Release \
  -sdk iphoneos \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP_PATH="$BUILD_DIR/Build/Products/Release-iphoneos/$APP_NAME.app"

echo "==> 4/5 Kiểm tra bundle"
if [ ! -d "$APP_PATH" ]; then
  echo "LỖI: không tìm thấy $APP_PATH"
  echo "     Build thất bại — đọc log phía trên, dòng có chữ 'error:'"
  exit 1
fi
[ -f "$APP_PATH/Info.plist" ]  || { echo "LỖI: thiếu Info.plist"; exit 1; }
[ -f "$APP_PATH/$APP_NAME" ]   || { echo "LỖI: thiếu binary chính"; exit 1; }
if [ ! -d "$APP_PATH/PlugIns/${APP_NAME}LiveActivity.appex" ]; then
  echo "CẢNH BÁO: không thấy appex trong PlugIns — Live Activity sẽ không chạy."
fi
if ! /usr/libexec/PlistBuddy -c "Print :NSSupportsLiveActivities" "$APP_PATH/Info.plist" >/dev/null 2>&1; then
  echo "CẢNH BÁO: Info.plist trong app không có NSSupportsLiveActivities."
fi

echo "==> 5/5 Đóng gói IPA"
mkdir -p out/Payload
cp -R "$APP_PATH" out/Payload/
( cd out && ditto -c -k --sequesterRsrc --keepParent Payload "../$OUT_IPA" )

if ! unzip -l "$OUT_IPA" | grep -q "Payload/$APP_NAME.app/$APP_NAME"; then
  echo "LỖI: file IPA tạo ra không hợp lệ."
  exit 1
fi

SIZE=$(du -h "$OUT_IPA" | cut -f1)
echo ""
echo "============================================================"
echo " XONG: $OUT_IPA  ($SIZE)"
echo " File này CHƯA KÝ — cài trực tiếp lên iPhone sẽ báo lỗi."
echo ""
echo " Ký bằng 1 trong các cách:"
echo "   • Sideloadly (Windows/Mac) — kéo IPA vào, nhập Apple ID"
echo "   • AltStore / SideStore"
echo "   • ESign / iMazing / TrollStore (tuỳ máy)"
echo "============================================================"
