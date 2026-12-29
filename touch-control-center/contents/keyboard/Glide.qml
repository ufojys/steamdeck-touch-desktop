import QtQuick

// 아이패드(UIScrollView)와 같은 스크롤 물리. Flickable의 contentX/contentY를 직접 움직입니다.
// - 관성: 1ms마다 속도 x0.998
// - 끝을 넘기면: 당긴 거리가 고무줄처럼 줄어듦 (계수 0.55)
// - 돌아올 때: 출렁이지 않는 스프링(임계 감쇠). 넘어갈 때의 속도를 그대로 이어받음
Item {
    id: g
    required property Flickable view
    property bool horizontal: false
    readonly property real size: horizontal ? view.width : view.height
    readonly property real end: Math.max(0, (horizontal ? view.contentWidth : view.contentHeight) - size)
    readonly property bool moving: mode !== ""
    readonly property real rate: 0.998
    readonly property real stiff: 0.0109        // 1/ms, 약 0.6초에 제자리
    property string mode: ""                    // drag, fling, spring
    property real raw: 0                        // 고무줄 효과를 뺀 손가락 위치
    property real vel: 0                        // px/ms
    property real goal: 0
    property var trail: []
    signal moved()

    function get() { return horizontal ? view.contentX - view.originX : view.contentY - view.originY }
    function put(p) { if (horizontal) view.contentX = p + view.originX; else view.contentY = p + view.originY; moved() }
    function clamp(p) { return Math.max(0, Math.min(end, p)) }
    function rubber(p) { const c = clamp(p), x = Math.abs(p - c); return x === 0 ? p : c + Math.sign(p - c) * (1 - 1 / (x * 0.55 / size + 1)) * size }
    function unrubber(p) { const c = clamp(p), x = Math.min(Math.abs(p - c), size * 0.95); return x === 0 ? p : c + Math.sign(p - c) * (1 / (1 - x / size) - 1) * size / 0.55 }

    function stop() { mode = ""; vel = 0 }
    function jump(p) { stop(); put(p) }
    // 움직이던 중이면 그 자리에서 멈추고 true (그 누름은 선택으로 치지 않음)
    function grab() { const was = (mode === "fling" && Math.abs(vel) > 0.04) || (mode === "spring" && Math.abs(get() - goal) > 3); mode = "drag"; vel = 0; raw = unrubber(get()); trail = []; return was }
    function drag(d, now) { raw += d; put(rubber(raw)); trail.push([now, raw]); while (trail.length > 2 && now - trail[0][0] > 90) trail.shift() }
    function release(now) {
        const a = trail[0], b = trail[trail.length - 1]
        let v = a && b && b[0] > a[0] && now - b[0] < 60 ? (b[1] - a[1]) / (b[0] - a[0]) : 0      // 멈췄다가 떼면 관성 없음
        v = Math.max(-8, Math.min(8, v))
        const p = get()
        if (p < 0 || p > end) { vel = v * 0.55; goal = clamp(p); mode = "spring" }
        else if (Math.abs(v) > 0.05) { vel = v; mode = "fling" }
        else stop()
    }
    function to(p) { goal = clamp(p); if (mode !== "spring") { vel = 0; mode = "spring" } }        // 부드럽게 이동
    function by(d) { to((mode === "spring" ? goal : get()) + d) }

    function step(dt) {
        let p = get()
        if (mode === "fling") {
            const k = Math.pow(rate, dt), q = p + vel * (1 - k) / -Math.log(rate)
            if (q < 0 || q > end) {             // 끝에 닿은 순간의 속도로 스프링에 넘김
                goal = clamp(q); const need = (goal - p) / vel * -Math.log(rate), t = need < 1 ? Math.log(1 - need) / Math.log(rate) : dt
                vel *= Math.pow(rate, t); put(goal); mode = "spring"; step(Math.max(0, dt - t)); return
            }
            vel *= k; put(q)
            if (Math.abs(vel) < 0.01) stop()
        } else if (mode === "spring") {
            const x = p - goal, e = Math.exp(-stiff * dt), b = vel + stiff * x, n = (x + b * dt) * e
            vel = (b - stiff * (x + b * dt)) * e
            if (Math.abs(n) < 0.3 && Math.abs(vel) < 0.01) { const t = goal; stop(); put(t) } else put(goal + n)
        }
    }
    FrameAnimation { running: g.mode === "fling" || g.mode === "spring"; onTriggered: g.step(Math.min(50, frameTime * 1000)) }

    // 움직일 때만 나타나는 가는 막대
    Rectangle {
        readonly property real len: Math.max(24, g.size * g.size / (g.size + g.end) - over)
        readonly property real at: g.horizontal ? g.view.contentX - g.view.originX : g.view.contentY - g.view.originY
        readonly property real over: Math.max(0, -at, at - g.end)
        readonly property real pos: g.end ? Math.max(0, Math.min(1, at / g.end)) * (g.size - len) : 0
        parent: g.view.parent
        x: g.view.x + (g.horizontal ? pos : g.view.width - 5); y: g.view.y + (g.horizontal ? g.view.height - 4 : pos)
        width: g.horizontal ? len : 4; height: g.horizontal ? 4 : len; radius: 2; color: "#c8ffffff"
        opacity: g.moving && g.end > 0 ? g.view.opacity : 0; visible: opacity > 0 && g.view.visible
        Behavior on opacity { NumberAnimation { duration: g.moving ? 80 : 350 } }
    }
}
