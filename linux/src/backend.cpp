#include "backend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QSaveFile>

#include "filepicker.h"

namespace {

constexpr qint64 mostBytes = 64 * 1024 * 1024;

QByteArray readText(QFile &file, bool &exact) {
    const QByteArray bytes = file.readAll();
    exact = bytes.isValidUtf8();
    return exact ? bytes : QString::fromUtf8(bytes).toUtf8();
}

}

Backend::Backend(FilePicker *picker, QObject *parent) : QObject(parent), m_picker(picker) {
    m_settle.setSingleShot(true);
    m_settle.setInterval(60);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_settle, &QTimer::timeout, this, &Backend::check);
    if (m_picker) {
        connect(m_picker, &FilePicker::openSelected, this, &Backend::openUrl);
        connect(m_picker, &FilePicker::failed, this, &Backend::setError);
    }
}

QString Backend::name() const { return QFileInfo(m_path).fileName(); }

void Backend::open(const QString &path, const QString &fragment) {
    if (!m_unsaved) {
        show(path, fragment);
        return;
    }
    if (QFileInfo(path).absoluteFilePath() == m_path) {
        emit placeRequested(fragment);
        return;
    }
    m_nextPath = path;
    m_nextFragment = fragment;
    setState(true, m_changedOnDisk, true);
    emit leaveRequested();
}

bool Backend::show(const QString &path, const QString &fragment) {
    const QFileInfo info(path);
    QFile file(info.absoluteFilePath());
    if (info.isDir() || !file.open(QIODevice::ReadOnly)) {
        setError(tr("Could not open %1").arg(info.fileName()));
        return false;
    }
    if (file.size() > mostBytes) {
        setError(tr("%1 is too large to show").arg(info.fileName()));
        return false;
    }
    m_text = readText(file, m_editable);
    m_path = info.absoluteFilePath();
    setError({});
    setState(false, false, false);
    watch();
    emit pathChanged();
    emit opened(m_text, info.absolutePath(), fragment);
    return true;
}

void Backend::setState(bool unsaved, bool changedOnDisk, bool leaving) {
    if (unsaved == m_unsaved && changedOnDisk == m_changedOnDisk && leaving == m_leaving)
        return;
    m_unsaved = unsaved;
    m_changedOnDisk = changedOnDisk;
    m_leaving = leaving;
    emit stateChanged();
}

QByteArray Backend::asSaved(const QByteArray &text) const {
    const qsizetype breaks = m_text.count('\n');
    if (breaks == 0 || m_text.count("\r\n") != breaks || text.count("\r\n") == text.count('\n'))
        return text;
    QByteArray lines = text;
    return lines.replace("\r\n", "\n").replace('\n', "\r\n");
}

void Backend::typed() { setState(true, m_changedOnDisk, m_leaving); }

void Backend::compare(const QByteArray &text) {
    if (m_unsaved && !m_changedOnDisk && asSaved(text) == m_text)
        setState(false, false, m_leaving);
}

bool Backend::save(const QByteArray &text, bool replace) {
    if (m_path.isEmpty() || !m_editable)
        return false;
    const QByteArray bytes = asSaved(text);
    QSaveFile file(m_path);
    file.setDirectWriteFallback(false);
    const bool written = file.open(QIODevice::WriteOnly) && file.write(bytes) == bytes.size() && file.flush();
    if (QFile now(m_path); !replace && now.exists()) {
        if (!now.open(QIODevice::ReadOnly)) {
            setError(tr("Could not save %1: %2").arg(name(), now.errorString()));
            return false;
        }
        const QByteArray there = now.readAll();
        if (there != m_text && there != bytes) {
            setState(m_unsaved, true, m_leaving);
            emit conflicted();
            return false;
        }
    }
    if (!written || !file.commit()) {
        setError(tr("Could not save %1: %2").arg(name(), file.errorString()));
        return false;
    }
    m_text = bytes;
    setError({});
    setState(false, false, m_leaving);
    watch();
    return true;
}

void Backend::takeFromDisk() {
    QFile file(m_path);
    if (file.size() > mostBytes || !file.open(QIODevice::ReadOnly)) {
        setError(tr("Could not open %1").arg(name()));
        return;
    }
    m_text = readText(file, m_editable);
    setState(false, false, false);
    emit pathChanged();
    emit changed(m_text);
}

bool Backend::mayClose() {
    if (!m_unsaved)
        return true;
    m_nextPath.clear();
    setState(true, m_changedOnDisk, true);
    emit leaveRequested();
    return false;
}

void Backend::saveAndLeave(const QByteArray &text, bool replace) {
    if (save(text, replace))
        discardAndLeave();
}

void Backend::stay() { setState(m_unsaved, m_changedOnDisk, false); }

void Backend::discardAndLeave() {
    if (m_nextPath.isEmpty()) {
        setState(false, false, false);
        emit closeRequested();
    } else if (!show(m_nextPath, m_nextFragment)) {
        stay();
    }
}

void Backend::refuseEdit() { setError(tr("%1 is not UTF-8 text, so it cannot be edited here").arg(name())); }

void Backend::openUrl(const QUrl &url) {
    if (url.isLocalFile())
        open(url.toLocalFile());
    else
        setError(tr("Only files on this computer can be opened"));
}

void Backend::pick() {
    if (m_picker)
        m_picker->open(m_path.isEmpty() ? QString() : QFileInfo(m_path).absolutePath());
}

void Backend::setError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit errorChanged();
}

void Backend::watch() {
    const QStringList before = m_watcher.files() + m_watcher.directories();
    QStringList wanted{m_path, QFileInfo(m_path).absolutePath()};
    QFileInfo link(m_path);
    for (int i = 0; i < 8 && link.isSymLink(); ++i) {
        link.setFile(link.symLinkTarget());
        wanted << link.absolutePath();
    }
    for (const QString &path : before)
        if (!wanted.contains(path))
            m_watcher.removePath(path);
    for (const QString &path : wanted)
        if (!before.contains(path) && QFileInfo::exists(path))
            m_watcher.addPath(path);
}

void Backend::check() {
    if (m_path.isEmpty())
        return;
    watch();
    QFile file(m_path);
    if (file.size() > mostBytes || !file.open(QIODevice::ReadOnly))
        return;
    bool exact = false;
    const QByteArray text = readText(file, exact);
    if (text == m_text) {
        setState(m_unsaved, false, m_leaving);
        if (!m_unsaved && exact != m_editable) {
            m_editable = exact;
            emit pathChanged();
        }
        return;
    }
    if (m_unsaved) {
        setState(true, true, m_leaving);
        return;
    }
    m_text = text;
    if (exact != m_editable) {
        m_editable = exact;
        emit pathChanged();
    }
    emit changed(m_text);
}
