import QtQuick
import QtQuick.Controls

Item {
    id: tools

    required property var page
    readonly property bool shows: page.figure.id !== undefined
    readonly property var figure: shows ? page.figure : ({ x: 0, y: 0, width: 0, height: 0, percent: 100 })
    readonly property rect frame: Qt.rect(figure.x, figure.y - page.contentY, figure.width, figure.height)

    function close() { copy.copied = undefined }

    Pill {
        id: zoom
        objectName: "diagramZoom"
        color: theme.background
        visible: tools.shows && (!narrow || frame.height >= 84)
        frame: tools.frame
        readonly property bool narrow: frame.width < width + actions.width + 19
        beside: narrow ? 0 : actions.width + 6
        below: narrow ? actions.height + 6 : 0

        PillButton {
            objectName: "diagramOut"
            glyph: "minus"
            name: qsTr("Zoom out")
            onClicked: tools.page.zoomFigure(tools.figure.id, 0.8)
        }
        ZoomLevel {
            objectName: "diagramLevel"
            width: 44
            percent: tools.figure.percent
            onClicked: tools.page.resetFigure(tools.figure.id)
        }
        PillButton {
            objectName: "diagramIn"
            glyph: "plus"
            name: qsTr("Zoom in")
            onClicked: tools.page.zoomFigure(tools.figure.id, 1.25)
        }
    }
    Pill {
        id: actions
        objectName: "diagramActions"
        color: theme.background
        visible: tools.shows
        frame: tools.frame

        CopyButton {
            id: copy
            objectName: "diagramCopy"
            block: tools.figure.id
            onClicked: if (tools.page.copyFigure(block)) showCopied()
        }
        PillButton {
            objectName: "diagramExpand"
            glyph: "expand"
            name: qsTr("Expand")
            onClicked: tools.page.expandFigure(tools.figure.id)
        }
    }
}
