// SPDX-License-Identifier: GPL-3.0-or-later
// For the example encyclopedia only: the app never writes an index.
#include "maker.h"
#include <xapian.h>

extern "C" gboolean enc_make_index(const char *folder, const char *file, char **paths, char **titles, char **texts, int n) {
    try {
        Xapian::WritableDatabase db(folder, Xapian::DB_CREATE_OR_OVERWRITE);
        db.set_metadata("language", "eng");
        db.set_metadata("data", "fullPath");
        for (int i = 0; i < n; i++) {
            Xapian::Document d;
            Xapian::TermGenerator t;
            t.set_stemmer(Xapian::Stem("en"));
            t.set_stemming_strategy(texts ? Xapian::TermGenerator::STEM_ALL : Xapian::TermGenerator::STEM_SOME);
            t.set_document(d);
            t.index_text(titles[i], texts ? 10 : 1);
            if (texts) t.index_text(texts[i]);
            d.set_data(paths[i]);
            db.add_document(d);
        }
        db.commit();
        db.compact(file, Xapian::DBCOMPACT_SINGLE_FILE);
        return TRUE;
    } catch (const Xapian::Error &e) {
        g_printerr("index: %s\n", e.get_description().c_str());
        return FALSE;
    }
}
