import QtQuick
import QtQuick.Controls

Item {
    id: toolbar

    required property var page
    required property var backend
    required property bool sidebarShown
    readonly property FindField find: bar.field
    property bool menuShown: false
    signal sidebarRequested()
    signal editRequested()
    signal restartRequested()
    signal linkRequested()
    function linkButton() { return format.item.linkButton() }
    signal menuRequested(Item button)
    function openMenu() { menuRequested(more) }

    implicitHeight: 34 + (format.visible ? format.implicitHeight : 0) + (bar.visible ? bar.implicitHeight : 0) + (between.visible ? 7 : 0)

    Item {
        id: strip
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 34

        PageButton {
            id: start
            objectName: "sidebarButton"
            visible: !toolbar.sidebarShown
            anchors { left: parent.left; leftMargin: 6; verticalCenter: parent.verticalCenter }
            glyph: "sidebar"
            flipped: LayoutMirroring.enabled
            name: qsTr("Sidebar")
            key: "F9"
            onClicked: toolbar.sidebarRequested()
        }

        PageButton {
            id: more
            objectName: "menuButton"
            checked: toolbar.menuShown
            anchors { left: start.visible ? start.right : parent.left; leftMargin: start.visible ? 2 : 6; verticalCenter: parent.verticalCenter }
            glyph: "menu"
            name: qsTr("Menu")
            onClicked: toolbar.menuRequested(more)
        }

        Label {
            objectName: "fileName"
            visible: textRoom >= 40
            anchors {
                left: more.right; leftMargin: 8
                verticalCenter: parent.verticalCenter
            }
            readonly property real room: strip.width - (start.visible ? start.width + 2 : 0) - more.width - end.width - 32
            readonly property real textRoom: room - (state.text !== "" ? state.implicitWidth + 8 : 0)
            id: title
            width: Math.max(0, Math.min(Math.ceil(implicitWidth), textRoom))
            text: toolbar.backend.name
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 14
            font.weight: Font.DemiBold

            HoverHandler { id: overName }
            Hint { text: toolbar.backend.path; visible: overName.hovered }
        }

        Label {
            id: state
            objectName: "savedState"
            anchors { left: title.right; leftMargin: 8; baseline: title.baseline }
            visible: title.visible && text !== ""
            text: toolbar.backend.changedOnDisk ? qsTr("Changed on disk") : toolbar.backend.unsaved ? qsTr("Edited") : ""
            font.pixelSize: 12
            opacity: 0.55
        }

        Row {
            id: end
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 4

            WordButton {
                objectName: "updateButton"
                visible: updater.state === "ready"
                checked: true
                text: qsTr("Update")
                name: qsTr("Restart to update")
                onClicked: toolbar.restartRequested()
            }
            WordButton {
                objectName: "editButton"
                checked: toolbar.page.editing
                text: toolbar.page.editing ? qsTr("Done") : qsTr("Edit")
                name: toolbar.page.editing ? qsTr("Stop editing") : qsTr("Edit")
                key: "Ctrl E"
                onClicked: toolbar.editRequested()
            }
        }
    }

    Loader {
        id: format
        objectName: "formatBar"
        active: visible || item
        visible: toolbar.page.editing
        anchors { top: strip.bottom; left: parent.left; right: parent.right }
        height: implicitHeight
        sourceComponent: FormatBar {
            page: toolbar.page
            onLinkRequested: toolbar.linkRequested()
        }
    }

    Rectangle {
        id: between
        objectName: "rowLine"
        visible: format.visible && bar.visible
        anchors { left: parent.left; right: parent.right; top: format.bottom }
        height: 1
        color: Qt.alpha(theme.foreground, 0.08)
    }

    FindBar {
        id: bar
        objectName: "findBar"
        page: toolbar.page
        anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
        height: implicitHeight
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Qt.alpha(theme.foreground, 0.08)
        opacity: format.visible || bar.visible || toolbar.page.contentY > toolbar.page.contentTop + 1 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
}
