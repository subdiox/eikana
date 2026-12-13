#!/bin/zsh
# Eikana.app をビルドして dist/ に作成する(Apple Silicon + Intel のユニバーサルバイナリ)
# ここでは開発用の ad-hoc 署名まで。配布用は ./notarize-and-release.sh を使う
set -euo pipefail
cd "$(dirname "$0")"

# --arch を2つ渡すとユニバーサルバイナリを直接作る。出力先はツールチェーンで変わるため SwiftPM に問い合わせる
BUILD_ARGS=(-c release --arch arm64 --arch x86_64)
swift build "${BUILD_ARGS[@]}"
BIN_DIR="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)"

APP="dist/Eikana.app"
rm -rf "$APP" "dist/英かな.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN_DIR/EiKana" "$APP/Contents/MacOS/EiKana"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "Resources/AppIcon.icns" ]]; then
    cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

codesign --force --sign - "$APP"
echo "完成: $APP"
