#pragma once

#include <QBuffer>
#include <QFile>
#include <QImage>
#include <QImageReader>
#include <optional>

#include "svgmotion.h"

class PictureReader {
public:
    PictureReader(const QString &path, const QByteArray &bytes);

    struct Frame {
        QImage image;
        int index = 0, delay = 0, plays = 0;
        bool same = false;
    };
    QSize size();
    bool vector();
    Frame read(QSize size, int index);
    qint64 held() const { return m_bytes.size() * (m_motion ? 10 : 1) + 2 * m_last.sizeInBytes(); }

private:
    bool open();
    Frame drawMotion(QSize size, int at);
    bool turned() const { return m_reader->transformation() & QImageIOHandler::TransformationRotate90; }

    QByteArray m_bytes;
    QFile m_file;
    QBuffer m_buffer;
    std::optional<QImageReader> m_reader;
    std::optional<SvgMotion> m_motion;
    QImage m_last;
    int m_next = 0, m_count = 0;
};
