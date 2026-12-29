#!/usr/bin/env python3
"""바탕화면 정리: desk.py apply | remove   (호스트에서 실행. 파일은 옮기거나 지우지 않고, 폴더 보기의 '필터'로 숨기기만 함)"""
import json, os, re, subprocess, sys, time
HOME = os.path.expanduser("~"); DESK = HOME + "/Desktop"; TOOLS = DESK + "/도구"
RC = HOME + "/.config/plasma-org.kde.plasma.desktop-appletsrc"; SAVE = HOME + "/touch-desktop-backup/original/desktop-icons.json"
KEYS = ["arrangement", "sortMode", "iconSize", "positions", "changedPositions", "filterMode", "filterPattern", "filterMimeTypes", "labelWidth", "textLines"]
# 무엇을 보이고 숨길지는 기기마다 다르므로 ~/touch-desktop-backup/desktop.json 에 적음: {"show": [큰 아이콘], "tool": [도구 폴더로], "hide": [숨기기만]}
try: LIST = json.load(open(HOME + "/touch-desktop-backup/desktop.json"))
except OSError: LIST = {}
SHOW, TOOL = LIST.get("show", []), LIST.get("tool", []); HIDE = TOOL + LIST.get("hide", [])

def groups():
    t = open(RC).read()
    return re.findall(r"^\[Containments\]\[(\d+)\]\n(?:[^\[\n]*\n)*?plugin=org\.kde\.plasma\.folder$", t, re.M)
def grp(c): return ["--file", RC, "--group", "Containments", "--group", c, "--group", "General"]
def read(c, k):
    r = subprocess.run(["kreadconfig6", *grp(c), "--key", k, "--default", "\x01"], capture_output=True, text=True).stdout.rstrip("\n")
    return None if r == "\x01" else r
def write(c, k, v): subprocess.run(["kwriteconfig6", *grp(c), "--key", k, *(["--delete"] if v is None else ["--", v])], check=True)

def apply():
    if not LIST: return
    os.makedirs(TOOLS, exist_ok=True)
    for f in TOOL:                                       # 원본은 그대로 두고 연결만
        if os.path.exists(f"{DESK}/{f}") and not os.path.lexists(f"{TOOLS}/{f}"): os.symlink(f"../{f}", f"{TOOLS}/{f}")
    if not os.path.exists(TOOLS + "/.directory"): open(TOOLS + "/.directory", "w").write("[Desktop Entry]\nIcon=folder-build\n")
    ids = groups()
    if not os.path.exists(SAVE):
        old = {c: {k: read(c, k) for k in KEYS} for c in ids}
        with open(SAVE, "w") as f: json.dump(old, f, ensure_ascii=False, indent=1)
    here = [f for f in SHOW if os.path.lexists(f"{DESK}/{f}")]
    def pos(rows, cols): return [str(rows), str(cols)] + [x for i, f in enumerate(here) for x in ("desktop:/" + f, str(i // cols), str(i % cols))]
    new = {"arrangement": "0", "sortMode": "-1", "iconSize": "4", "filterMode": "2", "filterPattern": " ".join(HIDE), "filterMimeTypes": "all/all",
           "changedPositions": "{}", "positions": json.dumps({"1024x640": pos(3, 5), "1280x800": pos(4, 7)}, ensure_ascii=False, separators=(",", ":"))}
    for c in ids:
        for k, v in new.items(): write(c, k, v)
def remove():
    if os.path.exists(SAVE):
        for c, d in json.load(open(SAVE)).items():
            if c in groups():
                for k, v in d.items(): write(c, k, v)
        os.remove(SAVE)
    if os.path.isdir(TOOLS):                             # 내가 만든 연결만 지움. 다른 것이 들어 있으면 폴더는 남김
        for f in TOOL:
            if os.path.islink(f"{TOOLS}/{f}"): os.remove(f"{TOOLS}/{f}")
        if os.listdir(TOOLS) == [".directory"]: os.remove(TOOLS + "/.directory"); os.rmdir(TOOLS)

if sys.argv[1:] not in (["apply"], ["remove"]): sys.exit(__doc__)
subprocess.run(["systemctl", "--user", "stop", "plasma-plasmashell"])     # 켜져 있으면 설정을 덮어씀
try: apply() if sys.argv[1] == "apply" else remove()
finally: subprocess.run(["systemctl", "--user", "start", "plasma-plasmashell"])
