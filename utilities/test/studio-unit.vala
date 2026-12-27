// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/studio", () => {
        yes (office_file ("/d/Budget 2027.XLSX") && !office_file ("/d/photo.png"), "the office suite's files, in any case");
        yes (office_file ("deck.ODP") && office_app ("deck.ODP") == "slides", "OpenDocument presentation routing");
        yes (office_file ("deck.PPTX") && office_app ("deck.PPTX") == "slides", "PowerPoint presentation routing");
        yes (office_file ("/d/old.rsslides") && office_app ("/d/old.rsslides") == "slides", "a presentation from before .cbslides");
        eq (office_app ("/d/talk.cbslides") + " " + office_app ("/d/list.csv") + " " + office_app ("/d/notes.md"), "slides sheets writer", "which app opens each");
        eq (office_kind ("/d/a.docx"), "Document", "its kind");
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("studio-XXXXXX"); } catch (Error e) { error (e.message); }
        var settings = Path.build_filename (tmp, "settings.json");
        var writer = Path.build_filename (tmp, "recent.json");
        try {
            FileUtils.set_contents (settings, "{\"RecentFiles\": [\"/d/a.docx\", \"/d/photo.png\", \"/d/b.xlsx\", \"/d/a.docx\"], \"Other\": 1}");
            FileUtils.set_contents (writer, "[\"/d/c.md\", \"/d/b.xlsx\"]");
        } catch (Error e) { error (e.message); }
        eq (string.joinv (",", recent_from_settings (settings, writer, 10, false)), "/d/a.docx,/d/b.xlsx,/d/c.md", "the shell's first, then Writer's, each once, office files only");
        eq (string.joinv (",", recent_from_settings (settings, null, 1, false)), "/d/a.docx", "at most max");
        eq (recent_from_settings (Path.build_filename (tmp, "none.json"), null, 5, false).length.to_string (), "0", "no settings: none");
    });

    return Test.run ();
}
