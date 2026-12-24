# Filling in addresses in Crimson Online

Crimson Online can keep names, addresses, phone numbers and emails, and put them into the forms that ask for them.

## Using it

- After a form with a name and an address is sent, a line over the page offers to save them: **Save** or **Not Now**.
- Next time, choosing an empty box in such a form brings up a list of the saved ones, with a line saying which details would go in.
  Click one, or press **Down** and **Enter**. Nothing is put in before that, and what's typed already stays.
- **Menu → Addresses** lists them all, to add, change or remove.
- **Menu → Settings → Offer to Save Addresses** turns the offers off.
- A private window can use saved addresses, and never offers to save one.

## What it holds to

- They're in one file, `~/.local/share/redstaros/online-addresses.json`, which only its owner can read. It isn't encrypted. Nothing is
  sent anywhere but to the page that was chosen for it.
- Card numbers, birthdays and passwords are never kept with them.
- Only an encrypted page is offered any, or one on `localhost`. A form that would send it without encryption isn't filled in.
- A box the page hides is left out, and so is one that wasn't there when the list came up.
- Boxes in a frame inside a page are left alone. Many shops ask for the card in one, though not for the address.

## How it knows what a box is for

By the site's own word, HTML's [`autocomplete`](https://html.spec.whatwg.org/multipage/form-control-infrastructure.html#autofill).
Where there's none, by what the box is called in English, German, French or Spanish, and only when at least three boxes of an address are
together. It can be wrong about a form it hasn't been told about, so look it over before sending.

## The code

| File | What |
|---|---|
| `data/forms.js` | finds the boxes and fills them, in a script world the page can't reach |
| `src/form-model.vala` | the addresses and their file |
| `src/forms.vala` | the list, the offer and the Addresses window |
| `src/page-list.vala` | the list under a page's box, which saved passwords use too |

`test/form-test.vala` checks the file, and `test/run-selftest.sh` fills in forms on pages of its own.
