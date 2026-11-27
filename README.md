# us-ime-anywhere

**English summary:** IMESwitch toggles Japanese/English input on a Mac from a right-Command tap, with client-side Karabiner rules for Jump Desktop, Apple Screen Sharing, and Universal Control. It supports Apple Japanese Input and Google Japanese Input. The optional "US (Anywhere)" layout fixes misplaced symbols when controlling a Mac with a JIS keyboard from a US (ANSI) keyboard over Jump Desktop.
macOS only. The documentation below is in Japanese.

---

Mac を別の Mac から操作するときに、右 Command 単押しで日英を切り替えるツール一式です。Jump Desktop、Apple の画面共有、ユニバーサルコントロール用の設定例があります。Jump Desktop で US 配列から JIS 内蔵キーボードの Mac を操作するときの記号ズレには、US (Anywhere) レイアウトを使えます。

以下、操作される側の Mac を**リモート**、キーボードを操作する側の Mac を**クライアント**と書きます。リモートに IMESwitch を入れ、クライアントには接続方法に応じた Karabiner-Elements のルールを追加します。

## どれを入れるか

| 困っていること | 入れるもの | コマンド |
|---|---|---|
| 記号がズレる + 日英切り替えが効かない | 全部(US (Anywhere) レイアウト + IMESwitch) | `./install.sh` |
| 日英切り替えだけ直したい | IMESwitch だけ | `./install.sh --imeswitch-only` |

IMESwitch だけを入れた場合、英数側の入力ソースは `com.apple.keylayout.ABC` になります。別のものにしたいときは `--roman <入力ソースID>` で指定します(例: `./install.sh --imeswitch-only --roman com.apple.keylayout.US`)。

IMESwitch 単体では、リモートのシステム設定 → キーボード → テキスト入力 → 入力ソースの「編集」で、英数側と日本語側の両方を有効にしてください。日本語側の既定は macOS 標準の「日本語－ローマ字入力」(`com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese`)です。`--japanese <入力ソースID>` で変更できます。ABC と Google 日本語入力の「ひらがな」を使う場合は、両方を有効にして次を実行します。

    ./install.sh --imeswitch-only --japanese com.google.inputmethod.Japanese.base

英数側の ID は `xcrun swift src/kbtool.swift list` で確認できます。この一覧には有効なキーボードレイアウトと、無効でも ID に `US` または `ABC` を含むレイアウトが表示されます。

## 何が起きているか

### 記号のズレ

Jump Desktop Connect(リモート側で動くエージェント)は `CGEventSourceSetKeyboardType` を呼ばないため、合成するキーイベントがリモートの内蔵 JIS キーボード由来の `keyboardType = 93`(JIS)を帯びます。その結果、入力ソースが US でも、キーコードが JIS の表で解釈されます。

    US レイアウトでも kbdType が JIS だと:
      keyCode 27 + Shift  →  '='   (ANSI なら '_')
      keyCode 24          →  '^'   (ANSI なら '=')
      keyCode 33          →  '@'   (ANSI なら '[')

JIS の表で `_` を出せるのは JIS 専用の keyCode 94 だけで、US キーボードにはその物理キーがありません。

### 日英切り替え

Jump Desktop 越しの日英切り替えには固有の問題が 2 つあり、素直な方法がどれも使えません。

1. **英数/かなキーが転送されない。** クライアントの Karabiner で右コマンドを `japanese_kana` に変換しても、リモートには何も届きませんでした。これらは HID の LANG1/LANG2 という特殊キーで、Jump Desktop のキーコード変換表に無いとみられます。
2. **`Ctrl+Space` のトグルが二重に発火する。** `Ctrl+Space`(前の入力ソースを選択)は転送されますが、作者の環境では 22 打鍵中 7 回、1 打鍵が 11〜38 ms 間隔で 2 回処理され、元の状態に戻って「押しても効かない」ように見えました(標本が小さいので割合は目安です)。
   `AppleSymbolicHotKeys` の 60(`Ctrl+Space`)と 61(`Ctrl+Option+Space`)が両方有効だと、修飾キーの再同期で Option が一瞬立ったときに 1 打鍵で両方が発火して往復する、という説が観測に合います(未確定)。根治を試すなら 61 を無効化してください。

## 仕組み

### US (Anywhere) レイアウト

`.keylayout` の `<layouts>` を 1 エントリだけにして、**全キーボードタイプ(0〜127)を同じ mapSet に向けます**。イベントが JIS を名乗っても US として解決されます。

    <layouts>
        <layout first="0" last="127" modifiers="commonModifiers" mapSet="ANSI"/>
    </layouts>

中身は、利用者の Mac にある標準の `com.apple.keylayout.US` を kbdType=40(ANSI)固定で `UCKeyTranslate` して `install.sh` がその場で生成します(`src/gen-keylayout.swift`)。修飾キー 32 通り(shift/option/control/command/caps)と dead key に対応しています。生成済みの `.keylayout` はリポジトリに含めていません。

入力ソース ID はファイル名から決まり `org.unknown.keylayout.USAnywhere`、表示名は `US (Anywhere)`、レイアウトの `id` は `-419920` です。

ログイン直後は `~/Library/Keyboard Layouts` のカスタムレイアウトがまだ TIS に登録されておらず、入力ソースが別のもの(`USInternational-PC` など)にフォールバックすることがあります。LaunchAgent(`io.github.marginalgains.us-ime-anywhere.select`)がログイン時に最大 60 秒リトライして選び直します。

### 日本語入力(ことえり)のローマ字レイアウト

ことえりのローマ字入力時のレイアウトは `com.apple.inputmethod.Kotoeri` の `JIMPrefRomajiKeyboardLayoutKey` で決まりますが、**`com.apple.keylayout.*` 以外の ID は受け付けず、適用した直後に `com.apple.keylayout.ABC` へ書き戻されます**。自作の US (Anywhere) はここでは使えません。

そこで Apple 製レイアウト 251 件を kbdType=93 で総当たりし、US(ANSI)と等価なものを探しました。

| レイアウト | kbdType {40,41,42,93} × 修飾 32 通り × keyCode 0-127 |
|---|---|
| `com.apple.keylayout.Australian` | JIS 専用キー(93/94)を除き 16128 件すべて一致。dead key も一致 |
| `com.apple.keylayout.Brazilian` | 同上 |
| `com.apple.keylayout.ABC` / `US` | 430 件不一致(`_` `=` `+` などがズレる) |

`Australian` を設定すると書き戻されず、記号も US 配列どおりに解決されます。keyCode 93/94 は JIS キーボード固有の物理キーで US キーボードには無いため実害はありません。ログイン時の LaunchAgent がこの設定も復元します。

### IMESwitch(日英トグル)

トグルは二重発火に最も弱いので、リモート側に**冪等な操作**とデバウンス付きのトグルを用意しました。

| 操作 | 動作 |
|---|---|
| **右コマンド単独押し** | **日英トグル。常用はこれ** |
| `Ctrl+Option+T` | 日英トグル(150 ms 以内の 2 回目は捨てる) |
| `Cmd+Ctrl+Option+T` | 同上(クライアント側のショートカットと競合するときにも使える) |
| `Ctrl+Option+J` | 設定した日本語入力ソースにする |
| `Ctrl+Option+E` | 英数にする(冪等) |

- 右コマンドは修飾キーなので Carbon のホットキーにできず、`CGEventTap`(listenOnly)で拾っています。**アクセシビリティ権限が必要**です。イベントを横取りしないので、右コマンド + C などのショートカットはそのまま働きます。
- リモートで検出する「単独押し」は、押してから 1 秒以内に他のキー・修飾キー・マウス操作を挟まず離す操作です。Jump Desktop では、クライアントが右 Command をそのまま送る方式で試した 8 回すべてが成功しました。クライアントからホットキーを送る方式では Cmd が押されたまま届くことがあり、試した打鍵の約 3 回に 1 回で切り替えに失敗しました。
- Google 日本語入力は、バックグラウンドから入力ソースを選択するとメニューバーが「ひらがな」になっても、入力欄では英字になることがあります。`com.google.inputmethod.Japanese.base` を指定した場合は、リモートで「かな」キーを送り、60 ms 後に入力ソースを選択します。「かな」キーの送信にはアクセシビリティの許可が必要です。
- **`.app` バンドルにして `NSApplication` を動かすことが必須です。** Carbon のホットキーはアプリケーションのイベントディスパッチャ経由で配送されるため、素の実行ファイルでは `RegisterEventHotKey` が `noErr` を返してもイベントが届きませんでした。
- `RegisterEventHotKey` は**全アプリからその組み合わせを奪います**。ターミナルで Option を Meta にしている場合の `C-M-t` などが効かなくなるので、衝突したら `src/imeswitch.swift` の組み合わせを変えてください。

ログ(`~/.local/share/us-ime-anywhere/log/imeswitch.log`)に「既に … — 何もしない」「重複とみなして無視」と出ていれば、二重配送を吸収できています。

## インストール

必要なもの: macOS 11 以降(`Info.plist` の `LSMinimumSystemVersion`。対応する macOS の全バージョンでの動作は未確認)、Xcode Command Line Tools(`xcode-select --install`)。

リモートで、**ログイン中のデスクトップセッションのターミナルから**実行します(SSH セッションからだと入力ソースの有効化がすぐには反映されません)。

    git clone https://github.com/MarginalGains/us-ime-anywhere.git
    cd us-ime-anywhere
    ./install.sh                 # 全部
    # ./install.sh --imeswitch-only   # 日英トグルだけ

`install.sh` がすること:

1. `src/*.swift` を `xcrun swiftc -O` でビルドし、`USAnywhere.keylayout`、署名済みアプリ、検証済み plist を準備する(ここで失敗したら既存のインストールを変更しない)
2. 既存の LaunchAgent を止める
3. `~/.local/share/us-ime-anywhere/` に `IMESwitch.app`(アドホック署名)と補助コマンドを置く。`com.apple.HIToolbox` の設定を既存のインストールが無いとき(アンインストール後の再導入を含む)に、ことえりの設定を full の新規導入時に `backup/` に控える
4. `~/Library/Keyboard Layouts/USAnywhere.keylayout` を置き、入力ソースとして登録・有効化する
5. `~/Library/LaunchAgents/io.github.marginalgains.us-ime-anywhere.{select,imeswitch}.plist` を生成して起動する

### 手作業の手順

1. **アクセシビリティの許可**(右 Command の検出と Google 日本語入力での「かな」キー送信に必要): システム設定 → プライバシーとセキュリティ → アクセシビリティ に `~/.local/share/us-ime-anywhere/IMESwitch.app` を追加して有効にし、IMESwitch を再起動します。

        launchctl kickstart -k gui/$(id -u)/io.github.marginalgains.us-ime-anywhere.imeswitch

   **アドホック署名なので、`install.sh` を再実行(再ビルド)するとこの許可が外れます。** 一覧から一度削除して追加し直してください。
2. **US (Anywhere) 以外の英字レイアウトを外す**(全部入れた場合): まず `us-anywhere-status` で `US (Anywhere)` が有効と確認してから、システム設定 → キーボード → 入力ソース で `ABC`・`USInternational-PC` などを削除し、`US (Anywhere)` と日本語(ことえり)だけにします。`Ctrl+Space` の巡回先に残っていると、そこに入ったときに記号がズレます。外れないときは下の「ハマりどころ」を参照してください。
### クライアントの Karabiner-Elements

接続方法に合う JSON をクライアントの `~/.config/karabiner/assets/complex_modifications/` に置き、Karabiner-Elements の **Complex Modifications → Add predefined rule** から有効にします。右 Command を英数・かなに変換する既存ルールより上に置きます。`Add your own rule` のエディターを使う場合は、ファイル全体ではなく `rules[0]` のオブジェクトを貼り付けます。

| 接続方法 | ルール | 動作 |
|---|---|---|
| Jump Desktop | [jump-desktop-right-command.json](karabiner/jump-desktop-right-command.json) | Jump Desktop が前面のとき、右 Command をそのままリモートに送る |
| Apple の画面共有 / Apple Remote Desktop | [apple-screen-sharing-right-command.json](karabiner/apple-screen-sharing-right-command.json) | クライアントアプリが前面のとき、右 Command 単押しを `Ctrl+Option+T` に変換する |
| ユニバーサルコントロール | [universal-control-right-command.json](karabiner/universal-control-right-command.json) | 前面アプリにかかわらず、右 Command 単押しを `Ctrl+Option+T` に変換する |
| 右 Command を日英切り替え専用にする | [right-command-ime-only.json](karabiner/right-command-ime-only.json) | Apple の画面共有・Apple Remote Desktop が前面なら `Cmd+Ctrl+Option+T`、それ以外では `Ctrl+Option+T` を送る |

画面共有用とユニバーサルコントロール用の単押しルールは、右 Command を別のキーと同時に押すと Command として扱います。右 Command を離す前に W を押してタブが閉じる場合は、これらを専用ルールに置き換えます。専用ルールは右 Command を押した時点で切り替え用のキーを一度送ります。Command ショートカットには左 Command を使います。

ユニバーサルコントロール用と専用ルールは、クライアント自身を操作しているときにも効きます。クライアントでも右 Command で日英を切り替えるには、クライアントの「キーボードショートカット → 入力ソース → 前の入力ソースを選択」に `Ctrl+Option+T` を割り当てます。この割り当てで Apple Remote Desktop の切り替えが止まる場合は、アプリが前面のときだけ Command を足して送る専用ルールを使います。Jump Desktop 用ルールも使う場合は、Jump Desktop 用をこれらのルールより上に置きます。

リモートの入力欄でルールが送るショートカットを手で押し、日英両方向に切り替わることを確認してから、右 Command を試します。専用ルールの `Cmd+Ctrl+Option+T` を手で試すときは左 Command を使います。Google 日本語入力では、英字を入力してから日本語に戻し、`nihongo` → Space で「日本語」に変換できることも確認します。

### 状態確認

記号がおかしくなったら、まずこれを実行して赤い項目の指示に従います。

    ~/.local/share/us-ime-anywhere/bin/us-anywhere-status

手で選び直すとき:

    ~/.local/share/us-ime-anywhere/bin/us-anywhere-login.sh
    # または LaunchAgent 経由で
    launchctl kickstart -k gui/$(id -u)/io.github.marginalgains.us-ime-anywhere.select

`~/.local/share/us-ime-anywhere/bin/kbtool` は入力ソースの一覧(`list`)・現在の状態(`state`)・登録(`install <path>`)・本来の US との照合(`compare <ID>`)に使えます。

## アンインストール

    ./uninstall.sh

LaunchAgent・`USAnywhere.keylayout`・`~/.local/share/us-ime-anywhere` の実行ファイルとログを削除し、ことえりのローマ字レイアウトを install 前の値に戻します。次は手作業です。

- アクセシビリティの一覧から IMESwitch を外す
- 入力ソースに `ABC` など使いたい英字レイアウトを追加する
- 入力ソース設定を丸ごと install 前に戻したい場合は、控えを読み込んでログアウト→ログインする

        defaults import com.apple.HIToolbox ~/.local/share/us-ime-anywhere/backup/HIToolbox.before-install.plist

## ハマりどころ

- **名前付き実体は使えない。** macOS の keylayout パーサは `&amp;` `&quot;` `&lt;` `&gt;` を展開せず空文字にします。`&#x0026;` のような数値文字参照にしてください(生成プログラムはそうしています)。
- **キャッシュはファイル名(入力ソース ID)単位で残る。** ファイルを直しても反映されない場合は `$(getconf DARWIN_USER_CACHE_DIR)/com.apple.IntlDataCache.le{,.kbdx}` を削除してログインし直します。
- **`AppleEnabledInputSources` の記録 ID とファイルの `id=` がずれると、次回ログインで入力ソースが外れる。** ファイル / 有効リスト / 選択中の 3 つを一致させてください(`id` は `-419920`)。
- **SSH セッションからの `TISEnableInputSource` は即時反映されない**(次回ログインで効く)。`TISSetInputMethodKeyboardLayoutOverride` も同様に効きませんでした。
- **dead key の terminator** は `^`/`~` ではなく `ˆ`(U+02C6)/ `˜`(U+02DC)。
- **`ABC` は API では外れない。** `USInternational-PC` は `TISDisableInputSource` で外れましたが、`ABC` は戻り値 0 なのに有効のままでした。`AppleEnabledInputSources` から直接消す必要があります(何番目かは `defaults read com.apple.HIToolbox AppleEnabledInputSources` で確認):

        T=$(mktemp)
        defaults export com.apple.HIToolbox "$T"
        /usr/libexec/PlistBuddy -c "Delete :AppleEnabledInputSources:0" "$T"   # 0 番目が ABC の場合
        defaults import com.apple.HIToolbox "$T"

  ログイン時に ASCII 入力可能なレイアウトが 1 つも無いと macOS が `ABC` を自動で戻すため、再起動後に復活していないか確認してください。
- **内蔵キーボードの直打ち**も、US (Anywhere) は全キーボードタイプを ANSI として解決するため US 配列として解釈されるはずです(JIS の刻印とは一致しません)。作者の環境では Karabiner-Elements の `keyboard_type_v2: ansi` も併用していたため、レイアウト単体での確認はしていません。

## 効かなかった対処

- **`com.apple.keyboardtype` を 40(ANSI)にする。** 内蔵キーボードには効きませんでした。システム全体(`/Library/Preferences/com.apple.keyboardtype.plist`)に書いて再起動しても、合成イベントの keyboardType は 93(JIS)のままでした。試して残っている場合は `defaults read` で中身を確認し、自分が試しに追加した項目だけを削除してください。

- **自作レイアウトを Apple の名前空間で登録する。** `.bundle` 化して `KLInfo_<name>` の `TISInputSourceID` に `com.apple.keylayout.USAnywhere` を指定し、ことえりに受け付けさせようとしましたが、Apple の名前空間は予約されていて TIS に登録されませんでした。
- **クライアントの Karabiner で右コマンドを `japanese_kana` / `japanese_eisuu` に変換する。** リモートに届きません(上記)。
- **Jump Desktop でクライアントの Karabiner の `to_if_alone` からホットキーを送る。** 検証環境では不安定でした。

## 未検証のこと

- 記号補正は Jump Desktop で JIS 内蔵キーボードの Mac を操作する構成で確認しました。
- ABC と Google 日本語入力のトグルは、US 配列の Mac 同士で Apple の画面共有とユニバーサルコントロールを使って確認しました。他のリモートデスクトップ製品、IME、記号補正との併用は未確認です。
- 右 Command 専用ルールでの日英切り替えは Apple Remote Desktop で確認しました。このルールでのユニバーサルコントロールの実機確認は残っています。
- `install.sh` / `uninstall.sh` は手作業で組んだ環境を整理して作ったもので、まっさらな環境での通し実行はまだ確認していません。
- `karabiner/jump-desktop-right-command.json` は作者が使っている条件(`frontmost_application_if` `^com\.p5sys\.jump\.`)をもとに書いたルール例で、このファイルそのものの取り込みは確認していません。

## ファイル

| パス | 内容 |
|---|---|
| `install.sh` / `uninstall.sh` | インストール / アンインストール |
| `src/gen-keylayout.swift` | US (Anywhere) レイアウトの生成プログラム |
| `src/select-usanywhere.swift` | ログイン時に US (Anywhere) を選び直す(リトライ付き) |
| `src/imeswitch.swift` | IMESwitch(日英トグルの常駐アプリ) |
| `src/kbtool.swift` | 入力ソースの登録・状態確認・照合 |
| `scripts/us-anywhere-login.sh` | LaunchAgent から呼ばれる起動スクリプト(選択 + ことえり設定の復元) |
| `scripts/us-anywhere-status` | 状態確認 |
| `templates/` | `IMESwitch.app` の `Info.plist` と LaunchAgent の plist テンプレート |
| `karabiner/` | Jump Desktop、Apple の画面共有、ユニバーサルコントロール用の Karabiner-Elements ルール |

## ライセンス

MIT License。`LICENSE` を参照してください。
