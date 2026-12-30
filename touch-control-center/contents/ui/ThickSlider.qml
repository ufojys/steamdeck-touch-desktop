import QtQuick
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

// 손가락으로 미는 굵은 막대. 어디를 잡아도 그 자리에서부터 민 만큼 움직이고, 살짝 누르면 누른 곳까지 부드럽게 갑니다.
// 끝을 넘겨 밀면 막대가 조금 늘어났다가 돌아옵니다.
Item {
    id: bar
    property real value: 0               // 0..1, 밖에서 읽어 온 값
    property real least: 0
    property string icon
    property string label
    property bool dim: false
    property bool known: true            // 값을 처음 읽기 전에는 움직이지 않고 바로 표시
    property bool iconButton: false      // 아이콘을 누르면 따로 동작
    signal moved(real to)
    signal iconTapped()

    readonly property bool busy: hold || settle.running || wheelRest.running      // 이때는 밖의 값을 따르지 않음
    property bool hold: false            // 손가락이 닿아 있음. 이때는 스프링 없이 손가락을 그대로 따라감
    property real local: 0
    property real shown: busy ? local : value
    property real pull: 0                // 끝을 넘긴 정도 (-1..1)
    readonly property real span: width - height
    implicitHeight: 42
    activeFocusOnTab: true

    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.onIncreaseAction: step(0.05)
    Accessible.onDecreaseAction: step(-0.05)
    Keys.onRightPressed: step(0.05)
    Keys.onUpPressed: step(0.05)
    Keys.onLeftPressed: step(-0.05)
    Keys.onDownPressed: step(-0.05)

    function clamp(v) { return Math.max(least, Math.min(1, v)) }
    function send(v) { const n = Math.round(clamp(v) * 100) / 100, was = Math.round(local * 100) / 100; local = clamp(v); if (n !== was) moved(n) }
    function step(d) { if (!busy) local = value; wheelRest.restart(); send(local + d) }

    Behavior on shown { enabled: bar.known && !bar.hold; Soft { response: 0.32 } }
    Behavior on pull { enabled: !bar.hold; Soft { response: 0.35; ratio: 0.75 } }
    Timer { id: settle; interval: 700 }
    Timer { id: wheelRest; interval: 700 }

    Item {
        id: body
        anchors.fill: parent
        transform: Scale { origin.x: bar.pull > 0 ? 0 : body.width; origin.y: body.height / 2; xScale: 1 + Math.abs(bar.pull) * 0.035; yScale: 1 - Math.abs(bar.pull) * 0.1 }
        Rectangle { anchors.fill: parent; radius: height / 2; color: Kirigami.Theme.textColor; opacity: bar.hold ? 0.2 : 0.14; Behavior on opacity { NumberAnimation { duration: 120 } } }
        Rectangle {
            width: parent.height + bar.span * Math.max(0, Math.min(1, bar.shown)); height: parent.height; radius: height / 2
            color: "#f4f4f6"; opacity: bar.dim ? 0.45 : 1
            border { width: 1; color: "#18000000" }
            Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }
        }
        Kirigami.Icon { source: bar.icon; isMask: true; color: "#3a3a3e"; width: 22; height: 22; x: (parent.height - width) / 2; anchors.verticalCenter: parent.verticalCenter }
        PC3.Label {
            id: num
            readonly property bool over: bar.shown * bar.span + bar.height > x + width / 2
            anchors { right: parent.right; rightMargin: 16; verticalCenter: parent.verticalCenter }
            text: Math.round(bar.local * 100) + "%"; font { pixelSize: 14; bold: true; features: ({ "tnum": 1 }) }
            color: over ? "#3a3a3e" : Kirigami.Theme.textColor
            opacity: ma.dragging || settle.running || wheelRest.running ? 0.85 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
        }
        Rectangle { anchors { fill: parent; margins: -2 }
                    radius: height / 2; visible: bar.activeFocus && bar.keyed; color: "transparent"; border { width: 2; color: Kirigami.Theme.highlightColor } }
    }
    property bool keyed: false
    onActiveFocusChanged: keyed = activeFocus && !ma.pressed

    MouseArea {
        id: ma
        property bool dragging: false
        property real x0: 0
        property real v0: 0
        anchors.fill: parent
        preventStealing: true
        onPressed: m => { x0 = m.x; v0 = bar.shown; bar.hold = true; bar.local = v0; settle.stop(); wheelRest.stop() }      // 움직이던 중이면 그 자리에서 잡힘
        onPositionChanged: m => {
            if (!dragging) { if (Math.abs(m.x - x0) < 6) return; dragging = true; x0 += m.x > x0 ? 6 : -6 }      // 살짝 떨린 것은 밀기로 치지 않음. 넘는 순간 튀지 않게 그만큼 뺌
            const raw = v0 + (m.x - x0) / bar.span, over = raw > 1 ? raw - 1 : raw < bar.least ? raw - bar.least : 0
            bar.send(raw)
            const far = Math.abs(over) * bar.span
            bar.pull = Math.sign(over) * (1 - 1 / (far * 0.55 / 60 + 1))
        }
        onReleased: m => {
            const drag = dragging; dragging = false; if (drag || !bar.iconButton || m.x >= bar.height) settle.restart()
            bar.hold = false; bar.pull = 0
            if (!drag && bar.iconButton && m.x < bar.height) return bar.iconTapped()
            if (!drag) bar.send((m.x - bar.height / 2) / bar.span)
        }
        onCanceled: { settle.restart(); dragging = false; bar.hold = false; bar.pull = 0 }
        onWheel: w => { if (w.angleDelta.y) bar.step(w.angleDelta.y / 120 * 0.05) }
    }
}
