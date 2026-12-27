import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtCore
import MarkdownPreview

ApplicationWindow {
    id: win
    width: 960
    height: 760
    minimumWidth: 360
    minimumHeight: 240
    visible: true
    title: backend.name || "Markdown Preview"
    color: theme.background
    font.family: fonts.controls

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool hasFile: backend.path !== ""
    // Beside the page, or over it when there is no room for both.
    readonly property bool sidebarCovers: width < 700
    readonly property int sidebarRoom: sidebar.visible && !sidebarCovers ? sidebar.width : 0

    Settings {
        id: kept
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/markdown-preview/window.conf"
        property bool sidebar: false
        property string pane: "outline"
        property int sidebarWidth: 260
    }
    Component.onCompleted: {
        sidebar.pane = kept.pane === "files" ? "files" : "outline"
        sidebar.open = kept.sidebar && !sidebarCovers
    }

    Shortcut { sequence: "O"; enabled: !win.find.typing; onActivated: backend.pick() }
    Shortcut { sequence: "Ctrl+O"; onActivated: backend.pick() }
    Shortcut { sequence: "Q"; enabled: !win.find.typing; onActivated: Qt.quit() }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+F"; enabled: win.hasFile; onActivated: win.find.open() }
    Shortcut { sequence: "/"; enabled: win.hasFile && !win.find.typing; onActivated: win.find.open() }
    Shortcut { sequences: ["Ctrl+G", "F3"]; enabled: win.hasFile; onActivated: win.find.go(false) }
    Shortcut { sequences: ["Ctrl+Shift+G", "Shift+F3"]; enabled: win.hasFile; onActivated: win.find.go(true) }
    Shortcut { sequence: "N"; enabled: win.find.active && !win.find.typing; onActivated: win.find.go(false) }
    Shortcut { sequence: "Shift+N"; enabled: win.find.active && !win.find.typing; onActivated: win.find.go(true) }
    Shortcut {
        sequence: "Escape"
        enabled: (win.find.active || sidebar.keyed || sidebar.visible && win.sidebarCovers) && !help.opened && !menu.opened && !pageMenu.opened
        onActivated: win.find.active && !sidebar.keyed ? win.find.close() : sidebar.close()
    }
    Shortcut { sequence: "T"; enabled: win.hasFile && !win.find.typing; onActivated: sidebar.toggle("outline") }
    Shortcut { sequence: "F"; enabled: win.hasFile && !win.find.typing; onActivated: sidebar.toggle("files") }
    Shortcut { sequence: "F9"; enabled: win.hasFile; onActivated: sidebar.open ? sidebar.close() : sidebar.show(sidebar.pane) }
    Shortcut { sequence: "Return"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Enter"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Right"; enabled: sidebar.keyed; onActivated: sidebar.sideways(!win.rightToLeft) }
    Shortcut { sequence: "Left"; enabled: sidebar.keyed; onActivated: sidebar.sideways(win.rightToLeft) }
    Shortcut { sequence: "?"; enabled: !win.find.typing; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "F10"; enabled: win.hasFile; onActivated: menu.opened ? menu.close() : toolbar.openMenu() }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Down"; onActivated: sidebar.keyed ? sidebar.list.move(1) : page.scrollLines(1) }
    Shortcut { sequence: "J"; enabled: !win.find.typing; onActivated: sidebar.keyed ? sidebar.list.move(1) : page.scrollLines(1) }
    Shortcut { sequence: "Up"; onActivated: sidebar.keyed ? sidebar.list.move(-1) : page.scrollLines(-1) }
    Shortcut { sequence: "K"; enabled: !win.find.typing; onActivated: sidebar.keyed ? sidebar.list.move(-1) : page.scrollLines(-1) }
    Shortcut { sequence: "PgDown"; onActivated: page.scrollPages(1) }
    Shortcut { sequence: "Space"; enabled: !win.find.typing; onActivated: page.scrollPages(1) }
    Shortcut { sequence: "PgUp"; onActivated: page.scrollPages(-1) }
    Shortcut { sequence: "Shift+Space"; enabled: !win.find.typing; onActivated: page.scrollPages(-1) }
    Shortcut { sequence: "Home"; enabled: !win.find.typing; onActivated: page.scrollToTop() }
    Shortcut { sequence: "Ctrl+Home"; onActivated: page.scrollToTop() }
    Shortcut { sequence: "End"; enabled: !win.find.typing; onActivated: page.scrollToEnd() }
    Shortcut { sequence: "Ctrl+End"; onActivated: page.scrollToEnd() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: page.zoom *= 1.1 }
    Shortcut { sequence: "Ctrl+-"; onActivated: page.zoom /= 1.1 }
    Shortcut { sequence: "Ctrl+0"; onActivated: page.zoom = 1 }
    Shortcut { sequence: "Ctrl+C"; enabled: !win.find.typing; onActivated: page.copy() }
    Shortcut { sequence: "Ctrl+A"; enabled: !win.find.typing; onActivated: page.selectAll() }

    Connections {
        target: backend
        function onOpened(markdown, folder, fragment) { page.open(markdown, folder, fragment) }
        function onChanged(markdown) { page.reload(markdown) }
    }

    MarkdownPage {
        id: page
        objectName: "page"
        anchors.fill: parent
        anchors.topMargin: toolbar.height
        anchors.leftMargin: win.rightToLeft ? 0 : win.sidebarRoom
        anchors.rightMargin: win.rightToLeft ? win.sidebarRoom : 0
        visible: win.hasFile
        clip: true
        focus: true
        theme: win.pageTheme
        fonts: win.pageFonts
        onDocumentRequested: (path, fragment) => backend.open(path, fragment)
        onMenuRequested: (x, y) => pageMenu.popup(page, x, y)

        // In step with the screen, and only while something moves.
        FrameAnimation {
            running: page.moving
            onTriggered: page.advance(frameTime)
        }

        WheelHandler {
            acceptedModifiers: Qt.ControlModifier
            onWheel: event => page.zoom *= Math.pow(1.1, event.angleDelta.y / 120)
        }

        HoverHandler {
            property point last
            onPointChanged: {
                // Qt tells of a pointer that rests too.
                if (point.position === last)
                    return
                last = point.position
                bar.pointerAt(last.x, page.width)
            }
            onHoveredChanged: if (!hovered) bar.near = false
        }
        Connections {
            target: page
            function onScrolled() { bar.wake() }
        }

        SlimScrollBar {
            id: bar
            objectName: "scrollBar"
            anchors { top: parent.top; right: parent.right; bottom: parent.bottom }
            size: page.contentHeight > 0 ? Math.min(1, page.height / page.contentHeight) : 1
            onPositionChanged: if (pressed) page.jumpTo(page.contentTop + position * page.contentHeight)

            Binding {
                target: bar
                property: "position"
                value: page.contentHeight > 0 ? (page.contentY - page.contentTop) / page.contentHeight : 0
                when: !bar.pressed
                restoreMode: Binding.RestoreNone
            }
        }
    }
    readonly property var pageTheme: theme
    readonly property MarkdownPage thePage: page
    readonly property var pageFonts: fonts
    readonly property var theFiles: files
    readonly property FindField find: toolbar.find
    Binding { target: files; property: "current"; value: backend.path }

    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: drop => { if (drop.hasUrls) backend.openUrl(drop.urls[0]) }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            objectName: "empty"
            visible: !win.hasFile
            anchors.centerIn: parent
            width: Math.min(parent.width - 48, 420)
            spacing: 20

            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: qsTr("Open a Markdown file, or drop one here")
                font.pixelSize: 18
            }

            Button {
                id: openButton
                objectName: "openButton"
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Open")
                highlighted: true
                Material.roundedScale: theme.radius
                focusPolicy: Qt.NoFocus
                onClicked: backend.pick()
                contentItem: Label {
                    text: openButton.text
                    font: openButton.font
                    color: theme.accentForeground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        Toolbar {
            id: toolbar
            objectName: "toolbar"
            visible: win.hasFile
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: win.sidebarRoom }
            page: win.thePage
            sidebarShown: win.sidebarRoom > 0
            onSidebarRequested: sidebar.open = true
            onMenuRequested: button => menu.popup(button, win.rightToLeft ? 0 : button.width - menu.width, button.height + 4)
        }

        // Over a narrow page, a click beside the sidebar closes it.
        Rectangle {
            anchors.fill: parent
            visible: sidebar.visible && win.sidebarCovers
            color: Qt.rgba(0, 0, 0, 0.25)
            MouseArea { anchors.fill: parent; onClicked: sidebar.close(); onWheel: wheel => wheel.accepted = true }
        }

        Sidebar {
            id: sidebar
            objectName: "sidebar"
            anchors { top: parent.top; bottom: parent.bottom; left: parent.left }
            width: Math.round(Math.min(kept.sidebarWidth, win.width * (win.sidebarCovers ? 0.85 : 0.5)))
            visible: open && win.hasFile
            page: win.thePage
            files: win.theFiles
            onFileChosen: path => backend.open(path)
            onChosen: if (win.sidebarCovers) close()
            // One that covers the page is not a choice that stays.
            onOpenChanged: if (!win.sidebarCovers) kept.sidebar = open
            onPaneChanged: kept.pane = pane

            // Its edge makes it wider.
            Rectangle {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                width: 2
                color: theme.accent
                opacity: edge.pressed ? 1 : edge.containsMouse ? 0.6 : 0
                Behavior on opacity { NumberAnimation { duration: 120 } }
            }
            MouseArea {
                id: edge
                objectName: "sidebarEdge"
                property real held: 0
                function across(mouse) {
                    const x = mapToItem(null, mouse.x, 0).x
                    return win.rightToLeft ? win.width - x : x
                }
                onPressed: mouse => held = across(mouse) - sidebar.width
                hoverEnabled: true
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right; rightMargin: -4 }
                width: 8
                cursorShape: Qt.SplitHCursor
                preventStealing: true
                onPositionChanged: mouse => {
                    if (pressed)
                        kept.sidebarWidth = Math.max(180, Math.min(480, across(mouse) - held))
                }
            }
        }

        // What went wrong, until it is clicked away or another file opens.
        Rectangle {
            objectName: "error"
            visible: backend.error !== ""
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 16 }
            height: errorText.implicitHeight + 24
            radius: theme.radius
            color: theme.background
            border.color: theme.colors.red

            Label {
                id: errorText
                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 16 }
                wrapMode: Text.Wrap
                text: backend.error
            }
            MouseArea { anchors.fill: parent; onClicked: backend.dismissError() }
        }
    }

    PageMenu {
        id: menu
        objectName: "menu"
        MenuRow { text: qsTr("Open another file"); key: "O"; onTriggered: backend.pick() }
        MenuLine { }
        MenuRow { text: qsTr("Find"); key: "Ctrl F"; onTriggered: win.find.open() }
        MenuRow { text: qsTr("Outline"); key: "T"; onTriggered: sidebar.show("outline") }
        MenuRow { text: qsTr("Files"); key: "F"; onTriggered: sidebar.show("files") }
        MenuLine { }
        MenuRow { text: qsTr("Larger text"); key: "Ctrl +"; onTriggered: page.zoom *= 1.1 }
        MenuRow { text: qsTr("Smaller text"); key: "Ctrl −"; onTriggered: page.zoom /= 1.1 }
        MenuRow { text: qsTr("Normal size"); key: "Ctrl 0"; enabled: page.zoom !== 1; onTriggered: page.zoom = 1 }
        MenuLine { }
        MenuRow { text: qsTr("Shortcuts"); key: "?"; onTriggered: help.open() }
        MenuRow { text: qsTr("Quit"); key: "Q"; onTriggered: Qt.quit() }
    }
    PageMenu {
        id: pageMenu
        objectName: "pageMenu"
        MenuRow { text: qsTr("Copy"); key: "Ctrl C"; enabled: page.hasSelection; onTriggered: page.copy() }
        MenuRow { text: qsTr("Select all"); key: "Ctrl A"; onTriggered: page.selectAll() }
        MenuLine { }
        MenuRow { text: qsTr("Find"); key: "Ctrl F"; onTriggered: win.find.open() }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        focus: true
        padding: 24
        background: Rectangle {
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }

        GridLayout {
            columns: 2
            columnSpacing: 24
            rowSpacing: 8
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "O", action: qsTr("Open another file") },
                    { keys: "↑ ↓  K J", action: qsTr("Scroll") },
                    { keys: "Space", action: qsTr("Scroll one page") },
                    { keys: "Home End", action: qsTr("Go to the top or the end") },
                    { keys: "F9", action: qsTr("Sidebar") },
                    { keys: "T", action: qsTr("Outline") },
                    { keys: "F", action: qsTr("Files") },
                    { keys: "/  Ctrl F", action: qsTr("Find") },
                    { keys: "N  Shift N", action: qsTr("Next or previous match") },
                    { keys: "Ctrl + − 0", action: qsTr("Change the text size") },
                    { keys: "Ctrl C", action: qsTr("Copy") },
                    { keys: "F10", action: qsTr("Menu") },
                    { keys: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Q", action: qsTr("Quit") }
                ].reduce((cells, row) => cells.concat({ text: row.keys, isKey: true }, { text: row.action, isKey: false }), [])
                delegate: Label {
                    required property var modelData
                    text: modelData.text
                    color: modelData.isKey ? theme.accent : theme.foreground
                    font.bold: modelData.isKey
                }
            }
        }
    }
}
