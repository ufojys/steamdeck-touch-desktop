#!/bin/bash
# 터치 유리 (직접 만든 KWin 효과, glass/src).  glass.sh on | off | toggle | status | login | confirm | set
# KWin 효과 플러그인은 로그인할 때만 불러올 수 있어서 on 뒤에는 로그아웃했다가 다시 들어와야 합니다.
if [ -f /run/.containerenv ]; then exec distrobox-host-exec bash "$(realpath "$0")" "$@"; fi
G=$(dirname "$(realpath "${BASH_SOURCE[0]}")"); STATE=~/touch-desktop-backup/glass-state
ENV=~/.config/plasma-workspace/env/touch-desktop-glass.sh; AUTO=~/.config/autostart/touch-desktop-glass.desktop
THEME=~/.local/share/plasma/desktoptheme/touch-glass
kw() { kwriteconfig6 --file kwinrc --group "$1" --key "$2" "${@:3}"; }
fits() { kwin_wayland --version 2>/dev/null | grep -q " $(cat "$G/kwin-version")\$"; }
# 최근 7일 안에 유리를 켠 채 두 번 죽었거나 두 번 이어서 켜지 못했으면 다시 켤 때까지 원래 화면으로
bad() { [ "$(awk -v t=$(($(date +%s) - 604800)) '$1 > t' $STATE/crashes 2>/dev/null | wc -l)" -ge 2 ]; }
fx() { qdbus6 org.kde.KWin /Effects "$@" 2>/dev/null; }
use() {      # 유리(glass) 또는 원래(plain) 모습
  if [ "$1" = glass ]; then kw Plugins touchglassEnabled --type bool true; kw Plugins blurEnabled --type bool false; kwriteconfig6 --file plasmarc --group Theme --key name touch-glass
  else
    kw Plugins touchglassEnabled --delete; b=$(cat $STATE/blur 2>/dev/null); if [ -n "$b" ]; then kw Plugins blurEnabled --type bool "$b"; else kw Plugins blurEnabled --delete; fi
    t=$(cat $STATE/theme 2>/dev/null); if [ -n "$t" ]; then kwriteconfig6 --file plasmarc --group Theme --key name "$t"; else kwriteconfig6 --file plasmarc --group Theme --key name --delete; fi
  fi
}
case $1 in
  on)
    fits || { echo "이 스팀OS의 KWin은 $(kwin_wayland --version | awk '{print $NF}')인데 유리 효과는 $(cat "$G/kwin-version")용입니다. 받은 폴더의 glass/build.sh로 다시 빌드해 주세요."; exit 1; }
    if [ ! -d $STATE ]; then mkdir -p $STATE; kreadconfig6 --file plasmarc --group Theme --key name > $STATE/theme; kreadconfig6 --file kwinrc --group Plugins --key blurEnabled > $STATE/blur; fi
    rm -rf $STATE/pending $STATE/failed $STATE/crashes; python3 -I "$G/theme.py" $THEME
    mkdir -p "$(dirname $ENV)" "$(dirname $AUTO)"; echo "p=\$(bash '$G/glass.sh' login); [ -n \"\$p\" ] && export QT_PLUGIN_PATH=\"\$p\${QT_PLUGIN_PATH:+:\$QT_PLUGIN_PATH}\"; unset p" > $ENV
    printf '[Desktop Entry]\nType=Application\nName=Touch Glass check\nExec=/bin/bash "%s" confirm\nOnlyShowIn=KDE;\nNoDisplay=true\n' "$G/glass.sh" > $AUTO
    echo "로그아웃했다가 다시 들어오면 유리가 적용됩니다." ;;
  off)
    [ -d $STATE ] || { echo "유리 효과가 켜져 있지 않습니다."; exit 0; }
    systemctl --user stop touch-keyboard.service 2>/dev/null      # 유리 모양으로 떠 있는 키보드는 닫음 (다시 열면 원래 모양)
    use plain; fx unloadEffect touchglass; [ "$(cat $STATE/blur)" = false ] || fx loadEffect blur >/dev/null
    rm -f $ENV $AUTO; rm -rf $STATE
    sed -i '/^\[Effect-touchglass\]$/,/^$/d' ~/.config/kwinrc
    qdbus6 org.kde.KWin /KWin reconfigure; [ "$2" = quiet ] || systemctl --user restart plasma-plasmashell.service      # 테마와 메뉴를 새로 읽게
    echo "유리 효과를 껐습니다. 바로 원래 화면입니다." ;;
  crashed)   # 유리를 켠 채 KWin이 죽었을 때 효과가 실행함: 다음 로그인까지 원래 화면으로
    [ -d $STATE ] || exit 0
    date +%s >> $STATE/crashes; rm -f $STATE/pending
    use plain; systemctl --user stop touch-keyboard.service 2>/dev/null; sleep 4; fx unloadEffect touchglass >/dev/null; [ "$(cat $STATE/blur)" = false ] || fx loadEffect blur >/dev/null
    systemctl --user restart plasma-plasmashell.service
    # 스팀도 함께 꺼지는데, X 버튼으로 키보드를 여는 데 필요함
    if [ -x /usr/bin/steam ] && ! pgrep -x steam >/dev/null; then systemd-run --user --quiet --collect --slice=app.slice /usr/bin/steam -silent; fi
    kdialog --title "유리 효과" --passivepopup "화면이 갑자기 다시 시작되어 유리 효과를 껐습니다. $(bad && echo "두 번째라서 꺼진 채로 둡니다. 시작 메뉴 > 시스템 > 유리 효과 켜기/끄기로 다시 켤 수 있습니다." || echo "다음에 로그인하면 다시 켜집니다.")" 15 ;;
  login)     # 로그인할 때 KWin보다 먼저 실행됨. 지난번에 끝까지 켜지지 못했으면(pending이 남음) 원래 모습으로
    rm -f "$XDG_RUNTIME_DIR/touchglass.pid"
    if [ -d $STATE ] && [ ! -e $STATE/pending ] && ! bad && fits; then touch $STATE/pending; use glass; echo "$G/plugins"
    elif [ -d $STATE ]; then use plain; [ -e $STATE/pending ] && date +%s >> $STATE/crashes; rm -f $STATE/pending; touch $STATE/failed; fi ;;
  confirm)   # 로그인 뒤 화면이 잘 떴으면 확인 표시를 지움
    sleep 15
    if [ -e $STATE/failed ]; then rm -f $STATE/failed; kdialog --title "유리 효과" --passivepopup "유리 효과를 켜지 못해 원래 화면으로 시작했습니다." 15
    elif [ "$(fx isEffectLoaded touchglass)" = true ]; then rm -f $STATE/pending; fi ;;
  set)       # 성질 바꾸기: glass.sh set Refraction=44 Dispersion=0.05 ...  (값 없이 이름만 쓰면 기본값으로)
    for v in "${@:2}"; do case $v in *=*) kw Effect-touchglass "${v%%=*}" -- "${v#*=}" ;; *) kw Effect-touchglass "$v" --delete ;; esac; done
    qdbus6 org.kde.KWin /Effects reconfigureEffect touchglass ;;
  toggle)    # 시작 메뉴의 "유리 효과 켜기/끄기"
    if [ -d $STATE ] && [ "$(fx isEffectLoaded touchglass)" != true ]; then      # 켜 두었지만 지금은 원래 화면 (다시 로그인하기 전이거나 문제가 생겨 꺼진 상태)
      kdialog --title "유리 효과" --yesnocancel "유리 효과가 지금은 보이지 않는 상태입니다.\n다시 로그인할 때 켤까요? (아니요: 완전히 끄기)"
      case $? in 0) kdialog --title "유리 효과" --msgbox "$(bash "$G/glass.sh" on 2>&1)" ;; 1) kdialog --title "유리 효과" --passivepopup "$(bash "$G/glass.sh" off)" 8 ;; esac
    elif [ -d $STATE ]; then kdialog --title "유리 효과" --yesno "유리 효과를 끄고 원래 화면으로 되돌릴까요?" && kdialog --title "유리 효과" --passivepopup "$(bash "$G/glass.sh" off)" 8
    else kdialog --title "유리 효과" --msgbox "$(bash "$G/glass.sh" on 2>&1)"; fi ;;
  status) qdbus6 org.kde.KWin /Effects isEffectLoaded touchglass ;;
  *) echo "on | off | toggle | status | set 이름=값" ;;
esac
