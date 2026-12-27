import QtQuick
import QtQuick.Templates as T

T.ScrollBar {
    id: bar

    property bool near: false
    readonly property bool flat: orientation === Qt.Horizontal
    property int reach: 16
    readonly property bool wide: near || pressed
    property bool awake: false
    property real thickness: wide ? 8 : 3
    property real edge: wide ? 8 : 4
    function wake() { awake = true; rest.restart() }
    function pointerAt(x, viewWidth) {
        near = x >= viewWidth - (near ? Math.max(reach, Math.min(34, viewWidth / 3)) : reach)
        wake()
    }

    Behavior on thickness { NumberAnimation { duration: 200 } }
    Behavior on edge { NumberAnimation { duration: 200 } }
    Timer { id: rest; interval: 2000; onTriggered: bar.awake = false }

    orientation: Qt.Vertical
    policy: T.ScrollBar.AsNeeded
    visible: size < 1
    minimumSize: Math.min(1, 40 / Math.max(1, (flat ? width : height) - 18))
    implicitWidth: thickness + 2 * edge
    implicitHeight: thickness + 2 * edge
    topPadding: flat ? edge : 9
    bottomPadding: flat ? edge : 9
    leftPadding: flat ? 9 : edge
    rightPadding: flat ? 9 : edge
    opacity: awake || wide ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 1000; easing.type: Easing.OutCubic } }

    background: Item {
        Rectangle {
            objectName: "scrollTrack"
            anchors { fill: parent; topMargin: bar.topPadding; bottomMargin: bar.bottomPadding; leftMargin: bar.leftPadding; rightMargin: bar.rightPadding }
            radius: Math.min(width, height) / 2
            color: Qt.alpha(theme.foreground, bar.wide ? 0.1 : 0)
            Behavior on color { ColorAnimation { duration: 200 } }
        }
    }
    contentItem: Rectangle {
        radius: Math.min(width, height) / 2
        color: Qt.alpha(theme.foreground, bar.pressed ? 0.6 : overThumb.hovered ? 0.4 : 0.2)
        Behavior on color { ColorAnimation { duration: 200 } }
        HoverHandler { id: overThumb }

        Rectangle {
            anchors { fill: parent; margins: -1 }
            radius: Math.min(width, height) / 2
            color: "transparent"
            border.color: theme.light ? Qt.alpha(theme.background, bar.wide ? 0.6 : 0.35) : Qt.rgba(0, 0, 0.05, bar.wide ? 0.57 : 0.33)
        }
    }
}
