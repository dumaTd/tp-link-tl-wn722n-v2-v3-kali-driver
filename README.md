# TP-Link TL-WN722N v2 / v3 — monitor mode & packet injection driver (Kali / Debian / Ubuntu)

One command to make the **TP-Link TL-WN722N v2/v3** (Realtek **RTL8188EUS**
chipset) work for **monitor mode** and **packet injection** on Kali Linux,
Debian, and Ubuntu. The script installs the `8188eu` driver via DKMS, keeps the
conflicting in-kernel drivers out of the way, and verifies the result.

The **v1** of this adapter (Atheros AR9271) already works out of the box — this
project is for the **v2 and v3**, which ship with a Realtek chip that the
in-kernel drivers don't drive well for wireless auditing.


**Project page:** https://dumatd.github.io/tp-link-tl-wn722n-v2-v3-kali-driver/

## Demo

![Installing the RTL8188EUS (8188eu) driver on the TP-Link TL-WN722N v2/v3 and verifying monitor mode and packet injection](docs/demo.gif)

## Why this exists

The TL-WN722N is the cheapest, most widely available adapter for Wi-Fi security
work, but TP-Link quietly switched the v2/v3 from the Atheros AR9271 to the
Realtek RTL8188EUS. On a fresh install these versions give you no reliable
monitor mode or injection, and the fix involves DKMS, kernel headers, module
blacklisting, and a rebuild after every kernel update. This script does all of
that automatically, and can be re-run to repair the driver after a kernel upgrade.

## Supported hardware

| Version | Chipset | USB ID | Status |
|---------|---------|--------|--------|
| v2 / v3 | Realtek RTL8188EUS | `2357:010c` | **This script** |
| v1      | Atheros AR9271     | `0cf3:9271` | Works in-kernel (nothing to do) |

Check which one you have:

```bash
lsusb | grep -i -E '2357:010c|0cf3:9271'
```

Also works for many RTL8188EUS clone dongles (same chipset) that report
`0bda:8179` / `0bda:f179`.

## Requirements

- Kali Linux, Debian, or Ubuntu (anything with `apt`).
- Internet access (to fetch the driver and kernel headers).
- Root privileges.

## Install

```bash
git clone https://github.com/dumaTd/tp-link-tl-wn722n-v2-v3-kali-driver
cd tp-link-tl-wn722n-v2-v3-kali-driver
sudo ./install.sh
```

### Quick install (one-liner)

```bash
curl -fsSL https://raw.githubusercontent.com/dumaTd/tp-link-tl-wn722n-v2-v3-kali-driver/main/install.sh | sudo bash
```

> Convenient, but it runs a remote script as root. If you'd rather read the
> script before running it (recommended), use the `git clone` method above.

Options:

- `--no-inject-test` — skip the packet-injection test (the monitor-mode check still runs).
- `--force` — install the driver even if the adapter isn't plugged in yet.
- `--uninstall` — remove the driver and restore the stock in-kernel modules.
- `-h`, `--help` — show help.

## What it does

1. Detects your OS version, kernel, and the adapter (and bows out if it sees a v1).
2. Installs build dependencies and the matching kernel headers (plus the
   `linux-headers` metapackage, so future kernels keep building automatically).
3. Installs the `realtek-rtl8188eus` driver from your distro's package when it's
   available, and otherwise builds it from the
   [aircrack-ng/rtl8188eus](https://github.com/aircrack-ng/rtl8188eus) source —
   the choice is automatic.
4. Blacklists the in-kernel `rtl8xxxu` / `r8188eu` modules (in its own file,
   `/etc/modprobe.d/tl-wn722n-rtl8188eus.conf`) and loads `8188eu`.
5. Verifies monitor mode, and runs a best-effort injection test.

It's idempotent — safe to run again any time, including after a kernel update
that breaks the build.

## Verifying it yourself

```bash
sudo airmon-ng start wlan0            # enter monitor mode
sudo aireplay-ng --test wlan0mon      # test injection against nearby APs
```

An injection test needs an access point in range; "inconclusive, no AP in
range" means the driver is fine, there was just nothing nearby to test against.

## Common errors this fixes

If you've hit any of these on a TL-WN722N v2/v3, this is the fix:

- `monitor mode: Operation not supported` / `Set Mode : 8B06 ... SET failed on device ; Invalid argument`
- `airmon-ng` starts but injection fails, or `aireplay-ng --test` reports the card can't inject
- Monitor mode worked, then **stopped working after a system or kernel update**
- `iwconfig wlan0 mode monitor` returns `Error for wireless request "Set Mode" (8B06)`

## Troubleshooting

- **Interface doesn't appear:** replug the adapter or reboot, then re-run the
  script. The blacklist takes full effect after a reboot.
- **"monitor mode not allowed" / "Set Mode (8B06)" / "Invalid argument":** the
  stock driver is loaded. Run `sudo ./install.sh` so the patched `8188eu`
  driver takes over, then reboot.
- **After a kernel update it stops working:** just run `sudo ./install.sh`
  again — it rebuilds the DKMS module for the new kernel.
- **Secure Boot:** unsigned DKMS modules won't load with Secure Boot enabled.
  Disable Secure Boot or enroll a MOK key for `8188eu`.
- **NetworkManager keeps grabbing the interface:** `sudo airmon-ng check kill`
  before monitor-mode work.
- Diagnostics to include in a bug report: `lsusb`, `uname -r`, `dkms status`,
  `dmesg | grep -i 8188`.

## FAQ

**Does the TP-Link TL-WN722N support monitor mode and packet injection?**
Yes. The v1 (Atheros AR9271) works out of the box; the v2 and v3 (Realtek
RTL8188EUS) need the `8188eu` driver this script installs, after which both
monitor mode and injection work.

**What's the difference between TL-WN722N v1, v2 and v3?**
The v1 uses an Atheros AR9271 chip; the v2 and v3 use a Realtek RTL8188EUS.
Check with `lsusb` — `2357:010c` is a v2/v3, `0cf3:9271` is a v1.

**Does it work in a VM (VMware / VirtualBox)?**
Yes, as long as the adapter is passed through to the guest over USB. Build it
inside the guest with this script.

**Will it keep working after a kernel update?**
It's installed with DKMS, so it rebuilds for new kernels automatically. If an
update ever leaves it broken, just run `sudo ./install.sh` again to repair it.

**Is this the Kali driver for the TL-WN722N?**
It installs Kali's `realtek-rtl8188eus` package when available, and otherwise
builds the aircrack-ng driver from source — automatically.

## Uninstall

```bash
sudo ./install.sh --uninstall
# or
sudo ./uninstall.sh
```

## Disclaimer

This tool installs a driver so your own adapter can do monitor mode and packet
injection. Those capabilities are for testing networks you own or are explicitly
authorized to test. Intercepting or disrupting networks without permission is
illegal in most places. You are responsible for how you use it.

## Keywords

`#TLWN722N` `#TPLink` `#TLWN722Nv2` `#TLWN722Nv3` `#RTL8188EUS` `#8188eu`
`#KaliLinux` `#MonitorMode` `#PacketInjection` `#WiFiPentesting` `#aircrackng`
`#DKMS` `#WiFiAdapter` `#WPA` `#Debian` `#Ubuntu`

TP-Link TL-WN722N v2 v3 monitor mode not working · RTL8188EUS Kali driver ·
8188eu injection · fix TL-WN722N packet injection Kali Linux.
