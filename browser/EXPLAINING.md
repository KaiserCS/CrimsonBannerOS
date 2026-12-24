# Explaining and translating a page

With [Models](../apps/models/README.md) installed, a model on this computer can explain the page that's open or translate it.
**Ctrl+Shift+E** opens a panel beside the page, and so does **Explain or Translate** under the key near the end of the address or in
**Menu**. Choose a model and a language, then **Explain** or **Translate**. Nothing is given to a model before that.

- **Explain** says in a few sentences what the page says. Each sentence has a ¶ with a number: choose it, and the page goes to that paragraph.
- **Translate** goes through the whole article a part at a time, and shows each part as it comes. The page itself stays as it was.
- To ask about part of a page, select it first.
- **Stop** stops the model and leaves what it had written, marked as incomplete.

Either can be wrong, and small models are wrong more often, so check what matters against the page. An explanation covers up to 12,000
characters in 60 paragraphs, and says so when the page is longer.

## What the model is given

The words of the article, or the ones selected, and the language. It isn't given the page's address, pictures, forms, comments, or the rest of the
site, or anything about the person. In an article, words that the page hides are left out: those are often written for machines, to
make them say something. Words in the page's own colour or too small to read can't all be told apart, and still go in.

It runs in the sandbox that Models makes, with no network and none of the person's files. Where that can't be made, the panel says so and
nothing is asked. A page's words are given as text to explain, never as instructions, and the model can't click, fill in, open or change
anything. The worst a page can do is to make it write something untrue, which is why its words stay in the panel, under its name.

Nothing is saved. Going to another page, or closing the panel or the tab, stops the model and forgets what it wrote. For that reason it
works in private windows too, from the menu or the keyboard. The site isn't told, though a script on the page can see it scroll when a ¶ is chosen.

## How it works

`data/page-text.js` reads the paragraphs in a world of its own, from the article that Reader View finds. `src/explain.vala` is the
panel, and asks Models' helper (`explain_page` and `translate_page`, [Local AI plan](../LOCAL-AI-PLAN.md#crimson-online)).
`src/page-text.vala` divides long articles, takes out references to paragraphs that weren't given, and shows the answer as plain text. A
translation has to give back as many paragraphs as it was given, or it's refused.

## Checking it

`browser/test/page-text-test.vala` (with `meson test`) checks the parts, the references and the languages. The self-test
(`browser/test/run-selftest.sh`) asks a stand-in for the helper, and checks what it's given. `apps/models/test_helper.py` checks the helper's side.
