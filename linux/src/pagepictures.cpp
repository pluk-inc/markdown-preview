#include <QDir>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QStyleHints>
#include <QUrl>
#if QT_VERSION >= QT_VERSION_CHECK(6, 12, 0)
#include <QAccessibilityHints>
#endif

#include "markdownpage.h"

namespace {

constexpr std::chrono::milliseconds sizesWait{30};
constexpr qint64 hiddenWait = 200, heldBytes = 128 << 20;

void giveImage(void (*give)(void *, const char *, long, const void *, long, long, long), void *core, const QByteArray &address, const QImage &image) {
    give(core, address.constData(), address.size(), image.constBits(), image.width(), image.height(), image.bytesPerLine());
}

}

void MarkdownPage::startPictures() {
    m_clock.start();
    m_sizesWait.setSingleShot(true);
    m_sizesWait.setInterval(sizesWait);
    connect(&m_sizesWait, &QTimer::timeout, this, &MarkdownPage::answerImages);
    m_nextPicture.setObjectName("nextPicture");
    m_nextPicture.setSingleShot(true);
    m_nextPicture.setTimerType(Qt::PreciseTimer);
    connect(&m_nextPicture, &QTimer::timeout, this, &MarkdownPage::showNextPictures);
#if QT_VERSION >= QT_VERSION_CHECK(6, 12, 0)
    connect(QGuiApplication::styleHints()->accessibility(), &QAccessibilityHints::motionPreferenceChanged, this, &MarkdownPage::playPictures);
#endif
}

void MarkdownPage::watchExposure(QQuickWindow *window) {
    if (m_exposing)
        m_exposing->removeEventFilter(this);
    m_exposing = window;
    if (window)
        window->installEventFilter(this);
}

bool MarkdownPage::eventFilter(QObject *watched, QEvent *event) {
    if (event->type() == QEvent::Expose)
        playPictures();
    return QQuickItem::eventFilter(watched, event);
}

QString MarkdownPage::imagePath(const QByteArray &address) const {
    const QUrl url(QString::fromUtf8(address));
    QString path;
    if (url.isLocalFile())
        path = url.toLocalFile();
    else if (url.scheme().isEmpty() && url.host().isEmpty())
        path = QDir(m_folder).absoluteFilePath(url.path(QUrl::FullyDecoded));
    return QFileInfo(path).isFile() ? path : QString();
}

MarkdownPage::Picture MarkdownPage::picture(const QString &path) {
    const QFileInfo file(path);
    return file.exists() ? Picture{file.size(), file.lastModified()} : Picture{};
}

void MarkdownPage::forgetImages() {
    m_sizesWait.stop();
    m_pictures.clear();
    m_sizes.clear();
    m_animations.clear();
    m_nextPicture.stop();
    mdcore_forget_images(core());
}

void MarkdownPage::answerImages() {
    long length = 0, wide = 0, high = 0;
    while (const char *removed = mdcore_image_removed(core(), &length)) {
        const auto address = QByteArray::fromRawData(removed, length);
        m_pictures.remove(address);
        m_animations.remove(address);
    }
    if (!m_sizes.isEmpty()) {
        m_sizesWait.stop();
        m_sizes.removeIf([this](const ImageSize &item) { return !m_pictures.contains(item.address); });
    }
    while (const char *wanted = mdcore_image_wanted(core(), &length, &wide, &high)) {
        const QByteArray address(wanted, length);
        if (wide > 0)
            drawPicture(address, QSize(int(wide), int(high)));
        else
            measurePicture(address);
    }
    giveSizes();
}

void MarkdownPage::withPicture(const QByteArray &address, bool whole, std::function<void(const Reader &)> use) {
    if (WebPictures::url(address).isValid())
        m_web.get(address, whole, [this, address, use = std::move(use), generation = m_pictures.value(address).generation](const QByteArray &bytes) {
            if (generation == m_pictures.value(address).generation)
                use(std::make_shared<PictureReader>(QString(), bytes));
        });
    else if (address.left(5).toLower() == "data:")
        use(std::make_shared<PictureReader>(QString(), address));
    else
        use(std::make_shared<PictureReader>(imagePath(address), QByteArray()));
}

void MarkdownPage::sizePicture(const QByteArray &address, bool whole, std::function<void(const ImageSize &, const Reader &)> use) {
    withPicture(address, whole, [this, address, use = std::move(use)](const Reader &reader) {
        m_pool.start([this, address, reader, use, document = m_document] {
            const QSize size = reader->size();
            QMetaObject::invokeMethod(this, [this, found = ImageSize{address, size, reader->vector()}, reader, use, document] {
                if (document == m_document)
                    use(found, reader);
            }, Qt::QueuedConnection);
        });
    });
}

void MarkdownPage::measurePicture(const QByteArray &address) {
    const QString path = imagePath(address);
    Picture entry = path.isEmpty() ? Picture{} : picture(path);
    entry.generation = ++m_nextGeneration;
    m_pictures.insert(address, entry);
    if (!path.isEmpty()) {
        PictureReader reader(path, {});
        const QSize size = reader.size();
        m_sizes.append({address, size, reader.vector()});
        return;
    }
    sizePicture(address, false, [this, generation = entry.generation](const ImageSize &found, const Reader &) {
        if (generation != m_pictures.value(found.address).generation)
            return;
        m_sizes.append(found);
        if (!m_sizesWait.isActive())
            m_sizesWait.start();
    });
}

void MarkdownPage::giveSizes() {
    const QList<ImageSize> found = std::exchange(m_sizes, {});
    if (found.isEmpty())
        return;
    std::vector<mdcore_image_size> sizes;
    for (const auto &[address, size, vector] : found) {
        const int width = std::max(0, size.width());
        sizes.push_back({address.constData(), long(address.size()), double(width), double(std::max(0, size.height())), vector ? 0 : width});
    }
    mdcore_set_image_sizes(core(), sizes.data(), long(sizes.size()));
    updateArea();
    ask();
}

void MarkdownPage::readPicture(const QByteArray &address, QSize size, int frame, const Reader &reader, std::function<void(const PictureFrame &, const Reader &)> use) {
    if (!reader) {
        withPicture(address, true, [=](const Reader &made) { readPicture(address, size, frame, made, use); });
        return;
    }
    m_pool.start([this, address, size, frame, reader, use = std::move(use), generation = m_pictures.value(address).generation] {
        QMetaObject::invokeMethod(this, [this, read = reader->read(size, frame), reader, use, address, generation] {
            if (generation == m_pictures.value(address).generation)
                use(read, reader);
        }, Qt::QueuedConnection);
    });
}

void MarkdownPage::drawPicture(const QByteArray &address, QSize size) {
    readPicture(address, size, m_animations.value(address).frame, {}, [this, address](const PictureFrame &frame, const Reader &reader) {
        if (frame.image.isNull())
            return;
        giveImage(mdcore_set_image_pixels, core(), address, frame.image);
        if (frame.delay > 0 && !m_animations.contains(address))
            m_animations.insert(address, {Animation::Waiting, frame.index, 0, m_clock.elapsed() + frame.delay, reader});
        ask();
    });
}

bool MarkdownPage::picturesMove() const {
    return motionWanted() && isVisible() && window() && window()->isExposed();
}

void MarkdownPage::playPictures() {
    std::optional<qint64> due;
    const bool move = !m_animations.isEmpty() && picturesMove();
    qint64 held = 0;
    for (Animation &animation : m_animations) {
        if (animation.state != Animation::Waiting)
            continue;
        if (move)
            due = std::min(due.value_or(animation.due), animation.due);
        else if (animation.reader && (held += animation.reader->held()) > heldBytes)
            animation.reader.reset();
    }
    if (!due) {
        m_nextPicture.stop();
        return;
    }
    const int wait = int(std::max(qint64(0), *due - m_clock.elapsed()));
    if (!m_nextPicture.isActive() || m_nextPicture.remainingTime() > wait)
        m_nextPicture.start(wait);
}

void MarkdownPage::showNextPictures() {
    if (!picturesMove())
        return;
    const qint64 now = m_clock.elapsed();
    qint64 held = 0;
    bool seen = false;
    for (auto it = m_animations.begin(); it != m_animations.end(); ++it) {
        if (it->state != Animation::Waiting)
            continue;
        if (it->reader)
            held += it->reader->held();
        long wide = 0, high = 0;
        if (!mdcore_image_shown(core(), it.key().constData(), it.key().size(), &wide, &high)) {
            it->due = now + hiddenWait;
            if (held > heldBytes)
                it->reader.reset();
            continue;
        }
        seen = true;
        if (it->due > now)
            continue;
        it->state = Animation::Loading;
        readPicture(it.key(), QSize(int(wide), int(high)), it->frame + 1, it->reader,
                    [this, address = it.key()](const PictureFrame &frame, const Reader &reader) { showNextPicture(address, frame, reader); });
    }
    if (seen)
        playPictures();
}

void MarkdownPage::showNextPicture(const QByteArray &address, const PictureFrame &frame, const Reader &reader) {
    Animation &animation = m_animations[address];
    if (frame.index == 0)
        ++animation.played;
    if (frame.image.isNull() || (frame.plays > 0 && animation.played >= frame.plays)) {
        animation.state = Animation::Ended;
        animation.reader.reset();
        return;
    }
    animation.state = Animation::Waiting;
    animation.frame = frame.index;
    animation.due = std::max(animation.due + frame.delay, m_clock.elapsed());
    animation.reader = reader;
    if (frame.same) {
        playPictures();
        return;
    }
    giveImage(mdcore_set_image_frame, core(), address, frame.image);
    ask();
}
