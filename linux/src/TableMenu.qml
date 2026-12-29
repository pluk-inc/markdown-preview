import QtQuick
import MarkdownPreview

PageMenu {
    id: menu

    required property var page
    property var cell: ({})
    property bool column: false

    component Edit: MenuRow {
        required property int op
        enabled: ((menu.cell.allowed ?? 0) & (1 << op)) !== 0
        onTriggered: menu.page.editTable(menu.cell.id, menu.cell.row, menu.cell.column, op)
    }

    title: column ? qsTr("Column") : qsTr("Row")
    Edit { objectName: "tableAddBefore"; op: menu.column ? MarkdownPage.AddColumnLeft : MarkdownPage.AddRowAbove; text: menu.column ? qsTr("Add column left") : qsTr("Add row above") }
    Edit { objectName: "tableAddAfter"; op: menu.column ? MarkdownPage.AddColumnRight : MarkdownPage.AddRowBelow; text: menu.column ? qsTr("Add column right") : qsTr("Add row below") }
    MenuLine { }
    Edit { objectName: "tableMoveBefore"; op: menu.column ? MarkdownPage.MoveColumnLeft : MarkdownPage.MoveRowUp; text: menu.column ? qsTr("Move column left") : qsTr("Move row up") }
    Edit { objectName: "tableMoveAfter"; op: menu.column ? MarkdownPage.MoveColumnRight : MarkdownPage.MoveRowDown; text: menu.column ? qsTr("Move column right") : qsTr("Move row down") }
    MenuLine { }
    Edit { objectName: "tableDelete"; op: menu.column ? MarkdownPage.DeleteColumn : MarkdownPage.DeleteRow; text: menu.column ? qsTr("Delete column") : qsTr("Delete row") }
}
