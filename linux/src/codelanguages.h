#pragma once

#include <QString>
#include <QVariantList>

namespace CodeLanguages {

QString name(const QString &word);
bool same(const QString &one, const QString &other);
QVariantList matching(const QString &query, const QString &current);

}
