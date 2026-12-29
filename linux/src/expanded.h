#pragma once

#include <QColor>
#include <QImage>
#include <QObject>
#include <QSize>
#include <functional>
#include <memory>

#include "picturereader.h"

struct _cairo;
struct _cairo_surface;

class Drawing {
public:
    Drawing(QSizeF size, const std::function<bool(_cairo *)> &draw);
    ~Drawing();
    Drawing(const Drawing &) = delete;
    Drawing &operator=(const Drawing &) = delete;

    bool valid() const { return m_surface; }
    QSizeF size() const { return m_size; }
    QImage image(QSize whole, const QRect &part) const;

private:
    QSizeF m_size;
    _cairo_surface *m_surface;
};

struct Expanded {
    Q_GADGET
    Q_PROPERTY(bool table READ isTable CONSTANT)
    Q_PROPERTY(bool diagram READ isDiagram CONSTANT)
    Q_PROPERTY(QString title MEMBER title CONSTANT)
    Q_PROPERTY(QByteArray text MEMBER text CONSTANT)
    Q_PROPERTY(QString folder MEMBER folder CONSTANT)
    Q_PROPERTY(qreal zoom MEMBER zoom CONSTANT)
    Q_PROPERTY(QColor paper MEMBER paper CONSTANT)

public:
    Q_INVOKABLE void copyText() const;
    bool isTable() const { return !drawing && !picture; }
    bool isDiagram() const { return bool(drawing); }

    QString title, folder;
    QByteArray text;
    qreal zoom = 1;
    QColor paper;
    std::shared_ptr<const Drawing> drawing;
    std::shared_ptr<PictureReader> picture;
    QSize size;
    bool vector = false;
};
