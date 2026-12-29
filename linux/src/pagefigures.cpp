#include <QNativeGestureEvent>
#include <algorithm>
#include <cmath>
#include <tuple>

#include "markdownpage.h"
extern "C" {
#include "mdcore.h"
}

namespace {

constexpr qreal doubleClickZoom = 2, wheelStep = 40, wheelZoom = .01, touchpadZoom = 2.5;

}

long MarkdownPage::figureAt(const QPointF &at, mdcore_figure *figure) const {
    const long found = core() && m_hasDocument && !m_showsSource ? mdcore_figure_at(core(), at.x(), at.y(), figure) : 0;
    if (found >= 0)
        return found;
    if (!m_figure || !QRectF(m_figure->x, m_figure->y, m_figure->width, m_figure->height).contains(at))
        return found;
    *figure = *m_figure;
    return 1;
}

void MarkdownPage::updateFigure() {
    mdcore_figure figure{};
    long found = 0;
    if (m_codePoint && core() && m_hasDocument && !m_pressed && !m_figureDrag)
        found = mdcore_figure_at(core(), m_codePoint->x(), m_codePoint->y() + m_y, &figure);
    if (found >= 0)
        showFigure(found > 0 ? std::optional(figure) : std::nullopt);
}

QVariantMap MarkdownPage::figure() const {
    if (!m_figure)
        return {};
    return {{"id", qlonglong(m_figure->block)}, {"x", m_figure->x}, {"y", m_figure->y}, {"width", m_figure->width}, {"height", m_figure->height},
            {"percent", int(m_figure->percent)}};
}

void MarkdownPage::showFigure(const std::optional<mdcore_figure> &figure) {
    const auto parts = [](const mdcore_figure &one) { return std::tie(one.block, one.x, one.y, one.width, one.height, one.percent); };
    if (figure.has_value() == m_figure.has_value() && (!figure || parts(*figure) == parts(*m_figure)))
        return;
    m_figure = figure;
    emit figureChanged();
}

void MarkdownPage::releaseFigure() {
    m_figureDrag.reset();
    m_wheelWaits.reset();
    showFigure({});
    if (m_pinch)
        m_pinch->block = -1;
}

void MarkdownPage::zoomFigure(qlonglong id, qreal factor) {
    mdcore_figure figure;
    if (core() && mdcore_figure_place(core(), id, &figure))
        zoomFigureAt(id, factor, QPointF(figure.x + figure.width / 2, figure.y + figure.height / 2));
}

void MarkdownPage::zoomFigureAt(long id, qreal factor, const QPointF &at) {
    if (mdcore_figure_zoom(core(), id, factor, at.x(), at.y()))
        ask();
}

void MarkdownPage::resetFigure(qlonglong id) {
    if (core() && mdcore_figure_reset(core(), id))
        ask();
}

bool MarkdownPage::copyFigure(qlonglong id) {
    long length = 0;
    const char *text = core() ? mdcore_figure_source(core(), id, &length) : nullptr;
    return copyText(text, length);
}

bool MarkdownPage::pressFigure(bool twice) {
    const QPointF at(m_pointer.x(), m_pointer.y() + m_y);
    mdcore_figure figure;
    if (m_editing || figureAt(at, &figure) <= 0)
        return false;
    m_figureDrag = {figure.block, m_pointer};
    updateCursor();
    if (twice && figure.percent != 100)
        resetFigure(figure.block);
    else if (twice)
        zoomFigureAt(figure.block, doubleClickZoom, at);
    return true;
}

bool MarkdownPage::dragFigure(const QPointF &to) {
    if (!m_figureDrag)
        return false;
    const QPointF moved = to - m_figureDrag->last;
    m_pointer = m_figureDrag->last = to;
    if (core() && mdcore_figure_pan(core(), m_figureDrag->block, moved.x(), moved.y()))
        ask();
    updateFigure();
    return true;
}

bool MarkdownPage::dropFigure() {
    if (!m_figureDrag)
        return false;
    m_figureDrag.reset();
    updateCursor();
    updateFigure();
    return true;
}

void MarkdownPage::wheelZooms(QWheelEvent *event) {
    const qreal steps = event->angleDelta().y() / 120.0;
    qreal up = steps * wheelStep;
    if (event->phase() != Qt::NoScrollPhase) {
        const QPointF moved = m_motion.fingers(event) * touchpadZoom;
        up = event->modifiers() & Qt::ShiftModifier ? moved.x() : moved.y();
    }
    if (!m_wheelWaits)
        m_wheelWaits = {event->position(), 0, 0};
    m_wheelWaits->steps += steps;
    m_wheelWaits->up += up;
    zoomWaiting();
}

void MarkdownPage::zoomWaiting() {
    if (!m_wheelWaits)
        return;
    const QPointF at(m_wheelWaits->at.x(), m_wheelWaits->at.y() + m_y);
    mdcore_figure figure;
    const long found = figureAt(at, &figure);
    if (found < 0)
        return;
    const Wheel wheel = *std::exchange(m_wheelWaits, {});
    if (found == 0) {
        setZoom(m_zoom * std::pow(1.1, wheel.steps));
        return;
    }
    stopMotion();
    if (wheel.up != 0)
        zoomFigureAt(figure.block, std::exp(wheel.up * wheelZoom), at);
}

bool MarkdownPage::pinchFigure(QNativeGestureEvent *event) {
    const QPointF at(event->position().x(), event->position().y() + m_y);
    if (!m_pinch || event->gestureType() == Qt::BeginNativeGesture)
        m_pinch = Pinch{at, {}, {}, 0};
    mdcore_figure figure{};
    if (const long found = m_pinch->block ? -1 : figureAt(m_pinch->start, &figure); found >= 0) {
        m_pinch->block = found > 0 ? figure.block : -1;
        m_pinch->frame = QRectF(figure.x, figure.y, figure.width, figure.height);
    }
    if (event->gestureType() == Qt::ZoomNativeGesture)
        m_pinch->up += event->value();
    const Pinch pinch = *m_pinch;
    if (event->gestureType() == Qt::EndNativeGesture)
        m_pinch.reset();
    if (pinch.block.value_or(-1) < 0)
        return false;
    if (m_pinch)
        m_pinch->up = 0;
    stopMotion();
    if (pinch.up != 0)
        zoomFigureAt(*pinch.block, std::exp(pinch.up),
                     QPointF(std::clamp(at.x(), pinch.frame.left(), pinch.frame.right()), std::clamp(at.y(), pinch.frame.top(), pinch.frame.bottom())));
    return true;
}
