#pragma once

#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QSet>
#include <QTimer>

class FilePicker;
class FolderPlaces;

class FolderTree : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString root READ root NOTIFY rootChanged)
    Q_PROPERTY(QString rootName READ rootName NOTIFY rootChanged)
    Q_PROPERTY(bool favorite READ favorite NOTIFY favoriteChanged)
    Q_PROPERTY(QString current READ current WRITE setCurrent NOTIFY currentChanged)
    Q_PROPERTY(int currentRow READ currentRow NOTIFY currentRowChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    explicit FolderTree(FolderPlaces &places, FilePicker *picker = nullptr, QObject *parent = nullptr);

    enum Role { Name = Qt::UserRole + 1, Path, IsFolder, IsOpen, Depth };
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString root() const { return m_root; }
    QString rootName() const;
    bool favorite() const { return isFavorite(m_root); }
    QString current() const { return m_current; }
    void setCurrent(const QString &path);
    int currentRow() const { return m_currentRow; }
    bool active() const { return m_active; }
    void setActive(bool active);

    Q_INVOKABLE void toggle(int row);
    Q_INVOKABLE int parentRow(int row) const;
    Q_INVOKABLE QVariantMap at(int row) const;

    Q_INVOKABLE void showFolder(const QString &path);
    Q_INVOKABLE void pick();
    Q_INVOKABLE QVariantList places() const;
    Q_INVOKABLE bool isFavorite(const QString &folder) const;
    Q_INVOKABLE void setFavorite(const QString &folder, bool favorite);

    static bool isMarkdown(const QString &path);

signals:
    void rootChanged();
    void favoriteChanged();
    void folderRequested();
    void currentChanged();
    void currentRowChanged();
    void revealed();
    void activeChanged();

private:
    struct Entry {
        QString name, path;
        bool folder = false, open = false;
        int depth = 0;
        bool operator==(const Entry &other) const { return path == other.path && folder == other.folder && open == other.open && depth == other.depth; }
    };
    QString rootFor(const QString &path) const;
    void setRoot(const QString &root);
    void reveal();
    void list(const QString &folder, int depth, QList<Entry> &entries) const;
    void update();
    bool findCurrent();

    FolderPlaces &m_places;
    FilePicker *m_picker;
    QString m_root, m_current, m_listed;
    QSet<QString> m_open;
    QList<Entry> m_entries;
    int m_currentRow = -1;
    bool m_active = false;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};
