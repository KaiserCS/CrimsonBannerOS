// SPDX-License-Identifier: GPL-3.0-or-later
// What Settings has: its pages, in the sidebar's order, and the settings on them, each with other words that find it.
// Settings and Start search this one list. GLib only.
namespace Crimson.SettingsIndex {

/// A page's name, then words that find it.
public const string[] PAGES = {
    "Appearance\ttheme dark light accent colour color font glass tint opacity transparency title bars window chrome frame",
    "Wallpapers\tbackground picture slideshow wallpaper search download",
    "Taskbar\tpinned labels icons desktop position top left right bottom move start banner previews panel dock",
    "Windows & desktops\tsnap alt+tab switcher virtual desktops task view shadows wayland workspaces",
    "Notifications\tdo not disturb pop-ups popups alerts quiet silence",
    "Tablet mode\ttouch touchscreen finger swipe edge gesture fold convertible 2-in-1 detach on-screen keyboard large controls",
    "Accessibility\tsize scale bigger text zoom contrast motion animation cursor pointer sounds keyboard screen reader orca",
    "Wi-Fi & Network\twifi wi-fi internet ethernet wired airplane network hidden",
    "VPN\twireguard openvpn tunnel private network remote work server",
    "Bluetooth\theadphones pair device mouse keyboard",
    "Mouse\tpointer cursor speed wheel natural scrolling size theme",
    "Displays\tscreen monitor resolution rotate mirror projector scale night light warm blue light",
    "Sound\tvolume speaker headphones microphone audio output input",
    "Printers\tprint printer cups queue test page",
    "Default apps\topen with browser default program",
    "Startup apps\tsign in autostart programs",
    "Crimson Online\tweb browser privacy history bookmarks cookies cache permissions zoom import",
    "Games\tpong blocks mahjongg gems scores",
    "Account\tpassword user photo child parental lock screen",
    "Users\taccounts login password add user administrator",
    "Region & keyboard\tlanguage layout locale",
    "Date & time\ttimezone clock date",
    "Power & battery\tidle sleep lock power mode",
    "Software Updates\tupdate upgrade version release channel testing packages",
    "Diagnostics\tcrash log error bug report system info toolbox tools memory uptime kernel storage disks processes task manager software",
    "About\tversion licence license source code suggestion feedback committee",
};

/// A setting's page, its label there, then words that find it.
public const string[] SETTINGS = {
    "Appearance\tTheme packs\tskin look",
    "Appearance\tDesktop theme\tdark light mode night",
    "Appearance\tAccent colour\tcolor highlight",
    "Appearance\tGlass opacity\ttransparency transparent taskbar",
    "Appearance\tGlass blur\tblurry frosted soft transparency transparent",
    "Appearance\tGlass tint\tcolour color taskbar",
    "Appearance\tWindow title bars\tchrome frame metal glass",
    "Appearance\tInterface font\ttypeface",
    "Appearance\tText size\tfont bigger smaller larger",
    "Appearance\tApply Crimson Banner styling to GTK and Qt programs\ttheme other apps",
    "Appearance\tGTK theme\tgnome apps",
    "Appearance\tIcon theme\ticons",
    "Appearance\tQt programs\tkde theme",
    "Appearance\tShow the welcome tour\tintroduction help",
    "Taskbar\tTaskbar position\tmove edge top bottom left right side",
    "Taskbar\tShow window titles next to taskbar icons\tlabels names",
    "Taskbar\tShow window previews when I point at a taskbar button\tthumbnails",
    "Taskbar\tShow Task View next to Start\tbutton virtual desktops",
    "Taskbar\tShow Voice Assistant on the taskbar\tmicrophone button",
    "Taskbar\tListen for Voice Assistant’s wake word\tmicrophone hey crimson speech",
    "Taskbar\tShow windows from every desktop on the taskbar\tvirtual workspaces",
    "Taskbar\tShow windows from every screen on each screen's taskbar\tmonitors multiple",
    "Windows & desktops\tSuggest another window when I snap a window\ttile split side assist",
    "Windows & desktops\tInclude windows from all desktops in Alt+Tab\tswitcher virtual",
    "Windows & desktops\tAlt+Tab shows windows as\tswitcher row stack flip",
    "Taskbar\tShow the banner on the Start button\tlogo menu",
    "Taskbar\tPeek at the desktop when I point at Show desktop\tminimise minimize",
    "Windows & desktops\tDraw shadows under windows after the next sign-in\teffects",
    "Notifications\tKeep notifications in the centre without showing pop-ups\tdo not disturb quiet silence popups focus",
    "Taskbar\tPinned apps\ttaskbar icons unpin",
    "Windows & desktops\tRun other programs natively on Wayland\txwayland x11",
    "Tablet mode\tWhen it's on\tautomatic always never fold touch",
    "Tablet mode\tSwipe in from an edge\tgesture finger",
    "Tablet mode\tOpen windows filling the screen\tmaximise maximize",
    "Tablet mode\tMake buttons and lists larger in apps\tbigger touch controls",
    "Tablet mode\tShow the on-screen keyboard when I choose a text box\tvirtual touch typing",
    "Accessibility\tDesktop scale\tbigger zoom larger size dpi",
    "Accessibility\tUse high contrast\tvision black white",
    "Accessibility\tReduce motion on the desktop\tanimations effects",
    "Accessibility\tUse a large mouse pointer\tcursor bigger size",
    "Accessibility\tPlay system sounds\taudio mute",
    "Accessibility\tRead the screen aloud with Orca\tscreen reader speech blind",
    "Accessibility\tShow the on-screen keyboard when I choose a text box\tvirtual touch typing",
    "Accessibility\tShow keyboard shortcuts\tkeys hotkeys",
    "Wi-Fi & Network\tWi-Fi\twifi wireless internet radio",
    "Wi-Fi & Network\tAirplane mode\tflight radio off aeroplane",
    "Wi-Fi & Network\tSaved connections\tforget wired hidden network",
    "VPN\tYour VPNs\tconnect disconnect wireguard openvpn forget",
    "VPN\tFrom a file…\tadd import wireguard openvpn conf ovpn provider",
    "VPN\tWireGuard by hand…\tadd key endpoint peer manual",
    "VPN\tConnect automatically\tstart autoconnect",
    "VPN\tSend all internet traffic through it\tsplit tunnel default route privacy",
    "VPN\tDNS servers\tnames lookup resolver leak",
    "Bluetooth\tBluetooth\ton off radio",
    "Bluetooth\tSearch for devices\tpair headphones mouse keyboard",
    "Mouse\tPointer speed\tsensitivity acceleration cursor fast slow",
    "Mouse\tReverse the scroll wheel direction\tnatural scrolling invert",
    "Mouse\tTap to click\ttouchpad trackpad laptop",
    "Mouse\tNatural scrolling\ttouchpad trackpad laptop",
    "Mouse\tDisable touchpad while typing\ttouchpad trackpad laptop",
    "Mouse\tPointer theme\tcursor",
    "Mouse\tInstall cursor theme…\tpointer xcursor",
    "Mouse\tPointer size\tcursor bigger",
    "Mouse\tKeep the pointer at least 48 px\tlarge cursor",
    "Displays\tResolution\tscreen monitor refresh rate hz",
    "Displays\tScale\tbigger zoom dpi size",
    "Displays\tRotation\trotate portrait turn",
    "Displays\tPosition\tarrange monitors second screen left right",
    "Displays\tUse warmer screen colours\tnight light blue light colors",
    "Displays\tColour temperature\tnight light color warm kelvin",
    "Displays\tSchedule\tnight light sunset hours",
    "Sound\tOutput\tspeakers headphones volume mute",
    "Sound\tMicrophone\tinput volume mute recording",
    "Sound\tCheck the microphone\ttest listen level meter input",
    "Sound\tPlay system sounds\tmute effects",
    "Sound\tSound theme\teffects",
    "Sound\tPreview sounds\ttest listen",
    "Printers\tAdd a printer…\tinstall new",
    "Printers\tPrint queue\tjobs cancel stuck",
    "Default apps\tOpen files and links\tbrowser mail email music video pictures pdf",
    "Startup apps\tStart these programs when I sign in\tautostart login boot",
    "Startup apps\tStartup programs\tautostart login boot add",
    "Crimson Online\tSearch engine\tduckduckgo google bing brave startpage web",
    "Crimson Online\tShow bookmarks beside the page\tfavourites favorites bar",
    "Crimson Online\tReopen the previous tabs when Crimson Online starts\trestore session",
    "Crimson Online\tRemember browsing history\tprivacy",
    "Crimson Online\tBlock ads and trackers\tadblock privacy advertising",
    "Crimson Online\tSave blocked sites\tblock website filter parental",
    "Crimson Online\tClear browsing data\tdelete history cookies cache",
    "Crimson Online\tPermissions and zoom for sites\tcamera microphone location notifications",
    "Crimson Online\tBookmarks and history from another browser\timport firefox chrome chromium",
    "Games\tScores on this computer\treset best high",
    "Account\tProfile\tpicture photo avatar name",
    "Account\tThe lock screen asks for my Linux password\tpam unlock",
    "Account\tLinux password\tchange login sign in",
    "Account\tAccount type\tchild parental administrator",
    "Users\tPeople who can sign in\tadd user account remove login",
    "Region & keyboard\tKeyboard layouts\tlanguage typing add",
    "Region & keyboard\tSwitch layouts with\tshortcut keyboard",
    "Region & keyboard\tCompose key\taccents special characters",
    "Region & keyboard\tCaps Lock\tescape ctrl remap",
    "Region & keyboard\tSystem language\ttranslation locale",
    "Date & time\tTime zone and synchronization\ttimezone clock automatic ntp internet",
    "Date & time\tUse a 24-hour clock\tam pm format",
    "Power & battery\tTurn the screen off\tidle blank timeout display",
    "Power & battery\tPut the computer to sleep\tsuspend idle timeout",
    "Power & battery\tLock the screen when it turns off and before sleeping\tpassword idle",
    "Power & battery\tKeyboard backlight\tkeyboard brightness light laptop illumination",
    "Power & battery\tPower mode\tbattery saver performance balanced",
    "Software Updates\tCheck for updates after I sign in\tautomatic upgrade",
    "Software Updates\tUpdate channel\tstable testing beta",
    "Software Updates\tSystem packages\tinstall updates upgrade",
    "Diagnostics\tRendering mode\tgraphics gpu software acceleration",
    "Diagnostics\tRecord which controls the pointer enters and leaves\ttrace flicker debug",
    "Diagnostics\tSystem and logs\texport crash error report",
    "About\tSource code\tgit licence license",
    "About\tTell the committee\tfeedback suggestion report bug idea",
};

public class Match : Object {
    public string page { get; construct; }
    /// The setting's label on the page; empty when it's the page itself.
    public string setting { get; construct; }
    public Match (string page, string setting) { Object (page: page, setting: setting); }
}

/// Every word typed is in the entry.
private bool holds (string entry, string[] words) {
    var text = entry.casefold ();
    foreach (var w in words) if (!text.contains (w)) return false;
    return true;
}

private string[] words_of (string query) {
    string[] words = {};
    foreach (var w in query.casefold ().split_set (" \t")) if (w != "") words += w;
    return words;
}

/// The pages that match, in the sidebar's order: all of them when nothing is typed.
public Match[] pages (string query) {
    var words = words_of (query);
    Match[] found = {};
    foreach (var entry in PAGES) if (holds (entry, words)) found += new Match (entry.split ("\t")[0], "");
    return found;
}

/// The settings that match, at most <max>: those whose own label holds what was typed, then those other words find.
public Match[] settings (string query, int max = 12) {
    var words = words_of (query);
    Match[] by_name = {}, by_words = {};
    if (query.strip ().char_count () < 2) return by_name;
    foreach (var entry in SETTINGS) {
        var f = entry.split ("\t");
        if (holds (f[1], words)) by_name += new Match (f[0], f[1]);
        else if (holds (entry, words)) by_words += new Match (f[0], f[1]);
    }
    foreach (var m in by_words) by_name += m;
    return by_name[0:int.min (max, by_name.length)];
}

/// Where a setting is, for crimson-settings: links ("Mouse/Pointer speed").
public string place (Match m) { return m.setting == "" ? m.page : m.page + "/" + m.setting; }

}
