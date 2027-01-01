#pragma once

#include <QCoreApplication>
#include <QJsonArray>
#include <QVersionNumber>

class ReleaseNotes {
    Q_DECLARE_TR_FUNCTIONS(ReleaseNotes)

public:
    static bool holds(const QString &path);
    static QString write(const QJsonArray &releases, const QVersionNumber &after, const QVersionNumber &through);
    static QVersionNumber version(const QString &tag);
    static QString address(const QString &tag = {});

private:
    static QString folder();
    static QString page(const QJsonArray &releases, const QVersionNumber &after, const QVersionNumber &through);
};
