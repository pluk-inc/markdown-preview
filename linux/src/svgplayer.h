#pragma once

#include <QFuture>
#include <QHash>
#include <QImage>

#include "svgmotion.h"

struct PictureFrame {
    QImage image;
    int index = 0, delay = 0, plays = 0;
    bool same = false;
};

class SvgPlayer {
public:
    explicit SvgPlayer(SvgMotion motion) : m_motion(std::move(motion)) {}

    PictureFrame read(QSize size, int index);
    qint64 held() const { return 2 * m_last.sizeInBytes() + m_bytes; }

private:
    QFuture<QByteArray> drawn(int index);

    SvgMotion m_motion;
    QHash<int, QFuture<QByteArray>> m_frames;
    QHash<QByteArray, QFuture<QByteArray>> m_drawn;
    QByteArray m_shown;
    QSize m_size;
    qint64 m_bytes = 0;
    QImage m_last;
};
