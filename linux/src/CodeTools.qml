import QtQuick

Item {
    id: tools

    required property var page
    property point pointer
    property bool over: false
    readonly property bool held: wideBar.pressed || languages.visible
    readonly property var none: ({ x: 0, y: 0, width: 0, height: 0, at: 0, most: 0 })
    readonly property bool shows: page.codeBlock.id !== undefined
    readonly property bool scrolls: page.wideBlock.id !== undefined
    readonly property var block: shows ? page.codeBlock : none
    readonly property var wide: scrolls ? page.wideBlock : none

    function close() { languages.close(); copy.copied = undefined }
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
        if (scrolls)
            wideBar.pointerAt(pointer.y - (wide.y - page.contentY), wide.height)
    }
    onOverChanged: { follow(); if (!over) wideBar.near = false }
    onHeldChanged: follow()

    Pill {
        id: pill
        objectName: "codePill"
        border.color: theme.codePillBorder

        readonly property real cardTop: tools.block.y - tools.page.contentY

        visible: tools.shows
        x: Math.round(tools.block.x + tools.block.width - width - 6.5)
        y: Math.round(Math.min(Math.max(cardTop, 0) + 6.5, cardTop + tools.block.height - height - 6.5))

        PillButton {
            objectName: "codeLanguage"
            visible: tools.block.fenced === true
            enabled: tools.page.editing
            list: enabled
            name: qsTr("Language")
            text: tools.block.name ?? ""
            checked: languages.visible
            onClicked: languages.visible ? languages.close() : languages.show(tools.block.id, tools.block.language)
        }
        PillButton {
            objectName: "codeWrap"
            glyph: tools.block.wrapped === true ? "unwrap" : "wrap"
            name: tools.block.wrapped === true ? qsTr("Don’t wrap lines") : qsTr("Wrap lines")
            onClicked: tools.page.wrapCode(tools.block.id, !tools.block.wrapped)
        }
        PillButton {
            id: copy
            objectName: "codeCopy"
            property var copied
            glyph: copied !== undefined && copied === tools.block.id ? "copied" : "copy"
            name: glyph === "copied" ? qsTr("Copied") : qsTr("Copy")
            onClicked: if (tools.page.copyCode(tools.block.id)) { copied = tools.block.id; shown.restart() }
            Timer { id: shown; interval: 1100; onTriggered: copy.copied = undefined }
        }
    }

    SlimScrollBar {
        id: wideBar
        objectName: "wideBar"

        orientation: Qt.Horizontal
        reach: 12
        visible: tools.scrolls
        x: tools.wide.x
        y: tools.wide.y - tools.page.contentY + tools.wide.height - height
        width: tools.wide.width
        size: tools.scrolls ? width / (width + tools.wide.most) : 1
        onPositionChanged: if (pressed) tools.page.scrollCode(tools.wide.id, position * (width + tools.wide.most))
        HoverHandler { cursorShape: Qt.ArrowCursor }

        Binding {
            target: wideBar
            property: "position"
            value: tools.scrolls ? tools.wide.at / (wideBar.width + tools.wide.most) : 0
            when: !wideBar.pressed
            restoreMode: Binding.RestoreNone
        }
    }
    onWideChanged: if (scrolls) wideBar.wake()

    LanguageBox {
        id: languages
        objectName: "languageBox"
        parent: pill
        page: tools.page
    }
}
