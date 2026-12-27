import QtQuick
import QtQuick.Controls

Popup {
    id: box

    required property var page
    property var block
    property string current
    property bool refused: false
    readonly property var found: visible ? page.codeLanguages(filter.text, current) : []

    function show(id, language) {
        block = id
        current = language
        filter.text = ""
        refused = false
        open()
    }
    function choose(index) {
        if (index < 0 || index >= found.length)
            return
        if (page.setCodeLanguage(block, found[index].id))
            close()
        else
            refused = true
    }
    function mark() {
        const at = filter.text === "" ? found.findIndex(row => row.current) : 0
        list.currentIndex = Math.max(0, at)
        list.positionViewAtIndex(list.currentIndex, ListView.Contain)
    }

    x: parent.width - width
    y: parent.height + 4
    width: 220
    height: filter.height + 6 + Math.min(11 * 24, Math.max(24, list.contentHeight)) + 2 * padding
    margins: 8
    padding: 6
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
    onOpened: { mark(); filter.input.forceActiveFocus() }
    onClosed: page.forceActiveFocus()
    background: Rectangle {
        color: theme.light ? theme.background : Qt.tint(theme.background, Qt.alpha(theme.foreground, 0.04))
        border.color: Qt.alpha(theme.foreground, 0.18)
        radius: theme.radius > 0 ? Math.min(5, theme.radius) + box.padding : 0
    }
    contentItem: Item {
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        TextBox {
            id: filter
            objectName: "languageFilter"
            anchors { top: parent.top; left: parent.left; right: parent.right }
            hint: qsTr("Find a language")
            input.color: box.refused ? theme.colors.red : theme.foreground
            onTextChanged: { box.refused = false; Qt.callLater(box.mark) }
            onAccepted: box.choose(list.currentIndex)
            input.Keys.onShortcutOverride: event => event.accepted = [Qt.Key_Up, Qt.Key_Down, Qt.Key_PageUp, Qt.Key_PageDown].includes(event.key)
            input.Keys.onPressed: event => {
                const step = { [Qt.Key_Up]: -1, [Qt.Key_Down]: 1, [Qt.Key_PageUp]: -8, [Qt.Key_PageDown]: 8 }[event.key]
                if (step === undefined)
                    return
                event.accepted = true
                list.currentIndex = Math.max(0, Math.min(list.count - 1, list.currentIndex + step))
                list.positionViewAtIndex(list.currentIndex, ListView.Contain)
            }
        }
        ListView {
            id: list
            objectName: "languageList"
            anchors { top: filter.bottom; topMargin: 6; left: parent.left; right: parent.right; bottom: parent.bottom }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: box.found
            ScrollBar.vertical: SlimScrollBar { id: bar }
            onContentYChanged: bar.wake()
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 24
                radius: Math.min(5, theme.radius)
                color: Qt.alpha(theme.foreground, ListView.isCurrentItem ? 0.1 : 0)

                Label {
                    anchors { left: parent.left; right: tick.left; leftMargin: 8; rightMargin: 4; verticalCenter: parent.verticalCenter }
                    text: row.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 13
                    horizontalAlignment: Text.AlignLeft
                }
                LineIcon {
                    id: tick
                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    visible: row.modelData.current
                    name: "check"
                    color: theme.accent
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    onPositionChanged: list.currentIndex = row.index
                    onClicked: box.choose(row.index)
                }
            }
        }
    }
}
