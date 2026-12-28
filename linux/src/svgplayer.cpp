#include "svgplayer.h"

#include <QCryptographicHash>
#include <QElapsedTimer>
#include <QThreadPool>
#include <algorithm>
#include <limits>

namespace {

constexpr int framesAhead = 4, mostFrames = 10000;
constexpr qint64 mostDrawn = 64 << 20;

}

QFuture<QByteArray> SvgPlayer::drawn(int index) {
    QFuture<QByteArray> &frame = m_frames[m_motion.inLoop(index)];
    if (frame.isValid())
        return frame;
    const QByteArray drawing = m_motion.drawing(m_motion.seconds(index));
    const QByteArray name = QCryptographicHash::hash(drawing, QCryptographicHash::Sha1);
    QFuture<QByteArray> &found = m_drawn[name];
    if (!found.isValid())
        found = QtFuture::makeReadyVoidFuture().then(QThreadPool::globalInstance(), [drawing, size = m_size] {
            const QImage image = SvgMotion::draw(drawing, size);
            QByteArray packed = image.isNull() ? QByteArray() : qCompress(image.constBits(), image.sizeInBytes(), 1);
            packed.squeeze();
            return packed;
        });
    return frame = found;
}

PictureFrame SvgPlayer::read(QSize size, int index) {
    const std::optional<int> last = m_motion.last();
    const bool over = last && index > *last;
    if (over)
        index = *last;
    if (size != m_size || m_bytes > mostDrawn || m_frames.size() > mostFrames) {
        m_frames.clear();
        m_drawn.clear();
        m_shown.clear();
        m_bytes = 0;
        m_size = size;
    }
    QElapsedTimer clock;
    clock.start();
    const QFuture<QByteArray> found = drawn(index);
    for (int next = index + 1; next <= index + framesAhead && (!last || next <= *last); ++next)
        drawn(next);
    const QByteArray packed = found.result();
    PictureFrame frame;
    frame.same = !m_last.isNull() && packed.constData() == m_shown.constData();
    if (!frame.same) {
        const QByteArray bits = qUncompress(packed);
        QImage image(size, QImage::Format_ARGB32_Premultiplied);
        if (bits.isEmpty() || bits.size() != image.sizeInBytes())
            return {};
        std::copy(bits.cbegin(), bits.cend(), reinterpret_cast<char *>(image.bits()));
        m_last = image;
        m_shown = packed;
        m_bytes = 0;
        for (const QFuture<QByteArray> &each : std::as_const(m_drawn))
            m_bytes += each.isFinished() ? each.result().size() : 0;
    }
    frame.image = m_last;
    if (last == 0)
        return frame;
    const auto ms = [](int frames) { return int(frames * qint64(1000) / SvgMotion::framesPerSecond); };
    const int left = last ? *last - index : std::numeric_limits<int>::max();
    const int frames = std::clamp(int(clock.elapsed()) * SvgMotion::framesPerSecond / 1000, 1, std::max(1, left));
    frame.plays = last ? 1 : 0;
    const int second = index % SvgMotion::framesPerSecond;
    frame.delay = ms(second + frames) - ms(second);
    frame.index = over ? 0 : index + frames - 1;
    return frame;
}
