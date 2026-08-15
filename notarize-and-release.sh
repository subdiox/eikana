#!/bin/zsh
# Developer ID署名+hardened runtime→公証→ステープル→zip まで
# 事前に ./build.sh で dist/Eikana.app を作っておく
set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="Developer ID Application: Manabu Bannai (4WRDD55WT2)"
PROFILE="${NOTARY_PROFILE:-notary}"
APP="dist/Eikana.app"
ZIP="dist/Eikana.zip"

echo "==> 署名: $APP"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "==> 公証: $ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl -a -vv "$APP" 2>&1 | head -3 || true
echo "✅ 完成: $ZIP"
