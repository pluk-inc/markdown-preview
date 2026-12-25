#pragma once

#include <QAbstractListModel>
#include <QFileSystemWatcher>
#include <QSet>
#include <QTimer>

// The folders and the Markdown files below a folder, as the rows of a list. It
// reads a folder when that opens, and follows its changes. Nothing is read
// before the list shows (`active`).
class FolderTree : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(QString root READ root NOTIFY rootChanged)
    Q_PROPERTY(QString rootName READ rootName NOTIFY rootChanged)
    // The file that the window shows. The root stays when the file is below it.
    Q_PROPERTY(QString current READ current WRITE setCurrent NOTIFY currentChanged)
    // Its row, or -1.
    Q_PROPERTY(int currentRow READ currentRow NOTIFY currentRowChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)

public:
    explicit FolderTree(QObject *parent = nullptr);

    enum Role { Name = Qt::UserRole + 1, Path, IsFolder, IsOpen, Depth };
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    QString root() const { return m_root; }
    QString rootName() const;
    QString current() const { return m_current; }
    void setCurrent(const QString &path);
    int currentRow() const { return m_currentRow; }
    bool active() const { return m_active; }
    void setActive(bool active);

    Q_INVOKABLE void toggle(int row);
    // Shows the folder that the root is in.
    Q_INVOKABLE void up();
    // The row of the folder that a row is in, or -1.
    Q_INVOKABLE int parentRow(int row) const;
    Q_INVOKABLE QVariantMap at(int row) const;

    static bool isMarkdown(const QString &path);

signals:
    void rootChanged();
    void currentChanged();
    void currentRowChanged();
    void activeChanged();

private:
    struct Entry {
        QString name, path;
        bool folder = false, open = false;
        int depth = 0;
        bool operator==(const Entry &other) const { return path == other.path && folder == other.folder && open == other.open && depth == other.depth; }
    };
    void setRoot(const QString &root);
    void reveal();
    void list(const QString &folder, int depth, QList<Entry> &entries) const;
    void update();

    QString m_root, m_current;
    QSet<QString> m_open;
    QList<Entry> m_entries;
    int m_currentRow = -1;
    bool m_active = false;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};
