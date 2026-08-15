#!/bin/zsh
# ソースからビルドして /Applications にインストールし、起動するまで
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

pkill -x EiKana 2>/dev/null || true
rm -rf "/Applications/Eikana.app" "/Applications/英かな.app"
ditto "dist/Eikana.app" "/Applications/Eikana.app"

# ad-hoc署名は再ビルドで変わるため、古いアクセシビリティ許可をリセットする
tccutil reset Accessibility local.manabu.eikana >/dev/null 2>&1 || true

open "/Applications/Eikana.app"

echo "インストール完了: /Applications/Eikana.app"
echo "アクセシビリティの許可を求められたら、システム設定で「Eikana」をオンにしてください。"
