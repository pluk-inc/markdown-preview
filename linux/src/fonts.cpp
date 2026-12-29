#include "fonts.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QFont>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>

#include <fontconfig/fontconfig.h>

namespace {

const QString portal = QStringLiteral("org.freedesktop.portal.Desktop");
const QString portalPath = QStringLiteral("/org/freedesktop/portal/desktop");
const QString settings = QStringLiteral("org.freedesktop.portal.Settings");
const QString interfaceGroup = QStringLiteral("org.gnome.desktop.interface");
const QString documentKey = QStringLiteral("document-font-name");
const QString controlsKey = QStringLiteral("font-name");

QString monospaceIn(FcConfig *config) {
    FcPattern *pattern = FcPatternCreate();
    FcPatternAddString(pattern, FC_FAMILY, reinterpret_cast<const FcChar8 *>("monospace"));
    FcConfigSubstitute(config, pattern, FcMatchPattern);
    FcDefaultSubstitute(pattern);
    FcResult result;
    FcPattern *match = FcFontMatch(config, pattern, &result);
    FcChar8 *family = nullptr;
    QString name;
    if (match && FcPatternGetString(match, FC_FAMILY, 0, &family) == FcResultMatch)
        name = QString::fromUtf8(reinterpret_cast<const char *>(family));
    if (match)
        FcPatternDestroy(match);
    FcPatternDestroy(pattern);
    return name;
}

}

Fonts::Fonts(const QString &fontconfigFile, QObject *parent)
    : QObject(parent), m_controls(QGuiApplication::font().family()), m_document(QGuiApplication::font().family()), m_file(fontconfigFile), m_ownFile(!fontconfigFile.isEmpty()) {
    if (!m_ownFile)
        m_file = QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation) + "/fontconfig/fonts.conf";
    m_settle.setSingleShot(true);
    m_settle.setInterval(100);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, &m_settle, qOverload<>(&QTimer::start));
    connect(&m_settle, &QTimer::timeout, this, [this] {
        watch();
        readCode(true);
    });
    watch();
    readCode(m_ownFile);
    if (m_ownFile)
        return;

    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.connect(portal, portalPath, settings, QStringLiteral("SettingChanged"), this,
                SLOT(settingChanged(QString,QString,QDBusVariant)));
    for (const QString &key : {controlsKey, documentKey}) {
        QDBusMessage read = QDBusMessage::createMethodCall(portal, portalPath, settings, QStringLiteral("ReadOne"));
        read << interfaceGroup << key;
        auto *reply = new QDBusPendingCallWatcher(bus.asyncCall(read), this);
        connect(reply, &QDBusPendingCallWatcher::finished, this, [this, reply, key] {
            const QDBusPendingReply<QDBusVariant> answer = *reply;
            if (answer.isValid())
                setFont(key, answer.value().variant().toString());
            reply->deleteLater();
        });
    }
}

void Fonts::settingChanged(const QString &group, const QString &key, const QDBusVariant &value) {
    if (group == interfaceGroup && (key == documentKey || key == controlsKey))
        setFont(key, value.variant().toString());
}

void Fonts::setFont(const QString &key, const QString &name) {
    QString &font = key == controlsKey ? m_controls : m_document;
    const QString found = family(name);
    if (found.isEmpty() || found == font)
        return;
    font = found;
    emit changed();
}

QString Fonts::family(const QString &name) {
    static const QSet<QString> styles{
        "thin", "ultra-light", "extra-light", "light", "semi-light", "demi-light", "book", "regular", "normal", "medium",
        "semi-bold", "demi-bold", "bold", "ultra-bold", "extra-bold", "heavy", "black", "ultra-heavy", "italic", "oblique",
        "roman", "condensed", "semi-condensed", "extra-condensed", "ultra-condensed", "expanded", "semi-expanded", "extra-expanded", "ultra-expanded",
    };
    static const QRegularExpression options("(\\s+[@#]\\S*=\\S*)+\\s*$");
    const QString font = QString(name).remove(options);
    if (font.contains(','))
        return font.section(',', 0, 0).simplified();
    QStringList words = font.simplified().split(' ', Qt::SkipEmptyParts);
    bool number = false;
    const QString size = words.isEmpty() ? QString() : words.last();
    (size.endsWith("px") ? size.chopped(2) : size).toDouble(&number);
    if (number)
        words.removeLast();
    while (words.size() > 1 && styles.contains(words.last().toLower()))
        words.removeLast();
    return words.join(' ');
}

void Fonts::readCode(bool again) {
    FcConfig *config = nullptr;
    if (m_ownFile) {
        config = FcConfigCreate();
        FcConfigParseAndLoad(config, reinterpret_cast<const FcChar8 *>(QFile::encodeName(m_file).constData()), FcFalse);
        FcConfigBuildFonts(config);
    } else if (again) {
        config = FcInitLoadConfigAndFonts();
    }
    const QString found = monospaceIn(config);
    if (config)
        FcConfigDestroy(config);
    if (found.isEmpty() || found == m_code)
        return;
    m_code = found;
    emit changed();
}

void Fonts::watch() {
    QString folder = QFileInfo(m_file).absolutePath();
    while (!QFileInfo::exists(folder) && folder != "/")
        folder = QFileInfo(folder).absolutePath();
    if (const QStringList before = m_watcher.files() + m_watcher.directories(); !before.isEmpty())
        m_watcher.removePaths(before);
    QStringList wanted{folder};
    if (QFileInfo::exists(m_file))
        wanted << m_file;
    if (const QFileInfo link(m_file); link.isSymLink()) {
        QString there = QFileInfo(link.symLinkTarget()).absolutePath();
        while (!QFileInfo::exists(there) && there != "/")
            there = QFileInfo(there).absolutePath();
        wanted << there;
    }
    if (QFileInfo(folder).isSymLink())
        wanted << QFileInfo(folder).absolutePath();
    wanted.removeDuplicates();
    m_watcher.addPaths(wanted);
}
