import QtQuick

Item {
    id: root

    required property var page
    readonly property alias pointer: codeTools.pointer
    function close() { codeTools.close() }
    function wake() { bar.wake() }

    FrameAnimation {
        running: root.page.moving
        onTriggered: root.page.advance(frameTime)
    }

    HoverHandler {
        property point last
        onPointChanged: {
            if (point.position === last)
                return
            last = point.position
            bar.pointerAt(last.x, root.page.width)
            codeTools.pointer = last
        }
        onHoveredChanged: {
            if (!hovered)
                bar.near = false
            codeTools.over = hovered
        }
    }
    CodeTools {
        id: codeTools
        objectName: "codeTools"
        anchors.fill: parent
        page: root.page
    }

    SlimScrollBar {
        id: bar
        objectName: "scrollBar"
        z: 1
        anchors { top: parent.top; right: parent.right; bottom: parent.bottom }
        size: root.page.contentHeight > 0 ? Math.min(1, root.page.height / root.page.contentHeight) : 1
        onPositionChanged: if (pressed) root.page.jumpTo(root.page.contentTop + position * root.page.contentHeight)

        Binding {
            target: bar
            property: "position"
            value: root.page.contentHeight > 0 ? (root.page.contentY - root.page.contentTop) / root.page.contentHeight : 0
            when: !bar.pressed
            restoreMode: Binding.RestoreNone
        }
    }
}
