# 스팀덱 터치 데스크톱

스팀덱의 데스크톱 모드(KDE Plasma)를 아이패드처럼 손가락으로 쓰기 좋게 바꿉니다.
시스템 파일은 건드리지 않고 홈 폴더에만 설치하며, 언제든 처음 상태로 되돌릴 수 있습니다.

*Touch-friendly desktop mode for the Steam Deck: a unified full-screen start menu, a control center, and a Korean/English/Japanese on-screen keyboard with dual-trackpad typing. The interface is in Korean.*

![설치 직후의 바탕화면](docs/desktop.png)
![화면 키보드](docs/keyboard.png)

## 설치

데스크톱 모드에서 **Konsole**을 열고 아래를 붙여넣습니다. 관리자 비밀번호는 필요 없습니다.

```bash
git clone https://github.com/ufojys/steamdeck-touch-desktop.git ~/steamdeck-touch-desktop && bash ~/steamdeck-touch-desktop/install.sh
```

"한국어 입력기를 새로 켰습니다"라고 나오면 로그아웃했다가 다시 들어오세요.

**업데이트**

```bash
git -C ~/steamdeck-touch-desktop pull && bash ~/steamdeck-touch-desktop/install.sh
```

**되돌리기:** 바탕화면이나 시작 메뉴의 **처음 상태로 되돌리기**를 누르거나

```bash
bash ~/touch-desktop-backup/restore.sh
```

설치 전의 배율, 작업 표시줄, 입력기 설정을 기억해 두었다가 그대로 돌려놓습니다.

## 들어 있는 것

- **통합 시작 메뉴:** 왼쪽은 분류, 오른쪽은 큰 앱 아이콘. 길게 누르면 책갈피 추가 등의 메뉴. 열려 있어도 작업 표시줄이 보입니다.
- **제어 센터:** 시계를 누르면 와이파이, 블루투스, 밝기, 음량, 백그라운드 앱, 달력이 열립니다. 터치 모드와 마우스 모드를 바꾸는 버튼도 있습니다.
- **작업 표시줄:** 둥근 네모 아이콘(배경은 아이콘 가장자리 색), 날짜와 시각, 배터리 막대와 사용 전력(W).
- **화면 키보드:** 한국어, 영어, 일본어, 이모지. **STEAM + X**로 엽니다. 입력 중인 칸의 글이 키보드 위에 보입니다.
- **스크롤:** 끝에서 튕기는 관성 스크롤 (시작 메뉴, 키보드, Flatpak판 Chrome).

### 키보드 조작

| 조작 | 동작 |
|---|---|
| 양쪽 트랙패드 | 커서로 가리키고 눌러서 입력 |
| Shift 1초 | Shift 고정 |
| Enter | 입력하고 키보드 닫기 |
| Enter 2초 | "Enter로 닫기" 켜기/끄기 |
| Shift + Enter | 줄바꿈 (키보드는 그대로) |
| Shift + 방향키 | 선택 |
| Ctrl + 방향키 | 줄의 처음/끝(좌우), 글의 처음/끝(위아래) |
| A, ☰ | Enter |
| L1 / R1, Y | 지우기 / 띄어쓰기 |
| B, X | 키보드 닫기 |
| L5 / R5 | Shift / Alt |
| ⧉ | 언어 바꾸기 |

## 필요한 것

- 스팀OS 3.9 (KDE Plasma 6.7, Wayland)에서 만들고 시험했습니다. 필요한 프로그램은 모두 스팀OS에 들어 있습니다.
- 다른 버전에서는 Plasma 내부 구조가 달라 일부 모양이 적용되지 않을 수 있습니다.

## 바탕화면 아이콘 정리 (선택)

`~/touch-desktop-backup/desktop.json`을 만들고 아래 명령을 실행하면, 적어 둔 아이콘만 크게 보이고 나머지는 숨깁니다. 파일은 옮기거나 지우지 않습니다.

```json
{"show": ["Return.desktop", "도구"], "tool": ["도구 폴더에 넣을.desktop"], "hide": ["숨길 파일"]}
```

```bash
python3 ~/.local/share/plasma/plasmoids/local.touch.controlcenter/contents/code/desk.py apply
```

## 라이선스

GPL-2.0-or-later. 시작 메뉴는 Connor Popp의 [Plasma Drawer](https://github.com/p-connor/plasma-drawer) 2.0.2(GPL-2.0-or-later)를 설치할 때 고쳐서 씁니다. 고치기 전 원본이 `third_party/`에 들어 있고, 고치는 내용은 `touch-control-center/contents/code/drawer.py`에 있습니다.
