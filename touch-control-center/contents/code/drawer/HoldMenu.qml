import QtQuick
import org.kde.kirigami as Kirigami

// 앱을 길게 눌렀을 때 뜨는 손가락 크기의 메뉴
Item {
    id: menu
    property var items: []
    property var done: null
    property var after: null
    property real px: 0
    property real py: 0
    anchors.fill: parent; z: 1000; visible: false

    function show(list, x, y, chosen, closed) {
        const out = []
        for (const a of list) {
            if (!a) continue
            if (a.subActions) { for (const s of Array.from(a.subActions)) out.push(s) } else out.push(a)
        }
        items = out.filter((a, i) => a.type !== "separator" || (i > 0 && i < out.length - 1 && out[i - 1].type !== "separator"))
        done = chosen; after = closed; px = x; py = y; view.contentY = 0
        visible = items.length > 0; pop.restart()
    }
    function close() { if (!visible) return; visible = false; const f = after; done = after = null; if (f) f() }

    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onClicked: menu.close(); onWheel: {} }
    Rectangle {
        id: card
        width: 260; height: Math.min(menu.height - 24, view.contentHeight + 12); radius: 14
        x: Math.max(12, Math.min(menu.width - width - 12, menu.px + 10)); y: Math.max(12, Math.min(menu.height - height - 12, menu.py + 10))
        color: "#f22c2f35"; border { color: "#30ffffff"; width: 1 }
        transformOrigin: Item.TopLeft
        ParallelAnimation { id: pop
            NumberAnimation { target: card; property: "scale"; from: 0.85; to: 1; duration: 140; easing.type: Easing.OutCubic }
            NumberAnimation { target: card; property: "opacity"; from: 0; to: 1; duration: 110 } }
        MouseArea { anchors.fill: parent }
        ListView {
            id: view
            anchors { fill: parent; margins: 6 }
            clip: true; model: menu.items; interactive: contentHeight > height; flickDeceleration: 2000
            delegate: Item {
                id: row
                required property var modelData
                readonly property bool line: modelData.type === "separator"
                readonly property bool usable: !line && modelData.type !== "title" && modelData.enabled !== false
                width: view.width; height: line ? 9 : 42
                Rectangle { visible: row.line; anchors.centerIn: parent; width: parent.width - 12; height: 1; color: "white"; opacity: 0.15 }
                Rectangle { anchors.fill: parent; radius: 9; color: "white"; opacity: area.pressed ? 0.18 : area.containsMouse ? 0.08 : 0 }
                Kirigami.Icon { id: pic; visible: !row.line; source: row.modelData.icon || ""; width: 22; height: 22; x: 10; anchors.verticalCenter: parent.verticalCenter }
                Text { visible: !row.line; anchors { left: pic.right; leftMargin: 10; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                       text: row.modelData.text || ""; textFormat: Text.PlainText; elide: Text.ElideRight; color: "white"; opacity: row.usable ? 1 : 0.5; font.pixelSize: 15 }
                MouseArea { id: area; anchors.fill: parent; enabled: row.usable; hoverEnabled: true
                            onClicked: { const f = menu.done, a = row.modelData; menu.close(); if (f) f(a.actionId, a.actionArgument) } }
            }
        }
    }
}
