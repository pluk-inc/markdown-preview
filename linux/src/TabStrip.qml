import QtQuick
import QtQuick.Controls

Rectangle {
    id: strip

    implicitHeight: 30
    color: theme.sideBackground

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const turned = event.angleDelta.y / 2 * (list.effectiveLayoutDirection === Qt.RightToLeft ? -1 : 1)
            list.contentX = Math.max(list.originX, Math.min(list.originX + list.contentWidth - list.width, list.contentX - turned))
        }
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Qt.alpha(theme.foreground, 0.08)
    }

    ListView {
        id: list
        objectName: "tabList"
        anchors.fill: parent
        orientation: ListView.Horizontal
        boundsBehavior: Flickable.StopAtBounds
        acceptedButtons: Qt.NoButton
        keyNavigationEnabled: false
        highlightMoveDuration: 0
        model: tabs
        currentIndex: tabs.currentIndex
        onWidthChanged: positionViewAtIndex(currentIndex, ListView.Contain)

        delegate: Item {
            id: cell

            required property int index
            required property string name
            required property string folder
            required property string path
            required property bool unsaved
            readonly property bool current: index === tabs.currentIndex
            readonly property string title: name || qsTr("New tab")

            readonly property real folderRoom: folder === "" ? 0 : Math.min(place.implicitWidth, 90) + words.spacing

            width: Math.ceil(Math.max(96, Math.min(240, title.implicitWidth + folderRoom + 48)))
            height: list.height

            HoverHandler { id: over }
            Hint { text: cell.path; visible: cell.path !== "" && over.hovered && !area.pressed && !shut.hovered }

            Rectangle {
                anchors { fill: parent; bottomMargin: cell.current ? 0 : 1 }
                color: cell.current ? theme.background : Qt.alpha(theme.foreground, over.hovered ? 0.05 : 0)
            }
            Rectangle {
                anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
                width: 1
                color: Qt.alpha(theme.foreground, 0.08)
            }

            MouseArea {
                id: area
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                preventStealing: true
                Accessible.role: Accessible.PageTab
                Accessible.name: cell.title
                onPressed: mouse => { if (mouse.button === Qt.LeftButton) tabs.activate(cell.index) }
                onClicked: mouse => { if (mouse.button === Qt.MiddleButton) tabs.close(cell.index) }
                onPositionChanged: mouse => {
                    if (!(mouse.buttons & Qt.LeftButton))
                        return
                    const x = mapToItem(list.contentItem, mouse.x, 0).x
                    const to = list.indexAt(x, 1)
                    const other = to < 0 || to === cell.index ? null : list.itemAtIndex(to)
                    if (other && (x > other.x + other.width / 2) === (other.x > cell.x))
                        tabs.move(cell.index, to)
                }
            }

            Rectangle {
                objectName: "tabUnsaved"
                anchors { left: parent.left; leftMargin: 9; verticalCenter: parent.verticalCenter }
                visible: cell.unsaved
                width: 6
                height: 6
                radius: 3
                color: theme.accent
            }
            Row {
                id: words
                anchors { left: parent.left; leftMargin: 22; verticalCenter: parent.verticalCenter }
                spacing: 6
                opacity: cell.current ? 1 : over.hovered ? 0.85 : 0.6

                Label {
                    id: title
                    width: Math.min(implicitWidth, cell.width - cell.folderRoom - 48)
                    text: cell.title
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    horizontalAlignment: Text.AlignLeft
                    font.pixelSize: 13
                }
                Label {
                    id: place
                    objectName: "tabFolder"
                    visible: cell.folder !== ""
                    anchors.baseline: title.baseline
                    width: Math.min(implicitWidth, 90)
                    text: cell.folder
                    textFormat: Text.PlainText
                    elide: Text.ElideLeft
                    horizontalAlignment: Text.AlignLeft
                    font.pixelSize: 11
                    opacity: 0.7
                }
            }
            PageButton {
                id: shut
                objectName: "tabClose"
                anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                small: true
                visible: over.hovered
                glyph: "close"
                name: qsTr("Close tab")
                key: "Ctrl W"
                onClicked: tabs.close(cell.index)
            }
        }
    }
}
