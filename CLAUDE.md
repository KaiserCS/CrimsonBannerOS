# Claude Code on Crimson Banner OS

@AGENTS.md

Claude Code imports the shared repository instructions above. If your client
doesn't expand imports, read [AGENTS.md](AGENTS.md) before starting work.

Keep project-wide guidance in that file and technical procedures in
[DEVELOPMENT.md](DEVELOPMENT.md). Reserve this file for Claude-specific behaviour.

## Sessions

- After resuming a session, check the current branch and working tree against
  the task before relying on a conversation summary.
- Put decisions that future maintainers need in the repository, outside Claude's
  private memory. [Where things are written down](DEVELOPMENT.md#where-things-are-written-down)
  says which file takes a decision, a release note or a change in behaviour.
  Record an owner's decision with its date, as a decision and not as your proposal.

## Hosted sessions

A cloud container is seldom Arch, and it is rebuilt for each session.

- Run `./check.sh --list` first. It takes a second, changes nothing and names
  every section that can't run here with the packages it lacks. Typically
  Crimson Online, the utilities, Software and the apps that need libsoup or
  WebKitGTK are skipped, while the desktop, compositor, theme and planning apps build.
- Leave what can't run here to the pull request's CI, which uses an Arch
  container. Don't install substitute libraries or older versions to get a
  build through. Report those sections as unavailable, never as passing.
- Where valac can't compile a component, `python3 tools/lint-vala.py DIR…`
  catches some compile-time mistakes. Name the directories: the whole tree
  takes over a minute. A clean run proves little.
- CI runs for pull requests, `main` and release tags, not for a pushed branch.
  It selects jobs by the files changed. Documentation outside `packaging/`
  runs the quick job only.
- The container's disk doesn't last. Where the task allows pushing, commit and
  push before the session ends. Otherwise say that the changes are only there.

## Checks and pictures

- The [verification rule](AGENTS.md#verification) holds here too: the checks the
  change touches, and broader runs only when the owner authorises them. Don't
  repeat a run that passed when nothing has changed since.
- For a change to an interface, draw the screen headless
  (`crimson-gtk/test/headless.sh OUT PROGRAM ARGS…`, or the affected part of
  `tools/ci-part.sh`) and look at the picture before describing it, dark and light.
- Pictures for review stay out of the repository unless `app.json` or a guide refers to them.

## Pull requests

- One pull request per task, from the branch the session was given. Say what
  the problem was, who meets it and how the result was checked, with skipped
  and unavailable checks named. There's no template to fill in.
- Write commit subjects as the history does: a plain sentence about what
  changes for the person, with the component first where it helps
  (`Slides: open and save PowerPoint presentations`).
- Merging, tagging and publishing need the owner's explicit word. Signing is theirs alone.
