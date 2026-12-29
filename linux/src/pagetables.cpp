#include <algorithm>
#include <cmath>
#include <tuple>

#include "markdownpage.h"
extern "C" {
#include "mdcore.h"
}

namespace {

constexpr qreal approach = 48, approachStep = 12, pillRoom = 72, startSnap = 4;

}

long MarkdownPage::tableNear(const QPointF &pointer, mdcore_table_cell *cell) const {
    QPointF at(pointer.x(), pointer.y() + m_y);
    if (m_table) {
        const qreal left = m_table->frame_x, right = left + m_table->frame_width, top = m_table->frame_y;
        if (at.y() < top && at.y() >= top - approach && at.x() >= std::min(left, right - pillRoom) && at.x() <= std::max(right, left + pillRoom))
            at.setX(std::clamp(at.x(), left + 1, std::max(left + 1, right - 1)));
    }
    for (qreal below = 0; below <= approach; below += approachStep)
        if (const long found = mdcore_table_cell_near(core(), at.x(), at.y() + below, 0, cell))
            return found;
    return 0;
}

void MarkdownPage::updateTable() {
    mdcore_table_cell cell{};
    long found = 0;
    if (m_codePoint && core() && m_hasDocument && !m_showsSource && !m_pressed && !m_figureDrag && !m_columnDrag)
        found = tableNear(*m_codePoint, &cell);
    if (found >= 0)
        showTable(found > 0 ? std::optional(cell) : std::nullopt);
}

void MarkdownPage::showTable(const std::optional<mdcore_table_cell> &table) {
    const auto parts = [](const mdcore_table_cell &one) { return std::tie(one.id, one.frame_x, one.frame_y, one.frame_width, one.frame_height); };
    if (table.has_value() == m_table.has_value() && (!table || parts(*table) == parts(*m_table)))
        return;
    m_table = table;
    emit tableChanged();
}

QVariantMap MarkdownPage::table() const {
    if (!m_table)
        return {};
    return {{"id", qlonglong(m_table->id)}, {"x", m_table->frame_x}, {"y", m_table->frame_y}, {"width", m_table->frame_width}, {"height", m_table->frame_height}};
}

bool MarkdownPage::copyTable(qlonglong id) {
    long length = 0;
    const char *text = core() ? mdcore_table_markdown(core(), id, &length) : nullptr;
    return copyText(text, length);
}

void MarkdownPage::releaseColumn() {
    m_columnDrag.reset();
    showColumnEdge({});
}

void MarkdownPage::releaseTable() {
    releaseColumn();
    showTable({});
}

void MarkdownPage::showColumnEdge(const std::optional<ColumnEdge> &edge) {
    if (edge == m_columnEdge)
        return;
    m_columnEdge = edge;
    if (core() && mdcore_table_edge_show(core(), edge ? edge->first : 0, edge ? edge->second : -1))
        ask();
}

void MarkdownPage::setColumn(const mdcore_table_edge &edge, qreal width) {
    if (!mdcore_table_set_column(core(), edge.id, edge.column, width))
        return;
    stopMotion();
    updateArea();
    ask();
}

bool MarkdownPage::pressColumn(int presses) {
    mdcore_table_edge edge{};
    if (!mdcore_table_edge_at(core(), m_pointer.x(), m_pointer.y() + m_y, &edge))
        return false;
    if (presses > 1) {
        dropColumn();
        if (presses == 2)
            setColumn(edge, 0);
        return true;
    }
    m_columnDrag = {edge, m_pointer.x(), {}};
    showColumnEdge(ColumnEdge{edge.id, edge.column});
    updateCursor();
    updateCode();
    return true;
}

bool MarkdownPage::dragColumn(const QPointF &to) {
    if (!m_columnDrag)
        return false;
    m_pointer = to;
    const auto &edge = m_columnDrag->edge;
    const qreal moved = to.x() - m_columnDrag->from;
    const bool canReturn = edge.width >= edge.least - .01 && edge.width <= edge.most + .01;
    m_columnDrag->width = std::max(1.0, edge.width + (canReturn && std::abs(moved) <= startSnap ? 0 : moved));
    polish();
    return true;
}

void MarkdownPage::moveColumn() {
    if (!m_columnDrag || !m_columnDrag->width)
        return;
    const qreal width = *std::exchange(m_columnDrag->width, {});
    if (core())
        setColumn(m_columnDrag->edge, width);
}

bool MarkdownPage::dropColumn() {
    if (!m_columnDrag)
        return false;
    moveColumn();
    m_columnDrag.reset();
    updateCursor();
    updateCode();
    return true;
}
