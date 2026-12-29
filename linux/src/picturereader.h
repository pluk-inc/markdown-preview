#pragma once

#include <QBuffer>
#include <QFile>
#include <QImage>
#include <QImageReader>
#include <optional>

#include "svgplayer.h"

bool motionWanted();

class PictureReader {
public:
    PictureReader(const QString &path, const QByteArray &bytes);

    QSize size();
    bool vector();
    PictureFrame read(QSize size, int index);
    qint64 held() const { return m_bytes.size() * (m_player ? 3 : 1) + 2 * m_last.sizeInBytes() + (m_player ? m_player->held() : 0); }

private:
    bool open();
    bool turned() const { return m_reader->transformation() & QImageIOHandler::TransformationRotate90; }

    QByteArray m_bytes;
    QFile m_file;
    QBuffer m_buffer;
    std::optional<QImageReader> m_reader;
    std::optional<SvgPlayer> m_player;
    QImage m_last;
    int m_next = 0, m_count = 0;
};
