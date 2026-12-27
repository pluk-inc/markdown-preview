import QtQuick
import QtQuick.Controls
import MarkdownPreview

// The rows of a pane of the sidebar. `marked` is the row of what the page
// shows; the keys move `currentIndex`, which shows only while they are here.
ListView {
    id: list

    property int marked: -1
    property bool keyed: false
    property string emptyText
    signal chosen(int row)

    clip: true
    topMargin: 0
    bottomMargin: 6
    boundsBehavior: Flickable.StopAtBounds
    // Only a finger on the screen drags the list, and not the mouse.
    acceptedButtons: Qt.NoButton
    keyNavigationEnabled: false
    highlightFollowsCurrentItem: false
    reuseItems: true
    currentIndex: -1

    function move(step) {
        motion.stop()
        if (count === 0)
            return
        const from = currentIndex >= 0 ? currentIndex : Math.max(0, marked) - (marked < 0 ? step : 0)
        currentIndex = Math.max(0, Math.min(count - 1, from + step))
        positionViewAtIndex(currentIndex, ListView.Contain)
    }
    onMarkedChanged: {
        currentIndex = marked
        if (marked >= 0)
            positionViewAtIndex(marked, ListView.Contain)
    }
    onVisibleChanged: if (visible && marked >= 0) {
        currentIndex = marked
        positionViewAtIndex(marked, ListView.Center)
    }

    ScrollBar.vertical: SlimScrollBar { id: bar }
    onContentYChanged: bar.wake()
    HoverHandler {
        property point last
        onPointChanged: if (point.position !== last) { last = point.position; bar.pointerAt(last.x, list.width) }
        onHoveredChanged: if (!hovered) bar.near = false
    }

    // What is below belongs to the view and not to its rows, which move.
    SmoothScroll {
        id: motion
        parent: list
        anchors.fill: parent
        view: list
        FrameAnimation {
            running: motion.moving
            onTriggered: motion.advance(frameTime)
        }
    }

    Label {
        parent: list
        anchors.centerIn: parent
        width: parent.width - 32
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        visible: list.count === 0
        text: list.emptyText
        opacity: 0.55
    }
}
