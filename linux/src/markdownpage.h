#pragma once

#include <QByteArray>
#include <QDateTime>
#include <QElapsedTimer>
#include <QHash>
#include <QPointer>
#include <QQuickItem>
#include <QThreadPool>
#include <QTimer>
#include <atomic>
#include <memory>
#include <optional>
#include <utility>
#include <vector>

#include "expanded.h"
#include "frames.h"
#include "fonts.h"
#include "picturereader.h"
#include "scrollmotion.h"
#include "theme.h"
#include "webpictures.h"

class QNativeGestureEvent;

class MarkdownPage : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(Theme *theme READ theme WRITE setTheme NOTIFY themeChanged)
    Q_PROPERTY(QVariantList headings READ headings NOTIFY headingsChanged)
    Q_PROPERTY(int heading READ heading NOTIFY headingChanged)
    Q_PROPERTY(int findIndex READ findIndex NOTIFY findChanged)
    Q_PROPERTY(int findTotal READ findTotal NOTIFY findChanged)
    Q_PROPERTY(Fonts *fonts READ fonts WRITE setFonts NOTIFY fontsChanged)
    Q_PROPERTY(qreal zoom READ zoom WRITE setZoom NOTIFY zoomChanged)
    Q_PROPERTY(qreal contentY READ contentY WRITE jumpTo NOTIFY scrolled)
    Q_PROPERTY(qreal contentTop READ contentTop NOTIFY areaChanged)
    Q_PROPERTY(qreal contentHeight READ contentHeight NOTIFY areaChanged)
    Q_PROPERTY(bool moving READ moving NOTIFY movingChanged)
    Q_PROPERTY(bool editing READ editing WRITE setEditing NOTIFY editingChanged)
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(bool source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QVariantMap format READ format NOTIFY formatChanged)
    Q_PROPERTY(bool hasSelection READ hasSelection NOTIFY selectionChanged)
    Q_PROPERTY(QVariantMap codeBlock READ codeBlock NOTIFY codeChanged)
    Q_PROPERTY(QVariantMap wideBlock READ wideBlock NOTIFY codeChanged)
    Q_PROPERTY(QVariantMap figure READ figure NOTIFY figureChanged)
    Q_PROPERTY(QVariantMap table READ table NOTIFY tableChanged)
    Q_PROPERTY(bool covered MEMBER m_covered)
    Q_PROPERTY(QVariantMap picture READ pointedPicture NOTIFY pictureChanged)
    Q_PROPERTY(bool fillsWidth MEMBER m_fillsWidth)
    Q_PROPERTY(QString partOf MEMBER m_partOf)
    Q_PROPERTY(QVariantMap search MEMBER m_search)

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
    bool sharesFrames() const { return m_shares; }

    Q_INVOKABLE void open(const QByteArray &markdown, const QString &folder, const QString &fragment = {});
    void setReleaseNotes(bool on) { m_releaseNotes = on; }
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
    QString language() const { return m_language; }
    void setLanguage(const QString &language);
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
    Q_INVOKABLE void find(const QString &text, bool backwards = false, bool wordStart = false);
    Q_INVOKABLE void endFind() { find({}); }
    struct Spot {
        long heading = -1;
        qreal below = 0;
    };
    Spot spot() const;
    void startAt(const Spot &spot) { m_start = spot; }
    Q_INVOKABLE QString selectedLine() const;
    int findIndex() const { return m_findIndex; }
    int findTotal() const { return m_findTotal; }

    QVariantMap codeBlock() const { return m_codeBlock; }
    QVariantMap wideBlock() const { return m_wideBlock; }
    Q_INVOKABLE void pointAtCode(qreal x, qreal y);
    Q_INVOKABLE void leaveCode();
    Q_INVOKABLE bool copyCode(qlonglong id);
    Q_INVOKABLE void wrapCode(qlonglong id, bool wrapped);
    Q_INVOKABLE void scrollCode(qlonglong id, qreal to);
    Q_INVOKABLE QVariantList codeLanguages(const QString &query, const QString &current) const;
    Q_INVOKABLE bool setCodeLanguage(qlonglong id, const QString &language);

    QVariantMap figure() const;
    Q_INVOKABLE void zoomFigure(qlonglong id, qreal factor);
    Q_INVOKABLE void resetFigure(qlonglong id);
    Q_INVOKABLE bool copyFigure(qlonglong id);

    QVariantMap table() const;
    Q_INVOKABLE bool copyTable(qlonglong id);
    enum TableEdit {
        AddRowAbove = MDCORE_TABLE_ROW_ABOVE,
        AddRowBelow = MDCORE_TABLE_ROW_BELOW,
        DeleteRow = MDCORE_TABLE_ROW_DELETE,
        MoveRowUp = MDCORE_TABLE_ROW_UP,
        MoveRowDown = MDCORE_TABLE_ROW_DOWN,
        AddColumnLeft = MDCORE_TABLE_COLUMN_LEFT,
        AddColumnRight = MDCORE_TABLE_COLUMN_RIGHT,
        DeleteColumn = MDCORE_TABLE_COLUMN_DELETE,
        MoveColumnLeft = MDCORE_TABLE_COLUMN_MOVE_LEFT,
        MoveColumnRight = MDCORE_TABLE_COLUMN_MOVE_RIGHT
    };
    Q_ENUM(TableEdit)
    Q_INVOKABLE void refreshTable();
    Q_INVOKABLE bool selectTable(qlonglong id, int row, int column);
    Q_INVOKABLE bool editTable(qlonglong id, int row, int column, int op);
    QVariantMap pointedPicture() const;
    Q_INVOKABLE void expandTable(qlonglong id);
    Q_INVOKABLE void expandFigure(qlonglong id);
    Q_INVOKABLE void expandPicture();

    static QStringList headingSlugs(const QStringList &titles);

signals:
    void editingChanged();
    void sourceChanged();
    void languageChanged();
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
    void codeChanged();
    void figureChanged();
    void tableChanged();
    void pictureChanged();
    void expandRequested(const Expanded &item);
    void documentRequested(const QString &path, const QString &fragment, bool newTab);
    void menuRequested(qreal x, qreal y, const QVariantMap &cell);

protected:
    bool event(QEvent *event) override;
    bool eventFilter(QObject *watched, QEvent *event) override;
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
    void placeCaret(bool now = false);
    void takeCaret(const QPointF &at, bool extend);
    void movePage(int pages, bool extend);
    void caretMoved();
    void edited(bool toCaret = true);
    void endPreedit();
    void insert(const QString &text, bool typed);
    void showCaret(bool restart);
    void updateKeys();
    void updateFormat();
    void showSource();
    bool toggleTask(const QPointF &at);
    bool insertTable();
    struct Place {
        int width = 0, height = 0;
        qreal left = 0, top = 0, scale = 0;
    };
    void *core() const { return m_frames ? m_frames->core() : nullptr; }
    Place place() const;
    void start(void *display);
    void giveDocument();
    void giveStyle();
    void giveMessages();
    void layOut();
    void ask();
    void frameDone();
    bool updateArea();
    void jumpToPlace(qreal y);
    bool setY(qreal y);
    void glideTo(qreal y);
    void stopMotion();
    qreal lineHeight() const;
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
    void followLink(const QByteArray &href, bool newTab = false);
    void startPictures();
    void watchExposure(QQuickWindow *window);
    void answerImages();
    using Reader = std::shared_ptr<PictureReader>;
    struct ImageSize {
        QByteArray address;
        QSize size;
        bool vector;
    };
    void withPicture(const QByteArray &address, bool whole, std::function<void(const Reader &)> use);
    void readPicture(const QByteArray &address, QSize size, int frame, const Reader &reader, std::function<void(const PictureFrame &, const Reader &)> use);
    void sizePicture(const QByteArray &address, bool whole, std::function<void(const ImageSize &, const Reader &)> use);
    void measurePicture(const QByteArray &address);
    void drawPicture(const QByteArray &address, QSize size);
    void giveSizes();
    bool picturesMove() const;
    void playPictures();
    void showNextPictures();
    void showNextPicture(const QByteArray &address, const PictureFrame &frame, const Reader &reader);
    void findWideBlocks();
    void updateCode();
    void showCode(const QVariantMap &block, const QVariantMap &wide);
    void forgetCode();
    long figureAt(const QPointF &at, mdcore_figure *figure) const;
    void updateFigure();
    void showFigure(const std::optional<mdcore_figure> &figure);
    struct PagePicture {
        QRectF frame;
        QByteArray address;
        QString alt;
        bool operator==(const PagePicture &other) const { return frame == other.frame && address == other.address && alt == other.alt; }
    };
    std::optional<PagePicture> pictureAt(const QPointF &at) const;
    void updatePicture();
    void expand(const PagePicture &picture);
    bool pressPicture(const QPointF &at);
    QString sectionAt(qreal y) const;
    static bool copyText(const char *text, long length);
    void releaseFigure();
    void zoomFigureAt(long id, qreal factor, const QPointF &at);
    bool pressFigure(bool twice);
    bool dragFigure(const QPointF &to);
    bool dropFigure();
    using ColumnEdge = std::pair<long, long>;
    long tableNear(const QPointF &pointer, mdcore_table_cell *cell) const;
    void updateTable();
    QVariantMap cellAt(const QPointF &at) const;
    void showTable(const std::optional<mdcore_table_cell> &table);
    void releaseColumn();
    void releaseTable();
    void showColumnEdge(const std::optional<ColumnEdge> &edge);
    void setColumn(const mdcore_table_edge &edge, qreal width);
    void moveColumn();
    bool pressColumn(int presses);
    bool dragColumn(const QPointF &to);
    bool dropColumn();
    void wheelZooms(QWheelEvent *event);
    void zoomWaiting();
    bool pinchFigure(QNativeGestureEvent *event);
    void drawFigures();
    QString imagePath(const QByteArray &address) const;
    qreal topOf(long heading) const;
    QString selectedText() const;

    std::unique_ptr<Frames> m_frames;
    std::atomic<bool> m_told{false};
    QPointer<Theme> m_theme;
    QPointer<Fonts> m_fonts;
    QByteArray m_markdown;
    QString m_folder, m_fragment;
    bool m_releaseNotes = false, m_hasDocument = false, m_starting = false, m_shares = false, m_rests = false;
    bool m_staleStyle = true;
    Place m_fitted;
    quint64 m_shown = 0;

    qreal m_zoom = 1, m_y = 0, m_top = 0, m_pageHeight = 0;
    std::optional<qreal> m_target;
    ScrollMotion m_motion;
    qreal m_glideFrom = 0, m_glided = 0;
    bool m_moving = false;

    int m_findIndex = 0, m_findTotal = 0;
    QVariantMap m_search;
    QVariantList m_headings;
    int m_heading = -1;
    std::optional<qreal> m_jumped;
    QString m_language;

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

    std::optional<QPointF> m_codePoint;
    std::optional<Spot> m_start;
    std::vector<mdcore_scrolling_code> m_wide;
    QVariantMap m_codeBlock, m_wideBlock;

    struct Drag {
        long block;
        QPointF last;
    };
    struct Pinch {
        QPointF start;
        std::optional<long> block;
        QRectF frame;
        qreal up = 0;
    };
    std::optional<mdcore_figure> m_figure;
    std::optional<PagePicture> m_picture;
    bool m_fillsWidth = false;
    quint64 m_expansion = 0;
    QString m_partOf;
    std::optional<Drag> m_figureDrag;
    std::optional<Pinch> m_pinch;
    struct Wheel {
        QPointF at;
        qreal steps, up;
    };
    std::optional<Wheel> m_wheelWaits;

    struct ColumnDrag {
        mdcore_table_edge edge;
        qreal from;
        std::optional<qreal> width;
    };
    std::optional<mdcore_table_cell> m_table;
    std::optional<ColumnDrag> m_columnDrag;
    std::optional<ColumnEdge> m_columnEdge;
    bool m_covered = false;

    WebPictures m_web;
    QList<ImageSize> m_sizes;
    QTimer m_sizesWait, m_nextPicture{this};
    struct Animation {
        enum { Waiting, Loading, Ended } state = Waiting;
        int frame = 0, played = 0;
        qint64 due = 0;
        Reader reader;
    };
    QHash<QByteArray, Animation> m_animations;
    QElapsedTimer m_clock;
    QPointer<QQuickWindow> m_exposing;

    QThreadPool m_pool;
    bool m_drawsFigures = false;
    quint64 m_nextGeneration = 0;
    struct Picture {
        qint64 size = 0;
        QDateTime changed;
        quint64 generation = 0;
        bool operator!=(const Picture &other) const { return size != other.size || changed != other.changed; }
    };
    static Picture picture(const QString &path);
    QHash<QByteArray, Picture> m_pictures;
    void forgetImages();
};
