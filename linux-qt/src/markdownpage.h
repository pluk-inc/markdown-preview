#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QHash>
#include <QPointer>
#include <QQuickItem>
#include <QThreadPool>
#include <QTimer>
#include <atomic>
#include <memory>
#include <optional>

#include "frames.h"
#include "fonts.h"
#include "scrollmotion.h"
#include "theme.h"

// The page of a document, drawn by the Markdown core, with its scroll, its
// selection, and its links. It scrolls itself, because the top of the page
// is not always 0 and moves while the core lays the document out.
class MarkdownPage : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(Theme *theme READ theme WRITE setTheme NOTIFY themeChanged)
    // Each with its `title` and its `level`, from 0 for the largest one here.
    Q_PROPERTY(QVariantList headings READ headings NOTIFY headingsChanged)
    // The one that the top of the view is below, or -1.
    Q_PROPERTY(int heading READ heading NOTIFY headingChanged)
    // The match that the reader is at, from 1, and how many there are.
    Q_PROPERTY(int findIndex READ findIndex NOTIFY findChanged)
    Q_PROPERTY(int findTotal READ findTotal NOTIFY findChanged)
    Q_PROPERTY(Fonts *fonts READ fonts WRITE setFonts NOTIFY fontsChanged)
    Q_PROPERTY(qreal zoom READ zoom WRITE setZoom NOTIFY zoomChanged)
    Q_PROPERTY(qreal contentY READ contentY WRITE jumpTo NOTIFY scrolled)
    Q_PROPERTY(qreal contentTop READ contentTop NOTIFY areaChanged)
    Q_PROPERTY(qreal contentHeight READ contentHeight NOTIFY areaChanged)
    // While true the window calls advance() for each frame of the screen.
    Q_PROPERTY(bool moving READ moving NOTIFY movingChanged)
    Q_PROPERTY(bool editing READ editing WRITE setEditing NOTIFY editingChanged)
    Q_PROPERTY(bool source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QVariantMap format READ format NOTIFY formatChanged)
    Q_PROPERTY(bool hasSelection READ hasSelection NOTIFY selectionChanged)

public:
    explicit MarkdownPage(QQuickItem *parent = nullptr);
    ~MarkdownPage() override;

    Theme *theme() const { return m_theme; }
    void setTheme(Theme *theme);
    Fonts *fonts() const { return m_fonts; }
    void setFonts(Fonts *fonts);
    qreal zoom() const { return m_zoom; }
    void setZoom(qreal zoom);
    qreal contentY() const { return m_y; }
    qreal contentTop() const { return m_top; }
    qreal contentHeight() const { return m_pageHeight; }
    bool moving() const { return m_moving; }
    bool hasSelection() const { return m_hasSelection; }
    // Whether the frames reach the scene graph with no copy.
    bool sharesFrames() const { return m_shares; }

    Q_INVOKABLE void open(const QByteArray &markdown, const QString &folder, const QString &fragment = {});
    // The same document after a change of its file: the reader keeps the place.
    Q_INVOKABLE void reload(const QByteArray &markdown);
    Q_INVOKABLE void advance(qreal seconds);
    Q_INVOKABLE void jumpTo(qreal y);
    Q_INVOKABLE void scrollLines(qreal lines);
    Q_INVOKABLE void scrollPages(qreal pages);
    Q_INVOKABLE void scrollToTop();
    Q_INVOKABLE void scrollToEnd();
    Q_INVOKABLE void copy();
    Q_INVOKABLE void cut();
    Q_INVOKABLE void paste();
    Q_INVOKABLE void undo();
    Q_INVOKABLE void redo();
    bool editing() const { return m_editing; }
    void setEditing(bool editing);
    bool source() const { return m_source; }
    void setSource(bool source);
    QVariantMap format() const { return m_format; }
    Q_INVOKABLE QByteArray markdown() const;
    Q_INVOKABLE void apply(const QString &command);
    Q_INVOKABLE QVariantMap linkRange();
    Q_INVOKABLE void insertLink(const QString &text, const QString &address, int from, int to);
    QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;
    Q_INVOKABLE void selectAll();
    Q_INVOKABLE bool goToHeading(const QString &fragment);
    Q_INVOKABLE void goToHeadingAt(int index);
    QVariantList headings() const { return m_headings; }
    int heading() const { return m_heading; }
    // A new text goes to its first match from the view on, the same one again
    // to the next match.
    Q_INVOKABLE void find(const QString &text, bool backwards = false, bool wordStart = false);
    Q_INVOKABLE void endFind() { find({}); }
    // The selected text when it is in one line, else nothing.
    Q_INVOKABLE QString selectedLine() const;
    int findIndex() const { return m_findIndex; }
    int findTotal() const { return m_findTotal; }

    static QStringList headingSlugs(const QStringList &titles);

signals:
    void editingChanged();
    void sourceChanged();
    void formatChanged();
    void textChanged();
    void themeChanged();
    void fontsChanged();
    void zoomChanged();
    void scrolled();
    void areaChanged();
    void movingChanged();
    void selectionChanged();
    void findChanged();
    void headingsChanged();
    void headingChanged();
    void documentRequested(const QString &path, const QString &fragment);
    void menuRequested(qreal x, qreal y);

protected:
    bool event(QEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;
    void inputMethodEvent(QInputMethodEvent *event) override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void updatePolish() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    void wheelEvent(QWheelEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;
    void hoverMoveEvent(QHoverEvent *event) override;

private:
    enum class Key { None, Text, Move, Delete, Page, Break, Indent, Outdent, Undo, Redo, Cut, Copy, Paste, SelectAll };
    struct Command {
        Key key = Key::None;
        int value = 0;
        bool extend = false;
    };
    static Command command(const QKeyEvent *event);
    bool canEdit() const { return m_editing && core() && m_hasDocument; }
    bool hasCaret() const;
    void placeCaret();
    void takeCaret(const QPointF &at, bool extend);
    void movePage(int pages, bool extend);
    void caretMoved();
    void edited();
    void endPreedit();
    void insert(const QString &text, bool typed);
    void showCaret(bool restart);
    void updateKeys();
    void updateFormat();
    void showSource();
    bool toggleTask(const QPointF &at);
    struct Place {
        int width = 0, height = 0;
        qreal left = 0, top = 0, scale = 0;
    };
    void *core() const { return m_frames ? m_frames->core() : nullptr; }
    Place place() const;
    void start(void *display);
    void giveDocument();
    void giveStyle();
    void layOut();
    void ask();
    void frameDone();
    bool updateArea();
    bool setY(qreal y);
    void glideTo(qreal y);
    void stopMotion();
    void updateMoving();
    qreal lowest() const;
    void press(QMouseEvent *event, int presses);
    void updateCursor();
    void updateSelection();
    void selectionMoved();
    bool hasKeys() const;
    static constexpr qreal pageOverlap = 60;
    void updateFind();
    void updateHeadings();
    void updateHeading();
    void reveal(qreal top, qreal height);
    void followLink(const QByteArray &href);
    void answerImages();
    void drawFigures();
    QString imagePath(const QByteArray &address) const;
    QString selectedText() const;

    std::unique_ptr<Frames> m_frames;
    std::atomic<bool> m_told{false};
    QPointer<Theme> m_theme;
    QPointer<Fonts> m_fonts;
    QByteArray m_markdown;
    QString m_folder, m_fragment;
    bool m_hasDocument = false, m_starting = false, m_shares = false;
    bool m_staleStyle = true;
    Place m_fitted;
    quint64 m_shown = 0;

    qreal m_zoom = 1, m_y = 0, m_top = 0, m_pageHeight = 0;
    std::optional<qreal> m_target;
    ScrollMotion m_motion;
    // A glide: where it started, and for how many seconds it goes.
    qreal m_glideFrom = 0, m_glided = 0;
    bool m_moving = false;

    int m_findIndex = 0, m_findTotal = 0;
    QVariantList m_headings;
    int m_heading = -1;
    // Where a jump to a heading ended: that one is marked until the page
    // moves, as the last ones cannot come to the top.
    std::optional<qreal> m_jumped;

    bool m_editing = false, m_source = false, m_showsSource = false, m_caretWaits = false, m_caretOn = true;
    QTimer m_blink;
    QElapsedTimer m_caretStill;
    QByteArray m_outline;
    QMetaObject::Connection m_activeWatch;
    QVariantMap m_format;
    struct Preedit {
        long start = -1, length = 0, lead = 0;
    } m_preedit;

    QPointF m_pointer, m_down;
    bool m_pressed = false, m_dragging = false, m_hasSelection = false;
    int m_presses = 0;
    ulong m_pressTime = 0;
    QByteArray m_link;

    // Decodes pictures and draws diagrams. It ends before the core does.
    QThreadPool m_pool;
    bool m_drawsFigures = false;
    quint64 m_document = 0;
};
