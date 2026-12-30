#include "defaultapp.h"

#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <algorithm>

namespace {

const QString desktopFile = QStringLiteral("markdown-preview.desktop"), markdown = QStringLiteral("text/markdown");

QString ownEntry() {
    const QString path = QStandardPaths::locate(QStandardPaths::ApplicationsLocation, desktopFile);
    QFile entry(path);
    if (path.isEmpty() || !entry.open(QIODevice::ReadOnly))
        return {};
    while (!entry.atEnd()) {
        const QString line = QString::fromUtf8(entry.readLine()).trimmed();
        if (!line.startsWith("Exec="))
            continue;
        const QString running = QFileInfo(QCoreApplication::applicationFilePath()).canonicalFilePath();
        const QStringList words = QProcess::splitCommand(line.mid(5));
        const bool own = std::any_of(words.begin(), words.end(), [&](const QString &word) {
            return QFileInfo(QStandardPaths::findExecutable(word)).canonicalFilePath() == running;
        });
        return own ? path : QString();
    }
    return {};
}

}

DefaultApp::DefaultApp(const QString &tool, const QString &entry, QObject *parent)
    : QObject(parent), m_tool(tool.isEmpty() ? QStringLiteral("xdg-mime") : tool),
      m_entry(tool.isEmpty() ? ownEntry() : entry) {
    connect(&m_process, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) { answered(code == 0 && status == QProcess::NormalExit); });
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            answered(false);
    });
}

void DefaultApp::look() {
    if (!m_entry.isEmpty() && m_process.state() == QProcess::NotRunning)
        m_process.start(m_tool, {"query", "default", markdown});
}

void DefaultApp::take() {
    if (m_entry.isEmpty())
        return;
    if (m_process.state() != QProcess::NotRunning) {
        m_takesNext = true;
        return;
    }
    m_takes = true;
    m_process.start(m_tool, {"default", desktopFile, markdown});
}

void DefaultApp::answered(bool worked) {
    const bool asked = m_process.arguments().value(0) == "query";
    if (worked && !asked) {
        look();
        return;
    }
    if (asked) {
        const bool available = worked && m_process.readAllStandardOutput().trimmed() != desktopFile.toUtf8();
        if (std::exchange(m_available, available) != available)
            emit changed();
    }
    if (std::exchange(m_takes, false)) {
        if (!worked || m_available)
            emit failed();
    } else if (worked) {
        emit looked();
    }
    if (std::exchange(m_takesNext, false))
        take();
}
