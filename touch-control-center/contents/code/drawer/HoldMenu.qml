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
    property bool open: false
    anchors.fill: parent; z: 1000; visible: open || grow.value > 0.01
    SoftValue { id: grow; to: menu.open ? 1 : 0; response: menu.open ? 0.28 : 0.2 }

    function show(list, x, y, chosen, closed) {
        const out = []
        for (const a of list) {
            if (!a) continue
            if (a.subActions) { for (const s of Array.from(a.subActions)) out.push(s) } else out.push(a)
        }
        if (grow.value < 0.3 || Math.abs(x - px) + Math.abs(y - py) > 30) grow.jump(0)      // 닫히던 중에 같은 곳을 다시 누르면 이어서 열림
        items = out.filter((a, i) => a.type !== "separator" || (i > 0 && i < out.length - 1 && out[i - 1].type !== "separator"))
        done = chosen; after = closed; px = x; py = y; view.contentY = 0
        open = items.length > 0
    }
    function close() { if (!open) return; open = false; const f = after; done = after = null; if (f) f() }

    MouseArea { anchors.fill: parent; enabled: menu.open; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onClicked: menu.close(); onWheel: {} }
    Rectangle {
        id: card
        width: 260; height: Math.min(menu.height - 24, view.contentHeight + 12); radius: 14
        x: Math.max(12, Math.min(menu.width - width - 12, menu.px + 10)); y: Math.max(12, Math.min(menu.height - height - 12, menu.py + 10))
        color: "#f22c2f35"; border { color: "#30ffffff"; width: 1 }
        // 누른 곳에서 커지고, 닫힐 때는 같은 길로 돌아감
        opacity: Math.min(1, grow.value * 1.5)
        transform: Scale { origin.x: Math.max(0, Math.min(card.width, menu.px - card.x)); origin.y: Math.max(0, Math.min(card.height, menu.py - card.y)); xScale: 0.6 + 0.4 * grow.value; yScale: xScale }
        layer.enabled: grow.moving; layer.smooth: true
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
                MouseArea { id: area; anchors.fill: parent; enabled: row.usable && menu.open; hoverEnabled: true
                            onClicked: { const f = menu.done, a = row.modelData; menu.close(); if (f) f(a.actionId, a.actionArgument) } }
            }
        }
    }
}
