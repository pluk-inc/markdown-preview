#pragma once

#include <QBuffer>
#include <QFile>
#include <QImage>
#include <QImageReader>
#include <optional>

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
    qint64 held() const { return m_bytes.size() + 2 * m_last.sizeInBytes(); }

private:
    bool open();
    bool turned() const { return m_reader->transformation() & QImageIOHandler::TransformationRotate90; }

    QByteArray m_bytes;
    QFile m_file;
    QBuffer m_buffer;
    std::optional<QImageReader> m_reader;
    QImage m_last;
    int m_next = 0, m_count = 0;
};
