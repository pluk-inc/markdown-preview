import QtQuick

Item {
    id: tools

    required property var page
    readonly property bool shows: page.table.id !== undefined
    readonly property var table: shows ? page.table : ({ x: 0, y: 0, width: 0, height: 0 })
    readonly property rect frame: Qt.rect(table.x, table.y - page.contentY, table.width, table.height)
    readonly property int gap: 8

    function close() { copy.copied = undefined }

    Pill {
        id: pill
        objectName: "tablePill"
        color: theme.background
        x: Math.round(Math.max(0, Math.min(tools.frame.right, tools.width - tools.gap) - width))
        y: Math.round(Math.max(tools.frame.y - tools.gap - height, tools.gap))
        visible: tools.shows && y + height + tools.gap <= tools.frame.bottom && y + height <= tools.height

        CopyButton {
            id: copy
            objectName: "tableCopy"
            block: tools.table.id
            onClicked: if (tools.page.copyTable(block)) showCopied()
        }
    }
}
