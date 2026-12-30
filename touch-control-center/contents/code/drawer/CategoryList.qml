import QtQuick
import org.kde.kirigami as Kirigami

// 통합 메뉴의 왼쪽 분류 목록 (시작 메뉴의 분류와 같음). 고른 분류의 앱이 오른쪽에 펼쳐집니다.
Rectangle {
    id: side
    property var source                     // Kicker.RootModel
    property int current: -1
    property int revision: 0                // 목록이 새로 만들어지면 모델을 다시 가져오게 함
    readonly property var chosen: { revision; return source && current >= 0 && current < source.count ? (current === 0 ? source.favoritesModel : source.modelForRow(current)) : null }
    signal picked()
    property color ink: "white"             // 글자색. 밝은 테마에서는 어둡게
    radius: 16; color: Qt.alpha(ink, 0.06)

    function start() { if (current < 0 && source && source.count > 0) current = Math.min(1, source.count - 1) }     // 처음에는 "모든 앱"
    Connections { target: side.source; function onCountChanged() { side.start() } function onRefreshed() { side.revision++; side.start() } }
    Component.onCompleted: start()

    ListView {
        id: list
        anchors { fill: parent; margins: 6 }
        clip: true; model: side.source; spacing: 2
        boundsBehavior: Flickable.DragAndOvershootBounds; flickDeceleration: 2000
        delegate: Item {
            id: row
            required property int index
            required property var model
            readonly property bool line: model.isSeparator === true
            width: list.width; height: line ? 9 : 39
            Rectangle { visible: row.line; anchors.centerIn: parent; width: parent.width - 20; height: 1; color: side.ink; opacity: 0.15 }
            Rectangle {
                anchors.fill: parent; radius: 11; visible: !row.line
                color: row.index === side.current ? Kirigami.Theme.highlightColor : side.ink
                opacity: row.index === side.current ? 0.75 : area.pressed ? 0.14 : area.containsMouse ? 0.06 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }
            Kirigami.Icon { id: pic; visible: !row.line; source: row.model.decoration; width: 24; height: 24; x: 10; anchors.verticalCenter: parent.verticalCenter }
            Text {
                visible: !row.line
                anchors { left: pic.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                text: row.model.display ?? ""; textFormat: Text.PlainText; elide: Text.ElideRight; color: row.index === side.current ? "white" : side.ink; font.pixelSize: 15
            }
            MouseArea { id: area; anchors.fill: parent; enabled: !row.line; hoverEnabled: true; onClicked: { side.current = row.index; side.picked() } }
        }
    }
    MouseArea { anchors.fill: parent; z: -1 }        // 빈 곳을 눌러도 메뉴가 닫히지 않게
}
