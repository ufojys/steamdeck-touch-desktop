#!/usr/bin/env python3
"""터치 키보드 도우미: 가상 키보드 장치(uinput)를 만들고, 화면(Keyboard.qml)에서 받은 키를 보냅니다."""
import fcntl, json, os, struct, subprocess, sys, threading, time
import gi
gi.require_version("IBus", "1.0")
from gi.repository import Gio, GLib, GObject, IBus
import ja, pad

HERE = os.path.dirname(os.path.realpath(__file__))
XML = '<node><interface name="local.touch.Keyboard"><method name="Key"><arg type="i" name="code" direction="in"/><arg type="i" name="mods" direction="in"/></method><method name="UseJapanese"/><method name="UseCommit"/><method name="Recent"><arg type="s" name="add" direction="in"/><arg type="as" name="list" direction="out"/></method><method name="Candidates"><arg type="s" name="kana" direction="in"/><arg type="as" name="list" direction="out"/></method><method name="Commit"><arg type="s" name="kana" direction="in"/><arg type="s" name="text" direction="in"/><arg type="b" name="ok" direction="out"/></method><method name="Pad"><arg type="s" name="json" direction="out"/></method><method name="Tick"><arg type="s" name="side" direction="in"/><arg type="b" name="strong" direction="in"/></method><method name="Caret"><arg type="i" name="from" direction="in"/><arg type="i" name="to" direction="in"/><arg type="b" name="composing" direction="in"/></method><method name="State"><arg type="s" name="json" direction="out"/></method></interface></node>'
MODS = ((1, 42), (2, 29), (4, 56))  # Shift, Ctrl, Alt

fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
io = lambda n, size, d: (d << 30) | (size << 16) | (ord("U") << 8) | n
fcntl.ioctl(fd, io(100, 4, 1), 1)
for k in range(1, 112):
    fcntl.ioctl(fd, io(101, 4, 1), k)
fcntl.ioctl(fd, io(3, 92, 1), struct.pack("HHHH80sI", 3, 0x1209, 0x7463, 1, b"Touch Keyboard", 0))
fcntl.ioctl(fd, io(1, 0, 0))

def emit(code, value):
    os.write(fd, struct.pack("llHHi", 0, 0, 1, code, value) + struct.pack("llHHi", 0, 0, 0, 0, 0))

def key(code, mods):
    if not 1 <= code < 112:
        return
    held = [k for bit, k in MODS if mods & bit]
    for k in held: emit(k, 1)
    emit(code, 1); emit(code, 0)
    for k in reversed(held): emit(k, 0)

def on_call(conn, sender, path, iface, method, params, inv):
    if method == "UseCommit":
        inv.return_value(None) if use_japanese(False) else inv.return_dbus_error("local.touch.Error", "Text input is not available")
    elif method == "Recent":
        inv.return_value(GLib.Variant("(as)", (recent(params.unpack()[0]),)))
    elif method == "State":
        inv.return_value(GLib.Variant("(s)", (state,)))
    elif method == "UseJapanese":
        ok = use_japanese(); inv.return_value(None) if ok else inv.return_dbus_error("local.touch.Error", "Japanese input is not available")
    elif method == "Candidates":
        try: c = load_japanese().candidates(params.unpack()[0])
        except Exception as x: print("ja:", x, file=sys.stderr); c = []
        inv.return_value(GLib.Variant("(as)", (c,)))
    elif method == "Commit":
        kana, text = params.unpack(); reader_pause()
        pending.append((time.monotonic() + 1.5, kana, text, inv))
        if not flush_commits(): GLib.timeout_add(30, lambda: not flush_commits())
    elif method == "Pad":           # 패드 상태가 바뀔 때까지 기다렸다가 답함
        waiting.append(inv)
        if pads.dirty: pad_flush()
    elif method == "Caret":
        Caret(*params.unpack(), inv)
    elif method == "Tick":
        pads.tick(*params.unpack()); inv.return_value(None)
    else:
        reader_pause(); key(*params.unpack()); inv.return_value(None)

# ---------- 일본어 ----------
# 고른 한자/가나를 앱에 그대로 넣기 위한 작은 IBus 엔진. 일반 키는 건드리지 않고 통과시킵니다.
class Engine(IBus.Engine):
    __gtype_name__ = "TouchJapaneseEngine"
    active = None
    def do_enable(self): Engine.active = self
    def do_focus_in(self): Engine.active = self
    def do_focus_out(self):
        if Engine.active is self: Engine.active = None
    def do_disable(self):
        if Engine.active is self: Engine.active = None
    def do_process_key_event(self, keyval, keycode, state): return False

japanese = None; ibus = None; factory = None
def load_japanese():
    global japanese
    if japanese is None:
        japanese = ja.Japanese()
        if not os.path.exists(ja.db_path()): subprocess.Popen([sys.executable, os.path.join(HERE, "ja.py")], stdout=subprocess.DEVNULL)
    return japanese

RECENT = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "touch-keyboard", "emoji.json")
def recent(add):
    """최근에 쓴 이모지 (최대 64개, 새것이 앞). add가 있으면 맨 앞에 넣음."""
    try: l = [x for x in json.load(open(RECENT)) if isinstance(x, str)]
    except (OSError, ValueError, TypeError): l = []
    if add:
        l = ([add] + [x for x in l if x != add])[:64]
        try:
            os.makedirs(os.path.dirname(RECENT), exist_ok=True)
            with open(RECENT, "w") as f: json.dump(l, f, ensure_ascii=False)
        except OSError as x: print("emoji:", x, file=sys.stderr)
    return l

def use_japanese(load=True):
    """엔진을 IBus에 등록하고 선택합니다. 처음 쓸 때 한 번만 준비합니다."""
    global ibus, factory
    if load: load_japanese()
    if ibus is None or not ibus.is_connected():
        IBus.init(); ibus = IBus.Bus()
        if not ibus.is_connected(): ibus = None; return False
        factory = IBus.Factory.new(ibus.get_connection())
        factory.add_engine("touch-ja", GObject.type_from_name("TouchJapaneseEngine"))
        c = IBus.Component.new("local.touch.Japanese", "Touch keyboard Japanese", "1.0", "MIT", "", "", "", "")
        c.add_engine(IBus.EngineDesc.new("touch-ja", "日本語 (터치 키보드)", "", "ja", "MIT", "", "", "default"))
        ibus.register_component(c)
    ibus.set_global_engine_async("touch-ja", -1, None, None)
    return True

pending = []
def flush_commits():
    """고른 말을 순서대로 앱에 넣습니다. 언어를 막 바꿨으면 엔진이 준비될 때까지 잠깐 기다립니다. 다 끝나면 True."""
    while pending:
        until, kana, text, inv = pending[0]
        e = Engine.active
        if e is None and time.monotonic() < until: return False
        pending.pop(0)
        if e is not None:
            e.commit_text(IBus.Text.new_from_string(text))
            if japanese and kana: japanese.used(kana, text)
        inv.return_value(GLib.Variant("(b)", (e is not None,)))
    return True

def leave_japanese():
    if ibus is not None and ibus.is_connected():
        e = ibus.get_global_engine()
        if e is None or e.get_name() == "touch-ja": ibus.set_global_engine("hangul")

# ---------- 입력 칸 읽기 (axwatch.py) ----------
# Chrome/Electron/GTK에서는 계속 켜 두고, Qt 앱에서는 입력이 멈췄을 때만 잠깐 실행합니다.
state = '{"t": null}'; serial = 0
ax = None; oneshot = True; last_key = 0.0; last_read = 0.0

def reader_start():
    global ax, last_read
    last_read = time.monotonic()
    ax = subprocess.Popen([sys.executable, os.path.join(HERE, "axwatch.py")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
    GLib.io_add_watch(ax.stdout, GLib.IO_IN | GLib.IO_HUP, on_state, ax)

def reader_stop():
    global ax
    if ax is not None:
        ax.kill(); ax.wait(); ax = None

def on_state(src, cond, proc):
    global state, serial, oneshot, ax
    line = src.readline()
    if not line:
        if proc is ax: ax.wait(); ax = None
        return False
    if proc is not ax: return False
    d = json.loads(line)
    if "moved" in d:
        if Caret.now: Caret.now.answer(d["moved"])
        return True
    serial += 1; d["n"] = serial
    oneshot = d.get("k") in (None, "Qt")
    state = json.dumps(d, ensure_ascii=False)
    return True

def reader_pause():
    """키를 보내기 전에, Qt 앱이면 접근성 연결을 끊습니다."""
    global last_key
    last_key = time.monotonic()
    if oneshot: reader_stop()

def reader_tick():
    now = time.monotonic()
    if ax is None and now - last_key > 0.8 and (last_key > last_read or now - last_read > 3): reader_start()
    return True

class Caret:
    """앱의 커서 옮기기. 접근성으로 바로 옮기고, 안 되면 화살표 키를 그만큼 보냅니다. 끝나면 답해서 다음 키가 순서대로 나갑니다."""
    now = None
    def __init__(self, a, b, composing, inv):
        self.a, self.b, self.inv = a, b, inv; self.asked = False
        reader_pause()
        if composing: key(105, 0); self.a -= 1          # 왼쪽 화살표로 조합 중인 글자를 확정
        GLib.timeout_add(90 if composing else 1, self.ask)
    def ask(self):
        if ax is not None and not oneshot:
            try: ax.stdin.write("%d\n" % self.b); ax.stdin.flush(); Caret.now = self; self.asked = True; GLib.timeout_add(900, lambda: self.answer(False) and False); return False
            except OSError: pass
        self.asked = True; self.answer(False); return False
    def answer(self, ok):
        if not self.asked: return
        self.asked = False
        if Caret.now is self: Caret.now = None
        self.left = 0 if ok else self.b - self.a
        if self.step(): GLib.timeout_add(8, self.step)
    def step(self):
        for _ in range(min(8, abs(self.left))): key(106 if self.left > 0 else 105, 0); self.left -= 1 if self.left > 0 else -1
        if self.left: return True
        self.inv.return_value(None); return False

# ---------- 트랙패드 (pad.py) ----------
waiting = []
def pad_flush():
    if waiting:
        m = GLib.Variant("(s)", (pads.take(),))
        while waiting: waiting.pop().return_value(m)

pads = pad.Pad(pad_flush)
def pad_ready(src, cond):
    if pads.read(): return True
    pads.close(); GLib.timeout_add(2000, pad_open)      # 절전 등으로 장치가 사라지면 다시 찾음
    return False

def pad_open():
    if pads.open():
        GLib.unix_fd_add_full(GLib.PRIORITY_DEFAULT, pads.fd, GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, pad_ready)
        return False
    return True

loop = GLib.MainLoop()
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
bus.register_object("/Keyboard", Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], on_call, None, None)
Gio.bus_own_name_on_connection(bus, "local.touch.Keyboard", Gio.BusNameOwnerFlags.NONE, None, lambda *a: loop.quit())
def glass_on():      # 키보드에도 유리를 그려 주는 효과가 켜져 있는지 KWin에 물어봄
    try: return bus.call_sync("org.kde.KWin", "/Effects", "org.kde.kwin.Effects", "supportInformation", GLib.Variant("(s)", ("touchglass",)), None, 0, 500, None).unpack()[0].find("keyboard: true") >= 0
    except GLib.Error: return False
ui = subprocess.Popen(["qml6", "-a", "widget", os.path.join(HERE, "Keyboard.qml")] + (["--", "glass"] if glass_on() else []))
reader_start(); GLib.timeout_add(200, reader_tick)
GLib.child_watch_add(GLib.PRIORITY_DEFAULT, ui.pid, lambda *a: loop.quit())
GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, 15, lambda *a: loop.quit())
pad_open()
if pads.fd is not None: threading.Thread(target=pad.capture, daemon=True).start()
try:
    loop.run()
finally:
    leave_japanese()
    ui.poll() is None and ui.terminate()
    reader_stop()
    fcntl.ioctl(fd, io(2, 0, 0))
