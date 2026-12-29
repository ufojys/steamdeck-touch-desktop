import QtQuick

// 손가락/마우스로 밀 수 있는 목록 (제어 센터용). 움직임은 Glide가 맡습니다.
ListView {
    id: list
    readonly property bool side: orientation === ListView.Horizontal
    readonly property Glide glide: gl
    interactive: false; clip: true
    onModelChanged: gl.stop()
    Glide { id: gl; view: list; horizontal: list.side }
    DragHandler {
        id: drag
        property real last: 0
        target: null
        xAxis.enabled: list.side; yAxis.enabled: !list.side
        readonly property real at: list.side ? activeTranslation.x : activeTranslation.y
        onActiveChanged: if (active) { last = at; gl.grab() } else gl.release(Date.now())
        onAtChanged: if (active) { gl.drag(last - at, Date.now()); last = at }
    }
    WheelHandler { onWheel: e => gl.by(-(e.angleDelta.y || e.angleDelta.x) * 0.6) }
}
