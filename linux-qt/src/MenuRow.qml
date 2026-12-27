import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

MenuItem {
    id: row

    property string key

    implicitWidth: line.implicitWidth + leftPadding + rightPadding
    implicitHeight: 30
    topPadding: 0
    bottomPadding: 0
    leftPadding: 10
    rightPadding: 10
    background: Rectangle {
        radius: Math.min(6, theme.radius)
        color: Qt.alpha(theme.foreground, row.down ? 0.14 : row.highlighted && row.enabled ? 0.08 : 0)
    }
    contentItem: RowLayout {
        id: line
        spacing: 28
        opacity: row.enabled ? 1 : 0.8
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        Label {
            Layout.fillWidth: true
            text: row.text
            font.pixelSize: 13
            horizontalAlignment: Text.AlignLeft
        }
        Label {
            text: row.key
            font.pixelSize: 12
            opacity: 0.5
        }
    }
}
