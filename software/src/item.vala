// SPDX-License-Identifier: GPL-3.0-or-later
// A program Software can show, install, open, update or remove, and the ways to install it.
namespace Software {

/// Where a program comes from.
public enum Source { CRIMSON_BANNER, FLATPAK, APPIMAGE, ARCH, AUR }

/// One way to install a program: a pacman package (ours, or from Arch's repositories), a Flatpak, an AppImage, or a
/// build script from the AUR.
public class Method : Object {
    public const string PACMAN = "pacman";
    public const string FLATPAK = "flatpak";
    public const string APPIMAGE = "appimage";
    public const string ARCH = "arch";
    public const string AUR = "aur";

    public string kind;
    public string? package;          // pacman: the package in [crimson-banner-apps]; arch, aur: the package
    public string? remote;           // flatpak: the remote's name, e.g. flathub
    public string? remote_url;       // flatpak: its .flatpakrepo, added when missing
    public string? ref_name;         // flatpak: the app id or full ref (app/org.example.App/x86_64/stable)
    public string? url;              // appimage: a direct download
    public string? sha256;           // appimage: its checksum (required in our catalogue)
    public string? github;           // appimage: owner/repo whose latest release has the AppImage

    public Method (string kind) { this.kind = kind; }
}

public class Item : Object {
    public Source source;
    public string id = "";
    public string? app_id;           // its AppStream id (org.gimp.GIMP): the same program from several sources shares it
    public string name = "";
    public string summary = "";
    public string description = "";
    public string? license;
    public string? developer;
    public string? homepage;
    public string? version;
    public string? icon_path;        // a local picture (AppStream's cached icon, an AppImage's .DirIcon)
    public string? icon_url;         // or one to fetch
    public GenericArray<string> categories = new GenericArray<string> ();
    public GenericArray<string> screenshots = new GenericArray<string> ();   // picture addresses, the main one first
    public GenericArray<Method> methods = new GenericArray<Method> ();

    // Arch's repositories and the AUR
    public string? repository;       // arch: core, extra…
    public int votes = -1;           // aur: its votes and popularity, and since when it's been flagged out of date (0: not)
    public double popularity;
    public int64 out_of_date;
    public GenericArray<string> needs = new GenericArray<string> ();   // arch, aur: what it depends on (and builds with)
    public string? size;             // arch: installed size, as pacman says it

    // what's on this computer
    public bool installed;
    public string? installed_version;
    public bool update_available;
    public string? installed_where;  // flatpak: user or system; appimage: the file

    public Verdict licence { get { return judge_licence (license); } }
}

}
