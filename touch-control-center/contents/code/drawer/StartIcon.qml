import QtQuick

// 시작 단추: 작업 표시줄 아이콘과 같은 크기의 둥근 네모에 앱 격자 무늬
Item {
    id: start
    property bool open: false
    property bool hover: false
    property bool down: false
    readonly property real side: Math.round(Math.min(width, height) * 0.8)
    Rectangle {
        anchors.centerIn: parent; width: start.side * 1.2; height: width; radius: start.side * 0.33
        color: "white"; opacity: start.open ? 0.28 : start.hover ? 0.1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
    Rectangle {
        id: tile
        anchors.centerIn: parent; width: start.side; height: width; radius: width * 0.23
        gradient: Gradient { GradientStop { position: 0; color: "#4c9bf5" } GradientStop { position: 1; color: "#1f55c4" } }
        scale: start.down ? 0.92 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
        Rectangle { anchors.fill: parent; radius: parent.radius; color: "transparent"; border { color: "#38ffffff"; width: 1 } }
        Grid {
            anchors.centerIn: parent; columns: 2; spacing: Math.round(tile.width * 0.1)
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: Math.round(tile.width * 0.23); height: width
                    radius: index === 3 ? width / 2 : width * 0.3
                    color: "white"; opacity: index === 3 ? 0.75 : 1
                }
            }
        }
    }
}
