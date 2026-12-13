#!/bin/zsh
# 配布用: archive → Developer ID 署名で export → 公証 → ステープル → dist/Eikana.zip
#
# 環境変数(すべて任意):
#   MARKETING_VERSION / CURRENT_PROJECT_VERSION   バージョン(省略時は project.yml の値)
#   ASC_API_KEY_PATH / ASC_API_KEY_ID / ASC_API_ISSUER_ID
#       App Store Connect のチームAPIキー(アクセス: Admin)。指定すると、Developer ID 証明書は
#       Apple のクラウド管理証明書を使い(.p12 不要)、公証もこのキーで行う … CI 向け
#       省略時は、キーチェーンにある Developer ID 証明書で署名し、
#       NOTARY_PROFILE(既定: notary)の notarytool プロファイルで公証する … ローカル向け
set -euo pipefail
cd "$(dirname "$0")"

BUILD=.build/release
ARCHIVE="$BUILD/Eikana.xcarchive"
EXPORT="$BUILD/export"
APP="dist/Eikana.app"
ZIP="dist/Eikana.zip"

VERSION_ARGS=()
[[ -n "${MARKETING_VERSION:-}" ]] && VERSION_ARGS+=(MARKETING_VERSION="$MARKETING_VERSION")
[[ -n "${CURRENT_PROJECT_VERSION:-}" ]] && VERSION_ARGS+=(CURRENT_PROJECT_VERSION="$CURRENT_PROJECT_VERSION")

if [[ -n "${ASC_API_KEY_PATH:-}" ]]; then
    XCODE_AUTH=(-allowProvisioningUpdates
        -authenticationKeyPath "$ASC_API_KEY_PATH"
        -authenticationKeyID "$ASC_API_KEY_ID"
        -authenticationKeyIssuerID "$ASC_API_ISSUER_ID")
    NOTARY_AUTH=(--key "$ASC_API_KEY_PATH" --key-id "$ASC_API_KEY_ID" --issuer "$ASC_API_ISSUER_ID")
else
    XCODE_AUTH=()
    NOTARY_AUTH=(--keychain-profile "${NOTARY_PROFILE:-notary}")
fi

rm -rf "$BUILD" "$APP" "$ZIP"
mkdir -p "$BUILD" dist

# archive は ad-hoc 署名でよい(export で Developer ID 署名し直す)。
# ad-hoc だと Xcode が hardened runtime を外すので、公証に必要な runtime フラグを明示的に付ける
echo "==> archive"
xcodebuild archive \
    -project Eikana.xcodeproj -scheme Eikana -configuration Release \
    -archivePath "$ARCHIVE" -derivedDataPath .build/xcode \
    -destination 'generic/platform=macOS' \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- OTHER_CODE_SIGN_FLAGS=--options=runtime \
    "${VERSION_ARGS[@]}" -quiet

echo "==> export (Developer ID)"
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" -exportOptionsPlist Resources/ExportOptions.plist -exportPath "$EXPORT" \
    "${XCODE_AUTH[@]}" -quiet
ditto "$EXPORT/Eikana.app" "$APP"
codesign --verify --strict --verbose=2 "$APP"
SIGNATURE_INFO=$(codesign -dv "$APP" 2>&1)
[[ "$SIGNATURE_INFO" == *"flags="*"runtime"* ]] || { echo "hardened runtime が付いていません" >&2; exit 1; }

echo "==> 公証"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" "${NOTARY_AUTH[@]}" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
spctl -a -vv "$APP" 2>&1 | head -3 || true
echo "✅ 完成: $ZIP"
