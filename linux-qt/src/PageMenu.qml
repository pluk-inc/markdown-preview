import QtQuick
import QtQuick.Controls

Menu {
    id: menu

    readonly property int rowRadius: Math.min(6, theme.radius)

    padding: 5
    verticalPadding: padding
    implicitWidth: {
        let widest = 180
        for (let i = 0; i < count; ++i)
            widest = Math.max(widest, itemAt(i).implicitWidth)
        return widest + leftPadding + rightPadding
    }
    background: Rectangle {
        color: theme.light ? theme.background : Qt.tint(theme.background, Qt.alpha(theme.foreground, 0.04))
        border.color: Qt.alpha(theme.foreground, 0.18)
        radius: menu.rowRadius > 0 ? menu.rowRadius + menu.padding : 0
    }
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 90 } }
    exit: Transition { NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 70 } }
}
