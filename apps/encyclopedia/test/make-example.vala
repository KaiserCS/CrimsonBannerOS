// SPDX-License-Identifier: GPL-3.0-or-later
// make-example FILE.zim: writes the example encyclopedia, for the pictures CI draws and for trying the app without a download.
int main (string[] args) {
    if (args.length != 2) { printerr ("make-example FILE.zim\n"); return 2; }
    try { Encyclopedia.Example.write (args[1]); } catch (Error e) { printerr ("%s\n", e.message); return 1; }
    return 0;
}
