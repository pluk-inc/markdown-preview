#pragma once

#include <QElapsedTimer>
#include <QPointer>
#include <QQuickItem>
#include <QTimer>

#include "expanded.h"
#include "scrollmotion.h"

class PictureCanvas : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(int percent READ percent NOTIFY viewChanged)

public:
    explicit PictureCanvas(QQuickItem *parent = nullptr);

    int percent() const { return qRound(m_scale * 100); }
    QRectF place() const { return {m_at, m_size * m_scale}; }
    QSize drawnSize() const { return m_shown.whole; }
    int drawnFrame() const { return m_shown.frame; }

    Q_INVOKABLE void show(const Expanded &item);
    Q_INVOKABLE void zoom(qreal factor);
    Q_INVOKABLE void fit();
    Q_INVOKABLE bool copy() const;

signals:
    void viewChanged();

protected:
    bool event(QEvent *event) override;
    bool eventFilter(QObject *watched, QEvent *event) override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    void wheelEvent(QWheelEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;

private:
    struct Part {
        QSize whole;
        QRect part;
        int frame = 0;
        bool operator==(const Part &other) const { return whole == other.whole && part == other.part && frame == other.frame; }
    };
    qreal pixels() const;
    qreal fittingScale() const;
    void zoomAt(qreal factor, const QPointF &at);
    void moved();
    Part wanted() const;
    void draw();
    void drawn(const Part &part, const PictureFrame &frame);
    void playNext();

    Expanded m_item;
    QSizeF m_size;
    qreal m_scale = 1;
    QPointF m_at, m_last;
    bool m_fits = true, m_drags = false;

    QImage m_image;
    Part m_shown;
    bool m_fresh = false, m_draws = false;
    quint64 m_number = 0;
    int m_frame = 0, m_delay = 0, m_played = 0;
    QTimer m_next;
    QElapsedTimer m_since;
    QPointer<QQuickWindow> m_window;
    ScrollMotion m_motion;
};
