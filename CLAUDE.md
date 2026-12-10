# MyPluginManager 開発ガイド

## 仕様の基準

仕様変更は `openspec/specs/` を基準に扱う。`SPEC.md` は初版の背景と受け入れ条件を残した資料であり、実装済み機能を越える提案を README に既存機能として書かない。

## 構成

- `Sources/MyPluginManager/Application.swift`: SwiftUI アプリの起動とコマンド
- `Inventory.swift`: 標準プラグインフォルダと対応管理アプリの走査、バンドル情報の正規化
- `Catalog.swift` と `Resources/catalog.json`: 製品照合、公式配布版の取得・キャッシュ・比較用データ
- `LibraryModel.swift` と `LibraryView.swift`: 表示状態、公式版の照会、検索・形式フィルタ・メーカー別表示
- `Removal.swift`、`RemovalSheet.swift`、`TrashHistory.swift`: 整理のプレビュー、ゴミ箱移動、結果の記録
- `Tests/MyPluginManagerTests`: カタログ、インベントリ、表示ロジック、削除安全性のユニットテスト

Swift Package Manager の executable target なので、開発時は Xcode プロジェクトを生成せず `swift build` と `swift test` を使う。

## 変更手順

1. `openspec/specs/` と関連する既存テストを確認し、変更が既存仕様の範囲かを判断する。
2. 判定・走査・整理の変更では、影響する既存テストを更新し、必要なら再現または受け入れテストを追加する。
3. 実装後に `swift test` を実行する。配布物に関わる変更は `./build-app.sh` で app bundle と署名検証も行う。
4. 画面上の文言、README、仕様の基準を一致させる。未実装の設計は将来形で明示する。

## 安全上の不変条件

- 走査対象は `Inventory.roots` の標準プラグインフォルダと、その配下のサブディレクトリだけに保つ。シンボリックリンクを追跡しない。
- 削除候補はスキャン時の `FileIdentity` と実行直前の実体を照合する。スキャン後に置き換わったものは保留する。
- `Removal` は許可されたルート配下の AU、VST2、VST3 バンドルだけをゴミ箱に移す。任意パスを受け取る経路を追加しない。
- 共有シェルの構成を確認できない場合は移動対象にしない。物理ファイルは一度だけ処理する。
- 保護された項目は実行直前に再検証し、Finderを前面に出して一括で渡す。パスはApple eventのデータとして渡し、結果と履歴はファイル単位で扱う。
- 公式ページ取得の失敗を、更新なしの根拠にしない。最後に成功した値はキャッシュとして残す。

## カタログ変更

`catalog.json` のエントリは、製品・世代・形式の識別が曖昧にならないようにする。取得・解析規則を変更するときは、対象製品と macOS 向け配布物を誤認しないことを既存または追加のテストで確認する。製品名だけの推測で異なる世代を統合しない。

カタログとパーサーの変更では少なくとも次を確認する。

```sh
swift test
./build-app.sh
```
