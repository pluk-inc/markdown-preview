#include "releasenotes.h"

#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <map>

namespace {

const QString tagStart = QStringLiteral("linux-v");
constexpr qsizetype mostLinks = 4;

QString item(const QString &bullet, bool highlight, const QString &tag) {
    static const QRegularExpression title(R"(^\*\*(.+?)\*\*)"), links(R"(\s*\(((?:\[#\d+\]\([^)\s]+\)(?:,\s*)?)+)\)\.?\s*$)"),
        link(R"(\[#\d+\]\([^)\s]+\))"), titleEnd("[. ]+$");
    QString text = bullet;
    QStringList parts, pills;
    if (const auto found = title.match(text); found.hasMatch()) {
        parts << "**" + found.captured(1).remove(titleEnd) + "**";
        text = text.mid(found.capturedEnd()).trimmed();
    }
    if (const auto found = links.match(text); found.hasMatch()) {
        for (auto each = link.globalMatch(found.captured(1)); each.hasNext();)
            pills << each.next().captured();
        text = text.left(found.capturedStart()).trimmed();
        if (!text.isEmpty() && !text.endsWith('.'))
            text += '.';
    }
    if (!text.isEmpty())
        parts << text;
    if (const qsizetype more = pills.size() - mostLinks; more > 0)
        pills = pills.mid(0, mostLinks) << QStringLiteral("[+%1](%2)").arg(more).arg(ReleaseNotes::address(tag));
    if (!pills.isEmpty())
        parts << "<span class=\"mdp-rn-links\">" + pills.join(' ') + "</span>";
    if (highlight)
        parts << "<span class=\"mdp-rn-highlight\"></span>";
    return "- " + parts.join("\n\n  ") + "\n\n";
}

}

QString ReleaseNotes::folder() {
    return QDir::cleanPath(QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + "/markdown-preview/release-notes");
}

bool ReleaseNotes::holds(const QString &path) { return QFileInfo(path).path() == folder(); }

QString ReleaseNotes::address(const QString &tag) {
    return "https://github.com/pluk-inc/markdown-preview/releases" + (tag.isEmpty() ? QString() : "/tag/" + tag);
}

QVersionNumber ReleaseNotes::version(const QString &tag) {
    const QVersionNumber version = QVersionNumber::fromString(tag.mid(tagStart.size()));
    return tag == tagStart + version.toString() ? version : QVersionNumber();
}

QString ReleaseNotes::page(const QJsonArray &releases, const QVersionNumber &after, const QVersionNumber &through) {
    std::map<QVersionNumber, QJsonValue, std::greater<>> shown;
    for (const QJsonValue &release : releases)
        if (const QVersionNumber number = version(release["tag_name"].toString()); number > after && number <= through)
            shown.emplace(number, release);
    if (shown.empty())
        return {};

    static const QRegularExpression weekday(",? *dddd,?( 'den')? *"), person(R"(\[@[^\]]+\]\([^)\s]+\))");
    const QLocale locale;
    const QString dayFormat = locale.dateFormat(QLocale::LongFormat).remove(weekday);
    QString page = "<div class=\"mdp-release-notes\"></div>\n\n";
    int year = 0, month = 0;
    for (const auto &[number, release] : shown) {
        const QDate day = QDateTime::fromString(release["published_at"].toString(), Qt::ISODate).date();
        if (day.year() != std::exchange(year, day.year())) {
            page += QStringLiteral("# %1\n").arg(year);
            month = 0;
        }
        if (day.month() != std::exchange(month, day.month()))
            page += "## " + locale.standaloneMonthName(month) + '\n';
        const QString tag = release["tag_name"].toString(), name = release["name"].toString();
        const QString title = name.section(QStringLiteral(" – "), 1).trimmed();
        page += locale.toString(day, dayFormat) + "\n### " + (title.isEmpty() ? "Markdown Preview " + number.toString() : title)
            + "\n`v" + number.toString() + "`\n\n";

        QStringList intro, people;
        QString section, bullet, items;
        const auto finish = [&] {
            if (section == "contributors")
                for (auto each = person.globalMatch(bullet); each.hasNext();)
                    people << each.next().captured();
            else if (!bullet.isEmpty())
                items += item(bullet, section == "highlights", tag);
            bullet.clear();
        };
        for (const QString &whole : release["body"].toString().split('\n')) {
            const QString line = whole.trimmed();
            if (line.startsWith('#')) {
                finish();
                section = line.section(' ', 1).toLower();
            } else if (line.startsWith("- ") || line.startsWith("* ")) {
                finish();
                bullet = line.mid(2);
            } else if (line.isEmpty()) {
                finish();
            } else if (!bullet.isEmpty()) {
                bullet += ' ' + line;
            } else if (section.isEmpty()) {
                intro << line;
            }
        }
        finish();
        if (!intro.isEmpty())
            page += intro.join(' ') + "\n\n";
        page += items;
        if (!people.isEmpty())
            page += tr("Thanks to %1.").arg(locale.createSeparatedList(people)) + "\n\n";
    }
    return page + '[' + tr("Previous releases") + "](" + address() + ")\n";
}

QString ReleaseNotes::write(const QJsonArray &releases, const QVersionNumber &after, const QVersionNumber &through) {
    const QByteArray text = page(releases, after, through).toUtf8();
    const QString path = folder() + '/' + tr("What’s New in Markdown Preview %1").arg(through.toString()) + ".md";
    QDir(folder()).removeRecursively();
    QSaveFile file(path);
    if (text.isEmpty() || !QDir().mkpath(folder()) || !file.open(QIODevice::WriteOnly) || file.write(text) != text.size() || !file.commit())
        return {};
    return path;
}
