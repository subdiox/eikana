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
3. 入力監視の許可を求められるので、
   **システム設定 > プライバシーとセキュリティ > 入力監視** で「Eikana」をオン
   （macOSから再起動を求められた場合は、Eikanaを開き直してください）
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
3. システム設定の入力監視一覧から「Eikana」を削除

## 仕組み

入力監視の許可を使い、セッションレベルの `CGEventTap`（`.listenOnly`）で⌘の単押しを判定します。
左右どちらの⌘でも、キー入力を受け取るアプリの Text Services Manager（TSM）に切り替えを依頼します。
バックグラウンドから入力ソースを変更すると、メニューバーの表示だけが切り替わることがあるためです。
TSM の非公開 API が利用できない場合や要求が失敗した場合は、公開 API の `TISSelectInputSource` を使います。
この場合、IME によっては表示と実際の入力が一致しないことがあります。
キーイベントの送信や書き換えは行いません。旧版に付与したアクセシビリティ権限は解除できます。

- 左⌘は直近のASCII入力に対応した入力ソースを選びます。
- 右⌘は有効なひらがなモードのうち、macOSが日本語用に選んだIMEを優先します。
  日本語入力を使うには、あらかじめシステム設定の「キーボード」で日本語の入力ソースを追加してください。

物理的な英数・かなキーの二度押しによる再変換など、キー入力自体に依存する機能は再現しません。

## 開発メモ

- ソース変更後は `./install.sh` で再ビルド+再インストール。
  ad-hoc署名のため再ビルドすると署名が変わり、入力監視の許可の再登録が必要になります
  (スクリプトが古い許可を自動でリセットします)
- 単押し判定と入力ソース切り替えのテスト: `swift test`（システムの入力設定は変更しません）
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
