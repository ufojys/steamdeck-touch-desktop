import QtQuick

// 손가락(또는 마우스) 누름을 자판에 전달합니다. 자판 아래쪽 끝을 기준으로 위치를 맞춥니다.
MultiPointTouchArea {
    id: area
    required property var board
    property var acts: ({})
    maximumTouchPoints: 10
    function at(t) { return Qt.point(t.x, t.y - height + board.height) }
    onPressed: pts => { for (const t of pts) {
        const p = at(t), k = board.keyAt(p.x, p.y)
        if (!k) { board.tapNothing(p.y); continue }
        const slide = k === board.textBox || k.candidate === true      // 밀어서 넘길 수 있는 곳은 뗄 때 처리
        acts[t.pointId] = { k: k, slide: slide, from: p, last: p, moved: slide && board.glideOf(k).grab(), glide: slide ? board.glideOf(k) : null }
        if (!slide) k.pressKey(p)
    } }
    onUpdated: pts => { for (const t of pts) {
        const a = acts[t.pointId]; if (!a || !a.slide) continue
        const p = at(t)
        if (!a.moved && (a.glide.horizontal ? Math.abs(p.x - a.from.x) : Math.abs(p.y - a.from.y)) > 8) a.moved = true
        if (a.moved) a.glide.drag(a.glide.horizontal ? a.last.x - p.x : a.last.y - p.y, Date.now())
        a.last = p
    } }
    function end(pts, ok) { for (const t of pts) {
        const a = acts[t.pointId]; if (!a) continue
        delete acts[t.pointId]
        try {      // 누르는 사이 사라진 버튼이어도 나머지 손가락은 처리함
            if (a.slide) { a.glide.release(Date.now()); if (ok && !a.moved && a.k && a.k.pressKey) a.k.pressKey(a.from) }
            else if (ok || !a.k.cancelKey) a.k.releaseKey(); else a.k.cancelKey()
        } catch (e) { console.warn("touch:", e) }
    } }
    onReleased: pts => end(pts, true)
    onCanceled: pts => end(pts, false)
    // 자판 위에서는 마우스 커서를 숨김
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.NoButton; hoverEnabled: true; cursorShape: Qt.BlankCursor }
}
