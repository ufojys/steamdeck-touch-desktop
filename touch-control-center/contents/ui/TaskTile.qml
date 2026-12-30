import QtQuick
import QtQuick.Effects
import org.kde.kirigami as Kirigami

// 작업 표시줄 아이콘 하나를 아이패드처럼 모서리가 둥근 네모로 그립니다. 원래 아이콘(icon)은 투명하게만 해 둡니다.
// 네모를 꽉 채우는 아이콘은 모서리만 둥글게 자르고, 동그라미 같은 모양은 가장자리 색을 바깥으로 늘려 흐리게 칠한 판에 올립니다.
Item {
    id: tile
    required property Item icon
    property Item frame: null            // 원래의 각진 배경. 투명하게 하고 둥근 배경으로 대신함
    property real ratio: 0.8
    property bool full: false
    property var edge: []                // 방향별 가장자리 색
    onEdgeChanged: plate.requestPaint()
    property rect box: Qt.rect(0, 0, 1, 1)          // 그림이 실제로 차지하는 부분 (0..1)
    readonly property real corner: width * 0.23
    // 닿는 순간 작아지고, 앱이 뜨는 동안에는 숨쉬듯 움직임
    readonly property Item task: parent ? parent.parent : null
    readonly property bool starting: !!task && !!task.model && task.model.IsStartup === true
    readonly property bool down: touch.active && Math.abs(touch.point.position.x - touch.point.pressPosition.x) + Math.abs(touch.point.position.y - touch.point.pressPosition.y) < 24
    property real press: down ? 0.86 : 1
    Behavior on press { Soft { response: tile.down ? 0.14 : 0.34; ratio: tile.down ? 1 : 0.62 } }
    property real breath: 1
    scale: press * breath
    PointHandler { id: touch; parent: tile.task; acceptedButtons: Qt.LeftButton }
    SequentialAnimation {
        running: tile.starting && Kirigami.Units.longDuration > 1; loops: Animation.Infinite
        NumberAnimation { target: tile; property: "breath"; to: 0.84; duration: 420; easing.type: Easing.InOutSine }
        NumberAnimation { target: tile; property: "breath"; to: 1; duration: 420; easing.type: Easing.InOutSine }
        onRunningChanged: if (!running) rest.restart()
    }
    // KDE의 동그란 기다림 표시는 네모 아이콘과 겹치므로 숨김 (애니메이션을 꺼 둔 경우에는 그대로 둠)
    Timer {
        interval: 50; repeat: true; triggeredOnStart: true; running: tile.starting && Kirigami.Units.longDuration > 1
        onTriggered: tile.hideRing()
    }
    function hideRing() { for (const c of Array.from(parent.children)) if (c !== tile && c.item && c.item.running !== undefined) c.item.opacity = 0 }
    NumberAnimation { id: rest; target: tile; property: "breath"; to: 1; duration: 180; easing.type: Easing.OutCubic }
    anchors.centerIn: parent
    width: Math.round(Math.min(parent.width, parent.height) * ratio); height: width; z: -1

    Rectangle {
        readonly property string mood: tile.frame ? tile.frame.basePrefix : ""       // "": 실행 안 함, focus: 지금 쓰는 창
        anchors { fill: parent; margins: -Math.round(tile.width * 0.1) }
        radius: tile.corner - anchors.margins
        color: mood === "attention" ? Kirigami.Theme.neutralTextColor : mood === "focus" ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
        opacity: mood === "attention" ? 0.6 : mood === "focus" ? 0.55 : mood === "minimized" ? 0.08 : mood === "normal" ? 0.16 : tile.frame && tile.frame.isHovered ? 0.1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
    // 아이콘 가장자리의 색을 방향마다 바깥으로 늘려 칠하고, 흐리게 한 뒤 살짝 어둡게 한 판
    Item {
        anchors.fill: parent; visible: !tile.full && tile.edge.length > 0
        layer.enabled: visible; layer.smooth: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: mask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
        Canvas {
            id: plate
            anchors { fill: parent; margins: -Math.round(tile.width * 0.4) }      // 흐려도 가장자리가 비지 않게 네모보다 크게
            visible: false; renderTarget: Canvas.Image
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d"), w = width, h = height, n = tile.edge.length
                c.reset(); if (!n) return
                for (let i = 0; i < n; i++) {
                    const a = (i - 0.6) / n * 2 * Math.PI, b = (i + 1.1) / n * 2 * Math.PI
                    c.fillStyle = tile.edge[i]; c.beginPath(); c.moveTo(w / 2, h / 2); c.lineTo(w / 2 + w * Math.cos(a), h / 2 + w * Math.sin(a)); c.lineTo(w / 2 + w * Math.cos(b), h / 2 + w * Math.sin(b)); c.closePath(); c.fill()
                }
            }
        }
        MultiEffect { anchors.fill: plate; source: plate; autoPaddingEnabled: false; blurEnabled: true; blur: 1; blurMax: Math.max(8, Math.round(tile.width * 0.5)) }
        Rectangle { anchors.fill: parent; color: "black"; opacity: 0.22 }
    }
    Item {
        id: face
        anchors.fill: parent
        layer.enabled: tile.full; layer.smooth: true
        layer.effect: MultiEffect { maskEnabled: true; maskSource: mask; maskThresholdMin: 0.5; maskSpreadAtMin: 1 }
        Kirigami.Icon {
            id: art
            readonly property real k: tile.full ? 1 / Math.min(tile.box.width, tile.box.height) : 0.86 / Math.max(tile.box.width, tile.box.height)
            width: tile.width * k; height: width
            x: tile.width / 2 - (tile.box.x + tile.box.width / 2) * width; y: tile.height / 2 - (tile.box.y + tile.box.height / 2) * height
            source: tile.icon.source; active: tile.icon.active; roundToIconSize: false; animated: false
            onSourceChanged: look.restart()
        }
    }
    Item { id: mask; anchors.fill: parent; visible: false; layer.enabled: true; Rectangle { anchors.fill: parent; radius: tile.corner } }

    // 아이콘이 네모를 채우는 모양인지 한 번만 살펴봄
    Timer { id: look; interval: 250; running: true; onTriggered: art.grabToImage(r => { shot.keep = r; shot.source = r.url }, Qt.size(96, 96)) }
    Image { id: shot; property var keep: null; visible: false; cache: false; onStatusChanged: if (status === Image.Ready) probe.requestPaint() }
    Canvas {
        id: probe
        readonly property int n: 96
        width: n; height: n; opacity: 0; renderTarget: Canvas.Image
        onPaint: {
            if (shot.status !== Image.Ready) return
            const c = getContext("2d"); c.clearRect(0, 0, n, n); c.drawImage(shot, 0, 0, n, n)
            const d = c.getImageData(0, 0, n, n).data; let a = n, b = n, x = -1, y = -1, count = 0
            for (let i = 0; i < n * n; i++) if (d[i * 4 + 3] > 150) { const u = i % n, v = (i - u) / n; count++; a = Math.min(a, u); x = Math.max(x, u); b = Math.min(b, v); y = Math.max(y, v) }
            Qt.callLater(() => { shot.source = ""; shot.keep = null })
            if (x < 0) return
            const w = x - a + 1, h = y - b + 1, cx = a + w / 2, cy = b + h / 2, N = 120, raw = []
            // 바깥에서 가운데로 들어오며 처음 만나는 불투명한 곳의 색 (테두리의 번진 점은 건너뜀)
            for (let i = 0; i < N; i++) {
                const ca = Math.cos(i / N * 2 * Math.PI), sa = Math.sin(i / N * 2 * Math.PI); let hit = null
                for (let r = n * 0.71; r > 2 && !hit; r -= 0.5) {
                    const u = Math.floor(cx + r * ca), v = Math.floor(cy + r * sa)
                    if (u < 0 || v < 0 || u >= n || v >= n || d[(v * n + u) * 4 + 3] < 230) continue
                    let s = [0, 0, 0], k = 0
                    for (let q = 2; q <= 5; q++) { const o = (Math.floor(cy + (r - q) * sa) * n + Math.floor(cx + (r - q) * ca)) * 4; if (d[o + 3] > 200) { s[0] += d[o]; s[1] += d[o + 1]; s[2] += d[o + 2]; k++ } }
                    if (k) hit = s.map(t => t / k)
                }
                raw.push(hit)
            }
            const out = []
            for (let i = 0; i < N; i++) { let s = [0, 0, 0], k = 0; for (let q = -3; q <= 3; q++) { const t = raw[(i + q + N) % N]; if (t) { s[0] += t[0]; s[1] += t[1]; s[2] += t[2]; k++ } } out.push(k ? Qt.rgba(s[0] / k / 255, s[1] / k / 255, s[2] / k / 255, 1) : Qt.rgba(0.5, 0.5, 0.5, 1)) }
            tile.box = Qt.rect(a / n, b / n, w / n, h / n)
            tile.full = count / (w * h) > 0.9 && Math.abs(w - h) <= 6
            tile.edge = out
        }
    }
    Component.onCompleted: { icon.opacity = 0; if (frame) frame.opacity = 0 }
    Component.onDestruction: { if (icon) icon.opacity = 1; if (frame) frame.opacity = 1 }
}
