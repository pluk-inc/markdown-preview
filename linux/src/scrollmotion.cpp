#include "scrollmotion.h"

#include <algorithm>
#include <cmath>

#include <QGuiApplication>
#include <QWheelEvent>

namespace {

constexpr qreal touchpadSpeed = 3, wheelLines = 3;
constexpr qreal wheelStep = 40, wheelZoom = .01, touchpadZoom = 2.5;

}

QPointF ScrollMotion::fingers(QWheelEvent *event) {
    static const bool wayland = QGuiApplication::platformName().startsWith("wayland");
    const QPointF points = event->pixelDelta();
    if (event->phase() == Qt::ScrollBegin)
        m_ahead = {};
    QPointF moved = points;
    if (wayland) {
        const QPointF ahead = m_ahead + QPointF(event->angleDelta()) / 12 - points;
        const QPointF kept(std::clamp(ahead.x(), -.5, .5), std::clamp(ahead.y(), -.5, .5));
        moved = points + kept - m_ahead;
        m_ahead = kept;
    }
    return event->modifiers() & Qt::ShiftModifier ? moved.transposed() : moved;
}

QPointF ScrollMotion::delta(QWheelEvent *event, qreal lineHeight) {
    if (event->phase() != Qt::NoScrollPhase)
        return fingers(event) * touchpadSpeed;
    const QPointF turned = QPointF(event->angleDelta()) / 120 * wheelLines * lineHeight;
    return event->modifiers() & Qt::ShiftModifier ? turned.transposed() : turned;
}

qreal ScrollMotion::zoomOf(qreal up) { return std::exp(up * wheelZoom); }

qreal ScrollMotion::zoomUp(QWheelEvent *event) {
    if (event->phase() == Qt::NoScrollPhase)
        return event->angleDelta().y() / 120.0 * wheelStep;
    const QPointF moved = fingers(event) * touchpadZoom;
    return event->modifiers() & Qt::ShiftModifier ? moved.x() : moved.y();
}

void SmoothScroll::setView(QQuickItem *view) {
    if (view == m_view)
        return;
    m_view = view;
    emit viewChanged();
}

void SmoothScroll::scrollBy(qreal distance) {
    if (!m_view)
        return;
    const auto number = [&](const char *name) { return m_view->property(name).toReal(); };
    const qreal top = number("originY") - number("topMargin");
    const qreal lowest = std::max(top, number("originY") + number("contentHeight") + number("bottomMargin") - m_view->height());
    m_view->setProperty("contentY", std::clamp(number("contentY") + distance, top, lowest));
}

void SmoothScroll::wheelEvent(QWheelEvent *event) {
    event->accept();
    const QPointF delta = m_motion.delta(event, m_lineHeight);
    if (delta.y() != 0 && std::abs(delta.x()) <= std::abs(delta.y()))
        scrollBy(-delta.y());
}
