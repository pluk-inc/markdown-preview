#include "tabs.h"

#include <QFileInfo>
#include <QHash>
#include <QScopeGuard>
#include <QThreadPool>
#include <algorithm>
#include <malloc.h>

#include "filepicker.h"

Tab::Tab(QObject *parent) : QObject(parent), m_backend(new Backend(this)), m_page(new MarkdownPage) {
    m_page->setParent(this);
    m_page->setObjectName("page");
    m_page->setVisible(false);
    connect(m_backend, &Backend::opened, m_page, &MarkdownPage::open);
    connect(m_backend, &Backend::changed, m_page, &MarkdownPage::reload);
    connect(m_backend, &Backend::placeRequested, m_page, &MarkdownPage::goToHeading);
    connect(m_backend, &Backend::pathChanged, m_page, [this] {
        m_page->setReleaseNotes(m_backend->holdsNotes());
        if (!m_backend->editable())
            m_page->setEditing(false);
    });
    m_settled.setSingleShot(true);
    m_settled.setInterval(250);
    connect(&m_settled, &QTimer::timeout, this, [this] { m_backend->compare(m_page->markdown()); });
    connect(m_page, &MarkdownPage::textChanged, this, [this] {
        m_backend->typed();
        m_settled.start();
    });
}

Tabs::Tabs(FilePicker *picker, QObject *parent) : QAbstractListModel(parent), m_picker(picker) {
    select(make(0));
    m_freed.setSingleShot(true);
    m_freed.setInterval(500);
#ifdef __GLIBC__
    connect(&m_freed, &QTimer::timeout, this, [] { QThreadPool::globalInstance()->start([] { malloc_trim(0); }); });
#endif
    if (m_picker) {
        connect(m_picker, &FilePicker::openSelected, this, [this](const QUrl &url) {
            if (m_tabs.contains(m_picksFor.data()) && !asks())
                select(m_picksFor);
            openUrl(url, Where::InFront);
        });
        connect(m_picker, &FilePicker::failed, this, [this](const QString &message) { m_current->backend()->setError(message); });
    }
}

int Tabs::rowCount(const QModelIndex &parent) const { return parent.isValid() ? 0 : count(); }

QHash<int, QByteArray> Tabs::roleNames() const {
    return {{Name, "name"}, {Folder, "folder"}, {Path, "path"}, {Unsaved, "unsaved"}};
}

QVariant Tabs::data(const QModelIndex &index, int role) const {
    const Tab *tab = at(index.row());
    if (!tab)
        return {};
    switch (role) {
    case Name: return tab->backend()->name();
    case Folder: return tab->folder;
    case Path: return tab->backend()->path();
    case Unsaved: return tab->backend()->unsaved();
    default: return {};
    }
}

Tab *Tabs::make(int index) {
    auto *tab = new Tab(this);
    if (m_current) {
        tab->page()->setZoom(m_current->page()->zoom());
        tab->page()->setSource(m_current->page()->source());
    }
    connect(tab->backend(), &Backend::pathChanged, this, [this, tab] {
        show(tab);
        nameFolders();
    });
    connect(tab->backend(), &Backend::stateChanged, this, [this, tab] {
        const QModelIndex row = this->index(int(m_tabs.indexOf(tab)));
        emit dataChanged(row, row, {Unsaved});
    });
    connect(tab->backend(), &Backend::closeRequested, this, [this, tab] { leave(tab); });
    connect(tab->backend(), &Backend::stayed, this, [this] {
        m_closesAll = false;
        m_givenUp.clear();
        emit stayed();
    });
    connect(tab->page(), &MarkdownPage::documentRequested, this, &Tabs::open);
    beginInsertRows({}, index, index);
    m_tabs.insert(index, tab);
    endInsertRows();
    emit countChanged();
    emit currentChanged();
    return tab;
}

void Tabs::add() {
    if (!asks())
        select(make(currentIndex() + 1));
}

void Tabs::select(Tab *tab) {
    if (tab == m_current)
        return;
    Tab *before = m_current;
    m_current = tab;
    tab->used = ++m_uses;
    emit currentChanged();
    if (before)
        show(before);
    show(tab);
}

void Tabs::show(Tab *tab) { tab->page()->setVisible(tab == m_current && !tab->backend()->path().isEmpty()); }

void Tabs::activate(int index) {
    if (Tab *tab = at(index); tab && !asks())
        select(tab);
}

void Tabs::step(int by) { activate((currentIndex() + by + count()) % count()); }

void Tabs::move(int from, int to) {
    if (from == to || !at(from) || !at(to))
        return;
    beginMoveRows({}, from, from, {}, to > from ? to + 1 : to);
    m_tabs.move(from, to);
    endMoveRows();
    emit currentChanged();
}

Tab *Tabs::find(const QString &path) const {
    const auto place = [](const QString &file) {
        const QFileInfo info(file);
        return info.exists() ? info.canonicalFilePath() : info.absoluteFilePath();
    };
    const QString wanted = place(path);
    for (Tab *tab : m_tabs)
        if (!tab->backend()->path().isEmpty() && place(tab->backend()->path()) == wanted)
            return tab;
    return nullptr;
}

QStringList Tabs::pathsToReopen(const QString &front) const {
    QStringList paths;
    for (const Tab *tab : m_tabs)
        if (const QString path = tab->backend()->path(); !path.isEmpty())
            path == front ? paths.prepend(path) : paths.append(path);
    return paths;
}

Tab *Tabs::recent(const Tab *besides) const {
    Tab *found = nullptr;
    for (Tab *tab : m_tabs)
        if (tab != besides && (!found || tab->used > found->used))
            found = tab;
    return found;
}

void Tabs::open(const QString &path, const QString &fragment, bool newTab) { go(path, fragment, newTab ? Where::Behind : Where::Here); }

void Tabs::openInFront(const QString &path) { go(path, {}, Where::InFront); }

void Tabs::go(const QString &path, const QString &fragment, Where where) {
    if (asks())
        return;
    if (where != Where::Behind)
        m_replaced.reset();
    const bool empty = m_current->backend()->path().isEmpty();
    if (Tab *there = find(path)) {
        if (!fragment.isEmpty())
            there->page()->goToHeading(fragment);
        if (where == Where::Behind || there == m_current)
            return;
        Tab *before = m_current;
        select(there);
        if (empty)
            drop(before);
        return;
    }
    if (empty || (where == Where::Here && !m_current->backend()->unsaved()))
        replace(path, fragment);
    else
        openNew(path, fragment, currentIndex() + 1, where != Where::Behind);
}

void Tabs::replace(const QString &path, const QString &fragment) {
    const Replaced before{m_current, m_current->backend()->path(), m_current->page()->spot()};
    const QString wanted = QFileInfo(path).absoluteFilePath();
    m_current->backend()->open(path, fragment);
    if (!before.path.isEmpty() && before.path != wanted && m_current->backend()->path() == wanted)
        m_replaced = before;
}

void Tabs::keep(const QString &path) {
    const auto last = std::exchange(m_replaced, {});
    if (!last || last->tab != m_current || m_current->backend()->path() != path || find(last->path) || asks())
        return;
    if (Tab *tab = openNew(last->path, {}, currentIndex(), false))
        tab->page()->startAt(last->spot);
}

Tab *Tabs::openNew(const QString &path, const QString &fragment, int index, bool inFront) {
    Tab *tab = make(index);
    tab->backend()->open(path, fragment);
    if (tab->backend()->path().isEmpty()) {
        m_current->backend()->setError(tab->backend()->error());
        drop(tab);
        return nullptr;
    }
    if (inFront)
        select(tab);
    return tab;
}

void Tabs::openUrl(const QUrl &url, Where where) {
    if (!url.isLocalFile())
        m_current->backend()->setError(tr("Only files on this computer can be opened"));
    else
        go(url.toLocalFile(), {}, where);
}

void Tabs::openUrls(const QList<QUrl> &opened) {
    if (opened.isEmpty() || asks())
        return;
    QString failed;
    m_current->backend()->setError({});
    QList<QUrl> urls = opened;
    const auto folders = std::stable_partition(urls.begin(), urls.end(), [](const QUrl &url) { return !QFileInfo(url.toLocalFile()).isDir(); });
    const QList<QUrl> shown(folders, urls.end());
    urls.erase(folders, urls.end());
    const auto showFolders = qScopeGuard([&] {
        for (const QUrl &folder : shown)
            emit folderRequested(folder.toLocalFile());
    });
    if (urls.isEmpty())
        return;
    const auto next = [&](const QUrl &url, Where where) {
        openUrl(url, where);
        if (failed.isEmpty())
            failed = m_current->backend()->error();
    };
    qsizetype first = 0;
    do
        next(urls.value(first), Where::InFront);
    while (++first < urls.size() && m_current->backend()->path().isEmpty());
    for (qsizetype i = urls.size() - 1; i >= first; --i)
        next(urls[i], Where::Behind);
    if (!failed.isEmpty())
        m_current->backend()->setError(failed);
}

void Tabs::pick() {
    if (!m_picker)
        return;
    m_picksFor = m_current;
    const Tab *from = m_current->backend()->path().isEmpty() ? recent(m_current) : m_current;
    const QString path = from ? from->backend()->path() : QString();
    m_picker->open(path.isEmpty() ? QString() : QFileInfo(path).absolutePath());
}

void Tabs::close(int index) {
    Tab *tab = at(index);
    if (!tab || asks())
        return;
    if (count() == 1) {
        emit closeRequested();
        return;
    }
    if (tab->backend()->unsaved())
        select(tab);
    if (tab->backend()->mayClose())
        drop(tab);
}

bool Tabs::mayClose() {
    if (asks())
        return false;
    m_closesAll = true;
    for (Tab *tab : std::as_const(m_tabs)) {
        if (!tab->backend()->unsaved() || m_givenUp.contains(tab))
            continue;
        select(tab);
        tab->backend()->mayClose();
        return false;
    }
    return true;
}

void Tabs::leave(Tab *tab) {
    if (!m_closesAll) {
        drop(tab);
        return;
    }
    m_givenUp << tab;
    emit closeRequested();
}

void Tabs::drop(Tab *tab) {
    if (tab == m_current)
        select(recent(tab));
    const int index = int(m_tabs.indexOf(tab));
    if (const QString path = tab->backend()->path(); !path.isEmpty())
        m_closed.append({path, index});
    beginRemoveRows({}, index, index);
    m_tabs.removeAt(index);
    endRemoveRows();
    emit countChanged();
    emit currentChanged();
    nameFolders();
    tab->disconnect(this);
    tab->deleteLater();
    m_freed.start();
}

void Tabs::reopen() {
    if (m_closed.isEmpty() || asks())
        return;
    const Closed last = m_closed.takeLast();
    if (find(last.path) || m_current->backend()->path().isEmpty())
        open(last.path);
    else
        openNew(last.path, {}, std::min(last.index, count()), true);
}

void Tabs::nameFolders() {
    QHash<QString, QList<Tab *>> same;
    for (Tab *tab : std::as_const(m_tabs)) {
        tab->folder.clear();
        if (const QString name = tab->backend()->name(); !name.isEmpty())
            same[name] << tab;
    }
    for (const QList<Tab *> &tabs : std::as_const(same)) {
        for (int parts = 1; tabs.size() > 1; ++parts) {
            QSet<QString> seen;
            bool whole = true;
            for (Tab *tab : tabs) {
                const QString folder = QFileInfo(tab->backend()->path()).path();
                tab->folder = folder.section('/', -parts);
                whole = whole && tab->folder == folder;
                seen << tab->folder;
            }
            if (whole || seen.size() == tabs.size())
                break;
        }
    }
    emit dataChanged(index(0), index(count() - 1));
}
