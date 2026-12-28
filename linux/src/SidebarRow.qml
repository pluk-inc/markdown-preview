import QtQuick
import QtQuick.Controls

Item {
    id: row

    required property int index
    required property SmoothList list
    property string title
    property int level: 0
    property string kind
    property bool open: false
    readonly property bool marked: index === list.marked
    readonly property real step: 14

    width: ListView.view ? ListView.view.width : 0
    height: 28

    Repeater {
        model: row.level
        Rectangle {
            required property int index
            anchors { left: row.left; leftMargin: 6 + (row.kind === "" ? 10 : 13) + index * row.step }
            width: 1
            height: row.height
            color: Qt.alpha(theme.foreground, 0.1)
        }
    }

    Rectangle {
        id: shape
        anchors { fill: parent; leftMargin: 6 + (row.kind === "" ? row.level * row.step : 0); rightMargin: 6; topMargin: 1; bottomMargin: 1 }
        radius: Math.min(6, theme.radius)
        color: row.marked ? Qt.alpha(theme.accent, area.containsMouse ? 0.2 : 0.15) : Qt.alpha(theme.foreground, area.pressed ? 0.1 : area.containsMouse ? 0.06 : 0)
        border.color: Qt.alpha(theme.accent, 0.8)
        border.width: row.list.keyed && row.index === row.list.currentIndex ? 1 : 0
    }

    Loader {
        id: icons
        active: row.kind !== ""
        anchors { left: parent.left; leftMargin: 11 + row.level * row.step; verticalCenter: parent.verticalCenter }
        sourceComponent: Row {
            spacing: 3
            LineIcon {
                name: "right"
                opacity: row.kind === "folder" ? 0.55 : 0
                flipped: row.LayoutMirroring.enabled
                rotation: row.open ? (flipped ? -90 : 90) : 0
                Behavior on rotation { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }
            LineIcon {
                name: row.kind || "file"
                color: row.marked || row.kind === "folder" ? theme.accent : theme.foreground
                opacity: row.marked ? 1 : row.kind === "folder" ? 0.85 : 0.5
            }
        }
    }
    Label {
        id: label
        anchors {
            left: row.kind === "" ? shape.left : icons.right; right: shape.right; verticalCenter: parent.verticalCenter
            leftMargin: row.kind === "" ? 10 : 7; rightMargin: 8
        }
        text: row.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignLeft
        font.pixelSize: 13
        font.weight: row.marked || (row.kind === "" && row.level === 0) ? Font.Medium : Font.Normal
        opacity: row.marked || (row.kind === "" && row.level === 0) ? 1 : 0.75
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        function behind(mouse) { return mouse.button === Qt.MiddleButton || (mouse.modifiers & Qt.ControlModifier) !== 0 }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                row.list.menuRequested(row.index)
            else
                row.list.chosen(row.index, behind(mouse))
        }
        onDoubleClicked: mouse => {
            if (mouse.button === Qt.LeftButton && !behind(mouse))
                row.list.chosenTwice(row.index)
            else
                clicked(mouse)
        }
        Loader {
            anchors.fill: parent
            active: area.containsMouse && label.truncated
            sourceComponent: Hint { text: row.title; visible: true }
        }
    }
}
