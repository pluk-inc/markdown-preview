#pragma once

#include <QByteArray>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>
#include <QUrl>

class FilePicker;

// The file that the window shows. It writes to it only when the reader saves,
// and never over a text of another program with no question.
class Backend : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    Q_PROPERTY(QString name READ name NOTIFY pathChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(bool editable READ editable NOTIFY pathChanged)
    Q_PROPERTY(bool unsaved READ unsaved NOTIFY stateChanged)
    Q_PROPERTY(bool changedOnDisk READ changedOnDisk NOTIFY stateChanged)
    Q_PROPERTY(bool leaving READ leaving NOTIFY stateChanged)

public:
    explicit Backend(FilePicker *picker = nullptr, QObject *parent = nullptr);

    QString path() const { return m_path; }
    QString name() const;
    QString error() const { return m_error; }

    bool editable() const { return m_editable; }
    bool unsaved() const { return m_unsaved; }
    bool changedOnDisk() const { return m_changedOnDisk; }
    bool leaving() const { return m_leaving; }

    Q_INVOKABLE void typed();
    Q_INVOKABLE void compare(const QByteArray &text);
    Q_INVOKABLE bool save(const QByteArray &text, bool replace = false);
    Q_INVOKABLE void takeFromDisk();
    Q_INVOKABLE bool mayClose();
    Q_INVOKABLE void saveAndLeave(const QByteArray &text, bool replace = false);
    Q_INVOKABLE void discardAndLeave();
    Q_INVOKABLE void stay();
    Q_INVOKABLE void refuseEdit();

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
    void stateChanged();
    void conflicted();
    void placeRequested(const QString &fragment);
    void closeRequested();

private:
    void setError(const QString &error);
    void setState(bool unsaved, bool changedOnDisk, bool leaving);
    bool show(const QString &path, const QString &fragment);
    QByteArray asSaved(const QByteArray &text) const;
    void leave();
    void watch();
    void check();

    FilePicker *m_picker;
    QString m_path, m_error;
    QByteArray m_text;
    bool m_editable = false, m_crlf = false;
    bool m_unsaved = false, m_changedOnDisk = false, m_leaving = false;
    QString m_nextPath, m_nextFragment;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};
