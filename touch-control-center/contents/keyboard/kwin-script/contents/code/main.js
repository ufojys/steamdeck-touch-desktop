// 스팀 화면 키보드(STEAM + X) 창이 뜨면 닫고 터치 키보드를 열거나 닫습니다.
function isSteamKeyboard(w) {
    return String(w.resourceClass) === "steam" && w.utility && !w.wantsInput && /키보드|keyboard/i.test(String(w.caption));
}
function redirect(w) {
    if (!isSteamKeyboard(w)) return false;
    w.opacity = 0;
    w.closeWindow();
    callDBus("org.freedesktop.systemd1", "/org/freedesktop/systemd1", "org.freedesktop.systemd1.Manager", "StartUnit", "touch-keyboard-toggle.service", "replace");
    return true;
}
workspace.windowAdded.connect(function (w) {
    if (String(w.resourceClass) !== "steam" || redirect(w)) return;
    let done = false;   // 창 제목이 나중에 붙는 경우
    w.captionChanged.connect(function () { if (!done) done = redirect(w); });
});
