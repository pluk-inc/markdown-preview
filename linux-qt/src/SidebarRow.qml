import QtQuick
import QtQuick.Controls

// A row of the sidebar: an arrow for a folder, and a title.
Item {
    id: row

    required property int index
    required property SidebarList list
    property string title
    property int level: 0
    property bool folder: false
    property bool open: false
    readonly property bool marked: index === list.marked

    width: ListView.view ? ListView.view.width : 0
    height: 30

    Rectangle {
        anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 1; bottomMargin: 1 }
        radius: Math.min(6, theme.radius)
        color: row.marked ? Qt.alpha(theme.foreground, 0.12) : Qt.alpha(theme.foreground, area.pressed ? 0.1 : area.containsMouse ? 0.06 : 0)
        border.color: theme.accent
        border.width: row.list.keyed && row.index === row.list.currentIndex ? 1 : 0

        Label {
            id: arrow
            anchors { left: parent.left; leftMargin: 6 + row.level * 14; verticalCenter: parent.verticalCenter }
            width: row.folder ? 14 : 0
            visible: row.folder
            text: "›"
            font.pixelSize: 16
            opacity: 0.6
            horizontalAlignment: Text.AlignHCenter
            rotation: row.open ? 90 : arrow.LayoutMirroring.enabled ? 180 : 0
        }
        Label {
            id: label
            anchors {
                left: arrow.right; right: parent.right; verticalCenter: parent.verticalCenter
                leftMargin: 4; rightMargin: 8
            }
            text: row.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            // Said outright, or a Latin name keeps to the left in Arabic.
            horizontalAlignment: Text.AlignLeft
            font.pixelSize: 13
            opacity: row.marked ? 1 : 0.8
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        onClicked: row.list.chosen(row.index)
        ToolTip.text: row.title
        ToolTip.visible: containsMouse && label.truncated
        ToolTip.delay: 600
    }
}
