import QtQuick

PillButton {
    id: button

    property var block
    property var copied

    function showCopied() { copied = block; shown.restart() }

    glyph: copied !== undefined && copied === block ? "copied" : "copy"
    name: glyph === "copied" ? qsTr("Copied") : qsTr("Copy")
    Timer { id: shown; interval: 1100; onTriggered: button.copied = undefined }
}
