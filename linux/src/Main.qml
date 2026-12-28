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
    title: (backend.unsaved ? "• " : "") + (backend.name || "Markdown Preview")
    color: theme.background
    font.family: fonts.controls

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    readonly property bool rightToLeft: Qt.application.layoutDirection === Qt.RightToLeft
    readonly property bool hasFile: backend.path !== ""
    readonly property bool sidebarCovers: width < 700
    readonly property int sidebarRoom: sidebar.visible && !sidebarCovers ? sidebar.width : 0

    Settings {
        id: kept
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/markdown-preview/window.conf"
        property bool sidebar: false
        property string pane: "outline"
        property int sidebarWidth: 260
        property bool source: false
    }
    Component.onCompleted: {
        sidebar.pane = kept.pane === "files" ? "files" : "outline"
        sidebar.open = kept.sidebar && !sidebarCovers
        page.source = kept.source
    }

    function edit() {
        if (page.editing) {
            page.editing = false
        } else if (backend.editable) {
            page.editing = true
            page.forceActiveFocus()
        } else {
            backend.refuseEdit()
        }
    }
    function save() { if (backend.unsaved || backend.changedOnDisk) backend.save(page.markdown()) }
    onClosing: close => { if (!backend.mayClose()) close.accepted = false }

    readonly property bool sidebarOver: sidebar.visible && sidebarCovers
    function stepBack() {
        if (find.active && !sidebar.keyed)
            find.close()
        else if (sidebar.keyed || sidebarOver)
            sidebar.close()
        else
            page.editing = false
    }

    readonly property bool letters: !find.typing && !page.editing

    Shortcut { sequence: "Ctrl+E"; enabled: win.hasFile; onActivated: win.edit() }
    Shortcut { sequence: "Ctrl+S"; enabled: win.hasFile; onActivated: win.save() }
    Shortcut { sequence: "Ctrl+B"; enabled: page.editing; onActivated: page.apply("bold") }
    Shortcut { sequence: "Ctrl+I"; enabled: page.editing; onActivated: page.apply("italic") }
    Shortcut { sequence: "Ctrl+K"; enabled: page.editing; onActivated: linkBox.show(toolbar.linkButton()) }
    Shortcut { sequence: "Ctrl+Shift+V"; enabled: page.editing; onActivated: page.source = !page.source }

    Shortcut { sequence: "O"; enabled: win.letters; onActivated: backend.pick() }
    Shortcut { sequence: "Ctrl+O"; onActivated: backend.pick() }
    Shortcut { sequence: "Q"; enabled: win.letters; onActivated: win.close() }
    Shortcut { sequences: ["Ctrl+Q", "Ctrl+W"]; onActivated: win.close() }
    Shortcut { sequence: "Ctrl+F"; enabled: win.hasFile; onActivated: win.find.open() }
    Shortcut { sequence: "/"; enabled: win.hasFile && win.letters; onActivated: win.find.open() }
    Shortcut { sequences: ["Ctrl+G", "F3"]; enabled: win.hasFile; onActivated: win.find.go(false) }
    Shortcut { sequences: ["Ctrl+Shift+G", "Shift+F3"]; enabled: win.hasFile; onActivated: win.find.go(true) }
    Shortcut { sequence: "N"; enabled: win.find.active && win.letters; onActivated: win.find.go(false) }
    Shortcut { sequence: "Shift+N"; enabled: win.find.active && win.letters; onActivated: win.find.go(true) }
    Shortcut {
        sequence: "Escape"
        enabled: (win.find.active || sidebar.keyed || page.editing || win.sidebarOver) && !help.opened && !menu.opened && !pageMenu.opened
        onActivated: win.stepBack()
    }
    Shortcut { sequence: "Alt+W"; enabled: win.find.active; onActivated: win.find.wordStart = !win.find.wordStart }
    Shortcut { sequence: "Ctrl+Shift+B"; enabled: win.hasFile; onActivated: sidebar.toggle("outline") }
    Shortcut { sequence: "Ctrl+Shift+E"; enabled: win.hasFile; onActivated: sidebar.toggle("files") }
    Shortcut { sequence: "T"; enabled: win.hasFile && win.letters; onActivated: sidebar.toggle("outline") }
    Shortcut { sequence: "F"; enabled: win.hasFile && win.letters; onActivated: sidebar.toggle("files") }
    Shortcut { sequence: "F9"; enabled: win.hasFile; onActivated: sidebar.open ? sidebar.close() : sidebar.show(sidebar.pane) }
    Shortcut { sequence: "Return"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Enter"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Right"; enabled: sidebar.keyed; onActivated: sidebar.sideways(!win.rightToLeft) }
    Shortcut { sequence: "Left"; enabled: sidebar.keyed; onActivated: sidebar.sideways(win.rightToLeft) }
    Shortcut { sequence: "?"; enabled: win.letters; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "F10"; enabled: win.hasFile; onActivated: menu.opened ? menu.close() : toolbar.openMenu() }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "Down"; onActivated: sidebar.keyed ? sidebar.list.move(1) : page.scrollLines(1) }
    Shortcut { sequence: "J"; enabled: win.letters || sidebar.keyed; onActivated: sidebar.keyed ? sidebar.list.move(1) : page.scrollLines(1) }
    Shortcut { sequence: "Up"; onActivated: sidebar.keyed ? sidebar.list.move(-1) : page.scrollLines(-1) }
    Shortcut { sequence: "K"; enabled: win.letters || sidebar.keyed; onActivated: sidebar.keyed ? sidebar.list.move(-1) : page.scrollLines(-1) }
    Shortcut { sequence: "PgDown"; onActivated: page.scrollPages(1) }
    Shortcut { sequence: "Space"; enabled: win.letters; onActivated: page.scrollPages(1) }
    Shortcut { sequence: "PgUp"; onActivated: page.scrollPages(-1) }
    Shortcut { sequence: "Shift+Space"; enabled: win.letters; onActivated: page.scrollPages(-1) }
    Shortcut { sequence: "Home"; enabled: !win.find.typing; onActivated: page.scrollToTop() }
    Shortcut { sequence: "Ctrl+Home"; onActivated: page.scrollToTop() }
    Shortcut { sequence: "End"; enabled: !win.find.typing; onActivated: page.scrollToEnd() }
    Shortcut { sequence: "Ctrl+End"; onActivated: page.scrollToEnd() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: page.zoom *= 1.1 }
    Shortcut { sequence: "Ctrl+-"; onActivated: page.zoom /= 1.1 }
    Shortcut { sequence: "Ctrl+0"; onActivated: page.zoom = 1 }
    Shortcut { sequence: "Ctrl+C"; enabled: !win.find.typing; onActivated: page.copy() }
    Shortcut { sequence: "Ctrl+A"; enabled: !win.find.typing; onActivated: page.selectAll() }

    function closeBoxes() { linkBox.close(); codeTools.close(); if (diagramTools.item) diagramTools.item.close() }

    Connections {
        target: backend
        function onOpened(markdown, folder, fragment) { win.closeBoxes(); page.open(markdown, folder, fragment) }
        function onChanged(markdown) { win.closeBoxes(); page.reload(markdown) }
        function onConflicted() { if (!backend.leaving) conflict.open() }
        function onPlaceRequested(fragment) { page.goToHeading(fragment) }
        function onCloseRequested() { win.close() }
        function onLeaveRequested() { leaving.open() }
        function onPathChanged() { if (!backend.editable) page.editing = false }
    }
    Connections {
        target: page
        function onTextChanged() { backend.typed(); settled.restart() }
        function onSourceChanged() { kept.source = page.source }
    }
    Timer {
        id: settled
        interval: 250
        onTriggered: backend.compare(page.markdown())
    }
    AskBox {
        id: leaving
        objectName: "leaving"
        careful: backend.changedOnDisk
        title: qsTr("Save your changes to %1?").arg(backend.name)
        message: backend.changedOnDisk ? qsTr("Another program also changed this file. Saving replaces its version with yours.")
                                       : qsTr("Your changes are lost if you don’t save them.")
        yes: backend.changedOnDisk ? qsTr("Replace") : qsTr("Save")
        other: qsTr("Don’t save")
        onAgreed: {
            const replace = backend.changedOnDisk
            backend.saveAndLeave(page.markdown(), replace)
            if (backend.leaving)
                backend.changedOnDisk && !replace ? Qt.callLater(leaving.open) : backend.stay()
        }
        onOtherChosen: backend.discardAndLeave()
        onRefused: backend.stay()
        onClosed: page.forceActiveFocus()
    }
    AskBox {
        id: conflict
        objectName: "conflict"
        careful: true
        title: qsTr("%1 changed on disk").arg(backend.name)
        message: qsTr("Another program saved this file while you were editing it.")
        yes: qsTr("Replace with mine")
        other: qsTr("Use the other version")
        onAgreed: backend.save(page.markdown(), true)
        onOtherChosen: backend.takeFromDisk()
        onClosed: page.forceActiveFocus()
    }
    LinkBox {
        id: linkBox
        objectName: "linkBox"
        page: win.thePage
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
        language: translator.language
        onDocumentRequested: (path, fragment) => backend.open(path, fragment)
        onMenuRequested: (x, y) => pageMenu.popup(page, x, y)

        FrameAnimation {
            running: page.moving
            onTriggered: page.advance(frameTime)
        }

        HoverHandler {
            property point last
            onPointChanged: {
                if (point.position === last)
                    return
                last = point.position
                bar.pointerAt(last.x, page.width)
                codeTools.pointer = last
            }
            onHoveredChanged: {
                if (!hovered)
                    bar.near = false
                codeTools.over = hovered
            }
        }
        Connections {
            target: page
            function onScrolled() { bar.wake() }
        }

        CodeTools {
            id: codeTools
            objectName: "codeTools"
            anchors.fill: parent
            page: win.thePage
        }
        Loader {
            id: diagramTools
            anchors.fill: parent
            active: page.figure.id !== undefined || item
            sourceComponent: DiagramTools { page: win.thePage }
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
            onEditRequested: win.edit()
            onLinkRequested: linkBox.show(toolbar.linkButton())
            menuShown: menu.shown
            onMenuRequested: button => menu.drop(button)
        }

        Rectangle {
            anchors.fill: parent
            visible: win.sidebarOver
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
            onOpenChanged: if (!win.sidebarCovers) kept.sidebar = open
            onPaneChanged: kept.pane = pane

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
        MenuRow { text: qsTr("Open another file"); key: "Ctrl O"; onTriggered: backend.pick() }
        MenuRow { text: page.editing ? qsTr("Stop editing") : qsTr("Edit"); key: "Ctrl E"; onTriggered: win.edit() }
        MenuRow { text: qsTr("Save"); key: "Ctrl S"; enabled: backend.unsaved; onTriggered: win.save() }
        MenuLine { }
        MenuRow { text: qsTr("Find"); key: "Ctrl F"; onTriggered: win.find.open() }
        MenuRow { text: qsTr("Outline"); key: "Ctrl Shift B"; onTriggered: sidebar.show("outline") }
        MenuRow { text: qsTr("Files"); key: "Ctrl Shift E"; onTriggered: sidebar.show("files") }
        MenuLine { }
        MenuRow { text: qsTr("Larger text"); key: "Ctrl +"; onTriggered: page.zoom *= 1.1 }
        MenuRow { text: qsTr("Smaller text"); key: "Ctrl −"; onTriggered: page.zoom /= 1.1 }
        MenuRow { text: qsTr("Normal size"); key: "Ctrl 0"; enabled: page.zoom !== 1; onTriggered: page.zoom = 1 }
        MenuLine { }
        MenuRow { text: qsTr("Shortcuts"); key: "F1"; onTriggered: help.open() }
        MenuRow { text: qsTr("Quit"); key: "Ctrl Q"; onTriggered: win.close() }
    }
    PageMenu {
        id: pageMenu
        objectName: "pageMenu"
        MenuRow { text: qsTr("Cut"); key: "Ctrl X"; visible: page.editing; enabled: page.hasSelection; onTriggered: page.cut() }
        MenuRow { text: qsTr("Copy"); key: "Ctrl C"; enabled: page.hasSelection; onTriggered: page.copy() }
        MenuRow { text: qsTr("Paste"); key: "Ctrl V"; visible: page.editing; onTriggered: page.paste() }
        MenuRow { text: qsTr("Select all"); key: "Ctrl A"; onTriggered: page.selectAll() }
        MenuLine { }
        MenuRow { text: qsTr("Find"); key: "Ctrl F"; onTriggered: win.find.open() }
    }

    Popup {
        id: help
        objectName: "help"
        anchors.centerIn: Overlay.overlay
        modal: true
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, theme.light ? 0.25 : 0.5) }
        focus: true
        padding: 20
        background: Rectangle {
            color: theme.background
            border.color: Qt.alpha(theme.foreground, 0.18)
            radius: theme.radius
        }

        GridLayout {
            columns: 2
            columnSpacing: 24
            rowSpacing: 6
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "Ctrl O", letter: "O", action: qsTr("Open another file") },
                    { keys: "Ctrl E", action: qsTr("Edit") },
                    { keys: "Ctrl S", action: qsTr("Save") },
                    { keys: "Ctrl Z  Ctrl Shift Z", action: qsTr("Undo or redo") },
                    { keys: "↑ ↓", letter: "K J", reading: true, action: qsTr("Scroll") },
                    { keys: "Page Down", letter: "Space", action: qsTr("Scroll one page") },
                    { keys: page.editing ? "Ctrl Home  Ctrl End" : "Home End", action: qsTr("Go to the top or the end") },
                    { keys: "F9", action: qsTr("Sidebar") },
                    { keys: "Ctrl Shift B", letter: "T", action: qsTr("Outline") },
                    { keys: "Ctrl Shift E", letter: "F", action: qsTr("Files") },
                    { keys: "Ctrl F", letter: "/", action: qsTr("Find") },
                    { keys: "F3  Shift F3", letter: "N", action: qsTr("Next or previous match") },
                    { keys: "Alt W", action: qsTr("Find only at the start of words") },
                    { keys: "Ctrl + − 0", action: qsTr("Change the text size") },
                    { keys: "Ctrl C", action: qsTr("Copy") },
                    { keys: "F10", action: qsTr("Menu") },
                    { keys: "F1", letter: "?", action: qsTr("Show or hide the shortcuts") },
                    { keys: "Ctrl Q", letter: "Q", action: qsTr("Quit") }
                ].filter(row => !row.reading || !page.editing).reduce((cells, row) => cells.concat({ text: row.letter && !page.editing ? row.keys + "   " + row.letter : row.keys, isKey: true }, { text: row.action, isKey: false }), [])
                delegate: Label {
                    required property var modelData
                    text: modelData.text
                    font.pixelSize: modelData.isKey ? 12 : 13
                    opacity: modelData.isKey ? 0.6 : 1
                }
            }
        }
    }
}
