# Quizzes

Write questions once, then practise them with cards, present them to a group or print them. It's in Software's
Crimson Banner tab (`crimson-quizzes`), works offline and needs no account.

## Using it

- **Questions** are multiple choice, short answer or for discussion, each with an optional source. What you write is
  saved as you write it. A question that isn't finished says what it needs, and is left out of everything below.
- **Practise** shows one card at a time. A choice is checked for you. With a short answer you say yourself whether you
  knew it. A question you know rests 1, 3, 7, 16, then 35 days. One you miss comes back later in the same round and
  again the next day. Discussion questions have no right answer, so they aren't practised.
- **Present** fills the screen for a group: Space or → shows the answer and then goes on, ← or Backspace goes back,
  Escape ends.
- **Print and share** prints the questions with room to write and the answer key on its own sheet, or saves either as a
  PDF. **Save a copy** makes a file to pass on.

| Keys | Action |
| --- | --- |
| Ctrl+N | New question |
| Ctrl+O | Open a quiz |
| Ctrl+P | Print and share |
| F5 | Present |
| A, B, C… | Choose an answer while practising |
| Escape | Leave the question being written |

## Questions from a spreadsheet

Save the sheet as CSV in UTF-8. Its first line names the columns, in any order. Commas, semicolons and tabs all work.

```csv
question,answer,wrong 1,wrong 2,source,kind
What is a quorum?,The fewest who must be present,The votes needed to pass,,Rules on meetings,
Who writes the minutes?,The secretary,,,,
How can a chair bring in quieter members?,Go round the room,,,,discussion
```

A line with wrong answers is multiple choice, and one without is a short answer, unless `kind` says `choice`, `short`
or `discussion`. The right answer is put at a place that depends on the question, so it isn't always A. Lines that
can't be read are listed with their numbers before anything is added.

## The file

A `.cbquiz` file is JSON in UTF-8 (`application/x-crimson-quiz`; `.quiz` before, which still opens), kept in `Documents/Quizzes` unless you put it elsewhere:

```json
{
  "format": "crimson-quiz", "version": 1, "id": "any unique text",
  "title": "Running a good meeting", "about": "A note for the top of the printed sheet",
  "questions": [
    { "id": "unique in the file", "kind": "choice", "question": "…", "choices": ["…", "…"], "right": 1, "source": "…" },
    { "id": "…", "kind": "short", "question": "…", "answer": "…" },
    { "id": "…", "kind": "discussion", "question": "…", "answer": "points to raise, or empty" }
  ]
}
```

`right` counts from 0, and -1 means none is marked yet. A question has eight choices at most. A file with a higher
`version` is refused rather than opened with parts missing. A save replaces the file whole, so an interrupted one
leaves the old file.

## Privacy

Practice results are kept in `~/.local/share/crimson-quizzes/practice`, readable by your account only and apart from the
quiz. They hold each question's box and the day it's next due. **Forget my results** deletes them. No scores, names or
times are recorded, and nothing is sent anywhere. The printed sheet asks for a name only if you turn that on.

## Building

```bash
sudo pacman -S --needed vala gtk4 json-glib meson ninja
apps/quizzes/build.sh && meson test -C apps/quizzes/build     # build and test
apps/quizzes/build/crimson-quizzes --example                    # a made-up quiz; nothing is saved
tools/publish-app.sh apps/quizzes                               # build, sign and publish it to Software
```

| File | What it is |
| --- | --- |
| `src/model.vala` | questions, the quiz and its file |
| `src/import.vala` | questions from a spreadsheet |
| `src/practice.vala` | the boxes, and a round of cards |
| `src/sheet.vala` | the printed sheet and the answer key, on `apps/learning/pages.vala` |
| `src/example.vala` | the quiz for `--example` and the tests |
| `src/window.vala`, `src/present.vala`, `src/main.vala` | the window and the full-screen view |
| `test/unit.vala` | tests of everything but the windows |
