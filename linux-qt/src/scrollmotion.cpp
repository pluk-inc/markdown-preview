#include "scrollmotion.h"

#include <algorithm>
#include <cmath>

#include <QGuiApplication>
#include <QWheelEvent>

namespace {

constexpr qreal touchpadSpeed = 2.5; // points for each point that the fingers move
constexpr qreal friction = 4;        // how fast a flick of the touchpad slows down, per second
constexpr ulong flickTime = 150;     // milliseconds at the end of a gesture that make its speed
constexpr qreal addsFrom = .33, addsMost = 6; // how a flick adds to the one before it

} // namespace

QPointF ScrollMotion::delta(QWheelEvent *event, qreal viewHeight) {
    QPointF delta;
    if (event->phase() == Qt::NoScrollPhase) {
        // One notch of a wheel goes further in a taller view.
        delta = QPointF(event->angleDelta()) / 120 * std::pow(viewHeight, 2.0 / 3);
    } else {
        // Qt rounds the points to whole ones, which shows in a slow scroll. On
        // Wayland the angle is the same movement, in twelfths of a point, but
        // its rounding adds up: the whole points say where it must be.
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

void ScrollMotion::fingers(QWheelEvent *event, qreal distance) {
    const ulong now = event->timestamp();
    const bool ends = event->phase() == Qt::ScrollEnd;
    if (event->phase() == Qt::ScrollBegin)
        m_moves.clear();
    // The speed that the view has now counts for the next flick.
    if (distance != 0 && m_velocity != 0) {
        m_carried = m_velocity;
        m_carriedAt = now;
        m_velocity = 0;
    }
    // The end counts as a move too, so fingers that rest first slow a flick.
    while (!m_moves.isEmpty() && m_moves.first().time + flickTime < now)
        m_moves.removeFirst();
    if (distance != 0)
        m_moves.append({now, distance});
    if (!ends || m_moves.isEmpty())
        return;

    const ulong first = m_moves.first().time;
    qreal sum = 0;
    for (const Move &move : std::as_const(m_moves))
        sum += move.distance;
    m_moves.clear();
    qreal velocity = now > first ? sum * 1000 / (now - first) : 0;
    // Flicks one after the other get faster, as long as they go the same way.
    const qreal before = m_carried * std::exp(-friction * (now - m_carriedAt) / 1000.0);
    if (before != 0 && velocity / before >= addsFrom)
        velocity += before * std::min((velocity / before - addsFrom) / (1 - addsFrom), addsMost);
    m_carried = 0;
    m_velocity = velocity;
}

qreal ScrollMotion::advance(qreal seconds) {
    const qreal slower = m_velocity * std::exp(-friction * seconds);
    const qreal distance = (m_velocity - slower) / friction;
    m_velocity = std::abs(slower) >= .1 ? slower : 0;
    return distance;
}

void SmoothScroll::setView(QQuickItem *view) {
    if (view == m_view)
        return;
    m_view = view;
    stop();
    emit viewChanged();
}

bool SmoothScroll::scrollBy(qreal distance) {
    if (!m_view)
        return false;
    const auto number = [&](const char *name) { return m_view->property(name).toReal(); };
    const qreal top = number("originY") - number("topMargin");
    const qreal lowest = std::max(top, number("originY") + number("contentHeight") + number("bottomMargin") - m_view->height());
    const qreal before = number("contentY"), y = std::clamp(before + distance, top, lowest);
    return y != before && m_view->setProperty("contentY", y);
}

void SmoothScroll::wheelEvent(QWheelEvent *event) {
    event->accept();
    const QPointF delta = m_motion.delta(event, height());
    const qreal distance = std::abs(delta.x()) > std::abs(delta.y()) ? 0 : -delta.y();
    if (event->phase() == Qt::NoScrollPhase)
        m_motion.stop();
    else
        m_motion.fingers(event, distance);
    if (distance != 0)
        scrollBy(distance);
    updateMoving();
}

void SmoothScroll::advance(qreal seconds) {
    if (m_motion.moving() && !scrollBy(m_motion.advance(std::clamp(seconds, 0.0, .05))) && seconds > 0)
        m_motion.stop();
    updateMoving();
}

void SmoothScroll::stop() {
    m_motion.stop();
    updateMoving();
}

void SmoothScroll::updateMoving() {
    if (m_motion.moving() == m_moving)
        return;
    m_moving = !m_moving;
    emit movingChanged();
}
