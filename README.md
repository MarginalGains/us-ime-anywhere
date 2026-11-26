# us-ime-anywhere

**English summary:** Fixes two problems when you control a Mac with a JIS built-in keyboard from a Mac with a US (ANSI) keyboard over Jump Desktop: symbols come out in JIS positions (e.g. `Shift+-` gives `=`), and the right-Command IME toggle does not work.
It ships a custom keyboard layout, "US (Anywhere)", that resolves every keyboard type as ANSI, plus IMESwitch, a small menu-less agent that toggles Japanese/English on a lone right-Command press.
macOS only. The documentation below is in Japanese.

---

US 配列キーボードの Mac から、JIS 内蔵キーボードの Mac をリモートデスクトップ(Jump Desktop)で操作したときに起きる次の 2 つを直すツール一式です。

- 記号が JIS 配列で解釈されてズレる(`Shift + -` が `=` になる、など)
- 右コマンドでの日英切り替えが効かない

以下、操作される側(JIS 内蔵キーボードの Mac)を**リモート**、操作する側(US キーボードの Mac)を**クライアント**と書きます。このリポジトリのものはリモートに入れます。クライアントには Karabiner-Elements のルールを 1 つ足します。

## どれを入れるか

| 困っていること | 入れるもの | コマンド |
|---|---|---|
| 記号がズレる + 日英切り替えが効かない | 全部(US (Anywhere) レイアウト + IMESwitch) | `./install.sh` |
| 日英切り替えだけ直したい | IMESwitch だけ | `./install.sh --imeswitch-only` |

IMESwitch だけを入れた場合、英数側の入力ソースは `com.apple.keylayout.ABC` になります。別のものにしたいときは `--roman <入力ソースID>` で指定します(例: `./install.sh --imeswitch-only --roman com.apple.keylayout.US`)。

IMESwitch 単体では、システム設定 → キーボード → テキスト入力 → 入力ソースの「編集」から、日本語(ことえり)のローマ字入力と英数側の入力ソースの両方を追加して有効にしてください。英数側は既定では `ABC`、`--roman` を指定した場合は指定した ID の入力ソースです。英数側の ID は `xcrun swift src/kbtool.swift list` で確認できます。この一覧には有効なキーボードレイアウトと、無効でも ID に `US` または `ABC` を含むレイアウトが表示されます。日本語のローマ字入力には `com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese` を使います。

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
| `Cmd+Ctrl+Option+T` | 同上(Cmd が押されたまま届く場合の保険) |
| `Ctrl+Option+J` | 日本語(ことえり)にする(冪等) |
| `Ctrl+Option+E` | 英数にする(冪等) |

- 右コマンドは修飾キーなので Carbon のホットキーにできず、`CGEventTap`(listenOnly)で拾っています。**アクセシビリティ権限が必要**です。イベントを横取りしないので、右コマンド + C などのショートカットはそのまま働きます。
- 「単独押し」= 押してから離すまでに他のキー・他の修飾キー・マウス操作が一切なく、かつ 1 秒以内。この判定をリモート側で行うのが要点です。クライアントの Karabiner で `to_if_alone` を使うと判定がクライアント側の状態に基づくうえ、送出したホットキーが Cmd を握ったまま届くことがあり、作者の環境では 3 回に 1 回ほど失敗しました。右コマンド単独押しの経路では、試した 8 回すべて成功し二重発火は起きていません。
- **`.app` バンドルにして `NSApplication` を動かすことが必須です。** Carbon のホットキーはアプリケーションのイベントディスパッチャ経由で配送されるため、素の実行ファイルでは `RegisterEventHotKey` が `noErr` を返してもイベントが届きませんでした。
- `RegisterEventHotKey` は**全アプリからその組み合わせを奪います**。ターミナルで Option を Meta にしている場合の `C-M-t` などが効かなくなるので、衝突したら `src/imeswitch.swift` の組み合わせを変えてください。

ログ(`~/.local/share/us-ime-anywhere/log/imeswitch.log`)に「既に … — 何もしない」「重複とみなして無視」と出ていれば、二重配送を吸収できています。

## インストール

必要なもの: macOS 11 以降(`Info.plist` の `LSMinimumSystemVersion`。動作を確認したのは作者の環境のみ)、Xcode Command Line Tools(`xcode-select --install`)。

リモート(JIS 内蔵キーボードの Mac)で、**画面の前か Jump Desktop 越しのターミナルから**実行します(SSH セッションからだと入力ソースの有効化がすぐには反映されません)。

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

1. **アクセシビリティの許可**(右コマンド単独押しに必要): システム設定 → プライバシーとセキュリティ → アクセシビリティ に `~/.local/share/us-ime-anywhere/IMESwitch.app` を追加して有効にし、IMESwitch を再起動します。

        launchctl kickstart -k gui/$(id -u)/io.github.marginalgains.us-ime-anywhere.imeswitch

   **アドホック署名なので、`install.sh` を再実行(再ビルド)するとこの許可が外れます。** 一覧から一度削除して追加し直してください。
2. **US (Anywhere) 以外の英字レイアウトを外す**(全部入れた場合): まず `us-anywhere-status` で `US (Anywhere)` が有効と確認してから、システム設定 → キーボード → 入力ソース で `ABC`・`USInternational-PC` などを削除し、`US (Anywhere)` と日本語(ことえり)だけにします。`Ctrl+Space` の巡回先に残っていると、そこに入ったときに記号がズレます。外れないときは下の「ハマりどころ」を参照してください。
3. **クライアントの Karabiner-Elements**: クライアントで右コマンドを別のキー(かな・英数など)に変換するルールを使っている場合、Jump Desktop が前面のときだけ右コマンドを素通しにする必要があります。`karabiner/jump-desktop-right-command.json` を `~/.config/karabiner/assets/complex_modifications/` に置き、Karabiner-Elements の Complex Modifications → Add rule から有効にして、**右コマンドを変換する既存ルールより上**に並べてください(Karabiner は上のルールから順に評価します)。条件は `frontmost_application_if` の `^com\.p5sys\.jump\.` です。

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
- **クライアントの Karabiner の `to_if_alone` でホットキーを送る。** 不安定でした(上記)。

## 未検証のこと

- 検証したのは作者の環境(Jump Desktop、JIS 内蔵キーボードの Mac 1 台)だけです。macOS の他のバージョン・他の機種での動作は確かめていません。
- Apple Remote Desktop / 画面共有、その他のリモートデスクトップ製品経由で同じ問題が起きるか、このツールで直るかは未検証です。
- ことえり以外の日本語入力(Google 日本語入力など)との組み合わせは未検証です。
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
| `karabiner/jump-desktop-right-command.json` | クライアント用の Karabiner-Elements ルール |

## ライセンス

MIT License。`LICENSE` を参照してください。
