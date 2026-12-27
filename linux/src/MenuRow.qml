import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

MenuItem {
    id: row

    property string key
    property bool marked: false
    property bool strong: false
    property int textSize: 13

    implicitWidth: line.implicitWidth + leftPadding + rightPadding
    implicitHeight: Math.max(24, textSize + 10)
    hoverEnabled: true
    onHoveredChanged: if (!hovered && highlighted && menu) menu.currentIndex = -1
    height: visible ? implicitHeight : 0
    topPadding: 0
    bottomPadding: 0
    leftPadding: 8
    rightPadding: 8
    background: Rectangle {
        radius: Math.min(5, theme.radius)
        color: Qt.alpha(theme.foreground, row.down ? 0.14 : row.highlighted && row.enabled ? 0.1 : 0)
    }
    contentItem: RowLayout {
        id: line
        spacing: 24
        opacity: row.enabled ? 1 : 0.8
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        Label {
            Layout.fillWidth: true
            text: row.text
            font.pixelSize: row.textSize
            font.weight: row.strong ? Font.DemiBold : Font.Normal
            horizontalAlignment: Text.AlignLeft
        }
        LineIcon {
            visible: row.marked
            name: "check"
            color: theme.accent
        }
        Label {
            visible: text !== ""
            text: row.key
            font.pixelSize: 11
            opacity: row.highlighted && row.enabled ? 0.8 : 0.5
        }
    }
}
