#!/bin/bash
# 터치용 설정, Plasma Drawer, 터치 제어 센터를 (다시) 적용합니다. 여러 번 실행해도 됩니다.
if [ -f /run/.containerenv ]; then exec distrobox-host-exec bash "$(realpath "$0")" "$@"; fi
B=~/touch-desktop-backup; F=$B/files; P=~/.local/share/plasma/plasmoids; C=$P/local.touch.controlcenter/contents
state() { python3 -I $F/state.py "$@"; }
put() { if [ -d "$P/$1" ]; then kpackagetool6 -t Plasma/Applet -u "$2"; else kpackagetool6 -t Plasma/Applet -i "$2"; fi; }
systemctl --user stop touch-keyboard.service 2>/dev/null
put p-connor.plasma-drawer $F/drawer.plasmoid && put local.touch.controlcenter $F/touch-control-center || { echo "위젯을 설치하지 못했습니다."; exit 1; }
bash $C/code/feel.sh install      # 앱 서랍을 통합 시작 메뉴로, 튕기는 스크롤 (앱 서랍, Chrome)
sleep 2; state widgets; sleep 2
systemctl --user stop plasma-plasmashell.service
state order; ok=$?
systemctl --user start plasma-plasmashell.service
[ $ok = 0 ] || exit 1
state ime
gsettings set org.freedesktop.ibus.engine.hangul preedit-mode syllable
gsettings set org.freedesktop.ibus.engine.hangul use-event-forwarding false      # 켜져 있으면 한국어에서 Shift+Enter의 Shift가 사라짐
kwriteconfig6 --notify --file kwinrc --group Wayland --key EnablePrimarySelection false      # 왼쪽 패드 누름(가운데 버튼)이 선택한 글을 붙여넣지 않게
bash $C/keyboard/steamx.sh install
bash $C/code/motion.sh install      # 제어 센터가 열리고 닫히는 움직임
sleep 4
bash $C/code/mode.sh touch
[ -f $B/desktop.json ] && [ ! -f $B/original/desktop-icons.json ] && python3 -I $C/code/desk.py apply      # 바탕화면 정리 (목록을 만들어 둔 경우, 처음 한 번만. 파일은 그대로, 숨기기만)
echo "적용 완료"
