#include "webrequest.h"

#include <QNetworkReply>
#include <QSslConfiguration>
#include <QThreadPool>

QFuture<void> WebRequest::certificates() {
    static const QFuture<void> read =
        QtFuture::makeReadyVoidFuture().then(QThreadPool::globalInstance(), [] { QSslConfiguration::defaultConfiguration(); });
    return read;
}

QNetworkRequest WebRequest::to(const QUrl &url) {
    QNetworkRequest request(url);
    request.setHeader(QNetworkRequest::UserAgentHeader, "MarkdownPreview");
    request.setRawHeader("Accept-Language", "*");
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setMaximumRedirectsAllowed(5);
    return request;
}

bool WebRequest::found(const QNetworkReply *reply) {
    return reply->error() == QNetworkReply::NoError && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
}
