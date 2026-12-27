import QtQuick
import QtQuick.Controls

Item {
    id: toolbar

    required property var page
    required property bool sidebarShown
    property alias find: find
    signal sidebarRequested()
    signal menuRequested(Item button)
    function openMenu() { menuRequested(more) }

    implicitHeight: 46 + (bar.visible ? bar.implicitHeight : 0)

    Item {
        id: strip
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: 46

        PageButton {
            id: start
            objectName: "sidebarButton"
            visible: !toolbar.sidebarShown
            anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
            glyph: "sidebar"
            flipped: LayoutMirroring.enabled
            name: qsTr("Sidebar")
            key: "F9"
            onClicked: toolbar.sidebarRequested()
        }

        Label {
            objectName: "fileName"
            visible: width >= 40
            anchors {
                left: start.visible ? start.right : parent.left; leftMargin: start.visible ? 8 : 18
                right: end.left; rightMargin: 12
                verticalCenter: parent.verticalCenter
            }
            text: backend.name
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 14
            font.weight: Font.DemiBold

            HoverHandler { id: overName }
            ToolTip.text: backend.path
            ToolTip.visible: overName.hovered
            ToolTip.delay: 600
        }

        Row {
            id: end
            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
            spacing: 6

            FindField {
                id: find
                objectName: "find"
                page: toolbar.page
                roomy: toolbar.width >= 600
                width: roomy ? Math.min(320, Math.round(toolbar.width * 0.34)) : active ? toolbar.width - more.width - (start.visible ? start.width + 8 : 0) - 22 : 32
            }
            PageButton {
                id: more
                objectName: "menuButton"
                glyph: "menu"
                name: qsTr("Menu")
                onClicked: toolbar.menuRequested(more)
            }
        }
    }

    FindBar {
        id: bar
        objectName: "findBar"
        field: find
        page: toolbar.page
        anchors { top: strip.bottom; left: parent.left; right: parent.right }
        height: implicitHeight
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Qt.alpha(theme.foreground, 0.12)
        opacity: bar.visible || toolbar.page.contentY > toolbar.page.contentTop + 1 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
}
