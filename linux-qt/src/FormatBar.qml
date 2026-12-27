import QtQuick
import QtQuick.Controls

Item {
    id: bar

    required property var page
    readonly property var now: page.format
    signal linkRequested(Item button)

    implicitHeight: 28

    readonly property var items: [
        { id: "heading", name: qsTr("Heading"), menu: true },
        { gap: true },
        { id: "bold", name: qsTr("Bold"), key: "Ctrl B" },
        { id: "italic", name: qsTr("Italic"), key: "Ctrl I" },
        { id: "strike", name: qsTr("Strikethrough") },
        { gap: true },
        { id: "bullet", name: qsTr("Bulleted list") },
        { id: "ordered", name: qsTr("Numbered list") },
        { id: "task", name: qsTr("Task list") },
        { id: "quote", name: qsTr("Quote") },
        { gap: true },
        { id: "code", name: qsTr("Inline code") },
        { id: "link", name: qsTr("Link"), key: "Ctrl K" },
        { id: "insert", name: qsTr("Insert"), menu: true },
        { gap: true },
        { id: "source", name: qsTr("Markdown source"), key: "Ctrl Shift V" }
    ]
    readonly property real gapWidth: 11
    function widthOf(item) { return item.gap ? gapWidth : item.menu ? 36 : 24 }
    readonly property int fitting: {
        const room = width - 12
        let all = 0
        for (const item of items)
            all += widthOf(item) + 2
        if (all <= room)
            return items.length
        let used = 26, count = 0
        while (count < items.length && used + widthOf(items[count]) + 2 <= room)
            used += widthOf(items[count++]) + 2
        while (count > 0 && items[count - 1].gap)
            --count
        return count
    }

    function on(id) {
        if (id === "heading")
            return (now.heading ?? 0) > 0
        if (id === "source")
            return page.source
        if (id === "insert")
            return !!now.fence || !!now.table
        return !!now[id]
    }
    function linkButton() {
        for (let i = 0; i < fitting; ++i)
            if (items[i].id === "link")
                return slots.itemAt(i)
        return rest
    }
    function run(id, button) {
        if (id === "link")
            linkRequested(button)
        else if (id === "source")
            page.source = !page.source
        else
            page.apply(id)
    }

    Row {
        id: row
        anchors { left: parent.left; leftMargin: 6; top: parent.top }
        spacing: 2

        Repeater {
            id: slots
            model: bar.items
            delegate: Item {
                id: slot
                required property var modelData
                required property int index
                visible: index < bar.fitting
                width: bar.widthOf(modelData)
                height: 22

                Rectangle {
                    visible: !!slot.modelData.gap
                    anchors.centerIn: parent
                    width: 1
                    height: 14
                    color: Qt.alpha(theme.foreground, 0.1)
                }
                PageButton {
                    id: press
                    objectName: "format-" + (slot.modelData.id ?? "")
                    visible: !slot.modelData.gap
                    anchors.fill: parent
                    small: true
                    leftPadding: slot.modelData.menu && mirrored ? 15 : 3
                    rightPadding: slot.modelData.menu && !mirrored ? 15 : 3
                    glyph: slot.modelData.id ?? "bold"
                    name: slot.modelData.name ?? ""
                    key: slot.modelData.key ?? ""
                    checked: !slot.modelData.gap && (bar.on(slot.modelData.id) || slot.modelData.id === "heading" && headings.shown || slot.modelData.id === "insert" && inserts.shown)
                    onClicked: slot.modelData.menu ? bar.showMenu(slot.modelData.id, press) : bar.run(slot.modelData.id, press)

                    LineIcon {
                        visible: !!slot.modelData.menu
                        anchors { right: parent.right; rightMargin: 1; verticalCenter: parent.verticalCenter }
                        name: "down"
                        scale: 0.8
                        opacity: 0.7
                    }
                }
            }
        }
        PageButton {
            id: rest
            objectName: "format-more"
            visible: bar.fitting < bar.items.length
            small: true
            implicitWidth: 24
            implicitHeight: 22
            glyph: "more"
            name: qsTr("More")
            checked: others.shown
            onClicked: others.drop(rest)
        }
    }

    function showMenu(id, button) { (id === "heading" ? headings : inserts).drop(button) }

    PageMenu {
        fromButton: true
        id: headings
        objectName: "headingMenu"
        MenuRow { text: qsTr("Body text"); marked: !bar.on("heading"); onTriggered: bar.page.apply("h0") }
        MenuLine { }
        Repeater {
            model: 6
            MenuRow {
                required property int index
                text: qsTr("Heading %1").arg(index + 1)
                textSize: [19, 17, 15, 14, 13, 12][index]
                strong: true
                marked: bar.now.heading === index + 1
                onTriggered: bar.page.apply("h" + (index + 1))
            }
        }
    }
    PageMenu {
        fromButton: true
        id: inserts
        MenuRow { text: qsTr("Code block"); marked: !!bar.now.fence; onTriggered: bar.page.apply(bar.now.fence ? "plain" : "fence") }
        MenuRow { text: qsTr("Table"); marked: !!bar.now.table; enabled: !bar.now.table; onTriggered: bar.page.apply("table") }
    }
    PageMenu {
        fromButton: true
        id: others
        Repeater {
            model: bar.items.slice(bar.fitting).filter(item => !item.gap && !item.menu)
            MenuRow {
                required property var modelData
                text: modelData.name
                key: modelData.key ?? ""
                marked: bar.on(modelData.id)
                onTriggered: bar.run(modelData.id, rest)
            }
        }
        MenuRow { text: qsTr("Code block"); marked: !!bar.now.fence; onTriggered: bar.page.apply(bar.now.fence ? "plain" : "fence") }
        MenuRow { text: qsTr("Table"); enabled: !bar.now.table; onTriggered: bar.page.apply("table") }
    }
}
