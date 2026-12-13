#!/bin/zsh
# Developer ID署名+hardened runtime→公証→ステープル→zip まで
# 事前に ./build.sh で dist/Eikana.app を作っておく
#
# 環境変数:
#   SIGNING_IDENTITY  署名に使う Developer ID Application 証明書(省略時は下の既定値)
#   公証の認証情報は次のどちらか:
#     - NOTARY_API_KEY_PATH / NOTARY_API_KEY_ID / NOTARY_API_ISSUER_ID
#       (App Store Connect のチームAPIキー。.p8 のパス・キーID・発行者ID)… CI 向け
#     - NOTARY_PROFILE(notarytool store-credentials で登録したプロファイル名。既定: notary)… ローカル向け
set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="${SIGNING_IDENTITY:-Developer ID Application: Yuta Ooka (HY76D57XYN)}"
APP="dist/Eikana.app"
ZIP="dist/Eikana.zip"

if [[ -n "${NOTARY_API_KEY_PATH:-}" ]]; then
    NOTARY_AUTH=(--key "$NOTARY_API_KEY_PATH" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER_ID")
else
    NOTARY_AUTH=(--keychain-profile "${NOTARY_PROFILE:-notary}")
fi

echo "==> 署名: $APP ($IDENTITY)"
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "==> 公証: $ZIP"
xcrun notarytool submit "$ZIP" "${NOTARY_AUTH[@]}" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl -a -vv "$APP" 2>&1 | head -3 || true
echo "✅ 完成: $ZIP"
