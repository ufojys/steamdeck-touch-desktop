#!/bin/bash
# 바꾼 설정과 추가한 위젯을 설치 전 상태로 되돌립니다. original/ 은 변경 전 파일 사본입니다.
# 확인 창 없이 실행: restore.sh --yes
if [ -f /run/.containerenv ]; then exec distrobox-host-exec bash "$(realpath "$0")" "$@"; fi
if [ "$1" != "--yes" ]; then
  kdialog --title "처음 상태로 되돌리기" --warningcontinuecancel "터치용 화면 설정을 처음 상태로 되돌리고 Plasma Drawer와 터치 제어 센터를 삭제합니다.
파일이나 다른 앱은 지워지지 않습니다. 계속할까요?" || exit 0
fi
B=~/touch-desktop-backup; F=$B/files; P=~/.local/share/plasma/plasmoids; C=$P/local.touch.controlcenter/contents
state() { python3 -I $F/state.py "$@"; }
want=$(state get scale 1); had=$(state get hadDrawer False)
systemctl --user stop touch-keyboard.service 2>/dev/null
[ -f $C/code/feel.sh ] && bash $C/code/feel.sh remove
[ -f $C/keyboard/steamx.sh ] && bash $C/keyboard/steamx.sh remove
[ -f $C/code/motion.sh ] && bash $C/code/motion.sh remove
[ -f $C/code/osd.sh ] && bash $C/code/osd.sh free
rm -rf "$HOME/.cache/touch-keyboard"   # 일본어 후보 색인과 키보드 설정
[ -f $F/glass/glass.sh ] && bash $F/glass/glass.sh off quiet
state restore
sleep 1
[ -f $C/code/desk.py ] && [ -f $B/original/desktop-icons.json ] && { python3 -I $C/code/desk.py remove; sleep 1; }      # 바탕화면 아이콘 배치
[ -d $P/local.touch.controlcenter ] && kpackagetool6 -t Plasma/Applet -r local.touch.controlcenter
if [ "$had" = True ]; then kpackagetool6 -t Plasma/Applet -u $F/drawer.plasmoid      # 원래 쓰던 앱 서랍은 고치기 전 모습으로
elif [ -d $P/p-connor.plasma-drawer ]; then kpackagetool6 -t Plasma/Applet -r p-connor.plasma-drawer; fi
qdbus6 org.kde.KWin /KWin reconfigure
qdbus6 org.kde.KWin /Effects reconfigureEffect overview
out=$(kscreen-doctor -o | sed 's/\x1b\[[0-9;]*m//g' | grep -oE 'eDP-[0-9]+' | head -1)
[ -n "$out" ] && kscreen-doctor output.$out.scale.$want
sleep 1
# 숨겨 둔 기존 시계와 트레이가 다시 나타나도록 패널을 다시 띄웁니다.
systemctl --user restart plasma-plasmashell.service
if [ ! -d $P/local.touch.controlcenter ] && { [ "$had" = True ] || [ ! -d $P/p-connor.plasma-drawer ]; }; then
  msg="처음 상태로 되돌렸습니다."; mv -f $B/original/settings.json $B/original/settings.used.json 2>/dev/null      # 다시 설치하면 그때 설정을 새로 기억함
  rm -f ~/.local/share/applications/touch-desktop-{restore,glass}.desktop
else msg="일부 항목을 되돌리지 못했습니다."; fi
echo "$msg"; [ "$1" = "--yes" ] || kdialog --title "처음 상태로 되돌리기" --msgbox "$msg"
