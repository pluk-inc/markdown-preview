import QtQuick
import QtQuick.Controls

Menu {
    id: menu

    readonly property bool shown: opened || enter && enter.running
    property int mostWidth: 10000
    property bool offered: true
    readonly property int rowRadius: Math.min(5, theme.radius)

    function drop(button) {
        if (opened) {
            close()
            return
        }
        closePolicy = Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        popup(button, Qt.application.layoutDirection === Qt.RightToLeft ? button.width - width : 0, button.height + 3)
    }

    delegate: MenuRow { visible: subMenu?.offered ?? true }
    padding: 4
    verticalPadding: padding
    implicitWidth: {
        let widest = 160
        for (let i = 0; i < count; ++i)
            widest = Math.max(widest, itemAt(i).implicitWidth)
        return Math.min(widest, mostWidth) + leftPadding + rightPadding
    }
    background: Rectangle {
        color: theme.light ? theme.background : Qt.tint(theme.background, Qt.alpha(theme.foreground, 0.04))
        border.color: Qt.alpha(theme.foreground, 0.18)
        radius: menu.rowRadius > 0 ? menu.rowRadius + menu.padding : 0
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 90 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 70 } }
}
