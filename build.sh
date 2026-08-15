#!/bin/zsh
# Eikana.app をビルドして dist/ に作成する(Apple Silicon + Intel のユニバーサルバイナリ)
# ここでは開発用の ad-hoc 署名まで。配布用は ./notarize-and-release.sh を使う
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --triple arm64-apple-macosx
swift build -c release --triple x86_64-apple-macosx

APP="dist/Eikana.app"
rm -rf "$APP" "dist/英かな.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

lipo -create \
    ".build/arm64-apple-macosx/release/EiKana" \
    ".build/x86_64-apple-macosx/release/EiKana" \
    -output "$APP/Contents/MacOS/EiKana"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "Resources/AppIcon.icns" ]]; then
    cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$APP"
echo "完成: $APP"
