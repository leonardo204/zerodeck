#!/bin/zsh
# zerodeck Agent를 Release로 빌드해 /Applications에 설치합니다.
# 설치 위치를 고정해야 손쉬운 사용 권한과 로그인 항목이 유지됩니다(설계서 10절 서명).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="zerodeck Agent.app"
DEST="/Applications/$APP_NAME"
BUILD="$ROOT/build/release"

command -v xcodegen >/dev/null || PATH="/opt/homebrew/bin:$PATH"
cd "$ROOT"
xcodegen generate
xcodebuild -project ZeroDeck.xcodeproj -scheme ZeroDeckAgent -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$BUILD" build | tail -1

SRC="$BUILD/Build/Products/Release/$APP_NAME"
if pgrep -f "$APP_NAME/Contents/MacOS" >/dev/null; then
  echo "실행 중인 zerodeck Agent를 종료합니다."
  pkill -f "$APP_NAME/Contents/MacOS" || true
  sleep 1
fi
rm -rf "$DEST"
cp -R "$SRC" "$DEST"
echo "설치했습니다: $DEST"
open "$DEST"
