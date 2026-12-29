import QtQuick

Item {
    id: tools

    required property var page
    readonly property bool shows: page.picture.width !== undefined
    readonly property var picture: shows ? page.picture : ({ x: 0, y: 0, width: 0, height: 0 })

    Pill {
        objectName: "picturePill"
        color: theme.background
        visible: frame.width >= 96 && frame.height >= 64
        frame: Qt.rect(tools.picture.x, tools.picture.y - tools.page.contentY, tools.picture.width, tools.picture.height)

        PillButton {
            objectName: "pictureExpand"
            glyph: "expand"
            name: qsTr("Expand")
            onClicked: tools.page.expandPicture()
        }
    }
}
