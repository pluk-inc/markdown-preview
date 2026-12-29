#pragma once

#include <QPointF>
#include <QPointer>
#include <QQuickItem>

class ScrollMotion {
public:
    static constexpr qreal doubleClickZoom = 2;
    static qreal zoomOf(qreal up);
    qreal zoomUp(QWheelEvent *event);
    QPointF fingers(QWheelEvent *event);
    QPointF delta(QWheelEvent *event, qreal lineHeight);

private:
    QPointF m_ahead;
};

class SmoothScroll : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(QQuickItem *view READ view WRITE setView NOTIFY viewChanged)
    Q_PROPERTY(qreal lineHeight MEMBER m_lineHeight NOTIFY lineHeightChanged)

public:
    using QQuickItem::QQuickItem;
    QQuickItem *view() const { return m_view; }
    void setView(QQuickItem *view);

signals:
    void viewChanged();
    void lineHeightChanged();

protected:
    void wheelEvent(QWheelEvent *event) override;

private:
    void scrollBy(qreal distance);

    QPointer<QQuickItem> m_view;
    ScrollMotion m_motion;
    qreal m_lineHeight = 0;
};
