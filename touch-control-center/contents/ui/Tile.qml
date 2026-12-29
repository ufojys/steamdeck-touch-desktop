import QtQuick
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

Item {
    id: tile
    property string icon
    property string label
    property string glyph: ""
    property bool on: false
    signal tapped()
    signal held()
    implicitWidth: 92; implicitHeight: 70
    opacity: ma.pressed ? 0.6 : 1
    Rectangle {
        id: circle
        width: 46; height: 46; radius: 23
        anchors.horizontalCenter: parent.horizontalCenter
        color: tile.on ? Kirigami.Theme.highlightColor : Qt.alpha(Kirigami.Theme.textColor, 0.14)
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
        onClicked: m => m.button === Qt.RightButton ? tile.held() : tile.tapped()
        onPressAndHold: tile.held()
    }
}
