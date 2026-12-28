#pragma once

#include <QObject>
#include <QProcess>

class DefaultApp : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool available READ available NOTIFY changed)

public:
    explicit DefaultApp(const QString &tool = {}, const QString &entry = {}, QObject *parent = nullptr);

    bool available() const { return m_state == Another; }
    Q_INVOKABLE void look();
    Q_INVOKABLE void take();

signals:
    void changed();
    void looked(bool available);
    void failed();

private:
    enum State { Unknown, Another, This };
    void answered(bool worked);

    QString m_tool, m_entry;
    QProcess m_process;
    State m_state = Unknown;
    bool m_takes = false, m_takesNext = false;
};
