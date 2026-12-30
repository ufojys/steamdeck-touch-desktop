import QtQuick
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

Item {
    id: tile
    property string icon
    property string label
    property string glyph: ""
    property bool on: false
    property bool toggles: false         // 켜고 끄는 버튼: 결과를 기다리지 않고 누른 순간 색을 바꿈
    property var guess: null
    readonly property bool lit: guess === null ? on : guess
    signal tapped()
    signal held()
    signal switched(bool to)
    onOnChanged: if (guess === on) guess = null
    Timer { id: giveUp; interval: 5000; onTriggered: tile.guess = null }      // 실제로 바뀌지 않았으면 원래 색으로
    implicitWidth: 92; implicitHeight: 70
    Rectangle {
        id: circle
        width: 46; height: 46; radius: 23
        anchors.horizontalCenter: parent.horizontalCenter
        color: tile.lit ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, ma.pressed ? 0.26 : 0.14)
        Behavior on color { ColorAnimation { duration: ma.pressed ? 60 : Kirigami.Units.longDuration } }
        scale: ma.pressed ? 0.88 : 1
        Behavior on scale { Soft { response: ma.pressed ? 0.16 : 0.32; ratio: ma.pressed ? 1 : 0.7 } }
        Kirigami.Icon { visible: !tile.glyph; anchors.centerIn: parent; width: 24; height: 24; source: tile.icon }
        PC3.Label { visible: !!tile.glyph; anchors.centerIn: parent; text: tile.glyph; font.pixelSize: 20; font.bold: true }
    }
    PC3.Label {
        anchors { top: circle.bottom; topMargin: 3; horizontalCenter: parent.horizontalCenter }
        width: parent.width; horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
        text: tile.label; textFormat: Text.PlainText; font.pixelSize: 12
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: m => {
            if (m.button === Qt.RightButton) return tile.held()
            if (tile.toggles) { const to = !tile.lit; tile.guess = to; giveUp.restart(); tile.switched(to) }
            tile.tapped()
        }
        onPressAndHold: tile.held()
    }
}
