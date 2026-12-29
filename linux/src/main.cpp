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
#include <future>

#include "defaultapp.h"
#include "folderplaces.h"
#include "foldertree.h"
#include "fonts.h"
#include "frames.h"
#include "markdownpage.h"
#include "portalfilepicker.h"
#include "tabs.h"
#include "theme.h"
#include "translator.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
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
    PortalFilePicker picker;
    FolderTree files(places, &picker);
    Tabs tabs(&picker);
    qmlRegisterType<MarkdownPage>("MarkdownPreview", 1, 0, "MarkdownPage");
    qmlRegisterType<SmoothScroll>("MarkdownPreview", 1, 0, "SmoothScroll");
    qmlRegisterUncreatableType<Theme>("MarkdownPreview", 1, 0, "Theme", "The window has one");
    qmlRegisterUncreatableType<Fonts>("MarkdownPreview", 1, 0, "Fonts", "The window has one");

    QQmlApplicationEngine engine;
    QObject::connect(&translator, &Translator::changed, &engine, &QQmlEngine::retranslate);
    engine.rootContext()->setContextProperty("translator", &translator);
    engine.rootContext()->setContextProperty("theme", &theme);
    engine.rootContext()->setContextProperty("fonts", &fonts);
    engine.rootContext()->setContextProperty("defaultApp", &defaultApp);
    engine.rootContext()->setContextProperty("files", &files);
    engine.rootContext()->setContextProperty("tabs", &tabs);
    engine.load(QUrl("qrc:/Main.qml"));
    if (engine.rootObjects().isEmpty())
        return 1;
    QList<QUrl> urls;
    for (const QString &argument : app.arguments().mid(1)) {
        const QString path = QDir::current().absoluteFilePath(argument);
        if (QFileInfo(path).isDir())
            files.showFolder(path);
        else
            urls << QUrl::fromLocalFile(path);
    }
    const QString favorite = app.arguments().size() < 2 ? places.lastFavorite() : QString();
    if (const QString file = favorite.isEmpty() ? QString() : places.lastFile(favorite); !file.isEmpty())
        urls << QUrl::fromLocalFile(file);
    tabs.openUrls(urls);
    if (!favorite.isEmpty() && tabs.current()->backend()->path().isEmpty())
        files.showFolder(favorite);

    if (const QString shot = qEnvironmentVariable("OMARCHY_LOOK_SCREENSHOT"); !shot.isEmpty()) {
        const QStringList size = qEnvironmentVariable("OMARCHY_LOOK_SIZE").split('x');
        if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst()); window && size.size() == 2)
            window->resize(size[0].toInt(), size[1].toInt());
        const QStringList keys = qEnvironmentVariable("OMARCHY_LOOK_KEYS").split(' ', Qt::SkipEmptyParts);
        for (int i = 0; i < keys.size(); ++i) {
            QTimer::singleShot(800 + i * 300, &app, [&engine, key = QKeySequence(keys[i])] {
                for (QObject *shortcut : engine.rootObjects().constFirst()->findChildren<QObject *>()) {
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
        QTimer::singleShot(800 + keys.size() * 300 + delay, &app, [&engine, shot] {
            auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().constFirst());
            const bool saved = window && window->grabWindow().save(shot);
            if (!saved)
                qWarning("Could not save the picture to %s", qPrintable(shot));
            QCoreApplication::exit(saved ? 0 : 1);
        });
    }

    return app.exec();
}
