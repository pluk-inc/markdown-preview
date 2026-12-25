import QtQuick
import QtQuick.Templates as T

// The scroll bar of GNOME (libadwaita's _scrolling.scss and GTK's indicators):
// a thin line that shows with a scroll or the pointer, and gets a track and
// more width when the pointer comes near.
T.ScrollBar {
    id: bar

    property bool near: false
    readonly property bool wide: near || pressed
    property bool awake: false
    property real thickness: wide ? 8 : 3
    property real edge: wide ? 8 : 4
    function wake() { awake = true; rest.restart() }
    // Where the pointer is in the view that this scrolls.
    function pointerAt(x, viewWidth) {
        near = x >= viewWidth - (near ? 34 : 16)
        wake()
    }

    Behavior on thickness { NumberAnimation { duration: 200 } }
    Behavior on edge { NumberAnimation { duration: 200 } }
    Timer { id: rest; interval: 2000; onTriggered: bar.awake = false }

    orientation: Qt.Vertical
    policy: T.ScrollBar.AsNeeded
    visible: size < 1
    minimumSize: Math.min(1, 40 / Math.max(1, height - 18))
    implicitWidth: thickness + 2 * edge
    topPadding: 9
    bottomPadding: 9
    leftPadding: edge
    rightPadding: edge
    opacity: awake || wide ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 1000; easing.type: Easing.OutCubic } }

    background: Item {
        Rectangle {
            objectName: "scrollTrack"
            anchors { fill: parent; topMargin: 9; bottomMargin: 9; leftMargin: bar.edge; rightMargin: bar.edge }
            radius: width / 2
            color: Qt.alpha(theme.foreground, bar.wide ? 0.1 : 0)
            Behavior on color { ColorAnimation { duration: 200 } }
        }
    }
    contentItem: Rectangle {
        radius: width / 2
        color: Qt.alpha(theme.foreground, bar.pressed ? 0.6 : overThumb.hovered ? 0.4 : 0.2)
        Behavior on color { ColorAnimation { duration: 200 } }
        HoverHandler { id: overThumb }

        // Keeps the bar visible on a picture of its own color.
        Rectangle {
            anchors { fill: parent; margins: -1 }
            radius: width / 2
            color: "transparent"
            border.color: theme.light ? Qt.alpha(theme.background, bar.wide ? 0.6 : 0.35) : Qt.rgba(0, 0, 0.05, bar.wide ? 0.57 : 0.33)
        }
    }
}
