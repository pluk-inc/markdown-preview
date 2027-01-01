import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ModalBox {
    id: box
    signal restartRequested()
    onAboutToShow: updater.look()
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
        Label {
            objectName: "updateState"
            Layout.fillWidth: true
            Layout.topMargin: 10
            visible: text !== ""
            text: ({
                checking: qsTr("Looking for a new version…"),
                downloading: qsTr("Downloading the new version: %1 %").arg(updater.percent),
                installing: qsTr("Preparing the new version…"),
                ready: qsTr("A new version is ready."),
                newest: qsTr("This is the newest version."),
                refused: qsTr("The new version does not work on this system."),
                failed: qsTr("The update did not work. Try again later.")
            })[updater.state] ?? ""
            font.pixelSize: 12
            opacity: 0.75
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
        }
        TextButton {
            objectName: "updateNow"
            readonly property bool ready: updater.state === "ready"
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 10
            visible: updater.available
            enabled: !updater.busy
            strong: ready
            text: ready ? qsTr("Restart to update") : qsTr("Check for updates")
            onClicked: {
                if (!ready) {
                    updater.check()
                    return
                }
                box.close()
                box.restartRequested()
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
