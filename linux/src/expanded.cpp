#include "expanded.h"

#include <QClipboard>
#include <QGuiApplication>
#include <cairo.h>

namespace {

constexpr qreal recordedScale = 3;

}

Drawing::Drawing(QSizeF size, const std::function<bool(_cairo *)> &draw) : m_size(size) {
    const cairo_rectangle_t area{0, 0, size.width() * recordedScale, size.height() * recordedScale};
    m_surface = cairo_recording_surface_create(CAIRO_CONTENT_COLOR_ALPHA, &area);
    cairo_t *cairo = cairo_create(m_surface);
    cairo_scale(cairo, recordedScale, recordedScale);
    const bool drawn = draw(cairo) && cairo_status(cairo) == CAIRO_STATUS_SUCCESS;
    cairo_destroy(cairo);
    if (!drawn)
        cairo_surface_destroy(std::exchange(m_surface, nullptr));
}

Drawing::~Drawing() {
    if (m_surface)
        cairo_surface_destroy(m_surface);
}

QImage Drawing::image(QSize whole, const QRect &part) const {
    QImage image(part.size(), QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    cairo_surface_t *target = cairo_image_surface_create_for_data(image.bits(), CAIRO_FORMAT_ARGB32, image.width(), image.height(), int(image.bytesPerLine()));
    cairo_t *cairo = cairo_create(target);
    cairo_translate(cairo, -part.x(), -part.y());
    cairo_scale(cairo, whole.width() / (m_size.width() * recordedScale), whole.height() / (m_size.height() * recordedScale));
    cairo_set_source_surface(cairo, m_surface, 0, 0);
    cairo_paint(cairo);
    cairo_destroy(cairo);
    cairo_surface_destroy(target);
    return image;
}

void Expanded::copyText() const { QGuiApplication::clipboard()->setText(QString::fromUtf8(text)); }
