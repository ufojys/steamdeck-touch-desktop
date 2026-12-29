import QtQuick
import QtQuick.Window
import org.kde.layershell as LS
import "."

// 창 크기가 바뀌면 자판이 한순간 흔들려 보여서 둘로 나눕니다.
// view: 보이는 창. 크기가 늘 같고 입력은 받지 않음. touch: 안 보이는 창. 지금 자판이 차지한 만큼만 터치를 받음.
QtObject {
    property Window view: Window {
        LS.Window.scope: "touch-keyboard"
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.exclusionZone: -1
        flags: Qt.FramelessWindowHint | Qt.WindowTransparentForInput
        width: Screen.width; height: board.implicitHeight
        color: "transparent"
        visible: true
        Board { id: board; glass: Qt.application.arguments.includes("glass"); anchors.fill: parent; onCloseRequested: Qt.quit() }
        Pads { anchors.fill: parent; board: board }
    }
    property Window touch: Window {
        LS.Window.scope: "touch-keyboard-input"
        LS.Window.layer: LS.Window.LayerOverlay
        LS.Window.anchors: LS.Window.AnchorBottom | LS.Window.AnchorLeft | LS.Window.AnchorRight
        LS.Window.keyboardInteractivity: LS.Window.KeyboardInteractivityNone
        LS.Window.exclusionZone: -1
        width: Screen.width; height: board.usedHeight
        color: "transparent"
        visible: true
        TouchLayer { anchors.fill: parent; board: board }
    }
}
