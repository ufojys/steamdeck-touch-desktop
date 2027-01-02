#!/usr/bin/env python3
"""앱 서랍을 고침. 스크롤을 아이패드처럼(끝에서 튕기고, 민 것은 누름으로 치지 않음), 왼쪽에 시작 메뉴의 분류 목록을 넣음. 여러 번 실행해도 됨."""
import os, re, shutil
U = os.path.expanduser("~/.local/share/plasma/plasmoids/p-connor.plasma-drawer/contents/ui/")
MOVED = "Math.abs(mouse.x - downX) + Math.abs(mouse.y - downY) > 14"
EDITS = {
    "ItemGridView.qml": [
        ("            actionMenu.actionList = actionList;\n            actionMenu.targetIndex = currentIndex;\n            actionMenu.open(x, y);\n", """            const at = gridView.contentItem.mapToItem(root.mainItem, x, y), index = currentIndex, from = model;
            root.holdMenu.show(actionList, at.x, at.y, (id, arg) => { if (Tools.triggerAction(plasmoid, from, index, id, arg)) root.toggle(); }, () => { currentIndex = -1; });
"""),
        ("if (!actionMenu.opened) {", "if (!root.holdMenu.open) {"),
        ("boundsBehavior: Flickable.StopAtBounds", "boundsBehavior: height > cellHeight * 1.5 ? Flickable.DragAndOvershootBounds : Flickable.StopAtBounds"),
        ("snapMode: GridView.SnapToRow", "snapMode: GridView.NoSnap"),
        ("flickDeceleration: 4000", "flickDeceleration: 2000\n                onContentYChanged: if (moving) currentIndex = -1"),
        ("                    property int pressY: -1\n", "                    property int pressY: -1\n                    property real downX: 0\n                    property real downY: 0\n                    property bool held: false\n"),
        ("                        if (!dragEnabled) {\n", "                        if (!dragEnabled) {\n                            if (gridView.currentItem && gridView.currentItem.hasActionList) { held = true; openActionMenu(mouse.x, mouse.y, gridView.currentItem.getActionList()); }      // 길게 누르면 메뉴\n"),
        ("                        pressX = mouse.x;\n", "                        held = false; pressX = mouse.x; downX = mouse.x; downY = mouse.y;\n"),
        ("                        if (gridView.currentItem) {\n", "                        if (held) {\n                            held = false;\n                        } else if (mouse.button == Qt.LeftButton && " + MOVED + ") {\n                            gridView.currentIndex = -1;\n                        } else if (gridView.currentItem) {\n"),
        ("                        if (mouse.button == Qt.RightButton) {\n                            if (gridView.currentItem && gridView.currentItem.hasActionList) {\n", "                        if (mouse.button == Qt.RightButton) {\n                            held = !!gridView.currentItem;      // 오른쪽 단추는 떼어도 실행하지 않음\n                            if (gridView.currentItem && gridView.currentItem.hasActionList) {\n"),
        ("onPressAndHold: function (mouse) {\n                        if (!dragEnabled) {\n", "onPressAndHold: function (mouse) {\n                        if (mouse.button == Qt.RightButton) return;\n                        if (!dragEnabled) {\n"),
    ],
    "ItemGridDelegate.qml": [      # 길게 누르기 메뉴: 앱이면 책갈피에 추가/제거 + 앱이 주는 항목
        ("                                            && GridView.view.model.favoritesModel.enabled) ?? false\n", """                                            && GridView.view.model.favoritesModel.enabled
                                            && (GridView.view.model === kicker.systemFavoritesModel || GridView.view.model.favoritesModel === kicker.systemFavoritesModel)) ?? false
    readonly property var marks: kicker.categoryModel.favoritesModel
    readonly property bool isApp: !isSystemAction && !isDirectory && !!model.favoriteId
    function markAction() {
        let id = model.favoriteId
        const url = String(model.url || "")
        if (url && !marks.isFavorite(id))         // "기본 브라우저"처럼 다른 이름으로 들어 있는 같은 앱
            for (let i = 0; i < marks.count; i++) for (let r = 0x101; r < 0x115; r++) if (String(marks.data(marks.index(i, 0), r)) === url) id = marks.data(marks.index(i, 0), 0x103)
        const on = marks.isFavorite(id)
        return { text: on ? "책갈피에서 제거" : "책갈피에 추가", icon: on ? "bookmark-remove" : "bookmark-new",
                 actionId: "_plasmaDrawer_favorite_" + (on ? "remove" : "add"), actionArgument: { favoriteModel: marks, favoriteId: id } }
    }
"""),
        ("                                           || isSystemAction)\n", "                                           || isSystemAction || isApp)\n"),
        ("model.favoriteId) : model.actionList;", "model.favoriteId) : isApp ? [markAction()].concat(Array.from(model.actionList || [])) : model.actionList;"),
    ],
    "RunnerResultsView.qml": [
        ("boundsBehavior: Flickable.StopAtBounds", "boundsBehavior: Flickable.DragAndOvershootBounds; flickDeceleration: 2000\n            onContentYChanged: if (moving && currentItem) currentItem.currentIndex = -1"),
        ("                            runnerSectionsList.ensureCurrentMatchInView();", "                            if (!matchesList.byPointer) runnerSectionsList.ensureCurrentMatchInView();"),
        ("                        onPressed: {\n                            matchesList.focus = true;", "                        onClicked: {\n                            matchesList.focus = true;"),
    ],
    "ItemListView.qml": [
        ("    property alias interactive: listView.interactive\n", "    property alias interactive: listView.interactive\n    property bool byPointer: false\n"),
        ("                    currentIndex = index;\n                    // itemList.focus = true;\n", "                    itemList.byPointer = true;\n                    currentIndex = index;\n                    itemList.byPointer = false;\n                    // itemList.focus = true;\n"),
        ("                onPressed: function (mouse) {\n", "                property real downX: 0\n                property real downY: 0\n                onPressed: function (mouse) {\n                    downX = mouse.x; downY = mouse.y;\n                    updatePositionProperties(mouse.x, mouse.y);\n"),
        ("                    if (mouse.button != Qt.RightButton && currentIndex != -1) {\n", "                    if (mouse.button != Qt.RightButton && " + MOVED + ") {\n                        currentIndex = -1;\n                    } else if (mouse.button != Qt.RightButton && currentIndex != -1) {\n"),
    ],
    "main.qml": [
        ("    Kicker.SystemModel {\n        id: systemModel\n", """    // 왼쪽 분류 목록: 시작 메뉴(Kickoff)와 같은 목록과 즐겨찾기
    readonly property Kicker.RootModel categoryModel: Kicker.RootModel {
        autoPopulate: false; appletInterface: kicker; appNameFormat: plasmoid.configuration.appNameFormat
        flat: true; sorted: true; showSeparators: false; showTopLevelItems: true; showFavoritesPlaceholder: true
        showAllApps: true; showAllAppsCategorized: false; showRecentApps: false; showRecentDocs: false; showPowerSession: false
        Component.onCompleted: { favoritesModel.initForClient("org.kde.plasma.kickoff.favorites.instance-@KICKOFF@"); refresh() }
    }

    Kicker.SystemModel {
        id: systemModel
"""),
    ],
    "CompactRepresentation.qml": [
        ("hoverEnabled: !root.dashWindow || !root.dashWindow.visible", "hoverEnabled: true"),      # 메뉴가 열린 채로도 단추가 보이므로 첫 누름부터 받음
        ("readonly property Kicker.DashboardWindow dashWindow", "readonly property var dashWindow"),
        ("    Kirigami.Icon {\n        id: buttonIcon\n\n        anchors.fill: parent\n", "    StartIcon { anchors.fill: parent; visible: !buttonIcon.visible; open: !!root.dashWindow && root.dashWindow.open; hover: mouseArea.containsMouse; down: mouseArea.pressed }\n\n    Kirigami.Icon {\n        id: buttonIcon\n        visible: root.useCustomButtonImage || plasmoid.configuration.icon !== \"start-here-kde\"        // 설정에서 다른 아이콘을 고르면 그것을 씀\n\n        anchors.fill: parent\n"),
    ],
    "MenuRepresentation.qml": [
        ("i18n(\"Search\")", "\"검색\""),
        ("Kicker.DashboardWindow {\n", "MenuWindow {\n"),
        ("colorWithAlpha(drawerTheme.backgroundColor, plasmoid.configuration.backgroundOpacity / 100)", "colorWithAlpha(drawerTheme.backgroundColor, root.glass ? 0.1 : Math.max(0.97, plasmoid.configuration.backgroundOpacity / 100))"),      # 유리 효과가 없으면 비치지 않게
        ("            id: backgroundLoader\n", "            id: backgroundLoader\n            parent: root.contentItem; z: -1; opacity: root.shown\n"),
        ("width: Math.min(Kirigami.Units.gridUnit * 32, root.width * 0.33)", "width: Math.min(Kirigami.Units.gridUnit * 44, root.width - side.width - 90)"),
        ("(root.width * 0.25) + (leftInset * 2)", "(root.width * 0.4) + (leftInset * 2)"),
        ("    readonly property bool searching: searchField.text != \"\"\n", "    readonly property bool searching: searchField.text != \"\"\n    property alias holdMenu: holdMenuItem\n"),
        ("        } else {\n            reset();\n", "        } else {\n            holdMenuItem.close();\n            reset();\n"),
        ("    onKeyEscapePressed: {\n        if (searching) {", "    onKeyEscapePressed: {\n        if (holdMenuItem.open) {\n            holdMenuItem.close();\n        } else if (searching) {"),
        ("            anchors.topMargin: (contentMargin / 2) - (height / 2)\n            anchors.horizontalCenter: parent.horizontalCenter\n", "            anchors.topMargin: (contentMargin / 2) - (height / 2)\n            anchors.horizontalCenter: parent.horizontalCenter; anchors.horizontalCenterOffset: side.width / 2\n"),
        ("                horizontalCenter: parent.horizontalCenter\n                bottom: parent.bottom\n                margins: Kirigami.Units.largeSpacing\n", "                horizontalCenter: parent.horizontalCenter\n                horizontalCenterOffset: side.width / 2\n                bottom: parent.bottom\n                margins: Kirigami.Units.largeSpacing\n"),
        ("                horizontalCenter: parent.horizontalCenter\n                top: parent.top\n                bottom: parent.bottom\n", "                horizontalCenter: parent.horizontalCenter\n                horizontalCenterOffset: side.width / 2\n                top: parent.top\n                bottom: parent.bottom\n"),
        ("                iconSize: plasmoid.configuration.appIconSize\n                numberColumns: Math.min(plasmoid.configuration.maxNumberColumns, Math.floor((root.width - Kirigami.Units.largeSpacing * 2) / cellSizeWidth))\n\n                model: appsModel\n", "                iconSize: Math.min(72, plasmoid.configuration.appIconSize)\n                numberColumns: Math.min(plasmoid.configuration.maxNumberColumns, Math.floor((root.width - side.width - Kirigami.Units.largeSpacing * 5) / cellSizeWidth))\n\n                model: side.chosen || appsModel\n                Connections { target: side; function onPicked() { appsGridView.returnToRootDirectory(false) } }\n"),
        ("        // Switch between apps grid or runner results", "        HoldMenu { id: holdMenuItem }\n\n        CategoryList {\n            id: side; ink: drawerTheme.textColor\n            source: kicker.categoryModel\n            onPicked: searchField.text = \"\"\n            anchors { left: parent.left; leftMargin: 12; top: parent.top; topMargin: 12; bottom: parent.bottom; bottomMargin: 12 }\n            width: 190\n        }\n\n        // Switch between apps grid or runner results"),
        ("        onReleased: function (mouse) {\n            mouse.accepted = true;\n", "        property real downX: 0\n        property real downY: 0\n        onPressed: function (mouse) { downX = mouse.x; downY = mouse.y; }\n        onReleased: function (mouse) {\n            mouse.accepted = true;\n            if (mouse.button == Qt.LeftButton && " + MOVED + ") return;\n"),
    ],
}
try:      # 즐겨찾기를 함께 쓸 시작 메뉴 위젯의 번호
    rc = open(os.path.expanduser("~/.config/plasma-org.kde.plasma.desktop-appletsrc")).read()
    kick = (re.findall(r"\[Applets\]\[(\d+)\]\n(?:[^\[\n]*\n)*?plugin=org\.kde\.plasma\.kickoff\n", rc) or ["0"])[0]
except OSError: kick = "0"
for q in ("CategoryList.qml", "HoldMenu.qml", "MenuWindow.qml", "SoftValue.qml", "StartIcon.qml"):
    if os.path.isdir(U): shutil.copy(os.path.join(os.path.dirname(os.path.abspath(__file__)), "drawer", q), U)
for name, edits in EDITS.items():
    try: s = open(U + name).read()
    except OSError: continue
    for a, b in edits:
        b = b.replace("@KICKOFF@", kick)
        if b in s: continue
        if s.count(a) == 1: s = s.replace(a, b)
        else: print("앱 서랍: 바꿀 곳을 찾지 못함 -", name, a.strip()[:40])
    open(U + name, "w").write(s)
