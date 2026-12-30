"use strict";
// 작업 표시줄에서 여는 팝업(제어 센터 등)이 누른 쪽에서 커지고 같은 길로 닫힘.
// 여는 도중에 닫으면 그 자리에서 되돌아감. 유리 효과는 창의 크기와 자리를 그대로 따라감
const SMALL = 0.84;

function isPanelPopup(w) { return w.appletPopup && String(w.windowClass).indexOf("plasmashell") === 0; }

// 가운데를 기준으로 줄어드는 창을, 작업 표시줄에 붙은 쪽이 제자리에 있게 옮기는 거리
function shift(w) {
    const s = effects.virtualScreenGeometry, g = w.geometry, k = (1 - SMALL) / 2;
    const right = s.x + s.width - (g.x + g.width) < 40, left = g.x - s.x < 40, top = g.y - s.y < s.y + s.height - (g.y + g.height);
    return { value1: right && !left ? g.width * k * 0.5 : left && !right ? -g.width * k * 0.5 : 0, value2: (top ? -1 : 1) * g.height * k };
}
effects.windowAdded.connect(function (w) {
    if (effects.hasActiveFullScreenEffect || !isPanelPopup(w) || !w.visible) return;
    effect.grab(w, Effect.WindowAddedGrabRole, true);
    w.touchOpen = animate({ window: w, duration: animationTime(340), curve: QEasingCurve.OutQuint, animations: [
        { type: Effect.Scale, from: SMALL }, { type: Effect.Translation, from: shift(w) },
        { type: Effect.Opacity, from: 0, duration: animationTime(150), curve: QEasingCurve.OutCubic }] });
});
effects.windowClosed.connect(function (w) {
    if (effects.hasActiveFullScreenEffect || !isPanelPopup(w) || !w.visible || w.skipsCloseAnimation) return;
    effect.grab(w, Effect.WindowClosedGrabRole, true);
    if (w.touchOpen && redirect(w.touchOpen, Effect.Backward, Effect.TerminateAtSource)) return;
    animate({ window: w, duration: animationTime(200), curve: QEasingCurve.OutCubic, animations: [
        { type: Effect.Scale, to: SMALL }, { type: Effect.Translation, to: shift(w) }, { type: Effect.Opacity, to: 0, curve: QEasingCurve.OutQuad }] });
});
effect.animationEnded.connect(function (w) { delete w.touchOpen; });
