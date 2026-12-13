#!/bin/zsh
# 開発用: Eikana.app をビルドして dist/ に作成する(Apple Silicon + Intel、ad-hoc 署名)
# 配布用(Developer ID 署名 + 公証)は ./release.sh を使う
set -euo pipefail
cd "$(dirname "$0")"

xcodebuild build \
    -project Eikana.xcodeproj -scheme Eikana -configuration Release \
    -derivedDataPath .build/xcode \
    -destination 'generic/platform=macOS' \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- \
    -quiet

rm -rf dist/Eikana.app
mkdir -p dist
ditto .build/xcode/Build/Products/Release/Eikana.app dist/Eikana.app
echo "完成: dist/Eikana.app"
