#!/bin/zsh
# Sparkle 用の appcast.xml(最新版1件だけ)を作る。release.sh のあとに実行する。
#
#   Scripts/make-appcast.sh <タグ>      例: Scripts/make-appcast.sh v1.4.0
#
# 環境変数 SPARKLE_ED_PRIVATE_KEY(generate_keys -x で書き出した秘密鍵)があればそれで署名し、
# なければログインキーチェーンにある Sparkle の鍵で署名する。
# appcast.xml は Release に添付し、アプリは releases/latest/download/appcast.xml を見に行く。
set -euo pipefail
cd "$(dirname "$0")/.."

TAG=${1:?タグを指定してください(例: v1.4.0)}
REPO=subdiox/eikana
APP=dist/Eikana.app
ZIP=dist/Eikana.zip
OUT=dist/appcast.xml
SIGN_UPDATE=.build/xcode/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update

[[ -f "$ZIP" ]] || { echo "$ZIP がありません。先に ./release.sh を実行してください" >&2; exit 1; }
[[ -x "$SIGN_UPDATE" ]] || { echo "$SIGN_UPDATE がありません" >&2; exit 1; }

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
SHORT_VERSION=$(plist CFBundleShortVersionString)
BUILD=$(plist CFBundleVersion)
MIN_SYSTEM=$(plist LSMinimumSystemVersion)

# sign_update は 'sparkle:edSignature="..." length="..."' を出力する
if [[ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]]; then
    SIGNATURE=$(print -rn -- "$SPARKLE_ED_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$ZIP")
else
    SIGNATURE=$("$SIGN_UPDATE" "$ZIP")
fi
[[ "$SIGNATURE" == *'sparkle:edSignature="'*'length="'* ]] || { echo "署名に失敗しました" >&2; exit 1; }

cat > "$OUT" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Eikana</title>
    <item>
      <title>$SHORT_VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$SHORT_VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_SYSTEM</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/$REPO/releases/tag/$TAG</sparkle:fullReleaseNotesLink>
      <enclosure url="https://github.com/$REPO/releases/download/$TAG/Eikana.zip" type="application/octet-stream" $SIGNATURE/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$OUT"
echo "完成: $OUT ($SHORT_VERSION, build $BUILD)"
