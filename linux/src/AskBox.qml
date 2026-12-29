import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ModalBox {
    id: box

    property string title
    property string message
    property string yes
    property string other
    property string no: qsTr("Cancel")
    property bool careful: false
    property bool answered: false
    signal agreed()
    signal otherChosen()
    signal refused()

    function answer(what) {
        answered = true
        close()
        what()
    }

    width: Math.min(460, (parent ? parent.width : 460) - 32)
    onAboutToShow: answered = false
    onOpened: (careful ? last : first).forceActiveFocus(Qt.TabFocusReason)
    onClosed: if (!answered) refused()
    contentItem: ColumnLayout {
        spacing: 8
        LayoutMirroring.enabled: Qt.application.layoutDirection === Qt.RightToLeft
        LayoutMirroring.childrenInherit: true

        Label {
            Layout.fillWidth: true
            text: box.title
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: 15
            font.weight: Font.DemiBold
            horizontalAlignment: Text.AlignLeft
        }
        Label {
            Layout.fillWidth: true
            text: box.message
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.pixelSize: 13
            opacity: 0.75
            horizontalAlignment: Text.AlignLeft
        }
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 10
            spacing: 8
            layoutDirection: Qt.RightToLeft
            TextButton { id: first; objectName: "askYes"; strong: true; text: box.yes; onClicked: box.answer(box.agreed) }
            TextButton { objectName: "askOther"; visible: text !== ""; text: box.other; onClicked: box.answer(box.otherChosen) }
            TextButton { id: last; objectName: "askNo"; text: box.no; onClicked: box.answer(box.refused) }
        }
    }
}
