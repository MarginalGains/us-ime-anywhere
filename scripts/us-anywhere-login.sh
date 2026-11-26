#!/bin/sh
# ログイン時に US (Anywhere) を入力ソースとして選択し直す(LaunchAgent から呼ばれる)。
# ログイン直後は ~/Library/Keyboard Layouts のカスタムレイアウトがまだ TIS に
# 登録されておらず、選択が別の入力ソースへフォールバックすることがあるため。
#
# ことえりは com.apple.keylayout.* 以外のレイアウトIDを受け付けず ABC に書き戻すため、
# ローマ字入力時のレイアウトには Australian を使う。これは全キーボードタイプで
# US(ANSI) と同一に解決される Apple 製レイアウト(JIS専用キー93/94を除き一致)。

BIN_DIR="$HOME/.local/share/us-ime-anywhere/bin"
kotoeri=com.apple.keylayout.Australian

"$BIN_DIR/select-usanywhere"

got=$(defaults read com.apple.inputmethod.Kotoeri JIMPrefRomajiKeyboardLayoutKey 2>/dev/null)
if [ "$got" != "$kotoeri" ]; then
    defaults write com.apple.inputmethod.Kotoeri JIMPrefRomajiKeyboardLayoutKey -string "$kotoeri"
    echo "ことえりのローマ字レイアウトを設定しました (${got:-未設定} -> $kotoeri)"
fi
