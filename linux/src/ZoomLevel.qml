import QtQuick
import QtQuick.Controls

PillButton {
    id: level

    required property int percent

    implicitWidth: 48
    name: qsTr("Reset zoom")
    text: percent + "%"
    Accessible.description: text
    contentItem: Label {
        text: level.text
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.pixelSize: 11
        font.features: ({ tnum: 1 })
        color: theme.foreground
    }
}
