import QtQuick

Item {
    id: tools

    required property var page
    property point pointer
    readonly property bool shows: page.table.id !== undefined
    readonly property var none: ({ x: 0, y: 0, width: 0, height: 0, row: -1, column: -1, columnX: 0, columnWidth: 0, rowY: 0, rowHeight: 0, header: 0 })
    readonly property var table: shows ? page.table : none
    readonly property rect frame: Qt.rect(table.x, table.y - page.contentY, table.width, table.height)
    readonly property int gap: 8
    readonly property bool edits: shows && page.editing && !(pill.visible && on(pill))
    property var next: null

    function close() { copy.copied = undefined; next = null; menu.close() }
    function on(part) {
        return pointer.x >= part.x - 4 && pointer.x <= part.x + part.width + 4 && pointer.y >= part.y - 4 && pointer.y <= part.y + part.height + 4
    }
    function middleOf(cell) {
        const left = Math.max(cell.columnX, 0)
        return (left + Math.max(left, Math.min(cell.columnX + cell.columnWidth, width))) / 2
    }
    function fits(part) { return part.x >= 0 && part.y >= 0 && part.x + part.width <= width && part.y + part.height <= height }
    function isOpen(column) {
        return menu.visible && menu.column === column && menu.cell.id === table.id
               && (column ? menu.cell.column === table.column : menu.cell.row === table.row)
    }
    function openMenu(column) {
        page.refreshTable()
        const cell = table
        if (menu.visible) {
            next = { cell: cell, column: column }
            menu.close()
        } else {
            showMenu(cell, column)
        }
    }
    function showMenu(cell, column) {
        menu.column = column
        menu.cell = cell
        if (page.selectTable(cell.id, column ? -1 : cell.row, column ? cell.column : -1))
            menu.drop(openHandle)
    }

    Binding {
        target: tools.page
        property: "covered"
        value: pill.visible && tools.on(pill) || columnHandle.visible && tools.on(columnHandle) || rowHandle.visible && tools.on(rowHandle)
    }

    Pill {
        id: pill
        objectName: "tablePill"
        color: theme.background
        x: Math.round(Math.max(0, Math.min(tools.frame.right, tools.width - tools.gap) - width))
        readonly property real above: tools.frame.y - tools.gap - height
        y: Math.round(above >= tools.gap ? above : Math.max(tools.frame.y, 0) + tools.table.header + tools.gap)
        visible: tools.shows && y + height + tools.gap <= tools.frame.bottom && y + height <= tools.height

        CopyButton {
            id: copy
            objectName: "tableCopy"
            block: tools.table.id
            onClicked: if (tools.page.copyTable(block)) showCopied()
        }
        PillButton {
            objectName: "tableExpand"
            glyph: "expand"
            name: qsTr("Expand")
            onClicked: tools.page.expandTable(tools.table.id)
        }
    }

    TableHandle {
        id: columnHandle
        objectName: "columnHandle"
        name: qsTr("Column")
        x: Math.round(tools.middleOf(tools.table) - width / 2)
        y: Math.round(tools.frame.y - height / 2)
        visible: tools.edits && tools.fits(this) && !tools.isOpen(true)
                 && (tools.on(this) || tools.pointer.y >= tools.frame.y && tools.pointer.y <= tools.frame.y + 8)
        onClicked: tools.openMenu(true)
    }
    TableHandle {
        id: rowHandle
        objectName: "rowHandle"
        name: qsTr("Row")
        vertical: true
        x: Math.round(tools.frame.x - width / 2)
        y: Math.round(tools.table.rowY - tools.page.contentY + tools.table.rowHeight / 2 - height / 2)
        visible: tools.edits && tools.table.row >= 0 && tools.fits(this) && !tools.isOpen(false)
                 && (tools.on(this) || tools.pointer.y >= tools.frame.y && Math.abs(tools.pointer.x - tools.frame.x) <= 10)
        onClicked: tools.openMenu(false)
    }
    TableHandle {
        id: openHandle
        objectName: "openHandle"
        name: menu.title
        open: true
        vertical: !menu.column
        visible: menu.visible
        x: Math.round((vertical ? menu.cell.x : tools.middleOf(menu.cell)) - width / 2)
        y: Math.round((vertical ? menu.cell.rowY + menu.cell.rowHeight / 2 : menu.cell.y) - tools.page.contentY - height / 2)
        onClicked: menu.close()
    }
    TableMenu {
        id: menu
        objectName: "tableMenu"
        page: tools.page
        cell: tools.none
        onClosed: {
            const wanted = tools.next
            tools.next = null
            if (wanted)
                tools.showMenu(wanted.cell, wanted.column)
        }
    }
}
