import QtQuick
import QtQuick.Shapes

Item {
    id: icon

    required property string name
    property color color: theme.foreground
    property bool flipped: false
    property bool full: false
    property bool thin: false

    readonly property var paths: ({
        heading: "M15 16 l2.536 -7.328 a1.02 1.02 1 0 1 1.928 0 L22 16 M15.697 14 h5.606 M2 16 l4.039 -9.69 a0.5 0.5 0 0 1 0.923 0 L11 16 M3.304 13 h6.392",
        bold: "M6 12 h9 a4 4 0 0 1 0 8 H7 a1 1 0 0 1 -1 -1 V5 a1 1 0 0 1 1 -1 h7 a4 4 0 0 1 0 8",
        italic: "M19 4 L10 4 M14 20 L5 20 M15 4 L9 20",
        strike: "M16 4 H9 a3 3 0 0 0 -2.83 4 M14 12 a4 4 0 0 1 0 8 H6 M4 12 L20 12",
        bullet: "M3 5 h0.01 M3 12 h0.01 M3 19 h0.01 M8 5 h13 M8 12 h13 M8 19 h13",
        ordered: "M11 5 h10 M11 12 h10 M11 19 h10 M4 4 h1 v5 M4 9 h2 M6.5 20 H3.4 c0 -1 2.6 -1.925 2.6 -3.5 a1.5 1.5 0 0 0 -2.6 -1.02",
        task: "M13 5 h8 M13 12 h8 M13 19 h8 M3 17 l2 2 l4 -4 M4 4 h4 a1 1 0 0 1 1 1 v4 a1 1 0 0 1 -1 1 h-4 a1 1 0 0 1 -1 -1 v-4 a1 1 0 0 1 1 -1 z",
        quote: "M17 5 H3 M21 12 H8 M21 19 H8 M3 12 v7",
        code: "M16 18 l6 -6 l-6 -6 M8 6 l-6 6 l6 6",
        link: "M11 6 l1.5 -1.5 a5 5 0 0 1 8.415 3.51 A5 5 0 0 1 19.5 11.5 L18 13 M13 18 l-1.5 1.5 a5 5 0 0 1 -8.415 -3.51 A5 5 0 0 1 4.5 12.5 L6 11 M9 15 l6 -6",
        insert: "M5 12 h14 M12 5 v14",
        source: "M6 22 a2 2 0 0 1 -2 -2 V4 a2 2 0 0 1 2 -2 h8 a2.4 2.4 0 0 1 1.704 0.706 l3.588 3.588 A2.4 2.4 0 0 1 20 8 v12 a2 2 0 0 1 -2 2 z M14 2 v5 a1 1 0 0 0 1 1 h5 M10 12.5 L8 15 l2 2.5 M14 12.5 l2 2.5 l-2 2.5",
        more: "M11 12 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 z M18 12 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 z M4 12 a1 1 0 1 0 2 0 a1 1 0 1 0 -2 0 z",
        outline: "M8 5 h13 M13 12 h8 M13 19 h8 M3 10 a2 2 0 0 0 2 2 h3 M3 5 v12 a2 2 0 0 0 2 2 h3",
        sidebar: "M5 3 h14 a2 2 0 0 1 2 2 v14 a2 2 0 0 1 -2 2 h-14 a2 2 0 0 1 -2 -2 v-14 a2 2 0 0 1 2 -2 z M9 3 v18",
        search: "M21 21 l-4.34 -4.34 M3 11 a8 8 0 1 0 16 0 a8 8 0 1 0 -16 0 z",
        down: "M6 9 l6 6 l6 -6",
        right: "M9 18 l6 -6 l-6 -6",
        menu: "M4 5 h16 M4 12 h16 M4 19 h16",
        copy: "M7 8 h6 a3 3 0 0 1 3 3 v7 a3 3 0 0 1 -3 3 h-6 a3 3 0 0 1 -3 -3 v-7 a3 3 0 0 1 3 -3 z M8 8 V6 a3 3 0 0 1 3 -3 h6 a3 3 0 0 1 3 3 v9 a3 3 0 0 1 -3 3 h-1",
        expand: "M14 4 h6 v6 M10 20 H4 v-6 M20 4 l-6 6 M4 20 l6 -6",
        shrink: "M20 10 h-6 v-6 M4 14 h6 v6 M14 10 l6 -6 M10 14 l-6 6",
        minus: "M6 12 h12",
        plus: "M12 6 v12 M6 12 h12",
        copied: "M5 12 l4 4 L19 6",
        wrap: "M4 6 h16 M4 11 h12 a4 4 0 0 1 0 8 h-5 m3 -3 l-3 3 l3 3 M4 16 h3",
        unwrap: "M4 6 h16 M4 12 h16 m-4 -4 l4 4 l-4 4 M4 18 h7",
        check: "M20 6 L9 17 l-5 -5",
        star: "M11.525 2.295 a0.53 0.53 0 0 1 0.95 0 l2.31 4.679 a2.123 2.123 0 0 0 1.595 1.16 l5.166 0.756 a0.53 0.53 0 0 1 0.294 0.904 l-3.736 3.638 a2.123 2.123 0 0 0 -0.611 1.878 l0.882 5.14 a0.53 0.53 0 0 1 -0.771 0.56 l-4.618 -2.428 a2.122 2.122 0 0 0 -1.973 0 L6.396 21.01 a0.53 0.53 0 0 1 -0.77 -0.56 l0.881 -5.139 a2.122 2.122 0 0 0 -0.611 -1.879 L2.16 9.795 a0.53 0.53 0 0 1 0.294 -0.906 l5.165 -0.755 a2.122 2.122 0 0 0 1.597 -1.16 z",
        arrowDown: "M12 5 v14 M19 12 l-7 7 l-7 -7",
        alert: "M21.73 18 l-8 -14 a2 2 0 0 0 -3.48 0 l-8 14 A2 2 0 0 0 4 21 h16 a2 2 0 0 0 1.73 -3 M12 9 v4 M12 17 h0.01",
        close: "M18 6 L6 18 M6 6 l12 12",
        file: "M6 22 a2 2 0 0 1 -2 -2 V4 a2 2 0 0 1 2 -2 h8 a2.4 2.4 0 0 1 1.704 0.706 l3.588 3.588 A2.4 2.4 0 0 1 20 8 v12 a2 2 0 0 1 -2 2 z M14 2 v5 a1 1 0 0 0 1 1 h5 M10 9 H8 M16 13 H8 M16 17 H8",
        folder: "M20 20 a2 2 0 0 0 2 -2 V8 a2 2 0 0 0 -2 -2 h-7.9 a2 2 0 0 1 -1.69 -0.9 L9.6 3.9 A2 2 0 0 0 7.93 3 H4 a2 2 0 0 0 -2 2 v13 a2 2 0 0 0 2 2 Z"
    })

    implicitWidth: 16
    implicitHeight: 16

    Rectangle {
        visible: icon.name === "sidebar"
        anchors.verticalCenter: parent.verticalCenter
        x: (icon.width - 16) / 2 + (icon.flipped ? 9.8 : 2.6)
        width: 3.6
        height: 10.8
        radius: 1
        color: icon.color
        opacity: icon.full ? 0.8 : 0.12
    }
    Rectangle {
        visible: icon.name === "search"
        x: (icon.width - 16) / 2 + 2.6
        y: (icon.height - 16) / 2 + 2.6
        width: 9.6
        height: 9.6
        radius: 4.8
        color: icon.color
        opacity: 0.12
    }
    Shape {
        width: 24
        height: 24
        scale: icon.thin ? 2 / 3 : 0.6
        anchors.centerIn: parent
        preferredRendererType: Shape.CurveRenderer
        transform: Scale { origin.x: 12; xScale: icon.flipped ? -1 : 1 }
        ShapePath {
            strokeColor: icon.color
            strokeWidth: icon.thin ? 1.6 : 2
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.paths[icon.name] }
        }
    }
}
