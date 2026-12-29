import QtQuick

// 커서는 가리키는 키에 달라붙는 상자와, 그 안에서 손끝을 따라다니는 빛으로 이루어집니다.
// 왼쪽/오른쪽 트랙패드 커서. 왼쪽 패드는 자판 왼쪽 절반, 오른쪽 패드는 오른쪽 절반을 맡습니다(가운데는 조금 겹침).
Item {
    id: pads
    required property var board
    property var cur: ({ l: null, r: null })        // 가리키는 키
    property var held: ({ l: null, r: null })       // 누르고 있는 키
    property var last: ({ l: null, r: null })       // 마지막 손 위치
    readonly property real reach: 1.15              // 패드 끝까지 가지 않아도 가장자리 키에 닿게

    function start() { board.call("Pad", [], "", r => { if (r.isError) { retry.start(); return } safely(r.value); start() }) }
    // 한 번의 오류로 트랙패드 전체가 멈추지 않게, 오류가 나면 누름 상태만 비우고 계속함
    function safely(v) {
        try { handle(JSON.parse(String(board.plain(v)))) }
        catch (e) { console.warn("pads:", e); held = { l: null, r: null }; cur = { l: null, r: null }; left.pushed = right.pushed = false; repeat.name = "" }
    }
    Timer { id: retry; interval: 1000; onTriggered: pads.start() }
    Component.onCompleted: start()

    function place(s, p) {
        const u = Math.max(0, Math.min(1, 0.5 + p[0] / 65534 * reach)), v = Math.max(0, Math.min(1, 0.5 + p[1] / 65534 * reach))
        const w = board.width * 0.54
        return Qt.point((s === "l" ? 0 : board.width - w) + u * w, board.padY(v))
    }
    function inside(k, pt) {     // 지금 키에서 조금 벗어난 정도로는 옮기지 않음 (떨림 방지)
        const q = k.mapFromItem(board, pt.x, pt.y), m = board.unit * 0.14
        return q.x > -m && q.y > -m && q.x < k.width + m && q.y < k.height + m
    }
    function aim(s, p) {
        const c = s === "l" ? left : right
        let k = null
        last[s] = p
        if (p) {
            const pt = place(s, p)
            k = held[s] && held[s].pressKey ? held[s] : (cur[s] && cur[s].pressKey && inside(cur[s], pt) ? cur[s] : board.keyAt(pt.x, pt.y))
            if (k && !k.parent) k = null
            if (k === board.textBox) board.edgeScroll(pt.y)
            c.follow(pt, k)
        } else c.on = false
        if (k === cur[s]) return
        const old = cur[s]; cur[s] = k
        if (old && old.pressKey) old.hover = cur.l === old || cur.r === old      // 후보 버튼은 그새 사라졌을 수 있음
        if (k) { k.hover = true; if (old) board.call("Tick", [new board.dbus.string(s), new board.dbus.bool(false)], "(sb)", null) }
    }
    function handle(m) {
        for (const e of m.e) {
            if (e[0] === "l" || e[0] === "r") {
                const s = e[0]
                if (e[1]) {
                    if (e[2]) aim(s, e[2])
                    if (cur[s]) { held[s] = cur[s]; (s === "l" ? left : right).pushed = true; held[s].pressKey((s === "l" ? left : right).pt); board.call("Tick", [new board.dbus.string(s), new board.dbus.bool(true)], "(sb)", null) }
                } else if (held[s]) { (s === "l" ? left : right).pushed = false; const k = held[s]; held[s] = null; try { k.releaseKey() } catch (x) {} }      // 누르는 사이 사라진 버튼(후보, 이모지)일 수 있음
            } else button(e[0], e[1])
        }
        aim("l", m.l); aim("r", m.r)
        if (board.emoji) board.emojiPane.edge([[cur.l, left], [cur.r, right]].filter(v => v[0] && v[0].emojiCell).map(v => v[1].pt.y))
    }
    function fire(name) {        // 이모지 판에서는 십자 키 위/아래로 넘겨 봄
        if (board.emoji && (name === "up" || name === "down")) board.emojiPane.rowStep(name === "up" ? -1 : 1)
        else board.press({ a: name })
    }
    function button(name, on) {
        if (name === "close") { if (!on) board.closeRequested(); return }     // 뗄 때 닫아야 스팀이 같은 버튼을 다시 받지 않음
        if (name === "lang") { if (on) board.press({ a: board.lang === "ko" ? "en" : board.lang === "en" ? "ja" : "ko" }); return }
        if (name === "enter") { if (on) board.enterDown(); else board.flushEnter(); return }
        if (on) fire(name)
        else if (name === "shift" || name === "alt") board.modUp(name)
        const rep = ["back", "space", "left", "right", "up", "down"].includes(name)
        if (rep) { repeat.name = on ? name : ""; repeat.stop(); wait.stop(); if (on) wait.start() }
    }
    Timer { id: wait; interval: 400; onTriggered: repeat.start() }
    Timer { id: repeat; property string name; interval: 55; repeat: true; onTriggered: if (name) pads.fire(name) }

    // 후보가 바뀌거나 자판이 움직이면 손을 움직이지 않아도 상자를 새 위치에 맞춤
    function refresh() { for (const s of ["l", "r"]) if (last[s] && !held[s]) aim(s, last[s]) }
    Connections { target: pads.board; function onScrolled() { pads.refresh() } function onShownChanged() { Qt.callLater(pads.refresh) } function onCandsChanged() { Qt.callLater(pads.refresh) } function onTopYChanged() { Qt.callLater(pads.refresh) } }

    component Cursor: Item {
        id: c
        property color tint
        property bool on: false
        property bool pushed: false
        property bool bar: false
        property point pt
        property rect box: Qt.rect(0, 0, 0, 0)
        function follow(p, k) {
            pt = p
            bar = !!k && k === pads.board.textBox          // 글 상자 안에서는 글자 사이에 붙는 세로 막대
            const m = bar ? 1 : 4, n = pads.board.unit * 0.5
            const q = bar ? pads.board.caretAt(p.x, p.y).rect : k ? k.parent.mapToItem(pads, k.x, k.y, k.width, k.height) : Qt.rect(p.x - n / 2, p.y - n / 2, n, n)
            if (!on) { snap.enabled = false; box = Qt.rect(p.x - n / 4, p.y - n / 4, n / 2, n / 2); snap.enabled = true; on = true }   // 닿은 곳에서 작게 시작해 키로 커짐
            const t = Qt.rect(q.x - m, q.y - m, q.width + 2 * m, q.height + 2 * m)
            if (t.x !== box.x || t.y !== box.y || t.width !== box.width || t.height !== box.height) box = t
        }
        // 상자 중심에서 손끝까지 (-1..1): 상자가 손끝 쪽으로 살짝 끌려감
        readonly property real dx: box.width ? Math.max(-1, Math.min(1, (pt.x - box.x - box.width / 2) / (box.width / 2))) : 0
        readonly property real dy: box.height ? Math.max(-1, Math.min(1, (pt.y - box.y - box.height / 2) / (box.height / 2))) : 0
        opacity: on ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: c.on ? 70 : 220 } }

        // 손끝의 빛
        Canvas {
            readonly property real d: Math.round(pads.board.unit * 2.3)
            width: d; height: d; x: c.pt.x - d / 2; y: c.pt.y - d / 2
            scale: c.pushed ? 1.25 : 1; opacity: c.pushed ? 0.85 : 0.7
            Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
            onPaint: {
                const g = getContext("2d"), r = width / 2, f = g.createRadialGradient(r, r, 0, r, r, r); g.reset()
                const a = v => Qt.rgba(c.tint.r, c.tint.g, c.tint.b, v)
                f.addColorStop(0, a(0.5)); f.addColorStop(0.35, a(0.24)); f.addColorStop(1, a(0)); g.fillStyle = f; g.fillRect(0, 0, width, height)
            }
            onWidthChanged: requestPaint()
        }
        // 키에 달라붙는 상자
        Rectangle {
            x: c.box.x; y: c.box.y; width: c.box.width; height: c.box.height; radius: Math.min(11, height / 2, width / 2)
            color: Qt.rgba(c.tint.r, c.tint.g, c.tint.b, c.pushed ? 0.28 : 0.14)
            border { width: 2; color: Qt.lighter(c.tint, c.pushed ? 1.35 : 1.1) }
            scale: c.pushed ? 0.93 : 1
            transform: Translate { x: c.bar ? 0 : c.dx * 3; y: c.bar ? 0 : c.dy * 3 }
            Behavior on x { enabled: snap.enabled; SpringAnimation { spring: 7; damping: 0.42; epsilon: 0.3 } }
            Behavior on y { enabled: snap.enabled; SpringAnimation { spring: 7; damping: 0.42; epsilon: 0.3 } }
            Behavior on width { enabled: snap.enabled; SpringAnimation { spring: 7; damping: 0.5; epsilon: 0.3 } }
            Behavior on height { enabled: snap.enabled; SpringAnimation { spring: 7; damping: 0.5; epsilon: 0.3 } }
            Behavior on scale { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 90 } }
        }
        QtObject { id: snap; property bool enabled: true }
    }
    Cursor { id: left; tint: "#4fc3ff" }
    Cursor { id: right; tint: "#ffb04c" }
}
