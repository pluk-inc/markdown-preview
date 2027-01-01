#pragma once

#include <QFuture>
#include <QJsonArray>
#include <QLockFile>
#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QUrl>
#include <QVersionNumber>
#include <functional>
#include <memory>
#include <optional>

class QJsonDocument;
class QNetworkAccessManager;
class QNetworkReply;
class QTemporaryDir;

class Updater : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool automatic READ automatic WRITE setAutomatic NOTIFY automaticChanged)
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString detail READ detail NOTIFY stateChanged)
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
    QString state() const;
    QString detail() const;
    int percent() const { return m_percent; }

    void start();
    Q_INVOKABLE void look();
    Q_INVOKABLE void check(bool asked = true);
    Q_INVOKABLE void download();
    Q_INVOKABLE void close();
    Q_INVOKABLE void readNotes();
    Q_INVOKABLE void restartWith(const QStringList &paths) { m_restart = paths; }
    void finish();

    static QString ownFolder();
    static QString machine();
    static std::optional<Release> newest(const QJsonArray &releases, const QString &machine);

signals:
    void automaticChanged();
    void stateChanged();
    void notesRead(const QUrl &notes);

private:
    void setState(const QString &state, int percent = 0);
    void end(const QString &state);
    void ask(int page, const std::function<void(const QJsonDocument &)> &use);
    void askNotes(const QVersionNumber &before, int page, const QJsonArray &newer);
    void answered(const QJsonArray &releases);
    void download(const Release &release);
    void install(const Release &release);
    bool busy() const { return m_lock.isLocked(); }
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
    std::optional<Release> m_offer;
    QVersionNumber m_before;
    QPointer<QNetworkReply> m_reply;
    QFuture<QString> m_unpacked;
    std::optional<QStringList> m_restart;
    QVersionNumber m_closedAt;
    bool m_automatic = true, m_asked = false, m_closed = false;
    int m_percent = 0;
};
