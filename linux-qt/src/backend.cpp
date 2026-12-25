#include "backend.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStringDecoder>

#include "filepicker.h"

namespace {

constexpr qint64 mostBytes = 64 * 1024 * 1024;

// The text as valid UTF-8, which the Markdown core needs.
QByteArray readText(QFile &file) {
    QByteArray bytes = file.readAll();
    QStringDecoder decoder(QStringDecoder::Utf8);
    const QString text = decoder(bytes);
    return decoder.hasError() ? text.toUtf8() : bytes;
}

} // namespace

Backend::Backend(FilePicker *picker, QObject *parent) : QObject(parent), m_picker(picker) {
    // An editor can write a file in steps, so read it once it has settled.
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
    const QFileInfo info(path);
    QFile file(info.absoluteFilePath());
    if (info.isDir() || !file.open(QIODevice::ReadOnly)) {
        setError(tr("Could not open %1").arg(info.fileName()));
        return;
    }
    if (file.size() > mostBytes) {
        setError(tr("%1 is too large to show").arg(info.fileName()));
        return;
    }
    m_text = readText(file);
    m_path = info.absoluteFilePath();
    setError({});
    watch();
    emit pathChanged();
    emit opened(m_text, info.absolutePath(), fragment);
}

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

// An editor often saves by putting a new file in the place of the old one,
// which ends the watch of the file, so the folder is watched too.
void Backend::watch() {
    const QStringList before = m_watcher.files() + m_watcher.directories();
    const QStringList wanted{m_path, QFileInfo(m_path).absolutePath()};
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
    // A file that is gone keeps its page: it can be in the middle of a save.
    if (file.size() > mostBytes || !file.open(QIODevice::ReadOnly))
        return;
    const QByteArray text = readText(file);
    if (text == m_text)
        return;
    m_text = text;
    emit changed(m_text);
}
