import QtQuick
import QtQuick.Layouts
import QtQml
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.workspace.dbus as DBus
import org.kde.plasma.networkmanagement as NM
import org.kde.plasma.private.brightnesscontrolplugin as Bright
import org.kde.plasma.private.volume as PA
import "../keyboard"
import "../code/drawer"

Item {
    id: panel
    property bool active: false
    property bool trayShown: false
    property date today: new Date()
    property int batteryPercent: -1
    property bool charging: false
    signal closeRequested()
    signal trayToggled()
    signal refreshed()

    implicitWidth: 400
    implicitHeight: 540

    property bool btOn: false
    property bool hangul: false
    property bool japanese: false
    property bool touchMode: true
    property bool kbOpen: false
    property int volume: 0
    property bool volumeKnown: false
    property bool muted: false
    property var apps: []
    property var menuStack: []      // [{title, svc, path, items}]
    property int monthOffset: 0

    onActiveChanged: {
        if (active) { osdBack.stop(); sh.run(osdScript + "hold"); menuStack = []; monthOffset = 0; refresh() }
        else osdBack.restart()
    }
    Timer { id: osdBack; interval: 1000; onTriggered: sh.run(panel.osdScript + "free") }      // 마지막 음량 변경까지 지나간 뒤에
    Component.onCompleted: if (active) refresh()
    Timer { interval: 3000; repeat: true; running: panel.active; onTriggered: panel.refresh() }

    // ---------- 명령 실행 ----------
    P5Support.DataSource {
        id: sh
        engine: "executable"
        property var cbs: ({})
        property int n: 0
        onNewData: (src, data) => { disconnectSource(src); const cb = cbs[src]; delete cbs[src]; if (cb) cb(String(data.stdout).trim()) }
        function run(cmd, cb) { const s = cmd + " # " + (++n); cbs[s] = cb; connectSource(s) }
    }
    function launch(cmd) { sh.run("setsid -f " + cmd + " >/dev/null 2>&1"); closeRequested() }

    // ---------- 상태 읽기 ----------
    function refresh() {
        sh.run(kbScript + "status", o => kbOpen = o === "active")
        sh.run(modeScript + "status", o => touchMode = o === "touch")
        sh.run("ibus engine", o => { hangul = o === "hangul"; japanese = o === "touch-ja" })
        readVolume()
        call(DBus.SystemBus, "org.bluez", "/org/bluez/hci0", "org.freedesktop.DBus.Properties", "Get",
             [new DBus.string("org.bluez.Adapter1"), new DBus.string("Powered")], "(ss)", r => btOn = !r.isError && plain(r.value) === true)
        refreshApps()
        refreshed()
    }
    function readVolume() {
        if (!volSlider.busy) sh.run("wpctl get-volume @DEFAULT_AUDIO_SINK@", o => {
            const m = o.match(/([\d.]+)/); if (m && !volSlider.busy) { volume = Math.round(parseFloat(m[1]) * 100); Qt.callLater(() => volumeKnown = true) }
            muted = o.indexOf("MUTED") >= 0
        })
    }
    // 음량 버튼 등 밖에서 바뀐 음량을 바로 막대에 보임
    Timer { id: volSoon; interval: 40; onTriggered: panel.readVolume() }
    Instantiator {
        model: PA.SinkModel {}
        delegate: Connections {
            required property var model
            target: model.PulseObject
            function onVolumeChanged() { if (panel.active) volSoon.start() }
            function onMutedChanged() { if (panel.active) volSoon.start() }
        }
    }
    NM.EnabledConnections { id: net }
    NM.Handler { id: netHandler }
    NM.ConnectionIcon { id: netIcon }
    Bright.ScreenBrightnessControl { id: bright; isSilent: true }
    readonly property string kbScript: "bash '" + decodeURIComponent(String(Qt.resolvedUrl("../keyboard/toggle.sh")).replace("file://", "")) + "' "
    readonly property string osdScript: "bash '" + decodeURIComponent(String(Qt.resolvedUrl("../code/osd.sh")).replace("file://", "")) + "' "
    readonly property string modeScript: "bash '" + decodeURIComponent(String(Qt.resolvedUrl("../code/mode.sh")).replace("file://", "")) + "' "

    // ---------- 트레이 앱 (StatusNotifierItem) ----------
    function call(bus, s, p, i, m, a, sig, cb) {
        const r = bus.asyncCall({ service: s, path: p, iface: i, member: m, arguments: a, signature: sig })
        r.finished.connect(() => { if (cb) cb(r) })
    }
    function plain(v) {   // D-Bus 래퍼를 일반 값으로
        return (v !== null && typeof v === "object" && v.value !== undefined) ? v.value : v
    }
    property var iconCache: ({})
    function refreshApps() {
        call(DBus.SessionBus, "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher", "org.freedesktop.DBus.Properties", "Get",
             [new DBus.string("org.kde.StatusNotifierWatcher"), new DBus.string("RegisteredStatusNotifierItems")], "(ss)", r => {
            if (r.isError) return
            const ids = Array.from(r.value || []).map(x => String(plain(x)))
            const next = {}; let left = ids.length
            const finish = () => {
                if (--left > 0) return
                const list = ids.map(k => next[k]).filter(e => e && e.status !== "Passive")
                const sig = e => [e.key, e.title, e.iconName].join("|")
                if (list.map(sig).join() !== apps.map(sig).join()) apps = list
            }
            if (!left) { apps = []; return }
            for (const k of ids) {
                const c = k.indexOf("/")
                loadApp(k, k.slice(0, c), k.slice(c), e => { next[k] = e; finish() })
            }
        })
    }
    function loadApp(key, svc, path, done) {
        const names = ["Id", "Title", "Status", "IconName", "IconThemePath", "Menu", "ToolTip"], v = {}
        let left = names.length
        const get = (n, cb) => call(DBus.SessionBus, svc, path, "org.freedesktop.DBus.Properties", "Get",
                                    [new DBus.string("org.kde.StatusNotifierItem"), new DBus.string(n)], "(ss)", r => cb(r.isError ? null : r.value))
        for (const n of names) get(n, x => {
            v[n] = n === "ToolTip" ? (x && x.length > 2 ? plain(x[2]) : "") : String(plain(x) ?? "")
            if (--left) return
            let title = (v.Title || v.ToolTip || v.Id).split("\n")[0]
            if (v.Id === "ibus-ui-gtk3") title = "입력기"
            const e = { key, svc, path, title, status: v.Status, menu: v.Menu, iconName: v.IconName, iconPath: v.IconThemePath, pixels: null }
            if (e.iconName) return done(e)
            if (iconCache[key]) { e.pixels = iconCache[key]; return done(e) }
            get("IconPixmap", px => {
                if (px && px.length) {
                    let best = px[0]
                    for (const q of px) if (plain(q[0]) > plain(best[0]) && plain(q[0]) <= 128) best = q
                    e.pixels = { w: plain(best[0]), h: plain(best[1]), data: Array.from(best[2]).map(plain) }
                    iconCache[key] = e.pixels
                }
                done(e)
            })
        })
    }
    function activateApp(e) {
        call(DBus.SessionBus, e.svc, e.path, "org.kde.StatusNotifierItem", "Activate", [new DBus.int32(0), new DBus.int32(0)], "(ii)",
             r => { if (r.isError) openMenu(e); else closeRequested() })
    }
    function openMenu(e) {
        if (!e.menu || e.menu === "/NO_DBUSMENU") return
        call(DBus.SessionBus, e.svc, e.menu, "com.canonical.dbusmenu", "GetLayout", [new DBus.int32(0), new DBus.int32(-1), []], "(iias)", r => {
            if (r.isError || r.values.length < 2) return
            menuStack = [{ title: e.title, svc: e.svc, path: e.menu, items: parseMenu(r.values[1][2]) }]
        })
    }
    function parseMenu(children) {
        return Array.from(children || []).map(c => {
            const p = c[1] || {}, g = (k, d) => p[k] === undefined ? d : plain(p[k])
            return { id: plain(c[0]), label: String(g("label", "")).replace(/_(.)/g, "$1"), sep: g("type", "") === "separator",
                     enabled: g("enabled", true), visible: g("visible", true), checkable: g("toggle-type", "") !== "", checked: g("toggle-state", 0) === 1,
                     items: parseMenu(c[2]) }
        }).filter(i => i.visible && (i.sep || i.label))
    }
    function clickMenu(it) {
        const m = menuStack[menuStack.length - 1]
        if (it.items.length) { menuStack = menuStack.concat([{ title: it.label, svc: m.svc, path: m.path, items: it.items }]); return }
        if (!/^[\w.:-]+$/.test(m.svc) || !/^[\w\/]+$/.test(m.path)) return
        sh.run("busctl --user call " + m.svc + " " + m.path + " com.canonical.dbusmenu Event isvu " + Number(it.id) + " clicked s '' 0")
        closeRequested()
    }

    // ---------- 화면 ----------
    ColumnLayout {
        anchors.fill: parent; anchors.margins: 10
        spacing: 6
        visible: panel.menuStack.length === 0

        GridLayout {
            Layout.fillWidth: true
            columns: 4; columnSpacing: 2; rowSpacing: 4
            Tile { Layout.fillWidth: true; label: "Wi-Fi"; icon: net.wirelessEnabled ? "network-wireless" : "network-wireless-off"; on: net.wirelessEnabled; toggles: true
                   onSwitched: to => netHandler.enableWireless(to); onHeld: panel.launch("systemsettings kcm_networkmanagement") }
            Tile { Layout.fillWidth: true; label: "블루투스"; icon: panel.btOn ? "network-bluetooth" : "network-bluetooth-inactive"; on: panel.btOn; toggles: true
                   onSwitched: to => sh.run("bluetoothctl power " + (to ? "on" : "off"), () => panel.refresh()); onHeld: panel.launch("systemsettings kcm_bluetooth") }
            Tile { Layout.fillWidth: true; label: panel.hangul ? "한국어" : panel.japanese ? "일본어" : "영어"; glyph: panel.hangul ? "한" : panel.japanese ? "あ" : "A"; on: panel.hangul || panel.japanese
                   onTapped: sh.run("ibus engine " + (panel.hangul ? "xkb:us::eng" : "hangul"), () => panel.refresh()); onHeld: panel.launch("ibus-setup") }
            Tile { Layout.fillWidth: true; label: panel.touchMode ? "터치 모드" : "마우스 모드"; icon: panel.touchMode ? "input-touchscreen-symbolic" : "input-mouse"; on: panel.touchMode
                   onTapped: panel.launch(panel.modeScript + "toggle") }
            Tile { Layout.fillWidth: true; label: "바탕화면 보기"; icon: "user-desktop"
                   onTapped: { panel.closeRequested(); sh.run("qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut 'Show Desktop'") } }
            Tile { Layout.fillWidth: true; label: "화면 키보드"; icon: "input-keyboard-virtual"; on: panel.kbOpen; onTapped: panel.launch(panel.kbScript);  }
            Tile { Layout.fillWidth: true; label: "시스템 설정"; icon: "preferences-system"; onTapped: panel.launch("systemsettings") }
            Tile { Layout.fillWidth: true; label: "전원"; icon: "system-shutdown"
                   onTapped: { panel.closeRequested(); sh.run("qdbus6 org.kde.LogoutPrompt /LogoutPrompt promptAll") } }
        }

        Repeater {
            model: bright.displays
            ThickSlider {
                id: brSlider
                required property string displayName
                required property int brightness
                required property int maxBrightness
                required property bool isInternal
                // KDE의 밝기 기능은 한 번 바꿀 때마다 화면이 한두 장씩 늦게 그려져 막대가 끊김.
                // 그래서 미는 동안에는 화면 밝기 장치에 바로 넣고(끊기지 않음), 막대가 멈춘 뒤 KDE에 마지막 값만 알림
                property var device: null       // [이름, 최대값]. 장치의 값이 KDE의 밝기와 같은 비율일 때만 씀 (HDR 등에서는 다름)
                property int wanted: 0
                function lookUp() {
                    if (!isInternal) { device = null; return }
                    sh.run("cd /sys/class/backlight && for d in *; do echo $d $(cat $d/brightness $d/max_brightness); done", o => {
                        if (busy || commit.running) return
                        const l = o.split("\n").map(x => x.split(" ")).filter(x => x.length === 3 && x[2] > 0)
                        device = l.length === 1 && Math.abs(l[0][1] / l[0][2] - brightness / maxBrightness) < 0.02 ? [l[0][0], Number(l[0][2])] : null
                    })
                }
                Component.onCompleted: lookUp()
                Connections { target: panel; function onRefreshed() { if (!brSlider.busy && !commit.running) brSlider.lookUp() } }
                Timer { id: commit; interval: brSlider.device ? 450 : 120
                        onTriggered: if (brSlider.device && brSlider.hold) restart(); else bright.setBrightness(brSlider.displayName, brSlider.wanted) }
                Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
                visible: maxBrightness > 0
                icon: "brightness-high-symbolic"; label: "밝기"; least: 0.01
                value: maxBrightness > 0 ? brightness / maxBrightness : 0
                onMoved: to => {
                    wanted = Math.max(1, Math.round(to * maxBrightness)); commit.restart()
                    if (device) call(DBus.SystemBus, "org.freedesktop.login1", "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session", "SetBrightness",
                                     [new DBus.string("backlight"), new DBus.string(device[0]), new DBus.uint32(Math.round(wanted / maxBrightness * device[1]))], "(ssu)", r => { if (r.isError) device = null })
                }
            }
        }
        ThickSlider {
            id: volSlider
            Layout.fillWidth: true; Layout.leftMargin: 4; Layout.rightMargin: 4
            icon: panel.muted ? "audio-volume-muted-symbolic" : "audio-volume-high-symbolic"; label: "음량"
            value: panel.volume / 100; known: panel.volumeKnown; dim: panel.muted
            iconButton: true
            onIconTapped: { panel.muted = !panel.muted; sh.run("wpctl set-mute @DEFAULT_AUDIO_SINK@ " + (panel.muted ? 1 : 0), () => panel.refresh()) }
            onMoved: to => { panel.volume = Math.round(to * 100); volThrottle.start() }
            Timer { id: volThrottle; interval: 60; onTriggered: sh.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + panel.volume + "%") }
        }

        // 백그라운드 앱
        Rectangle {
            Layout.fillWidth: true; Layout.preferredHeight: 62
            radius: 10; color: Qt.alpha(Kirigami.Theme.textColor, 0.07)
            GlideList {
                anchors { left: parent.left; right: trayBtn.left; top: parent.top; bottom: parent.bottom; margins: 4 }
                orientation: ListView.Horizontal; spacing: 2
                model: panel.apps
                delegate: Item {
                    required property var modelData
                    width: 66; height: 54; scale: ama.pressed ? 0.9 : 1
                    Behavior on scale { Soft { response: ama.pressed ? 0.16 : 0.32; ratio: ama.pressed ? 1 : 0.7 } }
                    TrayIcon { entry: parent.modelData; width: 28; height: 28; anchors.horizontalCenter: parent.horizontalCenter; y: 3 }
                    PC3.Label { text: parent.modelData.title; textFormat: Text.PlainText; font.pixelSize: 11; width: parent.width; elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter; anchors.bottom: parent.bottom }
                    MouseArea { id: ama; anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: m => m.button === Qt.RightButton ? panel.openMenu(parent.modelData) : panel.activateApp(parent.modelData)
                                onPressAndHold: panel.openMenu(parent.modelData) }
                }
            }
            Item {
                id: trayBtn
                width: 66; height: 54; anchors { right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                scale: tma.pressed ? 0.9 : 1
                Behavior on scale { Soft { response: tma.pressed ? 0.16 : 0.32; ratio: tma.pressed ? 1 : 0.7 } }
                Kirigami.Icon { source: panel.trayShown ? "view-hidden" : "view-more-horizontal-symbolic"; width: 24; height: 24; anchors.horizontalCenter: parent.horizontalCenter; y: 5 }
                PC3.Label { text: panel.trayShown ? "숨기기" : "더 보기"; font.pixelSize: 11; anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter } }
                MouseArea { id: tma; anchors.fill: parent; onClicked: { panel.trayToggled(); panel.closeRequested() } }
            }
        }

        // 달력
        Item {
            id: cal
            Layout.fillWidth: true; Layout.fillHeight: true
            // 보고 있는 자리 (0: 이번 달, 1: 다음 달). 옆으로 밀면 손가락을 따라가고, 놓으면 가까운 달로 감
            SoftValue { id: pos; response: 0.36 }
            Connections { target: panel; function onMonthOffsetChanged() { pos.to = panel.monthOffset; if (!panel.active) pos.jump(pos.to) }
                function onActiveChanged() { pos.jump(pos.to) } }      // 열 때는 바로 이번 달
            readonly property date first: monthAt(Math.round(pos.value))
            function monthAt(n) { return new Date(panel.today.getFullYear(), panel.today.getMonth() + n, 1) }
            RowLayout {
                id: calHead
                width: parent.width; height: 32
                PC3.Label { text: cal.first.getFullYear() + "년 " + (cal.first.getMonth() + 1) + "월"; font.bold: true; font.pixelSize: 15; Layout.leftMargin: 10; Layout.fillWidth: true
                            MouseArea { anchors.fill: parent; onClicked: panel.monthOffset = 0 } }
                PC3.Label { visible: panel.batteryPercent >= 0; text: (panel.charging ? "⚡ " : "배터리 ") + panel.batteryPercent + "%"; font.pixelSize: 12; opacity: 0.7 }
                PC3.ToolButton { icon.name: "go-previous"; Layout.preferredWidth: 40; Layout.preferredHeight: 32; onClicked: panel.monthOffset-- }
                PC3.ToolButton { icon.name: "go-next"; Layout.preferredWidth: 40; Layout.preferredHeight: 32; onClicked: panel.monthOffset++ }
            }
            Row {
                id: week
                anchors { top: calHead.bottom; left: parent.left; right: parent.right }
                Repeater {
                    model: ["일", "월", "화", "수", "목", "금", "토"]
                    PC3.Label { required property string modelData; required property int index; width: week.width / 7; height: 18; text: modelData; font.pixelSize: 11; opacity: 0.7
                                horizontalAlignment: Text.AlignHCenter; color: index === 0 ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor }
                }
            }
            Item {
                id: days
                anchors { top: week.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                clip: true
                Repeater {
                    model: 2
                    Grid {
                        id: grid
                        required property int index          // 짝수 달과 홀수 달을 하나씩 맡아, 넘어가는 동안 둘이 함께 보임
                        readonly property int offset: { const n = Math.floor(pos.value); return Math.abs(n % 2) === index ? n : n + 1 }
                        readonly property date first: cal.monthAt(offset)
                        readonly property int lead: first.getDay()
                        readonly property int count: new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()
                        readonly property int weeks: Math.ceil((lead + count) / 7)
                        readonly property real cw: width / 7
                        readonly property real ch: height / weeks
                        width: days.width; height: days.height; x: (offset - pos.value) * width; visible: Math.abs(x) < width
                        columns: 7
                        Repeater {
                            model: 42
                            Item {
                                required property int index
                                readonly property int day: index - grid.lead + 1
                                readonly property bool inMonth: day >= 1 && day <= grid.count
                                readonly property bool isToday: inMonth && grid.offset === 0 && day === panel.today.getDate()
                                visible: index < grid.weeks * 7
                                width: grid.cw; height: grid.ch
                                Rectangle { visible: parent.isToday; anchors.centerIn: parent; width: height; height: Math.min(26, parent.height); radius: height / 2; color: Kirigami.Theme.highlightColor }
                                PC3.Label { visible: parent.inMonth; anchors.centerIn: parent; text: parent.day; font.pixelSize: 13; font.bold: parent.isToday
                                            color: parent.index % 7 === 0 && !parent.isToday ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor }
                            }
                        }
                    }
                }
                MouseArea {
                    objectName: "calendarSwipe"
                    property real last: 0
                    property real stamp: 0
                    property real rate: 0            // 달/초
                    property int from: 0
                    anchors.fill: parent; preventStealing: true
                    onPressed: m => { from = Math.round(pos.value); last = m.x; stamp = Date.now(); rate = 0; pos.to = pos.value; pos.speed = 0 }      // 넘어가던 중이면 그 자리에서 잡음
                    onPositionChanged: m => {
                        const now = Date.now(), d = (last - m.x) / width, dt = Math.max(1, now - stamp) / 1000
                        rate = rate * 0.4 + d / dt * 0.6; last = m.x; stamp = now
                        const v = Math.max(from - 1, Math.min(from + 1, pos.value + d)); pos.to = v; pos.jump(v)
                    }
                    function settle() {
                        if (Date.now() - stamp > 90) rate = 0
                        const n = Math.max(from - 1, Math.min(from + 1, Math.abs(rate) > 0.8 ? (rate > 0 ? Math.floor(pos.value) + 1 : Math.ceil(pos.value) - 1) : Math.round(pos.value)))
                        pos.speed = Math.max(-6, Math.min(6, rate)); panel.monthOffset = n; pos.to = n
                    }
                    onReleased: settle()
                    onCanceled: settle()
                }
            }
        }
    }

    // 앱 메뉴 (팝업 안에서 큰 목록으로)
    ColumnLayout {
        anchors.fill: parent; anchors.margins: 10
        visible: panel.menuStack.length > 0
        readonly property var cur: visible ? panel.menuStack[panel.menuStack.length - 1] : { title: "", items: [] }
        id: menuView
        PC3.ToolButton { Layout.fillWidth: true; Layout.preferredHeight: 44; icon.name: "go-previous"; text: menuView.cur.title
                         onClicked: panel.menuStack = panel.menuStack.slice(0, -1) }
        GlideList {
            Layout.fillWidth: true; Layout.fillHeight: true
            model: menuView.cur.items
            delegate: Item {
                required property var modelData
                width: ListView.view.width; height: modelData.sep ? 9 : 44
                Rectangle { visible: parent.modelData.sep; anchors.centerIn: parent; width: parent.width - 20; height: 1; color: Kirigami.Theme.textColor; opacity: 0.2 }
                Rectangle { visible: mma.pressed; anchors.fill: parent; radius: 8; color: Kirigami.Theme.highlightColor; opacity: 0.4 }
                PC3.Label {
                    visible: !parent.modelData.sep; anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                    verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; textFormat: Text.PlainText; font.pixelSize: 15
                    opacity: parent.modelData.enabled ? 1 : 0.5
                    text: (parent.modelData.checkable ? (parent.modelData.checked ? "✓  " : "     ") : "") + parent.modelData.label + (parent.modelData.items.length ? "  ›" : "")
                }
                MouseArea { id: mma; anchors.fill: parent; enabled: !parent.modelData.sep && parent.modelData.enabled; onClicked: panel.clickMenu(parent.modelData) }
            }
        }
    }
}
