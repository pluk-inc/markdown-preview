import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

FocusScope {
    id: sidebar

    required property var page
    required property var files
    property bool open: false
    property string pane: "outline"
    readonly property SmoothList list: pane === "files" ? fileList : outline
    readonly property bool keyed: visible && activeFocus
    signal fileChosen(string path, bool newTab)
    signal fileKept(string path)
    signal fileAdded(string path)
    signal chosen()

    visible: open

    function show(name) {
        pane = name
        open = true
        forceActiveFocus()
    }
    function toggle(name) {
        if (open && pane === name && activeFocus)
            close()
        else
            show(name)
    }
    function close() {
        open = false
        page.forceActiveFocus()
    }
    function openFolderMenu() {
        show("files")
        folderMenu.drop(place)
    }
    function choose(row, newTab = false) {
        if (row < 0 || row >= list.count)
            return
        list.currentIndex = row
        if (pane === "outline") {
            page.goToHeadingAt(row)
            chosen()
            return
        }
        const entry = files.at(row)
        if (entry.folder) {
            files.toggle(row)
        } else {
            if (entry.path !== files.current)
                fileChosen(entry.path, newTab)
            chosen()
        }
    }
    function sideways(opens) {
        if (pane !== "files")
            return
        const row = fileList.currentIndex, entry = files.at(row)
        if (entry.folder && entry.open !== opens)
            files.toggle(row)
        else if (!opens && files.parentRow(row) >= 0)
            fileList.currentIndex = files.parentRow(row)
        else if (opens && entry.folder)
            fileList.move(1)
    }

    PageMenu {
        id: fileMenu
        objectName: "fileMenu"
        property string path
        MenuRow { text: qsTr("Open in new tab"); onTriggered: { sidebar.fileAdded(fileMenu.path); sidebar.chosen() } }
    }
    FolderMenu {
        id: folderMenu
        objectName: "folderMenu"
        files: sidebar.files
    }
    PageMenu {
        id: rowMenu
        objectName: "rowMenu"
        property string folder
        property bool favorite: false
        onAboutToShow: favorite = sidebar.files.isFavorite(folder)
        MenuRow {
            text: rowMenu.favorite ? qsTr("Remove from Favorites") : qsTr("Add to Favorites")
            onTriggered: sidebar.files.setFavorite(rowMenu.folder, !rowMenu.favorite)
        }
    }

    Binding { target: sidebar.files; property: "active"; value: sidebar.visible && sidebar.pane === "files" }

    Rectangle {
        anchors.fill: parent
        color: theme.sideBackground
        MouseArea { anchors.fill: parent }
    }

    component PaneButton: PageButton {
        required property string pane
        checked: sidebar.pane === pane
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        onClicked: sidebar.pane = pane
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 34
            Layout.leftMargin: 8
            Layout.rightMargin: 6
            spacing: 8

            AbstractButton {
                id: place
                objectName: "folderButton"
                Layout.fillWidth: true
                Layout.maximumWidth: implicitWidth
                Layout.preferredHeight: 24
                enabled: sidebar.pane === "files"
                focusPolicy: Qt.NoFocus
                leftPadding: 8
                rightPadding: 6
                Accessible.name: qsTr("Switch folder")
                onClicked: folderMenu.drop(place)
                Hint {
                    text: qsTr("Switch folder")
                    key: "Ctrl Shift O"
                    visible: place.hovered && !place.pressed && !folderMenu.shown
                }
                background: Rectangle {
                    radius: Math.min(5, theme.radius)
                    color: Qt.alpha(theme.foreground, place.pressed ? 0.18 : folderMenu.shown || place.hovered ? 0.08 : 0)
                    Behavior on color { ColorAnimation { duration: 120 } }
                }
                contentItem: RowLayout {
                    spacing: 5
                    Label {
                        objectName: "sidebarTitle"
                        Layout.bottomMargin: 1
                        Layout.fillWidth: true
                        text: sidebar.pane === "outline" ? qsTr("Outline") : sidebar.files.rootName || qsTr("Files")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        horizontalAlignment: Text.AlignLeft
                    }
                    LineIcon {
                        objectName: "favoriteStar"
                        visible: place.enabled && sidebar.files.favorite
                        name: "star"
                        color: theme.accent
                    }
                    LineIcon {
                        visible: place.enabled
                        name: "down"
                        opacity: place.hovered || folderMenu.shown ? 0.9 : 0.4
                    }
                }
            }
            Item { Layout.fillWidth: true }
            PageButton {
                objectName: "sidebarHide"
                full: true
                glyph: "sidebar"
                flipped: LayoutMirroring.enabled
                name: qsTr("Sidebar")
                key: "F9"
                onClicked: sidebar.close()
            }
        }

        SmoothList {
            id: outline
            objectName: "outline"
            visible: sidebar.pane === "outline"
            Layout.fillWidth: true
            Layout.fillHeight: true
            keyed: sidebar.keyed
            emptyText: qsTr("No headings")
            readonly property var rows: visible ? sidebar.page.headings : []
            onRowsChanged: {
                const place = contentY - originY, first = count === 0
                model = rows
                forceLayout()
                contentY = originY + Math.max(-topMargin, Math.min(place, contentHeight + bottomMargin - height))
                if (first)
                    showMarked()
            }
            marked: sidebar.page.heading
            onMarkedChanged: follow()
            onChosen: row => sidebar.choose(row)
            delegate: SidebarRow {
                required property var modelData
                list: outline
                title: modelData.title || qsTr("Untitled")
                level: modelData.level
            }
        }

        SmoothList {
            id: fileList
            objectName: "files"
            visible: sidebar.pane === "files"
            Layout.fillWidth: true
            Layout.fillHeight: true
            keyed: sidebar.keyed
            emptyText: qsTr("No Markdown files")
            model: sidebar.files
            marked: sidebar.files.currentRow
            Connections { target: sidebar.files; function onRevealed() { fileList.follow() } }
            onChosen: (row, newTab) => sidebar.choose(row, newTab)
            onChosenTwice: row => {
                const entry = sidebar.files.at(row)
                if (entry.folder)
                    sidebar.files.toggle(row)
                else
                    sidebar.fileKept(entry.path)
            }
            onMenuRequested: row => {
                const entry = sidebar.files.at(row)
                if (entry.folder) {
                    rowMenu.folder = entry.path
                    rowMenu.popup()
                    return
                }
                fileMenu.path = entry.path
                fileMenu.popup()
            }
            delegate: SidebarRow {
                required property var model
                list: fileList
                title: model.name
                level: model.depth
                kind: model.folder ? "folder" : "file"
                open: model.open
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            color: Qt.alpha(theme.foreground, 0.06)
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 33
            Layout.leftMargin: 6
            Layout.rightMargin: 6
            spacing: 6
            PaneButton { objectName: "outlineButton"; pane: "outline"; glyph: "outline"; flipped: LayoutMirroring.enabled; name: qsTr("Outline"); key: "Ctrl Shift B" }
            PaneButton { objectName: "filesButton"; pane: "files"; glyph: "folder"; name: qsTr("Files"); key: "Ctrl Shift E" }
        }
    }

    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: Qt.alpha(theme.foreground, 0.06)
    }
}
