import QtQuick
import QtQuick.Controls

Item {
    id: tools

    required property var page
    property point pointer
    property bool over: false
    readonly property bool held: wideBar.pressed || languages.visible
    readonly property var block: page.codeBlock
    readonly property var wide: page.wideBlock

    function follow() {
        if (held)
            return
        if (over)
            page.pointAtCode(pointer.x, pointer.y)
        else
            page.leaveCode()
    }
    onPointerChanged: {
        follow()
        if (wide.id !== undefined)
            wideBar.pointerAt(pointer.y - (wide.y - page.contentY), wide.height)
    }
    onOverChanged: { follow(); if (!over) wideBar.near = false }
    onHeldChanged: follow()

    Rectangle {
        id: pill
        objectName: "codePill"

        readonly property real cardTop: (tools.block.y ?? 0) - tools.page.contentY
        readonly property bool wraps: tools.block.wrapped === true || tools.wide.id !== undefined && tools.wide.id === tools.block.id

        visible: tools.block.id !== undefined
        x: Math.round((tools.block.x ?? 0) + (tools.block.width ?? 0) - width - 6)
        y: Math.round(Math.min(Math.max(cardTop + 6, 6), cardTop + (tools.block.height ?? 0) - height - 6))
        width: row.width + 4
        height: row.height + 4
        radius: theme.radius > 0 ? Math.min(5, theme.radius) + 2 : 0
        color: theme.background
        border.color: Qt.alpha(theme.foreground, 0.14)

        MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor }

        Row {
            id: row
            x: 2
            y: 2

            AbstractButton {
                id: language
                objectName: "codeLanguage"
                visible: tools.block.fenced === true
                enabled: tools.page.editing
                height: 22
                width: Math.min(160, words.implicitWidth + (enabled ? 28 : 14))
                checked: languages.visible
                focusPolicy: Qt.NoFocus
                Accessible.name: qsTr("Language")
                onClicked: languages.visible ? languages.close() : languages.show(tools.block.id, tools.block.language)
                Hint { text: qsTr("Language"); visible: language.enabled && language.hovered && !language.pressed && !languages.visible }
                background: Rectangle {
                    radius: Math.min(5, theme.radius)
                    color: Qt.alpha(theme.foreground, language.pressed ? 0.18 : language.checked ? 0.1 : language.enabled && language.hovered ? 0.08 : 0)
                }
                contentItem: Item {
                    Label {
                        id: words
                        x: 7
                        width: parent.width - (language.enabled ? 28 : 14)
                        anchors.verticalCenter: parent.verticalCenter
                        text: tools.block.name ?? ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: 12
                        color: theme.foreground
                        opacity: language.enabled ? 0.85 : 0.6
                    }
                    LineIcon {
                        visible: language.enabled
                        anchors { right: parent.right; rightMargin: 4; verticalCenter: parent.verticalCenter }
                        name: "down"
                        scale: 0.8
                        opacity: 0.6
                    }
                }
            }
            PageButton {
                objectName: "codeWrap"
                visible: pill.wraps
                glyph: "wrap"
                name: checked ? qsTr("Don’t wrap lines") : qsTr("Wrap lines")
                checked: tools.block.wrapped === true
                onClicked: tools.page.wrapCode(tools.block.id, !tools.block.wrapped)
            }
            PageButton {
                id: copy
                objectName: "codeCopy"
                property var copied
                glyph: copied !== undefined && copied === tools.block.id ? "check" : "copy"
                name: glyph === "check" ? qsTr("Copied") : qsTr("Copy")
                onClicked: { tools.page.copyCode(tools.block.id); copied = tools.block.id; shown.restart() }
                Timer { id: shown; interval: 1500; onTriggered: copy.copied = undefined }
            }
        }
    }

    SlimScrollBar {
        id: wideBar
        objectName: "wideBar"

        orientation: Qt.Horizontal
        reach: 12
        visible: tools.wide.id !== undefined
        x: tools.wide.x ?? 0
        y: (tools.wide.y ?? 0) - tools.page.contentY + (tools.wide.height ?? 0) - height
        width: tools.wide.width ?? 0
        size: tools.wide.id === undefined ? 1 : width / (width + tools.wide.most)
        onPositionChanged: if (pressed) tools.page.scrollCode(tools.wide.id, position * (width + tools.wide.most))
        HoverHandler { cursorShape: Qt.ArrowCursor }

        Binding {
            target: wideBar
            property: "position"
            value: tools.wide.id === undefined ? 0 : tools.wide.at / (wideBar.width + tools.wide.most)
            when: !wideBar.pressed
            restoreMode: Binding.RestoreNone
        }
    }
    onWideChanged: if (wide.id !== undefined) wideBar.wake()

    LanguageBox {
        id: languages
        objectName: "languageBox"
        parent: pill
        page: tools.page
    }
}
