import QtQuick
import "emoji.js" as E

// 이모지 판: 자판의 위 네 줄 자리에 나타납니다. 맨 위는 종류, 아래는 이모지. 누름은 TouchLayer와 Pads가 keyAt으로 전달합니다.
Item {
    id: pane
    required property var board
    property var recent: []
    property int tab: 1                 // 0은 최근에 쓴 것
    property int dir: 0                 // 커서를 위/아래 끝에 대고 있을 때 넘기는 방향
    readonly property int cols: 16
    readonly property real tabH: 46
    function open(list) { recent = list; if (tab === 0 && !list.length) tab = 1; load() }
    function load() { view.model = tab ? E.groups[tab - 1].list : recent; glide.jump(0) }
    readonly property Glide glide: gl
    Glide { id: gl; view: view; onMoved: pane.board.scrolled() }
    function rowStep(n) { glide.by(n * view.cellHeight) }
    function edge(ys) {                 // 커서들의 세로 위치 (이모지를 가리키는 것만)
        let d = 0
        for (const y of ys) { const v = y - pane.y - view.y; if (v < 10 && view.contentY > 0) d = -1; else if (v > view.height - 10 && view.contentY < view.contentHeight - view.height - 1) d = 1 }
        dir = d
    }
    Timer { interval: 260; repeat: true; running: pane.dir !== 0 && pane.visible; onTriggered: pane.rowStep(pane.dir) }
    function at(x, y) {                 // 판 안의 위치에서 가장 가까운 것
        if (y < tabH + 3) { let best = null, d = 1e9; for (const k of tabs.children) if (k.pressKey) { const e = Math.max(k.x - x, x - k.x - k.width, 0); if (e < d) { d = e; best = k } } return best }
        return view.itemAt(Math.max(1, Math.min(view.width - 1, x)), Math.max(1, Math.min(view.height - 1, y - view.y)) + view.contentY)
    }

    Row {
        id: tabs
        width: parent.width; height: pane.tabH; spacing: 4
        Repeater {
            model: ["🕘"].concat(E.groups.map(g => g.icon), ["⌫"])
            Rectangle {
                required property string modelData
                required property int index
                readonly property bool back: index === E.groups.length + 1
                property bool hover: false
                property bool down: false
                function pressKey() { down = true; if (back) { pane.board.press({ a: "back" }); hold.start() } else { pane.tab = index; pane.load() } }
                function releaseKey() { down = false; hold.stop(); rep.stop() }
                Timer { id: hold; interval: 400; onTriggered: rep.start() }
                Timer { id: rep; interval: 55; repeat: true; onTriggered: pane.board.press({ a: "back" }) }
                width: (tabs.width - 4 * (E.groups.length + 1)) / (E.groups.length + 2); height: pane.tabH; radius: 6
                color: down && !hover ? "#569fcc" : !back && index === pane.tab ? "#34729a" : pane.board.deepColor
                Behavior on color { ColorAnimation { duration: 150 } }
                scale: down ? 0.96 : hover ? 1.05 : 1
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                Text { anchors.centerIn: parent; text: parent.modelData; color: "white"; font.pixelSize: 22 }
            }
        }
    }
    GridView {
        id: view
        y: pane.tabH + 5; width: parent.width; height: parent.height - y; clip: true; interactive: false
        cellWidth: Math.floor(width / pane.cols * 100) / 100; cellHeight: height / 4
        delegate: Item {
            id: cell
            required property string modelData
            readonly property bool candidate: true          // 손가락으로 밀면 넘어가고, 떼면 입력
            readonly property bool emojiCell: true
            property bool hover: false
            function pressKey() { pane.board.emojiInsert(modelData); pop.restart() }
            function releaseKey() {}
            width: view.cellWidth; height: view.cellHeight
            Text { id: glyph; anchors.centerIn: parent; text: cell.modelData; font.pixelSize: 34; scale: cell.hover ? 1.15 : 1
                   Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } } }
            SequentialAnimation { id: pop; NumberAnimation { target: glyph; property: "opacity"; to: 0.35; duration: 50 } NumberAnimation { target: glyph; property: "opacity"; to: 1; duration: 160 } }
        }
    }
}
