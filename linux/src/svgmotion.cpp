#include "svgmotion.h"

#include <QHash>
#include <QPainter>
#include <QRegularExpression>
#include <QSet>
#include <QSvgRenderer>
#include <algorithm>
#include <cmath>
#include <limits>

namespace {

constexpr double always = std::numeric_limits<double>::infinity(), latest = 1e6, largest = 1e9, wantedStep = 1. / SvgMotion::framesPerSecond;
constexpr int mostElements = 50000, mostMotions = 1000;

QStringList list(const QString &text) {
    QStringList parts = text.split(';');
    for (QString &part : parts)
        part = part.trimmed();
    if (parts.last().isEmpty())
        parts.removeLast();
    return parts;
}

std::optional<double> clockTime(const QString &text) {
    static const QRegularExpression clock("^([-+]?)(?:(?:(\\d+):)?(\\d+):)?(\\d+\\.?\\d*|\\.\\d+)(h|min|s|ms)?$");
    const auto match = clock.match(text.trimmed());
    if (!match.hasMatch())
        return {};
    const QString unit = match.captured(5);
    const double scale = unit == "h" ? 3600 : unit == "min" ? 60 : unit == "ms" ? .001 : 1;
    const double time = match.captured(2).toDouble() * 3600 + match.captured(3).toDouble() * 60 + match.captured(4).toDouble() * scale;
    return match.captured(1) == "-" ? -time : time;
}

QDomElement after(const QDomElement &element) {
    if (const QDomElement child = element.firstChildElement(); !child.isNull())
        return child;
    for (QDomElement up = element; !up.isNull(); up = up.parentNode().toElement())
        if (const QDomElement next = up.nextSiblingElement(); !next.isNull())
            return next;
    return {};
}

bool isStyle(const QByteArray &name) {
    static const QSet<QByteArray> names{"color", "display", "fill", "fill-opacity", "opacity", "stop-color", "stop-opacity", "stroke",
                                        "stroke-dasharray", "stroke-dashoffset", "stroke-opacity", "stroke-width", "visibility"};
    return names.contains(name);
}

QString unmoved(const QDomElement &target, const QString &name, const QByteArray &kind) {
    if (!kind.isEmpty())
        return kind == "scale" ? "1" : "0";
    if (!isStyle(name.toUtf8()))
        return target.attribute(name, "0");
    for (const QString &each : target.attribute("style").split(';'))
        if (each.section(':', 0, 0).trimmed() == name)
            return each.section(':', 1).trimmed();
    return target.attribute(name, name.endsWith("opacity") || name == "stroke-width" ? "1" : "");
}

bool isMotion(const QDomElement &element) { return element.tagName().startsWith("animate") || element.tagName() == "set"; }

QByteArray attribute(const QByteArray &name, QByteArray value) {
    value.replace('&', "&amp;").replace('"', "&quot;").replace('<', "&lt;");
    return ' ' + name + "=\"" + value + '"';
}

}

SvgMotion::Value SvgMotion::value(const QString &text) {
    Value value{text.toUtf8(), {}, {}, {}};
    if (const QColor color(text); color.isValid() && color.alpha() == 255) {
        value.color = color;
        return value;
    }
    if (text.contains('#'))
        return value;
    static const QRegularExpression number("[-+]?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][-+]?\\d+)?");
    qsizetype done = 0;
    for (auto match = number.globalMatch(text); match.hasNext();) {
        const auto found = match.next();
        QByteArray gap = QStringView(text).mid(done, found.capturedStart() - done).toUtf8().simplified();
        if (gap.isEmpty() && done > 0)
            gap = " ";
        value.between.append(gap);
        value.numbers.append(found.captured().toDouble());
        done = found.capturedEnd();
    }
    value.between.append(text.mid(done).toUtf8().trimmed());
    return value;
}

bool SvgMotion::blends(const Value &one, const Value &other) {
    if (one.color && other.color)
        return true;
    if (one.numbers.isEmpty() || one.between.size() != other.between.size())
        return false;
    const auto letters = [](QByteArray text) { return text.replace(',', "").replace(' ', ""); };
    return std::equal(one.between.begin(), one.between.end(), other.between.begin(),
                      [&](const QByteArray &a, const QByteArray &b) { return letters(a) == letters(b); });
}

QByteArray SvgMotion::blend(const Value &one, const Value &other, double share) {
    const auto mix = [share](double a, double b) { return a + (b - a) * share; };
    if (one.color)
        return QColor::fromRgbF(mix(one.color->redF(), other.color->redF()), mix(one.color->greenF(), other.color->greenF()),
                                mix(one.color->blueF(), other.color->blueF())).name().toUtf8();
    QByteArray mixed;
    for (qsizetype i = 0; i < one.numbers.size(); ++i)
        mixed += one.between[i] + QByteArray::number(std::clamp(mix(one.numbers[i], other.numbers[i]), -largest, largest), 'f', 3);
    return mixed + one.between.last();
}

std::optional<SvgMotion> SvgMotion::read(const QByteArray &svg) {
    QDomDocument document;
    if ((!svg.contains("<animate") && !svg.contains("<set")) || !document.setContent(svg))
        return {};
    QHash<QString, QDomElement> named;
    QList<QDomElement> found;
    int elements = 0;
    for (QDomElement element = document.documentElement(); !element.isNull(); element = after(element)) {
        if (element.hasAttribute("id"))
            named.insert(element.attribute("id"), element);
        if (isMotion(element))
            found.append(element);
        if (++elements > mostElements || found.size() > mostMotions)
            return {};
    }
    if (found.isEmpty())
        return {};
    Moving moving;
    double end = 0, settled = 0, turn = 0;
    bool loops = true;
    for (const QDomElement &element : std::as_const(found)) {
        const QString link = (element.hasAttribute("href") ? element.attribute("href") : element.attribute("xlink:href")).trimmed();
        const QDomElement target = link.isEmpty() ? element.parentNode().toElement() : named.value(link.mid(1));
        const auto motion = target.isNull() ? std::nullopt : SvgMotion::motion(element, target);
        if (!motion)
            continue;
        const double ends = motion->begin + (std::isinf(motion->length) ? 0 : motion->length * motion->repeats);
        end = std::max(end, ends);
        settled = std::max(settled, std::isinf(ends) ? motion->begin : ends);
        if (std::isinf(ends)) {
            loops = loops && (turn == 0 || turn == motion->length);
            turn = motion->length;
        }
        const auto same = std::find_if(moving.begin(), moving.end(), [&](const auto &each) { return each.first == target; });
        if (same == moving.end())
            moving.append({target, {*motion}});
        else
            same->second.append(*motion);
    }
    SvgMotion made;
    made.add(document.documentElement(), moving);
    made.m_step = wantedStep;
    made.m_end = end;
    if (end < latest) {
        made.m_last = int(std::ceil(end / wantedStep));
    } else if (loops && turn >= wantedStep && turn < latest && settled < latest) {
        made.m_loop = std::max(1, int(std::round(turn / wantedStep)));
        made.m_step = turn / made.m_loop;
        made.m_loopStart = int(std::ceil(settled / made.m_step));
    }
    return made;
}

bool SvgMotion::add(const QDomElement &element, const Moving &moving) {
    const QByteArray name = element.tagName().toUtf8();
    m_rest += '<' + name;
    const auto found = std::find_if(moving.begin(), moving.end(), [&](const auto &each) { return each.first == element; });
    const qsizetype part = found == moving.end() ? -1 : m_parts.size();
    if (part >= 0)
        m_parts.append({std::exchange(m_rest, {}), {}, found->second, 0, false});
    const QDomNamedNodeMap attributes = element.attributes();
    for (int i = 0; i < attributes.size(); ++i) {
        const QDomAttr given = attributes.item(i).toAttr();
        const std::pair pair{given.name().toUtf8(), given.value().toUtf8()};
        if (part >= 0)
            m_parts[part].given.append(pair);
        else
            m_rest += attribute(pair.first, pair.second);
    }
    m_rest += '>';
    bool named = element.hasAttribute("id");
    for (QDomNode child = element.firstChild(); !child.isNull(); child = child.nextSibling()) {
        if (child.isElement() && !isMotion(child.toElement()))
            named = add(child.toElement(), moving) || named;
        else if (child.isText())
            m_rest += child.nodeValue().toHtmlEscaped().toUtf8();
    }
    m_rest += "</" + name + '>';
    if (part >= 0) {
        m_parts.append({std::exchange(m_rest, {}), {}, {}, 0, false});
        m_parts[part].end = m_parts.size();
        m_parts[part].named = named;
    }
    return named;
}

std::optional<SvgMotion::Motion> SvgMotion::motion(const QDomElement &element, const QDomElement &target) {
    const auto given = [&](const char *name) { return element.attribute(name).trimmed(); };
    Motion motion;
    const QString name = given("attributeName");
    motion.name = name.toUtf8();
    static const QRegularExpression plain("^[A-Za-z][A-Za-z0-9:_-]*$");
    if (!plain.match(name).hasMatch() || name.endsWith("href") || name == "style" || element.tagName() == "animateMotion")
        return {};
    if (element.tagName() == "animateTransform")
        motion.kind = element.attribute("type", "translate").toUtf8();
    motion.adds = given("additive") == "sum";
    motion.stays = given("fill") == "freeze";

    const auto begin = element.hasAttribute("begin") ? clockTime(list(given("begin")).value(0)) : 0;
    if (!begin)
        return {};
    motion.begin = *begin;
    motion.length = clockTime(given("dur")).value_or(always);
    if (motion.length <= 0)
        return {};
    const QString repeats = given("repeatCount"), lasts = given("repeatDur");
    if (repeats == "indefinite" || lasts == "indefinite")
        motion.repeats = always;
    else if (const auto time = clockTime(lasts); time && *time > 0)
        motion.repeats = *time / motion.length;
    else if (repeats.toDouble() > 0)
        motion.repeats = repeats.toDouble();

    QStringList values;
    if (element.tagName() == "set")
        values = {given("to")};
    else if (element.hasAttribute("values"))
        values = list(given("values"));
    else if (element.hasAttribute("to"))
        values = {element.hasAttribute("from") ? given("from") : unmoved(target, name, motion.kind), given("to")};
    for (const QString &text : std::as_const(values))
        motion.values.append(value(text));
    if (motion.values.isEmpty())
        return {};
    const QString mode = given("calcMode");
    motion.jumps = motion.values.size() == 1 || mode == "discrete";
    for (qsizetype i = 1; i < motion.values.size() && !motion.jumps; ++i)
        motion.jumps = !blends(motion.values[i - 1], motion.values[i]);
    const qsizetype count = motion.values.size();
    for (const QString &time : list(given("keyTimes")))
        motion.times.append(time.toDouble());
    if (motion.times.size() != count || motion.times.first() != 0 || !std::is_sorted(motion.times.begin(), motion.times.end())) {
        motion.times.clear();
        for (qsizetype i = 0; i < count; ++i)
            motion.times.append(double(i) / (motion.jumps ? count : count - 1));
    }
    if (mode == "spline") {
        for (const QString &spline : list(given("keySplines"))) {
            const QList<double> points = value(spline).numbers;
            if (points.size() != 4)
                return {};
            QEasingCurve curve(QEasingCurve::BezierSpline);
            curve.addCubicBezierSegment({points[0], points[1]}, {points[2], points[3]}, {1, 1});
            motion.curves.append(curve);
        }
    }
    return motion;
}

std::optional<QByteArray> SvgMotion::now(const Motion &motion, double at) {
    const double turns = (at - motion.begin) / motion.length;
    if (at < motion.begin || (turns >= motion.repeats && !motion.stays))
        return {};
    double share = std::fmod(std::min(turns, motion.repeats), 1);
    if (share == 0 && turns >= motion.repeats)
        share = 1;
    const qsizetype i = std::upper_bound(motion.times.begin(), motion.times.end(), share) - motion.times.begin() - 1;
    if (motion.jumps || i + 1 >= motion.values.size())
        return motion.values[i].text;
    share = (share - motion.times[i]) / (motion.times[i + 1] - motion.times[i]);
    if (i < motion.curves.size())
        share = motion.curves[i].valueForProgress(share);
    return blend(motion.values[i], motion.values[i + 1], share);
}

QByteArray SvgMotion::drawing(double at) const {
    QByteArray text;
    for (qsizetype i = 0; i < m_parts.size();) {
        const Part &part = m_parts[i++];
        text += part.before;
        if (part.motions.isEmpty())
            continue;
        QList<std::pair<QByteArray, QByteArray>> given = part.given;
        const auto place = [&](const QByteArray &name) -> QByteArray & {
            for (auto &[known, value] : given)
                if (known == name)
                    return value;
            return given.emplaceBack(name, QByteArray()).second;
        };
        bool hidden = false;
        for (const Motion &motion : part.motions) {
            const auto value = now(motion, at);
            if (!value)
                continue;
            if (!motion.kind.isEmpty()) {
                QByteArray &turned = place(motion.name);
                turned = (motion.adds ? turned + ' ' : QByteArray()) + motion.kind + '(' + *value + ')';
            } else if (isStyle(motion.name)) {
                QByteArray &style = place("style");
                style += (style.isEmpty() ? "" : ";") + motion.name + ':' + *value;
                if (motion.name == "display")
                    hidden = *value == "none";
            } else {
                place(motion.name) = *value;
            }
        }
        for (const auto &[name, value] : std::as_const(given))
            text += attribute(name, value);
        if (hidden && !part.named) {
            text += "/>";
            i = part.end;
        }
    }
    return text + m_rest;
}

int SvgMotion::inLoop(int frame) const {
    return m_loop > 0 && frame > m_loopStart ? m_loopStart + (frame - m_loopStart) % m_loop : frame;
}

QImage SvgMotion::draw(const QByteArray &drawing, QSize size) {
    QSvgRenderer renderer;
#if QT_VERSION < QT_VERSION_CHECK(6, 12, 0)
    renderer.setAnimationEnabled(false);
#else
    renderer.setOptions(QtSvg::DisableAnimations);
#endif
    if (!renderer.load(drawing))
        return {};
    QImage image(size, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    QPainter painter(&image);
    renderer.render(&painter, QRectF(QPointF(), size));
    return image;
}
