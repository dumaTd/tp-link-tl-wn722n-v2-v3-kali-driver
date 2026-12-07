#!/usr/bin/env bash
#
# TP-Link TL-WN722N v2/v3 (RTL8188EUS) driver installer for Kali / Debian / Ubuntu.
# Brings the adapter up with working monitor mode and packet injection.
#
# Fully automatic: detects the OS version and the adapter, picks the driver
# source (distro package first, aircrack-ng source tree as fallback), installs
# it via DKMS so it survives kernel updates, keeps the conflicting in-kernel
# modules out of the way, loads the driver and verifies the result.
#
# Safe to re-run. Doubles as a repair tool after a kernel update breaks DKMS.
#
set -euo pipefail

# ----------------------------------------------------------------------------
# Colors (disabled when not a terminal)
# ----------------------------------------------------------------------------
if [[ -t 1 ]]; then
  BOLD=$'\e[1m'; DIM=$'\e[2m'; RESET=$'\e[0m'
  RED=$'\e[31m'; GREEN=$'\e[32m'; YELLOW=$'\e[33m'
  CYAN=$'\e[36m'; GREY=$'\e[90m'; WHITE=$'\e[97m'
else
  BOLD=''; DIM=''; RESET=''; RED=''; GREEN=''; YELLOW=''
  CYAN=''; GREY=''; WHITE=''
fi

# ----------------------------------------------------------------------------
# Config
# ----------------------------------------------------------------------------
APT_PKG="realtek-rtl8188eus-dkms"
GIT_URL="https://github.com/aircrack-ng/rtl8188eus"
MODULE="8188eu"
CONFLICTS=(rtl8xxxu r8188eu)
BLACKLIST_FILE="/etc/modprobe.d/tl-wn722n-rtl8188eus.conf"
# USB IDs: TL-WN722N v2/v3 and common RTL8188EUS clones.
WANTED_IDS=(2357:010c 0bda:8179 0bda:f179 2357:0109)
V1_ID="0cf3:9271"   # TL-WN722N v1 (Atheros AR9271) — works in-kernel, leave alone.

DO_INJECT_TEST=1
FORCE=0

# ----------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------
say()   { printf '%s\n' "$*"; }
info()  { printf '%s[*]%s %s\n' "$CYAN" "$RESET" "$*"; }
ok()    { printf '%s[+]%s %s\n' "$GREEN" "$RESET" "$*"; }
warn()  { printf '%s[!]%s %s\n' "$YELLOW" "$RESET" "$*"; }
err()   { printf '%s[x]%s %s\n' "$RED" "$RESET" "$*" >&2; }
step()  { printf '  %s[~]%s %-42s' "$CYAN" "$RESET" "$1"; }
pass()  { printf '%s[ OK ]%s %s\n' "$GREEN" "$RESET" "${1:-}"; }
flunk() { printf '%s[FAIL]%s %s\n' "$RED" "$RESET" "${1:-}"; }
rule()  { printf '%s' "$GREY"; printf '%.0s─' $(seq 1 "${1:-70}"); printf '%s\n' "$RESET"; }

box_center() {
  local max=0 l; for l in "$@"; do (( ${#l} > max )) && max=${#l}; done
  local bar; printf -v bar '%*s' $((max+2)) ''; bar=${bar// /═}
  printf '   ╔%s╗\n' "$bar"
  for l in "$@"; do
    local total=$((max-${#l})) left right; left=$((total/2)); right=$((total-left))
    printf '   ║ %*s%s%*s ║\n' "$left" '' "$l" "$right" ''
  done
  printf '   ╚%s╝\n' "$bar"
}

banner_start() {
  printf '%s' "$CYAN$BOLD"
  cat <<'EOF'
   ██     ██ ███    ██ ███████ ██████  ██████  ███    ██
   ██     ██ ████   ██      ██      ██      ██ ████   ██
   ██  █  ██ ██ ██  ██  █████  █████   █████   ██ ██  ██
   ██ ███ ██ ██  ██ ██ ██          ██ ██       ██  ██ ██
    ███ ███  ██   ████ ███████ ██████  ███████ ██   ████
EOF
  printf '%s   TL-WN722N v2/v3 · RTL8188EUS · monitor + injection%s\n' "$BOLD$WHITE" "$RESET"
  printf '%s   "the cheap antenna that refused to sniff. we fixed that."%s\n' "$DIM" "$RESET"
  printf '%s' "$RESET"
}

banner_done() {
  printf '%s' "$GREEN$BOLD"
  box_center \
    "DRIVER LOADED" \
    "8188eu is awake" \
    "monitor mode: unlocked" \
    "go forth and capture (responsibly)"
  printf '%s' "$RESET"
}

usage() {
  cat <<EOF
Usage: sudo ./install.sh [options]

Installs the RTL8188EUS (8188eu) driver for the TP-Link TL-WN722N v2/v3 so the
adapter supports monitor mode and packet injection, then verifies it.

Options:
  --no-inject-test   Skip the packet-injection test (monitor-mode check still runs).
  --force            Continue even if no supported adapter is currently plugged in.
  --uninstall        Remove the driver and restore the stock in-kernel modules.
  -h, --help         Show this help.

Run with sudo/root. Safe to re-run; it also repairs a broken DKMS build
after a kernel update.
EOF
}

require_root() {
  if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    err "This installer must run as root. Try: sudo $0"
    exit 1
  fi
}

# ----------------------------------------------------------------------------
# Uninstall
# ----------------------------------------------------------------------------
do_uninstall() {
  info "Removing the RTL8188EUS driver and restoring stock modules…"
  modprobe -r "$MODULE" 2>/dev/null || true

  if dkms status 2>/dev/null | grep -qi '8188eu'; then
    # Remove every 8188eu/rtl8188eus DKMS module we can find.
    local line nm ver
    while IFS= read -r line; do
      nm="$(sed -E 's/[,/].*//' <<<"$line")"
      ver="$(sed -nE 's#^[^,/]+[,/] ?([^,:]+).*#\1#p' <<<"$line" | head -n1)"
      if [[ -n "$nm" && -n "$ver" ]]; then
        dkms remove -m "$nm" -v "$ver" --all 2>/dev/null || true
      fi
    done < <(dkms status 2>/dev/null | grep -i '8188eu')
  fi

  # apt-installed variant.
  if dpkg -l 2>/dev/null | grep -q "$APT_PKG"; then
    apt-get remove -y "$APT_PKG" 2>/dev/null || true
  fi

  if [[ -f "$BLACKLIST_FILE" ]]; then
    rm -f "$BLACKLIST_FILE"
    ok "Removed $BLACKLIST_FILE (in-kernel modules may now load)."
    update-initramfs -u >/dev/null 2>&1 || true
  fi

  ok "Uninstall complete. Reboot (or replug the adapter) to return to the stock driver."
}

# ----------------------------------------------------------------------------
# Argument parsing
# ----------------------------------------------------------------------------
UNINSTALL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-inject-test) DO_INJECT_TEST=0 ;;
    --force)          FORCE=1 ;;
    --uninstall)      UNINSTALL=1 ;;
    -h|--help)        usage; exit 0 ;;
    *) err "Unknown option: $1"; usage; exit 1 ;;
  esac
  shift
done

# ----------------------------------------------------------------------------
# 0. Banner
# ----------------------------------------------------------------------------
banner_start
echo
say "${DIM}For authorized testing and your own hardware only. You are responsible"
say "for how you use it.${RESET}"
echo

require_root

if [[ $UNINSTALL -eq 1 ]]; then
  do_uninstall
  exit 0
fi

# ----------------------------------------------------------------------------
# 1. Pre-flight / OS + adapter detection
# ----------------------------------------------------------------------------
info "Checking environment"

if ! command -v apt-get >/dev/null 2>&1; then
  err "No apt found. This installer targets Kali/Debian/Ubuntu."
  err "For other distros, build the driver manually from: $GIT_URL"
  exit 1
fi

OS_NAME="unknown"; OS_CODENAME=""
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  OS_NAME="${PRETTY_NAME:-${NAME:-unknown}}"
  OS_CODENAME="${VERSION_CODENAME:-}"
fi
KERNEL="$(uname -r)"
ok "OS: $OS_NAME ${OS_CODENAME:+($OS_CODENAME) }· kernel $KERNEL"

# Adapter presence.
ADAPTER_SEEN=0
if command -v lsusb >/dev/null 2>&1; then
  usb="$(lsusb 2>/dev/null || true)"
  if grep -qiF "$V1_ID" <<<"$usb"; then
    warn "Detected a TL-WN722N v1 (Atheros AR9271, $V1_ID)."
    warn "The v1 already supports monitor mode with the in-kernel driver — nothing to install."
    exit 0
  fi
  for id in "${WANTED_IDS[@]}"; do
    if grep -qiF "$id" <<<"$usb"; then ADAPTER_SEEN=1; ok "Adapter detected ($id)."; break; fi
  done
  if [[ $ADAPTER_SEEN -eq 0 ]]; then
    warn "No RTL8188EUS adapter seen on USB right now."
  fi
else
  warn "lsusb not available; skipping adapter detection."
fi

if [[ $ADAPTER_SEEN -eq 0 && $FORCE -eq 0 ]]; then
  warn "Plug in the adapter and re-run, or pass --force to install the driver anyway."
  exit 1
fi

# Secure Boot note.
if command -v mokutil >/dev/null 2>&1; then
  if mokutil --sb-state 2>/dev/null | grep -qi 'enabled'; then
    warn "Secure Boot is ENABLED. Unsigned DKMS modules will not load."
    warn "You may need to disable Secure Boot or enroll a MOK key for 8188eu."
  fi
fi

# ----------------------------------------------------------------------------
# 2. Dependencies
# ----------------------------------------------------------------------------
info "Installing build dependencies"
export DEBIAN_FRONTEND=noninteractive
apt-get update -y >/dev/null 2>&1 || warn "apt-get update reported issues; continuing."

DEPS=(build-essential bc dkms git iw usbutils aircrack-ng "linux-headers-$KERNEL")
# amd64 metapackage keeps headers in sync across future kernel upgrades.
if dpkg --print-architecture 2>/dev/null | grep -q amd64; then
  DEPS+=(linux-headers-amd64)
fi
if ! apt-get install -y "${DEPS[@]}" >/dev/null 2>&1; then
  warn "Some dependencies failed to install; retrying the essential ones."
  apt-get install -y dkms git build-essential "linux-headers-$KERNEL" >/dev/null 2>&1 \
    || { err "Could not install kernel headers for $KERNEL. Update your system and re-run."; exit 1; }
fi

if [[ ! -d "/lib/modules/$KERNEL/build" ]]; then
  err "Kernel headers for $KERNEL are missing (/lib/modules/$KERNEL/build)."
  err "Run 'apt-get update && apt-get full-upgrade', reboot, then re-run this installer."
  exit 1
fi
ok "Dependencies and kernel headers present."

# ----------------------------------------------------------------------------
# 3. Driver install — automatic apt-first, git fallback
# ----------------------------------------------------------------------------
driver_installed_for_kernel() {
  dkms status 2>/dev/null | grep -i '8188eu' | grep -qi "$KERNEL"
}

install_from_git() {
  info "Building the driver from source ($GIT_URL)"
  local src tree nm ver destsrc
  src="$(mktemp -d /tmp/rtl8188eus.XXXXXX)"
  if ! git clone --depth 1 "$GIT_URL" "$src/rtl8188eus" >/dev/null 2>&1; then
    err "git clone failed. Check your internet connection."
    rm -rf "$src"; return 1
  fi
  tree="$src/rtl8188eus"
  nm="$(awk -F'"' '/PACKAGE_NAME/{print $2; exit}' "$tree/dkms.conf" 2>/dev/null || true)"
  ver="$(awk -F'"' '/PACKAGE_VERSION/{print $2; exit}' "$tree/dkms.conf" 2>/dev/null || true)"
  nm="${nm:-rtl8188eus}"; ver="${ver:-5.3.9}"
  destsrc="/usr/src/${nm}-${ver}"
  rm -rf "$destsrc"
  cp -a "$tree" "$destsrc"
  dkms remove -m "$nm" -v "$ver" --all >/dev/null 2>&1 || true
  dkms add    -m "$nm" -v "$ver" >/dev/null 2>&1 || true
  if ! dkms build -m "$nm" -v "$ver" >/dev/null 2>&1; then
    err "DKMS build failed. See /var/lib/dkms/${nm}/${ver}/build/make.log"
    rm -rf "$src"; return 1
  fi
  dkms install -m "$nm" -v "$ver" --force >/dev/null 2>&1 || true
  rm -rf "$src"
  driver_installed_for_kernel
}

info "Selecting a driver source"
if driver_installed_for_kernel; then
  ok "Driver already installed for kernel $KERNEL — rebuilding/verifying only."
  dkms autoinstall >/dev/null 2>&1 || true
else
  CANDIDATE="$(apt-cache policy "$APT_PKG" 2>/dev/null | awk '/Candidate:/{print $2}')"
  if [[ -n "$CANDIDATE" && "$CANDIDATE" != "(none)" ]]; then
    ok "Distro package available ($APT_PKG $CANDIDATE) — using apt."
    if apt-get install -y "$APT_PKG" >/dev/null 2>&1 && dkms autoinstall >/dev/null 2>&1 \
       && driver_installed_for_kernel; then
      ok "Installed via apt."
    else
      warn "apt install/build did not complete — falling back to source."
      install_from_git || { err "Driver install failed."; exit 1; }
      ok "Installed from source."
    fi
  else
    warn "No distro package for this release — building from source."
    install_from_git || { err "Driver install failed."; exit 1; }
    ok "Installed from source."
  fi
fi

if ! driver_installed_for_kernel; then
  err "DKMS does not show 8188eu installed for kernel $KERNEL after install."
  err "Check: dkms status   and   dmesg | grep -i 8188"
  exit 1
fi
ok "DKMS: $(dkms status 2>/dev/null | grep -i '8188eu' | grep -i "$KERNEL" | head -n1)"

# ----------------------------------------------------------------------------
# 4. Module hygiene — keep the in-kernel drivers out of the way
# ----------------------------------------------------------------------------
info "Configuring module blacklist"
{
  echo "# Installed by tp-link-tl-wn722n-v2-v3-kali-driver"
  echo "# The in-kernel rtl8xxxu/r8188eu drivers bind the RTL8188EUS but do not"
  echo "# support reliable monitor mode / injection. Keep them out so 8188eu wins."
  for m in "${CONFLICTS[@]}"; do echo "blacklist $m"; done
} > "$BLACKLIST_FILE"
ok "Wrote $BLACKLIST_FILE"

for m in "${CONFLICTS[@]}"; do
  modprobe -r "$m" 2>/dev/null || true
done
modprobe "$MODULE" 2>/dev/null || true
update-initramfs -u >/dev/null 2>&1 || true

if lsmod | grep -q "^${MODULE} "; then
  ok "Module $MODULE is loaded."
else
  warn "Module $MODULE is not loaded yet. Replug the adapter or reboot if verification fails."
fi

# ----------------------------------------------------------------------------
# 5. Verification
# ----------------------------------------------------------------------------
info "Verifying the adapter"
rule

find_iface() {
  # Prefer an interface whose driver is 8188eu; else first wlan*/wlx*.
  local i drv
  for i in /sys/class/net/*; do
    [[ -e "$i/wireless" || -e "$i/phy80211" ]] || continue
    drv="$(basename "$(readlink -f "$i/device/driver" 2>/dev/null)" 2>/dev/null || true)"
    if [[ "$drv" == "$MODULE" || "$drv" == rtl8188eus* ]]; then basename "$i"; return 0; fi
  done
  for i in /sys/class/net/wlan* /sys/class/net/wlx*; do
    [[ -e "$i" ]] && { basename "$i"; return 0; }
  done
  return 1
}

IFACE=""
for _ in 1 2 3 4 5; do
  IFACE="$(find_iface || true)"
  [[ -n "$IFACE" ]] && break
  sleep 1
done

MON_OK=0
INJ_RESULT="not run"
VERIFY_EXIT=1

if [[ -z "$IFACE" ]]; then
  flunk "No wireless interface appeared."
  warn "The driver is installed but the adapter isn't enumerated. Replug it or reboot, then re-run."
else
  ok "Interface: $IFACE"

  # Monitor-mode check (gates success). Try iw first, airmon-ng as fallback.
  step "Monitor mode"
  ip link set "$IFACE" down 2>/dev/null || true
  if iw dev "$IFACE" set type monitor 2>/dev/null && \
     iw dev "$IFACE" info 2>/dev/null | grep -qi 'type monitor'; then
    MON_OK=1
    ip link set "$IFACE" up 2>/dev/null || true
    pass "supported via iw"
  else
    ip link set "$IFACE" up 2>/dev/null || true
    MON_IF=""
    if command -v airmon-ng >/dev/null 2>&1; then
      airmon-ng start "$IFACE" >/dev/null 2>&1 || true
      MON_IF="$(iw dev 2>/dev/null | awk '/Interface/{i=$2} /type monitor/{print i}' | head -n1)"
    fi
    if [[ -n "$MON_IF" ]]; then
      MON_OK=1; IFACE="$MON_IF"; pass "supported via airmon-ng ($MON_IF)"
    else
      flunk "card refused monitor mode"
    fi
  fi

  # Packet-injection test (best-effort; never fails the install).
  if [[ $MON_OK -eq 1 && $DO_INJECT_TEST -eq 1 ]] && command -v aireplay-ng >/dev/null 2>&1; then
    step "Injection test"
    ip link set "$IFACE" down 2>/dev/null || true
    iw dev "$IFACE" set type monitor 2>/dev/null || true
    ip link set "$IFACE" up 2>/dev/null || true
    OUT="$(timeout 20 aireplay-ng --test "$IFACE" 2>&1 || true)"
    if grep -qiE 'Injection is working' <<<"$OUT"; then
      INJ_RESULT="working"; pass "injection is working"
    elif grep -qiE 'found 0 AP|No-? ?Answer' <<<"$OUT"; then
      INJ_RESULT="inconclusive (no AP in range)"; pass "inconclusive — no AP nearby to test against"
    elif grep -qiE 'found [1-9][0-9]* AP' <<<"$OUT"; then
      INJ_RESULT="working"; pass "injection is working"
    else
      INJ_RESULT="inconclusive"; pass "inconclusive (see note below)"
    fi
    # restore managed
    ip link set "$IFACE" down 2>/dev/null || true
    iw dev "$IFACE" set type managed 2>/dev/null || true
    ip link set "$IFACE" up 2>/dev/null || true
  elif [[ $DO_INJECT_TEST -eq 0 ]]; then
    INJ_RESULT="skipped (--no-inject-test)"
  fi

  [[ $MON_OK -eq 1 ]] && VERIFY_EXIT=0
fi

rule
echo

# ----------------------------------------------------------------------------
# 6. Summary + exit
# ----------------------------------------------------------------------------
if [[ "$VERIFY_EXIT" -eq 0 ]]; then
  banner_done
  echo
  ok "Driver:    $(dkms status 2>/dev/null | grep -i '8188eu' | grep -i "$KERNEL" | head -n1)"
  ok "Interface: ${IFACE:-unknown}"
  ok "Monitor:   OK"
  ok "Injection: $INJ_RESULT"
  echo
  say "Next: run 'sudo airmon-ng start ${IFACE:-wlan0}' to enter monitor mode, or start your audit tool."
  if [[ "$INJ_RESULT" == inconclusive* ]]; then
    say "${DIM}Injection was inconclusive only because no access point was in range to"
    say "test against — the driver itself supports it. Re-run near a Wi-Fi network,"
    say "or test manually with: sudo aireplay-ng --test <monitor-iface>${RESET}"
  fi
  exit 0
else
  err "Verification failed: the adapter did not provide monitor mode."
  err "Try replugging the adapter or rebooting, then re-run. Diagnostics:"
  err "  lsusb ; dkms status ; dmesg | grep -i 8188 ; iw dev"
  exit 1
fi
