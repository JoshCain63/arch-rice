# arch-rice

<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/bf99d96a-fcd6-4367-b177-3aafbe4498ae" />

Simple, clean and designed around a laptop's keyboard first layout.

My niri + noctalia desktop for Arch-based systems, on the CachyOS repos and kernel.

```
git clone https://github.com/JoshCain63/arch-rice.git
cd arch-rice
./install.sh --dry-run   # preview
./install.sh
```

Run it as your normal user. Files it replaces are saved in `~/.rice-backup/`.
See `./install.sh --help` for options.

## Layout

| Path | Goes to |
|---|---|
| `packages/desktop.txt` | installed with pacman |
| `packages/laptop.txt` | installed with pacman if there is a battery |
| `home/` | `~` (`@HOME@` becomes your home directory) |
| `system/` | `/` |
| `dconf.ini` | loaded into dconf (GTK theme, fonts, cursor) |

## Notes

- The script switches to the CachyOS repos and kernel (`linux-cachyos`), using
  the official [repo script](https://mirror.cachyos.org/cachyos-repo.tar.xz).
  Use `--no-cachyos` to skip both.
- Your old kernel stays as a fallback. GRUB and EndeavourOS systemd-boot are
  updated for you; with any other bootloader, add the boot entry yourself.
  Once `uname -r` shows `cachyos`, you can remove the old one, for example with
  `sudo pacman -R linux linux-headers`.
- `auto-cpufreq` comes from the CachyOS repo, so `--no-cachyos` skips it.
- `--hibernate` makes lid close suspend, then hibernate after 20 minutes. It is
  off by default because it needs swap and a resume-capable initramfs.
- The TLP charge thresholds (40/90%) and the USB rule are for a ThinkPad T490.
- Enroll fingerprints with `fprintd-enroll`.
- Set your own weather location in `home/.config/noctalia/config.toml`.
