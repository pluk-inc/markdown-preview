import QtQuick
import QtQuick.Controls

MenuSeparator {
    padding: 0
    topPadding: 5
    bottomPadding: 5
    contentItem: Rectangle {
        implicitHeight: 1
        color: Qt.alpha(theme.foreground, 0.12)
    }
}
