#pragma once

#include <QDomDocument>
#include <QEasingCurve>
#include <QImage>
#include <optional>

class SvgMotion {
public:
    static std::optional<SvgMotion> read(const QByteArray &svg);

    QImage draw(QSize size, qint64 at);
    std::optional<qint64> end() const { return m_end; }

private:
    struct Motion {
        QDomElement target;
        QString name, base, kind;
        QStringList values;
        QList<double> times;
        QList<QEasingCurve> curves;
        double begin = 0, length = 0, repeats = 1;
        bool jumps = false, stays = false, adds = false;
    };
    std::optional<Motion> motion(const QDomElement &element, const QHash<QString, QDomElement> &named) const;
    static std::optional<QString> value(const Motion &motion, double at);

    QDomDocument m_drawing;
    QList<Motion> m_motions;
    std::optional<qint64> m_end;
    QByteArray m_last;
    QImage m_image;
};
