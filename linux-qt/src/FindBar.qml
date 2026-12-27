import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: bar

    required property var page
    required property FindField field

    visible: field.searching
    implicitHeight: 32

    component Choice: AbstractButton {
        id: choice
        implicitHeight: 22
        implicitWidth: caption.implicitWidth + 14
        focusPolicy: Qt.NoFocus
        background: Rectangle {
            radius: Math.min(5, theme.radius)
            color: Qt.alpha(theme.foreground, choice.pressed ? 0.18 : choice.checked ? 0.11 : choice.hovered ? 0.06 : 0)
        }
        contentItem: Label {
            id: caption
            text: choice.text
            font.pixelSize: 11
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    RowLayout {
        anchors { fill: parent; leftMargin: 14; rightMargin: 8; bottomMargin: 6 }
        spacing: 4

        Label {
            visible: bar.width >= 520
            Layout.rightMargin: 4
            text: qsTr("Match:")
            font.pixelSize: 11
            opacity: 0.6
        }
        Choice { objectName: "findContains"; text: qsTr("Contains"); checked: !bar.field.wordStart; onClicked: bar.field.wordStart = false }
        Choice { objectName: "findBegins"; text: qsTr("Begins With"); checked: bar.field.wordStart; onClicked: bar.field.wordStart = true }
        Label {
            objectName: "findCount"
            Layout.fillWidth: true
            Layout.rightMargin: 6
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            opacity: 0.6
            font.pixelSize: 11
            text: bar.page.findTotal > 0
                  ? qsTr("%1 of %2").arg(bar.page.findIndex.toLocaleString(Qt.locale(), 'f', 0)).arg(bar.page.findTotal.toLocaleString(Qt.locale(), 'f', 0))
                  : qsTr("Not found")
        }
        PageButton { objectName: "findPrevious"; small: true; implicitWidth: 22; glyph: "right"; flipped: !LayoutMirroring.enabled; name: qsTr("Previous match"); key: "Shift N"; enabled: bar.page.findTotal > 0; onClicked: bar.field.go(true) }
        PageButton { objectName: "findNext"; small: true; implicitWidth: 22; glyph: "right"; flipped: LayoutMirroring.enabled; name: qsTr("Next match"); key: "N"; enabled: bar.page.findTotal > 0; onClicked: bar.field.go(false) }
        Choice {
            id: done
            objectName: "findDone"
            visible: bar.width >= 400
            Layout.leftMargin: 4
            text: qsTr("Done")
            checked: true
            onClicked: bar.field.close()
        }
    }
}
