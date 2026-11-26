#!/bin/sh
# us-ime-anywhere のアンインストーラ。install.sh が入れたものを外す。
# 入力ソースの有効リスト(com.apple.HIToolbox)は自動では戻さない(README「アンインストール」参照)。

set -u

NS=io.github.marginalgains.us-ime-anywhere
DEST="$HOME/.local/share/us-ime-anywhere"
LA_DIR="$HOME/Library/LaunchAgents"
KL="$HOME/Library/Keyboard Layouts/USAnywhere.keylayout"
GUI="gui/$(id -u)"

for role in imeswitch select; do
    launchctl bootout "$GUI/$NS.$role" 2>/dev/null && echo "停止: $NS.$role"
    rm -f "$LA_DIR/$NS.$role.plist"
done

if [ -f "$DEST/layout-installed" ] && [ -f "$KL" ]; then
    rm -f "$KL" && echo "削除: $KL"
fi

# ことえりのローマ字レイアウトを install 前の値に戻す
k=$(defaults read com.apple.inputmethod.Kotoeri JIMPrefRomajiKeyboardLayoutKey 2>/dev/null || true)
if [ -f "$DEST/layout-installed" ] && [ -f "$DEST/backup/kotoeri-romaji-layout.txt" ] && [ "$k" = com.apple.keylayout.Australian ]; then
    orig=$(cat "$DEST/backup/kotoeri-romaji-layout.txt")
    if [ -n "$orig" ] && [ "$orig" != com.apple.keylayout.Australian ]; then
        defaults write com.apple.inputmethod.Kotoeri JIMPrefRomajiKeyboardLayoutKey -string "$orig"
        echo "ことえりのローマ字レイアウトを戻した: $orig"
    elif [ -z "$orig" ]; then
        defaults delete com.apple.inputmethod.Kotoeri JIMPrefRomajiKeyboardLayoutKey 2>/dev/null
        echo "ことえりのローマ字レイアウト設定を削除した(既定に戻る)"
    fi
fi
rm -f "$DEST/layout-installed"

rm -rf "$DEST/bin" "$DEST/IMESwitch.app" "$DEST/log"
rmdir "$DEST" 2>/dev/null || true

cat <<EOF

残りの手作業:
  - システム設定 → プライバシーとセキュリティ → アクセシビリティ から IMESwitch を外す
  - システム設定 → キーボード → 入力ソース に ABC など使いたい英字レイアウトを追加する
  - 入力ソース設定を install 前に戻したい場合(ログアウト→ログインで反映):
      defaults import com.apple.HIToolbox "$DEST/backup/HIToolbox.before-install.plist"
    控え($DEST/backup)は残してある。不要になったら削除してよい
EOF
