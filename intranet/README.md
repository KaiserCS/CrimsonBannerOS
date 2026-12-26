# The intranet's listing

This is the tree behind the [Intranet Hub](../browser/SITES.md#the-hub): a folder for each section, and in it a small file for each site. The hub's
pages in [`browser/hub/`](../browser/hub/index.html) are made from it.

```
intranet/
  party/
    section.json                      {"Name": "The Party", "Order": 1}
    hall-9e9ca10c.json                one site: its name, publisher, fingerprint, address, date and size
```

The hub has five banners. Each section has one, in the order given, and those left over say TBD. The sites' own files aren't in the tree, as Git on GitHub
[takes no file over 100 MiB](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-large-files-on-github). They go to
this repository's `intranet` release, where one file can be just under 2 GiB, which is enough for the biggest site.

## Changing it

```sh
tools/intranet-hub.py section unions "Unions"      # a new section, in place of a TBD banner
tools/intranet-hub.py add hall.crimsonsite --from "Mill Street Branch" --in party --fingerprint "1A2B 3C4D 5E6F 7A8B"
tools/intranet-hub.py add hall.crimsonsite         # a newer edition of a site that's listed
tools/intranet-hub.py remove 9e9ca10c              # by the first figures of its address
tools/intranet-hub.py write                        # after changing the tree or the notices by hand
tools/intranet-hub.py check                        # what's still missing or doesn't match
```

The fingerprint is the one its publisher told you, by some other way than the file came. The tool refuses a file signed with another key, or changed
after it was signed. The files of sites are kept in `~/.local/share/redstaros/hub` on your computer until they're published (`$REDSTAR_HUB_DIR` changes
that). Notices are in `browser/hub/index.html`. Words marked `<mark class="fill">` are still to be filled in, and `check` looks for them.

A listing names the organisation, not the person whose key signed. That person's Messenger name is still in the site's file, for whoever opens it.

## Publishing it

```sh
tools/publish-hub.sh                               # --local signs, and uploads nothing
```

It runs on the computer that has the project's signing key, which never leaves it. It signs the hub's pages into one file, `hub.gpg`, uploads the sites
that are new or changed, then `hub.gpg`, and takes down the files of sites that were removed. Then commit `intranet/` and `browser/hub/`, so that the next
Crimson Online comes with the same listing.

**Changing the tree on GitHub alone shows nobody anything.** Whoever can write to the repository could otherwise put a site in the hub. Only what the
project's key signed is shown.

## Without GitHub

`tools/intranet-hub.py bundle FOLDER` makes the hub with a copy of every site in it. Make a site from that folder in Crimson Online, and give the file by
hand. `$REDSTAR_GITHUB_REPO` names another repository for the links and the upload. The address Crimson Online looks at is `HubNews.FROM` in
`browser/src/hub-news.vala`.
