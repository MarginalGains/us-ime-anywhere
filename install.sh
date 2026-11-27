#!/bin/sh
# us-ime-anywhere のインストーラ。
#
#   ./install.sh                     US (Anywhere) レイアウト + IMESwitch(日英トグル)を入れる
#   ./install.sh --imeswitch-only    IMESwitch だけを入れる(英数側は com.apple.keylayout.ABC)
#   ./install.sh --imeswitch-only --roman <入力ソースID>
#                                    IMESwitch だけを入れ、英数側の入力ソースを指定する
#
#   --japanese <入力ソースID>        日本語側の入力ソースを指定する(既定はことえり)
#
# 何度実行してもよい(既存の LaunchAgent は止めてから入れ直す)。
# アクセシビリティの許可など、スクリプトでできない手順は README を参照。

set -eu

NS=io.github.marginalgains.us-ime-anywhere
REPO=$(cd "$(dirname "$0")" && pwd)
DEST="$HOME/.local/share/us-ime-anywhere"
LA_DIR="$HOME/Library/LaunchAgents"
KL_DIR="$HOME/Library/Keyboard Layouts"
GUI="gui/$(id -u)"

mode=full
japanese=com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese
roman=
while [ $# -gt 0 ]; do
    case "$1" in
        --imeswitch-only) mode=imeswitch ;;
        --roman) [ $# -ge 2 ] || { echo "--roman には入力ソースIDを指定する" >&2; exit 2; }
                 roman=$2; shift ;;
        --japanese)
            case "${2-}" in
                ''|-*) echo "--japanese には入力ソースIDを指定する" >&2; exit 2 ;;
            esac
            japanese=$2
            shift
            ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "不明な引数: $1" >&2; exit 2 ;;
    esac
    shift
done
if [ -z "$roman" ]; then
    if [ "$mode" = full ]; then roman=org.unknown.keylayout.USAnywhere; else roman=com.apple.keylayout.ABC; fi
fi

die() { echo "エラー: $*" >&2; exit 1; }
[ "$(uname -s)" = Darwin ] || die "macOS 専用です"
if [ "$mode" = imeswitch ] && { [ -f "$DEST/layout-installed" ] || [ -f "$LA_DIR/$NS.select.plist" ]; }; then
    die "full 導入が残っている。先に ./uninstall.sh を実行してください"
fi
command -v xcrun >/dev/null 2>&1 || die "xcrun が無い。xcode-select --install で Command Line Tools を入れる"
# plist(XML)と sed の置換を壊す文字はパスに許さない
case "$DEST$roman$japanese" in *'&'*|*'<'*|*'>'*|*'|'*|*'\'*) die "パスか入力ソースIDに使えない文字(& < > | \\)が含まれる" ;; esac

# ---- 1. ビルド(ここで失敗したら何も変更しない) ----
BUILD=$(mktemp -d "${TMPDIR:-/tmp}/us-ime-anywhere.XXXXXX")
trap 'rm -rf "$BUILD"' EXIT
build() {
    echo "ビルド: $1"
    xcrun swiftc -O -module-cache-path "$BUILD/module-cache" "$REPO/src/$1.swift" -o "$BUILD/$1"
}
build imeswitch
if [ "$mode" = full ]; then
    build select-usanywhere
    build kbtool
    build gen-keylayout
    echo "生成: USAnywhere.keylayout(この Mac の com.apple.keylayout.US から)"
    "$BUILD/gen-keylayout" "$BUILD/USAnywhere.keylayout"
fi

# 配置前にアプリと LaunchAgent の plist を準備・検証する
APP="$DEST/IMESwitch.app"
BUILD_APP="$BUILD/IMESwitch.app"
mkdir -p "$BUILD_APP/Contents/MacOS"
cp "$REPO/templates/IMESwitch-Info.plist" "$BUILD_APP/Contents/Info.plist"
cp "$BUILD/imeswitch" "$BUILD_APP/Contents/MacOS/imeswitch"
codesign --force --sign - "$BUILD_APP"     # 再署名するとアクセシビリティ許可が外れる
render() {
    src="$REPO/templates/$NS.$1.plist.in"
    dst="$BUILD/$NS.$1.plist"
    sed -e "s|__DEST__|$DEST|g" \
        -e "s|__ROMAN_ID__|$roman|g" \
        -e "s|__JAPANESE_ID__|$japanese|g" "$src" > "$dst"
    plutil -lint "$dst" >/dev/null || die "$dst の形式が不正"
}
render imeswitch
[ "$mode" = full ] && render select

# ---- 2. 動いている LaunchAgent を止める(バイナリを差し替える前に) ----
launchctl bootout "$GUI/$NS.imeswitch" 2>/dev/null || true
[ "$mode" = full ] && { launchctl bootout "$GUI/$NS.select" 2>/dev/null || true; }

# ---- 3. 配置 ----
mkdir -p "$DEST/bin" "$DEST/log" "$DEST/backup" "$LA_DIR"

# 変更前の入力ソース設定を控える(既存のインストールが無いときだけ。入れ直しで上書きすると復元点が失われ、
# アンインストール後の再導入で取り直さないと古い控えに戻してしまう)
if [ ! -f "$LA_DIR/$NS.imeswitch.plist" ]; then
    defaults export com.apple.HIToolbox "$DEST/backup/HIToolbox.before-install.plist" 2>/dev/null || true
fi

rm -rf "$APP"
cp -R "$BUILD_APP" "$APP"

if [ "$mode" = full ]; then
    for b in select-usanywhere kbtool; do install -m 755 "$BUILD/$b" "$DEST/bin/$b"; done
    install -m 755 "$REPO/scripts/us-anywhere-login.sh" "$DEST/bin/us-anywhere-login.sh"
    install -m 755 "$REPO/scripts/us-anywhere-status" "$DEST/bin/us-anywhere-status"

    # ことえりのローマ字レイアウトの元の値を控える(full 導入時。uninstall.sh が戻す)
    if [ ! -f "$DEST/layout-installed" ]; then
        defaults read com.apple.inputmethod.Kotoeri JIMPrefRomajiKeyboardLayoutKey \
            > "$DEST/backup/kotoeri-romaji-layout.txt" 2>/dev/null || : > "$DEST/backup/kotoeri-romaji-layout.txt"
    fi

    mkdir -p "$KL_DIR"
    if [ -f "$KL_DIR/USAnywhere.keylayout" ] && ! cmp -s "$BUILD/USAnywhere.keylayout" "$KL_DIR/USAnywhere.keylayout"; then
        cp "$KL_DIR/USAnywhere.keylayout" "$DEST/backup/USAnywhere.keylayout.prev"
        echo "既存の USAnywhere.keylayout を $DEST/backup/USAnywhere.keylayout.prev に控えて置き換えた"
        echo "  (反映されなければ README「ハマりどころ」のキャッシュ削除を参照)"
    fi
    cp "$BUILD/USAnywhere.keylayout" "$KL_DIR/USAnywhere.keylayout"
    : > "$DEST/layout-installed"
fi

# ---- 4. 検証済みの LaunchAgent plist を配置 ----
cp "$BUILD/$NS.imeswitch.plist" "$LA_DIR/$NS.imeswitch.plist"
[ "$mode" = full ] && cp "$BUILD/$NS.select.plist" "$LA_DIR/$NS.select.plist"

# ---- 5. レイアウトの登録・有効化 → LaunchAgent の起動 ----
if [ "$mode" = full ]; then
    if [ -n "${SSH_CONNECTION:-}" ]; then
        echo "注意: SSH セッションからの有効化はすぐには反映されない。次回ログインで効く"
    fi
    layout_enabled=yes
    "$DEST/bin/kbtool" install "$KL_DIR/USAnywhere.keylayout" || {
        layout_enabled=no
        echo "注意: レイアウトの有効化に失敗した。ログアウト→ログイン後にシステム設定の入力ソースで US (Anywhere) を追加する"
    }
    launchctl bootstrap "$GUI" "$LA_DIR/$NS.select.plist"
fi
launchctl bootstrap "$GUI" "$LA_DIR/$NS.imeswitch.plist"

cat <<EOF

インストールした: $DEST
残りの手作業(README 参照):
  1. システム設定 → プライバシーとセキュリティ → アクセシビリティ に
     $APP
     を追加して有効にし、次を実行する(右コマンド単独押しと Google 日本語入力の起動に必要):
       launchctl kickstart -k $GUI/$NS.imeswitch
  2. 操作する側の Mac には、README の接続方法に対応する Karabiner-Elements のルールを入れる
EOF
if [ "$mode" = full ]; then
    if [ "$layout_enabled" = yes ]; then
    cat <<EOF
  3. 入力ソースから ABC・USInternational-PC など US (Anywhere) 以外の英字レイアウトを外す
     (Ctrl+Space の巡回先になり、そこに入ると記号がズレる)
EOF
    else
        echo "  3. US (Anywhere) を入力ソースに追加できるまで、既存の英字レイアウトを残す"
    fi
    echo "  状態確認: $DEST/bin/us-anywhere-status"
fi
