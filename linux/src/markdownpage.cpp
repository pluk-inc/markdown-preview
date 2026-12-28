#include "markdownpage.h"

#include "foldertree.h"

#include <EGL/egl.h>
#include <QClipboard>
#include <QCursor>
#include <QDesktopServices>
#include <QDir>
#include <QGuiApplication>
#include <QImageReader>
#include <QOpenGLContext>
#include <QOpenGLExtraFunctions>
#include <QPainter>
#include <QQuickWindow>
#include <QSGClipNode>
#include <QSGRendererInterface>
#include <QSGSimpleTextureNode>
#include <QSGTexture>
#include <QStyleHints>
#include <QUrl>
#include <cmath>

namespace {

constexpr qreal bodySize = 15, columnWidth = 820, pagePadding = 40;
constexpr qreal lineStep = 64, headingRoom = 12, noteRoom = 24, findRoom = 60;
constexpr qreal glideTime = .2;
constexpr qreal dragScrollSpeed = 12;
constexpr std::chrono::milliseconds frameWait{8}, sizeWait{100};

mdcore_color color(const QColor &c, qreal alpha = 1) {
    return {uint8_t(c.red()), uint8_t(c.green()), uint8_t(c.blue()), uint8_t(std::lround(c.alpha() * alpha))};
}

QColor mixed(const QColor &paper, const QColor &ink, qreal part) {
    return QColor::fromRgbF(float(paper.redF() + (ink.redF() - paper.redF()) * part),
                            float(paper.greenF() + (ink.greenF() - paper.greenF()) * part),
                            float(paper.blueF() + (ink.blueF() - paper.blueF()) * part));
}

QImage checkBox(int side, bool checked, const QColor &accent, const QColor &mark, const QColor &edge) {
    QImage image(side, side, QImage::Format_RGBA8888_Premultiplied);
    image.fill(Qt::transparent);
    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    const qreal line = std::max(1.0, side / 12.0);
    const QRectF box = QRectF(0, 0, side, side).adjusted(line / 2, line / 2, -line / 2, -line / 2);
    painter.setPen(QPen(checked ? accent : edge, line));
    painter.setBrush(checked ? QBrush(accent) : Qt::NoBrush);
    painter.drawRoundedRect(box, side * .15, side * .15);
    if (checked) {
        painter.setPen(QPen(mark, line * 1.6, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter.drawPolyline(QPolygonF{{side * .27, side * .52}, {side * .44, side * .68}, {side * .74, side * .33}});
    }
    return image;
}

class PageNode : public QSGNode {
public:
    ~PageNode() override {
        removeAllChildNodes();
        qDeleteAll(boxes);
        delete picture;
        delete texture;
        delete checks[0];
        delete checks[1];
        if (name)
            QOpenGLContext::currentContext()->functions()->glDeleteTextures(1, &name);
    }

    bool show(const FramePtr &next, QQuickWindow *window) {
        QSGTexture *made = nullptr;
        GLuint madeName = 0;
        if (next->eglImage) {
            using Target = void (*)(GLenum, void *);
            auto *context = QOpenGLContext::currentContext();
            const auto target = context ? reinterpret_cast<Target>(context->getProcAddress("glEGLImageTargetTexture2DOES")) : nullptr;
            if (!target)
                return false;
            auto *gl = context->functions();
            while (gl->glGetError() != GL_NO_ERROR) {
            }
            gl->glGenTextures(1, &madeName);
            gl->glBindTexture(GL_TEXTURE_2D, madeName);
            target(GL_TEXTURE_2D, next->eglImage);
            const bool failed = gl->glGetError() != GL_NO_ERROR;
            gl->glBindTexture(GL_TEXTURE_2D, 0);
            if (!failed)
                made = QNativeInterface::QSGOpenGLTexture::fromNative(madeName, window, {next->width, next->height},
                                                                      QQuickWindow::TextureHasAlphaChannel);
            if (!made) {
                gl->glDeleteTextures(1, &madeName);
                return false;
            }
        } else {
            made = window->createTextureFromImage(next->pixels);
        }
        if (!picture) {
            picture = new QSGSimpleTextureNode;
            picture->setFlag(QSGNode::OwnedByParent, false);
            picture->setFiltering(QSGTexture::Nearest);
            appendChildNode(picture);
        }
        picture->setTexture(made);
        delete texture;
        if (name)
            QOpenGLContext::currentContext()->functions()->glDeleteTextures(1, &name);
        texture = made;
        name = madeName;
        previous = std::move(frame);
        frame = next;
        return true;
    }

    FramePtr frame, previous;
    QSGTexture *texture = nullptr;
    GLuint name = 0;
    QSGSimpleTextureNode *picture = nullptr;
    QSGTexture *checks[2] = {};
    int checkSide = 0;
    QRgb checkColors[3] = {};
    std::vector<QSGSimpleTextureNode *> boxes;
};

}

MarkdownPage::MarkdownPage(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    setAcceptedMouseButtons(Qt::LeftButton | Qt::RightButton | Qt::MiddleButton);
    setAcceptHoverEvents(true);
    m_pool.setMaxThreadCount(2);
    connect(&m_blink, &QTimer::timeout, this, [this] {
        const bool still = m_caretStill.hasExpired(10000);
        m_caretOn = still || !m_caretOn;
        if (still)
            m_blink.stop();
        showCaret(false);
    });
}

MarkdownPage::~MarkdownPage() {
    if (core())
        mdcore_stop_figures(core());
    m_pool.clear();
    m_pool.waitForDone();
}

void MarkdownPage::setFonts(Fonts *fonts) {
    if (fonts == m_fonts)
        return;
    if (m_fonts)
        m_fonts->disconnect(this);
    m_fonts = fonts;
    if (m_fonts)
        connect(m_fonts, &Fonts::changed, this, [this] {
            m_staleStyle = true;
            polish();
        });
    m_staleStyle = true;
    polish();
    emit fontsChanged();
}

void MarkdownPage::setTheme(Theme *theme) {
    if (theme == m_theme)
        return;
    if (m_theme)
        m_theme->disconnect(this);
    m_theme = theme;
    if (m_theme)
        connect(m_theme, &Theme::changed, this, [this] {
            m_staleStyle = true;
            polish();
        });
    m_staleStyle = true;
    polish();
    emit themeChanged();
}

void MarkdownPage::setZoom(qreal zoom) {
    zoom = std::clamp(zoom, .5, 3.0);
    if (qFuzzyCompare(zoom, m_zoom))
        return;
    m_zoom = zoom;
    m_staleStyle = true;
    stopMotion();
    polish();
    emit zoomChanged();
}

void MarkdownPage::open(const QByteArray &markdown, const QString &folder, const QString &fragment) {
    m_markdown = markdown;
    m_folder = folder;
    m_fragment = fragment;
    m_hasDocument = true;
    stopMotion();
    m_pressed = m_dragging = false;
    if (m_frames)
        giveDocument();
    update();
}

void MarkdownPage::reload(const QByteArray &markdown) {
    if (!m_frames) {
        m_markdown = markdown;
        return;
    }
    stopMotion();
    m_pressed = m_dragging = false;
    m_preedit = {};
    mdcore_set_markdown(core(), markdown.constData(), markdown.size());
    for (auto it = m_pictures.cbegin(); it != m_pictures.cend(); ++it)
        if (picture(imagePath(it.key())) != it.value()) {
            forgetImages();
            break;
        }
    updateHeadings();
    updateArea();
    if (m_editing && !hasCaret())
        placeCaret();
    selectionMoved();
    ask();
}

void MarkdownPage::start(void *display) {
    m_frames = std::make_unique<Frames>(display, [this] {
        if (!m_told.exchange(true))
            QMetaObject::invokeMethod(this, [this] { frameDone(); }, Qt::QueuedConnection);
    });
    m_staleStyle = true;
    giveMessages();
    showSource();
    updateKeys();
    if (m_hasDocument)
        giveDocument();
}

void MarkdownPage::giveDocument() {
    m_preedit = {};
    mdcore_caret_clear(core());
    mdcore_select_none(core());
    mdcore_forget_history(core());
    mdcore_set_markdown(core(), m_markdown.constData(), m_markdown.size());
    mdcore_forget_code_views(core());
    forgetImages();
    m_markdown.clear();
    m_jumped.reset();
    updateHeadings();
    layOut();
    setY(m_top);
    if (!m_fragment.isEmpty())
        goToHeading(m_fragment);
    m_fragment.clear();
    if (m_editing)
        placeCaret();
    selectionMoved();
    ask();
}

MarkdownPage::Place MarkdownPage::place() const {
    Place place;
    if (!window())
        return place;
    place.scale = window()->effectiveDevicePixelRatio();
    const QPointF at = mapToScene({0, 0});
    const qreal x = std::round(at.x() * place.scale), y = std::round(at.y() * place.scale);
    place.width = int(std::round((at.x() + width()) * place.scale) - x);
    place.height = int(std::round((at.y() + height()) * place.scale) - y);
    place.left = x / place.scale - at.x();
    place.top = y / place.scale - at.y();
    return place;
}

void MarkdownPage::giveStyle() {
    m_staleStyle = false;
    if (!m_theme)
        return;
    const QVariantMap colors = m_theme->colors();
    const auto named = [&](const char *key) { return colors.value(key).value<QColor>(); };
    const QColor ink = m_theme->foreground(), paper = m_theme->background(), accent = m_theme->accent();
    const QColor written = named("foreground");
    const bool dark = !m_theme->light();
    const QColor soft = colors.contains("dark_foreground") ? named("dark_foreground") : mixed(paper, ink, .55);

    mdcore_style style{};
    const QByteArray family = (m_fonts ? m_fonts->document() : QGuiApplication::font().family()).toUtf8();
    const QByteArray fixed = m_fonts && !m_fonts->code().isEmpty() ? m_fonts->code().toUtf8() : QByteArray("monospace");
    void *const fonts[] = {mdcore_font_create(family, bodySize * m_zoom, 400, false), mdcore_font_create(family, bodySize * m_zoom, 700, false),
                           mdcore_font_create(family, bodySize * m_zoom, 600, false), mdcore_font_create(fixed, bodySize * m_zoom, 400, false)};
    style.body_font = fonts[0];
    style.bold_font = fonts[1];
    style.heading_font = fonts[2];
    style.code_font = fonts[3];
    style.body_size = bodySize * m_zoom;
    style.line_height = 1.6;
    style.column_width = columnWidth * m_zoom;
    style.page_padding = pagePadding * m_zoom;
    style.zoom = m_zoom;
    style.dark = dark;
    style.text = color(ink);
    style.secondary = color(ink, .55);
    style.link = color(accent);
    style.rule = color(ink, .15);
    style.quote_bar = color(ink, .15);
    style.selection = color(accent, .3);
    style.selection_edge = color(accent);
    style.token = color(accent, .25);
    style.token_hover = color(accent, .4);
    style.code_background = color(mixed(paper, written, dark ? .08 : .05));
    style.code_block = color(mixed(paper, written, .05));
    style.code_border = color(mixed(paper, ink, dark ? .11 : .075));
    style.find = color(named("yellow"), .35);
    style.find_active = color(named("orange"), .6);
    style.highlight = color(named("yellow"), .35);

    const QColor code[13] = {named("magenta"), named("green"), soft, soft, named("orange"), named("yellow"), named("red"),
                             named("blue"), named("blue"), written, named("cyan"), named("yellow"), named("cyan")};
    for (int i = 0; i < 13; ++i)
        style.code[i] = color(code[i]);
    const QColor alert[7] = {named("blue"), named("green"), named("magenta"), named("yellow"), named("red"), named("cyan"), named("orange")};
    for (int i = 0; i < 7; ++i)
        style.alert[i] = color(alert[i]);
    const QColor chart[8] = {accent, named("magenta"), named("yellow"), named("cyan"), named("green"), named("orange"), named("red"), soft};
    for (int i = 0; i < 8; ++i)
        style.chart[i] = color(chart[i]);
    style.critical = color(named("red"));
    mdcore_set_style(core(), &style);
    for (void *font : fonts)
        mdcore_font_release(font);
}

void MarkdownPage::layOut() {
    const Place now = place();
    if (!core() || !m_hasDocument || now.width <= 0 || now.height <= 0)
        return;
    if (m_staleStyle)
        giveStyle();
    m_fitted = now;
    mdcore_resize(core(), now.width / now.scale, now.height / now.scale, now.scale);
    updateArea();
    if (m_caretWaits)
        placeCaret();
    ask();
}

void MarkdownPage::updatePolish() {
    const Place now = place();
    if (m_staleStyle || now.width != m_fitted.width || now.height != m_fitted.height || now.scale != m_fitted.scale)
        layOut();
    update();
}

void MarkdownPage::geometryChange(const QRectF &now, const QRectF &before) {
    QQuickItem::geometryChange(now, before);
    polish();
}

void MarkdownPage::itemChange(ItemChange change, const ItemChangeData &data) {
    QQuickItem::itemChange(change, data);
    if (change == ItemDevicePixelRatioHasChanged || change == ItemSceneChange)
        polish();
    if (change == ItemSceneChange) {
        disconnect(m_activeWatch);
        if (data.window)
            m_activeWatch = connect(data.window, &QWindow::activeChanged, this, &MarkdownPage::updateKeys);
    }
    if (change == ItemActiveFocusHasChanged) {
        if (!data.boolValue)
            m_preedit = {};
        updateKeys();
    }
}

void MarkdownPage::ask() {
    if (!core() || !m_hasDocument || m_fitted.scale == 0)
        return;
    m_frames->ask(m_y, m_target.value_or(m_y), m_fitted.height / m_fitted.scale);
    update();
}

void MarkdownPage::frameDone() {
    m_told = false;
    updateArea();
    updateFind();
    updateHeading();
    if (mdcore_wants_images(core()))
        answerImages();
    drawFigures();
    updateCursor();
    updateMoving();
    if (m_shown < m_frames->done())
        update();
}

QSGNode *MarkdownPage::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    auto *node = static_cast<PageNode *>(old);
    if (!m_frames) {
        if (!m_starting) {
            m_starting = true;
            void *display = nullptr;
            auto *renderer = window()->rendererInterface();
            if (renderer->graphicsApi() == QSGRendererInterface::OpenGL) {
                auto *context = static_cast<QOpenGLContext *>(renderer->getResource(window(), QSGRendererInterface::OpenGLContextResource));
                if (auto *egl = context ? context->nativeInterface<QNativeInterface::QEGLContext>() : nullptr) {
                    const char *extensions = eglQueryString(egl->display(), EGL_EXTENSIONS);
                    if (extensions && strstr(extensions, "EGL_EXT_image_dma_buf_import_modifiers") && context->hasExtension("GL_OES_EGL_image"))
                        display = egl->display();
                }
            }
            QMetaObject::invokeMethod(this, [this, display] { start(display); }, Qt::QueuedConnection);
        }
        return node;
    }
    if (!m_hasDocument || m_fitted.scale == 0)
        return node;

    const Place now = place();
#ifdef FRAME_TIMES
    const auto start = std::chrono::steady_clock::now();
#endif
    const FramePtr frame = m_frames->newest(now.width, now.height, frameWait, sizeWait);
#ifdef FRAME_TIMES
    if (frame)
        fprintf(stderr, "snapshot %.2f %d %d %s %.2f\n", std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count(),
                frame->number == m_frames->asked(), frame->width == now.width && frame->height == now.height, frame->eglImage ? "shared" : "copied", frame->y);
#endif
    if (!frame)
        return node;
    if (!node)
        node = new PageNode;
    if (frame != node->frame) {
        if (!node->show(frame, window())) {
            m_frames->refuseShared();
            QMetaObject::invokeMethod(this, [this] { ask(); }, Qt::QueuedConnection);
            return node;
        }
        m_shares = frame->eglImage != nullptr;
    }
    m_shown = frame->number;
    node->picture->setRect(now.left, now.top, frame->width / now.scale, frame->height / now.scale);

    const auto &tasks = frame->tasks;
    if (!tasks.empty() && m_theme) {
        const int side = std::max(1, int(std::round(tasks.front().size * now.scale)));
        const QRgb colors[3] = {m_theme->accent().rgba(), m_theme->accentForeground().rgba(), mixed(m_theme->background(), m_theme->foreground(), .5).rgba()};
        if (side != node->checkSide || !std::equal(colors, colors + 3, node->checkColors)) {
            for (auto *box : node->boxes) {
                node->removeChildNode(box);
                delete box;
            }
            node->boxes.clear();
            for (int i = 0; i < 2; ++i) {
                delete node->checks[i];
                node->checks[i] = window()->createTextureFromImage(checkBox(side, i == 1, QColor::fromRgba(colors[0]), QColor::fromRgba(colors[1]), QColor::fromRgba(colors[2])));
            }
            node->checkSide = side;
            std::copy(colors, colors + 3, node->checkColors);
        }
    }
    while (node->boxes.size() > tasks.size()) {
        node->removeChildNode(node->boxes.back());
        delete node->boxes.back();
        node->boxes.pop_back();
    }
    for (size_t i = 0; i < tasks.size() && node->checks[0]; ++i) {
        if (i == node->boxes.size()) {
            auto *box = new QSGSimpleTextureNode;
            box->setFlag(QSGNode::OwnedByParent, false);
            box->setTexture(node->checks[tasks[i].checked]);
            node->boxes.push_back(box);
            node->appendChildNode(box);
        }
        auto *box = node->boxes[i];
        box->setTexture(node->checks[tasks[i].checked]);
        const qreal x = std::round(tasks[i].x * now.scale) / now.scale, y = std::round((tasks[i].y - frame->y) * now.scale) / now.scale;
        box->setRect(now.left + x, now.top + y, node->checkSide / now.scale, node->checkSide / now.scale);
    }
    return node;
}

qreal MarkdownPage::lowest() const {
    return std::max(m_top, m_top + m_pageHeight - (m_fitted.scale ? m_fitted.height / m_fitted.scale : height()));
}

bool MarkdownPage::updateArea() {
    if (!core() || m_fitted.scale == 0)
        return false;
    double top = 0, pageHeight = 0;
    mdcore_page_area(core(), &top, &pageHeight);
    if (top != m_top || pageHeight != m_pageHeight) {
        m_top = top;
        m_pageHeight = pageHeight;
        emit areaChanged();
    }
    if (m_target)
        m_target = std::clamp(*m_target, m_top, lowest());
    const bool jumped = m_jumped == m_y;
    const bool moved = setY(m_y);
    if (jumped)
        m_jumped = m_y;
    return moved;
}

bool MarkdownPage::setY(qreal y) {
    y = std::clamp(y, m_top, lowest());
    if (y == m_y)
        return false;
    m_y = y;
    if (core())
        mdcore_note_scroll(core(), m_y);
    emit scrolled();
    ask();
    return true;
}

void MarkdownPage::jumpTo(qreal y) {
    stopMotion();
    setY(y);
}

void MarkdownPage::glideTo(qreal y) {
    stopMotion();
    m_glideFrom = m_y;
    m_glided = 0;
    m_target = std::clamp(y, m_top, lowest());
    updateMoving();
}

void MarkdownPage::stopMotion() {
    m_target.reset();
    m_motion.stop();
    updateMoving();
}

void MarkdownPage::updateMoving() {
    const bool outside = m_dragging && (m_pointer.y() < 0 || m_pointer.y() > height());
    const bool moving = m_target || m_motion.moving() || outside || (core() && mdcore_animates(core()));
    if (moving != m_moving) {
        m_moving = moving;
        emit movingChanged();
    }
}

void MarkdownPage::advance(qreal seconds) {
    seconds = std::clamp(seconds, 0.0, .05);
    if (m_target) {
        m_glided += seconds;
        const qreal left = std::max(0.0, 1 - m_glided / glideTime);
        setY(*m_target + (m_glideFrom - *m_target) * left * left * left);
        if (left == 0)
            m_target.reset();
    } else if (m_motion.moving() && !setY(m_y + m_motion.advance(seconds)) && seconds > 0) {
        m_motion.stop();
    }
    if (m_dragging && (m_pointer.y() < 0 || m_pointer.y() > height())) {
        const qreal past = m_pointer.y() < 0 ? m_pointer.y() : m_pointer.y() - height();
        if (setY(m_y + past * dragScrollSpeed * seconds)) {
            mdcore_mouse(core(), m_pointer.x(), m_pointer.y() + m_y, 1);
            selectionMoved();
        }
    }
    if (core() && mdcore_animates(core()))
        ask();
    updateMoving();
}

void MarkdownPage::scrollLines(qreal lines) { jumpTo(m_y + lines * lineStep); }

void MarkdownPage::scrollPages(qreal pages) { jumpTo(m_y + pages * std::max(height() - pageOverlap, lineStep)); }

void MarkdownPage::scrollToTop() { glideTo(m_top); }

void MarkdownPage::scrollToEnd() {
    if (!core())
        return;
    mdcore_layout_end(core());
    updateArea();
    glideTo(lowest());
}

void MarkdownPage::wheelEvent(QWheelEvent *event) {
    if (!core() || !m_hasDocument || event->modifiers() & Qt::ControlModifier) {
        event->ignore();
        return;
    }
    event->accept();
    const bool touchpad = event->phase() != Qt::NoScrollPhase;
    const QPointF delta = m_motion.delta(event, height());

    if (std::abs(delta.x()) > std::abs(delta.y())) {
        const QPointF at(event->position().x(), event->position().y() + m_y);
        mdcore_scrolling_code codes[32];
        const long count = std::min(32L, mdcore_scrolling_codes(core(), m_y, m_y + height(), codes, 32));
        for (long i = 0; i < count; ++i) {
            const auto &code = codes[i];
            if (QRectF(code.x, code.y, code.width, code.height).contains(at)
                && mdcore_code_scroll_to(core(), code.id, std::clamp(code.scroll_x - delta.x(), 0.0, code.most_x)))
                ask();
        }
        return;
    }
    if (!touchpad) {
        if (delta.y() != 0)
            jumpTo(m_y - delta.y());
        return;
    }
    if (delta.y() != 0)
        m_target.reset();
    m_motion.fingers(event, -delta.y());
    if (delta.y() != 0)
        setY(m_y - delta.y());
    updateMoving();
}

void MarkdownPage::press(QMouseEvent *event, int presses) {
    forceActiveFocus();
    if (!core() || !m_hasDocument)
        return;
    stopMotion();
    m_pointer = event->position();
    const QPointF at(m_pointer.x(), m_pointer.y() + m_y);
    if (event->button() == Qt::RightButton) {
        endPreedit();
        mdcore_select_word(core(), at.x(), at.y());
        selectionMoved();
        ask();
        emit menuRequested(m_pointer.x(), m_pointer.y());
        return;
    }
    if (m_editing)
        endPreedit();
    if (event->button() == Qt::MiddleButton && m_editing) {
        takeCaret(at, false);
        insert(QGuiApplication::clipboard()->text(QClipboard::Selection), false);
        return;
    }
    if (event->button() != Qt::LeftButton)
        return;
    m_down = m_pointer;
    m_presses = presses;
    m_pressTime = event->timestamp();
    m_pressed = true;
    m_dragging = false;
    if (m_editing && toggleTask(at)) {
        m_pressed = false;
        return;
    }
    long length = 0;
    const char *link = mdcore_link_at(core(), at.x(), at.y(), &length);
    m_link = link ? QByteArray(link, length) : QByteArray();
    const bool extend = m_editing && presses < 2 && event->modifiers() & Qt::ShiftModifier;
    if (!extend)
        mdcore_mouse(core(), at.x(), at.y(), presses >= 2 ? std::min(presses, 3) : 0);
    if (m_editing && presses < 2)
        takeCaret(at, extend);
    selectionMoved();
    showCaret(true);
    ask();
}

void MarkdownPage::mousePressEvent(QMouseEvent *event) {
    const auto *hints = QGuiApplication::styleHints();
    const bool third = m_presses == 2 && event->button() == Qt::LeftButton
                       && event->timestamp() - m_pressTime < ulong(hints->mouseDoubleClickInterval())
                       && (event->position() - m_down).manhattanLength() < hints->startDragDistance();
    press(event, third ? 3 : 1);
}

void MarkdownPage::mouseDoubleClickEvent(QMouseEvent *event) { press(event, 2); }

void MarkdownPage::mouseMoveEvent(QMouseEvent *event) {
    if (!m_pressed || !core())
        return;
    m_pointer = event->position();
    if (!m_dragging && (m_pointer - m_down).manhattanLength() < 3)
        return;
    m_dragging = true;
    mdcore_mouse(core(), m_pointer.x(), m_pointer.y() + m_y, 1);
    selectionMoved();
    updateMoving();
    ask();
}

void MarkdownPage::mouseReleaseEvent(QMouseEvent *event) {
    if (event->button() != Qt::LeftButton || !m_pressed || !core())
        return;
    const bool dragged = m_dragging;
    m_pressed = m_dragging = false;
    updateMoving();
    if ((dragged || m_presses >= 2) && m_hasSelection)
        QGuiApplication::clipboard()->setText(selectedText(), QClipboard::Selection);
    if (dragged || m_presses != 1)
        return;
    if (m_editing) {
        if (event->modifiers() & Qt::ControlModifier && !m_link.isEmpty())
            followLink(m_link);
        return;
    }
    const QPointF at(m_down.x(), m_down.y() + m_y);
    long note = 0;
    bool definition = false;
    double y = 0;
    if (mdcore_note_at(core(), at.x(), at.y(), &note, &definition)) {
        if (mdcore_note_top(core(), note, definition ? 1 : 0, &y)) {
            updateArea();
            glideTo(y - noteRoom);
        }
    } else if (!m_link.isEmpty()) {
        followLink(m_link);
    } else if (mdcore_fold_at(core(), at.x(), at.y()) && mdcore_fold_toggle(core(), at.x(), at.y(), true)) {
        updateArea();
        updateMoving();
        ask();
    }
}

void MarkdownPage::mouseUngrabEvent() {
    m_pressed = m_dragging = false;
    updateMoving();
}

void MarkdownPage::hoverMoveEvent(QHoverEvent *event) {
    m_pointer = event->position();
    updateCursor();
}

void MarkdownPage::updateCursor() {
    if (!core() || !m_hasDocument || m_dragging)
        return;
    switch (mdcore_pointer_shape(core(), m_pointer.x(), m_pointer.y() + m_y, nullptr, nullptr)) {
    case MDCORE_POINTER_BUSY:
        break;
    case MDCORE_POINTER_TEXT:
        setCursor(Qt::IBeamCursor);
        break;
    case MDCORE_POINTER_LINK:
    case MDCORE_POINTER_NOTE:
    case MDCORE_POINTER_PICTURE:
        setCursor(m_editing && !(QGuiApplication::keyboardModifiers() & Qt::ControlModifier) ? Qt::IBeamCursor : Qt::PointingHandCursor);
        break;
    default:
        setCursor(Qt::ArrowCursor);
    }
}

QString MarkdownPage::selectedText() const {
    long length = 0;
    const char *text = !core() ? nullptr : m_editing ? mdcore_selection_source(core(), &length) : mdcore_selection_reader_copy(core(), &length);
    return text ? QString::fromUtf8(text, length) : QString();
}

void MarkdownPage::selectionMoved() {
    updateSelection();
    updateFormat();
}

void MarkdownPage::updateSelection() {
    const bool has = core() && mdcore_has_selection(core());
    if (has != m_hasSelection) {
        m_hasSelection = has;
        emit selectionChanged();
    }
}

void MarkdownPage::copy() {
    if (const QString text = selectedText(); !text.isEmpty())
        QGuiApplication::clipboard()->setText(text);
}

void MarkdownPage::selectAll() {
    if (!core() || !m_hasDocument)
        return;
    mdcore_select_all(core());
    selectionMoved();
    ask();
}

void MarkdownPage::updateHeadings() {
    long count = 0;
    const unsigned char *bytes = nullptr;
    const mdcore_heading *found = mdcore_outline(core(), &count, &bytes);
    int top = 6;
    for (long i = 0; i < count; ++i)
        top = std::min(top, int(found[i].level));
    QByteArray outline;
    for (long i = 0; i < count; ++i)
        outline.append(char('0' + found[i].level)).append(reinterpret_cast<const char *>(bytes) + found[i].title_start, found[i].title_end - found[i].title_start).append('\n');
    if (outline == m_outline)
        return;
    m_outline = outline;
    QVariantList headings;
    for (long i = 0; i < count; ++i)
        headings << QVariantMap{
            {"title", QString::fromUtf8(reinterpret_cast<const char *>(bytes) + found[i].title_start, found[i].title_end - found[i].title_start)},
            {"level", int(found[i].level) - top}};
    m_headings = headings;
    if (m_heading >= m_headings.size()) {
        m_heading = -1;
        emit headingChanged();
    }
    emit headingsChanged();
}

void MarkdownPage::updateHeading() {
    if (m_jumped == m_y)
        return;
    m_jumped.reset();
    const long at = mdcore_heading_at(core(), m_y + pagePadding * m_zoom + 1);
    if (at < -1 || at >= m_headings.size() || at == m_heading)
        return;
    m_heading = int(at);
    emit headingChanged();
}

void MarkdownPage::goToHeadingAt(int index) {
    double y = 0;
    if (!core() || index < 0 || index >= m_headings.size() || !mdcore_heading_top(core(), index, &y))
        return;
    updateArea();
    jumpTo(y - headingRoom);
    m_jumped = m_y;
    if (index != m_heading) {
        m_heading = index;
        emit headingChanged();
    }
}

QString MarkdownPage::selectedLine() const {
    long length = 0;
    const char *text = core() ? mdcore_selection_text(core(), &length) : nullptr;
    const QString selected = text ? QString::fromUtf8(text, length) : QString();
    return selected.contains('\n') || selected.contains('\r') ? QString() : selected;
}

void MarkdownPage::find(const QString &text, bool backwards, bool wordStart) {
    if (!core() || !m_hasDocument)
        return;
    const QByteArray query = text.toUtf8();
    long index = 0, total = 0;
    double top = 0, height = 0;
    if (mdcore_find(core(), query.constData(), query.size(), wordStart, backwards, true, &index, &total, &top, &height))
        reveal(top, height);
    updateFind();
    ask();
    updateMoving();
}

void MarkdownPage::updateFind() {
    long index = 0, total = 0;
    if (core())
        mdcore_find_count(core(), &index, &total);
    if (index == m_findIndex && total == m_findTotal)
        return;
    m_findIndex = int(index);
    m_findTotal = int(total);
    emit findChanged();
}

void MarkdownPage::reveal(qreal top, qreal height) {
    updateArea();
    const qreal view = m_top + m_pageHeight - lowest();
    if (top < m_y + findRoom || top + height > m_y + view - findRoom)
        jumpTo(top - view / 3);
}

QStringList MarkdownPage::headingSlugs(const QStringList &titles) {
    QStringList slugs;
    QHash<QString, int> seen;
    for (const QString &title : titles) {
        QString base;
        for (const char32_t c : title.trimmed().toLower().toUcs4()) {
            if (QChar::isSpace(c))
                base += '-';
            else if (QChar::isLetterOrNumber(c) || QChar::isMark(c) || c == '_' || c == '-')
                base += QString::fromUcs4(&c, 1);
        }
        QString slug = base;
        while (seen.contains(slug))
            slug = QStringLiteral("%1-%2").arg(base).arg(++seen[base]);
        seen.insert(slug, 0);
        slugs << slug;
    }
    return slugs;
}

bool MarkdownPage::goToHeading(const QString &fragment) {
    if (!core())
        return false;
    long count = 0;
    const unsigned char *bytes = nullptr;
    const mdcore_heading *headings = mdcore_outline(core(), &count, &bytes);
    QStringList titles;
    for (long i = 0; i < count; ++i)
        titles << QString::fromUtf8(reinterpret_cast<const char *>(bytes) + headings[i].title_start, headings[i].title_end - headings[i].title_start);
    const qsizetype index = headingSlugs(titles).indexOf(fragment.toLower());
    double y = 0;
    if (index >= 0 && mdcore_heading_top(core(), long(index), &y)) {
        updateArea();
        jumpTo(y - headingRoom);
        return true;
    }
    if (fragment.isEmpty() || fragment == "top") {
        jumpTo(m_top);
        return true;
    }
    return false;
}

void MarkdownPage::followLink(const QByteArray &href) {
    const QUrl url(QString::fromUtf8(href.trimmed()));
    const QString scheme = url.scheme().toLower();
    if (scheme == "http" || scheme == "https" || scheme == "mailto") {
        QDesktopServices::openUrl(url);
        return;
    }
    if (!scheme.isEmpty() || !url.host().isEmpty())
        return;
    const QString fragment = url.fragment(QUrl::FullyDecoded);
    if (url.path().isEmpty()) {
        goToHeading(fragment);
        return;
    }
    const QString path = QDir::cleanPath(QDir(m_folder).absoluteFilePath(url.path(QUrl::FullyDecoded)));
    if (FolderTree::isMarkdown(path))
        emit documentRequested(path, fragment);
}

QString MarkdownPage::imagePath(const QByteArray &address) const {
    const QUrl url(QString::fromUtf8(address));
    QString path;
    if (url.isLocalFile())
        path = url.toLocalFile();
    else if (url.scheme().isEmpty() && url.host().isEmpty())
        path = QDir(m_folder).absoluteFilePath(url.path(QUrl::FullyDecoded));
    return QFileInfo(path).isFile() ? path : QString();
}

void MarkdownPage::setLanguage(const QString &language) {
    if (language == m_language)
        return;
    m_language = language;
    if (core()) {
        giveMessages();
        layOut();
    }
    emit languageChanged();
}

void MarkdownPage::giveMessages() {
    const QByteArray words[] = {
        tr("The diagram could not be drawn.").toUtf8(), tr("This diagram type is not supported.").toUtf8(),
        tr("The diagram has a syntax error.").toUtf8(), tr("The diagram is not valid.").toUtf8(),
        tr("The diagram is too large to draw.").toUtf8(), tr("This diagram is empty.").toUtf8(),
        tr("Line %d, column %d").toUtf8(), tr("Details").toUtf8(),
    };
    const mdcore_figure_messages messages{words[0], words[1], words[2], words[3], words[4], words[5], words[6], words[7]};
    mdcore_set_figure_messages(core(), &messages);
}

MarkdownPage::Picture MarkdownPage::picture(const QString &path) {
    const QFileInfo file(path);
    return file.exists() ? Picture{file.size(), file.lastModified()} : Picture{};
}

void MarkdownPage::forgetImages() {
    m_pictures.clear();
    mdcore_forget_images(core());
}

void MarkdownPage::answerImages() {
    std::vector<QByteArray> addresses;
    std::vector<mdcore_image_size> sizes;
    long length = 0, wide = 0, high = 0;
    while (const char *removed = mdcore_image_removed(core(), &length))
        m_pictures.remove(QByteArray::fromRawData(removed, length));
    while (const char *wanted = mdcore_image_wanted(core(), &length, &wide, &high)) {
        const QByteArray address(wanted, length);
        const QString path = imagePath(address);
        if (wide == 0) {
            if (!path.isEmpty())
                m_pictures.insert(address, picture(path))->generation = ++m_nextPicture;
            QImageReader reader(path.isEmpty() ? QStringLiteral(":/") : path);
            QSize size = reader.canRead() ? reader.size() : QSize();
            if (reader.transformation() & QImageIOHandler::TransformationRotate90)
                size.transpose();
            const bool vector = reader.format().startsWith("svg");
            addresses.push_back(address);
            sizes.push_back({nullptr, length, double(std::max(0, size.width())), double(std::max(0, size.height())), vector ? 0 : std::max(0, size.width())});
            continue;
        }
        const auto generation = m_pictures.value(address).generation;
        if (!generation || path.isEmpty())
            continue;
        m_pool.start([this, address, path, size = QSize(int(wide), int(high)), generation] {
            QImageReader reader(path);
            reader.setAutoTransform(true);
            reader.setScaledSize(reader.transformation() & QImageIOHandler::TransformationRotate90 ? size.transposed() : size);
            const QImage image = reader.read().convertToFormat(QImage::Format_ARGB32_Premultiplied);
            QMetaObject::invokeMethod(this, [this, address, image, generation] {
                if (image.isNull() || m_pictures.value(address).generation != generation)
                    return;
                mdcore_set_image_pixels(core(), address.constData(), address.size(), image.constBits(), image.width(), image.height(), image.bytesPerLine());
                ask();
            }, Qt::QueuedConnection);
        });
    }
    if (sizes.empty())
        return;
    for (size_t i = 0; i < sizes.size(); ++i)
        sizes[i].address = addresses[i].constData();
    mdcore_set_image_sizes(core(), sizes.data(), long(sizes.size()));
    updateArea();
    ask();
}

void MarkdownPage::drawFigures() {
    if (m_drawsFigures || !mdcore_wants_figures(core()))
        return;
    m_drawsFigures = true;
    m_pool.start([this, core = core()] {
        mdcore_draw_figures(core);
        QMetaObject::invokeMethod(this, [this] {
            m_drawsFigures = false;
            ask();
            if (const double wait = mdcore_figures_retry_in(this->core()); wait >= 0)
                QTimer::singleShot(int(std::ceil(wait * 1000)), this, [this] { ask(); });
        }, Qt::QueuedConnection);
    });
}
