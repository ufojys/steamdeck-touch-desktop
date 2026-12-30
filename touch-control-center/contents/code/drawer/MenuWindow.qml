import QtQuick
import org.kde.layershell as LayerShell
import org.kde.plasma.plasma5support as P5Support

// 앱 서랍의 전체 화면 창 대신 쓰는 창. 작업 표시줄 자리는 비워 두므로 메뉴가 열려도 작업 표시줄이 보이고 눌립니다.
Window {
    id: win
    property Item visualParent: null
    property Item mainItem: null
    property color backgroundColor: "transparent"
    property double hiddenAt: 0
    property bool wasActive: false
    // 열림과 닫힘: open이 바뀌면 shown이 0과 1 사이를 부드럽게 오가고, 다 닫힌 뒤에 창을 감춤. 도중에 다시 누르면 그 자리에서 방향을 바꿈
    property bool open: false
    readonly property alias shown: soft.value
    readonly property real startX: { shown; const b = visualParent; return b && b.Window.window ? b.mapToItem(null, b.width / 2, 0).x + (width - b.Window.window.width) / 2 : width / 2 }
    SoftValue { id: soft; to: win.open ? 1 : 0; response: win.open ? 0.34 : 0.24; onValueChanged: if (!win.open && value < 0.015) { jump(0); win.visible = false } }
    property Item back: null             // 닫히던 중에 다시 열면 쓰던 자리로 돌아갈 곳
    onOpenChanged: {
        if (open) { visible = true; requestActivate(); if (back) back.forceActiveFocus(); back = null }
        else { back = activeFocusItem; stop.forceActiveFocus() }
    }
    property bool glass: false           // 유리 효과(glass/)가 켜져 있으면 배경을 투명하게
    P5Support.DataSource {
        id: ask
        engine: "executable"
        readonly property string cmd: "qdbus6 org.kde.KWin /Effects isEffectLoaded touchglass"
        onNewData: (src, data) => { disconnectSource(src); win.glass = String(data.stdout).trim() === "true" }
        Component.onCompleted: connectSource(cmd)
    }
    signal keyEscapePressed()

    visible: false; color: backgroundColor; flags: Qt.FramelessWindowHint
    width: 1024; height: 580
    LayerShell.Window.scope: "touch-start-menu"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: 0
    // 유리 효과(glass/)는 이 값을 보고 메뉴와 함께 사라짐
    LayerShell.Window.keyboardInteractivity: open ? LayerShell.Window.KeyboardInteractivityOnDemand : LayerShell.Window.KeyboardInteractivityNone

    function toggle() {
        if (open) open = false
        else if (Date.now() - hiddenAt > 300) open = true      // 방금 이 누름 때문에 닫혔으면 다시 열지 않음
    }
    onMainItemChanged: if (mainItem) mainItem.parent = stage
    onVisibleChanged: if (visible) ask.connectSource(ask.cmd); else { open = false; wasActive = false; back = null }
    onActiveChanged: { if (active) wasActive = true; else if (open && wasActive) leaveLater.restart() }
    Timer { id: leaveLater; interval: 80; onTriggered: if (!win.active && win.open) { win.hiddenAt = Date.now(); win.open = false } }        // 다른 창으로 넘어가면 닫힘
    Shortcut { enabled: win.open; sequence: "Escape"; onActivated: win.keyEscapePressed() }

    Item {          // 배경은 제자리에서 나타나고, 내용은 시작 단추 쪽에서 커짐
        id: stage
        anchors.fill: parent
        opacity: Math.min(1, win.shown * 1.25)
        transform: Scale { origin.x: win.startX; origin.y: win.height + 30; xScale: 0.82 + 0.18 * win.shown; yScale: xScale }
        layer.enabled: soft.moving; layer.smooth: true      // 움직이는 동안에는 그림 한 장으로 그려 가볍게
    }
    Item {          // 닫히는 동안의 누름과 글쇠가 앱을 실행하지 않게 막음
        id: stop
        anchors.fill: parent; z: 10; visible: !win.open
        Keys.onPressed: e => e.accepted = true
        Keys.onReleased: e => e.accepted = true
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onWheel: {} }
    }
}
