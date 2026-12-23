# arch-rice

My niri + noctalia desktop for Arch-based systems.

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

- `auto-cpufreq` is in the CachyOS repo or the AUR. The script skips it if no
  enabled repo has it.
- `--hibernate` makes lid close suspend, then hibernate after 20 minutes. It is
  off by default because it needs swap and a resume-capable initramfs.
- The TLP charge thresholds (40/90%) and the USB rule are for a ThinkPad T490.
- Enroll fingerprints with `fprintd-enroll`.
- Set your own weather location in `home/.config/noctalia/config.toml`.
