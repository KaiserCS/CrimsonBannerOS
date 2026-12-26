# crimson-hello and the Fish settings

Two things forked from [CachyOS](https://cachyos.org) on 26 Dec 2026:

| File | What it is | Forked from |
|---|---|---|
| `../crimson-hello` | repairs, tweaks and DNS in one command | [CachyOS Hello](https://github.com/CachyOS/CachyOS-Welcome) 0.28.2, commit `cd6748b`, GPL-3.0-or-later |
| `crimson-banner.fish` | the settings for the Fish shell | [cachyos-fish-config](https://github.com/CachyOS/cachyos-fish-config), commit `cc78c7f`, MIT (see [LICENSE](LICENSE)) |
| `done.fish` | a notice when a long command ends out of sight | [done](https://github.com/franciscolourenco/done) 1.19.1, unchanged, MIT |
| `config.fish` | given to new accounts, reads the settings above | cachyos-fish-config |

`crimson-banner-shell` installs all of it. `test-hello.sh` and `test.fish` check it, and run as the package is built.

## Using Fish

Bash stays the shell of new accounts. To change yours, run `chsh -s /usr/bin/fish` and sign in again. To try Fish
first, type `fish`. The ISO has it with `eza`, `bat` and `fastfetch`; elsewhere `sudo pacman -S fish eza bat fastfetch`.
Without the last three, Fish's own lists and manuals are used.

An account made before this has no `~/.config/fish/config.fish` of ours. To use the settings there:

```bash
mkdir -p ~/.config/fish
echo 'source /usr/share/crimson-banner/fish/crimson-banner.fish' >> ~/.config/fish/config.fish
```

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
