#include <QFontDatabase>
#include <QDBusConnectionInterface>
#include <QProcess>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocalServer>
#include <QMetaMethod>
#include <QLocalSocket>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QClipboard>
#include <QInputMethodEvent>
#include <QStyleHints>
#include <QtTest>
#include <functional>
#include <future>
#include <malloc.h>
#include <memory>
#include <unistd.h>

#include "backend.h"
#include "filepicker.h"
#include "folderplaces.h"
#include "foldertree.h"
#include "defaultapp.h"
#include "fonts.h"
#include "filepicker.h"
#include "markdownpage.h"
#include "onewindow.h"
#include "picturecanvas.h"
#include "svgmotion.h"
#include "tabs.h"
#include "theme.h"
#include "translator.h"
#include "releasenotes.h"
#include "updater.h"
#include "usagereport.h"
#include "webpictures.h"

namespace {

std::function<qint64()> on(qint64 day) {
    return [day] { return day; };
}

bool write(const QString &path, const QByteArray &contents) {
    QFile file(path);
    return file.open(QIODevice::WriteOnly) && file.write(contents) == contents.size();
}

void turnWheel(QWindow *window, const QPointF &at, int angle, Qt::KeyboardModifiers keys = {}) {
    QWheelEvent event(at, window->mapToGlobal(at), {}, QPoint(0, angle), Qt::NoButton, keys, Qt::NoScrollPhase, false);
    QCoreApplication::sendEvent(window, &event);
}

int lines(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().count('\n') : 0;
}

QQuickItem *item(QQuickItem *from, const QString &name) {
    for (auto *child : from->childItems()) {
        if (child->objectName() == name)
            return child;
        if (auto *found = item(child, name))
            return found;
    }
    return nullptr;
}

class LinkCatcher : public QObject {
    Q_OBJECT

public:
    Q_INVOKABLE void take(const QUrl &url) { taken = url; }
    QUrl taken;
};

struct Picker : FilePicker {
    void open(const QString &where) override { folder = where; }
    void openFolder(const QString &where) override {
        folder = where;
        ++folders;
    }
    QString folder;
    int folders = 0;
};

struct App {
    explicit App(const QString &dir, const QString &tool = "none", const QString &entry = {}, const QString &token = {}, const QUrl &usageAddress = {}, const QString &appFolder = {}, const QUrl &updateAddress = {})
        : translator(dir + "/language"), theme(dir), defaultApp(tool, entry), places(dir + "/folders.conf"),
          usage(token, dir + "/usage.conf", usageAddress), updater(appFolder, dir + "/update.conf", updateAddress) {
        QCoreApplication::installTranslator(&translator);
        qmlRegisterUncreatableType<Fonts>("MarkdownPreview", 1, 0, "Fonts", "The window has one");
        qmlRegisterType<MarkdownPage>("MarkdownPreview", 1, 0, "MarkdownPage");
        qmlRegisterType<SmoothScroll>("MarkdownPreview", 1, 0, "SmoothScroll");
        qmlRegisterType<PictureCanvas>("MarkdownPreview", 1, 0, "PictureCanvas");
        qmlRegisterUncreatableType<Theme>("MarkdownPreview", 1, 0, "Theme", "The window has one");
        QObject::connect(&engine, &QQmlEngine::warnings, &engine, [this](const QList<QQmlError> &errors) {
            for (const auto &error : errors)
                warnings << error.toString();
        });
        engine.rootContext()->setContextProperty("translator", &translator);
        engine.rootContext()->setContextProperty("theme", &theme);
        engine.rootContext()->setContextProperty("fonts", &fonts);
        engine.rootContext()->setContextProperty("defaultApp", &defaultApp);
        engine.rootContext()->setContextProperty("files", &files);
        engine.rootContext()->setContextProperty("usage", &usage);
        engine.rootContext()->setContextProperty("updater", &updater);
        engine.rootContext()->setContextProperty("tabs", &tabs);
        QObject::connect(&tabs, &Tabs::folderRequested, &files, &FolderTree::showFolder);
        engine.load(QUrl("qrc:/Main.qml"));
        if (engine.rootObjects().isEmpty())
            return;
        window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
        if (!window || !QTest::qWaitForWindowExposed(window))
            return;
        window->requestActivate();
        if (QTest::qWaitForWindowActive(window))
            page = tabs.current()->page();
    }

    bool shows(const QColor &color) const {
        const QImage image = window->grabWindow();
        for (int y = 0; y < image.height(); y += 4)
            for (int x = 0; x < image.width(); x += 4)
                if (image.pixelColor(x, y).rgb() == color.rgb())
                    return true;
        return false;
    }

    Translator translator;
    Theme theme;
    Picker picker;
    Tabs tabs{&picker};
    Backend &backend = *tabs.current()->backend();
    Fonts fonts;
    DefaultApp defaultApp;
    FolderPlaces places;
    UsageReport usage;
    Updater updater;
    FolderTree files{places, &picker};
    QStringList warnings;
    QQmlApplicationEngine engine;
    QQuickWindow *window = nullptr;
    MarkdownPage *page = nullptr;
};

QByteArray png(QSize size, const QColor &color) {
    QImage image(size, QImage::Format_RGB32);
    image.fill(color);
    QBuffer buffer;
    image.save(&buffer, "PNG");
    return buffer.data();
}

QByteArray response(const QByteArray &body, const QByteArray &head = "HTTP/1.1 200 OK\r\nCache-Control: no-store") {
    return head + "\r\nConnection: close\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body;
}

struct WebServer : QTcpServer {
    WebServer() {
        connect(this, &QTcpServer::newConnection, this, [this] {
            auto *socket = nextPendingConnection();
            ++open;
            most = std::max(most, open);
            connect(socket, &QTcpSocket::disconnected, this, [this, socket] {
                --open;
                socket->deleteLater();
            });
            connect(socket, &QTcpSocket::readyRead, this, [this, socket] {
                const QByteArray request = socket->readAll();
                const QByteArray path = request.split(' ').value(1);
                requests << request;
                ++asked[path];
                if (silent.contains(path))
                    return;
                socket->write(answers.value(path, response({}, "HTTP/1.1 404 Not Found")));
                socket->disconnectFromHost();
            });
        });
        listen(QHostAddress::LocalHost);
        WebPictures::allowsPlainHttp = true;
    }
    ~WebServer() override { WebPictures::allowsPlainHttp = false; }
    QByteArray at(const QByteArray &path) const { return "http://127.0.0.1:" + QByteArray::number(serverPort()) + path; }

    QHash<QByteArray, QByteArray> answers;
    QSet<QByteArray> silent;
    QHash<QByteArray, int> asked;
    QList<QByteArray> requests;
    int open = 0, most = 0;
};

struct EventServer : QTcpServer {
    EventServer() {
        connect(this, &QTcpServer::newConnection, this, [this] {
            auto *socket = nextPendingConnection();
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            connect(socket, &QTcpSocket::readyRead, this, [this, socket] {
                QByteArray all = socket->property("all").toByteArray() + socket->readAll();
                socket->setProperty("all", all);
                const qsizetype end = all.indexOf("\r\n\r\n");
                static const QRegularExpression length("content-length: (\\d+)", QRegularExpression::CaseInsensitiveOption);
                if (end < 0 || all.size() - end - 4 < length.match(QString::fromLatin1(all.left(end))).captured(1).toInt())
                    return;
                heads << all.left(end);
                events << QJsonDocument::fromJson(all.mid(end + 4)).object();
                socket->write(response("{\"status\":1}"));
                socket->disconnectFromHost();
            });
        });
        listen(QHostAddress::LocalHost);
    }
    QUrl address() const { return QUrl("http://127.0.0.1:" + QString::number(serverPort()) + "/i/v0/e/"); }

    QList<QByteArray> heads;
    QList<QJsonObject> events;
};

QString fakeHyprctl(const QString &directory) {
    const QString command = directory + "/hyprctl";
    write(command, "#!/bin/bash\necho >> '" + directory.toUtf8() + "/calls'\ncat '" + directory.toUtf8()
                       + "/response.json'\n");
    QFile::setPermissions(command, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
    return command;
}

QJsonObject readCatalog(const QString &path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
}

QStringList placeholders(const QString &text) {
    static const QRegularExpression placeholder("%L?(?:[1-9][0-9]?|n)");
    QStringList found;
    for (auto it = placeholder.globalMatch(text); it.hasNext();)
        found << it.next().captured();
    found.sort();
    return found;
}

QMap<QString, bool> translatables(const QString &folder, QStringList *problems) {
    QMap<QString, bool> found;
    for (const QFileInfo &info : QDir(folder).entryInfoList({"*.qml", "*.js", "*.cpp", "*.h"}, QDir::Files)) {
        QFile file(info.filePath());
        if (!file.open(QIODevice::ReadOnly))
            continue;
        const QString code = QString::fromUtf8(file.readAll());
        qsizetype i = 0;
        auto literal = [&](QString *text) {
            const QChar quote = code[i++];
            for (; i < code.size() && code[i] != quote; ++i) {
                if (code[i] == '\\' && i + 1 < code.size()) {
                    const QChar escaped = code[++i];
                    const int digits = escaped == 'u' ? 4 : escaped == 'x' ? 2 : 0;
                    bool hex = false;
                    const ushort unit = code.mid(i + 1, digits).toUShort(&hex, 16);
                    if (digits && hex) {
                        *text += QChar(unit);
                        i += digits;
                    } else {
                        *text += escaped == 'n' ? QChar('\n') : escaped == 't' ? QChar('\t') : escaped;
                    }
                } else {
                    *text += code[i];
                }
            }
            ++i;
        };
        auto skipSpace = [&] {
            while (i < code.size() && code[i].isSpace())
                ++i;
        };
        while (i < code.size()) {
            const QChar c = code[i];
            if (code.mid(i, 2) == "//") {
                i = code.indexOf('\n', i);
                if (i < 0)
                    break;
            } else if (code.mid(i, 2) == "/*") {
                i = code.indexOf("*/", i + 2);
                if (i < 0)
                    break;
                i += 2;
            } else if (c == '"' || c == '\'') {
                QString skipped;
                literal(&skipped);
            } else if (c.isLetter() || c == '_') {
                const qsizetype start = i;
                while (i < code.size() && (code[i].isLetterOrNumber() || code[i] == '_'))
                    ++i;
                const QString word = code.mid(start, i - start);
                skipSpace();
                if ((word != "qsTr" && word != "tr") || i >= code.size() || code[i] != '(')
                    continue;
                ++i;
                skipSpace();
                if (i >= code.size() || (code[i] != '"' && code[i] != '\'')) {
                    *problems << info.fileName() + ": not a literal: " + code.mid(start, 40);
                    continue;
                }
                QString text;
                do {
                    literal(&text);
                    skipSpace();
                } while (i < code.size() && code[i] == '"');
                int depth = 0, commas = 0;
                while (i < code.size()) {
                    const QChar d = code[i];
                    if (d == '"' || d == '\'') {
                        QString skipped;
                        literal(&skipped);
                        continue;
                    }
                    if (d == '(' || d == '[' || d == '{')
                        ++depth;
                    else if ((d == ')' || d == ']' || d == '}') && depth-- == 0)
                        break;
                    else if (d == ',' && depth == 0)
                        ++commas;
                    ++i;
                }
                found[text] = found.value(text) || commas >= 2;
            } else {
                ++i;
            }
        }
    }
    return found;
}

}

class MarkdownPreviewTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() {
        QVERIFY(m_cache.isValid());
        qputenv("XDG_CACHE_HOME", m_cache.path().toUtf8());
        qunsetenv("OMARCHY_PATH");
        QQuickStyle::setStyle("Material");
    }

    void init() {
        m_config = std::make_unique<QTemporaryDir>();
        QVERIFY(m_config->isValid());
        qputenv("XDG_CONFIG_HOME", m_config->path().toUtf8());
    }

    void treeShowsFoldersAndMarkdown() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("root/sub/deep") && QDir(dir.path()).mkpath("root/.hidden"));
        for (const char *name : {"root/b.md", "root/a10.md", "root/A2.markdown", "root/no.txt", "root/.no.md", "root/sub/deep/x.md", "root/sub/y.md"})
            QVERIFY(write(dir.filePath(name), "# x"));
        const auto names = [](const FolderTree &tree) {
            QStringList names;
            for (int i = 0; i < tree.rowCount(); ++i)
                names << QString(tree.data(tree.index(i), FolderTree::Depth).toInt(), '-') + tree.data(tree.index(i), FolderTree::Name).toString();
            return names;
        };
        FolderPlaces places(dir.filePath("folders.conf"));
        FolderTree tree(places);
        tree.setCurrent(dir.filePath("root/b.md"));
        QCOMPARE(tree.rowCount(), 0);
        tree.setActive(true);
        QCOMPARE(names(tree), QStringList({"sub", "A2.markdown", "a10.md", "b.md"}));
        QCOMPARE(tree.currentRow(), 3);

        tree.setCurrent(dir.filePath("root/sub/deep/x.md"));
        QCOMPARE(tree.rootName(), QString("root"));
        QCOMPARE(names(tree), QStringList({"sub", "-deep", "--x.md", "-y.md", "A2.markdown", "a10.md", "b.md"}));
        QCOMPARE(tree.currentRow(), 2);
        QCOMPARE(tree.parentRow(2), 1);

        tree.toggle(0);
        QCOMPARE(tree.currentRow(), -1);
        QVERIFY(write(dir.filePath("root/c.md"), "# c"));
        QTRY_COMPARE(names(tree), QStringList({"sub", "A2.markdown", "a10.md", "b.md", "c.md"}));

        QVERIFY(QDir(dir.path()).mkpath("other") && write(dir.filePath("other/z.md"), "# z"));
        tree.setCurrent(dir.filePath("other/z.md"));
        QCOMPARE(tree.rootName(), QString("other"));
        QCOMPARE(names(tree), QStringList({"z.md"}));
    }

    void foldersOpenInPlace() {
        QTemporaryDir dir;
        for (int folder = 0; folder < 8; ++folder) {
            QVERIFY(QDir(dir.path()).mkpath(QString("root/f%1").arg(folder)));
            for (int file = 0; file < 30; ++file)
                QVERIFY(write(dir.filePath(QString("root/f%1/%2.md").arg(folder).arg(file)), "# x"));
        }
        for (int file = 0; file < 30; ++file)
            QVERIFY(write(dir.filePath(QString("root/m%1.md").arg(file)), "# m"));
        QVERIFY(write(dir.filePath("root/b.md"), "# b") && write(dir.filePath("root/a.md"), "# a"));
        App app(dir.path());
        QVERIFY(app.window && app.page);
        app.tabs.open(dir.filePath("root/b.md"));
        auto *sidebar = app.window->findChild<QQuickItem *>("sidebar");
        QVERIFY(QMetaObject::invokeMethod(sidebar, "show", Q_ARG(QVariant, "files")));
        auto *list = item(sidebar, "files");
        QTRY_COMPARE(app.files.currentRow(), 9);
        QTest::qWait(50);
        const auto place = [&](int row) {
            QQuickItem *shown = nullptr;
            QMetaObject::invokeMethod(list, "itemAtIndex", Q_RETURN_ARG(QQuickItem *, shown), Q_ARG(int, row));
            return shown ? shown->mapToItem(list, QPointF()).y() : -1000.0;
        };
        const auto toggle = [&](int row, bool twice = false) {
            const qreal before = place(row);
            QVERIFY(before >= 0 && before < list->height() - 28);
            const QPoint at = list->mapToScene(QPointF(80, before + 14)).toPoint();
            QTest::mouseClick(app.window, Qt::LeftButton, {}, at);
            for (int i = 0; i < 6; ++i) {
                QVERIFY2(place(row) == before, qPrintable(QString("row %1 went from %2 to %3").arg(row).arg(before).arg(place(row))));
                QTest::qWait(25);
            }
            QCOMPARE(list->property("currentIndex").toInt(), row);
            if (twice)
                QTest::qWait(QGuiApplication::styleHints()->mouseDoubleClickInterval());
        };
        toggle(2);
        QCOMPARE(app.files.currentRow(), 39);
        toggle(1);
        toggle(0);
        QVERIFY(QMetaObject::invokeMethod(list, "positionViewAtIndex", Q_ARG(int, 60), Q_ARG(int, 1)));
        QTest::qWait(50);
        toggle(62);
        toggle(62, true);
        toggle(62);
        QVERIFY(QMetaObject::invokeMethod(list, "positionViewAtBeginning"));
        QTest::qWait(50);
        QCOMPARE(place(app.files.currentRow()), -1000.0);
        app.files.setFavorite(dir.filePath("root/f2"), true);
        QTest::qWait(50);
        QCOMPARE(place(0), 0.0);
        app.tabs.open(dir.filePath("root/a.md"));
        QTRY_VERIFY(place(app.files.currentRow()) >= 0 && place(app.files.currentRow()) <= list->height() - 28);
        QCOMPARE(app.warnings, QStringList());
    }

    void favoritesKeepTheWholeFolder() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("notes/work/deep") && QDir(dir.path()).mkpath("other/work"));
        for (const char *name : {"notes/a.md", "notes/work/b.md", "notes/work/deep/c.md", "other/z.md", "other/work/y.md"})
            QVERIFY(write(dir.filePath(name), "# x"));
        const QString config = dir.filePath("folders.conf"), notes = dir.filePath("notes"), work = dir.filePath("notes/work"), other = dir.filePath("other");
        FolderPlaces places(config);
        QVERIFY(places.lastFavorite().isEmpty());
        FolderTree tree(places);
        tree.setActive(true);
        tree.setCurrent(dir.filePath("notes/work/deep/c.md"));
        QCOMPARE(tree.rootName(), QString("deep"));

        places.setFavorite(work, true);
        QCOMPARE(tree.root(), work);
        QVERIFY(tree.favorite() && tree.currentRow() >= 0);
        places.setFavorite(notes, true);
        QCOMPARE(tree.root(), notes);
        tree.setCurrent(dir.filePath("other/z.md"));
        QCOMPARE(tree.root(), other);
        QVERIFY(!tree.favorite());
        tree.setCurrent(dir.filePath("notes/work/b.md"));
        QCOMPARE(tree.root(), notes);
        places.setFavorite(notes, false);
        QCOMPARE(tree.root(), notes);
        places.setFavorite(notes, true);

        tree.showFolder(dir.path());
        tree.setCurrent(dir.filePath("notes/a.md"));
        QCOMPARE(tree.root(), dir.path());
        tree.showFolder(other);
        places.setFavorite(work, false);
        QCOMPARE(tree.root(), other);
        places.setFavorite(work, true);
        tree.showFolder(dir.filePath("gone"));
        QCOMPARE(tree.root(), other);

        const FolderPlaces later(config);
        QCOMPARE(later.favorites(), QStringList({notes, work}));
        QCOMPARE(later.lastFavorite(), notes);
        QCOMPARE(later.lastFile(notes), dir.filePath("notes/a.md"));
        QVERIFY(QFile::remove(dir.filePath("notes/a.md")));
        QCOMPARE(later.lastFile(notes), dir.filePath("notes/work/b.md"));

        tree.showFolder(dir.filePath("other/work"));
        QStringList rows;
        for (const QVariant &row : tree.places())
            rows << row.toMap()["name"].toString() + (row.toMap()["inside"].toString().isEmpty() ? "" : "*");
        QCOMPARE(rows, QStringList({"Favorites", "notes", "work*", "Recent", "work*", "other", QFileInfo(dir.path()).fileName(), "deep"}));

        QVERIFY(QDir(notes).removeRecursively());
        QVERIFY(later.favorites().isEmpty() && later.lastFavorite().isEmpty());
        QVERIFY(later.isFavorite(notes));
    }

    void aFavoriteKeepsItsPlaceInALongHistory() {
        QTemporaryDir dir;
        const auto folder = [&](const QString &name) { return QDir(dir.path()).mkpath(name) ? dir.filePath(name) : QString(); };
        const QString first = folder("first"), second = folder("second"), file = second + "/last.md";
        QVERIFY(write(file, "x"));
        FolderPlaces places(dir.filePath("folders.conf"));
        places.setFavorite(first, true);
        places.setFavorite(second, true);
        places.setFavorite(second, true);
        QCOMPARE(places.favorites(), QStringList({first, second}));
        places.visited(second, file);
        for (int i = 0; i < 30; ++i) {
            const QString other = folder("other" + QString::number(i));
            places.visited(other, other + "/a.md");
        }
        QCOMPARE(places.lastFavorite(), second);
        QCOMPARE(places.lastFile(second), file);
        QCOMPARE(places.recent().size(), 8);
        QVERIFY(!places.recent().contains(second));
        places.visited(folder("second/inside"));
        for (int i = 0; i < 10; ++i)
            places.visited(folder("other" + QString::number(i)));
        QCOMPARE(places.lastFavorite(), second);
    }

    void opensAFolderThatThePickerGives() {
        Picker picker;
        QTemporaryDir dir;
        FolderPlaces places(dir.filePath("folders.conf"));
        FolderTree tree(places, &picker);
        tree.showFolder(dir.path());
        tree.pick();
        QCOMPARE(picker.folder, dir.path());
        QVERIFY(QDir(dir.path()).mkpath("a b"));
        QSignalSpy requested(&tree, &FolderTree::folderRequested);
        emit picker.folderSelected(QUrl::fromLocalFile(dir.filePath("a b")));
        QCOMPARE(tree.root(), dir.filePath("a b"));
        QCOMPARE(requested.size(), 1);
    }

    void switchesFoldersFromTheMenu() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("notes/sub") && QDir(dir.path()).mkpath("other"));
        QVERIFY(write(dir.filePath("notes/a.md"), "# A") && write(dir.filePath("other/z.md"), "# Z"));
        App app(dir.path());
        QVERIFY(app.page);
        auto *window = app.window;
        auto *sidebar = window->findChild<QQuickItem *>("sidebar");
        auto *menu = window->findChild<QObject *>("folderMenu");
        auto *star = item(window->contentItem(), "favoriteStar");
        QVERIFY(sidebar && menu && star);

        QTest::keyClick(window, Qt::Key_O, Qt::ControlModifier | Qt::ShiftModifier);
        QCOMPARE(app.picker.folders, 1);
        app.files.showFolder(dir.filePath("other"));
        QVERIFY(sidebar->isVisible() && app.backend.path().isEmpty());
        QTRY_VERIFY(item(window->contentItem(), "sidebarTitle")->width() >= item(window->contentItem(), "sidebarTitle")->implicitWidth());
        app.backend.open(dir.filePath("notes/a.md"));
        QTRY_COMPARE(app.files.rootName(), QString("notes"));
        QVERIFY(!star->isVisible());
        QTest::keyClick(window, Qt::Key_D, Qt::ControlModifier);
        QVERIFY(star->isVisible() && app.files.favorite());
        FolderPlaces(dir.filePath("folders.conf")).setFavorite(dir.filePath("notes"), false);
        emit qGuiApp->focusWindowChanged(window);
        QVERIFY(!star->isVisible());
        QTest::keyClick(window, Qt::Key_D, Qt::ControlModifier);
        QVERIFY(star->isVisible() && app.files.favorite());

        const auto row = [&](const QString &text) -> QQuickItem * {
            for (int i = 0; i < menu->property("count").toInt(); ++i) {
                QQuickItem *found = nullptr;
                QMetaObject::invokeMethod(menu, "itemAt", Q_RETURN_ARG(QQuickItem *, found), Q_ARG(int, i));
                if (found && found->property("text").toString() == text)
                    return found;
            }
            return nullptr;
        };
        QTest::keyClick(window, Qt::Key_O, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_VERIFY(menu->property("opened").toBool());
        QVERIFY(row("notes") && row("notes")->property("marked").toBool());
        QVERIFY(row("Favorites") && !row("Favorites")->isEnabled());
        QVERIFY(row("Remove “notes” from Favorites"));
        QVERIFY(row("other") && !row("other")->property("marked").toBool());
        for (int i = 0; i < 2; ++i)
            QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!menu->property("visible").toBool());
        QCOMPARE(app.files.rootName(), QString("other"));
        QCOMPARE(app.backend.name(), QString("a.md"));

        QTest::keyClick(window, Qt::Key_O, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_VERIFY(menu->property("opened").toBool());
        QVERIFY(row("other")->property("marked").toBool() && !row("notes")->property("marked").toBool());
        QMetaObject::invokeMethod(row("notes"), "click");
        QTRY_VERIFY(!menu->property("visible").toBool());
        QCOMPARE(app.files.rootName(), QString("notes"));

        auto *list = item(sidebar, "files");
        QTRY_VERIFY(list && list->property("count").toInt() == 2);
        QTest::qWait(50);
        const QPoint first = list->mapToScene(QPointF(60, 14)).toPoint();
        QTest::mouseClick(window, Qt::RightButton, {}, first);
        auto *rowMenu = window->findChild<QObject *>("rowMenu");
        QTRY_VERIFY(rowMenu->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!rowMenu->property("visible").toBool());
        QVERIFY(app.places.isFavorite(dir.filePath("notes/sub")));
        QCOMPARE(app.files.rootName(), QString("notes"));
        QVERIFY2(app.warnings.isEmpty(), qPrintable(app.warnings.join('\n')));
    }

    void offersToBeTheDefaultApp_data() {
        QTest::addColumn<QString>("before");
        QTest::addColumn<bool>("agrees");
        QTest::newRow("taken") << "other.desktop" << true;
        QTest::newRow("refused, then from the menu") << "other.desktop" << false;
        QTest::newRow("is it already") << "markdown-preview.desktop" << true;
    }

    void offersToBeTheDefaultApp() {
        QFETCH(QString, before);
        QFETCH(bool, agrees);
        QTemporaryDir dir;
        const QString state = dir.filePath("state"), tool = dir.filePath("tool");
        QVERIFY(write(state, before.toUtf8() + "\n") && write(dir.filePath("a.md"), "A\n"));
        QVERIFY(write(tool, "#!/bin/sh\nif [ \"$1\" = query ]; then cat '" + state.toUtf8() + "'; else echo \"$2\" > '" + state.toUtf8() + "'; fi\n"));
        QVERIFY(QFile::setPermissions(tool, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        const auto now = [&] { QFile file(state); return file.open(QIODevice::ReadOnly) ? QString::fromUtf8(file.readAll().trimmed()) : QString(); };
        const QString ours = "markdown-preview.desktop";
        App older(dir.path(), tool, "/entry");
        QVERIFY(older.window);
        {
            App app(dir.path(), tool, "/entry");
            QVERIFY(app.window && app.page);
            auto *offer = app.window->findChild<QObject *>("offer");
            QVERIFY(offer && !offer->property("opened").toBool());
            QSignalSpy looked(&app.defaultApp, &DefaultApp::looked);
            app.tabs.open(dir.filePath("a.md"));
            if (before == ours) {
                QTRY_VERIFY(!looked.isEmpty());
                QTest::qWait(100);
                QVERIFY(!offer->property("visible").toBool());
                return;
            }
            QTRY_VERIFY(offer->property("opened").toBool());
            older.tabs.open(dir.filePath("a.md"));
            QTest::qWait(200);
            QVERIFY(!older.window->findChild<QObject *>("offer")->property("visible").toBool());
            if (agrees)
                QTest::keyClick(app.window, Qt::Key_Tab, Qt::ShiftModifier);
            QTest::keyClick(app.window, Qt::Key_Return);
            QTRY_VERIFY(!offer->property("visible").toBool());
            if (agrees) {
                QTRY_COMPARE(now(), ours);
                QTRY_VERIFY(!app.defaultApp.available());
            }
            QCOMPARE(app.warnings, QStringList());
        }
        older.page->setSource(!older.page->source());
        QTest::qWait(700);
        App app(dir.path(), tool, "/entry");
        QVERIFY(app.window && app.page);
        app.tabs.open(dir.filePath("a.md"));
        QTest::qWait(300);
        QVERIFY(!app.window->findChild<QObject *>("offer")->property("visible").toBool());
        QSignalSpy looked(&app.defaultApp, &DefaultApp::looked);
        QTest::keyClick(app.window, Qt::Key_F10);
        auto *row = app.window->findChild<QQuickItem *>("defaultRow");
        QVERIFY(row);
        QTRY_VERIFY(!looked.isEmpty());
        QTest::qWait(300);
        QCOMPARE(row->isVisible(), !agrees);
        if (agrees)
            return;
        QMetaObject::invokeMethod(row, "click");
        QTRY_COMPARE(now(), ours);
        QVERIFY(app.backend.error().isEmpty());
        QVERIFY(write(state, "other.desktop\n"));
        app.defaultApp.look();
        app.defaultApp.take();
        QTRY_COMPARE(now(), ours);
        QTRY_VERIFY(!app.defaultApp.available());
        QTest::qWait(100);
        QVERIFY(write(state, "other.desktop\n"));
        app.defaultApp.look();
        QTRY_VERIFY(app.defaultApp.available());
        QVERIFY(write(tool, "#!/bin/sh\nexit 3\n"));
        app.defaultApp.look();
        QTRY_VERIFY(!app.defaultApp.available());
        app.defaultApp.take();
        QTRY_VERIFY(!app.backend.error().isEmpty());
        QCOMPARE(app.warnings, QStringList());
    }

    void opensAFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.filePath("a.md"), "# One"));
        Backend backend;
        QSignalSpy opened(&backend, &Backend::opened);
        backend.open(dir.filePath("a.md"), "part");
        QCOMPARE(opened.size(), 1);
        QCOMPARE(opened[0][0].toByteArray(), QByteArray("# One"));
        QCOMPARE(opened[0][2].toString(), QString("part"));
        QCOMPARE(backend.name(), QString("a.md"));
    }

    void saysWhatItCannotOpen() {
        QTemporaryDir dir;
        QVERIFY(write(dir.filePath("a.md"), "# One"));
        Backend backend;
        backend.open(dir.filePath("a.md"));
        backend.open(dir.filePath("none.md"));
        QVERIFY(backend.error().contains("none.md"));
        QCOMPARE(backend.name(), QString("a.md"));
        Tabs tabs;
        tabs.openUrls({QUrl("https://example.com/a.md")});
        QVERIFY(!tabs.current()->backend()->error().isEmpty());
    }

    void followsTheFile_data() {
        QTest::addColumn<bool>("replaces");
        QTest::newRow("written in place") << false;
        QTest::newRow("replaced by another file") << true;
    }

    void followsTheFile() {
        QFETCH(bool, replaces);
        QTemporaryDir dir;
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, "one"));
        Backend backend;
        backend.open(path);
        QSignalSpy changed(&backend, &Backend::changed);
        for (const QByteArray text : {"two", "three"}) {
            if (replaces) {
                QVERIFY(write(dir.filePath("new"), text));
                QVERIFY(QFile::remove(path));
                QVERIFY(QFile::rename(dir.filePath("new"), path));
            } else {
                QVERIFY(write(path, text));
            }
            QTRY_VERIFY(!changed.isEmpty());
            QCOMPARE(changed.takeLast()[0].toByteArray(), text);
            changed.clear();
        }
    }

    void showsAPictureThatChanged() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QVERIFY(write(dir.filePath("a.md"), "![](a.png)\n\n![](b.png)\n"));
        QVERIFY(write(dir.filePath("a.png"), png({100, 100}, Qt::red)));
        app.backend.open(dir.filePath("a.md"));
        QTRY_VERIFY(app.shows(Qt::red));
        QVERIFY(write(dir.filePath("a.png"), png({160, 160}, Qt::blue)));
        QVERIFY(write(dir.filePath("a.md"), "![](a.png)\n\n![](b.png)\n\nMore\n"));
        QTRY_VERIFY(app.shows(Qt::blue));
        QVERIFY(!app.shows(Qt::red));
    }

    void reportsUseOnceADay() {
        QTemporaryDir dir;
        EventServer server;
        const QString file = dir.filePath("usage.conf"), token = "phc_test";
        qunsetenv("DO_NOT_TRACK");
        QCoreApplication::setApplicationVersion(APP_VERSION);
        UsageReport first(token, file, server.address());
        QVERIFY(first.available() && first.enabled());
        first.report(on(100));
        QTRY_COMPARE(server.events.size(), 1);
        const QJsonObject event = server.events.constFirst(), properties = event.value("properties").toObject();
        QVERIFY(server.heads.constFirst().startsWith("POST /i/v0/e/ "));
        QVERIFY(!server.heads.constFirst().toLower().contains("cookie"));
        QCOMPARE(event.value("api_key").toString(), token);
        QCOMPARE(event.value("event").toString(), "app became active");
        const QString installation = event.value("distinct_id").toString();
        QVERIFY(!QUuid::fromString(installation).isNull());
        QCOMPARE(properties.value("$geoip_disable"), QJsonValue(true));
        QCOMPARE(properties.value("$process_person_profile"), QJsonValue(false));
        QCOMPARE(properties.value("platform").toString(), "linux");
        QCOMPARE(properties.value("app_version").toString(), APP_VERSION);
        for (const char *key : {"linux_distribution", "linux_distribution_version", "kernel_version", "desktop", "display_server", "qt_version",
                                "package", "architecture", "locale_region", "system_language"})
            QVERIFY2(!properties.value(key).toString().isEmpty(), key);
        QCOMPARE(properties.size(), 14);
        const QByteArray sent = QJsonDocument(event).toJson();
        QVERIFY(!sent.contains(dir.path().toUtf8()) && !sent.contains(QDir::homePath().toUtf8()));

        UsageReport second(token, file, server.address());
        second.report(on(100));
        first.report(on(100));
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 1);
        second.report(on(101));
        QTRY_COMPARE(server.events.size(), 2);
        QCOMPARE(server.events.constLast().value("distinct_id").toString(), installation);

        QSignalSpy changed(&second, &UsageReport::enabledChanged);
        second.setEnabled(false);
        QCOMPARE(changed.size(), 1);
        QVERIFY(!first.enabled());
        first.report(on(102));
        second.report(on(102));
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 2);
        first.setEnabled(true);
        QTRY_COMPARE(server.events.size(), 3);
        QCOMPARE(server.events.constLast().value("distinct_id").toString(), installation);
        first.appBecameActive();
        QVERIFY(!first.findChild<QTimer *>()->isActive());

        int asked = 0;
        const auto clock = [&asked] { return ++asked <= 2 ? 103 : 104; };
        second.report(clock);
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 3);
        second.report(clock);
        QTRY_COMPARE(server.events.size(), 4);
        first.report(clock);
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 4);
    }

    void reportsNoUseWithoutATokenOrAgainstDoNotTrack() {
        QTemporaryDir dir;
        EventServer server;
        UsageReport none({}, dir.filePath("none.conf"), server.address());
        UsageReport wrong("token", dir.filePath("wrong.conf"), server.address());
        qputenv("DO_NOT_TRACK", "1");
        UsageReport refused("phc_test", dir.filePath("refused.conf"), server.address());
        qunsetenv("DO_NOT_TRACK");
        for (UsageReport *report : {&none, &wrong, &refused}) {
            QVERIFY(!report->available() && !report->enabled());
            report->setEnabled(true);
            report->report(on(100));
            report->appBecameActive();
            QVERIFY(!report->findChild<QTimer *>()->isActive());
        }
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 0);
        QVERIFY(QDir(dir.path()).isEmpty());
        QVERIFY(UsageReport::event("token", QUuid::createUuid().toString(QUuid::WithoutBraces), "1", {}).isEmpty());
        QVERIFY(UsageReport::event("phc_test", "me", "1", {}).isEmpty());
    }

    void namesTheSystemWithoutItsDetails() {
        using Names = QPair<QString, QString>;
        QCOMPARE(UsageReport::distribution("NAME=\"Arch Linux\"\nID=arch\nBUILD_ID=rolling\n"), Names("arch", "rolling"));
        QCOMPARE(UsageReport::distribution("# a comment\nID=ubuntu\nVERSION_ID=\"26.04\"\nVERSION=\"26.04 LTS\"\n"), Names("ubuntu", "26.04"));
        QCOMPARE(UsageReport::distribution("ID='fedora'\nVERSION_ID=45\n"), Names("fedora", "45"));
        QCOMPARE(UsageReport::distribution("ID=\"My Own; Linux\"\n"), Names("myownlinux", "unknown"));
        QCOMPARE(UsageReport::distribution({}), Names("unknown", "unknown"));
        QCOMPARE(UsageReport::kernel("7.3.0-11-1-ARCH"), "7.3");
        QCOMPARE(UsageReport::kernel("6.17.0-1004-generic"), "6.17");
        QCOMPARE(UsageReport::kernel("custom"), "unknown");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale("de_DE")), "de");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale("en_US")), "en");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale("zh_CN")), "zh-Hans");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale("zh_TW")), "zh-Hant");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale("sr_RS")), "sr");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale("sr_Latn_RS")), "sr-Latn");
        QCOMPARE(UsageReport::languageWithoutRegion(QLocale::c()), "unknown");
    }

    void theMenuTurnsTheUsageReportOff() {
        QTemporaryDir dir;
        EventServer server;
        qunsetenv("DO_NOT_TRACK");
        QVERIFY(write(dir.filePath("a.md"), "A\n"));
        {
            App app(dir.path());
            QVERIFY(app.window && app.page);
            QVERIFY(QMetaObject::invokeMethod(app.window->findChild<QObject *>("menu"), "open"));
            QTRY_VERIFY(app.window->findChild<QQuickItem *>("aboutRow")->isVisible());
            QVERIFY(!app.window->findChild<QQuickItem *>("usageRow")->isVisible());
        }
        const QString token = "phc_test";
        App app(dir.path(), "none", {}, token, server.address());
        QVERIFY(app.window && app.page);
        auto *menu = app.window->findChild<QObject *>("menu");
        auto *row = app.window->findChild<QQuickItem *>("usageRow");
        QVERIFY(menu && row);
        app.usage.findChild<QTimer *>()->setInterval(0);
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 0);
        QVERIFY(QMetaObject::invokeMethod(menu, "open"));
        QTRY_VERIFY(row->isVisible());
        QVERIFY(row->property("marked").toBool());

        UsageReport other(token, dir.filePath("usage.conf"), server.address());
        other.setEnabled(false);
        QVERIFY(row->property("marked").toBool());
        QVERIFY(QMetaObject::invokeMethod(row, "triggered"));
        QVERIFY(!row->property("marked").toBool() && !app.usage.enabled());
        app.tabs.open(dir.filePath("a.md"));
        QTest::qWait(200);
        QCOMPARE(server.events.size(), 0);

        QVERIFY(QMetaObject::invokeMethod(row, "triggered"));
        QVERIFY(row->property("marked").toBool());
        QTRY_COMPARE(server.events.size(), 1);
        other.setEnabled(false);
        QVERIFY(QMetaObject::invokeMethod(menu, "close"));
        QTRY_VERIFY(!menu->property("visible").toBool());
        QVERIFY(QMetaObject::invokeMethod(menu, "open"));
        QTRY_VERIFY(row->isVisible() && !row->property("marked").toBool());
        QCOMPARE(app.warnings, QStringList());
    }

    void aWindowWithAFileReportsItsUse() {
        QTemporaryDir dir;
        EventServer server;
        qunsetenv("DO_NOT_TRACK");
        QVERIFY(write(dir.filePath("a.md"), "A\n"));
        App app(dir.path(), "none", {}, "phc_test", server.address());
        QVERIFY(app.window && app.page);
        auto *soon = app.usage.findChild<QTimer *>();
        QVERIFY(soon && !soon->isActive());
        soon->setInterval(0);
        app.tabs.open(dir.filePath("a.md"));
        QTRY_COMPARE(server.events.size(), 1);
        QCOMPARE(app.warnings, QStringList());
    }

    void readsTheNewestRelease() {
        const QByteArray sum = "sha256:" + QByteArray(64, 'a');
        const auto release = [&](const QByteArray &tag, const QByteArray &name, const QByteArray &digest) {
            return "{\"tag_name\":\"" + tag + "\",\"prerelease\":true,\"assets\":[{\"name\":\"" + name + "\",\"size\":5,\"digest\":\"" + digest
                + "\",\"browser_download_url\":\"https://example.com/" + tag + "\"}]}";
        };
        const QByteArray file = "markdown-preview-linux-x86_64.tar.gz";
        const QByteArray all = '[' + QByteArrayList{release("v9.0.0", file, sum), release("linux-v0.9.0", file, sum), release("linux-v0.10.0", file, sum),
                                                    release("linux-v0.11.0", "markdown-preview-linux-aarch64.tar.gz", sum), release("linux-v0.12.0", file, "null"),
                                                    release("linux-v0.14.0/../x", file, sum)}.join(',') + ']';
        const QJsonArray releases = QJsonDocument::fromJson(all).array();
        const auto newest = Updater::newest(releases, "x86_64");
        QVERIFY(newest);
        QCOMPARE(newest->version, QVersionNumber(0, 10, 0));
        QCOMPARE(newest->url, QUrl("https://example.com/linux-v0.10.0"));
        QCOMPARE(newest->size, 5);
        QCOMPARE(Updater::newest(releases, "aarch64")->version, QVersionNumber(0, 11, 0));
        QVERIFY(!Updater::newest(releases, "riscv64") && !Updater::newest({}, "x86_64"));
    }

    void updatesTheArchive_data() {
        QTest::addColumn<QString>("answer");
        QTest::addColumn<bool>("wholeDownload");
        QTest::addColumn<QString>("state");
        QTest::newRow("a new version") << "99.1.0" << true << "ready";
        QTest::newRow("a changed download") << "99.1.0" << false << "failed";
        QTest::newRow("a version that does not run") << "" << true << "refused";
    }

    void updatesTheArchive() {
        QFETCH(QString, answer);
        QFETCH(bool, wholeDownload);
        QFETCH(QString, state);
        QTemporaryDir dir;
        WebServer server;
        const QString folder = dir.filePath("app"), program = folder + "/bin/markdown-preview", started = dir.filePath("started");
        const auto place = [](const QString &file, const QByteArray &script) {
            return QDir().mkpath(QFileInfo(file).path()) && write(file, script) && QFile::setPermissions(file, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        };
        QVERIFY(place(program, "#!/bin/sh\nexit 1\n"));
        QVERIFY(write(folder + "/gone", "old"));
        QVERIFY(QDir().mkpath(folder + ".new") && write(folder + ".new/mine", "kept"));
        QVERIFY(place(dir.filePath("markdown-preview/bin/markdown-preview"),
                      "#!/bin/sh\nif [ \"$1\" = --version ]; then echo '" + answer.toUtf8() + "'; else printf '%s\\n' \"$@\" > '" + started.toUtf8() + ".part' && mv '" + started.toUtf8()
                          + ".part' '" + started.toUtf8() + "'; fi\n"));
        QCOMPARE(QProcess::execute("tar", {"-C", dir.path(), "-czf", dir.filePath("new.tar.gz"), "markdown-preview"}), 0);
        QFile archive(dir.filePath("new.tar.gz"));
        QVERIFY(archive.open(QIODevice::ReadOnly));
        const QByteArray bytes = archive.readAll();
        const QJsonObject asset{{"name", "markdown-preview-99.1.0-linux-" + Updater::machine() + ".tar.gz"},
                                {"size", bytes.size()},
                                {"digest", "sha256:" + QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex())},
                                {"browser_download_url", QString::fromUtf8(server.at("/new.tar.gz"))}};
        const QJsonArray releases{QJsonObject{{"tag_name", "linux-v99.1.0"}, {"assets", QJsonArray{asset}}}};
        QByteArray sent = bytes;
        if (!wholeDownload)
            sent[sent.size() / 2] = char(sent[sent.size() / 2] ^ 1);
        server.answers = {{"/releases", response(QJsonDocument(releases).toJson())}, {"/new.tar.gz", response(sent)}};
        const QString file = dir.filePath("update.conf");
        const QUrl address(QString::fromUtf8(server.at("/releases")));

        {
            Updater updater(folder, file, address);
            updater.setAutomatic(false);
            updater.check(false);
            QCOMPARE(updater.state(), "");
            QTest::qWait(100);
            QCOMPARE(server.requests.size(), 0);
            updater.setAutomatic(true);
            QTRY_VERIFY(!QFileInfo::exists(folder + "/.update/part") && server.asked.value("/new.tar.gz") == 1);
            QTest::qWait(100);
            QCOMPARE(updater.state(), state == "ready" ? "ready" : "");
            QCOMPARE(server.asked.value("/new.tar.gz"), 1);
            updater.check(false);
            QTest::qWait(100);
            QCOMPARE(server.requests.size(), 2);
            QVERIFY(QFileInfo::exists(folder + "/gone"));
            QVERIFY(!QFileInfo::exists(folder + "/.update/part"));
            updater.setAutomatic(false);
            updater.finish();
            QVERIFY(QFileInfo::exists(folder + "/gone"));
            updater.close();
            updater.look();
            QCOMPARE(updater.state(), "");
        }
        if (state != "ready") {
            Updater updater(folder, file, address);
            updater.setAutomatic(false);
            updater.check();
            QCOMPARE(updater.state(), "checking");
            QTRY_COMPARE(updater.state(), "available");
            QCOMPARE(updater.detail(), "Version 99.1.0");
            QCOMPARE(server.asked.value("/new.tar.gz"), 1);
            const QString older = folder + "/.update/98.0.0/bin/markdown-preview";
            QVERIFY(QDir().mkpath(QFileInfo(older).path()) && QFile::copy("/bin/true", older));
            updater.look();
            QCOMPARE(updater.state(), "available");
            QVERIFY(QDir(folder + "/.update/98.0.0").removeRecursively());
            const QString later = folder + "/.update/99.2.0/bin/markdown-preview";
            QVERIFY(QDir().mkpath(QFileInfo(later).path()) && QFile::copy("/bin/true", later));
            updater.download();
            QCOMPARE(updater.state(), "ready");
            QCOMPARE(updater.detail(), "Version 99.2.0");
            QCOMPARE(server.asked.value("/new.tar.gz"), 1);
            QVERIFY(QDir(folder + "/.update/99.2.0").removeRecursively());
            updater.check();
            QTRY_COMPARE(updater.state(), "available");
            updater.download();
            QTRY_COMPARE(updater.state(), state);
            QCOMPARE(server.asked.value("/new.tar.gz"), 2);
            server.silent.insert("/new.tar.gz");
            updater.check();
            QTRY_COMPARE(updater.state(), "available");
            updater.download();
            QCOMPARE(updater.state(), "downloading");
            updater.close();
            QCOMPARE(updater.state(), "");
            QTRY_VERIFY(!QFileInfo::exists(folder + "/.update/part"));
        }
        Updater updater(folder, file, address);
        updater.look();
        QCOMPARE(updater.state(), state == "ready" ? "ready" : "");
        if (state == "ready") {
            updater.check();
            QTRY_COMPARE(server.asked.value("/releases"), 2);
            QTRY_COMPARE(updater.state(), "ready");
            QCOMPARE(server.asked.value("/new.tar.gz"), 1);
        }
        updater.setAutomatic(true);
        updater.finish();
        QCOMPARE(!QFileInfo::exists(folder + "/gone"), state == "ready");
        QCOMPARE(QDir(dir.path()).entryList({"app*"}, QDir::Dirs), QStringList({"app", "app.new"}));
        QVERIFY(QFileInfo::exists(folder + ".new/mine"));
        QVERIFY(!QFileInfo::exists(started));
        if (state == "ready") {
            updater.restartWith({"/a b.md"});
            updater.finish();
            QTRY_VERIFY(QFileInfo::exists(started));
            QFile words(started);
            QVERIFY(words.open(QIODevice::ReadOnly));
            QCOMPARE(words.readAll(), "--new-window\n/a b.md\n");
        }
    }

    void anotherWindowKeepsTheUpdateWaiting() {
        QTemporaryDir dir;
        const QString folder = dir.filePath("app"), program = folder + "/bin/markdown-preview", next = folder + "/.update/99.1.0/bin/markdown-preview";
        QVERIFY(QDir().mkpath(QFileInfo(program).path()) && QDir().mkpath(QFileInfo(next).path()));
        QFile shell(QStandardPaths::findExecutable("bash"));
        QVERIFY(shell.copy(program) && shell.copy(next));
        QProcess other;
        other.setProgram(program);
        other.setArguments({"-c", "read line"});
        other.start();
        QVERIFY(other.waitForStarted());
        Updater updater(folder, dir.filePath("update.conf"));
        updater.look();
        QCOMPARE(updater.state(), "ready");
        updater.finish();
        QVERIFY(QFileInfo::exists(next));
        other.kill();
        QVERIFY(other.waitForFinished());
        updater.finish();
        QVERIFY(QFileInfo::exists(program) && !QFileInfo::exists(next));
    }

    void theWindowShowsWhatIsNew() {
        QTemporaryDir dir;
        const QByteArray cache = qgetenv("XDG_CACHE_HOME");
        qputenv("XDG_CACHE_HOME", dir.filePath("cache/").toUtf8());
        const auto clean = qScopeGuard([cache] { qputenv("XDG_CACHE_HOME", cache); });
        const QString version = APP_VERSION, file = dir.filePath("update.conf"), folder = dir.filePath("app");
        const auto release = [](const QString &tag, const QString &name, const QString &day, const QString &body) {
            return QJsonObject{{"tag_name", tag}, {"name", name}, {"published_at", day + "T10:00:00Z"}, {"body", body}};
        };
        const auto link = [](int number) { return QStringLiteral("[#%1](https://github.com/o/r/pull/%1)").arg(number); };
        const QJsonArray releases{
            release("v99.0.0", "For the Mac", "2026-12-30", "- **Mac.** No."),
            release("linux-v99.0.0", "Too new", "2026-12-31", "- **Newer.** No."),
            release("linux-v0.0.1", "Linux 0.0.1", "2026-10-02", "- **Old.** No."),
            release("linux-v0.0.2", "Linux 0.0.2", "2026-11-03", "- **Small fix.** It works."),
            release("linux-v" + version, "Linux " + version + QStringLiteral(" – One download"), "2026-12-30",
                    "\nBrings **one** download.\r\n\n###  Highlights\n\n- **One Download.** For\n  every system (" + link(1) + ").\n\n### Fixed\n\n- **Many links.** Text ("
                        + QStringList({link(1), link(2), link(3), link(4), link(5), link(6)}).join(", ") + ").\n- No title.\n\n### Contributors\n\n- [@one](https://github.com/one) — a thing (" + link(1) + ").\n- [@two](https://github.com/two).\n")};
        WebServer server;
        const QJsonArray firstPage{releases[0], releases[1], releases[4]}, secondPage{releases[3], releases[2]};
        server.answers = {{"/releases?per_page=3", response(QJsonDocument(firstPage).toJson())}, {"/releases?per_page=3&page=2", response(QJsonDocument(secondPage).toJson())}};
        QVERIFY(QDir().mkpath(folder + "/bin") && write(folder + "/bin/markdown-preview", "") && write(dir.filePath("a.md"), "A\n"));
        const QUrl address(QString::fromUtf8(server.at("/releases?per_page=3")));
        {
            Updater first(folder, file, address);
            QSettings(file, QSettings::IniFormat).setValue("version", "99.0.0");
            first.start();
            QTest::qWait(900);
            QCOMPARE(first.state(), "");
        }
        QCOMPARE(QSettings(file, QSettings::IniFormat).value("version").toString(), version);
        {
            QSettings(file, QSettings::IniFormat).setValue("version", "0.0.1");
            server.silent.insert("/new.tar.gz");
            QJsonObject newer = releases[1].toObject();
            newer["assets"] = QJsonArray{QJsonObject{{"name", "a-linux-" + Updater::machine() + ".tar.gz"}, {"size", 9}, {"digest", "sha256:" + QString(64, '0')},
                                                     {"browser_download_url", QString::fromUtf8(server.at("/new.tar.gz"))}}};
            const QByteArray before = std::exchange(server.answers["/releases?per_page=3"], response(QJsonDocument(QJsonArray{newer}).toJson()));
            Updater updater(folder, file, address);
            updater.start();
            QTRY_COMPARE(updater.state(), "updated");
            updater.check(false);
            QTRY_COMPARE(server.asked.value("/new.tar.gz"), 1);
            updater.close();
            QCOMPARE(updater.state(), "");
            QTest::qWait(50);
            QVERIFY(QFileInfo::exists(folder + "/.update/part"));
            server.answers["/releases?per_page=3"] = before;
            Updater failing(folder, dir.filePath("other.conf"), QUrl(QString::fromUtf8(server.at("/none"))));
            QSettings(dir.filePath("other.conf"), QSettings::IniFormat).setValue("version", "0.0.1");
            failing.start();
            QTRY_COMPARE(failing.state(), "updated");
            QSignalSpy steps(&failing, &Updater::stateChanged);
            failing.check(false);
            QTRY_COMPARE(steps.size(), 2);
            QCOMPARE(server.asked.value("/none"), 1);
            QCOMPARE(failing.state(), "updated");
            QCOMPARE(failing.detail(), "");
            server.requests.clear();
        }
        QVERIFY(QDir(folder + "/.update").removeRecursively());
        QSettings(file, QSettings::IniFormat).setValue("version", "0.0.1");

        App app(dir.path(), "none", {}, {}, {}, folder, address);
        QVERIFY(app.window && app.page);
        app.tabs.open(dir.filePath("a.md"));
        app.updater.start();
        QTRY_COMPARE(app.updater.state(), "updated");
        QCOMPARE(QSettings(file, QSettings::IniFormat).value("version").toString(), version);
        QCOMPARE(server.requests.size(), 0);
        auto *button = item(app.window->contentItem(), "updateAction");
        QVERIFY(button && button->property("text").toString() == QStringLiteral("What’s New"));
        QSignalSpy read(&app.updater, &Updater::notesRead);
        QVERIFY(QMetaObject::invokeMethod(button, "clicked"));
        QCOMPARE(app.updater.state(), "");
        app.tabs.current()->page()->setEditing(true);
        app.tabs.current()->backend()->typed();
        app.tabs.close(0);
        QVERIFY(app.tabs.asks());
        QTRY_COMPARE(read.size(), 1);
        QCOMPARE(server.asked.value("/releases?per_page=3&page=2"), 1);
        QTest::qWait(50);
        QCOMPARE(app.tabs.count(), 1);
        QVERIFY(QMetaObject::invokeMethod(app.window->findChild<QObject *>("leaving"), "close"));
        QTRY_COMPARE(app.tabs.count(), 2);
        Backend *notes = app.tabs.current()->backend();
        QCOMPARE(notes->name(), QStringLiteral("What’s New in Markdown Preview ") + version);
        QVERIFY(!notes->editable() && ReleaseNotes::holds(notes->path()));
        QVERIFY(QMetaObject::invokeMethod(app.window, "edit"));
        QVERIFY(!app.tabs.current()->page()->editing());
        QCOMPARE(notes->error(), "Release notes cannot be edited");
        QCOMPARE(app.files.current(), "");
        QCOMPARE(app.files.root(), dir.path());

        QFile page(notes->path());
        QVERIFY(page.open(QIODevice::ReadOnly));
        const QString text = QString::fromUtf8(page.readAll());
        QCOMPARE(text, QStringLiteral(R"(<div class="mdp-release-notes"></div>

# 2026
## December
December 30, 2026
### One download
`v%1`

Brings **one** download.

- **One Download**

  For every system.

  <span class="mdp-rn-links">%2</span>

  <span class="mdp-rn-highlight"></span>

- **Many links**

  Text.

  <span class="mdp-rn-links">%3 [+2](https://github.com/pluk-inc/markdown-preview/releases/tag/linux-v%1)</span>

- No title.

Thanks to [@one](https://github.com/one) and [@two](https://github.com/two).

## November
November 3, 2026
### Markdown Preview 0.0.2
`v0.0.2`

- **Small fix**

  It works.

[Previous releases](https://github.com/pluk-inc/markdown-preview/releases)
)").arg(version, link(1), QStringList({link(1), link(2), link(3), link(4)}).join(' ')));
        QCOMPARE(app.warnings, QStringList());
    }

    void theWindowOffersTheUpdate() {
        QTemporaryDir dir;
        const QString started = dir.filePath("started"), folder = dir.filePath("app"), next = folder + "/.update/99.1.0/bin/markdown-preview";
        QVERIFY(write(dir.filePath("a.md"), "A\n") && write(dir.filePath("b.md"), "B\n"));
        QVERIFY(QDir().mkpath(QFileInfo(next).path()) && write(next, "#!/bin/sh\nprintf '%s\\n' \"$@\" > '" + started.toUtf8() + ".part' && mv '" + started.toUtf8() + ".part' '" + started.toUtf8() + "'\n"));
        QVERIFY(QFile::setPermissions(next, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner));
        {
            App app(dir.path());
            QVERIFY(app.window && app.page);
            app.tabs.open(dir.filePath("a.md"));
            QVERIFY(!item(app.window->contentItem(), "updateCapsule"));
            QVERIFY(QMetaObject::invokeMethod(app.window->findChild<QObject *>("menu"), "open"));
            QTRY_VERIFY(app.window->findChild<QQuickItem *>("aboutRow")->isVisible());
            QVERIFY(!app.window->findChild<QQuickItem *>("updateRow")->isVisible());
        }
        WebServer server;
        server.answers = {{"/releases", response("[]")}};
        App app(dir.path(), "none", {}, {}, {}, folder, QUrl(QString::fromUtf8(server.at("/releases"))));
        QVERIFY(app.window && app.page);
        app.tabs.openUrls({QUrl::fromLocalFile(dir.filePath("a.md")), QUrl::fromLocalFile(dir.filePath("b.md"))});
        app.tabs.activate(1);
        QCOMPARE(app.tabs.pathsToReopen(dir.filePath("b.md")), QStringList({dir.filePath("b.md"), dir.filePath("a.md")}));
        QVERIFY(!item(app.window->contentItem(), "updateCapsule"));
        app.updater.look();
        auto *capsule = item(app.window->contentItem(), "updateCapsule");
        QVERIFY(capsule);
        auto *button = item(capsule, "updateAction");
        QTRY_VERIFY(button->isVisible());
        QCOMPARE(button->property("text").toString(), "Relaunch Now");
        for (int i = 0; i < 12 && !button->hasActiveFocus(); ++i)
            QTest::keyClick(app.window, Qt::Key_Tab);
        QVERIFY(button->hasActiveFocus());
        QTest::keyClick(app.window, Qt::Key_Tab);
        QVERIFY(item(capsule, "updateClose")->hasActiveFocus());
        QTest::keyClick(app.window, Qt::Key_Return);
        QTRY_VERIFY(!capsule->isVisible());
        QVERIFY(app.tabs.current()->page()->hasActiveFocus());
        app.updater.look();
        QVERIFY(!capsule->isVisible());
        const QString later = folder + "/.update/99.2.0/bin/markdown-preview";
        QVERIFY(QDir().mkpath(QFileInfo(later).path()) && QFile::copy(next, later));
        app.updater.look();
        QTRY_VERIFY(button->isVisible());
        auto *shut = item(capsule, "updateClose");
        for (int i = 0; i < 12 && !shut->hasActiveFocus(); ++i)
            QTest::keyClick(app.window, Qt::Key_Tab);
        QTest::keyClick(app.window, Qt::Key_Space);
        QTRY_VERIFY(!capsule->isVisible());
        QVERIFY(QDir(folder + "/.update/99.2.0").removeRecursively());
        app.updater.check();
        QTRY_VERIFY(button->isVisible());
        QVERIFY(QMetaObject::invokeMethod(app.window->findChild<QObject *>("aboutRow"), "triggered"));
        auto *about = app.window->findChild<QObject *>("about");
        QTRY_VERIFY(about && about->property("opened").toBool());
        auto *now = about->property("contentItem").value<QQuickItem *>()->findChild<QQuickItem *>("updateNow");
        QVERIFY(now && now->isVisible());
        QVERIFY(QMetaObject::invokeMethod(about, "close"));
        QTRY_VERIFY(!about->property("visible").toBool());
        app.tabs.current()->page()->setEditing(true);
        app.tabs.current()->backend()->typed();
        QVERIFY(QMetaObject::invokeMethod(button, "clicked"));
        auto *leaving = app.window->findChild<QObject *>("leaving");
        QTRY_VERIFY(leaving->property("opened").toBool());
        QVERIFY(app.window->isVisible());
        QVERIFY(QMetaObject::invokeMethod(leaving, "close"));
        QTRY_VERIFY(!app.tabs.asks());
        app.updater.setAutomatic(false);
        app.updater.finish();
        QVERIFY(QFileInfo::exists(next));

        app.tabs.activate(0);
        QVERIFY(QMetaObject::invokeMethod(button, "clicked"));
        QTRY_VERIFY(leaving->property("opened").toBool());
        QCOMPARE(app.tabs.currentIndex(), 1);
        QVERIFY(QMetaObject::invokeMethod(app.window, "close"));
        QVERIFY(app.window->isVisible());
        QVERIFY(QMetaObject::invokeMethod(leaving, "otherChosen"));
        QTRY_VERIFY(!app.window->isVisible());
        app.updater.finish();
        QTRY_VERIFY(QFileInfo::exists(started));
        QFile words(started);
        QVERIFY(words.open(QIODevice::ReadOnly));
        QCOMPARE(words.readAll(), "--new-window\n" + dir.filePath("a.md").toUtf8() + '\n' + dir.filePath("b.md").toUtf8() + '\n');
        QCOMPARE(app.warnings, QStringList());
    }

    void showsPicturesFromTheWeb() {
        QTemporaryDir dir;
        WebServer server;
        server.answers = {{"/red.png", response(png({60, 60}, Qt::red), "HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nSet-Cookie: who=you")},
                          {"/there", response({}, "HTTP/1.1 302 Found\r\nLocation: /blue.png")},
                          {"/blue.png", response(png({60, 60}, Qt::blue))},
                          {"/file", response({}, "HTTP/1.1 302 Found\r\nLocation: " + QUrl::fromLocalFile(dir.filePath("secret.png")).toEncoded())},
                          {"/badge", response("<svg xmlns='http://www.w3.org/2000/svg' width='60' height='60'><image width='60' height='60' href='data:image/svg+xml;base64,"
                                              + QByteArray("<svg xmlns='http://www.w3.org/2000/svg' width='60' height='60'><rect width='60' height='60' fill='#123456'/></svg>").toBase64()
                                              + "'/></svg>")},
                          {"/nested", response("<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink' width='60' height='60'>"
                                               "<image width='60' height='60' xlink:href='data:image/png;base64,"
                                               + ("<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink' width='60' height='60'>"
                                                  "<image width='60' height='60' xlink:href='" + dir.filePath("secret.png").toUtf8() + "'/></svg>").toBase64()
                                               + "'/></svg>")},
                          {"/drawing", response("<svg xmlns='http://www.w3.org/2000/svg' xmlns:xlink='http://www.w3.org/1999/xlink' width='60' height='60'>"
                                                "<image width='60' height='60' xlink:href='" + dir.filePath("secret.png").toUtf8() + "'/></svg>")}};
        QVERIFY(write(dir.filePath("secret.png"), png({60, 60}, Qt::green)));
        QVERIFY(write(dir.filePath("a.png"), png({60, 60}, Qt::cyan)));
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QByteArray text;
        for (const char *path : {"/red.png", "/there", "/file", "/drawing", "/nested", "/badge", "/none.png"})
            text += "![](" + server.at(path) + ")\n";
        text += "\n![](data:image/png;base64," + png({60, 60}, Qt::magenta).toBase64() + ")\n\n![](a.png)\n\n";
        QVERIFY(write(dir.filePath("a.md"), text));
        app.backend.open(dir.filePath("a.md"));
        QTRY_VERIFY(app.shows(Qt::red) && app.shows(Qt::blue) && app.shows(Qt::magenta) && app.shows(Qt::cyan));
        QTRY_COMPARE(server.requests.size(), 8);
        QTRY_VERIFY(app.shows(QColor("#123456")));
        QVERIFY(!app.shows(Qt::green));
        for (const QByteArray &request : std::as_const(server.requests)) {
            const QByteArray lower = request.toLower();
            QVERIFY(lower.contains("user-agent: markdownpreview\r\n"));
            QVERIFY(!lower.contains("cookie:") && !lower.contains("referer:"));
        }

        QVERIFY(write(dir.filePath("a.png"), png({80, 80}, Qt::yellow)));
        QVERIFY(write(dir.filePath("a.md"), text + "More\n"));
        QTRY_VERIFY(app.shows(Qt::yellow) && app.shows(Qt::red) && app.shows(Qt::blue));
        QCOMPARE(server.asked["/red.png"], 1);
        QCOMPARE(server.asked["/blue.png"], 1);

        server.answers["/kept.png"] = response(png({60, 60}, Qt::red), "HTTP/1.1 200 OK\r\nCache-Control: max-age=600");
        for (int i = 0; i < 2; ++i) {
            app.page->open("![](" + server.at("/kept.png") + ")", dir.path());
            QTRY_VERIFY(app.shows(Qt::red));
            app.page->open("Nothing", dir.path());
            QTRY_VERIFY(!app.shows(Qt::red));
        }
        QCOMPARE(server.asked["/kept.png"], 1);
    }

    void aPictureThatArrivesKeepsTheTextInPlace() {
        QTemporaryDir dir;
        WebServer server;
        server.silent = {"/late.png"};
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QByteArray text = "![](" + server.at("/late.png") + ")\n\n";
        for (int i = 0; i < 200; ++i)
            text += "Line " + QByteArray::number(i) + " of the text.\n\n";
        app.page->open(text, dir.path());
        app.page->setVisible(true);
        QTRY_COMPARE(server.asked["/late.png"], 1);
        app.page->jumpTo(1500);
        const auto part = [&] { return app.window->grabWindow().copy(100, 100, app.window->width() - 200, app.window->height() - 200); };
        QTRY_VERIFY(part() == part() && app.page->contentY() == 1500);
        QTest::qWait(100);
        const QImage before = part();
        const qreal length = app.page->contentHeight();
        for (auto *socket : server.findChildren<QTcpSocket *>()) {
            socket->write(response(png({300, 400}, Qt::red)));
            socket->disconnectFromHost();
        }
        QTRY_VERIFY(app.page->contentHeight() > length + 300);
        QTest::qWait(100);
        QCOMPARE(part(), before);
    }

    void loadsOfAnotherDocumentStop() {
        QTemporaryDir dir;
        WebServer server;
        server.answers = {{"/red.png", response(png({60, 60}, Qt::red))}};
        QByteArray text;
        for (int i = 0; i < 20; ++i) {
            const QByteArray path = "/slow" + QByteArray::number(i);
            server.silent << path;
            text += "![](" + server.at(path) + ")\n";
        }
        App app(dir.path());
        QVERIFY(app.window && app.page);
        app.page->open(text, dir.path());
        app.page->setVisible(true);
        QTRY_COMPARE(server.open, WebPictures::most);
        app.page->open("![](" + server.at("/red.png") + ")", dir.path());
        QTRY_VERIFY(app.shows(Qt::red));
        QTRY_COMPARE(server.open, 0);
        QCOMPARE(server.requests.size(), WebPictures::most + 1);
    }

    void limitsWhatItLoads() {
        QCOMPARE(WebPictures::url("http://a.example:80/b.png"), QUrl("https://a.example/b.png"));
        QCOMPARE(WebPictures::url(" HTTPS://a.example/b.png"), QUrl("https://a.example/b.png"));
        for (const char *address : {"file:///etc/passwd", "ftp://a.example/b.png", "b.png", "http:b.png", "httpx://a.example/b.png"})
            QVERIFY(!WebPictures::url(address).isValid());

        WebServer server;
        QByteArray large = png({60, 60}, Qt::red);
        large += QByteArray(4 << 20, 'x');
        server.answers = {{"/large.png", response(large)},
                          {"/round", response({}, "HTTP/1.1 302 Found\r\nLocation: /round")},
                          {"/huge.png", "HTTP/1.1 200 OK\r\nContent-Length: " + QByteArray::number(WebPictures::largest + 1) + "\r\n\r\nxx"}};
        WebPictures pictures;
        QHash<QByteArray, qsizetype> found;
        const auto get = [&](const QByteArray &path, bool whole) {
            found.clear();
            pictures.get(server.at(path), whole, [&, path](const QByteArray &bytes) { found[path] = bytes.size(); });
        };
        get("/large.png", false);
        QTRY_COMPARE(found.value("/large.png", -1), 64 << 10);
        get("/large.png", true);
        QTRY_COMPARE(found.value("/large.png", -1), large.size());
        get("/large.png", true);
        QCOMPARE(found.value("/large.png", -1), large.size());
        QCOMPARE(server.asked["/large.png"], 2);
        get("/huge.png", true);
        QTRY_COMPARE(found.value("/huge.png", -1), 0);
        get("/round", true);
        QTRY_COMPARE(found.value("/round", -1), 0);
        QVERIFY(server.asked["/round"] <= 6);
        server.answers["/gone.png"] = response(large, "HTTP/1.1 206 Partial Content");
        get("/gone.png", false);
        QTRY_COMPARE(found.value("/gone.png", -1), 0);
    }

    void playsPictures_data() {
        QTest::addColumn<QByteArray>("bytes");
        QTest::addColumn<bool>("ends");
        QTest::newRow("gif") << QByteArray("R0lGODlhPAA8APAAAP8AAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQAFAAAACwAAAAAPAA8AAACQISPqcvtD6OctNqLs968+w+G4kiW5omm6sq27gvH8kzX9o3n+s73/g8MCofEovGITCqXzKbzCY1Kp9Sq9YoVFQAAIfkEABQAAAAsAAAAADwAPACAAAD/AAAAAkCEj6nL7Q+jnLTai7PevPsPhuJIluaJpurKtu4Lx/JM1/aN5/rO9/4PDAqHxKLxiEwql8ym8wmNSqfUqvWKFRUAADs=") << false;
        QTest::newRow("gif that plays once") << QByteArray("R0lGODlhPAA8APAAAP8AAAAAACH5BAAUAAAALAAAAAA8ADwAAAJAhI+py+0Po5y02ouz3rz7D4biSJbmiabqyrbuC8fyTNf2jef6zvf+DwwKh8Si8YhMKpfMpvMJjUqn1Kr1ihUVAAAh+QQAFAAAACwAAAAAPAA8AIAAAP8AAAACQISPqcvtD6OctNqLs968+w+G4kiW5omm6sq27gvH8kzX9o3n+s73/g8MCofEovGITCqXzKbzCY1Kp9Sq9YoVFQAAOw==") << true;
        const QByteArray square = "<svg xmlns='http://www.w3.org/2000/svg' width='60' height='60'><rect width='60' height='60' fill='red'>"
                                  "<animate attributeName='fill' calcMode='discrete' values='red;blue' dur='400ms' ";
        QTest::newRow("svg") << (square + "repeatCount='indefinite'/></rect></svg>").toBase64() << false;
        QTest::newRow("svg that plays once") << (square + "fill='freeze'/></rect></svg>").toBase64() << true;
        QTest::newRow("webp") << QByteArray("UklGRpAAAABXRUJQVlA4WAoAAAACAAAAOwAAOwAAQU5JTQYAAAD/////AABBTk1GLgAAAAAAAAAAADsAADsAAMgAAAJWUDhMFQAAAC87wA4ABxD9j/4HgITw/70W0f/UCwBBTk1GLgAAAAAAAAAAADsAADsAAMgAAABWUDhMFQAAAC87wA4ABxDR//4HgITw/70W0f/UCwA=") << false;
    }

    void movesAnSvg() {
        const auto motion = [](const QByteArray &inside, const QByteArray &more = {}) {
            return SvgMotion::read("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 100 10'><rect id='a' width='10' height='10' fill='#ff0000'"
                                   + more + ">" + inside + "</rect></svg>");
        };
        const auto left = [](SvgMotion &motion, qint64 at) {
            const QImage image = SvgMotion::draw(motion.drawing(at / 1000.), {100, 10});
            for (int x = 0; x < image.width(); ++x)
                if (qAlpha(image.pixel(x, 5)) > 128)
                    return x;
            return -1;
        };
        const auto fill = [](SvgMotion &motion, qint64 at) { return SvgMotion::draw(motion.drawing(at / 1000.), {100, 10}).pixelColor(5, 5); };

        QVERIFY(!motion(""));
        auto found = motion("<animate attributeName='x' values='0;40;80' dur='2s' repeatCount='indefinite'/>");
        QVERIFY(found && !found->last());
        QCOMPARE(found->seconds(30), .5);
        QCOMPARE(found->seconds(30 + 120 * 1000), .5);
        QCOMPARE(left(*found, 0), 0);
        QCOMPARE(left(*found, 500), 20);
        QCOMPARE(left(*found, 1500), 60);
        QCOMPARE(left(*found, 2500), 20);

        found = motion("<animate attributeName='x' from='0' to='50' begin='1s' dur='1000ms' fill='freeze'/>", " x='7'");
        QCOMPARE(found->last(), 120);
        QCOMPARE(found->seconds(500), 2.);
        QCOMPARE(left(*found, 500), 7);
        QCOMPARE(left(*found, 1500), 25);
        QCOMPARE(left(*found, 9000), 50);
        found = motion("<animate attributeName='x' from='0' to='50' dur='1s'/>", " x='7'");
        QCOMPARE(left(*found, 1000), 7);

        found = motion("<animate attributeName='x' calcMode='spline' values='0;0;80' keyTimes='0;0.5;1' keySplines='0 0 1 1;0.9 0 1 0.1' dur='1s'/>");
        QCOMPARE(left(*found, 400), 0);
        QVERIFY(left(*found, 750) < 10);
        found = motion("<animateTransform attributeName='transform' type='translate' values='0 0;40 0' dur='1s'/>"
                       "<animateTransform attributeName='transform' type='translate' values='0;20' dur='1s' additive='sum'/>");
        QCOMPARE(left(*found, 500), 30);
        found = motion("<animate attributeName='display' values='none;inline' dur='1s'/>", " style='display:inline'");
        QCOMPARE(left(*found, 400), -1);
        QCOMPARE(left(*found, 600), 0);
        found = motion("<animate attributeName='fill' values='#ff0000;#0000ff' dur='1s'/>");
        QCOMPARE(fill(*found, 500), QColor(128, 0, 128));
        found = motion("<set attributeName='fill' to='blue' begin='1s'/>");
        QCOMPARE(fill(*found, 500), QColor(Qt::red));
        QCOMPARE(fill(*found, 1500), QColor(Qt::blue));

        found = motion("<animate attributeName='x' values='30;40' begin='a.click' dur='1s'/><set attributeName='href' to='/a.png'/>");
        QVERIFY(found);
        QCOMPARE(found->last(), 0);
        QCOMPARE(left(*found, 500), 0);
        found = motion("<animate attributeName='x' values='0&quot; href=&quot;/a.png;1&quot; href=&quot;/a.png' dur='1s'/>");
        QVERIFY(!found->drawing(.5).contains(" href=\"") && found->drawing(.5).contains("&quot;"));
        found = motion("<animate attributeName='fill' values='transparent;#0000ff' dur='1s'/>");
        QVERIFY(found->drawing(.4).contains("transparent") && found->drawing(.6).contains("#0000ff"));

        found = motion("<animate attributeName='x' values='1;2' dur='0.001s' repeatCount='indefinite'/><animate attributeName='y' to='5' dur='1s'/>");
        QVERIFY(found->seconds(30) >= .4);
        found = motion("<animate attributeName='x1' to='50' dur='1s'/>");
        QVERIFY(found->drawing(.5).contains(" x1=\"25.000\""));
        found = motion("<animate attributeName='fill' to='blue' calcMode='discrete' dur='1s'/>");
        QVERIFY(found->drawing(.4).contains("fill:#ff0000") && found->drawing(.6).contains("fill:blue"));
        found = motion("<animate attributeName='opacity' to='0' dur='1s'/>");
        QVERIFY(found->drawing(.25).contains("opacity:0.750"));
        found = motion("<animate attributeName='opacity' to='1' dur='1s'/>", " style='fill:red; opacity: .5'");
        QVERIFY(found->drawing(.5).contains("opacity:0.750"));
        found = motion("<animateTransform attributeName='transform' type='scale' to='3' dur='1s'/>");
        QVERIFY(found->drawing(.5).contains("scale(2.000)"));
        found = motion("<animate attributeName='x' values='1e300;1e300' dur='1s'/>");
        QVERIFY(found->drawing(.5).size() < 1000);
        QVERIFY(!motion(QByteArray("<animate attributeName='x' to='5' dur='1s'/>").repeated(1001)));

        for (const char *odd : {"dur='0s'", "dur='1s' values=''", "dur='1s' values='1;2' keyTimes='0'", "dur='1s' values='1;2' keyTimes='0;nan'",
                                "dur='1s' values='1;2' calcMode='spline' keySplines='1'", "values='1;2'", "dur='1s' values='M0 0;M1' repeatCount='nan'",
                                "dur='1s' repeatDur='-0.5s' fill='freeze' values='0;1'"})
            if (auto one = motion(QByteArray("<animate attributeName='x' ") + odd + "/>"))
                SvgMotion::draw(one->drawing(.7), {100, 10});
    }

    void playsPictures() {
        QFETCH(QByteArray, bytes);
        QFETCH(bool, ends);
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QByteArray text = "![](data:image/x;base64," + bytes + ")\n\n";
        for (int i = 0; i < 200; ++i)
            text += "A line of text.\n\n";
        app.page->open(text, dir.path());
        app.page->setVisible(true);
        const auto *next = app.page->findChild<QTimer *>("nextPicture");
        QVERIFY(next);
        QTRY_VERIFY(app.shows(Qt::red));
        QTRY_VERIFY(app.shows(Qt::blue));
        if (ends) {
            QTest::qWait(500);
            QVERIFY(app.shows(Qt::blue) && !next->isActive());
            return;
        }
        QTRY_VERIFY(app.shows(Qt::red));

        app.page->jumpTo(2000);
        QTRY_VERIFY(!next->isActive());
        QTest::qWait(300);
        QVERIFY(!next->isActive());
        app.page->jumpTo(0);
        QTRY_VERIFY(app.shows(Qt::blue));
        QTRY_VERIFY(app.shows(Qt::red));

        app.window->hide();
        QTRY_VERIFY(!next->isActive());
        QTest::qWait(300);
        QVERIFY(!next->isActive());
        app.window->show();
        QTRY_VERIFY(app.shows(Qt::blue));
        QTRY_VERIFY(app.shows(Qt::red));

        app.page->open("Nothing", dir.path());
        QTRY_VERIFY(!app.shows(Qt::red) && !app.shows(Qt::blue));
        QVERIFY(!next->isActive());
    }

    void showsTheFilesOfTheRootFolder() {
        QTemporaryDir dir;
        FolderPlaces places(dir.filePath("folders.conf"));
        FolderTree tree(places);
        tree.setProperty("active", true);
        tree.setProperty("current", "/a.md");
        QCOMPARE(tree.property("root").toString(), QString("/"));
    }

    void followsALinkToAnotherFolder() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("there") && QDir(dir.path()).mkpath("here"));
        const QString path = dir.filePath("there/a.md"), link = dir.filePath("here/a.md");
        QVERIFY(write(path, "one"));
        QVERIFY(QFile::link(path, link));
        Backend backend;
        QSignalSpy changed(&backend, &Backend::changed);
        backend.open(link);
        QVERIFY(QFile::remove(path));
        QTest::qWait(200);
        QVERIFY(write(path, "two"));
        QTRY_COMPARE(changed.size(), 1);
        QCOMPARE(changed[0][0].toByteArray(), QByteArray("two"));
    }

    void aFileThatBecomesTextCanBeEdited() {
        QTemporaryDir dir;
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, "caf\xe9"));
        Backend backend;
        backend.open(path);
        QVERIFY(!backend.editable());
        QVERIFY(write(path, QString::fromUtf8("caf\xe9").toUtf8()));
        QTRY_VERIFY(backend.editable());
    }

    void makesHeadingSlugsAsGitHubDoes() {
        QCOMPARE(MarkdownPage::headingSlugs({"Hello, World!", "Hello World", "Größe_2 - a", "Hello World"}),
                 QStringList({"hello-world", "hello-world-1", "größe_2---a", "hello-world-2"}));
    }

    void readsTheFamilyOfAFontName_data() {
        QTest::addColumn<QString>("family");
        QTest::newRow("Adwaita Sans 12") << "Adwaita Sans";
        QTest::newRow("Noto Serif Semi-Bold Italic 10.5") << "Noto Serif";
        QTest::newRow("Source Sans 3 11") << "Source Sans 3";
        QTest::newRow("Cantarell, Sans 11") << "Cantarell";
        QTest::newRow("Source Sans 3, Sans 11") << "Source Sans 3";
        QTest::newRow("Cantarell 11px") << "Cantarell";
        QTest::newRow("Cantarell Ultra-Expanded 11") << "Cantarell";
        QTest::newRow("Family #1, Sans 11") << "Family #1";
        QTest::newRow("Cantarell Bold 11px @wght=400,wdth=90 #tnum=1") << "Cantarell";
        QTest::newRow("Bold 11") << "Bold";
        QTest::newRow("") << "";
    }

    void readsTheFamilyOfAFontName() {
        QFETCH(QString, family);
        QCOMPARE(Fonts::family(QTest::currentDataTag()), family);
    }

    void codeFollowsTheMonospaceFont() {
        QStringList families;
        for (const QString &name : QFontDatabase::families())
            if (!name.contains('[') && !QFontDatabase::isPrivateFamily(name) && families.size() < 2 && QFontDatabase::isFixedPitch(name))
                families.append(name);
        QCOMPARE(families.size(), 2);
        QTemporaryDir dir;
        const QString path = dir.filePath("fonts.conf");
        const auto config = [](const QString &family) {
            return QString("<?xml version=\"1.0\"?><!DOCTYPE fontconfig SYSTEM \"fonts.dtd\"><fontconfig>"
                           "<include>/etc/fonts/fonts.conf</include><match target=\"pattern\">"
                           "<test name=\"family\" qual=\"any\"><string>monospace</string></test>"
                           "<edit name=\"family\" mode=\"prepend_first\" binding=\"strong\"><string>%1</string></edit>"
                           "</match></fontconfig>").arg(family).toUtf8();
        };
        QVERIFY(write(path, config(families[0])));
        Fonts fonts(path);
        QCOMPARE(fonts.code(), families[0]);
        QSignalSpy changed(&fonts, &Fonts::changed);
        QVERIFY(write(path, config(families[1])));
        QTRY_COMPARE(fonts.code(), families[1]);
        QCOMPARE(changed.size(), 1);

        QVERIFY(QDir(dir.path()).mkpath("link"));
        QVERIFY(QFile::link(path, dir.filePath("link/fonts.conf")));
        Fonts linked(dir.filePath("link/fonts.conf"));
        QCOMPARE(linked.code(), families[1]);
        QVERIFY(QFile::remove(path));
        QTest::qWait(300);
        QVERIFY(write(path, config(families[0])));
        QTRY_COMPARE(linked.code(), families[0]);
    }

    void onlySoftTextOnALightPageGetsDarker() {
        QCOMPARE(Theme::readable(QColor("#4c4f69"), QColor("#eff1f5")), QColor("#3b3d51"));
        QCOMPARE(Theme::readable(QColor("#212121"), QColor("#fafafa")), QColor("#212121"));
        QCOMPARE(Theme::readable(QColor("#d4be98"), QColor("#282828")), QColor("#d4be98"));
    }

    void themeFallsBack() {
        QTemporaryDir dir;
        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#FFD60A"));
        QCOMPARE(theme.accentForeground(), QColor("black"));
        QVERIFY(!theme.light());
        QCOMPARE(theme.radius(), 0);
    }

    void themeReadsThePalette() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("theme"));
        QVERIFY(write(dir.path() + "/theme/colors.toml", "mode = \"light\"\n"
                                                         "theme_type = \"dark\"\n"
                                                         "accent = \"#112233\"\n"
                                                         "bg = #fafafa # paper\n"
                                                         "foreground = '#202020'\n"
                                                         "color1 = \"#aa0000\"\n"));

        Theme theme(dir.path());
        QCOMPARE(theme.accent(), QColor("#112233"));
        QCOMPARE(theme.accentForeground(), QColor("white"));
        QCOMPARE(theme.background(), QColor("#fafafa"));
        QCOMPARE(theme.foreground(), QColor("#202020"));
        QCOMPARE(theme.colors().value("red").value<QColor>(), QColor("#aa0000"));
        QVERIFY(theme.light());
    }

    void themeAsksHyprlandAgainOnlyWhenItReloads() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));

        Theme theme(dir.path(), nullptr, command, events.fullServerName());
        QTRY_VERIFY(events.hasPendingConnections());
        QLocalSocket *hyprland = events.nextPendingConnection();
        QTRY_COMPARE(lines(hypr.filePath("calls")), 2);
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":10}"));
        QTest::qWait(300);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("activewindow>>kitty,~\nconfigrel");
        hyprland->flush();
        QTest::qWait(100);
        QCOMPARE(lines(hypr.filePath("calls")), 2);
        hyprland->write("oaded>>\n");
        QTRY_COMPARE(theme.radius(), 10);
        QCOMPARE(lines(hypr.filePath("calls")), 3);
    }

    void themeReachesHyprlandOnceItListens() {
        QTemporaryDir dir, hypr;
        const QString command = fakeHyprctl(hypr.path());
        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":4}"));
        Theme theme(dir.path(), nullptr, command, hypr.filePath("events.sock"));
        QTRY_COMPARE(theme.radius(), 4);

        QVERIFY(write(hypr.filePath("response.json"), "{\"int\":8}"));
        QLocalServer events;
        QVERIFY(events.listen(hypr.filePath("events.sock")));
        QTRY_VERIFY_WITH_TIMEOUT(events.hasPendingConnections(), 5000);
        QTRY_COMPARE(theme.radius(), 8);
    }

    void translatorFallsBackToEnglish() {
        QTemporaryDir dir;
        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("en"));
        QVERIFY(translator.translate("Main", "Save").isNull());
    }

    void translatorFollowsTheLanguageFile() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "pt-BR\n"));
        QVERIFY(write(dir.path() + "/pt.json", R"({"Save": "Guardar", "Open": "Abrir"})"));
        QVERIFY(write(dir.path() + "/pt-BR.json", R"({"Save": "Salvar"})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.language(), QString("pt-BR"));
        QCOMPARE(translator.translate("Main", "Save"), QString("Salvar"));
        QCOMPARE(translator.translate("Main", "Open"), QString("Abrir"));
        QVERIFY(translator.translate("Main", "Quit").isNull());
    }

    void translatorSeesAFirstPick() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/da.json", R"({"Save": "Gem"})"));
        Translator translator(dir.path() + "/omarchy/language", dir.path());
        QVERIFY(QDir(dir.path()).mkpath("omarchy"));
        QVERIFY(write(dir.path() + "/omarchy/language", "da\n"));
        QTRY_COMPARE(translator.translate("Main", "Save"), QString("Gem"));
    }

    void translatorPicksPluralForms() {
        QTemporaryDir dir;
        QVERIFY(write(dir.path() + "/language", "ru\n"));
        QVERIFY(write(dir.path() + "/en.json", R"({"%n clips": {"one": "%n clip", "other": "%n clips"},
                                                   "%n files": {"one": "%n file", "other": "%n files"}})"));
        QVERIFY(write(dir.path() + "/ru.json", R"({"%n clips": {"one": "%n клип", "few": "%n клипа", "many": "%n клипов", "other": "%n клипа"}})"));

        Translator translator(dir.path() + "/language", dir.path());
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 21), QString("%n клип"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 22), QString("%n клипа"));
        QCOMPARE(translator.translate("Main", "%n clips", nullptr, 25), QString("%n клипов"));
        QCOMPARE(translator.translate("Main", "%n files", nullptr, 21), QString("%n files"));
    }

    void englishCatalogListsEveryString() {
        const QString sources = QFileInfo(QFINDTESTDATA("../src/Main.qml")).absolutePath();
        QStringList problems;
        const QMap<QString, bool> used = translatables(sources, &problems);
        const QJsonObject english = readCatalog(sources + "/i18n/en.json");
        for (auto it = used.begin(); it != used.end(); ++it) {
            const QJsonValue value = english.value(it.key());
            if (value.isUndefined())
                problems << "missing from en.json: " + it.key();
            else if (it.value() && (value.toObject().keys() != QStringList{"one", "other"}
                                    || value.toObject().value("other").toString() != it.key()))
                problems << "counted, so needs its one and other forms: " + it.key();
            else if (!it.value() && value.toString() != it.key())
                problems << "should be itself: " + it.key();
        }
        for (const QString &key : english.keys())
            if (!used.contains(key))
                problems << "in en.json but no source translates it: " + key;
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void catalogsMatchTheEnglishOne() {
        const QString folder = QFileInfo(QFINDTESTDATA("../src/i18n/en.json")).absolutePath();
        const QJsonObject english = readCatalog(folder + "/en.json");
        QStringList problems;
        for (const QFileInfo &file : QDir(folder).entryInfoList({"*.json"}, QDir::Files)) {
            const QString code = file.completeBaseName();
            const QJsonObject catalog = readCatalog(file.filePath());
            if (catalog.isEmpty())
                problems << code + ": not a JSON object, or empty";
            QSet<QString> categories{"other", Translator::pluralCategory(code, 1000000)};
            for (long long n = 0; n <= 1000; ++n)
                categories << Translator::pluralCategory(code, n);
            for (auto it = catalog.begin(); it != catalog.end(); ++it) {
                const QString where = code + ": " + it.key() + ": ";
                const QJsonValue source = english.value(it.key());
                if (source.isUndefined()) {
                    problems << where + "not in en.json";
                } else if (source.isString()) {
                    if (!it.value().isString() || it.value().toString().isEmpty())
                        problems << where + "needs a translation";
                    else if (placeholders(it.value().toString()) != placeholders(it.key()))
                        problems << where + "has other placeholders than the English";
                } else {
                    const QJsonObject forms = it.value().toObject();
                    const QStringList wanted = placeholders(source.toObject().value("other").toString());
                    for (const QString &category : categories)
                        if (forms.value(category).toString().isEmpty())
                            problems << where + "needs its " + category + " form";
                    for (auto form = forms.begin(); form != forms.end(); ++form) {
                        const QStringList has = placeholders(form.value().toString());
                        QStringList needed = wanted;
                        if (form.key() != "other")
                            needed.removeIf([&](const QString &p) { return p.endsWith('n') && !has.contains(p); });
                        if (has != needed)
                            problems << where + form.key() + " has other placeholders than the English";
                    }
                }
            }
        }
        QVERIFY2(problems.isEmpty(), qPrintable(problems.join('\n')));
    }

    void savesWithCare() {
        QTemporaryDir dir;
        const QString path = dir.filePath("a.md"), link = dir.filePath("link.md");
        const auto text = [&] { QFile file(path); return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray("?"); };
        QVERIFY(write(path, "one\r\ntwo\r\n"));
        QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        const auto permissions = QFileInfo(path).permissions();
        QVERIFY(QFile::link(path, link));
        Backend backend;
        QSignalSpy conflicted(&backend, &Backend::conflicted), changed(&backend, &Backend::changed), closing(&backend, &Backend::closeRequested);
        backend.open(link);
        QVERIFY(backend.editable() && !backend.unsaved());

        backend.typed();
        QVERIFY(backend.unsaved());
        backend.compare("one\r\ntwo\r\n");
        QVERIFY(!backend.unsaved());

        backend.typed();
        QVERIFY(backend.save("one\r\nnew\ntwo\r\n"));
        QCOMPARE(text(), QByteArray("one\r\nnew\r\ntwo\r\n"));
        QVERIFY(QFileInfo(link).isSymLink());
        QCOMPARE(QFileInfo(path).permissions(), permissions);
        QVERIFY(!backend.unsaved());

        backend.typed();
        QVERIFY(write(path, "theirs\r\n"));
        QVERIFY(!backend.save("mine\r\n"));
        QCOMPARE(conflicted.size(), 1);
        QCOMPARE(text(), QByteArray("theirs\r\n"));
        QVERIFY(backend.unsaved() && backend.changedOnDisk());
        QTest::qWait(200);
        QCOMPARE(changed.size(), 0);
        QVERIFY(backend.save("mine\r\n", true));
        QCOMPARE(text(), QByteArray("mine\r\n"));
        backend.typed();
        QVERIFY(write(path, "again\r\n"));
        QTRY_VERIFY(backend.changedOnDisk());
        backend.takeFromDisk();
        QCOMPARE(changed.last()[0].toByteArray(), QByteArray("again\r\n"));
        QVERIFY(!backend.unsaved() && !backend.changedOnDisk());

        QVERIFY(write(path, "one\ntwo\n"));
        QTRY_COMPARE(changed.last()[0].toByteArray(), QByteArray("one\ntwo\n"));
        backend.typed();
        QVERIFY(backend.save("one\ntwo\nthree\n"));
        QCOMPARE(text(), QByteArray("one\ntwo\nthree\n"));

        QVERIFY(write(dir.filePath("b.md"), "b"));
        backend.typed();
        backend.open(dir.filePath("b.md"));
        QVERIFY(backend.leaving());
        QCOMPARE(backend.name(), QString("link.md"));
        backend.stay();
        QVERIFY(!backend.leaving() && backend.unsaved());
        backend.open(dir.filePath("nowhere.md"));
        backend.discardAndLeave();
        QVERIFY(backend.unsaved() && !backend.leaving());
        backend.open(dir.filePath("b.md"));
        backend.saveAndLeave("kept\r\n");
        QCOMPARE(text(), QByteArray("kept\r\n"));
        QCOMPARE(backend.name(), QString("b.md"));
        QVERIFY(!backend.unsaved() && !backend.leaving());

        QVERIFY(backend.mayClose());
        backend.typed();
        QVERIFY(!backend.mayClose());
        backend.discardAndLeave();
        QCOMPARE(closing.size(), 1);
        QVERIFY(backend.unsaved() && !backend.leaving());
        backend.compare("b");

        QVERIFY(write(path, "caf\xe9"));
        backend.open(path);
        QVERIFY(!backend.editable());
        QVERIFY(!backend.save("x", true));
        QCOMPARE(text(), QByteArray("caf\xe9"));

        QVERIFY(write(path, "ok"));
        backend.open(path);
        backend.typed();
        QFile::setPermissions(dir.path(), QFile::ReadOwner | QFile::ExeOwner);
        const bool saved = backend.save("other");
        QFile::setPermissions(dir.path(), QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner);
        if (geteuid() != 0) {
            QVERIFY(!saved && backend.unsaved() && !backend.error().isEmpty());
            QCOMPARE(text(), QByteArray("ok"));
        }
    }

    void editsAndSaves() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto *window = app.window;
        auto *page = app.page;
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, "One\n\nTwo words\n\n- [ ] job\n"));
        app.backend.open(path);
        QTRY_VERIFY(page->contentHeight() > 60);
        const auto type = [&](const char *text) { for (; *text; ++text) QTest::keyClick(window, *text); };
        const auto read = [&] { QFile file(path); return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray("?"); };
        const auto click = [&](const QString &name) {
            auto *button = item(window->contentItem(), name);
            QVERIFY2(button && button->isVisible(), qPrintable(name));
            QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(QPointF(button->width() / 2, button->height() / 2)).toPoint());
        };

        QTest::keyClick(window, Qt::Key_X);
        QCOMPARE(page->markdown(), read());
        QVERIFY(!item(window->contentItem(), "formatBar")->isVisible());

        QCOMPARE(item(window->contentItem(), "editButton")->property("text").toString(), "Edit");
        click("editButton");
        QCOMPARE(item(window->contentItem(), "editButton")->property("text").toString(), "Done");
        QCOMPARE(page->mapToScene(QPointF(0, page->height())).y(), qreal(window->height()));
        QVERIFY(page->editing() && page->hasActiveFocus());
        QVERIFY(item(window->contentItem(), "formatBar")->isVisible());
        QTest::qWait(50);
        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        type("joq /?tf ");
        QCOMPARE(page->markdown(), QByteArray("joq /?tf One\n\nTwo words\n\n- [ ] job\n"));
        QVERIFY(app.backend.unsaved());
        QVERIFY(item(window->contentItem(), "fileName")->isVisible());
        QVERIFY(item(window->contentItem(), "savedState")->isVisible());
        QCOMPARE(read(), QByteArray("One\n\nTwo words\n\n- [ ] job\n"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTRY_VERIFY(!app.backend.unsaved());
        QVERIFY(!item(window->contentItem(), "savedState")->isVisible());
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier | Qt::ShiftModifier);
        QVERIFY(page->markdown().startsWith("joq"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);

        QTest::keyClick(window, Qt::Key_End);
        QTest::keyClick(window, Qt::Key_Return);
        type("New");
        QCOMPARE(page->markdown(), QByteArray("One\nNew\n\nTwo words\n\n- [ ] job\n"));
        QTest::keyClick(window, Qt::Key_Backspace, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_Backspace);
        QCOMPARE(page->markdown(), QByteArray("One\n\nTwo words\n\n- [ ] job\n"));

        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_End, Qt::ShiftModifier);
        QVERIFY(page->hasSelection());
        click("format-bold");
        QVERIFY(page->markdown().startsWith("**One**\n"));
        QVERIFY(page->format()["bold"].toBool());
        QTest::keyClick(window, Qt::Key_B, Qt::ControlModifier);
        QVERIFY(page->markdown().startsWith("One\n"));
        click("format-bullet");
        QVERIFY(page->markdown().startsWith("- One\n"));
        click("format-bullet");
        page->apply("h2");
        QVERIFY(page->markdown().startsWith("## One\n"));
        QTRY_COMPARE(page->headings().size(), 1);
        page->apply("h0");
        QVERIFY(page->markdown().startsWith("One\n"));

        auto *headings = window->findChild<QObject *>("headingMenu");
        auto *headingButton = item(window->contentItem(), "format-heading");
        QVERIFY(!headingButton->property("checked").toBool());
        click("format-heading");
        QTRY_VERIFY(headings->property("opened").toBool());
        QVERIFY(headingButton->property("checked").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!headings->property("visible").toBool());
        QVERIFY(!headingButton->property("checked").toBool());
        QVERIFY(page->editing() && page->hasActiveFocus());

        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_End, Qt::ShiftModifier);
        QTest::keyClick(window, Qt::Key_K, Qt::ControlModifier);
        auto *linkBox = window->findChild<QObject *>("linkBox");
        QTRY_VERIFY(linkBox->property("opened").toBool());
        type("https://a.b");
        QTest::keyClick(window, Qt::Key_Return);
        QVERIFY2(page->markdown().startsWith("[One](https://a.b)\n"), page->markdown().constData());
        QTRY_VERIFY(!linkBox->property("visible").toBool());
        QVERIFY(page->hasActiveFocus());
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);

        page->selectAll();
        QTest::keyClick(window, Qt::Key_C, Qt::ControlModifier);
        QCOMPARE(QGuiApplication::clipboard()->text(), QString("One\n\nTwo words\n\n- [ ] job\n"));
        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_Right, Qt::ControlModifier | Qt::ShiftModifier);
        QTest::keyClick(window, Qt::Key_X, Qt::ControlModifier);
        QCOMPARE(QGuiApplication::clipboard()->text(), QString("One"));
        QTest::keyClick(window, Qt::Key_V, Qt::ControlModifier);
        QVERIFY(page->markdown().startsWith("One\n"));

        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        const auto compose = [&](const QString &preedit, const QString &commit) {
            QInputMethodEvent event(preedit, {});
            event.setCommitString(commit);
            QCoreApplication::sendEvent(page, &event);
        };
        compose("n", {});
        compose("ni", {});
        QVERIFY(page->markdown().startsWith("niOne"));
        compose({}, QString::fromUtf8("你"));
        QVERIFY(page->markdown().startsWith(QByteArray("你One")));
        compose("x", {});
        compose({}, {});
        QVERIFY(page->markdown().startsWith(QByteArray("你One")));
        QTest::keyClick(window, Qt::Key_Backspace);
        QVERIFY(page->markdown().startsWith("One"));

        {
            const QByteArray whole = page->markdown();
            QTest::keyClick(window, Qt::Key_Right, Qt::ControlModifier);
            QInputMethodEvent event;
            event.setCommitString("Two", -3, 3);
            QCoreApplication::sendEvent(page, &event);
            QCOMPARE(page->markdown(), "Two" + whole.mid(3));
            QInputMethodEvent back;
            back.setCommitString({}, -3, 3);
            QCoreApplication::sendEvent(page, &back);
            QCOMPARE(page->markdown(), whole.mid(3));
            type("One");
            QCOMPARE(page->markdown(), whole);

            const QPointF at = page->mapToScene(page->inputMethodQuery(Qt::ImCursorRectangle).toRectF().center());
            QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
            const QPointF start = page->mapToScene(page->inputMethodQuery(Qt::ImCursorRectangle).toRectF().center());
            QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, at.toPoint());
            QTest::mouseClick(window, Qt::LeftButton, Qt::ShiftModifier, start.toPoint());
            QVERIFY(page->hasSelection());
            QTest::keyClick(window, Qt::Key_C, Qt::ControlModifier);
            QCOMPARE(QGuiApplication::clipboard()->text(), QString("One"));
        }

        QTest::keyClick(window, Qt::Key_V, Qt::ControlModifier | Qt::ShiftModifier);
        QVERIFY(page->source());
        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        type("# ");
        QVERIFY(page->markdown().startsWith("# One\n"));
        QTest::keyClick(window, Qt::Key_V, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_COMPARE(page->headings().size(), 1);

        auto *sidebar = item(window->contentItem(), "sidebar");
        const auto both = Qt::ControlModifier | Qt::ShiftModifier;
        QTest::keyClick(window, Qt::Key_B, both);
        QTRY_VERIFY(sidebar->property("keyed").toBool());
        QCOMPARE(sidebar->property("pane").toString(), "outline");
        const QByteArray before = page->markdown();
        type("qtfo?");
        QVERIFY(window->isVisible() && !app.backend.leaving());
        QCOMPARE(sidebar->property("pane").toString(), "outline");
        QCOMPARE(page->markdown(), before);
        QTest::keyClick(window, Qt::Key_E, both);
        QCOMPARE(sidebar->property("pane").toString(), "files");
        QTest::keyClick(window, Qt::Key_E, both);
        QTRY_VERIFY(!sidebar->property("keyed").toBool());
        QVERIFY(page->editing() && page->hasActiveFocus());

        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QCOMPARE(read(), QByteArray("# One\n\nTwo words\n\n- [ ] job\n"));
        QVERIFY(!app.backend.unsaved());

        type("!");
        QTest::keyClick(window, Qt::Key_Escape);
        QVERIFY(!page->editing() && app.backend.unsaved());
        QVERIFY(page->markdown() != read());
        const QByteArray mine = page->markdown();
        window->close();
        QVERIFY(window->isVisible());
        auto *leaving = window->findChild<QObject *>("leaving");
        QTRY_VERIFY(leaving->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!leaving->property("visible").toBool());
        QVERIFY(app.backend.unsaved() && !app.backend.leaving());

        QVERIFY(write(path, "theirs\n"));
        QTRY_VERIFY(app.backend.changedOnDisk());
        QCOMPARE(page->markdown(), mine);
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        auto *conflict = window->findChild<QObject *>("conflict");
        QTRY_VERIFY(conflict->property("opened").toBool());
        QCOMPARE(read(), QByteArray("theirs\n"));
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!conflict->property("visible").toBool());
        QCOMPARE(read(), QByteArray("theirs\n"));
        QCOMPARE(page->markdown(), mine);
        QTest::keyClick(window, Qt::Key_S, Qt::ControlModifier);
        QTRY_VERIFY(conflict->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Backtab, Qt::ShiftModifier);
        QTest::keyClick(window, Qt::Key_Backtab, Qt::ShiftModifier);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!conflict->property("visible").toBool());
        QCOMPARE(read(), mine);
        QVERIFY(!app.backend.unsaved());

        page->setEditing(true);
        page->forceActiveFocus();
        QVERIFY(write(dir.filePath("b.md"), "Other\n"));
        type("Y");
        app.backend.open(dir.filePath("b.md"));
        QTRY_VERIFY(leaving->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(app.backend.name(), QString("b.md"));
        QTRY_VERIFY(!leaving->property("visible").toBool());
        QTest::qWait(100);
        QVERIFY(!leaving->property("visible").toBool());
        QVERIFY(read().contains('Y'));

        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_Right, Qt::ControlModifier | Qt::ShiftModifier);
        QVERIFY(page->editing() && page->hasSelection());
        QTest::keyClick(window, Qt::Key_K, Qt::ControlModifier);
        QTRY_VERIFY(linkBox->property("opened").toBool());
        QVERIFY(write(dir.filePath("b.md"), "Changed\n"));
        QTRY_VERIFY(!linkBox->property("visible").toBool());
        QCOMPARE(page->markdown(), QByteArray("Changed\n"));
        app.backend.open(path);
        QTRY_COMPARE(app.backend.name(), QString("a.md"));

        for (int i = 0; i < 8; ++i) {
            app.backend.open(dir.filePath("b.md"));
            app.backend.open(path);
            type("X");
            QCOMPARE(page->markdown().count('X'), i + 1);
            QVERIFY(app.backend.save(page->markdown()));
        }
        type("Z");
        window->close();
        QTRY_VERIFY(leaving->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_VERIFY(!window->isVisible());
        QVERIFY(read().contains('Z'));
        QVERIFY2(app.warnings.isEmpty(), qPrintable(app.warnings.join('\n')));
    }

    void codeBlocksHaveTools() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto *window = app.window;
        auto *page = app.page;
        const QByteArray line = "let wide = \"" + QByteArray(400, 'w') + "\"";
        const QByteArray source = "# Title\n\n```js\n" + line + "\n```\n\nText\n\n```\nshort\n```\n";
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, source));
        app.backend.open(path);
        QTRY_VERIFY(page->contentHeight() > 100);
        const auto part = [&](const QString &name) { return item(window->contentItem(), name); };
        const auto move = [&](const QPointF &at) { QTest::mouseMove(window, page->mapToScene(at).toPoint()); };
        const auto click = [&](QQuickItem *button) {
            auto *row = button->parentItem();
            QTRY_VERIFY(button->width() > 0 && row->childAt(button->x() + button->width() / 2, button->height() / 2) == button);
            const QPoint at = button->mapToScene(QPointF(button->width() / 2, button->height() / 2)).toPoint();
            QTest::mouseMove(window, at);
            QTest::mouseClick(window, Qt::LeftButton, {}, at);
        };
        const auto overBlock = [&](const QString &name) {
            for (int y = 4; y < page->height(); y += 6) {
                move(QPointF(page->width() / 2, y));
                if (page->codeBlock().value("name") == name)
                    return true;
            }
            return false;
        };

        QVERIFY(!part("codePill")->isVisible());
        QTRY_VERIFY(overBlock("JavaScript"));
        QTRY_VERIFY(part("codePill")->isVisible());
        QCOMPARE(part("codePill")->height(), 32.0);
        QCOMPARE(part("codePill")->property("color").value<QColor>(), app.theme.codeBlock());
        QCOMPARE(part("codeCopy")->size(), QSizeF(24, 24));
        QTRY_VERIFY(part("wideBar")->isVisible());
        QVERIFY(!part("codeLanguage")->isEnabled());
        const qreal tall = page->codeBlock().value("height").toReal();

        click(part("codeCopy"));
        QCOMPARE(QGuiApplication::clipboard()->text().trimmed().toUtf8(), line);
        QVERIFY(part("codePill")->isVisible());

        auto *bar = part("wideBar");
        const QPointF left = bar->mapToScene(QPointF(20, bar->height() / 2));
        QTest::mouseMove(window, left.toPoint());
        QTest::mousePress(window, Qt::LeftButton, {}, left.toPoint());
        QTest::mouseMove(window, left.toPoint() + QPoint(60, 0));
        QTest::mouseMove(window, left.toPoint() + QPoint(120, 40));
        QTRY_VERIFY(page->wideBlock().value("at").toReal() > 10);
        QTest::mouseRelease(window, Qt::LeftButton, {}, left.toPoint() + QPoint(120, 40));

        QTRY_VERIFY(overBlock("JavaScript"));
        click(part("codeWrap"));
        QTRY_VERIFY(page->codeBlock().value("height").toReal() > tall);
        QTRY_VERIFY(!part("wideBar")->isVisible());
        click(part("codeWrap"));
        QTRY_COMPARE(page->codeBlock().value("height").toReal(), tall);
        QTRY_VERIFY(overBlock("Plain Text"));
        move(QPointF(page->width() / 2, page->height() - 4));
        QTRY_VERIFY(!part("codePill")->isVisible());

        QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
        QTRY_VERIFY(overBlock("JavaScript"));
        auto *box = window->findChild<QObject *>("languageBox");
        click(part("codeLanguage"));
        QTRY_VERIFY(box->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!box->property("visible").toBool());
        QVERIFY(page->editing());
        QVERIFY(overBlock("JavaScript"));
        click(part("codeLanguage"));
        QTRY_VERIFY(box->property("opened").toBool());
        auto *pill = part("codePill");
        const auto corner = [&] { return QPointF(pill->x() + pill->width(), pill->y()); };
        const QPointF before = corner();
        const QPoint away = page->mapToScene(QPointF(page->width() / 2, page->height() - 4)).toPoint();
        QTest::mouseMove(window, away);
        QTest::mousePress(window, Qt::LeftButton, {}, away);
        QTRY_VERIFY(!pill->isVisible());
        QVERIFY2((corner() - before).manhattanLength() <= 1, "the language box fades out where it was");
        QTest::mouseRelease(window, Qt::LeftButton, {}, away);
        QTRY_VERIFY(!box->property("visible").toBool());
        const auto choose = [&](const QByteArray &typed) {
            QVERIFY(overBlock("JavaScript") || overBlock("Rust"));
            click(part("codeLanguage"));
            QTRY_VERIFY(box->property("opened").toBool());
            for (const char letter : typed)
                QTest::keyClick(window, letter);
            QTRY_COMPARE(window->findChild<QQuickItem *>("languageList")->property("currentIndex").toInt(), 0);
            QTest::keyClick(window, Qt::Key_Return);
            QTRY_VERIFY(!box->property("visible").toBool());
        };
        choose("javascript");
        QCOMPARE(page->markdown(), source);
        choose("rus");
        QCOMPARE(page->markdown(), QByteArray(source).replace("```js", "```rust"));
        QVERIFY(app.backend.unsaved());
        choose("mylang");
        QCOMPARE(page->markdown(), QByteArray(source).replace("```js", "```mylang"));
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(page->markdown(), source);

        QVERIFY(!page->copyCode(-1));
        const auto languages = page->codeLanguages("c++", "cxx");
        QCOMPARE(languages.value(0).toMap().value("id"), "cpp");
        QVERIFY(languages.value(0).toMap().value("current").toBool());

        QTRY_VERIFY(!app.backend.unsaved());
        QVERIFY(overBlock("JavaScript"));
        click(part("codeLanguage"));
        QTRY_VERIFY(box->property("opened").toBool());
        const QByteArray other = "```python\nfirst\n```\n\n" + source;
        QVERIFY(write(path, other));
        QTRY_COMPARE(page->markdown(), other);
        QVERIFY(!box->property("opened").toBool());
        QTRY_VERIFY(overBlock("Python"));
        page->reload(source);
        QVERIFY(page->codeBlock().isEmpty() && page->wideBlock().isEmpty());
        QTRY_VERIFY(overBlock("JavaScript"));
        QCOMPARE(app.warnings, QStringList());
    }

    void tablesCopyAndResize() {
        QTemporaryDir dir;
        QVERIFY(write(dir.filePath("language"), "da\n"));
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto *window = app.window;
        auto *page = app.page;
        const QByteArray cells = "| Name | Value |\n| --- | --- |\n| one two three four five six | **2** |\n| three | 4 |";
        const QByteArray source = "# Title\n\nText\n\n" + cells + "\n\n" + QByteArray("End\n\n").repeated(60);
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, source));
        app.backend.open(path);
        QTRY_VERIFY(page->contentHeight() > 1000);
        const auto part = [&](const QString &name) { return item(window->contentItem(), name); };
        const auto number = [&](const char *key) { return page->table().value(key).toReal(); };
        const auto scene = [&](qreal x, qreal y) { return page->mapToScene(QPointF(x, y)).toPoint(); };
        const auto overTable = [&] {
            for (int y = 4; y < page->height(); y += 6) {
                QTest::mouseMove(window, scene(page->width() / 2 - 300, y));
                QTest::mouseMove(window, scene(page->width() / 2 - 200, y));
                if (!page->table().isEmpty() && y > number("y") - page->contentY() + 4)
                    return true;
            }
            return false;
        };

        QVERIFY(page->table().isEmpty());
        QTRY_VERIFY(overTable());
        QTRY_VERIFY(part("tablePill") && part("tablePill")->isVisible());
        auto *pill = part("tablePill");
        const QRectF table(number("x"), number("y") - page->contentY(), number("width"), number("height"));
        QCOMPARE(pill->y() + pill->height(), std::round(table.top()) - 8);
        QVERIFY(std::abs(pill->x() + pill->width() - table.right()) <= 1);
        for (qreal y = table.top() + 4; y > table.top() - 24; y -= 4)
            QTest::mouseMove(window, scene(table.right() - 14, y));
        QVERIFY(pill->isVisible());
        auto *copy = part("tableCopy");
        QTest::mouseClick(window, Qt::LeftButton, {}, copy->mapToScene(QPointF(12, 12)).toPoint());
        QCOMPARE(QGuiApplication::clipboard()->text().trimmed().toUtf8(), cells);
        QCOMPARE(copy->property("glyph").toString(), QString("copied"));
        QVERIFY(!page->copyTable(-1));
        QTest::mouseMove(window, scene(table.center().x(), page->height() - 10));
        QTRY_VERIFY(!pill->isVisible());

        const qreal row = table.top() + 12;
        const auto edgeNear = [&](qreal from) {
            for (qreal x = from; x < page->width(); x += 2) {
                QTest::mouseMove(window, scene(x, row));
                QTest::qWait(1);
                if (page->cursor().shape() == Qt::SplitHCursor)
                    return x + 2;
            }
            return -1.;
        };
        const qreal edge = edgeNear(table.left() + 10);
        QVERIFY(edge > 0);
        QTest::mousePress(window, Qt::LeftButton, {}, scene(edge, row));
        QTRY_VERIFY(!pill->isVisible());
        QTest::mouseMove(window, scene(edge + 30, row));
        QTest::mouseMove(window, scene(edge + 60, row));
        QCOMPARE(page->cursor().shape(), Qt::SplitHCursor);
        QTest::mouseRelease(window, Qt::LeftButton, {}, scene(edge + 60, row));
        QTRY_VERIFY(!page->table().isEmpty());
        QTRY_COMPARE(number("width"), table.width() + 60);
        QVERIFY(!page->hasSelection());

        QTest::qWait(QGuiApplication::styleHints()->mouseDoubleClickInterval() + 20);
        QTest::mousePress(window, Qt::LeftButton, {}, scene(edge + 60, row));
        QTest::mouseMove(window, scene(edge + 40, row));
        QTest::mouseMove(window, scene(edge + 62, row));
        QTest::mouseRelease(window, Qt::LeftButton, {}, scene(edge + 62, row));
        QTRY_COMPARE(number("width"), table.width() + 60);
        page->setEditing(true);
        QTRY_VERIFY(overTable());
        const qreal line = number("y") - page->contentY() + 12, wide = number("width");
        qreal grip = -1;
        for (qreal x = table.left() + 10; grip < 0 && x < page->width(); x += 2) {
            QTest::mouseMove(window, scene(x, line));
            QTest::qWait(1);
            if (page->cursor().shape() == Qt::SplitHCursor)
                grip = x + 2;
        }
        QVERIFY(grip > 0);
        QTest::mousePress(window, Qt::LeftButton, {}, scene(grip, line));
        QTest::mouseMove(window, scene(grip + 1, line));
        QTest::keyClick(window, Qt::Key_X);
        QVERIFY(page->markdown() != source);
        QTest::mouseMove(window, scene(grip + 60, line));
        QTest::mouseRelease(window, Qt::LeftButton, {}, scene(grip + 60, line));
        QTRY_VERIFY(page->cursor().shape() != Qt::SplitHCursor);
        QTRY_VERIFY(overTable());
        QVERIFY(number("width") < wide + 30);
        page->undo();
        QCOMPARE(page->markdown(), source);
        QTRY_VERIFY(overTable());
        QTest::mouseMove(window, scene(grip, line));
        QTRY_COMPARE(page->cursor().shape(), Qt::SplitHCursor);
        QTest::mousePress(window, Qt::LeftButton, {}, scene(grip, line));
        page->setSource(true);
        QTest::mouseMove(window, scene(grip + 20, line));
        QTRY_VERIFY(page->cursor().shape() != Qt::SplitHCursor);
        QTest::mouseRelease(window, Qt::LeftButton, {}, scene(grip + 20, line));
        page->setSource(false);
        QTRY_VERIFY(overTable());
        page->setEditing(false);
        QTRY_VERIFY(overTable());
        QTest::qWait(QGuiApplication::styleHints()->mouseDoubleClickInterval() + 20);
        QTest::mouseDClick(window, Qt::LeftButton, {}, scene(edge + 60, row));
        QTest::mouseMove(window, scene(edge + 62, row));
        QTest::mouseMove(window, scene(table.left() + 14, row));
        QTRY_VERIFY(!page->table().isEmpty() && number("width") < table.width());
        QCOMPARE(page->markdown(), source);

        page->jumpTo(number("y") + 30);
        QTest::mouseMove(window, scene(table.left() + 20, 8));
        QTest::mouseMove(window, scene(table.left() + 24, 10));
        QTRY_VERIFY(!page->table().isEmpty());
        QVERIFY(!pill->isVisible() || pill->y() == std::round(number("header")) + 8);
        page->reload("Text\n");
        QVERIFY(page->table().isEmpty());

        page->setEditing(true);
        page->apply("table");
        QVERIFY2(page->markdown().contains("| Kolonne 1 | Kolonne 2 |"), page->markdown());
        QCOMPARE(app.warnings, QStringList());
    }

    void tablesEditRowsAndColumns() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto *window = app.window;
        auto *page = app.page;
        const QByteArray source = "Text\n\n| Aaaaaaaa | Bbbbbbbb |\n| --- | --- |\n| c | d |\n| e | f |\n\nEnd\n";
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, source));
        app.backend.open(path);
        QTRY_VERIFY(page->contentHeight() > 100);
        const auto part = [&](const QString &name) { return item(window->contentItem(), name); };
        const auto number = [&](const char *key) { return page->table().value(key).toReal(); };
        const auto shows = [&](const QString &name) { return part(name) && part(name)->isVisible(); };
        const auto move = [&](qreal x, qreal y) {
            QTest::mouseMove(window, page->mapToScene(QPointF(x + 1, y)).toPoint());
            QTest::mouseMove(window, page->mapToScene(QPointF(x, y)).toPoint());
        };
        const auto middle = [](QQuickItem *of) { return of->mapToScene(QPointF(of->width() / 2, of->height() / 2)).toPoint(); };
        QRectF table;
        const auto find = [&] {
            for (int y = 4; y < page->height(); y += 6) {
                move(page->width() / 2 - 300, y);
                if (!page->table().isEmpty() && y > number("y") - page->contentY() + 4) {
                    table = QRectF(number("x"), number("y") - page->contentY(), number("width"), number("height"));
                    return true;
                }
            }
            return false;
        };
        const auto choose = [&](QObject *menu, const QString &name) {
            for (int i = 0; i < menu->property("count").toInt(); ++i) {
                QQuickItem *row = nullptr;
                QMetaObject::invokeMethod(menu, "itemAt", Q_RETURN_ARG(QQuickItem *, row), Q_ARG(int, i));
                if (row && row->objectName() == name) {
                    QTest::mouseMove(window, middle(row));
                    QTest::mouseClick(window, Qt::LeftButton, {}, middle(row));
                    return row->isEnabled();
                }
            }
            return false;
        };

        QTRY_VERIFY(find());
        move(table.left() + 40, table.top() + 3);
        QVERIFY(shows("tablePill") && !shows("columnHandle") && !shows("rowHandle"));
        page->setEditing(true);
        QTRY_VERIFY(find());
        move(table.left() + 40, table.center().y());
        QVERIFY(!shows("columnHandle") && !shows("rowHandle"));
        move(table.left() + 40, table.top() + 3);
        QTRY_VERIFY(shows("columnHandle"));
        QVERIFY(!shows("rowHandle"));
        auto *menu = window->findChild<QObject *>("tableMenu");
        QTest::mouseMove(window, middle(part("columnHandle")));
        QTRY_VERIFY(shows("columnHandle"));
        QCOMPARE(part("columnHandle")->y(), std::round(table.top() - 7));
        QTest::mouseClick(window, Qt::LeftButton, {}, middle(part("columnHandle")));
        QTRY_VERIFY(menu->property("opened").toBool());
        QVERIFY(page->hasSelection() && shows("openHandle") && !shows("columnHandle"));
        move(table.right() - 30, table.top() + 3);
        QTRY_VERIFY(shows("columnHandle") && shows("openHandle"));
        QTest::mouseMove(window, middle(part("columnHandle")));
        QTest::mouseClick(window, Qt::LeftButton, {}, middle(part("columnHandle")));
        QTRY_VERIFY(menu->property("opened").toBool() && menu->property("cell").toMap().value("column").toInt() == 1);
        QTest::qWait(150);
        QVERIFY(menu->property("opened").toBool());
        QTest::mouseClick(window, Qt::LeftButton, {}, middle(part("openHandle")));
        QTRY_VERIFY(!menu->property("visible").toBool());
        move(table.left() + 40, table.top() + 3);
        QTRY_VERIFY(shows("columnHandle"));
        QTest::mouseClick(window, Qt::LeftButton, {}, middle(part("columnHandle")));
        QTRY_VERIFY(menu->property("opened").toBool() && menu->property("cell").toMap().value("column").toInt() == 0);
        move(table.left() + 40, table.top() + 3);
        QVERIFY(!choose(menu, "tableMoveBefore"));
        QVERIFY(choose(menu, "tableMoveAfter"));
        QTRY_VERIFY(!menu->property("visible").toBool());
        QVERIFY2(page->markdown().contains("| Bbbbbbbb | Aaaaaaaa |") && page->markdown().contains("| d | c |"), page->markdown());
        page->undo();
        QCOMPARE(page->markdown(), source);

        QTRY_VERIFY(find());
        move(table.left() + 4, table.bottom() - 14);
        QTRY_VERIFY(shows("rowHandle"));
        QTest::mouseMove(window, middle(part("rowHandle")) - QPoint(5, 0));
        QTRY_VERIFY(shows("rowHandle"));
        QTest::mouseClick(window, Qt::LeftButton, {}, middle(part("rowHandle")));
        QTRY_VERIFY(menu->property("opened").toBool());
        QVERIFY(choose(menu, "tableDelete"));
        QTRY_VERIFY(!menu->property("visible").toBool());
        QCOMPARE(page->markdown(), QByteArray(source).replace("| e | f |\n", ""));
        page->undo();
        QCOMPARE(page->markdown(), source);

        QTRY_VERIFY(find());
        auto *context = window->findChild<QObject *>("pageMenu");
        const auto contextAt = [&](qreal x, qreal y) { QTest::mouseClick(window, Qt::RightButton, {}, page->mapToScene(QPointF(x, y)).toPoint()); };
        const auto submenus = [&] {
            int count = 0;
            for (int i = 0; i < context->property("count").toInt(); ++i) {
                QQuickItem *row = nullptr;
                QMetaObject::invokeMethod(context, "itemAt", Q_RETURN_ARG(QQuickItem *, row), Q_ARG(int, i));
                count += row->isVisible() && row->property("subMenu").value<QObject *>();
            }
            return count;
        };
        contextAt(table.left() + 14, table.center().y());
        QTRY_VERIFY(context->property("opened").toBool());
        QCOMPARE(submenus(), 2);
        auto *row = window->findChild<QObject *>("tableRowMenu");
        QMetaObject::invokeMethod(row, "open");
        QTRY_VERIFY(row->property("opened").toBool());
        QVERIFY(choose(row, "tableAddAfter"));
        QCOMPARE(page->markdown(), QByteArray(source).replace("| c | d |\n", "| c | d |\n|  |  |\n"));
        page->undo();
        QCOMPARE(page->markdown(), source);
        QTRY_VERIFY(!context->property("visible").toBool());
        contextAt(table.left() + 14, page->height() - 20);
        QTRY_VERIFY(context->property("opened").toBool());
        QCOMPARE(submenus(), 0);
        QVERIFY(!window->findChild<QQuickItem *>("expandTableRow")->isVisible());
        QMetaObject::invokeMethod(context, "close");
        QTRY_VERIFY(!context->property("visible").toBool());

        QTRY_VERIFY(!app.backend.unsaved());
        contextAt(table.left() + 14, table.center().y());
        QTRY_VERIFY(context->property("opened").toBool());
        QMetaObject::invokeMethod(row, "open");
        QTRY_VERIFY(row->property("opened").toBool());
        const QByteArray other = QByteArray(source).replace("| c | d |\n", "| new | row |\n| c | d |\n");
        QVERIFY(write(path, other));
        QTRY_COMPARE(page->markdown(), other);
        QTRY_VERIFY(!context->property("visible").toBool() && !row->property("visible").toBool());
        QVERIFY(write(path, source));
        QTRY_COMPARE(page->markdown(), source);
        QTRY_VERIFY(find());

        page->setEditing(false);
        QVERIFY(!page->editTable(page->table().value("id").toLongLong(), 1, 0, MarkdownPage::DeleteRow));
        contextAt(table.left() + 14, table.center().y());
        QTRY_VERIFY(context->property("opened").toBool());
        QCOMPARE(submenus(), 0);
        QSignalSpy expanded(page, &MarkdownPage::expandRequested);
        QVERIFY(choose(context, "expandTableRow"));
        QCOMPARE(expanded.count(), 1);
        QCOMPARE(page->markdown(), source);
        QCOMPARE(app.warnings, QStringList());
    }

    void closedDiagramsGiveTheirMemoryBack() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QVERIFY(write(dir.filePath("first.md"), "Text.\n"));
        app.tabs.open(dir.filePath("first.md"));
        const auto held = [] { return mallinfo2().uordblks + mallinfo2().hblkhd; };
        size_t before = 0;
        for (int i = 0; i < 13; ++i) {
            const QString path = dir.filePath(QString::number(i) + ".md");
            QVERIFY(write(path, "# Title\n\n```mermaid\nflowchart LR\n  A[One] --> B[Two]\n```\n"));
            app.tabs.open(path, {}, true);
            app.tabs.activate(app.tabs.count() - 1);
            QPointer<MarkdownPage> page = app.tabs.current()->page();
            QTRY_VERIFY(page->contentHeight() > 100 && !page->moving());
            QTest::qWait(100);
            app.tabs.close(app.tabs.count() - 1);
            QTRY_VERIFY(!page);
            if (i == 2)
                before = held();
        }
        QVERIFY2(held() < before + (20 << 20), qPrintable(QString::number(held() - before)));
    }

    void diagramsZoomAndMove() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto *window = app.window;
        auto *page = app.page;
        QByteArray source = "# Title\n\n```mermaid\nflowchart LR\n  A[One] --> B[Two]\n  B --> C[Three]\n```\n\n";
        for (int i = 0; i < 60; ++i)
            source += "A line of text.\n\n";
        const QString path = dir.filePath("a.md");
        QVERIFY(write(path, source));
        app.backend.open(path);
        QTRY_VERIFY(page->contentHeight() > 1000);
        const auto number = [&](const char *key) { return page->figure().value(key).toReal(); };
        const auto part = [&](const QString &name) { return item(window->contentItem(), name); };
        const auto click = [&](const QString &name) {
            auto *button = part(name);
            const QPoint at = button->mapToScene(QPointF(button->width() / 2, button->height() / 2)).toPoint();
            QTest::mouseMove(window, at);
            QTest::mouseClick(window, Qt::LeftButton, {}, at);
        };
        const auto scene = [&](qreal x, qreal y) { return page->mapToScene(QPointF(x, y)).toPoint(); };
        const auto overFigure = [&] {
            for (int y = 4; y < page->height(); y += 6) {
                QTest::mouseMove(window, scene(page->width() / 2, y));
                if (!page->figure().isEmpty())
                    return true;
            }
            return false;
        };
        const auto wheel = [&](const QPoint &at, int angle, Qt::KeyboardModifiers keys) { turnWheel(window, at, angle, keys); };
        const auto gesture = [&](Qt::NativeGestureType type, const QPoint &at, qreal value = 0) {
            QNativeGestureEvent event(type, QPointingDevice::primaryPointingDevice(), 2, at, at, window->mapToGlobal(at), value, {});
            QCoreApplication::sendEvent(window, &event);
        };

        QTRY_VERIFY(overFigure());
        QVERIFY(page->codeBlock().isEmpty());
        const QRect frame(scene(number("x"), number("y") - page->contentY()), QSize(int(number("width")), int(number("height"))));
        const QPoint at = frame.center(), off(at.x(), scene(0, page->height() - 40).y());
        const qlonglong id = page->figure().value("id").toLongLong();
        QTest::mouseMove(window, at);
        QCOMPARE(number("percent"), 100.);
        QTRY_COMPARE(page->cursor().shape(), Qt::OpenHandCursor);
        QTRY_VERIFY(part("diagramZoom")->isVisible() && part("diagramActions")->isVisible());
        QCOMPARE(part("diagramZoom")->property("color").value<QColor>(), app.theme.background());
        QCOMPARE(part("diagramActions")->property("color").value<QColor>(), app.theme.background());
        QCOMPARE(part("diagramActions")->x() - part("diagramZoom")->x() - part("diagramZoom")->width(), 6.);

        click("diagramIn");
        QTRY_COMPARE(number("percent"), 125.);
        QTRY_COMPARE(part("diagramLevel")->property("text").toString(), QString("125%"));
        click("diagramOut");
        QTRY_COMPARE(number("percent"), 100.);
        for (int i = 0; i < 20; ++i)
            page->zoomFigure(id, 1.25);
        QTRY_COMPARE(number("percent"), 800.);
        for (int i = 0; i < 40; ++i)
            page->zoomFigure(id, .8);
        QTRY_COMPARE(number("percent"), 25.);
        click("diagramLevel");
        QTRY_COMPARE(number("percent"), 100.);
        click("diagramCopy");
        QCOMPARE(QGuiApplication::clipboard()->text(), QString("flowchart LR\n  A[One] --> B[Two]\n  B --> C[Three]"));
        QCOMPARE(part("diagramCopy")->property("glyph").toString(), QString("copied"));
        QVERIFY(!page->copyFigure(id + 1));
        app.backend.open(path);
        page->reload(source + "More\n");
        QVERIFY(page->figure().isEmpty());
        QCOMPARE(part("diagramCopy")->property("glyph").toString(), QString("copy"));
        QTRY_VERIFY(overFigure());

        QTest::mouseMove(window, at);
        wheel(at, 120, Qt::ControlModifier);
        QTRY_COMPARE(number("percent"), 149.);
        QCOMPARE(page->zoom(), 1.);
        wheel(at, -120, Qt::ControlModifier);
        QTRY_COMPARE(number("percent"), 100.);
        page->setEditing(true);
        page->setSource(true);
        QTest::qWait(200);
        wheel(at, 120, Qt::ControlModifier);
        QTRY_VERIFY(page->zoom() > 1);
        page->setZoom(1);
        page->setSource(false);
        page->setEditing(false);
        QTRY_VERIFY(overFigure());
        QTest::mouseMove(window, at);
        const auto touchpad = [&](Qt::ScrollPhase phase, const QPoint &moved) {
            QWheelEvent event(at, window->mapToGlobal(at), moved, moved, Qt::NoButton, Qt::ControlModifier | Qt::ShiftModifier, phase, false);
            QCoreApplication::sendEvent(window, &event);
        };
        touchpad(Qt::ScrollBegin, {});
        touchpad(Qt::ScrollUpdate, {0, 40});
        touchpad(Qt::ScrollEnd, {});
        QTRY_VERIFY(number("percent") > 100);
        page->resetFigure(id);
        QTRY_COMPARE(number("percent"), 100.);
        const qreal top = page->contentY();
        wheel(at, -12, {});
        QVERIFY(page->contentY() > top);
        page->jumpTo(top);

        gesture(Qt::BeginNativeGesture, at);
        gesture(Qt::ZoomNativeGesture, at, .2);
        gesture(Qt::ZoomNativeGesture, off, .2);
        gesture(Qt::EndNativeGesture, off);
        QTRY_COMPARE(number("percent"), 149.);
        page->resetFigure(id);
        QTRY_COMPARE(number("percent"), 100.);
        gesture(Qt::BeginNativeGesture, off);
        gesture(Qt::ZoomNativeGesture, at, .2);
        gesture(Qt::EndNativeGesture, at);
        page->zoomFigure(id, 1.25);
        QTRY_COMPARE(number("percent"), 125.);
        page->resetFigure(id);
        QTRY_COMPARE(number("percent"), 100.);
        QCOMPARE(page->zoom(), 1.);

        QTRY_COMPARE(part("diagramCopy")->property("glyph").toString(), QString("copy"));
        const auto drawing = [&] {
            const QImage image = window->grabWindow();
            const qreal scale = qreal(image.width()) / window->width();
            const QRect below = frame.adjusted(0, 48, 0, 0);
            return image.copy(QRect(below.topLeft() * scale, below.size() * scale));
        };
        QImage before;
        QTRY_VERIFY((before = drawing()) == drawing());
        QTest::mousePress(window, Qt::LeftButton, {}, at);
        QCOMPARE(page->cursor().shape(), Qt::ClosedHandCursor);
        QTest::mouseMove(window, at + QPoint(30, 10));
        QVERIFY(!part("diagramZoom")->isVisible());
        page->setEditing(true);
        QTRY_VERIFY(page->cursor().shape() != Qt::ClosedHandCursor);
        QTest::mouseRelease(window, Qt::LeftButton, {}, at + QPoint(30, 10));
        page->setEditing(false);
        QTRY_VERIFY(overFigure());
        page->resetFigure(id);
        QTRY_VERIFY(drawing() == before);
        QTest::mousePress(window, Qt::LeftButton, {}, at);
        QTest::mouseMove(window, at + QPoint(30, 10));
        QTest::mouseMove(window, at + QPoint(60, 10));
        QTest::mouseRelease(window, Qt::LeftButton, {}, at + QPoint(60, 10));
        QVERIFY(!page->hasSelection());
        QTRY_VERIFY(part("diagramZoom")->isVisible());
        QTRY_VERIFY(drawing() != before);
        page->resetFigure(id);
        QTRY_COMPARE(drawing(), before);

        const int apart = QGuiApplication::styleHints()->mouseDoubleClickInterval() + 20;
        for (const qreal percent : {200., 100.}) {
            QTest::qWait(apart);
            QTest::mouseDClick(window, Qt::LeftButton, {}, at);
            QTRY_COMPARE(number("percent"), percent);
        }
        QVERIFY(!page->hasSelection());

        QTest::mouseMove(window, off);
        QTRY_VERIFY(!part("diagramZoom")->isVisible());
        wheel(off, 120, Qt::ControlModifier);
        QCOMPARE(page->zoom(), 1.1);
        page->setZoom(1);

        const QSize wide = window->size();
        window->resize(360, wide.height());
        page->setZoom(3);
        QTRY_COMPARE(page->width(), 360.);
        QTRY_VERIFY(overFigure() && number("width") < 150);
        QTRY_VERIFY(part("diagramZoom")->isVisible());
        QVERIFY(part("diagramZoom")->x() >= number("x"));
        const auto bottom = [&](const char *name) { return part(name)->mapToScene(QPointF(0, part(name)->height())).y(); };
        QVERIFY(part("diagramZoom")->mapToScene(QPointF()).y() >= bottom("diagramActions"));
        page->setZoom(1);
        window->resize(wide);

        QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
        QVERIFY(page->editing());
        QTRY_VERIFY(overFigure());
        QTRY_COMPARE(page->cursor().shape(), Qt::ArrowCursor);
        page->reload("Changed\n");
        QVERIFY(page->figure().isEmpty());
        QCOMPARE(app.warnings, QStringList());
    }

    void openedFoldersShowInTheSidebar() {
        QTemporaryDir dir;
        QVERIFY(QDir(dir.path()).mkpath("notes") && write(dir.filePath("notes/in.md"), "# in") && write(dir.filePath("a.md"), "# a"));
        App app(dir.path());
        QVERIFY(app.window && app.page);
        app.tabs.openUrls({QUrl::fromLocalFile(dir.filePath("a.md"))});
        app.tabs.openUrls({QUrl::fromLocalFile(dir.filePath("notes"))});
        QCOMPARE(app.files.root(), dir.filePath("notes"));
        QVERIFY(app.window->findChild<QQuickItem *>("sidebar")->isVisible());
        QCOMPARE(app.tabs.count(), 1);
        QCOMPARE(app.backend.path(), dir.filePath("a.md"));
        QVERIFY2(app.backend.error().isEmpty(), qPrintable(app.backend.error()));
        QVERIFY(QDir(dir.path()).mkpath("other") && write(dir.filePath("other/b.md"), "# b"));
        app.tabs.openUrls({QUrl::fromLocalFile(dir.filePath("notes")), QUrl::fromLocalFile(dir.filePath("other/b.md"))});
        QCOMPARE(app.tabs.current()->backend()->path(), dir.filePath("other/b.md"));
        QCOMPARE(app.files.root(), dir.filePath("notes"));
        QCOMPARE(app.warnings, QStringList());
    }

    void filesGoToTheWindowThatWasUsedLast() {
        QProcess daemon;
        daemon.start("dbus-daemon", {"--session", "--nofork", "--print-address"});
        QVERIFY(daemon.waitForReadyRead());
        const QString address = QString::fromUtf8(daemon.readLine()).trimmed(), service = "sh.pluk.MarkdownPreview.test";
        const auto bus = [&](const QString &name) { return QDBusConnection::connectToBus(address, name); };
        const QList<QUrl> wanted{QUrl::fromLocalFile("/tmp/æ 100%.md"), QUrl::fromLocalFile("/tmp/b#1.md")};
        const auto send = [&] {
            auto sent = std::async(std::launch::async, [&] { return OneWindow::handOver(wanted, "token", bus("sender"), service); });
            return QTest::qWaitFor([&] { return sent.wait_for(std::chrono::seconds(0)) == std::future_status::ready; }) && sent.get();
        };
        QVERIFY(!send());

        QList<QUrl> first, second;
        QString token;
        bool free = true;
        OneWindow one([&](const QList<QUrl> &urls, const QString &given) { first = urls; token = given; return free; }, bus("one"), service);
        const auto owner = [&] { return bus("sender").interface()->serviceOwner(service).value(); };
        QTRY_COMPARE(owner(), bus("one").baseService());
        auto two = std::make_unique<OneWindow>([&](const QList<QUrl> &urls, const QString &) { second = urls; return true; }, bus("two"), service);
        QTest::qWait(50);
        QVERIFY(send());
        QCOMPARE(first, wanted);
        QCOMPARE(token, "token");
        QVERIFY(second.isEmpty());
        free = false;
        QVERIFY(!send());
        free = true;

        first.clear();
        two->claim();
        QTRY_COMPARE(owner(), bus("two").baseService());
        QVERIFY(send());
        QCOMPARE(second, wanted);
        QVERIFY(first.isEmpty());
        two.reset();
        QDBusConnection::disconnectFromBus("two");
        QTRY_COMPARE(owner(), bus("one").baseService());
        QVERIFY(send());
        QCOMPARE(first, wanted);
        QDBusConnection::disconnectFromBus("one");
        QDBusConnection::disconnectFromBus("sender");
        daemon.terminate();
        QVERIFY(daemon.waitForFinished());
    }

    void expandsIntoOneViewer() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto *window = app.window;
        auto *page = app.page;
        QVERIFY(write(dir.filePath("red.png"), png({400, 200}, Qt::red)));
        QVERIFY(write(dir.filePath("blue.png"), png({3000, 1500}, Qt::blue)));
        QVERIFY(write(dir.filePath("small.png"), png({130, 40}, Qt::green)));
        QByteArray source = "# Shapes\n\n```mermaid\nflowchart LR\n  A[One] --> B[Two]\n```\n\n![Red](red.png)\n\n![](small.png)\n\n"
                            "[![Blue](blue.png)](other.md)\n\n## Links\n\n| Name | Where |\n| --- | --- |\n| [far](#far) | [other](other.md) |\n\n## Far\n\n";
        for (int i = 0; i < 60; ++i)
            source += "A line of text.\n\n";
        QVERIFY(write(dir.filePath("a.md"), source));
        QVERIFY(write(dir.filePath("other.md"), "# Other\n"));
        window->resize(900, 1100);
        app.backend.open(dir.filePath("a.md"));
        QTRY_VERIFY(page->contentHeight() > 1000);
        const auto viewer = [&]() -> QQuickWindow * {
            for (QWindow *one : QGuiApplication::topLevelWindows())
                if (one->objectName() == "viewer" && one->isVisible())
                    return qobject_cast<QQuickWindow *>(one);
            return nullptr;
        };
        const auto click = [](QQuickWindow *in, const QString &name) {
            auto *button = item(in->contentItem(), name);
            QVERIFY2(button && button->isVisible(), qPrintable(name));
            const QPoint at = button->mapToScene(QPointF(button->width() / 2, button->height() / 2)).toPoint();
            QTest::mouseMove(in, at);
            QTest::mouseClick(in, Qt::LeftButton, {}, at);
        };
        const auto over = [&](const std::function<bool()> &found) {
            for (int y = 4; y < page->height(); y += 6) {
                QTest::mouseMove(window, page->mapToScene(QPointF(page->width() / 2 - 300, y)).toPoint());
                if (found())
                    return true;
            }
            return false;
        };
        const auto overPicture = [&](qreal width) { return over([&] { return page->pointedPicture().value("width").toReal() == width; }); };
        const auto middleOf = [](QQuickWindow *in) {
            const QImage image = in->grabWindow();
            return image.pixelColor(image.width() / 2, image.height() / 2 + 20);
        };
        const auto text = [&](const char *name) { return item(viewer()->contentItem(), name)->property("text").toString(); };
        const auto wheel = [](QQuickWindow *in, const QPoint &at, int angle) {
            QWheelEvent event(at, in->mapToGlobal(at), {}, QPoint(0, angle), Qt::NoButton, {}, Qt::NoScrollPhase, false);
            QCoreApplication::sendEvent(in, &event);
        };

        QVERIFY(!viewer());
        QTRY_VERIFY(over([&] { return !page->figure().isEmpty(); }));
        const qlonglong diagram = page->figure().value("id").toLongLong();
        click(window, "diagramExpand");
        QTRY_VERIFY(viewer());
        QPointer<QQuickWindow> first = viewer();
        QVERIFY(QTest::qWaitForWindowActive(first));
        QCOMPARE(first->transientParent(), window);
        QCOMPARE(first->title(), QString("Shapes — Mermaid diagram"));
        auto *canvas = qobject_cast<PictureCanvas *>(item(first->contentItem(), "canvas"));
        QVERIFY(canvas && canvas->isVisible());
        QTRY_VERIFY(!canvas->drawnSize().isEmpty());
        QCOMPARE(item(first->contentItem(), "viewerPaper")->property("color").value<QColor>(), app.theme.background());
        QCOMPARE(canvas->percent(), 100);
        QCOMPARE(canvas->place().center(), QPointF(canvas->width() / 2, canvas->height() / 2));
        click(first, "viewerCopy");
        QCOMPARE(QGuiApplication::clipboard()->text(), QString("flowchart LR\n  A[One] --> B[Two]"));
        QCOMPARE(item(first->contentItem(), "viewerCopy")->property("glyph").toString(), QString("copied"));
        click(first, "viewerIn");
        QCOMPARE(text("viewerLevel"), QString("125%"));
        QTRY_COMPARE(canvas->drawnSize(), (canvas->place().size() * first->effectiveDevicePixelRatio()).toSize());
        QTest::keyClick(first, Qt::Key_Space);
        QCOMPARE(canvas->percent(), 100);
        const bool sidebar = item(window->contentItem(), "sidebar")->isVisible();
        QTest::keyClick(first, Qt::Key_T);
        QTest::keyClick(first, Qt::Key_T, Qt::ControlModifier);
        QCOMPARE(item(window->contentItem(), "sidebar")->isVisible(), sidebar);
        QCOMPARE(app.tabs.count(), 1);
        const QPoint corner = canvas->mapToScene(canvas->place().topLeft()).toPoint();
        wheel(first, corner, 120);
        QCOMPARE(canvas->percent(), 149);
        QVERIFY((canvas->mapToScene(canvas->place().topLeft()) - corner).manhattanLength() < 2);
        canvas->fit();
        QWheelEvent scroll(corner, first->mapToGlobal(corner), QPoint(0, 8), QPoint(0, 96), Qt::NoButton, {}, Qt::ScrollUpdate, false);
        QCoreApplication::sendEvent(first, &scroll);
        QCOMPARE(canvas->percent(), qRound(100 * std::exp(8 * 2.5 * .01)));
        const QPointF before = canvas->place().topLeft();
        QTest::mousePress(first, Qt::LeftButton, {}, corner);
        QTest::mouseMove(first, corner + QPoint(30, 10));
        QTest::mouseRelease(first, Qt::LeftButton, {}, corner + QPoint(30, 10));
        QCOMPARE(canvas->place().topLeft() - before, QPointF(30, 10));
        for (int i = 0; i < 20; ++i)
            canvas->zoom(1.25);
        QCOMPARE(canvas->percent(), 800);

        page->jumpTo(page->contentTop());
        QTRY_VERIFY(overPicture(400));
        click(window, "pictureExpand");
        QTRY_COMPARE(first->title(), QString("red.png"));
        QCOMPARE(viewer(), first.data());
        QCOMPARE(canvas->percent(), 100);
        QTRY_COMPARE(middleOf(first), QColor(Qt::red));
        click(first, "viewerCopy");
        QCOMPARE(QGuiApplication::clipboard()->image().size(), QSize(400, 200));

        QTest::keyClick(first, Qt::Key_F);
        QTRY_COMPARE(first->visibility(), QWindow::FullScreen);
        QTest::keyClick(first, Qt::Key_Escape);
        QTRY_COMPARE(first->visibility(), QWindow::Windowed);
        first->resize(700, 500);
        QTRY_COMPARE(canvas->width(), 700.);
        QTest::keyClick(first, Qt::Key_Escape);
        QTRY_VERIFY(!first);
        QVERIFY(!viewer());

        QTRY_VERIFY(overPicture(400));
        const QPoint red = page->mapToScene(QPointF(page->pointedPicture().value("x").toReal() + 100,
                                                    page->pointedPicture().value("y").toReal() - page->contentY() + 100)).toPoint();
        QTest::mouseDClick(window, Qt::LeftButton, {}, red);
        QTRY_VERIFY(viewer());
        QCOMPARE(viewer()->size(), QSize(700, 500));
        QVERIFY(!page->hasSelection());
        viewer()->close();
        QTRY_VERIFY(!viewer());

        QTRY_VERIFY(overPicture(130));
        QVERIFY(!item(window->contentItem(), "picturePill")->isVisible());
        QSignalSpy expanded(page, &MarkdownPage::expandRequested);
        page->expandPicture();
        page->expandFigure(diagram);
        QTest::qWait(300);
        QCOMPARE(expanded.count(), 1);
        QCOMPARE(viewer()->title(), QString("Shapes — Mermaid diagram"));
        viewer()->resize(720, 520);
        QTRY_COMPARE(viewer()->width(), 720);
        QVERIFY(QTest::qWaitForWindowActive(viewer()));
        QTest::keyClick(viewer(), Qt::Key_F);
        QTRY_COMPARE(viewer()->visibility(), QWindow::FullScreen);
        QTest::keyClick(viewer(), Qt::Key_Q);
        QTRY_VERIFY(!viewer());
        page->expandFigure(diagram);
        QTRY_VERIFY(viewer());
        QCOMPARE(viewer()->size(), QSize(720, 520));
        viewer()->close();
        QTRY_VERIFY(!viewer());
        expanded.clear();
        QTRY_VERIFY(overPicture(130));
        page->expandPicture();
        page->setVisible(false);
        page->setVisible(true);
        QTest::qWait(300);
        QCOMPARE(expanded.count(), 0);
        QTRY_VERIFY(over([&] { return page->pointedPicture().value("width").toReal() > 400; }));
        click(window, "pictureExpand");
        QTRY_VERIFY(viewer());
        QVERIFY(QTest::qWaitForWindowActive(viewer()));
        QCOMPARE(viewer()->title(), QString("blue.png"));
        canvas = qobject_cast<PictureCanvas *>(item(viewer()->contentItem(), "canvas"));
        QTRY_COMPARE(canvas->place().width(), canvas->width() - 48);
        QTRY_COMPARE(middleOf(viewer()), QColor(Qt::blue));
        QCOMPARE(app.backend.name(), QString("a.md"));

        const qreal unzoomed = page->contentHeight();
        page->setZoom(1.2);
        QTRY_VERIFY(page->contentHeight() > unzoomed);
        QTRY_VERIFY(page->goToHeading("links") && page->contentY() > page->contentTop());
        QTRY_VERIFY(over([&] { return !page->table().isEmpty(); }));
        click(window, "tableExpand");
        QTRY_COMPARE(viewer()->title(), QString("Links"));
        auto *alone = qobject_cast<MarkdownPage *>(item(viewer()->contentItem(), "tablePage"));
        QVERIFY(alone && alone->isVisible() && !canvas->isVisible());
        QTRY_VERIFY(alone->contentHeight() > 40);
        QCOMPARE(alone->zoom(), 1.2);
        click(viewer(), "viewerIn");
        QVERIFY(alone->zoom() > 1.3);
        QCOMPARE(page->zoom(), 1.2);
        QTest::keyClick(viewer(), Qt::Key_0);
        QCOMPARE(alone->zoom(), 1.2);
        click(viewer(), "viewerCopy");
        QCOMPARE(QGuiApplication::clipboard()->text().trimmed(), QString("| Name | Where |\n| --- | --- |\n| [far](#far) | [other](other.md) |"));
        const auto follow = [&](Qt::KeyboardModifiers keys, int from, int to) {
            for (int y = 20; y < 160; y += 6)
                for (int x = from; x < to; x += 8) {
                    QTest::mouseMove(viewer(), alone->mapToScene(QPointF(x, y)).toPoint());
                    if (alone->cursor().shape() == Qt::PointingHandCursor) {
                        QTest::mouseClick(viewer(), Qt::LeftButton, keys, alone->mapToScene(QPointF(x, y)).toPoint());
                        return true;
                    }
                }
            return false;
        };
        const qreal place = page->contentY();
        QVERIFY(QTest::qWaitFor([&] { return follow(Qt::ControlModifier, 0, 700); }));
        QTRY_VERIFY(page->contentY() > place + 40);
        QVERIFY(viewer());
        QCOMPARE(app.tabs.count(), 1);
        QVERIFY(QTest::qWaitFor([&] { return follow({}, 100, 700); }));
        QTRY_VERIFY(!viewer());
        QVERIFY(write(dir.filePath("top.md"), "| [Top](#) |\n| --- |\n| c |\n\n" + QByteArray("A line of text.\n\n").repeated(80)));
        app.backend.open(dir.filePath("top.md"));
        QTRY_VERIFY(page->contentHeight() > 1500);
        QTRY_VERIFY([&] {
            for (int y = 60; y < 100 && page->table().isEmpty(); y += 5)
                QTest::mouseMove(window, page->mapToScene(QPointF(80, y)).toPoint());
            return !page->table().isEmpty();
        }());
        page->expandTable(page->table().value("id").toLongLong());
        QTRY_VERIFY(viewer());
        alone = qobject_cast<MarkdownPage *>(item(viewer()->contentItem(), "tablePage"));
        page->jumpTo(page->contentTop() + 500);
        QCOMPARE(page->contentY(), page->contentTop() + 500);
        QVERIFY(QTest::qWaitFor([&] { return follow({}, 0, 700); }));
        QTRY_VERIFY(!viewer());
        QTRY_COMPARE(page->contentY(), page->contentTop());
        app.backend.open(dir.filePath("a.md"));
        QCOMPARE(app.warnings, QStringList());
    }

    void viewerPlaysPictures() {
        Expanded item;
        item.picture = std::make_shared<PictureReader>(QString(), QByteArray::fromBase64(
            "R0lGODlhAgACAIAAAP8AAAAA/yH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAAACwAAAAAAgACAAACAoRRACH5BAAKAAAALAAAAAACAAIAAAICjF8AOw=="));
        item.size = item.picture->size();
        QCOMPARE(item.size, QSize(2, 2));
        QQuickWindow window;
        window.resize(200, 200);
        PictureCanvas canvas(window.contentItem());
        canvas.setSize({200, 200});
        window.show();
        QVERIFY(QTest::qWaitForWindowExposed(&window));
        canvas.show(item);
        QTRY_COMPARE(canvas.drawnFrame(), 1);
        QTRY_COMPARE(canvas.drawnFrame(), 0);
        QTRY_COMPARE(canvas.drawnFrame(), 1);
        canvas.setVisible(false);
        QTest::qWait(250);
        const int still = canvas.drawnFrame();
        QTest::qWait(150);
        QCOMPARE(canvas.drawnFrame(), still);

        item.picture = std::make_shared<PictureReader>(QString(), QByteArray::fromBase64(
            "R0lGODlhPAA8APAAAP8AAAAAACH5BAAUAAAALAAAAAA8ADwAAAJAhI+py+0Po5y02ouz3rz7D4biSJbmiabqyrbuC8fyTNf2jef6zvf+DwwKh8Si8YhMKpfMpvMJjUqn1Kr1ihUVAAAh+QQAFAAAACwAAAAAPAA8AIAAAP8AAAACQISPqcvtD6OctNqLs968+w+G4kiW5omm6sq27gvH8kzX9o3n+s73/g8MCofEovGITCqXzKbzCY1Kp9Sq9YoVFQAAOw=="));
        item.size = item.picture->size();
        canvas.setVisible(true);
        canvas.show(item);
        const auto middle = [&] { return window.grabWindow().pixelColor(100, 100); };
        QTRY_COMPARE(middle(), QColor(Qt::red));
        QTRY_COMPARE(middle(), QColor(Qt::blue));
        QTest::qWait(500);
        QCOMPARE(canvas.drawnFrame(), 1);
        QCOMPARE(middle(), QColor(Qt::blue));
        canvas.zoom(2);
        QTest::qWait(300);
        QCOMPARE(middle(), QColor(Qt::blue));
    }

    void tabsHoldTheirDocuments() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto &tabs = app.tabs;
        auto *window = app.window;
        for (const auto key : {Qt::Key_PageDown, Qt::Key_PageUp, Qt::Key_Space})
            QTest::keyClick(window, key);
        const auto both = Qt::ControlModifier | Qt::ShiftModifier;
        const auto part = [&](const QString &name) { return item(window->contentItem(), name); };
        const auto read = [&](const QString &name) { QFile file(dir.filePath(name)); return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray("?"); };
        QByteArray tall = "# Tall\n\n[b](b.md#place)\n\n";
        for (int i = 0; i < 200; ++i)
            tall += "word line\n\n";
        for (int i = 0; i < 100; ++i)
            tall += "## Part\n\ntext\n\n";
        QVERIFY(write(dir.filePath("a.md"), tall) && write(dir.filePath("b.md"), "Bee word\n") && write(dir.filePath("c.md"), "Sea\n"));

        tabs.open(dir.filePath("a.md"));
        auto *first = app.page;
        QTRY_VERIFY(first->contentHeight() > 2000);
        QVERIFY(!part("tabs")->isVisible());
        const qreal alone = first->height();
        first->setZoom(1.2);
        first->jumpTo(600);
        const qreal place = first->contentY();
        QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
        for (const char letter : QByteArray("word"))
            QTest::keyClick(window, letter);
        QCOMPARE(first->findTotal(), 200);
        first->jumpTo(place);

        QTest::keyClick(window, Qt::Key_T, Qt::ControlModifier);
        QCOMPARE(tabs.count(), 2);
        QCOMPARE(tabs.currentIndex(), 1);
        QVERIFY(part("tabs")->isVisible() && part("empty")->isVisible() && !first->isVisible() && !part("findBar")->isVisible());
        QTest::keyClick(window, Qt::Key_O);
        QCOMPARE(QFileInfo(app.picker.folder), QFileInfo(dir.path()));
        emit app.picker.openSelected(QUrl::fromLocalFile(dir.filePath("b.md")));
        auto *second = tabs.current()->page();
        QVERIFY(second != first && second->isVisible() && second->hasActiveFocus());
        QCOMPARE(second->zoom(), 1.2);
        QTRY_VERIFY(second->contentHeight() > 0 && second->markdown() == "Bee word\n");
        QCOMPARE(second->height(), alone - part("tabs")->height());

        QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        QTest::keyClick(window, 'x');
        QCOMPARE(second->markdown(), QByteArray("xBee word\n"));
        QVERIFY(tabs.data(tabs.index(1), Tabs::Unsaved).toBool() && !tabs.data(tabs.index(0), Tabs::Unsaved).toBool());

        QTest::keyClick(window, Qt::Key_Tab, Qt::ControlModifier);
        QCOMPARE(tabs.currentIndex(), 0);
        QVERIFY(first->isVisible() && !second->isVisible() && first->hasActiveFocus() && !first->editing());
        QCOMPARE(first->contentY(), place);
        QVERIFY(part("findBar")->isVisible());
        QCOMPARE(part("findField")->property("text").toString(), QString("word"));
        QCOMPARE(first->findTotal(), 200);
        first->goToHeadingAt(60);
        for (int i = 0; i < 2; ++i) {
            QTest::keyClick(window, Qt::Key_B, both);
            QTRY_COMPARE(part("outline")->property("count").toInt(), 101);
            QTRY_VERIFY(qAbs(part("outline")->property("contentY").toReal() + part("outline")->height() / 2 - 60 * 28) < 60);
            QTest::keyClick(window, Qt::Key_B, both);
            QVERIFY(first->hasActiveFocus());
        }
        first->jumpTo(place);
        QTest::keyClick(window, Qt::Key_Tab, both);
        QCOMPARE(tabs.currentIndex(), 1);
        QVERIFY(second->editing() && second->hasActiveFocus() && !part("findBar")->isVisible());
        QTest::keyClick(window, Qt::Key_Z, Qt::ControlModifier);
        QCOMPARE(second->markdown(), QByteArray("Bee word\n"));
        QTest::keyClick(window, 'y');
        QTest::keyClick(window, Qt::Key_1, Qt::AltModifier);
        QCOMPARE(tabs.currentIndex(), 0);

        QVERIFY(write(dir.filePath("b.md"), "Other\n"));
        QTRY_VERIFY(tabs.at(1)->backend()->changedOnDisk());
        QCOMPARE(second->markdown(), QByteArray("yBee word\n"));
        tabs.open(dir.filePath("b.md"));
        QCOMPARE(tabs.count(), 2);
        QCOMPARE(tabs.currentIndex(), 1);

        auto *leaving = window->findChild<QObject *>("leaving");
        QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
        QTRY_VERIFY(leaving->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Tab, Qt::ControlModifier);
        QTest::keyClick(window, Qt::Key_T, Qt::ControlModifier);
        QCOMPARE(tabs.count(), 2);
        QCOMPARE(tabs.currentIndex(), 1);
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!leaving->property("visible").toBool());
        QCOMPARE(second->markdown(), QByteArray("yBee word\n"));

        tabs.open(dir.filePath("c.md"), {}, true);
        QCOMPARE(tabs.count(), 3);
        QCOMPARE(tabs.currentIndex(), 1);
        QCOMPARE(tabs.data(tabs.index(2), Tabs::Name).toString(), QString("c.md"));
        QTest::keyClick(window, Qt::Key_9, Qt::AltModifier);
        QCOMPARE(tabs.currentIndex(), 2);
        QTest::keyClick(window, Qt::Key_W, Qt::ControlModifier);
        QCOMPARE(tabs.count(), 2);
        QCOMPARE(tabs.currentIndex(), 1);
        QTest::keyClick(window, Qt::Key_T, both);
        QCOMPARE(tabs.count(), 3);
        QCOMPARE(tabs.current()->backend()->name(), QString("c.md"));

        QTRY_COMPARE(part("tabList")->property("count").toInt(), 3);
        QTest::qWait(50);
        const auto middleOf = [&](int index) {
            QQuickItem *cell = nullptr;
            QMetaObject::invokeMethod(part("tabList"), "itemAtIndex", Q_RETURN_ARG(QQuickItem *, cell), Q_ARG(int, index));
            return cell ? cell->mapToScene(QPointF(cell->width() / 2, cell->height() / 2)).toPoint() : QPoint();
        };
        QTest::mousePress(window, Qt::LeftButton, {}, middleOf(2));
        QTest::mouseMove(window, middleOf(1));
        QTest::mouseMove(window, middleOf(0) - QPoint(20, 0));
        QTest::mouseMove(window, middleOf(0) - QPoint(22, 0));
        QTest::mouseRelease(window, Qt::LeftButton, {}, middleOf(0) - QPoint(22, 0));
        QCOMPARE(tabs.at(0)->backend()->name(), QString("c.md"));
        QCOMPARE(tabs.currentIndex(), 0);
        QTest::qWait(50);
        QTest::mouseClick(window, Qt::MiddleButton, {}, middleOf(0));
        QCOMPARE(tabs.count(), 2);
        QCOMPARE(tabs.current()->page(), second);
        QVERIFY2(app.warnings.isEmpty(), qPrintable(app.warnings.join('\n')));
        QCOMPARE(read("b.md"), QByteArray("Other\n"));
    }

    void manyTabsScroll_data() {
        QTest::addColumn<Qt::LayoutDirection>("direction");
        QTest::newRow("left to right") << Qt::LeftToRight;
        QTest::newRow("right to left") << Qt::RightToLeft;
    }

    void manyTabsScroll() {
        QFETCH(Qt::LayoutDirection, direction);
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QGuiApplication::setLayoutDirection(direction);
        const auto back = qScopeGuard([] { QGuiApplication::setLayoutDirection(Qt::LeftToRight); });
        QList<QUrl> urls;
        for (int i = 0; i < 20; ++i) {
            const QString path = dir.filePath(QString("chapter %1.md").arg(i));
            QVERIFY(write(path, "x"));
            urls << QUrl::fromLocalFile(path);
        }
        app.tabs.openUrls(urls);
        auto *list = item(app.window->contentItem(), "tabList");
        const auto shows = [&](int index) {
            QQuickItem *cell = nullptr;
            QMetaObject::invokeMethod(list, "itemAtIndex", Q_RETURN_ARG(QQuickItem *, cell), Q_ARG(int, index));
            const qreal x = cell ? cell->mapToItem(list, QPointF()).x() : -1;
            return cell && x >= -1 && x + cell->width() <= list->width() + 1;
        };
        const bool mirrored = direction == Qt::RightToLeft;
        QTRY_VERIFY(shows(0) && !shows(19));
        const auto turn = [&](int by) { turnWheel(app.window, QPointF(mirrored ? 100 : list->width() - 100, 15), by); };
        for (int i = 0; i < 60; ++i)
            turn(-120);
        QTRY_VERIFY(shows(19) && !shows(0));
        for (int i = 0; i < 60; ++i)
            turn(120);
        QTRY_VERIFY(shows(0));
        app.tabs.step(-1);
        QCOMPARE(app.tabs.currentIndex(), 19);
        QTRY_VERIFY(shows(19));
        QCOMPARE(app.warnings, QStringList());
    }

    void linksOpenInTabs() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QVERIFY(write(dir.filePath("a.md"), "[link](b.md)\n") && write(dir.filePath("b.md"), "Bee\n"));
        app.tabs.open(dir.filePath("a.md"));
        QTRY_VERIFY(app.page->contentHeight() > 0);
        QPoint link;
        QTRY_VERIFY([&] {
            for (int y = 4; y < 120; y += 4)
                for (int x = 0; x < app.page->width(); x += 10) {
                    link = app.page->mapToScene(QPointF(x, y)).toPoint();
                    QTest::mouseMove(app.window, link);
                    if (app.page->cursor().shape() == Qt::PointingHandCursor)
                        return true;
                }
            return false;
        }());
        QTest::mouseClick(app.window, Qt::MiddleButton, {}, link);
        QCOMPARE(app.tabs.count(), 2);
        QCOMPARE(app.tabs.currentIndex(), 0);
        app.tabs.close(1);
        QCOMPARE(app.tabs.count(), 1);
        QTest::qWait(300);
        QTest::mouseClick(app.window, Qt::LeftButton, Qt::ControlModifier, link);
        QCOMPARE(app.tabs.count(), 2);
        QCOMPARE(app.tabs.currentIndex(), 0);
        app.tabs.close(1);
        QTest::qWait(600);
        QTest::mouseClick(app.window, Qt::LeftButton, {}, link);
        QCOMPARE(app.tabs.count(), 1);
        QCOMPARE(app.backend.name(), QString("b.md"));
        QCOMPARE(app.warnings, QStringList());
    }

    void newTabsFollowHowAFileIsOpened() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto &tabs = app.tabs;
        auto *window = app.window;
        QByteArray tall;
        for (int i = 0; i < 60; ++i)
            tall += "## Part " + QByteArray::number(i) + "\n\ntext\n\n";
        QVERIFY(QDir(dir.path()).mkdir("sub"));
        QVERIFY(write(dir.filePath("a.md"), tall) && write(dir.filePath("b.md"), tall) && write(dir.filePath("c.md"), "Sea\n") && write(dir.filePath("d.md"), "Dee\n"));
        const auto names = [&] {
            QStringList found;
            for (int i = 0; i < tabs.count(); ++i)
                found << tabs.at(i)->backend()->name();
            return found.join(' ');
        };
        const auto now = [&] { return tabs.current()->backend()->name(); };
        const auto click = [&](const QString &name, Qt::MouseButton button = Qt::LeftButton, bool twice = false) {
            QQuickItem *found = nullptr;
            const auto row = [&] {
                const auto *rows = item(window->contentItem(), "files")->property("contentItem").value<QQuickItem *>();
                for (QQuickItem *child : rows->childItems())
                    if (child->property("title").toString() == name && child->isVisible())
                        found = child;
                return found != nullptr;
            };
            QTRY_VERIFY_WITH_TIMEOUT(row(), 3000);
            const QPoint at = found->mapToScene(QPointF(found->width() / 2, found->height() / 2)).toPoint();
            QTest::qWait(QGuiApplication::styleHints()->mouseDoubleClickInterval() + 20);
            QTest::mouseClick(window, button, {}, at);
            if (twice)
                QTest::mouseDClick(window, button, {}, at);
        };

        emit app.picker.openSelected(QUrl::fromLocalFile(dir.filePath("a.md")));
        QCOMPARE(names(), QString("a.md"));
        QTest::keyClick(window, Qt::Key_E, Qt::ControlModifier | Qt::ShiftModifier);
        QTRY_VERIFY(app.page->contentHeight() > 2000);
        app.page->jumpTo(900);
        click("b.md");
        QCOMPARE(names(), QString("b.md"));
        click("a.md");
        QCOMPARE(names(), QString("a.md"));

        QTRY_VERIFY(app.page->contentHeight() > 2000);
        app.page->jumpTo(900);
        const qreal place = app.page->contentY();
        click("b.md", Qt::LeftButton, true);
        QCOMPARE(names(), QString("a.md b.md"));
        QCOMPARE(now(), QString("b.md"));
        click("b.md", Qt::LeftButton, true);
        QCOMPARE(tabs.count(), 2);
        tabs.activate(0);
        QTRY_COMPARE(tabs.current()->page()->contentY(), place);
        tabs.activate(1);
        tabs.open(dir.filePath("d.md"));
        tabs.open(dir.filePath("b.md"), {}, true);
        tabs.keep(dir.filePath("d.md"));
        QCOMPARE(names(), QString("a.md d.md b.md"));
        tabs.open(dir.filePath("none.md"));
        tabs.keep(dir.filePath("none.md"));
        QCOMPARE(tabs.count(), 3);
        tabs.close(1);
        QCOMPARE(names(), QString("a.md b.md"));
        tabs.activate(0);
        QSignalSpy reads(tabs.current()->backend(), &Backend::opened);
        tabs.openInFront(dir.filePath("a.md"));
        tabs.open(dir.filePath("a.md"));
        QCOMPARE(reads.count(), 0);
        QVERIFY(write(dir.filePath("gone.md"), "Gone\n"));
        tabs.open(dir.filePath("gone.md"), {}, true);
        QVERIFY(QFile::remove(dir.filePath("gone.md")));
        tabs.openInFront(dir.filePath("gone.md"));
        QVERIFY(tabs.current()->backend()->path() == dir.filePath("gone.md") && tabs.current()->backend()->error().isEmpty());
        tabs.close(tabs.currentIndex());
        tabs.add();
        const int count = tabs.count();
        tabs.open(dir.filePath("d.md"), {}, true);
        QCOMPARE(tabs.count(), count);
        QCOMPARE(tabs.current()->backend()->path(), dir.filePath("d.md"));
        Tabs missing;
        missing.openUrls({QUrl::fromLocalFile(dir.filePath("none.md")), QUrl::fromLocalFile(dir.filePath("a.md")), QUrl::fromLocalFile(dir.filePath("b.md"))});
        QCOMPARE(missing.count(), 2);
        QCOMPARE(missing.at(0)->backend()->path(), dir.filePath("a.md"));
        QVERIFY(missing.current() == missing.at(0) && !missing.current()->backend()->error().isEmpty());
        tabs.close(tabs.currentIndex());
        tabs.activate(0);

        click("c.md", Qt::RightButton);
        auto *menu = window->findChild<QObject *>("fileMenu");
        QVERIFY(menu);
        QTRY_VERIFY(menu->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Return);
        QTRY_COMPARE(names(), QString("a.md c.md b.md"));
        QCOMPARE(now(), QString("c.md"));
        click("sub", Qt::RightButton);
        QTest::qWait(50);
        QVERIFY(!menu->property("visible").toBool());

        tabs.current()->page()->setEditing(true);
        QTest::keyClick(window, Qt::Key_Escape);
        tabs.current()->backend()->typed();
        click("d.md");
        QCOMPARE(names(), QString("a.md c.md d.md b.md"));
        QCOMPARE(now(), QString("d.md"));
        QVERIFY(tabs.at(1)->backend()->unsaved() && !tabs.at(1)->backend()->leaving());
        click("a.md");
        QCOMPARE(tabs.count(), 4);
        QCOMPARE(now(), QString("a.md"));

        QVERIFY(write(dir.filePath("e.md"), "E\n") && write(dir.filePath("f.md"), "F\n"));
        tabs.openUrls({QUrl::fromLocalFile(dir.filePath("e.md")), QUrl::fromLocalFile(dir.filePath("none.md")), QUrl::fromLocalFile(dir.filePath("f.md"))});
        QCOMPARE(names(), QString("a.md e.md f.md c.md d.md b.md"));
        QCOMPARE(now(), QString("e.md"));
        QVERIFY(tabs.current()->backend()->error().contains("none.md"));
        tabs.add();
        tabs.openUrls({QUrl::fromLocalFile(dir.filePath("f.md"))});
        QCOMPARE(tabs.count(), 6);
        QCOMPARE(now(), QString("f.md"));
        QCOMPARE(app.warnings, QStringList());
    }

    void aLinkFindsItsHeadingInATabNotShownYet() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        QByteArray tall = "# Top\n\n";
        for (int i = 0; i < 100; ++i)
            tall += "text\n\n";
        QVERIFY(write(dir.filePath("a.md"), "A\n") && write(dir.filePath("b.md"), tall + "## Place\n\n" + tall));
        app.tabs.open(dir.filePath("a.md"));
        app.tabs.open(dir.filePath("b.md"), {}, true);
        app.tabs.open(dir.filePath("b.md"), "place");
        QCOMPARE(app.tabs.currentIndex(), 1);
        QTRY_VERIFY(app.tabs.current()->page()->contentY() > 1000);
    }

    void closingAsksForEachUnsavedTab() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto &tabs = app.tabs;
        const auto read = [&](const QString &name) { QFile file(dir.filePath(name)); return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray("?"); };
        for (const char *name : {"a.md", "b.md", "c.md"}) {
            QVERIFY(write(dir.filePath(name), name));
            tabs.open(dir.filePath(name), {}, tabs.count() > 1 || !app.backend.path().isEmpty());
            if (tabs.count() > 1)
                tabs.activate(tabs.currentIndex() + 1);
            auto *page = tabs.current()->page();
            QTRY_VERIFY(page->contentHeight() > 0);
            QTest::keyClick(app.window, Qt::Key_E, Qt::ControlModifier);
            QTest::keyClick(app.window, Qt::Key_Home, Qt::ControlModifier);
            QTest::keyClick(app.window, 'x');
            QCOMPARE(page->markdown(), QByteArray("x") + name);
        }
        QCOMPARE(tabs.count(), 3);
        auto *leaving = app.window->findChild<QObject *>("leaving");
        const auto asksAbout = [&](const char *name) {
            return leaving->property("opened").toBool() && leaving->property("title").toString().contains(name);
        };
        const auto answer = [&](const char *name) {
            auto *button = leaving->findChild<QQuickItem *>(name);
            QVERIFY(button);
            QTRY_VERIFY(button->hasActiveFocus() || button->objectName() != "askYes");
            QTest::mouseClick(app.window, Qt::LeftButton, {}, button->mapToScene(QPointF(button->width() / 2, button->height() / 2)).toPoint());
        };

        app.window->close();
        QTRY_VERIFY(asksAbout("a.md"));
        answer("askOther");
        QTRY_VERIFY(asksAbout("b.md"));
        QTest::qWait(300);
        QTest::keyClick(app.window, Qt::Key_Escape);
        QTRY_VERIFY(!leaving->property("visible").toBool());
        QVERIFY(app.window->isVisible());
        QCOMPARE(tabs.count(), 3);
        for (int i = 0; i < 3; ++i) {
            QVERIFY(tabs.at(i)->backend()->unsaved() && !tabs.at(i)->backend()->leaving());
            QVERIFY(tabs.at(i)->page()->markdown().startsWith('x'));
        }

        app.window->close();
        QTRY_VERIFY(asksAbout("a.md"));
        answer("askYes");
        QTRY_VERIFY(asksAbout("b.md"));
        QTest::qWait(300);
        answer("askOther");
        QTRY_VERIFY(asksAbout("c.md"));
        QTest::qWait(300);
        answer("askYes");
        QTRY_VERIFY(!app.window->isVisible());
        QCOMPARE(read("a.md"), QByteArray("xa.md"));
        QCOMPARE(read("b.md"), QByteArray("b.md"));
        QCOMPARE(read("c.md"), QByteArray("xc.md"));
        QCOMPARE(app.warnings, QStringList());
    }

    void sameNamesShowTheirFolders() {
        QTemporaryDir dir;
        QList<QUrl> urls;
        for (const char *name : {"one/x/README.md", "two/x/README.md", "two/y/README.md", "two/y/other.md"}) {
            QVERIFY(QDir(dir.path()).mkpath(QFileInfo(name).path()) && write(dir.filePath(name), "# x"));
            urls << QUrl::fromLocalFile(dir.filePath(name));
        }
        Tabs tabs;
        tabs.openUrls(urls);
        const auto folders = [&] {
            QStringList found;
            for (int i = 0; i < tabs.count(); ++i)
                found << tabs.data(tabs.index(i), Tabs::Folder).toString();
            return found;
        };
        QCOMPARE(folders(), QStringList({"one/x", "two/x", "two/y", ""}));
        tabs.close(0);
        QCOMPARE(folders(), QStringList({"x", "y", ""}));
        tabs.close(0);
        QCOMPARE(folders(), QStringList({"", ""}));
        tabs.reopen();
        tabs.reopen();
        QCOMPARE(folders(), QStringList({"one/x", "two/x", "two/y", ""}));
        QCOMPARE(tabs.currentIndex(), 0);
        QVERIFY(QFile::remove(dir.filePath("one/x/README.md")));
        tabs.close(0);
        tabs.reopen();
        QCOMPARE(tabs.count(), 3);
        QVERIFY(tabs.current()->backend()->error().contains("README.md"));
    }

    void windowLoadsAndAnswersTheKeyboard() {
        QTemporaryDir dir;
        App app(dir.path());
        QVERIFY(app.window && app.page);
        auto &translator = app.translator;
        auto &theme = app.theme;
        auto &backend = app.backend;
        auto &files = app.files;
        auto &warnings = app.warnings;
        auto *window = app.window;
        auto *page = app.page;
        QVERIFY(!page->isVisible());

        QByteArray markdown = "# First\n\n- [x] done\n- [ ] open\n\n[go](#last)\n\n";
        for (int i = 0; i < 300; ++i)
            markdown += "A line of text.\n\n";
        markdown += "<a id=\"Mark\"></a>\n## Last\n\nThe end.\n";
        QVERIFY(write(dir.filePath("a.md"), markdown));
        backend.open(dir.filePath("a.md"));
        QVERIFY(page->isVisible());
        QTRY_VERIFY(page->contentHeight() > 4000);
        auto drawn = [&] {
            const QImage image = window->grabWindow();
            for (int y = 0; y < image.height(); ++y)
                for (int x = 0; x < image.width() - 40; ++x)
                    if (qAbs(qGray(image.pixel(x, y)) - qGray(theme.background().rgb())) > 100)
                        return true;
            return false;
        };
        QTRY_VERIFY(drawn());

        const qreal top = page->contentY();
        QTest::keyClick(window, Qt::Key_Space);
        QTRY_VERIFY(page->contentY() > top + 300);
        auto *bar = window->findChild<QQuickItem *>("scrollBar");
        QVERIFY(bar);
        QTRY_VERIFY(bar->opacity() > .9);
        QTRY_COMPARE(bar->opacity(), 0.);

        auto *track = item(bar, "scrollTrack");
        QVERIFY(track);
        QCOMPARE(track->width(), 3.);
        QTest::mouseMove(window, QPoint(window->width() - 12, 200));
        QTRY_COMPARE(track->width(), 8.);
        QTest::mouseMove(window, QPoint(window->width() / 2, 200));
        QTRY_COMPARE(track->width(), 3.);

        const auto fingers = [&](const QPointF &at, Qt::ScrollPhase phase, int y) {
            QWheelEvent event(at, window->mapToGlobal(at), QPoint(0, y), QPoint(0, y * 12),
                              Qt::NoButton, Qt::NoModifier, phase, false, Qt::MouseEventSynthesizedBySystem);
            QCoreApplication::sendEvent(window, &event);
        };
        const QPointF overPage(300, 300), overList(100, 300);
        const qreal from = page->contentY();
        fingers(overPage, Qt::ScrollBegin, 0);
        for (int i = 0; i < 10; ++i)
            fingers(overPage, Qt::ScrollUpdate, -4);
        QCOMPARE(page->contentY(), from + 120);
        fingers(overPage, Qt::ScrollEnd, 0);
        QVERIFY(!page->moving());
        turnWheel(window, overPage, -120);
        QCOMPARE(page->contentY(), from + 120 + 3 * 15 * 1.6);
        page->setZoom(1.1);
        QTest::qWait(200);
        const qreal zoomed = page->contentY();
        turnWheel(window, overPage, -120);
        QCOMPARE(page->contentY(), zoomed + 3 * 26);
        page->setZoom(1);
        QTest::qWait(200);

        QTest::keyClick(window, Qt::Key_End);
        QTRY_VERIFY(!page->moving() && page->contentY() > 4000);
        QTRY_COMPARE(page->contentY(), page->contentTop() + page->contentHeight() - page->height());
        QTest::keyClick(window, Qt::Key_Home);
        QTRY_VERIFY(!page->moving());
        QCOMPARE(page->contentY(), page->contentTop());
        QVERIFY(page->goToHeading("last"));
        QVERIFY(page->contentY() > 4000);
        const qreal last = page->contentY();
        QVERIFY(page->goToHeading("top"));
        QVERIFY(page->goToHeading("Mark"));
        QCOMPARE(page->contentY(), last);
        QVERIFY(!page->goToHeading("nowhere"));

        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        QVERIFY(page->hasSelection());

        QTest::keyClick(window, Qt::Key_Home, Qt::ControlModifier);
        QTRY_VERIFY(!page->moving());
        auto *findBar = window->findChild<QQuickItem *>("find");
        auto *field = window->findChild<QQuickItem *>("findField");
        QVERIFY(findBar && field);
        const auto type = [&](const char *text) {
            for (; *text; ++text)
                QTest::keyClick(window, *text);
        };
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, QPoint(200, 400));
        QTest::keyClick(window, Qt::Key_Slash);
        QVERIFY(findBar->property("active").toBool());
        QCOMPARE(field->property("text").toString(), QString());
        type("open");
        QCOMPARE(field->property("text").toString(), QString("open"));
        QCOMPARE(page->findTotal(), 1);
        QTest::keyClick(window, Qt::Key_A, Qt::ControlModifier);
        type("a line of");
        QCOMPARE(page->findTotal(), 300);
        QCOMPARE(page->findIndex(), 1);
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(page->findIndex(), 2);
        QTest::keyClick(window, Qt::Key_Return, Qt::ShiftModifier);
        QTest::keyClick(window, Qt::Key_Return, Qt::ShiftModifier);
        QCOMPARE(page->findIndex(), 300);
        QVERIFY(page->contentY() > 4000);
        page->forceActiveFocus();
        QTest::keyClick(window, Qt::Key_N);
        QCOMPARE(page->findIndex(), 1);
        auto *matches = window->findChild<QQuickItem *>("findBar");
        QVERIFY(matches->isVisible());
        QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
        type("ine of");
        QCOMPARE(page->findTotal(), 300);
        findBar->setProperty("wordStart", true);
        QCOMPARE(page->findTotal(), 0);
        findBar->setProperty("wordStart", false);
        QCOMPARE(page->findTotal(), 300);
        QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
        type("zzz");
        QCOMPARE(page->findTotal(), 0);
        QTest::keyClick(window, Qt::Key_Escape);
        QVERIFY(!findBar->property("active").toBool());
        QVERIFY(!matches->isVisible());
        QVERIFY(page->hasActiveFocus());
        QVERIFY(page->goToHeading("last"));

        const qreal place = page->contentY();
        QVERIFY(write(dir.filePath("a.md"), markdown + "\nOne more.\n"));
        QTest::qWait(300);
        QVERIFY(qAbs(page->contentY() - place) < 200);

        auto *sidebar = window->findChild<QQuickItem *>("sidebar");
        QVERIFY(sidebar && !sidebar->isVisible());
        const qreal wide = page->width();
        QTest::keyClick(window, Qt::Key_T);
        QVERIFY(sidebar->isVisible());
        QCOMPARE(page->width(), wide - sidebar->width());
        QCOMPARE(page->headings().size(), 2);
        QCOMPARE(page->headings()[1].toMap()["title"].toString(), QString("Last"));
        QCOMPARE(page->headings()[1].toMap()["level"].toInt(), 1);
        page->jumpTo(page->contentTop());
        QTRY_COMPARE(page->heading(), 0);
        QTest::keyClick(window, Qt::Key_Down);
        QCOMPARE(page->contentY(), page->contentTop());
        QTest::keyClick(window, Qt::Key_Return);
        QVERIFY(page->contentY() > 4000);
        QCOMPARE(page->heading(), 1);
        QTest::qWait(200);
        QCOMPARE(page->heading(), 1);

        QVERIFY(write(dir.filePath("b.md"), "# Other"));
        for (int i = 0; i < 150; ++i)
            QVERIFY(write(dir.filePath(QString("z%1.md").arg(i)), "# Z"));
        QTest::keyClick(window, Qt::Key_F);
        QCOMPARE(files.currentRow(), 0);

        QQuickItem *list = nullptr;
        for (auto *item : window->findChildren<QQuickItem *>("files"))
            list = item;
        QVERIFY(list);
        const auto at = [&] { return list->property("contentY").toReal(); };
        QTRY_VERIFY(list->property("contentHeight").toReal() > 4000 && list->height() > 100);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        QTest::qWait(50);
        const qreal listTop = at(), pageRests = page->contentY();
        fingers(overList, Qt::ScrollBegin, 0);
        for (int i = 0; i < 5; ++i)
            fingers(overList, Qt::ScrollUpdate, -4);
        QCOMPARE(at(), listTop + 60);
        fingers(overList, Qt::ScrollEnd, 0);
        QTest::qWait(100);
        QCOMPARE(at(), listTop + 60);
        turnWheel(window, overList, -120);
        QCOMPARE(at(), listTop + 60 + 3 * 13 * 1.6);
        QCOMPARE(page->contentY(), pageRests);
        QTest::keyClick(window, Qt::Key_J);
        QTest::keyClick(window, Qt::Key_Return);
        QCOMPARE(backend.name(), QString("b.md"));
        QCOMPARE(files.currentRow(), 1);
        QTRY_COMPARE(page->headings().size(), 1);
        QTest::keyClick(window, Qt::Key_F);
        QVERIFY(!sidebar->isVisible());
        QVERIFY(page->hasActiveFocus());
        QCOMPARE(page->width(), wide);

        const auto click = [&](const char *name) {
            auto *button = window->findChild<QQuickItem *>(name);
            QVERIFY(button && button->isVisible());
            QTest::mouseClick(window, Qt::LeftButton, {}, button->mapToScene(QPointF(button->width() / 2, button->height() / 2)).toPoint());
        };
        QCOMPARE(window->findChild<QQuickItem *>("fileName")->property("text").toString(), QString("b.md"));
        QTest::qWait(250);
        click("sidebarButton");
        QVERIFY(sidebar->isVisible());
        QVERIFY(page->hasActiveFocus());
        QTest::qWait(50);
        auto *edge = window->findChild<QQuickItem *>("sidebarEdge");
        QVERIFY(edge);
        const qreal narrow = sidebar->width();
        const QPoint grip = edge->mapToScene(QPointF(edge->width() / 2 + 2, 200)).toPoint();
        for (int step : {-3, 0, 2, -2})
            QTest::mouseMove(window, grip + QPoint(step, 0));
        QCOMPARE(sidebar->width(), narrow);
        QTest::mousePress(window, Qt::LeftButton, {}, grip);
        QCOMPARE(sidebar->width(), narrow);
        QTest::mouseMove(window, grip + QPoint(20, 0));
        QTest::mouseMove(window, grip + QPoint(40, 0));
        QCOMPARE(sidebar->width(), narrow + 40);
        QTest::mouseRelease(window, Qt::LeftButton, {}, grip + QPoint(40, 0));
        QTest::mouseMove(window, grip + QPoint(38, 0));
        QCOMPARE(sidebar->width(), narrow + 40);
        auto *title = window->findChild<QQuickItem *>("sidebarTitle");
        click("outlineButton");
        QCOMPARE(title->property("text").toString(), QString("Outline"));
        click("filesButton");
        QCOMPARE(title->property("text").toString(), files.rootName());
        QVERIFY(!window->findChild<QQuickItem *>("sidebarButton")->isVisible());
        click("sidebarHide");
        QVERIFY(!sidebar->isVisible());
        QTest::qWait(250);
        QTest::keyClick(window, Qt::Key_F, Qt::ControlModifier);
        QVERIFY(findBar->property("active").toBool());
        QVERIFY(field->hasActiveFocus());
        QTest::qWait(250);
        type("other");
        QTest::qWait(50);
        click("findBegins");
        QVERIFY(findBar->property("wordStart").toBool());
        QTest::keyClick(window, Qt::Key_W, Qt::AltModifier);
        QVERIFY(!findBar->property("wordStart").toBool());
        QTest::keyClick(window, Qt::Key_W, Qt::AltModifier);
        QVERIFY(findBar->property("wordStart").toBool());
        QCOMPARE(page->findTotal(), 1);
        click("findDone");
        QCOMPARE(field->property("text").toString(), QString());
        QVERIFY(!findBar->property("active").toBool());
        QVERIFY(page->hasActiveFocus());
        auto *menu = window->findChild<QObject *>("menu");
        QTest::qWait(250);
        auto *menuButton = item(window->contentItem(), "menuButton");
        click("menuButton");
        QTRY_VERIFY(menu->property("opened").toBool());
        QVERIFY(menuButton->property("checked").toBool());
        QTest::qWait(250);
        click("menuButton");
        QTRY_VERIFY(!menu->property("visible").toBool());
        QVERIFY(!menuButton->property("checked").toBool());
        QTest::qWait(250);
        click("menuButton");
        QTRY_VERIFY(menu->property("opened").toBool());
        QQuickItem *firstRow = nullptr;
        QVERIFY(QMetaObject::invokeMethod(menu, "itemAt", Q_RETURN_ARG(QQuickItem *, firstRow), Q_ARG(int, 0)));
        const QPoint overRow = firstRow->mapToScene(QPointF(30, 12)).toPoint();
        QTest::mouseMove(window, overRow);
        QTest::mouseMove(window, overRow + QPoint(2, 0));
        QTRY_VERIFY(firstRow->property("highlighted").toBool());
        QTest::mouseMove(window, QPoint(window->width() - 60, window->height() - 60));
        QTRY_VERIFY(!firstRow->property("highlighted").toBool());
        const qreal zoom = page->property("zoom").toReal();
        for (int i = 0; i < 7; ++i)
            QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Return);
        QVERIFY(page->property("zoom").toReal() > zoom);
        QTRY_VERIFY(!menu->property("visible").toBool());
        page->setProperty("zoom", zoom);
        auto *pageMenu = window->findChild<QObject *>("pageMenu");
        QTest::mouseClick(window, Qt::RightButton, {}, page->mapToScene(QPointF(page->width() / 2, 200)).toPoint());
        QTRY_VERIFY(pageMenu->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!pageMenu->property("visible").toBool());
        QTest::keyClick(window, Qt::Key_F10);
        QTRY_VERIFY(menu->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!menu->property("visible").toBool());

        auto *help = window->findChild<QObject *>("help");
        QTest::keyClick(window, '?');
        QTRY_VERIFY(help->property("opened").toBool());
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!help->property("visible").toBool());

        QCoreApplication::setApplicationVersion(APP_VERSION);
        QVERIFY(!window->findChild<QObject *>("about"));
        QVERIFY(QMetaObject::invokeMethod(window->findChild<QObject *>("aboutRow"), "triggered"));
        auto *about = window->findChild<QObject *>("about");
        QVERIFY(about);
        QTRY_VERIFY(about->property("opened").toBool());
        auto *aboutContent = about->property("contentItem").value<QQuickItem *>();
        QVERIFY(item(aboutContent, "aboutVersion")->property("text").toString().endsWith(APP_VERSION));
        QVERIFY(item(aboutContent, "aboutBeta")->isVisible());
        LinkCatcher links;
        QDesktopServices::setUrlHandler("https", &links, "take");
        auto *project = item(aboutContent, "github.com/pluk-inc/markdown-preview");
        QVERIFY(project);
        QTest::mouseClick(window, Qt::LeftButton, {}, project->mapToScene(QPointF(project->width() / 2, project->height() / 2)).toPoint());
        QDesktopServices::unsetUrlHandler("https");
        QCOMPARE(links.taken, QUrl("https://github.com/pluk-inc/markdown-preview"));
        QTest::keyClick(window, Qt::Key_Escape);
        QTRY_VERIFY(!about->property("visible").toBool());

        page->setProperty("editing", true);
        page->forceActiveFocus();
        for (const char *name : {"about", "help", "menu", "pageMenu"}) {
            auto *popup = window->findChild<QObject *>(name);
            QVERIFY(QMetaObject::invokeMethod(popup, "open"));
            QTRY_VERIFY(popup->property("opened").toBool());
            QTest::keyClick(window, Qt::Key_Escape);
            QTRY_VERIFY(!popup->property("visible").toBool());
            QVERIFY2(page->property("editing").toBool(), name);
        }
        QTest::keyClick(window, Qt::Key_Escape);
        QVERIFY(!page->property("editing").toBool());

        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
        QCoreApplication::removeTranslator(&translator);
    }

private:
    QTemporaryDir m_cache;
    std::unique_ptr<QTemporaryDir> m_config;
};

int main(int argc, char **argv) {
    QGuiApplication app(argc, argv);
    MarkdownPreviewTests tests;
    QStringList arguments = app.arguments();
    const QStringList group = qEnvironmentVariable("MDP_TEST_GROUP").split('/');
    if (group.size() == 2) {
        const int count = group[1].toInt();
        const QMetaObject *type = tests.metaObject();
        int found = 0;
        for (int i = type->methodOffset(); i < type->methodCount(); ++i) {
            const QMetaMethod method = type->method(i);
            const QByteArray name = method.name();
            if (method.methodType() != QMetaMethod::Slot || method.access() != QMetaMethod::Private || method.parameterCount() > 0
                || name.endsWith("_data") || name == "initTestCase" || name == "init")
                continue;
            if (found++ % count == group[0].toInt() - 1)
                arguments << QString::fromUtf8(name);
        }
    }
    return QTest::qExec(&tests, arguments);
}

#include "markdown-preview_tests.moc"
