#include "updater.h"

#include "releasenotes.h"
#include "webrequest.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QSysInfo>
#include <QTemporaryDir>
#include <QThreadPool>
#include <fcntl.h>
#include <stdio.h>

namespace {

using namespace std::chrono_literals;

constexpr qint64 day = 24 * 60 * 60, largest = 512 << 20;
const QString part = QStringLiteral("part");
constexpr int mostPages = 10;

QString runningProgram() { return QFile::symLinkTarget("/proc/self/exe"); }

std::optional<QByteArray> output(const QString &program, const QStringList &arguments, std::chrono::milliseconds longest) {
    QProcess process;
    process.setProcessChannelMode(QProcess::ForwardedErrorChannel);
    process.start(program, arguments);
    const bool worked = process.waitForFinished(int(longest.count())) && process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
    return worked ? std::optional(process.readAllStandardOutput()) : std::nullopt;
}

bool exchange(const QString &one, const QString &other) {
    return renameat2(AT_FDCWD, QFile::encodeName(one), AT_FDCWD, QFile::encodeName(other), RENAME_EXCHANGE) == 0;
}

QString unpack(const QString &updates, const Updater::Release &release) {
    const QString folder = updates + '/' + part, app = folder + "/markdown-preview", version = release.version.toString();
    QFile archive(folder + "/app.tar.gz");
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (!archive.open(QIODevice::ReadOnly) || archive.size() != release.size || !hash.addData(&archive) || hash.result() != release.sha256)
        return "failed";
    if (!output("tar", {"-xzf", archive.fileName(), "-C", folder}, 2min))
        return "failed";
    if (output(app + "/bin/markdown-preview", {"--version"}, 10s).value_or(QByteArray()).trimmed() != version.toLatin1())
        return "refused";
    for (const QString &old : QDir(updates).entryList(QDir::Dirs | QDir::NoDotAndDotDot))
        if (old != part)
            QDir(updates + '/' + old).removeRecursively();
    const QString ready = updates + '/' + version;
    if (!QDir().mkpath(ready))
        return "failed";
    if (exchange(app, ready))
        return "ready";
    QDir().rmdir(ready);
    return "refused";
}

}

Updater::Updater(const QString &folder, const QString &file, const QUrl &address, QObject *parent)
    : QObject(parent), m_folder(folder.isEmpty() ? QString() : QFileInfo(folder).canonicalFilePath()),
      m_file(file.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/markdown-preview/update.conf" : file),
      m_running(runningProgram()),
      m_address(address.isEmpty() ? QUrl(QStringLiteral("https://api.github.com/repos/pluk-inc/markdown-preview/releases?per_page=30")) : address),
      m_lock(m_file + ".busy") {
    m_lock.setStaleLockTime(0);
    m_hourly.setInterval(1h);
    connect(&m_hourly, &QTimer::timeout, this, [this] { check(false); });
}

Updater::~Updater() { m_unpacked.waitForFinished(); }

QString Updater::ownFolder() {
    if (QStringLiteral(PACKAGE_KIND) != "archive")
        return {};
    const QDir bin(QCoreApplication::applicationDirPath());
    const QString folder = QFileInfo(bin.filePath("..")).canonicalFilePath();
    const bool whole = bin.dirName() == "bin" && QFileInfo(folder + "/bin/markdown-preview").isExecutable();
    const bool writable = QFileInfo(folder).isWritable() && QFileInfo(QFileInfo(folder).path()).isWritable();
    return whole && writable ? folder : QString();
}

QString Updater::machine() {
    const QString name = QSysInfo::buildCpuArchitecture();
    return name == "arm64" ? QStringLiteral("aarch64") : name;
}

void Updater::setAutomatic(bool automatic) {
    if (!available())
        return;
    QSettings(m_file, QSettings::IniFormat).setValue("automatic", automatic);
    m_automatic = automatic;
    emit automaticChanged();
    check(false);
}

void Updater::setState(const QString &state, int percent) {
    if (state == m_state && percent == m_percent)
        return;
    m_state = state;
    m_percent = percent;
    emit stateChanged();
}

void Updater::end(const QString &state) {
    m_lock.unlock();
    setState(state);
    look();
}

void Updater::start() {
    if (!available())
        return;
    QSettings settings(m_file, QSettings::IniFormat);
    const QVersionNumber now = QVersionNumber::fromString(APP_VERSION), before = QVersionNumber::fromString(settings.value("version").toString());
    if (before != now)
        settings.setValue("version", now.toString());
    if (!before.isNull() && before < now)
        QTimer::singleShot(800ms, this, [this, before] {
            m_before = before;
            emit stateChanged();
        });
    m_hourly.start();
    QTimer::singleShot(5s, this, [this] { check(false); });
}

void Updater::look() {
    if (!available())
        return;
    const bool automatic = QSettings(m_file, QSettings::IniFormat).value("automatic", true).toBool();
    if (std::exchange(m_automatic, automatic) != automatic)
        emit automaticChanged();
    const QVersionNumber next = ready();
    if (m_closed && next > m_closedAt) {
        m_closed = false;
        emit stateChanged();
    }
    if (!busy() && !m_offer && (replaced() || !next.isNull()))
        setState("ready");
}

void Updater::check(bool asked) {
    if (!available())
        return;
    if (asked) {
        m_asked = true;
        emit stateChanged();
    }
    if (busy())
        return;
    look();
    if (replaced())
        return;
    const QSettings settings(m_file, QSettings::IniFormat);
    const qint64 since = QDateTime::currentSecsSinceEpoch() - settings.value("checked", 0).toLongLong();
    if (!asked && (!m_automatic || m_offer || (m_state == "ready" && !m_closed) || (since >= 0 && since < day)))
        return;
    QDir().mkpath(QFileInfo(m_file).path());
    if (!m_lock.tryLock(0)) {
        if (m_state != "ready")
            setState("failed");
        return;
    }
    m_offer.reset();
    m_asked = asked;
    setState("checking");
    ask(1, [this](const QJsonDocument &releases) {
        if (releases.isArray())
            answered(releases.array());
        else
            end("failed");
    });
}

void Updater::download() {
    if (!m_offer || busy())
        return;
    const Release offer = *std::exchange(m_offer, std::nullopt);
    if (!m_lock.tryLock(0))
        setState("failed");
    else if (offer.version <= ready())
        end("ready");
    else
        download(offer);
}

void Updater::readNotes() {
    const QVersionNumber before = std::exchange(m_before, {});
    emit stateChanged();
    if (before.isNull())
        return;
    askNotes(before, 1, {});
}

void Updater::askNotes(const QVersionNumber &before, int page, const QJsonArray &newer) {
    ask(page, [this, before, page, newer](const QJsonDocument &answer) {
        QJsonArray releases = newer;
        bool all = answer.array().isEmpty() || page == mostPages;
        for (const QJsonValue &release : answer.array()) {
            releases << release;
            const QVersionNumber version = ReleaseNotes::version(release["tag_name"].toString());
            all = all || (!version.isNull() && version <= before);
        }
        if (answer.isArray() && !all)
            return askNotes(before, page + 1, releases);
        const QString path = answer.isArray() ? ReleaseNotes::write(releases, before, QVersionNumber::fromString(APP_VERSION)) : QString();
        emit notesRead(path.isEmpty() ? QUrl(ReleaseNotes::address()) : QUrl::fromLocalFile(path));
    });
}

QString Updater::state() const {
    if (m_asked || (m_state == "ready" && !m_closed))
        return m_state;
    return m_before.isNull() ? QString() : QStringLiteral("updated");
}

void Updater::close() {
    if (state() == "updated") {
        m_before = {};
        emit stateChanged();
        return;
    }
    m_asked = false;
    m_closed = true;
    m_closedAt = ready();
    m_offer.reset();
    if (m_state == "downloading" && m_reply)
        m_reply->abort();
    if (busy() || m_state == "ready")
        emit stateChanged();
    else
        setState("");
}

QString Updater::detail() const {
    const QString shown = state();
    if (shown == "refused")
        return tr("The new version does not work on this system.");
    if (shown == "failed")
        return tr("Try again later.");
    const QVersionNumber version = m_offer ? m_offer->version : shown == "ready" ? ready() : QVersionNumber();
    return version.isNull() ? QString() : tr("Version %1").arg(version.toString());
}

QNetworkReply *Updater::get(const QUrl &url, const QByteArray &accept) {
    if (!m_network)
        m_network = new QNetworkAccessManager(this);
    QNetworkRequest request = WebRequest::to(url);
    request.setRawHeader("Accept", accept);
    request.setTransferTimeout(30s);
    QNetworkReply *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, reply, &QObject::deleteLater);
    return reply;
}

void Updater::ask(int page, const std::function<void(const QJsonDocument &)> &use) {
    WebRequest::withCertificates(this, [this, page, use] {
        QUrl address = m_address;
        if (page > 1)
            address.setQuery(m_address.query() + "&page=" + QString::number(page));
        QNetworkReply *reply = get(address, "application/vnd.github+json");
        connect(reply, &QNetworkReply::finished, this, [reply, use] {
            use(WebRequest::found(reply) ? QJsonDocument::fromJson(reply->readAll()) : QJsonDocument());
        });
    });
}

std::optional<Updater::Release> Updater::newest(const QJsonArray &releases, const QString &machine) {
    std::optional<Release> best;
    for (const QJsonValue &value : releases) {
        const QVersionNumber version = ReleaseNotes::version(value["tag_name"].toString());
        if (version.isNull() || (best && version <= best->version))
            continue;
        for (const QJsonValue &asset : value["assets"].toArray()) {
            const QString digest = asset["digest"].toString();
            const QByteArray sha256 = digest.startsWith("sha256:") ? QByteArray::fromHex(digest.mid(7).toLatin1()) : QByteArray();
            if (asset["name"].toString().endsWith("linux-" + machine + ".tar.gz") && sha256.size() == 32)
                best = Release{version, QUrl(asset["browser_download_url"].toString()), sha256, asset["size"].toInteger()};
        }
    }
    return best;
}

void Updater::answered(const QJsonArray &releases) {
    const auto release = newest(releases, machine());
    QSettings settings(m_file, QSettings::IniFormat);
    settings.setValue("checked", QDateTime::currentSecsSinceEpoch());
    if (!release || release->version <= std::max(QVersionNumber::fromString(APP_VERSION), ready()))
        return end("newest");
    if (!m_asked && settings.value("refused").toString() == release->version.toString())
        return end("");
    if (release->url.scheme() != m_address.scheme() || release->size <= 0 || release->size > largest)
        return end("failed");
    if (!m_asked)
        return download(*release);
    m_offer = release;
    end("available");
}

void Updater::download(const Release &release) {
    const QString folder = updates() + '/' + part;
    QDir(folder).removeRecursively();
    auto *archive = new QFile(folder + "/app.tar.gz", this);
    if (!QDir().mkpath(folder) || !archive->open(QIODevice::WriteOnly)) {
        delete archive;
        return end("failed");
    }
    setState("downloading");
    QNetworkReply *reply = get(release.url, "application/octet-stream");
    archive->setParent(reply);
    m_reply = reply;
    const auto take = [this, reply, archive, size = release.size] {
        if (!WebRequest::found(reply))
            return;
        const QByteArray bytes = reply->readAll();
        if (archive->write(bytes) != bytes.size() || archive->pos() > size)
            reply->abort();
        else
            setState("downloading", int(archive->pos() * 100 / size));
    };
    connect(reply, &QNetworkReply::readyRead, this, take);
    connect(reply, &QNetworkReply::finished, this, [this, reply, archive, take, release] {
        take();
        archive->close();
        if (WebRequest::found(reply)) {
            install(release);
            return;
        }
        QDir(updates() + '/' + part).removeRecursively();
        end("failed");
    });
}

void Updater::install(const Release &release) {
    setState("installing");
    m_unpacked = QtFuture::makeReadyVoidFuture().then(QThreadPool::globalInstance(), [updates = updates(), file = m_file, release] {
        const QString state = unpack(updates, release);
        if (state == "refused")
            QSettings(file, QSettings::IniFormat).setValue("refused", release.version.toString());
        QDir(updates + '/' + part).removeRecursively();
        return state;
    });
    m_unpacked.then(this, [this](const QString &state) {
        if (state == "ready")
            m_closed = false;
        end(state);
    });
}

QVersionNumber Updater::ready() const {
    QVersionNumber best;
    for (const QString &name : QDir(updates()).entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const QVersionNumber version = QVersionNumber::fromString(name);
        if (version > QVersionNumber::fromString(APP_VERSION) && version > best && QFileInfo(updates() + '/' + name + "/bin/markdown-preview").isExecutable())
            best = version;
    }
    return best;
}

bool Updater::replaced() const { return runningProgram() != m_running; }

bool Updater::alone() const {
    const QString own = QString::number(QCoreApplication::applicationPid());
    for (const QString &process : QDir("/proc").entryList({"[1-9]*"}, QDir::Dirs))
        if (process != own && QFile::symLinkTarget("/proc/" + process + "/exe") == program())
            return false;
    return true;
}

std::unique_ptr<QTemporaryDir> Updater::swap(const QString &next) const {
    auto beside = std::make_unique<QTemporaryDir>(m_folder + ".XXXXXX");
    const QString moved = beside->filePath("markdown-preview");
    if (!beside->isValid() || !QDir().rename(next, moved))
        return nullptr;
    if (exchange(moved, m_folder))
        return beside;
    if (!QDir().rename(moved, next))
        qWarning("Could not keep the downloaded version in %s", qPrintable(next));
    return nullptr;
}

void Updater::finish() {
    if (!available())
        return;
    look();
    std::unique_ptr<QTemporaryDir> old;
    if (const QVersionNumber next = ready(); !busy() && !replaced() && !next.isNull() && (m_restart || (m_automatic && alone())) && m_lock.tryLock(0)) {
        old = swap(updates() + '/' + next.toString());
        if (!old)
            qWarning("Could not put version %s in %s", qPrintable(next.toString()), qPrintable(m_folder));
        m_lock.unlock();
    }
    if (m_restart)
        QProcess::startDetached(program(), QStringList("--new-window") + *m_restart, QDir::homePath());
}
