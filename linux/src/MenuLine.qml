import QtQuick
import QtQuick.Controls

MenuSeparator {
    padding: 0
    topPadding: 4
    bottomPadding: 4
    contentItem: Rectangle {
        implicitHeight: 1
        color: Qt.alpha(theme.foreground, 0.12)
    }
}
