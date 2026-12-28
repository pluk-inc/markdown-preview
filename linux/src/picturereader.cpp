#include "picturereader.h"

#include <QXmlStreamReader>

namespace {

constexpr int largestSide = 8192;
constexpr qint64 largestMoving = 4096 * 4096;

QByteArray dataBytes(const QByteArray &address) {
    const qsizetype comma = address.indexOf(',');
    if (comma < 0)
        return {};
    const QByteArray plain = QByteArray::fromPercentEncoding(address.mid(comma + 1));
    return address.left(comma).trimmed().toLower().endsWith(";base64") ? QByteArray::fromBase64(plain) : plain;
}

bool readsFiles(const QByteArray &svg) {
    QXmlStreamReader xml(svg);
    while (!xml.atEnd()) {
        if (xml.readNext() != QXmlStreamReader::StartElement || xml.name() != QLatin1String("image"))
            continue;
        for (const auto &attribute : xml.attributes())
            if (attribute.name() == QLatin1String("href") && !attribute.value().trimmed().startsWith(QLatin1String("data:")))
                return true;
    }
    return false;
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
    if (std::max(size.width(), size.height()) > largestSide)
        size = size.scaled(largestSide, largestSide, Qt::KeepAspectRatio).expandedTo({1, 1});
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
