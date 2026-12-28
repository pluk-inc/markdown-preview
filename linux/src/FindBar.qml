import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Item {
    id: bar

    required property var page
    readonly property alias field: field

    visible: field.active
    implicitHeight: 30

    RowLayout {
        anchors { fill: parent; leftMargin: 6; rightMargin: 6; bottomMargin: 6 }
        spacing: 0

        FindField {
            id: field
            objectName: "find"
            Layout.fillWidth: true
            Layout.maximumWidth: 360
            page: bar.page
        }
        Rectangle {
            Layout.leftMargin: 6
            Layout.rightMargin: 5
            implicitWidth: 1
            implicitHeight: 14
            color: Qt.alpha(theme.foreground, 0.1)
        }
        PageButton { objectName: "findPrevious"; small: true; glyph: "right"; flipped: !LayoutMirroring.enabled; name: qsTr("Previous match"); key: "Shift F3"; enabled: bar.page.findTotal > 0; onClicked: field.go(true) }
        PageButton { objectName: "findNext"; small: true; glyph: "right"; flipped: LayoutMirroring.enabled; name: qsTr("Next match"); key: "F3"; enabled: bar.page.findTotal > 0; onClicked: field.go(false) }
        Label {
            objectName: "findCount"
            Layout.leftMargin: 6
            Layout.minimumWidth: 52
            horizontalAlignment: Text.AlignLeft
            opacity: 0.8
            font.pixelSize: 12
            text: !field.searching ? ""
                  : bar.page.findTotal > 0
                  ? bar.page.findIndex.toLocaleString(Qt.locale(), 'f', 0) + "/" + bar.page.findTotal.toLocaleString(Qt.locale(), 'f', 0)
                  : qsTr("Not found")
        }
        Item { Layout.fillWidth: true; Layout.maximumWidth: bar.width > 520 ? 100000 : 0 }
        PageButton { objectName: "findDone"; small: true; glyph: "close"; name: qsTr("Close"); key: "Esc"; onClicked: field.close() }
    }
}
