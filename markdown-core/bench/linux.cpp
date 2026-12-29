#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QNetworkProxy>
#include <QQuickItem>
#include <QThread>
#include <algorithm>
#include <cstdio>
#include <functional>
#include <malloc.h>
#include <time.h>

namespace {

double clockMs(clockid_t clock) {
    timespec at;
    clock_gettime(clock, &at);
    return at.tv_sec * 1e3 + at.tv_nsec / 1e6;
}
double wall() { return clockMs(CLOCK_MONOTONIC); }
double threadCpu() { return clockMs(CLOCK_THREAD_CPUTIME_ID); }
double processCpu() { return clockMs(CLOCK_PROCESS_CPUTIME_ID); }

struct Application : QGuiApplication {
    using QGuiApplication::QGuiApplication;
    static int exec();
    bool notify(QObject *receiver, QEvent *event) override {
        if (QThread::currentThread() != thread() || std::exchange(inside, true))
            return QGuiApplication::notify(receiver, event);
        const double start = wall();
        const bool done = QGuiApplication::notify(receiver, event);
        longest = std::max(longest, wall() - start);
        inside = false;
        return done;
    }
    static inline bool inside = false;
    static inline double longest = 0;
};

}

#define main appMain
#define QGuiApplication Application
#include "main.cpp"
#undef QGuiApplication
#undef main

#include "backend.h"

namespace {

constexpr double viewWidth = 900, viewHeight = 800, viewScale = 2;
constexpr double scrollStep = 40, scrollLimit = 24000, frameBudget = 1000.0 / 120;
constexpr int keys = 20;

void print(const QByteArray &name, double value) {
    printf("%s %.4f\n", name.constData(), value);
    fflush(stdout);
}

double percentile(std::vector<double> values, double share) {
    std::sort(values.begin(), values.end());
    return values.empty() ? 0 : values[size_t(share * (values.size() - 1) + .5)];
}

double heapMb() { return mallinfo2().uordblks / 1048576.0 + mallinfo2().hblkhd / 1048576.0; }

double graphicsMb() {
    QHash<QByteArray, double> clients;
    for (const QString &name : QDir("/proc/self/fdinfo").entryList(QDir::Files)) {
        QFile file("/proc/self/fdinfo/" + name);
        if (!file.open(QIODevice::ReadOnly))
            continue;
        QByteArray client;
        double sum = 0;
        for (const QByteArray &line : file.readAll().split('\n')) {
            const QByteArrayList words = line.simplified().split(' ');
            if (words[0] == "drm-client-id:")
                client = words.value(1);
            else if (words[0].startsWith("drm-resident-"))
                sum += words.value(1).toDouble() / (words.value(2) == "MiB" ? 1 : words.value(2) == "KiB" ? 1024 : 1048576);
        }
        if (!client.isEmpty())
            clients[client] = sum;
    }
    double all = 0;
    for (double sum : std::as_const(clients))
        all += sum;
    return all;
}

double privateMb() {
    QFile file("/proc/self/smaps_rollup");
    if (!file.open(QIODevice::ReadOnly))
        return 0;
    double sum = 0;
    for (const QByteArray &line : file.readAll().split('\n'))
        if (line.startsWith("Private_"))
            sum += line.simplified().split(' ').value(1).toDouble() / 1024;
    return sum;
}

QByteArray changed(const QByteArray &source, long *at) {
    qsizetype middle = source.indexOf("\n\n", source.size() / 2);
    if (middle < 0)
        middle = source.size();
    *at = long(middle) + 4;
    return QByteArray(source).insert(middle, "\n\nA paragraph that another program put in the file.\n\n");
}

struct Core {
    Core(const QByteArray &source) {
        mdcore_surface surface{this, take, give, share};
        core = mdcore_create(&surface);
        void *const fonts[] = {mdcore_font_create("sans-serif", 15, 400, false), mdcore_font_create("sans-serif", 15, 700, false),
                               mdcore_font_create("sans-serif", 15, 600, false), mdcore_font_create("monospace", 15, 400, false)};
        mdcore_style style{};
        style.body_font = fonts[0];
        style.bold_font = fonts[1];
        style.heading_font = fonts[2];
        style.code_font = fonts[3];
        style.body_size = 15;
        style.line_height = 1.6;
        style.column_width = 820;
        style.page_padding = 40;
        style.zoom = 1;
        style.text = style.secondary = style.link = {0, 0, 0, 255};
        for (auto &color : style.code)
            color = {0, 0, 160, 255};
        mdcore_set_style(core, &style);
        for (void *font : fonts)
            mdcore_font_release(font);
        mdcore_set_markdown(core, source.constData(), source.size());
        mdcore_resize(core, viewWidth, viewHeight, viewScale);
    }
    ~Core() { mdcore_destroy(core); }

    void draw(double y) {
        mdcore_draw(core, y);
        settle();
    }
    void settle() {
        if (mdcore_wants_images(core))
            answer();
        if (mdcore_wants_figures(core))
            mdcore_draw_figures(core);
    }
    void answer() {
        long length = 0, wide = 0, high = 0;
        while (const char *wanted = mdcore_image_wanted(core, &length, &wide, &high)) {
            const QByteArray address(wanted, length);
            if (wide > 0) {
                const QByteArray pixels(wide * high * 4, char(200));
                mdcore_set_image_pixels(core, address.constData(), address.size(), pixels.constData(), wide, high, wide * 4);
            } else {
                const mdcore_image_size size{address.constData(), length, 800, 600, 800};
                mdcore_set_image_sizes(core, &size, 1);
            }
        }
    }
    double lowest() const {
        double top = 0, height = 0;
        mdcore_page_area(core, &top, &height);
        return std::max(top, top + height - viewHeight);
    }
    double toEnd() {
        mdcore_layout_end(core);
        const double y = lowest();
        draw(y);
        mdcore_note_scroll(core, y);
        return y;
    }
    void scroll(const QByteArray &name, double end) {
        std::vector<double> took;
        for (double y = 0; y <= end; y += scrollStep) {
            const double start = threadCpu();
            mdcore_draw(core, y);
            took.push_back(threadCpu() - start);
            settle();
        }
        print(name + "_median_frame_cpu_ms", percentile(took, .5));
        print(name + "_p99_frame_cpu_ms", percentile(took, .99));
        print(name + "_longest_frame_cpu_ms", percentile(took, 1));
        print(name + "_late_frames", std::count_if(took.begin(), took.end(), [](double ms) { return ms > frameBudget; }));
    }
    template <typename Do> static void time(const QByteArray &name, int count, Do &&run) {
        const double start = threadCpu();
        for (int i = 0; i < count; ++i)
            run(i);
        print(name, (threadCpu() - start) / count);
    }

    static uint8_t *take(void *user, int width, int height, int *stride) {
        auto *self = static_cast<Core *>(user);
        self->pixels.resize(qsizetype(width) * height * 4);
        *stride = width * 4;
        return reinterpret_cast<uint8_t *>(self->pixels.data());
    }
    static void give(void *, uint8_t *, bool, bool) {}
    static bool share(void *, mdcore_shared_image *image, bool) {
        image->release(image);
        return true;
    }

    void *core;
    QByteArray pixels;
};

QByteArray common(const QByteArray &text) { return text.contains("the") ? "the" : "\u3002"; }

void measureCore(const QByteArray &source) {
    const QByteArray word = common(source);
    Core::time("startup_ms", 1, [](int) { Core("a\n").draw(0); });
    std::unique_ptr<Core> view;
    Core::time("first_view_ms", 1, [&](int) {
        view = std::make_unique<Core>(source);
        view->draw(0);
    });
    Core::time("parse_ms", 5, [&](int) { Core parsed(source); });
    view->scroll("first_scroll", std::min(view->lowest(), scrollLimit));
    view->scroll("second_scroll", std::min(view->lowest(), scrollLimit));
    view.reset();

    long at = 0;
    const QByteArray more = changed(source, &at);
    Core typed(source);
    typed.draw(0);
    double bottom = 0;
    Core::time("end_frame_ms", 1, [&](int) { bottom = typed.toEnd(); });
    Core::time("resize_at_end_ms", 5, [&](int i) {
        mdcore_note_scroll(typed.core, bottom);
        mdcore_resize(typed.core, viewWidth - (i % 2 ? 0 : 40), viewHeight, viewScale);
        typed.draw(bottom);
    });
    Core::time("change_ms", 1, [&](int) {
        mdcore_set_markdown(typed.core, more.constData(), more.size());
        typed.draw(bottom);
    });
    Core::time("type_middle_cpu_ms", keys, [&](int i) {
        mdcore_replace_text(typed.core, at + i, at + i, "x", 1);
        typed.draw(bottom);
    });
    Core::time("select_all_ms", 5, [&](int) { mdcore_select_all(typed.core); });
    long length = 0;
    Core::time("copy_all_ms", 5, [&](int) { mdcore_selection_reader_copy(typed.core, &length); });
    long index = 0, total = 0;
    double top = 0, high = 0;
    Core::time("find_ms", 1, [&](int) { mdcore_find(typed.core, word.constData(), word.size(), false, false, true, &index, &total, &top, &high); });
    Core::time("find_step_ms", keys, [&](int) { mdcore_find(typed.core, word.constData(), word.size(), false, false, true, &index, &total, &top, &high); });
}

struct App {
    App() {
        window = qobject_cast<QQuickWindow *>(QGuiApplication::topLevelWindows().value(0));
        if (!window)
            qFatal("no window");
        QObject::connect(window, &QQuickWindow::frameSwapped, window, [this] { ++swaps; }, Qt::QueuedConnection);
    }
    template <typename T> T *named(const char *name) const {
        return qobject_cast<T *>(qmlContext(window)->contextProperty(name).template value<QObject *>());
    }
    Backend &backend() {
#if __has_include("tabs.h")
        return *named<Tabs>("tabs")->current()->backend();
#else
        return *named<Backend>("backend");
#endif
    }
    MarkdownPage &page() {
#if __has_include("tabs.h")
        return *named<Tabs>("tabs")->current()->page();
#else
        return *window->findChild<MarkdownPage *>("page");
#endif
    }
    void until(const std::function<bool()> &done, int most = 20000) {
        QTimer wake;
        wake.start(20);
        const double start = wall();
        while (!done()) {
            QCoreApplication::processEvents(QEventLoop::WaitForMoreEvents);
            if (wall() - start > most)
                qFatal("nothing after %d ms", most);
        }
    }
    static void rest(int ms) {
        QEventLoop loop;
        QTimer::singleShot(ms, &loop, &QEventLoop::quit);
        loop.exec();
    }
    bool shown() { return !page().moving() && page().m_frames && page().m_shown > 0 && page().m_shown == page().m_frames->asked(); }
    void step(const QByteArray &name, int count, const std::function<void(int)> &run) {
        std::vector<double> stall, latency;
        const double cpu = processCpu();
        for (int i = 0; i < count; ++i) {
            Application::longest = 0;
            const double start = wall();
            run(i);
            const double direct = wall() - start;
            const int before = swaps;
            until([&] { return shown() && swaps > before; }, 5000);
            latency.push_back(wall() - start);
            stall.push_back(std::max(direct, Application::longest));
        }
        print(name + "_app_cpu_ms", (processCpu() - cpu) / count);
        print(name + "_app_stall_ms", percentile(stall, .5));
        print(name + "_app_shown_ms", percentile(latency, .5));
    }
    void scrollBy(double step) {
        const double before = page().contentY();
        page().jumpTo(before + step);
        if (page().contentY() == before)
            page().jumpTo(0);
        page().ask();
    }
#if __has_include("tabs.h")
    void openMore(const QString &path, int count) {
        Tabs &tabs = *named<Tabs>("tabs");
        for (int i = 0; i < count; ++i) {
            const QString copy = path + QString::number(i) + ".md";
            QFile::remove(copy);
            if (!QFile::copy(path, copy))
                qFatal("cannot copy the document");
            tabs.openNew(copy, {}, tabs.count(), true);
            if (tabs.current()->backend()->path() != copy)
                qFatal("a tab did not open");
            until([&] { return shown(); });
        }
    }
#endif
    void key(int code, const QString &text, Qt::KeyboardModifiers held = Qt::NoModifier) {
        QKeyEvent press(QEvent::KeyPress, code, held, text);
        QCoreApplication::sendEvent(&page(), &press);
    }

    QQuickWindow *window = nullptr;
    int swaps = 0;
};

void measureUse(App &app, const QString &path) {
    const auto memory = [&](const QByteArray &name) {
        app.rest(1200);
        print(name + "_private_mb", privateMb());
        print(name + "_heap_mb", heapMb());
        print(name + "_graphics_mb", graphicsMb());
    };
    const auto during = [&](const QByteArray &name, int ms, const std::function<void()> &run) {
        const double start = wall(), cpu = processCpu();
        const int before = app.swaps;
        while (wall() - start < ms)
            run();
        print(name + "_share", 100 * (processCpu() - cpu) / (wall() - start));
        print(name + "_frames", 1000 * (app.swaps - before) / (wall() - start));
    };
    const auto still = [] { App::rest(100); };
    memory("use_open");
    during("use_read", 2000, still);
    during("use_scroll", 3000, [&] {
        const int before = app.swaps;
        app.scrollBy(12);
        app.until([&] { return app.swaps > before; }, 1000);
    });
    memory("use_scrolled");
    app.page().jumpTo(0);
    app.page().setEditing(true);
    during("use_caret", 2000, still);
    double next = wall();
    during("use_type", 3000, [&] {
        app.key(Qt::Key_X, "x");
        next += 100;
        App::rest(int(std::max(0.0, next - wall())));
    });
    for (int i = 0; i < 60; ++i)
        app.page().undo();
    app.page().setEditing(false);
    memory("use_typed");
#if __has_include("tabs.h")
    const auto closeMore = [&] {
        Tabs &tabs = *app.named<Tabs>("tabs");
        while (tabs.count() > 1)
            tabs.close(tabs.count() - 1);
    };
    app.openMore(path, 5);
    memory("use_tabs");
    closeMore();
    app.openMore(path, 5);
    closeMore();
    Application::longest = 0;
    memory("use_closed");
    print("use_closed_stall_ms", Application::longest);
#endif
    for (int i = 0; i < 20; ++i) {
        app.window->resize(900 + i % 5 * 60, 700 + i % 4 * 40);
        app.rest(60);
    }
    app.rest(3000);
    memory("use_resized");
}

void measureApp(double entered) {
    App app;
    const QStringList cases = qEnvironmentVariable("BENCH_CASES").split(',', Qt::SkipEmptyParts);
    const auto wanted = [&](const char *name) { return cases.isEmpty() || cases.contains(name); };
    const QString path = app.backend().path();
    const double loaded = wall();
    print("launch_load_ms", loaded - entered);
    app.until([&] { return app.page().m_shown > 0 && app.swaps > 0; });
    print("launch_frame_ms", wall() - loaded);
    print("launch_ms", wall() - qEnvironmentVariable("BENCH_START").toDouble());
    print("launch_cpu_ms", processCpu());
    Application::longest = 0;
    app.rest(600);
    print("opened_stall_ms", Application::longest);
    print("private_mb", privateMb());
    print("app_heap_mb", heapMb());

    if (wanted("use"))
        measureUse(app, path);
    if (wanted("idle")) {
        app.page().jumpTo(app.page().contentHeight());
        app.rest(3400);
        const double before = processCpu();
        const int swaps = app.swaps;
        app.rest(1000);
        print("idle_cpu_ms", processCpu() - before);
        print("idle_frames", app.swaps - swaps);
        app.page().jumpTo(0);
    }
    if (wanted("scroll"))
        app.step("scroll", 200, [&](int) { app.scrollBy(scrollStep); });
    if (wanted("find")) {
        const QString word = QString::fromUtf8(common(app.page().markdown()));
        app.step("find", 1, [&](int) { app.page().find(word); });
        app.step("find_step", 5, [&](int) { app.page().find(word); });
        app.page().find({});
    }
    if (wanted("select")) {
        app.step("select_all", 1, [&](int) { app.page().selectAll(); });
        app.step("copy", 1, [&](int) { app.page().copy(); app.page().ask(); });
    }
    if (wanted("resize")) {
        const int wide = app.window->width();
        const auto resize = [&](int width) { app.window->resize(width, app.window->height()); };
        resize(wide - 80);
        app.rest(300);
        if (app.window->width() != wide - 80)
            qFatal("the window keeps its width");
        app.step("resize", 6, [&](int i) { resize(wide - (i % 2 ? 80 : 40)); });
        resize(wide);
        app.rest(300);
    }
    if (wanted("reload")) {
        QFile file(path);
        if (!file.open(QIODevice::ReadWrite))
            qFatal("cannot write the copy");
        long at = 0;
        const QByteArray more = changed(file.readAll(), &at);
        file.seek(0);
        if (file.write(more) != more.size() || !file.flush())
            qFatal("cannot write the copy");
        file.close();
        app.step("reload", 1, [&](int) { app.backend().check(); });
    }
    if (wanted("type")) {
        app.page().jumpTo(app.page().contentHeight() / 2);
        app.page().setEditing(true);
        app.until([&] { return app.shown(); });
        app.step("type_middle", keys, [&](int) { app.key(Qt::Key_X, "x"); });
        app.rest(300);
        app.step("compare", 5, [&](int) { app.backend().compare(app.page().markdown()); app.page().ask(); });
        app.step("save", 1, [&](int) {
            if (!app.backend().save(app.page().markdown()))
                qFatal("not saved: %s", qPrintable(app.backend().error()));
            app.page().ask();
        });
        app.step("jump_end", 1, [&](int) { app.page().scrollToEnd(); });
        app.until([&] { return !app.page().moving() && app.shown(); });
        app.key(Qt::Key_End, {}, Qt::ControlModifier);
        app.until([&] { return app.shown(); });
        app.step("type_end", keys, [&](int) { app.key(Qt::Key_X, "x"); });
        app.rest(300);
        app.page().setEditing(false);
    }
    if (wanted("sidebar")) {
        auto *sidebar = app.window->findChild<QQuickItem *>("sidebar");
        if (!sidebar)
            qFatal("no sidebar");
        const auto show = [&](const char *pane) { QMetaObject::invokeMethod(sidebar, "show", Q_ARG(QVariant, QString(pane))); };
        app.step("outline", 1, [&](int) { show("outline"); app.page().ask(); });
        app.step("folder", 1, [&](int) { show("files"); app.page().ask(); });
        const auto add = [&](int i) {
            QFile file(path + ".folder " + QString::number(i * 7919 % 1000) + ".md");
            if (!file.open(QIODevice::WriteOnly))
                qFatal("cannot fill the folder");
        };
        for (int i = 0; i < 300; ++i)
            add(i);
        app.rest(400);
        app.step("folder_change", 5, [&](int i) { add(300 + i); app.named<FolderTree>("files")->update(); app.page().ask(); });
        QMetaObject::invokeMethod(sidebar, "close");
    }
#if __has_include("tabs.h")
    if (wanted("tabs")) {
        constexpr int more = 5;
        app.rest(200);
        Tabs &tabs = *app.named<Tabs>("tabs");
        const double before = privateMb(), heap = heapMb();
        app.openMore(path, more);
        app.rest(400);
        print("tab_private_mb", (privateMb() - before) / more);
        print("tab_heap_mb", (heapMb() - heap) / more);
        app.step("tab_switch", 10, [&](int) { tabs.step(1); });
    }
#endif
}

}

double entered = 0, ready = 0;

void begin() {
    if (!qEnvironmentVariableIsSet("BENCH_START"))
        return;
    ready = wall();
    QNetworkProxy::setApplicationProxy({QNetworkProxy::HttpProxy, "127.0.0.1", 9});
    print("launch_process_ms", entered - qEnvironmentVariable("BENCH_START").toDouble());
    print("launch_qt_ms", ready - entered);
}
Q_COREAPP_STARTUP_FUNCTION(begin)

int Application::exec() {
    measureApp(ready);
    fflush(stdout);
    _Exit(0);
}

int main(int argc, char *argv[]) {
    entered = wall();
    if (qEnvironmentVariableIsSet("BENCH_START"))
        return appMain(argc, argv);
    QFile file(QFile::decodeName(argv[argc - 1]));
    if (argc < 2 || !file.open(QIODevice::ReadOnly))
        qFatal("markdown-preview_bench <file>");
    measureCore(file.readAll());
}
