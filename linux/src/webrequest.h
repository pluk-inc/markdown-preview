#pragma once

#include <QFuture>
#include <QNetworkRequest>

class QNetworkReply;

namespace WebRequest {

QFuture<void> certificates();
QNetworkRequest to(const QUrl &url);
bool found(const QNetworkReply *reply);

}
