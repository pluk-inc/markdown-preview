import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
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

    Shortcut { sequences: ["O", "Ctrl+O"]; onActivated: backend.pick() }
    Shortcut { sequences: ["Q", "Ctrl+Q", "Ctrl+W"]; onActivated: Qt.quit() }
    Shortcut { sequence: "?"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequence: "F1"; onActivated: help.opened ? help.close() : help.open() }
    Shortcut { sequences: ["Down", "J"]; onActivated: page.scrollLines(1) }
    Shortcut { sequences: ["Up", "K"]; onActivated: page.scrollLines(-1) }
    Shortcut { sequences: ["Space", "PgDown"]; onActivated: page.scrollPages(1) }
    Shortcut { sequences: ["Shift+Space", "PgUp"]; onActivated: page.scrollPages(-1) }
    Shortcut { sequences: ["Home", "Ctrl+Home"]; onActivated: page.scrollToTop() }
    Shortcut { sequences: ["End", "Ctrl+End"]; onActivated: page.scrollToEnd() }
    Shortcut { sequences: ["Ctrl++", "Ctrl+="]; onActivated: page.zoom *= 1.1 }
    Shortcut { sequence: "Ctrl+-"; onActivated: page.zoom /= 1.1 }
    Shortcut { sequence: "Ctrl+0"; onActivated: page.zoom = 1 }
    Shortcut { sequence: "Ctrl+C"; onActivated: page.copy() }
    Shortcut { sequence: "Ctrl+A"; onActivated: page.selectAll() }

    Connections {
        target: backend
        function onOpened(markdown, folder, fragment) { page.open(markdown, folder, fragment) }
        function onChanged(markdown) { page.reload(markdown) }
    }

    MarkdownPage {
        id: page
        objectName: "page"
        anchors.fill: parent
        visible: win.hasFile
        clip: true
        focus: true
        theme: win.pageTheme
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

        ScrollBar {
            id: bar
            objectName: "scrollBar"
            anchors { top: parent.top; right: parent.right; bottom: parent.bottom }
            orientation: Qt.Vertical
            policy: ScrollBar.AsNeeded
            minimumSize: 0.05
            size: page.contentHeight > 0 ? Math.min(1, page.height / page.contentHeight) : 1
            active: page.moving || hovered || pressed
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
