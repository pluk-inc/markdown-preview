import QtQuick
import QtQuick.Controls

PageMenu {
    id: folderMenu

    required property var files
    property string root
    property string rootPath
    property bool favorite: false

    mostWidth: 320
    onAboutToShow: {
        root = files.rootName
        rootPath = files.root
        favorite = files.favorite
        places.model = files.places()
    }

    Instantiator {
        id: places
        model: []
        delegate: MenuRow {
            required property var modelData
            heading: modelData.heading === true
            text: modelData.name
            key: modelData.inside || ""
            hint: modelData.path || ""
            marked: modelData.path === folderMenu.files.root
            onTriggered: folderMenu.files.showFolder(modelData.path)
        }
        onObjectAdded: (index, object) => folderMenu.insertItem(index, object)
        onObjectRemoved: (index, object) => folderMenu.removeItem(object)
    }
    MenuLine { }
    MenuRow {
        objectName: "favoriteRow"
        text: (folderMenu.favorite ? qsTr("Remove “%1” from Favorites") : qsTr("Add “%1” to Favorites")).arg(folderMenu.root)
        key: "Ctrl D"
        onTriggered: folderMenu.files.setFavorite(folderMenu.rootPath, !folderMenu.favorite)
    }
    MenuRow { text: qsTr("Open a folder"); onTriggered: folderMenu.files.pick() }
}
