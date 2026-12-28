#include "folderplaces.h"

#include <QDir>
#include <QFileInfo>
#include <QLockFile>
#include <QSettings>
#include <QStandardPaths>

namespace {

constexpr int mostFolders = 8, mostFiles = 20;

QStringList existing(QStringList folders) {
    folders.removeIf([](const QString &folder) { return !QFileInfo(folder).isDir(); });
    return folders;
}

void putFirst(QSettings &settings, const char *key, const QString &path, int most) {
    QStringList without = settings.value("favorites").toStringList();
    QStringList paths = settings.value(key).toStringList();
    if (!paths.isEmpty() && paths.constFirst() == path)
        return;
    paths.removeAll(path);
    paths.prepend(path);
    QStringList kept;
    for (const QString &each : std::as_const(paths)) {
        const bool latest = without.removeIf([&](const QString &folder) { return each == folder || FolderPlaces::isBelow(each, folder); }) > 0;
        if (kept.size() < most || latest)
            kept << each;
    }
    settings.setValue(key, kept);
}

}

FolderPlaces::FolderPlaces(const QString &file, QObject *parent)
    : QObject(parent),
      m_file(file.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/markdown-preview/folders.conf" : file) {}

QStringList FolderPlaces::stored(const char *key) const { return QSettings(m_file, QSettings::IniFormat).value(key).toStringList(); }

QStringList FolderPlaces::favorites() const { return existing(stored("favorites")); }

QStringList FolderPlaces::recent() const { return existing(stored("recent")).mid(0, mostFolders); }

bool FolderPlaces::isFavorite(const QString &folder) const { return stored("favorites").contains(folder); }

void FolderPlaces::setFavorite(const QString &folder, bool favorite) {
    if (folder.isEmpty() || favorite == isFavorite(folder))
        return;
    {
        const auto lock = change();
        QSettings settings(m_file, QSettings::IniFormat);
        QStringList favorites = settings.value("favorites").toStringList();
        favorites.removeAll(folder);
        if (favorite)
            favorites << folder;
        settings.setValue("favorites", favorites);
    }
    emit favoritesChanged();
}

QString FolderPlaces::favoriteAbove(const QString &path) const {
    QString outermost;
    for (const QString &folder : stored("favorites"))
        if ((folder == path || isBelow(path, folder)) && (outermost.isEmpty() || folder.size() < outermost.size()) && QFileInfo(folder).isDir())
            outermost = folder;
    return outermost;
}

std::unique_ptr<QLockFile> FolderPlaces::change() const {
    QDir().mkpath(QFileInfo(m_file).path());
    auto lock = std::make_unique<QLockFile>(m_file + ".change");
    lock->tryLock(500);
    return lock;
}

void FolderPlaces::visited(const QString &folder, const QString &file) {
    const auto lock = change();
    QSettings settings(m_file, QSettings::IniFormat);
    putFirst(settings, "recent", folder, mostFolders);
    if (!file.isEmpty())
        putFirst(settings, "files", file, mostFiles);
}

QString FolderPlaces::lastFavorite() const {
    const QStringList all = favorites();
    if (all.isEmpty())
        return {};
    for (const QString &folder : stored("recent"))
        if (all.contains(folder))
            return favoriteAbove(folder);
    return favoriteAbove(all.constFirst());
}

QString FolderPlaces::lastFile(const QString &folder) const {
    for (const QString &file : stored("files"))
        if (isBelow(file, folder) && QFileInfo(file).isFile())
            return file;
    return {};
}

bool FolderPlaces::isBelow(const QString &path, const QString &folder) {
    return path.startsWith(folder.endsWith('/') ? folder : folder + '/');
}
