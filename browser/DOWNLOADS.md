# Downloads in Crimson Online

Files go to the Downloads folder. **Downloads** in the toolbar (Ctrl+J) lists them.

- **Pause** stops one, and **Resume** goes on from there.
- One that's cut off by the network, or by the browser or computer stopping, waits in the list with what came so far. It's still there next time.
- If the file has changed on the site since, it comes again from the start.
- **Start Again** is offered when the site can't send a file from the middle.
- **Remove** deletes what came.
- The browser's button on the taskbar fills as they come, and says when one is paused or has failed. It never names a file.

Files that answer a form, or that a page makes itself, can only be fetched again from their page.

## How it works

WebKit fetches the file and deletes what it has if that fails, so the browser gives those bytes a second name beside the file
(`.crimson-….part`, a hard link). A drive that can't hold two names for a file, such as most USB sticks, can't resume.
`src/resume.vala` asks the site for the rest and adds it. It uses HTTP's `Range` with `If-Range`, so two versions of a file are never
joined. The browser's cookies for each site go with it, and only to that site.

`~/.local/share/redstaros/online-downloads.json` remembers the unfinished ones, readable only by the person. It holds their addresses even
with history off, until each one finishes or is removed. Those from a private window are never written there by name or address, and what
came of them is deleted when the browser closes.

The rules are in `src/download-model.vala` (`test/download-test.vala`). The self-test cuts downloads off and resumes them.
