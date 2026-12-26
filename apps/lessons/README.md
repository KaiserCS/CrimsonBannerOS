# Lessons

Lay a course out as sessions, print it, date it and pass it on. It's in Software's Crimson Banner tab
(`crimson-lessons`), works offline and needs no account.

## Using it

- **Course** has the title, who it's for and the sessions in order. What you write is saved as you write it.
- **A session** has an aim, a date, time and place, readings, questions to discuss, and, for whoever leads it, how it
  runs, notes and files. A file you add is copied into the course, so the course stays whole if the original moves. A
  quiz made in [Quizzes](../quizzes/README.md) is added like any other file and opens there.
- **Dates** shows every session's day. Set the first and the rest can follow a number of days apart. **Put in
  Calendar** adds the dated sessions, and pressed again it replaces them. Other events aren't touched.
- **Print and share** prints a handout (aim, readings, questions) or the leader's plan (everything), for one session or
  the whole course, or saves it as a PDF. It also makes a course pack.

| Keys | Action |
| --- | --- |
| Ctrl+N | New session |
| Ctrl+O | Open a course pack |
| Ctrl+P | Print and share |
| Escape | Leave the session being written |

## Course packs

A `.cbcourse` file (`application/x-crimson-course`; `.course` before, which still opens) is a zip of the course and the files its sessions use. Opening one
makes a new course in `Documents/Lessons`, separate from the one it came from. Dates, times and places are left out
unless you tick the box, because they belong to one group. Notes for leading are included.

A pack may come from anyone. Lessons opens it only if it holds nothing but `course.json` and plain files under `files/`,
2,000 at most and 2 GiB unpacked. Links, folders and names that lead elsewhere are refused, and a refused pack leaves
nothing behind. Lessons can't tell who made a pack or whether a file in it is safe to open: packs aren't signed yet.

## The folder

A course is a folder in `Documents/Lessons`:

```text
Running our own meetings/
  course.json
  files/Agenda.odt
```

```json
{
  "format": "crimson-course", "version": 1, "id": "any unique text", "title": "…", "about": "…",
  "sessions": [
    { "id": "unique in the file", "title": "…", "aim": "…", "date": "2027-01-12", "time": "18:30", "place": "…",
      "minutes": 90, "plan": "…", "notes": "…", "questions": "one on each line",
      "readings": [ { "title": "…", "where": "pages, or where to find it" } ], "files": [ "Agenda.odt" ] }
  ]
}
```

A higher `version` is refused rather than opened with parts missing. A save replaces `course.json` whole, so an
interrupted one leaves the old file. To delete a course, move its folder to the Trash in Files.

## Privacy

Lessons keeps no list of learners and no attendance. It reads the titles on People's Archive's shelf and writes to
Calendar only when you ask. Nothing is sent anywhere.

## Building

```bash
sudo pacman -S --needed vala gtk4 json-glib libarchive meson ninja
apps/lessons/build.sh && meson test -C apps/lessons/build     # build and test
apps/lessons/build/crimson-lessons --example                    # a made-up course; nothing is saved
tools/publish-app.sh apps/lessons                               # build, sign and publish it to Software
```

| File | What it is |
| --- | --- |
| `src/model.vala` | sessions, the course, its folder and `course.json` |
| `src/pack.vala` | making and opening course packs |
| `src/dates.vala` | days and times, and Calendar's events |
| `src/shelf.vala` | the books on People's Archive's shelf |
| `src/handout.vala` | the printed handout and plan, on `apps/learning/pages.vala` |
| `src/example.vala` | the course for `--example` and the tests |
| `src/window.vala`, `src/main.vala` | the window |
| `test/unit.vala` | tests of everything but the window |
