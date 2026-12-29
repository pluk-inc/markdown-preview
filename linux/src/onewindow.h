#pragma once

#include <QDBusConnection>
#include <QDBusContext>
#include <QObject>
#include <QUrl>
#include <functional>

class OneWindow : public QObject, protected QDBusContext {
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Application")

public:
    using Taker = std::function<bool(const QList<QUrl> &urls, const QString &token)>;
    OneWindow(const Taker &take, const QDBusConnection &bus, const QString &service = ownService(), QObject *parent = nullptr);

    static QString ownService();
    static bool handOver(const QList<QUrl> &urls, const QString &token, const QDBusConnection &bus, const QString &service = ownService());

    void claim();

public slots:
    Q_SCRIPTABLE void Open(const QStringList &uris, const QVariantMap &platformData);

private:
    void request(uint flags);

    Taker m_take;
    QDBusConnection m_bus;
    QString m_service;
};
