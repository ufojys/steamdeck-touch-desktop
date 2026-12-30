#!/bin/bash
# 제어 센터가 열리고 닫히는 움직임 (KWin 효과).  motion.sh install | remove
HERE=$(dirname "$(realpath "$0")"); ID=touch-popup-motion; DST=~/.local/share/kwin/effects/$ID
# 같은 것이 이미 켜져 있으면 그대로 둠
[ "$1" = install ] && diff -rq "$HERE/popup-motion" "$DST" >/dev/null 2>&1 && [ "$(qdbus6 org.kde.KWin /Effects isEffectLoaded $ID)" = true ] && exit 0
qdbus6 org.kde.KWin /Effects unloadEffect $ID >/dev/null 2>&1
rm -rf "$DST"
if [ "$1" = install ]; then
  mkdir -p "${DST%/*}"; cp -r "$HERE/popup-motion" "$DST"
  kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled --type bool true
  qdbus6 org.kde.KWin /KWin reconfigure; sleep 0.5
  # KWin은 효과 목록을 30초쯤 기억하므로, 새 효과가 보일 때까지 뒤에서 다시 시도함
  on() { [ "$(qdbus6 org.kde.KWin /Effects isEffectLoaded $ID)" = true ] || [ "$(qdbus6 org.kde.KWin /Effects loadEffect $ID)" = true ]; }
  on || { for i in $(seq 12); do sleep 5; [ -d "$DST" ] || break; on && break; done; } >/dev/null 2>&1 9>&- &
else
  kwriteconfig6 --file kwinrc --group Plugins --key ${ID}Enabled --delete
  rmdir ~/.local/share/kwin/effects 2>/dev/null; qdbus6 org.kde.KWin /KWin reconfigure
fi
exit 0
