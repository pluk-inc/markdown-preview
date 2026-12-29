#include "picturecanvas.h"

#include <QClipboard>
#include <QFuture>
#include <QGuiApplication>
#include <QNativeGestureEvent>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QStyleHints>
#include <QThreadPool>
#include <cmath>
#if QT_VERSION >= QT_VERSION_CHECK(6, 12, 0)
#include <QAccessibilityHints>
#endif

namespace {

constexpr qreal margin = 24, largestScale = 8, smallestScale = .1;
constexpr qreal largestVector = 24e6;

QThreadPool *drawer() {
    static QThreadPool pool;
    pool.setMaxThreadCount(1);
    return &pool;
}

}

PictureCanvas::PictureCanvas(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    setClip(true);
    setAcceptedMouseButtons(Qt::LeftButton);
    setCursor(Qt::OpenHandCursor);
    m_next.setSingleShot(true);
    m_next.setTimerType(Qt::PreciseTimer);
    connect(&m_next, &QTimer::timeout, this, [this] {
        ++m_frame;
        draw();
    });
#if QT_VERSION >= QT_VERSION_CHECK(6, 12, 0)
    connect(QGuiApplication::styleHints()->accessibility(), &QAccessibilityHints::motionPreferenceChanged, this, &PictureCanvas::playNext);
#endif
}

void PictureCanvas::show(const Expanded &item) {
    ++m_number;
    m_item = item;
    m_size = item.drawing ? item.drawing->size() : QSizeF(item.size);
    m_image = {};
    m_shown = {};
    m_fresh = true;
    m_draws = m_drags = false;
    m_frame = m_delay = m_played = 0;
    m_next.stop();
    fit();
    update();
}

qreal PictureCanvas::pixels() const { return window() ? window()->effectiveDevicePixelRatio() : 1; }

qreal PictureCanvas::fittingScale() const {
    return std::min({1.0, std::max(1.0, width() - 2 * margin) / m_size.width(), std::max(1.0, height() - 2 * margin) / m_size.height()});
}

void PictureCanvas::fit() {
    m_fits = true;
    if (m_size.isEmpty() || width() <= 0 || height() <= 0)
        return;
    m_scale = fittingScale();
    m_at = QPointF(width() - m_size.width() * m_scale, height() - m_size.height() * m_scale) / 2;
    moved();
}

void PictureCanvas::zoom(qreal factor) { zoomAt(factor, QPointF(width(), height()) / 2); }

void PictureCanvas::zoomAt(qreal factor, const QPointF &at) {
    if (m_size.isEmpty())
        return;
    const qreal scale = std::clamp(m_scale * factor, std::min(smallestScale, fittingScale() / 10), largestScale);
    if (scale == m_scale)
        return;
    m_at = at - (at - m_at) * scale / m_scale;
    m_scale = scale;
    m_fits = false;
    moved();
}

void PictureCanvas::moved() {
    emit viewChanged();
    draw();
    update();
}

PictureCanvas::Part PictureCanvas::wanted() const {
    if (m_item.picture && !m_item.vector)
        return {m_item.size, QRect({}, m_item.size), m_frame};
    const qreal scale = m_scale * pixels();
    if (m_item.picture) {
        const qreal most = std::sqrt(largestVector / (m_size.width() * m_size.height()));
        const QSize whole = (m_size * std::min(scale, most)).toSize().expandedTo({1, 1});
        return {whole, QRect({}, whole), m_frame};
    }
    const QSize whole = (m_size * scale).toSize().expandedTo({1, 1});
    const QRectF view(-m_at * pixels(), size() * pixels());
    const QRect all({}, whole), seen = view.toAlignedRect() & all;
    if (whole == m_shown.whole && m_shown.part.contains(seen))
        return m_shown;
    const int across = int(view.width() / 4), down = int(view.height() / 4);
    return {whole, seen.adjusted(-across, -down, across, down) & all, 0};
}

void PictureCanvas::draw() {
    if (m_draws || m_size.isEmpty() || width() <= 0 || height() <= 0)
        return;
    const Part part = wanted();
    if (part == m_shown || part.part.isEmpty())
        return;
    m_draws = true;
    QtFuture::makeReadyVoidFuture().then(drawer(), [part, drawing = m_item.drawing, picture = m_item.picture] {
        PictureFrame frame;
        if (drawing)
            frame.image = drawing->image(part.whole, part.part);
        else
            frame = picture->read(part.whole, part.frame);
        return frame;
    }).then(this, [this, part, number = m_number](const PictureFrame &frame) {
        if (number == m_number)
            drawn(part, frame);
    });
}

void PictureCanvas::drawn(const Part &part, const PictureFrame &frame) {
    m_draws = false;
    const bool turned = part.frame > 0 && part.frame != m_shown.frame && frame.index == 0;
    if (turned && frame.plays > 0 && ++m_played >= frame.plays) {
        m_frame = m_shown.frame;
        m_delay = 0;
        draw();
        return;
    }
    m_shown = part;
    if (!frame.image.isNull() && !(frame.same && frame.image.size() == m_image.size())) {
        m_image = frame.image;
        m_fresh = true;
    }
    m_delay = frame.image.isNull() || (frame.plays > 0 && m_played >= frame.plays) ? 0 : frame.delay;
    if (m_item.picture) {
        m_frame = m_shown.frame = frame.index;
        m_since.start();
    }
    update();
    playNext();
    draw();
}

void PictureCanvas::playNext() {
    if (m_delay <= 0 || !isVisible() || !window() || !window()->isExposed() || !motionWanted())
        m_next.stop();
    else if (!m_next.isActive())
        m_next.start(int(std::max(qint64(0), m_delay - m_since.elapsed())));
}

bool PictureCanvas::copy() const {
    if (m_image.isNull() || !m_item.picture)
        return false;
    QGuiApplication::clipboard()->setImage(m_image);
    return true;
}

QSGNode *PictureCanvas::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *node = static_cast<QSGSimpleTextureNode *>(old);
    if (m_image.isNull()) {
        delete node;
        return nullptr;
    }
    if (!node) {
        node = new QSGSimpleTextureNode;
        node->setOwnsTexture(true);
        m_fresh = true;
    }
    if (m_fresh) {
        const bool shrinks = m_item.picture && !m_item.vector;
        node->setTexture(window()->createTextureFromImage(m_image, shrinks ? QQuickWindow::TextureHasMipmaps : QQuickWindow::CreateTextureOptions()));
        node->texture()->setMipmapFiltering(shrinks ? QSGTexture::Linear : QSGTexture::None);
        node->setFiltering(QSGTexture::Linear);
        m_fresh = false;
    }
    const qreal dots = pixels();
    const QSizeF shown = place().size();
    const QPointF at(std::round(m_at.x() * dots) / dots, std::round(m_at.y() * dots) / dots);
    const bool sharp = std::abs(shown.width() * dots - m_shown.whole.width()) < 1;
    const qreal x = sharp ? 1 / dots : shown.width() / m_shown.whole.width(), y = sharp ? 1 / dots : shown.height() / m_shown.whole.height();
    node->setRect(at.x() + m_shown.part.x() * x, at.y() + m_shown.part.y() * y, m_shown.part.width() * x, m_shown.part.height() * y);
    return node;
}

void PictureCanvas::geometryChange(const QRectF &now, const QRectF &before) {
    QQuickItem::geometryChange(now, before);
    if (now.size() == before.size())
        return;
    if (!m_fits && !before.isEmpty()) {
        m_at += QPointF(now.width() - before.width(), now.height() - before.height()) / 2;
        moved();
    } else {
        fit();
    }
}

void PictureCanvas::itemChange(ItemChange change, const ItemChangeData &data) {
    QQuickItem::itemChange(change, data);
    if (change == ItemSceneChange) {
        if (m_window)
            m_window->removeEventFilter(this);
        m_window = data.window;
        if (m_window)
            m_window->installEventFilter(this);
    }
    if (change == ItemDevicePixelRatioHasChanged)
        moved();
    if (change == ItemVisibleHasChanged)
        playNext();
}

bool PictureCanvas::eventFilter(QObject *watched, QEvent *event) {
    if (event->type() == QEvent::Expose)
        playNext();
    return QQuickItem::eventFilter(watched, event);
}

bool PictureCanvas::event(QEvent *event) {
    if (event->type() != QEvent::NativeGesture)
        return QQuickItem::event(event);
    auto *gesture = static_cast<QNativeGestureEvent *>(event);
    if (gesture->gestureType() == Qt::ZoomNativeGesture)
        zoomAt(std::exp(gesture->value()), gesture->position());
    event->accept();
    return true;
}

void PictureCanvas::wheelEvent(QWheelEvent *event) {
    if (const qreal up = m_motion.zoomUp(event); up != 0)
        zoomAt(ScrollMotion::zoomOf(up), event->position());
    event->accept();
}

void PictureCanvas::mousePressEvent(QMouseEvent *event) {
    m_drags = true;
    m_last = event->position();
    setCursor(Qt::ClosedHandCursor);
}

void PictureCanvas::mouseDoubleClickEvent(QMouseEvent *event) {
    if (m_fits)
        zoomAt(ScrollMotion::doubleClickZoom, event->position());
    else
        fit();
}

void PictureCanvas::mouseMoveEvent(QMouseEvent *event) {
    if (!m_drags || event->position() == m_last)
        return;
    m_at += event->position() - m_last;
    m_last = event->position();
    m_fits = false;
    moved();
}

void PictureCanvas::mouseReleaseEvent(QMouseEvent *) { mouseUngrabEvent(); }

void PictureCanvas::mouseUngrabEvent() {
    m_drags = false;
    setCursor(Qt::OpenHandCursor);
}
