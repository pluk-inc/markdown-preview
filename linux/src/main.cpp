#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QIcon>
#include <QKeySequence>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>
#include <cstdio>
#include <cstring>
#include <future>

#include "defaultapp.h"
#include "folderplaces.h"
#include "foldertree.h"
#include "fonts.h"
#include "frames.h"
#include "markdownpage.h"
#include "onewindow.h"
#include "picturecanvas.h"
#include "portalfilepicker.h"
#include "tabs.h"
#include "theme.h"
#include "translator.h"
#include "updater.h"
#include "usagereport.h"

int main(int argc, char *argv[]) {
    if (argc == 2 && std::strcmp(argv[1], "--version") == 0) {
        std::puts(APP_VERSION);
        return 0;
    }
    QGuiApplication app(argc, argv);
    QStringList arguments = app.arguments().mid(1);
    const bool ownWindow = arguments.removeAll("--new-window") > 0, onScreen = app.platformName() != "offscreen" && qEnvironmentVariableIsEmpty("OMARCHY_LOOK_SCREENSHOT");
    QList<QUrl> urls;
    for (const QString &argument : std::as_const(arguments))
        urls << QUrl::fromLocalFile(QDir::current().absoluteFilePath(argument));
    if (onScreen && !ownWindow && !urls.isEmpty() && OneWindow::handOver(urls, qEnvironmentVariable("XDG_ACTIVATION_TOKEN"), QDBusConnection::sessionBus()))
        return 0;
    const std::future<void> warm = std::async(std::launch::async, Frames::warmUp);
    app.setApplicationName("markdown-preview");
    app.setApplicationVersion(APP_VERSION);

    app.setDesktopFileName("markdown-preview");
    app.setWindowIcon(QIcon(":/markdown-preview.png"));

    QQuickStyle::setStyle("Material");

    Translator translator;
    app.installTranslator(&translator);

    Theme theme;
    Fonts fonts;
    DefaultApp defaultApp;
    FolderPlaces places;
    UsageReport usage(onScreen ? UsageReport::builtInToken() : QString());
    Updater updater(onScreen ? Updater::ownFolder() : QString());
    PortalFilePicker picker;
    FolderTree files(places, &picker);
    Tabs tabs(&picker);
    qmlRegisterType<MarkdownPage>("MarkdownPreview", 1, 0, "MarkdownPage");
    qmlRegisterType<SmoothScroll>("MarkdownPreview", 1, 0, "SmoothScroll");
    qmlRegisterType<PictureCanvas>("MarkdownPreview", 1, 0, "PictureCanvas");
    qmlRegisterUncreatableType<Theme>("MarkdownPreview", 1, 0, "Theme", "The window has one");
    qmlRegisterUncreatableType<Fonts>("MarkdownPreview", 1, 0, "Fonts", "The window has one");

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("fonts", &fonts);
    engine.rootContext()->setContextProperty("defaultApp", &defaultApp);
    engine.rootContext()->setContextProperty("files", &files);
    engine.rootContext()->setContextProperty("usage", &usage);
    engine.rootContext()->setContextProperty("updater", &updater);
    engine.rootContext()->setContextProperty("tabs", &tabs);
    engine.load(QUrl("qrc:/Main.qml"));
    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0));
    if (!window)
        return 1;
    QObject::connect(&tabs, &Tabs::folderRequested, &files, &FolderTree::showFolder);
    const QString favorite = urls.isEmpty() ? places.lastFavorite() : QString();
    if (const QString file = favorite.isEmpty() ? QString() : places.lastFile(favorite); !file.isEmpty())
        urls << QUrl::fromLocalFile(file);
    tabs.openUrls(urls);
    if (!favorite.isEmpty() && tabs.current()->backend()->path().isEmpty())
        files.showFolder(favorite);

    updater.start();
    if (onScreen) {
        auto *oneWindow = new OneWindow([&tabs, window](const QList<QUrl> &urls, const QString &token) {
            if (tabs.asks())
                return false;
            tabs.openUrls(urls);
            if (!token.isEmpty())
                qputenv("XDG_ACTIVATION_TOKEN", token.toUtf8());
            window->requestActivate();
            return true;
        }, QDBusConnection::sessionBus(), OneWindow::ownService(), window);
        QObject::connect(window, &QWindow::activeChanged, oneWindow, [oneWindow, window] {
            if (window->isActive())
                oneWindow->claim();
        });
    }

    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [window, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : window->findChildren<QObject *>()) {
                    QVariantList sequences = shortcut->property("sequences").toList();
                    sequences << shortcut->property("sequence");
                    const bool matches = std::any_of(sequences.cbegin(), sequences.cend(), [&](const QVariant &sequence) {
                        return QKeySequence(sequence.toString()) == key;
                    });
                    if (matches && qstrcmp(shortcut->metaObject()->className(), "QQuickShortcut") == 0
                        && shortcut->property("enabled").toBool()) {
                        QMetaObject::invokeMethod(shortcut, "activated");
                        break;
                    }
                }
            });
        }
        const int delay = qEnvironmentVariableIsSet("OMARCHY_LOOK_DELAY_MS") ? qEnvironmentVariableIntValue("OMARCHY_LOOK_DELAY_MS") : 1500;
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [window, shot] {
            const bool saved = window->grabWindow().save(shot);
            if (!saved)
                qWarning("Could not save the picture to %s", qPrintable(shot));
            QCoreApplication::exit(saved ? 0 : 1);
        });
    }

    const int code = app.exec();
    updater.finish();
    return code;
}
