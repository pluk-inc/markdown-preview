import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtCore
import MarkdownPreview

ApplicationWindow {
    id: viewer
    objectName: "viewer"

    property var item: null
    readonly property bool hasTable: item !== null && item.table
    readonly property bool hasDiagram: item !== null && item.diagram
    readonly property bool full: visibility === Window.FullScreen
    signal documentRequested(string path, string fragment, bool newTab)

    function present(shown, document) {
        item = shown
        copyButton.copied = undefined
        if (shown.table) {
            page.partOf = document
            page.zoom = shown.zoom
            page.open(shown.text, shown.folder)
        }
        canvas.show(shown)
        const front = shown.table ? page : canvas
        front.forceActiveFocus()
        if (!visible) {
            show()
        } else {
            raise()
            requestActivate()
        }
    }
    function keepSize() {
        if (visibility === Window.Windowed) {
            kept.width = width
            kept.height = height
        }
    }
    function toggleFull() {
        keepSize()
        full ? showNormal() : showFullScreen()
    }
    function copy() {
        if (hasTable && page.hasSelection)
            page.copy()
        else if (hasTable || hasDiagram)
            item.copyText()
        else if (!canvas.copy())
            return
        copyButton.showCopied()
    }
    function zoomBy(steps) { hasTable ? page.zoom *= Math.pow(1.1, steps) : canvas.zoom(Math.pow(1.25, steps)) }
    function resetZoom() { hasTable ? page.zoom = item.zoom : canvas.fit() }

    width: kept.width > 0 ? kept.width : Math.round(Math.min(Screen.width * 0.9, Screen.height * 0.9 * 16 / 9))
    height: kept.height > 0 ? kept.height : Math.round(Math.min(Screen.height * 0.9, Screen.width * 0.9 * 9 / 16))
    minimumWidth: 360
    minimumHeight: 240
    flags: Qt.Dialog
    title: {
        const name = item ? item.title : ""
        if (hasTable)
            return name || qsTr("Table")
        if (hasDiagram)
            return name ? qsTr("%1 — Mermaid diagram").arg(name) : qsTr("Mermaid diagram")
        return name || qsTr("Picture")
    }
    color: theme.background
    font.family: fonts.controls

    Material.theme: theme.light ? Material.Light : Material.Dark
    Material.accent: theme.accent
    Material.background: theme.background
    Material.foreground: theme.foreground

    onClosing: keepSize()
    Settings {
        id: kept
        location: StandardPaths.writableLocation(StandardPaths.GenericConfigLocation) + "/markdown-preview/window.conf"
        category: "viewer"
        property int width: 0
        property int height: 0
    }

    function press(event) {
        const ctrl = event.modifiers & Qt.ControlModifier, shift = event.modifiers & Qt.ShiftModifier
        event.accepted = true
        switch (event.key) {
        case Qt.Key_Escape: full ? showNormal() : close(); return
        case Qt.Key_Q: close(); return
        case Qt.Key_W: if (ctrl) close(); return
        case Qt.Key_F: if (!ctrl) toggleFull(); return
        case Qt.Key_F11: toggleFull(); return
        case Qt.Key_C: if (ctrl) copy(); return
        case Qt.Key_Plus:
        case Qt.Key_Equal: zoomBy(1); return
        case Qt.Key_Minus: zoomBy(-1); return
        case Qt.Key_0: resetZoom(); return
        }
        if (!hasTable) {
            if (event.key === Qt.Key_Space)
                resetZoom()
            return
        }
        switch (event.key) {
        case Qt.Key_A: if (ctrl) page.selectAll(); return
        case Qt.Key_Down:
        case Qt.Key_J: page.scrollLines(1); return
        case Qt.Key_Up:
        case Qt.Key_K: page.scrollLines(-1); return
        case Qt.Key_Space: page.scrollPages(shift ? -1 : 1); return
        case Qt.Key_PageDown: page.scrollPages(1); return
        case Qt.Key_PageUp: page.scrollPages(-1); return
        case Qt.Key_Home: page.scrollToTop(); return
        case Qt.Key_End: page.scrollToEnd(); return
        }
    }

    Item {
        id: strip
        width: parent.width
        height: 48
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        DragHandler { target: null; onActiveChanged: if (active) viewer.startSystemMove() }
        TapHandler { onDoubleTapped: viewer.toggleFull() }

        RowLayout {
            anchors { fill: parent; leftMargin: 16; rightMargin: 8 }
            spacing: 6

            Label {
                objectName: "viewerTitle"
                Layout.fillWidth: true
                text: viewer.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            Pill {
                objectName: "viewerZoom"
                x: 0
                y: 0
                color: theme.background

                PillButton { objectName: "viewerOut"; glyph: "minus"; name: qsTr("Zoom out"); onClicked: viewer.zoomBy(-1) }
                ZoomLevel {
                    objectName: "viewerLevel"
                    percent: viewer.hasTable ? Math.round(page.zoom * 100) : canvas.percent
                    onClicked: viewer.resetZoom()
                }
                PillButton { objectName: "viewerIn"; glyph: "plus"; name: qsTr("Zoom in"); onClicked: viewer.zoomBy(1) }
            }
            Pill {
                objectName: "viewerActions"
                x: 0
                y: 0
                color: theme.background

                CopyButton { id: copyButton; objectName: "viewerCopy"; block: 0; onClicked: viewer.copy() }
                PillButton {
                    objectName: "viewerFull"
                    glyph: viewer.full ? "shrink" : "expand"
                    name: viewer.full ? qsTr("Exit full screen") : qsTr("Full screen")
                    onClicked: viewer.toggleFull()
                }
            }
        }
    }

    Item {
        anchors { fill: parent; topMargin: strip.height }
        clip: true

        Rectangle {
            objectName: "viewerPaper"
            anchors.fill: parent
            visible: viewer.hasDiagram
            color: visible ? viewer.item.paper : "transparent"
        }
        PictureCanvas {
            id: canvas
            objectName: "canvas"
            anchors.fill: parent
            visible: !viewer.hasTable
            Keys.onShortcutOverride: event => event.accepted = true
            Keys.onPressed: event => viewer.press(event)
        }
        MarkdownPage {
            id: page
            objectName: "tablePage"
            anchors.fill: parent
            visible: viewer.hasTable
            theme: viewer.colors
            fonts: viewer.letters
            language: translator.language
            fillsWidth: true
            Keys.onShortcutOverride: event => event.accepted = true
            Keys.onPressed: event => viewer.press(event)
            onScrolled: pageLayer.wake()
            onMenuRequested: (x, y) => tableMenu.popup(page, x, y)
            onExpandRequested: item => viewer.present(item, partOf)
            onDocumentRequested: (path, fragment, newTab) => viewer.documentRequested(path, fragment, newTab)

            PageLayer { id: pageLayer; anchors.fill: parent; page: page }
        }
    }
    readonly property Theme colors: theme
    readonly property Fonts letters: fonts

    PageMenu {
        id: tableMenu
        MenuRow { text: qsTr("Copy"); key: "Ctrl C"; onTriggered: viewer.copy() }
        MenuRow { text: qsTr("Select all"); key: "Ctrl A"; onTriggered: page.selectAll() }
    }
}
