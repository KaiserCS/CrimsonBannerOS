// SPDX-License-Identifier: GPL-3.0-or-later
// Reads PowerPoint presentations (.pptx, Office Open XML) into Slides' own model. The model has one format for each
// object and no layouts, so what a slide takes from its layout, master and theme is worked out here and kept on
// the slide itself. Whatever can't be kept is named in `lost`, for the window to report.
namespace Utility.Pptx {
    public const string APPLICATION = "Crimson Banner Slides";
    const double EMU = 9525;   // in a pixel, at 96 to the inch

    /// Crops a picture (parts of its width and height, from 0 to 1), mirrors it, or converts it to PNG. The window
    /// supplies it, so that this file needs no picture library; null when the picture can't be read.
    [CCode (has_target = false)]
    public delegate Bytes? PictureEdit (Bytes picture, double left, double top, double right, double bottom, bool flip_h, bool flip_v);

    public class Import : Object {
        public SlidesDocument deck = new SlidesDocument ();
        /// What the file has that Slides can't keep, in words for a sentence.
        public GenericArray<string> lost = new GenericArray<string> ();
        /// Slides wrote it, and nothing in it would be lost by writing it again.
        public bool own;
        public void lose (string what) {
            foreach (var s in lost) if (s == what) return;
            lost.add (what);
        }
    }

    /// One XML part and what its relationships point to.
    class Part : Object {
        public string name;
        public Xml.Doc* doc;
        public HashTable<string, string> targets = new HashTable<string, string> (str_hash, str_equal);
        public HashTable<string, string> kinds = new HashTable<string, string> (str_hash, str_equal);
        public Xml.Node* root { get { return doc->get_root_element (); } }
        ~Part () { if (doc != null) delete doc; }

        /// The first part of a kind ("slideLayout"), "" when there is none.
        public string first (string kind) {
            foreach (var id in kinds.get_keys ()) if (kinds[id] == kind) return targets[id] ?? "";
            return "";
        }
    }

    /// How a group moves, sizes and turns what's in it.
    class Group : Object {
        public Group? parent;
        public double x; public double y; public double w; public double h;
        public double cx; public double cy; public double cw; public double ch;
        public double rot;
        public bool flip_h; public bool flip_v;
    }

    class Box {
        public double x; public double y; public double w; public double h;
        public double rot;
        public bool flip_h; public bool flip_v;
    }

    /// The look of a stretch of text, and how many characters have it.
    class Look {
        public string font; public string colour;
        public double size;
        public bool bold; public bool italic; public bool underline;
        public int count;
        public string key () { return "%s|%s|%g|%d%d%d".printf (font, colour, size, (int) bold, (int) italic, (int) underline); }
    }

    /// Where a shape's properties come from: itself, then its placeholder on the layout, then on the master.
    class Source {
        public Xml.Node*[] shapes = {};
        public Xml.Node*[] styles = {};   // list styles, nearest first
        public string text_colour = "";   // the shape's own style's
        public string hint = "";
        public Xml.Node* find (string group, string child) {
            foreach (var s in shapes) {
                var n = wchild (wchild (s, group), child);
                if (n != null) return n;
            }
            return null;
        }
        public string? body (string name) {
            foreach (var s in shapes) {
                var b = wchild (wchild (s, "txBody"), "bodyPr");
                if (b != null && wattr (b, name) != null) return wattr (b, name);
            }
            return null;
        }
    }

    string at (Xml.Node* n, string name) { return n == null ? "" : (wattr (n, name) ?? ""); }

    /// An attribute from the relationships namespace: p:sldId has both id and r:id.
    string linked (Xml.Node* n, string name = "id") {
        if (n == null) return "";
        for (Xml.Attr* a = n->properties; a != null; a = a->next)
            if (a->name == name && a->ns != null && a->ns->href.has_suffix ("/relationships"))
                return a->children != null ? a->children->content : "";
        return "";
    }

    double emu (string value, double fallback = 0) {
        double v = 0;
        if (value == "" || !double.try_parse (value, out v) || v.is_nan () || Math.fabs (v) > 1e10) return fallback;
        return v / EMU;
    }

    /// A share of one: 75000 in the transitional form, 75% in the strict one.
    double share (string value, double fallback) {
        double v = 0;
        if (value.has_suffix ("%")) return double.try_parse (value.slice (0, -1), out v) ? v / 100 : fallback;
        return value != "" && double.try_parse (value, out v) && !v.is_nan () ? v / 100000 : fallback;
    }

    bool yes (string value) { return value == "1" || value == "true" || value == "on"; }

    double tidy (double v) { return Math.round (v * 1000) / 1000; }

    string hex (double r, double g, double b) {
        return "#%02X%02X%02X".printf ((int) Math.round (r.clamp (0, 1) * 255), (int) Math.round (g.clamp (0, 1) * 255), (int) Math.round (b.clamp (0, 1) * 255));
    }

    /// PowerPoint lightens and darkens by the light itself, not by the stored value: v × share + more, there and back.
    double mix (double v, double share, double more) {
        double light = v <= 0.04045 ? v / 12.92 : Math.pow ((v + 0.055) / 1.055, 2.4);
        light = (light * share + more).clamp (0, 1);
        return light <= 0.0031308 ? light * 12.92 : 1.055 * Math.pow (light, 1 / 2.4) - 0.055;
    }

    void to_hsl (double r, double g, double b, out double h, out double s, out double l) {
        double high = double.max (r, double.max (g, b)), low = double.min (r, double.min (g, b)), d = high - low;
        l = (high + low) / 2; h = 0; s = 0;
        if (d < 1e-9) return;
        s = d / (1 - Math.fabs (2 * l - 1));
        if (high == r) h = (g - b) / d + (g < b ? 6 : 0);
        else if (high == g) h = (b - r) / d + 2;
        else h = (r - g) / d + 4;
        h /= 6;
    }

    void from_hsl (double h, double s, double l, out double r, out double g, out double b) {
        double c = (1 - Math.fabs (2 * l - 1)) * s, p = (h - Math.floor (h)) * 6;
        double x = c * (1 - Math.fabs (Math.fmod (p, 2) - 1)), m = l - c / 2;
        r = g = b = 0;
        switch ((int) p) {
        case 0: r = c; g = x; break;
        case 1: r = x; g = c; break;
        case 2: g = c; b = x; break;
        case 3: g = x; b = c; break;
        case 4: r = x; b = c; break;
        default: r = c; b = x; break;
        }
        r += m; g += m; b += m;
    }

    class Reader : Object {
        HashTable<string, Bytes> files;
        HashTable<string, Part> parts = new HashTable<string, Part> (str_hash, str_equal);
        HashTable<string, string> pictures = new HashTable<string, string> (str_hash, str_equal);
        Import result = new Import ();
        unowned PictureEdit? edit;
        // the slide being read, with its layout, master and theme
        Part presentation;
        Part? layout;
        Part? master;
        Part? theme;
        Xml.Node* colour_map = null;
        Json.Array items;

        public Reader (HashTable<string, Bytes> files, PictureEdit? edit) {
            this.files = files;
            this.edit = edit;
            result.deck.slides.remove_element (0);
        }

        // ── the package ──

        static string resolve (string from, string target) {
            if (target.has_prefix ("/")) return target.substring (1);
            string[] at = from.split ("/");
            if (at.length > 0) at = at[0:at.length - 1];
            foreach (var step in target.split ("/")) {
                if (step == "..") { if (at.length > 0) at = at[0:at.length - 1]; }
                else if (step != "." && step != "") at += step;
            }
            return string.joinv ("/", at);
        }

        Part? part (string name) throws Error {
            if (name == "" || !files.contains (name)) return null;
            if (parts.contains (name)) return parts[name];
            var p = new Part ();
            p.name = name;
            p.doc = Odp.parse_part (files[name]);
            if (p.root == null) throw new IOError.INVALID_DATA ("Damaged presentation XML.");
            string rels = Path.get_dirname (name) + "/_rels/" + Path.get_basename (name) + ".rels";
            if (name.index_of ("/") < 0) rels = "_rels/" + name + ".rels";
            if (files.contains (rels)) read_targets (p, rels);
            parts[name] = p;
            return p;
        }

        void read_targets (Part p, string rels) throws Error {
            Xml.Doc* d = Odp.parse_part (files[rels]);
            for (Xml.Node* n = d->get_root_element () == null ? null : d->get_root_element ()->children; n != null; n = n->next) {
                if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
                // A linked file or address is never fetched.
                string kind = at (n, "Type"), target = at (n, "Target");
                bool outside = at (n, "TargetMode") == "External";
                p.kinds[at (n, "Id")] = kind.substring (kind.last_index_of_char ('/') + 1);
                p.targets[at (n, "Id")] = outside ? "" : resolve (p.name, target);
            }
            delete d;
        }

        // ── colours ──

        string scheme (string name) {
            string key = name;
            if (colour_map != null && at (colour_map, name) != "") key = at (colour_map, name);
            else if (name == "tx1") key = "dk1";
            else if (name == "tx2") key = "dk2";
            else if (name == "bg1") key = "lt1";
            else if (name == "bg2") key = "lt2";
            var entry = theme == null ? null : wchild (wchild (wchild (theme.root, "themeElements"), "clrScheme"), key);
            string v = at (wchild (entry, "srgbClr"), "val");
            if (v == "") v = at (wchild (entry, "sysClr"), "lastClr");
            if (v.length == 6) return "#" + v.up ();
            return key == "lt1" || key == "lt2" ? "#FFFFFF" : key.has_prefix ("accent") ? "#4472C4" : "#000000";
        }

        /// The colour a fill, a style or a theme entry holds; "" for none.
        string colour (Xml.Node* holder) {
            for (Xml.Node* n = holder == null ? null : holder->children; n != null; n = n->next) {
                if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
                double r = 0, g = 0, b = 0;
                string base_colour = "";
                switch (n->name) {
                case "srgbClr": base_colour = "#" + at (n, "val"); break;
                case "sysClr": base_colour = "#" + (at (n, "lastClr") != "" ? at (n, "lastClr") : at (n, "val") == "window" ? "FFFFFF" : "000000"); break;
                case "schemeClr": base_colour = scheme (at (n, "val")); break;
                case "prstClr": base_colour = named (at (n, "val")); break;
                case "scrgbClr":
                    base_colour = hex (mix (0, 0, share (at (n, "r"), 0)), mix (0, 0, share (at (n, "g"), 0)), mix (0, 0, share (at (n, "b"), 0)));
                    break;
                case "hslClr":
                    from_hsl (double.parse (at (n, "hue")) / 21600000, share (at (n, "sat"), 0), share (at (n, "lum"), 0), out r, out g, out b);
                    base_colour = hex (r, g, b);
                    break;
                default: continue;
                }
                if (!Regex.match_simple ("^#[0-9a-fA-F]{6}$", base_colour)) return "#000000";
                int v = whex (base_colour.substring (1));
                r = ((v >> 16) & 255) / 255.0; g = ((v >> 8) & 255) / 255.0; b = (v & 255) / 255.0;
                double alpha = 1;
                for (Xml.Node* m = n->children; m != null; m = m->next) {
                    if (m->type != Xml.ElementType.ELEMENT_NODE) continue;
                    double k = share (at (m, "val"), 1), h, s, l;
                    switch (m->name) {
                    case "alpha": alpha = k; break;
                    case "tint": r = mix (r, k, 1 - k); g = mix (g, k, 1 - k); b = mix (b, k, 1 - k); break;
                    case "shade": r = mix (r, k, 0); g = mix (g, k, 0); b = mix (b, k, 0); break;
                    case "lumMod": case "lumOff": case "satMod":
                        to_hsl (r, g, b, out h, out s, out l);
                        if (m->name == "lumMod") l *= k;
                        else if (m->name == "lumOff") l += k;
                        else s *= k;
                        from_hsl (h, s.clamp (0, 1), l.clamp (0, 1), out r, out g, out b);
                        break;
                    }
                }
                if (alpha < 0.02) return "";
                if (alpha < 0.98) result.lose ("transparency");
                return hex (r, g, b);
            }
            return "";
        }

        static string named (string name) {
            switch (name) {
            case "white": return "#FFFFFF";
            case "red": return "#FF0000";
            case "green": return "#008000";
            case "blue": return "#0000FF";
            case "yellow": return "#FFFF00";
            case "orange": return "#FFA500";
            case "purple": return "#800080";
            case "gray": case "grey": return "#808080";
            default: return "#000000";
            }
        }

        /// The colour of a fill element; for a gradient, the one halfway through it.
        string fill_colour (Xml.Node* fill) {
            if (fill == null) return "";
            if (fill->name == "solidFill") return colour (fill);
            if (fill->name == "pattFill") { result.lose ("patterned fills"); return colour (wchild (fill, "fgClr")); }
            if (fill->name != "gradFill") return "";
            result.lose ("gradients");
            string first = "", last = "";
            var stops = wchild (fill, "gsLst");
            for (Xml.Node* s = stops == null ? null : stops->children; s != null; s = s->next) {
                if (s->type != Xml.ElementType.ELEMENT_NODE) continue;
                last = colour (s);
                if (first == "") first = last;
            }
            if (first == "" || last == "") return first + last;
            int a = whex (first.substring (1)), b = whex (last.substring (1));
            return "#%02X%02X%02X".printf ((((a >> 16) & 255) + ((b >> 16) & 255)) / 2, (((a >> 8) & 255) + ((b >> 8) & 255)) / 2, ((a & 255) + (b & 255)) / 2);
        }

        /// The width of the theme's first, second or third line.
        string theme_width (int which) {
            var lines = theme == null ? null : wchild (wchild (wchild (theme.root, "themeElements"), "fmtScheme"), "lnStyleLst");
            for (Xml.Node* n = lines == null ? null : lines->children; n != null; n = n->next)
                if (n->type == Xml.ElementType.ELEMENT_NODE && --which == 0) return at (n, "w");
            return "";
        }

        static Xml.Node* fill_of (Xml.Node* n) {
            for (Xml.Node* c = n == null ? null : n->children; c != null; c = c->next)
                if (c->type == Xml.ElementType.ELEMENT_NODE && (c->name == "noFill" || c->name == "solidFill" || c->name == "gradFill" ||
                    c->name == "blipFill" || c->name == "pattFill" || c->name == "grpFill")) return c;
            return null;
        }

        // ── pictures ──

        /// Keeps the picture a blipFill names, cropped and mirrored as it says, and returns its id; "" when it can't.
        string picture (Part from, Xml.Node* fill, bool flip_h = false, bool flip_v = false) {
            string name = from.targets[linked (wchild (fill, "blip"), "embed")] ?? "";
            var bytes = name == "" ? null : files[name];
            if (bytes == null) { result.lose ("linked or missing pictures"); return ""; }
            var crop = wchild (fill, "srcRect");
            double l = share (at (crop, "l"), 0), t = share (at (crop, "t"), 0), r = share (at (crop, "r"), 0), b = share (at (crop, "b"), 0);
            string key = "%s|%g|%g|%g|%g|%d%d".printf (name, l, t, r, b, (int) flip_h, (int) flip_v);
            if (pictures.contains (key)) return pictures[key];
            bool plain = true;
            try { Odp.image_type (bytes); } catch (Error e) { plain = false; }
            if (!plain || l != 0 || t != 0 || r != 0 || b != 0 || flip_h || flip_v) {
                var made = edit == null ? null : edit (bytes, l, t, r, b, flip_h, flip_v);
                if (made != null) bytes = made;
                else if (plain) result.lose ("cropped or mirrored pictures");
                else { result.lose ("pictures of an unsupported kind"); return ""; }
            }
            string id = Uuid.string_random ();
            result.deck.images.set_string_member (id, Base64.encode (bytes.get_data ()));
            pictures[key] = id;
            return id;
        }

        void add_picture (Part from, Xml.Node* fill, Box b) {
            string id = picture (from, fill, b.flip_h, b.flip_v);
            if (id == "") return;
            var o = item ("image", b);
            o.set_string_member ("ImageId", id);
            items.add_object_element (o);
        }

        // ── places ──

        static Box? box (Xml.Node* xfrm, Group? group) {
            var off = wchild (xfrm, "off"); var ext = wchild (xfrm, "ext");
            if (off == null || ext == null) return null;
            var b = new Box ();
            b.x = emu (at (off, "x")); b.y = emu (at (off, "y"));
            b.w = double.max (0, emu (at (ext, "cx"))); b.h = double.max (0, emu (at (ext, "cy")));
            b.rot = emu (at (xfrm, "rot")) * EMU / 60000;
            b.flip_h = yes (at (xfrm, "flipH")); b.flip_v = yes (at (xfrm, "flipV"));
            for (var g = group; g != null; g = g.parent) {
                double sx = g.cw > 0 ? g.w / g.cw : 1, sy = g.ch > 0 ? g.h / g.ch : 1;
                double mx = g.x + (b.x + b.w / 2 - g.cx) * sx, my = g.y + (b.y + b.h / 2 - g.cy) * sy;
                b.w *= sx; b.h *= sy;
                if (g.flip_h) { mx = 2 * g.x + g.w - mx; b.flip_h = !b.flip_h; b.rot = -b.rot; }
                if (g.flip_v) { my = 2 * g.y + g.h - my; b.flip_v = !b.flip_v; b.rot = -b.rot; }
                if (g.rot != 0) {
                    double a = g.rot * Math.PI / 180, dx = mx - g.x - g.w / 2, dy = my - g.y - g.h / 2;
                    mx = g.x + g.w / 2 + dx * Math.cos (a) - dy * Math.sin (a);
                    my = g.y + g.h / 2 + dx * Math.sin (a) + dy * Math.cos (a);
                    b.rot += g.rot;
                }
                b.x = mx - b.w / 2; b.y = my - b.h / 2;
            }
            return b;
        }

        Json.Object item (string kind, Box b) {
            var o = result.deck.item (kind, tidy (b.x), tidy (b.y), tidy (b.w), tidy (b.h));
            double rot = Math.fmod (b.rot, 360);
            if (rot != 0) o.set_double_member ("Rot", tidy (rot));
            return o;
        }

        // ── placeholders ──

        static Xml.Node* placeholder (Xml.Node* shape) {
            for (Xml.Node* c = shape == null ? null : shape->children; c != null; c = c->next)
                if (c->type == Xml.ElementType.ELEMENT_NODE && c->name.has_prefix ("nv")) return wchild (wchild (c, "nvPr"), "ph");
            return null;
        }

        static string family (string type) {
            switch (type) {
            case "title": case "ctrTitle": return "title";
            case "dt": case "ftr": case "sldNum": case "hdr": return type;
            default: return "body";
            }
        }

        static Xml.Node* match (Part? where, Xml.Node* ph, bool by_index) {
            if (where == null) return null;
            string type = at (ph, "type"), index = at (ph, "idx");
            Xml.Node* close = null;
            var tree = wchild (wchild (where.root, "cSld"), "spTree");
            for (Xml.Node* s = tree == null ? null : tree->children; s != null; s = s->next) {
                var p = s->type == Xml.ElementType.ELEMENT_NODE ? placeholder (s) : null;
                if (p == null) continue;
                bool same = family (at (p, "type")) == family (type);
                if (by_index && index != "" && at (p, "idx") == index) return s;
                if (same && close == null && (!by_index || index == "" || family (type) != "body")) close = s;
            }
            return close;
        }

        Source source_of (Xml.Node* shape) {
            var s = new Source ();
            s.shapes += shape;
            var ph = placeholder (shape);
            string kind = "";
            if (ph != null) {
                var on_layout = match (layout, ph, true);
                if (on_layout != null) s.shapes += on_layout;
                // the layout's placeholder says what the master's is, when the slide's leaves it out
                var on_master = match (master, on_layout != null && at (ph, "type") == "" ? placeholder (on_layout) : ph, false);
                if (on_master != null) s.shapes += on_master;
                string type = at (ph, "type");
                if (type == "" && on_layout != null) type = at (placeholder (on_layout), "type");
                kind = family (type);
                s.hint = kind == "title" ? "Click to add title" : type == "subTitle" ? "Click to add subtitle" : kind == "body" ? "Click to add text" : "";
            }
            foreach (var x in s.shapes) {
                var list = wchild (wchild (x, "txBody"), "lstStyle");
                if (list != null) s.styles += list;
            }
            if (ph != null && master != null) {
                var list = wchild (wchild (master.root, "txStyles"), kind == "title" ? "titleStyle" : kind == "body" ? "bodyStyle" : "otherStyle");
                if (list != null) s.styles += list;
            }
            s.text_colour = colour (wchild (wchild (shape, "style"), "fontRef"));
            return s;
        }

        // ── text ──

        string face (string name) {
            if (!name.has_prefix ("+")) return name;
            var fonts = theme == null ? null : wchild (wchild (theme.root, "themeElements"), "fontScheme");
            string real = at (wchild (wchild (fonts, name.has_prefix ("+mj") ? "majorFont" : "minorFont"), "latin"), "typeface");
            return real == "" ? "DejaVu Sans" : real;
        }

        /// A run's look: its own properties, then each style's for the paragraph's level, the nearest first.
        Look look_of (Xml.Node* run, Xml.Node*[] levels, Source source) {
            Xml.Node*[] from = {};
            if (run != null) from += run;
            foreach (var level in levels) { var d = wchild (level, "defRPr"); if (d != null) from += d; }
            var look = new Look ();
            string size = "", bold = "", italic = "", underline = "";
            look.font = ""; look.colour = "";
            foreach (var n in from) {
                if (size == "") size = at (n, "sz");
                if (bold == "") bold = at (n, "b");
                if (italic == "") italic = at (n, "i");
                if (underline == "") underline = at (n, "u");
                if (look.font == "") look.font = at (wchild (n, "latin"), "typeface");
                if (look.colour == "") look.colour = fill_colour (fill_of (n));
            }
            // PowerPoint's own defaults come last, after the colour of the shape's style
            Xml.Node* last = wchild (wchild (wchild (presentation.root, "defaultTextStyle"), "lvl1pPr"), "defRPr");
            if (look.colour == "") look.colour = source.text_colour;
            if (look.colour == "" && last != null) look.colour = fill_colour (fill_of (last));
            if (look.colour == "") look.colour = scheme ("tx1");
            if (size == "") size = at (last, "sz");
            if (look.font == "") look.font = at (wchild (last, "latin"), "typeface");
            look.font = face (look.font == "" ? "+mn-lt" : look.font);
            double points = 0;
            look.size = double.try_parse (size, out points) && points >= 100 && points <= 400000 ? points / 75 : 24;
            look.bold = yes (bold); look.italic = yes (italic);
            look.underline = underline != "" && underline != "none";
            return look;
        }

        static Xml.Node* bullet_of (Xml.Node*[] levels) {
            foreach (var level in levels)
                for (Xml.Node* c = level->children; c != null; c = c->next)
                    if (c->type == Xml.ElementType.ELEMENT_NODE && (c->name == "buNone" || c->name == "buChar" || c->name == "buAutoNum" || c->name == "buBlip")) return c;
            return null;
        }

        /// Puts a text body's words and look on an object. False when it has no words.
        bool words (Json.Object o, Xml.Node* body, Source source) {
            double scale = 1;
            var fit = wchild (wchild (body, "bodyPr"), "normAutofit");
            if (fit != null) scale = share (at (fit, "fontScale"), 1).clamp (0.1, 1);
            string[] lines = {}, aligns = {}, marks = {};
            var looks = new GenericArray<Look> ();
            Look? blank = null;
            bool all_bulleted = true, any = false, nested = false;
            var numbers = new int[10];
            for (Xml.Node* p = body == null ? null : body->children; p != null; p = p->next) {
                if (p->type != Xml.ElementType.ELEMENT_NODE || p->name != "p") continue;
                var own = wchild (p, "pPr");
                int level = int.parse (at (own, "lvl")).clamp (0, 8);
                Xml.Node*[] levels = {};
                if (own != null) levels += own;
                foreach (var list in source.styles) {
                    var l = wchild (list, "lvl%dpPr".printf (level + 1));
                    if (l == null) l = wchild (list, "defPPr");
                    if (l != null) levels += l;
                }
                string align = "";
                foreach (var l in levels) if (align == "") align = at (l, "algn");
                var text = new StringBuilder ();
                for (Xml.Node* r = p->children; r != null; r = r->next) {
                    if (r->type != Xml.ElementType.ELEMENT_NODE) continue;
                    if (r->name == "br") { text.append ("\u2028"); continue; }
                    if (r->name != "r" && r->name != "fld") continue;
                    var t = wchild (r, "t");
                    string s = t == null ? "" : t->get_content ();
                    if (s == "") continue;
                    text.append (s);
                    if (s.strip () == "") continue;
                    var properties = wchild (r, "rPr");
                    if (wchild (properties, "hlinkClick") != null) result.lose ("links");
                    var look = look_of (properties, levels, source);
                    look.count = s.char_count ();
                    bool known = false;
                    foreach (var k in looks) if (k.key () == look.key ()) { k.count += look.count; known = true; }
                    if (!known) looks.add (look);
                }
                if (blank == null) blank = look_of (wchild (p, "endParaRPr"), levels, source);
                string line = text.str, mark = "";
                var bullet = bullet_of (levels);
                if (bullet != null && bullet->name != "buNone") {
                    mark = "•  ";
                    if (bullet->name == "buAutoNum" && line != "") {
                        if (numbers[level] == 0) numbers[level] = int.max (1, int.parse (at (bullet, "startAt")));
                        mark = "%d.  ".printf (numbers[level]++);
                    }
                }
                for (int i = level + 1; i < numbers.length; i++) numbers[i] = 0;
                if (line != "") {
                    if (mark == "") numbers[level] = 0;
                    any = true;
                    if (mark != "•  ") all_bulleted = false;
                    if (level > 0 && mark != "") nested = true;
                    aligns += align;
                } else if (mark == "") mark = "-";
                marks += string.nfill (mark == "" || mark == "-" ? 0 : level * 4, ' ') + mark;
                lines += line;
            }
            // Slides marks every line of a list alike; for any other list the marks are written into the text.
            bool bullets = lines.length > 0 && (any ? all_bulleted && !nested : !("-" in marks));
            for (int i = 0; i < lines.length; i++) {
                if (bullets) continue;
                if (lines[i] != "") lines[i] = marks[i] + lines[i];
                lines[i] = lines[i].replace ("\u2028", "\n");
            }
            Look? most = blank;
            foreach (var l in looks) if (most == null || most == blank || l.count > most.count) most = l;
            if (looks.length > 1) result.lose ("mixed formatting within one text box");
            foreach (var a in aligns) if (a != aligns[0]) result.lose ("mixed formatting within one text box");
            string side = aligns.length > 0 ? aligns[0] : "";
            if (aligns.length == 0)
                foreach (var list in source.styles) if (side == "") side = at (wchild (list, "lvl1pPr"), "algn");
            if (aligns.length == 0) {
                string own_side = at (wchild (wchild (body, "p"), "pPr"), "algn");
                if (own_side != "") side = own_side;
            }
            o.set_string_member ("Align", side == "ctr" ? "center" : side == "r" ? "right" : "left");
            if (most != null) {
                o.set_string_member ("Font", most.font); o.set_string_member ("Color", most.colour);
                o.set_double_member ("Size", tidy (most.size * scale));
                o.set_boolean_member ("Bold", most.bold); o.set_boolean_member ("Italic", most.italic); o.set_boolean_member ("Underline", most.underline);
            }
            o.set_boolean_member ("Bullets", bullets);
            o.set_string_member ("Text", any ? string.joinv ("\n", lines) : "");
            return any;
        }

        /// Slides keeps 12 pixels around text. A box that shows only its text is moved so its words stay in place.
        void inset (Json.Object o, Source source, bool visible) {
            if (visible || SlidesDocument.number (o, "Rot") != 0) return;
            double l = emu (source.body ("lIns") ?? "", 9.6), r = emu (source.body ("rIns") ?? "", 9.6);
            double t = emu (source.body ("tIns") ?? "", 4.8), b = emu (source.body ("bIns") ?? "", 4.8);
            double x = SlidesDocument.number (o, "X") + l - 12, y = SlidesDocument.number (o, "Y") + t - 12;
            double w = SlidesDocument.number (o, "W") - l - r + 24, h = SlidesDocument.number (o, "H") - t - b + 24;
            if (source.body ("wrap") == "none") {
                // such a box is as wide as its words in the author's font, and another font may be wider
                double more = w * 0.25;
                string side = SlidesDocument.word (o, "Align");
                x -= side == "center" ? more / 2 : side == "right" ? more : 0;
                w += more;
            }
            o.set_double_member ("X", tidy (x)); o.set_double_member ("Y", tidy (y));
            o.set_double_member ("W", tidy (double.max (1, w))); o.set_double_member ("H", tidy (double.max (1, h)));
        }

        // ── objects ──

        void shape (Part from, Xml.Node* n, Group? group) {
            var source = source_of (n);
            var ph = placeholder (n);
            var b = box (source.find ("spPr", "xfrm"), group);
            if (b == null) return;
            var geometry = source.find ("spPr", "prstGeom");
            string preset = at (geometry, "prst");
            bool free = geometry == null && source.find ("spPr", "custGeom") != null;
            bool is_line = n->name == "cxnSp" || preset == "line" || preset.has_prefix ("straightConnector");
            var style = wchild (n, "style");

            Xml.Node* paint = null;
            foreach (var s in source.shapes) if (paint == null) paint = fill_of (wchild (s, "spPr"));
            string fill = "";
            if (paint != null && paint->name == "blipFill") add_picture (from, paint, b);
            else if (paint != null) fill = fill_colour (paint);
            else if (at (wchild (style, "fillRef"), "idx") != "0") fill = colour (wchild (style, "fillRef"));

            Xml.Node* pen = null; string width = "";
            foreach (var s in source.shapes) {
                var ln = wchild (wchild (s, "spPr"), "ln");
                if (pen == null) pen = fill_of (ln);
                if (width == "") width = at (ln, "w");
                if (ln != null && ((wchild (ln, "prstDash") != null && at (wchild (ln, "prstDash"), "val") != "solid") ||
                    (wchild (ln, "headEnd") != null && at (wchild (ln, "headEnd"), "type") != "none" && at (wchild (ln, "headEnd"), "type") != "") ||
                    (wchild (ln, "tailEnd") != null && at (wchild (ln, "tailEnd"), "type") != "none" && at (wchild (ln, "tailEnd"), "type") != "")))
                    result.lose ("arrowheads and dashed lines");
            }
            if (width == "") width = theme_width (int.parse (at (wchild (style, "lnRef"), "idx")));
            string stroke = "";
            if (pen != null) stroke = fill_colour (pen);
            else if (at (wchild (style, "lnRef"), "idx") != "0") stroke = colour (wchild (style, "lnRef"));

            var effects = wchild (wchild (n, "spPr"), "effectLst");
            if (effects != null && effects->children != null) result.lose ("shadows and effects");

            string kind = "Rectangle";
            if (is_line) kind = "Line";
            else if (preset == "ellipse") kind = "Oval";
            else if (preset == "triangle" || preset == "flowChartExtract") kind = "Triangle";
            else if (preset == "diamond" || preset == "flowChartDecision") kind = "Diamond";
            else if (free || (preset != "" && preset != "rect" && preset != "flowChartProcess")) {
                // a freeform with no words would only cover what's behind it
                if (free && (wchild (n, "txBody") == null || wchild (n, "txBody")->get_content ().strip () == "")) { result.lose ("freeform shapes"); return; }
                if (fill != "" || stroke != "") result.lose ("the outlines of some shapes");
            }
            if (is_line) {
                if (stroke == "") return;
                fill = "";
                // Slides draws a line from its box's top left to its bottom right; the other diagonal is that one turned
                if (b.flip_h != b.flip_v) b.rot -= 2 * Math.atan2 (b.h, b.w) * 180 / Math.PI;
            } else if (kind == "Triangle" && b.flip_v) b.rot += 180;

            bool visible = fill != "" || stroke != "";
            bool text_box = kind == "Rectangle" && (ph != null || yes (at (wchild (wchild (n, "nvSpPr"), "cNvSpPr"), "txBox")) || !visible);
            var o = item (text_box ? "text" : "shape", b);
            if (!text_box) o.set_string_member ("Shape", kind);
            if (fill != "") o.set_string_member ("Fill", fill);
            if (stroke != "") { o.set_string_member ("Stroke", stroke); o.set_double_member ("StrokeW", tidy (emu (width, 1))); }
            string anchor = source.body ("anchor") ?? "t";
            o.set_string_member ("VAlign", anchor == "ctr" ? "middle" : anchor == "b" ? "bottom" : "top");
            string turn = source.body ("vert") ?? "horz";
            if (turn != "horz") result.lose ("vertical text");
            bool any = words (o, wchild (n, "txBody"), source);
            string name = at (wchild (wchild (n, "nvSpPr"), "cNvPr"), "name");
            string hint = source.hint != "" ? source.hint : text_box && name.has_prefix ("Click to add") ? name : "";
            if (hint != "") o.set_string_member ("Placeholder", hint);
            else if (!any && !visible) return;   // nothing to see and nothing to fill in
            if (text_box) inset (o, source, visible);
            items.add_object_element (o);
        }

        void table (Xml.Node* frame, Xml.Node* tbl, Group? group) {
            var all = box (wchild (frame, "xfrm"), group);
            if (all == null) return;
            result.lose ("tables (their cells become boxes)");
            double[] columns = {};
            var grid = wchild (tbl, "tblGrid");
            for (Xml.Node* c = grid == null ? null : grid->children; c != null; c = c->next)
                if (c->type == Xml.ElementType.ELEMENT_NODE && c->name == "gridCol") columns += emu (at (c, "w"));
            double[] heights = {};
            for (Xml.Node* r = tbl->children; r != null; r = r->next)
                if (r->type == Xml.ElementType.ELEMENT_NODE && r->name == "tr") heights += emu (at (r, "h"));
            var properties = wchild (tbl, "tblPr");
            var id = wchild (properties, "tableStyleId");
            // PowerPoint's own default style, the only one whose look isn't in the file
            bool usual = id != null && id->get_content ().up () == "{5C22544A-7EE6-4342-B048-85BDC9FD1C3A}";
            double y = all.y;
            int row = 0;
            for (Xml.Node* r = tbl->children; r != null; r = r->next) {
                if (r->type != Xml.ElementType.ELEMENT_NODE || r->name != "tr") continue;
                double x = all.x;
                int column = 0;
                for (Xml.Node* c = r->children; c != null; c = c->next) {
                    if (c->type != Xml.ElementType.ELEMENT_NODE || c->name != "tc" || column >= columns.length) continue;
                    int across = int.max (1, int.parse (at (c, "gridSpan"))), down = int.max (1, int.parse (at (c, "rowSpan")));
                    if (!yes (at (c, "hMerge")) && !yes (at (c, "vMerge"))) {
                        var b = new Box ();
                        b.x = x; b.y = y;
                        for (int i = column; i < columns.length && i < column + across; i++) b.w += columns[i];
                        for (int i = row; i < heights.length && i < row + down; i++) b.h += heights[i];
                        var o = item ("shape", b);
                        o.set_string_member ("Shape", "Rectangle");
                        var paint = fill_of (wchild (c, "tcPr"));
                        string fill = fill_colour (paint);
                        bool heading = usual && row == 0 && yes (at (properties, "firstRow"));
                        if (paint == null && heading) fill = scheme ("accent1");
                        if (fill != "") o.set_string_member ("Fill", fill);
                        o.set_string_member ("Stroke", "#A0A0A0"); o.set_double_member ("StrokeW", 1);
                        string anchor = at (wchild (c, "tcPr"), "anchor");
                        o.set_string_member ("VAlign", anchor == "ctr" ? "middle" : anchor == "b" ? "bottom" : "top");
                        var source = new Source ();
                        if (heading) source.text_colour = scheme ("bg1");
                        words (o, wchild (c, "txBody"), source);
                        if (heading) o.set_boolean_member ("Bold", true);
                        items.add_object_element (o);
                    }
                    x += columns[column++];
                }
                y += heights[row++];
            }
        }

        void objects (Part from, Xml.Node* parent, Group? group, bool behind) {
            for (Xml.Node* n = parent == null ? null : parent->children; n != null; n = n->next) {
                if (n->type != Xml.ElementType.ELEMENT_NODE) continue;
                // A layout's own placeholders are only patterns for the slide's.
                if (behind && placeholder (n) != null) continue;
                Xml.Node* named = null;
                for (Xml.Node* c = n->children; c != null && named == null; c = c->next)
                    if (c->type == Xml.ElementType.ELEMENT_NODE && c->name.has_prefix ("nv")) named = c;
                if (yes (at (wchild (named, "cNvPr"), "hidden"))) { result.lose ("hidden objects"); continue; }
                if (wchild (wchild (named, "cNvPr"), "hlinkClick") != null) result.lose ("links");
                switch (n->name) {
                case "sp": case "cxnSp": shape (from, n, group); break;
                case "pic":
                    var media = wchild (named, "nvPr");
                    if (wchild (media, "videoFile") != null || wchild (media, "audioFile") != null) result.lose ("sound and video");
                    var source = source_of (n);
                    var b = box (source.find ("spPr", "xfrm"), group);
                    if (b != null) add_picture (from, wchild (n, "blipFill"), b);
                    break;
                case "grpSp":
                    var x = wchild (wchild (n, "grpSpPr"), "xfrm");
                    var g = new Group ();
                    var own = box (x, null);
                    if (own == null) { objects (from, n, group, behind); break; }
                    g.parent = group;
                    g.x = own.x; g.y = own.y; g.w = own.w; g.h = own.h; g.rot = own.rot;
                    g.flip_h = own.flip_h; g.flip_v = own.flip_v;
                    g.cx = emu (at (wchild (x, "chOff"), "x")); g.cy = emu (at (wchild (x, "chOff"), "y"));
                    g.cw = emu (at (wchild (x, "chExt"), "cx")); g.ch = emu (at (wchild (x, "chExt"), "cy"));
                    if (!behind) result.lose ("grouping");
                    objects (from, n, g, behind);
                    break;
                case "graphicFrame":
                    var data = wchild (wchild (n, "graphic"), "graphicData");
                    var tbl = wchild (data, "tbl");
                    string uri = at (data, "uri");
                    if (tbl != null) table (n, tbl, group);
                    else result.lose (uri.has_suffix ("/chart") || uri.has_suffix ("/chartex") ? "charts" : uri.has_suffix ("/diagram") ? "SmartArt" : "embedded objects");
                    break;
                case "AlternateContent":
                    var instead = wchild (n, "Fallback");
                    if (instead != null && instead->children != null) objects (from, instead, group, behind);
                    else result.lose ("objects from newer versions of PowerPoint");
                    break;
                case "contentPart": result.lose ("ink"); break;
                }
            }
        }

        // ── slides ──

        void background (Part?[] from, Json.Object slide) {
            slide.set_string_member ("Background", "#FFFFFF");
            foreach (var p in from) {
                if (p == null) continue;
                var bg = wchild (wchild (p.root, "cSld"), "bg");
                if (bg == null) continue;
                var fill = fill_of (wchild (bg, "bgPr"));
                if (fill != null && fill->name == "blipFill") {
                    var b = new Box ();
                    b.w = result.deck.width; b.h = result.deck.height;
                    add_picture (p, fill, b);
                    return;
                }
                string c = fill != null ? fill_colour (fill) : colour (wchild (bg, "bgRef"));
                if (c != "") slide.set_string_member ("Background", c);
                return;
            }
        }

        string notes (Part slide) throws Error {
            var p = part (slide.first ("notesSlide"));
            if (p == null) return "";
            var tree = wchild (wchild (p.root, "cSld"), "spTree");
            for (Xml.Node* s = tree == null ? null : tree->children; s != null; s = s->next) {
                var ph = s->type == Xml.ElementType.ELEMENT_NODE ? placeholder (s) : null;
                if (ph == null || at (ph, "type") != "body") continue;
                string[] lines = {};
                for (Xml.Node* q = wchild (s, "txBody") == null ? null : wchild (s, "txBody")->children; q != null; q = q->next) {
                    if (q->type != Xml.ElementType.ELEMENT_NODE || q->name != "p") continue;
                    var text = new StringBuilder ();
                    for (Xml.Node* r = q->children; r != null; r = r->next) {
                        if (r->type != Xml.ElementType.ELEMENT_NODE) continue;
                        if (r->name == "br") text.append_c ('\n');
                        else if (wchild (r, "t") != null) text.append (wchild (r, "t")->get_content ());
                    }
                    lines += text.str;
                }
                return string.joinv ("\n", lines);
            }
            return "";
        }

        void read_slide (Part p) throws Error {
            layout = part (p.first ("slideLayout"));
            master = layout == null ? null : part (layout.first ("slideMaster"));
            theme = master == null ? null : part (master.first ("theme"));
            colour_map = master == null ? null : wchild (master.root, "clrMap");
            foreach (var o in new Part?[] { layout, p }) {
                var other = o == null ? null : wchild (wchild (o.root, "clrMapOvr"), "overrideClrMapping");
                if (other != null) colour_map = other;
            }
            var slide = result.deck.make_slide ("Blank");
            items = slide.get_array_member ("Items");
            background ({ p, layout, master }, slide);
            bool shown = !("0" == at (p.root, "showMasterSp") || "false" == at (p.root, "showMasterSp"));
            if (shown && layout != null) {
                if (master != null && at (layout.root, "showMasterSp") != "0" && at (layout.root, "showMasterSp") != "false")
                    objects (master, wchild (wchild (master.root, "cSld"), "spTree"), null, true);
                objects (layout, wchild (wchild (layout.root, "cSld"), "spTree"), null, true);
            }
            objects (p, wchild (wchild (p.root, "cSld"), "spTree"), null, false);
            slide.set_string_member ("Notes", notes (p));
            var transition = wfind (p.root, "transition");
            if (transition != null) {
                bool fade = wfind (transition, "fade") != null, push = wfind (transition, "push") != null;
                slide.set_string_member ("Transition", fade ? "Fade" : push ? "Push" : "None");
                if (!fade && !push && transition->children != null) result.lose ("some transitions");
            }
            var timing = wchild (p.root, "timing");
            if (timing != null && (wfind (timing, "set") != null || wfind (timing, "anim") != null || wfind (timing, "animEffect") != null || wfind (timing, "animMotion") != null))
                result.lose ("animations");
            if (p.first ("comments") != "") result.lose ("comments");
            if (at (p.root, "show") == "0" || at (p.root, "show") == "false") result.lose ("the hiding of hidden slides");
            result.deck.slides.add_object_element (slide);
        }

        public Import read () throws Error {
            string main = "ppt/presentation.xml";
            if (files.contains ("_rels/.rels")) {
                var package = new Part ();
                package.name = "";
                read_targets (package, "_rels/.rels");
                if (package.first ("officeDocument") != "") main = package.first ("officeDocument");
            }
            var found = part (main);
            if (found == null || found.root->name != "presentation") throw new IOError.INVALID_DATA ("This is not a PowerPoint presentation.");
            presentation = found;
            var size = wchild (presentation.root, "sldSz");
            int w = (int) Math.round (emu (at (size, "cx"), 960)), h = (int) Math.round (emu (at (size, "cy"), 720));
            if (w < 100 || h < 100 || w > 16384 || h > 16384) throw new IOError.NOT_SUPPORTED ("Slides can't open slides of this size.");
            result.deck.root.set_int_member ("Width", w);
            result.deck.root.set_int_member ("Height", h);
            var list = wchild (presentation.root, "sldIdLst");
            for (Xml.Node* n = list == null ? null : list->children; n != null; n = n->next) {
                if (n->type != Xml.ElementType.ELEMENT_NODE || n->name != "sldId") continue;
                var p = part (presentation.targets[linked (n)] ?? "");
                if (p == null) throw new IOError.INVALID_DATA ("A slide is missing from the presentation.");
                read_slide (p);
            }
            if (result.deck.slides.get_length () == 0) throw new IOError.INVALID_DATA ("No slides found.");
            string named = theme == null ? "" : at (theme.root, "name");
            if (named in THEMES) result.deck.root.set_string_member ("Theme", named);
            var app = part ("docProps/app.xml");
            var program = app == null ? null : wchild (app.root, "Application");
            result.own = program != null && program->get_content () == APPLICATION && result.lost.length == 0;
            return result;
        }
    }

    const string[] THEMES = {"Crimson Banner", "Dark", "Ocean", "Forest", "Sunset", "Midnight", "Paper"};

    public Import read (string path, PictureEdit? edit = null) throws Error {
        var start = new uint8[4];
        size_t got;
        File.new_for_path (path).read ().read_all (start, out got);
        // PowerPoint puts a presentation with a password inside the container its old .ppt files use.
        if (got == 4 && start[0] == 0xD0 && start[1] == 0xCF && start[2] == 0x11 && start[3] == 0xE0)
            throw new IOError.NOT_SUPPORTED ("It has a password, or is in PowerPoint's older .ppt format. Save it again as .pptx without a password.");
        return new Reader (wzip_read (path), edit).read ();
    }
}
