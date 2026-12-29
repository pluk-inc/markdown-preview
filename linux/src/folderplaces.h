#pragma once

#include <QObject>
#include <QStringList>
#include <functional>

class QSettings;

class FolderPlaces : public QObject {
    Q_OBJECT

public:
    explicit FolderPlaces(const QString &file = {}, QObject *parent = nullptr);

    QStringList favorites() const;
    QStringList recent() const;
    bool isFavorite(const QString &folder) const;
    void setFavorite(const QString &folder, bool favorite);
    QString favoriteAbove(const QString &path) const;
    void visited(const QString &folder, const QString &file = {});
    QString lastFavorite() const;
    QString lastFile(const QString &folder) const;

    static bool isBelow(const QString &path, const QString &folder);

signals:
    void favoritesChanged();

private:
    QStringList stored(const char *key) const;
    void change(const std::function<void(QSettings &)> &edit) const;

    QString m_file;
};
