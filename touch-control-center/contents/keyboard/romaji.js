.pragma library
// 로마자 → 히라가나. 상태는 { kana: 확정된 가나, tail: 아직 가나가 되지 않은 로마자 }
const T = {}
function row(c, s) { const v = "aiueo"; s.split(" ").forEach((k, i) => { if (k !== "_") T[c + v[i]] = k }) }
row("", "あ い う え お"); row("k", "か き く け こ"); row("s", "さ し す せ そ"); row("t", "た ち つ て と"); row("n", "な に ぬ ね の")
row("h", "は ひ ふ へ ほ"); row("m", "ま み む め も"); row("y", "や い ゆ いぇ よ"); row("r", "ら り る れ ろ"); row("w", "わ うぃ う うぇ を")
row("g", "が ぎ ぐ げ ご"); row("z", "ざ じ ず ぜ ぞ"); row("d", "だ ぢ づ で ど"); row("b", "ば び ぶ べ ぼ"); row("p", "ぱ ぴ ぷ ぺ ぽ")
row("f", "ふぁ ふぃ ふ ふぇ ふぉ"); row("j", "じゃ じ じゅ じぇ じょ"); row("v", "ゔぁ ゔぃ ゔ ゔぇ ゔぉ"); row("q", "くぁ くぃ く くぇ くぉ"); row("c", "か し く せ こ")
for (const [c, k] of [["ky", "き"], ["sy", "し"], ["ty", "ち"], ["ny", "に"], ["hy", "ひ"], ["my", "み"], ["ry", "り"], ["gy", "ぎ"], ["zy", "じ"], ["jy", "じ"], ["dy", "ぢ"], ["by", "び"], ["py", "ぴ"], ["cy", "ち"]])
    row(c, `${k}ゃ ${k}ぃ ${k}ゅ ${k}ぇ ${k}ょ`)
row("sh", "しゃ し しゅ しぇ しょ"); row("ch", "ちゃ ち ちゅ ちぇ ちょ"); row("ts", "つぁ つぃ つ つぇ つぉ")
row("th", "てゃ てぃ てゅ てぇ てょ"); row("dh", "でゃ でぃ でゅ でぇ でょ"); row("tw", "とぁ とぃ とぅ とぇ とぉ"); row("dw", "どぁ どぃ どぅ どぇ どぉ")
for (const x of ["x", "l"]) { row(x, "ぁ ぃ ぅ ぇ ぉ"); row(x + "y", "ゃ ぃ ゅ ぇ ょ"); T[x + "tu"] = T[x + "tsu"] = "っ"; T[x + "wa"] = "ゎ" }
T["n'"] = "ん"; T["xn"] = "ん"; T["-"] = "ー"
const PRE = { nn: true, nny: true }     // nn은 다음 글자를 보고 정함: konnichiha → こんにちは, honnwo → ほんを
for (const k in T) for (let i = 1; i < k.length; i++) PRE[k.slice(0, i)] = true

function empty() { return { kana: "", tail: "" } }
function feed(s, ch) {
    let kana = s.kana, t = s.tail + ch
    while (t) {
        if (/^nn[^n]/.test(t) || t === "nnn") { kana += "ん"; t = /^nn[aiueoy]/.test(t) || t === "nnn" ? t.slice(1) : t.slice(2); if (t === "nn") t = "n"; continue }
        if (t[0] === "t" && t[1] === "c") { kana += "っ"; t = t.slice(1); continue }
        if (T[t]) { kana += T[t]; t = ""; break }
        if (PRE[t]) break
        if (t.length > 1 && t[0] === t[1] && /[a-z]/.test(t[0]) && !/[aiueon]/.test(t[0])) { kana += "っ"; t = t.slice(1); continue }
        if (t[0] === "n" && t.length > 1) { kana += "ん"; t = t.slice(1); continue }
        kana += t[0]; t = t.slice(1)
    }
    return { kana: kana, tail: t }
}
function back(s) { return s.tail ? { kana: s.kana, tail: s.tail.slice(0, -1) } : { kana: s.kana.slice(0, -1), tail: "" } }
function text(s) { return s.kana + (s.tail === "nn" ? "ん" : s.tail) }
// 변환에 쓰는 읽기: 끝에 남은 n은 ん으로
function reading(s) { return s.kana + (s.tail === "n" || s.tail === "nn" ? "ん" : "") }
