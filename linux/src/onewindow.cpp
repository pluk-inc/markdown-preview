#include "onewindow.h"

#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QRegularExpression>

namespace {

const QString path = QStringLiteral("/sh/pluk/MarkdownPreview");
const QString tokenKey = QStringLiteral("activation-token");
constexpr int patience = 3000;
constexpr uint allowReplacement = 1, replaceExisting = 2;

}

OneWindow::OneWindow(const Taker &take, const QDBusConnection &bus, const QString &service, QObject *parent)
    : QObject(parent), m_take(take), m_bus(bus), m_service(service) {
    if (m_bus.registerObject(path, this, QDBusConnection::ExportScriptableSlots))
        request(allowReplacement);
}

QString OneWindow::ownService() {
    const QString display = qEnvironmentVariable("WAYLAND_DISPLAY", qEnvironmentVariable("DISPLAY"));
    return "sh.pluk.MarkdownPreview.on_" + QString(display).replace(QRegularExpression("[^A-Za-z0-9]"), "_");
}

void OneWindow::claim() { request(allowReplacement | replaceExisting); }

void OneWindow::request(uint flags) {
    auto message = QDBusMessage::createMethodCall("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName");
    message << m_service << flags;
    m_bus.asyncCall(message);
}

void OneWindow::Open(const QStringList &uris, const QVariantMap &platformData) {
    if (!m_take(QUrl::fromStringList(uris), platformData.value(tokenKey).toString()))
        sendErrorReply(QDBusError::Failed, "The window waits for an answer");
}

bool OneWindow::handOver(const QList<QUrl> &urls, const QString &token, const QDBusConnection &bus, const QString &service) {
    auto message = QDBusMessage::createMethodCall(service, path, "org.freedesktop.Application", "Open");
    message << QUrl::toStringList(urls, QUrl::FullyEncoded) << QVariantMap{{tokenKey, token}};
    message.setAutoStartService(false);
    return bus.call(message, QDBus::Block, patience).type() == QDBusMessage::ReplyMessage;
}
