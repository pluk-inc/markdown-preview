#include "foldertree.h"

#include <QCollator>
#include <QDir>
#include <QFileInfo>

namespace {

bool isBelow(const QString &path, const QString &folder) {
    return path.startsWith(folder.endsWith('/') ? folder : folder + '/');
}

} // namespace

FolderTree::FolderTree(QObject *parent) : QAbstractListModel(parent) {
    m_settle.setSingleShot(true);
    m_settle.setInterval(150);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_settle, &QTimer::timeout, this, &FolderTree::update);
}

bool FolderTree::isMarkdown(const QString &path) {
    static const QSet<QString> suffixes{"md", "markdown", "mdown", "mkdn", "mkd", "mdx"};
    return suffixes.contains(QFileInfo(path).suffix().toLower());
}

int FolderTree::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : int(m_entries.size()); }

QHash<int, QByteArray> FolderTree::roleNames() const {
    return {{Name, "name"}, {Path, "path"}, {IsFolder, "folder"}, {IsOpen, "open"}, {Depth, "depth"}};
}

QVariant FolderTree::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_entries.size())
        return {};
    const Entry &entry = m_entries[index.row()];
    switch (role) {
    case Name: return entry.name;
    case Path: return entry.path;
    case IsFolder: return entry.folder;
    case IsOpen: return entry.open;
    case Depth: return entry.depth;
    default: return {};
    }
}

QVariantMap FolderTree::at(int row) const {
    if (row < 0 || row >= m_entries.size())
        return {};
    const Entry &entry = m_entries[row];
    return {{"path", entry.path}, {"folder", entry.folder}, {"open", entry.open}};
}

int FolderTree::parentRow(int row) const {
    if (row < 0 || row >= m_entries.size())
        return -1;
    const int depth = m_entries[row].depth;
    while (--row >= 0)
        if (m_entries[row].depth < depth)
            return row;
    return -1;
}

QString FolderTree::rootName() const {
    const QString name = QFileInfo(m_root).fileName();
    return name.isEmpty() ? m_root : name;
}

void FolderTree::setCurrent(const QString &path) {
    if (path == m_current)
        return;
    m_current = path;
    emit currentChanged();
    reveal();
}

void FolderTree::setActive(bool active) {
    if (active == m_active)
        return;
    m_active = active;
    emit activeChanged();
    if (active)
        reveal();
    else if (const QStringList watched = m_watcher.directories(); !watched.isEmpty())
        m_watcher.removePaths(watched);
}

void FolderTree::setRoot(const QString &root) {
    if (root == m_root)
        return;
    m_root = root;
    emit rootChanged();
}

void FolderTree::up() {
    const QString before = m_root, above = QFileInfo(m_root).path();
    if (m_root.isEmpty() || above == m_root)
        return;
    m_open.insert(before);
    setRoot(above);
    update();
}

void FolderTree::toggle(int row) {
    if (row < 0 || row >= m_entries.size() || !m_entries[row].folder)
        return;
    const QString path = m_entries[row].path;
    if (!m_open.remove(path))
        m_open.insert(path);
    update();
}

// Opens the folders on the way to the current file. The user can close them
// again: only another file, or showing the list again, opens them.
void FolderTree::reveal() {
    if (!m_active)
        return;
    if (!m_current.isEmpty()) {
        if (m_root.isEmpty() || !isBelow(m_current, m_root))
            setRoot(QFileInfo(m_current).path());
        for (QString folder = QFileInfo(m_current).path(); isBelow(folder, m_root); folder = QFileInfo(folder).path())
            m_open.insert(folder);
    }
    update();
}

void FolderTree::list(const QString &folder, int depth, QList<Entry> &entries) const {
    QFileInfoList found = QDir(folder).entryInfoList(QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot);
    found.removeIf([](const QFileInfo &info) { return !info.isDir() && !isMarkdown(info.fileName()); });
    QCollator order;
    order.setNumericMode(true);
    order.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(found.begin(), found.end(), [&](const QFileInfo &a, const QFileInfo &b) {
        return a.isDir() != b.isDir() ? a.isDir() : order.compare(a.fileName(), b.fileName()) < 0;
    });
    for (const QFileInfo &info : std::as_const(found)) {
        const bool open = info.isDir() && m_open.contains(info.filePath());
        entries.append({info.fileName(), info.filePath(), info.isDir(), open, depth});
        if (open)
            list(info.filePath(), depth + 1, entries);
    }
}

// Reads the open folders again and changes only the rows that differ, so the
// list keeps its place.
void FolderTree::update() {
    if (!m_active || m_root.isEmpty())
        return;
    QList<Entry> now;
    list(m_root, 0, now);

    // A folder that opens or closes is the same row with another arrow.
    const auto same = [](const Entry &a, const Entry &b) { return a.path == b.path && a.folder == b.folder && a.depth == b.depth; };
    qsizetype first = 0, last = 0;
    const qsizetype most = std::min(now.size(), m_entries.size());
    while (first < most && same(now[first], m_entries[first]))
        ++first;
    while (last < most - first && same(now[now.size() - 1 - last], m_entries[m_entries.size() - 1 - last]))
        ++last;
    if (const qsizetype gone = m_entries.size() - first - last; gone > 0) {
        beginRemoveRows({}, int(first), int(first + gone - 1));
        m_entries.remove(first, gone);
        endRemoveRows();
    }
    if (const qsizetype added = now.size() - first - last; added > 0) {
        beginInsertRows({}, int(first), int(first + added - 1));
        for (qsizetype i = 0; i < added; ++i)
            m_entries.insert(first + i, now[first + i]);
        endInsertRows();
    }
    for (qsizetype i = 0; i < now.size(); ++i) {
        if (m_entries[i] == now[i])
            continue;
        m_entries[i] = now[i];
        emit dataChanged(index(int(i)), index(int(i)));
    }

    QSet<QString> wanted{m_root};
    int row = -1;
    for (qsizetype i = 0; i < m_entries.size(); ++i) {
        if (m_entries[i].open)
            wanted.insert(m_entries[i].path);
        if (m_entries[i].path == m_current)
            row = int(i);
    }
    const QStringList watched = m_watcher.directories();
    for (const QString &path : watched)
        if (!wanted.remove(path))
            m_watcher.removePath(path);
    for (const QString &path : std::as_const(wanted))
        m_watcher.addPath(path);
    if (row != m_currentRow) {
        m_currentRow = row;
        emit currentRowChanged();
    }
}
