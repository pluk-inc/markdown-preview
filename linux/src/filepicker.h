#pragma once

#include <QObject>
#include <QUrl>

class FilePicker : public QObject {
    Q_OBJECT

public:
    using QObject::QObject;
    virtual void open(const QString &folder) = 0;
    virtual void openFolder(const QString &folder) = 0;

signals:
    void openSelected(const QUrl &url);
    void folderSelected(const QUrl &url);
    void failed(const QString &message);
};
