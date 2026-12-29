#!/usr/bin/env python3
"""스팀덱 트랙패드/버튼을 터치 키보드에서 쓰기 위한 도우미. 키보드가 열려 있는 동안만 컨트롤러를 읽습니다.

스팀도 같은 패드로 마우스를 움직이므로, 그동안 스팀의 입력 배정을 스팀 화면용(769: 마우스/키를 내보내지 않음)으로
바꾸고, 닫을 때 원래 앱의 배정으로 되돌립니다.  pad.py restore: 비정상 종료 뒤 되돌리기"""
import fcntl, glob, json, os, re, struct, subprocess, sys, time

RUN = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "touch-keyboard.steam-app")
LOG = os.path.expanduser("~/.local/share/Steam/logs/controller.txt")
DESKTOP, STEAM_UI, CHORD = "413080", "769", "443510"

# ---------- 스팀 입력 배정 ----------
def steam(url):
    if subprocess.run(["pgrep", "-x", "steam"], stdout=subprocess.DEVNULL).returncode: return   # 스팀을 새로 켜지 않음
    try: subprocess.run(["steam", "steam://" + url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5)
    except (OSError, subprocess.TimeoutExpired) as x: print("steam:", x, file=sys.stderr)      # 스팀이 멈춰 있어도 나머지 되돌리기는 계속

def capture():
    prev = DESKTOP
    try:
        with open(LOG, "rb") as f:
            f.seek(max(0, os.path.getsize(LOG) - 30000)); t = f.read().decode("utf-8", "replace")
        ids = [i for i in re.findall(r"Queueing activation for controller: \d+ app: (\d+)", t) if i not in (STEAM_UI, CHORD, "0")]
        if ids: prev = ids[-1]
    except OSError: pass
    with open(RUN, "w") as f: f.write(prev)
    steam("forceinputappid/" + STEAM_UI)

def restore():
    try: prev = open(RUN).read().strip()
    except OSError: return
    if not prev.isdigit(): prev = DESKTOP
    steam("close/keyboard")    # 스팀이 자기 키보드가 아직 열린 줄 알면 다음 X 버튼에 아무 반응이 없음
    steam("forceinputappid/" + prev); steam("forceinputappid/0")      # 0(강제 해제)만으로는 배정이 바로 돌아오지 않아 먼저 원래 앱을 지정
    try: os.unlink(RUN)
    except OSError: pass

# ---------- 컨트롤러 ----------
def find():
    if os.environ.get("TOUCH_KEYBOARD_PAD"): return os.environ["TOUCH_KEYBOARD_PAD"]      # 시험용
    for h in glob.glob("/sys/class/hidraw/hidraw*"):
        try:
            if "000028DE:00001205" in open(h + "/device/uevent").read() and ":1.2/" in os.path.realpath(h + "/device"): return "/dev/" + os.path.basename(h)
        except OSError: pass
    return None

R2, L2, R1, L1, Y, B, X, A, UP, RIGHT, LEFT, DOWN, SELECT, STEAM, START, L5, R5, LCLICK, RCLICK, LTOUCH, RTOUCH = range(21)
BUTTONS = {R1: "space", L1: "back", Y: "space", B: "close", X: "close", A: "enter", UP: "up", RIGHT: "right", LEFT: "left", DOWN: "down",
           SELECT: "lang", START: "enter", L5: "shift", R5: "alt"}

FORCE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "touch-keyboard", "pad-force.json")

class Force:
    """패드를 가볍게 눌러도 눌림으로 인식. 딸깍 눌릴 때의 힘(ref)을 배워 두고, 얹고 있던 힘(base)보다
    충분히 세지면 눌림, 그 증가분이 절반쯤 빠지면 뗌으로 봅니다. 그래서 짧게 톡 누르거나 엄지를 얹은 채
    연달아 눌러도 됩니다. 배운 값이 없으면 딸깍 눌러야만 인식합니다. 저장하는 것은 힘 수치뿐입니다."""
    # 실제 손으로 잰 값(ref 약 18000): 움직일 때는 거의 0, 많아야 2000. 가볍게 누르면 3000~6000, 보통 8000 이상
    MIN, RISE = 0.13, 0.07       # ref에 대한 비율: 최소한의 힘, 얹은 힘보다 더 줘야 하는 힘
    IDLE = 0.05                  # 이보다 약하면 그냥 움직이는 중
    def __init__(self, side):
        self.side = side; self.seen = []; self.reset()
        try: self.seen = [int(v) for v in json.load(open(FORCE))[side]][-9:]
        except (OSError, ValueError, KeyError, TypeError): pass

    def reset(self): self.down = False; self.clicked = False; self.count = 0; self.base = self.peak = self.low = self.need = self.now = 0.0

    def learn(self, p):
        if p < 200: return                       # 힘 값을 주지 않는 경우
        self.seen = (self.seen + [p])[-9:]
        try:
            try: d = json.load(open(FORCE))
            except (OSError, ValueError): d = {}
            d[self.side] = self.seen; os.makedirs(os.path.dirname(FORCE), exist_ok=True)
            with open(FORCE, "w") as f: json.dump(d, f)
        except OSError: pass

    def update(self, touching, p, click):
        if not touching: self.reset(); return False
        if not self.seen: return False
        ref = sorted(self.seen)[len(self.seen) // 2]
        self.now = p
        if self.down:
            self.low = p if p >= self.peak else min(self.low, p); self.peak = max(self.peak, p)      # low: 가장 셌던 뒤의 최저점
            if click: self.clicked = True                 # 딸깍 눌린 동안은 계속 눌림
            elif p < max(ref * 0.07, self.base + (self.peak - self.base) * (0.6 if self.clicked else 0.5)):
                self.down = self.clicked = False; self.base = p; self.count = 0; self.need = self.peak * 0.2     # 세게 눌렀다 뗄 때의 흔들림은 무시
        else:
            self.base = min(p, self.base + (p - self.base) * 0.012)      # 힘을 빼면 바로, 더 얹으면 천천히(0.3초) 따라감
            self.need = 0.0 if p < ref * self.IDLE else self.need * 0.94        # 0.07초쯤이면 사라져 다음의 약한 누름을 막지 않음
            self.count = self.count + 1 if p > max(ref * self.MIN, self.base + max(ref * self.RISE, self.need)) else 0
            if click or self.count >= 2: self.down = True; self.clicked = click; self.peak = self.low = p
        return self.down

    def half(self):
        """누르려는 힘은 들어갔지만 아직 눌림은 아닌 상태"""
        return bool(self.seen) and not self.down and self.now > sorted(self.seen)[len(self.seen) // 2] * self.IDLE

class Pad:
    def __init__(self, changed):
        self.changed = changed; self.fd = None; self.prev = None; self.armed = 0; self.force = {"l": Force("l"), "r": Force("r")}; self.soft = {"l": False, "r": False}
        self.pos = {"l": None, "r": None}; self.press = {"l": False, "r": False}; self.events = []; self.dirty = False; self.sent = 0.0

    def open(self):
        path = find()
        if not path: return False
        try: self.fd = os.open(path, os.O_RDWR | os.O_NONBLOCK)
        except OSError as x: print("pad:", x, file=sys.stderr); return False
        try:                                      # 열기 전에 쌓인 입력은 버림
            while os.read(self.fd, 64): pass
        except OSError: pass
        return True

    def close(self):
        if self.fd is not None: os.close(self.fd); self.fd = None
        self.prev = None; self.armed = 0

    def read(self):
        """쌓인 보고를 모두 읽습니다. 장치가 사라지면 False."""
        try:
            for _ in range(32):
                d = os.read(self.fd, 64)
                if not d: return False
                if len(d) == 64 and d[0] == 1 and d[2] == 9: self.report(d)
        except BlockingIOError: pass
        except OSError: return False
        if self.dirty and (self.events or time.monotonic() - self.sent > 0.008): self.changed()
        return True

    def report(self, d):
        b = struct.unpack_from("<Q", d, 8)[0]; lx, ly, rx, ry = struct.unpack_from("<4h", d, 16); pl, pr = struct.unpack_from("<2H", d, 56)
        if self.prev is None: self.prev = b      # 열 때 이미 눌려 있던 버튼은 무시
        bit = lambda v, n: bool(v >> n & 1)
        for s, touch, click, trig, x, y, pf in (("l", LTOUCH, LCLICK, L2, lx, ly, pl), ("r", RTOUCH, RCLICK, R2, rx, ry, pr)):
            on = bit(b, touch) or bit(b, click)
            p = [x, -y] if on else None; q = self.pos[s]
            if (p is None) != (q is None) or (p and (abs(p[0] - q[0]) > 60 or abs(p[1] - q[1]) > 60)): self.pos[s] = p; self.dirty = True
            f = self.force[s]
            if bit(b, click) and not bit(self.prev, click): f.learn(pf)
            soft0, soft = self.soft[s], f.update(on, pf, bit(b, click)); self.soft[s] = soft
            was = self.press[s]
            fresh = any(bit(b, n) and not bit(self.prev, n) for n in (click, trig)) or (soft and not soft0)
            now = (was or (fresh and on)) and (bit(b, click) or bit(b, trig) or soft)
            if now != was: self.press[s] = now; self.events.append([s, now, self.pos[s]]); self.dirty = True
        for n, name in BUTTONS.items():
            was, now = bit(self.prev, n), bit(b, n)
            if now and not was and (n == X or not bit(b, STEAM)):        # STEAM + X도 닫기, 나머지 STEAM 조합은 스팀에 맡김
                self.armed |= 1 << n; self.events.append([name, True]); self.dirty = True
            elif was and not now and self.armed >> n & 1: self.armed &= ~(1 << n); self.events.append([name, False]); self.dirty = True
        self.prev = b

    def take(self):
        m = json.dumps({"l": self.pos["l"], "r": self.pos["r"], "e": self.events})
        self.events = []; self.dirty = False; self.sent = time.monotonic()
        return m

    def tick(self, side, strong):
        """패드를 톡 울립니다. 기기 번호는 오른쪽이 0, 왼쪽이 1입니다."""
        if self.fd is None or (not strong and self.force[side].half()): return      # 입력되지 않았는데 눌린 것처럼 느껴지지 않게
        r = struct.pack("<BBBBHHHB", 0, 0x8F, 8, 1 if side == "l" else 0, 400 if strong else 150, 0, 1, 0).ljust(65, b"\0")
        try: fcntl.ioctl(self.fd, (3 << 30) | (65 << 16) | (ord("H") << 8) | 6, r)
        except OSError: pass

if __name__ == "__main__" and sys.argv[1:] == ["restore"]: restore()
