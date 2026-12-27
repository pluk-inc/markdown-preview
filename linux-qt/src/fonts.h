#pragma once

#include <QDBusVariant>
#include <QFileSystemWatcher>
#include <QObject>
#include <QTimer>

class Fonts : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString controls READ controls NOTIFY changed)
    Q_PROPERTY(QString document READ document NOTIFY changed)
    Q_PROPERTY(QString code READ code NOTIFY changed)

public:
    explicit Fonts(const QString &fontconfigFile = {}, QObject *parent = nullptr);

    QString controls() const { return m_controls; }
    QString document() const { return m_document; }
    QString code() const { return m_code; }

    static QString family(const QString &name);

signals:
    void changed();

private slots:
    void settingChanged(const QString &group, const QString &key, const QDBusVariant &value);

private:
    void setFont(const QString &key, const QString &name);
    void readCode(bool again);
    void watch();

    QString m_controls, m_document, m_code;
    QString m_file;
    bool m_ownFile;
    QFileSystemWatcher m_watcher;
    QTimer m_settle;
};
