#include "codelanguages.h"

#include <QCoreApplication>
#include <algorithm>

extern "C" {
#include "mdcore.h"
}

namespace {

struct Words {
    Q_DECLARE_TR_FUNCTIONS(CodeLanguages)
};

struct Language {
    QString id, name;
    QStringList others;
};

const QString plain = QStringLiteral("text");

const QList<Language> &known() {
    static const QList<Language> list{
        {"bash", "Bash", {"sh", "shell", "zsh", "console"}},
        {"c", "C", {"h"}},
        {"cpp", "C++", {"cc", "hpp", "c++"}},
        {"csharp", "C#", {"cs", "c#"}},
        {"css", "CSS", {}},
        {"diff", "Diff", {"patch"}},
        {"go", "Go", {"golang"}},
        {"graphql", "GraphQL", {"gql"}},
        {"hcl", "HCL", {"terraform", "tf"}},
        {"html", "HTML", {"htm"}},
        {"ini", "INI", {}},
        {"java", "Java", {}},
        {"javascript", "JavaScript", {"js", "jsx", "node"}},
        {"json", "JSON", {"jsonc"}},
        {"kotlin", "Kotlin", {"kt"}},
        {"less", "Less", {}},
        {"lua", "Lua", {}},
        {"makefile", "Makefile", {"make", "mk"}},
        {"markdown", "Markdown", {"md"}},
        {"mermaid", "Mermaid", {}},
        {"objective-c", "Objective-C", {"objc", "objectivec"}},
        {"perl", "Perl", {"pl"}},
        {"php", "PHP", {}},
        {"php-template", "PHP Template", {}},
        {plain, "Plain Text", {"txt", "plaintext"}},
        {"python", "Python", {"py"}},
        {"python-repl", "Python REPL", {"pycon"}},
        {"r", "R", {}},
        {"ruby", "Ruby", {"rb"}},
        {"rust", "Rust", {"rs"}},
        {"scala", "Scala", {}},
        {"scss", "SCSS", {}},
        {"shellsession", "Shell Session", {}},
        {"sql", "SQL", {}},
        {"swift", "Swift", {}},
        {"toml", "TOML", {}},
        {"typescript", "TypeScript", {"ts", "tsx"}},
        {"vbnet", "Visual Basic", {"vb"}},
        {"wasm", "WebAssembly", {}},
        {"xml", "XML", {}},
        {"yaml", "YAML", {"yml"}},
    };
    return list;
}

const QList<Language> &all() {
    static const QList<Language> list = [] {
        QList<Language> list = known();
        long length = 0;
        for (long i = 0; const char *bytes = mdcore_code_language_name(i, &length); ++i) {
            const QString id = QString::fromUtf8(bytes, length);
            const bool has = std::any_of(list.cbegin(), list.cend(), [&](const Language &one) { return one.id == id || one.others.contains(id); });
            if (!has)
                list.append(Language{id, id, {}});
        }
        std::sort(list.begin(), list.end(), [](const Language &a, const Language &b) { return a.name.compare(b.name, Qt::CaseInsensitive) < 0; });
        return list;
    }();
    return list;
}

const Language *find(const QString &word) {
    const QString id = word.isEmpty() ? plain : word.toLower();
    for (const auto &language : all())
        if (language.id == id)
            return &language;
    for (const auto &language : all())
        if (language.others.contains(id))
            return &language;
    return nullptr;
}

QString shown(const Language &language) {
    return language.id == plain ? Words::tr("Plain Text") : language.name;
}

}

QString CodeLanguages::name(const QString &word) {
    const Language *language = find(word);
    return language ? shown(*language) : word;
}

bool CodeLanguages::same(const QString &one, const QString &other) {
    const Language *language = find(one);
    return one == other || (language && language == find(other));
}

QVariantList CodeLanguages::matching(const QString &query, const QString &current) {
    const QString text = query.trimmed();
    const Language *now = find(current);
    QVariantList exact, starts, rest;
    for (const auto &language : all()) {
        const QString name = shown(language);
        const QStringList words = QStringList{language.id, name} + language.others;
        const auto any = [&](auto fits) { return std::any_of(words.cbegin(), words.cend(), fits); };
        const QVariantMap row{{"id", language.id}, {"name", name}, {"current", &language == now}};
        if (any([&](const QString &word) { return word.compare(text, Qt::CaseInsensitive) == 0; }))
            exact << row;
        else if (any([&](const QString &word) { return word.startsWith(text, Qt::CaseInsensitive); }))
            starts << row;
        else if (any([&](const QString &word) { return word.contains(text, Qt::CaseInsensitive); }))
            rest << row;
    }
    QVariantList found = exact + starts + rest;
    if (exact.isEmpty() && !text.isEmpty() && !text.contains(' '))
        found << QVariantMap{{"id", text}, {"name", Words::tr("Use “%1”").arg(text)}, {"current", false}};
    return found;
}
