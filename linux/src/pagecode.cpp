#include <QClipboard>
#include <QGuiApplication>
#include <algorithm>
#include <utility>

#include "codelanguages.h"
#include "markdownpage.h"
extern "C" {
#include "mdcore.h"
}

void MarkdownPage::pointAtCode(qreal x, qreal y) {
    m_codePoint = QPointF(x, y);
    updateCode();
}

void MarkdownPage::leaveCode() {
    m_codePoint.reset();
    updateCode();
    if (!m_columnDrag)
        showColumnEdge({});
}

void MarkdownPage::findWideBlocks() {
    m_wide.resize(8);
    long count = mdcore_scrolling_codes(core(), m_y, m_y + height(), m_wide.data(), long(m_wide.size()));
    if (count > long(m_wide.size())) {
        m_wide.resize(count);
        count = std::min(count, mdcore_scrolling_codes(core(), m_y, m_y + height(), m_wide.data(), count));
    }
    m_wide.resize(std::max(0L, count));
}

void MarkdownPage::updateCode() {
    updateFigure();
    updateTable();
    updatePicture();
    QVariantMap block, wide;
    if (m_codePoint && core() && m_hasDocument && !m_pressed && !(m_source && m_editing)) {
        const QPointF at(m_codePoint->x(), m_codePoint->y() + m_y);
        for (const auto &one : m_wide)
            if (QRectF(one.x, one.y, one.width, one.height).contains(at))
                wide = {{"id", qlonglong(one.id)}, {"x", one.x}, {"y", one.y}, {"width", one.width}, {"height", one.height},
                        {"at", one.scroll_x}, {"most", one.most_x}};
        mdcore_code_block code{};
        const long found = mdcore_code_block_at(core(), at.x(), at.y(), &code);
        if (found < 0)
            return;
        if (found > 0) {
            const QString word = QString::fromUtf8(code.language, std::min(code.language_length, long(sizeof code.language)));
            block = {{"id", qlonglong(code.id)}, {"x", code.x}, {"y", code.y}, {"width", code.width}, {"height", code.height},
                     {"wrapped", code.wrapped}, {"fenced", code.fenced}, {"language", word}, {"name", CodeLanguages::name(word)}};
        }
    }
    showCode(block, wide);
}

void MarkdownPage::showCode(const QVariantMap &block, const QVariantMap &wide) {
    if (block == m_codeBlock && wide == m_wideBlock)
        return;
    m_codeBlock = block;
    m_wideBlock = wide;
    emit codeChanged();
}

void MarkdownPage::forgetCode() {
    m_wide.clear();
    showCode({}, {});
    releaseFigure();
    releaseTable();
    if (std::exchange(m_picture, {}))
        emit pictureChanged();
    showFigure({});
}

bool MarkdownPage::copyCode(qlonglong id) {
    long length = 0;
    const char *text = core() ? mdcore_code_text(core(), id, &length) : nullptr;
    return copyText(text, length);
}

bool MarkdownPage::copyText(const char *text, long length) {
    if (text)
        QGuiApplication::clipboard()->setText(QString::fromUtf8(text, length));
    return text;
}

void MarkdownPage::wrapCode(qlonglong id, bool wrapped) {
    if (!core() || !mdcore_code_set_wrapped(core(), id, wrapped))
        return;
    stopMotion();
    updateArea();
    ask();
}

void MarkdownPage::scrollCode(qlonglong id, qreal to) {
    if (core() && mdcore_code_scroll_to(core(), id, to))
        ask();
}

QVariantList MarkdownPage::codeLanguages(const QString &query, const QString &current) const {
    return CodeLanguages::matching(query, current);
}

bool MarkdownPage::setCodeLanguage(qlonglong id, const QString &language) {
    if (!canEdit())
        return false;
    long length = 0;
    const char *now = mdcore_code_language(core(), id, &length);
    if (!now)
        return false;
    if (CodeLanguages::same(QString::fromUtf8(now, length), language))
        return true;
    endPreedit();
    const QByteArray word = language.toUtf8();
    if (!mdcore_code_set_language(core(), id, word.constData(), word.size()))
        return false;
    edited(false);
    return true;
}
