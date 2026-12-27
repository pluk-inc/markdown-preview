#pragma once

#include <QList>
#include <QPointF>
#include <QPointer>
#include <QQuickItem>

class ScrollMotion {
public:
    QPointF delta(QWheelEvent *event, qreal viewHeight);
    void fingers(QWheelEvent *event, qreal distance);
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
    QPointF m_ahead;
    qreal m_carried = 0;
    ulong m_carriedAt = 0;
};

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
