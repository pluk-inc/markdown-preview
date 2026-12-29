#pragma once

#include <QColor>
#include <QDomElement>
#include <QEasingCurve>
#include <QImage>
#include <algorithm>
#include <optional>

class SvgMotion {
public:
    static constexpr int framesPerSecond = 60;
    static std::optional<SvgMotion> read(const QByteArray &svg);

    QByteArray drawing(double seconds) const;
    static QImage draw(const QByteArray &drawing, QSize size);
    int inLoop(int frame) const;
    double seconds(int frame) const { return std::min(inLoop(frame) * m_step, m_end); }
    std::optional<int> last() const { return m_last; }

private:
    struct Value {
        QByteArray text;
        std::optional<QColor> color;
        QList<double> numbers;
        QList<QByteArray> between;
    };
    struct Motion {
        QByteArray name, kind;
        QList<Value> values;
        QList<double> times;
        QList<QEasingCurve> curves;
        double begin = 0, length = 0, repeats = 1;
        bool jumps = false, stays = false, adds = false;
    };
    struct Part {
        QByteArray before;
        QList<std::pair<QByteArray, QByteArray>> given;
        QList<Motion> motions;
        qsizetype end = 0;
        bool named = false;
    };
    using Moving = QList<std::pair<QDomElement, QList<Motion>>>;

    static Value value(const QString &text);
    static bool blends(const Value &one, const Value &other);
    static QByteArray blend(const Value &one, const Value &other, double share);
    static std::optional<Motion> motion(const QDomElement &element, const QDomElement &target);
    static std::optional<QByteArray> now(const Motion &motion, double at);
    bool add(const QDomElement &element, const Moving &moving);

    QList<Part> m_parts;
    QByteArray m_rest;
    double m_step = 0, m_end = 0;
    int m_loopStart = 0, m_loop = 0;
    std::optional<int> m_last;
};
