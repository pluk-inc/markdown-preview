#include "scrollmotion.h"

#include <algorithm>
#include <cmath>

#include <QFontInfo>
#include <QGuiApplication>
#include <QWheelEvent>

namespace {

constexpr qreal touchpadSpeed = 3, wheelLines = 3;
constexpr qreal listLineHeight = 1.6;

}

QPointF ScrollMotion::delta(QWheelEvent *event, qreal lineHeight) {
    QPointF delta;
    if (event->phase() == Qt::NoScrollPhase) {
        delta = QPointF(event->angleDelta()) / 120 * wheelLines * lineHeight;
    } else {
        static const bool wayland = QGuiApplication::platformName().startsWith("wayland");
        const QPointF points = event->pixelDelta();
        if (event->phase() == Qt::ScrollBegin)
            m_ahead = {};
        delta = points;
        if (wayland) {
            const QPointF ahead = m_ahead + QPointF(event->angleDelta()) / 12 - points;
            const QPointF kept(std::clamp(ahead.x(), -.5, .5), std::clamp(ahead.y(), -.5, .5));
            delta = points + kept - m_ahead;
            m_ahead = kept;
        }
        delta *= touchpadSpeed;
    }
    return event->modifiers() & Qt::ShiftModifier ? delta.transposed() : delta;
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
    const QPointF delta = m_motion.delta(event, QFontInfo(QGuiApplication::font()).pixelSize() * listLineHeight);
    if (delta.y() != 0 && std::abs(delta.x()) <= std::abs(delta.y()))
        scrollBy(-delta.y());
}
