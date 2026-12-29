#include <QRegularExpression>
#include <QThread>
#include <QUrl>
#include <cairo.h>

#include "markdownpage.h"
extern "C" {
#include "mdcore.h"
}

namespace {

constexpr int headingTries = 50;

QSizeF ownSize(const QByteArray &svg) {
    static const QRegularExpression viewBox(R"re(\bviewBox=["']\s*\S+[\s,]+\S+[\s,]+([0-9.]+)[\s,]+([0-9.]+))re");
    const auto found = viewBox.match(QString::fromUtf8(svg.left(svg.indexOf('>') + 1)));
    return {found.captured(1).toDouble(), found.captured(2).toDouble()};
}

}

QString MarkdownPage::sectionAt(qreal y) const {
    long heading = mdcore_heading_at(core(), y);
    for (int i = 0; i < headingTries && heading == -2; ++i) {
        QThread::msleep(1);
        heading = mdcore_heading_at(core(), y);
    }
    return heading >= 0 ? m_headings.value(heading).toMap().value("title").toString() : QString();
}

void MarkdownPage::expandTable(qlonglong id) {
    long length = 0;
    const char *markdown = core() ? mdcore_table_markdown(core(), id, &length) : nullptr;
    if (!markdown)
        return;
    Expanded table;
    table.text = QByteArray(markdown, length);
    table.title = sectionAt(m_table && m_table->id == id ? m_table->frame_y : m_y);
    table.folder = m_folder;
    table.zoom = m_zoom;
    ++m_expansion;
    emit expandRequested(table);
}

void MarkdownPage::expandFigure(qlonglong id) {
    mdcore_figure figure;
    double width = 0, height = 0;
    if (!core() || !mdcore_figure_place(core(), id, &figure) || !mdcore_figure_picture(core(), id, nullptr, &width, &height) || width <= 0 || height <= 0)
        return;
    long length = 0;
    const char *markup = mdcore_figure_markup(core(), id, &length);
    QSizeF size = ownSize(QByteArray(markup, markup ? length : 0));
    if (size.isEmpty())
        size = {width, height};
    const auto drawing = std::make_shared<Drawing>(size, [&](cairo_t *cairo) {
        cairo_scale(cairo, size.width() / width, size.height() / height);
        return mdcore_figure_picture(core(), id, cairo, &width, &height);
    });
    if (!drawing->valid())
        return;
    Expanded diagram;
    diagram.drawing = drawing;
    if (m_theme)
        diagram.paper = m_theme->background();
    const char *source = mdcore_figure_source(core(), id, &length);
    diagram.text = QByteArray(source, source ? length : 0);
    diagram.title = sectionAt(figure.y);
    ++m_expansion;
    emit expandRequested(diagram);
}

void MarkdownPage::updatePicture() {
    std::optional<PagePicture> picture;
    if (m_codePoint && core() && m_hasDocument && !m_pressed && !m_showsSource) {
        const QPointF at(m_codePoint->x(), m_codePoint->y() + m_y);
        const mdcore_pointer shape = mdcore_pointer_shape(core(), at.x(), at.y(), nullptr, nullptr);
        if (shape == MDCORE_POINTER_BUSY)
            return;
        if (shape == MDCORE_POINTER_DEFAULT || shape == MDCORE_POINTER_PICTURE || shape == MDCORE_POINTER_COLUMN)
            picture = pictureAt(at);
    }
    if (picture == m_picture)
        return;
    m_picture = picture;
    emit pictureChanged();
}

std::optional<MarkdownPage::PagePicture> MarkdownPage::pictureAt(const QPointF &at) const {
    mdcore_image image{};
    long wide = 0, high = 0;
    if (!mdcore_image_at(core(), at.x(), at.y(), &image) || !mdcore_image_shown(core(), image.address, image.address_length, &wide, &high))
        return {};
    return PagePicture{QRectF(image.x, image.y, image.width, image.height), QByteArray(image.address, image.address_length),
                       QString::fromUtf8(image.alt, image.alt_length)};
}

QVariantMap MarkdownPage::pointedPicture() const {
    if (!m_picture)
        return {};
    const QRectF &frame = m_picture->frame;
    return {{"x", frame.x()}, {"y", frame.y()}, {"width", frame.width()}, {"height", frame.height()}};
}

bool MarkdownPage::pressPicture(const QPointF &at) {
    long length = 0;
    if (m_editing || mdcore_link_at(core(), at.x(), at.y(), &length))
        return false;
    const auto picture = pictureAt(at);
    if (!picture)
        return false;
    mdcore_select_none(core());
    selectionMoved();
    ask();
    expand(*picture);
    return true;
}

void MarkdownPage::expandPicture() {
    if (m_picture)
        expand(*m_picture);
}

void MarkdownPage::expand(const PagePicture &picture) {
    const QUrl url(QString::fromUtf8(picture.address));
    const QString name = url.scheme() == "data" ? QString() : url.fileName(QUrl::FullyDecoded);
    sizePicture(picture.address, true, [this, title = name.isEmpty() ? picture.alt : name, expansion = ++m_expansion](const ImageSize &found, const Reader &reader) {
        if (found.size.isEmpty() || expansion != m_expansion)
            return;
        Expanded expanded;
        expanded.size = found.size;
        expanded.vector = found.vector;
        expanded.picture = reader;
        expanded.title = title;
        emit expandRequested(expanded);
    });
}
