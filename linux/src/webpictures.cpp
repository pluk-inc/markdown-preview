#include "webpictures.h"

#include "picturereader.h"

#include <QCoreApplication>
#include <QNetworkAccessManager>
#include <QNetworkDiskCache>
#include <QNetworkReply>
#include <QFuture>
#include <QPromise>
#include <QSslConfiguration>
#include <QStandardPaths>
#include <QThreadPool>
#include <QTimer>

namespace {

constexpr qsizetype keptBytes = 64 << 20, startBytes = 64 << 10;
constexpr qint64 diskBytes = 256 << 20;
constexpr int mostRedirects = 5;
constexpr std::chrono::seconds silence{30};
constexpr std::chrono::minutes longest{5};

QNetworkAccessManager &network() {
    static auto *const shared = [] {
        auto *manager = new QNetworkAccessManager(qApp);
        auto *cache = new QNetworkDiskCache(manager);
        cache->setCacheDirectory(QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/pictures");
        cache->setMaximumCacheSize(diskBytes);
        manager->setCache(cache);
        return manager;
    }();
    return *shared;
}

QFuture<void> certificates() {
    static const QFuture<void> read = [] {
        const auto promise = std::make_shared<QPromise<void>>();
        promise->start();
        QThreadPool::globalInstance()->start([promise] {
            QSslConfiguration::defaultConfiguration();
            promise->finish();
        });
        return promise->future();
    }();
    return read;
}

}

WebPictures::WebPictures(QObject *parent) : QObject(parent), m_kept(keptBytes) {}

QUrl WebPictures::url(const QByteArray &address) {
    const QByteArray trimmed = address.trimmed();
    if (trimmed.left(4).toLower() != "http")
        return {};
    QUrl url(QString::fromUtf8(trimmed));
    if (url.host().isEmpty() || (url.scheme() != "https" && url.scheme() != "http"))
        return {};
    if (url.scheme() == "http" && !allowsPlainHttp) {
        url.setScheme("https");
        if (url.port() == 80)
            url.setPort(-1);
    }
    return url;
}

void WebPictures::get(const QByteArray &address, bool whole, Use use) {
    if (const QByteArray *kept = m_kept.object(address)) {
        use(QByteArray(*kept));
        return;
    }
    Load &load = m_loads[address];
    load.whole |= whole;
    load.uses.append(std::move(use));
    if (load.uses.size() == 1) {
        m_waiting.enqueue(address);
        sendNext();
    } else if (load.whole && load.reply) {
        load.reply->setReadBufferSize(0);
    }
}

void WebPictures::stop() {
    m_waiting.clear();
    m_kept.clear();
    for (const Load &load : std::exchange(m_loads, {}))
        if (load.reply)
            drop(load.reply);
}

void WebPictures::drop(QNetworkReply *reply) {
    reply->disconnect(this);
    reply->abort();
    reply->deleteLater();
}

void WebPictures::sendNext() {
    if (QFuture<void> read = certificates(); !read.isFinished()) {
        if (!std::exchange(m_waitsToSend, true))
            read.then(this, [this] {
                m_waitsToSend = false;
                sendNext();
            });
        return;
    }
    while (!m_waiting.isEmpty() && m_loads.size() - m_waiting.size() < most)
        send(m_waiting.dequeue());
}

void WebPictures::send(const QByteArray &address) {
    QNetworkRequest request(url(address));
    request.setHeader(QNetworkRequest::UserAgentHeader, "MarkdownPreview");
    request.setRawHeader("Accept-Language", "*");
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setMaximumRedirectsAllowed(mostRedirects);
    request.setTransferTimeout(silence);
    QNetworkReply *reply = network().get(request);
    Load &load = m_loads[address];
    load.reply = reply;
    reply->setReadBufferSize(load.whole ? 0 : 2 * startBytes);
    connect(reply, &QNetworkReply::readyRead, this, [this, address] { arrived(address); });
    connect(reply, &QNetworkReply::finished, this, [this, reply, address] {
        const bool found = reply->error() == QNetworkReply::NoError && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() == 200;
        end(address, found && reply->bytesAvailable() <= largest ? reply->readAll() : QByteArray(), true);
    });
    QTimer::singleShot(longest, reply, &QNetworkReply::abort);
}

void WebPictures::arrived(const QByteArray &address) {
    Load &load = m_loads[address];
    const qint64 here = load.reply->bytesAvailable();
    if (here > largest || load.reply->header(QNetworkRequest::ContentLengthHeader).toLongLong() > largest) {
        end(address, {}, true);
        return;
    }
    if (load.whole || here < startBytes)
        return;
    if (load.reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() != 200) {
        end(address, {}, true);
        return;
    }
    const QByteArray start = load.reply->peek(startBytes);
    if (PictureReader({}, start).size().isValid()) {
        end(address, start, false);
        return;
    }
    load.whole = true;
    load.reply->setReadBufferSize(0);
}

void WebPictures::end(const QByteArray &address, const QByteArray &bytes, bool whole) {
    const Load load = m_loads.take(address);
    drop(load.reply);
    if (whole && !bytes.isEmpty())
        m_kept.insert(address, new QByteArray(bytes), bytes.size());
    sendNext();
    for (const Use &use : load.uses)
        use(bytes);
}
