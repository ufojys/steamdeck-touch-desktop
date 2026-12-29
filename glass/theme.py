#!/usr/bin/env python3
"""유리용 Plasma 테마를 만듦. 색은 스팀OS 테마(Vapor)를 그대로 쓰고, 판의 모양만 투명하게.  theme.py <설치할 폴더>"""
import gzip, json, os, shutil, sys
T = sys.argv[1]; VAPOR = "/usr/share/plasma/desktoptheme/Vapor/colors"

def frame(fill, margin, r=8):
    """모서리가 직각인 판을 아홉 조각으로 (r은 가장자리 조각의 크기). mask-*는 KWin에 유리를 적용할 영역을 알려 줌"""
    m, out = 40, []                       # 가운데 조각의 크기
    for mask in (False, True):
        for n, x, y, w, h in [("topleft", 0, 0, r, r), ("top", r, 0, m, r), ("topright", r + m, 0, r, r), ("left", 0, r, r, m), ("center", r, r, m, m), ("right", r + m, r, r, m),
                              ("bottomleft", 0, r + m, r, r), ("bottom", r, r + m, m, r), ("bottomright", r + m, r + m, r, r)]:
            if mask: y += 2 * r + m + 20
            out.append(f'<rect id="{"mask-" if mask else ""}{n}" x="{x}" y="{y}" width="{w}" height="{h}" {'fill="#000"' if mask else fill}/>')
    for i, s in enumerate(("top", "bottom", "left", "right")):
        w, h = (margin, 4) if s in ("left", "right") else (4, margin)
        out.append(f'<rect id="hint-{s}-margin" x="{2*r+m+20}" y="{i*30}" width="{w}" height="{h}" fill="#f0f"/>')
    size = 4 * r + 2 * m + 40
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}">' + "".join(out) + "</svg>"

shutil.rmtree(T, ignore_errors=True)
def put(name, *a):
    for d in ("", "translucent/"):
        p = f"{T}/{d}{name}.svgz"; os.makedirs(os.path.dirname(p), exist_ok=True)
        with gzip.open(p, "wt") as f: f.write(frame(*a))
put("widgets/panel-background", 'fill="#10141c" fill-opacity=".01"', 6)
put("dialogs/background", 'fill="#10141c" fill-opacity=".01"', 10)
put("widgets/tooltip", 'fill="#10141c" fill-opacity=".01"', 8)
if os.path.exists(VAPOR): shutil.copy(VAPOR, T + "/colors")
json.dump({"KPlugin": {"Id": "touch-glass", "Name": "Touch Glass", "Name[ko]": "터치 유리", "Description": "Transparent shapes for the Touch Glass KWin effect", "License": "GPL-2.0-or-later", "Version": "1.0"}, "X-Plasma-API": "6.0"}, open(T + "/metadata.json", "w"), ensure_ascii=False, indent=1)
open(T + "/plasmarc", "w").write("[AdaptiveTransparency]\nenabled=false\n")
