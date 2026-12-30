#!/bin/bash
# 터치 키보드 열기/닫기.  toggle.sh [status]
U=touch-keyboard.service; STAMP=${XDG_RUNTIME_DIR:-/tmp}/touch-keyboard.stamp
# IBus에 선택된 입력 언어가 비어 있으면 한국어로 (일본어를 쓰고 닫으면 IBus가 선택을 비움)
if [ "$1" = fix-engine ]; then          # 키보드가 닫힌 뒤 (비정상 종료 포함)
    touch "$STAMP"; python3 "$(dirname "$(realpath "$0")")/pad.py" restore
    for i in 1 2 3; do E=$(ibus engine 2>/dev/null); if [ -z "$E" ] || [ "$E" = touch-ja ]; then ibus engine hangul 2>/dev/null; fi; sleep 0.25; done; exit 0
fi
# 한글을 글자 단위로 조합하게 유지. none이면 입력 칸이 바뀐 뒤 첫 글자가 ㅇㅏㄴ처럼 풀어져 들어갑니다 (물리 키보드도 해당).
fix_hangul() { S=org.freedesktop.ibus.engine.hangul; [ "$(gsettings get $S preedit-mode)" = "'none'" ] && gsettings set $S preedit-mode syllable; }
if [ "$1" = fix-hangul ]; then fix_hangul; exit 0; fi
if [ "$1" = login ]; then fix_hangul; bash "$(dirname "$(realpath "$0")")/../code/osd.sh" free; exit 0; fi      # 제어 센터가 열린 채 꺼져서 음량 표시가 꺼져 있으면 되돌림
if [ "$1" = status ]; then systemctl --user is-active $U; exit; fi
# X 버튼: 한 번 눌러도 스팀이 두 번 보낼 때가 있어, 방금 열거나 닫았으면 무시
if [ "$1" = steam ]; then
    [ -e "$STAMP" ] && [ $(( $(date +%s%3N) - $(date -r "$STAMP" +%s%3N) )) -lt 900 ] && exit 0
    touch "$STAMP"
fi
if systemctl --user -q is-active $U; then exec systemctl --user stop $U; fi
systemctl --user reset-failed $U 2>/dev/null
D=$(dirname "$(realpath "$0")")
fix_hangul
[ -n "$(ibus engine 2>/dev/null)" ] || ibus engine hangul 2>/dev/null
exec systemd-run --user --quiet --collect --unit=touch-keyboard ${TOUCH_KEYBOARD_PAD:+--setenv=TOUCH_KEYBOARD_PAD="$TOUCH_KEYBOARD_PAD"} -p ExecStopPost="/bin/bash '$D/toggle.sh' fix-engine" python3 "$D/kbd.py"
