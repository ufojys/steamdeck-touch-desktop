import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.battery as Batt
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root

    property date now: new Date()
    property bool showTray: false
    // 이 위젯이 대신하는 기존 위젯. 삭제하지 않고 숨기기만 하므로 알림과 클립보드는 계속 작동합니다.
    readonly property var replaced: ["org.kde.plasma.systemtray", "org.kde.plasma.digitalclock", "org.kde.plasma.showdesktop"]
    property var hiddenContainers: []
    property var drawer: null
    property var kickoff: null

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: Qt.formatDate(now, Qt.locale("ko_KR").dateFormat(Locale.LongFormat))
    toolTipSubText: battery.hasBatteries ? "배터리 " + battery.percent + "%" : ""

    Batt.BatteryControlModel { id: battery }

    // 배터리로 드나드는 전력(W). 전원을 꽂았을 때는 충전 - 사용 (+면 충전되는 중, -면 꽂았는데도 줄어드는 중)
    property string wattText: ""
    function showWatts(out) {
        const l = out.trim().split("\n"), w = Math.abs(l[1] * l[2]) / 1e12
        if (l.length < 3 || isNaN(w)) { wattText = ""; return }
        const n = w < 9.95 ? w.toFixed(1) : String(Math.round(w)), zero = n === "0.0"
        wattText = (zero || !battery.pluggedIn && l[0] !== "Charging" ? "" : l[0] === "Charging" ? "+" : l[0] === "Discharging" ? "\u2212" : "") + (zero ? "0" : n) + "W"
    }
    P5Support.DataSource {
        engine: "executable"; interval: 5000
        connectedSources: battery.hasBatteries ? ["cd /sys/class/power_supply && cat BAT*/status BAT*/current_now BAT*/voltage_now"] : []
        onNewData: (src, d) => root.showWatts(d.stdout)
    }

    // 로그인할 때와 제어 센터를 열 때 한글 조합 설정이 풀려 있으면 다시 맞춥니다.
    P5Support.DataSource {
        id: fixer
        engine: "executable"
        readonly property string cmd: script + " fix-hangul"
        readonly property string script: "bash '" + Qt.resolvedUrl("../keyboard/toggle.sh").toString().replace("file://", "") + "'"
        onNewData: src => disconnectSource(src)
        Component.onCompleted: connectSource(script + " login")
    }
    onExpandedChanged: if (expanded) fixer.connectSource(fixer.cmd)

    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: { const d = new Date(); if (d.getMinutes() !== root.now.getMinutes() || d.getDate() !== root.now.getDate()) root.now = d }
    }

    function findReplaced() {
        for (let p = root.parent; p; p = p.parent) {
            const found = []
            for (const c of p.children) {
                const a = c.applet
                if (a && a.plasmoid && replaced.indexOf(a.plasmoid.pluginName) >= 0) found.push(c)
            }
            if (found.length) {          // 앱 서랍이 시작 메뉴를 겸하므로 시작 메뉴 아이콘도 숨김
                const by = n => Array.from(p.children).find(c => c.applet && c.applet.plasmoid && c.applet.plasmoid.pluginName === n)
                drawer = by("p-connor.plasma-drawer") || null; const k = by("org.kde.plasma.kickoff")
                if (drawer && k) { kickoff = k; found.push(k) }
                return found
            }
        }
        return []
    }
    Timer {
        property int tries: 0
        interval: 700; running: true; repeat: true
        onTriggered: {
            const f = root.findReplaced()
            if (f.length !== root.hiddenContainers.length) root.hiddenContainers = f
            if (f.length > root.replaced.length || ++tries > 20) running = false
        }
    }
    Instantiator {
        model: root.hiddenContainers
        delegate: Binding {
            required property var modelData
            target: modelData
            property: "visible"
            value: root.showTray && modelData.applet.plasmoid.pluginName === "org.kde.plasma.systemtray"
            restoreMode: Binding.RestoreBindingOrValue
        }
    }

    // 작업 표시줄 아이콘을 둥근 네모로. 작업 표시줄 위젯 안의 아이콘마다 TaskTile을 하나씩 덧붙임
    property var tiles: []
    property var watched: []
    Component { id: tileMaker; TaskTile {} }
    // 아이콘은 옆으로 끌 때만 옮겨지게. 위로 밀면 끌기가 시작되어 쓸어올리기가 끊김
    property var drags: []
    function sidewaysOnly(task) {
        const frame = Array.from(task.children).find(i => i.basePrefix !== undefined)
        for (const h of Array.from(frame ? frame.data : [])) if (h && h.yAxis !== undefined && h.xAxis !== undefined && h.yAxis.enabled) { h.yAxis.enabled = false; drags.push(h) }
    }
    function dress() {
        tiles = tiles.filter(t => t && t.icon); drags = drags.filter(h => h)
        const walk = (o, depth) => {
            if (!o || depth > 12) return
            for (const c of Array.from(o.children)) {
                if (typeof c.adjustMargin === "function") {          // 작업 하나의 아이콘 자리
                    const task = c.parent, list = task ? task.parent : null
                    if (list && watched.indexOf(list) < 0) { watched.push(list); list.childrenChanged.connect(() => dressLater.restart()) }
                    if (task) sidewaysOnly(task)
                    const icon = Array.from(c.children).find(i => i.source !== undefined && i.isMask !== undefined && i.roundToIconSize !== undefined)
                    if (icon && !tiles.some(t => t.icon === icon)) tiles.push(tileMaker.createObject(c, { icon: icon, frame: Array.from(task.children).find(i => i.basePrefix !== undefined && i.imagePath !== undefined) || null }))
                } else walk(c, depth + 1)
            }
        }
        for (let p = root.parent; p; p = p.parent) {
            const bars = Array.from(p.children).filter(c => c.applet && c.applet.plasmoid && c.applet.plasmoid.pluginName === "org.kde.plasma.icontasks")
            if (bars.length) { bars.forEach(b => walk(b, 0)); break }
        }
        return tiles.length
    }
    Timer { id: dressLater; interval: 60; onTriggered: root.dress() }
    Timer { property int tries: 0; interval: 500; running: true; repeat: true; onTriggered: if (root.dress() && ++tries > 5 || ++tries > 40) running = false }
    Component.onDestruction: { if (swipe) swipe.destroy(); drags.forEach(h => { try { h.yAxis.enabled = true } catch (e) {} }); tiles.forEach(t => { try { t.destroy() } catch (e) {} }) }

    // 작업 표시줄 어디에서든 손가락으로 쓸어올리면 열린 앱 보기. 누름은 가로채지 않으므로 아이콘은 그대로 눌림
    // (KWin의 아래쪽 가장자리 제스처는 화면의 40%를 밀어야 열리고 맨 아래 누름을 가져가서 쓰지 않음)
    property Item swipe: null
    function openApps() {
        root.expanded = false          // 열려 있던 제어 센터와 시작 메뉴는 닫음
        const button = drawer && drawer.applet ? drawer.applet.compactRepresentationItem : null
        if (button && button.dashWindow && button.dashWindow.open) button.dashWindow.open = false
        fixer.connectSource("qdbus6 org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component.invokeShortcut Overview")
    }
    Component { id: swipeMaker
        Item {
            anchors.fill: parent; z: 100000
            PointHandler {
                property real up: 0          // 손을 떼는 순간 앱 보기를 엶. 떼기 전에 열면 그 자리의 앱이 바로 골라짐
                acceptedDevices: PointerDevice.TouchScreen
                onPointChanged: if (active) { const d = point.pressPosition.y - point.position.y; up = Math.abs(point.position.x - point.pressPosition.x) > d ? 0 : d }
                onCanceled: up = 0
                onActiveChanged: {
                    if (!active && up >= 45) root.openApps()
                    up = 0
                }
            }
        }
    }
    readonly property Item panelRoot: Window.window ? Window.window.contentItem : null
    onPanelRootChanged: { if (swipe) swipe.destroy(); swipe = panelRoot && Plasmoid.location === PlasmaCore.Types.BottomEdge ? swipeMaker.createObject(panelRoot) : null }

    // 메타 키처럼 시작 메뉴를 부르는 것은 앱 서랍으로 넘김
    Connections {
        target: root.kickoff ? root.kickoff.applet : null
        function onExpandedChanged() { if (target.expanded && root.drawer) { target.expanded = false; root.drawer.applet.plasmoid.activated() } }
    }

    compactRepresentation: MouseArea {
        id: compact
        property bool wasExpanded: false
        Layout.minimumWidth: col.implicitWidth + Kirigami.Units.largeSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth
        onPressed: wasExpanded = root.expanded
        onClicked: root.expanded = !wasExpanded
        ColumnLayout {
            id: col
            anchors.centerIn: parent
            scale: compact.pressed ? 0.93 : 1
            Behavior on scale { Soft { response: compact.pressed ? 0.15 : 0.32; ratio: compact.pressed ? 1 : 0.7 } }
            spacing: 0
            PC3.Label {
                Layout.alignment: Qt.AlignHCenter
                text: root.now.toLocaleDateString(Qt.locale("ko_KR"), "yy/M/d ddd")
                font.pixelSize: Math.min(13, compact.height * 0.25); opacity: 0.85
            }
            PC3.Label {
                Layout.alignment: Qt.AlignHCenter
                text: (root.now.getHours() % 12 || 12) + ":" + String(root.now.getMinutes()).padStart(2, "0")
                font.pixelSize: Math.min(20, compact.height * 0.36); font.features: { "tnum": 1 }
            }
            RowLayout {
                visible: battery.hasBatteries
                Layout.alignment: Qt.AlignHCenter; Layout.topMargin: 1
                spacing: 5
                // 양쪽 글자 폭을 같게 해서 막대와 시각이 가운데에 있고, 숫자가 바뀌어도 흔들리지 않음
                component Side: PC3.Label { Layout.preferredWidth: wide.advanceWidth; font.pixelSize: Math.min(11, compact.height * 0.2); font.features: ({ "tnum": 1 }); opacity: 0.85 }
                TextMetrics { id: wide; font: wattLabel.font; text: "+88.8W" }
                Side { id: wattLabel; text: root.wattText; horizontalAlignment: Text.AlignRight }
                BatteryBar {
                    Layout.preferredWidth: 56; Layout.preferredHeight: Math.max(4, Math.round(compact.height * 0.1))
                    percent: battery.percent
                    charging: battery.state === Batt.BatteryControlModel.Charging
                    msecToFull: battery.smoothedRemainingMsec
                    track: Kirigami.Theme.textColor
                }
                Side { text: battery.percent + "%" }
            }
        }
    }

    fullRepresentation: ControlPanel {
        active: root.expanded
        today: root.now
        trayShown: root.showTray
        batteryPercent: battery.hasBatteries ? battery.percent : -1
        charging: battery.pluggedIn
        Layout.minimumWidth: implicitWidth; Layout.preferredWidth: implicitWidth; Layout.maximumWidth: implicitWidth
        Layout.minimumHeight: implicitHeight; Layout.preferredHeight: implicitHeight; Layout.maximumHeight: implicitHeight
        onCloseRequested: root.expanded = false
        onTrayToggled: root.showTray = !root.showTray
    }
}
