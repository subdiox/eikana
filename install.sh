#!/bin/zsh
# ソースからビルドして /Applications にインストールし、起動する
set -euo pipefail
cd "$(dirname "$0")"

./build.sh

pkill -x EiKana 2>/dev/null || true
rm -rf "/Applications/英かな.app"
ditto "dist/英かな.app" "/Applications/英かな.app"

# ビルドし直すと署名が変わって古い許可が効かなくなるため、
# アクセシビリティの許可をリセットして再登録できるようにする
tccutil reset Accessibility local.manabu.eikana >/dev/null 2>&1 || true

open "/Applications/英かな.app"
echo ""
echo "インストール完了: /Applications/英かな.app"
echo "アクセシビリティの許可を求められたら、システム設定で「英かな」をオンにしてください。"
