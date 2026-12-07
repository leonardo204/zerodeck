#!/bin/zsh
# zerodeck Agent 배포 파일을 만듭니다: Developer ID 서명, 애플 공증, 공증 확인 정보 첨부(staple), zip.
# 결과: dist/zerodeck-agent-<버전>.zip 과 sha256 값(Homebrew cask에 넣는 값)
#
# 필요한 환경 변수(App Store Connect API 키로 공증 제출)
#   ZD_NOTARY_KEY_ID      키 ID
#   ZD_NOTARY_ISSUER      발급자 ID(Issuer ID)
#   ZD_NOTARY_KEY_PATH    .p8 파일 경로(기본: ~/.appstoreconnect/private_keys/AuthKey_<키 ID>.p8)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="zerodeck Agent.app"
BUILD="$ROOT/build/release"
DIST="$ROOT/dist"
: "${ZD_NOTARY_KEY_ID:?ZD_NOTARY_KEY_ID가 필요합니다}"
: "${ZD_NOTARY_ISSUER:?ZD_NOTARY_ISSUER가 필요합니다}"
KEY_PATH="${ZD_NOTARY_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${ZD_NOTARY_KEY_ID}.p8}"
TEAM="$(grep -E '^DEVELOPMENT_TEAM' "$ROOT/Config/Signing.xcconfig" | awk -F= '{gsub(/ /,"",$2); print $2}')"

command -v xcodegen >/dev/null || PATH="/opt/homebrew/bin:$PATH"
cd "$ROOT"
xcodegen generate --quiet

echo "1/5 Release 빌드(Developer ID 서명)"
xcodebuild -project ZeroDeck.xcodeproj -scheme ZeroDeckAgent -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$BUILD" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$TEAM" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  clean build | tail -1

APP="$BUILD/Build/Products/Release/$APP_NAME"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="$DIST/zerodeck-agent-$VERSION.zip"
mkdir -p "$DIST"

echo "2/5 서명 확인"
codesign --verify --deep --strict --verbose=1 "$APP"
codesign -dv "$APP" 2>&1 | grep -E "Authority=Developer ID|TeamIdentifier|flags"

echo "3/5 공증 제출(완료까지 대기)"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --key "$KEY_PATH" --key-id "$ZD_NOTARY_KEY_ID" --issuer "$ZD_NOTARY_ISSUER" --wait

echo "4/5 공증 확인 정보 첨부와 Gatekeeper 확인"
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"

echo "5/5 배포용 zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "버전: $VERSION"
echo "파일: $ZIP"
echo "sha256: $(shasum -a 256 "$ZIP" | awk '{print $1}')"
