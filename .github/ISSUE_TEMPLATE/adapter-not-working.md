---
name: Adapter still not working
about: The script ran but monitor mode / injection still doesn't work
title: "[help] adapter not working on <your distro>"
labels: help wanted
---

**What happens**
A clear description of the problem (no interface, monitor mode refused,
injection fails, etc.).

**Diagnostics** — please paste the output of each:

```
lsusb
uname -r
dkms status
dmesg | grep -i 8188
iw dev
```

**OS / version**
e.g. Kali 2026.x, Debian 12, Ubuntu 24.04

**Did the install.sh run finish?**
Paste the last 20 lines of its output, including the summary.
