#pragma once

#include <QFuture>
#include <QNetworkRequest>
#include <functional>

class QNetworkReply;

namespace WebRequest {

QFuture<void> certificates();
void withCertificates(QObject *context, const std::function<void()> &use);
QNetworkRequest to(const QUrl &url);
bool found(const QNetworkReply *reply);

}
