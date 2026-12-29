#!/bin/bash
# STEAM + X 를 터치 키보드에 연결/해제.  steamx.sh install | remove
HERE=$(dirname "$(realpath "$0")"); ID=touch-keyboard-redirect
DST=~/.local/share/kwin/scripts/$ID; UNIT=~/.config/systemd/user/touch-keyboard-toggle.service
qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript $ID >/dev/null
rm -rf "$DST"; rm -f "$UNIT"
if [ "$1" = install ]; then
  mkdir -p "$(dirname "$DST")" "$(dirname "$UNIT")"; cp -r "$HERE/kwin-script" "$DST"
  cat > "$UNIT" <<U
[Unit]
Description=Toggle the touch keyboard
[Service]
Type=oneshot
ExecStart=/bin/bash "$HERE/toggle.sh" steam
U
  kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled --type bool true
else
  kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled --delete
  rmdir ~/.local/share/kwin/scripts 2>/dev/null
fi
# 앱이 입력 칸의 글을 알려 주도록 접근성을 켭니다 (입력 상자에 기존 글을 보여 주는 데 필요).
gsettings set org.gnome.desktop.interface toolkit-accessibility $([ "$1" = install ] && echo true || echo false)
systemctl --user daemon-reload
qdbus6 org.kde.KWin /KWin reconfigure
[ "$1" = install ] && { sleep 1; qdbus6 org.kde.KWin /Scripting org.kde.kwin.Scripting.start; }
exit 0
