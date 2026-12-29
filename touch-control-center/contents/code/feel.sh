#!/bin/bash
# 아이패드 같은 스크롤 느낌: 앱 서랍과 Chrome에 적용(install)하거나 되돌림(remove)
C=~/.var/app/com.google.Chrome/config/chrome-flags.conf; L=--enable-features=ElasticOverscroll
case "$1" in
install)
  python3 -I "$(dirname "$0")/drawer.py"
  if [ -d "${C%/*}" ] && ! grep -qs -- --enable-features "$C"; then echo "$L" >> "$C"; fi ;;
remove)     # 앱 서랍은 통째로 삭제되므로 Chrome만
  if [ -f "$C" ]; then sed -i "/^$L\$/d" "$C"; [ -s "$C" ] || rm -f "$C"; fi ;;
esac
