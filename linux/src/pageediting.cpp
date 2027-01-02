#include "markdownpage.h"

#include <QClipboard>
#include <QGuiApplication>
#include <QInputMethod>
#include <QInputMethodEvent>
#include <QKeyEvent>
#include <QQuickWindow>
#include <QStyleHints>

namespace {

constexpr qreal caretRoom = 24;
constexpr int mostLinesOfPage = 400;

const QHash<QString, int> styles{{"bold", MDCORE_FORMAT_BOLD}, {"italic", MDCORE_FORMAT_ITALIC}, {"strike", MDCORE_FORMAT_STRIKE}, {"code", MDCORE_FORMAT_CODE}};
const QHash<QString, int> lists{{"bullet", MDCORE_LIST_BULLET}, {"ordered", MDCORE_LIST_ORDERED}, {"task", MDCORE_LIST_TASK}};
const QHash<QString, int> blocks{{"plain", MDCORE_BLOCK_NONE}, {"fence", MDCORE_BLOCK_PLAIN}};

}

void MarkdownPage::setEditing(bool editing) {
    if (editing == m_editing)
        return;
    endPreedit();
    m_editing = editing;
    dropFigure();
    setFlag(ItemAcceptsInputMethod, editing);
    if (core()) {
        showSource();
        if (editing) {
            stopMotion();
            placeCaret();
        } else {
            mdcore_caret_clear(core());
            mdcore_select_none(core());
        }
        updateArea();
        updateSelection();
        ask();
    }
    updateKeys();
    updateFormat();
    emit editingChanged();
}

void MarkdownPage::setSource(bool source) {
    if (source == m_source)
        return;
    m_source = source;
    if (core())
        showSource();
    emit sourceChanged();
}

void MarkdownPage::showSource() {
    const bool shows = m_editing && m_source;
    if (shows == m_showsSource)
        return;
    endPreedit();
    stopMotion();
    releaseColumn();
    m_showsSource = shows;
    mdcore_set_source_mode(core(), shows);
    updateArea();
    if (m_editing && !hasCaret())
        placeCaret();
    updateSelection();
    updateFind();
    updateFormat();
    ask();
}

QByteArray MarkdownPage::markdown() const {
    if (!core())
        return m_markdown;
    long length = 0;
    const char *text = mdcore_source(core(), &length);
    return text ? QByteArray(text, length) : QByteArray();
}

bool MarkdownPage::hasCaret() const { return core() && mdcore_caret_offset(core()) >= 0; }

void MarkdownPage::placeCaret(bool now) {
    m_caretWaits = m_fitted.scale == 0 || !m_hasDocument;
    if (m_caretWaits || !m_editing)
        return;
    const qreal top = m_y + (m_y > m_top ? mdcore_header_over(core(), m_y) + caretRoom : 0);
    const auto place = [&] { return mdcore_caret_set_in(core(), top, std::max(top, m_y + height() - caretRoom)); };
    m_caretWaits = !place() && !(now && mdcore_block_lay_out(core(), 0) && place());
    if (!m_caretWaits)
        caretMoved();
}

void MarkdownPage::takeCaret(const QPointF &at, bool extend) {
    long from = -1, to = -1;
    const long caret = mdcore_caret_offset(core());
    const long there = extend && caret >= 0 ? mdcore_source_at(core(), at.x(), mdcore_shown_y(core(), at.y()), nullptr) : -1;
    if (there >= 0 && mdcore_selection_range(core(), &from, &to))
        mdcore_select_range(core(), caret == from ? to : from, there, false);
    else
        mdcore_caret_set(core(), at.x(), at.y());
    m_caretWaits = m_caretWaits && !hasCaret();
}

bool MarkdownPage::hasKeys() const { return hasActiveFocus() && window() && window()->isActive(); }

void MarkdownPage::updateKeys() {
    if (!core())
        return;
    mdcore_set_focused(core(), !m_editing || hasKeys());
    showCaret(true);
}

void MarkdownPage::showCaret(bool restart) {
    if (!core())
        return;
    const bool keys = m_editing && hasKeys();
    const int flash = QGuiApplication::styleHints()->cursorFlashTime();
    if (restart) {
        m_caretOn = true;
        m_caretStill.start();
        if (keys && flash > 0)
            m_blink.start(flash / 2);
        else
            m_blink.stop();
    }
    mdcore_caret_show(core(), keys && m_caretOn);
    ask();
}

void MarkdownPage::caretMoved() {
    updateArea();
    double x = 0, y = 0, high = 0;
    if (mdcore_caret_rect(core(), &x, &y, &high)) {
        const double above = mdcore_header_over(core(), y) + caretRoom;
        if (y - above < m_y)
            jumpTo(y - above);
        else if (y + high + caretRoom > m_y + height())
            jumpTo(y + high + caretRoom - height());
    }
    selectionMoved();
    showCaret(true);
    updateInputMethod(Qt::ImCursorRectangle | Qt::ImEnabled);
}

void MarkdownPage::edited(bool toCaret) {
    releaseFigure();
    releaseColumn();
    updateHeadings();
    updateFind();
    if (toCaret) {
        caretMoved();
    } else {
        updateArea();
        selectionMoved();
        ask();
    }
    emit textChanged();
}

void MarkdownPage::endPreedit() {
    if (m_preedit.start < 0)
        return;
    QGuiApplication::inputMethod()->commit();
    if (m_preedit.start < 0)
        return;
    m_preedit = {};
    QGuiApplication::inputMethod()->reset();
}

void MarkdownPage::insert(const QString &text, bool typed) {
    if (!canEdit() || !hasCaret() || text.isEmpty())
        return;
    const QByteArray bytes = text.toUtf8();
    if (typed ? mdcore_insert(core(), bytes.constData(), bytes.size()) : mdcore_paste(core(), bytes.constData(), bytes.size()))
        edited();
}

MarkdownPage::Command MarkdownPage::command(const QKeyEvent *event) {
    const auto held = event->modifiers() & ~(Qt::KeypadModifier | Qt::GroupSwitchModifier);
    const bool control = held & Qt::ControlModifier, shift = held & Qt::ShiftModifier, alt = held & (Qt::AltModifier | Qt::MetaModifier);
    if (event->matches(QKeySequence::Undo))
        return {Key::Undo};
    if (event->matches(QKeySequence::Redo) || (control && !shift && !alt && event->key() == Qt::Key_Y))
        return {Key::Redo};
    if (event->matches(QKeySequence::Cut))
        return {Key::Cut};
    if (event->matches(QKeySequence::Copy))
        return {Key::Copy};
    if (event->matches(QKeySequence::Paste))
        return {Key::Paste};
    if (event->matches(QKeySequence::SelectAll))
        return {Key::SelectAll};
    if (!alt) {
        switch (event->key()) {
        case Qt::Key_Left:
            return {Key::Move, control ? MDCORE_MOVE_WORD_LEFT : MDCORE_MOVE_LEFT, shift};
        case Qt::Key_Right:
            return {Key::Move, control ? MDCORE_MOVE_WORD_RIGHT : MDCORE_MOVE_RIGHT, shift};
        case Qt::Key_Up:
            return {Key::Move, control ? MDCORE_MOVE_PARAGRAPH_START : MDCORE_MOVE_UP, shift};
        case Qt::Key_Down:
            return {Key::Move, control ? MDCORE_MOVE_PARAGRAPH_END : MDCORE_MOVE_DOWN, shift};
        case Qt::Key_Home:
            return {Key::Move, control ? MDCORE_MOVE_DOCUMENT_START : MDCORE_MOVE_LINE_START, shift};
        case Qt::Key_End:
            return {Key::Move, control ? MDCORE_MOVE_DOCUMENT_END : MDCORE_MOVE_LINE_END, shift};
        case Qt::Key_PageUp:
            return {Key::Page, -1, shift};
        case Qt::Key_PageDown:
            return {Key::Page, 1, shift};
        case Qt::Key_Backspace:
            return {Key::Delete, control ? MDCORE_MOVE_WORD_LEFT : MDCORE_MOVE_LEFT};
        case Qt::Key_Delete:
            return {Key::Delete, control ? MDCORE_MOVE_WORD_RIGHT : MDCORE_MOVE_RIGHT};
        case Qt::Key_Return:
        case Qt::Key_Enter:
            return control ? Command{} : Command{Key::Break};
        case Qt::Key_Tab:
            return control ? Command{} : Command{shift ? Key::Outdent : Key::Indent};
        case Qt::Key_Backtab:
            return control ? Command{} : Command{Key::Outdent};
        default:
            break;
        }
    }
    const QString text = event->text();
    const bool plain = !control && !alt;
    const bool thirdLevel = control && (held & Qt::AltModifier);
    if (!text.isEmpty() && (plain || thirdLevel) && text.at(0).isPrint())
        return {Key::Text};
    return {};
}

bool MarkdownPage::event(QEvent *event) {
    if (event->type() == QEvent::ShortcutOverride && canEdit() && command(static_cast<QKeyEvent *>(event)).key != Key::None) {
        event->accept();
        return true;
    }
    if (event->type() == QEvent::NativeGesture) {
        event->setAccepted(pinchFigure(static_cast<QNativeGestureEvent *>(event)));
        return true;
    }
    return QQuickItem::event(event);
}

void MarkdownPage::keyPressEvent(QKeyEvent *event) {
    const Command key = canEdit() ? command(event) : Command{};
    if (key.key == Key::None) {
        QQuickItem::keyPressEvent(event);
        return;
    }
    event->accept();
    if (!hasCaret())
        placeCaret(true);
    m_preedit = {};
    switch (key.key) {
    case Key::Text:
        insert(event->text(), true);
        break;
    case Key::Move:
        if (mdcore_caret_move(core(), mdcore_move(key.value), key.extend))
            caretMoved();
        else if (key.value == MDCORE_MOVE_DOWN && !key.extend && mdcore_paragraph_below(core()))
            edited();
        break;
    case Key::Page:
        movePage(key.value, key.extend);
        break;
    case Key::Delete:
        if (mdcore_delete(core(), mdcore_move(key.value)))
            edited();
        else
            caretMoved();
        break;
    case Key::Break:
        mdcore_insert_break(core());
        edited();
        break;
    case Key::Indent:
    case Key::Outdent:
        if (mdcore_indent(core(), key.key == Key::Outdent))
            edited();
        break;
    case Key::Undo:
        undo();
        break;
    case Key::Redo:
        redo();
        break;
    case Key::Cut:
        cut();
        break;
    case Key::Copy:
        copy();
        break;
    case Key::Paste:
        paste();
        break;
    case Key::SelectAll:
        selectAll();
        break;
    case Key::None:
        break;
    }
}

void MarkdownPage::movePage(int pages, bool extend) {
    double x = 0, from = 0, high = 0, y = 0;
    if (!mdcore_caret_rect(core(), &x, &from, &high))
        return;
    const qreal far = std::max(height() - pageOverlap, high);
    for (int i = 0; i < mostLinesOfPage; ++i) {
        if (!mdcore_caret_move(core(), pages < 0 ? MDCORE_MOVE_UP : MDCORE_MOVE_DOWN, extend) || mdcore_caret_off_edge(core()))
            break;
        if (mdcore_caret_rect(core(), &x, &y, &high) && std::abs(y - from) >= far)
            break;
    }
    setY(m_y + pages * far);
    caretMoved();
}

void MarkdownPage::cut() {
    if (!canEdit() || !mdcore_has_selection(core()) || !mdcore_delete(core(), MDCORE_MOVE_LEFT))
        return;
    long length = 0;
    if (const char *text = mdcore_deleted_text(core(), &length); text && length > 0)
        copyText(text, length);
    edited();
}

void MarkdownPage::paste() { insert(QGuiApplication::clipboard()->text(), false); }

void MarkdownPage::undo() {
    endPreedit();
    if (canEdit() && mdcore_undo(core()))
        edited();
}

void MarkdownPage::redo() {
    endPreedit();
    if (canEdit() && mdcore_redo(core()))
        edited();
}

bool MarkdownPage::toggleTask(const QPointF &at) {
    mdcore_task tasks[64];
    const long count = std::min(64L, mdcore_tasks(core(), at.y() - 40, at.y() + 40, tasks, 64));
    for (long i = 0; i < count; ++i) {
        const auto &task = tasks[i];
        if (!QRectF(task.x, task.y, task.size, task.size).adjusted(-3, -3, 3, 3).contains(at))
            continue;
        if (mdcore_set_task_checked(core(), task.line, !task.checked)) {
            updateFormat();
            ask();
            emit textChanged();
        }
        return true;
    }
    return false;
}

bool MarkdownPage::insertTable() {
    const QByteArray first = tr("Column %1").arg(1).toUtf8(), second = tr("Column %1").arg(2).toUtf8();
    return mdcore_insert_table(core(), first.constData(), first.size(), second.constData(), second.size());
}

void MarkdownPage::apply(const QString &command) {
    if (!canEdit())
        return;
    endPreedit();
    if (!hasCaret())
        placeCaret();
    bool done = false;
    if (styles.contains(command))
        done = mdcore_format_toggle(core(), styles[command]);
    else if (lists.contains(command))
        done = mdcore_format_list(core(), lists[command], true);
    else if (command == "table")
        done = insertTable();
    else if (blocks.contains(command))
        done = mdcore_format_block(core(), blocks[command], "", 0);
    else if (command == "quote")
        done = mdcore_format_quote(core());
    else if (command.size() == 2 && command[0] == 'h')
        done = mdcore_format_heading(core(), command[1].digitValue());
    if (done)
        edited();
}

QVariantMap MarkdownPage::linkRange() {
    long from = -1, to = -1, length = 0;
    if (!canEdit())
        return {};
    endPreedit();
    const char *text = mdcore_link_selection(core(), true, &from, &to, &length);
    if (from < 0)
        return {};
    return {{"text", text ? QString::fromUtf8(text, length) : QString()}, {"from", int(from)}, {"to", int(to)}};
}

void MarkdownPage::insertLink(const QString &text, const QString &address, int from, int to) {
    const QByteArray label = text.toUtf8(), target = address.trimmed().toUtf8();
    if (canEdit() && mdcore_format_link(core(), label.constData(), label.size(), target.constData(), target.size(), from, to))
        edited();
}

void MarkdownPage::updateFormat() {
    QVariantMap format;
    if (canEdit() && hasCaret()) {
        mdcore_formatting state{};
        mdcore_format_state(core(), &state);
        for (auto style = styles.begin(); style != styles.end(); ++style)
            format[style.key()] = bool(state.formats & (1u << style.value()));
        for (auto list = lists.begin(); list != lists.end(); ++list)
            format[list.key()] = state.list == list.value();
        format["heading"] = state.heading;
        format["quote"] = state.quote;
        format["link"] = state.link;
        format["fence"] = state.block == MDCORE_BLOCK_PLAIN || state.block == MDCORE_BLOCK_FENCED;
        format["table"] = state.block == MDCORE_BLOCK_TABLE;
    }
    if (format == m_format)
        return;
    m_format = format;
    emit formatChanged();
}

void MarkdownPage::inputMethodEvent(QInputMethodEvent *event) {
    if (!canEdit()) {
        event->ignore();
        return;
    }
    event->accept();
    if (!hasCaret())
        placeCaret(true);
    const auto put = [this](const QByteArray &text, bool composing) {
        const Preedit before = m_preedit;
        m_preedit = {};
        long start = before.start >= 0 ? before.start : mdcore_caret_offset(core());
        if (start < 0)
            return;
        if (before.start >= 0) {
            const long end = start + before.length;
            if (text.isEmpty())
                start -= before.lead;
            mdcore_replace_text(core(), start, end, text.constData(), text.size());
        } else if (text.isEmpty() || !(composing ? mdcore_insert_marked(core(), text.constData(), text.size())
                                                 : mdcore_insert(core(), text.constData(), text.size()))) {
            return;
        }
        if (composing && !text.isEmpty()) {
            const long placed = mdcore_caret_offset(core()) - text.size();
            m_preedit = {placed, long(text.size()), before.start >= 0 ? before.lead : std::max(0L, placed - start)};
        }
    };
    const bool had = m_preedit.start >= 0;
    if (event->replacementStart() != 0 || event->replacementLength() > 0) {
        if (had)
            put({}, false);
        const long caret = mdcore_caret_offset(core());
        if (caret < 0)
            return;
        const QByteArray bytes = markdown();
        const QString text = QString::fromUtf8(bytes), before = QString::fromUtf8(bytes.left(caret));
        const qsizetype from = std::clamp(before.size() + event->replacementStart(), qsizetype(0), text.size());
        const qsizetype to = std::min(from + event->replacementLength(), text.size());
        const QByteArray typed = event->commitString().toUtf8();
        mdcore_replace_text(core(), text.left(from).toUtf8().size(), text.left(to).toUtf8().size(), typed.constData(), typed.size());
        if (event->preeditString().isEmpty()) {
            edited();
            return;
        }
    } else if (!event->commitString().isEmpty())
        put(event->commitString().toUtf8(), false);
    if (!event->preeditString().isEmpty() || m_preedit.start >= 0)
        put(event->preeditString().toUtf8(), true);
    if (had || !event->commitString().isEmpty() || !event->preeditString().isEmpty())
        edited();
}

QVariant MarkdownPage::inputMethodQuery(Qt::InputMethodQuery query) const {
    switch (query) {
    case Qt::ImEnabled:
        return m_editing;
    case Qt::ImCursorRectangle: {
        double x = 0, y = 0, high = 0;
        if (core() && mdcore_caret_rect(core(), &x, &y, &high))
            return QRectF(x, y - m_y, 1, high);
        return QRectF();
    }
    case Qt::ImHints:
        return int(Qt::ImhMultiLine);
    default:
        return QQuickItem::inputMethodQuery(query);
    }
}
