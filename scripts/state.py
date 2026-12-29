#!/usr/bin/env python3
"""설치 전 설정을 기억하고 되돌립니다.  state.py save | restore | order | ime | get <이름> <기본값>"""
import json, os, re, subprocess, sys
BASE = os.path.expanduser("~/touch-desktop-backup"); SAVE = BASE + "/original/settings.json"
RC = os.path.expanduser("~/.config/plasma-org.kde.plasma.desktop-appletsrc")
ENV = os.path.expanduser("~/.config/plasma-workspace/env/touch-desktop-ibus.sh")
IM = "/usr/share/applications/org.freedesktop.IBus.Panel.Wayland.Gtk3.desktop"
DRAWER, CONTROL, TASKS, SPACER = "p-connor.plasma-drawer", "local.touch.controlcenter", "org.kde.plasma.icontasks", "org.kde.plasma.panelspacer"
KEYS = [("kwinrc", "Input", "TabletMode"), ("kwinrc", "TouchEdges", "Right"), ("kwinrc", "Effect-overview", "TouchBorderActivate"),
        ("kwinrc", "Wayland", "EnablePrimarySelection"), ("kwinrc", "Wayland", "InputMethod"),
        ("kdeglobals", "KDE", "SingleClick"), ("breezerc", "Windeco", "ButtonSize")]
GS = [("org.freedesktop.ibus.engine.hangul", "preedit-mode"), ("org.freedesktop.ibus.engine.hangul", "use-event-forwarding"),
      ("org.freedesktop.ibus.general", "preload-engines"), ("org.gnome.desktop.interface", "toolkit-accessibility")]

def run(*a): return subprocess.run(a, capture_output=True, text=True).stdout.rstrip("\n")
def kread(f, g, k):
    v = run("kreadconfig6", "--file", f, "--group", g, "--key", k, "--default", "\x01"); return None if v == "\x01" else v
def kwrite(f, g, k, v): subprocess.run(["kwriteconfig6", "--notify", "--file", f, "--group", g, "--key", k, *(["--delete"] if v is None else ["--", v])])
def js(code): return run("qdbus6", "org.kde.plasmashell", "/PlasmaShell", "org.kde.PlasmaShell.evaluateScript", code)
def load():
    try: return json.load(open(SAVE))
    except OSError: return {}
def store(d):
    os.makedirs(os.path.dirname(SAVE), exist_ok=True)
    with open(SAVE + ".new", "w") as f: json.dump(d, f, ensure_ascii=False, indent=1)
    os.replace(SAVE + ".new", SAVE)

def panel(t):
    """작업 표시줄(아이콘 작업 관리자가 있는 패널)의 번호와 그 안의 위젯 {번호: 종류}"""
    found = {}
    for c, a, p in re.findall(r"^\[Containments\]\[(\d+)\]\[Applets\]\[(\d+)\]\n(?:[^\[\n]*\n)*?plugin=(.*)$", t, re.M): found.setdefault(c, {})[a] = p
    for c, w in found.items():
        if TASKS in w.values(): return c, w
    return None, {}

def save():
    if os.path.exists(SAVE): return
    out = re.sub(r"\x1b\[[0-9;]*m", "", run("kscreen-doctor", "-o"))
    m = re.search(r"eDP-\d+.*?Scale: *([\d.]+)", out, re.S)
    t = open(RC).read(); c, w = panel(t)
    tasks = next((a for a, p in w.items() if p == TASKS), "0")
    sp = re.search(rf"^\[Containments\]\[{c}\]\[Applets\]\[{tasks}\]\[Configuration\]\[General\]\n(?:[^\[\n]*\n)*?iconSpacing=(\d+)", t, re.M)
    h = js(f'panels().forEach(p => {{ if (p.widgets("{TASKS}").length) print(p.height) }})').split()
    store({"config": [[*k, kread(*k)] for k in KEYS], "gsettings": [[*k, run("gsettings", "get", *k)] for k in GS],
           "scale": m[1] if m else "1", "height": h[0] if h else "50", "spacing": sp[1] if sp else "1",
           "hadDrawer": os.path.isdir(os.path.expanduser("~/.local/share/plasma/plasmoids/" + DRAWER)), "spacers": []})

def widgets():
    """패널에 위젯을 넣음. 가운데 정렬용 여백이 없으면 양쪽에 하나씩."""
    r = js(f'''panels().forEach(p => {{ if (!p.widgets("{TASKS}").length) return;
if (!p.widgets("{DRAWER}").length) {{ const d = p.addWidget("{DRAWER}"); d.currentConfigGroup = ["General"]; d.writeConfig("appIconSize", 96); d.writeConfig("maxNumberColumns", 6) }}
if (!p.widgets("{CONTROL}").length) p.addWidget("{CONTROL}");
if (!p.widgets("{SPACER}").length) print("spacers " + p.addWidget("{SPACER}").id + " " + p.addWidget("{SPACER}").id) }})''')
    m = re.search(r"spacers (\d+) (\d+)", r)
    if m: d = load(); d["spacers"] = [m[1], m[2]]; store(d)

def order():
    """plasmashell이 꺼져 있을 때: 앱 서랍은 시작 메뉴 앞에, 제어 센터는 맨 끝에"""
    t = open(RC).read(); c, w = panel(t)
    by = {p: a for a, p in w.items()}
    if DRAWER not in by or CONTROL not in by: sys.exit("작업 표시줄에 위젯을 넣지 못했습니다.")
    head = f"[Containments][{c}][General]\n"
    m = re.search(re.escape(head) + r"(?:[^\[\n]*\n)*?AppletOrder=(.*)\n", t)
    sp = [s for s in load().get("spacers", []) if s in w]
    now = [a for a in (m[1].split(";") if m else []) if a in w]
    now += [a for a in w if a not in now]
    o = [a for a in now if a not in (by[DRAWER], by[CONTROL], *sp)]
    if len(sp) == 2: o.insert(o.index(by[TASKS]) + 1, sp[1])
    k = o.index(by["org.kde.plasma.kickoff"]) if "org.kde.plasma.kickoff" in by else o.index(by[TASKS])
    o.insert(k, by[DRAWER])
    if len(sp) == 2: o.insert(0, sp[0])
    o.append(by[CONTROL]); line = "AppletOrder=" + ";".join(o)
    if m: t = t[:m.start(1)] + ";".join(o) + t[m.end(1):]
    elif head in t: t = t.replace(head, head + line + "\n", 1)
    else: t = t.rstrip("\n") + "\n\n" + head + line + "\n"
    open(RC, "w").write(t); print("작업 표시줄:", c, ";".join(o))

def ime():
    """한국어·영어 입력기(IBus)를 켬. 이미 켜져 있으면 그대로 둠. 새로 켰으면 다시 로그인해야 모든 앱에 적용됨."""
    new = False
    if os.path.exists(IM) and "IBus" not in (kread("kwinrc", "Wayland", "InputMethod") or ""):
        kwrite("kwinrc", "Wayland", "InputMethod", IM); new = True
    env = open("/etc/environment").read() if os.path.exists("/etc/environment") else ""
    if not re.search(r"^QT_IM_MODULE=ibus", env, re.M) and not os.path.exists(ENV):
        os.makedirs(os.path.dirname(ENV), exist_ok=True); new = True
        open(ENV, "w").write('# 터치 데스크톱이 만든 파일: 모든 앱에서 IBus로 입력\nexport GTK_IM_MODULE=ibus QT_IM_MODULE=ibus XMODIFIERS="@im=ibus"\n')
    e = re.findall(r"'([^']+)'", run("gsettings", "get", "org.freedesktop.ibus.general", "preload-engines"))
    want = e + [x for x in ("hangul", "xkb:us::eng") if x not in e]
    if want != e: run("gsettings", "set", "org.freedesktop.ibus.general", "preload-engines", str(want))
    if new: open(BASE + "/relogin", "w").close()

def restore():
    d = load()
    if d:
        for f, g, k, v in d["config"]: kwrite(f, g, k, v)
        for s, k, v in d["gsettings"]:
            if v: run("gsettings", "set", s, k, v)
    else:            # 설정을 기억하기 전의 옛 설치본
        for f, g, k in KEYS:
            if k != "InputMethod": kwrite(f, g, k, None)
        run("gsettings", "set", *GS[0], "none"); run("gsettings", "reset", *GS[1])
    try:
        os.remove(ENV); os.rmdir(os.path.dirname(ENV))
    except OSError: pass
    gone = json.dumps([CONTROL] + ([] if d.get("hadDrawer") else [DRAWER])); sp = json.dumps(d.get("spacers", []))
    js(f'''panels().forEach(p => {{ if (!p.widgets("{TASKS}").length) return;
{gone}.forEach(t => p.widgets(t).forEach(w => w.remove())); p.widgets("{SPACER}").forEach(w => {{ if ({sp}.includes(String(w.id))) w.remove() }});
p.height = {int(d.get("height", 50))}; p.widgets("{TASKS}").forEach(w => {{ w.currentConfigGroup = ["General"]; w.writeConfig("iconSpacing", {int(d.get("spacing", 1))}); w.reloadConfig() }}) }})''')

if __name__ == "__main__":
    a = sys.argv[1:]
    if a[:1] == ["get"] and len(a) == 3: print(load().get(a[1], a[2]))
    elif len(a) == 1 and a[0] in ("save", "restore", "order", "ime", "widgets"): globals()[a[0]]()
    else: sys.exit(__doc__)
