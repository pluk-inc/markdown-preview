#pragma once

#include <QByteArray>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QUrl>

class FilePicker;

// The file that the window shows. It never writes to it.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QString name READ name NOTIFY pathChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)

public:
    explicit Backend(FilePicker *picker = nullptr, QObject *parent = nullptr);

    QString path() const { return m_path; }
    QString name() const;
    QString error() const { return m_error; }

    Q_INVOKABLE void open(const QString &path, const QString &fragment = {});
    Q_INVOKABLE void openUrl(const QUrl &url);
    Q_INVOKABLE void pick();
    Q_INVOKABLE void dismissError() { setError({}); }

signals:
    void pathChanged();
    void errorChanged();
    void opened(const QByteArray &markdown, const QString &folder, const QString &fragment);
    // The file has another text now, saved by another program.
    void changed(const QByteArray &markdown);

private:
    void setError(const QString &error);
    void watch();
    void check();

    FilePicker *m_picker;
    QString m_path, m_error;
    QByteArray m_text;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};
