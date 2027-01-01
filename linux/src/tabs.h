#pragma once

#include <QAbstractListModel>
#include <QPointer>
#include <QTimer>
#include <QUrl>
#include <optional>

#include "backend.h"
#include "markdownpage.h"

class FilePicker;

class Tab : public QObject {
    Q_OBJECT
    Q_PROPERTY(Backend *backend READ backend CONSTANT)
    Q_PROPERTY(MarkdownPage *page READ page CONSTANT)

public:
    explicit Tab(QObject *parent = nullptr);
    Backend *backend() const { return m_backend; }
    MarkdownPage *page() const { return m_page; }

    QString folder;
    quint64 used = 0;

private:
    Backend *m_backend;
    MarkdownPage *m_page;
    QTimer m_settled;
};

class Tabs : public QAbstractListModel {
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(Tab *current READ current NOTIFY currentChanged)
    Q_PROPERTY(int currentIndex READ currentIndex NOTIFY currentChanged)

public:
    explicit Tabs(FilePicker *picker = nullptr, QObject *parent = nullptr);

    enum Role { Name = Qt::UserRole + 1, Folder, Path, Unsaved };
    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return int(m_tabs.size()); }
    Tab *current() const { return m_current; }
    int currentIndex() const { return int(m_tabs.indexOf(m_current)); }
    Tab *at(int index) const { return m_tabs.value(index); }

    Q_INVOKABLE QStringList pathsToReopen(const QString &front) const;
    bool asks() const { return m_current->backend()->leaving(); }
    Q_INVOKABLE void open(const QString &path, const QString &fragment = {}, bool newTab = false);
    Q_INVOKABLE void openInFront(const QString &path);
    Q_INVOKABLE void keep(const QString &path);
    Q_INVOKABLE void openUrls(const QList<QUrl> &urls);
    Q_INVOKABLE void pick();
    Q_INVOKABLE void add();
    Q_INVOKABLE void activate(int index);
    Q_INVOKABLE void step(int by);
    Q_INVOKABLE void move(int from, int to);
    Q_INVOKABLE void close(int index);
    Q_INVOKABLE void reopen();
    Q_INVOKABLE bool mayClose();

signals:
    void countChanged();
    void currentChanged();
    void closeRequested();
    void stayed();
    void folderRequested(const QString &path);

private:
    struct Closed {
        QString path;
        int index;
    };
    Tab *make(int index);
    enum class Where { Here, Behind, InFront };
    struct Replaced {
        Tab *tab;
        QString path;
        MarkdownPage::Spot spot;
    };
    Tab *openNew(const QString &path, const QString &fragment, int index, bool inFront);
    void go(const QString &path, const QString &fragment, Where where);
    void replace(const QString &path, const QString &fragment);
    void openUrl(const QUrl &url, Where where);
    void select(Tab *tab);
    void drop(Tab *tab);
    void leave(Tab *tab);
    void show(Tab *tab);
    void nameFolders();
    Tab *find(const QString &path) const;
    Tab *recent(const Tab *besides) const;

    FilePicker *m_picker;
    QList<Tab *> m_tabs;
    Tab *m_current = nullptr;
    QPointer<Tab> m_picksFor;
    std::optional<Replaced> m_replaced;
    QList<Closed> m_closed;
    QTimer m_freed;
    QList<Tab *> m_givenUp;
    bool m_closesAll = false;
    quint64 m_uses = 0;
};
