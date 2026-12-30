import QtQuick
import org.kde.kirigami as Kirigami

// 튕기지 않는 스프링으로 to를 따라가는 값. 도중에 to가 바뀌면 지금 자리와 속도에서 그대로 방향을 바꿉니다.
// 화면이 그려질 때마다 정확한 식으로 계산하고, 한 장이 늦게 그려져도 두 장 넘게 건너뛰지 않습니다.
Item {
    id: soft
    property real to: 0
    property real value: 0
    property real speed: 0
    property real response: 0.3          // 목표에 닿는 빠르기(초)
    property real near: 0.002
    readonly property bool moving: value !== to
    signal arrived()
    function jump(v) { speed = 0; value = v }
    visible: false
    FrameAnimation {
        running: soft.moving
        onTriggered: {
            const w = 2 * Math.PI / soft.response, dt = Math.min(frameTime, 0.034), x = soft.value - soft.to, c = soft.speed + w * x, e = Math.exp(-w * dt)
            const nx = (x + c * dt) * e, nv = (soft.speed - w * c * dt) * e
            if (Kirigami.Units.longDuration <= 1 || Math.abs(nx) < soft.near && Math.abs(nv) < soft.near * w) { soft.speed = 0; soft.value = soft.to; soft.arrived() }      // 시스템 애니메이션을 꺼 두었으면 바로
            else { soft.speed = nv; soft.value = soft.to + nx }
        }
    }
}
