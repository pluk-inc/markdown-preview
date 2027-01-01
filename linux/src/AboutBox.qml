import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ModalBox {
    id: box
    width: 320
    contentItem: ColumnLayout {
        spacing: 0
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        Image {
            Layout.alignment: Qt.AlignHCenter
            source: "qrc:/markdown-preview.png"
            sourceSize { width: 72; height: 72 }
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 10
            spacing: 8

            Label {
                text: "Markdown Preview"
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }
            Label {
                objectName: "aboutBeta"
                text: qsTr("Beta")
                font.pixelSize: 11
                font.weight: Font.DemiBold
                color: theme.accent
                leftPadding: 7
                rightPadding: 7
                topPadding: 2
                bottomPadding: 2
                background: Rectangle {
                    radius: Math.min(height / 2, theme.radius)
                    color: Qt.alpha(theme.accent, 0.15)
                }
            }
        }
        TextEdit {
            objectName: "aboutVersion"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 2
            text: qsTr("Version %1").arg(Qt.application.version)
            readOnly: true
            selectByMouse: true
            font { family: fonts.controls; pixelSize: 13 }
            color: Qt.alpha(theme.foreground, 0.65)
            selectionColor: theme.accent
            selectedTextColor: theme.accentForeground
        }
        TextButton {
            objectName: "updateNow"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 10
            visible: updater.available
            text: qsTr("Check for updates")
            onClicked: {
                box.close()
                updater.check()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 16
            Layout.bottomMargin: 14
            spacing: 2

            Repeater {
                model: [
                    { title: qsTr("GitHub project"), address: "github.com/pluk-inc/markdown-preview" },
                    { title: qsTr("Discord community"), address: "discord.com/invite/NUtNMK7re2" },
                    { title: qsTr("Buy Me a Coffee"), address: "buymeacoffee.com/pluk" }
                ]
                delegate: AbstractButton {
                    id: row
                    required property var modelData
                    objectName: modelData.address
                    Layout.fillWidth: true
                    implicitHeight: 30
                    leftPadding: 10
                    rightPadding: 10
                    hoverEnabled: true
                    text: modelData.title
                    Keys.onReturnPressed: click()
                    Keys.onEnterPressed: click()
                    onClicked: Qt.openUrlExternally("https://" + modelData.address)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: Math.min(6, theme.radius)
                        color: Qt.alpha(theme.foreground, row.pressed ? 0.14 : row.hovered || row.visualFocus ? 0.08 : 0)
                    }
                    contentItem: RowLayout {
                        spacing: 16
                        Label {
                            text: row.text
                            font.pixelSize: 13
                        }
                        Label {
                            Layout.fillWidth: true
                            text: row.modelData.address.split("/")[0]
                            font.pixelSize: 12
                            opacity: 0.55
                            elide: Text.ElideRight
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                }
            }
        }
        Label {
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("© 2026 Pluk. MIT License")
            font.pixelSize: 11
            opacity: 0.55
        }
    }
}
