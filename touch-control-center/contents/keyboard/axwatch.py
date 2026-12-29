#!/usr/bin/env python3
"""지금 입력 중인 칸의 글을 접근성(AT-SPI)으로 읽어 한 줄 JSON으로 내보냅니다. 키보드가 열려 있는 동안만 실행됩니다.

Qt 앱은 접근성에 연결된 채로 자동 완성 팝업이 뜨면 키를 놓치는 일이 있어(KWrite에서 확인),
한 번 읽고 바로 끝냅니다(종료 코드 3). kbd.py가 입력이 멈춘 뒤 다시 실행합니다."""
import json, os, sys, time
import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, GLib

ST, ROLE, LIMIT = Atspi.StateType, Atspi.Role, 4000
cur = None; last = None; pending = 0; seen = None; fid = 0; fails = 0

def usable(o):
    s = o.get_state_set()
    return s.contains(ST.EDITABLE) or o.get_role() in (ROLE.TERMINAL, ROLE.PASSWORD_TEXT)

def flatten(o, depth=0, m=None):
    """글과 커서 위치. 웹 편집기는 문단이 자식 객체(U+FFFC)로 들어 있어 풀어서 합칩니다.
    m을 주면 합친 글의 각 자리에 해당하는 (객체, 자리)를 채웁니다(마지막은 글의 끝)."""
    n = Atspi.Text.get_character_count(o); c = Atspi.Text.get_caret_offset(o)
    a, b = max(0, c - LIMIT), min(n, max(c, 0) + LIMIT)
    t = Atspi.Text.get_text(o, a, b) if n > 0 else ""
    c -= a
    if "\ufffc" not in t or depth > 6:
        if m is not None: m.extend((o, a + i) for i in range(len(t) + 1))
        return t, c
    out, caret, k = "", -1, Atspi.Text.get_text(o, 0, a).count("\ufffc") if a else 0
    for i, ch in enumerate(t):
        if i == c and ch != "\ufffc": caret = len(out)
        if ch != "\ufffc":
            out += ch
            if m is not None: m[len(out) - 1:] = [(o, a + i), (o, a + i + 1)]
            continue
        child = o.get_child_at_index(k); k += 1
        sub = None if m is None else []
        ct, cc = flatten(child, depth + 1, sub) if child and child.get_text_iface() else ("", -1)
        if out and not out.endswith("\n") and child and child.get_role() in (ROLE.PARAGRAPH, ROLE.SECTION, ROLE.LIST_ITEM): out += "\n"
        if i == c: caret = len(out) + max(cc, 0)
        elif i == c - 1 and c == len(t): caret = len(out) + (cc if cc > 0 else len(ct))
        if sub: m[len(out):] = sub           # 줄바꿈 자리는 앞 문단의 끝
        out += ct
    return out, caret if caret >= 0 else len(out)

def emit():
    global pending, last, cur, seen, fid, fails
    pending = 0
    msg = {"t": None}
    if cur is not None:
        try:
            role = cur.get_role(); t, c = flatten(cur)
            if role == ROLE.TERMINAL:            # 터미널은 커서가 있는 줄만
                a = t.rfind("\n", 0, max(c, 0)) + 1; e = t.find("\n", max(c, 0)); e = len(t) if e < 0 else e
                t, c = t[a:e].rstrip(), c - a
            if t.endswith("\n") and c < len(t) and t.count("\n") == 1: t = t[:-1]
            c = len(t) if c < 0 else min(c, len(t))
            if cur != seen: seen = cur; fid += 1          # 다른 칸으로 옮겼음
            msg = {"i": fid, "t": t, "c": c, "p": role == ROLE.PASSWORD_TEXT, "k": toolkit(cur)}
            fails = 0
        except Exception as x:
            print("read:", x, file=sys.stderr, flush=True)
            fails += 1
            if fails < 8: return False           # 일시적 오류: 직전 내용을 유지하고 다시 읽음
            fails = 0; cur = None; retry(3)
    s = json.dumps(msg, ensure_ascii=False)
    if s != last:
        last = s; print(s, flush=True)
    if msg.get("k") == "Qt": os._exit(3)
    return False

def move(to):
    """앱의 커서를 합친 글의 to 자리로 옮깁니다. 못 하면 False (kbd.py가 화살표 키로 대신함)."""
    try:
        if cur is None or cur.get_role() == ROLE.TERMINAL: return False
        m = []; t, c = flatten(cur, 0, m)
        if not m: return False
        to = max(0, min(to, len(m) - 1)); o, i = m[to]
        if not Atspi.Text.set_caret_offset(o, i): return False
        for _ in range(12):                      # 정말 옮겨졌는지 확인
            time.sleep(0.02)
            if flatten(cur)[1] == to: return True
    except Exception as x: print("move:", x, file=sys.stderr, flush=True)
    return False

def command(src, cond):
    d = os.read(0, 4096).decode()
    if not d: sys.exit(0)
    for l in d.split(): print(json.dumps({"moved": move(int(l))}), flush=True); soon()
    return True

def soon():
    global pending
    if not pending: pending = GLib.timeout_add(15, emit)

def toolkit(o):
    try: return o.get_application().get_toolkit_name() or ""
    except Exception: return ""

def search(o, end, depth=0, poke=False):
    if o is None or depth > 60 or time.time() > end: return None
    try:
        if o.get_state_set().contains(ST.FOCUSED) and usable(o): return o
        if poke and depth < 20: o.get_name(); o.get_attributes(); o.get_relation_set()   # Chromium은 물어봐야 웹 내용을 내보냄
        for i in range(min(o.get_child_count(), 300)):
            r = search(o.get_child_at_index(i), end, depth + 1, poke)
            if r: return r
    except Exception:
        pass
    return None

def quick(w):
    """앱에 한 번에 물어서 포커스된 입력 칸을 찾습니다. 대화가 길어 화면 요소가 수천 개여도 빠릅니다."""
    try:
        c = w.get_collection_iface()
        if c is None: return None
        ss = Atspi.StateSet.new([]); ss.add(ST.FOCUSED)
        r = Atspi.MatchRule.new(ss, Atspi.CollectionMatchType.ALL, {}, Atspi.CollectionMatchType.ALL, [], Atspi.CollectionMatchType.ALL, [], Atspi.CollectionMatchType.ALL, False)
        for o in c.get_matches(r, Atspi.CollectionSortOrder.CANONICAL, 0, True) or []:
            if usable(o): return o
    except Exception as x:
        print("quick:", x, file=sys.stderr, flush=True)
    return None

def scan(tries=3):
    """이미 입력 중이던 칸 찾기: 활성 창 안에서만."""
    global cur
    d = Atspi.get_desktop(0)
    apps = [d.get_child_at_index(i) for i in range(d.get_child_count())]
    def shell(a):
        try: return a.get_name() == "plasmashell"
        except Exception: return False
    for a in sorted((a for a in apps if a is not None), key=shell):      # 시작 메뉴의 검색 칸은 다른 앱을 다 본 뒤에
        try:
            for j in range(a.get_child_count()):
                w = a.get_child_at_index(j)
                if w and w.get_state_set().contains(ST.ACTIVE):
                    f = quick(w) or search(w, time.time() + 1.5, 0, a.get_toolkit_name() == "Chromium")
                    if f: cur = f; soon(); return False
        except Exception:
            continue
    soon()
    if tries: retry(tries)
    return False

retry_id = 0
def retry(tries):
    """창이 늦게 준비되는 앱을 위해 간격을 늘리며 몇 번만 다시 찾습니다."""
    global retry_id
    if retry_id: GLib.source_remove(retry_id)
    def go():
        global retry_id
        retry_id = 0
        if cur is None: scan(tries - 1)
        return False
    retry_id = GLib.timeout_add({3: 600, 2: 1500, 1: 3000}[tries], go)

def on_event(e):
    global cur
    try:
        if e.type.startswith("object:state-changed:focused"):
            if e.detail1: cur = e.source if usable(e.source) else None; soon()
            elif cur is not None and e.source == cur: cur = None; GLib.timeout_add(120, emit)
        elif e.type.startswith("window:activate"):
            cur = None; GLib.timeout_add(80, scan)
        elif e.type.startswith("window:deactivate"):
            cur = None; GLib.timeout_add(150, emit)
        elif cur is not None and (e.source == cur or e.source.get_state_set().contains(ST.EDITABLE)):
            soon()
    except Exception:
        pass

Atspi.init(); Atspi.set_timeout(400, 800)
L = Atspi.EventListener.new(on_event)
for n in ("object:state-changed:focused", "object:text-changed", "object:text-caret-moved", "window:activate", "window:deactivate"):
    L.register(n)
GLib.timeout_add(100, scan)
def tick():
    """조합 중인 글자는 변경 알림이 오지 않는 앱이 있어 주기적으로도 읽습니다."""
    if cur is not None: soon()
    return True
GLib.timeout_add(150, tick)
def again():
    """찾지 못했으면 가끔 다시 찾습니다 (늦게 준비되는 큰 화면)."""
    if cur is None and not retry_id: scan(0)
    return True
GLib.timeout_add(2500, again)
GLib.io_add_watch(0, GLib.IO_IN | GLib.IO_HUP, command)
Atspi.event_main()
