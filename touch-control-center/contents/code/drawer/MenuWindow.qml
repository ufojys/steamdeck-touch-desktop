import QtQuick
import org.kde.layershell as LayerShell

// 앱 서랍의 전체 화면 창 대신 쓰는 창. 작업 표시줄 자리는 비워 두므로 메뉴가 열려도 작업 표시줄이 보이고 눌립니다.
Window {
    id: win
    property Item visualParent: null
    property Item mainItem: null
    property color backgroundColor: "transparent"
    property double hiddenAt: 0
    property bool wasActive: false
    signal keyEscapePressed()

    visible: false; color: backgroundColor; flags: Qt.FramelessWindowHint
    width: 1024; height: 580
    LayerShell.Window.scope: "touch-start-menu"
    LayerShell.Window.layer: LayerShell.Window.LayerTop
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop | LayerShell.Window.AnchorBottom | LayerShell.Window.AnchorLeft | LayerShell.Window.AnchorRight
    LayerShell.Window.exclusionZone: 0
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityOnDemand

    function toggle() {
        if (visible) visible = false
        else if (Date.now() - hiddenAt > 300) { visible = true; requestActivate() }      // 방금 이 누름 때문에 닫혔으면 다시 열지 않음
    }
    onMainItemChanged: if (mainItem) mainItem.parent = contentItem
    onVisibleChanged: if (!visible) { hiddenAt = Date.now(); wasActive = false }
    onActiveChanged: { if (active) wasActive = true; else if (visible && wasActive) leaveLater.restart() }
    Timer { id: leaveLater; interval: 80; onTriggered: if (!win.active) win.visible = false }        // 다른 창으로 넘어가면 닫힘
    Shortcut { sequence: "Escape"; onActivated: win.keyEscapePressed() }
}
