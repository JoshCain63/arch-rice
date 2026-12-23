#!/usr/bin/env bash
# Installs the packages and configs in this repo. See README.md.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="$HOME/.rice-backup/$STAMP"
# For testing: write system files under this directory, without sudo.
SYSROOT="${SYSROOT:-}"

DRY=0 PACKAGES=1 CACHYOS=1 HOMECFG=1 SYSTEM=1 HIBERNATE=0
WARNINGS=()

usage() {
  cat <<'USAGE'
Usage: ./install.sh [options]

  --dry-run       Show what would happen, change nothing
  --no-packages   Skip pacman, including the CachyOS repos and kernel
  --no-cachyos    Keep your current repos and kernel
  --no-home       Skip the configs in your home directory
  --no-system     Skip /etc and services
  --hibernate     Also set lid close to suspend, then hibernate (needs swap)
  -h, --help      Show this help

Run it as your normal user. It calls sudo when needed.
Replaced files are saved in ~/.rice-backup/<timestamp>/.
USAGE
}

say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; WARNINGS+=("$*"); }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

run() {
  if ((DRY)); then printf 'would run: %s\n' "$*"; else "$@"; fi
}
# Run as root, or as the current user when testing with SYSROOT.
root() {
  if [[ -n $SYSROOT ]]; then run "$@"; else run sudo "$@"; fi
}

while (($#)); do
  case $1 in
    --dry-run) DRY=1 ;;
    --no-packages) PACKAGES=0 ;;
    --no-cachyos) CACHYOS=0 ;;
    --no-home) HOMECFG=0 ;;
    --no-system) SYSTEM=0 ;;
    --hibernate) HIBERNATE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done

((EUID != 0)) || die "run this as your normal user, not root"
command -v pacman >/dev/null || die "pacman not found; this is for Arch-based systems"

has_battery() { compgen -G '/sys/class/power_supply/BAT*' >/dev/null; }
is_intel() { grep -q GenuineIntel /proc/cpuinfo; }
installed() { pacman -Qq "$1" >/dev/null 2>&1; }

has_cachyos_repo() { grep -q '^\[cachyos\]' "$SYSROOT/etc/pacman.conf"; }

add_cachyos_repo() {
  local tmp url=https://mirror.cachyos.org/cachyos-repo.tar.xz
  say "Adding the CachyOS repos"
  if has_cachyos_repo; then
    echo "Already enabled."
    return 0
  fi
  if ! /lib/ld-linux-x86-64.so.2 --help | grep -q 'x86-64-v3 (supported'; then
    warn "this CPU lacks x86-64-v3, so the CachyOS repos and kernel were skipped"
    return 0
  fi
  if ((DRY)); then
    echo "would run the official CachyOS repo script from $url"
    return 0
  fi
  # The official script picks the repos for this CPU, trusts the CachyOS key,
  # installs their pacman and saves the old config as /etc/pacman.conf.bak.
  tmp="$(mktemp -d)"
  curl -fsSL --proto '=https' "$url" -o "$tmp/repo.tar.xz" ||
    die "could not download $url (use --no-cachyos to go without it)"
  tar -xf "$tmp/repo.tar.xz" -C "$tmp"
  (cd "$tmp/cachyos-repo" && root ./cachyos-repo.sh --install) ||
    warn "the CachyOS repo script reported a problem"
  rm -rf "$tmp"
  has_cachyos_repo || die "the CachyOS repos were not added (use --no-cachyos to go without them)"
}

install_kernel() {
  say "Installing the CachyOS kernel"
  if installed linux-cachyos && installed linux-cachyos-headers; then
    echo "Already installed."
    return 0
  fi
  if ! has_cachyos_repo && ((!DRY)); then return 0; fi
  root pacman -S --needed linux-cachyos linux-cachyos-headers

  # The old kernel stays installed as a fallback.
  if installed kernel-install-for-dracut; then
    : # EndeavourOS: a pacman hook adds the boot entry
  elif installed grub; then
    root grub-mkconfig -o /boot/grub/grub.cfg ||
      warn "could not update GRUB; do that before rebooting"
  else
    warn "add a boot entry for vmlinuz-linux-cachyos; your bootloader was not updated"
  fi
  warn "choose the CachyOS kernel in the boot menu, then check with 'uname -r'"
}

install_packages() {
  local lists=("$REPO/packages/desktop.txt") wanted=() available=() pkg
  if has_battery; then lists+=("$REPO/packages/laptop.txt"); fi
  mapfile -t wanted < <(sed -E 's/#.*//; s/[[:space:]]+//g; /^$/d' "${lists[@]}")

  if ((CACHYOS)); then add_cachyos_repo; fi

  say "Updating the system"
  # A full upgrade first: installing against stale databases can break Arch.
  root pacman -Syu

  if ((CACHYOS)); then install_kernel; fi

  say "Installing packages"
  for pkg in "${wanted[@]}"; do
    if [[ $pkg == throttled ]] && ! is_intel; then continue; fi
    if installed "$pkg"; then continue; fi
    if pacman -Sp "$pkg" >/dev/null 2>&1; then
      available+=("$pkg")
    elif ((DRY && CACHYOS)) && ! has_cachyos_repo; then
      echo "$pkg: not in your current repos, will check again once CachyOS is added"
    else
      warn "$pkg is not in your enabled repos, skipped"
    fi
  done
  if ((${#available[@]})); then
    root pacman -S --needed "${available[@]}"
  else
    echo "Everything available is already installed."
  fi
}

# install_file SRC DEST MODE [root]
install_file() {
  local src=$1 dest=$2 mode=$3 as=${4:-user} tmp
  local do=run
  if [[ $as == root ]]; then do=root; fi

  tmp="$(mktemp)"
  # @HOME@ stands for the home directory in configs that need absolute paths.
  if grep -Iq . "$src"; then
    sed "s|@HOME@|$HOME|g" "$src" >"$tmp"
  else
    cp "$src" "$tmp"
  fi

  if [[ -f $dest ]] && cmp -s "$tmp" "$dest"; then
    rm -f "$tmp"
    return 0
  fi
  echo "  $dest"
  if ((!DRY)); then
    if [[ -e $dest || -L $dest ]]; then
      mkdir -p "$BACKUP$(dirname "$dest")"
      cp -a "$dest" "$BACKUP$dest"
    fi
    # Replace symlinks instead of writing through them.
    if [[ -L $dest ]]; then "$do" rm "$dest"; fi
    if [[ $as == root ]]; then
      root install -Dm"$mode" "$tmp" "$dest"
    else
      mkdir -p "$(dirname "$dest")"
      install -m"$mode" "$tmp" "$dest"
    fi
  fi
  rm -f "$tmp"
}

install_home() {
  local src rel
  say "Installing home configs"
  while IFS= read -r -d '' src; do
    rel=${src#"$REPO/home/"}
    install_file "$src" "$HOME/$rel" 644
  done < <(find "$REPO/home" -type f -print0 | sort -z)

  if command -v dconf >/dev/null; then
    if ((!DRY)); then
      mkdir -p "$BACKUP"
      dconf dump / >"$BACKUP/dconf.ini" 2>/dev/null || true
    fi
    if ((DRY)); then
      echo "would load dconf.ini"
    elif ! dconf load / <"$REPO/dconf.ini"; then
      warn "could not load dconf.ini; run 'dconf load / < dconf.ini' after logging in"
    fi
  fi

  if [[ -f /usr/share/applications/librewolf.desktop ]]; then
    run xdg-mime default librewolf.desktop x-scheme-handler/http \
      x-scheme-handler/https text/html application/xhtml+xml
  fi
}

system_file() { install_file "$REPO/system$1" "$SYSROOT$1" 644 root; }

enable_unit() {
  if [[ -n $SYSROOT ]]; then echo "  (test) enable $1"; return 0; fi
  root systemctl enable "$1" || warn "could not enable $1"
}

set_browser() {
  local file="$SYSROOT/etc/environment" tmp
  if ! [[ -x /usr/bin/librewolf ]]; then return 0; fi
  tmp="$(mktemp)"
  if [[ -f $file ]]; then sed '/^BROWSER=/d' "$file" >"$tmp"; fi
  echo 'BROWSER=librewolf' >>"$tmp"
  if ! grep -qx 'BROWSER=librewolf' "$file" 2>/dev/null; then
    install_file "$tmp" "$file" 644 root
  fi
  rm -f "$tmp"
}

install_greeter() {
  local current answer
  if ! installed noctalia-greeter || ! installed greetd; then
    warn "greetd or noctalia-greeter is missing, login screen left alone"
    return 0
  fi
  current="$(readlink -e /etc/systemd/system/display-manager.service 2>/dev/null || true)"
  current=${current##*/}
  if [[ -z $SYSROOT && -n $current && $current != greetd.service ]]; then
    if ((DRY)); then
      echo "would ask before replacing $current with greetd"
      return 0
    fi
    read -rp "Replace the $current login screen with greetd + noctalia? [y/N] " answer || answer=n
    if [[ ! $answer =~ ^[Yy]$ ]]; then
      warn "kept $current; greetd was not set up"
      return 0
    fi
    root systemctl disable "$current"
  fi
  system_file /etc/greetd/config.toml
  if [[ -z $SYSROOT ]]; then
    root /usr/share/noctalia-greeter/setup_greeter_system.sh ||
      warn "noctalia greeter setup reported a problem"
  fi
  enable_unit greetd.service
}

install_hibernate() {
  if ! swapon --show=TYPE --noheadings | grep -qE 'file|partition'; then
    warn "no disk swap found, so hibernation was not set up"
    return 0
  fi
  system_file /etc/systemd/logind.conf.d/50-rice.conf
  system_file /etc/systemd/sleep.conf.d/50-rice.conf
  if installed dracut; then
    system_file /etc/dracut.conf.d/resume.conf
    warn "rebuild your initramfs for hibernation (EndeavourOS: sudo dracut-rebuild)"
  else
    warn "make sure your initramfs supports resume (mkinitcpio: systemd or resume hook)"
  fi
  warn "test 'systemctl hibernate' with your work saved before relying on it"
}

install_system() {
  say "Installing system configs"
  set_browser
  if has_battery; then
    if installed tlp; then
      system_file /etc/tlp.d/50-rice.conf
      if systemctl is-enabled --quiet power-profiles-daemon.service 2>/dev/null; then
        warn "power-profiles-daemon is enabled and conflicts with TLP; disable one"
      fi
      enable_unit tlp.service
    fi
    if installed fprintd; then
      system_file /etc/systemd/system/fprintd-stop-before-sleep.service
      enable_unit fprintd-stop-before-sleep.service
    fi
    system_file /etc/udev/rules.d/99-usb-autosuspend.rules
    if installed auto-cpufreq; then enable_unit auto-cpufreq.service; fi
    if is_intel; then
      if installed thermald; then enable_unit thermald.service; fi
      if installed throttled; then enable_unit throttled.service; fi
    fi
  fi
  if ((HIBERNATE)); then install_hibernate; fi
  install_greeter
}

if ((PACKAGES)); then install_packages; fi
if ((HOMECFG)); then install_home; fi
if ((SYSTEM)); then install_system; fi

say "Done"
if [[ -d $BACKUP ]]; then echo "Replaced files were saved in $BACKUP"; fi
if ((${#WARNINGS[@]})); then
  echo "Things to look at:"
  printf '  - %s\n' "${WARNINGS[@]}"
fi
if ((!DRY)); then echo "Reboot, then pick niri on the login screen."; fi
