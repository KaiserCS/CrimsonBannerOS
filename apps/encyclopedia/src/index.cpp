// SPDX-License-Identifier: GPL-3.0-or-later
// Kiwix's ZIM files carry two Xapian indexes, whole databases stored in one piece: one of the titles, one of the words
// in the articles. Xapian reads them where they are. It has no C interface, so this small file is C++.
#include "index.h"
#include <fcntl.h>
#include <unistd.h>
#include <string>
#include <xapian.h>

struct EncIndex {
    Xapian::Database db;
    Xapian::Stem stem;
    bool stemmed_apart = false;    // stemmed words are kept beside the plain ones, with a Z
};

// Xapian names languages by two letters, ZIM files by three (ISO 639-3)
static Xapian::Stem stemmer(const std::string &language) {
    static const char *const names[][2] = {
        {"ara", "ar"}, {"hye", "hy"}, {"eus", "eu"}, {"cat", "ca"}, {"dan", "da"}, {"nld", "nl"}, {"eng", "en"}, {"fin", "fi"},
        {"fra", "fr"}, {"deu", "de"}, {"hun", "hu"}, {"ind", "id"}, {"gle", "ga"}, {"ita", "it"}, {"lit", "lt"}, {"nep", "ne"},
        {"nor", "no"}, {"nob", "nb"}, {"nno", "nn"}, {"por", "pt"}, {"ron", "ro"}, {"rus", "ru"}, {"spa", "es"}, {"swe", "sv"},
        {"tam", "ta"}, {"tur", "tr"}};
    for (auto &n : names)
        if (language == n[0] || language == n[1]) {
            try { return Xapian::Stem(n[1]); } catch (const Xapian::Error &) { break; }
        }
    return Xapian::Stem();
}

static Xapian::Query parse(EncIndex *x, const char *words, bool apart) {
    Xapian::QueryParser p;
    p.set_database(x->db);
    p.set_stemmer(x->stem);
    p.set_stemming_strategy(apart ? Xapian::QueryParser::STEM_SOME : Xapian::QueryParser::STEM_ALL);
    p.set_default_op(Xapian::Query::OP_AND);
    p.set_max_expansion(100, Xapian::Query::WILDCARD_LIMIT_MOST_FREQUENT);
    // plain words, no operators: what a person types is what's looked for
    return p.parse_query(words, Xapian::QueryParser::FLAG_CJK_NGRAM | Xapian::QueryParser::FLAG_PARTIAL);
}

extern "C" EncIndex *enc_index_open(const char *file, gint64 offset) {
    int fd = open(file, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return nullptr;
    if (lseek(fd, offset, SEEK_SET) != offset) { close(fd); return nullptr; }
    try {
        auto x = new EncIndex;
        try {
            x->db = Xapian::Database(fd);    // closes fd itself, also when it can't read it
            x->stem = stemmer(x->db.get_metadata("language"));
            x->stemmed_apart = x->db.allterms_begin("Z") != x->db.allterms_end("Z");
            return x;
        } catch (...) { delete x; }
    } catch (...) { }
    return nullptr;
}

extern "C" void enc_index_free(EncIndex *index) { delete index; }

extern "C" char **enc_index_find(EncIndex *x, const char *words, int most) {
    GPtrArray *found = g_ptr_array_new();
    try {
        Xapian::Enquire ask(x->db);
        ask.set_query(parse(x, words, x->stemmed_apart));
        Xapian::MSet set = ask.get_mset(0, most);
        for (auto i = set.begin(); i != set.end(); ++i) g_ptr_array_add(found, g_strdup(i.get_document().get_data().c_str()));
    } catch (...) { }
    g_ptr_array_add(found, nullptr);
    return reinterpret_cast<char **>(g_ptr_array_free(found, FALSE));
}

extern "C" char *enc_index_snippet(EncIndex *x, const char *words, const char *text, int length) {
    try {
        Xapian::Enquire ask(x->db);
        // it marks another form of a word only where the query names its stem with a Z, whether or not the index does; with
        // every article let in, there's always an answer to ask it of
        ask.set_query(Xapian::Query(Xapian::Query::OP_OR, parse(x, words, true), Xapian::Query::MatchAll));
        Xapian::MSet set = ask.get_mset(0, 1);
        // Xapian writes the text as HTML; the caller undoes that
        return g_strdup(set.snippet(text, length, x->stem, Xapian::MSet::SNIPPET_BACKGROUND_MODEL | Xapian::MSet::SNIPPET_EXHAUSTIVE, "\x01", "\x02", "…").c_str());
    } catch (...) { }
    return g_strdup("");
}
