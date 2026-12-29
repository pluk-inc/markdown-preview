#include "usagereport.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFuture>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QLockFile>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSettings>
#include <QSslConfiguration>
#include <QStandardPaths>
#include <QSysInfo>
#include <QThreadPool>
#include <QUuid>

#ifndef POSTHOG_PROJECT_TOKEN
#define POSTHOG_PROJECT_TOKEN ""
#endif

namespace {

using namespace std::chrono_literals;

const QString unknown = QStringLiteral("unknown");

// What a distribution or a desktop calls itself is free text: keep the plain
// start of it, so that a name somebody made up cannot say much.
QString plain(const QString &text, const char *allowed) {
    static const int most = 40;
    QString kept = text.left(most);
    kept.remove(QRegularExpression(QStringLiteral("[^%1]").arg(QLatin1String(allowed))));
    return kept.isEmpty() ? unknown : kept;
}

QByteArray osRelease() {
    // In a snap, /etc is that of the base, and the system is under hostfs.
    const QStringList places{"/var/lib/snapd/hostfs/etc/os-release", "/var/lib/snapd/hostfs/usr/lib/os-release", "/etc/os-release",
                             "/usr/lib/os-release"};
    for (const QString &place : places.mid(qEnvironmentVariableIsSet("SNAP") ? 0 : 2)) {
        QFile file(place);
        if (file.open(QIODevice::ReadOnly))
            return file.read(64 << 10);
    }
    return {};
}

}

UsageReport::System UsageReport::System::here() {
    System system;
    std::tie(system.distribution, system.distributionVersion) = UsageReport::distribution(osRelease());
    system.kernel = UsageReport::kernel(QSysInfo::kernelVersion());
    system.desktop = plain(qEnvironmentVariable("XDG_CURRENT_DESKTOP"), "A-Za-z0-9:._-");
    system.displayServer = plain(QGuiApplication::platformName(), "a-z0-9-");
    system.qt = QString::fromLatin1(qVersion());
    system.package = qEnvironmentVariableIsSet("SNAP") ? QStringLiteral("snap") : QStringLiteral("system");
    system.architecture = plain(QSysInfo::currentCpuArchitecture(), "a-z0-9_");
    const QLocale locale = QLocale::system();
    const QString region = QLocale::territoryToCode(locale.territory());
    system.region = region.isEmpty() ? unknown : region;
    system.language = UsageReport::languageWithoutRegion(locale.name());
    system.omarchy = QFileInfo(QStringLiteral("/usr/share/omarchy")).isDir() || QFileInfo(QDir::homePath() + "/.local/share/omarchy").isDir();
    return system;
}

UsageReport::UsageReport(const QString &token, const QString &file, const QUrl &address, QObject *parent)
    : QObject(parent), m_token(token.trimmed()),
      m_file(file.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/markdown-preview/usage.conf" : file),
      m_address(address.isEmpty() ? QUrl(QStringLiteral("https://us.i.posthog.com/i/v0/e/")) : address) {
    // https://consoledonottrack.com: who set it has answered already.
    const QString refused = qEnvironmentVariable("DO_NOT_TRACK");
    m_available = m_token.startsWith("phc_") && (refused.isEmpty() || refused == "0");
    m_soon.setSingleShot(true);
    // The window comes first: the report waits until it has shown.
    m_soon.setInterval(1s);
    connect(&m_soon, &QTimer::timeout, this, [this] { report(); });
}

QString UsageReport::builtInToken() { return QStringLiteral(POSTHOG_PROJECT_TOKEN); }

qint64 UsageReport::today() { return QDateTime::currentSecsSinceEpoch() / 86400; }

bool UsageReport::enabled() const { return m_available && QSettings(m_file, QSettings::IniFormat).value("enabled", true).toBool(); }

void UsageReport::setEnabled(bool enabled) {
    if (!m_available || enabled == this->enabled())
        return;
    if (!change([&](QSettings &settings) { settings.setValue("enabled", enabled); }))
        return;
    emit enabledChanged();
    if (enabled)
        report();
}

void UsageReport::appBecameActive() {
    if (m_available && m_day != today() && !m_soon.isActive())
        m_soon.start();
}

// Each window is a program of its own, so the day is in the file, and the one
// that writes it there is the one that sends.
void UsageReport::report(qint64 day) {
    if (!m_available || m_day == day)
        return;
    QString installation;
    change([&](QSettings &settings) {
        if (!settings.value("enabled", true).toBool())
            return;
        m_day = day;
        if (settings.value("day", -1).toLongLong() == day)
            return;
        installation = settings.value("installation").toString();
        if (QUuid::fromString(installation).isNull()) {
            installation = QUuid::createUuid().toString(QUuid::WithoutBraces);
            settings.setValue("installation", installation);
        }
        // One try in a day is enough to count the installations of a day and of
        // a month, also when it fails.
        settings.setValue("day", day);
    });
    const QByteArray body = event(m_token, installation, QCoreApplication::applicationVersion(), System::here());
    if (body.isEmpty())
        return;

    QNetworkRequest request(m_address);
    request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
    request.setHeader(QNetworkRequest::UserAgentHeader, "MarkdownPreview");
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setAttribute(QNetworkRequest::CacheSaveControlAttribute, false);
    request.setTransferTimeout(10s);
    // The certificates of the system take a while to read: not on this thread.
    QtFuture::makeReadyVoidFuture()
        .then(QThreadPool::globalInstance(), [] { QSslConfiguration::defaultConfiguration(); })
        .then(this, [this, request, body] {
            if (!m_network)
                m_network = new QNetworkAccessManager(this);
            QNetworkReply *reply = m_network->post(request, body);
            connect(reply, &QNetworkReply::finished, reply, &QObject::deleteLater);
        });
}

QByteArray UsageReport::event(const QString &token, const QString &installation, const QString &appVersion, const System &system) {
    if (!token.startsWith("phc_") || QUuid::fromString(installation).isNull())
        return {};
    const QJsonObject properties{
        {"$geoip_disable", true},
        {"$process_person_profile", false},
        {"platform", "linux"},
        {"app_version", appVersion.isEmpty() ? unknown : appVersion},
        {"linux_distribution", system.distribution},
        {"linux_distribution_version", system.distributionVersion},
        {"kernel_version", system.kernel},
        {"desktop", system.desktop},
        {"display_server", system.displayServer},
        {"qt_version", system.qt},
        {"package", system.package},
        {"omarchy", system.omarchy},
        {"architecture", system.architecture},
        {"locale_region", system.region},
        {"system_language", system.language},
    };
    return QJsonDocument(QJsonObject{
                             {"api_key", token},
                             {"event", "app became active"},
                             {"distinct_id", installation},
                             {"properties", properties},
                         })
        .toJson(QJsonDocument::Compact);
}

// The ID and the VERSION_ID of os-release: "ubuntu" and "26.04". A system with
// no versions, such as Arch, has "rolling".
QPair<QString, QString> UsageReport::distribution(const QByteArray &osRelease) {
    QHash<QString, QString> values;
    for (const QByteArray &line : osRelease.split('\n')) {
        const qsizetype equals = line.indexOf('=');
        if (equals <= 0 || line.trimmed().startsWith('#'))
            continue;
        QString value = QString::fromUtf8(line.mid(equals + 1).trimmed());
        if (value.size() >= 2 && (value.startsWith('"') || value.startsWith('\'')) && value.endsWith(value.at(0)))
            value = value.mid(1, value.size() - 2);
        values.insert(QString::fromUtf8(line.left(equals).trimmed()), value);
    }
    const char *allowed = "a-z0-9._-";
    QString version = plain(values.value("VERSION_ID").toLower(), allowed);
    if (version == unknown && values.value("BUILD_ID") == "rolling")
        version = QStringLiteral("rolling");
    return {plain(values.value("ID").toLower(), allowed), version};
}

// "7.3.0-11-1-ARCH" is "7.3": the rest names a build of one distribution.
QString UsageReport::kernel(const QString &version) {
    const auto match = QRegularExpression(QStringLiteral("^(\\d+\\.\\d+)")).match(version);
    return match.hasMatch() ? match.captured(1) : unknown;
}

// "de_DE.UTF-8" is "de": `locale_region` has the region. The script stays when
// the locale names it, and always for Chinese, as the Mac has it ("zh-Hans").
QString UsageReport::languageWithoutRegion(const QString &name) {
    static const QRegularExpression separators(QStringLiteral("[-_.@]"));
    const QStringList parts = name.split(separators, Qt::SkipEmptyParts);
    if (parts.isEmpty() || parts.constFirst() == "C" || parts.constFirst() == "POSIX")
        return unknown;
    const QLocale locale(name.section('.', 0, 0).section('@', 0, 0));
    const QString language = QLocale::languageToCode(locale.language());
    if (locale.language() == QLocale::C || language.isEmpty())
        return unknown;
    const QString script = QLocale::scriptToCode(locale.script());
    const bool named = parts.value(1).size() == 4;
    return (named || locale.language() == QLocale::Chinese) && !script.isEmpty() ? language + '-' + script : language;
}

bool UsageReport::change(const std::function<void(QSettings &)> &edit) const {
    QDir().mkpath(QFileInfo(m_file).path());
    QLockFile lock(m_file + ".change");
    if (!lock.tryLock(500))
        return false;
    QSettings settings(m_file, QSettings::IniFormat);
    edit(settings);
    settings.sync();
    return settings.status() == QSettings::NoError;
}
