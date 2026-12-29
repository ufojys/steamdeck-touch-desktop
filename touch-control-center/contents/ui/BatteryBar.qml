import QtQuick

// 배터리 막대. 색은 잔량에 따라 빨강 → 노랑 → 초록. 충전 중에는 빛이 한 번씩 지나가고, 빨리 충전될수록 자주 지나감.
// 계속 움직이지 않고 지나갈 때만 화면을 다시 그리므로 처리량이 거의 들지 않습니다.
Item {
    id: bar
    property int percent: 0
    property bool charging: false
    property real msecToFull: 0
    property color track: "white"
    property bool always: false             // 시험용: 쉬지 않고 움직임
    readonly property real perHour: charging && msecToFull > 0 ? (100 - percent) * 3600000 / msecToFull : 0      // 시간당 충전되는 %
    readonly property int period: perHour > 0 ? Math.round(1000 * Math.max(1.4, Math.min(9, 22 / Math.pow(perHour, 0.62)))) : 5000
    readonly property color level: percent <= 15 ? "#e5484d" : percent >= 60 ? "#46b45a" : Qt.hsva(0.01 + 0.35 * (percent - 15) / 45, 0.68, 0.88, 1)

    Rectangle { anchors.fill: parent; radius: height / 2; color: bar.track; opacity: 0.22 }
    Rectangle {
        id: fill
        width: Math.max(height, parent.width * Math.min(100, bar.percent) / 100); height: parent.height; radius: height / 2
        color: bar.level
        Behavior on color { ColorAnimation { duration: 400 } }
        Item {
            anchors { fill: parent; leftMargin: 1; rightMargin: 1 }
            clip: true; visible: bar.charging
            Rectangle {
                id: shine
                width: Math.max(14, bar.width * 0.3); height: parent.height; x: -width
                gradient: Gradient { orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#00ffffff" } GradientStop { position: 0.6; color: "#d0ffffff" } GradientStop { position: 1; color: "#00ffffff" } }
            }
        }
    }
    XAnimator { id: sweep; target: shine; from: -shine.width; to: fill.width; duration: 900; easing.type: Easing.InOutSine; loops: bar.always ? Animation.Infinite : 1; running: bar.always }
    Timer { interval: bar.period; repeat: true; triggeredOnStart: true; running: bar.charging && bar.visible && !bar.always; onTriggered: sweep.restart() }
}
