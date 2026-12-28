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
        x: narrow ? actions.x + actions.width - width : actions.x - width - 6
        transform: Translate { y: zoom.narrow ? 38 : 0 }

        PillButton {
            objectName: "diagramOut"
            glyph: "minus"
            name: qsTr("Zoom out")
            onClicked: tools.page.zoomFigure(tools.figure.id, 0.8)
        }
        PillButton {
            id: level
            objectName: "diagramLevel"
            width: 44
            name: qsTr("Reset zoom")
            text: tools.figure.percent + "%"
            Accessible.description: text
            onClicked: tools.page.resetFigure(tools.figure.id)
            contentItem: Label {
                text: level.text
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.pixelSize: 11
                font.features: ({ tnum: 1 })
                color: theme.foreground
            }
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
    }
}
