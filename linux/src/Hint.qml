import QtQuick
import QtQuick.Controls

Loader {
    id: hint

    property string text
    property string key

    anchors.fill: parent
    active: visible
    sourceComponent: ToolTip {
        visible: true
        text: hint.text
        delay: 600
        margins: 6
        horizontalPadding: 9
        verticalPadding: 5
        onAboutToShow: {
            const bottom = parent.mapToItem(null, 0, parent.height).y
            y = bottom + implicitHeight + 12 > parent.Window.height ? -implicitHeight - 6 : parent.height + 6
        }
        background: Rectangle {
            color: theme.background
            border.color: Qt.alpha(theme.foreground, 0.18)
            radius: Math.min(5, theme.radius)
        }
        contentItem: Row {
            spacing: 8
            LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft

            Label {
                id: words
                text: hint.text
                textFormat: Text.PlainText
                font.pixelSize: 12
                color: theme.foreground
            }
            Label {
                visible: hint.key !== ""
                anchors.baseline: words.baseline
                text: hint.key
                textFormat: Text.PlainText
                font.pixelSize: 11
                color: theme.foreground
                opacity: 0.5
            }
        }
    }
}
