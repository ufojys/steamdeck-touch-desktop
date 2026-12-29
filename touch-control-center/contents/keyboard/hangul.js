.pragma library
// 두벌식 조합기: 입력 상자에 보여 줄 글자를 만듭니다. (실제 앱의 조합은 IBus가 합니다)
const CHO = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ", JUNG = "ㅏㅐㅑㅒㅓㅔㅕㅖㅗㅘㅙㅚㅛㅜㅝㅞㅟㅠㅡㅢㅣ"
const JONG = " ㄱㄲㄳㄴㄵㄶㄷㄹㄺㄻㄼㄽㄾㄿㅀㅁㅂㅄㅅㅆㅇㅈㅊㅋㅌㅍㅎ"
const PAIR = { "ㅗㅏ": "ㅘ", "ㅗㅐ": "ㅙ", "ㅗㅣ": "ㅚ", "ㅜㅓ": "ㅝ", "ㅜㅔ": "ㅞ", "ㅜㅣ": "ㅟ", "ㅡㅣ": "ㅢ",
    "ㄱㅅ": "ㄳ", "ㄴㅈ": "ㄵ", "ㄴㅎ": "ㄶ", "ㄹㄱ": "ㄺ", "ㄹㅁ": "ㄻ", "ㄹㅂ": "ㄼ", "ㄹㅅ": "ㄽ", "ㄹㅌ": "ㄾ", "ㄹㅍ": "ㄿ", "ㄹㅎ": "ㅀ", "ㅂㅅ": "ㅄ" }
const SPLIT = {}
for (const k in PAIR) SPLIT[PAIR[k]] = k

function empty() { return { done: "", c: "", v: "", t: "" } }
function cur(s) {
    if (s.c && s.v) return String.fromCharCode(0xAC00 + (CHO.indexOf(s.c) * 21 + JUNG.indexOf(s.v)) * 28 + (s.t ? JONG.indexOf(s.t) : 0))
    return s.c || s.v
}
function text(s) { return s.done + cur(s) }
function flush(s) { return { done: text(s), c: "", v: "", t: "" } }
function add(s, ch) { const n = flush(s); n.done += ch; return n }
function jamo(s, j) {
    let n = Object.assign({}, s)
    if (JUNG.indexOf(j) >= 0) {
        if (n.t) {
            const sp = SPLIT[n.t], next = sp ? sp[1] : n.t
            n.t = sp ? sp[0] : ""
            n = flush(n); n.c = next; n.v = j
        } else if (n.v) {
            if (PAIR[n.v + j]) n.v = PAIR[n.v + j]
            else { n = flush(n); n.v = j }
        } else n.v = j
        return n
    }
    if (n.c && n.v && !n.t && JONG.indexOf(j) > 0) { n.t = j; return n }
    if (n.t && PAIR[n.t + j]) { n.t = PAIR[n.t + j]; return n }
    n = flush(n); n.c = j
    return n
}
function back(s) {
    const n = Object.assign({}, s)
    if (n.t) n.t = SPLIT[n.t] ? SPLIT[n.t][0] : ""
    else if (n.v) n.v = SPLIT[n.v] ? SPLIT[n.v][0] : ""
    else if (n.c) n.c = ""
    else n.done = n.done.slice(0, n.done.length - last(n.done).length)
    return n
}

// 이모지는 여러 문자가 모여 한 글자로 보이므로(가족, 국기 등) 한 덩어리로 다룹니다.
function points(t) { return t.match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[^]/g) || [] }
function mod(c) { const n = c.codePointAt(0); return n === 0xFE0F || n === 0x20E3 || (n >= 0x1F3FB && n <= 0x1F3FF) || (n >= 0xE0020 && n <= 0xE007F) }
function flag(c) { const n = c ? c.codePointAt(0) : 0; return n >= 0x1F1E6 && n <= 0x1F1FF }
function last(t) {          // 맨 끝의 한 글자
    const p = points(t.slice(-64)); let i = p.length
    if (!i) return ""
    for (;;) {
        while (i > 1 && mod(p[i - 1])) i--
        i--
        if (i > 1 && p[i - 1] === "\u200D") { i--; continue }
        break
    }
    if (flag(p[i])) { let n = 0; while (flag(p[i - n - 1])) n++; if (n % 2) i-- }
    return p.slice(i).join("")
}
function first(t) {         // 맨 앞의 한 글자
    const p = points(t.slice(0, 64)); let i = 1
    if (!p.length) return ""
    if (flag(p[0]) && flag(p[1])) i = 2
    for (; i < p.length; i++) { if (p[i] === "\u200D") i++; else if (!mod(p[i])) break }
    return p.slice(0, i).join("")
}
