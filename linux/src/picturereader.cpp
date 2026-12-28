#include "picturereader.h"

#include <QCryptographicHash>
#include <QElapsedTimer>
#include <QThreadPool>
#include <QXmlStreamReader>
#include <algorithm>
#include <limits>

namespace {

constexpr int largestSide = 8192;
constexpr qint64 largestMoving = 4096 * 4096;
constexpr int mostNested = 3, framesAhead = 4, mostFrames = 10000;
constexpr qint64 mostDrawn = 32 << 20;

QByteArray dataBytes(const QByteArray &address) {
    const qsizetype comma = address.indexOf(',');
    if (comma < 0)
        return {};
    const QByteArray plain = QByteArray::fromPercentEncoding(address.mid(comma + 1));
    return address.left(comma).trimmed().toLower().endsWith(";base64") ? QByteArray::fromBase64(plain) : plain;
}

bool readsFiles(const QByteArray &svg, int depth = 0) {
    const QLatin1String mark("base64,");
    QXmlStreamReader xml(svg);
    while (!xml.atEnd()) {
        if (xml.readNext() != QXmlStreamReader::StartElement || xml.name() != QLatin1String("image"))
            continue;
        for (const auto &attribute : xml.attributes()) {
            if (attribute.name() != QLatin1String("href"))
                continue;
            const QString address = attribute.value().toString();
            const qsizetype at = address.lastIndexOf(mark);
            if (!address.startsWith(QLatin1String("data:")) || at < 0)
                return true;
            QByteArray bytes = QByteArray::fromBase64(QStringView(address).mid(at + mark.size()).toLatin1());
            QBuffer buffer(&bytes);
            buffer.open(QIODevice::ReadOnly);
            const QByteArray format = QImageReader::imageFormat(&buffer);
            if (format.isEmpty() || (format.startsWith("svg") && (depth == mostNested || readsFiles(bytes, depth + 1))))
                return true;
        }
    }
    return xml.hasError();
}

}

PictureReader::PictureReader(const QString &path, const QByteArray &bytes) : m_bytes(bytes), m_file(path) {}

bool PictureReader::open() {
    m_reader.reset();
    m_next = 0;
    const bool fromFile = !m_file.fileName().isEmpty();
    QIODevice *device = &m_file;
    if (!fromFile) {
        if (!m_buffer.isOpen()) {
            if (m_bytes.left(5).toLower() == "data:")
                m_bytes = dataBytes(m_bytes);
            m_buffer.setData(m_bytes);
        }
        device = &m_buffer;
    }
    if (!device->isOpen() && !device->open(QIODevice::ReadOnly))
        return false;
    device->seek(0);
    m_reader.emplace(device);
    m_reader->setDecideFormatFromContent(!fromFile);
    m_reader->setAutoTransform(true);
    static const QList<QByteArray> known{"png", "jpeg", "jpg", "gif", "webp", "svg", "bmp", "ico", "avif"};
    if (!m_reader->canRead() || (!fromFile && (!known.contains(m_reader->format()) || (vector() && readsFiles(m_bytes)))))
        m_reader.reset();
    return m_reader.has_value();
}

QSize PictureReader::size() {
    if (!m_reader && !open())
        return {};
    const QSize size = m_reader->size();
    return turned() ? size.transposed() : size;
}

bool PictureReader::vector() { return m_reader && m_reader->format().startsWith("svg"); }

PictureReader::Frame PictureReader::read(QSize size, int index) {
    if (!m_reader && !open())
        return {};
    if (std::max(size.width(), size.height()) > largestSide)
        size = size.scaled(largestSide, largestSide, Qt::KeepAspectRatio).expandedTo({1, 1});
    if (m_count == 0 && vector()) {
        if (!m_file.fileName().isEmpty()) {
            m_file.seek(0);
            m_bytes = m_file.readAll();
            m_file.seek(0);
        }
        if (auto motion = SvgMotion::read(m_bytes))
            m_motion = std::make_shared<const SvgMotion>(std::move(*motion));
        m_count = 1;
    }
    if (m_motion)
        return drawMotion(size, index);
    if (m_count == 0) {
        const QSize own = m_reader->size();
        const bool moves = m_reader->supportsAnimation() && qint64(own.width()) * own.height() <= largestMoving;
        m_count = moves ? std::max(1, m_reader->imageCount()) : 1;
    }
    index %= m_count;
    if (index < m_next && !open())
        return {};
    m_reader->setScaledSize({});
    for (; m_next < index; ++m_next)
        m_reader->read();
    m_reader->setScaledSize(turned() ? size.transposed() : size);
    Frame frame;
    frame.image = m_reader->read().convertToFormat(QImage::Format_ARGB32_Premultiplied);
    frame.index = m_next++;
    if (m_count > 1) {
        const int delay = m_reader->nextImageDelay();
        frame.delay = delay < 11 ? 100 : delay;
        frame.plays = m_reader->loopCount() < 0 ? 0 : m_reader->loopCount() + 1;
        frame.same = frame.image == m_last;
        m_last = frame.image;
    }
    return frame;
}

QFuture<QByteArray> PictureReader::drawn(int index) {
    QFuture<QByteArray> &frame = m_frames[m_motion->inLoop(index)];
    if (frame.isValid())
        return frame;
    const QByteArray drawing = m_motion->drawing(m_motion->seconds(index));
    const QByteArray name = QCryptographicHash::hash(drawing, QCryptographicHash::Sha1);
    QFuture<QByteArray> &found = m_drawn[name];
    if (!found.isValid())
        found = QtFuture::makeReadyVoidFuture().then(QThreadPool::globalInstance(), [drawing, size = m_drawnSize] {
            const QImage image = SvgMotion::draw(drawing, size);
            QByteArray packed = image.isNull() ? QByteArray() : qCompress(image.constBits(), image.sizeInBytes(), 1);
            packed.squeeze();
            return packed;
        });
    return frame = found;
}

PictureReader::Frame PictureReader::drawMotion(QSize size, int index) {
    const std::optional<int> last = m_motion->last();
    const bool over = last && index > *last;
    if (over)
        index = *last;
    if (size != m_drawnSize || m_drawnBytes > mostDrawn || m_frames.size() > mostFrames) {
        m_frames.clear();
        m_drawn.clear();
        m_shown.clear();
        m_drawnBytes = 0;
        m_drawnSize = size;
    }
    QElapsedTimer clock;
    clock.start();
    const QFuture<QByteArray> found = drawn(index);
    for (int next = index + 1; next <= index + framesAhead && (!last || next <= *last); ++next)
        drawn(next);
    const QByteArray packed = found.result();
    Frame frame;
    frame.same = !m_last.isNull() && packed.constData() == m_shown.constData();
    if (!frame.same) {
        const QByteArray bits = qUncompress(packed);
        QImage image(size, QImage::Format_ARGB32_Premultiplied);
        if (bits.isEmpty() || bits.size() != image.sizeInBytes())
            return {};
        std::copy(bits.cbegin(), bits.cend(), reinterpret_cast<char *>(image.bits()));
        m_last = image;
        m_shown = packed;
        m_drawnBytes = 0;
        for (const QFuture<QByteArray> &each : std::as_const(m_drawn))
            m_drawnBytes += each.isFinished() ? each.result().size() : 0;
    }
    frame.image = m_last;
    if (last == 0)
        return frame;
    const auto ms = [](int frames) { return int(frames * qint64(1000) / 60); };
    const int left = last ? *last - index : std::numeric_limits<int>::max();
    const int frames = std::clamp(int(clock.elapsed()) * 60 / 1000, 1, std::max(1, left));
    frame.plays = last ? 1 : 0;
    frame.delay = ms(index % 60 + frames) - ms(index % 60);
    frame.index = over ? 0 : index + frames - 1;
    return frame;
}
