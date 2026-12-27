import QtQuick
import QtQuick.Shapes

Item {
    id: icon

    required property string name
    property color color: theme.foreground
    property bool flipped: false

    readonly property var paths: ({
        outline: "M6 4h8 M6 8h8 M6 12h8 M2.5 4h0.01 M2.5 8h0.01 M2.5 12h0.01",
        sidebar: "M3.5 2.75h9a1.75 1.75 0 0 1 1.75 1.75v7a1.75 1.75 0 0 1 -1.75 1.75h-9a1.75 1.75 0 0 1 -1.75 -1.75v-7a1.75 1.75 0 0 1 1.75 -1.75z M6.25 2.75v10.5",
        search: "M7 2.25a4.75 4.75 0 0 1 0 9.5a4.75 4.75 0 0 1 0 -9.5z M10.5 10.5l3.25 3.25",
        up: "M4 10l4 -4l4 4",
        down: "M4 6l4 4l4 -4",
        right: "M6.25 4.5l3.5 3.5l-3.5 3.5",
        menu: "M2.75 4.5h10.5 M2.75 8h10.5 M2.75 11.5h10.5",
        close: "M4.25 4.25l7.5 7.5 M11.75 4.25l-7.5 7.5",
        file: "M9.25 1.75h-4.5a1.25 1.25 0 0 0 -1.25 1.25v10a1.25 1.25 0 0 0 1.25 1.25h6.5a1.25 1.25 0 0 0 1.25 -1.25v-8z M9.25 1.75v3.25h3.25",
        folder: "M1.75 4.25a1.25 1.25 0 0 1 1.25 -1.25h3l1.5 1.75h5.5a1.25 1.25 0 0 1 1.25 1.25v5.75a1.25 1.25 0 0 1 -1.25 1.25h-10a1.25 1.25 0 0 1 -1.25 -1.25z"
    })

    implicitWidth: 16
    implicitHeight: 16

    Shape {
        width: 16
        height: 16
        anchors.centerIn: parent
        preferredRendererType: Shape.CurveRenderer
        transform: Scale { origin.x: 8; xScale: icon.flipped ? -1 : 1 }
        ShapePath {
            strokeColor: icon.color
            strokeWidth: 1.4
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.paths[icon.name] }
        }
    }
}
