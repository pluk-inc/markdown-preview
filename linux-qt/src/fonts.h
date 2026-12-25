#pragma once

#include <QDBusVariant>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>

// The fonts of the page, as the desktop has them, live: its document font,
// and for code the monospace font that `omarchy font set` picks.
class Fonts : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString document READ document NOTIFY changed)
    Q_PROPERTY(QString code READ code NOTIFY changed)

public:
    // Tests pass a fontconfig file of their own, and then no desktop is asked.
    explicit Fonts(const QString &fontconfigFile = {}, QObject *parent = nullptr);

    QString document() const { return m_document; }
    QString code() const { return m_code; }

    // The family in a font name of the desktop: "Adwaita Sans Bold 12".
    static QString family(const QString &name);

signals:
    void changed();

private slots:
    void settingChanged(const QString &group, const QString &key, const QDBusVariant &value);

private:
    void setDocument(const QString &name);
    void readCode(bool again);
    void watch();

    QString m_document, m_code;
    QString m_file;
    bool m_ownFile;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};
