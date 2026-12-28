#include "defaultapp.h"

#include <QStandardPaths>

namespace {

const QString desktopFile = QStringLiteral("markdown-preview.desktop"), markdown = QStringLiteral("text/markdown");

}

DefaultApp::DefaultApp(const QString &tool, const QString &entry, QObject *parent)
    : QObject(parent), m_tool(tool.isEmpty() ? QStringLiteral("xdg-mime") : tool),
      m_entry(tool.isEmpty() ? QStandardPaths::locate(QStandardPaths::ApplicationsLocation, desktopFile) : entry) {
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
    if (worked) {
        const State state = m_process.readAllStandardOutput().trimmed() == desktopFile.toUtf8() ? This : Another;
        if (std::exchange(m_state, state) != state)
            emit changed();
    }
    if (std::exchange(m_takes, false)) {
        if (!worked || m_state != This)
            emit failed();
    } else if (worked) {
        emit looked(available());
    }
    if (std::exchange(m_takesNext, false))
        take();
}
