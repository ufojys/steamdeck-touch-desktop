#!/bin/bash
# 스팀덱 터치 데스크톱 설치 / 업데이트.  bash install.sh
# 시스템 파일은 건드리지 않고 홈 폴더에만 설치합니다 (관리자 비밀번호 필요 없음).
if [ -f /run/.containerenv ]; then exec distrobox-host-exec bash "$(realpath "$0")" "$@"; fi
cd "$(dirname "$(realpath "$0")")" || exit 1
stop() { echo "설치를 멈췄습니다: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] && stop "sudo 없이 실행해 주세요."
for c in kpackagetool6 qdbus6 kreadconfig6 kwriteconfig6 kscreen-doctor gsettings ibus python3 qml6 kdialog; do command -v $c >/dev/null || miss="$miss $c"; done
[ -n "$miss" ] && stop "필요한 프로그램이 없습니다:$miss (스팀OS를 최신으로 업데이트해 주세요)"
python3 -I -c 'import gi; gi.require_version("IBus","1.0"); gi.require_version("Atspi","2.0"); from gi.repository import IBus, Atspi' 2>/dev/null || stop "파이썬의 IBus/Atspi 모듈이 없습니다."
[ -d /usr/lib/qt6/qml/org/kde/layershell ] || stop "layer-shell-qt가 없습니다."
[ -f /usr/share/ibus/component/hangul.xml ] || stop "한글 입력기(ibus-hangul)가 없습니다."
qdbus6 org.kde.plasmashell /PlasmaShell >/dev/null 2>&1 || stop "데스크톱 모드에서 Konsole을 열고 실행해 주세요."
[ "$XDG_SESSION_TYPE" = x11 ] && stop "Wayland 데스크톱에서만 동작합니다."

B=~/touch-desktop-backup; first=; [ -d $B/original ] || first=1
mkdir -p $B/original $B/files
if [ -n "$first" ]; then for f in kwinrc kdeglobals plasmashellrc plasma-org.kde.plasma.desktop-appletsrc kwinoutputconfig.json; do cp -n ~/.config/$f $B/original/ 2>/dev/null; done; fi
rm -rf $B/files/touch-control-center; cp -r touch-control-center $B/files/
cp third_party/plasma-drawer-2.0.2.plasmoid $B/files/drawer.plasmoid
rm -rf $B/files/glass; mkdir -p $B/files/glass; cp -r glass/{glass.sh,theme.py,kwin-version,plugins} $B/files/glass/
cp scripts/state.py $B/files/; cp scripts/apply.sh scripts/restore.sh $B/; chmod +x $B/*.sh
# 이미 터치용으로 바뀐 상태에서는 지금 설정을 "원래 설정"으로 기억하지 않음
[ -d ~/.local/share/plasma/plasmoids/local.touch.controlcenter ] || python3 -I $B/files/state.py save || stop "지금 설정을 저장하지 못했습니다."

icon="[Desktop Entry]
Type=Application
Name=Restore Original Desktop
Name[ko]=처음 상태로 되돌리기
Icon=preferences-system-backup
Exec=/bin/bash \"$B/restore.sh\"
Terminal=false
Categories=System;"
mkdir -p ~/.local/share/applications; echo "$icon" > ~/.local/share/applications/touch-desktop-restore.desktop
echo "[Desktop Entry]
Type=Application
Name=Glass On/Off
Name[ko]=유리 효과 켜기/끄기
Icon=preferences-desktop-effects
Exec=/bin/bash \"$B/files/glass/glass.sh\" toggle
Terminal=false
Categories=System;" > ~/.local/share/applications/touch-desktop-glass.desktop
D=$(xdg-user-dir DESKTOP 2>/dev/null); [ -n "$first" ] && [ -d "$D" ] && { echo "$icon" > "$D/restore-original-desktop.desktop"; chmod +x "$D/restore-original-desktop.desktop"; }

bash $B/apply.sh || stop "적용하지 못했습니다. 되돌리려면: bash ~/touch-desktop-backup/restore.sh"
[ -f $B/relogin ] && { rm -f $B/relogin; echo "한국어 입력기를 새로 켰습니다. 로그아웃했다가 다시 들어오면 모든 앱에서 한국어를 쓸 수 있습니다."; }
echo "끝났습니다. 되돌리려면 시작 메뉴 > 시스템 > 처음 상태로 되돌리기"
