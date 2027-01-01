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
    readonly property MarkdownPage page: tabs.current.page
    readonly property var backend: tabs.current.backend
    readonly property bool hasFile: backend.path !== ""
    readonly property bool hasFolder: files.root !== ""
    readonly property bool sidebarCovers: width < 700
    readonly property int sidebarRoom: sidebar.visible && !sidebarCovers ? sidebar.width : 0

    Settings {
        id: kept
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/markdown-preview/window.conf"
        property bool sidebar: false
        property string pane: "outline"
        property int sidebarWidth: 260
        property bool source: false
        function offered() { sync(); return String(value("defaultOffered")) === "true" }
    }
    onHasFileChanged: {
        if (hasFile && !kept.offered())
            defaultApp.look()
        reportUse()
    }
    onActiveChanged: reportUse()
    function reportUse() {
        if (active && hasFile)
            usage.appBecameActive()
    }
    Component.onCompleted: {
        sidebar.pane = kept.pane === "files" ? "files" : "outline"
        sidebar.open = kept.sidebar && !sidebarCovers
        page.source = kept.source
    }
    onPageChanged: {
        if (page.parent !== paper) {
            page.parent = paper
            page.anchors.fill = paper
            page.theme = theme
            page.fonts = fonts
            page.language = Qt.binding(() => translator.language)
        }
        closeBoxes()
        conflict.close()
        if (!sidebar.keyed)
            page.forceActiveFocus()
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
    property var restartsAt: null
    function restart() {
        restartsAt = backend.path
        close()
    }
    function save() { if (backend.unsaved || backend.changedOnDisk) backend.save(page.markdown()) }
    onClosing: close => {
        if (!tabs.mayClose())
            close.accepted = false
        else if (restartsAt !== null)
            updater.restartWith(tabs.pathsToReopen(restartsAt))
    }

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

    Shortcut { sequence: "O"; enabled: win.letters; onActivated: tabs.pick() }
    Shortcut { sequence: "Ctrl+O"; onActivated: tabs.pick() }
    Shortcut { sequence: "Q"; enabled: win.letters; onActivated: win.close() }
    Shortcut { sequence: "Ctrl+Q"; onActivated: win.close() }
    Shortcut { sequence: "Ctrl+T"; onActivated: tabs.add() }
    Shortcut { sequence: "Ctrl+W"; onActivated: tabs.close(tabs.currentIndex) }
    Shortcut { sequence: "Ctrl+Shift+T"; onActivated: tabs.reopen() }
    Shortcut { sequence: "Ctrl+Tab"; onActivated: tabs.step(1) }
    Shortcut { sequence: "Ctrl+Shift+Tab"; onActivated: tabs.step(-1) }
    Instantiator {
        model: 9
        Shortcut {
            required property int index
            sequence: "Alt+" + (index + 1)
            onActivated: tabs.activate(index === 8 ? tabs.count - 1 : index)
        }
    }
    Shortcut { sequence: "Ctrl+F"; enabled: win.hasFile; onActivated: win.find.open() }
    Shortcut { sequence: "/"; enabled: win.hasFile && win.letters; onActivated: win.find.open() }
    Shortcut { sequences: ["Ctrl+G", "F3"]; enabled: win.hasFile; onActivated: win.find.go(false) }
    Shortcut { sequences: ["Ctrl+Shift+G", "Shift+F3"]; enabled: win.hasFile; onActivated: win.find.go(true) }
    Shortcut { sequence: "N"; enabled: win.find.active && win.letters; onActivated: win.find.go(false) }
    Shortcut { sequence: "Shift+N"; enabled: win.find.active && win.letters; onActivated: win.find.go(true) }
    Shortcut {
        sequence: "Escape"
        enabled: win.find.active || sidebar.keyed || page.editing || win.sidebarOver
        onActivated: win.stepBack()
    }
    Shortcut { sequence: "Alt+W"; enabled: win.find.active; onActivated: win.find.wordStart = !win.find.wordStart }
    Shortcut { sequence: "Ctrl+Shift+B"; enabled: win.hasFolder; onActivated: sidebar.toggle("outline") }
    Shortcut { sequence: "Ctrl+Shift+E"; enabled: win.hasFolder; onActivated: sidebar.toggle("files") }
    Shortcut { sequence: "T"; enabled: win.hasFolder && win.letters; onActivated: sidebar.toggle("outline") }
    Shortcut { sequence: "F"; enabled: win.hasFolder && win.letters; onActivated: sidebar.toggle("files") }
    Shortcut { sequence: "F9"; enabled: win.hasFolder; onActivated: sidebar.open ? sidebar.close() : sidebar.show(sidebar.pane) }
    Shortcut { sequence: "Ctrl+Shift+O"; onActivated: win.hasFolder ? sidebar.openFolderMenu() : files.pick() }
    Shortcut { sequence: "Ctrl+D"; enabled: sidebar.visible && sidebar.pane === "files"; onActivated: files.setFavorite(files.root, !files.favorite) }
    Shortcut { sequence: "Return"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Enter"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex) }
    Shortcut { sequence: "Ctrl+Return"; enabled: sidebar.keyed; onActivated: sidebar.choose(sidebar.list.currentIndex, true) }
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

    function closeBoxes() { linkBox.close(); pageLayer.close(); diagramTools.item?.close(); tableTools.item?.close(); pageMenu.close() }

    Connections {
        target: backend
        function onOpened() { win.closeBoxes() }
        function onChanged() { win.closeBoxes() }
        function onConflicted() { if (!backend.leaving) conflict.open() }
        function onLeaveRequested() { leaving.open() }
    }
    Connections {
        target: tabs
        function onCloseRequested() { win.close() }
        function onStayed() { win.restartsAt = null }
    }
    Connections {
        target: files
        function onFolderRequested() { sidebar.show("files") }
    }
    Connections {
        target: page
        function onSourceChanged() { kept.source = page.source }
        function onScrolled() { pageLayer.wake() }
        function onExpandRequested(item) {
            viewer.active = true
            viewer.item.present(item, backend.path)
        }
        function onMenuRequested(x, y, cell) {
            pageMenu.cell = cell
            pageMenu.editsTable = page.editing && cell.id !== undefined
            pageMenu.popup(page, x, y)
        }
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
            const asked = backend, replace = asked.changedOnDisk
            asked.saveAndLeave(page.markdown(), replace)
            if (asked.leaving)
                asked.changedOnDisk && !replace ? Qt.callLater(leaving.open) : asked.stay()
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
    Connections {
        target: defaultApp
        function onLooked() {
            if (kept.offered() || leaving.opened || conflict.opened)
                return
            kept.setValue("defaultOffered", true)
            kept.sync()
            if (defaultApp.available)
                offer.open()
        }
        function onFailed() { backend.setError(qsTr("Could not change the app that opens Markdown files")) }
    }
    AskBox {
        id: offer
        objectName: "offer"
        careful: true
        title: qsTr("Open Markdown files with Markdown Preview?")
        message: qsTr("They will open here when you choose them in the file manager. You can also do this later from the menu.")
        yes: qsTr("Make default")
        no: qsTr("Not now")
        onAgreed: defaultApp.take()
        onClosed: page.forceActiveFocus()
    }
    LinkBox {
        id: linkBox
        objectName: "linkBox"
        page: win.page
    }

    Item {
        id: paper
        anchors.fill: parent
        anchors.topMargin: win.tabRoom + toolbar.height
        anchors.leftMargin: win.rightToLeft ? 0 : win.sidebarRoom
        anchors.rightMargin: win.rightToLeft ? win.sidebarRoom : 0
        clip: true
    }
    PageLayer {
        id: pageLayer
        parent: win.page
        anchors.fill: parent
        page: win.page

        Loader {
            id: diagramTools
            anchors.fill: parent
            active: page.figure.id !== undefined || item
            sourceComponent: DiagramTools { page: win.page }
        }
        Loader {
            id: tableTools
            anchors.fill: parent
            active: page.table.id !== undefined || item
            sourceComponent: TableTools { page: win.page; pointer: pageLayer.pointer }
        }
        Loader {
            anchors.fill: parent
            active: page.picture.width !== undefined || item
            sourceComponent: PictureTools { page: win.page }
        }
    }
    readonly property int tabRoom: strip.visible ? strip.height : 0
    readonly property var theFiles: files
    readonly property FindField find: toolbar.find
    Binding { target: files; property: "current"; value: backend.holdsNotes ? "" : backend.path }
    Connections {
        target: updater
        function onNotesRead(notes) {
            if (notes.toString().startsWith("file:"))
                win.notes = notes
            else
                Qt.openUrlExternally(notes)
        }
    }
    property url notes
    readonly property bool opensNotes: notes.toString() !== "" && !backend.leaving
    onOpensNotesChanged: if (opensNotes) Qt.callLater(openNotes)
    function openNotes() {
        if (!opensNotes)
            return
        const waiting = notes
        notes = ""
        tabs.openUrls([waiting])
    }

    DropArea {
        anchors.fill: parent
        keys: ["text/uri-list"]
        onDropped: drop => { if (drop.hasUrls) tabs.openUrls(drop.urls) }
    }

    Item {
        anchors.fill: parent
        LayoutMirroring.enabled: win.rightToLeft
        LayoutMirroring.childrenInherit: true

        ColumnLayout {
            objectName: "empty"
            visible: !win.hasFile
            anchors { centerIn: parent; horizontalCenterOffset: (win.rightToLeft ? -1 : 1) * win.sidebarRoom / 2 }
            width: Math.min(parent.width - win.sidebarRoom - 48, 420)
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
                onClicked: tabs.pick()
                contentItem: Label {
                    text: openButton.text
                    font: openButton.font
                    color: theme.accentForeground
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        TabStrip {
            id: strip
            objectName: "tabs"
            visible: tabs.count > 1
            anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: win.sidebarRoom }
        }

        Toolbar {
            id: toolbar
            objectName: "toolbar"
            visible: win.hasFile
            anchors { top: parent.top; topMargin: win.tabRoom; left: parent.left; right: parent.right; leftMargin: win.sidebarRoom }
            page: win.page
            backend: win.backend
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
            visible: open && win.hasFolder
            page: win.page
            files: win.theFiles
            onFileChosen: (path, newTab) => tabs.open(path, "", newTab)
            onFileKept: path => tabs.keep(path)
            onFileAdded: path => tabs.openInFront(path)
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

        Loader {
            active: updater.state !== "" || item
            anchors { right: parent.right; bottom: parent.bottom; rightMargin: 16; bottomMargin: 16 + (errorBox.visible ? errorBox.height + 12 : 0) }
            sourceComponent: UpdateCapsule {
                objectName: "updateCapsule"
                onRelaunchRequested: win.restart()
                onShownChanged: if (!shown && activeFocus) page.forceActiveFocus()
            }
        }

        Rectangle {
            id: errorBox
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
        onAboutToShow: {
            defaultApp.look()
            usage.look()
            updater.look()
        }
        MenuRow { text: qsTr("Open another file"); key: "Ctrl O"; onTriggered: tabs.pick() }
        MenuRow { text: qsTr("New tab"); key: "Ctrl T"; onTriggered: tabs.add() }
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
        MenuRow { objectName: "defaultRow"; text: qsTr("Make default for Markdown files"); visible: defaultApp.available; onTriggered: { backend.dismissError(); defaultApp.take() } }
        MenuRow {
            objectName: "usageRow"
            text: qsTr("Share anonymous usage data")
            hint: qsTr("At most once a day: the versions of the app and of Linux, and your language. Never your files.")
            marked: usage.enabled
            visible: usage.available
            onTriggered: usage.enabled = !marked
        }
        MenuRow {
            objectName: "updateRow"
            text: qsTr("Update automatically")
            hint: qsTr("Looks for a new version once a day and installs it when you quit.")
            marked: updater.automatic
            visible: updater.available
            onTriggered: updater.automatic = !marked
        }
        MenuRow { text: qsTr("Shortcuts"); key: "F1"; onTriggered: help.open() }
        MenuRow { objectName: "aboutRow"; text: qsTr("About Markdown Preview"); onTriggered: { about.active = true; about.item.open() } }
        MenuRow { text: qsTr("Quit"); key: "Ctrl Q"; onTriggered: win.close() }
    }
    PageMenu {
        id: pageMenu
        objectName: "pageMenu"
        property var cell: ({})
        property bool editsTable: false
        MenuRow { text: qsTr("Cut"); key: "Ctrl X"; visible: page.editing; enabled: page.hasSelection; onTriggered: page.cut() }
        MenuRow { text: qsTr("Copy"); key: "Ctrl C"; enabled: page.hasSelection; onTriggered: page.copy() }
        MenuRow { text: qsTr("Paste"); key: "Ctrl V"; visible: page.editing; onTriggered: page.paste() }
        MenuRow { text: qsTr("Select all"); key: "Ctrl A"; onTriggered: page.selectAll() }
        TableMenu { objectName: "tableRowMenu"; page: win.page; cell: pageMenu.cell; offered: pageMenu.editsTable }
        TableMenu { objectName: "tableColumnMenu"; page: win.page; cell: pageMenu.cell; column: true; offered: pageMenu.editsTable }
        MenuRow { objectName: "expandTableRow"; text: qsTr("Expand table"); visible: pageMenu.cell.id !== undefined; onTriggered: page.expandTable(pageMenu.cell.id) }
        MenuLine { }
        MenuRow { text: qsTr("Find"); key: "Ctrl F"; onTriggered: win.find.open() }
    }

    Loader {
        id: viewer
        active: false
        sourceComponent: Viewer {
            transientParent: win
            onClosing: Qt.callLater(() => viewer.active = false)
            onDocumentRequested: (path, fragment, newTab) => {
                tabs.open(path, fragment, newTab)
                if (!newTab)
                    close()
            }
        }
    }
    Loader {
        id: about
        active: false
        sourceComponent: AboutBox { objectName: "about"; parent: win.contentItem }
    }
    ModalBox {
        id: help
        objectName: "help"
        radius: theme.radius

        GridLayout {
            columns: 2
            columnSpacing: 24
            rowSpacing: 6
            LayoutMirroring.enabled: win.rightToLeft
            LayoutMirroring.childrenInherit: true

            Repeater {
                model: [
                    { keys: "Ctrl O", letter: "O", action: qsTr("Open another file") },
                    { keys: "Ctrl T  Ctrl W", action: qsTr("New tab or close tab") },
                    { keys: "Ctrl Tab  Alt 1–9", action: qsTr("Go to a tab") },
                    { keys: "Ctrl Shift T", action: qsTr("Open the last closed tab again") },
                    { keys: "Ctrl E", action: qsTr("Edit") },
                    { keys: "Ctrl S", action: qsTr("Save") },
                    { keys: "Ctrl Z  Ctrl Shift Z", action: qsTr("Undo or redo") },
                    { keys: "↑ ↓", letter: "K J", reading: true, action: qsTr("Scroll") },
                    { keys: "Page Down", letter: "Space", action: qsTr("Scroll one page") },
                    { keys: page.editing ? "Ctrl Home  Ctrl End" : "Home End", action: qsTr("Go to the top or the end") },
                    { keys: "F9", action: qsTr("Sidebar") },
                    { keys: "Ctrl Shift B", letter: "T", action: qsTr("Outline") },
                    { keys: "Ctrl Shift E", letter: "F", action: qsTr("Files") },
                    { keys: "Ctrl Shift O", action: qsTr("Switch folder") },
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
