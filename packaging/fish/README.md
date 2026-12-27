# crimson-hello and the Fish settings

Two things forked from [CachyOS](https://cachyos.org) on 26 Dec 2026:

| File | What it is | Forked from |
|---|---|---|
| `../crimson-hello` | repairs, tweaks and DNS in one command | [CachyOS Hello](https://github.com/CachyOS/CachyOS-Welcome) 0.28.2, commit `cd6748b`, GPL-3.0-or-later |
| `crimson-banner.fish` | the settings for the Fish shell | [cachyos-fish-config](https://github.com/CachyOS/cachyos-fish-config), commit `cc78c7f`, MIT (see [LICENSE](LICENSE)) |
| `style.fish`, `star.txt`, `fastfetch.jsonc` | [the look](#the-look) | our own |
| `done.fish` | a notice when a long command ends out of sight | [done](https://github.com/franciscolourenco/done) 1.19.1, unchanged, MIT |
| `config.fish` | given to new accounts by the ISO (`tools/iso.sh`), reads the settings above. The package keeps it out of `/etc/skel`, where cachyos-fish-config has its own | cachyos-fish-config |

`crimson-banner-shell` installs all of it. `test-hello.sh` and `test.fish` check it, and run as the package is built.

## Using Fish

Fish is the shell of accounts made by the installer, in Settings → Users afterwards, and in the live session. Root keeps
Bash. An update changes nobody's shell. To switch an account you already have:

```bash
sudo pacman -S --needed fish eza bat fastfetch
mkdir -p ~/.config/fish
echo 'source /usr/share/crimson-banner/fish/crimson-banner.fish' >> ~/.config/fish/config.fish
chsh -s /usr/bin/fish
```

Then sign in again. `chsh -s /bin/bash` goes back. Fish's language isn't Bash's: a line copied from a guide that Fish
doesn't take runs with `bash -c '…'`. Scripts name their own shell and aren't affected.

## The look

`style.fish` has the prompt, the colours and the greeting:

- **The prompt** starts with a red star. After it come the folder, the git branch (`*` changed, `+`
  staged, `↑1` commits to push), a failed command's code, and how long it took from 3 seconds up. The name and computer
  show only over SSH, and `root` for root.
- **The greeting** is a larger red star (`star.txt`) beside the computer's details (`fastfetch.jsonc`). A small
  window and the text console get one line.
- **The colours** are the terminal's own sixteen, except the star's red, so they follow Terminal's scheme: phosphor, light or dark.

A prompt or greeting saved in `~/.config/fish/functions` is used in place of ours. `config.fish` shows how to choose others.

## crimson-hello

`crimson-hello --help` lists the commands. What differs from CachyOS Hello:

- It is a Bash script. Upstream is a GTK 3 window and command line in Rust, with these steps compiled in.
- `remove-lock` refuses while a program holds pacman's lock. Upstream removes it regardless.
- `reset-keyrings` keeps the old keyring and puts it back when a step fails. It trusts this project's key again, in
  place of CachyOS's.
- `rank-mirrors` times the mirrors archlinux.org lists, with pacman-contrib's `rankmirrors`, in place of
  `cachyos-rate-mirrors`. The previous list stays in `mirrorlist.old`.
- `dns set` leaves out the network's own servers, so that no questions go to them. `--dot` refuses when
  systemd-resolved isn't there to encrypt them. The named servers are the two that non-profits run, out of upstream's
  sixteen. Any other can be set by its addresses.
- Turning a tweak off leaves its package installed.
- Left out, because they need CachyOS's own packages or another desktop: the gaming, VRAM and Easy Anti-Cheat
  packages, `bpftune`, the update notifier (Settings has ours), KWin's debug window, the package installer and the
  kernel manager. Also left out are WinBoat, which adds a person to the `docker` group (the same as root), and DNS
  over HTTPS and QUIC, which need another service running.

## The Fish settings

What differs from CachyOS's:

- `tb` is gone. It sent whatever it was given to termbin.com, for anyone to read.
- `update`, `mirror`, `cleanup` and `fixpacman` go through `crimson-hello`.
- Nothing is kept in Fish's universal variables, which would outlast the settings.
- `copy` works on folders. Upstream calls `trim-right`, which Fish doesn't have.
- `untar` opens any kind of archive, not only gzip.
- Names for programs that aren't installed aren't made.
- `done.fish` asks redstar-comp which window is in front (`focused`, on its socket).
- The pure prompt, autopair and Fisher aren't included. The first two are only in CachyOS's repository.
