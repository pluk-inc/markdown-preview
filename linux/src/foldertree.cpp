#include "foldertree.h"

#include <QCollator>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>

#include "filepicker.h"
#include "folderplaces.h"

namespace {

bool isBelow(const QString &path, const QString &folder) { return FolderPlaces::isBelow(path, folder); }

QString nameOf(const QString &folder) {
    const QString name = QFileInfo(folder).fileName();
    return name.isEmpty() ? folder : name;
}

QString withTilde(const QString &path) {
    const QString home = QDir::homePath();
    return path == home || isBelow(path, home) ? '~' + path.mid(home.size()) : path;
}

}

FolderTree::FolderTree(FolderPlaces &places, FilePicker *picker, QObject *parent)
    : QAbstractListModel(parent), m_places(places), m_picker(picker) {
    m_settle.setSingleShot(true);
    m_settle.setInterval(150);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_settle, &QTimer::timeout, this, &FolderTree::update);
    connect(this, &FolderTree::rootChanged, this, &FolderTree::favoriteChanged);
    connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, &FolderTree::favoriteChanged);
    if (m_picker)
        connect(m_picker, &FilePicker::folderSelected, this, [this](const QUrl &url) { showFolder(url.toLocalFile()); });
    connect(&m_places, &FolderPlaces::favoritesChanged, this, [this] {
        emit favoriteChanged();
        if (m_current.isEmpty() || !isBelow(m_current, m_root) || rootFor(m_current) == m_root)
            return;
        setRoot(rootFor(m_current));
        reveal();
    });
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

QString FolderTree::rootName() const { return nameOf(m_root); }

void FolderTree::setCurrent(const QString &path) {
    if (path == m_current)
        return;
    m_current = path;
    const bool active = m_active;
    if (!path.isEmpty()) {
        setRoot(rootFor(path));
        m_places.visited(m_root, path);
    }
    emit currentChanged();
    if (active)
        reveal();
}

void FolderTree::setActive(bool active) {
    if (active == m_active)
        return;
    m_active = active;
    m_listed.clear();
    emit activeChanged();
    if (active)
        reveal();
    else if (const QStringList watched = m_watcher.directories(); !watched.isEmpty())
        m_watcher.removePaths(watched);
}

QString FolderTree::rootFor(const QString &path) const {
    const QString favorite = m_places.favoriteAbove(path);
    if (!m_root.isEmpty() && (favorite.isEmpty() ? isBelow(path, m_root) : favorite == m_root || isBelow(favorite, m_root)))
        return m_root;
    return favorite.isEmpty() ? QFileInfo(path).path() : favorite;
}

void FolderTree::showFolder(const QString &path) {
    const QFileInfo folder(QDir::cleanPath(path));
    if (path.isEmpty() || !folder.isDir())
        return;
    const bool active = m_active;
    setRoot(folder.absoluteFilePath());
    m_places.visited(m_root);
    emit folderRequested();
    if (active)
        reveal();
}

void FolderTree::pick() {
    if (m_picker)
        m_picker->openFolder(m_root);
}

bool FolderTree::isFavorite(const QString &folder) const { return m_places.isFavorite(folder); }

void FolderTree::setFavorite(const QString &folder, bool favorite) { m_places.setFavorite(folder, favorite); }

QVariantList FolderTree::places() const {
    constexpr int mostRecent = 5;
    const QStringList favorites = m_places.favorites();
    QStringList recent = m_places.recent();
    if (!m_root.isEmpty()) {
        recent.removeAll(m_root);
        recent.prepend(m_root);
    }
    recent.removeIf([&](const QString &folder) { return favorites.contains(folder); });
    recent = recent.mid(0, mostRecent);

    QHash<QString, int> uses;
    for (const QString &folder : favorites + recent)
        ++uses[nameOf(folder)];
    QVariantList rows;
    const auto add = [&](const QString &heading, const QStringList &folders) {
        if (folders.isEmpty())
            return;
        rows << QVariantMap{{"heading", true}, {"name", heading}};
        for (const QString &folder : folders) {
            const QString name = nameOf(folder);
            rows << QVariantMap{{"name", name}, {"path", folder}, {"inside", uses[name] > 1 ? withTilde(QFileInfo(folder).path()) : QString()}};
        }
    };
    add(tr("Favorites"), favorites);
    add(tr("Recent"), recent);
    return rows;
}

void FolderTree::setRoot(const QString &root) {
    if (root == m_root)
        return;
    m_root = root;
    emit rootChanged();
}

void FolderTree::toggle(int row) {
    if (row < 0 || row >= m_entries.size() || !m_entries[row].folder)
        return;
    const QString path = m_entries[row].path;
    if (!m_open.remove(path))
        m_open.insert(path);
    update();
}

void FolderTree::reveal() {
    if (!m_active)
        return;
    const qsizetype open = m_open.size();
    if (!m_current.isEmpty()) {
        for (QString folder = QFileInfo(m_current).path(); isBelow(folder, m_root); folder = QFileInfo(folder).path()) {
            m_open.insert(folder);
            if (folder == m_root)
                break;
        }
    }
    if (m_listed != m_root || m_open.size() != open || !findCurrent())
        update();
    emit revealed();
}

void FolderTree::list(const QString &folder, int depth, QList<Entry> &entries) const {
    const QLocale locale = QLocale().collation();
    QCollator order(locale.language() == QLocale::C ? QLocale(QLocale::English) : locale);
    order.setNumericMode(true);
    order.setCaseSensitivity(Qt::CaseInsensitive);
    std::vector<std::pair<QCollatorSortKey, QFileInfo>> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList(QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot))
        if (info.isDir() || isMarkdown(info.fileName()))
            found.emplace_back(order.sortKey(info.fileName()), info);
    std::sort(found.begin(), found.end(), [](const auto &a, const auto &b) {
        return a.second.isDir() != b.second.isDir() ? a.second.isDir() : a.first < b.first;
    });
    for (const auto &[key, info] : found) {
        const bool open = info.isDir() && m_open.contains(info.filePath());
        entries.append({info.fileName(), info.filePath(), info.isDir(), open, depth});
        if (open)
            list(info.filePath(), depth + 1, entries);
    }
}

void FolderTree::update() {
    if (!m_active || m_root.isEmpty())
        return;
    QList<Entry> now;
    list(m_root, 0, now);
    m_listed = m_root;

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
    for (const Entry &entry : std::as_const(m_entries))
        if (entry.open)
            wanted.insert(entry.path);
    const QStringList watched = m_watcher.directories();
    for (const QString &path : watched)
        if (!wanted.remove(path))
            m_watcher.removePath(path);
    for (const QString &path : std::as_const(wanted))
        m_watcher.addPath(path);
    findCurrent();
}

bool FolderTree::findCurrent() {
    const auto found = std::find_if(m_entries.cbegin(), m_entries.cend(), [&](const Entry &entry) { return entry.path == m_current; });
    const int row = found == m_entries.cend() ? -1 : int(found - m_entries.cbegin());
    if (row != m_currentRow) {
        m_currentRow = row;
        emit currentRowChanged();
    }
    return row >= 0 || m_current.isEmpty();
}
