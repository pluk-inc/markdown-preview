#include "svgmotion.h"

#include <QColor>
#include <QPainter>
#include <QRegularExpression>
#include <QSet>
#include <QSvgRenderer>
#include <algorithm>
#include <cmath>
#include <limits>

namespace {

constexpr double always = std::numeric_limits<double>::infinity(), latest = 1e6;

const QRegularExpression &number() {
    static const QRegularExpression expression("[-+]?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][-+]?\\d+)?");
    return expression;
}

QList<double> numbers(const QString &text) {
    QList<double> found;
    for (auto match = number().globalMatch(text); match.hasNext();)
        found.append(match.next().captured().toDouble());
    return found;
}

QString shape(const QString &text) {
    static const QRegularExpression gaps("[\\s,]+");
    return QString(text).replace(number(), "0 ").remove(gaps);
}

QStringList list(const QString &text) {
    QStringList parts = text.split(';');
    for (QString &part : parts)
        part = part.trimmed();
    if (parts.last().isEmpty())
        parts.removeLast();
    return parts;
}

std::optional<double> seconds(const QString &text) {
    static const QRegularExpression clock("^([-+]?)(?:(?:(\\d+):)?(\\d+):)?(\\d+\\.?\\d*|\\.\\d+)(h|min|s|ms)?$");
    const auto match = clock.match(text.trimmed());
    if (!match.hasMatch())
        return {};
    const QString unit = match.captured(5);
    const double scale = unit == "h" ? 3600 : unit == "min" ? 60 : unit == "ms" ? .001 : 1;
    const double time = match.captured(2).toDouble() * 3600 + match.captured(3).toDouble() * 60 + match.captured(4).toDouble() * scale;
    return match.captured(1) == "-" ? -time : time;
}

std::optional<QColor> color(const QString &text) {
    const QColor found(text);
    return found.isValid() ? std::optional(found) : std::nullopt;
}

bool blends(const QString &one, const QString &other) {
    if (color(one) && color(other))
        return true;
    return !one.contains('#') && !other.contains('#') && number().match(one).hasMatch() && shape(one) == shape(other);
}

QString blend(const QString &one, const QString &other, double share) {
    const auto mix = [share](double a, double b) { return a + (b - a) * share; };
    if (const auto from = color(one), to = color(other); from && to)
        return QColor::fromRgbF(mix(from->redF(), to->redF()), mix(from->greenF(), to->greenF()), mix(from->blueF(), to->blueF())).name();
    const QList<double> from = numbers(one), to = numbers(other);
    QString mixed;
    qsizetype done = 0, i = 0;
    for (auto match = number().globalMatch(one); match.hasNext(); ++i) {
        const auto found = match.next();
        mixed += one.mid(done, found.capturedStart() - done) + (i > 0 ? " " : "") + QString::number(mix(from[i], to[i]), 'f', 4);
        done = found.capturedEnd();
    }
    return mixed + one.mid(done);
}

QDomElement after(const QDomElement &element) {
    if (const QDomElement child = element.firstChildElement(); !child.isNull())
        return child;
    for (QDomElement up = element; !up.isNull(); up = up.parentNode().toElement())
        if (const QDomElement next = up.nextSiblingElement(); !next.isNull())
            return next;
    return {};
}

bool isStyle(const QString &name) {
    static const QSet<QString> names{"color", "display", "fill", "fill-opacity", "opacity", "stop-color", "stop-opacity", "stroke",
                                     "stroke-dasharray", "stroke-dashoffset", "stroke-opacity", "stroke-width", "visibility"};
    return names.contains(name);
}

}

std::optional<SvgMotion> SvgMotion::read(const QByteArray &svg) {
    if (!svg.contains("<animate") && !svg.contains("<set"))
        return {};
    SvgMotion found;
    if (!found.m_drawing.setContent(svg))
        return {};
    QHash<QString, QDomElement> named;
    QList<QDomElement> moving;
    for (QDomElement element = found.m_drawing.documentElement(); !element.isNull(); element = after(element)) {
        if (element.hasAttribute("id"))
            named.insert(element.attribute("id"), element);
        if (element.tagName().startsWith("animate") || element.tagName() == "set")
            moving.append(element);
    }
    double end = 0;
    for (const QDomElement &element : std::as_const(moving)) {
        if (const auto motion = found.motion(element, named)) {
            found.m_motions.append(*motion);
            end = std::max(end, motion->begin + (std::isinf(motion->length) ? 0 : motion->length * motion->repeats));
        }
    }
    for (const QDomElement &element : std::as_const(moving))
        element.parentNode().removeChild(element);
    if (moving.isEmpty())
        return {};
    if (end < latest)
        found.m_end = qint64(std::ceil(end * 1000));
    return found;
}

std::optional<SvgMotion::Motion> SvgMotion::motion(const QDomElement &element, const QHash<QString, QDomElement> &named) const {
    const auto given = [&](const char *name) { return element.attribute(name).trimmed(); };
    Motion motion;
    const QString link = element.hasAttribute("href") ? given("href") : given("xlink:href");
    motion.target = link.isEmpty() ? element.parentNode().toElement() : named.value(link.mid(1));
    motion.name = given("attributeName");
    const bool turns = element.tagName() == "animateTransform", sets = element.tagName() == "set";
    if (motion.target.isNull() || motion.name.isEmpty() || motion.name.endsWith("href") || motion.name == "style" || element.tagName() == "animateMotion")
        return {};
    motion.base = motion.target.attribute(motion.name);
    motion.kind = turns ? element.attribute("type", "translate") : QString();
    motion.adds = turns && given("additive") == "sum";
    motion.stays = given("fill") == "freeze";

    const auto begin = element.hasAttribute("begin") ? seconds(list(given("begin")).value(0)) : 0;
    if (!begin)
        return {};
    motion.begin = *begin;
    motion.length = seconds(given("dur")).value_or(always);
    if (motion.length <= 0)
        return {};
    const QString repeats = given("repeatCount"), lasts = given("repeatDur");
    if (repeats == "indefinite" || lasts == "indefinite")
        motion.repeats = always;
    else if (const auto time = seconds(lasts))
        motion.repeats = *time / motion.length;
    else if (repeats.toDouble() > 0)
        motion.repeats = repeats.toDouble();

    if (sets)
        motion.values = {given("to")};
    else if (element.hasAttribute("values"))
        motion.values = list(given("values"));
    else if (element.hasAttribute("to"))
        motion.values = {element.hasAttribute("from") ? given("from") : motion.base, given("to")};
    if (motion.values.isEmpty())
        return {};
    const qsizetype count = motion.values.size();
    const QString mode = given("calcMode");
    motion.jumps = count == 1 || mode == "discrete";
    for (qsizetype i = 1; i < count && !motion.jumps; ++i)
        motion.jumps = !blends(motion.values[i - 1], motion.values[i]);
    for (const QString &time : list(given("keyTimes")))
        motion.times.append(time.toDouble());
    if (motion.times.size() != count || motion.times.first() != 0 || !std::is_sorted(motion.times.begin(), motion.times.end())) {
        motion.times.clear();
        for (qsizetype i = 0; i < count; ++i)
            motion.times.append(double(i) / (motion.jumps ? count : count - 1));
    }
    if (mode == "spline") {
        for (const QString &spline : list(given("keySplines"))) {
            const QList<double> points = numbers(spline);
            if (points.size() != 4)
                return {};
            QEasingCurve curve(QEasingCurve::BezierSpline);
            curve.addCubicBezierSegment({points[0], points[1]}, {points[2], points[3]}, {1, 1});
            motion.curves.append(curve);
        }
    }
    return motion;
}

std::optional<QString> SvgMotion::value(const Motion &motion, double at) {
    const double turns = (at - motion.begin) / motion.length;
    if (at < motion.begin || (turns >= motion.repeats && !motion.stays))
        return {};
    double share = std::fmod(turns, 1);
    if (turns >= motion.repeats) {
        share = std::fmod(motion.repeats, 1);
        if (share == 0)
            share = 1;
    }
    const qsizetype i = std::upper_bound(motion.times.begin(), motion.times.end(), share) - motion.times.begin() - 1;
    if (motion.jumps || i + 1 >= motion.values.size())
        return motion.values[i];
    share = (share - motion.times[i]) / (motion.times[i + 1] - motion.times[i]);
    if (i < motion.curves.size())
        share = motion.curves[i].valueForProgress(share);
    return blend(motion.values[i], motion.values[i + 1], share);
}

QImage SvgMotion::draw(QSize size, qint64 at) {
    for (const Motion &motion : std::as_const(m_motions)) {
        QDomElement target = motion.target;
        if (motion.base.isNull())
            target.removeAttribute(motion.name);
        else
            target.setAttribute(motion.name, motion.base);
    }
    QList<std::pair<QDomElement, QString>> styled;
    for (const Motion &motion : std::as_const(m_motions)) {
        const auto now = value(motion, at / 1000.);
        if (!now)
            continue;
        QDomElement target = motion.target;
        if (!motion.kind.isEmpty()) {
            const QString turned = motion.kind + '(' + *now + ')';
            target.setAttribute(motion.name, motion.adds ? target.attribute(motion.name) + ' ' + turned : turned);
        } else if (isStyle(motion.name)) {
            styled.append({target, target.attribute("style")});
            const QString given = target.attribute("style");
            target.setAttribute("style", (given.isEmpty() ? given : given + ';') + motion.name + ':' + *now);
        } else {
            target.setAttribute(motion.name, *now);
        }
    }
    const QByteArray drawing = m_drawing.toByteArray(-1);
    for (auto it = styled.rbegin(); it != styled.rend(); ++it) {
        if (it->second.isEmpty())
            it->first.removeAttribute("style");
        else
            it->first.setAttribute("style", it->second);
    }
    if (drawing == m_last && m_image.size() == size)
        return m_image;
    QSvgRenderer renderer;
    renderer.setOptions(QtSvg::DisableAnimations);
    if (!renderer.load(drawing))
        return {};
    m_last = drawing;
    m_image = QImage(size, QImage::Format_ARGB32_Premultiplied);
    m_image.fill(Qt::transparent);
    QPainter painter(&m_image);
    renderer.render(&painter, QRectF(QPointF(), size));
    painter.end();
    return m_image;
}
