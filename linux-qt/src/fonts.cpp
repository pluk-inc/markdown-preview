#include "fonts.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QFont>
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

// The installed family that "monospace" is in a configuration, or in the
// current one for null.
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

} // namespace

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
        // With no answer the font of the app stays.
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
    // Pango's words for a style, which can stand between the family and the size.
    static const QSet<QString> styles{
        "thin", "ultra-light", "extra-light", "light", "semi-light", "demi-light", "book", "regular", "normal", "medium",
        "semi-bold", "demi-bold", "bold", "ultra-bold", "extra-bold", "heavy", "black", "ultra-heavy", "italic", "oblique",
        "roman", "condensed", "semi-condensed", "extra-condensed", "ultra-condensed", "expanded", "semi-expanded",
    };
    QStringList words = name.section(',', 0, 0).simplified().split(' ', Qt::SkipEmptyParts);
    bool number = false;
    if (!words.isEmpty() && (words.last().toDouble(&number), number))
        words.removeLast();
    while (words.size() > 1 && styles.contains(words.last().toLower()))
        words.removeLast();
    return words.join(' ');
}

void Fonts::readCode(bool again) {
    // The configuration that the app started with does not see a change, so a
    // new one is read and asked.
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

// The file can be written in place, replaced, or not be there yet, so its
// nearest folder that exists is watched too.
void Fonts::watch() {
    QString folder = QFileInfo(m_file).absolutePath();
    while (!QFileInfo::exists(folder) && folder != "/")
        folder = QFileInfo(folder).absolutePath();
    const QStringList before = m_watcher.files() + m_watcher.directories();
    for (const QString &path : before)
        if (path != m_file && path != folder)
            m_watcher.removePath(path);
    for (const QString &path : {m_file, folder})
        if (!before.contains(path) && QFileInfo::exists(path))
            m_watcher.addPath(path);
}
