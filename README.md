# Eikana

左右の⌘キーの「単押し」で **英数/かな** を切り替える macOS 用メニューバーアプリです。
US配列キーボードでも、JISキーボードの英数/かなキーと同じ感覚で入力ソースを切り替えられます。

[⌘英かな](https://ei-kana.appspot.com/)([iMasanari氏](https://github.com/iMasanari/cmd-eikana)作)が
新しい macOS で動かなくなったため、同じ使い勝手を Apple Silicon ネイティブ + 現行 API で
ゼロから作り直したものです。

## 機能

- **左⌘ 単押し → 英数** / **右⌘ 単押し → かな**
- ⌘C などのショートカット、⌘クリック、⌘スクロールには影響しません
  (⌘を押してから離すまでに他の入力があると発動しない仕組み)
- メニューバーの「⌘あ」アイコンから: 有効/無効の切り替え、ログイン時に自動起動、終了
- クラッシュガード: 変換の動作中に Mac が異常終了した場合、次回は変換オフの状態で安全に起動
- 自動アップデート: 新しいバージョンを自動で確認・ダウンロードし、次回の起動時に適用([Sparkle](https://sparkle-project.org))。
  メニューの「アップデートを確認…」からすぐに確認することもできます
- メニューバーのアイコンを消してしまっても、アプリケーションフォルダから Eikana を開き直すとアイコンが戻り、
  その場で終了もできます

## 動作環境

- macOS 13 (Ventura) 以降
- Apple Silicon / Intel 両対応(ユニバーサルバイナリ)

## インストール

### 方法1: ダウンロードして使う(簡単)

1. [Releases](../../releases) から `Eikana.zip` をダウンロードして解凍
2. `Eikana.app` を「アプリケーション」フォルダに移動して開く
   (Developer ID 署名 + Apple 公証済みなので、そのままダブルクリックで起動できます)
3. アクセシビリティの許可を求められるので、
   **システム設定 > プライバシーとセキュリティ > アクセシビリティ** で「Eikana」をオン
4. メニューバーの「⌘あ」→「**ログイン時に起動**」をオンにすると、次回から自動で起動します

### 方法2: ソースからビルド

Xcode が必要です(`xcodebuild` でビルドします)。

```sh
git clone https://github.com/subdiox/eikana.git
cd eikana
./install.sh
```

ビルド → `/Applications` へのインストール → 起動まで自動で行います。
あとは方法1の手順3〜4と同じです。

## アンインストール

1. メニューバーの「⌘あ」→「Eikana を終了」
2. `/Applications/Eikana.app` をゴミ箱へ
3. システム設定のアクセシビリティ一覧から「Eikana」を削除

## 仕組み

CGEventTap(セッションレベル)で修飾キーの変化を監視し、⌘が「単独で押して離された」ときだけ
英数(キーコード102)/かな(キーコード104)のキーイベントを送出します。

送出はタップのコールバックを抜けてから非同期で行います。コールバック内から同期的に送出すると、
macOS 26 では入力システム全体がデッドロックしてMacが操作不能になるためです。

## 開発メモ

- ソース変更後は `./install.sh` で再ビルド+再インストール。
  ad-hoc署名のため再ビルドすると署名が変わり、アクセシビリティの許可の再登録が必要になります
  (スクリプトが古い許可を自動でリセットします)
- 単押し判定のテスト: `swift test`(判定ロジックは `Sources/EiKanaCore` に分離してあり、CGEvent なしでテストできます)
- アイコンの再生成: `swift Scripts/make_icon.swift Resources/AppIcon.icns`
- Xcode プロジェクトは `project.yml` から [XcodeGen](https://github.com/yonaskolb/XcodeGen) で生成しています。
  設定やファイル構成を変えたら `xcodegen generate` で `Eikana.xcodeproj` を再生成してコミットしてください
- 配布: GitHub で `vX.Y.Z` タグの Release を publish すると、CI(`.github/workflows/release.yml`)が
  タグのバージョンで archive → Developer ID 署名 → 公証まで行い、`Eikana.zip` を Release に添付します。
  署名は Secrets に登録した Developer ID 証明書(.p12)、公証は App Store Connect の API キーで行います。
  Actions タブから Release ワークフローを手動実行すると、Release を作らずに署名・公証だけ試せます
  あわせて Sparkle 用の `appcast.xml` も添付し、アプリは最新 Release の `appcast.xml` を見て自動アップデートします
- 手元で配布物を作る場合: `./release.sh`
  (キーチェーンの Developer ID 証明書で署名し、`xcrun notarytool store-credentials notary` で登録した認証情報で公証)

## ライセンス

[MIT](LICENSE)
