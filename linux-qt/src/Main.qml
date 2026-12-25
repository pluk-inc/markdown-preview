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

    Shortcut { sequence: "O"; enabled: !find.typing; onActivated: backend.pick() }
    Shortcut { sequence: "Ctrl+O"; onActivated: backend.pick() }
    Shortcut { sequence: "Q"; enabled: !find.typing; onActivated: Qt.quit() }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+F"; enabled: win.hasFile; onActivated: find.open() }
    Shortcut { sequence: "/"; enabled: win.hasFile && !find.typing; onActivated: find.open() }
    Shortcut { sequences: ["Ctrl+G", "F3"]; enabled: win.hasFile; onActivated: find.go(false) }
    Shortcut { sequences: ["Ctrl+Shift+G", "Shift+F3"]; enabled: win.hasFile; onActivated: find.go(true) }
    Shortcut { sequence: "N"; enabled: find.visible && !find.typing; onActivated: find.go(false) }
    Shortcut { sequence: "Shift+N"; enabled: find.visible && !find.typing; onActivated: find.go(true) }
    Shortcut {
        sequence: "Escape"
        enabled: (find.visible || sidebar.keyed || sidebar.visible && win.sidebarCovers) && !help.opened && !menu.opened
        onActivated: find.visible && !sidebar.keyed ? find.close() : sidebar.close()
    }
    Shortcut { sequence: "T"; enabled: win.hasFile && !find.typing; onActivated: sidebar.toggle("outline") }
    Shortcut { sequence: "F"; enabled: win.hasFile && !find.typing; onActivated: sidebar.toggle("files") }
    Shortcut { sequence: "F9"; enabled: win.hasFile; onActivated: sidebar.open ? sidebar.close() : sidebar.show(sidebar.pane) }
    Shortcut { sequence: "Return"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Enter"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Right"; enabled: sidebar.keyed; onActivated: sidebar.sideways(!win.rightToLeft) }
    Shortcut { sequence: "Left"; enabled: sidebar.keyed; onActivated: sidebar.sideways(win.rightToLeft) }
    Shortcut { sequence: "?"; enabled: !find.typing; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Down"; onActivated: sidebar.keyed ? sidebar.list.move(1) : page.scrollLines(1) }
    Shortcut { sequence: "J"; enabled: !find.typing; onActivated: sidebar.keyed ? sidebar.list.move(1) : page.scrollLines(1) }
    Shortcut { sequence: "Up"; onActivated: sidebar.keyed ? sidebar.list.move(-1) : page.scrollLines(-1) }
    Shortcut { sequence: "K"; enabled: !find.typing; onActivated: sidebar.keyed ? sidebar.list.move(-1) : page.scrollLines(-1) }
    Shortcut { sequence: "PgDown"; onActivated: page.scrollPages(1) }
    Shortcut { sequence: "Space"; enabled: !find.typing; onActivated: page.scrollPages(1) }
    Shortcut { sequence: "PgUp"; onActivated: page.scrollPages(-1) }
    Shortcut { sequence: "Shift+Space"; enabled: !find.typing; onActivated: page.scrollPages(-1) }
    Shortcut { sequence: "Home"; enabled: !find.typing; onActivated: page.scrollToTop() }
    Shortcut { sequence: "Ctrl+Home"; onActivated: page.scrollToTop() }
    Shortcut { sequence: "End"; enabled: !find.typing; onActivated: page.scrollToEnd() }
    Shortcut { sequence: "Ctrl+End"; onActivated: page.scrollToEnd() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: page.zoom *= 1.1 }
    Shortcut { sequence: "Ctrl+-"; onActivated: page.zoom /= 1.1 }
    Shortcut { sequence: "Ctrl+0"; onActivated: page.zoom = 1 }
    Shortcut { sequence: "Ctrl+C"; enabled: !find.typing; onActivated: page.copy() }
    Shortcut { sequence: "Ctrl+A"; enabled: !find.typing; onActivated: page.selectAll() }

    Connections {
        target: backend
        function onOpened(markdown, folder, fragment) { page.open(markdown, folder, fragment) }
        function onChanged(markdown) { page.reload(markdown) }
    }

    MarkdownPage {
        id: page
        objectName: "page"
        anchors.fill: parent
        anchors.leftMargin: win.rightToLeft ? 0 : win.sidebarRoom
        anchors.rightMargin: win.rightToLeft ? win.sidebarRoom : 0
        visible: win.hasFile
        clip: true
        focus: true
        theme: win.pageTheme
        fonts: win.pageFonts
        onDocumentRequested: (path, fragment) => backend.open(path, fragment)
        onMenuRequested: (x, y) => menu.popup(page, x, y)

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
            MouseArea {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right; rightMargin: -4 }
                width: 8
                cursorShape: Qt.SplitHCursor
                preventStealing: true
                onPositionChanged: mouse => {
                    const x = mapToItem(null, mouse.x, 0).x
                    kept.sidebarWidth = Math.max(180, Math.min(480, win.rightToLeft ? win.width - x : x))
                }
            }
        }

        FindBar {
            id: find
            objectName: "findBar"
            page: win.thePage
            // Clear of the scroll bar.
            anchors { top: parent.top; right: parent.right; topMargin: 12; rightMargin: 28 }
            width: Math.min(implicitWidth, win.width - win.sidebarRoom - 40)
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

    Menu {
        id: menu
        objectName: "menu"
        background: Rectangle {
            implicitWidth: 200
            color: theme.background
            border.color: theme.colors.selection
            radius: theme.radius
        }
        MenuItem { text: qsTr("Copy"); enabled: page.hasSelection; onTriggered: page.copy() }
        MenuItem { text: qsTr("Select all"); onTriggered: page.selectAll() }
        MenuSeparator { }
        MenuItem { text: qsTr("Find"); onTriggered: find.open() }
        MenuItem { text: qsTr("Outline"); onTriggered: sidebar.show("outline") }
        MenuItem { text: qsTr("Files"); onTriggered: sidebar.show("files") }
        MenuItem { text: qsTr("Open another file"); onTriggered: backend.pick() }
        MenuItem { text: qsTr("Shortcuts"); onTriggered: help.open() }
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
                    { keys: "T", action: qsTr("Outline") },
                    { keys: "F", action: qsTr("Files") },
                    { keys: "/  Ctrl F", action: qsTr("Find") },
                    { keys: "N  Shift N", action: qsTr("Next or previous match") },
                    { keys: "Ctrl + − 0", action: qsTr("Change the text size") },
                    { keys: "Ctrl C", action: qsTr("Copy") },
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
