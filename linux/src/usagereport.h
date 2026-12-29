#pragma once

#include <QObject>
#include <QTimer>
#include <QUrl>
#include <functional>

class QNetworkAccessManager;
class QSettings;

// Counts the installations in use, as `UsageAnalyticsReporter` does on the Mac:
// at most one event for an installation in a UTC day, with nothing of the
// documents in it. A build with no token sends nothing.
class UsageReport : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)

public:
    struct System {
        QString distribution, distributionVersion, kernel, desktop, displayServer, qt, package, architecture, region, language;
        bool omarchy = false;

        static System here();
    };

    explicit UsageReport(const QString &token = builtInToken(), const QString &file = {}, const QUrl &address = {}, QObject *parent = nullptr);

    bool available() const { return m_available; }
    bool enabled() const;
    void setEnabled(bool enabled);
    void appBecameActive();
    void report(qint64 day = today());

    static QString builtInToken();
    static qint64 today();
    static QByteArray event(const QString &token, const QString &installation, const QString &appVersion, const System &system);
    static QPair<QString, QString> distribution(const QByteArray &osRelease);
    static QString kernel(const QString &version);
    static QString languageWithoutRegion(const QString &locale);

signals:
    void enabledChanged();

private:
    bool change(const std::function<void(QSettings &)> &edit) const;

    QString m_token, m_file;
    QUrl m_address;
    bool m_available = false;
    qint64 m_day = -1;
    QTimer m_soon;
    QNetworkAccessManager *m_network = nullptr;
};
