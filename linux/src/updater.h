#pragma once

#include <QFuture>
#include <QJsonArray>
#include <QLockFile>
#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVersionNumber>
#include <memory>
#include <optional>

class QNetworkAccessManager;
class QNetworkReply;
class QTemporaryDir;

class Updater : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool automatic READ automatic WRITE setAutomatic NOTIFY automaticChanged)
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY stateChanged)
    Q_PROPERTY(int percent READ percent NOTIFY stateChanged)

public:
    struct Release {
        QVersionNumber version;
        QUrl url;
        QByteArray sha256;
        qint64 size = 0;
    };

    explicit Updater(const QString &folder, const QString &file = {}, const QUrl &address = {}, QObject *parent = nullptr);
    ~Updater() override;

    bool available() const { return !m_folder.isEmpty(); }
    bool automatic() const { return m_automatic; }
    void setAutomatic(bool automatic);
    QString state() const { return m_state; }
    bool busy() const { return m_lock.isLocked(); }
    int percent() const { return m_percent; }

    void start();
    Q_INVOKABLE void look();
    Q_INVOKABLE void check(bool asked = true);
    Q_INVOKABLE void restartWith(const QStringList &paths) { m_restart = paths; }
    void finish();

    static QString ownFolder();
    static QString machine();
    static std::optional<Release> newest(const QJsonArray &releases, const QString &machine);

signals:
    void automaticChanged();
    void stateChanged();

private:
    void setState(const QString &state, int percent = 0);
    void end(const QString &state);
    void ask(bool asked);
    void answered(const QJsonArray &releases, bool asked);
    void download(const Release &release);
    void install(const Release &release);
    bool replaced() const;
    bool alone() const;
    std::unique_ptr<QTemporaryDir> swap(const QString &next) const;
    QString updates() const { return m_folder + "/.update"; }
    QString program() const { return m_folder + "/bin/markdown-preview"; }
    QVersionNumber ready() const;
    QNetworkReply *get(const QUrl &url, const QByteArray &accept);

    QString m_folder, m_file, m_running, m_state;
    QUrl m_address;
    QLockFile m_lock;
    QTimer m_hourly;
    QNetworkAccessManager *m_network = nullptr;
    QFuture<QString> m_unpacked;
    std::optional<QStringList> m_restart;
    bool m_automatic = true;
    int m_percent = 0;
};
