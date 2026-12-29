import QtQuick
import QtQuick.Shapes
import QtQuick.Window
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.workspace.dbus as DBus
import "hangul.js" as H
import "romaji.js" as R

Item {
    id: kb
    signal closeRequested()
    property bool glass: false             // 유리 효과(glass/)가 켜져 있으면 바탕을 비우고 키를 반투명하게
    readonly property color plainColor: glass ? Qt.rgba(1, 1, 1, 0.17) : "#3a3f47"      // 글자 키
    readonly property color deepColor: glass ? Qt.rgba(0, 0, 0, 0.26) : "#2a2e35"       // 기능 키
    property string lang: "ko"            // ko, en, ja
    readonly property bool hangul: lang === "ko"
    readonly property bool japanese: lang === "ja"
    // 일본어: 확정 전 글은 이 상자에만 보이고, 고르면 앱에 한 번에 들어갑니다.
    property var ro: R.empty()
    property var cands: []
    property int sel: -1
    readonly property string kana: R.text(ro)
    readonly property string jaText: !japanese || !kana ? "" : sel >= 0 && sel < cands.length ? cands[sel] : kana
    property int shift: 0        // 0 꺼짐, 1 한 번, 2 고정
    property bool caps: false    // 영어 글자에만 적용
    readonly property bool upper: lang === "en" ? (shift > 0) !== caps : shift > 0      // 글자 키가 대문자로 나가는지
    property bool ctrl: false
    property bool alt: false
    property bool masked: false
    property var st: H.empty()
    readonly property string typed: H.text(st)
    readonly property int gap: 4
    // 글자 키는 화면 폭을 꽉 채우는 정사각형입니다.
    readonly property real boardW: width - 12
    property real unit: (boardW - 13 * gap) / 14.6
    readonly property real screenH: Screen.height || 640
    property real candH: japanese ? 46 : 0
    Behavior on candH { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    readonly property real keysH: 5 * unit + 4 * gap
    width: 1024
    implicitWidth: 1024
    // 자판은 늘 아래쪽 같은 자리에 있고, 글 상자와 후보 줄만 위로 늘어납니다. 전체 높이는 가장 클 때 기준으로 고정.
    implicitHeight: Math.round(6 + 100 + 46 + 6 + keysH + 6)
    readonly property int usedHeight: Math.round(6 + box.want + (japanese ? 46 : 0) + 6 + keysH + 6)
    readonly property real topY: box.y - 6
    Rectangle { x: 0; y: Math.round(kb.topY); width: parent.width; height: parent.height - y; color: kb.glass ? Qt.rgba(0, 0, 0, 0.36) : "#1b1e23" }

    // 입력 중인 칸의 글: 앱에서 읽은 내용(pre|post) 사이에, 그 뒤로 친 글(st)을 직접 이어 붙여 보여 줍니다.
    // live가 false면 앱이 글을 알려 주지 않는 것이므로 이 키보드로 친 글만 표시합니다.
    property bool live: false
    property bool password: false
    property string pre: ""
    property string post: ""
    property int fieldId: -1
    property int applied: 0
    property var steps: []                 // 지금 음절이 거쳐 온 모양 (예: ㅎ, 하, 한)
    property string lastDone: ""
    property double lastKey: 0
    readonly property string composing: H.cur(st)
    readonly property string shown: live ? pre + typed + jaText + post : holding ? hold : typed + jaText
    // 탭으로 입력 칸을 벗어나면 마지막 글을 흐리게 남겨 둠. 다시 글을 치거나 다른 칸으로 가면 사라짐
    property string hold: ""
    property int holdCaret: 0
    property double lastTab: 0
    readonly property bool holding: !live && hold !== "" && typed === "" && jaText === ""
    readonly property int caret: holding ? holdCaret : (live ? pre.length : 0) + typed.length + jaText.length
    onStChanged: {
        const now = H.cur(st)                 // composing 바인딩보다 먼저 불릴 수 있어 직접 계산
        if (!now) steps = []
        else if (steps.length && st.done === lastDone) { if (!steps.includes(now)) steps = steps.concat([now]) }
        else steps = [now]
        lastDone = st.done
    }
    function readField() {
        const r = DBus.SessionBus.asyncCall({ service: "local.touch.Keyboard", path: "/Keyboard", iface: "local.touch.Keyboard", member: "State", arguments: [], signature: "" })
        r.finished.connect(() => {
            if (r.isError || switching || Date.now() - lastKey < 200 || Date.now() - lastSent < 200) return      // 치는 중에는 늦게 온 내용으로 덮어쓰지 않음
            const f = JSON.parse(String(r.value && r.value.value !== undefined ? r.value.value : r.value))
            if (f.n && f.n !== applied) { applied = f.n; apply(f) }
        })
    }
    function apply(f) {
        if (f.t === null) { if (live) { const c = caret; hold = Date.now() - lastTab < 4000 && !password ? shown : ""; holdCaret = c; live = false; sel0 = -1; st = H.empty(); pre = post = "" } return }
        const cp = chars(f.t)
        let a = cp.slice(0, f.c).join(""), z = cp.slice(f.c).join(""), now = H.cur(st)
        if (live && f.i !== fieldId && a + z !== pre + typed + post) now = ""            // 다른 칸
        if (now) {   // 조합 중인 글자가 앱의 글에 이미 들어 있으면 빼고, 우리가 이어 붙임
            const guess = pre + st.done
            if (z && steps.includes(z[0])) z = z.slice(1)
            else if (a === guess + now) a = guess
            else if (a !== guess && !/gtk/i.test(f.k) && a && steps.includes(a[a.length - 1])) a = a.slice(0, -1)
            lastDone = ""; st = { done: "", c: st.c, v: st.v, t: st.t }
        } else st = H.empty()
        // 다른 칸으로 옮겼거나, 이 키보드가 아닌 곳에서 커서나 글이 바뀌었으면 선택 표시를 지움
        if (sel0 >= 0 && (f.i !== fieldId || sel0 > (a + z).length || (Date.now() - lastKey > 1200 && (a !== pre || z !== post)))) sel0 = -1
        pre = a; post = z; fieldId = f.i; kit = f.k || ""; password = !!f.p; live = true; hold = ""
    }
    function chars(t) { return t.match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[^]/g) || [] }      // QML의 Array.from은 이모지를 반으로 쪼갬
    readonly property bool hide: masked || (live && password)
    Timer { interval: 90; repeat: true; running: kb.visible; triggeredOnStart: true; onTriggered: kb.readField() }

    // [기본, Shift, 키코드, 한글, 한글 Shift]
    readonly property var rows: [
        [{a:"esc",t:"Esc",one:1},["`","~",41],["1","!",2],["2","@",3],["3","#",4],["4","$",5],["5","%",6],["6","^",7],["7","&",8],["8","*",9],["9","(",10],["0",")",11],["-","_",12],{a:"back",t:"⌫"}],
        [{a:"tab",t:"Tab",p:1.85},["q","Q",16,"ㅂ","ㅃ"],["w","W",17,"ㅈ","ㅉ"],["e","E",18,"ㄷ","ㄸ"],["r","R",19,"ㄱ","ㄲ"],["t","T",20,"ㅅ","ㅆ"],["y","Y",21,"ㅛ"],["u","U",22,"ㅕ"],["i","I",23,"ㅑ"],["o","O",24,"ㅐ","ㅒ"],["p","P",25,"ㅔ","ㅖ"],["[","{",26],["]","}",27],["=","+",13]],
        [{a:"caps",t:"Caps",p:2.1},["a","A",30,"ㅁ"],["s","S",31,"ㄴ"],["d","D",32,"ㅇ"],["f","F",33,"ㄹ"],["g","G",34,"ㅎ"],["h","H",35,"ㅗ"],["j","J",36,"ㅓ"],["k","K",37,"ㅏ"],["l","L",38,"ㅣ"],[";",":",39],["'","\"",40],{a:"enter",t:"Enter",w:2}],
        [{a:"shift",t:"Shift"},["\\","|",43],["z","Z",44,"ㅋ"],["x","X",45,"ㅌ"],["c","C",46,"ㅊ"],["v","V",47,"ㅍ"],["b","B",48,"ㅠ"],["n","N",49,"ㅜ"],["m","M",50,"ㅡ"],[",","<",51],[".",">",52],["/","?",53],{a:"up",sq:1,t:"▲"},{a:"del",t:"Del",one:1}],
        [{a:"ctrl",t:"Ctrl",one:1},{a:"alt",t:"Alt",one:1},{a:"ko",sq:1,t:"한"},{a:"en",sq:1,t:"A"},{a:"ja",sq:1,t:"あ"},{a:"space",t:"",w:4.6},{a:"emoji",one:1,t:"😊"},{a:"left",sq:1,t:"◀"},{a:"down",sq:1,t:"▼"},{a:"right",sq:1,t:"▶"}]
    ]
    readonly property var codes: ({ back: 14, tab: 15, esc: 1, enter: 28, up: 103, down: 108, left: 105, right: 106, del: 111, space: 57 })

    function send(code, up, c) {
        const mods = ((up === undefined ? shift : up) && code !== 57 ? 1 : 0) | ((c === undefined ? ctrl : c) ? 2 : 0) | (alt ? 4 : 0)
        queue(() => call("Key", [new DBus.int32(code), new DBus.int32(mods)], "(ii)", null))
    }
    // 앱에 보낼 것은 모두 순서대로 나갑니다. 언어를 바꾸는 동안 친 키는 모아 두었다가 바뀐 뒤에 보냅니다.
    property var out: []
    property bool switching: false
    property double lastSent: 0
    property string kit: ""
    function queue(fn) { if (switching) { out.push(fn) } else { lastSent = Date.now(); fn() } }
    function drain() {
        switching = false; lastSwitch = Date.now()
        while (out.length && !switching) { const fn = out.shift(); if (fn.lang) startSwitch(fn.lang); else { lastSent = Date.now(); fn() } }
    }
    function startSwitch(l) {
        switching = true; switchWait.lang = l
        // KDE(Qt) 앱은 키를 1초쯤 늦게 처리하기도 해서, 바로 바꾸면 앞서 친 글자가 새 언어로 해석됩니다.
        switchWait.interval = Math.max(1, live && kit !== "Qt" ? 0 : 1200 - (Date.now() - lastSent)); switchWait.start()
    }
    Timer {
        id: switchWait
        property string lang
        onTriggered: {
            switchLimit.restart()
            if (lang === "emoji") kb.call("UseCommit", [], "", r => kb.switched())
            else if (lang === "ja") kb.call("UseJapanese", [], "", r => kb.switched())
            else sh.run("ibus engine " + (lang === "ko" ? "hangul" : "xkb:us::eng"), o => kb.switched())
        }
    }
    Timer { id: switchLimit; interval: 3000; onTriggered: kb.switched() }      // 응답이 없어도 친 글이 갇히지 않게
    function switched() { if (switchLimit.running || switching) { switchLimit.stop(); drain() } }
    // 텍스트 상자에서 고른 자리(shown의 위치)로 앱의 실제 커서를 옮김
    function moveCaret(to) {
        if (!live) return
        lastKey = Date.now()
        if (kana) commitJa()
        const all = pre + typed + post, len = t => chars(t).length, busy = composing !== ""
        to = Math.max(0, Math.min(to, all.length))
        let from = len(pre + typed)
        const dest = len(all.slice(0, to))
        if (selecting) { const lo = Math.min(sel0, caret), hi = Math.max(sel0, caret); from = to <= lo ? len(all.slice(0, lo)) + 1 : len(all.slice(0, hi)) - 1 }      // 화살표로 옮길 때 첫 번째는 선택을 푸는 데 쓰임
        else if (from === dest && !busy) return
        sel0 = -1
        queue(() => { switching = true; call("Caret", [new DBus.int32(from), new DBus.int32(dest), new DBus.bool(busy)], "(iib)", r => { drain(); lastSent = Date.now() }) })
        pre = all.slice(0, to); post = all.slice(to); st = H.empty()
    }
    function caretAt(x, y) {     // 화면 위치에서 가장 가까운 글자 사이
        const q = tx.mapFromItem(kb, x, y), pos = tx.positionAt(q.x, q.y), r = tx.positionToRectangle(pos), o = tx.mapToItem(kb, r.x, r.y)
        const top = Math.max(o.y, box.y + 3)
        return { pos: pos, rect: Qt.rect(o.x, top, 2, Math.max(8, Math.min(o.y + r.height, box.y + box.height - 3) - top)) }
    }
    // 글이 상자보다 길면 커서를 위/아래 끝에 대고 있을 때 넘겨 봄
    signal scrolled()
    property int scrollDir: 0
    function glideOf(k) { return k === box ? boxGlide : k && k.emojiCell ? pane.glide : candGlide }      // 손가락으로 미는 곳
    Glide { id: boxGlide; view: fl; onMoved: kb.scrolled() }
    Glide { id: candGlide; view: candView; horizontal: true; onMoved: kb.scrolled() }
    function tapNothing(y) { if (!live && y >= box.y && y <= box.y + box.height) { st = H.empty(); hold = "" } }      // 친 글만 표시 중일 때 누르면 표시를 비움
    function edgeScroll(y) { scrollDir = y < box.y + 12 && fl.contentY > 0 ? -1 : y > box.y + box.height - 12 && fl.contentY < fl.contentHeight - fl.height ? 1 : 0 }
    Timer { interval: 170; repeat: true; running: kb.scrollDir !== 0; onTriggered: boxGlide.by(kb.scrollDir * 27) }

    // Shift, Ctrl, Alt: 누르고 있는 동안 계속 적용되고, 짧게 누르면 다음 키 하나에만 적용됩니다.
    // Shift는 1초 이상 누르고 있으면 고정. 고정된 뒤 다시 누르면 풀림.
    property var held: ({})      // 지금 누르고 있는 보조 키
    property var used: ({})      // 누르고 있는 동안 다른 키와 함께 쓴 보조 키
    property var was: ({})       // 누르기 전에 이미 켜져 있던 보조 키: 다른 키 없이 그냥 떼면 꺼짐
    Timer { id: shiftHold; interval: 1000; onTriggered: { kb.shift = 2; kb.was.shift = false } }
    function modSet(n, on) { if (n === "shift") shift = on ? 1 : 0; else if (n === "ctrl") ctrl = on; else alt = on }
    function modDown(n) {
        was[n] = n === "shift" ? shift > 0 : n === "ctrl" ? ctrl : alt
        if (!was[n]) { modSet(n, true); if (n === "shift") selShift = false }
        if (n === "shift") shiftHold.restart()
        held[n] = true; used[n] = false
    }
    function modUp(n) {
        flushEnter()
        if (n === "shift") shiftHold.stop()
        if (held[n] && (used[n] ? n !== "shift" || shift === 1 : was[n])) modSet(n, false)
        held[n] = used[n] = false
    }
    function release(keepShift) {        // 키 하나를 보낸 뒤
        for (const n of ["shift", "ctrl", "alt"]) if (held[n]) used[n] = true
        if (!held.shift && shift === 1 && !keepShift) shift = 0
        if (!held.ctrl) ctrl = false
        if (!held.alt) alt = false
    }

    // 선택: Shift+방향키를 시작한 자리(sel, shown의 위치). 끝은 늘 커서. -1이면 선택 없음
    property int sel0: -1
    property bool selShift: false        // Shift를 선택에 쓰는 중. 방향키가 아닌 키를 누르면 그 Shift는 끝난 것으로 봄
    readonly property bool selecting: live && sel0 >= 0 && sel0 !== caret && !jaText
    function dropSel() {                 // 선택한 글이 지워지거나 바뀜. 지운 것이 있으면 true
        const c = pre.length, a = sel0; sel0 = -1
        if (!live || a < 0 || a === c || typed) return false
        const all = pre + post
        post = all.slice(Math.max(a, c)); pre = all.slice(0, Math.min(a, c)); return true
    }
    function nav(a) {                    // 커서 이동을 우선 추정해 두고 곧 앱에서 다시 읽음
        if (!live) { st = H.empty(); return }
        const all = pre + typed + post
        let c = (pre + typed).length
        if (shift) { if (sel0 < 0) sel0 = c }
        else if (sel0 >= 0 && sel0 !== c && !ctrl && (a === "left" || a === "right")) { c = a === "left" ? Math.min(sel0, c) : Math.max(sel0, c); a = ""; sel0 = -1 }
        else sel0 = -1
        if (ctrl) c = a === "up" ? 0 : a === "down" ? all.length : a === "left" ? (c ? all.lastIndexOf("\n", c - 1) + 1 : 0) : (all.indexOf("\n", c) + 1 || all.length + 1) - 1
        else if (a === "left") c -= H.last(all.slice(0, c)).length
        else if (a === "right") c += H.first(all.slice(c)).length
        st = H.empty(); pre = all.slice(0, c); post = all.slice(c)
    }

    // Enter를 보내면 키보드를 닫음 (Shift+Enter 줄바꿈과 일본어 변환 확정은 제외). 앱이 키를 받을 틈을 두고 닫습니다.
    property bool leaving: false
    Timer { id: leaveWait; interval: 250; onTriggered: kb.closeRequested() }
    function leave() { leaving = true; queue(() => call("State", [], "", r => leaveWait.start())); leaveLimit.start() }      // 앞서 보낸 키가 모두 처리된 뒤에 답이 옴
    Timer { id: leaveLimit; interval: 4000; onTriggered: kb.closeRequested() }

    // Enter는 뗄 때 보냄. 2초 누르고 있으면 보내지 않고 "Enter로 닫기"를 켜거나 끔 (다음에 열어도 유지)
    property bool enterCloses: true
    property bool enterWaiting: false
    readonly property string enterFile: "\"${XDG_CACHE_HOME:-$HOME/.cache}/touch-keyboard/enter-stays\""
    Component.onCompleted: sh.run("[ -e " + enterFile + " ] && echo stays; true", o => { if (o.trim() === "stays") kb.enterCloses = false })
    Timer { id: enterHold; interval: 2000; onTriggered: { kb.enterWaiting = false; kb.setEnterCloses(!kb.enterCloses) } }
    function setEnterCloses(on) {
        enterCloses = on; notice.show(on ? "Enter로 닫기 켬" : "Enter로 닫기 끔")
        sh.run(on ? "rm -f " + enterFile : "mkdir -p \"$(dirname " + enterFile + ")\"; touch " + enterFile, o => {})
    }
    function enterDown() { if (leaving) return; flushEnter(); shiftHold.stop(); enterWaiting = true; enterHold.restart() }
    function flushEnter() { if (!enterWaiting) return; enterWaiting = false; enterHold.stop(); press({ a: "enter" }) }      // 떼었거나, 떼기 전에 다른 키를 눌렀을 때

    function press(k) {
        flushEnter()
        if (leaving) return
        if (k.a === "shift" || k.a === "ctrl" || k.a === "alt") { modDown(k.a); return }
        shiftHold.stop()                 // 누른 채 다른 키를 치면 고정하지 않음
        lastKey = Date.now()
        const arrow = ["left", "right", "up", "down"].includes(k.a)
        let plain = false                // Shift를 빼고 보냄
        if (selShift && !arrow) {
            if (shift === 1 && !held.shift) shift = 0
            if (ctrl || alt) plain = shift === 2; else selShift = false
        }
        if (japanese && pressJa(k)) return
        if (k.a === "tab") lastTab = Date.now(); else if (k.a !== "esc") hold = ""
        if (k.a === undefined) {
            const cmd = ctrl || alt, up = !plain && (/[a-z]/.test(k[0]) && !cmd ? upper : shift > 0)
            send(k[2], up)
            if (cmd) {
                if (ctrl && k[0] === "a" && live) { const all = pre + typed + post; st = H.empty(); pre = all; post = ""; sel0 = 0 }
                else {
                    st = ctrl && k[0] === "a" ? H.empty() : H.flush(st)
                    if (ctrl && (k[0] === "x" || k[0] === "v")) dropSel()
                    else if (!(ctrl && k[0] === "c")) sel0 = -1
                }
            } else {
                dropSel()
                if (hangul && k[3]) st = H.jamo(st, shift && k[4] ? k[4] : k[3])
                else st = H.add(st, up ? k[1] : k[0])
            }
            release(); return
        }
        switch (k.a) {
        case "caps": caps = !caps; return
        case "emoji": setEmoji(!emoji); return
        case "ko": case "en": case "ja": setLang(k.a); return
        }
        if (arrow) {                     // Ctrl+좌우: 줄의 맨 앞/끝, Ctrl+위아래: 글의 맨 처음/끝
            const end = k.a === "right" || k.a === "down"
            if (ctrl) send(end ? 107 : 102, shift > 0, k.a === "up" || k.a === "down"); else send(codes[k.a])
            nav(k.a); if (shift) selShift = true
            release(true); return
        }
        send(codes[k.a], shift > 0 && !plain)
        if (k.a === "enter" && enterCloses && !(shift > 0 && !plain)) leave()
        if (k.a === "space") { dropSel(); st = H.add(st, " ") }
        else if (k.a === "back" && !typed && dropSel()) {}
        else if (k.a === "back" && !ctrl && live && !typed) pre = pre.slice(0, pre.length - H.last(pre).length)
        else if (k.a === "back") { if (ctrl) st = live ? st : H.empty(); else st = H.back(st) }
        else if (live) {
            const all = pre + typed; st = H.empty(); pre = all
            if (k.a === "del" && !dropSel()) post = post.slice(H.first(post).length)
            else if (k.a !== "esc") sel0 = -1
        }
        else if (k.a === "enter" && shift) st = H.add(st, " ⏎ ")
        else if (k.a === "tab") st = H.flush(st)                 // 글을 알려 주지 않는 앱: 친 글을 그대로 둠
        else st = H.empty()                                      // 보냈거나 커서가 움직였으니 상자를 비움
        release()
    }
    // 이모지: 판이 떠 있는 동안은 글을 그대로 넣을 수 있는 엔진(일본어용과 같은 것)으로 바꿔 둠
    property bool emoji: false
    function useEngine(l) { lastSwitch = Date.now(); if (switching) { const f = () => {}; f.lang = l; out.push(f) } else startSwitch(l) }
    function setEmoji(on) {
        if (on === emoji) return
        if (kana) commitJa()
        st = H.flush(st); emoji = on
        if (on) call("Recent", [new DBus.string("")], "(s)", r => pane.open(r.isError ? [] : Array.from(r.value || []).map(x => String(plain(x)))))
        if (lang !== "ja") useEngine(on ? "emoji" : lang)
    }
    function emojiInsert(e) {
        lastKey = Date.now(); shiftHold.stop(); dropSel(); hold = ""
        queue(() => call("Commit", [new DBus.string(""), new DBus.string(e)], "(ss)", r => {
            noField = r.isError || !plain(r.value)
            if (noField && st.done.endsWith(e)) st = H.add(H.empty(), st.done.slice(0, -e.length))
        }))
        st = H.add(st, e); call("Recent", [new DBus.string(e)], "(s)", null)
    }
    function setLang(l) {
        if (emoji) { if (l === lang) { setEmoji(false); return } emoji = false }
        if (l === lang) return
        if (kana) commitJa()
        st = H.flush(st); lang = l; lastSwitch = Date.now()
        if (switching) { const f = () => {}; f.lang = l; out.push(f) } else startSwitch(l)
    }

    // ---------- 일본어 ----------
    function call(m, args, sig, cb) {
        const r = DBus.SessionBus.asyncCall({ service: "local.touch.Keyboard", path: "/Keyboard", iface: "local.touch.Keyboard", member: m, arguments: args, signature: sig })
        r.finished.connect(() => { if (cb) cb(r) })
    }
    function plain(v) { return v !== null && typeof v === "object" && v.value !== undefined ? v.value : v }
    function setRo(n) {
        ro = n; sel = -1; candGlide.jump(0)
        const want = R.reading(n)
        if (!want) { cands = []; return }
        call("Candidates", [new DBus.string(want)], "(s)", r => { if (!r.isError && R.reading(ro) === want) cands = Array.from(r.value || []).map(x => String(plain(x))) })
    }
    property bool noField: false
    function showCand() {                // 고른 후보가 보이게 부드럽게 넘김
        const from = candView.contentX; candGlide.stop(); candView.positionViewAtIndex(sel, ListView.Contain)
        const to = candView.contentX - candView.originX; candView.contentX = from; candGlide.to(to)
    }
    function insert(text) {      // 앱에 글자를 그대로 넣음
        const was = ro
        const read = R.reading(ro)
        dropSel()
        queue(() => call("Commit", [new DBus.string(read), new DBus.string(text)], "(ss)", r => {
            if (!r.isError && plain(r.value)) { noField = false; return }
            noField = true                                    // 넣을 칸이 없으면 글을 잃지 않게 되돌려 놓음
            if (st.done.endsWith(text)) st = H.add(H.empty(), st.done.slice(0, -text.length))
            if (!kana && was.kana) setRo(was)
        }))
        st = H.add(st, text); lastKey = Date.now()
    }
    function commitJa(i) {
        const t = i !== undefined && cands[i] ? cands[i] : sel >= 0 && sel < cands.length ? cands[sel] : R.reading(ro) || kana
        if (t) insert(t)
        ro = R.empty(); cands = []; sel = -1
    }
    readonly property var jaMarks: ({ ",": "、", ".": "。", "?": "？", "!": "！", "[": "「", "]": "」", "-": "ー", "~": "〜", "/": "・", "(": "（", ")": "）", ":": "：" })
    function pressJa(k) {        // 처리했으면 true
        if (ctrl || alt) { if (kana && !["ctrl", "alt", "caps"].includes(k.a)) commitJa(); return false }
        if (k.a === undefined) {
            const ch = k[shift ? 1 : 0]
            if (/[a-z]/.test(ch)) { if (sel >= 0) commitJa(); setRo(R.feed(ro, ch)); release(); return true }
            if (kana && sel < 0 && /[-0-9']/.test(ch)) { setRo(R.feed(ro, ch)); release(); return true }
            if (kana) commitJa()
            if (jaMarks[ch]) { insert(jaMarks[ch]); release(); return true }
            return false
        }
        if (!kana) return false
        switch (k.a) {
        case "back": if (sel >= 0) sel = -1; else setRo(R.back(ro)); return true
        case "space": case "tab": case "right": case "down": if (cands.length) { sel = (sel + 1) % cands.length; showCand() } return true
        case "left": case "up": if (cands.length) { sel = sel <= 0 ? cands.length - 1 : sel - 1; showCand() } return true
        case "enter": commitJa(); return true
        case "esc": setRo(R.empty()); return true
        }
        return false
    }

    P5Support.DataSource {
        id: sh
        engine: "executable"
        property int n: 0
        property var cbs: ({})
        onNewData: (src, data) => { disconnectSource(src); const cb = cbs[src]; delete cbs[src]; if (cb) cb(String(data.stdout).trim()) }
        function run(cmd, cb) { const s = cmd + " # " + (++n); cbs[s] = cb; connectSource(s) }
    }
    // 다른 곳(제어 센터, 물리 키보드)에서 언어를 바꿔도 자판이 따라가게 합니다.
    property double lastSwitch: 0
    function syncEngine() { if (!switching && !emoji && Date.now() - lastSwitch > 1200) sh.run("ibus engine", o => { const l = o === "hangul" ? "ko" : o === "touch-ja" ? "ja" : "en"; if (o && l !== lang && !kana && !emoji && !switching && Date.now() - lastSwitch > 1200) { st = H.flush(st); lang = l } }) }
    Timer { interval: 1500; repeat: true; running: true; triggeredOnStart: true; onTriggered: kb.syncEngine() }

    // ---------- 입력 상자 ----------
    Rectangle {
        id: box
        x: 6; y: grid.y - 6 - kb.candH - height; width: parent.width - 6 * 2 - 2 * 58; radius: 8
        readonly property real want: Math.max(42, Math.min(100, kb.screenH * 0.8 - kb.keysH - (kb.japanese ? 46 : 0) - 18, tx.contentHeight + 14))   // 최대 세 줄, 앱을 다 가리지 않는 만큼만
        color: kb.glass ? Qt.rgba(0, 0, 0, 0.42) : "#0f1114"; border.color: hover ? "#8fd0f5" : "#569fcc"; border.width: 1
        height: want
        Behavior on height { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        onHeightChanged: if (!hover) fl.follow()
        property bool hover: false
        onHoverChanged: if (!hover) { kb.scrollDir = 0; fl.follow() }
        function pressKey(p) { kb.moveCaret(kb.caretAt(p.x, p.y).pos) }
        function releaseKey() {}
        Flickable {
            id: fl
            anchors { fill: parent; leftMargin: 12; rightMargin: 10; topMargin: 7; bottomMargin: 7 }
            interactive: false; clip: true; contentHeight: tx.contentHeight; boundsBehavior: Flickable.StopAtBounds
            function follow() {
                if (boxGlide.moving) return
                const r = tx.cursorRectangle
                contentY = Math.max(0, Math.min(Math.max(contentY, r.y + r.height - height), r.y, Math.max(0, contentHeight - height)) )
                if (r.y + r.height > contentY + height) contentY = r.y + r.height - height
            }
            TextEdit {
                id: tx
                enabled: false      // 표시만 함. 누름은 TouchLayer가 받음
                width: fl.width; readOnly: true; activeFocusOnPress: false; selectByMouse: false
                wrapMode: TextEdit.Wrap; textFormat: TextEdit.PlainText; color: kb.holding ? (kb.glass ? "#b9bfc7" : "#878d95") : "white"; font.pixelSize: 19
                text: kb.hide ? "●".repeat(kb.shown.length) : kb.shown
                property bool placing: false      // select()가 textChanged를 다시 일으켜 끝없이 반복되지 않게
                function place() { if (placing) return; placing = true; cursorPosition = Math.max(0, Math.min(kb.caret, length)); if (kb.selecting) select(Math.min(kb.sel0, length), cursorPosition); cursorVisible = true; placing = false; Qt.callLater(fl.follow) }
                selectionColor: "#2f6f9f"; selectedTextColor: "white"
                onTextChanged: place()
                Connections { target: kb; function onCaretChanged() { tx.place() } function onSelectingChanged() { tx.place() } function onSel0Changed() { tx.place() } }
                cursorDelegate: Rectangle { width: 2; color: "#569fcc" }
            }
        }
    }
    // ---------- 후보 줄 (일본어) ----------
    ListView {
        id: candView
        visible: kb.japanese
        x: 6; y: grid.y - 47; width: parent.width - 12; height: 40; interactive: false
        opacity: kb.japanese ? kb.candH / 46 : 0
        orientation: ListView.Horizontal; spacing: 6; clip: true; model: kb.cands
        delegate: Rectangle {
            required property string modelData
            required property int index
            width: Math.max(52, ct.implicitWidth + 28); height: 40; radius: 8
            readonly property bool candidate: true
            color: index === kb.sel ? "#34729a" : kb.deepColor
            Text { id: ct; anchors.centerIn: parent; text: parent.modelData; textFormat: Text.PlainText; color: "white"; font.pixelSize: 19; font.family: "Noto Sans CJK JP" }
            property bool hover: false
            function pressKey() { kb.commitJa(index) }
            function releaseKey() {}
            scale: hover ? 1.05 : 1
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        }
        Text { visible: kb.noField && !kb.cands.length; x: 14; anchors.verticalCenter: parent.verticalCenter; text: "글을 넣을 칸을 먼저 눌러 주세요"; color: "#7f8c8d"; font.pixelSize: 14 }
    }
    component SideKey: Rectangle {
        property string t
        signal tapped()
        property bool hover: false
        property bool down: false
        function pressKey() { down = true }
        function releaseKey() { down = false; tapped() }
        function cancelKey() { down = false }
        width: 52; height: 42; y: box.y + box.height - height; radius: 8; color: down && !hover ? "#569fcc" : kb.plainColor      // 글 상자가 커져도 자판 바로 위에 고정
        scale: down ? 0.96 : hover ? 1.05 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Text { anchors.centerIn: parent; text: parent.t; color: "white"; font.pixelSize: 14 }
    }
    // Enter 키 위: 누르고 있는 동안 아래에서 차오르는 줄, 그리고 "Enter로 닫기"가 켜져 있으면 아래 화살표
    component EnterMark: Item {
        Rectangle {
            id: fill
            x: 6; y: parent.height - 7; height: 3; radius: 1.5; color: "white"; width: 0; visible: kb.enterWaiting && width > 14
            NumberAnimation on width { running: kb.enterWaiting; from: 0; to: fill.parent.width - 12; duration: 2000 }
        }
        Item {
            width: 12; height: 7; anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
            opacity: kb.enterCloses && !fill.visible ? 0.6 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
            Rectangle { width: 8; height: 2; radius: 1; color: "white"; x: -0.5; y: 2.5; rotation: 40 }
            Rectangle { width: 8; height: 2; radius: 1; color: "white"; x: 4.5; y: 2.5; rotation: -40 }
        }
    }
    Rectangle {
        id: notice
        function show(t) { noticeText.text = t; opacity = 1; noticeOff.restart() }
        anchors.centerIn: box; z: 5; width: noticeText.implicitWidth + 28; height: 32; radius: 16; color: "#34729a"; opacity: 0; visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        Text { id: noticeText; anchors.centerIn: parent; color: "white"; font.pixelSize: 15; textFormat: Text.PlainText }
        Timer { id: noticeOff; interval: 1400; onTriggered: notice.opacity = 0 }
    }
    SideKey { id: maskKey; x: box.x + box.width + 6; t: kb.masked ? "표시" : "가리기"; onTapped: kb.masked = !kb.masked }
    SideKey { id: closeKey; x: box.x + box.width + 64; t: "닫기"; onTapped: kb.closeRequested() }

    // ---------- 트랙패드 커서용 (Pads.qml) ----------
    readonly property var dbus: DBus
    readonly property real padTop: japanese ? candView.y : grid.y     // 치는 도중에 후보가 떠도 바뀌지 않게
    // 패드의 맨 위 띠(boxZone)는 글 상자 줄. 상자 높이가 바뀌어도 자판 쪽 위치가 흔들리지 않게 띠 높이는 고정
    readonly property real boxZone: 52
    readonly property Item textBox: box
    function padY(v) { const y = v * (boxZone + height - padTop); return y < boxZone ? box.y + y / boxZone * box.height : padTop + y - boxZone }
    function keyAt(x, y) {       // 그 위치의 키. 키 사이 틈이나 가장자리 밖은 가장 가까운 키
        if (y <= box.y + box.height) return x > closeKey.x - 3 ? closeKey : x > box.x + box.width + 3 ? maskKey : live ? box : null
        if (y < grid.y - 3) {
            if (japanese) for (const d of [0, 7, -7]) { const c = candView.itemAt(x - candView.x + candView.contentX + d, 20); if (c) return c }
            return null
        }
        const rowsUp = Array.from(grid.children).filter(r => r.keyRow), row = rowsUp[Math.max(0, Math.min(rowsUp.length - 1, Math.floor((y - grid.y) / (unit + gap))))]
        if (emoji && row !== rowsUp[4]) return pane.at(x - grid.x, y - grid.y)
        let best = null, d = 1e9
        for (const k of row.children) {
            if (k.pressKey === undefined) continue
            const e = Math.max(k.x - (x - grid.x), (x - grid.x) - k.x - k.width, 0)
            if (e < d) { d = e; best = k }
        }
        return best
    }

    readonly property Item emojiPane: pane
    EmojiPane { id: pane; board: kb; x: grid.x; y: grid.y; width: grid.width; height: 4 * kb.unit + 3 * kb.gap; opacity: kb.emoji ? 1 : 0; visible: opacity > 0; Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.InOutQuad } } }

    // ---------- 자판 ----------
    // 지금 입력 언어의 글자는 크고 희게, 아닌 쪽은 작고 어두운 회색으로. 언어를 바꾸면 부드럽게 넘어갑니다.
    component Face: Item {               // 이모지 단추 그림 (글자들과 같은 흰 선)
        width: 24; height: 24
        Rectangle { anchors.fill: parent; radius: 12; color: "transparent"; border { color: "white"; width: 2 } }
        Rectangle { x: 7; y: 8; width: 3; height: 3.5; radius: 1.5; color: "white" }
        Rectangle { x: 14; y: 8; width: 3; height: 3.5; radius: 1.5; color: "white" }
        Shape { anchors.fill: parent; preferredRendererType: Shape.CurveRenderer
            ShapePath { strokeColor: "white"; strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.RoundCap; startX: 7.3; startY: 14.5; PathQuad { x: 16.7; y: 14.5; controlX: 12; controlY: 20.5 } } }
    }
    component KeyLabel: Text {
        property bool active
        property real at: 0.5
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height * at - height / 2
        textFormat: Text.PlainText; font.pixelSize: Math.round(kb.unit * 0.37)
        color: active ? "white" : (kb.glass ? Qt.rgba(1, 1, 1, 0.62) : "#565d66")
        scale: active ? 1 : 0.68
        Behavior on y { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }
        Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.InOutQuad } }
        Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.InOutQuad } }
    }
    Column {
        id: grid
        x: Math.round((parent.width - kb.boardW) / 2); y: kb.height - 6 - kb.keysH; width: kb.boardW; spacing: kb.gap
        Repeater {
            model: kb.rows
            Row {
                id: row
                required property var modelData
                readonly property bool keyRow: true
                required property int index
                opacity: kb.emoji && index < 4 ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 160; easing.type: Easing.InOutQuad } }
                spacing: kb.gap
                // 글자와 화살표는 정사각형. p는 글자 키 간격의 몇 배인지입니다. 방향키가 오른쪽 끝에서 역 T자(▲ 아래 ▼)가 되도록
                // 글자 묶음은 가운데보다 조금 왼쪽에 있고, 숫자, Q, A, Z 줄이 실제 키보드처럼 0.5, 0.25, 0.5칸씩 어긋나도록 왼쪽 키 폭을 정했습니다.
                // 남는 폭은 나머지 키가 나눠 갖습니다.
                function fixed(k) {
                    const p = k.p
                    if (p) return p * (kb.unit + kb.gap) - kb.gap
                    return ["[", "]", "="].includes(k[0]) ? 0 : k.a === undefined || k.sq || k.one ? kb.unit : 0
                }
                readonly property real units: modelData.reduce((n, k) => n + (fixed(k) ? 0 : k.w || 1), 0)
                readonly property real spare: kb.boardW - kb.gap * (modelData.length - 1) - modelData.reduce((n, k) => n + fixed(k), 0)
                function wOf(k) { return fixed(k) || spare * (k.w || 1) / units }
                Repeater {
                    model: row.modelData
                    Rectangle {
                        id: key
                        required property var modelData
                        readonly property bool ch: modelData.a === undefined
                        readonly property bool lit: !ch && ((modelData.a === "shift" && kb.shift > 0) || (modelData.a === "caps" && kb.caps) || (modelData.a === "ctrl" && kb.ctrl) || (modelData.a === "alt" && kb.alt) || modelData.a === "emoji" && kb.emoji || modelData.a === kb.lang && !kb.emoji)
                        width: row.wOf(modelData)
                        height: kb.unit; radius: 6
                        color: down && !hover ? "#569fcc" : lit ? "#34729a" : (ch && !["`", "\\"].includes(modelData[0])) || modelData.a === "space" ? kb.plainColor : kb.deepColor
                        property bool down: false
                        property bool hover: false          // 트랙패드 커서가 가리키는 중
                        scale: down ? 0.96 : hover ? 1.05 : 1
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                        function pressKey() { down = true; if (modelData.a === "enter") { kb.enterDown(); return } kb.press(modelData); if (!ch && ["back", "del", "left", "right", "up", "down", "space"].includes(modelData.a)) hold.start() }
                        function releaseKey() { down = false; hold.stop(); rep.stop(); if (modelData.a === "enter") kb.flushEnter(); if (["shift", "ctrl", "alt"].includes(modelData.a)) kb.modUp(modelData.a) }
                        readonly property string main: !ch ? (modelData.a === "shift" && kb.shift === 2 ? "Shift 고정" : modelData.a === "space" ? (kb.japanese ? (kb.kana ? "変換" : "日本語") : kb.hangul ? "한국어" : "English") : modelData.t)
                                                     :  ""
                        readonly property bool dual: ch && modelData[3] !== undefined      // 위에 영어, 아래에 한글
                        readonly property bool pair: ch && !dual      // 위에 Shift 기호, 아래에 기본 글자
                        readonly property bool langKey: ["ko", "en", "ja", "emoji"].includes(modelData.a)
                        Behavior on color { enabled: key.langKey; ColorAnimation { duration: 200 } }
                        KeyLabel { visible: key.dual; text: key.dual ? key.modelData[kb.upper && !kb.hangul ? 1 : 0] : ""; active: !kb.hangul; at: kb.japanese ? 0.5 : 0.28 }
                        KeyLabel { visible: key.dual && opacity > 0; text: key.dual ? (kb.hangul && kb.shift && key.modelData[4] || key.modelData[3]) : ""; active: kb.hangul; at: 0.68; opacity: kb.japanese ? 0 : 1 }
                        Text { id: label; anchors.centerIn: parent; text: key.main; visible: !key.ch && key.modelData.a !== "emoji"
                               Behavior on text { enabled: key.modelData.a === "space"; SequentialAnimation { NumberAnimation { target: label; property: "opacity"; to: 0; duration: 80 } PropertyAction {} NumberAnimation { target: label; property: "opacity"; to: 1; duration: 120 } } }
                               textFormat: Text.PlainText; color: "white"; font.pixelSize: key.ch ? Math.round(kb.unit * 0.38) : key.modelData.sq ? 19 : 15 }
                        Face { anchors.centerIn: parent; visible: key.modelData.a === "emoji" }
                        Loader { anchors.fill: parent; active: key.modelData.a === "enter"; sourceComponent: EnterMark {} }
                        KeyLabel { visible: key.pair; text: key.pair ? key.modelData[1] : ""; active: kb.shift > 0; at: 0.28 }
                        KeyLabel { visible: key.pair; text: key.pair ? key.modelData[0] : ""; active: !kb.shift; at: 0.68 }
                        Timer { id: hold; interval: 400; onTriggered: rep.start() }
                        Timer { id: rep; interval: 55; repeat: true; onTriggered: kb.press(key.modelData) }
                    }
                }
            }
        }
    }
}
