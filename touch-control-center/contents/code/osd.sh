#!/bin/bash
# 제어 센터가 열려 있는 동안 KDE의 음량 표시를 끔.  osd.sh hold | free
# 막대에 이미 음량이 보이고, 표시가 제어 센터를 가림. 원래 값은 $M에 적어 두고 닫을 때 되돌림
M=~/touch-desktop-backup/volume-osd; F=(--file plasmaparc --group General --key VolumeOsd)
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/touch-osd.lock"; flock -w 3 9
case "$1" in
hold) [ -e "$M" ] && exit 0; v=$(kreadconfig6 "${F[@]}"); [ "$v" = false ] && exit 0      # 사용자가 꺼 둔 경우
      mkdir -p "${M%/*}"; echo "$v" > "$M"; kwriteconfig6 --notify "${F[@]}" false ;;
free) [ -e "$M" ] || exit 0; v=$(cat "$M")
      if [ -n "$v" ]; then kwriteconfig6 --notify "${F[@]}" "$v"; else kwriteconfig6 --notify "${F[@]}" --delete; fi; rm -f "$M" ;;
esac
