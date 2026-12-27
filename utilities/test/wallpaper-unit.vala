// SPDX-License-Identifier: GPL-3.0-or-later
using Utility;

int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/wallpapers", () => {
        var q = new WallQuery ();
        q.text = "city at night";
        q.colour = "#cc0000";
        q.min_width = 2560; q.min_height = 1440;
        var u = wallhaven_url (q);
        yes (u.contains ("purity=100") && u.contains ("categories=100") && u.contains ("atleast=2560x1440"), "safe for work, general, at least the size");
        yes (u.contains ("q=city%20at%20night") && u.contains ("colors=cc0000") && u.contains ("sorting=relevance"), "the words, the colour, by relevance");
        q.text = ""; q.general = false;
        u = wallhaven_url (q);
        yes (u.contains ("sorting=toplist") && u.contains ("topRange=1y") && u.contains ("categories=100"), "no words: this year's top; no category: general");
        var page = parse_wallhaven ("{\"data\":[{\"id\":\"ab12\",\"category\":\"general\",\"purity\":\"sfw\",\"path\":\"https://w/full/a.png\",\"thumbs\":{\"large\":\"https://t/a.jpg\"},\"dimension_x\":3840,\"dimension_y\":2160,\"file_type\":\"image/png\",\"url\":\"https://wallhaven.cc/w/ab12\"},{\"id\":\"x\",\"purity\":\"nsfw\",\"path\":\"p\",\"thumbs\":{\"large\":\"t\"}}],\"meta\":{\"current_page\":1,\"last_page\":7,\"total\":150,\"seed\":\"s1\"}}", 1);
        eq (page.items.length.to_string (), "1", "only safe-for-work results");
        var r = page.items[0];
        eq (r.title + "|" + r.resolution + "|" + r.quality, "General wallpaper|3840 × 2160|4K", "its title, size and quality");
        eq ("%d %d %d %s".printf (page.page, page.last_page, page.total, page.seed), "1 7 150 s1", "the pages");
        eq (q.next_page (page).page.to_string () + q.next_page (page).seed, "2s1", "the next page keeps the seed");
        eq (Path.get_basename (wall_local_path (r, "/w")), "wallhaven-ab12.png", "saved by index and id");
        r.id = "ab/12?x"; r.file_type = null; r.full_url = "https://w/full/a.JPEG?x=1";
        eq (Path.get_basename (wall_local_path (r, "/w")), "wallhaven-ab12x.jpeg", "a safe name, the picture's own extension");
        var ov = parse_openverse ("{\"result_count\":40,\"page_count\":2,\"page\":1,\"results\":[{\"id\":\"o1\",\"title\":\"Lake\",\"url\":\"https://o/l.jpg\",\"thumbnail\":\"https://o/t\",\"width\":4000,\"height\":2250,\"creator\":\"Ana\",\"license\":\"by-sa\",\"license_version\":\"4.0\",\"foreign_landing_url\":\"https://f/l\"},{\"id\":\"o2\",\"url\":\"u\",\"width\":800,\"height\":600}]}", 1, 1920, 1080);
        eq (ov.items.length.to_string (), "1", "too small for a screen: left out");
        eq (ov.items[0].licence, "CC BY-SA 4.0", "its licence");
        yes (wall_credit (ov.items[0], "/w/openverse-o1.jpg").has_prefix ("openverse-o1.jpg — “Lake” by Ana, CC BY-SA 4.0"), "its credit");
        eq (parse_wallhaven ("not json", 1).error != null ? "error" : "", "error", "unreadable: said so");
        eq (string.joinv (",", wall_remember ({ "Space", "sea" }, " space ")), "space,sea", "a search remembered first, once");
        string[] many = {};
        for (int i = 0; i < 20; i++) many += "s%d".printf (i);
        eq (wall_remember (many, "new").length.to_string (), "12", "twelve at most");
        string tmp = "";
        try { tmp = DirUtils.make_tmp ("walls-XXXXXX"); } catch (Error e) { error (e.message); }
        foreach (var n in new string[] { "b.JPG", "a.png", "notes.txt", "c.webp" }) {
            try { FileUtils.set_contents (Path.build_filename (tmp, n), ""); } catch (Error e) { error (e.message); }
        }
        var found = wall_images_in (tmp);
        eq (string.joinv (",", found).replace (tmp + "/", ""), "a.png,b.JPG,c.webp", "a folder's pictures, by name");
        eq (wall_credits_in (tmp).size ().to_string (), "0", "no credits kept");
        try {
            FileUtils.set_contents (Path.build_filename (tmp, "credits.txt"), wall_credit (ov.items[0], "/w/openverse-o1.jpg") + "not a credit\n");
        } catch (Error e) { error (e.message); }
        var credits = wall_credits_in (tmp);
        eq (credits.size ().to_string (), "1", "the credits kept beside the pictures");
        eq (credits["openverse-o1.jpg"], "“Lake” by Ana, CC BY-SA 4.0, https://f/l", "a picture's own");
        eq (wall_credit_short (credits["openverse-o1.jpg"]), "“Lake” by Ana, CC BY-SA 4.0", "shown without the address");
        eq (wall_credit_short ("“Lake” by Ana"), "“Lake” by Ana", "one without an address");
        eq (wall_images_in (tmp, 1).length.to_string (), "1", "at most max");
    });

    return Test.run ();
}
