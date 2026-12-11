# MyPluginManager

macOS に導入された AU・VST2・VST3・AAX・CLAP プラグインを形式ごとに一覧化し、対応済み製品について公式配布版との比較と更新先への移動を行う SwiftUI アプリです。0.2.2 は macOS 14 以降を対象にします。

## できること

- システムとユーザーの標準プラグインフォルダをスキャンし、AU (`.component`)、VST2 (`.vst`)、VST3 (`.vst3`)、AAX (`.aaxplugin`)、CLAP (`.clap`) の製品名、形式、ローカル版、配置場所を表示する
- カタログに登録された製品について、公式ページから取得した配布版と形式別に比較し、「更新あり」「一致」「要確認」を表示する
- 対応するメーカー管理アプリを起動し、見つからない場合は公式 HTTPS ページを開く
- 「更新あり」「すべての製品」「要確認」をメーカー単位で表示し、検索、形式フィルタ、メーカー見出しの開閉を使う。「管理アプリ」は個別の一覧として表示する
- ライブラリ上の「削除モード」で選んだプラグインバンドルを、一度の確認でゴミ箱へ移動する。選択外の形式を残し、項目ごとの処理結果と元の場所を表示する

## 制限

- メーカー情報でApple純正と確認できるAUは、一覧・版比較・更新確認・未登録製品の検出から除外します。ファイルはそのまま残ります。他社製AUやメーカー不明のAUは引き続き表示します。
- AAX は `/Library/Application Support/Avid/Audio/Plug-Ins`、CLAP はシステムとユーザーの `Library/Audio/Plug-Ins/CLAP` をスキャンします。
- 新しくインストールした製品も次のスキャンで一覧に加わります。公式版との比較は、カタログにその製品・世代・形式の取得方法がある場合に行います。AAX・CLAP のローカル版が製品の公式版と対応するか不明な場合は「要確認」です。
- 公式サイトの形式や製品別の配布情報を特定できない場合は「要確認」です。取得失敗だけで、以前に確認できた更新状態を消しません。
- Airwindows の対象単体版は、公式署名済み macOS 配布物から得た実行ファイルの SHA-256 と照合できた場合だけ「一致」にします。
- 更新、認証、購入はメーカー側で行います。更新先を開いた後は、再スキャンしてローカル版を読み直してください。
- 整理はプラグインバンドルだけをゴミ箱へ移します。プリセット、ライセンス、サンプル、メーカー管理アプリは対象外です。AAXは未登録製品も含めて `.aaxplugin` ファイル単位で選べます。CLAPは、外したときに影響する製品を特定できたバンドルを選択できます。

## 使い方

起動すると標準フォルダをスキャンし、対応済み製品の公式版を確認します。アプリを前面に戻したときもローカルを再スキャンし、通常の公式版確認を行います。「再スキャン」はローカルの読込をやり直し、「今すぐ確認」は公式情報を再照会します。

製品行を開くと、形式ごとのパス、比較根拠、確認日時、判定理由を確認できます。「要確認」の UADx 製品は UA Connect の確認操作にまとめて表示します。

ライブラリで「削除モード」を押すと、検索・形式・メーカーの開閉状態を引き継いで選択できます。製品全体、または使わない形式だけにチェックを入れ、「ゴミ箱に移す…」で対象と残る形式を確認します。保護された項目は Finder を前面に出してまとめて依頼し、必要な認証は macOS が行います。結果はファイルごとに表示し、移動済みの項目は Finder のゴミ箱から戻せます。

AAXをまとめて外すには「すべての製品」で検索を空にし、「AAX」→「削除モード」→「AAXだけをすべて選択」と進みます。閉じたメーカーも含めてAAXだけが選ばれます。「ゴミ箱に移す…」で件数とパスを確認できます。

### メーカー別の管理先

| メーカー | 管理アプリの公式配布先 | MyPluginManagerでの扱い | Homebrew公式Cask |
| --- | --- | --- | --- |
| Kazrog | [Kazrog Plugin Manager](https://kazrog.com/pages/kazrog-plugin-manager) | Avalon VT-747SPの更新先。アプリが見つからない場合は公式配布ページを開く | なし |
| iZotope | [Boris FX Hub](https://borisfx.com/free-trial/) | 将来の統合管理先。Hub導入後も、既存製品の更新先と認証を維持する | なし |
| Native Instruments | [Native Access](https://www.native-instruments.com/pages/native-access) | 引き続きNI製品に使用する | [`native-access`](https://formulae.brew.sh/cask/native-access) |
| Plugin Alliance | [Plugin Alliance Installation Manager](https://support.plugin-alliance.com/hc/en-us/articles/52323608982292-Plugin-Alliance-Installation-Manager) | 引き続きPlugin Alliance製品に使用する | なし |

[iZotopeの移行案内](https://support.izotope.com/hc/en-us/articles/50893974869133-How-to-install-and-activate-iZotope-products-that-use-Boris-FX-Hub)によると、Hubでは既存のiZotopeアカウントの所有製品を自動認識できません。Hubで「未認証」と表示されても、既存製品の再インストールや再認証は不要です。旧契約のPlus/ProでNative Accessを使用中の場合は、[公式の移行案内](https://support.izotope.com/hc/en-us/articles/47669768547085-iZotope-subscriptions-FAQ)に従い、その経路を維持してください。

2026年12月11日に各社の配布資料と[Homebrew公式Cask一覧](https://formulae.brew.sh/cask/)を確認しました。4アプリとも、プラグインのインストール・更新を自動化する公開macOS向けCLIは確認できませんでした。Caskで導入できるのは管理アプリ本体です。

## 未登録製品をCodexで追加する

このリポジトリをCodexで開き、「新しく入れた〈メーカー名・製品名〉の更新確認に対応して」と依頼してください。製品名が分からなければ「このMacの未登録プラグインを一覧にして」でも調べられます。

`swift run MyPluginManager --list-unregistered` は、アプリと同じスキャン結果から、カタログに一致しないバンドルの名前・メーカー・形式・識別子・ローカル版・パスをJSONで出力します。カタログに登録済みで判定が「要確認」の製品は、製品名と形式を指定して依頼できます。追加手順は [AGENTS.md](AGENTS.md) にあります。

## ソースからビルド

Xcode Command Line Tools と macOS 14 以降が必要です。リポジトリのルートで実行します。

```sh
./build-app.sh
open dist/MyPluginManager.app
```

このスクリプトは release 構成でビルドし、`dist/MyPluginManager.app` を作成してローカル署名します。

## テスト

```sh
swift test
```

テストは、カタログ照合・版比較、標準フォルダのインベントリ化、メーカー別表示、整理対象の安全確認を対象にしています。

## 仕様と開発

実装済みの要件と受け入れシナリオは [OpenSpec](openspec/specs/) にあります。初版の背景と受け入れ条件は [SPEC.md](SPEC.md) にあります。実装を変える前の開発手順と安全上の不変条件は [CLAUDE.md](CLAUDE.md) を参照してください。
