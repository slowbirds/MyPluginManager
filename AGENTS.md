# MyPluginManagerをCodexで保守する

現行仕様は [OpenSpec](openspec/specs/)、ビルド方法と削除時の安全条件は [開発ガイド](CLAUDE.md) にある。

## 新しく導入したプラグインに対応する

1. リポジトリのルートで `swift run MyPluginManager --list-unregistered` を実行する。JSONから対象の形式、バンドル識別子、版、配置場所を特定する。すでに登録済みで「要確認」なら、製品行の詳細と既存のカタログ項目を調べる。
2. メーカーの公式ダウンロードページ・リリースノート・旧版アーカイブで、同じ製品、世代、macOS向けの配布物を確認する。各形式がその配布物に含まれ、手元の版と公式版が同じ番号体系を使うことを確かめる。根拠を変更説明に残す。
3. [製品カタログ](Sources/MyPluginManager/Resources/catalog.json) に既存製品の別名を追加するか、新しい製品IDを登録する。別世代には別のIDを使う。公式情報の取得元は `sourceURL`、利用者が開くHTTPSページは `actionURL`、対応する管理アプリは `managerName` に設定する。公式版の取得規則がない場合も、確認できた更新先だけを登録できる。
4. 同じ配布元の解析規則が使える場合は再利用する。ページ構造が異なる場合は [Catalog.swift](Sources/MyPluginManager/Catalog.swift) または [AuditParsers.swift](Sources/MyPluginManager/AuditParsers.swift) に対象製品の規則を追加する。AAX・CLAP は、製品版との対応を確認した形式だけをカタログの `confirmedComparableFormats` に追加する。たとえば Pro-Q 3 の対象世代と形式は、[FabFilterの旧版配布一覧](https://www.fabfilter.com/support/downloads) と [Pro-Q 3 マニュアル](https://www.fabfilter.com/downloads/pdf/help/ffproq3-manual.pdf) で確認できる。
5. [テスト](Tests/MyPluginManagerTests) では、実際の識別子で同一製品にまとまること、公式ページの該当部分から版を取得できること、別世代・別プラットフォーム・未確認形式を誤判定しないことを確かめる。
6. `swift test` と `./build-app.sh` を実行する。再度 `--list-unregistered` を実行し、追加したバンドルが候補から消えたことを確認する。ビルドしたアプリで対象製品を検索し、各形式の状態と更新先を確認する。

AAXは物理バンドル単位で整理する。CLAPの整理対応を追加するときは、メーカーの配布物と実際のバンドルから影響する全製品を特定し、`Inventory.swift` の判定と整理のテストを更新する。公式版を比較できるかと、安全に削除できるかは別々に検証する。

ローカルのインベントリJSONにはこのMacのパスが含まれる。リポジトリにはカタログ、必要なコード、再現用の小さなテストデータを保存する。
