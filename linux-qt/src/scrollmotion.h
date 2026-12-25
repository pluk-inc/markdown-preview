#pragma once

#include <QList>
#include <QPointF>
#include <QPointer>
#include <QQuickItem>

// The scroll of GTK 4 (gtkscrolledwindow.c) for a wheel and a touchpad, so
// what scrolls feels as it does there. It knows distances and no view.
class ScrollMotion {
public:
    // How far the event moves what is below the pointer, in points.
    QPointF delta(QWheelEvent *event, qreal viewHeight);
    // The fingers moved the view down by `distance`, or left the touchpad.
    void fingers(QWheelEvent *event, qreal distance);
    // How far a flick goes on in this time.
    qreal advance(qreal seconds);
    void stop() { m_velocity = m_carried = 0; }
    bool moving() const { return m_velocity != 0; }

private:
    struct Move {
        ulong time;
        qreal distance;
    };
    QList<Move> m_moves;
    qreal m_velocity = 0;
    // How far the view is ahead of the whole points that Qt counts.
    QPointF m_ahead;
    // The speed of the flick that these fingers stopped, and when.
    qreal m_carried = 0;
    ulong m_carriedAt = 0;
};

// Gives a Flickable that scroll. It lies over the view and takes only the
// wheel; `advance` runs once for each frame while `moving`.
class SmoothScroll : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(QQuickItem *view READ view WRITE setView NOTIFY viewChanged)
    Q_PROPERTY(bool moving READ moving NOTIFY movingChanged)

public:
    using QQuickItem::QQuickItem;
    QQuickItem *view() const { return m_view; }
    void setView(QQuickItem *view);
    bool moving() const { return m_moving; }
    Q_INVOKABLE void advance(qreal seconds);
    Q_INVOKABLE void stop();

signals:
    void viewChanged();
    void movingChanged();

protected:
    void wheelEvent(QWheelEvent *event) override;

private:
    bool scrollBy(qreal distance);
    void updateMoving();

    QPointer<QQuickItem> m_view;
    ScrollMotion m_motion;
    bool m_moving = false;
};
