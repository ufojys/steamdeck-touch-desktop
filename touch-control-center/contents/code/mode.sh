#!/bin/bash
# 사용법: mode.sh touch | desktop | toggle | status
# touch: 터치용 화면   desktop: 키보드·마우스용 (원래 설정)
cur() { [ "$(kreadconfig6 --file kwinrc --group Input --key TabletMode)" = on ] && echo touch || echo desktop; }
[ "$1" = status ] && { cur; exit; }
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/touch-mode.lock"; flock -n 9 || exit 0
want=$1; [ "$want" = toggle ] && { [ "$(cur)" = touch ] && want=desktop || want=touch; }
set_key() { kwriteconfig6 --notify --file "$1" --group "$2" --key "$3" "${@:4}"; }
case $want in
  touch)
    scale=1.25 height=60 spacing=3
    set_key kwinrc Input TabletMode on
    set_key kwinrc TouchEdges Right ShowDesktop
    set_key kwinrc Effect-overview TouchBorderActivate 6
    set_key kdeglobals KDE SingleClick --type bool true
    set_key breezerc Windeco ButtonSize ButtonLarge ;;
  desktop)
    S=~/touch-desktop-backup/files/state.py      # 설치 전에 쓰던 값
    scale=$(python3 -I $S get scale 1) height=$(python3 -I $S get height 50) spacing=$(python3 -I $S get spacing 1)
    set_key kwinrc Input TabletMode --delete
    set_key kwinrc TouchEdges Right --delete
    set_key kwinrc Effect-overview TouchBorderActivate --delete
    set_key kdeglobals KDE SingleClick --delete
    set_key breezerc Windeco ButtonSize --delete ;;
  *) echo "touch | desktop | toggle | status"; exit 1 ;;
esac
qdbus6 org.kde.KWin /KWin reconfigure
qdbus6 org.kde.KWin /Effects reconfigureEffect overview
unset QT_QPA_PLATFORM
out=$(timeout 10 kscreen-doctor -o | sed 's/\x1b\[[0-9;]*m//g' | grep -oE 'eDP-[0-9]+' | head -1)      # 덱의 내장 화면
[ -n "$out" ] && timeout 10 kscreen-doctor output.$out.scale.$scale
sleep 1
qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "panels().forEach(function(p){ if (p.widgets('local.touch.controlcenter').length == 0) return; p.height = $height; p.widgets('org.kde.plasma.icontasks').forEach(function(w){ w.currentConfigGroup = ['General']; w.writeConfig('iconSpacing', $spacing); w.reloadConfig(); }); });"
