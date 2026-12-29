#!/usr/bin/env python3
"""일본어 후보: Anthy 변환 + Anthy 사전에서 앞부분이 맞는 단어 찾기(자동 완성).

사전(anthy.dic)을 한 번 읽어 검색용 색인을 ~/.cache/touch-keyboard/ 에 만듭니다.
입력한 내용은 저장하지 않습니다. 최근 고른 말은 키보드가 열려 있는 동안만 기억합니다.
"""
import os, re, sqlite3, struct, sys

DIC = "/usr/share/anthy/anthy.dic"
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "touch-keyboard")
# 활용어는 어간만 들어 있으므로 사전형 어미를 붙입니다.
ENDING = {"K5": "く", "G5": "ぐ", "S5": "す", "T5": "つ", "N5": "ぬ", "B5": "ぶ", "M5": "む", "R5": "る", "W5": "う", "KS": "る", "KY": "い"}
PHRASES = """すみません すいません ありがとう ありがとうございます ありがとうございました おはよう おはようございます こんにちは こんばんは おやすみ おやすみなさい さようなら またね
おねがいします=お願いします おねがい=お願い よろしく よろしくおねがいします=よろしくお願いします ごめん ごめんなさい はじめまして もしもし いただきます ごちそうさま ごちそうさまでした ただいま おかえり おかえりなさい
だいじょうぶ=大丈夫 だいじょうぶです=大丈夫です わかりました=分かりました わかった=分かった わかりません=分かりません りょうかい=了解 りょうかいです=了解です おつかれさま=お疲れ様 おつかれさまです=お疲れ様です
おつかれさまでした=お疲れ様でした おめでとう おめでとうございます がんばって=頑張って がんばります=頑張ります ください=ください してください くださいませんか ありません あります います です ですか ですね でした ました ません
どういたしまして どうぞ どうも どうして なんですか=何ですか いくらですか どこですか これは それは あれは きょうは=今日は あしたは=明日は いま=今 わたしは=私は"""
PHRASES = [(p.split("=")[0], p.split("=")[-1]) for p in PHRASES.split()]
PENALTY = {"CN": 45, "JN": 45, "KK": 45}   # 지명, 인명, 회사명은 뒤로

def db_path():
    st = os.stat(DIC)
    return os.path.join(CACHE, f"ja-1-{st.st_size}-{int(st.st_mtime)}.db")

def read_words():
    d = open(DIC, "rb").read()
    base = struct.unpack(">I", d[12:16])[0]
    sec = struct.unpack(">8I", d[base:base + 32])
    idx, words, yomi, pages, pages_end = (base + sec[i] for i in (2, 3, 4, 5, 6))
    offs = struct.unpack(f">{(words - idx) // 4}I", d[idx:words])
    pg = struct.unpack(f">{(pages_end - pages) // 4}I", d[pages:pages_end])
    n = 0
    for p, start in enumerate(pg):
        if p and start == 0: break
        end = pg[p + 1] if p + 1 < len(pg) and pg[p + 1] else pages - yomi
        text = d[yomi + start:yomi + end].split(b"\0")[0]
        cur = ""
        for m in re.finditer(rb"([\x01-\x1f])([^\x00-\x1f]*)", text):
            drop = m[1][0] - 1
            cur = (cur[:-drop] if drop else cur) + m[2].decode("utf-8", "replace")
            if n >= len(offs): return
            a = words + offs[n]; n += 1
            yield cur, d[a:d.index(b"\0", a)].decode("utf-8", "replace")

def build():
    path = db_path()
    if os.path.exists(path): return path
    os.makedirs(CACHE, exist_ok=True)
    tmp = f"{path}.{os.getpid()}"
    best = {}
    for y, line in read_words():
        pos, freq = None, 0
        for tok in line.lstrip("u").split(" "):
            if tok.startswith("#_"): continue
            if tok.startswith("#"):
                m = re.match(r"#([A-Z]+\d?)[^*]*(?:\*(-?\d+))?", tok)
                pos, freq = (m[1], int(m[2] or 1)) if m else (None, 0); continue
            if not pos or not tok or freq <= 0: continue
            end = ENDING.get(pos[:2], "")
            if not end and not re.match(r"T|F|CJ|CN|JN|KK|RT|N", pos): continue
            k = (y + end, tok + end); s = freq - PENALTY.get(pos[:2], 0)
            if s > best.get(k, -999): best[k] = s
    con = sqlite3.connect(tmp)
    con.execute("create table w(y text, t text, s int)")
    con.executemany("insert into w values(?,?,?)", ((y, t, s) for (y, t), s in best.items() if s > 0))
    con.execute("create index i on w(y)"); con.commit(); con.close()
    for f in os.listdir(CACHE):
        if f.startswith("ja-") and f != os.path.basename(tmp): os.unlink(os.path.join(CACHE, f))
    os.replace(tmp, path)
    return path

kata = lambda s: "".join(chr(ord(c) + 96) if "ぁ" <= c <= "ゖ" else c for c in s)

class Japanese:
    def __init__(self):
        import gi
        gi.require_version("Anthy", "9000")
        from gi.repository import Anthy
        self.a = Anthy.GContext(); self.a.set_encoding(Anthy.UTF8_ENCODING)
        self.con = None; self.recent = []       # [(읽기, 말)] 최근 것이 앞

    def used(self, reading, text):
        self.recent = [(reading, text)] + [r for r in self.recent if r != (reading, text)][:200]

    def complete(self, y, limit):
        if self.con is None:
            if not os.path.exists(db_path()): return []
            self.con = sqlite3.connect(f"file:{db_path()}?mode=ro", uri=True)
        rows = self.con.execute("select y,t,s from w where y>? and y<? order by s-7*length(y) desc limit ?", (y, y + "\U0010ffff", limit * 3)).fetchall()
        out = []
        for _, t, _ in rows:
            if t not in out: out.append(t)
        return out[:limit]

    def candidates(self, y):
        if not y: return []
        a = self.a; a.set_string(y); n = a.get_nr_segments()
        seg = [[a.get_segment(i, j) for j in range(min(a.get_nr_candidates(i), 30))] for i in range(n)]
        whole = "".join(s[0] for s in seg if s)
        rest = "".join(s[0] for s in seg[1:])
        alts = [c + rest for c in seg[0][1:]] if seg else []
        if n > 1: alts += ["".join(s[0] for s in seg[:-1]) + c for c in seg[-1][1:8]]
        recent = [t for r, t in self.recent if r.startswith(y)][:3]
        comp = self.complete(y, 12) if len(y) > 1 else self.complete(y, 5)
        ph = [t for r, t in sorted(PHRASES, key=lambda p: len(p[0])) if len(y) > 1 and r.startswith(y)][:3]
        order = recent + ph[:1] + [whole] + ph[1:] + comp[:3] + [y] + alts[:4] + comp[3:] + [kata(y)] + alts[4:]
        out = []
        for t in order:
            if t and t not in out: out.append(t)
        return out[:40]

if __name__ == "__main__":
    print(build())
