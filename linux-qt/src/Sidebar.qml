import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The outline of the page and the files of its folder, one at a time.
FocusScope {
    id: sidebar

    required property var page
    required property var files
    property bool open: false
    property string pane: "outline"
    readonly property SidebarList list: pane === "files" ? fileList : outline
    // While the keys are here, the arrows move in the list and not the page.
    readonly property bool keyed: visible && activeFocus
    signal fileChosen(string path)
    signal chosen()

    visible: open

    function show(name) {
        pane = name
        open = true
        forceActiveFocus()
    }
    // The key of a pane shows it, takes the keys to it, and closes it.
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
    function choose(row) {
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
                fileChosen(entry.path)
            chosen()
        }
    }
    // Right opens a folder, left closes it or goes to the one around it.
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

    Binding { target: sidebar.files; property: "active"; value: sidebar.visible && sidebar.pane === "files" }

    Rectangle {
        anchors.fill: parent
        color: theme.colors.dark_background || Qt.tint(theme.background, Qt.alpha(theme.foreground, 0.04))
        // A click between the rows is not one on the page.
        MouseArea { anchors.fill: parent }
    }

    component PaneButton: AbstractButton {
        id: button
        required property string name
        checked: sidebar.pane === name
        focusPolicy: Qt.NoFocus
        // The same width for both, whatever their words are.
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        implicitHeight: 28
        onClicked: sidebar.pane = name
        background: Rectangle {
            radius: Math.min(6, theme.radius)
            color: Qt.alpha(theme.foreground, button.checked ? 0.12 : button.hovered ? 0.06 : 0)
        }
        contentItem: Label {
            text: button.text
            elide: Text.ElideRight
            font.pixelSize: 13
            opacity: button.checked ? 1 : 0.65
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 4

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 8
            Layout.bottomMargin: 0
            spacing: 4
            PaneButton { objectName: "outlineButton"; name: "outline"; text: qsTr("Outline") }
            PaneButton { objectName: "filesButton"; name: "files"; text: qsTr("Files") }
        }

        // The folder that the files are in, and the way out of it.
        AbstractButton {
            id: folderButton
            objectName: "folderButton"
            visible: sidebar.pane === "files" && sidebar.files.root !== ""
            enabled: sidebar.files.root !== "/"
            focusPolicy: Qt.NoFocus
            Layout.fillWidth: true
            Layout.leftMargin: 8
            Layout.rightMargin: 8
            implicitHeight: 28
            onClicked: sidebar.files.up()
            Accessible.name: qsTr("Enclosing folder")
            ToolTip.text: qsTr("Enclosing folder")
            ToolTip.visible: hovered
            ToolTip.delay: 600
            background: Rectangle {
                radius: Math.min(6, theme.radius)
                color: Qt.alpha(theme.foreground, folderButton.hovered ? 0.06 : 0)
            }
            contentItem: Label {
                leftPadding: 6
                rightPadding: 6
                text: (folderButton.enabled ? "↑  " : "") + sidebar.files.rootName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: 13
                font.bold: true
                horizontalAlignment: Text.AlignLeft
                verticalAlignment: Text.AlignVCenter
            }
        }

        SidebarList {
            id: outline
            objectName: "outline"
            visible: sidebar.pane === "outline"
            Layout.fillWidth: true
            Layout.fillHeight: true
            keyed: sidebar.keyed
            emptyText: qsTr("No headings")
            model: sidebar.page.headings
            marked: sidebar.page.heading
            onChosen: row => sidebar.choose(row)
            delegate: SidebarRow {
                required property var modelData
                list: outline
                title: modelData.title || qsTr("Untitled")
                level: modelData.level
            }
        }

        SidebarList {
            id: fileList
            objectName: "files"
            visible: sidebar.pane === "files"
            Layout.fillWidth: true
            Layout.fillHeight: true
            keyed: sidebar.keyed
            emptyText: qsTr("No Markdown files")
            model: sidebar.files
            marked: sidebar.files.currentRow
            onChosen: row => sidebar.choose(row)
            delegate: SidebarRow {
                required property var model
                list: fileList
                title: model.name
                level: model.depth
                folder: model.folder
                open: model.open
            }
        }
    }

    Rectangle {
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: Qt.alpha(theme.foreground, 0.12)
    }
}
