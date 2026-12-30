import QtQuick
import org.kde.kirigami as Kirigami

// 부드러운 움직임 하나. 시간이 정해져 있지 않아 도중에 방향이 바뀌어도 지금 자리와 속도에서 이어집니다.
// response: 목표에 닿는 빠르기(초), damping: 1이면 튕기지 않음 (애플의 두 값과 같은 뜻)
SpringAnimation {
    property real response: 0.3
    property real ratio: 1
    // 시스템 설정에서 애니메이션을 끄면 바로 바뀜
    readonly property bool still: Kirigami.Units.longDuration <= 1
    readonly property real w: 2 * Math.PI / (still ? 0.03 : response)
    // Qt는 16ms마다 속도 += spring * 거리 - damping * 속도
    spring: Math.min(60, w * w * 0.016); damping: Math.min(1, 2 * (still ? 1 : ratio) * w * 0.016)
    epsilon: 0.0005
}
