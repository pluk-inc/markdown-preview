import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

FocusScope {
    id: capsule

    readonly property string wanted: updater.state
    readonly property bool shown: wanted !== ""
    property string step: ""
    readonly property var looks: ({
        checking: { title: qsTr("Checking for updates"), turns: true },
        available: { title: qsTr("An update is available"), glyph: "arrowDown", tint: theme.accent, action: qsTr("Download") },
        downloading: { title: qsTr("Downloading update"), progress: true },
        installing: { title: qsTr("Preparing update"), turns: true },
        ready: { title: qsTr("Update installed."), glyph: "check", tint: theme.colors.green, action: qsTr("Relaunch Now") },
        updated: { title: qsTr("Updated to %1").arg(Qt.application.version), glyph: "check", tint: theme.colors.green, action: qsTr("What’s New") },
        newest: { title: qsTr("Markdown Preview is up to date"), glyph: "check" },
        refused: { title: qsTr("Update failed"), alert: true, tint: theme.colors.orange },
        failed: { title: qsTr("Update failed"), alert: true, tint: theme.colors.orange }
    })
    readonly property var look: looks[step] ?? {}
    readonly property color tint: look.tint ?? theme.foreground
    readonly property bool turns: look.turns ?? false
    readonly property bool progress: look.progress ?? false
    signal relaunchRequested()

    onWantedChanged: if (wanted !== "") step = wanted
    Component.onCompleted: step = wanted
    onStepChanged: swap.restart()

    implicitWidth: row.width
    implicitHeight: 40
    visible: opacity > 0
    opacity: 0
    scale: 0.94
    transform: Translate { id: drop }
    states: State {
        name: "shown"
        when: capsule.shown
        PropertyChanges { capsule { opacity: 1; scale: 1 } }
    }
    transitions: [
        Transition {
            to: "shown"
            PropertyAction { property: "scale" }
            NumberAnimation { target: drop; property: "y"; from: 56; to: 0; duration: 350; easing { type: Easing.OutBack; overshoot: 0.7 } }
            NumberAnimation { property: "opacity"; duration: 200 }
        },
        Transition {
            from: "shown"
            NumberAnimation { properties: "opacity,scale"; duration: 120; easing.type: Easing.OutCubic }
        }
    ]
    Behavior on implicitWidth {
        enabled: capsule.opacity === 1
        NumberAnimation { duration: 320; easing.type: Easing.InOutCubic }
    }

    Timer {
        interval: 4000
        running: updater.state === "newest"
        onTriggered: updater.close()
    }

    Rectangle {
        anchors { fill: parent; margins: -1; topMargin: 1; bottomMargin: -3 }
        radius: height / 2
        color: Qt.rgba(0, 0, 0, theme.light ? 0.08 : 0.3)
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.tint(theme.background, Qt.alpha(capsule.tint, 0.04))
        border.color: Qt.alpha(theme.foreground, 0.16)
    }
    HoverHandler { id: over }
    Hint { text: updater.detail; visible: over.hovered && updater.detail !== "" && capsule.shown }
    MouseArea { anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.ArrowCursor; onWheel: wheel => wheel.accepted = true }

    NumberAnimation { id: swap; target: row; property: "opacity"; from: 0; to: 1; duration: 320; easing.type: Easing.OutCubic }

    Item {
        anchors.fill: parent
        clip: true

        Row {
            id: row
            height: parent.height
            leftPadding: 13
            rightPadding: buttons.visible ? 8 : 14
            spacing: 10

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 7

                Item {
                    width: 18
                    height: 18
                    anchors.verticalCenter: parent.verticalCenter

                    Rectangle {
                        visible: capsule.look.glyph !== undefined
                        anchors { fill: parent; margins: 1 }
                        radius: capsule.step === "available" ? 4.5 : 8
                        color: capsule.tint
                        LineIcon {
                            anchors.centerIn: parent
                            scale: 0.72
                            name: capsule.look.glyph ?? "check"
                            color: theme.background
                        }
                    }
                    LineIcon {
                        visible: capsule.look.alert ?? false
                        anchors.centerIn: parent
                        name: "alert"
                        color: capsule.tint
                    }
                    Shape {
                        visible: capsule.turns || capsule.progress
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        RotationAnimator on rotation { running: capsule.turns && capsule.visible; loops: Animation.Infinite; from: 0; to: 360; duration: 900 }
                        ShapePath {
                            strokeWidth: 2.5
                            strokeColor: Qt.alpha(theme.foreground, 0.2)
                            fillColor: "transparent"
                            PathAngleArc { centerX: 9; centerY: 9; radiusX: 6.5; radiusY: 6.5; startAngle: 0; sweepAngle: 360 }
                        }
                        ShapePath {
                            strokeWidth: 2.5
                            strokeColor: capsule.turns ? Qt.alpha(theme.foreground, 0.6) : theme.accent
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            PathAngleArc {
                                centerX: 9; centerY: 9; radiusX: 6.5; radiusY: 6.5; startAngle: -90
                                sweepAngle: capsule.turns ? 90 : 3.6 * Math.max(2, updater.percent)
                                Behavior on sweepAngle { enabled: capsule.progress && capsule.shown; NumberAnimation { duration: 150 } }
                            }
                        }
                    }
                }
                Label {
                    objectName: "updateTitle"
                    anchors.verticalCenter: parent.verticalCenter
                    text: capsule.look.title ?? ""
                    font { pixelSize: 13; weight: Font.Medium }
                    color: capsule.tint
                }
            }
            Label {
                visible: capsule.progress
                width: 36
                anchors.verticalCenter: parent.verticalCenter
                text: updater.percent + "%"
                horizontalAlignment: Text.AlignRight
                font { pixelSize: 13; weight: Font.Medium; features: { "tnum": 1 } }
                opacity: 0.6
            }
            Row {
                id: buttons
                visible: !capsule.turns
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 3
                spacing: 6

                CapsuleButton {
                    objectName: "updateAction"
                    visible: text !== ""
                    text: capsule.look.action ?? ""
                    tint: capsule.tint
                    onClicked: capsule.step === "ready" ? capsule.relaunchRequested() : capsule.step === "updated" ? updater.readNotes() : updater.download()
                }
                CapsuleButton {
                    objectName: "updateClose"
                    glyph: "close"
                    drawn: capsule.width >= row.width - 14
                    text: qsTr("Close")
                    onClicked: updater.close()
                }
            }
        }
    }
}
